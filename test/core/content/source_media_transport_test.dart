import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:boorusama/core/boorus/booru/types.dart';
import 'package:boorusama/core/configs/config/types.dart';
import 'package:boorusama/core/content/content_access.dart';
import 'package:boorusama/core/content/content_access_provider.dart';
import 'package:boorusama/core/content/content_media_dio.dart';
import 'package:boorusama/core/http/client/coordination.dart';
import 'package:boorusama/core/http/client/providers.dart';
import 'package:boorusama/core/http/client/src/data/source_media_http_adapter.dart';
import 'package:boorusama/core/posts/shares/src/share_media_preparation.dart';
import 'package:cache_manager/cache_manager.dart';
import 'package:dio/dio.dart';
import 'package:extended_image/src/image_fetcher.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:retriable/retriable.dart';

void main() {
  late _Delegate delegate;
  late SourceMediaHttpClientAdapter adapter;
  late Dio dio;
  var current = true;
  setUp(() {
    current = true;
    delegate = _Delegate();
    adapter = SourceMediaHttpClientAdapter(
      delegate: delegate,
      source: Uri.parse('https://source.test/app'),
      current: () => current,
    );
    dio = Dio(
      BaseOptions(
        headers: {
          'Authorization': 'secret',
          'Cookie': 'secret',
          'Hydrus-Client-API-Access-Key': 'secret',
          'Referer': 'https://source.test/private?q=secret',
        },
      ),
    )..httpClientAdapter = adapter;
  });
  Future<Response<ResponseBody>> get(
    String url, {
    Map<String, String>? headers,
    int? maxRedirects,
  }) => dio.get<ResponseBody>(
    url,
    options: Options(
      responseType: ResponseType.stream,
      headers: headers,
      maxRedirects: maxRedirects,
      extra: const {'boorusama.request.media': true},
    ),
  );
  Future<void> consume(Response<ResponseBody> response) =>
      response.data!.stream.drain<void>();

  for (final declared in [true, false]) {
    for (final revoke in [true, false]) {
      for (final share in [true, false]) {
        test(
          '${share ? 'Share download' : 'image bytes'}: declared=$declared invalidate=$revoke',
          () async {
            const url = 'https://source.test/app/a.png';
            final config = BooruConfig.fromJson({
              ...BooruConfig.empty.toJson(),
              'id': '11111111-1111-4111-8111-111111111111',
              'booruId': BooruType.hydrus.id,
              'booruIdHint': BooruType.hydrus.id,
              'url': 'https://source.test/app/',
            });
            final access = ContentAccessContext.profile(
              config: config,
              authEpoch: 1,
              policyEpoch: 1,
            );
            final coordinator = ApiRequestCoordinator();
            addTearDown(coordinator.dispose);
            final source = Dio()..httpClientAdapter = delegate;
            coordinateApiDio(source, coordinator, imageSource: access.baseUrl);
            addTearDown(() => source.close(force: true));
            final container = ProviderContainer(
              overrides: [
                contentAccessContextProvider(access.key)
                    .overrideWithValue(access),
                dioForWidgetProvider(config.auth).overrideWithValue(source),
              ],
            );
            addTearDown(container.dispose);
            final provider = contentMediaDioProvider(access.key);
            final media = container.listen(provider, (_, _) {}).read();
            final root = Directory.systemTemp.createTempSync('scoped-media-');
            addTearDown(() => root.deleteSync(recursive: true));
            final cache = DefaultImageCacheManager(
              cacheRootPathProvider: () => root.path,
            );
            addTearDown(cache.dispose);
            final key = cache.generateCacheKey(url);
            final png = img.encodePng(img.Image(width: 1, height: 1));
            // A complete, independently valid prefix must not be admitted either.
            final validPrefix = revoke && share;
            final split = validPrefix ? png.length : 1;
            final length = validPrefix ? png.length + 1 : png.length;
            var releases = 0;
            final body = StreamController<Uint8List>(
              onCancel: () => releases++,
            );
            delegate.stream = body.stream;
            if (declared) delegate.length = length;
            final first = Completer<void>();
            void progress() {
              if (!first.isCompleted) first.complete();
            }

            Uint8List? published;
            Future<void>? saved;
            final operation = share
                ? ShareMediaPreparation(
                    rootPath: root.path,
                    dio: media,
                    cachedBytes: (_) async => null,
                    imageCacheManager: cache,
                  ).prepare(
                    url: url,
                    kind: ShareMediaKind.original,
                    fallbackExtension: 'png',
                    headers: const {},
                    onProgress: (_) => progress(),
                  )
                : ImageFetcher.fetchImageBytes(
                    url: url,
                    dio: media,
                    printError: false,
                    onReceiveProgress: (_, _) => progress(),
                    onBytes: (bytes, _) {
                      published = bytes;
                      saved = cache.saveFile(key, bytes);
                    },
                  );
            final outcome = operation.then<Object>(
              (value) => value,
              onError: (Object error) => error,
            );
            body.add(png.sublist(0, split));
            await first.future;
            if (revoke) {
              container.invalidate(provider);
              await container.pump();
              expect(container.read(provider), isNot(same(media)));
            }
            body.add(validPrefix ? Uint8List(1) : png.sublist(split));
            await body.close();
            final result = await outcome;
            await saved;
            expect(releases, 1);
            expect(delegate.closed, isFalse);
            if (revoke) {
              expect(published, isNull);
              expect(await cache.getCachedFileBytes(key), isNull);
              expect(
                root
                    .listSync(recursive: true)
                    .whereType<File>()
                    .where(
                      (entry) =>
                          entry.path.endsWith('.partial') ||
                          entry.path.contains('boorusama-share'),
                    ),
                isEmpty,
              );
              if (share) {
                expect(
                  result,
                  isA<ShareMediaException>().having(
                    (e) => e.failure,
                    'failure',
                    ShareMediaFailure.cancelled,
                  ),
                );
              } else {
                expect(
                  result,
                  isA<FetchFailure>().having(
                    (e) => e.originalException,
                    'cause',
                    isA<DioException>().having(
                      (e) => e.type,
                      'type',
                      DioExceptionType.cancel,
                    ),
                  ),
                );
              }
            } else {
              expect(await cache.getCachedFileBytes(key), png);
              if (share) {
                final lease = result as ShareMediaLease;
                expect(File(lease.path).readAsBytesSync(), png);
                await lease.release();
                expect(File(lease.path).existsSync(), isFalse);
              } else {
                expect(result, png);
                expect(published, png);
              }
            }
          },
        );
      }
    }
  }

  test('revocation beats a concurrent abort before headers', () async {
    final gate = delegate.gate = Completer<void>();
    final result = expectLater(
      get('https://source.test/app/a'),
      throwsA(
        isA<DioException>().having(
          (e) => e.type,
          'type',
          DioExceptionType.cancel,
        ),
      ),
    );
    await delegate.started.future;
    gate.completeError(StateError('transport abort'));
    adapter.close();
    await result;
    expect(delegate.closed, isFalse);
  });

  for (final end in ['abort', 'eof', 'dispose', 'failure', 'cleanup error']) {
    test('guard ends once on $end while waiting for more data', () async {
      var releases = 0;
      final body = StreamController<Uint8List>(
        sync: true,
        onCancel: () {
          releases++;
          if (end == 'cleanup error') {
            return Future<void>.error(StateError('abort during cleanup'));
          }
          return Future<void>.value();
        },
      );
      delegate.stream = body.stream;
      final response = await adapter.fetch(
        RequestOptions(
          path: 'https://source.test/app/a',
          extra: const {apiMediaRequestKey: true},
        ),
        null,
        null,
      );
      final first = Completer<void>();
      final done = Completer<void>();
      final errors = <Object>[];
      final sub = response.stream.listen(
        (_) => first.complete(),
        onError: errors.add,
        onDone: done.complete,
      );
      body.add(Uint8List(1));
      await first.future;
      final failure = StateError('transport');
      if (end == 'dispose') {
        await sub.cancel();
        adapter.close();
        expect(done.isCompleted, isFalse);
        expect(errors, isEmpty);
      } else {
        if (end != 'failure') adapter.close();
        if (end == 'eof') {
          unawaited(body.close());
        } else if (end != 'cleanup error') {
          body.addError(failure);
        }
        await done.future;
        if (end == 'failure') {
          expect(errors.single, same(failure));
        } else {
          expect(
            errors.single,
            isA<DioException>().having(
              (e) => e.type,
              'type',
              DioExceptionType.cancel,
            ),
          );
        }
      }
      await body.close();
      expect(releases, 1);
      expect(delegate.closed, isFalse);
    });
  }

  test(
    'same installation retains credentials; foreign and sibling paths filter',
    () async {
      await consume(await get('https://source.test/app/image?q=1'));
      expect(delegate.requests.last.headers['Authorization'], 'secret');
      await consume(await get('https://source.test/app/image?path=%2Fvalue'));
      expect(delegate.requests.last.headers['Authorization'], 'secret');
      expect(delegate.requests.last.followRedirects, isFalse);
      for (final url in [
        'https://source.test/app/%2e%2e/other/image',
        'https://source.test/app%2fother/image',
        'https://source.test/app%5cother/image',
      ]) {
        await consume(await get(url));
        expect(
          delegate.requests.last.headers.keys.map((e) => e.toLowerCase()),
          isNot(contains('authorization')),
        );
      }
      await consume(await get('https://source.test/other/image'));
      expect(
        delegate.requests.last.headers.keys.map((e) => e.toLowerCase()),
        isNot(contains('cookie')),
      );
      expect(
        delegate.requests.last.headers.keys.map((e) => e.toLowerCase()),
        isNot(contains('hydrus-client-api-access-key')),
      );
      expect(
        delegate.requests.last.headers.keys.map((e) => e.toLowerCase()),
        isNot(contains('referer')),
      );
      await consume(
        await get(
          'https://foreign.test/image',
          headers: {'Referer': 'https://source.test/'},
        ),
      );
      expect(delegate.requests.last.headers['Referer'], 'https://source.test/');
      expect(
        delegate.requests.last.headers.keys.map((e) => e.toLowerCase()),
        isNot(contains('authorization')),
      );
    },
  );

  test('Browse streams check each hop after account interceptors', () async {
    dio.httpClientAdapter = delegate;
    coordinateApiDio(dio, ApiRequestCoordinator(), imageSource: adapter.source);
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          options.headers['Cookie'] = 'session=late';
          handler.next(options);
        },
      ),
    );
    delegate.locations.addAll(['/app/%FF.mp4', '/app/back.mp4']);
    await consume(await get('https://source.test/app/video.mp4'));
    expect(delegate.requests.first.headers['Cookie'], 'session=late');
    expect(delegate.requests.first.headers['Authorization'], 'secret');
    expect(delegate.requests, hasLength(3));
    for (final request in delegate.requests.skip(1)) {
      expect(request.followRedirects, isFalse);
      expect(request.headers['Cookie'], isNull);
      expect(request.headers['Authorization'], isNull);
    }
  });

  test(
    'malformed first stream hop cannot restore credentials on return',
    () async {
      dio.httpClientAdapter = delegate;
      coordinateApiDio(
        dio,
        ApiRequestCoordinator(),
        imageSource: adapter.source,
      );
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            options.headers['Cookie'] = 'session=late';
            handler.next(options);
          },
        ),
      );
      delegate.locations.add('%C3%A9.mp4');
      await consume(await get('https://source.test/app/%FF.mp4'));
      expect(delegate.requests.map((request) => request.uri.path), [
        '/app/%FF.mp4',
        '/app/%C3%A9.mp4',
      ]);
      for (final request in delegate.requests) {
        expect(request.followRedirects, isFalse);
        expect(request.headers['Cookie'], isNull);
        expect(request.headers['Authorization'], isNull);
        expect(request.headers['Hydrus-Client-API-Access-Key'], isNull);
      }
    },
  );

  test('non-following marked streams also filter the first hop', () async {
    dio.httpClientAdapter = delegate;
    coordinateApiDio(dio, ApiRequestCoordinator(), imageSource: adapter.source);
    await consume(
      await dio.get<ResponseBody>(
        'https://source.test/other/file',
        options: Options(
          responseType: ResponseType.stream,
          followRedirects: false,
          extra: const {'boorusama.request.media': true},
        ),
      ),
    );
    expect(delegate.requests.single.headers['Cookie'], isNull);
  });

  test('malformed same-host redirects lose source headers', () async {
    delegate.locations.add('/app/%FF.jpg');
    await consume(await get('https://source.test/app/%E2%98%83.jpg'));
    expect(delegate.requests, hasLength(2));
    expect(delegate.requests.first.headers['Authorization'], 'secret');
    final redirected = delegate.requests.last;
    expect(redirected.uri.path, '/app/%FF.jpg');
    final names = redirected.headers.keys.map((key) => key.toLowerCase());
    expect(names, isNot(contains('authorization')));
    expect(names, isNot(contains('cookie')));
    expect(names, isNot(contains('hydrus-client-api-access-key')));
    expect(names, isNot(contains('referer')));
  });

  test('redirects strip secrets, preserve target query and reject downgrade and loops', () async {
    delegate.locations.add('https://foreign.test/image?visible=1');
    await consume(await get('https://source.test/app/image'));
    expect(delegate.requests.last.uri.query, 'visible=1');
    expect(
      delegate.requests.last.headers.keys.map((e) => e.toLowerCase()),
      isNot(contains('authorization')),
    );
    delegate.locations.add('http://foreign.test/image');
    final before = delegate.requests.length;
    await expectLater(
      get('https://source.test/app/image'),
      throwsA(isA<DioException>()),
    );
    expect(delegate.requests.length, before + 1);
    delegate.locations.addAll(['/app/a', '/app/b']);
    await expectLater(
      get('https://source.test/app/image', maxRedirects: 1),
      throwsA(isA<DioException>()),
    );
  });

  test(
    'cancelled Browse redirects stop and a retry is checked again',
    () async {
      final coordinator = ApiRequestCoordinator();
      final client = Dio()..httpClientAdapter = delegate;
      coordinateApiDio(
        client,
        coordinator,
        imageSource: Uri.parse('https://source.test/app'),
      );
      addTearDown(coordinator.dispose);
      addTearDown(() => client.close(force: true));
      Future<Response<List<int>>> load([CancelToken? token]) =>
          client.get<List<int>>(
            'https://source.test/app/image',
            cancelToken: token,
            options: Options(
              responseType: ResponseType.bytes,
              extra: const {apiMediaRequestKey: true},
              headers: const {'Authorization': 'fixture'},
            ),
          );

      final gate = delegate.gate = Completer<void>();
      delegate.locations.add('/app/%FF.jpg');
      final token = CancelToken();
      final cancelled = expectLater(
        load(token),
        throwsA(
          isA<DioException>().having(
            (e) => e.type,
            'type',
            DioExceptionType.cancel,
          ),
        ),
      );
      await delegate.started.future;
      token.cancel();
      await cancelled;
      gate.complete();
      await Future<void>.delayed(Duration.zero);
      expect(delegate.requests, hasLength(1));

      delegate.locations.add('/app/%FF.jpg');
      expect((await load()).data, [1]);
      expect(delegate.requests, hasLength(3));
      expect(delegate.requests[1].headers['Authorization'], 'fixture');
      expect(delegate.requests.last.uri.path, '/app/%FF.jpg');
      expect(delegate.requests.last.headers['Authorization'], isNull);
    },
  );

  test(
    'stale and closed adapter reject headers and stream data, retain delegate',
    () async {
      final stream = StreamController<Uint8List>();
      delegate.stream = stream.stream;
      final response = await get('https://source.test/app/image');
      final reading = response.data!.stream.toList();
      current = false;
      stream.add(Uint8List.fromList([1]));
      await expectLater(reading, throwsA(anything));
      await stream.close();
      current = true;
      delegate.started = Completer<void>();
      final gate = delegate.gate = Completer<void>();
      final pending = get('https://source.test/app/image');
      final error = expectLater(pending, throwsA(isA<DioException>()));
      await delegate.started.future;
      adapter.close();
      await error;
      gate.complete();
      expect(delegate.closed, isFalse);
    },
  );
}

class _Delegate implements HttpClientAdapter {
  final requests = <RequestOptions>[];
  final locations = <String>[];
  var started = Completer<void>();
  Completer<void>? gate;
  Stream<Uint8List>? stream;
  int? length;
  var closed = false;
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    if (!started.isCompleted) started.complete();
    if (gate != null) await gate!.future;
    if (locations.isNotEmpty) {
      return ResponseBody(
        const Stream.empty(),
        302,
        headers: {
          'location': [locations.removeAt(0)],
        },
      );
    }
    return ResponseBody(
      stream ?? Stream.value(Uint8List.fromList([1])),
      200,
      headers: {
        if (length != null) 'content-length': ['$length'],
      },
    );
  }

  @override
  void close({bool force = false}) => closed = true;
}
