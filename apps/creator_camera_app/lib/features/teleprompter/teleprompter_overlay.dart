import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:camera_engine/camera_engine.dart';
import 'package:material_ui/material_ui.dart';
import 'package:project_model/project_model.dart';

import 'teleprompter_timing.dart';

/// Where the device's front selfie camera lens is located on screen.
enum _LensPosition { left, center, right }

/// High-contrast, ultra-lightweight Eye-Line Teleprompter.
///
/// Performance design:
/// - Zero `IntrinsicWidth` / zero 60fps `AnimatedBuilder` / zero frame thrash
/// - Fires one lightweight [Timer] per word (~1–2 Hz) so Camera2 & MediaRecorder
///   never drop frames or stall when recording starts
/// - Instant WPM reschedule whenever the speed slider moves
/// - Crisp high-contrast dark backing + text shadows so every word is readable
///   even in front of bright screens or windows
class TeleprompterOverlay extends StatefulWidget {
  const TeleprompterOverlay({
    super.key,
    required this.script,
    required this.isRecording,
    required this.onClose,
    required this.onEditScripts,
    required this.onCountdownComplete,
    this.onScriptUpdated,
    this.client,
  });

  final TeleprompterScript script;
  final bool isRecording;
  final VoidCallback onClose;
  final VoidCallback onEditScripts;
  final VoidCallback onCountdownComplete;
  final ValueChanged<TeleprompterScript>? onScriptUpdated;
  final CameraEngineClient? client;

  @override
  State<TeleprompterOverlay> createState() => _TeleprompterOverlayState();
}

class _TeleprompterOverlayState extends State<TeleprompterOverlay> {
  final ScrollController _scrollController = ScrollController();
  late final CameraEngineClient _client =
      widget.client ?? CameraEngineClient();

  Timer? _wordTimer;
  Timer? _countdownTimer;
  Timer? _autoCueTimer;
  final VoicePauseDetector _voiceDetector = VoicePauseDetector();

  bool _autoCueEnabled = false;
  bool _autoCuePausedBySilence = false;

  late List<String> _words;
  late List<GlobalKey> _wordKeys;
  int _activeWordIndex = 0;

  bool _isPlaying = false;
  bool _selfPaced = false;
  bool _showControls = false;
  bool _eyeLineMode = true;
  _LensPosition _lensPosition = _LensPosition.left;

  late double _wpm = scrollSpeedToWpm(widget.script.scrollSpeed);
  late double _fontSize = widget.script.fontSize.clamp(16, 32);
  // High default opacity (0.84) guarantees crystal-clear legibility on any background.
  late double _opacity = widget.script.opacity.clamp(0.45, 0.96);
  late bool _mirrored = widget.script.mirrored;

  TextAlign _textAlign = TextAlign.center;
  Color _textColor = Colors.white;
  int _countdown = 0;

  static const _shadow = [
    Shadow(color: Colors.black, blurRadius: 4, offset: Offset(0, 1)),
  ];

  @override
  void initState() {
    super.initState();
    if (_opacity < 0.72) _opacity = 0.84;
    _rebuildWords();
  }

  @override
  void didUpdateWidget(covariant TeleprompterOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.script.id != widget.script.id ||
        oldWidget.script.body != widget.script.body) {
      _pause();
      _activeWordIndex = 0;
      _wpm = scrollSpeedToWpm(widget.script.scrollSpeed);
      _fontSize = widget.script.fontSize.clamp(16, 32);
      _opacity = widget.script.opacity.clamp(0.45, 0.96);
      if (_opacity < 0.72) _opacity = 0.84;
      _mirrored = widget.script.mirrored;
      _rebuildWords();
    } else if (!_selfPaced &&
        !oldWidget.isRecording &&
        widget.isRecording &&
        !_isPlaying) {
      _play();
      if (_autoCueEnabled) _startAutoCuePolling();
    } else if (oldWidget.isRecording && !widget.isRecording) {
      _stopAutoCuePolling();
      if (_isPlaying) _pause();
    }
  }

  @override
  void dispose() {
    _wordTimer?.cancel();
    _countdownTimer?.cancel();
    _stopAutoCuePolling();
    _scrollController.dispose();
    super.dispose();
  }

  void _toggleAutoCue() {
    final next = !_autoCueEnabled;
    setState(() {
      _autoCueEnabled = next;
      _autoCuePausedBySilence = false;
    });
    if (next && widget.isRecording) {
      _startAutoCuePolling();
    } else {
      _stopAutoCuePolling();
    }
  }

  void _startAutoCuePolling() {
    _stopAutoCuePolling();
    _voiceDetector.reset(speaking: true);
    const intervalMs = 180;
    _autoCueTimer = Timer.periodic(
      const Duration(milliseconds: intervalMs),
      (_) async {
        if (!mounted || !_autoCueEnabled || !widget.isRecording || _selfPaced) {
          _stopAutoCuePolling();
          return;
        }
        try {
          final amp = await _client.getRecordingAmplitude();
          if (!mounted) return;
          final changed = _voiceDetector.update(amp, elapsedMs: intervalMs);
          if (!changed) return;
          if (_voiceDetector.isSpeaking) {
            if (_autoCuePausedBySilence) {
              setState(() => _autoCuePausedBySilence = false);
              _play();
            }
          } else {
            if (_isPlaying) {
              _pause();
              setState(() => _autoCuePausedBySilence = true);
            }
          }
        } catch (_) {
          // Stop safely on native amplitude error.
          _stopAutoCuePolling();
        }
      },
    );
  }

  void _stopAutoCuePolling() {
    _autoCueTimer?.cancel();
    _autoCueTimer = null;
    if (mounted && _autoCuePausedBySilence) {
      setState(() => _autoCuePausedBySilence = false);
    }
  }

  void _rebuildWords() {
    final cleaned = tokenizeScriptWords(widget.script.body);
    _words = cleaned;
    _wordKeys = List<GlobalKey>.generate(cleaned.length, (_) => GlobalKey());
  }

  int _currentWordMs() {
    if (_words.isEmpty) return 600;
    return computeWordDurationMs(
      _words[_activeWordIndex.clamp(0, _words.length - 1)],
      _wpm,
    );
  }

  void _scheduleNextWord() {
    _wordTimer?.cancel();
    if (!_isPlaying || _selfPaced || !mounted || _words.isEmpty) return;
    _wordTimer = Timer(Duration(milliseconds: _currentWordMs()), () {
      if (!mounted || !_isPlaying || _selfPaced) return;
      if (_activeWordIndex >= _words.length - 1) {
        _pause();
        return;
      }
      setState(() => _activeWordIndex += 1);
      _scrollActiveWordIntoEyeLine();
      _scheduleNextWord();
    });
  }

  /// Immediately reschedules the active timer when WPM changes so speed
  /// adjustments feel instantaneous (never waits for an old slow timer).
  void _onWpmChanged(double value) {
    setState(() {
      _selfPaced = false;
      _wpm = value.clamp(35.0, 240.0);
    });
    if (_isPlaying) {
      _scheduleNextWord();
    }
  }

  void _nudgeWpm(double delta) {
    _onWpmChanged(_wpm + delta);
    unawaited(_persistPrefs());
  }

  Future<void> _persistPrefs() async {
    final updated = widget.script.copyWith(
      scrollSpeed: _wpm,
      fontSize: _fontSize,
      opacity: _opacity,
      mirrored: _mirrored,
      updatedAt: DateTime.now().toUtc(),
    );
    widget.onScriptUpdated?.call(updated);
    try {
      await _client.saveScriptJson(updated.id, jsonEncode(updated.toJson()));
    } catch (_) {
      // Non-fatal preference save.
    }
  }

  void _togglePlay() {
    if (_selfPaced) {
      _advanceWord();
      return;
    }
    if (_isPlaying) {
      _pause();
    } else {
      _play();
    }
  }

  void _play() {
    if (_words.isEmpty || _selfPaced) return;
    if (_activeWordIndex >= _words.length - 1) {
      _activeWordIndex = 0;
    }
    setState(() => _isPlaying = true);
    _scrollActiveWordIntoEyeLine();
    _scheduleNextWord();
  }

  void _pause() {
    _wordTimer?.cancel();
    if (mounted) setState(() => _isPlaying = false);
  }

  void _advanceWord() {
    if (_words.isEmpty) return;
    if (_activeWordIndex < _words.length - 1) {
      setState(() => _activeWordIndex += 1);
      _scrollActiveWordIntoEyeLine();
      if (_isPlaying && !_selfPaced) _scheduleNextWord();
    }
  }

  void _previousWord() {
    if (_activeWordIndex <= 0) return;
    setState(() => _activeWordIndex -= 1);
    _scrollActiveWordIntoEyeLine();
    if (_isPlaying && !_selfPaced) _scheduleNextWord();
  }

  void _rewindThreeWords() {
    if (_activeWordIndex <= 0) return;
    setState(() => _activeWordIndex = (_activeWordIndex - 3).clamp(0, _words.length - 1));
    _scrollActiveWordIntoEyeLine();
    if (_isPlaying && !_selfPaced) _scheduleNextWord();
  }

  void _reset() {
    _pause();
    setState(() => _activeWordIndex = 0);
    if (_scrollController.hasClients) {
      _scrollController.jumpTo(0);
    }
  }

  void _jumpToWord(int index) {
    setState(() => _activeWordIndex = index);
    _scrollActiveWordIntoEyeLine();
    if (_isPlaying && !_selfPaced) _scheduleNextWord();
  }

  void _scrollActiveWordIntoEyeLine() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _activeWordIndex >= _wordKeys.length) return;
      final ctx = _wordKeys[_activeWordIndex].currentContext;
      if (ctx == null) return;
      unawaited(
        Scrollable.ensureVisible(
          ctx,
          alignment: 0.2,
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOut,
        ),
      );
    });
  }

  void _toggleSelfPaced() {
    final next = !_selfPaced;
    if (next) _pause();
    setState(() => _selfPaced = next);
  }

  void _cycleLensPosition() {
    setState(() {
      _lensPosition = switch (_lensPosition) {
        _LensPosition.left => _LensPosition.center,
        _LensPosition.center => _LensPosition.right,
        _LensPosition.right => _LensPosition.left,
      };
    });
  }

  void _startCountdownRecord() {
    _countdownTimer?.cancel();
    setState(() => _countdown = 3);
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_countdown <= 1) {
        timer.cancel();
        setState(() => _countdown = 0);
        if (!_selfPaced) _play();
        widget.onCountdownComplete();
      } else {
        setState(() => _countdown -= 1);
      }
    });
  }

  void _cycleAlignment() {
    setState(() {
      _textAlign = switch (_textAlign) {
        TextAlign.left => TextAlign.center,
        TextAlign.center => TextAlign.right,
        _ => TextAlign.left,
      };
    });
  }

  void _cycleColor() {
    setState(() {
      _textColor = _textColor == Colors.white
          ? const Color(0xFFFFD54F)
          : (_textColor == const Color(0xFFFFD54F)
              ? const Color(0xFF9CFF57)
              : Colors.white);
    });
  }

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.of(context).size;
    final readingHeight = _eyeLineMode ? 94.0 : 172.0;
    final panelWidth = _eyeLineMode ? screen.width * 0.78 : screen.width - 16;

    final alignment = switch (_lensPosition) {
      _LensPosition.left => Alignment.topLeft,
      _LensPosition.center => Alignment.topCenter,
      _LensPosition.right => Alignment.topRight,
    };

    final lensBadge = switch (_lensPosition) {
      _LensPosition.left => 'L',
      _LensPosition.center => 'C',
      _LensPosition.right => 'R',
    };

    final wrapAlign = switch (_textAlign) {
      TextAlign.left => WrapAlignment.start,
      TextAlign.right => WrapAlignment.end,
      _ => WrapAlignment.center,
    };

    final progressFraction = _words.isEmpty
        ? 0.0
        : ((_activeWordIndex + 1) / _words.length).clamp(0.0, 1.0);
    final remainingMs = estimateRemainingMs(
      _words,
      fromIndex: _activeWordIndex,
      wpm: _wpm,
    );

    return Align(
      alignment: alignment,
      child: Container(
        width: panelWidth,
        margin: const EdgeInsets.symmetric(horizontal: 8),
        decoration: BoxDecoration(
          color: const Color(0xFF0A0A0D).withValues(alpha: _opacity),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: _isPlaying
                ? const Color(0xFFFFB300)
                : Colors.white30,
            width: _isPlaying ? 1.5 : 1.0,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Reading zone sits FIRST, directly beneath the front camera lens.
            SizedBox(
              height: readingHeight,
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onTap: _selfPaced ? _advanceWord : _togglePlay,
                child: Stack(
                  children: [
                    if (_words.isEmpty)
                      const Center(
                        child: Text(
                          'Empty script — tap folder to edit.',
                          style: TextStyle(color: Colors.white70, fontSize: 13),
                        ),
                      )
                    else
                      SingleChildScrollView(
                        controller: _scrollController,
                        padding: EdgeInsets.fromLTRB(
                          10,
                          8,
                          10,
                          readingHeight * 0.55,
                        ),
                        child: Transform(
                          alignment: Alignment.center,
                          transform: _mirrored
                              ? Matrix4.rotationY(math.pi)
                              : Matrix4.identity(),
                          child: Wrap(
                            alignment: wrapAlign,
                            spacing: 6,
                            runSpacing: 6,
                            children: List<Widget>.generate(_words.length, (i) {
                              final isActive = i == _activeWordIndex;
                              final isRead = i < _activeWordIndex;
                              return GestureDetector(
                                key: _wordKeys[i],
                                onTap: () => _jumpToWord(i),
                                child: Container(
                                  padding: EdgeInsets.symmetric(
                                    horizontal: isActive ? 6 : 1,
                                    vertical: 1,
                                  ),
                                  decoration: isActive
                                      ? BoxDecoration(
                                          color: const Color(0xFFFFB300),
                                          borderRadius:
                                              BorderRadius.circular(5),
                                        )
                                      : null,
                                  child: Text(
                                    _words[i],
                                    style: TextStyle(
                                      color: isActive
                                          ? Colors.black
                                          : (isRead
                                              ? const Color(0xFFB4B4C2)
                                              : _textColor),
                                      fontSize: _fontSize,
                                      fontWeight: isActive
                                          ? FontWeight.w800
                                          : FontWeight.w600,
                                      height: 1.25,
                                      shadows: isActive ? null : _shadow,
                                    ),
                                  ),
                                ),
                              );
                            }),
                          ),
                        ),
                      ),
                    if (_countdown > 0)
                      Center(
                        child: CircleAvatar(
                          radius: 26,
                          backgroundColor: const Color(0xFFE53935),
                          child: Text(
                            '$_countdown',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 26,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            LinearProgressIndicator(
              value: progressFraction,
              minHeight: 3,
              backgroundColor: Colors.white12,
              valueColor: const AlwaysStoppedAnimation<Color>(
                Color(0xFFFFB300),
              ),
            ),
            // Slim single-row control bar BELOW the text.
            SizedBox(
              height: 34,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    GestureDetector(
                      onTap: _cycleLensPosition,
                      child: Tooltip(
                        message: 'Lens eye-line (Left / Center / Right)',
                        child: Container(
                          margin: const EdgeInsets.only(right: 4),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFFB300)
                                .withValues(alpha: 0.18),
                            border: Border.all(color: const Color(0xFFFFB300)),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            lensBadge,
                            style: const TextStyle(
                              color: Color(0xFFFFB300),
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ),
                    ),
                    _TinyIcon(
                      tooltip: 'Slower (-10 WPM)',
                      icon: Icons.remove_circle_outline,
                      onPressed: () => _nudgeWpm(-10),
                    ),
                    GestureDetector(
                      onTap: _toggleSelfPaced,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: _selfPaced
                              ? const Color(0xFFFFB300)
                              : Colors.white12,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          _selfPaced ? 'TAP' : '${_wpm.round()} WPM',
                          style: TextStyle(
                            color: _selfPaced
                                ? Colors.black
                                : const Color(0xFFFFB300),
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                    _TinyIcon(
                      tooltip: 'Faster (+10 WPM)',
                      icon: Icons.add_circle_outline,
                      onPressed: () => _nudgeWpm(10),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      formatPromptDuration(remainingMs),
                      style: const TextStyle(
                        color: Color(0xFFD0D0DC),
                        fontSize: 10,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(width: 2),
                    _TinyIcon(
                      tooltip: 'Rewind 3 words',
                      icon: Icons.replay_5,
                      onPressed: _rewindThreeWords,
                    ),
                    _TinyIcon(
                      tooltip: 'Previous word',
                      icon: Icons.chevron_left,
                      onPressed: _previousWord,
                    ),
                    if (_selfPaced)
                      _TinyIcon(
                        tooltip: 'Next word',
                        icon: Icons.chevron_right,
                        color: const Color(0xFFFFB300),
                        onPressed: _advanceWord,
                      )
                    else
                      _TinyIcon(
                        tooltip: _isPlaying ? 'Pause' : 'Play',
                        icon: _isPlaying ? Icons.pause : Icons.play_arrow,
                        color: _isPlaying
                            ? const Color(0xFFFFB300)
                            : Colors.white,
                        onPressed: _togglePlay,
                      ),
                    _TinyIcon(
                      tooltip: '3s countdown + record',
                      icon: Icons.timer_3,
                      color: const Color(0xFFFFB300),
                      onPressed: _countdown == 0 ? _startCountdownRecord : null,
                    ),
                    _TinyIcon(
                      tooltip: _eyeLineMode ? 'Expand box' : 'Eye-line mode',
                      icon: _eyeLineMode
                          ? Icons.unfold_more
                          : Icons.unfold_less,
                      onPressed: () =>
                          setState(() => _eyeLineMode = !_eyeLineMode),
                    ),
                    _TinyIcon(
                      tooltip: 'Reset to start',
                      icon: Icons.replay,
                      onPressed: _reset,
                    ),
                    _TinyIcon(
                      tooltip: _autoCueEnabled
                          ? (_autoCuePausedBySilence
                              ? 'Voice-Pause: waiting for speech'
                              : 'Voice-Pause Auto-Cue ON')
                          : 'Enable Voice-Pause Auto-Cue',
                      icon: _autoCueEnabled ? Icons.mic : Icons.mic_off,
                      color: _autoCueEnabled
                          ? (_autoCuePausedBySilence
                              ? Colors.orangeAccent
                              : const Color(0xFF4CAF50))
                          : Colors.white70,
                      onPressed: _toggleAutoCue,
                    ),
                    _TinyIcon(
                      tooltip: 'Settings',
                      icon: _showControls ? Icons.expand_less : Icons.tune,
                      onPressed: () =>
                          setState(() => _showControls = !_showControls),
                    ),
                    _TinyIcon(
                      tooltip: 'Close teleprompter',
                      icon: Icons.close,
                      onPressed: widget.onClose,
                    ),
                  ],
                ),
              ),
            ),
            if (_showControls)
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Text(
                          '${_wpm.round()}',
                          style: const TextStyle(
                            color: Color(0xFFFFB300),
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Expanded(
                          child: Slider(
                            value: _wpm.clamp(35, 240),
                            min: 35,
                            max: 240,
                            onChanged: _onWpmChanged,
                            onChangeEnd: (_) => unawaited(_persistPrefs()),
                          ),
                        ),
                        const Text(
                          'Size',
                          style: TextStyle(color: Colors.white70, fontSize: 11),
                        ),
                        Expanded(
                          child: Slider(
                            value: _fontSize.clamp(16, 32),
                            min: 16,
                            max: 32,
                            onChanged: (v) => setState(() => _fontSize = v),
                            onChangeEnd: (_) => unawaited(_persistPrefs()),
                          ),
                        ),
                      ],
                    ),
                    Row(
                      children: [
                        Text(
                          'Bg ${(_opacity * 100).round()}%',
                          style: const TextStyle(color: Colors.white70, fontSize: 10),
                        ),
                        Expanded(
                          child: Slider(
                            value: _opacity.clamp(0.45, 0.96),
                            min: 0.45,
                            max: 0.96,
                            onChanged: (v) => setState(() => _opacity = v),
                            onChangeEnd: (_) => unawaited(_persistPrefs()),
                          ),
                        ),
                      ],
                    ),
                    Row(
                      children: [
                        Text(
                          'Mic ${_voiceDetector.speechThreshold}',
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 10,
                          ),
                        ),
                        Expanded(
                          child: Slider(
                            value: _voiceDetector.speechThreshold
                                .toDouble()
                                .clamp(500, 8000),
                            min: 500,
                            max: 8000,
                            onChanged: (v) {
                              setState(() {
                                _voiceDetector.speechThreshold = v.round();
                              });
                            },
                          ),
                        ),
                        _TinyIcon(
                          tooltip: 'Align',
                          icon: Icons.format_align_center,
                          onPressed: _cycleAlignment,
                        ),
                        _TinyIcon(
                          tooltip: 'Color',
                          icon: Icons.palette,
                          color: _textColor,
                          onPressed: _cycleColor,
                        ),
                        _TinyIcon(
                          tooltip: 'Mirror',
                          icon: Icons.flip,
                          color: _mirrored
                              ? const Color(0xFFFFB300)
                              : Colors.white70,
                          onPressed: () {
                            setState(() => _mirrored = !_mirrored);
                            unawaited(_persistPrefs());
                          },
                        ),
                        _TinyIcon(
                          tooltip: 'Scripts',
                          icon: Icons.folder_open,
                          onPressed: widget.onEditScripts,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _TinyIcon extends StatelessWidget {
  const _TinyIcon({
    required this.tooltip,
    required this.icon,
    required this.onPressed,
    this.color = Colors.white,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback? onPressed;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
      tooltip: tooltip,
      icon: Icon(icon, color: color, size: 17),
      onPressed: onPressed,
    );
  }
}
