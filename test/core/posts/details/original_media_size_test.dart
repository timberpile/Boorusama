import 'dart:async';
import 'dart:typed_data';

import 'package:booru_clients/gelbooru.dart';
import 'package:boorusama/boorus/gelbooru/posts/parser.dart';
import 'package:boorusama/core/boorus/booru/types.dart';
import 'package:boorusama/core/cache/persistent/providers.dart';
import 'package:boorusama/core/configs/config/types.dart';
import 'package:boorusama/core/configs/network/types.dart';
import 'package:boorusama/core/configs/manage/providers.dart';
import 'package:boorusama/core/images/providers.dart';
import 'package:boorusama/core/posts/details/src/widgets/progressive_post_image.dart';
import 'package:boorusama/core/posts/details/types.dart';
import 'package:boorusama/core/posts/details_parts/widgets.dart';
import 'package:boorusama/core/posts/listing/types.dart';
import 'package:boorusama/core/posts/post/src/data/original_media_size.dart';
import 'package:boorusama/core/posts/post/types.dart';
import 'package:cache_manager/cache_manager.dart';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:foundation/foundation.dart';

import '../../../support/fakes/memory_repositories.dart';
import 'progressive_image_test_utils.dart';

const _site = 'https://gelbooru.com';
const _profile = '11111111-1111-4111-8111-111111111111';
final _checksum = md5.convert(originalPng).toString();
String get _original => 'https://img3.gelbooru.com/images/ab/$_checksum.png';
String get _canonical => _original.replaceFirst('img3', 'img4');
const _sample = 'https://img4.gelbooru.com/samples/small.png';

final _config = BooruConfig.fromJson({
  ...BooruConfig.empty.toJson(),
  'id': _profile,
  'booruId': BooruType.gelbooru.id,
  'booruIdHint': BooruType.gelbooru.id,
  'url': _site,
});

Post _post({String? url, int id = 1, String? checksum}) =>
    gelbooruPostDtoToGelbooruPostNoMetadata(
      PostDto(
        id: id,
        fileUrl: url ?? _original,
        sampleUrl: _sample,
        previewUrl: _sample,
        md5: checksum ?? _checksum,
      ),
    ).copyWith(
      origin: PostOrigin.fromSource(
        booruType: BooruType.gelbooru,
        booruId: BooruType.gelbooru.id,
        source: _site,
        profileIdHint: _profile,
      ),
    );

CompletedMediaTransfer? _transfer(
  String request,
  String response, {
  int status = 200,
  int? length,
}) => CompletedMediaTransfer.fromResponse(
  Response<void>(
    requestOptions: RequestOptions(path: request),
    extra: {effectiveMediaUriKey: Uri.parse(response)},
    statusCode: status,
    headers: Headers.fromMap({
      'content-type': ['image/png'],
      'content-length': ['${length ?? originalPng.length}'],
    }),
  ),
  originalPng.length,
);

void main() {
  test('requires evidence tied to the exact original path and revision', () {
    final post = _post();
    final target = OriginalMediaTarget.fromPost(post, _config.auth)!;
    expect(target.sharedCache, isTrue);
    expect(
      target.sizeFromTransfer(_transfer(_original, _canonical)),
      originalPng.length,
    );
    expect(target.sizeFromTransfer(_transfer(_sample, _sample)), isNull);
    expect(target.sizeFromTransfer(_transfer(_original, _sample)), isNull);
    expect(
      target.sizeFromTransfer(
        _transfer(_original, 'https://unrelated.example/$_checksum.png'),
      ),
      isNull,
    );
    expect(
      target.sizeFromTransfer(_transfer(_original, _original, status: 206)),
      isNull,
    );
    expect(
      target.sizeFromTransfer(_transfer(_original, _original, length: 1)),
      isNull,
    );

    final changedUrl = OriginalMediaTarget.fromPost(
      _post(url: '$_original?revision=2'),
      _config.auth,
    )!;
    final changedId = OriginalMediaTarget.fromPost(
      _post(id: 2),
      _config.auth,
    )!;
    expect(changedUrl.key, isNot(target.key));
    expect(changedId.key, isNot(target.key));
    expect(
      changedUrl.sizeFromTransfer(_transfer(_original, _original)),
      isNull,
    );
  });

  test('API zero wins and inferred or overridden originals are ineligible', () {
    expect(
      OriginalMediaTarget.fromPost(
        _post().withDetailFacts(const PostDetailFacts(originalByteSize: 0)),
        _config.auth,
      ),
      isNull,
    );
    final inferred = gelbooruPostDtoToGelbooruPostNoMetadata(
      PostDto.fromJson({
        'id': 1,
        'directory': 'ab',
        'image': 'fallback.png',
      }, _site),
    ).copyWith(origin: _post().origin);
    expect(inferred.originalImageUrl, isNotEmpty);
    expect(OriginalMediaTarget.fromPost(inferred, _config.auth), isNull);

    final auth = BooruConfigAuth(
      booruId: BooruType.gelbooru.id,
      booruIdHint: BooruType.gelbooru.id,
      url: _site,
      apiKey: null,
      login: null,
      passHash: null,
      proxySettings: null,
      networkSettings: NetworkSettings(
        mediaHostOverrides: [
          MediaHostOverride(from: 'img3.gelbooru.com', to: 'mirror.example'),
        ],
      ),
    );
    expect(OriginalMediaTarget.fromPost(_post(), auth), isNull);
  });

  test('legacy bytes must match the source checksum', () async {
    final target = OriginalMediaTarget.fromPost(_post(), _config.auth)!;
    expect(await target.sizeFromResidentBytes(targetPng), isNull);
    expect(
      await target.sizeFromResidentBytes(originalPng),
      originalPng.length,
    );
  });

  test(
    'verified lengths reopen from app cache with profile isolation',
    () async {
      final post = _post(checksum: '');
      final first = OriginalMediaTarget.fromPost(post, _config.auth)!;
      final second = OriginalMediaTarget.fromPost(
        post,
        _config.auth,
        profileId: '22222222-2222-4222-8222-222222222222',
      )!;
      final store = MemoryPersistentCacheStore();
      ProviderContainer open() => ProviderContainer(
        overrides: [persistentCacheStoreProvider.overrideWithValue(store)],
      );
      final writer = open();
      await writer
          .read(originalMediaSizesProvider.notifier)
          .remember(first, 42);
      writer.dispose();

      final reader = open();
      addTearDown(reader.dispose);
      final sizes = reader.read(originalMediaSizesProvider);
      expect(sizes[first.key], 42);
      expect(sizes[second.key], isNull);
    },
  );

  test(
    'keeps verified sizes usable when persistent storage is absent',
    () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final target = OriginalMediaTarget.fromPost(_post(), _config.auth)!;

      await container
          .read(originalMediaSizesProvider.notifier)
          .remember(target, 42);

      expect(container.read(originalMediaSizesProvider)[target.key], 42);
    },
  );

  testWidgets('normal progressive viewing reports the encoded original once', (
    tester,
  ) async {
    final cache = TestImageCache({});
    final adapter = _ImageAdapter();
    final dio = Dio()..httpClientAdapter = adapter;
    addTearDown(dio.close);
    final target = OriginalMediaTarget.fromPost(_post(), _config.auth)!;
    final sizes = <int?>[];
    await tester.pumpWidget(
      testApp(
        RawProgressivePostImage(
          dio: dio,
          imageUrl: _canonical,
          lowerMedia: const GridThumbnailMedia(url: _sample, aspectRatio: 1),
          aspectRatio: 1,
          geometryAspectRatio: 1,
          cacheManager: cache,
          originalTarget: target,
          onOriginalBytes: (bytes, transfer) async {
            sizes.add(target.sizeFromTransfer(transfer));
            expect(bytes.lengthInBytes, originalPng.length);
          },
        ),
      ),
    );
    await tester.runAsync(() async {
      await pumpUntil(
        tester,
        () => adapter.requests.contains(_sample) && sizes.isNotEmpty,
        reason: 'progressive sample and original completed',
      );
    });
    expect(sizes, [originalPng.length]);
    expect(adapter.requests, unorderedEquals([_sample, _canonical]));
  });

  testWidgets('File Details responds to completed cache evidence only', (
    tester,
  ) async {
    final cache = _TransferCache();
    addTearDown(cache.close);
    final post = _post();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentReadOnlyBooruConfigProvider.overrideWithValue(_config),
          persistentCacheStoreProvider.overrideWithValue(
            MemoryPersistentCacheStore(),
          ),
          defaultImageCacheManagerProvider.overrideWithValue(cache),
        ],
        child: testApp(
          InheritedPost(
            presentationContext: PostPresentationContext.generic(post),
            child: FileDetailsSection(
              post: post,
              rating: post.rating,
              initialExpanded: true,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Size'), findsNothing);
    expect(cache.lookups, contains(_canonical));

    cache.publish(_sample, _transfer(_sample, _sample)!);
    await tester.pump();
    expect(find.text('Size'), findsNothing);

    cache.publish(_canonical, _transfer(_canonical, _canonical)!);
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(FileDetailsSection)),
    );
    final target = OriginalMediaTarget.fromPost(post, _config.auth)!;
    final result = await container.read(
      cachedOriginalMediaSizeProvider(target).future,
    );
    expect(result, originalPng.length);
    await tester.pumpAndSettle();
    expect(find.text('Size'), findsOneWidget);
    expect(
      find.text(Filesize.parse(originalPng.length, round: 1)),
      findsOneWidget,
    );
    expect(cache.byteReads, 0);
  });
}

final class _TransferCache extends TestImageCache
    implements ImageTransferCache {
  _TransferCache() : super({});
  final _events = StreamController<String>.broadcast();
  final _entries = <String, CompletedMediaTransfer>{};
  var byteReads = 0;
  final lookups = <String>[];

  void publish(String url, CompletedMediaTransfer transfer) {
    _entries[url] = transfer;
    _events.add(url);
  }

  @override
  Stream<String> get completedTransferKeys => _events.stream;

  @override
  Future<CompletedMediaTransfer?> getCompletedTransfer(String key) async {
    lookups.add(key);
    return _entries[key];
  }

  @override
  FutureOr<Uint8List?> getCachedFileBytes(String key, {Duration? maxAge}) {
    byteReads++;
    return super.getCachedFileBytes(key, maxAge: maxAge);
  }

  Future<void> close() => _events.close();
}

final class _ImageAdapter implements HttpClientAdapter {
  final requests = <String>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final url = options.uri.toString();
    requests.add(url);
    final bytes = url == _canonical ? originalPng : targetPng;
    return ResponseBody.fromBytes(
      bytes,
      200,
      headers: {
        'content-type': ['image/png'],
        'content-length': ['${bytes.length}'],
      },
    )..extra[effectiveMediaUriKey] = options.uri;
  }

  @override
  void close({bool force = false}) {}
}
