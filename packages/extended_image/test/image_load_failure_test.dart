import 'dart:async';

import 'package:cache_manager/src/image_cache_manager_web.dart' as web;
import 'package:dio/dio.dart';
import 'package:extended_image/extended_image.dart';
import 'package:extended_image/src/cached_network_avif_image.dart';
import 'package:extended_image/src/dio_extended_image_provider.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final (cache, silent) in [
    (false, false),
    (true, false),
    (false, true),
  ]) {
    test(
      'retains HTTP status with cache $cache and silent strategy $silent',
      () async {
        final dio = Dio()
          ..interceptors.add(
            InterceptorsWrapper(
              onRequest: (options, handler) {
                handler.reject(
                  DioException.badResponse(
                    statusCode: 403,
                    requestOptions: options,
                    response: Response<void>(
                      requestOptions: options,
                      statusCode: 403,
                    ),
                  ),
                );
              },
            ),
          );
        addTearDown(() => dio.close(force: true));
        final provider = DioExtendedNetworkImageProvider(
          'https://images.test/denied.jpg',
          dio: dio,
          cache: cache,
          cacheManager: cache ? web.DefaultImageCacheManager() : null,
          fetchStrategy: FetchStrategyBuilder(silent: silent),
          printError: false,
        );

        await expectLater(
          _decode(provider),
          throwsA(
            isA<FetchFailure>().having((e) => e.httpStatusCode, 'status', 403),
          ),
        );
        expect(await provider.getNetworkImageData(), isNull);

        final avif = CustomCachedNetworkAvifImageProvider(
          'https://images.test/denied.avif',
          dio: dio,
          cacheManager: provider.cacheManager,
          fetchStrategy: provider.fetchStrategy,
        );
        await expectLater(
          avif.loadAvifSource(avif).bytes,
          throwsA(
            isA<FetchFailure>().having((e) => e.httpStatusCode, 'status', 403),
          ),
        );
      },
    );
  }

  test('keeps the empty response error', () async {
    final dio = Dio()
      ..interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            handler.resolve(Response<List<int>>(requestOptions: options));
          },
        ),
      );
    addTearDown(() => dio.close(force: true));
    final provider = DioExtendedNetworkImageProvider(
      'https://images.test/empty.jpg',
      dio: dio,
      printError: false,
    );

    await expectLater(
      _decode(provider),
      throwsA(
        isA<StateError>().having(
          (e) => e.message,
          'message',
          endsWith('Empty response'),
        ),
      ),
    );
  });

  test(
    'keeps uncached transport cancellation with a silent strategy',
    () async {
      final token = CancelToken();
      final requestStarted = Completer<void>();
      final dio = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) {
              unawaited(token.whenCancel.then(handler.reject));
              requestStarted.complete();
            },
          ),
        );
      addTearDown(() => dio.close(force: true));
      final provider = DioExtendedNetworkImageProvider(
        'https://images.test/sample.jpg',
        dio: dio,
        cancelToken: token,
        fetchStrategy: const FetchStrategyBuilder(silent: true),
        printError: false,
      );

      final checked = expectLater(
        _decode(provider),
        throwsA(
          isA<FetchFailure>().having(
            (e) => e.originalException,
            'cause',
            isA<DioException>().having(
              (e) => e.type,
              'type',
              DioExceptionType.cancel,
            ),
          ),
        ),
      );
      await requestStarted.future.timeout(const Duration(seconds: 5));
      token.cancel();
      await checked;
    },
  );

  for (final preCancelled in [true, false]) {
    final kind = preCancelled ? 'a pre-cancelled token' : 'a wrapped Dio error';
    testWidgets('uses cancelled state for $kind', (tester) async {
      final dio = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) {
              handler.reject(
                DioException(
                  requestOptions: options,
                  type: DioExceptionType.cancel,
                ),
              );
            },
          ),
        );
      addTearDown(() => dio.close(force: true));
      final controller = ExtendedImageController();
      final token = CancelToken();
      if (preCancelled) token.cancel();

      try {
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: ExtendedImage.network(
              'https://images.test/sample.jpg',
              dio: dio,
              cache: false,
              cancelToken: token,
              printError: false,
              controller: controller,
              placeholderWidget: const Text('Placeholder'),
              errorWidget: const Text('Failure'),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(controller.loadState.value, LoadState.cancelled);
        expect(find.text('Placeholder'), findsOneWidget);
        expect(find.text('Failure'), findsNothing);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        controller.dispose();
      }
    });
  }
}

Future<void> _decode(DioExtendedNetworkImageProvider provider) async {
  final completer = provider.loadImage(provider, (_, {getTargetSize}) {
    throw StateError('Unexpected decode');
  });
  final result = Completer<void>();
  final listener = ImageStreamListener(
    (info, _) {
      info.dispose();
      result.complete();
    },
    onError: result.completeError,
  );
  completer.addListener(listener);
  try {
    await result.future.timeout(const Duration(seconds: 5));
  } finally {
    completer.removeListener(listener);
  }
}
