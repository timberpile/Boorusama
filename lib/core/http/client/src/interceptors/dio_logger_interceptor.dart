import 'package:coreutils/coreutils.dart';
import 'package:dio/dio.dart';

import '../../../../../foundation/loggers.dart';
import '../../../../debug/data.dart';
import '../coordination/api_request_coordinator.dart';

const _imageExtensions = {'.jpg', '.jpeg', '.png', '.gif', '.webp', '.avif'};
const _httpMethods = {
  'GET',
  'HEAD',
  'POST',
  'PUT',
  'PATCH',
  'DELETE',
  'OPTIONS',
  'CONNECT',
  'TRACE',
};

class LoggingInterceptor extends Interceptor {
  LoggingInterceptor({required this.logger});

  final Logger logger;
  final _requestTimers = Expando<Stopwatch>();

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    _requestTimers[options] = Stopwatch()..start();
    handler.next(options);
  }

  @override
  void onResponse(Response response, ResponseInterceptorHandler handler) {
    final elapsed = _takeDuration(response.requestOptions);
    if (elapsed != null) {
      _logResponse(response.requestOptions, response, elapsed);
    }
    handler.next(response);
  }

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) {
    final elapsed = _takeDuration(err.requestOptions);
    final deferred =
        err.error is ApiRequestDeferredException ||
        err.error is ApiAdmissionExpired ||
        (err.error is ApiCooldownException && err.response == null);
    if (elapsed != null && !deferred && err.type != DioExceptionType.cancel) {
      final rateLimited = err.error is ApiCooldownException;
      final rejected = err.type == DioExceptionType.badResponse;
      if (err.response case final response?
          when rateLimited || rejected || (response.statusCode ?? 0) >= 400) {
        _logResponse(
          err.requestOptions,
          response,
          elapsed,
          rejected: rejected,
          rateLimited: rateLimited,
        );
      } else {
        logger.logEvent(
          'Network',
          err.error is FormatException
              ? 'http_response_decode_failed'
              : 'http_transport_failed',
          '${_requestDetails(err.requestOptions, elapsed)}; '
              '${describeLogError(err)}',
          level: LogLevel.error,
        );
      }
    }
    handler.next(err);
  }

  Duration? _takeDuration(RequestOptions options) {
    final timer = _requestTimers[options];
    _requestTimers[options] = null;
    return timer?.elapsed;
  }

  void _logResponse(
    RequestOptions options,
    Response response,
    Duration elapsed, {
    bool rejected = false,
    bool rateLimited = false,
  }) {
    final status = response.statusCode;
    final (eventId, level) = switch (status ?? 0) {
      >= 500 => ('http_response_rejected', LogLevel.error),
      429 => ('http_rate_limited', LogLevel.warning),
      _ when rateLimited => ('http_rate_limited', LogLevel.warning),
      >= 400 => ('http_response_rejected', LogLevel.warning),
      _ when rejected => ('http_response_rejected', LogLevel.warning),
      _ => ('http_response', LogLevel.verbose),
    };
    final uri = options.uri;
    if (level == LogLevel.verbose &&
        (_imageExtensions.contains(urlExtension(uri.path.toLowerCase())) ||
            (uri.host == 'www.google.com' && uri.path == '/s2/favicons'))) {
      return;
    }
    final runtimeHeader = response.headers['x-runtime'];
    final runtime = double.tryParse(runtimeHeader?.firstOrNull ?? '');
    final fields = [
      _requestDetails(options, elapsed),
      if (status != null) 'status=$status',
      if (runtime != null && runtime.isFinite && runtime >= 0)
        'server_runtime_ms=${(runtime * 1000).toStringAsFixed(0)}',
    ];
    logger.logEvent('Network', eventId, fields.join(' '), level: level);
  }
}

String _requestDetails(RequestOptions options, Duration elapsed) {
  final method = options.method.toUpperCase();
  return '${_httpMethods.contains(method) ? method : 'OTHER'} '
      '${redactLogUri(options.uri)} elapsed_ms=${elapsed.inMilliseconds}';
}
