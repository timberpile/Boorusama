import 'package:boorusama/core/blacklists/providers.dart';
import 'package:boorusama/core/content/content_access_provider.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:i18n/i18n.dart';

import 'dart:ui' as ui;

import 'package:boorusama/core/bookmarks/src/widgets/bookmark_seen_filter.dart';

import 'dart:async';
import 'dart:io';

import 'package:booru_clients/danbooru.dart' as danbooru_api;
import 'package:booru_clients/gelbooru.dart' as gelbooru_api;
import 'package:boorusama/boorus/danbooru/posts/post/src/converter.dart';
import 'package:boorusama/boorus/gelbooru/common/grid_thumbnail_url.dart';
import 'package:boorusama/boorus/gelbooru/posts/parser.dart';
import 'package:boorusama/boorus/gelbooru/posts/types.dart';
import 'package:boorusama/boorus/gelbooru_v2/posts/parser.dart';
import 'package:boorusama/boorus/gelbooru_v2/posts/types.dart';
import 'package:cache_manager/cache_manager.dart';
import 'package:dio/dio.dart';
import 'package:boorusama/core/images/booru_image.dart';
import 'package:boorusama/core/images/image_candidate_picker.dart';
import 'package:extended_image/extended_image.dart';
import 'package:boorusama/core/images/types.dart';
import 'package:boorusama/core/images/providers.dart';
import 'package:boorusama/core/http/client/providers.dart';
import 'package:boorusama/foundation/info/device_info.dart';

import '../../../support/fakes/test_post.dart';
import '../details/progressive_image_test_utils.dart'
    show
        DrainingImageCacheManager,
        lowerPng,
        pumpUntil,
        targetPng,
        waitForPixel;
import 'grid_gif_handoff_test_utils.dart';
import 'large_grid_gif_fixture.dart';

import 'package:boorusama/core/posts/listing/src/providers/cached_grid_gif.dart';

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:boorusama/core/configs/gesture/types.dart';
import 'package:boorusama/core/boorus/engine/types.dart';
import 'package:boorusama/core/selection/ordered_selection_controller.dart';
import 'package:boorusama/core/selection/selection_input.dart';
// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/gestures.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';
import 'package:selection_mode/selection_mode.dart';

// Project imports:
import 'package:boorusama/boorus/danbooru/posts/favorites/widgets.dart';
import 'package:boorusama/boorus/danbooru/posts/listing/widgets.dart';
import 'package:boorusama/boorus/danbooru/posts/listing/types.dart';
import 'package:boorusama/boorus/danbooru/posts/post/types.dart';
import 'package:boorusama/core/boorus/booru/types.dart';
import 'package:boorusama/core/boorus/engine/providers.dart';
import 'package:boorusama/core/configs/config/types.dart';
import 'package:boorusama/core/configs/manage/providers.dart';
import 'package:boorusama/core/content/groups/group_source_provider.dart';
import 'package:boorusama/core/content/groups/group_members_provider.dart';
import 'package:boorusama/core/content/types.dart';
import 'package:boorusama/core/posts/details/src/providers/media_group_provider.dart';
import 'package:boorusama/core/posts/details/src/widgets/group_media_timeline.dart';
import 'package:boorusama/core/posts/details/src/types/viewer_entry.dart';
import 'package:boorusama/core/developer_options/providers.dart';
import 'package:boorusama/core/posts/listing/providers.dart';
import 'package:boorusama/core/posts/listing/types.dart';
import 'package:boorusama/core/posts/listing/widgets.dart';
import 'package:boorusama/core/posts/favorites/providers.dart';
import 'package:boorusama/core/posts/post/types.dart';
import 'package:boorusama/core/posts/post/widgets.dart';
import 'package:boorusama/core/posts/rating/types.dart';
import 'package:boorusama/core/posts/sources/types.dart';
import 'package:boorusama/core/settings/providers.dart';
import 'package:boorusama/core/settings/types.dart';
import 'package:boorusama/core/themes/colors/types.dart';

void main() {
  final binding = GridDecodeBinding();
  for (final grouping in [false, true]) {
    for (final (familyEvidence, parentId) in [
      (false, null),
      (true, null),
      (false, 10),
      (false, 0),
    ]) {
      testWidgets(
        'raw Related badge follows grouping=$grouping, evidence=$familyEvidence, parent=$parentId',
        (tester) async {
          final post = _post(
            hasParentOrChildren: familyEvidence,
            parentId: parentId,
          );
          await tester.pumpWidget(
            _TestApp(
              groupRelatedPosts: grouping,
              child: PostGridItem(
                post: post,
                index: 0,
                useHero: false,
                multiSelectEnabled: false,
                config: _config.auth,
                onTap: (_) {},
                presentation: const GenericPostPresentation(),
                quickActionButton: const SizedBox.shrink(),
                imageBuilder: (_) => const SizedBox.expand(),
              ),
            ),
          );
          expect(
            find.byIcon(Symbols.photo_library),
            !grouping && (familyEvidence || (parentId ?? 0) > 0)
                ? findsOneWidget
                : findsNothing,
          );
          expect(tester.takeException(), isNull);
        },
      );
    }
  }
  for (final layout in [ImageListType.classic, ImageListType.standard]) {
    testWidgets(
      'received marker uses the tile corner in $layout without moving selection controls',
      (tester) async {
        final recorder = ui.PictureRecorder();
        Canvas(recorder).drawColor(Colors.blue, BlendMode.src);
        final picture = recorder.endRecording();
        final portrait = (await tester.runAsync(
          () => picture.toImage(25, 100),
        ))!;
        picture.dispose();
        final selection = SelectionModeController();
        addTearDown(selection.dispose);
        var taps = 0;
        await tester.pumpWidget(
          _TestApp(
            selection: selection,
            mediaOverrides: [
              imageListingSettingsProvider.overrideWithValue(
                Settings.defaultSettings.listing.copyWith(
                  imageListType: layout,
                ),
              ),
            ],
            child: Center(
              child: SizedBox.square(
                key: const ValueKey('received-cell'),
                dimension: 160,
                child: ListenableBuilder(
                  listenable: selection,
                  builder: (context, _) => BooruLocalization(
                    child: BookmarkSeenIndicator(
                      unseen: true,
                      selecting: selection.isActive,
                      child: PostGridItem(
                        post: TestPost(id: 42, width: 25),
                        index: 0,
                        useHero: false,
                        multiSelectEnabled: selection.isActive,
                        config: _config.auth,
                        additions: PostGridItemAdditions.empty,
                        quickActionButton: const SizedBox.shrink(),
                        onTap: (_) => taps++,
                        imageBuilder: (_) => RawImage(
                          key: const ValueKey('portrait-image'),
                          width: 160,
                          height: 160,
                          image: portrait,
                          fit: BoxFit.contain,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        final bounds = tester.getRect(
          find.byKey(const ValueKey('received-cell')),
        );
        final dot = tester.getRect(
          find.byKey(const ValueKey('bookmark-unseen-dot')),
        );
        expect(dot.right, closeTo(bounds.right - 6, .001));
        expect(dot.top, closeTo(bounds.top + 6, .001));
        expect(dot.width, 14);
        await tester.tapAt(dot.center);
        expect(taps, 1);
        selection.enable(initialSelected: [0]);
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('bookmark-unseen-dot')), findsNothing);
        expect(find.byIcon(Icons.zoom_in), findsOneWidget);
        expect(
          tester.getRect(find.byKey(const ValueKey('received-cell'))),
          bounds,
        );
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        portrait.dispose();
      },
    );
  }

  for (final layout in ImageListType.values) {
    testWidgets(
      'decoded thumbnail probes preserve $layout sizing and request ownership',
      (
        tester,
      ) async {
        await tester.runAsync(() async {
          final directory = await Directory.systemTemp.createTemp(
            'grid-probes-',
          );
          final cache = DrainingImageCacheManager(
            cacheRootPathProvider: () => directory.path,
          );
          final adapter = _RecordingGridImageAdapter();
          final dio = Dio()..httpClientAdapter = adapter;
          try {
            await tester.pumpWidget(
              _TestApp(
                automaticMediaLoading: true,
                thumbnailGenerator: const _CandidateGenerator(),
                mediaOverrides: [
                  defaultImageCacheManagerProvider.overrideWithValue(cache),
                  dioForWidgetProvider.overrideWith((ref, config) => dio),
                  mediaOverrideDioProvider.overrideWith((ref, config) => dio),
                  httpHeadersProvider.overrideWith((ref, config) => const {}),
                  deviceInfoProvider.overrideWithValue(DeviceInfo.empty()),
                  imageListingSettingsProvider.overrideWithValue(
                    Settings.defaultSettings.listing.copyWith(
                      imageListType: layout,
                    ),
                  ),
                ],
                child: Center(
                  child: SizedBox.square(
                    dimension: 160,
                    child: PostGridItem(
                      post: TestPost(id: 42),
                      index: 0,
                      useHero: false,
                      multiSelectEnabled: true,
                      config: _config.auth,
                      onTap: (_) {},
                      additions: PostGridItemAdditions.empty,
                    ),
                  ),
                ),
              ),
            );
            final winner = find.descendant(
              of: find.byType(ImageCandidatePicker),
              matching: find.byType(ExtendedImage),
            );
            await pumpUntil(
              tester,
              () =>
                  winner.evaluate().isNotEmpty &&
                  find
                      .descendant(
                        of: find.byType(ImageCandidatePicker),
                        matching: find.byType(BooruRawImage),
                      )
                      .evaluate()
                      .isEmpty,
              reason: 'decoded production thumbnail winner',
            );
            await tester.pump();
            expect(
              adapter.requests.where((url) => url.endsWith('.jpg')),
              hasLength(1),
            );
            expect(
              adapter.requests.where((url) => url.endsWith('.jpeg')),
              hasLength(1),
            );
            // Real transport/cache/decoding may cross the primary deadline on
            // a loaded host. Dedicated picker tests control that clock; this
            // production-grid check verifies ownership and eventual sizing.
            for (final extension in ['/image.png', '.webp', '.avif']) {
              expect(
                adapter.requests.where((url) => url.endsWith(extension)),
                hasLength(lessThanOrEqualTo(1)),
              );
            }
            expect(
              adapter.requests.where((url) => url.endsWith('/thumbnail.png')),
              hasLength(1),
            );
            final size = tester.getSize(winner);
            expect(size.width, 160);
            expect(
              size.height,
              closeTo(layout == ImageListType.masonry ? 160 / 1.5 : 160, 0.01),
            );
            expect(tester.takeException(), isNull);
          } finally {
            await tester.pumpWidget(const SizedBox.shrink());
            PaintingBinding.instance.imageCache.clear();
            PaintingBinding.instance.imageCache.clearLiveImages();
            await cache.drain();
            dio.close(force: true);
            await directory.delete(recursive: true);
          }
        });
      },
    );
  }

  for (final mode in [
    'cache',
    'animated thumbnail',
    'decode error',
    'replacement',
    'network',
    'network error',
  ]) {
    testWidgets('GIF poster handoff paints every phase: $mode', (tester) async {
      await tester.runAsync(() async {
        const original = 'https://grid-transition.test/original.gif';
        final animatedThumbnail = mode == 'animated thumbnail';
        final thumbnail = animatedThumbnail
            ? 'https://grid-transition.test/animated-thumbnail.gif'
            : 'https://grid-transition.test/poster.png';
        final directory = await Directory.systemTemp.createTemp('gif-handoff-');
        final cache = HeldGridReadCache(() => directory.path, original);
        final network = mode.startsWith('network');
        final bytes = largeGridGif(
          frameCount: 2,
          distinctFrames: true,
          minimumBytes: network ? 0 : maxAutoplayGridGifBytes + 256,
        )..setAll(13, [255, 255, 0, 0, 255, 0]);
        final adapter = _RecordingGridImageAdapter(gif: network ? bytes : null);
        final dio = Dio()..httpClientAdapter = adapter;
        const boundary = ValueKey('gif-handoff-pixels');
        final codecGate = GridCodecGate(
          bytes.length,
          fail: mode.endsWith('error'),
        );
        binding.codecGate = codecGate;
        try {
          final thumbnailBytes = animatedThumbnail
              ? (largeGridGif(
                  frameCount: 2,
                  minimumBytes: 0,
                  distinctFrames: true,
                )..setAll(13, [255, 0, 0, 0, 0, 255]))
              : lowerPng;
          await cache.saveFile(
            cache.generateCacheKey(thumbnail),
            thumbnailBytes,
          );
          if (network) {
            cache.releaseRead.complete();
          } else {
            await cache.saveFile(cache.generateCacheKey(original), bytes);
          }
          final post = TestPost(
            id: 42,
            thumbnailImageUrl: thumbnail,
            sampleImageUrl: original,
            originalImageUrl: original,
            fileSize: network ? bytes.length : 0,
            format: 'gif',
          );
          final displayed = ValueNotifier<Post>(post);
          addTearDown(displayed.dispose);
          String? viewerThumbnail;
          await tester.pumpWidget(
            _TestApp(
              automaticMediaLoading: true,
              thumbnailGenerator: const DefaultGridThumbnailUrlGenerator(),
              thumbnailSettings: const GridThumbnailSettings(
                imageQuality: ImageQuality.highest,
                animatedPostsDefaultState: AnimatedPostsDefaultState.autoplay,
                gridSize: GridSize.normal,
              ),
              mediaOverrides: [
                defaultImageCacheManagerProvider.overrideWithValue(cache),
                dioForWidgetProvider.overrideWith((ref, _) => dio),
                mediaOverrideDioProvider.overrideWith((ref, _) => dio),
                httpHeadersProvider.overrideWith((ref, _) => const {}),
                deviceInfoProvider.overrideWithValue(DeviceInfo.empty()),
              ],
              child: Center(
                child: RepaintBoundary(
                  key: boundary,
                  child: SizedBox.square(
                    dimension: 160,
                    child: ValueListenableBuilder(
                      valueListenable: displayed,
                      builder: (_, post, _) => PostGridItem(
                        post: post,
                        index: 0,
                        useHero: false,
                        multiSelectEnabled: false,
                        config: _config.auth,
                        onTap: (media) => viewerThumbnail = media.url,
                        additions: PostGridItemAdditions.empty,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          final grid = find.byType(PostGridItem);
          await waitForPixel(tester, [255, 0, 0, 255], within: grid);
          if (animatedThumbnail) {
            await waitForPixel(tester, [0, 0, 255, 255], within: grid);
          } else {
            expect(await _gridCenterPixel(tester, boundary), [255, 0, 0, 255]);
          }
          if (!network) cache.releaseRead.complete();
          await pumpUntil(
            tester,
            () => codecGate.started,
            reason: 'GIF playback decoder callback held after admission',
          );
          if (animatedThumbnail) {
            await tester.pump(const Duration(milliseconds: 16));
            expect(
              find.byWidgetPredicate(
                (widget) =>
                    widget is ExtendedImage && widget.image is MemoryImage,
                skipOffstage: false,
              ),
              findsOneWidget,
            );
            expect(
              find.byWidgetPredicate(
                (widget) =>
                    widget is BooruRawImage &&
                    widget.imageUrl == thumbnail &&
                    widget.cachedImageBytes == null,
                skipOffstage: false,
              ),
              findsNothing,
              reason: 'the animated thumbnail must leave before original playback starts',
            );
          } else {
            for (var phase = 0; phase < 3; phase++) {
              await tester.pump(const Duration(milliseconds: 16));
              expect(
                await _gridCenterPixel(tester, boundary),
                [255, 0, 0, 255],
                reason:
                    'the same poster must paint while the GIF decode is held',
              );
            }
          }
          if (!network) {
            tester
                .widget<SliverPostGridImageGridItem>(
                  find.byType(SliverPostGridImageGridItem),
                )
                .onTap
                ?.call();
            expect(viewerThumbnail, thumbnail);
            await cache.clearCache(cache.generateCacheKey(original));
          }
          if (mode == 'replacement') {
            const replacement = 'https://grid-transition.test/replacement.png';
            await cache.saveFile(
              cache.generateCacheKey(replacement),
              targetPng,
            );
            displayed.value = TestPost(
              id: 43,
              thumbnailImageUrl: replacement,
              sampleImageUrl: replacement,
            );
            await tester.pump();
            await waitForPixel(tester, [0, 0, 255, 255], within: grid);
          }
          codecGate.release.complete();
          if (mode == 'replacement' || mode.endsWith('error')) {
            await pumpUntil(
              tester,
              () => codecGate.finished,
              reason: 'released playback decode callback',
            );
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 150));
            expect(
              await _gridCenterPixel(tester, boundary),
              mode == 'replacement' ? [0, 0, 255, 255] : [255, 0, 0, 255],
            );
          } else {
            await pumpUntil(
              tester,
              () async => listEquals(
                await _gridCenterPixel(tester, boundary),
                [255, 255, 0, 255],
              ),
              reason: 'painted yellow first GIF frame',
            );
            await pumpUntil(
              tester,
              () async => listEquals(
                await _gridCenterPixel(tester, boundary),
                [0, 255, 0, 255],
              ),
              reason: 'painted green next GIF frame',
            );
            if (!network) {
              tester
                  .widget<SliverPostGridImageGridItem>(
                    find.byType(SliverPostGridImageGridItem),
                  )
                  .onTap
                  ?.call();
              expect(viewerThumbnail, thumbnail);
            }
          }
          expect(adapter.requests, network ? [original] : isEmpty);
        } finally {
          if (!codecGate.release.isCompleted) codecGate.release.complete();
          if (!cache.releaseRead.isCompleted) cache.releaseRead.complete();
          binding.codecGate = null;
          await tester.pumpWidget(const SizedBox());
          dio.close(force: true);
          await cache.drain();
          await cache.dispose();
          await directory.delete(recursive: true);
        }
      });
      expect(tester.takeException(), isNull);
    });
  }

  for (final (label, knownSize, danbooru, cacheState) in [
    for (final (label, knownSize, danbooru) in [
      ('large original', true, false),
      ('unknown-size original', false, false),
      ('unknown-size Danbooru sample', false, true),
    ])
      for (final cacheState in ['valid', 'missing', 'partial', 'invalid'])
        (label, knownSize, danbooru, cacheState),
  ]) {
    for (final autoplay in [false, true]) {
      testWidgets(
        '$label GIF grid uses owned cache bytes: $cacheState / autoplay=$autoplay',
        (tester) async {
          await tester.runAsync(() async {
            final directory = await Directory.systemTemp.createTemp(
              'grid-cached-gif-',
            );
            final cache = DrainingImageCacheManager(
              cacheRootPathProvider: () => directory.path,
            );
            final adapter = _RecordingGridImageAdapter();
            final dio = Dio()..httpClientAdapter = adapter;
            final revisit = cacheState == 'valid' && autoplay;
            if (revisit) {
              tester.view.devicePixelRatio = 1;
              tester.view.physicalSize = danbooru
                  ? const Size(1024, 768)
                  : const Size(320, 640);
              tester.platformDispatcher.textScaleFactorTestValue = knownSize
                  ? 2
                  : 1;
              addTearDown(tester.view.reset);
              addTearDown(
                tester.platformDispatcher.clearTextScaleFactorTestValue,
              );
            }
            final bytes = largeGridGif(
              frameCount: revisit ? 6 : 2,
              distinctFrames: revisit,
            );
            const original = 'https://grid-cache.test/original.gif';
            const thumbnail = 'https://grid-cache.test/thumb.png';
            const sample = 'https://grid-cache.test/sample.gif';
            final selected = danbooru ? sample : original;
            await cache.saveFile(cache.generateCacheKey(thumbnail), lowerPng);
            ImageCacheWriteSession? partial;
            switch (cacheState) {
              case 'valid':
                await cache.saveFile(cache.generateCacheKey(selected), bytes);
              case 'missing':
                if (danbooru) {
                  // Only the original is available for a cache-only fallback.
                  await cache.saveFile(cache.generateCacheKey(original), bytes);
                }
              case 'invalid':
                await cache.saveFile(
                  cache.generateCacheKey(selected),
                  Uint8List(bytes.length),
                );
              case 'partial':
                partial = await cache.beginFileWrite(
                  cache.generateCacheKey(selected),
                );
                await File(partial.stagedPath)
                    .writeAsBytes(bytes.sublist(0, 100));
            }
            final fileSize = knownSize
                ? bytes.length
                : danbooru
                ? -1
                : 0;
            final post = TestPost(
              id: 42,
              booruData: danbooru
                  ? _danbooruData
                  : const EmptyPostData(typeKey: 'test'),
              thumbnailImageUrl: thumbnail,
              sampleImageUrl: selected,
              originalImageUrl: original,
              format: 'gif',
              fileSize: fileSize,
            );
            try {
              await tester.pumpWidget(
                _TestApp(
                  automaticMediaLoading: true,
                  thumbnailGenerator: danbooru
                      ? const DanbooruGridThumbnailUrlGenerator()
                      : const DefaultGridThumbnailUrlGenerator(),
                  thumbnailSettings: GridThumbnailSettings(
                    imageQuality: ImageQuality.highest,
                    animatedPostsDefaultState: autoplay
                        ? AnimatedPostsDefaultState.autoplay
                        : AnimatedPostsDefaultState.static,
                    gridSize: GridSize.normal,
                  ),
                  mediaOverrides: [
                    defaultImageCacheManagerProvider.overrideWithValue(cache),
                    dioForWidgetProvider.overrideWith((ref, config) => dio),
                    mediaOverrideDioProvider.overrideWith(
                      (ref, config) => dio,
                    ),
                    httpHeadersProvider.overrideWith(
                      (ref, config) => const {},
                    ),
                    deviceInfoProvider.overrideWithValue(DeviceInfo.empty()),
                  ],
                  child: Center(
                    child: SizedBox.square(
                      dimension: 160,
                      child: PostGridItem(
                        post: post,
                        index: 0,
                        useHero: false,
                        multiSelectEnabled: true,
                        config: _config.auth,
                        onTap: (_) {},
                        additions: PostGridItemAdditions.empty,
                      ),
                    ),
                  ),
                ),
              );
              final originalFallback = danbooru && cacheState == 'missing';
              final shouldAnimate =
                  autoplay && (cacheState == 'valid' || originalFallback);
              final container = ProviderScope.containerOf(
                tester.element(find.byType(PostGridItem)),
              );
              final request = (
                manager: cache as ImageCacheManager,
                access: null,
                url: selected,
                originalSize: knownSize ? bytes.length : null,
              );
              expect(
                container.exists(cachedGridGifProvider(request)),
                autoplay,
              );
              if (autoplay) {
                await container.read(cachedGridGifProvider(request).future);
                await tester.pump();
              }

              await pumpUntil(tester, () {
                final raw = tester.widgetList<BooruRawImage>(
                  find.byType(BooruRawImage),
                );
                if (raw.isEmpty) return false;
                return shouldAnimate
                    ? raw.single.cachedImageBytes != null
                    : raw.single.cachedImageBytes == null;
              }, reason: 'real grid cached GIF selection');
              // Observe the real future to completion, including negative probes.
              await tester.pumpAndSettle();
              final image = tester.widget<BooruRawImage>(
                find.byType(BooruRawImage),
              );
              expect(image.cachedImageBytes != null, shouldAnimate);
              expect(
                image.imageUrl,
                shouldAnimate && !originalFallback ? selected : thumbnail,
              );
              expect(adapter.requests, isEmpty);
              if (shouldAnimate) {
                final playback = find.byWidgetPredicate(
                  (widget) =>
                      widget is ExtendedImage && widget.image is MemoryImage,
                );
                expect(playback, findsOneWidget);
                expect(tester.getSize(playback), const Size.square(160));
                if (revisit) {
                  final grid = find.byType(PostGridItem);
                  final navigator = Navigator.of(tester.element(grid));
                  navigator.push(
                    MaterialPageRoute<void>(
                      builder: (_) => const Scaffold(body: Text('Viewer')),
                    ),
                  );
                  await tester.pumpAndSettle();
                  expect(
                    container.exists(cachedGridGifProvider(request)),
                    isFalse,
                  );
                  navigator.pop();
                  await tester.pump();
                  await waitForPixel(tester, [0, 0, 0, 255], within: grid);
                  await waitForPixel(tester, [
                    255,
                    255,
                    255,
                    255,
                  ], within: grid);
                  await tester.pumpAndSettle();
                  expect(tester.getSize(playback), const Size.square(160));
                  expect(
                    tester
                        .widget<BooruRawImage>(find.byType(BooruRawImage))
                        .cachedImageBytes,
                    same(image.cachedImageBytes),
                  );
                  expect(adapter.requests, isEmpty);
                }
                await cache.clearCache(
                  cache.generateCacheKey(
                    originalFallback ? original : selected,
                  ),
                );
                await tester.pump();
                expect(
                  tester
                      .widget<BooruRawImage>(find.byType(BooruRawImage))
                      .cachedImageBytes,
                  isNotNull,
                );
                final navigator = Navigator.of(
                  tester.element(find.byType(PostGridItem)),
                );
                navigator.push(
                  MaterialPageRoute<void>(
                    builder: (_) => const Scaffold(body: Text('Viewer')),
                  ),
                );
                await tester.pumpAndSettle();
                navigator.pop();
                await tester.pumpAndSettle();
                await pumpUntil(
                  tester,
                  () =>
                      tester
                          .widget<BooruRawImage>(find.byType(BooruRawImage))
                          .cachedImageBytes ==
                      null,
                  reason: 'cache recheck after viewer return',
                );
                expect(adapter.requests, isEmpty);
              }
              expect(tester.takeException(), isNull);
            } finally {
              await tester.pumpWidget(const SizedBox());
              await partial?.abort();
              dio.close(force: true);
              await cache.drain();
              await cache.dispose();
              await directory.delete(recursive: true);
            }
          });
        },
      );
    }
  }

  for (final (engine, kib, fileSize, rendition, cached, animated) in [
    ('Rule34', 23 * 1024, 'unknown', 'padded original', 'original', true),
    ('Rule34', 17 * 1024, 'unknown', 'padded original', 'original', true),
    ('Rule34', 23 * 1024, 'exact', 'gif', 'sample', true),
    ('Rule34', 23 * 1024, 'exact', 'gif', 'original', true),
    ('Rule34', 23 * 1024, 'unknown', 'gif', 'original', true),
    ('Rule34', 23 * 1024, 'exact', 'gif', 'both', true),
    ('Rule34', 23 * 1024, 'wrong', 'gif', 'original', false),
    ('Rule34', 23 * 1024, 'exact', 'jpeg', 'original', true),
    ('Rule34', 23 * 1024, 'wrong', 'jpeg', 'original', false),
    ('Rule34', 23 * 1024, 'unknown', 'jpeg', 'original', true),
    ('Gelbooru', 500, 'unknown', 'gif', 'sample', true),
    ('Gelbooru', 10 * 1024, 'unknown', 'gif', 'staged', false),
    ('Gelbooru', 10 * 1024, 'unknown', 'gif', 'miss', false),
    ('Gelbooru', 10 * 1024, 'unknown', 'gif', 'other cache', false),
    ('Gelbooru', 23 * 1024, 'unknown', 'gif', 'sample', true),
    ('Gelbooru', 23 * 1024, 'unknown', 'jpeg', 'alias', false),
    ('Danbooru', 10 * 1024, 'exact', 'padded original', 'original', true),
    ('Danbooru', 10 * 1024, 'unknown', 'video', 'original', true),
    ('Danbooru', 500, 'exact', 'gif', 'sample', true),
    ('Danbooru', 10 * 1024, 'exact', 'gif', 'sample', true),
  ]) {
    testWidgets(
      '$engine $kib KiB $fileSize $rendition $cached Timeline frames',
      (
        tester,
      ) async {
        await tester.runAsync(() async {
          final directory = await Directory.systemTemp.createTemp(
            'gif-forensics-',
          );
          final adapter = _RecordingGridImageAdapter();
          final dio = Dio()..httpClientAdapter = adapter;
          final baseUrl = switch (engine) {
            'Rule34' => 'https://rule34.xxx',
            'Gelbooru' => 'https://gelbooru.com',
            _ => 'https://danbooru.donmai.us',
          };
          final host = switch (engine) {
            'Rule34' => 'https://api-cdn.rule34.xxx',
            'Gelbooru' => 'https://img3.gelbooru.com',
            _ => 'https://cdn.donmai.us',
          };
          final original = '$host/images/ab/cd/original.gif';
          final thumbnail = '$host/thumbnails/ab/cd/thumbnail.jpg';
          final padding = rendition == 'padded original'
              ? (kib == 23 * 1024 ? 739 : 326497)
              : 0;
          final sample = rendition == 'padded original'
              ? original
              : '$host/samples/ab/cd/sample.${switch (rendition) {
                  'jpeg' => 'jpg',
                  'video' => 'webm',
                  _ => 'gif',
                }}';
          final heldGroup =
              engine == 'Danbooru' && rendition == 'gif' && kib > 500;
          final heldCache = heldGroup
              ? HeldGridReadCache(() => directory.path, sample)
              : null;
          final cache =
              heldCache ??
              DrainingImageCacheManager(
                cacheRootPathProvider: () => directory.path,
              );
          final gif = largeGridGif(
            frameCount: 2,
            minimumBytes: kib * 1024,
            distinctFrames: true,
          );
          final bytes = padding == 0
              ? gif
              : (Uint8List(gif.length + padding)..setAll(0, gif));
          final gate = heldGroup
              ? GridCodecGate(bytes.length, fail: false)
              : null;
          if (gate != null) {
            bytes.setAll(13, [255, 255, 0, 0, 255, 0]);
            binding.codecGate = gate;
          }
          final reported = switch (fileSize) {
            'exact' => bytes.length,
            'wrong' => bytes.length + 1,
            _ => null,
          };
          final parsed = switch (engine) {
            'Rule34' => gelbooruV2PostDtoToGelbooruPostNoMetadata(
              gelbooru_api.PostV2Dto.fromJson({
                'id': 42,
                'file_url': original,
                'sample_url': sample,
                'preview_url': thumbnail,
                if (reported != null) 'file_size': '$reported',
              }, baseUrl),
              const GelbooruV2ImageUrlResolver(),
            ),
            'Gelbooru' => gelbooruPostDtoToGelbooruPostNoMetadata(
              gelbooru_api.PostDto(
                id: 42,
                fileUrl: original,
                sampleUrl: sample,
                previewUrl: thumbnail,
              ),
            ),
            _ => postDtoToPost(
              danbooru_api.PostDto.fromJson({
                'id': 42,
                'file_url': original,
                'large_file_url': sample,
                'preview_file_url': thumbnail,
                'file_ext': 'gif',
                'file_size': ?reported,
              }),
              null,
            ),
          };
          final post = parsed.copyWith(
            origin: PostOrigin.fromSource(
              booruType: parsed.origin.booruType,
              booruId: parsed.origin.booruType.id,
              source: baseUrl,
            ),
          );
          final config = BooruConfig.defaultConfig(
            booruType: post.origin.booruType,
            url: baseUrl,
            customDownloadFileNameFormat: null,
          );
          const codec = ContentReferenceCodec();
          final member = codec.parse(
            engine: post.origin.booruType,
            site: Uri.parse(baseUrl),
            kind: ContentKind.post,
            sourceKey: 'id:42',
          );
          final entry = engine == 'Danbooru'
              ? GroupViewerEntry(
                  summary: ContentGroupSummary(
                    reference: codec.parse(
                      engine: post.origin.booruType,
                      site: Uri.parse(baseUrl),
                      kind: ContentKind.group,
                      sourceKey: 'pool:1',
                    ),
                    title: '$engine fixture',
                    memberCount: 1,
                  ),
                  occurrenceId: 'cached-gif-timeline',
                  source: null,
                )
              : null;
          final group = entry == null
              ? null
              : MediaGroupState(
                  access: ContentAccessContext.profile(
                    config: BooruConfig.fromJson({
                      ...config.toJson(),
                      'id': '11111111-1111-4111-8111-111111111111',
                    }),
                    authEpoch: 0,
                    policyEpoch: 0,
                  ),
                  details: ContentGroupDetails(summary: entry.summary),
                  members: GroupMembersState(
                    members: [
                      GroupMember(
                        reference: member,
                        memberKey: 'fixture-member',
                        availability: MemberAvailability.available,
                      ),
                    ],
                    resolved: {
                      member.identity: PostContentEntry(
                        reference: member,
                        post: post,
                      ),
                    },
                    generation: 1,
                  ),
                );
          final resolvedSample =
              engine == 'Rule34' && sample.contains('/samples/')
              ? sample.replaceFirst('api-cdn.', 'wimg.')
              : sample;
          final candidate = rendition == 'gif' ? resolvedSample : original;
          final cachedUrl = switch (cached) {
            'sample' || 'both' => resolvedSample,
            'alias' => const GelbooruImageUrlResolver().resolveImageUrl(
              original,
            ),
            'staged' || 'other cache' => candidate,
            _ => original,
          };
          final otherCache = cached == 'other cache'
              ? DefaultImageCacheManager(
                  cacheRootPathProvider: () => '${directory.path}/other',
                )
              : null;
          ImageCacheWriteSession? staged;
          try {
            expect(post.format, 'gif');
            expect(post.fileSize, reported ?? 0);
            expect(post.originalImageUrl, original);
            expect(post.sampleImageUrl, resolvedSample);
            expect(post.thumbnailImageUrl, thumbnail);
            if (cachedUrl != candidate) {
              expect(
                cache.generateCacheKey(cachedUrl),
                isNot(cache.generateCacheKey(candidate)),
              );
            }
            await cache.saveFile(cache.generateCacheKey(thumbnail), lowerPng);
            if (cached == 'staged') {
              staged = await cache.beginFileWrite(
                cache.generateCacheKey(cachedUrl),
              );
              await File(staged.stagedPath).writeAsBytes(bytes);
            } else if (cached != 'miss') {
              final owner = otherCache ?? cache;
              final key = owner.generateCacheKey(cachedUrl);
              await owner.saveFile(key, bytes);
              if (otherCache != null) {
                expect(key, cache.generateCacheKey(cachedUrl));
                expect(cache.cacheDomain, isNot(otherCache.cacheDomain));
                expect(await cache.getCachedFileBytes(key), isNull);
              }
            }
            if (cached == 'both') {
              await cache.saveFile(cache.generateCacheKey(original), bytes);
            }
            await tester.pumpWidget(
              _TestApp(
                automaticMediaLoading: true,
                thumbnailGenerator: engine == 'Danbooru'
                    ? const DanbooruGridThumbnailUrlGenerator()
                    : const DefaultGridThumbnailUrlGenerator(
                        mediaMapper: gelbooruGridThumbnailMedia,
                      ),
                thumbnailSettings: const GridThumbnailSettings(
                  imageQuality: ImageQuality.highest,
                  animatedPostsDefaultState: AnimatedPostsDefaultState.autoplay,
                  gridSize: GridSize.normal,
                ),
                mediaOverrides: [
                  booruGroupCapabilityProvider.overrideWith((ref, _) => null),
                  if (group != null) ...[
                    mediaGroupProvider.overrideWith((ref, _) => group),
                    contentAccessContextProvider.overrideWith(
                      (ref, key) =>
                          key == group.access!.key ? group.access : null,
                    ),
                    blacklistTagEntriesProvider.overrideWith((ref, _) => {}),
                    contentEffectiveBlacklistProvider.overrideWith(
                      (ref, _) => const AsyncData(<String>{}),
                    ),
                  ],
                  booruPostPresentationProvider.overrideWith(
                    (ref, _) => const GenericPostPresentation(),
                  ),
                  defaultImageCacheManagerProvider.overrideWithValue(cache),
                  dioForWidgetProvider.overrideWith((ref, config) => dio),
                  mediaOverrideDioProvider.overrideWith((ref, config) => dio),
                  httpHeadersProvider.overrideWith((ref, config) => const {}),
                  deviceInfoProvider.overrideWithValue(DeviceInfo.empty()),
                ],
                child: entry != null
                    ? BooruLocalization(child: GroupMediaTimeline(entry: entry))
                    : Center(
                        child: SizedBox.square(
                          dimension: 160,
                          child: PostGridItem(
                            post: post,
                            index: 0,
                            useHero: false,
                            multiSelectEnabled: true,
                            config: config.auth,
                            onTap: (_) {},
                            additions: PostGridItemAdditions.empty,
                          ),
                        ),
                      ),
              ),
            );
            final timeline = find.byType(GroupMediaTimeline);
            final grid = entry == null
                ? find.byType(PostGridItem)
                : find.descendant(
                    of: timeline,
                    matching: find.byType(PostGridItem),
                  );
            expect(grid.hitTestable(), findsOneWidget);
            final bounds = tester.getSize(grid);
            expect(bounds, Size.square(entry == null ? 160 : 190));
            if (heldCache != null && gate != null) {
              await waitForPixel(tester, [255, 0, 0, 255], within: grid);
              heldCache.releaseRead.complete();
              await pumpUntil(
                tester,
                () => gate.started,
                reason: 'Danbooru group sample display decoder',
              );
              await tester.pump(const Duration(milliseconds: 16));
              await waitForPixel(tester, [255, 0, 0, 255], within: grid);
              gate.release.complete();
            }
            if (reported == null || reported > maxAutoplayGridGifBytes) {
              final request = (
                manager: cache as ImageCacheManager,
                access: null,
                url: candidate,
                originalSize: candidate == original ? reported : null,
              );
              final container = ProviderScope.containerOf(tester.element(grid));
              expect(container.exists(cachedGridGifProvider(request)), isTrue);
              final admitted = await container.read(
                cachedGridGifProvider(request).future,
              );
              final originalFallback =
                  candidate != original && cached == 'original';
              expect(admitted != null, animated && !originalFallback);
              await tester.pump();
            }
            if (animated) {
              await waitForPixel(
                tester,
                heldGroup ? [255, 255, 0, 255] : [0, 0, 0, 255],
                within: grid,
              );
              await waitForPixel(
                tester,
                heldGroup ? [0, 255, 0, 255] : [255, 255, 255, 255],
                within: grid,
              );
              expect(tester.getSize(grid), bounds);
              expect(
                tester
                    .widget<BooruRawImage>(find.byType(BooruRawImage))
                    .imageUrl,
                candidate != original && cached == 'original'
                    ? thumbnail
                    : candidate,
              );
            } else {
              await tester.pumpAndSettle();
              expect(
                tester
                    .widget<BooruRawImage>(find.byType(BooruRawImage))
                    .imageUrl,
                thumbnail,
              );
            }
            expect(adapter.requests, isEmpty);
            expect(tester.takeException(), isNull);
          } finally {
            if (gate != null && !gate.release.isCompleted) {
              gate.release.complete();
            }
            if (heldCache != null && !heldCache.releaseRead.isCompleted) {
              heldCache.releaseRead.complete();
            }
            binding.codecGate = null;
            await tester.pumpWidget(const SizedBox());
            await staged?.abort();
            dio.close(force: true);
            await cache.drain();
            await cache.dispose();
            await otherCache?.dispose();
            await directory.delete(recursive: true);
          }
        });
      },
    );
  }

  testWidgets(
    'active post cards retain hold-drag reversal and normal scrolling',
    (tester) async {
      final selection = SelectionModeController();
      final scroll = ScrollController();
      await tester.pumpWidget(
        _TestApp(
          selection: selection,
          scroll: scroll,
          child: SelectionCanvas(
            child: GridView.builder(
              controller: scroll,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3,
              ),
              itemCount: 30,
              itemBuilder: (context, index) => PostGridItem(
                post: _post(id: index + 1),
                index: index,
                useHero: false,
                multiSelectEnabled: true,
                config: _config.auth,
                onTap: (_) => fail('drag navigated'),
                presentation: const GenericPostPresentation(),
                imageBuilder: (_) =>
                    SizedBox.expand(key: ValueKey('image-$index')),
              ),
            ),
          ),
        ),
      );
      selection.enable(initialSelected: [0]);
      await tester.pump();
      final gesture = await tester.startGesture(
        tester.getCenter(find.byKey(const ValueKey('image-1'))),
      );
      await tester.pump(kLongPressTimeout + const Duration(milliseconds: 10));
      await gesture.moveTo(
        tester.getCenter(find.byKey(const ValueKey('image-5'))),
      );
      await tester.pump();
      expect(selection.selection, containsAll([0, 1, 2, 3, 4, 5]));
      await gesture.moveTo(
        tester.getCenter(find.byKey(const ValueKey('image-2'))),
      );
      await tester.pump();
      expect(selection.selection, {0, 1, 2});
      await gesture.up();
      await tester.pump();
      await tester.drag(find.byType(GridView), const Offset(0, -200));
      await tester.pumpAndSettle();
      expect(scroll.offset, greaterThan(0));
      await tester.pumpWidget(const SizedBox());
      selection.dispose();
      scroll.dispose();
    },
  );

  for (final action in <String?>[
    null,
    kSelectAction,
    kDisabledAction,
    kDownloadAction,
    kUpvoteAction,
  ]) {
    for (final contextMenuOnLongPress in [false, true]) {
      testWidgets(
        'grid long press dispatches ${action ?? 'default'} with context menu $contextMenuOnLongPress exactly once and active drag owns it',
        (tester) async {
          final selection = OrderedSelectionController<int>()
            ..setEntries([0, 1, 2]);
          final repository = _GestureRepository();
          await tester.pumpWidget(
            _TestApp(
              selection: selection,
              longPress: action,
              contextMenuOnLongPress: contextMenuOnLongPress,
              repository: repository,
              child: SelectionCanvas(
                child: GridView.count(
                  crossAxisCount: 3,
                  children: [
                    for (var index = 0; index < 3; index++)
                      ListenableBuilder(
                        listenable: selection,
                        builder: (context, _) => KurumiContextMenuPolicy(
                          touchLongPress:
                              contextMenuOnLongPress &&
                              action == null &&
                              !selection.isActive,
                          child: KurumiContextMenu(
                            menuItemsBuilder: (_) => [
                              KurumiContextMenuTile(
                                title: 'Select fixture',
                                onTap: () =>
                                    selection.enable(initialSelected: [0]),
                              ),
                            ],
                            child: PostGridItem(
                              post: _post(id: index + 1),
                              index: index,
                              useHero: false,
                              multiSelectEnabled: selection.isActive,
                              config: _config.auth,
                              onTap: (_) => fail('selection navigated'),
                              presentation: const GenericPostPresentation(),
                              quickActionButton: const SizedBox.shrink(),
                              imageBuilder: (_) => SizedBox.expand(
                                key: ValueKey('dispatch-$index'),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          );
          await tester.longPress(find.byKey(const ValueKey('dispatch-0')));
          await tester.pump();
          final selects =
              action == kSelectAction ||
              (action == null && !contextMenuOnLongPress);
          expect(selection.selection, selects ? {0} : isEmpty);
          expect(
            repository.calls,
            action == kDownloadAction || action == kUpvoteAction
                ? [action]
                : isEmpty,
          );
          if (contextMenuOnLongPress && action == null) {
            await tester.pumpAndSettle();
            await tester.tap(find.text('Select fixture'));
            await tester.pumpAndSettle();
          }
          selection.enable(initialSelected: [0]);
          await tester.pump();
          final gesture = await tester.startGesture(
            tester.getCenter(find.byKey(const ValueKey('dispatch-1'))),
          );
          await tester.pump(
            kLongPressTimeout + const Duration(milliseconds: 10),
          );
          await gesture.moveTo(
            tester.getCenter(find.byKey(const ValueKey('dispatch-2'))),
          );
          await tester.pump();
          expect(selection.selection, {0, 1, 2});
          await gesture.up();
          expect(
            repository.calls.length,
            action == kDownloadAction || action == kUpvoteAction ? 1 : 0,
          );
          await tester.pumpWidget(const SizedBox());
          selection.dispose();
        },
      );
    }
  }

  for (final platform in [TargetPlatform.linux, TargetPlatform.macOS]) {
    testWidgets(
      '$platform dispatches modifier clicks through actual post taps',
      (tester) async {
        debugDefaultTargetPlatformOverride = platform;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        final selection = OrderedSelectionController<int>()
          ..setEntries([0, 1, 2, 3, 4, 5]);
        var opened = 0;
        await tester.pumpWidget(
          _TestApp(
            selection: selection,
            child: SelectionCanvas(
              child: GridView.count(
                crossAxisCount: 3,
                children: [
                  for (var index = 0; index < 6; index++)
                    ListenableBuilder(
                      listenable: selection,
                      builder: (context, _) => Focus(
                        autofocus: index == 0,
                        child: PostGridItem(
                          post: _post(id: index + 1),
                          index: index,
                          useHero: false,
                          multiSelectEnabled: selection.isActive,
                          config: _config.auth,
                          onTap: (_) => opened++,
                          presentation: const GenericPostPresentation(),
                          imageBuilder: (_) =>
                              SizedBox.expand(key: ValueKey('modifier-$index')),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
        final modifier = platform == TargetPlatform.macOS
            ? LogicalKeyboardKey.metaLeft
            : LogicalKeyboardKey.controlLeft;
        await tester.sendKeyDownEvent(modifier);
        await tester.tap(find.byKey(const ValueKey('modifier-1')));
        await tester.sendKeyUpEvent(modifier);
        await tester.pump();
        expect(selection.selection, {1});
        await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await tester.tap(find.byKey(const ValueKey('modifier-5')));
        await tester.pump();
        expect(selection.selection, {1, 2, 3, 4, 5});
        await tester.tap(find.byKey(const ValueKey('modifier-2')));
        await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        await tester.pump();
        expect(selection.selection, {1, 2});
        await tester.sendKeyDownEvent(modifier);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await tester.tap(find.byKey(const ValueKey('modifier-0')));
        await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyUpEvent(modifier);
        await tester.pump();
        expect(selection.selection, {0, 1, 2});
        expect(opened, 0);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pump();
        expect(selection.isActive, isFalse);
        await tester.tap(find.byKey(const ValueKey('modifier-0')));
        expect(opened, 1);
        debugDefaultTargetPlatformOverride = null;
        await tester.pumpWidget(const SizedBox());
        selection.dispose();
      },
    );
  }

  const sources = ['search', 'favorites', 'bookmarks', 'feed'];

  for (final source in sources) {
    testWidgets('$source keeps every shared post-card semantic', (
      tester,
    ) async {
      final post = _post();

      await tester.pumpWidget(
        _TestApp(
          child: Stack(
            fit: StackFit.expand,
            children: [
              PostGridItem(
                post: post,
                index: 0,
                useHero: false,
                multiSelectEnabled: false,
                config: _config.auth,
                onTap: (_) {},
                presentation: const GenericPostPresentation(),
                quickActionButton: const SizedBox(
                  key: Key('quick-action'),
                ),
                leadingIcons: const [Icon(Icons.star, key: Key('leading'))],
                imageBuilder: (media) => SizedBox.expand(
                  child: Text(
                    '${media.url}:${media.aspectRatio}',
                    textDirection: TextDirection.ltr,
                  ),
                ),
              ),
              Text(source, textDirection: TextDirection.ltr),
            ],
          ),
        ),
      );

      expect(find.text('quality-url:1.5'), findsOneWidget);
      expect(find.text(source), findsOneWidget);
      expect(find.byType(ExplicitContentBlockOverlay), findsOneWidget);
      expect(find.byType(DefaultTagListPrevewTooltip), findsOneWidget);
      expect(find.byKey(const Key('quick-action')), findsOneWidget);
      expect(find.byKey(const Key('leading')), findsOneWidget);

      final item = tester.widget<ImageGridItem>(find.byType(ImageGridItem));
      expect(item.isAnimated, isTrue);
      expect(item.isGif, isFalse);
      expect(item.isTranslated, isTrue);
      expect(item.hasComments, isTrue);
      expect(post.hasParentOrChildren, isTrue);
      expect(find.byIcon(Symbols.photo_library), findsOneWidget);
      expect(item.isAI, isTrue);
      expect(item.hasSound, isTrue);
      expect(item.duration, 12);
      expect(item.scoreWidget, isA<ImageScoreWidget>());
    });
  }

  testWidgets(
    'compatible Danbooru data adds native actions and moderation overlay',
    (tester) async {
      await tester.pumpWidget(
        _TestApp(
          child: Stack(
            fit: StackFit.expand,
            children: [
              PostGridItem(
                post: _post(data: _danbooruData, status: 'banned'),
                index: 0,
                useHero: false,
                multiSelectEnabled: false,
                config: _config.auth,
                onTap: (_) {},
                presentation: const DanbooruPostGridPresentation(),
                imageBuilder: (_) => const SizedBox.expand(),
              ),
              const Text('NEW', textDirection: TextDirection.ltr),
              const Text('group', textDirection: TextDirection.ltr),
            ],
          ),
        ),
      );

      expect(find.byType(DanbooruQuickFavoriteButton), findsOneWidget);
      expect(find.text('artist tag'), findsOneWidget);
      expect(find.text('NEW'), findsOneWidget);
      expect(find.text('group'), findsOneWidget);
    },
  );

  testWidgets('incompatible data never receives Danbooru additions', (
    tester,
  ) async {
    await tester.pumpWidget(
      _TestApp(
        child: PostGridItem(
          post: _post(
            data: const EmptyPostData(typeKey: 'other'),
            status: 'banned',
          ),
          index: 0,
          useHero: false,
          multiSelectEnabled: false,
          config: _config.auth,
          onTap: (_) {},
          presentation: const DanbooruPostGridPresentation(),
          imageBuilder: (_) => const SizedBox.expand(),
        ),
      ),
    );

    expect(find.byType(DanbooruQuickFavoriteButton), findsNothing);
    expect(find.text('artist tag'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}

final _config = BooruConfig.defaultConfig(
  booruType: BooruType.danbooru,
  url: 'https://danbooru.example',
  customDownloadFileNameFormat: null,
);

Post _post({
  int id = 42,
  BooruPostData data = const EmptyPostData(typeKey: 'test'),
  String? status,
  bool hasParentOrChildren = true,
  int? parentId,
}) => Post(
  origin: PostOrigin.fromSource(
    booruType: BooruType.danbooru,
    booruId: BooruType.danbooru.id,
    source: _config.url,
  ),
  core: PostCoreData(
    id: id,
    thumbnailImageUrl: 'thumb',
    sampleImageUrl: 'sample',
    originalImageUrl: 'original',
    videoUrl: 'video',
    videoThumbnailUrl: 'video-thumb',
    width: 300,
    height: 200,
    format: 'webm',
    md5: 'hash',
    fileSize: 1024,
    duration: 12,
    hasSound: true,
    tags: const {'ai-generated'},
    rating: Rating.general,
    hasComment: true,
    isTranslated: true,
    hasParentOrChildren: hasParentOrChildren,
    parentId: parentId,
    source: PostSource.none(),
    score: 17,
    artistTags: const {'artist_tag'},
    status: status,
  ),
  booruData: data,
);

const _danbooruData = DanbooruPostData(
  lastCommentAt: null,
  upScore: 10,
  downScore: -2,
  favCount: 3,
  approverId: null,
  generalTags: {},
  metaTags: {},
  hasChildren: false,
  hasLarge: true,
  pixelHash: 'pixel',
);

class _TestApp extends StatelessWidget {
  const _TestApp({
    required this.child,
    this.selection,
    this.scroll,
    this.longPress,
    this.contextMenuOnLongPress = false,
    this.groupRelatedPosts = false,
    this.repository,
    this.automaticMediaLoading = false,
    this.thumbnailGenerator = const _ProbeGenerator(),
    this.thumbnailSettings,
    this.mediaOverrides = const [],
  });

  final bool automaticMediaLoading;
  final GridThumbnailUrlGenerator thumbnailGenerator;
  final GridThumbnailSettings? thumbnailSettings;
  final List<Override> mediaOverrides;

  final String? longPress;
  final bool contextMenuOnLongPress;
  final bool groupRelatedPosts;
  final BooruRepository? repository;

  final SelectionModeController? selection;
  final ScrollController? scroll;

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ProviderScope(
      overrides: [
        settingsProvider.overrideWithValue(
          Settings.defaultSettings.copyWith(
            postLongPressContextMenu: contextMenuOnLongPress,
            groupRelatedPosts: groupRelatedPosts,
          ),
        ),
        currentReadOnlyBooruConfigProvider.overrideWithValue(_config),
        currentReadOnlyBooruConfigAuthProvider.overrideWithValue(_config.auth),
        imageListingSettingsProvider.overrideWithValue(
          Settings.defaultSettings.listing.copyWith(showScoresInGrid: true),
        ),
        gridThumbnailUrlGeneratorProvider.overrideWith(
          (ref, config) => thumbnailGenerator,
        ),
        currentReadOnlyBooruConfigGestureProvider.overrideWithValue(
          const PostGestureConfig.undefined().withPreviewLongPress(longPress),
        ),
        booruRepoProvider.overrideWith((ref, config) => repository),
        booruBuilderProvider.overrideWith((ref, config) => null),
        canFavoriteProvider.overrideWith((ref, config) => false),
        automaticMediaLoadingEnabledProvider.overrideWithValue(
          automaticMediaLoading,
        ),
        if (thumbnailSettings case final settings?)
          gridThumbnailSettingsProvider.overrideWith((ref, config) => settings),
        ...mediaOverrides,
      ],
      child: SelectionMode(
        controller: selection,
        scrollController: scroll,
        options: const SelectionOptions(
          behavior: SelectionBehavior.manual,
          dragSelection: DragSelectionOptions(),
        ),
        child: MaterialApp(
          theme: Kurumi.themeFrom(
            KurumiThemeMode.light,
            colorScheme: ColorScheme.fromSeed(seedColor: Colors.blue),
            systemDarkMode: false,
          ).withBoorusamaColors(),
          builder: (context, child) => KurumiTheme(
            data: KurumiThemeData.fromMaterial(Theme.of(context)),
            child: child!,
          ),
          home: Scaffold(
            body: Builder(
              builder: (context) => SelectionInput(
                controller: SelectionMode.of(context),
                itemCount: 30,
                child: child,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

final class _ProbeGenerator implements GridThumbnailUrlGenerator {
  const _ProbeGenerator();

  @override
  GridThumbnailMedia resolve(
    Post post, {
    required GridThumbnailSettings settings,
  }) => const GridThumbnailMedia(url: 'quality-url', aspectRatio: 1.5);
}

final class _CandidateGenerator implements GridThumbnailUrlGenerator {
  const _CandidateGenerator();

  @override
  GridThumbnailMedia resolve(
    Post post, {
    required GridThumbnailSettings settings,
  }) => const GridThumbnailMedia(
    url: 'https://grid-probe.test/image.jpg',
    fallbackUrls: [
      'https://grid-probe.test/image.jpeg',
      'https://grid-probe.test/image.png',
      'https://grid-probe.test/image.webp',
      'https://grid-probe.test/image.avif',
    ],
    fallbackUrl: 'https://grid-probe.test/thumbnail.png',
    placeholderUrl: 'https://grid-probe.test/thumbnail.png',
    aspectRatio: 1.5,
    probeImageFormats: true,
  );
}

class _GestureRepository implements BooruRepository {
  final calls = <String?>[];
  @override
  bool handlePostGesture(WidgetRef ref, String? action, Post post) {
    calls.add(action);
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _RecordingGridImageAdapter implements HttpClientAdapter {
  _RecordingGridImageAdapter({this.gif});

  final Uint8List? gif;
  final requests = <String>[];
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options.uri.toString());
    final animation = options.uri.path.endsWith('.gif') ? gif : null;
    return ResponseBody.fromBytes(
      animation ?? lowerPng,
      200,
      headers: {
        Headers.contentTypeHeader: [
          animation == null ? 'image/png' : 'image/gif',
        ],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

Future<List<int>> _gridCenterPixel(WidgetTester tester, Key key) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(key));
  final image = await boundary.toImage();
  try {
    final data = (await image.toByteData())!;
    final offset = (image.width * (image.height ~/ 2) + image.width ~/ 2) * 4;
    return data.buffer.asUint8List(offset, 4).toList();
  } finally {
    image.dispose();
  }
}
