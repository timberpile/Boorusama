import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:booru_clients/gelbooru.dart';
import 'package:boorusama/boorus/gelbooru/posts/parser.dart';
import 'package:boorusama/boorus/gelbooru_v2/posts/parser.dart';
import 'package:boorusama/boorus/gelbooru_v2/posts/types.dart';
import 'package:boorusama/core/boorus/booru/types.dart';
import 'package:boorusama/core/bookmarks/types.dart';
import 'package:boorusama/core/content/content_access.dart';
import 'package:boorusama/core/content/content_access_provider.dart';
import 'package:boorusama/core/content/content_media_access.dart';
import 'package:boorusama/core/content/content_media_dio.dart';
import 'package:boorusama/core/developer_options/providers.dart';
import 'package:boorusama/core/http/client/providers.dart';
import 'package:boorusama/foundation/info/device_info.dart';
import 'package:kurumi/material.dart';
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
import '../listing/large_grid_gif_fixture.dart';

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
  test('undecodable originals cannot establish media size', () {
    final post = _post(url: _original.replaceFirst('/ab/', '/%FF/'));
    expect(OriginalMediaTarget.fromPost(post, _config.auth), isNull);
  });

  test(
    'undecodable bookmark paths preserve the URL without guessing format',
    () {
      const url = 'https://site.test/%FF.jpg';
      final bookmark = PostBookmark.empty.copyWith(originalUrl: url);
      expect(bookmark.originalUrl, url);
      expect(bookmark.format, isEmpty);
      expect(
        bookmark.copyWith(originalUrl: 'https://site.test/%C3%A9.gif').format,
        'gif',
      );
    },
  );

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

  test('API zero remains authoritative while missing type can be observed', () {
    final post = _post().withDetailFacts(
      const PostDetailFacts(originalByteSize: 0),
    );
    final target = OriginalMediaTarget.fromPost(post, _config.auth)!;
    expect(post.detailFacts.originalByteSize, 0);
    expect(target.canVerifyCachedContent, isTrue);
    expect(target.sizeFromTransfer(_transfer(_original, _canonical)), isNull);
  });

  test('unproven inferred and overridden originals are ineligible', () {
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

  for (final (source, engine) in [
    ('https://danbooru.donmai.us', BooruType.danbooru),
    ('https://rule34.xxx', BooruType.gelbooruV2),
  ]) {
    testWidgets('legacy $engine Bookmark after decoded original GIF', (
      tester,
    ) async {
      await tester.runAsync(() async {
        final directory = await Directory.systemTemp.createTemp(
          'original-facts-',
        );
        DefaultImageCacheManager openCache() => DefaultImageCacheManager(
          cacheRootPathProvider: () => directory.path,
        );
        var cache = openCache();
        final original = '$source/images/original.gif';
        final sample = '$source/samples/preview.png';
        final bytes = largeGridGif(minimumBytes: 500 * 1024);
        final adapter = _OriginalGifAdapter(original, bytes);
        final dio = Dio()..httpClientAdapter = adapter;
        final config = BooruConfig.fromJson({
          ..._config.toJson(),
          'booruId': engine.id,
          'booruIdHint': engine.id,
          'url': source,
        });
        final bookmark = PostBookmark(
          id: 1,
          booruId: engine.id,
          createdAt: DateTime.utc(2026),
          updatedAt: DateTime.utc(2026),
          thumbnailUrl: sample,
          sampleUrl: sample,
          originalUrl: original,
          sourceUrl: source,
          width: 1,
          height: 1,
          md5: '',
          tags: const {},
          realSourceUrl: null,
          format: 'gif',
          imageUrlResolver: const DefaultImageUrlResolver(),
          postId: 7,
          metadata: const {},
        );
        final result = const StoredPostCodec().decode(bookmark.snapshot);
        final post = (result as StoredPostDecodeSuccess).post;
        var decoded = Completer<void>();
        final viewer = ValueNotifier(true);
        Widget details(bool showViewer) => InheritedPost(
          key: ValueKey(showViewer),
          presentationContext: PostPresentationContext.generic(post),
          child: FileDetailsSection(
            post: post,
            rating: post.rating,
            initialExpanded: true,
          ),
        );
        Widget build() => ProviderScope(
          overrides: [
            currentReadOnlyBooruConfigProvider.overrideWithValue(config),
            persistentCacheStoreProvider.overrideWithValue(
              MemoryPersistentCacheStore(),
            ),
            defaultImageCacheManagerProvider.overrideWithValue(cache),
            automaticMediaLoadingEnabledProvider.overrideWithValue(true),
            dioForWidgetProvider.overrideWith((ref, _) => dio),
            httpHeadersProvider.overrideWith((ref, _) => const {}),
            deviceInfoProvider.overrideWithValue(DeviceInfo.empty()),
          ],
          child: testApp(
            ValueListenableBuilder(
              valueListenable: viewer,
              builder: (context, showViewer, _) => Column(
                children: [
                  if (showViewer)
                    SizedBox.square(
                      dimension: 70,
                      child: ProgressivePostImage(
                        mediaIdentity: post.id,
                        config: config.auth,
                        post: post,
                        imageUrl: original,
                        lowerMedia: GridThumbnailMedia(
                          url: sample,
                          aspectRatio: 1,
                        ),
                        aspectRatio: 1,
                        geometryAspectRatio: 1,
                        onImageSize: (size) {
                          if (size == const Size.square(1) &&
                              !decoded.isCompleted) {
                            decoded.complete();
                          }
                        },
                      ),
                    ),
                  details(showViewer),
                ],
              ),
            ),
          ),
        );
        try {
          expect(post.format, 'gif');
          expect(post.detailFacts.originalFormat, isNull);
          expect(post.detailFacts.originalByteSize, isNull);
          await tester.pumpWidget(build());
          await pumpUntil(tester, () async {
            return await cache.getCompletedTransfer(
                      cache.generateCacheKey(sample),
                    ) !=
                    null &&
                adapter.requests.contains(original);
          }, reason: 'preview committed and original pending');
          expect(find.text('Size'), findsNothing);
          expect(find.text('gif'), findsNothing);
          adapter.release.complete();
          await pumpUntil(
            tester,
            () => decoded.isCompleted,
            reason: 'decoded original',
          );
          final transfer = await cache.getCompletedTransfer(
            cache.generateCacheKey(original),
          );
          expect(transfer?.byteLength, bytes.length);
          expect(transfer?.requestDigest, mediaUriDigest(Uri.parse(original)));
          final target = OriginalMediaTarget.fromPost(
            post,
            config.auth,
            profileId: config.id,
          )!;
          final sampleTransfer = await cache.getCompletedTransfer(
            cache.generateCacheKey(sample),
          );
          expect(
            target.factsFromDecodedImage(targetPng, sampleTransfer),
            isNull,
          );
          expect(target.factsFromDecodedImage(bytes, null), isNull);
          expect(
            target.factsFromDecodedImage(Uint8List(bytes.length), transfer),
            isNull,
          );
          await tester.pump();
          expect(find.text('Size'), findsOneWidget);
          expect(find.text('gif'), findsOneWidget);
          expect(
            find.text(Filesize.parse(bytes.length, round: 1)),
            findsOneWidget,
          );
          viewer.value = false;
          await tester.pump();
          expect(find.text('Size'), findsOneWidget);
          expect(find.text('gif'), findsOneWidget);
          expect(adapter.requests, unorderedEquals([sample, original]));

          await tester.pumpWidget(const SizedBox());
          PaintingBinding.instance.imageCache.clear();
          PaintingBinding.instance.imageCache.clearLiveImages();
          await cache.dispose();
          cache = openCache();
          adapter.requests.clear();
          decoded = Completer<void>();
          viewer.value = true;
          await tester.pumpWidget(build());
          await pumpUntil(
            tester,
            () => decoded.isCompleted,
            reason: 'cold cached Original decode',
          );
          await tester.pumpAndSettle();
          expect(adapter.requests, isEmpty);
          expect(find.text('Size'), findsNothing);
          expect(find.text('gif'), findsNothing);
          expect(tester.takeException(), isNull);
        } finally {
          if (!adapter.release.isCompleted) adapter.release.complete();
          await tester.pumpWidget(const SizedBox());
          viewer.dispose();
          dio.close(force: true);
          await cache.dispose();
          await directory.delete(recursive: true);
        }
      });
    });
  }

  for (final (caseName, checksumMatches, receiptMode, expectFacts) in [
    ('verified original', true, 'original', true),
    ('checksum mismatch', false, 'original', false),
    ('preview receipt', true, 'preview', false),
    ('unknown format and wrong MIME', true, 'wrong MIME', false),
    ('no receipt', true, 'none', false),
    ('revoked access', true, 'original', false),
    ('known format and checksum only', true, 'none', true),
    ('native Rule34 exact original', true, 'original', true),
    ('native Rule34 exact original without receipt', true, 'none', true),
    ('native Rule34 noncanonical basename', true, 'none', false),
    ('native Rule34 noncanonical dotted basename', true, 'none', false),
    ('native Rule34 checksum mismatch', false, 'original', false),
    ('native Rule34 other host', true, 'original', false),
    ('known format and wrong MIME', true, 'wrong MIME', true),
    (
      'known format and wrong MIME with checksum mismatch',
      false,
      'wrong MIME',
      false,
    ),
    ('known format and wrong MIME sample only', true, 'wrong MIME', false),
    ('known format and checksum mismatch', false, 'none', false),
    ('known format and malformed checksum', false, 'none', false),
    ('known format and sample only', true, 'none', false),
    ('known format and revoked access', true, 'none', false),
  ]) {
    testWidgets('cold Gelbooru Details with $caseName', (tester) async {
      await tester.runAsync(() async {
        final directory = await Directory.systemTemp.createTemp(
          'cold-original-facts-',
        );
        DefaultImageCacheManager openCache() => DefaultImageCacheManager(
          cacheRootPathProvider: () => directory.path,
        );
        var cache = openCache();
        _GatedOriginalCache? gated;
        final bytes = largeGridGif(minimumBytes: 500 * 1024);
        final rule34 = caseName.startsWith('native Rule34');
        final knownFormat = rule34 || caseName.startsWith('known format');
        final config = rule34
            ? BooruConfig.fromJson({
                ..._config.toJson(),
                'booruId': BooruType.gelbooruV2.id,
                'booruIdHint': BooruType.gelbooruV2.id,
                'url': 'https://rule34.xxx',
              })
            : _config;
        final sampleOnly = caseName.endsWith('sample only');
        final checksum = caseName.endsWith('malformed checksum')
            ? 'malformed'
            : md5.convert(checksumMatches ? bytes : targetPng).toString();
        final rule34Host = caseName.endsWith('other host')
            ? 'media.example'
            : 'api-cdn.rule34.xxx';
        final noncanonical = caseName.contains('noncanonical');
        final sizeChecked = noncanonical ? Completer<void>() : null;
        final rule34Basename = switch (caseName) {
          'native Rule34 noncanonical basename' => 'different-name',
          'native Rule34 noncanonical dotted basename' => '$checksum.alias',
          _ => checksum,
        };
        final rule34Original =
            'https://$rule34Host/images/ab/$rule34Basename.gif';
        const rule34Preview =
            'https://api-cdn.rule34.xxx/thumbnails/preview.jpg';
        final sample = rule34 ? rule34Preview : _sample;
        final post = rule34
            ? gelbooruV2PostDtoToGelbooruPostNoMetadata(
                PostV2Dto.fromJson({
                  'id': 42,
                  'file_url': rule34Original,
                  'sample_url': rule34Original,
                  'preview_url': rule34Preview,
                  'hash': checksum,
                }, config.url),
                const GelbooruV2ImageUrlResolver(),
              ).copyWith(
                origin: PostOrigin.fromSource(
                  booruType: BooruType.gelbooruV2,
                  booruId: BooruType.gelbooruV2.id,
                  source: config.url,
                ),
              )
            : gelbooruPostDtoToGelbooruPostNoMetadata(
                PostDto.fromJson({
                  'id': 42,
                  'image': '$checksum.gif',
                  if (knownFormat)
                    'file_url':
                        'https://img3.gelbooru.com/images/ab/$checksum.gif',
                  'directory': 'ab',
                  'hash': checksum,
                  'sample_url': _sample,
                  'preview_url': _sample,
                }, 'https://img3.gelbooru.com'),
              ).copyWith(origin: _post().origin);
        final original = rule34
            ? post.originalImageUrl
            : post.originalImageUrl.replaceFirst('img3', 'img4');
        final adapter = _OriginalGifAdapter(original, bytes)
          ..release.complete();
        final dio = Dio()..httpClientAdapter = adapter;
        final decoded = Completer<void>();
        final access = ContentAccessContext.profile(
          config: config,
          authEpoch: 1,
          policyEpoch: 1,
        );
        final actor = StateProvider<ContentAccessContext?>((ref) => access);
        try {
          expect(post.detailFacts.originalFormat, knownFormat ? 'gif' : null);
          expect(post.detailFacts.originalByteSize, isNull);
          expect(post.md5, checksum);
          if (rule34) {
            expect(original, post.sampleImageUrl);
            expect(original, isNot(post.thumbnailImageUrl));
          } else {
            expect(original, isNot(post.originalImageUrl));
          }
          await cache.saveFile(
            cache.generateCacheKey(sample),
            sampleOnly ? bytes : targetPng,
          );
          final key = cache.generateCacheKey(original);
          final write = await cache.beginFileWrite(key);
          if (receiptMode != 'none') {
            final served = receiptMode == 'preview' ? sample : original;
            final transfer = CompletedMediaTransfer.fromResponse(
              Response<void>(
                requestOptions: RequestOptions(path: original),
                extra: {effectiveMediaUriKey: Uri.parse(served)},
                statusCode: 200,
                headers: Headers.fromMap({
                  'content-type': [
                    receiptMode == 'wrong MIME' ? 'image/png' : 'image/gif',
                  ],
                  'content-length': ['${bytes.length}'],
                }),
              ),
              bytes.length,
            )!;
            (write as ImageTransferWrite).recordCompletedTransfer(transfer);
          }
          await write.saveBytes(bytes);
          await cache.dispose();
          if (caseName.endsWith('revoked access')) {
            gated = _GatedOriginalCache(
              root: directory.path,
              originalKey: key,
            );
          }
          cache = gated ?? openCache();
          if (receiptMode == 'none') {
            expect(await cache.getCompletedTransfer(key), isNull);
          } else if (receiptMode == 'wrong MIME') {
            final receipt = await cache.getCompletedTransfer(key);
            expect(receipt?.contentType, 'image/png');
            expect(receipt?.byteLength, bytes.length);
            final digest = mediaUriDigest(Uri.parse(original));
            expect(receipt?.requestDigest, digest);
            expect(receipt?.responseDigest, digest);
          }
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                currentReadOnlyBooruConfigProvider.overrideWithValue(config),
                currentContentAccessKeyProvider.overrideWithValue(access.key),
                contentAccessContextProvider.overrideWith(
                  (ref, _) => ref.watch(actor),
                ),
                contentPostVisibilityProvider.overrideWith(
                  (ref, _) => const AsyncData(true),
                ),
                contentMediaDioProvider.overrideWith((ref, _) => dio),
                persistentCacheStoreProvider.overrideWithValue(
                  MemoryPersistentCacheStore(),
                ),
                if (sizeChecked != null)
                  originalMediaSizesProvider.overrideWith(
                    () => _ObservedOriginalMediaSizes(sizeChecked),
                  ),
                defaultImageCacheManagerProvider.overrideWithValue(cache),
                automaticMediaLoadingEnabledProvider.overrideWithValue(true),
                dioForWidgetProvider.overrideWith((ref, _) => dio),
                httpHeadersProvider.overrideWith((ref, _) => const {}),
                deviceInfoProvider.overrideWithValue(DeviceInfo.empty()),
              ],
              child: testApp(
                InheritedPost(
                  presentationContext: PostPresentationContext.generic(post),
                  child: Column(
                    children: [
                      SizedBox.square(
                        dimension: 70,
                        child: ProgressivePostImage(
                          mediaIdentity: post.id,
                          config: config.auth,
                          post: post,
                          imageUrl: sampleOnly ? sample : original,
                          lowerMedia: GridThumbnailMedia(
                            url: sampleOnly ? '' : sample,
                            aspectRatio: 1,
                          ),
                          aspectRatio: 1,
                          geometryAspectRatio: 1,
                          onImageSize: (size) {
                            if (size == const Size.square(1) &&
                                !decoded.isCompleted) {
                              decoded.complete();
                            }
                          },
                        ),
                      ),
                      FileDetailsSection(
                        post: post,
                        rating: post.rating,
                        initialExpanded: true,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
          expect(find.text('Size'), findsNothing);
          final container = ProviderScope.containerOf(
            tester.element(find.byType(FileDetailsSection)),
          );
          if (gated case final held?) {
            await pumpUntil(
              tester,
              () => held.started.isCompleted,
              reason: 'generation paired before access revocation',
            );
            container.read(actor.notifier).state = null;
            await tester.pump();
            held.release.complete();
            await held.finished.future;
            await tester.pumpAndSettle();
            expect(decoded.isCompleted, isFalse);
            expect(container.read(decodedOriginalImageFactsProvider), isEmpty);
            expect(container.read(originalMediaSizesProvider), isEmpty);
          } else {
            await pumpUntil(
              tester,
              () => decoded.isCompleted,
              reason: 'cold cached original decoded',
            );
          }
          if (sizeChecked != null) {
            await pumpUntil(
              tester,
              () => sizeChecked.isCompleted,
              reason: 'byte-only Size recovery finished',
            );
          }
          if (expectFacts) {
            await pumpUntil(
              tester,
              () => find.text('Size').evaluate().isNotEmpty,
              reason: 'exact Details facts after the cached original decodes',
            );
            final target = OriginalMediaTarget.fromPost(
              post,
              config.auth,
              profileId: config.id,
            )!;
            if (knownFormat) {
              expect(
                container.read(originalMediaSizesProvider)[target.key],
                bytes.length,
              );
              expect(
                container.read(decodedOriginalImageFactsProvider),
                isEmpty,
              );
            } else {
              expect(
                container.read(decodedOriginalImageFactsProvider)[(
                  target: target.key,
                  access: access.key,
                )],
                (format: 'gif', byteLength: bytes.length),
              );
            }
            expect(
              find.text(Filesize.parse(bytes.length, round: 1)),
              findsOneWidget,
            );
          } else {
            await tester.pumpAndSettle();
          }
          expect(
            find.text('gif'),
            knownFormat || expectFacts ? findsOneWidget : findsNothing,
          );
          expect(
            find.text('Size'),
            expectFacts ? findsOneWidget : findsNothing,
          );
          expect(adapter.requests, isEmpty);
          expect(tester.takeException(), isNull);
        } finally {
          if (gated case final held? when !held.release.isCompleted) {
            held.release.complete();
          }
          await tester.pumpWidget(const SizedBox());
          PaintingBinding.instance.imageCache.clear();
          PaintingBinding.instance.imageCache.clearLiveImages();
          dio.close(force: true);
          await cache.dispose();
          await directory.delete(recursive: true);
        }
      });
    });
  }

  testWidgets('File Details does not promote a receipt without decoded bytes', (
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

    cache.publish(_sample, _transfer(_sample, _sample)!);
    await tester.pump();
    expect(find.text('Size'), findsNothing);

    cache.publish(_canonical, _transfer(_canonical, _canonical)!);
    await tester.pumpAndSettle();
    expect(find.text('Size'), findsNothing);
    expect(cache.lookups, isEmpty);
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

final class _OriginalGifAdapter implements HttpClientAdapter {
  _OriginalGifAdapter(this.original, this.bytes);

  final String original;
  final Uint8List bytes;
  final release = Completer<void>();
  final requests = <String>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final url = options.uri.toString();
    requests.add(url);
    final isOriginal = url == original;
    if (isOriginal) await release.future;
    final data = isOriginal ? bytes : targetPng;
    return ResponseBody.fromBytes(
      data,
      200,
      headers: {
        'content-type': [isOriginal ? 'image/gif' : 'image/png'],
        'content-length': ['${data.length}'],
      },
    )..extra[effectiveMediaUriKey] = options.uri;
  }

  @override
  void close({bool force = false}) {}
}

final class _ObservedOriginalMediaSizes extends OriginalMediaSizes {
  _ObservedOriginalMediaSizes(this.checked);

  final Completer<void> checked;

  @override
  Future<void> remember(OriginalMediaTarget target, int? byteLength) async {
    await super.remember(target, byteLength);
    if (!checked.isCompleted) checked.complete();
  }
}

final class _GatedOriginalCache extends DefaultImageCacheManager {
  _GatedOriginalCache({required String root, required this.originalKey})
    : super(cacheRootPathProvider: () => root);

  final String originalKey;
  final started = Completer<void>();
  final release = Completer<void>();
  final finished = Completer<void>();

  @override
  Future<CachedImageRead?> readCachedImage(
    String key, {
    Duration? maxAge,
  }) async {
    final result = await super.readCachedImage(key, maxAge: maxAge);
    if (key == originalKey && !started.isCompleted) {
      started.complete();
      await release.future;
      finished.complete();
    }
    return result;
  }
}
