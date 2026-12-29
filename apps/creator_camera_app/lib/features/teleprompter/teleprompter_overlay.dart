import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:project_model/project_model.dart';

/// Eye-line floating teleprompter overlay with word-by-word karaoke highlighting.
///
/// Positioned snugly directly beneath the front camera lens (narrow centered box
/// in Eye-Line mode) so eye movement stays minimal and viewers cannot easily
/// tell the creator is reading a script.
class TeleprompterOverlay extends StatefulWidget {
  const TeleprompterOverlay({
    super.key,
    required this.script,
    required this.isRecording,
    required this.onClose,
    required this.onEditScripts,
    required this.onCountdownComplete,
  });

  final TeleprompterScript script;
  final bool isRecording;
  final VoidCallback onClose;
  final VoidCallback onEditScripts;
  final VoidCallback onCountdownComplete;

  @override
  State<TeleprompterOverlay> createState() => _TeleprompterOverlayState();
}

class _TeleprompterOverlayState extends State<TeleprompterOverlay> {
  final ScrollController _scrollController = ScrollController();
  Timer? _wordTimer;
  Timer? _countdownTimer;

  late List<String> _words;
  late List<GlobalKey> _wordKeys;
  int _activeWordIndex = 0;

  bool _isPlaying = false;
  bool _showControls = false;
  bool _eyeLineMode = true;

  // WPM pace mapped from script.scrollSpeed (default ~140 WPM).
  late double _wpm = (widget.script.scrollSpeed * 3.5).clamp(80, 260);
  late double _fontSize = widget.script.fontSize.clamp(16, 36);
  late double _opacity = widget.script.opacity.clamp(0.2, 0.92);
  late bool _mirrored = widget.script.mirrored;

  TextAlign _textAlign = TextAlign.center;
  Color _textColor = Colors.white;
  // Default top positioned right beneath the front camera punch-hole.
  double _topFraction = 0.065;
  int _countdown = 0;

  @override
  void initState() {
    super.initState();
    _rebuildWords();
  }

  @override
  void didUpdateWidget(covariant TeleprompterOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.script.id != widget.script.id ||
        oldWidget.script.body != widget.script.body) {
      _pause();
      _activeWordIndex = 0;
      _rebuildWords();
    } else if (!oldWidget.isRecording && widget.isRecording && !_isPlaying) {
      _play();
    } else if (oldWidget.isRecording && !widget.isRecording && _isPlaying) {
      _pause();
    }
  }

  @override
  void dispose() {
    _wordTimer?.cancel();
    _countdownTimer?.cancel();
    _scrollController.dispose();
    super.dispose();
  }

  void _rebuildWords() {
    final cleaned = widget.script.body
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toList(growable: false);
    _words = cleaned;
    _wordKeys = List<GlobalKey>.generate(cleaned.length, (_) => GlobalKey());
  }

  void _togglePlay() {
    if (_isPlaying) {
      _pause();
    } else {
      _play();
    }
  }

  void _play() {
    if (_words.isEmpty) return;
    _wordTimer?.cancel();
    if (_activeWordIndex >= _words.length - 1) {
      _activeWordIndex = 0;
    }
    setState(() => _isPlaying = true);
    _scheduleNextWord();
  }

  void _scheduleNextWord() {
    _wordTimer?.cancel();
    if (!_isPlaying || !mounted || _words.isEmpty) return;

    final baseMs = 60000 / _wpm;
    final word = _words[_activeWordIndex];
    var multiplier = 1.0;
    if (word.endsWith('.') || word.endsWith('!') || word.endsWith('?')) {
      multiplier = 1.8;
    } else if (word.endsWith(',') || word.endsWith(';') || word.endsWith(':')) {
      multiplier = 1.4;
    } else if (word.length > 8) {
      multiplier = 1.25;
    }
    final msForWord = (baseMs * multiplier).round().clamp(180, 1800);

    _wordTimer = Timer(Duration(milliseconds: msForWord), () {
      if (!mounted || !_isPlaying) return;
      if (_activeWordIndex >= _words.length - 1) {
        _pause();
        return;
      }
      setState(() => _activeWordIndex += 1);
      _scrollActiveWordIntoEyeLine();
      _scheduleNextWord();
    });
  }

  void _pause() {
    _wordTimer?.cancel();
    if (mounted) setState(() => _isPlaying = false);
  }

  void _reset() {
    _pause();
    setState(() => _activeWordIndex = 0);
    if (_scrollController.hasClients) {
      unawaited(
        _scrollController.animateTo(
          0,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        ),
      );
    }
  }

  void _jumpToWord(int index) {
    setState(() => _activeWordIndex = index);
    _scrollActiveWordIntoEyeLine();
    if (_isPlaying) {
      _scheduleNextWord();
    }
  }

  void _scrollActiveWordIntoEyeLine() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _activeWordIndex >= _wordKeys.length) return;
      final ctx = _wordKeys[_activeWordIndex].currentContext;
      if (ctx == null) return;
      unawaited(
        Scrollable.ensureVisible(
          ctx,
          alignment: 0.35, // Keep active word close to the top/camera lens.
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        ),
      );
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
        _play();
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
          ? Colors.amber
          : (_textColor == Colors.amber ? Colors.lightGreenAccent : Colors.white);
    });
  }

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.of(context).size;
    // In Eye-Line mode, keep the box narrow & centered right below the front camera lens.
    final horizontalInset = _eyeLineMode ? screen.width * 0.11 : 12.0;
    final baseHeight = _eyeLineMode ? 128.0 : 210.0;
    final boxHeight =
        (baseHeight + (_showControls ? 96.0 : 0.0)).clamp(120.0, screen.height * 0.45);

    final wrapAlign = switch (_textAlign) {
      TextAlign.left => WrapAlignment.start,
      TextAlign.right => WrapAlignment.end,
      _ => WrapAlignment.center,
    };

    return Positioned(
      left: horizontalInset,
      right: horizontalInset,
      top: screen.height * _topFraction,
      child: GestureDetector(
        onVerticalDragUpdate: (details) {
          setState(() {
            _topFraction = (_topFraction + details.delta.dy / screen.height)
                .clamp(0.035, 0.50);
          });
        },
        child: Container(
          height: boxHeight,
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: _opacity),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: _eyeLineMode
                  ? Colors.amber.withValues(alpha: 0.45)
                  : Colors.white24,
            ),
          ),
          child: Column(
            children: [
              // Slim top control bar
              SizedBox(
                height: 34,
                child: Row(
                  children: [
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _eyeLineMode ? 'EYE-LINE' : widget.script.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.amber,
                          fontSize: 10,
                          letterSpacing: 0.8,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    IconButton(
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                      tooltip: _isPlaying ? 'Pause' : 'Start reading',
                      icon: Icon(
                        _isPlaying ? Icons.pause : Icons.play_arrow,
                        color: Colors.white,
                        size: 18,
                      ),
                      onPressed: _togglePlay,
                    ),
                    IconButton(
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                      tooltip: '3s countdown + record',
                      icon: const Icon(Icons.timer_3, color: Colors.amber, size: 17),
                      onPressed: _countdown == 0 ? _startCountdownRecord : null,
                    ),
                    IconButton(
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                      tooltip: _eyeLineMode ? 'Expand box' : 'Eye-Line mode',
                      icon: Icon(
                        _eyeLineMode ? Icons.unfold_more : Icons.unfold_less,
                        color: Colors.white70,
                        size: 17,
                      ),
                      onPressed: () => setState(() => _eyeLineMode = !_eyeLineMode),
                    ),
                    IconButton(
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                      tooltip: 'Reset',
                      icon: const Icon(Icons.replay, color: Colors.white70, size: 16),
                      onPressed: _reset,
                    ),
                    IconButton(
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                      tooltip: 'Settings',
                      icon: Icon(
                        _showControls ? Icons.expand_less : Icons.tune,
                        color: Colors.white70,
                        size: 16,
                      ),
                      onPressed: () => setState(() => _showControls = !_showControls),
                    ),
                    IconButton(
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                      tooltip: 'Close',
                      icon: const Icon(Icons.close, color: Colors.white70, size: 16),
                      onPressed: widget.onClose,
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Stack(
                  children: [
                    if (_words.isEmpty)
                      const Center(
                        child: Text(
                          'Script is empty.',
                          style: TextStyle(color: Colors.white54),
                        ),
                      )
                    else
                      SingleChildScrollView(
                        controller: _scrollController,
                        padding: const EdgeInsets.fromLTRB(10, 4, 10, 40),
                        child: Transform(
                          alignment: Alignment.center,
                          transform: _mirrored
                              ? Matrix4.rotationY(math.pi)
                              : Matrix4.identity(),
                          child: Wrap(
                            alignment: wrapAlign,
                            spacing: 5,
                            runSpacing: 5,
                            children: List<Widget>.generate(_words.length, (i) {
                              final isActive = i == _activeWordIndex;
                              final isRead = i < _activeWordIndex;
                              return GestureDetector(
                                key: _wordKeys[i],
                                onTap: () => _jumpToWord(i),
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 110),
                                  padding: EdgeInsets.symmetric(
                                    horizontal: isActive ? 5 : 1,
                                    vertical: 1,
                                  ),
                                  decoration: BoxDecoration(
                                    color: isActive
                                        ? Colors.amber
                                        : Colors.transparent,
                                    borderRadius: BorderRadius.circular(5),
                                  ),
                                  child: Text(
                                    _words[i],
                                    style: TextStyle(
                                      color: isActive
                                          ? Colors.black
                                          : (isRead
                                              ? _textColor.withValues(alpha: 0.42)
                                              : _textColor),
                                      fontSize: _fontSize,
                                      fontWeight: isActive
                                          ? FontWeight.w800
                                          : FontWeight.w500,
                                      height: 1.25,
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
                          backgroundColor:
                              Colors.redAccent.withValues(alpha: 0.92),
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
              if (_showControls)
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 0, 10, 6),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          Text(
                            '${_wpm.round()} WPM',
                            style: const TextStyle(
                              color: Colors.amber,
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Expanded(
                            child: Slider(
                              value: _wpm.clamp(80, 260),
                              min: 80,
                              max: 260,
                              onChanged: (v) => setState(() => _wpm = v),
                            ),
                          ),
                          const Text(
                            'Size',
                            style: TextStyle(color: Colors.white70, fontSize: 10),
                          ),
                          Expanded(
                            child: Slider(
                              value: _fontSize.clamp(16, 36),
                              min: 16,
                              max: 36,
                              onChanged: (v) => setState(() => _fontSize = v),
                            ),
                          ),
                        ],
                      ),
                      Row(
                        children: [
                          const Text(
                            'Bg',
                            style: TextStyle(color: Colors.white70, fontSize: 10),
                          ),
                          Expanded(
                            child: Slider(
                              value: _opacity.clamp(0.2, 0.92),
                              min: 0.2,
                              max: 0.92,
                              onChanged: (v) => setState(() => _opacity = v),
                            ),
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            tooltip: 'Align text',
                            icon: const Icon(
                              Icons.format_align_center,
                              color: Colors.white70,
                              size: 16,
                            ),
                            onPressed: _cycleAlignment,
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            tooltip: 'Text color',
                            icon: Icon(Icons.palette, color: _textColor, size: 16),
                            onPressed: _cycleColor,
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            tooltip: 'Mirror text',
                            icon: Icon(
                              Icons.flip,
                              color: _mirrored ? Colors.amber : Colors.white70,
                              size: 16,
                            ),
                            onPressed: () =>
                                setState(() => _mirrored = !_mirrored),
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            tooltip: 'Switch script',
                            icon: const Icon(
                              Icons.folder_open,
                              color: Colors.white70,
                              size: 16,
                            ),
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
      ),
    );
  }
}
