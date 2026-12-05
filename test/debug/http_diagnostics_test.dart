import 'dart:async';
import 'dart:typed_data';

import 'package:boorusama/core/debug/data.dart';
import 'package:boorusama/core/http/client/src/coordination/api_request_coordinator.dart';
import 'package:boorusama/core/http/client/src/coordination/api_request_context.dart';
import 'package:boorusama/core/http/client/src/coordination/coordinated_dio.dart';
import 'package:boorusama/core/http/client/src/interceptors/dio_logger_interceptor.dart';
import 'package:boorusama/foundation/loggers.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'correct severity and safe details for accepted and rejected statuses',
    () async {
      final logger = AppLogger(initialLevel: LogLevel.debug);
      final dio = Dio()..interceptors.add(LoggingInterceptor(logger: logger));
      addTearDown(dio.close);
      var status = 200;
      dio.httpClientAdapter = _Adapter(
        (_) => ResponseBody.fromString(
          'PRIVATE_BODY',
          status,
          headers: {
            'set-cookie': ['SECRET_COOKIE'],
            'x-runtime': ['0.12'],
          },
        ),
      );
      const uri = 'https://example.com/PRIVATE_PATH?tags=PRIVATE_QUERY';
      await dio.get<String>(
        uri,
        options: Options(responseType: ResponseType.plain),
      );
      status = 403;
      await expectLater(dio.get<String>(uri), throwsA(isA<DioException>()));
      status = 503;
      await dio.get<String>(
        uri,
        options: Options(
          responseType: ResponseType.plain,
          validateStatus: (_) => true,
        ),
      );
      expect(logger.logs.map((log) => log.level), [
        LogLevel.verbose,
        LogLevel.warning,
        LogLevel.error,
      ]);
      expect(logger.dump(), contains('[http_response_rejected]'));
      expect(logger.dump(), contains('status=503'));
      expect(logger.dump(), contains('server_runtime_ms=120'));
      expect(logger.dump(), isNot(contains('PRIVATE')));
      expect(logger.dump(), isNot(contains('SECRET')));
    },
  );

  test(
    'skips cancellation and deferral while classifying a transport failure',
    () async {
      final logger = AppLogger();
      final dio = Dio()..interceptors.add(LoggingInterceptor(logger: logger));
      addTearDown(dio.close);
      var type = DioExceptionType.cancel;
      Object? cause;
      dio.httpClientAdapter = _Adapter((options) {
        throw DioException(
          requestOptions: options,
          type: type,
          error: cause,
          message: 'SECRET',
        );
      });
      Future<void> run() => expectLater(
        dio.get<String>('https://example.com/SECRET'),
        throwsA(isA<DioException>()),
      );
      await run();
      type = DioExceptionType.unknown;
      cause = const ApiRequestDeferredException(ApiWaitReason.concurrency);
      await run();
      expect(logger.logs, isEmpty);
      type = DioExceptionType.connectionTimeout;
      cause = null;
      await run();
      expect(logger.logs.single.level, LogLevel.error);
      expect(logger.logs.single.eventId, 'http_transport_failed');
      expect(logger.dump(), contains('connectionTimeout'));
      expect(logger.dump(), isNot(contains('SECRET')));
    },
  );

  test('logs media failures without logging routine image responses', () async {
    final logger = AppLogger(initialLevel: LogLevel.debug);
    final dio = Dio()..interceptors.add(LoggingInterceptor(logger: logger));
    addTearDown(dio.close);
    var status = 200;
    dio.httpClientAdapter = _Adapter(
      (_) => ResponseBody.fromString('', status),
    );
    const url = 'https://example.com/PRIVATE_IMAGE.jpg?token=PRIVATE_TOKEN';
    await dio.get<String>(url);
    expect(logger.logs, isEmpty);

    status = 503;
    await expectLater(dio.get<String>(url), throwsA(isA<DioException>()));
    status = 403;
    await dio.get<String>(
      url,
      options: Options(validateStatus: (_) => true),
    );
    expect(logger.logs.map((log) => log.level), [
      LogLevel.error,
      LogLevel.warning,
    ]);
    expect(
      logger.logs.map((log) => log.eventId),
      everyElement('http_response_rejected'),
    );
    expect(logger.dump(), isNot(contains('PRIVATE')));
  });

  test('a rejected redirect is diagnosed as an HTTP response', () async {
    final logger = AppLogger();
    final dio = Dio()..interceptors.add(LoggingInterceptor(logger: logger));
    addTearDown(dio.close);
    dio.httpClientAdapter = _Adapter(
      (_) => ResponseBody.fromString(
        '',
        302,
        headers: {
          'location': ['https://example.com/PRIVATE_REDIRECT'],
        },
      ),
    );
    await expectLater(
      dio.get<String>(
        'https://example.com',
        options: Options(followRedirects: false),
      ),
      throwsA(isA<DioException>()),
    );
    expect(logger.logs.single.eventId, 'http_response_rejected');
    expect(logger.logs.single.level, LogLevel.warning);
    expect(logger.logs.single.message, contains('status=302'));
    expect(logger.dump(), isNot(contains('PRIVATE_REDIRECT')));
  });

  test(
    'a malformed JSON response is distinguished from a transport failure',
    () async {
      final logger = AppLogger();
      final dio = Dio()..interceptors.add(LoggingInterceptor(logger: logger));
      addTearDown(dio.close);
      dio.httpClientAdapter = _Adapter(
        (_) => ResponseBody.fromString(
          'PRIVATE_INVALID_JSON',
          200,
          headers: {
            'content-type': ['application/json'],
          },
        ),
      );
      await expectLater(
        dio.get<Object>('https://example.com'),
        throwsA(isA<DioException>()),
      );
      expect(logger.logs.single.eventId, 'http_response_decode_failed');
      expect(logger.logs.single.level, LogLevel.error);
      expect(logger.dump(), isNot(contains('PRIVATE_INVALID_JSON')));
    },
  );

  test(
    'coordinated Pixiv requests classify rate limits in HTTP 200 responses',
    () async {
      final logger = AppLogger();
      final coordinator = ApiRequestCoordinator();
      final dio = Dio()..interceptors.add(LoggingInterceptor(logger: logger));
      addTearDown(dio.close);
      dio.httpClientAdapter = _Adapter(
        (_) => ResponseBody.fromString(
          '{"error":{"message":"rate limit PRIVATE_SERVER_MESSAGE"}}',
          200,
          headers: {
            'content-type': ['application/json'],
            'retry-after': ['60'],
          },
        ),
      );
      coordinateApiDio(dio, coordinator);
      await expectLater(
        runWithApiRequestContext(
          const ApiRequestContext(allowCooldownRetry: false),
          () => dio.get<Object>('https://app-api.pixiv.net/PRIVATE_PATH'),
        ),
        throwsA(
          isA<DioException>().having(
            (e) => e.error,
            'cause',
            isA<ApiCooldownException>(),
          ),
        ),
      );
      expect(logger.logs.single.eventId, 'http_rate_limited');
      expect(logger.logs.single.level, LogLevel.warning);
      expect(logger.logs.single.message, contains('status=200'));
      expect(logger.dump(), isNot(contains('PRIVATE')));
    },
  );

  test('concurrent attempts at the same URL keep independent timing', () async {
    final logger = AppLogger(initialLevel: LogLevel.debug);
    final dio = Dio()..interceptors.add(LoggingInterceptor(logger: logger));
    addTearDown(dio.close);
    final responses = [Completer<ResponseBody>(), Completer<ResponseBody>()];
    final started = [Completer<void>(), Completer<void>()];
    dio.httpClientAdapter = _Adapter((options) {
      final index = options.extra['index'] as int;
      started[index].complete();
      return responses[index].future;
    });
    Future<Response<String>> request(int index) => dio.get<String>(
      'https://example.com/same',
      options: Options(
        responseType: ResponseType.plain,
        extra: {'index': index},
      ),
    );
    final first = request(0);
    final second = request(1);
    await Future.wait(started.map((s) => s.future));
    responses[1].complete(ResponseBody.fromString('second', 202));
    await second;
    responses[0].complete(ResponseBody.fromString('first', 200));
    await first;
    expect(logger.logs, hasLength(2));
    expect(logger.logs.first.message, matches(r'elapsed_ms=\d+ status=202'));
    expect(logger.logs.last.message, matches(r'elapsed_ms=\d+ status=200'));
  });

  test(
    'a recovered request records the failed attempt and successful retry once',
    () async {
      final logger = AppLogger(initialLevel: LogLevel.debug);
      final dio = Dio()..interceptors.add(LoggingInterceptor(logger: logger));
      addTearDown(dio.close);
      dio.interceptors.add(
        InterceptorsWrapper(
          onError: (error, handler) async {
            if (error.requestOptions.extra['retry'] == true) {
              handler.next(error);
              return;
            }
            error.requestOptions.extra['retry'] = true;
            handler.resolve(await dio.fetch<String>(error.requestOptions));
          },
        ),
      );
      dio.httpClientAdapter = _Adapter(
        (options) => ResponseBody.fromString(
          'response',
          options.extra['retry'] == true ? 200 : 403,
        ),
      );
      await dio.get<String>(
        'https://example.com/path',
        options: Options(responseType: ResponseType.plain),
      );
      expect(logger.logs.map((entry) => entry.eventId), [
        'http_response_rejected',
        'http_response',
      ]);
    },
  );
}

class _Adapter implements HttpClientAdapter {
  const _Adapter(this.response);

  final FutureOr<ResponseBody> Function(RequestOptions) response;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async => response(options);

  @override
  void close({bool force = false}) {}
}
