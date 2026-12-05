import 'dart:async';

import 'package:dio/dio.dart';
import 'package:http_parser/http_parser.dart';

import 'fetch_strategy.dart';

/// Set [throwOnSilentFailure] to retain a terminal [FetchFailure] when the
/// strategy would otherwise turn it into a null response.
Future<Response<T>?> tryGetResponse<T>(
  Uri uri, {
  required Dio dio,
  CancelToken? cancelToken,
  FetchStrategyBuilder? fetchStrategy,
  bool throwOnSilentFailure = false,
  void Function(int count, int total)? onReceiveProgress,
  Options? options,
}) async {
  if (cancelToken?.isCancelled ?? false) {
    throw DioException(
      requestOptions: RequestOptions(path: uri.toString()),
      type: DioExceptionType.cancel,
    );
  }
  final stopwatch = Stopwatch()..start();
  final builder = fetchStrategy ?? _defaultFetchStrategy;
  final strategy = builder.build(
    wait: (delay) => _waitForRetry(delay, cancelToken),
  );
  var instructions = await strategy(uri, null);
  _debugCheckInstructions(instructions);
  var attemptCount = 0;
  FetchFailure? lastFailure;

  final effectiveOptions = options ?? Options();

  while (!instructions.shouldGiveUp) {
    attemptCount++;
    if (cancelToken?.isCancelled ?? false) {
      throw DioException(
        requestOptions: RequestOptions(path: uri.toString()),
        type: DioExceptionType.cancel,
      );
    }
    try {
      final response = await dio.getUri<T>(
        instructions.uri,
        cancelToken: cancelToken,
        options: effectiveOptions.copyWith(
          receiveTimeout: instructions.timeout,
          validateStatus: (status) => status == 200,
        ),
        onReceiveProgress: onReceiveProgress,
      );

      if (response.data == null) {
        return null;
      }

      return response;
    } catch (error) {
      lastFailure = error is FetchFailure
          ? error
          : FetchFailure(
              totalDuration: stopwatch.elapsed,
              attemptCount: attemptCount,
              originalException: error,
              httpStatusCode: error is DioException
                  ? error.response?.statusCode
                  : null,
              uri: instructions.uri,
              retryAfter: error is DioException
                  ? retryAfterFromHeaders(error.response?.headers)
                  : null,
            );
      instructions = await strategy(instructions.uri, lastFailure);
      _debugCheckInstructions(instructions);
    }
  }
  final silent = instructions.silent ?? false;

  if ((!silent || throwOnSilentFailure) && lastFailure != null) {
    throw lastFailure;
  } else {
    return null;
  }
}

Future<void> _waitForRetry(Duration delay, CancelToken? cancellation) async {
  if (cancellation == null) return Future<void>.delayed(delay);
  if (cancellation.isCancelled) throw cancellation.cancelError!;
  final completed = Completer<void>();
  final timer = Timer(delay, completed.complete);
  unawaited(
    cancellation.whenCancel.then((error) {
      if (!completed.isCompleted) completed.completeError(error);
    }),
  );
  try {
    await completed.future;
  } finally {
    timer.cancel();
  }
}

const _defaultFetchStrategy = FetchStrategyBuilder(
  initialPauseBetweenRetries: Duration(milliseconds: 500),
);

void _debugCheckInstructions(FetchInstructions? instructions) {
  // ignore: prefer_asserts_with_message
  assert(() {
    if (instructions == null) {
      throw StateError(
        'FetchInstructions must not be null. Check your fetch strategy.',
      );
    }
    return true;
  }());
}

/// Parses Retry-After seconds or an HTTP date; invalid or absent values return null.
Duration? retryAfterFromHeaders(Headers? headers) {
  final values = headers?['retry-after'];
  if (values == null || values.length != 1) return null;
  final value = values.single.trim();
  if (RegExp(r'^\d+$').hasMatch(value)) {
    final seconds = int.tryParse(value);
    return seconds == null ? null : Duration(seconds: seconds);
  }
  try {
    final delay = parseHttpDate(value).difference(DateTime.now().toUtc());
    return delay.isNegative ? Duration.zero : delay;
  } on FormatException {
    return null;
  }
}
