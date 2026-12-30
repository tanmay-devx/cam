import 'dart:convert';
import 'dart:io';

import 'package:project_model/project_model.dart';

final class BackendApiException implements Exception {
  const BackendApiException({
    required this.message,
    this.statusCode,
    this.code,
  });

  final String message;
  final int? statusCode;
  final String? code;

  @override
  String toString() =>
      code != null ? '$code ($statusCode): $message' : message;
}

final class BackendHealthReport {
  const BackendHealthReport({
    required this.reachable,
    required this.database,
    required this.redis,
    required this.r2StorageConfigured,
    required this.firebaseAuthConfigured,
    required this.aiScriptConfigured,
    required this.aiCaptionsConfigured,
    this.errorMessage,
  });

  final bool reachable;
  final bool database;
  final bool redis;
  final bool r2StorageConfigured;
  final bool firebaseAuthConfigured;
  final bool aiScriptConfigured;
  final bool aiCaptionsConfigured;
  final String? errorMessage;
}

final class AiGeneratedScriptResult {
  const AiGeneratedScriptResult({
    required this.hooks,
    required this.script,
    required this.description,
    required this.hashtags,
    required this.provider,
  });

  final List<String> hooks;
  final String script;
  final String description;
  final List<String> hashtags;
  final String provider;
}

final class AiCaptionJobResult {
  const AiCaptionJobResult({
    required this.jobId,
    required this.status,
    required this.queueMode,
    this.segments = const [],
    this.srt = '',
    this.fullText = '',
    this.error,
  });

  final String jobId;
  final String status;
  final String queueMode;
  final List<CaptionSegment> segments;
  final String srt;
  final String fullText;
  final String? error;
}

/// Real REST client for the NestJS Milestone H backend (`dart:io` HttpClient, zero extra packages).
final class CreatorApiClient {
  CreatorApiClient({
    required this.baseUrl,
    this.bearerToken,
    this.devUserId = 'local-creator-dev',
  });

  final String baseUrl;
  final String? bearerToken;
  final String devUserId;

  String get _normalizedBase =>
      baseUrl.trim().replaceAll(RegExp(r'/+$'), '');

  Uri _uri(String path) => Uri.parse('$_normalizedBase$path');

  void _applyAuthHeaders(HttpClientRequest req) {
    final token = bearerToken?.trim() ?? '';
    if (token.isNotEmpty) {
      req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
    } else if (devUserId.trim().isNotEmpty) {
      req.headers.set('x-dev-user-id', devUserId.trim());
    }
  }

  Future<BackendHealthReport> checkHealth() async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 4);
    try {
      final req = await client.getUrl(_uri('/health'));
      final res = await req.close().timeout(const Duration(seconds: 5));
      final body = await res.transform(utf8.decoder).join();
      if (res.statusCode < 200 || res.statusCode >= 300) {
        return BackendHealthReport(
          reachable: false,
          database: false,
          redis: false,
          r2StorageConfigured: false,
          firebaseAuthConfigured: false,
          aiScriptConfigured: false,
          aiCaptionsConfigured: false,
          errorMessage: 'HTTP ${res.statusCode}: $body',
        );
      }
      final json = jsonDecode(body) as Map<String, Object?>;
      final deps = (json['dependencies'] as Map<String, Object?>?) ?? const {};
      return BackendHealthReport(
        reachable: true,
        database: deps['database'] == true,
        redis: deps['redis'] == true,
        r2StorageConfigured: deps['r2StorageConfigured'] == true,
        firebaseAuthConfigured: deps['firebaseAuthConfigured'] == true,
        aiScriptConfigured: deps['aiScriptConfigured'] == true,
        aiCaptionsConfigured: deps['aiCaptionsConfigured'] == true,
      );
    } catch (e) {
      return BackendHealthReport(
        reachable: false,
        database: false,
        redis: false,
        r2StorageConfigured: false,
        firebaseAuthConfigured: false,
        aiScriptConfigured: false,
        aiCaptionsConfigured: false,
        errorMessage: '$e',
      );
    } finally {
      client.close(force: true);
    }
  }

  Future<AiGeneratedScriptResult> generateScript({
    required String topic,
    required String tone,
    required String language,
    required int durationSeconds,
  }) async {
    final data = await _postJson('/ai/scripts', {
      'topic': topic,
      'tone': tone,
      'language': language,
      'durationSeconds': durationSeconds,
    });
    return AiGeneratedScriptResult(
      hooks: ((data['hooks'] as List<Object?>?) ?? const [])
          .map(String.new)
          .toList(growable: false),
      script: data['script'] as String? ?? '',
      description: data['description'] as String? ?? '',
      hashtags: ((data['hashtags'] as List<Object?>?) ?? const [])
          .map(String.new)
          .toList(growable: false),
      provider: data['provider'] as String? ?? 'unknown',
    );
  }

  Future<AiCaptionJobResult> submitCaptionJob({
    required String filePath,
    required String language,
  }) async {
    final file = File(filePath);
    if (!file.existsSync()) {
      throw const BackendApiException(
        message: 'Selected video/audio file does not exist locally.',
        code: 'FILE_MISSING',
      );
    }
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 8);
    try {
      final boundary =
          '----CreatorBoundary${DateTime.now().millisecondsSinceEpoch}';
      final req = await client.postUrl(_uri('/ai/captions'));
      _applyAuthHeaders(req);
      req.headers.set(
        HttpHeaders.contentTypeHeader,
        'multipart/form-data; boundary=$boundary',
      );

      final fileName = file.uri.pathSegments.last;
      final part1 = utf8.encode(
        '--$boundary\r\n'
        'Content-Disposition: form-data; name="language"\r\n\r\n'
        '$language\r\n'
        '--$boundary\r\n'
        'Content-Disposition: form-data; name="file"; filename="$fileName"\r\n'
        'Content-Type: video/mp4\r\n\r\n',
      );
      final partEnd = utf8.encode('\r\n--$boundary--\r\n');

      req.contentLength = part1.length + await file.length() + partEnd.length;
      req.add(part1);
      await req.addStream(file.openRead());
      req.add(partEnd);

      final res = await req.close().timeout(const Duration(seconds: 60));
      final body = await res.transform(utf8.decoder).join();
      final decoded = _decodeJsonOrThrow(res.statusCode, body);
      return _parseJob(decoded);
    } catch (e) {
      if (e is BackendApiException) rethrow;
      throw BackendApiException(message: 'Caption upload failed: $e');
    } finally {
      client.close(force: true);
    }
  }

  Future<AiCaptionJobResult> getJobStatus(String jobId) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
    try {
      final req = await client.getUrl(_uri('/jobs/$jobId'));
      _applyAuthHeaders(req);
      final res = await req.close().timeout(const Duration(seconds: 10));
      final body = await res.transform(utf8.decoder).join();
      final decoded = _decodeJsonOrThrow(res.statusCode, body);
      return _parseJob(decoded);
    } catch (e) {
      if (e is BackendApiException) rethrow;
      throw BackendApiException(message: 'Job status failed: $e');
    } finally {
      client.close(force: true);
    }
  }

  Future<void> syncProject(MediaProject project) async {
    await _putJson('/projects/${project.id}', {
      'title': project.title,
      'captureMode': project.captureMode.name,
      'schemaVersion': project.schemaVersion,
      'projectJson': project.toJson(),
    });
  }

  AiCaptionJobResult _parseJob(Map<String, Object?> decoded) {
    final result = decoded['result'] as Map<String, Object?>?;
    final rawSegments = (result?['segments'] as List<Object?>?) ?? const [];
    return AiCaptionJobResult(
      jobId: decoded['id'] as String? ?? '',
      status: decoded['status'] as String? ?? 'QUEUED',
      queueMode: decoded['queueMode'] as String? ?? 'unknown',
      segments: rawSegments
          .whereType<Map<String, Object?>>()
          .map(CaptionSegment.fromJson)
          .toList(growable: false),
      srt: result?['srt'] as String? ?? '',
      fullText: result?['fullText'] as String? ?? '',
      error: decoded['error'] as String?,
    );
  }

  Future<Map<String, Object?>> _postJson(
    String path,
    Map<String, Object?> body,
  ) =>
      _sendJson('POST', path, body);

  Future<Map<String, Object?>> _putJson(
    String path,
    Map<String, Object?> body,
  ) =>
      _sendJson('PUT', path, body);

  Future<Map<String, Object?>> _sendJson(
    String method,
    String path,
    Map<String, Object?> payload,
  ) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
    try {
      final req = await client.openUrl(method, _uri(path));
      _applyAuthHeaders(req);
      req.headers.set(HttpHeaders.contentTypeHeader, 'application/json');
      req.write(jsonEncode(payload));
      final res = await req.close().timeout(const Duration(seconds: 30));
      final body = await res.transform(utf8.decoder).join();
      return _decodeJsonOrThrow(res.statusCode, body);
    } catch (e) {
      if (e is BackendApiException) rethrow;
      throw BackendApiException(message: 'Network request failed: $e');
    } finally {
      client.close(force: true);
    }
  }

  Map<String, Object?> _decodeJsonOrThrow(int statusCode, String body) {
    Map<String, Object?>? decoded;
    try {
      final raw = jsonDecode(body);
      if (raw is Map<String, Object?>) decoded = raw;
    } catch (_) {}

    if (statusCode < 200 || statusCode >= 300) {
      final code = decoded?['code'] as String?;
      final msg = decoded?['message'];
      final msgStr = msg is List ? msg.join('; ') : (msg?.toString() ?? body);
      throw BackendApiException(
        statusCode: statusCode,
        code: code,
        message: msgStr.isEmpty ? 'HTTP $statusCode' : msgStr,
      );
    }
    return decoded ?? <String, Object?>{};
  }
}
