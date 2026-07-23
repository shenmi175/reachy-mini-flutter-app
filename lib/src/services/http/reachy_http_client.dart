import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../core/config/app_config.dart';
import '../../core/result/api_result.dart';
import '../endpoints/endpoint_spec.dart';
import 'url_builder.dart';

Object? parseHttpBody(String text) {
  final trimmed = text.trim();
  if (trimmed.isEmpty) return null;
  try {
    return jsonDecode(trimmed);
  } on FormatException {
    return trimmed;
  }
}

class ReachyHttpClient {
  ReachyHttpClient({
    http.Client? client,
    this.defaultTimeout = const Duration(seconds: 5),
    this.requestAllowed,
  }) : _client = client ?? http.Client();

  final http.Client _client;
  final Duration defaultTimeout;
  final bool Function(EndpointSpec spec)? requestAllowed;

  Future<ApiResult<Object?>> requestEndpoint(
    AppConfig config,
    EndpointSpec spec, {
    Object? body,
    Duration? timeout,
  }) async {
    final effectiveTimeout = timeout ?? defaultTimeout;
    final started = DateTime.now();
    final stopwatch = Stopwatch()..start();

    if (requestAllowed?.call(spec) == false) {
      stopwatch.stop();
      return ApiResult<Object?>(
        ok: false,
        data: const <String, Object?>{
          'ok': false,
          'error': <String, Object?>{
            'code': 'connection_manual_retry_required',
            'message':
                'This connection stage timed out and requires a manual retry.',
          },
        },
        error: 'connection_manual_retry_required',
        latencyMs: 0,
        timestamp: started,
      );
    }

    try {
      final request = http.Request(
        spec.method.value,
        buildEndpointUri(config, spec),
      );
      request.headers['Cache-Control'] = 'no-store';
      if (body != null) {
        request.headers['Content-Type'] = 'application/json';
        request.body = jsonEncode(body);
      }

      final response = await _client.send(request).timeout(effectiveTimeout);
      final text = await response.stream.bytesToString().timeout(
        effectiveTimeout,
      );
      stopwatch.stop();

      final ok = response.statusCode >= 200 && response.statusCode < 300;
      final ignored =
          !ok && _isUnsupportedOptionalResult(spec, response.statusCode);
      return ApiResult<Object?>(
        ok: ok,
        status: response.statusCode,
        data: parseHttpBody(text),
        text: text,
        error: ok
            ? null
            : ignored
            ? 'optional endpoint unsupported'
            : text.isEmpty
            ? 'HTTP ${response.statusCode}'
            : text,
        ignored: ignored,
        ignoredReason: ignored ? 'optional endpoint unsupported' : null,
        latencyMs: stopwatch.elapsedMilliseconds,
        timestamp: started,
      );
    } on TimeoutException {
      stopwatch.stop();
      return ApiResult<Object?>(
        ok: false,
        error: 'request timed out after ${effectiveTimeout.inMilliseconds}ms',
        latencyMs: stopwatch.elapsedMilliseconds,
        timestamp: started,
      );
    } catch (error) {
      stopwatch.stop();
      return ApiResult<Object?>(
        ok: false,
        error: error.toString(),
        latencyMs: stopwatch.elapsedMilliseconds,
        timestamp: started,
      );
    }
  }

  void close() {
    _client.close();
  }

  bool _isUnsupportedOptionalResult(EndpointSpec spec, int status) {
    return spec.optional && spec.unsupportedStatuses.contains(status);
  }
}
