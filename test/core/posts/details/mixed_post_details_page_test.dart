import 'package:boorusama/core/posts/shares/src/gif_trim_editor.dart';
import 'package:boorusama/core/widgets/booru_menu_button_row.dart';
import 'package:boorusama/core/ddos/handler/providers.dart';
import 'package:boorusama/core/posts/image_text_editor/remix_colors.dart';
import 'package:boorusama/core/posts/image_text_editor/remix_exit.dart';
import 'package:boorusama/core/posts/image_text_editor/remix_gif.dart';
import 'package:boorusama/core/posts/image_text_editor/remix_result.dart';
import 'package:boorusama/core/posts/image_text_editor/gif_remix_page.dart';
import 'package:boorusama/core/posts/shares/src/gif_editor_page.dart';
import 'package:boorusama/core/posts/shares/src/gif_export_contract.dart';
import 'package:boorusama/core/posts/shares/src/gif_ffmpeg_runner.dart';
import 'package:boorusama/core/posts/shares/src/gif_output_inspection.dart';
import 'package:boorusama/core/posts/shares/src/gif_save_service.dart';
import 'package:image/image.dart' as image_tools;
import 'package:boorusama/core/content/content_media_dio.dart';
import 'package:boorusama/core/posts/image_text_editor/caption_composition.dart';
import 'package:boorusama/core/posts/image_text_editor/caption_editor_page.dart';
import 'package:boorusama/core/posts/image_text_editor/caption_source.dart';
import 'package:crypto/crypto.dart' as crypto;
import 'package:material_symbols_icons/symbols.dart';
import 'package:boorusama/core/posts/details_pageview/src/post_details_overlay.dart';
import 'package:go_router/go_router.dart';
import 'package:boorusama/core/posts/listing/src/widgets/sliver_post_grid_image_grid_item.dart';
import 'package:boorusama/boorus/danbooru/posts/related/related_gallery.dart';
import 'package:boorusama/core/posts/details/src/widgets/group_reading_controls.dart';
import 'package:boorusama/core/posts/listing/types.dart';
import 'package:boorusama/core/posts/media_preload/providers.dart';
import 'package:boorusama/core/posts/media_preload/types.dart';
import 'package:boorusama/core/posts/listing/src/widgets/post_grid_item.dart';
import 'package:boorusama/core/posts/listing/src/widgets/post_grid.dart';
import 'package:boorusama/core/posts/details/src/providers/group_reading_provider.dart';
import 'package:boorusama/core/bookmarks/src/widgets/bookmark_group_picker.dart';
import 'package:boorusama/core/bookmarks/src/widgets/scoped_bookmark_button.dart';
import 'package:boorusama/core/bookmarks/src/providers/bookmark_provider.dart';
import 'package:boorusama/core/bookmarks/src/types/bookmark_library_state.dart';
import 'package:boorusama/boorus/danbooru/pools/group_capability.dart';
import 'package:boorusama/boorus/pixiv/works/work_timeline.dart';
import 'package:booru_clients/nhentai.dart';
import 'package:boorusama/boorus/nhentai/availability.dart';
import 'package:boorusama/boorus/nhentai/favorites/account.dart';
import 'package:boorusama/boorus/nhentai/galleries/capability.dart';
import 'package:boorusama/boorus/nhentai/galleries/mapper.dart';
import 'package:boorusama/boorus/nhentai/galleries/related.dart';
import 'package:boorusama/boorus/nhentai/galleries/source.dart';
import 'package:boorusama/boorus/nhentai/nhentai_builder.dart';
import 'package:boorusama/core/posts/details/src/widgets/group_media_timeline.dart';
import 'package:boorusama/core/content/content_media_access.dart';
import 'package:boorusama/core/artists/types.dart';
import 'package:boorusama/core/local_media/local_media_actions.dart';
import 'package:boorusama/core/local_media/local_media_models.dart';
import 'package:boorusama/core/local_media/local_media_library.dart';
import 'package:boorusama/core/local_media/local_media_providers.dart';
import 'package:boorusama/core/local_media/local_media_reference.dart';
import 'package:boorusama/boorus/danbooru/tags/edit/src/tag_edit_page.dart';
import 'package:boorusama/boorus/danbooru/tags/edit/routes.dart';
import 'package:boorusama/boorus/danbooru/tags/edit/src/widgets/tag_edit_rating_selector_section.dart';
import 'package:boorusama/core/tags/categories/providers.dart';
import 'package:boorusama/core/tags/categories/src/tag_type_store.dart';
import 'package:boorusama/core/tags/local/types.dart' as tag_cache;
import 'package:boorusama/core/tags/tag/widgets.dart';
import 'package:boorusama/core/posts/details/src/providers/media_group_provider.dart';
import 'package:flutter/foundation.dart'
    show ChangeNotifier, DiagnosticPropertiesBuilder, FlutterError;
import 'package:boorusama/boorus/pixiv/works/work_mapper.dart';
import 'package:boorusama/boorus/pixiv/works/work_source.dart';
import 'package:boorusama/boorus/pixiv/works/work_presentation.dart';
import 'package:boorusama/boorus/pixiv/works/bookmark_actions.dart';
import 'package:boorusama/core/posts/details/src/widgets/media_group_page.dart';
import 'package:boorusama/core/posts/details/src/widgets/media_group_page_indicator.dart';
import 'package:boorusama/foundation/networking.dart';
import 'package:connectivity_plus/connectivity_plus.dart';

import '../../../boorus/pixiv/works/work_test_fixtures.dart' as works;
import '../../../boorus/nhentai/fixtures.dart' as galleries;

import 'package:flutter/gestures.dart'
    show kDoubleTapMinTime, kDoubleTapTimeout;
import 'package:boorusama/core/posts/details/src/widgets/video_controls.dart';
import 'package:boorusama/core/videos/player/types.dart';
import 'package:boorusama/core/posts/details/src/widgets/viewer_entry_navigation_header.dart';
import 'package:boorusama/core/posts/details/src/routes/post_details_live_source.dart';
import 'package:boorusama/core/posts/details/src/types/viewer_entry.dart';
import 'package:boorusama/core/bookmarks/src/types/pool_bookmark.dart';
import 'package:boorusama/core/boorus/defaults/types.dart';
import 'package:boorusama/core/images/types.dart';
import 'package:boorusama/core/cache/providers.dart';
import 'package:boorusama/core/blacklists/providers.dart';
import 'package:boorusama/core/blacklists/src/types/blacklisted_tag.dart';
import 'package:boorusama/core/content/capabilities.dart';
import 'package:boorusama/core/content/providers.dart';
import 'package:boorusama/core/content/types.dart';
import 'package:boorusama/core/posts/details/src/widgets/group_viewer_scope.dart';
import 'package:boorusama/core/configs/config/data.dart';

import 'progressive_image_test_utils.dart';

import 'package:extended_image/src/image/raw_image.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart' as flutter show RawImage;
import 'package:flutter/services.dart'
    show
        FontLoader,
        rootBundle,
        MethodCall,
        MethodChannel,
        SystemChannels,
        StandardMethodCodec,
        LogicalKeyboardKey;

// Flutter imports:
import 'package:material_ui/material_ui.dart';

// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:cache_manager/cache_manager.dart';
import 'package:dio/dio.dart';
import 'package:extended_image/extended_image.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oktoast/oktoast.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:visibility_detector/visibility_detector.dart';
import 'package:foundation/foundation.dart';

// Project imports:
import 'package:boorusama/boorus/danbooru/posts/post/types.dart';
import 'package:boorusama/boorus/danbooru/danbooru.dart';
import 'package:boorusama/boorus/danbooru/danbooru_builder.dart';
import 'package:boorusama/boorus/danbooru/posts/_shared/danbooru_creator_preloader.dart';
import 'package:boorusama/boorus/danbooru/posts/details/providers.dart';
import 'package:boorusama/boorus/danbooru/posts/details/widgets.dart';
import 'package:boorusama/boorus/e621/e621.dart';
import 'package:boorusama/boorus/e621/e621_builder.dart';
import 'package:boorusama/boorus/e621/posts/post_data.dart';
import 'package:boorusama/boorus/gelbooru_v2/posts/post_data.dart'
    show GelbooruV2PostData;
import 'package:boorusama/boorus/pixiv/pixiv.dart';
import 'package:booru_clients/pixiv.dart';
import 'package:boorusama/boorus/pixiv/client_provider.dart';
import 'package:boorusama/boorus/pixiv/configs/extra_data.dart';
import 'package:boorusama/boorus/pixiv/favorites/favorite_control.dart';
import 'package:boorusama/boorus/pixiv/favorites/favorite_state.dart';
import 'package:boorusama/core/posts/favorites/widgets.dart';
import 'package:boorusama/boorus/pixiv/pixiv_builder.dart';
import 'package:boorusama/boorus/pixiv/ugoira/ugoira_archive.dart';
import 'package:boorusama/boorus/pixiv/ugoira/ugoira_frames.dart';
import 'package:boorusama/boorus/pixiv/ugoira/ugoira_player.dart';
import 'package:boorusama/boorus/pixiv/ugoira/ugoira_preparation.dart';
import 'package:boorusama/boorus/pixiv/ugoira/ugoira_source.dart';
import 'package:boorusama/foundation/utils/file_utils.dart'
    show clearImageCache;
import 'package:boorusama/boorus/pixiv/posts/types.dart';
import 'package:boorusama/core/boorus/booru/types.dart';
import 'package:boorusama/core/boorus/engine/providers.dart';
import 'package:boorusama/core/boorus/engine/types.dart';
import 'package:boorusama/core/configs/config/providers.dart';
import 'package:boorusama/core/configs/config/types.dart';
import 'package:boorusama/core/configs/manage/providers.dart';
import 'package:boorusama/core/configs/manage/widgets.dart';
import 'package:boorusama/core/developer_options/providers.dart';
import 'package:boorusama/core/developer_options/blocked_media_placeholder.dart';
import 'package:boorusama/core/downloads/downloader/providers.dart';
import 'package:boorusama/core/downloads/downloader/types.dart';
import 'package:boorusama/core/errors/error.dart';
import 'package:boorusama/core/http/client/providers.dart';
import 'package:boorusama/core/images/providers.dart';
import 'package:boorusama/core/images/booru_image.dart';
import 'package:boorusama/core/posts/details/providers.dart';
import 'package:boorusama/core/posts/details_manager/types.dart';
import 'package:boorusama/core/posts/details_manager/src/providers/details_layout_provider.dart';
import 'package:boorusama/core/posts/details/routes.dart';
import 'package:boorusama/core/posts/details/types.dart';
import 'package:boorusama/core/posts/details/widgets.dart';
import 'package:boorusama/core/posts/details/src/widgets/post_viewer_transformation_scope.dart';
import 'package:boorusama/core/posts/details/src/widgets/zoom_edge_page_gesture.dart';
import 'package:boorusama/core/posts/details_pageview/widgets.dart';
import 'package:boorusama/core/posts/listing/src/widgets/post_duplicate_checker.dart';
import 'package:boorusama/core/posts/listing/src/widgets/post_grid_controller.dart';
import 'package:boorusama/core/posts/details_parts/types.dart';
import 'package:boorusama/core/posts/details_parts/widgets.dart';
import 'package:boorusama/core/posts/details_parts/src/toolbars/customizable_post_toolbar.dart';
import 'package:boorusama/core/posts/favorites/providers.dart';
import 'package:boorusama/core/posts/favorites/src/data/providers.dart';
import 'package:boorusama/core/navigation/destination_id.dart';
import 'package:boorusama/core/navigation/destination_profile_scope.dart';
import 'package:boorusama/core/navigation/navigation_chrome_controller.dart';
import 'package:boorusama/core/navigation/navigation_overlay_insets.dart';
import 'package:boorusama/core/posts/shares/src/providers.dart';
import 'package:boorusama/core/posts/post/types.dart';
import 'package:boorusama/core/posts/post/providers.dart';
import 'package:boorusama/core/posts/rating/types.dart';
import 'package:boorusama/core/posts/sources/types.dart';
import 'package:boorusama/core/premiums/providers.dart';
import 'package:boorusama/core/router.dart';
import 'package:boorusama/core/posts/links/boorusama_post_link.dart';
import 'package:boorusama/core/posts/links/boorusama_post_link_page.dart';
import 'package:boorusama/core/settings/providers.dart';
import 'package:boorusama/core/settings/types.dart';
import 'package:boorusama/core/themes/colors/providers.dart';
import 'package:boorusama/core/themes/colors/src/colors.dart';
import 'package:boorusama/core/widgets/interactive_viewer_extended.dart';
import 'package:boorusama/core/videos/engines/types.dart';
import 'package:boorusama/core/videos/player/widgets.dart';
import 'package:boorusama/foundation/loggers.dart';
import 'package:boorusama/foundation/filesystem.dart';
import 'package:boorusama/core/navigation/destination_activity.dart';
import 'package:boorusama/core/navigation/destination_router.dart';
import 'package:boorusama/core/posts/shares/widgets.dart';
import 'package:boorusama/foundation/info/device_info.dart';
import 'package:boorusama/foundation/platform.dart';
import 'package:boorusama/foundation/url_launcher.dart';

import '../../../support/fakes/test_platform_services.dart';
import '../../../support/fakes/memory_app_file_system.dart';
import '../../../support/fakes/memory_repositories.dart'
    show
        MemoryBooruConfigRepository,
        MemoryMiscDataStore,
        MemoryPersistentCacheStore;

const _viewerCaptureDirectory = String.fromEnvironment('VIEWER_CAPTURE_DIR');

Uint8List _overLimitAnimation() {
  final encoder = image_tools.GifEncoder();
  final palette = image_tools.PaletteUint8(256, 3)..setRgb(0, 26, 127, 92);
  final frame = image_tools.Image(width: 2, height: 2, palette: palette);
  for (var index = 0; index < 501; index++) {
    encoder.addFrame(frame, duration: index.isEven ? 3 : 7);
  }
  return encoder.finish()!;
}

Uint8List _remixAnimation() {
  final encoder = image_tools.GifEncoder(repeat: 2);
  for (final (index, delay) in [13, 27, 19].indexed) {
    final palette = image_tools.PaletteUint8(256, 3)
      ..setRgb(0, 26, 127, 92)
      ..setRgb(1, 24, 35, 241);
    final image = image_tools.Image(width: 192, height: 192, palette: palette);
    for (final pixel in image) {
      if (pixel.y >= 24 &&
          pixel.y < 40 &&
          pixel.x >= 60 + index * 32 &&
          pixel.x < 76 + index * 32) {
        pixel.index = 1;
      }
    }
    encoder.addFrame(image, duration: delay);
  }
  return encoder.finish()!;
}

void main() {
  for (final (width, scale) in [(320.0, 1.0), (360.0, 1.0), (360.0, 2.0)]) {
    testWidgets(
      'Discard dialog fits actions safely at $width dp and ${scale}x',
      (
        tester,
      ) async {
        _mobileViewport(tester, size: Size(width, 680));
        await _loadViewerCaptureFonts(tester);
        final capture = GlobalKey();
        await tester.pumpWidget(
          RepaintBoundary(
            key: capture,
            child: BooruLocalization(
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                theme: ThemeData(fontFamily: 'Roboto'),
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(textScaler: TextScaler.linear(scale)),
                  child: child!,
                ),
                home: const Scaffold(),
              ),
            ),
          ),
        );
        Future<bool?> show() =>
            confirmRemixDiscard(tester.element(find.byType(Scaffold)));
        final result = show();
        await tester.pumpAndSettle();
        final name = width == 320 ? 'discard-narrow' : 'discard-$scale';
        await _captureRemix(tester, capture, '$name.png');
        final discard = find.widgetWithText(OutlinedButton, 'Discard');
        final keep = find.widgetWithText(FilledButton, 'Keep Editing');
        expect(discard, findsOneWidget);
        final button = tester.widget<OutlinedButton>(discard);
        final error = Theme.of(tester.element(discard)).colorScheme.error;
        expect(button.style!.foregroundColor!.resolve({}), error);
        expect(button.style!.side!.resolve({})!.color, error);
        final left = tester.getRect(discard);
        final right = tester.getRect(keep);
        expect(left.width, right.width);
        if (scale == 1) {
          expect(left.size, right.size);
          expect(left.top, right.top);
          expect(right.left - left.right, 8);
        } else {
          expect(left.left, right.left);
          expect(right.top - left.bottom, 8);
        }
        await tester.tap(keep);
        await tester.pumpAndSettle();
        expect(await result, isFalse);
        final dismissed = show();
        await tester.pumpAndSettle();
        await tester.tapAt(const Offset(5, 5));
        await tester.pumpAndSettle();
        expect(await dismissed, isNull);
        final confirmed = show();
        await tester.pumpAndSettle();
        await tester.tap(discard);
        await tester.pumpAndSettle();
        expect(await confirmed, isTrue);
      },
    );
  }

  for (final scenario in [
    'captions',
    'focused drag',
    'drag blocks semantic edits',
    'drag interrupted by GIF failure',
    'Text cancel after GIF failure',
    'Draw cancel after GIF failure',
    'Draw stale apply after GIF failure',
    'Text stale apply after GIF failure',
    'placement',
    'preview',
    'hint',
    'hint interrupted',
    'colors',
    'alignment popup',
    'alignment keyboard',
    'alignment interrupted by GIF failure',
    'alignment ignores stale selection after GIF failure',
    'alignment interrupted by delete',
    'choice edges',
    'wide choice edges',
    'picker layout',
    'picker large',
    'picker fallback',
    'palette',
    'wide palette',
    'custom color keyboard hidden',
    'custom color keyboard shown',
    'toggle',
    'wide toggle',
    'lines',
    'wide lines',
    'backgrounds',
    'draw',
    'crop',
    'mirror',
    'combined',
    'deleted still',
    'deleted linked source and offline retry',
    'lost result',
    'deleted GIF',
    'replaced library',
    'animated',
    'tall',
    'wide',
    'standard',
  ]) {
    testWidgets(
      scenario == 'captions'
          ? 'Local Media Viewer captions at 320 dp with IME, drag and pinch-twist'
          : 'Remix tools $scenario via Local Media Viewer',
      (tester) async {
        final wide = scenario.startsWith('wide');
        final linked = scenario == 'deleted linked source and offline retry';
        final standard = scenario == 'standard' || wide || linked;
        _mobileViewport(
          tester,
          size: wide
              ? const Size(900, 600)
              : standard
              ? const Size(356, 784)
              : const Size(320, 640),
        );
        tester.view.viewPadding = const FakeViewPadding(bottom: 24);
        tester.view.padding = const FakeViewPadding(bottom: 24);
        addTearDown(tester.view.resetViewPadding);
        addTearDown(tester.view.resetPadding);
        addTearDown(tester.view.resetViewInsets);
        final height = scenario == 'tall' ? 350 : 192;
        final input = image_tools.Image(width: 192, height: height);
        image_tools.fill(input, color: image_tools.ColorRgb8(26, 127, 92));
        final animated =
            scenario == 'animated' ||
            scenario == 'deleted GIF' ||
            scenario.endsWith('GIF failure') ||
            wide;
        final captionSource = animated
            ? _remixAnimation()
            : image_tools.encodePng(input);
        final directory = Directory.systemTemp.createTempSync('caption-local');
        final link = linked ? BoorusamaPostLink.fromPost(_posts.first)! : null;
        final repo = _OriginalPostRepo(_posts.first);
        final library = (await tester.runAsync(
          () => LocalMediaLibrary.open(directory),
        ))!;
        final original = (await tester.runAsync(() async {
          await library.import(
            Stream.value(captionSource),
            inspect: (_, _) async =>
                (width: 192, height: height, durationMs: null),
            cancellation: LocalMediaCancellation(),
            budget: LocalMediaImportBudget(),
            tags: const [(name: 'artist_one', category: 'artist')],
            rating: Rating.sensitive,
            source: 'https://art.example/work',
            editorMade: linked,
            originalPost: link,
          );
          return library.list().single;
        }))!;
        final post = original.toPost();
        final router = _captionViewerRouter(post);
        final harness = _Harness(
          router: router,
          posts: [post],
          configurations: linked ? [_configs.first, _globalConfig] : const [],
          overrides: [
            if (linked) ...[
              originAwarePostRepoProvider.overrideWith((_, config) {
                expect(config.id, _configs.first.id);
                return repo;
              }),
              blacklistTagsProvider.overrideWith((_, _) => <String>{}),
              contentEffectiveBlacklistProvider.overrideWith(
                (_, _) => const AsyncData(<String>{}),
              ),
            ],
            bookmarkProvider.overrideWith(_ViewerBookmarks.new),
            localMediaLibraryProvider.overrideWith((_) => library),
          ],
        );
        final capture = GlobalKey();
        final captureTheme = await _remixCaptureTheme(tester);
        try {
          await tester.pumpWidget(
            RepaintBoundary(
              key: capture,
              child: harness.buildRouter(
                router,
                textScale: standard || scenario == 'picker layout'
                    ? 1
                    : scenario == 'picker fallback'
                    ? 2.25
                    : 2,
                theme: captureTheme,
              ),
            ),
          );
          await tester.runAsync(
            () => pumpUntil(
              tester,
              () =>
                  harness.container
                      .read(localMediaPresentationProvider(original.reference))
                      .valueOrNull
                      ?.file !=
                  null,
              reason: 'local source resolution',
            ),
          );
          await _openCaptionFromViewer(tester);
          await _waitForCaption(tester);
          final field = find.byType(EditableText);
          final add = find.widgetWithText(TextButton, 'Text');
          final remove = find.bySemanticsLabel('Remove Text');
          final cancel = find.descendant(
            of: find.byType(KurumiAppBar),
            matching: find.byTooltip('Cancel'),
          );
          ({Rect viewport, Rect image, CaptionCamera camera}) geometry() {
            final painter = _captionPainter(tester);
            final viewport = tester.getRect(_captionPreview);
            return (
              viewport: viewport,
              image: painter.camera
                  .imageRect(viewport.size, captionImageSize(painter.image))
                  .shift(viewport.topLeft),
              camera: painter.camera,
            );
          }

          void ime(double bottom) {
            tester.view.viewInsets = FakeViewPadding(bottom: bottom);
            tester.view.padding = FakeViewPadding(bottom: bottom > 0 ? 0 : 24);
          }

          Future<void> startCaption(String text) async {
            await tester.tap(add.hitTestable());
            await tester.pump();
            expect(tester.widget<EditableText>(field).controller.text, isEmpty);
            expect(tester.testTextInput.isVisible, isTrue);
            await tester.enterText(field, text);
            await tester.pump();
          }

          Future<void> backFromPopup() async {
            await tester.binding.handlePopRoute();
            await tester.pump();
            expect(field, findsNothing);
            expect(tester.testTextInput.isVisible, isFalse);
          }

          if (scenario == 'drag blocks semantic edits') {
            await startCaption('Moving');
            await backFromPopup();
            const edit = 'Edit Moving';
            final actions = tester.widget<Semantics>(_zoomAction(edit));
            final queued = actions.properties.customSemanticsActions!.entries;
            final queuedEdit = queued
                .singleWhere((entry) => entry.key.label == edit)
                .value;
            final queuedRemove = queued
                .singleWhere((entry) => entry.key.label == 'Remove Moving')
                .value;
            final caption = _captionPainter(tester).captions.single;
            final drag = await tester.startGesture(
              _captionPoint(tester, caption),
            );
            await drag.moveBy(const Offset(32, -24));
            await tester.pump();
            expect(remove, findsOneWidget);
            queuedEdit();
            queuedRemove();
            await tester.pump();
            expect(_captionPainter(tester).captions, hasLength(1));
            expect(_zoomAction(edit), findsNothing);
            await _captureRemix(tester, capture, 'semantic-edit-blocked.png');
            await drag.up();
            await tester.pump();
            expect(remove, findsNothing);
            expect(add.hitTestable(), findsOneWidget);
            expect(field, findsNothing);
            await _captureRemix(tester, capture, 'semantic-drag-recovered.png');
            _invokeZoomAction(tester, edit);
            await tester.pump();
            expect(
              tester.widget<EditableText>(field).controller.text,
              'Moving',
            );
            return;
          }

          RemixPlayback playback() => tester
              .widgetList<ListenableBuilder>(find.byType(ListenableBuilder))
              .map((builder) => builder.listenable)
              .whereType<RemixPlayback>()
              .single;

          Future<void> retryGif() async {
            await tester.runAsync(() async {
              await tester.tap(find.text('Retry').hitTestable());
              await pumpUntil(
                tester,
                () => _captionPreview.evaluate().isNotEmpty,
                reason: 'GIF retry',
              );
            });
            await tester.pump();
          }

          if (scenario == 'drag interrupted by GIF failure') {
            await startCaption('Moving');
            await backFromPopup();
            final animation = playback();
            Offset point() =>
                _captionPoint(tester, _captionPainter(tester).captions.single);
            final drag = await tester.startGesture(point());
            await drag.moveBy(const Offset(32, -24));
            await tester.pump();
            await drag.moveTo(tester.getCenter(remove));
            await tester.pump();
            expect(find.byIcon(Icons.delete), findsOneWidget);
            await drag.moveTo(geometry().image.center);
            await tester.pump();
            final position = point();
            animation.reportFailure();
            await drag.moveBy(const Offset(20, 0));
            await tester.pump();
            expect(_captionPreview, findsNothing);
            await _captureRemix(tester, capture, 'gif-drag-failed.png');
            await retryGif();
            expect(remove, findsNothing);
            expect(add.hitTestable(), findsOneWidget);
            expect(point(), position);
            await _captureRemix(tester, capture, 'gif-drag-retried.png');
            final next = await tester.startGesture(point());
            await next.moveBy(const Offset(-32, 24));
            await tester.pump();
            final moved = point();
            await drag.moveTo(tester.getCenter(remove));
            await drag.up();
            await tester.pump();
            expect(_captionPainter(tester).captions, hasLength(1));
            expect(point(), moved);
            expect(remove, findsOneWidget);
            await next.up();
            await tester.pump();
            expect(remove, findsNothing);
            expect(add.hitTestable(), findsOneWidget);
            return;
          }

          if (scenario == 'focused drag') {
            await startCaption('Moving');
            ime(240);
            final input = tester.widget<EditableText>(field);
            const selection = TextSelection.collapsed(offset: 3);
            input.controller.selection = selection;
            await tester.pumpAndSettle();
            final initial = geometry();
            final caption = _captionPainter(tester).captions.single;
            final center = _captionPoint(tester, caption);
            const grip = Offset(6, 0);
            void checkEditing() {
              expect(input.focusNode.hasFocus, isTrue);
              expect(input.controller.selection, selection);
              expect(tester.testTextInput.isVisible, isTrue);
              expect(_captionPainter(tester).selectedId, caption.id);
              expect(geometry(), initial);
            }

            checkEditing();
            expect(find.semantics.byValue('Moving'), findsOneWidget);
            await _captureRemix(
              tester,
              capture,
              'drag-before-simulated-ime.png',
            );
            final drag = await tester.startGesture(center + grip);
            await drag.moveBy(const Offset(2, 0));
            await tester.pump();
            expect(field.hitTestable(), findsOneWidget);
            expect(remove, findsNothing);
            const delta = Offset(36, -32);
            await drag.moveTo(center + grip + delta);
            await tester.pump();
            expect(remove, findsOneWidget);
            expect(field.hitTestable(), findsNothing);
            expect(find.byTooltip('Color').hitTestable(), findsNothing);
            expect(find.semantics.byValue('Moving'), findsNothing);
            await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
            await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
            await tester.sendKeyEvent(LogicalKeyboardKey.delete);
            await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
            await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
            await tester.pump();
            expect(_captionPainter(tester).captions, hasLength(1));
            checkEditing();
            expect(
              _captionPoint(tester, _captionPainter(tester).captions.single),
              offsetMoreOrLessEquals(center + delta),
            );
            await _captureRemix(
              tester,
              capture,
              'drag-during-simulated-ime.png',
            );
            await drag.moveTo(tester.getCenter(remove));
            await tester.pumpAndSettle();
            expect(find.byIcon(Icons.delete), findsOneWidget);
            checkEditing();
            await _captureRemix(
              tester,
              capture,
              'drag-hover-simulated-ime.png',
            );
            await drag.moveTo(center + grip - const Offset(36, 24));
            await tester.pumpAndSettle();
            expect(find.byIcon(Icons.delete_outline), findsOneWidget);
            await drag.up();
            await tester.pumpAndSettle();
            checkEditing();
            expect(remove, findsNothing);
            expect(field.hitTestable(), findsOneWidget);
            await _captureRemix(
              tester,
              capture,
              'drag-release-simulated-ime.png',
            );
            final cancelDrag = await tester.startGesture(
              _captionPoint(tester, _captionPainter(tester).captions.single),
            );
            await cancelDrag.moveBy(delta);
            await tester.pump();
            await cancelDrag.moveTo(tester.getCenter(remove));
            await tester.pump();
            await cancelDrag.cancel();
            await tester.pumpAndSettle();
            checkEditing();
            expect(remove, findsNothing);
            expect(field.hitTestable(), findsOneWidget);
            return;
          }

          if (scenario == 'placement') {
            await startCaption('');
            ime(260);
            await tester.pumpAndSettle();
            await tester.enterText(field, 'Anchor');
            await tester.pumpAndSettle();
            Offset relativeCenter() {
              final image = geometry().image;
              final point = _captionPoint(
                tester,
                _captionPainter(tester).captions.single,
              );
              return (point - image.topLeft) / image.width;
            }

            final anchor = relativeCenter();
            for (final inset in [160.0, 0.0, 300.0, 0.0]) {
              ime(inset);
              await tester.pumpAndSettle();
              expect((relativeCenter() - anchor).distance, lessThan(1e-6));
            }
            await backFromPopup();
            expect((relativeCenter() - anchor).distance, lessThan(1e-6));
            return;
          }

          if (scenario.startsWith('deleted ') ||
              scenario == 'replaced library') {
            if (scenario == 'replaced library') {
              await tester.runAsync(() async {
                library.notifyBackupRestore(replaced: true);
                await pumpUntil(
                  tester,
                  () => add.evaluate().isEmpty,
                  reason: 'replacement invalidates the destination',
                );
              });
              expect(
                find.text('This image is no longer available.'),
                findsOneWidget,
              );
              expect(library.list(), hasLength(1));
              return;
            }
            await tester.runAsync(() => library.delete(original.reference));
            await tester.pump();
            expect(add, findsOneWidget);
            await startCaption('Independent');
            await backFromPopup();
            await _renderRemixResult(tester);
            await _saveRemixResult(tester);
            final saved = library.list().single;
            expect(saved.sourceMd5, original.md5);
            expect(saved.tags, original.tags);
            expect(saved.rating, original.rating);
            expect(saved.source, original.source);
            expect(library.originalPost(saved), link);
            if (linked) {
              expect(library.find(original.reference), isNull);
              await _openSavedRemixItem(tester, saved);
              await tester.pumpAndSettle();
              await _pageViewController(tester).expandToSnapPoint();
              await tester.pumpAndSettle();
              final card = find.text('Original Post');
              await tester.ensureVisible(card);
              await tester.pumpAndSettle();
              repo.offline = true;
              await tester.tap(card.hitTestable());
              await tester.pumpAndSettle();
              expect(repo.requests, 1);
              expect(
                find.textContaining('Cannot reach server'),
                findsOneWidget,
              );
              await _captureRemix(tester, capture, 'linked-offline.png');
              repo.offline = false;
              await tester.tap(find.text('Retry').hitTestable());
              await tester.pumpAndSettle();
              expect(repo.requests, 2);
              final viewer = tester.widget<MixedPostDetailsPage>(
                find.byType(MixedPostDetailsPage),
              );
              expect(BoorusamaPostLink.fromPost(viewer.posts.single), link);
              expect(viewer.fallbackConfig?.id, _configs.first.id);
              await tester.binding.handlePopRoute();
              await tester.pumpAndSettle();
              expect(card, findsOneWidget);
              expect(library.list().single.reference, saved.reference);
            }
            return;
          }

          Future<void> moveCaptionTo(ImageCaption caption, Offset point) async {
            final start = _captionPoint(tester, caption);
            final gesture = await tester.startGesture(start);
            await gesture.moveTo(point);
            await gesture.up();
            await tester.pump();
          }

          expect(field, findsNothing);
          expect(find.byType(Slider), findsNothing);
          expect(find.textContaining('Pinch and twist'), findsNothing);
          Future<void> tapTool(String label) async {
            if (field.evaluate().isNotEmpty) await backFromPopup();
            await tester.tap(
              find.widgetWithText(TextButton, label).hitTestable(),
            );
            await tester.pumpAndSettle();
          }

          Future<void> tapVisible(Finder finder) async {
            await tester.ensureVisible(finder);
            await tester.pumpAndSettle();
            await tester.tap(finder.hitTestable());
            await tester.pumpAndSettle();
          }

          Future<Finder> decodedPreview() async {
            final preview = find.byWidgetPredicate(
              (w) => w is Image && w.semanticLabel == 'Image Preview',
            );
            await tester.runAsync(
              () => pumpUntil(
                tester,
                () => find
                    .descendant(of: preview, matching: find.byType(RawImage))
                    .evaluate()
                    .any((e) => (e.widget as RawImage).image != null),
                reason: 'actual result decoded',
              ),
            );
            return preview;
          }

          Future<void> openSaved(LocalMediaItem saved) async {
            await _openSavedRemixItem(tester, saved);
          }

          if (scenario.startsWith('hint')) {
            final hint = find.text(
              'Drag to move, pinch to resize, twist to rotate. Drag to the trash to remove.',
            );
            expect(hint, findsNothing);
            await startCaption('One');
            await backFromPopup();
            expect(hint, findsOneWidget);
            await _captureRemix(tester, capture, 'gesture-hint.png');
            if (scenario == 'hint') {
              await tester.pump(const Duration(seconds: 10));
              expect(hint, findsNothing);
            }
            await startCaption('Two');
            await backFromPopup();
            expect(hint, findsNothing);
            return;
          }

          if (scenario.startsWith('custom color keyboard')) {
            final visible = scenario.endsWith('shown');
            await startCaption('Anchor');
            const selection = TextSelection.collapsed(offset: 2);
            final input = tester.widget<EditableText>(field);
            input.controller.selection = selection;
            ime(240);
            await tester.pumpAndSettle();
            if (!visible) {
              // Android Back hides the keyboard without blurring the caption.
              tester.testTextInput.hide();
              ime(0);
              await tester.pumpAndSettle();
            }
            await tapVisible(find.byTooltip('Color'));
            await tapVisible(find.byTooltip('Gold'));
            final caption = _captionPainter(tester).captions.single;
            expect(input.focusNode.hasFocus, isTrue);
            expect(tester.testTextInput.isVisible, visible);
            for (final action in ['Cancel', 'Apply']) {
              await tapVisible(find.byTooltip('Custom Color'));
              ime(0);
              await tester.pumpAndSettle();
              await tapVisible(find.byKey(const ValueKey('remix-opacity')));
              expect(
                _captionPainter(tester).captions.single.color.toARGB32(),
                0x80ffcc70,
              );
              await tapVisible(find.text(action));
              expect(tester.testTextInput.isVisible, visible);
              if (visible) {
                ime(240);
                await tester.pumpAndSettle();
              }
              expect(input.controller.selection, selection);
              final painter = _captionPainter(tester);
              expect(painter.selectedId, caption.id);
              final edited = painter.captions.single;
              expect(edited.text, 'Anchor');
              expect(edited.center, caption.center);
              expect(
                edited.color.toARGB32(),
                action == 'Cancel' ? 0xffffcc70 : 0x80ffcc70,
              );
            }
            await tapVisible(field);
            expect(tester.testTextInput.isVisible, isTrue);
            return;
          }

          const presets = ['White', 'Black', 'Pink', 'Gold', 'Mint', 'Blue'];
          if (scenario ==
              'alignment ignores stale selection after GIF failure') {
            await startCaption('First\ncaption');
            await tapVisible(find.byTooltip('Alignment'));
            final alignRight = tester
                .widget<IconButton>(
                  find.widgetWithIcon(IconButton, Icons.format_align_right),
                )
                .onPressed!;
            await _captureRemix(
              tester,
              capture,
              'alignment-before-failure.png',
            );
            playback().reportFailure();
            // The old popup can still dispatch a selection before unmount.
            alignRight();
            await tester.pumpAndSettle();
            await retryGif();
            await _captureRemix(tester, capture, 'alignment-after-retry.png');
            expect(
              _captionPainter(tester).captions.single.alignment,
              TextAlign.center,
            );
            return;
          }
          if (scenario.endsWith('after GIF failure')) {
            final text = scenario.startsWith('Text');
            if (text) {
              await startCaption('Original');
            } else {
              await tapTool('Draw');
            }
            await tapVisible(find.byTooltip('Color'));
            await tapVisible(find.byTooltip('Gold'));
            final animation = playback();
            await tapVisible(find.byTooltip('Custom Color'));
            final hex = find.descendant(
              of: find.byType(KurumiDialog),
              matching: field,
            );
            await tester.enterText(hex, '#123456');
            await tester.pump();
            await tapVisible(find.byKey(const ValueKey('remix-opacity')));
            expect(
              tester
                  .widget<RemixColors>(find.byType(RemixColors))
                  .color
                  .toARGB32(),
              0x80123456,
            );
            await _captureRemix(tester, capture, '$scenario-preview.png');
            animation.reportFailure();
            if (scenario.contains('stale apply')) {
              // The palette is still mounted until the next frame.
              tester
                  .widget<FilledButton>(
                    find.widgetWithText(FilledButton, 'Apply'),
                  )
                  .onPressed!();
              await tester.pumpAndSettle();
            } else {
              await tester.pumpAndSettle();
              expect(find.byType(RemixColors), findsNothing);
              await tester.enterText(hex, '654321');
              await tester.pump();
              await tapVisible(find.text('Cancel'));
            }
            await retryGif();
            if (!text) {
              await tapTool('Draw');
              await tester.tapAt(geometry().image.center);
              await tester.pump();
            }
            final painter = _captionPainter(tester);
            final restored = text
                ? painter.captions.single.color
                : painter.strokes.single.pen.color;
            await _captureRemix(tester, capture, '$scenario-retry.png');
            expect(restored.toARGB32(), 0xffffcc70);
            return;
          }
          if (scenario.startsWith('alignment interrupted')) {
            await startCaption('First');
            await tapVisible(find.byTooltip('Alignment'));
            expect(find.byTooltip('Align Right'), findsOneWidget);
            if (animated) {
              playback().reportFailure();
              await tester.pumpAndSettle();
              await retryGif();
            } else {
              await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
              await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
              await tester.sendKeyEvent(LogicalKeyboardKey.delete);
              await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
              await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
              await tester.pumpAndSettle();
              expect(_captionPainter(tester).captions, isEmpty);
            }
            await startCaption('Next');
            await tester.pumpAndSettle();
            expect(find.byTooltip('Align Right'), findsNothing);
            await backFromPopup();
            expect(add.hitTestable(), findsOneWidget);
            return;
          }
          if (scenario == 'alignment keyboard') {
            await startCaption('Keys');
            final input = tester.widget<EditableText>(field);
            const selection = TextSelection(baseOffset: 1, extentOffset: 3);
            input.controller.selection = selection;
            ime(240);
            await tester.pumpAndSettle();
            await tapVisible(find.byTooltip('Alignment'));
            await tester.sendKeyEvent(LogicalKeyboardKey.tab, character: '\t');
            await tester.pumpAndSettle();
            await _captureRemix(tester, capture, 'popup-tab.png');
            await tester.sendKeyEvent(
              LogicalKeyboardKey.enter,
              character: '\n',
            );
            await tester.pumpAndSettle();
            await _captureRemix(tester, capture, 'popup-enter.png');
            expect(input.controller.text, 'Keys');
            expect(input.controller.selection, selection);
            expect(input.focusNode.hasFocus, isTrue);
            expect(tester.testTextInput.isVisible, isTrue);
            expect(find.byTooltip('Align Right'), findsNothing);
            expect(
              _captionPainter(tester).captions.single.alignment,
              TextAlign.right,
            );
            await tapVisible(find.byTooltip('Alignment'));
            await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
            await tester.sendKeyEvent(LogicalKeyboardKey.tab);
            await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
            await tester.pumpAndSettle();
            await tester.sendKeyEvent(LogicalKeyboardKey.escape);
            await tester.pumpAndSettle();
            expect(find.byTooltip('Align Right'), findsNothing);
            expect(input.controller.selection, selection);
            expect(
              _captionPainter(tester).captions.single.alignment,
              TextAlign.right,
            );
            await tester.enterText(field, 'Edited\ncaption');
            await tester.pump();
            expect(
              _captionPainter(tester).captions.single.text,
              'Edited\ncaption',
            );
            return;
          }
          if (scenario == 'alignment popup') {
            await startCaption('Colorful');
            ime(240);
            await tester.pumpAndSettle();
            await _captureRemix(tester, capture, 'toolbar-ime.png');
            final trigger = find.byTooltip('Alignment');
            final input = tester.widget<EditableText>(field);
            const selection = TextSelection(baseOffset: 1, extentOffset: 4);
            input.controller.selection = selection;
            await tester.pumpAndSettle();
            final canvas = geometry().image;
            final tools = [
              'Font',
              'Background',
              'Alignment',
              'Color',
            ].map(find.byTooltip).toList();
            final bounds = tools.map(tester.getRect).toList();
            expect(bounds.map((rect) => rect.width).toSet(), hasLength(1));
            void stable() {
              expect(tools.map(tester.getRect), bounds);
              expect(geometry().image, canvas);
              expect(input.focusNode.hasFocus, isTrue);
              expect(input.controller.selection, selection);
              expect(tester.testTextInput.isVisible, isTrue);
            }

            final left = find.byTooltip('Align Left');
            final center = find.byTooltip('Align Center');
            final right = find.byTooltip('Align Right');
            for (final action in ['outside', 'back', 'select']) {
              expect(left, findsNothing);
              await tapVisible(trigger);
              stable();
              expect(tester.getBottomLeft(center).dy, lessThan(bounds[2].top));
              expect(
                tester.getCenter(center).dx,
                closeTo(bounds[2].center.dx, 1),
              );
              expect(tester.getCenter(left).dy, tester.getCenter(right).dy);
              expect(
                tester
                    .getSemantics(center)
                    .getSemanticsData()
                    .flagsCollection
                    .isSelected,
                ui.Tristate.isTrue,
              );
              if (action == 'outside') {
                await _captureRemix(tester, capture, 'popup-ime.png');
                await tester.tapAt(const Offset(20, 130));
              } else if (action == 'back') {
                await tester.binding.handlePopRoute();
              } else {
                await tapVisible(right);
              }
              await tester.pumpAndSettle();
              stable();
              expect(left, findsNothing);
              expect(
                _captionPainter(tester).captions.single.alignment,
                action == 'select' ? TextAlign.right : TextAlign.center,
              );
            }
            expect(find.byIcon(Icons.format_align_right), findsOneWidget);
            await _captureRemix(tester, capture, 'aligned-ime.png');
            return;
          }
          if (scenario.startsWith('picker ')) {
            await startCaption('Colorful');
            await tapVisible(find.byTooltip('Color'));
            await tapVisible(find.byTooltip('Pink'));
            await tapVisible(find.byTooltip('Custom Color'));
            await tapVisible(find.byKey(const ValueKey('remix-opacity')));
            await _captureRemix(tester, capture, '$scenario.png');
            final dialog = find.byType(KurumiDialog);
            final cancelButton = find.widgetWithText(OutlinedButton, 'Cancel');
            final applyButton = find.widgetWithText(FilledButton, 'Apply');
            expect(cancelButton, findsOneWidget);
            final cancelRect = tester.getRect(cancelButton);
            final applyRect = tester.getRect(applyButton);
            expect(cancelRect.size, applyRect.size);
            if (scenario == 'picker layout') {
              expect(cancelRect.right, lessThan(applyRect.left));
              expect(cancelRect.top, applyRect.top);
            } else if (scenario == 'picker fallback') {
              expect(cancelRect.bottom, lessThan(applyRect.top));
            }
            expect(
              tester.getSize(find.byKey(const ValueKey('remix-sv'))).height,
              132,
            );
            expect(
              tester.getTopLeft(find.text('Opacity')).dx,
              lessThan(tester.getTopLeft(find.text('50%')).dx),
            );
            final ramp = tester.widget<DecoratedBox>(
              find.byKey(const ValueKey('remix-alpha-ramp')),
            );
            final gradient = (ramp.decoration as BoxDecoration).gradient!;
            expect(gradient.colors.first.a, 0);
            expect(gradient.colors.last.toARGB32(), 0xffff809c);
            final hex = find.descendant(of: dialog, matching: field);
            await tester.enterText(hex, '12');
            await tester.pumpAndSettle();
            final invalid = find.text('Enter six hex digits (0–9, A–F).');
            expect(invalid, findsNothing);
            await tapVisible(applyButton);
            expect(invalid, findsOneWidget);
            await tester.ensureVisible(invalid);
            await tester.pumpAndSettle();
            await _captureRemix(tester, capture, '$scenario-invalid.png');
            expect(find.text('#'), findsOneWidget);
            for (final value in ['#ab12cd', 'ab12cd']) {
              await tester.enterText(hex, value);
              await tester.pumpAndSettle();
              expect(
                tester.widget<EditableText>(hex).controller.text,
                'AB12CD',
              );
              expect(invalid, findsNothing);
              expect(
                _captionPainter(tester).captions.single.color.toARGB32(),
                0x80ab12cd,
              );
            }
            await tapVisible(cancelButton);
            expect(
              _captionPainter(tester).captions.single.color.toARGB32(),
              0xffff809c,
            );
            return;
          }
          if (scenario.endsWith('choice edges')) {
            await startCaption('Colorful');
            for (final (label, first) in [
              ('Font', find.byType(ChoiceChip).first),
              ('Background', find.byTooltip('Plain')),
              ('Color', find.byTooltip('White')),
              ('Draw', find.byTooltip('White')),
            ]) {
              if (label == 'Draw') await tapTool('Draw');
              await tapVisible(
                find.byTooltip(label == 'Draw' ? 'Color' : label),
              );
              final scroll = find
                  .ancestor(of: first, matching: find.byType(Scrollable))
                  .first;
              final position = tester.state<ScrollableState>(scroll).position;
              for (final (name, fraction) in [
                ('start', 0.0),
                ('middle', .5),
                ('end', 1.0),
              ]) {
                position.jumpTo(position.maxScrollExtent * fraction);
                await tester.pumpAndSettle();
                final bounds = tester.getRect(scroll);
                for (final start in [true, false]) {
                  final fade = find.byKey(
                    ValueKey(start ? 'remix-fade-start' : 'remix-fade-end'),
                  );
                  final visible = start
                      ? position.extentBefore > 0
                      : position.extentAfter > 0;
                  expect(
                    fade,
                    visible ? findsOneWidget : findsNothing,
                    reason: '$label $name',
                  );
                  if (visible) {
                    final rect = tester.getRect(fade);
                    expect(
                      start ? rect.left : rect.right,
                      start ? bounds.left : bounds.right,
                    );
                    expect(rect.width, lessThan(bounds.width / 2));
                    if (label == 'Color' || label == 'Draw') {
                      for (final preset in presets) {
                        final circle = Rect.fromCircle(
                          center: tester.getCenter(find.byTooltip(preset)),
                          radius: 14,
                        );
                        if (bounds.contains(circle.topLeft) &&
                            bounds.contains(circle.bottomRight)) {
                          expect(
                            rect.overlaps(circle),
                            isFalse,
                            reason: '$label $name $preset',
                          );
                        }
                      }
                    }
                  }
                }
                await _captureRemix(
                  tester,
                  capture,
                  '$scenario-$label-$name.png',
                );
                if (position.maxScrollExtent == 0) break;
              }
              await tapVisible(find.byTooltip('Back'));
            }
            return;
          }
          if (scenario.endsWith('palette')) {
            for (final tool in [RemixTool.text, RemixTool.draw]) {
              if (tool == RemixTool.text) {
                await startCaption('Colorful');
              } else {
                await tapTool('Draw');
              }
              final panel = find.byKey(ValueKey(tool));
              final toolbar = tester.getRect(panel);
              await tapVisible(find.byTooltip('Color'));
              expect(tester.getRect(panel), toolbar);
              final back = find.byTooltip('Back');
              final custom = find.byTooltip('Custom Color');
              expect(find.text('Custom Color'), findsNothing);
              final left = tester.getRect(back);
              final right = tester.getRect(custom);
              expect(left.right, lessThan(right.left));
              expect(left.center.dy, right.center.dy);
              final first = find.byTooltip('White');
              final last = find.byTooltip('Blue');
              final start = tester.getCenter(first);
              expect(start.dy, left.center.dy);
              expect(first.hitTestable(), findsOneWidget);
              expect(last.hitTestable(), wide ? findsOneWidget : findsNothing);
              await tester.drag(find.byTooltip('Pink'), const Offset(-140, 0));
              await tester.pumpAndSettle();
              expect(
                tester.getCenter(first),
                wide ? equals(start) : isNot(start),
              );
              expect(last.hitTestable(), findsOneWidget);
              expect(tester.getRect(back), left);
              expect(tester.getRect(custom), right);
              await tapVisible(last);
              await _captureRemix(
                tester,
                capture,
                '$scenario-${tool.name}-blue.png',
              );
              await tapVisible(custom);
              await tester.enterText(
                find.descendant(of: find.byType(KurumiDialog), matching: field),
                '8E30CE',
              );
              await tester.pump();
              await tapVisible(find.text('Apply'));
              final data = tester.getSemantics(custom).getSemanticsData();
              expect(data.tooltip, 'Custom Color');
              expect(data.flagsCollection.isSelected, ui.Tristate.isTrue);
              expect(data.value, '#8E30CE');
              await _captureRemix(
                tester,
                capture,
                '$scenario-${tool.name}-custom.png',
              );
              await tapVisible(back);
              expect(tester.getRect(panel), toolbar);
            }
            return;
          }
          if (scenario == 'colors') {
            await startCaption('Colorful');
            await tapVisible(find.byTooltip('Color'));
            expect(find.byType(KurumiDialog), findsNothing);
            void checkColors(String selected) {
              for (final name in presets) {
                final data = tester
                    .getSemantics(find.byTooltip(name))
                    .getSemanticsData();
                expect(data.tooltip, name);
                expect(
                  data.flagsCollection.isSelected,
                  name == selected ? ui.Tristate.isTrue : ui.Tristate.isFalse,
                );
              }
            }

            checkColors('White');
            await tapVisible(find.byTooltip('Black'));
            checkColors('Black');
            expect(_captionPainter(tester).captions.single.color, Colors.black);
            expect(
              find.descendant(
                of: find.byTooltip('Black'),
                matching: find.byIcon(Icons.check),
              ),
              findsOneWidget,
            );
            await _captureRemix(tester, capture, 'quick-colors.png');
            ime(240);
            await tester.pumpAndSettle();
            expect(
              find.byTooltip('Black').hitTestable(),
              findsOneWidget,
            );
            expect(
              find.byTooltip('Custom Color').hitTestable(),
              findsOneWidget,
            );
            await _captureRemix(tester, capture, 'quick-colors-ime.png');
            ime(0);
            await tester.pumpAndSettle();
            await tapVisible(find.byTooltip('Custom Color'));
            final hex = find.descendant(
              of: find.byType(KurumiDialog),
              matching: field,
            );
            await tester.enterText(hex, '123');
            await tester.pump();
            await tester.testTextInput.receiveAction(TextInputAction.done);
            await tester.pumpAndSettle();
            expect(
              find.text('Enter six hex digits (0–9, A–F).'),
              findsOneWidget,
            );
            await tester.enterText(hex, '#ABCDEF');
            await tester.pump();
            expect(
              _captionPainter(tester).captions.single.color.toARGB32(),
              0xffabcdef,
            );
            await tapVisible(find.text('Cancel'));
            expect(_captionPainter(tester).captions.single.color, Colors.black);
            await tester.binding.handlePopRoute();
            await tester.pumpAndSettle();
            expect(field, findsOneWidget);
            await tapTool('Draw');
            await tapVisible(find.byTooltip('Color'));
            await tapVisible(find.byTooltip('Gold'));
            await tapVisible(find.byTooltip('Custom Color'));
            await tester.enterText(hex, '#abcdef');
            await tester.pump();
            await tapVisible(find.byKey(const ValueKey('remix-opacity')));
            expect(
              tester
                  .widget<RemixColors>(find.byType(RemixColors))
                  .color
                  .toARGB32(),
              0x80abcdef,
            );
            await tapVisible(find.text('Cancel'));
            checkColors('Gold');
            await tapVisible(find.byTooltip('Custom Color'));
            expect(
              tester
                  .widget<Slider>(find.byKey(const ValueKey('remix-opacity')))
                  .value,
              1,
            );
            await tapVisible(find.byKey(const ValueKey('remix-opacity')));
            await tapVisible(find.text('Apply'));
            await tapVisible(find.byTooltip('Blue'));
            checkColors('Blue');
            await _captureRemix(tester, capture, 'quick-ink.png');
            await tester.tapAt(geometry().image.topLeft + const Offset(50, 50));
            await tester.pump();
            expect(
              _captionPainter(tester).strokes.single.pen.color.toARGB32(),
              0x8089caff,
            );
            return;
          }

          if (scenario == 'lost result') {
            await startCaption('Recover');
            await _renderRemixResult(tester);
            await _saveRemixResult(tester);
            final saved = library.list().singleWhere((item) => item.editorMade);
            await tester.runAsync(() => library.delete(original.reference));
            library.notifyBackupRestore(replaced: false);
            await tester.pumpAndSettle();
            expect(_remixResultOpen, findsOneWidget);
            await openSaved(saved);
            await tester.pumpAndSettle();
            await _pageViewController(tester).expandToSnapPoint();
            await tester.pumpAndSettle();
            await tapVisible(find.byIcon(Icons.more_horiz));
            await tapVisible(find.text('Delete'));
            await tester.runAsync(() async {
              await tester.tap(find.text('Delete').hitTestable());
              await pumpUntil(
                tester,
                () => find.byType(RemixResult).evaluate().isNotEmpty,
                reason: 'return from deleting the saved copy',
              );
            });
            await tester.pumpAndSettle();
            expect(library.list(), isEmpty);
            expect(find.text('Save to Local Media'), findsOneWidget);
            await tapVisible(find.text('Edit'));
            expect(_captionPainter(tester).captions.single.text, 'Recover');
            await _renderRemixResult(tester);
            expect(_remixResultOpen, findsNothing);
            await decodedPreview();
            await _captureRemix(tester, capture, 'recover-preview.png');
            await _shareUnsavedRemix(tester, false);
            await tester.binding.handlePopRoute();
            await tester.pumpAndSettle();
            await tester.binding.handlePopRoute();
            await tester.pumpAndSettle();
            expect(find.text('Discard Changes?'), findsOneWidget);
            await _captureRemix(tester, capture, 'recover-confirm.png');
            await tapVisible(find.text('Keep Editing'));
            await _renderRemixResult(tester);
            await _saveRemixResult(tester);
            final restored = library.list().single;
            expect(restored.id, isNot(saved.id));
            expect(restored.reference, saved.reference);
            await openSaved(restored);
            return;
          }

          if (scenario == 'preview') {
            await startCaption('Editable');
            expect(find.text('Preview'), findsOneWidget);
            for (final system in [true, false]) {
              await _renderRemixResult(tester);
              expect(find.text('Edit'), findsOneWidget);
              await tapVisible(find.text('Original Image'));
              expect(find.byType(RemixResult), findsOneWidget);
              if (system) {
                await tester.binding.handlePopRoute();
              } else {
                await tester.tap(find.byTooltip('Back'));
              }
              await tester.pumpAndSettle();
              expect(_captionPainter(tester).captions.single.text, 'Editable');
              expect(library.list(), hasLength(1));
            }
            await _renderRemixResult(tester);
            await _saveRemixResult(tester);
            await tapVisible(find.text('Edit'));
            await tapTool('Draw');
            await tester.tapAt(geometry().image.topLeft + const Offset(36, 36));
            await tester.pump();
            await tester.tap(cancel);
            await tester.pumpAndSettle();
            await tapVisible(find.text('Keep Editing'));
            await tapVisible(find.byTooltip('Undo'));
            await tapTool('Draw');
            await tester.binding.handlePopRoute();
            await tester.pumpAndSettle();
            expect(find.byType(CaptionEditorPage), findsNothing);
            expect(library.list(), hasLength(2));
            return;
          }

          if (scenario.endsWith('toggle')) {
            void expectNeutral() {
              for (final tool in RemixTool.values) {
                expect(find.byKey(ValueKey(tool)), findsNothing);
              }
              expect(field, findsNothing);
              expect(tester.testTextInput.isVisible, isFalse);
              expect(_captionPainter(tester).selectedId, isNull);
              expect(_captionPainter(tester).cropOverlay, isNull);
              expect(add.hitTestable(), findsOneWidget);
            }

            await tapTool('Draw');
            final point = geometry().image.center;
            await tester.dragFrom(point, const Offset(36, 8));
            await tester.pumpAndSettle();
            final stroke = _captionPainter(tester).strokes.single;
            await tapTool('Draw');
            expectNeutral();
            await tester.tapAt(point);
            await tester.pumpAndSettle();
            expect(_captionPainter(tester).strokes.single, stroke);
            await tapTool('Draw');
            await tapVisible(find.byTooltip('Undo'));
            expect(_captionPainter(tester).strokes, isEmpty);
            await tapVisible(find.byTooltip('Redo'));
            await tapTool('Crop');
            await tester.dragFrom(
              geometry().image.centerLeft + const Offset(3, 0),
              const Offset(60, 0),
            );
            await tester.pumpAndSettle();
            final crop = _captionPainter(tester).cropOverlay!;
            expect(crop.left, greaterThan(0));
            await tapVisible(find.byTooltip('Mirror'));
            await tapTool('Crop');
            expectNeutral();
            expect(_captionPainter(tester).frame!.crop, crop);
            expect(_captionPainter(tester).frame!.mirror, isTrue);
            await tapTool('Crop');
            expect(_captionPainter(tester).cropOverlay, crop);
            await tapTool('Crop');
            expectNeutral();

            await startCaption('Keep');
            ime(wide ? 220 : 240);
            await tester.pumpAndSettle();
            await tapVisible(find.byTooltip('Alignment'));
            await tapVisible(find.byTooltip('Align Left'));
            await tapVisible(find.byTooltip('Background'));
            await tapVisible(find.byTooltip('Speech'));
            expect(find.byIcon(Icons.title), findsNothing);
            expect(add, findsNothing);
            expect(find.widgetWithText(TextButton, 'Draw'), findsNothing);
            expect(find.widgetWithText(TextButton, 'Crop'), findsNothing);
            await _captureRemix(tester, capture, '$scenario-active.png');
            await tapVisible(find.byTooltip('Back'));
            expect(
              tester.widget<EditableText>(field).focusNode.hasFocus,
              isTrue,
            );
            final visible = geometry().image.intersect(geometry().viewport);
            await tester.tapAt(visible.topLeft + const Offset(12, 8));
            await tester.pumpAndSettle();
            expectNeutral();
            ime(0);
            await tester.pumpAndSettle();
            final kept = _captionPainter(tester).captions.single;
            expect(kept.text, 'Keep');
            expect(kept.alignment, TextAlign.left);
            expect(kept.background, CaptionBackground.speech);
            await tester.tapAt(_captionPoint(tester, kept));
            await tester.pumpAndSettle();
            expect(tester.widget<EditableText>(field).controller.text, 'Keep');
            await backFromPopup();
            expectNeutral();
            await startCaption('');
            await backFromPopup();
            expectNeutral();
            expect(_captionPainter(tester).captions.single.text, 'Keep');
            expect(_captionPainter(tester).strokes.single, stroke);
            expect(_captionPainter(tester).frame!.crop, crop);
            return;
          }

          if (scenario.endsWith('lines')) {
            await startCaption('A');
            ime(wide ? 220 : 240);
            await tester.pumpAndSettle();
            final prefix = wide ? 'wide' : 'compact';
            final height = tester.getSize(field).height;
            final state = tester.state<EditableTextState>(field);
            final editable = state.renderEditable;
            Offset caret(int offset) => editable.localToGlobal(
              editable
                  .getLocalRectForCaret(TextPosition(offset: offset))
                  .center,
            );
            expect(state.widget.textAlign, TextAlign.left);
            expect(
              _captionPainter(tester).captions.single.alignment,
              TextAlign.center,
            );
            expect(find.byIcon(Icons.title), findsNothing);
            await tapVisible(find.byTooltip('Alignment'));
            await tapVisible(find.byTooltip('Align Right'));
            for (final line in ['words with spaces ' * 6, 'W' * 120]) {
              await tester.enterText(field, line);
              await tester.pumpAndSettle();
              expect(state.widget.textAlign, TextAlign.left);
              expect(
                _captionPainter(tester).captions.single.alignment,
                TextAlign.right,
              );
              expect(tester.getSize(field).height, height);
              expect(caret(0).dy, caret(line.length).dy);
              expect(
                caret(line.length).dx,
                inInclusiveRange(12, wide ? 888 : 308),
              );
              expect(_captionPainter(tester).captions.single.text, line);
              if (line.startsWith('words')) {
                await _captureRemix(tester, capture, '$prefix-long.png');
              }
              tester.testTextInput.updateEditingValue(
                TextEditingValue(
                  text: line,
                  selection: const TextSelection.collapsed(offset: 0),
                ),
              );
              await tester.pumpAndSettle();
              expect(caret(0).dx, inInclusiveRange(12, wide ? 888 : 308));
            }
            await tester.enterText(field, 'First');
            await tester.pumpAndSettle();
            // The platform inserts the newline before delivering its action.
            expect(state.widget.keyboardType, TextInputType.multiline);
            expect(state.widget.textInputAction, TextInputAction.newline);
            tester.testTextInput.updateEditingValue(
              const TextEditingValue(
                text: 'First\n',
                selection: TextSelection.collapsed(offset: 6),
              ),
            );
            await tester.testTextInput.receiveAction(TextInputAction.newline);
            expect(state.widget.focusNode.hasFocus, isTrue);
            await tester.pumpAndSettle();
            expect(state.widget.controller.text, 'First\n');
            const pasted = 'A longer line\n\nShort';
            tester.testTextInput.updateEditingValue(
              const TextEditingValue(
                text: pasted,
                selection: TextSelection.collapsed(offset: pasted.length),
              ),
            );
            await tester.pumpAndSettle();
            expect(_captionPainter(tester).captions.single.text, pasted);
            expect(
              caret(pasted.length).dy - caret(0).dy,
              closeTo(editable.preferredLineHeight * 2, 1),
            );
            await tester.enterText(field, 'A longer line\nShort');
            await tester.pumpAndSettle();
            final current = _captionPainter(tester);
            final block = current.captions.single;
            final layout = CaptionLayout(
              block,
              captionImageSize(current.image),
            );
            final bottom =
                _captionPoint(tester, block).dy +
                layout.bounds.bottom *
                    geometry().image.width /
                    current.image.width;
            layout.dispose();
            expect(
              bottom,
              lessThanOrEqualTo(
                tester
                        .getTopLeft(find.byKey(const ValueKey(RemixTool.text)))
                        .dy +
                    .01,
              ),
            );
            for (final (name, alignment) in [
              ('left', TextAlign.left),
              ('center', TextAlign.center),
              ('right', TextAlign.right),
            ]) {
              await tapVisible(find.byTooltip('Alignment'));
              await tester.tap(
                find.byTooltip(
                  'Align ${name[0].toUpperCase()}${name.substring(1)}',
                ),
              );
              await tester.pumpAndSettle();
              expect(state.widget.focusNode.hasFocus, isTrue);
              expect(state.widget.textAlign, TextAlign.left);
              expect(caret(0).dx, closeTo(tester.getTopLeft(field).dx, 2));
              expect(
                caret('A longer line\n'.length).dx,
                closeTo(caret(0).dx, 1),
              );
              expect(
                _captionPainter(tester).captions.single.alignment,
                alignment,
              );
              await _captureRemix(tester, capture, '$prefix-$name.png');
            }
            await tapVisible(find.byTooltip('Background'));
            await tapVisible(find.byTooltip('Speech'));
            await tapVisible(find.byTooltip('Mirror Horizontally'));
            await tapVisible(find.byTooltip('Mirror Vertically'));
            await tapVisible(find.byTooltip('Back'));
            ime(0);
            await tester.pumpAndSettle();
            await backFromPopup();
            final caption = _captionPainter(tester).captions.single;
            await tester.tapAt(_captionPoint(tester, caption));
            await tester.pumpAndSettle();
            expect(
              tester.widget<EditableText>(field).textAlign,
              TextAlign.left,
            );
            expect(
              tester.widget<EditableText>(field).controller.text,
              'A longer line\nShort',
            );
            expect(
              tester.widget<EditableText>(field).focusNode.hasFocus,
              isTrue,
            );
            expect(
              _captionPainter(tester).captions.single.alignment,
              TextAlign.right,
            );
            expect(find.byIcon(Icons.title), findsNothing);
            expect(
              caption.mirrorBackground && caption.mirrorBackgroundVertical,
              isTrue,
            );
            await _captureRemix(tester, capture, '$prefix-reopened.png');
            return;
          }

          if (wide) {
            // A nearby caption's touch padding must not steal a direct hit.
            await startCaption('A');
            ime(220);
            await tester.pumpAndSettle();
            await tapVisible(find.byTooltip('Font'));
            final fonts = [
              for (final font in ['Sans', 'Serif', 'Mono'])
                tester.getRect(find.widgetWithText(ChoiceChip, font)),
            ];
            for (final font in fonts) {
              expect(font.shortestSide, greaterThanOrEqualTo(48));
              expect(fonts.where(font.overlaps), [font]);
            }
            await tapVisible(find.byTooltip('Back'));
            await tapVisible(find.byTooltip('Background'));
            await tester.tap(find.byTooltip('Speech').hitTestable());
            await tester.pumpAndSettle();
            await _captureRemix(tester, capture, 'wide-ime.png');
            await tapVisible(find.byTooltip('Plain'));
            await tapVisible(find.byTooltip('Back'));
            await tester.pumpAndSettle();
            ime(0);
            await tester.pumpAndSettle();
            await backFromPopup();
            final first = _captionPainter(tester).captions.single;
            final point = geometry().image.centerLeft + const Offset(120, 0);
            await moveCaptionTo(first, point);
            await startCaption('Top');
            await backFromPopup();
            final stage = _captionPainter(tester);
            final top = stage.captions.last;
            final dimensions = captionImageSize(stage.image);
            final layout = CaptionLayout(top, dimensions);
            final half =
                layout.bounds.right * geometry().image.width / dimensions.width;
            layout.dispose();
            await moveCaptionTo(top, point + Offset(half + 4, 0));
            await tester.tapAt(point);
            await tester.pumpAndSettle();
            expect(_captionPainter(tester).selectedId, first.id);
            expect(tester.widget<EditableText>(field).controller.text, 'A');
            await tester.enterText(field, 'Top');
            await backFromPopup();
            _invokeZoomAction(tester, 'Edit Top (2)');
            await tester.pumpAndSettle();
            expect(_captionPainter(tester).selectedId, top.id);
            await backFromPopup();
            _invokeZoomAction(tester, 'Edit Top (1)');
            await tester.pumpAndSettle();
            expect(_captionPainter(tester).selectedId, first.id);
            await tester.enterText(field, 'A');
            await tapVisible(find.byTooltip('Background'));
            await tapVisible(find.byTooltip('Speech'));
            await tapVisible(find.byTooltip('Back'));
            await tester.pumpAndSettle();
            await backFromPopup();
            expect(
              _captionPainter(tester).captions.first.background,
              CaptionBackground.speech,
            );
            await _captureRemix(tester, capture, 'wide-editor.png');
            await _renderRemixResult(tester);
            expect(library.list(), hasLength(1));
            await _saveRemixResult(tester);
            final saved = library.list().singleWhere(
              (i) => i.id != original.id,
            );
            expect(saved.format, LocalMediaFormat.gif);
            for (final label in [
              'Open in Local Media',
              'Share',
              'Edit',
            ]) {
              expect(find.text(label).hitTestable(), findsOneWidget);
            }
            await decodedPreview();
            await _captureRemix(tester, capture, 'wide-result.png');
            await openSaved(saved);
            return;
          }

          if (scenario == 'backgrounds') {
            await startCaption('Hey there!');
            ime(240);
            await tester.pumpAndSettle();
            final starting = geometry();
            final fieldRect = tester.getRect(field);
            Future<void> switchPicker(String label) async {
              await tester.tap(find.byTooltip(label).hitTestable());
              for (final ms in [0, 16, 80, 150]) {
                await tester.pump(Duration(milliseconds: ms));
                expect(tester.getRect(field), fieldRect);
                expect(geometry(), starting);
                expect(
                  tester.widget<EditableText>(field).focusNode.hasFocus,
                  isTrue,
                );
              }
            }

            expect(find.text('Sans'), findsNothing);
            expect(find.byTooltip('Speech'), findsNothing);
            await _captureRemix(tester, capture, 'text-actions.png');
            await switchPicker('Font');
            expect(find.text('Sans'), findsOneWidget);
            await _captureRemix(tester, capture, 'font-picker.png');
            await switchPicker('Back');
            await switchPicker('Background');
            expect(find.byTooltip('Color'), findsNothing);
            expect(find.byTooltip('White'), findsNothing);
            final mirror = find.byTooltip('Mirror Horizontally');
            final vertical = find.byTooltip('Mirror Vertically');
            final horizontalRect = tester.getRect(mirror);
            final verticalRect = tester.getRect(vertical);
            expect(horizontalRect.right, lessThanOrEqualTo(verticalRect.left));
            expect(
              tester.getCenter(find.byType(VerticalDivider)).dx,
              lessThan(horizontalRect.left),
            );
            await _captureRemix(tester, capture, 'background-picker.png');
            expect(
              _captionPainter(tester).captions.single.background,
              CaptionBackground.plain,
            );
            for (final (label, kind) in [
              ('Speech', CaptionBackground.speech),
              ('Thought', CaptionBackground.thought),
              ('Shout', CaptionBackground.shout),
              ('Caption', CaptionBackground.caption),
            ]) {
              final control = find.byTooltip(label);
              await tester.ensureVisible(control);
              await tester.pumpAndSettle();
              expect(tester.getRect(mirror), horizontalRect);
              expect(tester.getRect(vertical), verticalRect);
              expect(control.hitTestable(), findsOneWidget);
              await tester.tap(control);
              await tester.pumpAndSettle();
              final caption = _captionPainter(tester).captions.single;
              expect(caption.background, kind);
              expect(caption.color, Colors.black);
              expect(geometry().image.size, starting.image.size);
              final layout = CaptionLayout(
                caption,
                captionImageSize(_captionPainter(tester).image),
              );
              final boxBottom =
                  _captionPoint(tester, caption).dy +
                  layout.bounds.bottom *
                      geometry().image.width /
                      _captionPainter(tester).image.width;
              layout.dispose();
              expect(
                boxBottom,
                lessThanOrEqualTo(
                  tester
                          .getTopLeft(
                            find.byKey(const ValueKey(RemixTool.text)),
                          )
                          .dy +
                      .01,
                ),
              );
              expect(mirror.hitTestable(), findsOneWidget);
              await tester.tap(mirror);
              await tester.pumpAndSettle();
              expect(
                _captionPainter(tester).captions.single.mirrorBackground,
                isTrue,
              );
              expect(
                tester.widget<EditableText>(field).focusNode.hasFocus,
                isTrue,
              );
              await tapVisible(vertical);
              final both = _captionPainter(tester).captions.single;
              expect(both.mirrorBackgroundVertical, isTrue);
              expect(both.mirrorBackground, isTrue);
              await _captureRemix(tester, capture, 'text-${kind.name}-ime.png');
              await tapVisible(vertical);
              await tester.tap(mirror);
              await tester.pumpAndSettle();
            }
            await tapVisible(find.byTooltip('Thought'));
            await tapVisible(vertical);
            await _captureRemix(tester, capture, 'vertical.png');
            await tester.enterText(field, 'What if...\nTomorrow?');
            await tester.pumpAndSettle();
            await tester.tap(mirror);
            await tester.pumpAndSettle();
            await tester.binding.handlePopRoute();
            await tester.pumpAndSettle();
            expect(find.byTooltip('Background'), findsOneWidget);
            await backFromPopup();
            ime(0);
            await tester.pumpAndSettle();
            final thought = _captionPainter(tester).captions.single;
            expect(thought.text, contains('\n'));
            await moveCaptionTo(thought, geometry().image.center);
            final moved = _captionPainter(tester).captions.single;
            expect(moved.background, CaptionBackground.thought);
            expect(moved.mirrorBackground, isTrue);
            expect(moved.mirrorBackgroundVertical, isTrue);
            await tester.tapAt(_captionPoint(tester, moved));
            await tester.pumpAndSettle();
            expect(
              tester.widget<EditableText>(field).controller.text,
              thought.text,
            );
            await tapVisible(find.byTooltip('Background'));
            await tester.tap(find.byTooltip('Plain').hitTestable());
            await tester.pumpAndSettle();
            expect(_captionPainter(tester).captions.single.color, Colors.white);
            await tester.tap(find.byTooltip('Speech'));
            await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
            await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
            await tester.sendKeyEvent(LogicalKeyboardKey.delete);
            await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
            await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
            await tester.pumpAndSettle();
            expect(_captionPainter(tester).captions, isEmpty);
            return;
          }
          if (scenario == 'tall') {
            final initial = geometry();
            expect(initial.viewport.bottom, 616);
            expect(initial.image.bottom, initial.viewport.bottom);
            await _captureRemix(tester, capture, 'floating-tall.png');
            final boundary =
                capture.currentContext!.findRenderObject()!
                    as RenderRepaintBoundary;
            await tester.runAsync(() async {
              final image = await boundary.toImage();
              try {
                final pixels = (await image.toByteData())!;
                for (final y in [450, 535, 572, 606]) {
                  final offset = (y * image.width + 106) * 4;
                  expect(
                    pixels.getUint32(offset),
                    0x1a7f5cff,
                    reason: 'image at y=$y',
                  );
                }
              } finally {
                image.dispose();
              }
            });
            await tapTool('Draw');
            final swatch = find.byKey(const ValueKey('remix-stroke-size'));
            expect(tester.getSize(swatch), const Size.square(4));
            final sliderRect = tester.getRect(find.byType(Slider));
            await tester.tapAt(sliderRect.centerRight - const Offset(26, 0));
            await tester.pump();
            expect(tester.getSize(swatch).width, greaterThan(4));
            expect(geometry(), initial);
            await _captureRemix(tester, capture, 'floating-draw.png');
            const gap = Offset(106, 610);
            await tester.dragFrom(gap, const Offset(12, -96));
            await tester.pumpAndSettle();
            expect(
              _captionPainter(tester).strokes.single.points.first.dy,
              greaterThan(345),
            );
            await tapTool('Crop');
            expect(geometry().image, initial.image);
            await tester.dragFrom(gap, const Offset(0, -144));
            await tester.pumpAndSettle();
            expect(_captionPainter(tester).cropOverlay!.bottom, 260);
            expect(geometry().image, initial.image);
            await _captureRemix(tester, capture, 'floating-crop.png');
            return;
          }

          if (scenario != 'captions') {
            final initial = geometry();
            final combined = scenario == 'combined' || animated;
            if (animated) {
              final first = _captionPainter(tester).image;
              await tester.runAsync(
                () => pumpUntil(
                  tester,
                  () => !identical(first, _captionPainter(tester).image),
                  reason: 'GIF advances in editor',
                ),
              );
              expect(_captionPainter(tester).transparent, isTrue);
            }
            if (combined) {
              await startCaption('');
              ime(240);
              await tester.pumpAndSettle();
              await tester.enterText(field, 'Remix');
              await tester.pumpAndSettle();
              final panel = find.byKey(const ValueKey(RemixTool.text));
              final visible = initial.image.intersect(
                Rect.fromLTRB(0, 0, 320, tester.getTopLeft(panel).dy),
              );
              expect(
                _captionPoint(
                  tester,
                  _captionPainter(tester).captions.single,
                ).dy,
                closeTo(visible.center.dy, .01),
              );
              await tapVisible(find.byTooltip('Font'));
              await tester.ensureVisible(find.text('Caveat'));
              await tester.tap(find.text('Caveat').hitTestable());
              await tapVisible(find.byTooltip('Back'));
              await tester.pump();
              ime(0);
              await tester.pumpAndSettle();
              await tapVisible(find.byTooltip('Color'));
              await tapVisible(find.byTooltip('Custom Color'));
              final hex = find.descendant(
                of: find.byType(KurumiDialog),
                matching: find.byType(EditableText),
              );
              if (!animated) {
                final opacity = find.byKey(const ValueKey('remix-opacity'));
                await tester.ensureVisible(opacity);
                await tester.pumpAndSettle();
                await tester.tap(opacity);
                await tester.pump();
                expect(tester.widget<Slider>(opacity).value, .5);
              }
              await tester.enterText(hex, '2456AB');
              ime(240);
              await tester.pumpAndSettle();
              await tester.ensureVisible(find.text('Apply'));
              await tester.pumpAndSettle();
              expect(
                tester.getBottomLeft(find.text('Apply')).dy,
                lessThanOrEqualTo(400),
              );
              await tester.tap(find.text('Apply').hitTestable());
              ime(0);
              await tester.pumpAndSettle();
              expect(
                _captionPainter(tester).captions.single.color.toARGB32(),
                animated ? 0xff2456ab : 0x802456ab,
              );
              await tester.ensureVisible(find.byTooltip('Pink'));
              await tester.tap(find.byTooltip('Pink').hitTestable());
              await tester.pumpAndSettle();
              if (!animated) {
                await _captureRemix(tester, capture, 'text-checker.png');
              }
              await tapVisible(find.byTooltip('Back'));
              await tester.pump();
              ime(240);
              await tester.pumpAndSettle();
              final caption = _captionPainter(tester).captions.single;
              expect(caption.font, CaptionFont.caveat);
              expect(
                caption.color.toARGB32(),
                animated ? 0xffff809c : 0x80ff809c,
              );
              await _captureRemix(tester, capture, 'floating-text.png');
              await tapTool('Draw');
              expect(field, findsNothing);
              ime(0);
              await tester.pumpAndSettle();
              await tester.tapAt(_captionPoint(tester, caption));
              await tester.pumpAndSettle();
              expect(
                tester.widget<EditableText>(field).controller.text,
                'Remix',
              );
              expect(geometry(), initial);
              await backFromPopup();
              final lowPoint = initial.image.bottomCenter - const Offset(0, 22);
              await moveCaptionTo(caption, lowPoint);
              await tapTool('Draw');
              await tester.tapAt(lowPoint);
              await tester.pumpAndSettle();
              expect(_captionPainter(tester).selectedId, caption.id);
              await tester.enterText(field, 'Lower');
              await tester.pumpAndSettle();
              final lower = _captionPainter(tester).captions.single;
              void expectRevealed() {
                final current = geometry();
                final layout = CaptionLayout(
                  lower,
                  captionImageSize(_captionPainter(tester).image),
                );
                final scale =
                    current.image.width / _captionPainter(tester).image.width;
                final bottom =
                    _captionPoint(tester, lower).dy +
                    layout.bounds.bottom * scale;
                layout.dispose();
                expect(
                  bottom,
                  closeTo(tester.getTopLeft(panel).dy, .01),
                  reason: 'lower-edge selection fits exactly above the editing panel',
                );
                expect(current.image.size, initial.image.size);
                expect(current.camera.zoom, initial.camera.zoom);
                expect(current.camera.focus, initial.camera.focus);
                expect(_captionPainter(tester).captions.single, same(lower));
              }

              expectRevealed();
              final sheetView = geometry().image;
              await _captureRemix(tester, capture, 'reveal-sheet.png');
              ime(240);
              await tester.pumpAndSettle();
              expectRevealed();
              for (final tool in ['Text', 'Draw', 'Crop']) {
                expect(find.widgetWithText(TextButton, tool), findsNothing);
              }
              await _captureRemix(tester, capture, 'reveal-ime.png');
              await tester.tapAt(_captionPoint(tester, lower));
              await tester.pumpAndSettle();
              expect(_captionPainter(tester).selectedId, lower.id);
              ime(0);
              await tester.pumpAndSettle();
              expect(geometry().image, sheetView);
              await backFromPopup();
              expect(add.hitTestable(), findsOneWidget);
              expect(geometry(), initial);
              await tester.tapAt(lowPoint);
              await tester.pumpAndSettle();
              ime(240);
              await tester.pumpAndSettle();
              await tester.enterText(field, List.filled(10, 'Line').join('\n'));
              await tester.pumpAndSettle();
              final tall = _captionPainter(tester).captions.single;
              expect(
                _captionPoint(tester, tall).dy,
                closeTo(
                  (initial.viewport.top + tester.getTopLeft(panel).dy) / 2,
                  .01,
                ),
              );
              await tester.enterText(field, 'Lower');
              await tester.pumpAndSettle();
              await tapTool('Draw');
              expect(geometry(), initial);
              ime(0);
              await tester.pumpAndSettle();
              await tester.tapAt(lowPoint);
              await tester.pumpAndSettle();
              ime(240);
              await tester.pumpAndSettle();
              final beforePan = _captionPainter(tester).captions.single;
              final visiblePoint = _captionPoint(tester, beforePan);
              final autoView = geometry();
              await tester.dragFrom(
                visiblePoint - const Offset(95, 0),
                const Offset(0, 55),
              );
              await tester.pumpAndSettle();
              final manual = geometry();
              expect(manual.image.top, greaterThan(autoView.image.top));
              ime(0);
              await backFromPopup();
              expect(geometry(), manual);
              expect(_captionPainter(tester).captions.single, same(beforePan));
              await tester.dragFrom(
                manual.image.bottomLeft + const Offset(30, -30),
                const Offset(0, 320),
              );
              await tester.pumpAndSettle();
              await moveCaptionTo(
                _captionPainter(tester).captions.single,
                _captionPoint(tester, caption),
              );
              await tapTool('Draw');
            }
            if (scenario == 'draw' || combined) {
              if (!combined) await tapTool('Draw');
              final start = initial.image.centerLeft + const Offset(60, 0);
              final low = initial.image.bottomLeft + const Offset(45, -8);
              final one = await tester.startGesture(low, pointer: 31);
              await one.moveBy(const Offset(24, 0));
              final two = await tester.startGesture(
                low + const Offset(88, 0),
                pointer: 32,
              );
              await two.moveBy(const Offset(24, 0));
              await tester.pump();
              expect(geometry().camera.zoom, greaterThan(1));
              final zoomFocus = geometry().camera.focus;
              await one.moveBy(const Offset(-15, -25));
              await two.moveBy(const Offset(-15, -25));
              await tester.pump();
              expect(geometry().camera.focus, isNot(zoomFocus));
              await two.moveBy(const Offset(-24, 0));
              await two.up();
              await one.up();
              await tester.pump();
              expect(_captionPainter(tester).strokes, isEmpty);
              await tapVisible(find.byTooltip('Color'));
              if (combined) {
                expect(
                  tester.getCenter(find.byTooltip('White')).dy,
                  tester.getCenter(find.byTooltip('Blue')).dy,
                );
                final swatches = [
                  for (final color in presets)
                    tester.getRect(find.byTooltip(color)),
                ];
                for (final swatch in swatches) {
                  expect(swatch.shortestSide, greaterThanOrEqualTo(48));
                  expect(swatches.where(swatch.overlaps), [swatch]);
                }
              }
              await tapVisible(find.byTooltip('Custom Color'));
              await tapVisible(find.byKey(const ValueKey('remix-hue')));
              await tapVisible(find.byKey(const ValueKey('remix-sv')));
              if (combined) {
                await tapVisible(find.byKey(const ValueKey('remix-opacity')));
                await tester.ensureVisible(find.text('Apply'));
                await tester.pumpAndSettle();
                await _captureRemix(tester, capture, 'drawing-checker.png');
                tester
                    .widget<Slider>(find.byKey(const ValueKey('remix-opacity')))
                    .onChanged!(1);
                await tester.pumpAndSettle();
              }
              await tapVisible(find.text('Apply'));
              await tapVisible(find.byTooltip('Back'));
              await tester.pumpAndSettle();
              await tester.tapAt(initial.image.center);
              await tester.pump();
              expect(
                _captionPainter(tester).strokes.single.pen.color,
                isNot(Colors.white),
              );
              await tester.tap(find.byTooltip('Undo'));
              await tester.pump();
              await tapVisible(find.byTooltip('Color'));
              await tapVisible(find.byTooltip('Gold'));
              await tapVisible(find.byTooltip('Back'));
              await tester.pump();
              await tester.drag(find.byType(Slider), const Offset(32, 0));
              await tester.pump();
              await tester.dragFrom(start, const Offset(135, 45));
              await tester.pump();
              final ink = _captionPainter(tester).strokes.single;
              expect(ink.pen.color, const Color(0xffffcc70));
              expect(ink.pen.width, greaterThan(2.4));
              await tester.tap(find.byTooltip('Undo'));
              await tester.pump();
              expect(_captionPainter(tester).strokes, isEmpty);
              await tester.tap(find.byTooltip('Redo'));
              await tester.pump();
              expect(_captionPainter(tester).strokes.single, ink);
              if (combined) {
                await _captureRemix(tester, capture, 'tools-draw.png');
              }
            }
            if (standard) {
              await startCaption('Remix');
            } else if (scenario != 'draw') {
              await tapTool('Crop');
              expect(geometry().viewport, initial.viewport);
              if (scenario != 'mirror') {
                await tester.dragFrom(
                  initial.image.topLeft + const Offset(3, -64),
                  const Offset(80, 0),
                );
                await tester.pump();
                expect(_captionPainter(tester).cropOverlay!.left, 0);
                await tester.dragFrom(
                  initial.image.centerLeft + const Offset(3, 0),
                  const Offset(80, 0),
                );
                await tester.pump();
                expect(_captionPainter(tester).cropOverlay!.left, 48);
              }
              if (scenario != 'crop') {
                for (final value in [true, false, true]) {
                  await tester.tap(find.byTooltip('Mirror'));
                  await tester.pump();
                  expect(_captionPainter(tester).frame!.mirror, value);
                }
              }
              if (combined) {
                await _captureRemix(tester, capture, 'tools-crop.png');
                await tapTool('Draw');
                expect(_captionPainter(tester).frame!.crop.left, 48);
                expect(_captionPainter(tester).strokes, hasLength(1));
                await tapTool('Crop');
                await tester.tap(find.text('Reset'));
                await tester.pump();
                expect(_captionPainter(tester).cropOverlay!.left, 0);
                await tester.binding.handlePopRoute();
                await tester.pumpAndSettle();
                expect(_captionPainter(tester).frame!.crop.left, 48);
                expect(_captionPainter(tester).frame!.mirror, isTrue);
                await tapTool('Crop');
                await tester.tap(find.text('Apply'));
                await tester.pumpAndSettle();
              }
            }
            final composition = _captionPainter(tester);
            if (animated) {
              await tester.runAsync(() async {
                await tester.tap(find.text('Preview').hitTestable());
                await tester.pump();
                await tester.tap(cancel.hitTestable());
                await pumpUntil(
                  tester,
                  () =>
                      tester
                          .widget<FilledButton>(
                            find.widgetWithText(FilledButton, 'Preview'),
                          )
                          .onPressed !=
                      null,
                  reason: 'cancel during animated export',
                );
              });
              expect(library.list(), hasLength(1));
              expect(_captionPainter(tester).frame, same(composition.frame));
            }
            await _renderRemixResult(tester);
            expect(library.list(), hasLength(1));
            expect(find.text('Open in Local Media'), findsNothing);
            await decodedPreview();
            if (combined) {
              await _captureRemix(
                tester,
                capture,
                animated ? 'unsaved-gif-320.png' : 'unsaved-jpeg-320.png',
              );
              await _shareUnsavedRemix(tester, animated);
              expect(library.list(), hasLength(1));
            }
            await _saveRemixResult(tester);
            await tester.runAsync(() async {
              final saved = library.list().singleWhere(
                (item) => item.id != original.id,
              );
              final file = (await library.resolve(saved.reference))!;
              if (animated) {
                expect(saved.format, LocalMediaFormat.gif);
                expect(file.path, endsWith('.gif'));
                expect(saved.probe, (width: 144, height: 192, durationMs: 590));
                expect(saved.tags, original.tags);
                expect(saved.sourceMd5, original.md5);
                final originalFile = (await library.resolve(
                  original.reference,
                ))!;
                expect(await originalFile.readAsBytes(), captionSource);
                final bytes = await file.readAsBytes();
                if (_remixCaptureDirectory.isNotEmpty) {
                  await File('$_remixCaptureDirectory/animated-saved.gif')
                      .writeAsBytes(bytes);
                }
                expect(saved.md5, crypto.md5.convert(bytes).toString());
                expect(
                  saved.reference.sha256,
                  crypto.sha256.convert(bytes).toString(),
                );
                final codec = await ui.instantiateImageCodec(bytes);
                try {
                  expect(codec.frameCount, 3);
                  expect(codec.repetitionCount, 2);
                  for (final (index, delay) in [130, 270, 190].indexed) {
                    final next = await codec.getNextFrame();
                    expect(next.duration.inMilliseconds, delay);
                    expect((next.image.width, next.image.height), (144, 192));
                    final pixels = (await next.image.toByteData())!;
                    next.image.dispose();
                    // Check the moving marker's mirrored position. Some
                    // pixels are covered by the caption and its shadow.
                    final markerX = 124 - index * 32;
                    var visibleBlue = 0;
                    for (var y = 24; y < 40; y++) {
                      for (var x = markerX - 7; x <= markerX + 7; x++) {
                        final pixel = pixels.getUint32((y * 144 + x) * 4);
                        if (((pixel >> 8) & 255) > 224 &&
                            (pixel >> 24) < 120 &&
                            ((pixel >> 16) & 255) < 120 &&
                            (pixel & 255) == 255) {
                          visibleBlue++;
                        }
                      }
                    }
                    expect(visibleBlue, greaterThan(8));
                    final colors = <int>{
                      for (var i = 0; i < pixels.lengthInBytes; i += 4)
                        pixels.getUint32(i),
                    };
                    expect(
                      colors,
                      contains(0xffcc70ff),
                      reason: 'ink on frame $index',
                    );
                    expect(
                      colors.any(
                        (v) =>
                            (v >> 24) > 180 &&
                            ((v >> 16) & 255) < 160 &&
                            ((v >> 8) & 255) > 110,
                      ),
                      isTrue,
                      reason: 'pink caption on frame $index',
                    );
                  }
                } finally {
                  codec.dispose();
                }
                return;
              }
              final jpeg = image_tools.decodeJpg(await file.readAsBytes())!;
              final width = combined || scenario == 'crop' ? 144 : 192;
              expect((jpeg.width, jpeg.height), (width, 192));
              expect(saved.probe, (
                width: width,
                height: 192,
                durationMs: null,
              ));
              if (combined || scenario == 'draw') {
                expect(
                  jpeg.any((p) => p.r > 210 && p.g > 150 && p.b < 145),
                  isTrue,
                );
              }
            });
            expect(find.text('Saved to Local Media'), findsWidgets);
            if (combined) {
              final item = library.list().singleWhere(
                (i) => i.id != original.id,
              );
              final file = (await tester.runAsync(
                () => library.resolve(item.reference),
              ))!;
              expect(
                find.text(animated ? 'GIF · 144 × 192' : 'JPG · 144 × 192'),
                findsOneWidget,
              );
              expect(
                find.text('Local Media · #${original.id}'),
                findsOneWidget,
              );
              final preview = await decodedPreview();
              final provider =
                  tester.widget<Image>(preview).image as ResizeImage;
              expect(
                (provider.imageProvider as MemoryImage).bytes,
                await tester.runAsync(file.readAsBytes),
              );
              // The default test font gives every glyph a full em. Verify
              // scrolling there and the initial fit with the app fonts.
              if (_remixCaptureDirectory.isEmpty) {
                await tester.ensureVisible(
                  find.widgetWithText(OutlinedButton, 'Edit'),
                );
                await tester.pumpAndSettle();
              }
              expect(
                tester
                    .getBottomLeft(
                      find.widgetWithText(OutlinedButton, 'Edit'),
                    )
                    .dy,
                lessThanOrEqualTo(616),
              );
              if (animated) {
                final raw = find.descendant(
                  of: preview,
                  matching: find.byType(RawImage),
                );
                final first = tester.widget<RawImage>(raw).image;
                await tester.runAsync(
                  () => pumpUntil(
                    tester,
                    () => !identical(tester.widget<RawImage>(raw).image, first),
                    reason: 'saved GIF preview advances',
                  ),
                );
              }
              await _captureRemix(
                tester,
                capture,
                animated ? 'animated-result.png' : 'floating-result.png',
              );
              const channel = MethodChannel('dev.fluttercommunity.plus/share');
              MethodCall? request;
              tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
                channel,
                (call) async {
                  request = call;
                  return 'test';
                },
              );
              addTearDown(
                () => tester.binding.defaultBinaryMessenger
                    .setMockMethodCallHandler(channel, null),
              );
              await tapVisible(find.text('Share'));
              await tester.runAsync(
                () => pumpUntil(
                  tester,
                  () => request != null,
                  reason: 'native file share',
                ),
              );
              expect(request!.method, 'share');
              expect((request!.arguments as Map)['paths'], [file.path]);
              expect((request!.arguments as Map)['mimeTypes'], [
                animated ? 'image/gif' : 'image/jpeg',
              ]);
              await tapVisible(find.text('Edit'));
              final restored = _captionPainter(tester);
              if (!animated) expect(restored.image, same(composition.image));
              expect(restored.frame, same(composition.frame));
              expect(restored.captions, orderedEquals(composition.captions));
              expect(restored.strokes, orderedEquals(composition.strokes));
              expect(library.list(), hasLength(2));
            } else {
              if (standard) {
                await tester.runAsync(
                  () => pumpUntil(
                    tester,
                    () => find
                        .byType(RawImage)
                        .evaluate()
                        .any((e) => (e.widget as RawImage).image != null),
                    reason: 'standard result',
                  ),
                );
                await _captureRemix(
                  tester,
                  capture,
                  'floating-result-standard.png',
                );
              }
              if (scenario == 'draw') {
                await tapVisible(find.text('Original Image'));
                expect(find.byType(RemixResult), findsOneWidget);
              }
              await tester.binding.handlePopRoute();
              await tester.pumpAndSettle();
              expect(find.byType(CaptionEditorPage), findsNothing);
              expect(
                _detailsController(tester).currentPost.value,
                original.toPost(),
              );
            }
            return;
          }

          await startCaption('Discard these edits');
          expect(
            _captionPainter(tester).captions.single.text,
            'Discard these edits',
          );
          await tester.tap(cancel.hitTestable());
          await tester.pumpAndSettle();
          expect(find.text('Discard Changes?'), findsOneWidget);
          await _captureRemix(tester, capture, 'discard.png');
          await tapVisible(find.text('Keep Editing'));
          expect(
            _captionPainter(tester).captions.single.text,
            'Discard these edits',
          );
          await backFromPopup();
          expect(find.text('Discard Changes?'), findsNothing);
          await tester.binding.handlePopRoute();
          await tester.pumpAndSettle();
          await tapVisible(find.text('Discard'));
          expect(find.byType(CaptionEditorPage), findsNothing);
          expect(library.list().single.reference, original.reference);
          await _openCaptionFromViewer(tester);
          await _waitForCaption(tester);

          final fitted = geometry();
          final imageSize = captionImageSize(_captionPainter(tester).image);
          expect(fitted.camera.zoom, 1);
          expect(fitted.image.center, fitted.viewport.center);
          expect(
            fitted.image.size.aspectRatio,
            closeTo(imageSize.aspectRatio, 1e-6),
          );
          expect(fitted.image.width, lessThanOrEqualTo(fitted.viewport.width));
          expect(
            fitted.image.height,
            lessThanOrEqualTo(fitted.viewport.height),
          );
          await startCaption('');
          expect(geometry(), fitted);
          await backFromPopup();
          expect(_captionPainter(tester).captions, isEmpty);
          expect(geometry(), fitted);

          for (final blank in ['', '   ']) {
            await startCaption(blank);
            ime(270);
            await tester.pumpAndSettle();
            // Android can dismiss only the IME, without popping the route.
            tester.testTextInput.hide();
            ime(0);
            await tester.pumpAndSettle();
            expect(field, findsNothing);
            expect(_captionPainter(tester).captions, isEmpty);
            expect(_captionPainter(tester).selectedId, isNull);
            expect(geometry(), fitted);
            await startCaption(blank);
            await tester.tapAt(fitted.image.topLeft + const Offset(16, 16));
            await tester.pumpAndSettle();
            expect(field, findsNothing);
            expect(tester.testTextInput.isVisible, isFalse);
            expect(_captionPainter(tester).captions, isEmpty);
            expect(geometry(), fitted);
          }
          await startCaption('');
          final firstId = _captionPainter(tester).captions.single.id;
          expect(geometry(), fitted);
          expect(find.text('Done'), findsNothing);
          expect(find.byTooltip('Cancel'), findsOneWidget);
          expect(remove, findsNothing);
          expect(add, findsNothing);
          var previous = tester.getTopLeft(field).dy;
          for (final inset in [25.0, 60.0, 160.0, 270.0]) {
            ime(inset);
            await tester.pump(const Duration(milliseconds: 16));
            expect(geometry(), fitted);
            final top = tester.getTopLeft(field).dy;
            expect(top, lessThanOrEqualTo(previous));
            previous = top;
          }
          await tester.enterText(field, 'A');
          await tester.pumpAndSettle();
          expect(_captionPainter(tester).captions.single.text, 'A');
          expect(tester.widget<EditableText>(field).focusNode.hasFocus, isTrue);
          await tester.tap(find.byTooltip('Font'));
          await tester.pumpAndSettle();
          await tester.ensureVisible(find.text('Serif'));
          await tester.tap(find.text('Serif').hitTestable());
          await tester.pump();
          expect(
            _captionPainter(tester).captions.single.font,
            CaptionFont.serif,
          );
          expect(remove, findsNothing);
          expect(add, findsNothing);
          await tester.enterText(field, 'First');
          await tester.pump();
          expect(_captionPainter(tester).captions.single.text, 'First');
          await _captureRemix(
            tester,
            capture,
            'remix-still-320-200-typing.png',
          );
          ime(180);
          await tester.pump();
          expect(geometry(), fitted);
          await tester.tapAt(fitted.image.topLeft + const Offset(12, 8));
          await tester.pump();
          expect(field, findsNothing);
          expect(tester.testTextInput.isVisible, isFalse);
          expect(_captionPainter(tester).captions.single.text, 'First');
          expect(geometry(), fitted);
          final toolbar = tester.getRect(add);
          for (final inset in [120.0, 32.0, 0.0]) {
            ime(inset);
            await tester.pump(const Duration(milliseconds: 16));
            expect(tester.getRect(add), toolbar);
            expect(geometry(), fitted);
          }

          final beforeDrag = _captionPainter(tester).captions.single;
          await moveCaptionTo(
            beforeDrag,
            fitted.image.topLeft + const Offset(98, 76),
          );
          final first = _captionPainter(tester).captions.single;
          expect(
            _captionPoint(tester, first),
            fitted.image.topLeft + const Offset(98, 76),
          );
          await startCaption('B');
          await tester.tap(find.byTooltip('Font'));
          await tester.pumpAndSettle();
          await tester.ensureVisible(find.text('Mono'));
          await tester.tap(find.text('Mono').hitTestable());
          await tester.pump();
          final second = _captionPainter(tester).captions.last;
          expect(second.font, CaptionFont.mono);
          await tester.tapAt(_captionPoint(tester, first));
          await tester.pump();
          expect(tester.widget<EditableText>(field).controller.text, 'First');
          expect(_captionPainter(tester).selectedId, firstId);
          await backFromPopup();
          expect(_captionPainter(tester).captions.last, same(second));

          final firstCenter = _captionPoint(tester, first);
          final firstFinger = await tester.startGesture(
            firstCenter,
            pointer: 11,
          );
          final secondFinger = await tester.startGesture(
            firstCenter + const Offset(16, 0),
            pointer: 12,
          );
          await firstFinger.moveTo(firstCenter - const Offset(15, 17));
          await secondFinger.moveTo(firstCenter + const Offset(26, 24));
          await firstFinger.up();
          await secondFinger.up();
          await tester.pump();
          final expanded = _captionPainter(tester).captions.first;
          expect(expanded.size, greaterThan(.14));
          expect(expanded.angle, greaterThan(.35));
          await moveCaptionTo(
            expanded,
            fitted.image.topLeft + const Offset(104, -5),
          );
          final partial = _captionPainter(tester).captions.first;
          expect(partial.center.dy, lessThan(0));
          final layout = CaptionLayout(partial, imageSize);
          try {
            final bottom = [layout.bounds.bottomLeft, layout.bounds.bottomRight]
                .map(
                  (corner) =>
                      layout.center + captionRotate(corner, layout.angle),
                );
            expect(bottom.any((corner) => corner.dy > 0), isTrue);
          } finally {
            layout.dispose();
          }

          final secondCenter = _captionPoint(tester, second);
          final left = await tester.startGesture(secondCenter, pointer: 13);
          final right = await tester.startGesture(
            secondCenter + const Offset(76, 0),
            pointer: 14,
          );
          await right.moveTo(secondCenter + const Offset(18, 0));
          await left.up();
          await right.up();
          await tester.pump();
          final small = _captionPainter(tester).captions.last;
          expect(small.size, lessThan(.026));
          final outsidePoint = fitted.image.topLeft + const Offset(255, -24);
          await moveCaptionTo(small, outsidePoint);
          final outside = _captionPainter(tester).captions.last;
          expect(outside.center.dy, lessThan(-.07));
          expect(fitted.viewport.contains(outsidePoint), isTrue);
          expect(fitted.image.contains(outsidePoint), isFalse);
          await tester.tapAt(outsidePoint);
          await tester.pump();
          expect(tester.widget<EditableText>(field).controller.text, 'B');
          expect(_captionPainter(tester).selectedId, second.id);
          ime(0);
          final cancelledDrag = await tester.startGesture(outsidePoint);
          await cancelledDrag.moveBy(const Offset(-24, 80));
          await tester.pump();
          expect(remove, findsOneWidget);
          await cancelledDrag.cancel();
          await tester.pump();
          expect(_captionPainter(tester).captions, hasLength(2));
          expect(remove, findsNothing);
          await backFromPopup();
          final deleting = _captionPainter(tester).captions.last;
          await moveCaptionTo(deleting, outsidePoint);
          final drop = await tester.startGesture(outsidePoint);
          await drop.moveBy(const Offset(-24, 80));
          await tester.pump();
          expect(remove, findsOneWidget);
          expect(add.hitTestable(), findsNothing);
          expect(find.semantics.byLabel('Draw'), findsNothing);
          await _captureRemix(tester, capture, 'caption-trash.png');
          final trashRect = tester.getRect(remove);
          void checkTrashContrast() {
            final backing =
                tester
                        .widget<DecoratedBox>(
                          find.descendant(
                            of: remove,
                            matching: find.byType(DecoratedBox),
                          ),
                        )
                        .decoration
                    as BoxDecoration;
            final icon = tester.widget<Icon>(
              find.descendant(
                of: remove,
                matching: find.byType(Icon),
              ),
            );
            expect(backing.color!.a, 1);
            final luminances = [
              backing.color!,
              icon.color!,
            ].map((color) => color.computeLuminance() + .05).toList()..sort();
            expect(luminances.last / luminances.first, greaterThanOrEqualTo(3));
          }

          checkTrashContrast();
          expect(trashRect.size, const Size.square(60));
          expect(
            find.descendant(of: remove, matching: find.byType(Material)),
            findsNothing,
          );
          await drop.moveTo(tester.getCenter(remove));
          await tester.pump();
          final scale = find.descendant(
            of: remove,
            matching: find.byType(ScaleTransition),
          );
          expect(tester.widget<ScaleTransition>(scale).scale.value, 1);
          await tester.pump(const Duration(milliseconds: 80));
          expect(
            tester.widget<ScaleTransition>(scale).scale.value,
            inExclusiveRange(1, 1.4),
          );
          await tester.pump(Durations.short4);
          expect(tester.widget<ScaleTransition>(scale).scale.value, 1.4);
          expect(tester.getRect(remove), trashRect);
          checkTrashContrast();
          await _captureRemix(tester, capture, 'caption-trash-ready.png');
          await drop.up();
          await tester.pump();
          expect(field, findsNothing);
          expect(tester.testTextInput.isVisible, isFalse);
          expect(_captionPainter(tester).selectedId, isNull);
          expect(_captionPainter(tester).captions.single, same(partial));

          await startCaption('Discard from keyboard');
          await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
          await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
          await tester.sendKeyEvent(LogicalKeyboardKey.delete);
          await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
          await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
          await tester.pump();
          expect(field, findsNothing);
          expect(_captionPainter(tester).captions.single, same(partial));

          await startCaption('Outside');
          await backFromPopup();
          await moveCaptionTo(
            _captionPainter(tester).captions.last,
            outsidePoint,
          );
          final captions = _captionPainter(tester).captions;
          expect(captions.last.center.dy, lessThan(-.07));
          await _captureRemix(
            tester,
            capture,
            'remix-still-320-200-canvas.png',
          );

          final background = fitted.image.topLeft + const Offset(12, 100);
          final near = await tester.startGesture(background, pointer: 15);
          final far = await tester.startGesture(
            background + const Offset(34, 0),
            pointer: 16,
          );
          await far.moveTo(background + const Offset(98, 0));
          await near.up();
          await far.up();
          await tester.pump();
          final zoomed = geometry();
          expect(zoomed.camera.zoom, greaterThan(2));
          await tester.dragFrom(background, const Offset(-40, -30));
          await tester.pump();
          final panned = geometry();
          expect(panned.camera.focus, isNot(zoomed.camera.focus));
          await startCaption('');
          expect(geometry(), panned);
          ime(270);
          await tester.pump();
          expect(geometry(), panned);
          await backFromPopup();
          expect(geometry(), panned);
          ime(0);
          await tester.pump();
          expect(geometry(), panned);
          final preview = _captionPainter(tester);
          expect(preview.captions, orderedEquals(captions));
          final expected = (await tester.runAsync(() async {
            final recorder = ui.PictureRecorder();
            CaptionPainter(preview.image, preview.captions).paint(
              Canvas(recorder),
              imageSize,
            );
            final picture = recorder.endRecording();
            try {
              final nativePreview = await picture.toImage(
                preview.image.width,
                preview.image.height,
              );
              try {
                return Uint8List.sublistView(
                  (await nativePreview.toByteData())!,
                );
              } finally {
                nativePreview.dispose();
              }
            } finally {
              picture.dispose();
            }
          }))!;
          await _renderRemixResult(tester);
          expect(library.list(), hasLength(1));
          await _saveRemixResult(tester);
          final saved = library.list().singleWhere(
            (item) => item.reference != original.reference,
          );
          await openSaved(saved);
          await tester.pumpAndSettle();
          final (copy, originalBytes, copyPath) = (await tester.runAsync(
            () async {
              final file = (await library.resolve(saved.reference))!;
              return (
                await file.readAsBytes(),
                await (await library.resolve(original.reference))!
                    .readAsBytes(),
                file.path,
              );
            },
          ))!;
          final decoded = image_tools.decodeJpg(copy)!;
          expect((decoded.width, decoded.height), (192, 192));
          expect(copyPath, endsWith('.jpg'));
          expect(saved.format, LocalMediaFormat.jpeg);
          expect(saved.format.mime, 'image/jpeg');
          expect(saved.byteSize, copy.length);
          var totalError = 0;
          for (final pixel in decoded) {
            final offset = (pixel.y * decoded.width + pixel.x) * 4;
            totalError += (pixel.r.toInt() - expected[offset]).abs();
            totalError += (pixel.g.toInt() - expected[offset + 1]).abs();
            totalError += (pixel.b.toInt() - expected[offset + 2]).abs();
          }
          expect(
            totalError / (decoded.width * decoded.height * 3),
            lessThan(4),
          );
          expect(originalBytes, orderedEquals(captionSource));
          expect(
            saved.reference.sha256,
            crypto.sha256.convert(copy).toString(),
          );
          expect(saved.md5, crypto.md5.convert(copy).toString());
          expect(saved.sourceMd5, original.md5);
          expect(saved.tags, original.tags);
          expect(saved.rating, original.rating);
          expect(saved.source, original.source);
          expect(saved.editorMade, isTrue);
          expect(saved.probe, original.probe);
          expect(_detailsController(tester).currentPost.value, saved.toPost());
          final repeated = await tester.runAsync(
            () => saveCaptionCopy(
              library: library,
              source: LocalCaptionSource(original),
              sourceMd5: original.md5,
              encoded: copy,
              probe: saved.probe,
              cancellation: LocalMediaCancellation(),
            ),
          );
          expect(repeated?.reference, saved.reference);
          expect(library.list(), hasLength(2));
          expect(
            directory
                .listSync(recursive: true)
                .where((file) => file.path.endsWith('incoming')),
            isEmpty,
          );
          expect(tester.takeException(), isNull);
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          harness.dispose();
          router.dispose();
          await tester.runAsync(library.close);
          directory.deleteSync(recursive: true);
        }
      },
    );
  }
  for (final (rendition, animated) in [
    ('sample', false),
    ('original', false),
    ('missing original', false),
    ('sample', true),
    ('original', true),
    ('poster', true),
    ('over limit', true),
  ]) {
    testWidgets(
      'remote Viewer captions use the exact $rendition and captured profile${animated ? " GIF" : ""}',
      (tester) async {
        _mobileViewport(tester, size: const Size(320, 650));
        final directory = Directory.systemTemp.createTempSync('caption-remote');
        var failSave = rendition == 'original';
        final library = (await tester.runAsync(
          () => LocalMediaLibrary.open(
            directory,
            onFault: (point) {
              if (failSave && point == LocalMediaFaultPoint.importPublished) {
                failSave = false;
                throw const FileSystemException('simulated write failure');
              }
            },
          ),
        ))!;
        final ext = animated ? 'gif' : 'png';
        final poster = rendition == 'poster';
        final oversized = rendition == 'over limit';
        final sourceBytes = oversized
            ? _overLimitAnimation()
            : animated && !poster
            ? (Uint8List(6 * 1024 * 1024)..setAll(0, _remixAnimation()))
            : targetPng;
        final profile = _configs[0];
        final revoke = StateProvider<bool>((_) => false);
        final source = _posts[0];
        final record = source.copyWith(
          origin: PostOrigin.fromSource(
            booruType: BooruType.danbooru,
            booruId: BooruType.danbooru.id,
            source: profile.url,
            profileIdHint: profile.id,
          ),
          core: PostCoreData(
            id: source.id,
            thumbnailImageUrl: '${profile.url}/thumbnail.png',
            sampleImageUrl: '${profile.url}/sample.$ext',
            originalImageUrl: rendition == 'missing original'
                ? ''
                : '${profile.url}/original.$ext',
            videoUrl: '',
            videoThumbnailUrl: '',
            width: 16,
            height: 16,
            format: animated && rendition == 'sample' ? 'png' : ext,
            md5: 'metadata-md5',
            fileSize: 1,
            duration: 0,
            tags: const {'artist_one'},
            artistTags: const {'artist_one'},
            rating: Rating.general,
            hasComment: false,
            isTranslated: false,
            hasParentOrChildren: false,
            source: PostSource.none(),
            score: 0,
          ),
        );
        final post = animated
            ? record.withDetailFacts(
                const PostDetailFacts(
                  originalAnimated: true,
                  originalFormat: 'gif',
                ),
              )
            : record;
        final requests = <RequestOptions>[];
        var failLoad = rendition == 'original';
        final adapter = _TestImageAdapter(
          false,
          bytes: sourceBytes,
          onRequest: requests.add,
        );
        final viewerRouter = _captionViewerRouter(post);
        final originalRepo = _OriginalPostRepo(post);
        final harness = _Harness(
          router: viewerRouter,
          posts: [post],
          loadMedia: false,
          postQuality: rendition == 'missing original'
              ? PostQuality.original
              : PostQuality.high,
          mediaResolver: const SampleMediaUrlResolver(),
          configurations: [profile, _globalConfig],
          overrides: [
            originAwarePostRepoProvider.overrideWith((_, config) {
              expect(config.id, profile.id);
              return originalRepo;
            }),
            blacklistTagsProvider.overrideWith((_, _) => <String>{}),
            bookmarkProvider.overrideWith(_ViewerBookmarks.new),
            localMediaAvailableProvider.overrideWithValue(true),
            localMediaLibraryProvider.overrideWith((_) => library),
            contentEffectiveBlacklistProvider.overrideWith(
              (ref, _) => AsyncData(
                ref.watch(revoke) ? {'artist_one'} : <String>{},
              ),
            ),
            contentMediaDioProvider.overrideWith((ref, key) {
              expect(key.profileId, profile.id);
              expect(key.siteNamespace, 'danbooru.example');
              return Dio()
                ..httpClientAdapter = _CaptionTransport((options) {
                  if (failLoad) {
                    failLoad = false;
                    requests.add(options);
                    return Future.value(
                      ResponseBody.fromString('unavailable', 503),
                    );
                  }
                  return adapter.fetch(options, null, null);
                });
            }),
          ],
        );
        try {
          await tester.pumpWidget(harness.buildRouter(viewerRouter));
          if (rendition == 'original') {
            _detailsController(tester).loadOriginalImage(post);
          }
          await _openCaptionFromViewer(tester);
          if (rendition != 'sample') {
            await tester.runAsync(
              () => pumpUntil(
                tester,
                () => find.text('Retry').hitTestable().evaluate().isNotEmpty,
                reason: 'load error',
              ),
            );
            if (poster || oversized) {
              expect(
                requests.single.uri.toString(),
                '${profile.url}/sample.gif',
              );
              expect(_captionPreview, findsNothing);
              expect(library.list(), isEmpty);
              return;
            }
            if (rendition == 'missing original') {
              expect(requests, isEmpty);
              expect(library.list(), isEmpty);
              await tester.tap(find.text('Cancel').hitTestable());
              await tester.pumpAndSettle();
              expect(find.byType(CaptionEditorPage), findsNothing);
              return;
            }
            await tester.runAsync(() async {
              await tester.tap(find.text('Retry').hitTestable());
              await pumpUntil(
                tester,
                () => _captionPreview.evaluate().isNotEmpty,
                reason: 'retried original decode',
              );
            });
          }
          await _waitForCaption(tester);
          expect(
            requests.map((options) => options.uri.toString()),
            List.filled(
              rendition == 'original' ? 2 : 1,
              '${profile.url}/$rendition.$ext',
            ),
          );
          await tester.tap(find.widgetWithText(TextButton, 'Text'));
          await tester.pump();
          await tester.enterText(find.byType(EditableText), 'Hello');
          await tester.pump();
          if (rendition == 'sample') {
            harness.container.read(revoke.notifier).state = true;
            await tester.pump();
            expect(
              find.text('This image is no longer available.'),
              findsOneWidget,
            );
            expect(_captionPreview, findsNothing);
            expect(library.list(), isEmpty);
            await tester.tap(find.text('Cancel').hitTestable());
            await tester.pumpAndSettle();
            expect(find.byType(CaptionEditorPage), findsNothing);
            return;
          }
          await _renderRemixResult(tester);
          expect(library.list(), isEmpty);
          expect(find.text('Open in Local Media'), findsNothing);
          await _shareUnsavedRemix(tester, animated);
          expect(library.list(), isEmpty);
          await _saveRemixResult(tester, fail: true);
          expect(library.list(), isEmpty);
          expect(
            find.byKey(const ValueKey('kurumi-success-toast')),
            findsNothing,
          );
          expect(
            directory
                .listSync(recursive: true)
                .whereType<File>()
                .where(
                  (entry) =>
                      entry.path.endsWith(animated ? '.gif' : '.jpg') ||
                      entry.path.endsWith('incoming'),
                ),
            isEmpty,
          );
          await tester.binding.handlePopRoute();
          await tester.pumpAndSettle();
          expect(_captionPainter(tester).captions.single.text, 'Hello');
          await _renderRemixResult(tester);
          await _saveRemixResult(tester);
          expect(find.text('Original Post'), findsOneWidget);
          expect(find.text('Saved to Local Media'), findsWidgets);
          expect(
            library.list().single.format,
            animated ? LocalMediaFormat.gif : LocalMediaFormat.jpeg,
          );
          expect(library.list().single.tags, [
            (name: 'artist_one', category: 'artist'),
          ]);
          expect(
            library.list().single.sourceMd5,
            crypto.md5.convert(sourceBytes).toString(),
          );
          final originalResult = library.list().single;
          expect(
            library.originalPost(originalResult),
            BoorusamaPostLink.fromPost(post),
          );
          expect(library.exactMatches(originalResult.id), isEmpty);
          await _openSavedRemixItem(tester, originalResult);
          await tester.pumpAndSettle();
          await _pageViewController(tester).expandToSnapPoint();
          await tester.pumpAndSettle();
          final card = find.text('Original Post');
          expect(card, findsOneWidget);
          expect(
            tester.getTopLeft(card).dy,
            greaterThan(
              tester.getBottomLeft(find.byType(FileDetailsSection)).dy,
            ),
          );
          await tester.ensureVisible(card);
          await tester.pumpAndSettle();
          await tester.tap(card.hitTestable());
          await tester.pumpAndSettle();
          final reopened = tester.widget<MixedPostDetailsPage>(
            find.byType(MixedPostDetailsPage),
          );
          expect(reopened.posts.single.origin, post.origin);
          expect(reopened.posts.single.sitePostId, post.sitePostId);
          expect(reopened.fallbackConfig?.id, profile.id);
          expect(reopened.entries!.single.source!.config.id, profile.id);
          expect(find.byType(BoorusamaPostLinkPage), findsOneWidget);
          await tester.binding.handlePopRoute();
          await tester.pumpAndSettle();
          expect(card, findsOneWidget);
          if (animated) {
            final lookup = Completer<void>();
            originalRepo.hold = lookup.future;
            await tester.tap(card.hitTestable());
            await tester.pump();
            expect(originalRepo.requests, 2);
            harness.container.read(revoke.notifier).state = true;
            await tester.pump();
            lookup.complete();
            await tester.pumpAndSettle();
            expect(
              find.textContaining('This post is unavailable.'),
              findsOneWidget,
            );
            expect(find.byType(MixedPostDetailsPage), findsNothing);
            await tester.binding.handlePopRoute();
            await tester.pumpAndSettle();
            expect(card, findsOneWidget);
            expect(
              tester
                  .widget<MixedPostDetailsPage>(
                    find.byType(MixedPostDetailsPage),
                  )
                  .posts
                  .single
                  .booruData,
              isA<LocalMediaPostData>(),
            );
          }
          await tester.binding.handlePopRoute();
          await tester.pumpAndSettle();
          if (!animated) {
            expect(find.text('Open in Local Media'), findsOneWidget);
            if (rendition == 'original') {
              library.notifyBackupRestore(replaced: true);
              await tester.pumpAndSettle();
              expect(_remixResultOpen, findsNothing);
              expect(find.text('Save to Local Media'), findsOneWidget);
              await _saveRemixResult(tester);
            }
            harness.container.read(revoke.notifier).state = true;
          }
          await tester.pumpAndSettle();
          expect(find.byType(RemixResult), findsNothing);
          expect(
            find.text('This image is no longer available.'),
            findsOneWidget,
          );
          expect(library.list(), hasLength(1));
          expect(tester.takeException(), isNull);
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          harness.dispose();
          viewerRouter.dispose();
          await tester.runAsync(library.close);
          directory.deleteSync(recursive: true);
        }
      },
    );
  }

  for (final wide in [false, true]) {
    testWidgets(
      'Remix result delays feedback and keeps actions fixed wide=$wide',
      (tester) async {
        _mobileViewport(
          tester,
          size: wide ? const Size(960, 620) : const Size(320, 640),
        );
        final original = LocalMediaItem(
          id: 1,
          reference: LocalMediaReference.parse('a' * 64),
          md5: 'b' * 32,
          format: LocalMediaFormat.png,
          byteSize: 100,
          importedAt: DateTime.utc(2026),
          probe: (width: 16, height: 16, durationMs: null),
          tags: const [],
          rating: Rating.general,
        );
        var busy = false;
        var cancelled = false;
        double? progress;
        late StateSetter update;
        final data = image_tools.encodePng(
          image_tools.Image(width: 16, height: 16),
        );
        await tester.pumpWidget(
          BooruLocalization(
            child: MaterialApp(
              builder: (context, child) => KurumiTheme(
                data: KurumiThemeData.fromMaterial(Theme.of(context)),
                child: MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(textScaler: TextScaler.linear(wide ? 1 : 2)),
                  child: child!,
                ),
              ),
              home: StatefulBuilder(
                builder: (context, set) {
                  update = set;
                  return RemixResult(
                    source: LocalCaptionSource(original),
                    format: LocalMediaFormat.jpeg,
                    probe: original.probe,
                    saved: false,
                    busy: busy,
                    progress: progress,
                    onSave: () => set(() => busy = true),
                    onOpen: () {},
                    onCancel: () => cancelled = true,
                    encoded: data,
                    onShare: (_) {},
                    onEdit: () {},
                  );
                },
              ),
            ),
          ),
        );
        final save = find.widgetWithText(FilledButton, 'Save to Local Media');
        final bar = find.byType(LinearProgressIndicator);
        final cancel = find.widgetWithText(OutlinedButton, 'Cancel');
        await tester.ensureVisible(save);
        await tester.pumpAndSettle();
        final rect = tester.getRect(save);
        final share = find.widgetWithText(OutlinedButton, 'Share');
        final shareRect = tester.getRect(share);
        await tester.tap(save);
        await tester.pump();
        expect(tester.widget<FilledButton>(save).onPressed, isNull);
        expect(tester.widget<OutlinedButton>(share).onPressed, isNull);
        await tester.pump(const Duration(milliseconds: 499));
        expect(bar, findsNothing);
        expect(cancel, findsNothing);
        expect(tester.getRect(save), rect);
        update(() => busy = false);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(bar, findsNothing);
        await tester.tap(save);
        await tester.pump();
        update(() => progress = .36);
        await tester.pump(const Duration(milliseconds: 500));
        expect(tester.widget<LinearProgressIndicator>(bar).value, .36);
        expect(tester.getRect(cancel), rect);
        expect(tester.getRect(share), shareRect);
        update(() => progress = null);
        await tester.pump();
        expect(tester.widget<LinearProgressIndicator>(bar).value, isNull);
        await tester.tap(cancel);
        expect(cancelled, isTrue);
        update(() => busy = false);
        await tester.pump();
        expect(tester.getRect(save), rect);
        expect(bar, findsNothing);
      },
    );
  }

  testWidgets(
    'Viewer video Remix paused local lookup can retry and rejects replaced bytes',
    (tester) async {
      final directory = Directory.systemTemp.createTempSync('remix-pause');
      addTearDown(() => directory.deleteSync(recursive: true));
      final input = File('test/fixtures/post_quality/remix.mp4')
          .readAsBytesSync();
      final library = (await tester.runAsync(() async {
        final library = await LocalMediaLibrary.open(directory);
        await library.import(
          Stream.value(input),
          inspect: (_, _) async => (width: 32, height: 24, durationMs: 2000),
          cancellation: LocalMediaCancellation(),
          budget: LocalMediaImportBudget(),
        );
        return library;
      }))!;
      addTearDown(library.close);
      final item = library.list().single;
      final file = (await tester.runAsync(
        () => library.resolve(item.reference),
      ))!;
      final gate = Completer<LocalMediaPresentation?>();
      final encoder = _RemixGifEncoder(input);
      final fs = _RemixFileSystem(directory.path);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            localMediaPresentationProvider(item.reference)
                .overrideWith((_) => Stream.fromFuture(gate.future)),
            localMediaLibraryProvider.overrideWith((_) => library),
            appFileSystemProvider.overrideWithValue(fs),
            gifEncoderBackendProvider.overrideWithValue(encoder),
          ],
          child: BooruLocalization(
            child: MaterialApp(
              builder: (context, child) => KurumiTheme(
                data: KurumiThemeData.fromMaterial(Theme.of(context)),
                child: child!,
              ),
              home: GifRemixPage.local(item),
            ),
          ),
        ),
      );
      expect(find.byType(CircularProgressIndicator), findsNothing);
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      gate.complete((item: item, file: file));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      final retry = find.text('Retry').hitTestable();
      expect(retry, findsOneWidget);
      expect(fs.temporaryReads, 0);
      file.writeAsBytesSync(Uint8List.fromList(input)..last = input.last ^ 1);
      await tester.runAsync(() async {
        await tester.tap(retry);
        await tester.pump();
        await pumpUntil(
          tester,
          () => fs.temporaryReads > 0 && retry.evaluate().isNotEmpty,
          reason: 'same-size replacement rejected',
        );
      });
      expect(encoder.inspections, 0);
      expect(
        Directory('${directory.path}/boorusama-share').listSync(),
        isEmpty,
      );
      expect(library.list(), hasLength(1));
    },
  );

  for (final scenario in [
    'local',
    'local deleted after conversion',
    'local deleted before conversion',
    'remote',
    'revoked',
    'filtered download',
    'revoked inspection',
    'revoked preview',
    'revoked trim',
    'revoked conversion',
    'revoked result',
    'revoked editor',
    'cancel import',
    'saved row replaced',
    'saved generation replaced',
    'disposed under saved viewer',
    'long export',
    'cancelled',
    'gif input',
    'preview only',
  ]) {
    testWidgets('Viewer video Remix $scenario uses the existing GIF workflow', (
      tester,
    ) async {
      _mobileViewport(tester, size: const Size(320, 680));
      final directory = Directory.systemTemp.createTempSync('viewer-remix');
      var failImport = false;
      var cancelImport = false;
      final library = (await tester.runAsync(
        () => LocalMediaLibrary.open(
          directory,
          onFault: (point) {
            if (cancelImport && point == LocalMediaFaultPoint.importPublished) {
              cancelImport = false;
              throw const LocalMediaCancelled();
            }
            if (failImport && point == LocalMediaFaultPoint.importPublished) {
              failImport = false;
              throw const FileSystemException('simulated GIF import failure');
            }
          },
        ),
      ))!;
      final input = File('test/fixtures/post_quality/remix.mp4')
          .readAsBytesSync();
      final local = scenario.startsWith('local') || scenario == 'gif input';
      final unavailable = scenario == 'preview only';
      final pending =
          scenario == 'revoked' ||
          scenario == 'cancelled' ||
          scenario == 'filtered download';
      final profile = scenario == 'remote'
          ? _configs[0].copyWith(url: 'http://danbooru.example')
          : _configs[0];
      final post = local
          ? (await tester.runAsync(() async {
              final bytes = scenario == 'gif input'
                  ? image_tools.encodeGif(
                      image_tools.Image(width: 32, height: 24),
                    )
                  : input;
              await library.import(
                Stream.value(bytes),
                inspect: (_, _) async =>
                    (width: 32, height: 24, durationMs: 2000),
                cancellation: LocalMediaCancellation(),
                budget: LocalMediaImportBudget(),
              );
              return library.list().single.toPost();
            }))!
          : _post(
              id: 183,
              booruType: BooruType.danbooru,
              host: profile.url,
              data: _posts[0].booruData,
              tags: const {'artist_one'},
              width: 32,
              height: 24,
              format: 'mp4',
              duration: 2,
              videoUrl:
                  '${profile.url}/media/${unavailable ? 'preview.jpg' : 'remix.mp4'}',
            );
      final gate = Completer<void>();
      final requests = <Uri>[];
      CancelToken? downloadToken;
      final authLost = StateProvider<bool>((_) => false);
      final filtered = StateProvider<bool>((_) => false);
      final opening = Completer<LocalMediaLibrary>();
      final fs = _RemixFileSystem(directory.path);
      final encoder = _RemixGifEncoder(
        input,
        long: scenario == 'long export',
        inspectionGate: scenario == 'revoked inspection' ? gate.future : null,
        conversionGate: scenario == 'revoked conversion' ? gate.future : null,
      );
      final exported = <(String, List<int>)>[];
      final harness = _Harness(
        posts: [post],
        entries: [
          PostViewerEntry(
            post: post,
            occurrenceId: 'remix',
            source: local ? null : ViewerSourceBinding(profile),
          ),
        ],
        configurations: [profile, _globalConfig],
        loadMedia: false,
        videoEngine: VideoPlayerEngine.mpv,
        imageAdapter: _CaptionTransport((options) async {
          requests.add(options.uri);
          downloadToken = options.cancelToken;
          if (pending) await gate.future;
          return ResponseBody.fromBytes(
            input,
            200,
            headers: {
              Headers.contentTypeHeader: ['video/mp4'],
            },
          );
        }),
        overrides: [
          bookmarkProvider.overrideWith(_ViewerBookmarks.new),
          appFileSystemProvider.overrideWithValue(fs),
          localMediaAvailableProvider.overrideWithValue(true),
          localMediaLibraryProvider.overrideWith(
            (_) => scenario == 'cancel import' ? opening.future : library,
          ),
          gifEncoderBackendProvider.overrideWithValue(encoder),
          gifLoopRefinerProvider.overrideWithValue(null),
          gifSaveServiceProvider.overrideWithValue(
            GifSaveService(resolveDirectory: () async => directory.path),
          ),
          contentEffectiveBlacklistProvider.overrideWith(
            (ref, _) => AsyncData(
              ref.watch(filtered) ? {'artist_one'} : <String>{},
            ),
          ),
          bypassDdosHeadersProvider.overrideWith((ref, _) => const {}),
          contentAccessScopesProvider.overrideWith(
            () => _RemixScopes(authLost, profile.id),
          ),
        ],
      );
      final messenger = tester.binding.defaultBinaryMessenger;
      const save = MethodChannel('boorusama/gif_save');
      const share = MethodChannel('boorusama/image_clipboard');
      const background = MethodChannel('boorusama/gif_background');
      const videoOutput = MethodChannel('com.alexmercerind/media_kit_video');
      final outputs = <String>{};
      messenger.setMockMethodCallHandler(videoOutput, (call) async {
        final args = call.arguments as Map;
        final handle = args['handle']! as String;
        if (call.method == 'VideoOutputManager.Create') {
          outputs.add(handle);
          await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
            videoOutput.name,
            const StandardMethodCodec().encodeMethodCall(
              MethodCall('VideoOutput.Resize', {
                'handle': int.parse(handle),
                'id': 42,
                'rect': const {'left': 0, 'top': 0, 'width': 32, 'height': 24},
              }),
            ),
            (_) {},
          );
        } else if (call.method == 'VideoOutputManager.Dispose') {
          outputs.remove(handle);
        }
        return null;
      });
      messenger.setMockMethodCallHandler(background, (_) async => null);
      messenger.setMockMethodCallHandler(save, (call) async {
        expect(call.method, 'saveToDirectory');
        expect(call.arguments['name'], 'boorusama_${post.id}.gif');
        expect(call.arguments['directory'], directory.path);
        exported.add((
          'save',
          await File(call.arguments['source'] as String).readAsBytes(),
        ));
        return true;
      });
      messenger.setMockMethodCallHandler(share, (call) async {
        expect(call.method, 'shareImageFile');
        expect(call.arguments['mimeType'], 'image/gif');
        exported.add((
          'share',
          await File(call.arguments['path'] as String).readAsBytes(),
        ));
        return null;
      });
      final capture = GlobalKey();
      final captureTheme = await _remixCaptureTheme(tester);
      // Use Android text metrics for the narrow double-size playback controls.
      if (scenario == 'local' && captureTheme == null) {
        await _loadViewerCaptureFonts(tester);
      }
      Future<void> settle() async {
        if (local || encoder.expectedOutput != null) {
          // Playback can continue scheduling frames while transitions settle.
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 350));
          await tester.pump();
        } else {
          await tester.pumpAndSettle();
        }
      }

      try {
        await tester.pumpWidget(
          RepaintBoundary(
            key: capture,
            child: OKToast(
              child: harness.build(
                theme:
                    captureTheme ??
                    (scenario == 'local'
                        ? ThemeData(fontFamily: 'Roboto')
                        : null),
                textScale: scenario == 'local' ? 2 : 1,
              ),
            ),
          ),
        );
        if (local) {
          final ref = (post.booruData as LocalMediaPostData).reference;
          await tester.runAsync(
            () => pumpUntil(
              tester,
              () =>
                  harness.container
                      .read(localMediaPresentationProvider(ref))
                      .valueOrNull
                      ?.file !=
                  null,
              reason: 'local Remix file resolves',
            ),
          );
        }
        if (scenario == 'local') {
          await tester.runAsync(
            () => pumpUntil(
              tester,
              () => outputs.isNotEmpty,
              reason: 'host video texture prepared',
            ),
          );
        }
        await settle();
        await _pageViewController(tester).expandToSnapPoint();
        await settle();
        final toolbar = local
            ? find.byType(LocalMediaActions)
            : find.byType(CustomizablePostToolbar);
        final buttons = local
            ? tester
                  .widget<BooruMenuButtonRow>(
                    find
                        .descendant(
                          of: toolbar,
                          matching: find.byType(BooruMenuButtonRow),
                        )
                        .first,
                  )
                  .buttons
            : tester.widget<CustomizablePostToolbar>(toolbar.first).buttons;
        expect(
          buttons.where((button) => button.title == 'Remix'),
          hasLength(unavailable ? 0 : 1),
        );
        final more = find
            .descendant(of: toolbar, matching: find.byIcon(Icons.more_horiz))
            .hitTestable()
            .first;
        await tester.tap(more);
        await settle();
        final remix = find.text('Remix');
        expect(requests, isEmpty);
        expect(fs.temporaryReads, 0);
        expect(encoder.inspections, 0);
        if (unavailable) {
          expect(remix, findsNothing);
          return;
        }
        expect(remix, findsOneWidget);
        await tester.ensureVisible(remix);
        await tester.pump();
        if (scenario == 'gif input') {
          await tester.runAsync(() async {
            await tester.tap(remix.hitTestable());
            await pumpUntil(
              tester,
              () => _captionPreview.evaluate().isNotEmpty,
              reason: 'single-frame GIF opens canvas',
            );
          });
          expect(find.byType(CaptionEditorPage), findsOneWidget);
          expect(find.byType(GifEditorPage), findsNothing);
          expect(encoder.inspections, 0);
          expect(requests, isEmpty);
          expect(fs.temporaryReads, 0);
          expect(library.list(), hasLength(1));
          return;
        }
        await tester.runAsync(() async {
          await tester.tap(remix.hitTestable());
          if (scenario == 'revoked inspection') {
            await pumpUntil(
              tester,
              () => encoder.inspections == 1,
              reason: 'inspecting the complete private MP4',
            );
            harness.container.read(authLost.notifier).state = true;
            await tester.pump();
            expect(downloadToken!.isCancelled, isFalse);
            expect(find.byType(GifEditorPage), findsNothing);
            gate.complete();
          }
          await pumpUntil(
            tester,
            () => pending
                ? requests.isNotEmpty
                : find.byType(GifEditorPage).evaluate().isNotEmpty,
            reason: 'deliberate Remix launches existing GIF preparation',
          );
        });
        expect(find.byType(UnifiedPostShareSheet), findsNothing);
        expect(find.byType(CaptionEditorPage), findsNothing);
        expect(
          requests.map((uri) => uri.toString()),
          local ? isEmpty : ['${profile.url}/media/remix.mp4'],
        );
        if (scenario == 'filtered download') {
          harness.container.read(filtered.notifier).state = true;
          await tester.pump();
          expect(downloadToken!.isCancelled, isFalse);
          gate.complete();
          await tester.runAsync(
            () => pumpUntil(
              tester,
              () => find.byType(GifEditorPage).evaluate().isNotEmpty,
              reason: 'display filters cannot cancel deliberate acquisition',
            ),
          );
        } else if (pending) {
          if (scenario == 'revoked') {
            harness.container.read(authLost.notifier).state = true;
            await tester.pump();
            expect(downloadToken!.isCancelled, isTrue);
            expect(find.byType(GifEditorPage), findsNothing);
          }
          await tester.pageBack();
          gate.complete();
          await tester.runAsync(
            () => pumpUntil(
              tester,
              () =>
                  find.byType(GifRemixPage).evaluate().isEmpty &&
                  Directory('${directory.path}/boorusama-share')
                      .listSync()
                      .isEmpty,
              reason: 'cancelled or revoked route released its download',
            ),
          );
          expect(encoder.inspections, 0);
          expect(exported, isEmpty);
          return;
        }
        final editor = tester.widget<GifEditorPage>(find.byType(GifEditorPage));
        expect(editor.source.lease.mimeType, 'video/mp4');
        expect(encoder.inspections, 1);
        Future<void> loseAccess() async {
          harness.container.read(authLost.notifier).state = true;
          await tester.pump();
          await tester.pump();
          expect(
            find.byType(GifEditorPage, skipOffstage: false),
            findsOneWidget,
          );
          expect(File(editor.source.lease.path).existsSync(), isTrue);
        }

        if (scenario == 'revoked preview') await loseAccess();
        if (scenario == 'local deleted before conversion') {
          await tester.runAsync(() async {
            await library.delete(library.list().single.reference);
            await pumpUntil(
              tester,
              () => find.byType(GifEditorPage).evaluate().isEmpty,
              reason: 'video still needed for conversion',
            );
          });
          expect(encoder.conversions, 0);
          return;
        }
        if (scenario == 'remote' || scenario == 'revoked trim') {
          final trim = find.byKey(const ValueKey('gif-open-trim'));
          await tester.ensureVisible(trim);
          await tester.pump();
          await tester.tap(trim.hitTestable());
          await settle();
          expect(find.byType(GifTrimEditor), findsOneWidget);
          expect(find.byKey(const ValueKey('gif-trim-loop')), findsOneWidget);
          if (scenario == 'revoked trim') {
            await loseAccess();
            await _captureRemix(tester, capture, 'offline-trim.png');
            await tester.tap(find.byKey(const ValueKey('gif-trim-apply')));
          } else {
            await tester.binding.handlePopRoute();
          }
          await settle();
          expect(find.byType(GifEditorPage), findsOneWidget);
        }
        final convert = find.byKey(const ValueKey('gif-convert'));
        if (scenario == 'remote') {
          await _captureRemix(tester, capture, 'video-unavailable.png');
          expect(
            find.textContaining('You can still create a GIF.'),
            findsOneWidget,
          );
          expect(
            tester.getSize(find.byKey(const ValueKey('gif-preview'))).height,
            lessThan(120),
          );
        }
        await tester.ensureVisible(convert);
        final previewFrame = find.descendant(
          of: find.byKey(const ValueKey('gif-preview')),
          matching: find.byType(flutter.RawImage),
        );
        await tester.runAsync(() async {
          await tester.tap(convert.hitTestable());
          if (scenario == 'revoked conversion') {
            await pumpUntil(
              tester,
              () => encoder.conversions == 1,
              reason: 'conversion is reading the acquired copy',
            );
            await loseAccess();
            gate.complete();
          }
          await pumpUntil(
            tester,
            () => tester
                .widgetList<flutter.RawImage>(previewFrame)
                .any((image) => image.image?.width == 32),
            reason: 'GIF preview decoded at the selected output dimensions',
          );
        });
        if (scenario == 'local') {
          await _captureRemix(
            tester,
            capture,
            'remix-video-gif-preview-320.png',
          );
        }
        final result = encoder.expectedOutput!;
        if (scenario == 'revoked result') await loseAccess();
        if (scenario == 'revoked inspection') {
          await _captureRemix(tester, capture, 'offline-inspection-result.png');
        }
        if (scenario == 'revoked trim') {
          await _captureRemix(tester, capture, 'offline-result.png');
        }
        if (scenario == 'local deleted after conversion') {
          final ref = library.list().single.reference;
          await tester.runAsync(() async {
            await library.delete(ref);
            await pumpUntil(
              tester,
              () =>
                  harness.container
                      .read(localMediaPresentationProvider(ref))
                      .asData
                      ?.value ==
                  null,
              reason: 'video removed',
            );
          });
          await settle();
          expect(find.byType(GifEditorPage), findsOneWidget);
          expect(
            tester
                .widget<OutlinedButton>(
                  find.byKey(const ValueKey('gif-adjust')),
                )
                .onPressed,
            isNull,
          );
        }
        final baseline = library.list().length;
        final localSave = find.byKey(const ValueKey('gif-save-local'));
        final localOpen = find.ancestor(
          of: find.text('Open in Local Media'),
          matching: find.bySubtype<OutlinedButton>(),
        );
        final device = find.byKey(const ValueKey('gif-save'));
        bool enabled(Finder button) =>
            button.evaluate().isNotEmpty &&
            tester.widget<OutlinedButton>(button).onPressed != null;
        void expectUnsaved() {
          expect(find.text('Open in Local Media'), findsNothing);
          expect(find.text('Save to Local Media'), findsOneWidget);
          expect(enabled(localSave), isTrue);
          expect(enabled(device), isTrue);
        }

        final editGif = find.byKey(const ValueKey('gif-remix'));
        Future<void> verifyExportsAndClose() async {
          expect(encoder.conversions, 1);
          expect(encoder.inspections, 1);
          expect(requests, hasLength(local ? 0 : 1));
          for (final action in ['save', 'share']) {
            final button = find.byKey(ValueKey('gif-$action'));
            await tester.ensureVisible(button);
            await tester.runAsync(() async {
              await pumpUntil(
                tester,
                () =>
                    button.hitTestable().evaluate().isNotEmpty &&
                    tester.widget<ButtonStyleButton>(button).onPressed != null,
                reason: 'GIF $action becomes available again',
              );
              await tester.tap(button.hitTestable());
              await pumpUntil(
                tester,
                () => exported.any((entry) => entry.$1 == action),
                reason: 'GIF $action handoff',
              );
            });
            await settle();
          }
          expect(exported.map((entry) => entry.$1), ['save', 'share']);
          for (final item in exported) {
            expect(item.$2, orderedEquals(result));
          }
          if (scenario == 'remote') {
            expect(enabled(localOpen), isTrue);
            final adjust = find.byKey(const ValueKey('gif-adjust'));
            await tester.ensureVisible(adjust);
            await tester.runAsync(() async {
              await tester.tap(adjust.hitTestable());
              await pumpUntil(
                tester,
                () => convert.evaluate().isNotEmpty,
                reason: 'adjust returns to conversion',
              );
              await tester.ensureVisible(convert);
              await tester.pump();
              await tester.tap(convert.hitTestable());
              await pumpUntil(
                tester,
                () => enabled(localSave),
                reason: 'new conversion offers a new save',
              );
            });
            expect(encoder.conversions, 2);
            await _captureRemix(tester, capture, 'gif-reset.png');
            expectUnsaved();
          }
          await tester.pageBack();
          await tester.runAsync(
            () => pumpUntil(
              tester,
              () =>
                  find.byType(GifRemixPage).evaluate().isEmpty &&
                  Directory('${directory.path}/boorusama-share')
                      .listSync()
                      .isEmpty,
              reason: 'back returns to the same Viewer and releases the temporary input and output',
            ),
          );
          expect(find.byType(MixedPostDetailsPage), findsOneWidget);
          final returned = _detailsController(tester).currentPost.value;
          if (scenario == 'local deleted after conversion') {
            expect(returned.booruData, post.booruData);
            expect(returned.id, 0);
          } else {
            expect(returned.id, post.id);
          }
        }

        if (scenario == 'long export') {
          expect(inspectGifOutput(result).frameCount, 624);
          expect(editGif, findsNothing);
          expect(
            find.textContaining('too many frames for Remix'),
            findsOneWidget,
          );
          await _captureRemix(tester, capture, 'converted-long.png');
          await tester.ensureVisible(localSave);
          await tester.runAsync(() async {
            await tester.tap(localSave.hitTestable());
            await pumpUntil(
              tester,
              () => find.text('Saved to Local Media').evaluate().isNotEmpty,
              reason: 'validated GIF saved without decoding in Remix',
            );
            final item = library.list().single;
            expect(item.probe, (width: 32, height: 24, durationMs: 26000));
            final file = await library.resolve(item.reference);
            expect(await file!.readAsBytes(), orderedEquals(result));
          });
          dismissAllToast();
          await settle();
          expect(editGif, findsNothing);
          await verifyExportsAndClose();
          expect(tester.takeException(), isNull);
          return;
        }

        Future<void> startRemix() async {
          await tester.ensureVisible(editGif);
          await tester.pump();
          await tester.runAsync(() async {
            await pumpUntil(
              tester,
              () =>
                  editGif.hitTestable().evaluate().isNotEmpty &&
                  tester.widget<FilledButton>(editGif).onPressed != null,
              reason: 'converted GIF is ready to open',
            );
            await tester.tap(editGif.hitTestable());
            await pumpUntil(
              tester,
              () => _captionPreview.evaluate().isNotEmpty,
              reason: 'converted GIF opens directly',
            );
          });
          await settle();
          expect(_captionPainter(tester).transparent, isTrue);
          expect(
            captionImageSize(_captionPainter(tester).image),
            const Size(32, 24),
          );
        }

        if (scenario == 'local') {
          expect(editGif.hitTestable(), findsOneWidget);
          expect(tester.getBottomLeft(editGif).dy, lessThanOrEqualTo(680));
          expect(
            tester.getBottomLeft(editGif).dy,
            lessThan(
              tester.getTopLeft(find.byKey(const ValueKey('gif-share'))).dy,
            ),
          );
          expect(find.text('Save to Device'), findsOneWidget);
          expect(find.text('Save to Local Media'), findsOneWidget);
          expect(
            find.text('${(result.length / 1000).ceil()} KB'),
            findsOneWidget,
          );
          expect(find.text('0.0 MB'), findsNothing);
        }
        await tester.ensureVisible(editGif);
        await settle();
        if (local) {
          await _captureRemix(tester, capture, 'converted-ready.png');
        }
        if (scenario == 'cancel import') {
          await tester.ensureVisible(localSave);
          await tester.pump();
          await tester.runAsync(() => tester.tap(localSave.hitTestable()));
          await tester.pump();
          expect(tester.widget<OutlinedButton>(localSave).onPressed, isNull);
          await tester.binding.handlePopRoute();
          await tester.pump();
          opening.complete(library);
          await tester.runAsync(
            () => pumpUntil(
              tester,
              () =>
                  find.byType(GifRemixPage).evaluate().isEmpty &&
                  Directory('${directory.path}/boorusama-share')
                      .listSync()
                      .isEmpty,
              reason: 'cancel during library open discards leased GIF',
            ),
          );
          expect(library.list(), isEmpty);
          expect(encoder.conversions, 1);
          return;
        }

        Future<void> saveEdited() async {
          await tester.tap(find.widgetWithText(TextButton, 'Draw'));
          await tester.pump();
          await tester.dragFrom(
            _captionPoint(tester, const ImageCaption(center: Offset(.25, .5))),
            const Offset(100, 0),
          );
          await tester.pump();
          expect(_captionPainter(tester).strokes, hasLength(1));
          final count = library.list().length;
          if (scenario == 'revoked editor') {
            await _captureRemix(tester, capture, 'offline-edited.png');
          }
          await _renderRemixResult(tester);
          expect(library.list(), hasLength(count));
          await _saveRemixResult(tester);
          final edited = library.list().singleWhere(
            (item) =>
                item.format == LocalMediaFormat.gif &&
                item.md5 != crypto.md5.convert(result).toString(),
          );
          await _openSavedRemixItem(tester, edited);
          await tester.binding.handlePopRoute();
          await tester.pumpAndSettle();
          expect(find.byType(CaptionEditorPage), findsOneWidget);
          expect(_remixResultOpen, findsOneWidget);
        }

        await startRemix();
        expect(library.list(), hasLength(baseline));
        if (scenario == 'revoked editor') {
          await loseAccess();
          expect(_captionPreview, findsOneWidget);
        }
        if (!local) {
          await saveEdited();
          expect(library.list(), hasLength(1));
          expect(
            library.list().single.md5,
            isNot(crypto.md5.convert(result).toString()),
          );
        }
        await tester.binding.handlePopRoute();
        await settle();
        await tester.runAsync(
          () => pumpUntil(
            tester,
            () =>
                localSave.evaluate().isNotEmpty &&
                tester.widget<OutlinedButton>(localSave).onPressed != null,
            reason: 'completed GIF reusable',
          ),
        );
        Future<void> saveLocal({bool fail = false}) async {
          failImport = fail;
          await tester.ensureVisible(localSave);
          await tester.pump();
          await tester.runAsync(() async {
            final press = tester.widget<OutlinedButton>(localSave).onPressed!;
            await tester.tap(localSave.hitTestable());
            press();
            await pumpUntil(
              tester,
              () =>
                  !failImport &&
                  enabled(fail ? localSave : localOpen) &&
                  find
                      .text(
                        fail
                            ? 'Could not update Local Media'
                            : 'Saved to Local Media',
                      )
                      .evaluate()
                      .isNotEmpty,
              reason: 'save GIF locally',
            );
          });
          await settle();
          expect(
            find.text(
              fail ? 'Could not update Local Media' : 'Saved to Local Media',
            ),
            findsOneWidget,
          );
          dismissAllToast();
          await settle();
        }

        if (local) {
          final generated = File(encoder.outputPath!);
          generated.writeAsBytesSync(
            image_tools.encodeGif(image_tools.Image(width: 32, height: 24)),
          );
          await tester.ensureVisible(localSave);
          await tester.runAsync(() async {
            await tester.tap(localSave.hitTestable());
            await pumpUntil(
              tester,
              () => find
                  .text('Could not update Local Media')
                  .evaluate()
                  .isNotEmpty,
              reason: 'reject replaced generated GIF',
            );
          });
          expect(library.list(), hasLength(baseline));
          dismissAllToast();
          await settle();
          generated.writeAsBytesSync(result);
          await saveLocal(fail: true);
          expect(library.list(), hasLength(baseline));
          expectUnsaved();
          await _captureRemix(tester, capture, 'gif-retry-$scenario.png');
          cancelImport = true;
          await tester.runAsync(() async {
            await tester.tap(localSave.hitTestable());
            await pumpUntil(
              tester,
              () => !cancelImport && enabled(localSave),
              reason: 'cancelled save releases the result',
            );
          });
          expect(library.list(), hasLength(baseline));
          expectUnsaved();
          await _captureRemix(tester, capture, 'gif-cancel-$scenario.png');
        }
        await tester.ensureVisible(localSave);
        await tester.pump();
        expectUnsaved();
        final slot = tester.getRect(localSave);
        await _captureRemix(tester, capture, 'gif-unsaved-$scenario.png');
        await saveLocal();
        await _captureRemix(tester, capture, 'gif-saved-$scenario.png');
        expect(localSave, findsNothing);
        expect(find.text('Save to Local Media'), findsNothing);
        expect(tester.getRect(localOpen), slot);
        expect(slot.top - tester.getBottomLeft(device).dy, 8);
        expect(
          find.descendant(
            of: localOpen,
            matching: find.byIcon(Icons.photo_library_outlined),
          ),
          findsOneWidget,
        );
        expect(library.list(), hasLength(local ? baseline + 1 : baseline + 2));
        final copy = library.list().singleWhere(
          (item) => item.md5 == crypto.md5.convert(result).toString(),
        );
        final copyBytes = await tester.runAsync(
          () async => (await library.resolve(copy.reference))!.readAsBytes(),
        );
        expect(copyBytes, orderedEquals(result));
        expect(
          copy.sourceMd5,
          local ? crypto.md5.convert(input).toString() : null,
        );
        expect(copy.format.mime, 'image/gif');
        expect(copy.byteSize, result.length);
        expect(copy.md5, crypto.md5.convert(result).toString());
        expect(copy.probe, (width: 32, height: 24, durationMs: 2000));
        if (scenario == 'saved row replaced') {
          await tester.runAsync(() async {
            await library.delete(copy.reference);
            await library.import(
              Stream.value(result),
              inspect: (_, _) async => copy.probe,
              cancellation: LocalMediaCancellation(),
              budget: LocalMediaImportBudget(),
            );
          });
          final replacement = library.find(copy.reference)!;
          expect(replacement.id, isNot(copy.id));
          expect(replacement.libraryGeneration, copy.libraryGeneration);
          await tester.ensureVisible(localOpen);
          await tester.pump();
          await tester.tap(localOpen.hitTestable());
          await tester.pump();
          expectUnsaved();
          expect(library.find(copy.reference)!.id, replacement.id);
          await verifyExportsAndClose();
          return;
        }
        await _openSavedRemixItem(tester, copy);
        if (scenario == 'disposed under saved viewer') {
          final editor = tester.element(
            find.byType(GifEditorPage, skipOffstage: false),
          );
          Navigator.of(editor).removeRoute(ModalRoute.of(editor)!);
          await tester.runAsync(
            () => pumpUntil(
              tester,
              () => !editor.mounted,
              reason: 'dispose the editor while the saved viewer is still open',
            ),
          );
          await tester.binding.handlePopRoute();
          await tester.pumpAndSettle();
          await tester.runAsync(
            () => pumpUntil(
              tester,
              () => !File(encoder.outputPath!).existsSync(),
              reason: 'disposed editor releases its conversion',
            ),
          );
          expect(tester.takeException(), isNull);
          return;
        }
        if (scenario == 'saved generation replaced') {
          library.notifyBackupRestore(replaced: true);
          final replacement = library.find(copy.reference)!;
          expect(replacement.id, copy.id);
          expect(replacement.libraryGeneration, isNot(copy.libraryGeneration));
        }
        await tester.binding.handlePopRoute();
        await settle();
        expect(find.byType(GifEditorPage), findsOneWidget);
        Future<void> waitForAction() => tester.runAsync(
          () => pumpUntil(
            tester,
            () => enabled(localOpen) || enabled(localSave),
            reason: 'GIF action available after viewer return',
          ),
        );
        await waitForAction();
        if (scenario == 'saved generation replaced') {
          expectUnsaved();
          await verifyExportsAndClose();
          return;
        }
        expect(enabled(localOpen), isTrue);
        if (local) {
          await startRemix();
          await saveEdited();
          await tester.binding.handlePopRoute();
          await settle();
          await tester.runAsync(
            () => pumpUntil(
              tester,
              () => enabled(localOpen),
              reason: 'back from saved GIF',
            ),
          );
        }
        expect(library.list(), hasLength(baseline + 2));
        final edited = library.list().singleWhere(
          (item) =>
              item.format == LocalMediaFormat.gif &&
              item.reference != copy.reference,
        );
        expect(edited.sourceMd5, copy.md5);
        expect(library.originalPost(copy), library.originalPost(edited));
        if (!local) {
          expect(library.originalPost(edited)?.site, Uri.parse(profile.url));
          expect(
            library.originalPost(edited),
            BoorusamaPostLink.fromPost(post, auth: profile.auth),
          );
        }
        expect(edited.probe, copy.probe);
        await tester.runAsync(() async {
          final bytes = await (await library.resolve(edited.reference))!
              .readAsBytes();
          final codec = await ui.instantiateImageCodec(bytes);
          try {
            expect(codec.frameCount, inspectGifOutput(result).frameCount);
            final frame = await codec.getNextFrame();
            final pixels = (await frame.image.toByteData())!;
            frame.image.dispose();
            expect(pixels.getUint8((12 * 32 + 12) * 4), greaterThan(30));
          } finally {
            codec.dispose();
          }
        });
        if (scenario == 'remote') {
          final oldOpen = tester.widget<OutlinedButton>(localOpen).onPressed!;
          // A transient file lookup failure is not a deleted library row.
          await tester.ensureVisible(localOpen);
          await tester.pump();
          await tester.runAsync(() async {
            final file = (await library.resolve(copy.reference))!;
            final unavailable = await file.rename('${file.path}.offline');
            try {
              await tester.tap(localOpen.hitTestable());
              await pumpUntil(
                tester,
                () => find
                    .text('Could not update Local Media')
                    .evaluate()
                    .isNotEmpty,
                reason: 'file temporarily unavailable',
              );
            } finally {
              await unavailable.rename(file.path);
            }
          });
          dismissAllToast();
          await waitForAction();
          expect(enabled(localOpen), isTrue);
          await _openSavedRemixItem(tester, copy);
          await tester.pumpAndSettle();
          await _pageViewController(tester).expandToSnapPoint();
          await tester.pumpAndSettle();
          await tester.tap(find.byIcon(Icons.more_horiz).hitTestable());
          await tester.pumpAndSettle();
          await tester.tap(find.text('Delete').hitTestable());
          await tester.pumpAndSettle();
          await tester.runAsync(
            () => pumpUntil(
              tester,
              () => find.text('Delete').hitTestable().evaluate().isNotEmpty,
              reason: 'confirmation after the action menu closes',
            ),
          );
          await tester.pumpAndSettle();
          await _captureRemix(tester, capture, 'gif-delete-confirm.png');
          await tester.runAsync(() async {
            await tester.tap(find.text('Delete').hitTestable());
            await pumpUntil(
              tester,
              () => find.byType(GifEditorPage).evaluate().isNotEmpty,
              reason: 'deleting the saved GIF pops the viewer',
            );
          });
          await settle();
          expect(library.find(copy.reference), isNull);
          await waitForAction();
          await _captureRemix(tester, capture, 'gif-delete-return.png');
          expectUnsaved();
          await saveLocal();
          final resaved = library.find(copy.reference)!;
          expect(resaved.id, isNot(copy.id));
          expect(encoder.conversions, 1);
          oldOpen();
          await tester.pump();
          expect(enabled(localOpen), isTrue);
          await _captureRemix(tester, capture, 'gif-resaved.png');
          await _openSavedRemixItem(tester, resaved);
          await tester.binding.handlePopRoute();
          await settle();
          await waitForAction();
          expect(enabled(localOpen), isTrue);
        }
        await verifyExportsAndClose();
        if (scenario == 'local') {
          final ref = (post.booruData as LocalMediaPostData).reference;
          final original = (await tester.runAsync(
            () async => (await library.resolve(ref))!.readAsBytes(),
          ))!;
          expect(original, orderedEquals(input));
        }
        expect(tester.takeException(), isNull);
      } finally {
        if (!gate.isCompleted) gate.complete();
        await tester.pumpWidget(const SizedBox.shrink());
        harness.dispose();
        await tester.runAsync(
          () => pumpUntil(
            tester,
            () => outputs.isEmpty,
            reason: 'host video texture disposed',
          ),
        );
        if (scenario == 'local') {
          // MediaKit defers disposal of its native handle by five fake seconds.
          await tester.pump(const Duration(seconds: 5));
        }
        for (final channel in [save, share, background, videoOutput]) {
          messenger.setMockMethodCallHandler(channel, null);
        }
        await tester.runAsync(library.close);
        directory.deleteSync(recursive: true);
      }
    });
  }

  testWidgets(
    'Local Media keeps management actions in expanded details at narrow width',
    (tester) async {
      _mobileViewport(tester, size: const Size(320, 560));
      final reference = LocalMediaReference.parse('0123456789abcdef' * 4);
      String? copiedText;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copiedText = (call.arguments as Map)['text'] as String;
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      final item = LocalMediaItem(
        id: 13,
        reference: reference,
        md5: 'fedcba9876543210fedcba9876543210',
        format: LocalMediaFormat.png,
        byteSize: 100,
        importedAt: DateTime.utc(2026),
        probe: (width: 2, height: 3, durationMs: null),
        tags: const [(name: 'example', category: 'artist')],
        rating: Rating.unknown,
      );
      final post = item.toPost();
      final harness = _Harness(
        posts: [post],
        entries: [PostViewerEntry(post: post, occurrenceId: reference)],
        configurations: const [],
        overrides: [
          bookmarkProvider.overrideWith(_ViewerBookmarks.new),
          localMediaPresentationProvider(reference).overrideWith(
            (_) => Stream.value((item: item, file: null)),
          ),
          booruTagTypeStoreProvider.overrideWith((_) => _LocalTagTypes()),
        ],
      );
      try {
        await tester.pumpWidget(OKToast(child: harness.build(textScale: 1.5)));
        await tester.pumpAndSettle();
        final pager = _pageViewController(tester);
        await pager.expandToSnapPoint();
        await tester.pumpAndSettle();
        final toolbar = find.byType(LocalMediaActions);
        expect(toolbar, findsWidgets);
        final tagTile = find.byType(RawTagsTile);
        expect(tagTile, findsOneWidget);
        await tester.tap(
          find
              .descendant(
                of: tagTile,
                matching: find.byType(ExpansionTile),
              )
              .hitTestable(),
        );
        await tester.pumpAndSettle();
        final tagChip = tester.widget<PostTagListChip>(
          find.byType(PostTagListChip),
        );
        expect(tagChip.tag.category.name, 'artist');
        expect(find.byType(FileDetailsSection), findsOneWidget);
        expect(find.textContaining('2x3 • PNG'), findsOneWidget);
        expect(find.text('Customize UI'), findsNothing);
        final bookmark = find
            .descendant(
              of: toolbar,
              matching: find.byTooltip('Bookmark Groups'),
            )
            .hitTestable();
        final more = find
            .descendant(
              of: toolbar,
              matching: find.byIcon(Icons.more_horiz),
            )
            .hitTestable();
        expect(more, findsOneWidget);
        expect(bookmark, findsOneWidget);
        expect(tester.getCenter(bookmark).dx, lessThan(80));
        expect(tester.getCenter(more).dx, greaterThan(240));
        await tester.tap(more);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Edit Metadata').hitTestable());
        await tester.pumpAndSettle();
        expect(find.byType(PostTagEditEditor), findsOneWidget);
        expect(find.byType(TagEditRatingSelectorSection), findsOneWidget);
        final editor = tester.widget<PostTagEditEditor>(
          find.byType(PostTagEditEditor),
        );
        expect(editor.params.initialTags, {'example'});
        expect(editor.params.initialTagCategories, {'example': 'artist'});
        expect(find.text('Search').hitTestable(), findsOneWidget);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();

        final detailsScroll = find
            .descendant(
              of: find.byKey(const ValueKey(('viewer-details-scroll', 0))),
              matching: find.byType(Scrollable),
            )
            .first;
        final fileDetails = find.text('File Details').hitTestable();
        await tester.scrollUntilVisible(
          fileDetails,
          120,
          scrollable: detailsScroll,
        );
        await tester.tap(fileDetails);
        await tester.pumpAndSettle();
        expect(find.text('SHA-256'), findsOneWidget);

        final hash = find.text(reference.sha256);
        final hashBox = find
            .ancestor(of: hash, matching: find.byType(InkWell))
            .first;
        await tester.scrollUntilVisible(
          hashBox.hitTestable(),
          120,
          scrollable: detailsScroll,
        );
        final paragraph = tester.renderObject<RenderParagraph>(hash);
        expect(paragraph.maxLines, 1);
        expect(paragraph.overflow, TextOverflow.ellipsis);
        expect(paragraph.didExceedMaxLines, isTrue);
        final copyIcon = find.descendant(
          of: hashBox,
          matching: find.byIcon(Icons.copy),
        );
        expect(
          tester.widget<Icon>(copyIcon).color,
          Theme.of(tester.element(copyIcon)).colorScheme.onSurfaceVariant,
        );
        await tester.tapAt(tester.getTopLeft(hashBox) + const Offset(5, 5));
        await tester.pump();
        expect(copiedText, reference.sha256);
        expect(find.text('MD5'), findsOneWidget);
        final md5Box = find
            .ancestor(of: find.text(item.md5), matching: find.byType(InkWell))
            .first;
        await tester.scrollUntilVisible(
          md5Box.hitTestable(),
          120,
          scrollable: detailsScroll,
        );
        expect(
          find.descendant(of: md5Box, matching: find.byTooltip('Copy MD5')),
          findsOneWidget,
        );
        await tester.tapAt(tester.getTopLeft(md5Box) + const Offset(5, 5));
        await tester.pump();
        expect(copiedText, item.md5);
        await tester.pump(KurumiDurations.shortToast);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        harness.dispose();
      }
    },
  );

  testWidgets('Local Media deletion dismisses the viewer after confirmation', (
    tester,
  ) async {
    _mobileViewport(tester, size: const Size(320, 560));
    final reference = LocalMediaReference.parse('c' * 64);
    final item = LocalMediaItem(
      id: 1,
      reference: reference,
      md5: '',
      format: LocalMediaFormat.png,
      byteSize: 100,
      importedAt: DateTime.utc(2026),
      probe: (width: 2, height: 3, durationMs: null),
      tags: const [],
      rating: Rating.unknown,
    );
    final post = item.toPost();
    final library = _DeletingLocalLibrary();
    final harness = _Harness(
      posts: [post],
      configurations: const [],
      overrides: [
        bookmarkProvider.overrideWith(_ViewerBookmarks.new),
        localMediaLibraryProvider.overrideWith((_) => library),
        localMediaPresentationProvider(reference).overrideWith(
          (_) => Stream.value((item: item, file: null)),
        ),
      ],
    );
    final router = GoRouter(
      initialLocation: '/viewer',
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const Scaffold(body: Text('Library grid')),
          routes: [
            GoRoute(
              path: 'viewer',
              builder: (_, _) => MixedPostDetailsPage(
                posts: [post],
                initialIndex: 0,
                initialThumbnailUrl: null,
                scrollController: null,
                disclaimer: null,
              ),
            ),
          ],
        ),
      ],
    );
    try {
      await tester.pumpWidget(harness.buildRouter(router));
      await tester.pumpAndSettle();
      await _pageViewController(tester).expandToSnapPoint();
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.more_horiz).hitTestable());
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete').hitTestable());
      await tester.pumpAndSettle();
      expect(library.deleted, isEmpty);
      await tester.tap(find.text('Delete').hitTestable());
      await tester.pumpAndSettle();
      expect(library.deleted, [reference]);
      expect(find.text('Library grid'), findsOneWidget);
      expect(find.byType(MixedPostDetailsPage), findsNothing);
      expect(tester.takeException(), isNull);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      router.dispose();
      harness.dispose();
    }
  });

  test('Remix excludes Pixiv and Gelbooru V2 animation posters', () {
    final access = ContentAccessContext.profile(
      config: _configs[2],
      authEpoch: 1,
      policyEpoch: 1,
    );
    final still = pixivWorkPagePosts(works.work(pageCount: 1), access).single;
    final ugoira = pixivWorkPagePosts(
      works.work(id: 121, pageCount: 1, type: 'ugoira'),
      access,
    ).single;
    expect(isRemixImageSource(still), isTrue);
    expect(isRemixImageSource(ugoira), isFalse);
    final videoPoster = _post(
      id: 183,
      booruType: BooruType.gelbooruV2,
      host: 'https://fixture.example',
      data: const GelbooruV2PostData(hasNotes: false, isVideoPreview: true),
    );
    expect(isRemixImageSource(videoPoster), isFalse);
  });

  for (final preparedBeforeSwipe in [true, false]) {
    testWidgets(
      'adjacent Ugoira shares preparation across the swipe ($preparedBeforeSwipe)',
      (tester) async {
        _mobileViewport(tester);
        final config = _configs[2];
        final access = ContentAccessContext.profile(
          config: config,
          authEpoch: 1,
          policyEpoch: 1,
        );
        final posts = [
          pixivWorkPagePosts(works.work(pageCount: 1), access).single,
          pixivWorkPagePosts(
            works.work(id: 121, pageCount: 1, type: 'ugoira'),
            access,
          ).single,
        ];
        final loads = <int>[];
        final preparation = Completer<PreparedPixivUgoira>();
        late ValueChanged<double?> reportProgress;
        var networkAllowed = true;
        final harness = _Harness(
          posts: const [],
          entries: [
            for (final post in posts)
              PostViewerEntry(
                post: post,
                occurrenceId: post.id,
                source: ViewerSourceBinding(config),
              ),
          ],
          overrides: [
            contentPreloadManagerProvider.overrideWith((ref, _) {
              final manager = PreloadManager(
                preloader: (_, _) => Future.value(),
              );
              ref.onDispose(manager.dispose);
              return manager;
            }),
            pixivUgoiraLoaderProvider.overrideWith((ref, key) {
              expect(key.profileId, config.id);
              return (id, _, onDownloadProgress) {
                loads.add(id);
                if (!networkAllowed) {
                  return Future.error(StateError('No network'));
                }
                reportProgress = onDownloadProgress;
                return preparation.future;
              };
            }),
          ],
        );
        try {
          await tester.pumpWidget(harness.build());
          await tester.pump();
          final pager = _pageViewController(tester);
          expect(pager.page, 0);
          expect(loads, [121]);
          reportProgress(0.25);

          void finishPreparation() {
            final picture = ui.PictureRecorder();
            ui.Canvas(picture)
                .drawColor(const ui.Color(0xff2299ff), ui.BlendMode.src);
            final drawing = picture.endRecording();
            preparation.complete(
              PreparedPixivUgoira(
                PixivUgoiraAnimation([Uint8List(1)], [100]),
                [drawing.toImageSync(2, 2)],
              ),
            );
            drawing.dispose();
          }

          if (preparedBeforeSwipe) {
            finishPreparation();
            await tester.pump();
            expect(pager.page, 0);
          }
          networkAllowed = false;

          await tester.flingFrom(
            const Offset(300, 400),
            const Offset(-275, 0),
            5000,
          );
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 500));
          await tester.pump();
          expect(pager.page, 1);
          final player = find.byWidgetPredicate(
            (widget) => widget is PixivUgoiraPlayer && widget.active,
          );
          expect(player, findsOneWidget);
          final rendered = find.descendant(
            of: player,
            matching: find.byType(flutter.RawImage),
          );
          final spinner = find.descendant(
            of: player,
            matching: find.byType(CircularProgressIndicator),
          );
          if (!preparedBeforeSwipe) {
            expect(rendered, findsNothing);
            expect(
              tester.widget<CircularProgressIndicator>(spinner).value,
              0.25,
            );
            expect(loads, [121]);
            reportProgress(0.75);
            await tester.pump();
            expect(
              tester.widget<CircularProgressIndicator>(spinner).value,
              0.75,
            );
            reportProgress(null);
            await tester.pump();
            expect(
              tester.widget<CircularProgressIndicator>(spinner).value,
              isNull,
            );
            finishPreparation();
            await tester.pump();
          }
          final painting = tester.widget<PixivUgoiraPlayer>(player);
          final key = harness.container
              .read(contentProfileAccessProvider(config.id))!
              .key;
          final state = harness.container.read(
            pixivUgoiraPreparationProvider((access: key, illustId: 121)),
          );
          expect(
            painting.prepared,
            isNotNull,
            reason: '$state (loads: $loads)',
          );
          expect(rendered, findsOneWidget);
          expect(spinner, findsNothing);
          expect(loads, [121]);

          // A new viewer occurrence gets the prepared frame without a request.
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump();
          await tester.pumpWidget(harness.build());
          await tester.pump();
          await tester.flingFrom(
            const Offset(300, 400),
            const Offset(-275, 0),
            5000,
          );
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 500));
          await tester.pump();
          expect(rendered, findsOneWidget);
          expect(spinner, findsNothing);
          expect(loads, [121]);
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump();
          expect(
            await clearImageCache(
              harness.container.read(defaultImageCacheManagerProvider),
            ),
            isTrue,
          );
          await expectLater(
            harness.container.read(
              pixivUgoiraPreparationProvider((access: key, illustId: 121))
                  .future,
            ),
            throwsStateError,
          );
          expect(loads, [121, 121]);
          expect(tester.takeException(), isNull);
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          harness.dispose();
          await tester.pump();
        }
      },
    );
  }

  for (final scenario in [
    (
      name: 'default menu',
      signedIn: true,
      layout: null,
      pinned: false,
      index: 0,
    ),
    (
      name: 'existing saved layout',
      signedIn: true,
      layout: const ['bookmark'],
      pinned: false,
      index: 0,
    ),
    (
      name: 'pinned action',
      signedIn: true,
      layout: const ['edit'],
      pinned: true,
      index: 0,
    ),
    (
      name: 'guest profile',
      signedIn: false,
      layout: null,
      pinned: false,
      index: 0,
    ),
    (
      name: 'another engine',
      signedIn: true,
      layout: null,
      pinned: false,
      index: 1,
    ),
  ]) {
    testWidgets('mixed viewer Edit for ${scenario.name}', (tester) async {
      _mobileViewport(tester);
      final profile =
          BooruConfig.fromJson({
            ..._configs.first.toJson(),
            if (scenario.signedIn) ...{
              'login': 'viewer-user',
              'apiKey': 'fixture',
            },
          }).copyWith(
            viewerConfigs: () => scenario.layout == null
                ? null
                : ViewerConfigs.undefined().copyWith(
                    toolbarLayout: () => ViewerToolbarLayout.tryParse({
                      'version': 1,
                      'toolbar': scenario.layout,
                      'more': const <String>[],
                    }),
                  ),
          );
      final posts = _posts.take(2).toList();
      DanbooruTagEditRouteData? opened;
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => MixedPostDetailsPage(
              posts: posts,
              initialIndex: scenario.index,
              initialThumbnailUrl: null,
              scrollController: null,
              disclaimer: null,
            ),
          ),
          GoRoute(
            path: '/internal/danbooru/posts/:id/editor',
            builder: (_, state) {
              opened = state.extra! as DanbooruTagEditRouteData;
              return const Scaffold(body: Text('Post editor'));
            },
          ),
        ],
      );
      final harness = _Harness(
        router: router,
        posts: posts,
        configurations: [profile, _configs[1], _globalConfig],
        loadMedia: false,
      );
      try {
        await tester.pumpWidget(
          harness.buildRouter(router, theme: ThemeData().withBoorusamaColors()),
        );
        await tester.pumpAndSettle();
        await _pageViewController(tester).expandToSnapPoint();
        await tester.pumpAndSettle();

        final pinned = find.byTooltip('Edit Metadata').hitTestable();
        if (scenario.pinned) {
          expect(pinned, findsOneWidget);
          await tester.tap(pinned);
        } else {
          expect(pinned, findsNothing);
          final more = find
              .descendant(
                of: find.byType(CustomizablePostToolbar),
                matching: find.byIcon(Icons.more_horiz),
              )
              .hitTestable();
          await tester.tap(more);
          await tester.pumpAndSettle();
          final edit = find.text('Edit Metadata');
          if (!scenario.signedIn || scenario.index != 0) {
            expect(edit, findsNothing);
            return;
          }
          expect(edit, findsOneWidget);
          await tester.ensureVisible(edit);
          await tester.tap(edit.hitTestable());
        }
        await tester.pumpAndSettle();

        expect(find.text('Post editor'), findsOneWidget);
        expect(opened?.post, posts.first);
        expect(opened?.config, profile);
        router.pop();
        await tester.pumpAndSettle();
        expect(find.text('Edit Metadata'), findsNothing);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        router.dispose();
        harness.dispose();
      }
    });
  }

  testWidgets(
    'member More opens normal Share and leaves Pool sort in the header',
    (
      tester,
    ) async {
      _mobileViewport(tester, size: const Size(320, 560));
      final entry = _groupEntry(
        'series-share',
        42,
        BookmarkedPoolCategory.series,
      );
      final harness = _Harness(
        posts: const [],
        entries: [entry],
        mediaCapability: BooruGroupCapability(
          engine: BooruType.danbooru,
          keyCodec: const BooruContentKeyCodec(BooruType.danbooru),
          presentation: const DanbooruGroupPresentation(),
          createSource: (_, access) =>
              _ReadingGroupSource(access, entry.summary),
        ),
        overrides: [bookmarkProvider.overrideWith(_ViewerBookmarks.new)],
      );
      try {
        await tester.pumpWidget(harness.build(textScale: 1.5));
        await tester.pumpAndSettle();
        final pager = _pageViewController(tester);
        await pager.expandToSnapPoint();
        await tester.pumpAndSettle();
        final more = find.byIcon(Icons.more_horiz).hitTestable().first;
        await tester.tap(more);
        await tester.pumpAndSettle();
        expect(find.text('Ordered'), findsNothing);
        expect(find.text('Latest'), findsNothing);
        expect(find.text('Oldest'), findsNothing);
        expect(find.text('Link File'), findsNothing);
        await tester.ensureVisible(find.text('Share'));
        await tester.tap(find.text('Share').hitTestable());
        await tester.pumpAndSettle();
        final sheet = find.byType(UnifiedPostShareSheet);
        expect(sheet, findsOneWidget);
        await tester.tap(find.text('Links'));
        await tester.pump();
        expect(find.text('Pool Link'), findsOneWidget);
        expect(find.byTooltip('Share current post link file'), findsOneWidget);
        expect(
          find.byTooltip('Share entire collection link file'),
          findsOneWidget,
        );
        Navigator.of(tester.element(sheet)).pop();
        await tester.pumpAndSettle();
        expect(pager.isExpanded, isTrue);
        expect(
          find.byKey(const ValueKey('group-order-selector')).hitTestable(),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        harness.dispose();
        await tester.pump(const Duration(minutes: 1));
      }
    },
  );

  testWidgets(
    'Pixiv viewer modes share the same creators and keep the avatar through Share',
    (tester) async {
      _mobileViewport(tester);
      const avatarUrl = 'https://i.pximg.net/user-profile/share-viewer.png';
      final config = _configs[2];
      final dto = works.work(pageCount: 1, avatar: avatarUrl);
      final access = ContentAccessContext.profile(
        config: config,
        authEpoch: 1,
        policyEpoch: 1,
      );
      final entry = GroupViewerEntry(
        summary: pixivWorkSummary(dto, access),
        occurrenceId: 'pixiv-share',
        source: ViewerSourceBinding(config),
      );
      final observer = DestinationRouteObserver();
      final router = GoRouter(
        observers: [observer],
        routes: [
          GoRoute(
            path: '/',
            builder: (context, state) => DestinationPageActivity(
              child: MixedPostDetailsPage(
                posts: const [],
                entries: [entry],
                initialIndex: 0,
                scrollController: null,
                initialThumbnailUrl: null,
                disclaimer: null,
              ),
            ),
          ),
        ],
      );
      final imageRequests = <String>[];
      final fs = MemoryAppFileSystem();
      final harness = _Harness(
        router: router,
        posts: const [],
        entries: [entry],
        imageAdapter: _TestImageAdapter(
          false,
          onRequest: (request) => imageRequests.add(request.uri.toString()),
        ),
        imageCache: TestImageCache({avatarUrl: portraitPng}),
        mediaCapability: BooruGroupCapability(
          engine: BooruType.pixiv,
          keyCodec: const BooruContentKeyCodec(BooruType.pixiv),
          presentation: const PixivWorkPresentation(),
          createSource: (_, actor) => PixivWorkSource(
            access: actor,
            fetchWork: (_) async => dto,
          )..seedWork(dto),
        ),
        overrides: [
          currentDestinationRouteObserverProvider.overrideWithValue(observer),
          appFileSystemProvider.overrideWithValue(fs),
          bookmarkProvider.overrideWith(_ViewerBookmarks.new),
        ],
      );
      const shareChannel = MethodChannel('dev.fluttercommunity.plus/share');
      final messenger = tester.binding.defaultBinaryMessenger;
      final sent = <({String text, String path})>[];
      messenger.setMockMethodCallHandler(shareChannel, (call) async {
        final args = call.arguments as Map;
        sent.add((
          text: args['text'] as String,
          path: (args['paths'] as List).single as String,
        ));
        return 'shared';
      });
      addTearDown(() => messenger.setMockMethodCallHandler(shareChannel, null));
      final avatar = find.descendant(
        of: find.byType(ArtistSection),
        matching: find.byWidgetPredicate(
          (widget) => widget is BooruImage && widget.imageUrl == avatarUrl,
        ),
      );
      final decodedAvatar = find.descendant(
        of: avatar,
        matching: find.byWidgetPredicate(
          (widget) => widget is ExtendedRawImage && widget.image != null,
        ),
      );
      final sheet = find.byType(UnifiedPostShareSheet);
      try {
        await tester.pumpWidget(
          harness.buildRouter(
            router,
            theme: ThemeData(extensions: const [KurumiExtendedColorScheme()]),
          ),
        );
        await tester.pumpAndSettle();
        final pager = _pageViewController(tester);
        for (final detailed in [false, true]) {
          Element? visibleAvatar;
          if (detailed) {
            await pager.expandToSnapPoint();
            await tester.pumpAndSettle();
            await tester.runAsync(
              () => pumpUntil(
                tester,
                () => decodedAvatar.evaluate().isNotEmpty,
                reason: 'the selected Work avatar is decoded',
              ),
            );
            visibleAvatar = tester.element(avatar);
          }
          final avatarRequestsBefore = imageRequests
              .where((url) => url == avatarUrl)
              .length;
          expect(pager.isExpanded, detailed);
          final share = find.byType(SharePostButton).hitTestable();
          if (share.evaluate().isNotEmpty) {
            await tester.tap(share.first);
          } else {
            await tester.tap(find.byIcon(Icons.more_horiz).hitTestable().first);
            await tester.pumpAndSettle();
            await tester.tap(find.text('Share').hitTestable());
          }
          await tester.pumpAndSettle();
          expect(sheet, findsOneWidget);
          if (visibleAvatar != null) {
            expect(tester.element(avatar), same(visibleAvatar));
            expect(decodedAvatar, findsWidgets);
            expect(NavigationActivity.of(tester.element(avatar)), isFalse);
          }
          await tester.tap(find.text('Links').hitTestable());
          await tester.pumpAndSettle();
          await tester.tap(find.byTooltip('Share current post link file'));
          await tester.pumpAndSettle();
          await tester.tap(find.byTooltip('Share entire collection link file'));
          await tester.pumpAndSettle();
          Navigator.of(tester.element(sheet)).pop();
          await tester.pumpAndSettle();
          expect(pager.isExpanded, detailed);
          if (visibleAvatar != null) {
            expect(tester.element(avatar), same(visibleAvatar));
            expect(decodedAvatar, findsWidgets);
            expect(
              imageRequests.where((url) => url == avatarUrl).length,
              avatarRequestsBefore,
            );
          }
        }
        expect(sent, hasLength(4));
        expect(sent[0].text, startsWith('Post 120 by Artist on '));
        expect(sent[1].text, 'Work 120 by Artist on Pixiv');
        expect(sent[2].text, sent[0].text);
        expect(sent[3].text, sent[1].text);
        expect(sent[0].path, endsWith('work-page-120-0.bslink'));
        expect(sent[1].path, endsWith('work-120.bslink'));
        expect(tester.takeException(), isNull);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        router.dispose();
        observer.dispose();
        harness.dispose();
        await tester.pump(const Duration(minutes: 1));
      }
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets(
    'Share keeps native bottom clearance with viewer controls shown or hidden',
    (
      tester,
    ) async {
      _mobileViewport(tester);
      tester.view.padding = const FakeViewPadding(top: 24, bottom: 24);
      tester.view.viewPadding = const FakeViewPadding(top: 24, bottom: 24);
      addTearDown(tester.view.resetPadding);
      addTearDown(tester.view.resetViewPadding);
      addTearDown(tester.view.resetViewInsets);
      final harness = _Harness(posts: [_posts.first]);
      await tester.pumpWidget(harness.build(withNavigationChrome: true));
      await tester.pumpAndSettle();
      final pager = _pageViewController(tester);

      Future<double> openShare() async {
        final item = find.byType(PostDetailsItem<Post>).first;
        final context = tester.element(item);
        final container = ProviderScope.containerOf(context, listen: false);
        final config = _configs.first;
        unawaited(
          container
              .read(shareProvider)
              .sharePost(
                tester.widget<PostDetailsItem<Post>>(item).post!,
                config.auth,
                context: context,
                configViewer: config.viewer,
                download: config.download,
                filenameBuilder: null,
                imageCacheManager: container.read(
                  defaultImageCacheManagerProvider,
                ),
              ),
        );
        await tester.pumpAndSettle();
        final sheet = find.byType(UnifiedPostShareSheet);
        final content = find
            .descendant(of: sheet, matching: find.byType(SingleChildScrollView))
            .first;
        final bottom = tester.getBottomLeft(content).dy;
        Navigator.of(tester.element(sheet)).pop();
        await tester.pumpAndSettle();
        return bottom;
      }

      try {
        pager.showAllUI(immediately: true);
        await tester.pumpAndSettle();
        final obstruction = harness.container
            .read(navigationChromeProvider)
            .viewerBottomObstruction;
        expect(obstruction, greaterThan(24));
        final shown = await openShare();
        expect(pager.overlay.value, isTrue);
        pager.hideAllUI(immediately: true);
        await tester.pumpAndSettle();
        final hidden = await openShare();
        expect(pager.overlay.value, isFalse);
        expect(pager.detailsPreferred, isFalse);
        expect(shown, closeTo(hidden, 0.01));
        expect(hidden, closeTo(800 - 24 - 16, 0.01));

        tester.view.viewInsets = const FakeViewPadding(bottom: 220);
        tester.view.padding = const FakeViewPadding(top: 24);
        await tester.pumpAndSettle();
        expect(await openShare(), closeTo(800 - 220 - 16, 0.01));
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        harness.dispose();
        await tester.pump(const Duration(minutes: 1));
      }
    },
  );

  testWidgets(
    'both Group neighbors prepare a first batch without reporting display',
    (tester) async {
      _mobileViewport(tester);
      final pool = _groupEntry('previous', 10, BookmarkedPoolCategory.series);
      final related = GroupViewerEntry(
        summary: ContentGroupSummary(
          reference: const ContentReferenceCodec().parse(
            engine: BooruType.danbooru,
            site: Uri.parse(_configs.first.url),
            kind: ContentKind.group,
            sourceKey: 'related:20',
          ),
        ),
        occurrenceId: 'next',
        source: ViewerSourceBinding(_configs.first),
      );
      final queries = <GroupMemberQuery>[];
      final pending = <ContentReference, Completer<GroupMemberBatch>>{
        for (final entry in [pool, related])
          entry.summary.reference: Completer<GroupMemberBatch>(),
      };
      final displayed = <Object>{};
      final harness = _Harness(
        posts: const [],
        entries: [
          pool,
          PostViewerEntry(
            post: _posts.first,
            occurrenceId: 'current',
            source: ViewerSourceBinding(_configs.first),
          ),
          related,
        ],
        initialIndex: 1,
        mediaCapability: BooruGroupCapability(
          engine: BooruType.danbooru,
          keyCodec: const BooruContentKeyCodec(BooruType.danbooru),
          presentation: const _GalleryGroupPresentation(),
          createSource: (_, access) => _GalleryGroupSource(
            access,
            fetch: (query) {
              queries.add(query);
              return pending[query.reference]!.future;
            },
          ),
        ),
        onEntryDisplayed: (entry) => displayed.add(entry.occurrenceId),
      );
      _disposeAfterUnmount(tester, harness.dispose);
      await tester.pumpWidget(harness.build());
      for (var i = 0; i < 10 && queries.length < 2; i++) {
        await tester.pump();
      }
      expect(
        queries.map((query) => query.reference),
        unorderedEquals(pending.keys),
      );
      expect(queries.every((query) => query.cursor == null), isTrue);
      expect(_pageViewController(tester).page, 1);
      for (final result in pending.values) {
        result.complete((
          page: ContentPage<GroupMember>(items: const [], total: 0),
          resolved: const <ContentEntry>[],
        ));
      }
      await tester.pumpAndSettle();
      final gallery = find.text('gallery-next', skipOffstage: false);
      expect(gallery, findsOneWidget);
      final prepared = tester.element(gallery);
      final swipe = await tester.startGesture(
        tester.getCenter(find.byType(PageView).first),
      );
      await swipe.moveBy(const Offset(-24, 0));
      await swipe.moveBy(const Offset(-260, 0));
      await tester.pump();
      expect(tester.element(gallery), same(prepared));
      expect(displayed.intersection({'previous', 'next'}), isEmpty);
      await swipe.up();
      await tester.pumpAndSettle();
      expect(_pageViewController(tester).page, 2);
      expect(tester.element(gallery), same(prepared));
      expect(displayed, contains('next'));
      expect(queries, hasLength(2));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'a loaded Pool gallery reports its displayed occurrence without reading neighbors',
    (tester) async {
      _mobileViewport(tester);
      final displayed = <Object>{};
      final details = Completer<ContentGroupDetails>();
      final first = _groupEntry('first', 10, BookmarkedPoolCategory.series);
      final harness = _Harness(
        posts: const [],
        entries: [
          first,
          _groupEntry('second', 20, BookmarkedPoolCategory.collection),
        ],
        repository: const _GalleryRepository(),
        loadGroupDetails: (_) => details.future,
        onEntryDisplayed: (entry) => displayed.add(entry.occurrenceId),
      );
      _disposeAfterUnmount(tester, harness.dispose);
      await tester.pumpWidget(harness.build());
      await tester.pump();
      expect(displayed, isEmpty, reason: 'Loading a Pool is not display');
      details.complete(ContentGroupDetails(summary: first.summary));
      await tester.pumpAndSettle();
      expect(find.text('gallery-first'), findsOneWidget);
      expect(displayed, {'first'});
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'a Pool gallery loaded during a swipe waits until its occurrence is active again',
    (tester) async {
      _mobileViewport(tester);
      final displayed = <Object>{};
      final details = Completer<ContentGroupDetails>();
      final first = _groupEntry('first', 10, BookmarkedPoolCategory.series);
      final second = _groupEntry(
        'second',
        20,
        BookmarkedPoolCategory.collection,
      );
      final harness = _Harness(
        posts: const [],
        entries: [first, second],
        repository: const _GalleryRepository(),
        reduceAnimations: false,
        loadGroupDetails: (key) => key.reference == first.summary.reference
            ? details.future
            : Future.value(ContentGroupDetails(summary: second.summary)),
        onEntryDisplayed: (entry) => displayed.add(entry.occurrenceId),
      );
      _disposeAfterUnmount(tester, harness.dispose);
      await tester.pumpWidget(harness.build());
      await tester.pump();
      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(PageView).first),
      );
      await gesture.moveBy(const Offset(-20, 0));
      await gesture.moveBy(const Offset(-280, 0));
      expect(_pageViewController(tester).pageController.page, greaterThan(.5));
      details.complete(ContentGroupDetails(summary: first.summary));
      await tester.pump();
      await tester.pump();
      expect(displayed, isEmpty, reason: 'A held swipe is not settled display');
      await gesture.up();
      await tester.pumpAndSettle();
      expect(_pageViewController(tester).page, 1);
      expect(displayed, {'second'});
      await tester.drag(find.byType(PageView).first, const Offset(700, 0));
      await tester.pumpAndSettle();
      expect(_pageViewController(tester).page, 0);
      expect(displayed, {'first', 'second'});
      expect(tester.takeException(), isNull);
    },
  );

  for (final covered in [false, true]) {
    testWidgets(
      'a Pool gallery waits for ${covered ? 'its covering modal to close' : 'the app to resume'} before reporting display',
      (tester) async {
        _mobileViewport(tester);
        final displayed = <Object>{};
        final details = Completer<ContentGroupDetails>();
        final entry = _groupEntry('pool', 10, BookmarkedPoolCategory.series);
        final harness = _Harness(
          posts: const [],
          entries: [entry],
          repository: const _GalleryRepository(),
          loadGroupDetails: (_) => details.future,
          onEntryDisplayed: (entry) => displayed.add(entry.occurrenceId),
        );
        _disposeAfterUnmount(tester, harness.dispose);
        await tester.pumpWidget(harness.build());
        await tester.pump();
        final context = tester.element(find.byType(MixedPostDetailsPage));
        Future<void>? closed;
        if (covered) {
          closed = showDialog<void>(
            context: context,
            builder: (_) => const KurumiDialog(child: Text('Covered Viewer')),
          );
          await tester.pump();
        } else {
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.paused,
          );
          addTearDown(
            () => tester.binding.handleAppLifecycleStateChanged(
              AppLifecycleState.resumed,
            ),
          );
        }
        details.complete(ContentGroupDetails(summary: entry.summary));
        await tester.pumpAndSettle();
        expect(displayed, isEmpty);
        if (covered) {
          Navigator.of(context).pop();
          await closed;
        } else {
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.resumed,
          );
        }
        await tester.pumpAndSettle();
        expect(displayed, {'pool'});
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('a failed Pool gallery stays unread until retry succeeds', (
    tester,
  ) async {
    _mobileViewport(tester);
    final displayed = <Object>{};
    final entry = _groupEntry('pool', 10, BookmarkedPoolCategory.series);
    var fail = true;
    final harness = _Harness(
      posts: const [],
      entries: [entry],
      repository: const _GalleryRepository(),
      loadGroupDetails: (_) async {
        if (fail) throw StateError('Pool unavailable');
        return ContentGroupDetails(summary: entry.summary);
      },
      onEntryDisplayed: (entry) => displayed.add(entry.occurrenceId),
    );
    _disposeAfterUnmount(tester, harness.dispose);
    await tester.pumpWidget(harness.build());
    await tester.pumpAndSettle();
    expect(displayed, isEmpty);
    expect(find.text('Retry'), findsOneWidget);
    fail = false;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(displayed, {'pool'});
    expect(tester.takeException(), isNull);
  });

  for (final kind in ['work', 'series', 'pool', 'related']) {
    for (final scale in [1.0, 2.0]) {
      testWidgets(
        'shared Group modes keep occurrence and toolbar at 320dp: $kind scale=$scale',
        (tester) async {
          _mobileViewport(tester, size: const Size(320, 740));
          final pixiv = kind == 'work';
          final config = _configs[pixiv ? 2 : 0];
          final access = ContentAccessContext.profile(
            config: config,
            authEpoch: 1,
            policyEpoch: 1,
          );
          final reference = const ContentReferenceCodec().parse(
            engine: config.auth.booruType,
            site: Uri.parse(config.url),
            kind: ContentKind.group,
            sourceKey: pixiv
                ? 'work:120'
                : kind == 'related'
                ? 'related:1'
                : 'pool:10',
          );
          final entry = GroupViewerEntry(
            summary: pixiv
                ? pixivWorkSummary(works.work(), access)
                : ContentGroupSummary(
                    reference: reference,
                    title: 'Pool 10',
                    displayCategory: kind == 'series'
                        ? 'series'
                        : kind == 'pool'
                        ? 'collection'
                        : null,
                  ),
            occurrenceId: 'selected-group',
            source: ViewerSourceBinding(config),
          );
          final harness = _Harness(
            posts: const [],
            entries: [entry],
            overrides: [bookmarkProvider.overrideWith(_ViewerBookmarks.new)],
            mediaCapability: BooruGroupCapability(
              engine: reference.engine,
              keyCodec: BooruContentKeyCodec(reference.engine),
              presentation: pixiv
                  ? const PixivWorkPresentation()
                  : const DanbooruGroupPresentation(),
              createSource: (_, actor) => pixiv
                  ? PixivWorkSource(
                      access: actor,
                      fetchWork: (_) async => works.work(),
                    )
                  : _ReadingGroupSource(actor, entry.summary),
            ),
          );
          _disposeAfterUnmount(tester, harness.dispose, drainGridCaches: true);
          await tester.pumpWidget(
            harness.build(
              textScale: scale,
              theme: ThemeData(extensions: const [KurumiExtendedColorScheme()]),
            ),
          );
          await tester.pumpAndSettle();
          final reader = harness.container.read(
            groupReadingProvider(entry).notifier,
          );
          GroupReadingState reading() =>
              harness.container.read(groupReadingProvider(entry));
          expect(
            reading().layout,
            kind == 'pool' ? GroupLayout.memberGrid : GroupLayout.mediaPager,
          );
          if (kind == 'pool') {
            await tester.tap(
              find
                  .byKey(const ValueKey('group-view-toggle'))
                  .hitTestable()
                  .first,
            );
            await tester.pumpAndSettle();
          }
          var key = pixiv ? 'work-page:120:2' : 'slot:2';
          reading().checkpoint.pages!.jumpToPage(2);
          await tester.pumpAndSettle();
          expect(find.text('3 / 3'), findsWidgets);
          expect(
            find.byKey(const ValueKey('group-view-toggle')).hitTestable(),
            findsOneWidget,
          );
          expect(
            find.byType(ScopedBookmarkButton).hitTestable(),
            findsNWidgets(2),
          );
          if (kind != 'work') {
            expect(
              find.byKey(const ValueKey('group-order-selector')).hitTestable(),
              findsOneWidget,
            );
            expect(
              tester
                  .getTopLeft(
                    find.byKey(const ValueKey('group-order-selector')),
                  )
                  .dy,
              lessThan(80),
            );
            await reader.setOrder(kind == 'related' ? 'newest' : 'latest');
            await tester.pumpAndSettle();
            key = 'slot:2';
            expect(reading().checkpoint.memberKey, key);
            expect(reading().checkpoint.pages!.page, 0);
            expect(find.text('1 / 3'), findsWidgets);
          }
          final shared = tester.state(find.byType(PostDetailsPageView));
          await tester.tap(
            find.byKey(const ValueKey('group-view-toggle')).hitTestable().first,
          );
          await tester.pumpAndSettle();
          expect(reading().layout, GroupLayout.memberGrid);
          expect(reading().checkpoint.memberKey, key);
          expect(reading().returnToTimeline, isFalse);
          expect(tester.state(find.byType(PostDetailsPageView)), same(shared));
          await tester.tap(
            find.byKey(const ValueKey('group-view-toggle')).hitTestable().first,
          );
          await tester.pumpAndSettle();
          expect(reading().checkpoint.memberKey, key);
          final pager = _pageViewController(tester);
          await pager.expandToSnapPoint();
          await tester.pumpAndSettle();
          expect(
            find.byType(ScopedBookmarkButton).hitTestable(),
            findsNWidgets(2),
          );
          expect(
            find.byKey(const ValueKey('group-view-toggle')).hitTestable(),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox.shrink());
          harness.dispose();
          await tester.pump();
          await tester.pump(const Duration(minutes: 1));
        },
      );
    }
  }

  for (final reduceMotion in [false, true]) {
    testWidgets(
      'Single sort holds the old image and opens the new first image (reduce motion: $reduceMotion)',
      (tester) async {
        _mobileViewport(tester);
        final gate = Completer<void>();
        final fixture = _relatedReadingFixture(
          reducedMotion: reduceMotion,
          orderGate: gate.future,
          memberCount: 12,
        );
        final harness = fixture.harness;
        _disposeAfterUnmount(tester, harness.dispose, drainGridCaches: true);
        await tester.pumpWidget(harness.build());
        await tester.pumpAndSettle();
        final provider = groupReadingProvider(fixture.entry);
        final reader = harness.container.read(provider.notifier);
        final before = harness.container.read(provider);
        final pages = before.checkpoint.pages!;
        pages.jumpToPage(8);
        await tester.pumpAndSettle();
        Finder member(String key) => find
            .descendant(
              of: find.byKey(ValueKey(key)),
              matching: find.byType(PostDetailsItem<Post>),
            )
            .hitTestable();
        const selected = 'slot:8';
        final media = member(selected);
        final mediaState = tester.state(media);
        final rendition = find.descendant(
          of: media,
          matching: find.byType(PostMedia<Post>),
        );
        ExtendedImageController pixels() =>
            tester.widget<PostMedia<Post>>(rendition).imageController!;
        await tester.runAsync(
          () => pumpUntil(
            tester,
            () => pixels().imageInfo.value != null,
            reason: 'the selected member to decode',
          ),
        );
        final decoded = pixels().imageInfo.value!;
        final transform = tester
            .widget<PostDetailsItem<Post>>(media)
            .transformController;
        transform.value = Matrix4.diagonal3Values(2, 2, 1);
        await tester.pump();
        final matrix = transform.value.storage.toList();
        final outer = _pageViewController(tester);
        outer.synchronizeZoom(true);
        await tester.pump();

        final result = reader.setOrder('newest');
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        final preparing = harness.container.read(provider);
        expect(preparing.orderKey, 'oldest');
        expect(preparing.pendingOrderKey, 'newest');
        expect(preparing.sorting, isTrue);
        expect(tester.state(media), same(mediaState));
        expect(pixels().imageInfo.value, same(decoded));
        expect(transform.value.storage, matrix);
        expect(pages.page, 8);
        expect(
          find.byKey(const ValueKey('group-order-selector')).hitTestable(),
          findsOneWidget,
        );

        gate.complete();
        const first = 'slot:11';
        for (var n = 0; n < 8; n++) {
          await tester.pump(const Duration(milliseconds: 16));
          final order = harness.container.read(provider).orderKey;
          expect(
            member(order == 'newest' ? first : selected),
            findsOneWidget,
            reason: 'frame $n',
          );
        }
        expect(await result, GroupOrderResult.applied);
        final after = harness.container.read(provider);
        expect(after.orderKey, 'newest');
        expect(after.checkpoint.memberKey, first);
        expect(after.checkpoint.pages, same(pages));
        expect(pages.page, 0);
        expect(outer.zoom.value, isFalse);
        expect(find.text('1 / 12'), findsWidgets);
        pages.jumpToPage(1);
        await tester.pumpAndSettle();
        expect(after.checkpoint.memberKey, 'slot:10');
      },
    );
  }

  testWidgets(
    'Single sort prepares the first batch even when the old selection moves to the tail',
    (tester) async {
      _mobileViewport(tester);
      final reads = <int>[];
      final fixture = _relatedReadingFixture(
        memberCount: 27,
        targetPageSize: 3,
        onTargetPage: reads.add,
      );
      final harness = fixture.harness;
      _disposeAfterUnmount(tester, harness.dispose, drainGridCaches: true);
      await tester.pumpWidget(harness.build());
      await tester.pumpAndSettle();
      final provider = groupReadingProvider(fixture.entry);
      final reading = harness.container.read(provider);
      final reader = harness.container.read(provider.notifier);
      final result = reader.setOrder('newest');
      await tester.pumpAndSettle();

      expect(await result, GroupOrderResult.applied);
      expect(reads, [0]);
      expect(harness.container.read(provider).orderKey, 'newest');
      expect(reading.checkpoint.pages?.page, 0);
      expect(reading.checkpoint.memberKey, 'slot:26');
    },
  );

  testWidgets('changing view cancels a delayed Single sort', (tester) async {
    _mobileViewport(tester);
    final gate = Completer<void>();
    final fixture = _relatedReadingFixture(orderGate: gate.future);
    final harness = fixture.harness;
    _disposeAfterUnmount(tester, harness.dispose, drainGridCaches: true);
    await tester.pumpWidget(
      harness.build(
        theme: ThemeData(extensions: const [KurumiExtendedColorScheme()]),
      ),
    );
    await tester.pumpAndSettle();
    final provider = groupReadingProvider(fixture.entry);
    final pending = harness.container
        .read(provider.notifier)
        .setOrder('newest');
    await tester.pump();
    expect(harness.container.read(provider).sorting, isTrue);
    await tester.tap(
      find.byKey(const ValueKey('group-view-toggle')).hitTestable(),
    );
    await tester.pumpAndSettle();
    expect(await pending, GroupOrderResult.unchanged);
    gate.complete();
    await tester.pumpAndSettle();
    final reading = harness.container.read(provider);
    expect(reading.layout, GroupLayout.memberGrid);
    expect(reading.orderKey, 'oldest');
    expect(reading.pendingOrderKey, isNull);
  });

  testWidgets('fresh Series never stages a stored cover as a Post', (
    tester,
  ) async {
    _mobileViewport(tester);
    final config = _configs.first;
    final category = Completer<void>();
    final reference = const ContentReferenceCodec().parse(
      engine: BooruType.danbooru,
      site: Uri.parse(config.url),
      kind: ContentKind.group,
      sourceKey: 'pool:10',
    );
    final cover = Uri.parse('${config.url}/saved-series-cover.jpg');
    final entry = GroupViewerEntry(
      summary: ContentGroupSummary(
        reference: reference,
        displayCategory: 'series',
        cover: GroupCover(thumbnail: cover, sample: cover),
      ),
      source: ViewerSourceBinding(config),
      occurrenceId: 'series-with-cover',
    );
    final harness = _Harness(
      posts: const [],
      entries: [entry],
      overrides: [bookmarkProvider.overrideWith(_ViewerBookmarks.new)],
      mediaCapability: BooruGroupCapability(
        engine: BooruType.danbooru,
        keyCodec: const BooruContentKeyCodec(BooruType.danbooru),
        presentation: const DanbooruGroupPresentation(),
        createSource: (_, access) => _ReadingGroupSource(
          access,
          entry.summary,
          detailsGate: category.future,
        ),
      ),
    );
    _disposeAfterUnmount(tester, harness.dispose, drainGridCaches: true);
    final coverImage = find.byWidgetPredicate(
      (widget) => widget is BooruImage && widget.imageUrl == cover.toString(),
    );
    await tester.pumpWidget(harness.build());
    for (var frame = 0; frame < 4; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
      expect(coverImage, findsNothing);
      expect(find.byType(PostDetailsItem<Post>).hitTestable(), findsNothing);
    }

    category.complete();
    await tester.pump();
    await tester.pump();
    final reading = harness.container.read(groupReadingProvider(entry));
    expect(reading.layout, GroupLayout.mediaPager);
    expect(reading.orderKey, 'order');
    final active = tester.widget<PostDetailsItem<Post>>(
      find.byType(PostDetailsItem<Post>).hitTestable(),
    );
    expect(active.post?.id, 1);
    expect(coverImage, findsNothing);
    await tester.pumpAndSettle();
  });

  for (final pixiv in [false, true]) {
    testWidgets(
      'Timeline swipes show the destination first Details section (Pixiv: $pixiv)',
      (
        tester,
      ) async {
        _mobileViewport(tester);
        final configs = List.of(_configs);
        final targetIndex = pixiv ? 2 : 0;
        final target = configs[targetIndex] = configs[targetIndex].copyWith(
          layout: () => LayoutConfigs(
            home: null,
            previewDetails: null,
            details: [
              CustomDetailsPartKey(pixiv ? 'fileDetails' : 'info'),
              const CustomDetailsPartKey('toolbar'),
            ],
          ),
        );
        final pool = GroupViewerEntry(
          summary: ContentGroupSummary(
            reference: const ContentReferenceCodec().parse(
              engine: BooruType.danbooru,
              site: Uri.parse(configs.first.url),
              kind: ContentKind.group,
              sourceKey: 'pool:10',
            ),
            title: 'Collection',
            displayCategory: 'collection',
          ),
          source: ViewerSourceBinding(configs.first),
          occurrenceId: 'timeline',
        );
        final displayed = <Object>{};
        final harness = _Harness(
          posts: const [],
          configurations: configs,
          hasPremiumLayout: true,
          entries: [
            PostViewerEntry(
              post: _posts[1],
              occurrenceId: 'origin',
              source: ViewerSourceBinding(configs[1]),
            ),
            pool,
            if (pixiv)
              GroupViewerEntry(
                summary: pixivWorkSummary(
                  works.work(),
                  ContentAccessContext.profile(
                    config: target,
                    authEpoch: 1,
                    policyEpoch: 1,
                  ),
                ),
                occurrenceId: 'destination',
                source: ViewerSourceBinding(target),
              )
            else
              PostViewerEntry(
                post: _posts.first,
                occurrenceId: 'destination',
                source: ViewerSourceBinding(target),
              ),
          ],
          onEntryDisplayed: (entry) => displayed.add(entry.occurrenceId),
          overrides: [bookmarkProvider.overrideWith(_ViewerBookmarks.new)],
          groupCapabilities: [
            BooruGroupCapability(
              engine: BooruType.danbooru,
              keyCodec: const BooruContentKeyCodec(BooruType.danbooru),
              presentation: const DanbooruGroupPresentation(),
              createSource: (_, access) =>
                  _ReadingGroupSource(access, pool.summary),
            ),
            if (pixiv)
              BooruGroupCapability(
                engine: BooruType.pixiv,
                keyCodec: const BooruContentKeyCodec(BooruType.pixiv),
                presentation: const PixivWorkPresentation(),
                createSource: (_, access) => PixivWorkSource(
                  access: access,
                  fetchWork: (id) async => works.work(id: id, pageCount: 1),
                ),
              ),
          ],
        );
        try {
          await tester.pumpWidget(
            harness.build(
              theme: ThemeData(extensions: const [KurumiExtendedColorScheme()]),
            ),
          );
          await tester.pumpAndSettle();
          final pager = _pageViewController(tester);
          await pager.expandToSnapPoint();
          await tester.pumpAndSettle();
          pager.jumpToPage(1);
          await tester.pumpAndSettle();
          expect(find.byType(PostGrid<Post>).hitTestable(), findsOneWidget);

          final destination = find.byKey(
            const ValueKey(('viewer-details-scroll', 2)),
          );
          final section = find.descendant(
            of: destination,
            matching: pixiv
                ? find.text('File Details')
                : find.byType(InformationSection),
          );
          Future<TestGesture> holdSwipe() async {
            final drag = await tester.startGesture(const Offset(350, 210));
            await drag.moveBy(
              const Offset(-24, 0),
              timeStamp: const Duration(milliseconds: 20),
            );
            await drag.moveBy(
              const Offset(-285, 0),
              timeStamp: const Duration(milliseconds: 120),
            );
            await tester.pump();
            await tester.pump();
            expect(pager.page, 1);
            expect(pager.precisePage.value, greaterThan(1.5));
            expect(section, findsOneWidget);
            expect(
              tester
                  .getRect(section)
                  .overlaps(const Rect.fromLTWH(0, 0, 400, 800)),
              isTrue,
            );
            return drag;
          }

          final cancelled = await holdSwipe();
          await cancelled.moveBy(
            const Offset(305, 0),
            timeStamp: const Duration(milliseconds: 240),
          );
          await cancelled.up(timeStamp: const Duration(milliseconds: 400));
          await tester.pumpAndSettle();
          expect(pager.page, 1);
          expect(displayed, isNot(contains('destination')));

          final held = await holdSwipe();
          final before = tester.element(section);
          final top = tester.getTopLeft(section).dy;
          await held.up(timeStamp: const Duration(milliseconds: 300));
          await tester.pumpAndSettle();
          expect(pager.page, 2);
          expect(tester.element(section), same(before));
          expect(tester.getTopLeft(section).dy, closeTo(top, 0.01));
          expect(pager.isExpanded, isTrue);
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          harness.dispose();
          await tester.pump(const Duration(minutes: 1));
        }
      },
    );
  }

  testWidgets(
    'outer swipes keep Timeline and Single across a plain Post',
    (tester) async {
      _mobileViewport(tester);
      final config = _configs.first;
      final binding = ViewerSourceBinding(config);
      GroupViewerEntry group(String category, int poolId) => GroupViewerEntry(
        summary: ContentGroupSummary(
          reference: const ContentReferenceCodec().parse(
            engine: BooruType.danbooru,
            site: Uri.parse(config.url),
            kind: ContentKind.group,
            sourceKey: 'pool:$poolId',
          ),
          title: category,
          displayCategory: category,
        ),
        source: binding,
        occurrenceId: category,
      );
      final collection = group('collection', 10);
      final series = group('series', 20);
      final membershipReads = <ContentReference>[];
      final displayed = <Object>{};
      final harness = _Harness(
        posts: const [],
        entries: [
          collection,
          PostViewerEntry(
            post: _posts.first,
            occurrenceId: 'ordinary',
            source: binding,
          ),
          series,
        ],
        onEntryDisplayed: (entry) => displayed.add(entry.occurrenceId),
        overrides: [bookmarkProvider.overrideWith(_ViewerBookmarks.new)],
        mediaCapability: BooruGroupCapability(
          engine: BooruType.danbooru,
          keyCodec: const BooruContentKeyCodec(BooruType.danbooru),
          presentation: const DanbooruGroupPresentation(),
          createSource: (_, access) => _ReadingGroupSource(
            access,
            collection.summary,
            onMemberQuery: (query) => membershipReads.add(query.reference),
            summaries: {
              collection.contentReference: collection.summary,
              series.contentReference: series.summary,
            },
          ),
        ),
      );
      try {
        await tester.pumpWidget(
          harness.build(
            theme: ThemeData(extensions: const [KurumiExtendedColorScheme()]),
          ),
        );
        await tester.pumpAndSettle();

        GroupLayout view(GroupViewerEntry entry) =>
            harness.container.read(groupReadingProvider(entry)).layout;
        final pager = _pageViewController(tester);
        Future<void> swipe(int direction, int target) async {
          await tester.dragFrom(
            const Offset(150, 190),
            Offset(direction * 300.0, 0),
          );
          await tester.pumpAndSettle();
          expect(pager.page, target);
        }

        expect(view(collection), GroupLayout.memberGrid);
        await swipe(-1, 1);
        await pager.expandToSnapPoint();
        await tester.pumpAndSettle();
        final seriesGrid = find.descendant(
          of: find.byKey(
            const PageStorageKey<Object>('series'),
            skipOffstage: false,
          ),
          matching: find.byType(PostGrid<Post>, skipOffstage: false),
        );
        final abandoned = await tester.startGesture(const Offset(320, 190));
        await abandoned.moveBy(const Offset(-24, 0));
        await abandoned.moveBy(const Offset(-170, 0));
        await tester.pump();
        expect(seriesGrid, findsOneWidget);
        expect(displayed, isNot(contains('series')));
        await abandoned.moveBy(const Offset(190, 0));
        await abandoned.up();
        await tester.pumpAndSettle();
        expect(pager.page, 1);
        expect(displayed, isNot(contains('series')));

        final held = await tester.startGesture(const Offset(320, 190));
        await held.moveBy(const Offset(-24, 0));
        await held.moveBy(const Offset(-270, 0));
        await tester.pump();
        await tester.pump();
        expect(pager.page, 1);
        expect(pager.precisePage.value, greaterThan(1.5));
        expect(seriesGrid, findsOneWidget);
        final passiveGrid = tester.element(seriesGrid);
        expect(
          find.descendant(
            of: seriesGrid,
            matching: find.byType(PostGridItem, skipOffstage: false),
          ),
          findsWidgets,
        );
        expect(displayed, isNot(contains('series')));
        await held.up();
        await tester.pumpAndSettle();
        expect(pager.page, 2);
        expect(tester.element(seriesGrid), same(passiveGrid));
        expect(displayed, contains('series'));
        expect(view(series), GroupLayout.memberGrid);
        expect(find.byType(PostGrid<Post>).hitTestable(), findsOneWidget);
        await tester.tap(
          find.byKey(const ValueKey('group-view-toggle')).hitTestable(),
        );
        await tester.pumpAndSettle();
        expect(view(series), GroupLayout.mediaPager);
        await swipe(1, 1);
        expect(pager.isExpanded, isTrue);
        await swipe(1, 0);
        expect(pager.isExpanded, isTrue);
        expect(view(collection), GroupLayout.mediaPager);
        expect(find.byType(MediaGroupPage).hitTestable(), findsOneWidget);
        expect(
          membershipReads,
          unorderedEquals([
            collection.contentReference,
            series.contentReference,
          ]),
        );
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        harness.dispose();
        await tester.pump(const Duration(minutes: 1));
      }
    },
  );

  testWidgets(
    'a carried Pixiv Timeline paints before settlement and keeps its grid',
    (
      tester,
    ) async {
      _mobileViewport(tester);
      final config = _configs[2];
      final access = ContentAccessContext.profile(
        config: config,
        authEpoch: 1,
        policyEpoch: 1,
      );
      final worksDisplayed = <Object>{};
      final reads = <int>[];
      final harness = _Harness(
        posts: const [],
        entries: [
          GroupViewerEntry(
            summary: pixivWorkSummary(
              works.work(),
              access,
            ),
            occurrenceId: 120,
            source: ViewerSourceBinding(config),
          ),
          PostViewerEntry(
            post: _posts.first,
            occurrenceId: 'middle',
            source: ViewerSourceBinding(_configs.first),
          ),
          GroupViewerEntry(
            summary: pixivWorkSummary(
              works.work(id: 122),
              access,
            ),
            occurrenceId: 122,
            source: ViewerSourceBinding(config),
          ),
        ],
        onEntryDisplayed: (entry) => worksDisplayed.add(entry.occurrenceId),
        overrides: [bookmarkProvider.overrideWith(_ViewerBookmarks.new)],
        mediaCapability: BooruGroupCapability(
          engine: BooruType.pixiv,
          keyCodec: const BooruContentKeyCodec(BooruType.pixiv),
          presentation: const PixivWorkPresentation(),
          createSource: (_, authorized) => PixivWorkSource(
            access: authorized,
            fetchWork: (id) async {
              reads.add(id);
              return works.work(id: id);
            },
          ),
        ),
      );

      try {
        await tester.pumpWidget(harness.build());
        await tester.pumpAndSettle();
        final pager = _pageViewController(tester);
        await pager.expandToSnapPoint();
        await tester.pumpAndSettle();
        final checkpoint = tester
            .widget<MediaGroupPage>(
              find.byType(MediaGroupPage).hitTestable().first,
            )
            .checkpoint;
        ScrollController detailsScroll() => tester
            .widget<CustomScrollView>(
              find.byKey(const ValueKey(('viewer-details-scroll', 0))),
            )
            .controller!;
        expect(detailsScroll().position.maxScrollExtent, greaterThan(0));
        final firstOffset = detailsScroll().position.maxScrollExtent / 2;
        detailsScroll().jumpTo(firstOffset);
        await tester.pump();
        checkpoint.navigate!(1);
        await tester.pumpAndSettle();
        expect(pager.isExpanded, isTrue);
        expect(detailsScroll().offset, 0);
        checkpoint.navigate!(0);
        await tester.pumpAndSettle();
        expect(pager.isExpanded, isTrue);
        expect(detailsScroll().offset, closeTo(firstOffset, 1));
        await pager.resetSheet();
        await tester.pumpAndSettle();
        pager.showAllUI(immediately: true);
        await tester.pump();
        await tester.tap(
          find.byKey(const ValueKey('group-view-toggle')).hitTestable(),
        );
        await tester.pumpAndSettle();
        pager.jumpToPage(1);
        pager.hideAllUI(immediately: true);
        await tester.pumpAndSettle();

        for (final (id, direction) in [(122, -1.0), (120, 1.0)]) {
          final timeline = find.byWidgetPredicate(
            (widget) =>
                widget is GroupMediaTimeline && widget.entry.occurrenceId == id,
            skipOffstage: false,
          );
          final drag = await tester.startGesture(
            Offset(direction < 0 ? 320 : 80, 200),
          );
          await drag.moveBy(
            Offset(24 * direction, 0),
            timeStamp: const Duration(milliseconds: 20),
          );
          await drag.moveBy(
            Offset(310 * direction, 0),
            timeStamp: const Duration(milliseconds: 120),
          );
          await tester.pump();
          await tester.pump();
          expect(pager.page, 1);
          expect((pager.precisePage.value! - 1).abs(), greaterThan(0.65));
          expect(
            find.descendant(
              of: timeline,
              matching: find.byType(PostGridItem, skipOffstage: false),
            ),
            findsWidgets,
          );
          final state = tester.state(timeline);
          if (id == 122) expect(worksDisplayed, isNot(contains(id)));
          await drag.up(timeStamp: const Duration(milliseconds: 250));
          await tester.pumpAndSettle();
          expect(pager.page, id == 122 ? 2 : 0);
          expect(tester.state(timeline), same(state));
          expect(worksDisplayed, contains(id));
          pager.jumpToPage(1);
          await tester.pumpAndSettle();
        }
        expect(reads.where((id) => id == 122), hasLength(1));
        expect(tester.takeException(), isNull);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        harness.dispose();
        await tester.pump(const Duration(minutes: 1));
      }
    },
  );

  testWidgets(
    'Gallery Customize UI saves the displayed profile and section order',
    (tester) async {
      _mobileViewport(tester, size: const Size(320, 800));
      final access = galleries.galleryAccess();
      final fixture = access.config!.copyWith(name: 'Gallery profile');
      final profile = fixture.toBooruConfigData().toBooruConfig(
        id: fixture.id,
      )!;
      final otherProfile = BooruConfig.fromJson({
        ...profile.toJson(),
        'id': '22222222-2222-4222-8222-222222222222',
        'name': 'Other Gallery profile',
      });
      final profiles = MemoryBooruConfigRepository(
        configs: [profile, otherProfile],
      );
      final gallery = NhentaiGalleryDetails.fromJson(galleries.galleryJson());
      final entry = GroupViewerEntry(
        summary: nhentaiGalleryDetails(
          gallery,
          access,
          galleries.galleryPolicy(),
        ).summary,
        occurrenceId: 'customize-gallery',
        source: ViewerSourceBinding(profile),
      );
      DetailsLayoutManagerParams? manager;
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => MixedPostDetailsPage(
              posts: const [],
              entries: [entry],
              initialIndex: 0,
              initialThumbnailUrl: null,
              scrollController: null,
              disclaimer: null,
            ),
          ),
          GoRoute(
            path: '/details_manager',
            builder: (_, state) {
              manager = state.extra! as DetailsLayoutManagerParams;
              return const Scaffold(body: Text('Gallery layout editor'));
            },
          ),
        ],
      );
      addTearDown(router.dispose);
      final harness = _Harness(
        router: router,
        configurations: [profile, otherProfile],
        entries: [entry],
        loadMedia: false,
        hasPremiumLayout: true,
        allowCustomize: true,
        postPresentation: NhentaiBuilder().postPresentation,
        overrides: [
          booruConfigRepoProvider.overrideWithValue(profiles),
          nhentaiAvailableProvider.overrideWithValue(true),
          nhentaiRelatedGalleriesProvider.overrideWith((ref, key) => const []),
          bookmarkProvider.overrideWith(_ViewerBookmarks.new),
        ],
        mediaCapability: BooruGroupCapability(
          engine: BooruType.nhentai,
          keyCodec: const BooruContentKeyCodec(BooruType.nhentai),
          presentation: const NhentaiGroupPresentation(),
          createSource: (_, actor) => NhentaiGallerySource(
            access: actor,
            fetchGallery: (_) async => gallery,
            mediaPolicy: () async => galleries.galleryPolicy(),
          ),
        ),
      );
      _disposeAfterUnmount(tester, harness.dispose, drainGridCaches: true);
      await tester.pumpWidget(harness.buildRouter(router));
      await tester.pumpAndSettle();
      await _pageViewController(tester).expandToSnapPoint();
      await tester.pumpAndSettle();

      expect(find.text('Uploaded', skipOffstage: false), findsOneWidget);
      final customize = find.text('Customize UI', skipOffstage: false);
      expect(customize, findsOneWidget);
      await tester.ensureVisible(customize);
      await tester.pumpAndSettle();
      expect(customize.hitTestable(), findsOneWidget);
      await tester.tap(customize.hitTestable());
      await tester.pumpAndSettle();
      expect(find.text('Gallery layout editor'), findsOneWidget);
      expect(manager!.availableParts, {
        DetailsPart.toolbar,
        DetailsPart.galleryTitle,
        DetailsPart.galleryInfo,
        DetailsPart.tags,
        DetailsPart.galleryRelated,
        DetailsPart.fileDetails,
      });
      final savedOrder = convertDetailsParts([
        DetailsPart.galleryInfo,
        DetailsPart.galleryTitle,
      ]);
      manager!.onUpdate(savedOrder);
      await tester.pumpAndSettle();
      expect(profiles.configs.first.layout?.galleryDetails, savedOrder);
      expect(profiles.configs.last, otherProfile);
      expect(entry.source!.resolve(profiles.configs), isNotNull);
      expect(
        harness.container
            .read(booruConfigProvider)
            .first
            .layout
            ?.galleryDetails,
        savedOrder,
      );
      router.pop();
      await tester.pumpAndSettle();
      expect(
        tester
            .widgetList<PostDetailsPageConfiguration>(
              find.byType(PostDetailsPageConfiguration, skipOffstage: false),
            )
            .where((page) => page.galleryAccess != null)
            .single
            .preferredParts,
        orderedEquals([DetailsPart.galleryInfo, DetailsPart.galleryTitle]),
      );
      expect(find.byType(RawTagsTile, skipOffstage: false), findsNothing);
      final uploaded = find.text('Uploaded', skipOffstage: false).hitTestable();
      final title = find
          .descendant(
            of: find.byType(ArtistSection, skipOffstage: false),
            matching: find.text('Fixture Gallery', skipOffstage: false),
          )
          .hitTestable();
      expect(uploaded, findsOneWidget);
      expect(title, findsOneWidget);
      expect(
        tester.getTopLeft(uploaded).dy,
        lessThan(tester.getTopLeft(title).dy),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Gallery viewer shows a working Favorite and retains Timeline page identity',
    (tester) async {
      _mobileViewport(tester, size: const Size(320, 800));
      final access = galleries.galleryAccess();
      final config = access.config!.copyWith(
        apiKey: 'synthetic-gallery-api-key',
      );
      final gallery = NhentaiGalleryDetails.fromJson(galleries.galleryJson());
      final requests = <(String, String)>[];
      var favorited = false;
      final account = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (request, handler) {
              requests.add((request.method, request.uri.path));
              if (request.method == 'POST') {
                favorited = true;
              }
              handler.resolve(
                Response(
                  requestOptions: request,
                  statusCode: 200,
                  data: {'favorited': favorited},
                ),
              );
            },
          ),
        );
      addTearDown(() => account.close(force: true));
      final entry = GroupViewerEntry(
        summary: nhentaiGalleryDetails(
          gallery,
          access,
          galleries.galleryPolicy(),
        ).summary,
        occurrenceId: 'gallery-fixture',
        source: ViewerSourceBinding(config),
      );
      final harness = _Harness(
        configurations: [config],
        posts: const [],
        entries: [entry],
        loadMedia: false,
        postPresentation: NhentaiBuilder().postPresentation,
        overrides: [
          nhentaiAvailableProvider.overrideWithValue(true),
          persistentCacheStoreProvider.overrideWithValue(
            MemoryPersistentCacheStore(),
          ),
          nhentaiAccountClientProvider.overrideWith(
            (ref, _) => NhentaiAccountClient(dio: account),
          ),
          bookmarkProvider.overrideWith(_ViewerBookmarks.new),
        ],
        mediaCapability: BooruGroupCapability(
          engine: BooruType.nhentai,
          keyCodec: const BooruContentKeyCodec(BooruType.nhentai),
          presentation: const NhentaiGroupPresentation(),
          createSource: (_, actor) => NhentaiGallerySource(
            access: actor,
            fetchGallery: (_) async => gallery,
            mediaPolicy: () async => galleries.galleryPolicy(),
          ),
        ),
      );
      _disposeAfterUnmount(tester, harness.dispose, drainGridCaches: true);
      await tester.pumpWidget(harness.build(textScale: 1.5));
      await tester.pumpAndSettle();
      final favorite = find.byType(FavoritePostButton).hitTestable();
      expect(favorite, findsOneWidget);
      expect(requests, isEmpty);
      expect(tester.widget<FavoritePostButton>(favorite).isFaved, isFalse);
      expect(
        find.ancestor(
          of: favorite,
          matching: find.byType(SimplePostActionToolbar<Post>),
        ),
        findsOneWidget,
      );
      await tester.tap(favorite);
      await tester.pumpAndSettle();
      expect(tester.widget<FavoritePostButton>(favorite).isFaved, isTrue);
      expect(requests, [('POST', '/api/v2/galleries/101/favorite')]);
      final toggle = find
          .byKey(const ValueKey('group-view-toggle'))
          .hitTestable();
      expect(toggle, findsOneWidget);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      final timeline = find.byType(GroupMediaTimeline);
      expect(timeline.hitTestable(), findsOneWidget);
      expect(
        find.descendant(of: timeline, matching: find.text('2')),
        findsOneWidget,
      );
      final tiles = tester.widgetList<PostGridItem>(
        find.descendant(of: timeline, matching: find.byType(PostGridItem)),
      );
      expect(tiles, hasLength(2));
      tiles.last.onTap!(const GridThumbnailMedia(url: '', aspectRatio: null));
      await tester.pumpAndSettle();
      final reading = harness.container.read(groupReadingProvider(entry));
      expect(reading.checkpoint.memberKey, 'gallery-page:101:3');
      expect(reading.returnToTimeline, isTrue);
      await Navigator.of(tester.element(find.byType(PostDetailsPageView)))
          .maybePop();
      await tester.pumpAndSettle();
      expect(timeline.hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Gallery page counter stays in place throughout member swipes', (
    tester,
  ) async {
    _mobileViewport(tester);
    final access = galleries.galleryAccess();
    final config = access.config!;
    final gallery = NhentaiGalleryDetails.fromJson({
      ...galleries.galleryJson(),
      'num_pages': 2,
      'pages': [
        for (final number in [1, 2])
          {
            'number': number,
            'path': 'galleries/7001/$number.webp',
            'width': 100,
            'height': 200,
          },
      ],
    });
    final policy = galleries.galleryPolicy();
    final harness = _Harness(
      configurations: [config],
      entries: [
        GroupViewerEntry(
          summary: nhentaiGalleryDetails(gallery, access, policy).summary,
          occurrenceId: 'gallery-counter',
          source: ViewerSourceBinding(config),
        ),
      ],
      loadMedia: false,
      hideOverlay: true,
      reduceAnimations: false,
      overrides: [
        nhentaiAvailableProvider.overrideWithValue(true),
        bookmarkProvider.overrideWith(_ViewerBookmarks.new),
      ],
      mediaCapability: BooruGroupCapability(
        engine: BooruType.nhentai,
        keyCodec: const BooruContentKeyCodec(BooruType.nhentai),
        presentation: const NhentaiGroupPresentation(),
        createSource: (_, actor) => NhentaiGallerySource(
          access: actor,
          fetchGallery: (_) async => gallery,
          mediaPolicy: () async => policy,
        ),
      ),
    );
    _disposeAfterUnmount(tester, harness.dispose);
    await tester.pumpWidget(harness.build());
    await tester.pumpAndSettle();

    final group = find.byType(MediaGroupPage);
    final inner = tester.widget<MediaGroupPage>(group).checkpoint.pages!;
    final counter = find.byType(MediaGroupPageIndicator);
    final bubble = find.descendant(
      of: counter,
      matching: find.byType(AnimatedOpacity),
    );
    expect(find.text('1 / 2'), findsOneWidget);
    final anchor = tester.getBottomRight(bubble);

    void expectStationaryCounter() {
      expect(counter, findsOneWidget);
      expect(tester.widget<AnimatedOpacity>(bubble).opacity, 1);
      expect(tester.getBottomRight(bubble), anchor);
    }

    for (final (direction, target) in [(-1.0, 1), (1.0, 0)]) {
      final swipe = await tester.startGesture(tester.getCenter(group));
      await swipe.moveBy(Offset(direction * 30, 0));
      await swipe.moveBy(Offset(direction * 100, 0));
      await tester.pump();
      expect(inner.page, inExclusiveRange(0, 1));
      expectStationaryCounter();

      await swipe.moveBy(Offset(direction * 145, 0));
      await swipe.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 32));
      expect(inner.page, inExclusiveRange(0, 1));
      expectStationaryCounter();

      await tester.pumpAndSettle();
      expect(inner.page, target.toDouble());
      expect(find.text('${target + 1} / 2'), findsOneWidget);
      expectStationaryCounter();
    }
  });

  for (final available in [2, 1]) {
    testWidgets(
      'fresh Pixiv Work with unknown total supersedes stored single ($available available)',
      (tester) async {
        _mobileViewport(tester);
        final config = _configs[2];
        final access = ContentAccessContext.profile(
          config: config,
          authEpoch: 1,
          policyEpoch: 1,
        );
        final stored = pixivWorkDetails(works.work(pageCount: 1), access);
        final entry = GroupViewerEntry(
          summary: stored.summary,
          storedDetails: stored,
          occurrenceId: 'saved-single',
          source: ViewerSourceBinding(config),
        );
        final harness = _Harness(
          posts: const [],
          loadMedia: false,
          entries: [entry],
          overrides: [bookmarkProvider.overrideWith(_ViewerBookmarks.new)],
          mediaCapability: BooruGroupCapability(
            engine: BooruType.pixiv,
            keyCodec: const BooruContentKeyCodec(BooruType.pixiv),
            presentation: const PixivWorkPresentation(),
            createSource: (_, actor) => PixivWorkSource(
              access: actor,
              fetchWork: (id) async => works.work(
                id: id,
                pageCount: null,
                pages: [for (var i = 0; i < available; i++) works.page(id, i)],
              ),
            ),
          ),
        );
        _disposeAfterUnmount(tester, harness.dispose);
        await tester.pumpWidget(harness.build());
        await tester.pumpAndSettle();
        await _pageViewController(tester).expandToSnapPoint();
        await tester.pumpAndSettle();
        final state = harness.container.read(mediaGroupProvider(entry));
        expect(state.details!.summary.memberCount, isNull);
        expect(state.members!.resolved, hasLength(available));
        expect(
          find.byTooltip('Bookmark: Entire Work').hitTestable(),
          findsOneWidget,
        );
        expect(
          find.byTooltip('Bookmark: Current Page').hitTestable(),
          findsOneWidget,
        );
        final member = tester
            .widgetList<ScopedBookmarkButton>(
              find.byType(ScopedBookmarkButton).hitTestable(),
            )
            .singleWhere(
              (button) => button.scope == BookmarkTargetScope.member,
            );
        expect(
          (member.request! as PostBookmarkPickerRequest).post,
          same(state.postAt(0)),
        );
      },
    );
  }

  for (final advertised in [1, 3]) {
    testWidgets(
      'single-image Pixiv Work stays in Single during Timeline swipes (listed Pages: $advertised)',
      (tester) async {
        _mobileViewport(tester);
        final config = _configs[2];
        final access = ContentAccessContext.profile(
          config: config,
          authEpoch: 1,
          policyEpoch: 1,
        );
        final harness = _Harness(
          posts: const [],
          loadMedia: false,
          entries: [
            for (final id in [120, 121, 122])
              GroupViewerEntry(
                summary: pixivWorkSummary(
                  works.work(id: id, pageCount: id == 121 ? advertised : 3),
                  access,
                ),
                occurrenceId: id,
                source: ViewerSourceBinding(config),
              ),
          ],
          overrides: [bookmarkProvider.overrideWith(_ViewerBookmarks.new)],
          mediaCapability: BooruGroupCapability(
            engine: BooruType.pixiv,
            keyCodec: const BooruContentKeyCodec(BooruType.pixiv),
            presentation: const PixivWorkPresentation(),
            createSource: (_, actor) => PixivWorkSource(
              access: actor,
              fetchWork: (id) async =>
                  works.work(id: id, pageCount: id == 121 ? 1 : 3),
            ),
          ),
        );
        _disposeAfterUnmount(tester, harness.dispose, drainGridCaches: true);
        await tester.pumpWidget(harness.build());
        await tester.pumpAndSettle();

        final timeline = find.byType(PixivWorkTimeline).hitTestable();
        final toggle = find
            .byKey(const ValueKey('group-view-toggle'))
            .hitTestable();
        await tester.tap(toggle);
        await tester.pumpAndSettle();
        expect(timeline, findsOneWidget);
        final pager = _pageViewController(tester);
        Future<void> next(int index) async {
          await tester.dragFrom(const Offset(150, 190), const Offset(-300, 0));
          await tester.pumpAndSettle();
          expect(pager.page, index);
        }

        await next(1);
        expect(timeline, findsNothing);
        expect(toggle, findsNothing);
        expect(find.byType(MediaGroupPage).hitTestable(), findsOneWidget);
        await pager.expandToSnapPoint();
        await tester.pumpAndSettle();
        expect(toggle, findsNothing);
        expect(
          find.byTooltip('Bookmark: Entire Work').hitTestable(),
          findsOneWidget,
        );
        expect(
          find.byTooltip('Bookmark: Current Page').hitTestable(),
          findsNothing,
        );
        expect(find.byTooltip('Bookmark Groups').hitTestable(), findsNothing);
        await pager.resetSheet();
        await tester.pumpAndSettle();

        await next(2);
        expect(timeline, findsOneWidget);
        expect(toggle, findsOneWidget);
      },
    );
  }

  testWidgets(
    'Timeline drill-in returns Back to its scroll checkpoint without selecting on scroll',
    (tester) async {
      _mobileViewport(tester);
      final config = _configs[2];
      final access = ContentAccessContext.profile(
        config: config,
        authEpoch: 1,
        policyEpoch: 1,
      );
      final entry = GroupViewerEntry(
        summary: pixivWorkSummary(works.work(pageCount: 30), access),
        occurrenceId: 'scroll-work',
        source: ViewerSourceBinding(config),
        initialMemberKey: 'work-page:120:2',
      );
      final harness = _Harness(
        posts: const [],
        entries: [entry],
        overrides: [bookmarkProvider.overrideWith(_ViewerBookmarks.new)],
        mediaCapability: BooruGroupCapability(
          engine: BooruType.pixiv,
          keyCodec: const BooruContentKeyCodec(BooruType.pixiv),
          presentation: const PixivWorkPresentation(),
          createSource: (_, actor) => PixivWorkSource(
            access: actor,
            fetchWork: (_) async => works.work(pageCount: 30),
          ),
        ),
      );
      _disposeAfterUnmount(tester, harness.dispose, drainGridCaches: true);
      await tester.pumpWidget(harness.build());
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('group-view-toggle')).hitTestable(),
      );
      await tester.pumpAndSettle();
      final timeline = find.byType(PixivWorkTimeline);
      final scroll = tester
          .state<ScrollableState>(
            find
                .descendant(of: timeline, matching: find.byType(Scrollable))
                .first,
          )
          .position;
      scroll.jumpTo(420);
      await tester.pumpAndSettle();
      expect(
        harness.container
            .read(groupReadingProvider(entry))
            .checkpoint
            .memberKey,
        'work-page:120:2',
      );
      final tile = tester
          .widgetList<PostGridItem>(
            find
                .descendant(of: timeline, matching: find.byType(PostGridItem))
                .hitTestable(),
          )
          .first;
      tile.onTap!(const GridThumbnailMedia(url: '', aspectRatio: null));
      await tester.pumpAndSettle();
      expect(
        harness.container.read(groupReadingProvider(entry)).returnToTimeline,
        isTrue,
      );
      await Navigator.of(tester.element(find.byType(PostDetailsPageView)))
          .maybePop();
      await tester.pumpAndSettle();
      expect(
        harness.container.read(groupReadingProvider(entry)).layout,
        GroupLayout.memberGrid,
      );
      final restored = tester
          .state<ScrollableState>(
            find
                .descendant(
                  of: find.byType(PixivWorkTimeline),
                  matching: find.byType(Scrollable),
                )
                .first,
          )
          .position;
      expect(restored.pixels, closeTo(420, 1));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      harness.dispose();
      await tester.pump();
      await tester.pump(const Duration(minutes: 1));
    },
  );
  for (final reducedMotion in [false, true]) {
    testWidgets(
      'Related repeated drag-down drill-in remains swipeable, reduced=$reducedMotion',
      (tester) async {
        _mobileViewport(tester);
        final fixture = _relatedReadingFixture(reducedMotion: reducedMotion);
        final harness = fixture.harness;
        final entry = fixture.entry;
        _disposeAfterUnmount(tester, harness.dispose, drainGridCaches: true);
        final router = GoRouter(
          routes: [
            GoRoute(
              path: '/',
              builder: (context, _) => Scaffold(
                body: TextButton(
                  onPressed: () => context.push('/viewer'),
                  child: const Text('Open Related'),
                ),
              ),
            ),
            GoRoute(
              path: '/viewer',
              pageBuilder: (context, state) => PostDetailsTransitionPage(
                key: state.pageKey,
                child: MixedPostDetailsPage(
                  posts: const [],
                  entries: [entry],
                  initialIndex: 0,
                  initialThumbnailUrl: null,
                  scrollController: null,
                  disclaimer: null,
                ),
              ),
            ),
          ],
        );
        addTearDown(router.dispose);
        await tester.pumpWidget(
          harness.buildRouter(
            router,
            theme: ThemeData(extensions: const [KurumiExtendedColorScheme()]),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Open Related'));
        await tester.pumpAndSettle();
        final pager = _pageViewController(tester);
        String? selected() => harness.container
            .read(groupReadingProvider(entry))
            .checkpoint
            .memberKey;
        Future<void> swipe() async {
          await tester.drag(
            find.byKey(const ValueKey(('viewer-media', 0))).hitTestable(),
            const Offset(-260, 0),
          );
          await tester.pumpAndSettle();
        }

        await swipe();
        expect(selected(), 'slot:1');
        pager.showAllUI(immediately: true);
        await tester.pumpAndSettle();
        await tester.tap(find.byType(GroupViewToggle).hitTestable());
        await tester.pumpAndSettle();
        for (var visit = 0; visit < 3; visit++) {
          final tiles = find
              .descendant(
                of: find.byType(RelatedGallery),
                matching: find.byType(SliverPostGridImageGridItem),
              )
              .hitTestable();
          await tester.tap(tiles.at(visit.isEven ? 0 : 1));
          await tester.pumpAndSettle();
          final before = selected();
          await swipe();
          expect(
            selected(),
            isNot(before),
            reason: 'visit $visit must keep member paging',
          );
          if (visit == 1) {
            final interrupted = await tester.startGesture(
              tester.getCenter(find.byKey(const ValueKey(('viewer-media', 0)))),
            );
            await interrupted.moveBy(const Offset(0, 90));
            await tester.pump();
            await interrupted.cancel();
            await tester.pumpAndSettle();
            expect(
              harness.container.read(groupReadingProvider(entry)).layout,
              GroupLayout.mediaPager,
            );
            expect(pager.freestyleMoving.value, isFalse);
            final beforeReverse = selected();
            await tester.drag(
              find.byKey(const ValueKey(('viewer-media', 0))),
              const Offset(260, 0),
            );
            await tester.pumpAndSettle();
            expect(selected(), isNot(beforeReverse));
          }
          final frame = tester.getRect(
            find.byKey(const ValueKey(('viewer-media', 0))).hitTestable(),
          );
          final drag = await tester.startGesture(frame.center);
          await drag.moveBy(const Offset(0, 140));
          await tester.pump();
          await drag.up();
          await tester.pumpAndSettle();
          expect(
            harness.container.read(groupReadingProvider(entry)).layout,
            GroupLayout.memberGrid,
          );
          expect(find.byType(RelatedGallery), findsOneWidget);
          expect(
            ViewerDismissalScope.maybeOf(
              tester.element(find.byType(RelatedGallery)),
            )?.offset.value,
            0,
          );
          expect(
            pager.freestyleMoving.value,
            isFalse,
            reason: 'the old dismissal must release its paging lock',
          );
          expect(
            pager.animating.value,
            isFalse,
            reason: 'the old presentation must release its animation lock',
          );
        }
        expect(find.byType(MixedPostDetailsPage).hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        harness.dispose();
        await tester.pump();
        await tester.pump(const Duration(minutes: 1));
      },
    );
  }
  for (final hidden in [false, true]) {
    for (final reducedMotion in [false, true]) {
      for (final profileOverride in [false, true]) {
        testWidgets(
          'Related Timeline tile applies complete UI visibility, hidden=$hidden, profile=$profileOverride, reduced=$reducedMotion',
          (tester) async {
            _mobileViewport(tester);
            final fixture = _relatedReadingFixture(
              reducedMotion: reducedMotion,
              hideOverlay: profileOverride ? !hidden : hidden,
              profileHideOverlay: profileOverride ? hidden : null,
            );
            final harness = fixture.harness;
            _disposeAfterUnmount(
              tester,
              harness.dispose,
              drainGridCaches: true,
            );
            await tester.pumpWidget(
              harness.build(
                theme: ThemeData(
                  extensions: const [KurumiExtendedColorScheme()],
                ),
              ),
            );
            await tester.pumpAndSettle();
            final pager = _pageViewController(tester);
            pager.showAllUI(immediately: true);
            await tester.pumpAndSettle();
            await tester.tap(find.byType(GroupViewToggle).hitTestable());
            await tester.pumpAndSettle();
            for (var visit = 0; visit < 2; visit++) {
              await tester.tap(
                find
                    .descendant(
                      of: find.byType(RelatedGallery),
                      matching: find.byType(SliverPostGridImageGridItem),
                    )
                    .hitTestable()
                    .first,
              );
              await tester.pump();
              expect(pager.overlay.value, !hidden);
              expect(pager.bottomSheet.value, !hidden);
              await tester.pumpAndSettle();
              expect(pager.overlay.value, !hidden);
              expect(pager.bottomSheet.value, !hidden);
              expect(
                find.byType(ScopedBookmarkButton).hitTestable(),
                hidden ? findsNothing : findsNWidgets(2),
              );
              pager.showAllUI();
              await tester.pumpAndSettle();
              expect(
                find.byType(ScopedBookmarkButton).hitTestable(),
                findsNWidgets(2),
              );
              await Navigator.of(
                tester.element(find.byType(PostDetailsPageView)),
              ).maybePop();
              await tester.pumpAndSettle();
              expect(find.byType(RelatedGallery), findsOneWidget);
            }
            expect(tester.takeException(), isNull);
            await tester.pumpWidget(const SizedBox.shrink());
            harness.dispose();
            await tester.pump();
            await tester.pump(const Duration(minutes: 1));
          },
        );
      }
    }
  }
  for (final dark in [false, true]) {
    for (final scale in [1.0, 2.0]) {
      testWidgets(
        'Related header geometry and app-bar title at 320dp, dark=$dark, scale=$scale',
        (tester) async {
          _mobileViewport(tester, size: const Size(320, 740));
          final fixture = _relatedReadingFixture();
          final harness = fixture.harness;
          _disposeAfterUnmount(tester, harness.dispose, drainGridCaches: true);
          await tester.pumpWidget(
            harness.build(
              textScale: scale,
              theme: ThemeData(
                brightness: dark ? Brightness.dark : Brightness.light,
                extensions: const [KurumiExtendedColorScheme()],
              ),
            ),
          );
          await tester.pumpAndSettle();
          final overlay = find.byType(PostDetailsOverlay);
          final buttons = find
              .descendant(
                of: overlay,
                matching: find.byType(KurumiCircularIconButton),
              )
              .hitTestable();
          expect(buttons, findsNWidgets(4));
          final colors = <Color?>[];
          for (final button in buttons.evaluate()) {
            final finder = find.byElementPredicate(
              (element) => identical(element, button),
            );
            final surface = find.descendant(
              of: finder,
              matching: find.byWidgetPredicate(
                (widget) => widget is Material && widget.shape is CircleBorder,
              ),
            );
            expect(tester.getSize(surface), const Size(40, 40));
            expect(
              tester.getSize(finder).shortestSide,
              greaterThanOrEqualTo(48),
            );
            colors.add(tester.widget<Material>(surface).color);
          }
          expect(colors.toSet(), {Colors.transparent});
          final sort = find.byType(GroupOrderSelector);
          final sortSurface = find.descendant(
            of: sort,
            matching: find.byWidgetPredicate(
              (widget) => widget is Material && widget.shape is CircleBorder,
            ),
          );
          expect(tester.getSize(sortSurface).height, 40);
          final sortMaterial = tester.widget<Material>(sortSurface);
          expect(sortMaterial.color, colors.first);
          expect(sortMaterial.shape, isA<CircleBorder>());
          expect(find.text('Oldest'), findsNothing);
          final viewBounds = tester.getRect(
            find.byType(GroupViewToggle).hitTestable(),
          );
          final infoBounds = tester.getRect(buttons.last);
          expect(viewBounds.left - tester.getRect(sort).right, 4);
          expect(infoBounds.left - viewBounds.right, 4);
          final glyphs = find.descendant(
            of: overlay,
            matching: find.byType(Icon),
          );
          for (final element in glyphs.evaluate()) {
            expect((element.widget as Icon).size, 24);
          }
          final sortBounds = tester.getRect(sort);
          expect(sortBounds.height, greaterThanOrEqualTo(48));
          expect(find.byTooltip('Sort: Oldest'), findsOneWidget);
          final backGlyph = find
              .byIcon(Symbols.arrow_back_ios_new)
              .hitTestable();
          expect(tester.getCenter(backGlyph), tester.getCenter(buttons.first));
          await tester.tapAt(sortBounds.topCenter + const Offset(0, 1));
          await tester.pumpAndSettle();
          expect(find.text('Latest'), findsWidgets);
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await tester.pumpAndSettle();
          await _pageViewController(tester).expandToSnapPoint();
          await tester.pumpAndSettle();
          expect(find.byType(GroupViewToggle).hitTestable(), findsOneWidget);
          expect(find.byType(GroupOrderSelector).hitTestable(), findsOneWidget);
          await tester.tap(find.byType(GroupViewToggle).hitTestable());
          await tester.pumpAndSettle();
          final appBar = tester.widget<KurumiSliverAppBar>(
            find.byType(KurumiSliverAppBar),
          );
          expect((appBar.title! as Text).data, 'Related Posts');
          expect(find.text('Related Posts'), findsOneWidget);
          final timelineToggle = find
              .byKey(const ValueKey('group-view-toggle'))
              .hitTestable();
          expect(tester.widget<IconButton>(timelineToggle).icon, isA<Icon>());
          expect(
            tester.getSize(timelineToggle).shortestSide,
            greaterThanOrEqualTo(48),
          );
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox.shrink());
          harness.dispose();
          await tester.pump();
          await tester.pump(const Duration(minutes: 1));
        },
      );
    }
  }
  testWidgets(
    'failed Single membership keeps Group actions and retries the captured occurrence',
    (tester) async {
      _mobileViewport(tester, size: const Size(320, 640));
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final entry = _groupEntry(
        'retry-group',
        10,
        BookmarkedPoolCategory.series,
      );
      final target = GroupViewerEntry(
        summary: entry.summary,
        occurrenceId: entry.occurrenceId,
        source: entry.source,
        initialMemberKey: 'slot:2',
      );
      late _ReadingGroupSource source;
      final connection = StateProvider(
        (_) => [ConnectivityResult.none],
      );
      final harness = _Harness(
        posts: const [],
        entries: [target],
        overrides: [
          bookmarkProvider.overrideWith(_ViewerBookmarks.new),
          currentConnectivityProvider.overrideWith(
            (ref) => Future.value(ref.watch(connection)),
          ),
        ],
        mediaCapability: BooruGroupCapability(
          engine: BooruType.danbooru,
          keyCodec: const BooruContentKeyCodec(BooruType.danbooru),
          presentation: const DanbooruGroupPresentation(),
          createSource: (_, access) =>
              source = _ReadingGroupSource(access, entry.summary)..fail = true,
        ),
      );
      _disposeAfterUnmount(tester, harness.dispose);
      await tester.pumpWidget(harness.build());
      await tester.pumpAndSettle();
      expect(find.text('Retry'), findsOneWidget);
      expect(find.text('Network unavailable'), findsOneWidget);
      expect(
        harness.container.read(mediaGroupProvider(target)).postAt(0),
        isNull,
      );
      final member = tester
          .widgetList<ScopedBookmarkButton>(find.byType(ScopedBookmarkButton))
          .firstWhere((button) => button.scope == BookmarkTargetScope.member);
      final group = tester
          .widgetList<ScopedBookmarkButton>(find.byType(ScopedBookmarkButton))
          .firstWhere((button) => button.scope == BookmarkTargetScope.group);
      expect(member.request, isNull);
      expect(group.request, isNotNull);
      harness.container.read(connection.notifier).state = [
        ConnectivityResult.wifi,
      ];
      await tester.pumpAndSettle();
      expect(find.text('Network unavailable'), findsNothing);
      source.fail = false;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.text('3 / 3'), findsWidgets);
      expect(
        harness.container
            .read(groupReadingProvider(target))
            .checkpoint
            .memberKey,
        'slot:2',
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      harness.dispose();
      await tester.pump();
    },
  );
  for (final failTarget in [false, true]) {
    testWidgets(
      'image reading ignores a decoded thumbnail while full media is pending or failed (failure=$failTarget)',
      (tester) async {
        _mobileViewport(tester);
        final displayed = <Object>{};
        final adapter = ControlledImageAdapter();
        final harness = _Harness(
          posts: [_posts.first],
          entries: [
            PostViewerEntry(
              post: _posts.first,
              occurrenceId: 'still',
              source: ViewerSourceBinding(_configs.first),
            ),
          ],
          imageAdapter: adapter,
          imageCache: TestImageCache({'thumbnail-1': lowerPng}),
          initialThumbnailUrl: 'thumbnail-1',
          onEntryDisplayed: (entry) => displayed.add(entry.occurrenceId),
        );
        _disposeAfterUnmount(tester, harness.dispose);
        await tester.pumpWidget(harness.build());
        await tester.runAsync(() async {
          await waitForPixel(tester, [255, 0, 0, 255]);
          expect(
            displayed,
            isEmpty,
            reason: 'A visible thumbnail is not full media',
          );
          await pumpUntil(
            tester,
            () => adapter.pending.keys.any(
              (url) => url.contains('danbooru.example/media/1'),
            ),
            reason: 'full media request admitted',
          );
          final target = adapter.pending.keys.singleWhere(
            (url) => url.contains('danbooru.example/media/1'),
          );
          adapter.complete(
            target,
            failTarget ? Uint8List.fromList([1, 2, 3]) : targetPng,
          );
          if (failTarget) {
            await pumpUntil(
              tester,
              () => find.text('Retry').evaluate().isNotEmpty,
              reason: 'failed full media retains only its thumbnail',
            );
            expect(displayed, isEmpty);
          } else {
            await waitForPixel(tester, [0, 0, 255, 255]);
            await pumpUntil(
              tester,
              () => displayed.contains('still'),
              reason: 'painted full media acknowledgement',
            );
            expect(displayed, {'still'});
          }
        });
        await tester.pumpWidget(const SizedBox());
      },
    );
  }
  testWidgets(
    'full image decoding behind a modal waits until the Viewer is visible',
    (tester) async {
      _mobileViewport(tester);
      final displayed = <Object>{};
      final adapter = ControlledImageAdapter();
      final harness = _Harness(
        posts: [_posts.first],
        entries: [
          PostViewerEntry(
            post: _posts.first,
            occurrenceId: 'covered-still',
            source: ViewerSourceBinding(_configs.first),
          ),
        ],
        imageAdapter: adapter,
        imageCache: TestImageCache({'thumbnail-1': lowerPng}),
        initialThumbnailUrl: 'thumbnail-1',
        onEntryDisplayed: (entry) => displayed.add(entry.occurrenceId),
      );
      _disposeAfterUnmount(tester, harness.dispose);
      await tester.pumpWidget(harness.build());
      await tester.runAsync(() => waitForPixel(tester, [255, 0, 0, 255]));
      final context = tester.element(find.byType(PostMedia<Post>).first);
      final closed = showDialog<void>(
        context: context,
        builder: (_) => const KurumiDialog(child: Text('Covered Viewer')),
      );
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        await pumpUntil(
          tester,
          () => adapter.pending.keys.any(
            (url) => url.contains('danbooru.example/media/1'),
          ),
          reason: 'covered full media request',
        );
        final target = adapter.pending.keys.singleWhere(
          (url) => url.contains('danbooru.example/media/1'),
        );
        adapter.complete(target, targetPng);
        await pumpUntil(
          tester,
          () => tester
              .widgetList<ExtendedRawImage>(
                find.byType(ExtendedRawImage, skipOffstage: false),
              )
              .any((image) => image.image?.width == 8),
          reason: 'full image decoded behind the covering modal',
        );
        await tester.pump();
        expect(displayed, isEmpty);
      });
      Navigator.of(context).pop();
      await closed;
      await tester.pumpAndSettle();
      await tester.runAsync(
        () => pumpUntil(
          tester,
          () => displayed.contains('covered-still'),
          reason: 'uncovered full image presentation',
        ),
      );
      expect(displayed, {'covered-still'});
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'video reading requires a frame in the foreground active Viewer',
    (
      tester,
    ) async {
      _mobileViewport(tester);
      final displayed = <Object>{};
      final post = _post(
        id: 901,
        booruType: BooruType.danbooru,
        host: 'https://danbooru.example',
        data: _posts.first.booruData,
        format: 'mp4',
      );
      final harness = _Harness(
        posts: [post],
        entries: [
          PostViewerEntry(
            post: post,
            occurrenceId: 'video',
            source: ViewerSourceBinding(_configs.first),
          ),
        ],
        loadMedia: false,
        onEntryDisplayed: (entry) => displayed.add(entry.occurrenceId),
      );
      try {
        await tester.pumpWidget(harness.build());
        await tester.pumpAndSettle();
        final media = tester.widget<PostMedia<Post>>(
          find.byType(PostMedia<Post>),
        );
        expect(displayed, isEmpty);
        media.onVideoFrameChanged!(false);
        await tester.pump();
        expect(displayed, isEmpty, reason: 'A created player is not a frame');

        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        media.onVideoFrameChanged!(true);
        await tester.pump();
        expect(displayed, isEmpty, reason: 'A background Viewer cannot read');
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pump();
        expect(displayed, {'video'});
      } finally {
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pumpWidget(const SizedBox());
        harness.dispose();
      }
    },
  );

  for (final (size, scale) in [
    (const Size(400, 800), 1.0),
    (const Size(320, 800), 2.0),
    (const Size(844, 390), 1.0),
  ]) {
    for (final work in [false, true]) {
      for (final details in [false, true]) {
        for (final backwards in [false, true]) {
          testWidgets(
            'short swipes change entries equally over media and commentary '
            '(Work=$work, Details=$details, backwards=$backwards, $size, scale=$scale)',
            (tester) async {
              _mobileViewport(tester, size: size);
              String? copiedText;
              tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
                SystemChannels.platform,
                (call) async {
                  if (call.method == 'Clipboard.setData') {
                    copiedText = (call.arguments as Map)['text'] as String;
                  }
                  if (call.method == 'Clipboard.hasStrings') {
                    return {'value': false};
                  }
                  return null;
                },
              );
              addTearDown(
                () => tester.binding.defaultBinaryMessenger
                    .setMockMethodCallHandler(SystemChannels.platform, null),
              );
              final access = ContentAccessContext.profile(
                config: _configs[2],
                authEpoch: 1,
                policyEpoch: 1,
              );
              final initial = backwards ? 1 : 0;
              final harness = _Harness(
                initialIndex: initial,
                posts: work
                    ? const []
                    : [
                        for (var id = 1; id <= 2; id++)
                          _post(
                            id: id,
                            booruType: BooruType.danbooru,
                            host: 'https://danbooru.example',
                            data: _posts.first.booruData,
                          ),
                      ],
                entries: work
                    ? [
                        for (final id in [120, 121])
                          GroupViewerEntry(
                            summary: pixivWorkSummary(
                              works.work(id: id, pageCount: 1),
                              access,
                            ),
                            occurrenceId: id,
                            source: ViewerSourceBinding(_configs[2]),
                          ),
                      ]
                    : null,
                loadMedia: false,
                hideOverlay: true,
                postPresentation: work
                    ? null
                    : const _Presentation('danbooru', commentary: true),
                mediaCapability: work
                    ? BooruGroupCapability(
                        engine: BooruType.pixiv,
                        keyCodec: const BooruContentKeyCodec(BooruType.pixiv),
                        presentation: const PixivWorkPresentation(),
                        createSource: (_, actor) => PixivWorkSource(
                          access: actor,
                          fetchWork: (id) async =>
                              works.work(id: id, pageCount: 1),
                        ),
                      )
                    : null,
              );
              _disposeAfterUnmount(tester, harness.dispose);
              await tester.pumpWidget(
                harness.build(
                  textScale: scale,
                  theme: ThemeData(
                    extensions: const [KurumiExtendedColorScheme()],
                  ),
                ),
              );
              await tester.pumpAndSettle();
              final pager = _pageViewController(tester);
              if (details) {
                await pager.expandToSnapPoint();
                await tester.pumpAndSettle();
              }
              final origin = details
                  ? tester.getCenter(
                      find
                          .text(
                            work
                                ? 'Work ${120 + initial}'
                                : 'Post ${initial + 1}',
                          )
                          .hitTestable()
                          .first,
                    )
                  : tester.getCenter(
                      find.byKey(ValueKey(('viewer-media', initial))),
                    );
              await tester.flingFrom(
                origin,
                Offset(backwards ? 80 : -80, 0),
                1200,
              );
              await tester.pumpAndSettle();
              expect(pager.page, backwards ? 0 : 1);
              expect(pager.isExpanded, details);
              if (details) {
                final selected = backwards ? 0 : 1;
                final title = find
                    .text(
                      work ? 'Work ${120 + selected}' : 'Post ${selected + 1}',
                    )
                    .hitTestable()
                    .first;
                final paragraph = tester.renderObject<RenderParagraph>(
                  find
                      .descendant(of: title, matching: find.byType(RichText))
                      .first,
                );
                final word = paragraph
                    .getBoxesForSelection(
                      const TextSelection(baseOffset: 0, extentOffset: 4),
                    )
                    .first
                    .toRect();
                await tester.longPressAt(
                  paragraph.localToGlobal(word.center),
                );
                await tester.pumpAndSettle();
                final copy = find.text('Copy').hitTestable();
                expect(copy, findsOneWidget);
                await tester.tap(copy);
                await tester.pumpAndSettle();
                expect(copiedText, contains(work ? 'Work' : 'Post'));
                expect(
                  pager.page,
                  selected,
                  reason:
                      'holding text must select it instead of changing entries',
                );
              }
              expect(tester.takeException(), isNull);
            },
          );
        }
      }
    }
  }

  if (_viewerCaptureDirectory.isNotEmpty) {
    testWidgets('capture approved shared Viewer modes', _captureViewerModes);
    testWidgets(
      'capture Pixiv Work shared Viewer modes',
      _capturePixivWorkModes,
    );
  }
  for (final size in [
    const Size(400, 800),
    const Size(844, 390),
    const Size(1200, 800),
  ]) {
    testWidgets(
      'Details retains playback controls for the same video actor at $size',
      (tester) async {
        VisibilityDetectorController.instance.updateInterval = Duration.zero;
        _mobileViewport(tester, size: size);
        final post = _post(
          id: 1,
          booruType: BooruType.danbooru,
          host: 'https://danbooru.example',
          data: _posts.first.booruData,
          format: 'mp4',
          videoUrl: 'https://danbooru.example/video/1',
          duration: 90,
        );
        final harness = _Harness(posts: [post], loadMedia: false);
        _disposeAfterUnmount(tester, harness.dispose);
        await tester.pumpWidget(harness.build());
        await tester.pumpAndSettle();
        final controller = _detailsController(tester);
        final player = _PlaybackProbe();
        controller.onBooruVideoPlayerCreated(player, post);
        await controller.playVideo(post);
        await tester.pumpAndSettle();
        final plays = player.plays;
        final pager = _pageViewController(tester);
        await pager.expandToSnapPoint();
        await tester.pumpAndSettle();
        expect(find.byType(PlayPauseButton), findsOneWidget);
        expect(find.byType(VideoProgressBar), findsOneWidget);
        expect(find.byType(MoreOptionsControlButton), findsOneWidget);
        await tester.tap(find.byType(PlayPauseButton));
        await tester.pumpAndSettle();
        expect(player.playing, isFalse);
        expect(
          player.plays,
          plays,
          reason: 'changing layout must not restart the player',
        );
        expect(pager.isExpanded, isTrue);
        expect(controller.currentPost.value, post);
        await tester.pumpWidget(const SizedBox.shrink());
        harness.dispose();
        await tester.pump();
      },
    );
  }

  for (final direction in [-1, 1]) {
    testWidgets(
      'a playing video pauses on the first swipe to page ${1 + direction}',
      (tester) async {
        _mobileViewport(tester);
        final video = _post(
          id: 42,
          booruType: BooruType.danbooru,
          host: 'https://danbooru.example',
          data: _posts.first.booruData,
          format: 'mp4',
          videoUrl: 'https://danbooru.example/video/42',
          duration: 90,
        );
        final harness = _Harness(
          posts: [_posts[0], video, _posts[1]],
          initialIndex: 1,
          loadMedia: false,
        );
        _disposeAfterUnmount(tester, harness.dispose);
        await tester.pumpWidget(harness.build());
        await tester.pumpAndSettle();

        final controller = _detailsController(tester);
        final player = _PlaybackProbe();
        controller.onBooruVideoPlayerCreated(player, video);
        expect(player.playing, isTrue);

        Future<void> swipe(int pages) async {
          await tester.dragFrom(
            const Offset(180, 230),
            Offset(-300.0 * pages, 0),
          );
          await tester.pumpAndSettle();
        }

        await swipe(direction);
        expect(_pageViewController(tester).page, 1 + direction);
        expect(player.disposed, isFalse);
        expect(player.playing, isFalse);
        expect(controller.isVideoPlaying.value, isFalse);

        controller.onBooruVideoPlayerCreated(player, video);
        expect(player.playing, isFalse, reason: 'Playback intent was cleared');

        await swipe(-direction);
        expect(_pageViewController(tester).page, 1);
        expect(player.playing, isTrue);
      },
    );
  }

  testWidgets(
    'first Pixiv Work opens without an unavailable-profile fallback',
    (tester) async {
      _mobileViewport(tester);
      final access = ContentAccessContext.profile(
        config: _configs[2],
        authEpoch: 1,
        policyEpoch: 1,
      );
      final adapter = _PageImageAdapter();
      final firstWorkReady = Completer<void>();
      final harness = _Harness(
        posts: const [],
        entries: [
          for (final id in [120, 121])
            GroupViewerEntry(
              summary: pixivWorkSummary(
                works.work(id: id, pageCount: 1),
                access,
              ),
              occurrenceId: id,
              source: ViewerSourceBinding(_configs[2]),
            ),
        ],
        imageAdapter: adapter,
        imageCache: TestImageCache({}),
        mediaCapability: BooruGroupCapability(
          engine: BooruType.pixiv,
          keyCodec: const BooruContentKeyCodec(BooruType.pixiv),
          presentation: const PixivWorkPresentation(),
          createSource: (_, actor) => PixivWorkSource(
            access: actor,
            fetchWork: (id) async {
              if (id == 120) await firstWorkReady.future;
              return works.work(id: id, pageCount: 1);
            },
          ),
        ),
      );
      try {
        await tester.pumpWidget(harness.build());
        final viewerConfig = find.ancestor(
          of: find.byType(PostDetailsPageScaffold<Post>),
          matching: find.byType(CurrentBooruConfigScope),
        );
        await tester.runAsync(
          () => pumpUntil(
            tester,
            () =>
                viewerConfig.evaluate().isNotEmpty &&
                tester
                        .widget<CurrentBooruConfigScope>(viewerConfig)
                        .config
                        .auth ==
                    _configs[2].auth,
            reason: 'captured profile resolves before first Work metadata',
          ),
        );
        firstWorkReady.complete();
        await tester.pumpAndSettle();
        await tester.runAsync(
          () => pumpUntil(
            tester,
            () => tester
                .widgetList<PostMedia<Post>>(
                  find.byType(PostMedia<Post>, skipOffstage: false),
                )
                .any(
                  (media) =>
                      media.post.id == 120000 &&
                      media.imageController?.imageInfo.value != null,
                ),
            reason: 'first Pixiv Work image decoded',
          ),
        );
        expect(_pageViewController(tester).page, 0);
        expect(find.byType(MediaGroupPage), findsWidgets);
        expect(find.byType(PostPresentationFallbackWarning), findsNothing);
        expect(tester.takeException(), isNull);
      } finally {
        if (!firstWorkReady.isCompleted) firstWorkReady.complete();
        await tester.pumpWidget(const SizedBox.shrink());
        harness.dispose();
        await tester.pumpAndSettle();
      }
    },
  );

  testWidgets(
    'Pixiv Favorite responds before the Work manifest and survives Page resolution',
    (
      tester,
    ) async {
      _mobileViewport(tester);
      final config = BooruConfig.fromJson({
        ..._configs[2].toJson(),
        'apiKey': 'fixture-refresh',
        'passHash': const PixivExtraData(userId: '100').toPassHash(),
      });
      final access = ContentAccessContext.profile(
        config: config,
        authEpoch: 1,
        policyEpoch: 1,
      );
      final dto = works.work(pageCount: 1);
      final entry = GroupViewerEntry(
        summary: pixivWorkSummary(dto, access),
        occurrenceId: 'pending-work-favorite',
        source: ViewerSourceBinding(config),
      );
      final manifest = Completer<void>();
      final statusReads = List.generate(3, (_) => Completer<void>());
      final writes = <RequestOptions>[];
      var lookups = 0;
      final dio = Dio(BaseOptions(baseUrl: kPixivApiBaseUrl))
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (request, handler) async {
              var data = <String, dynamic>{};
              if (request.method == 'GET') {
                expect(request.queryParameters['illust_id'], 120);
                final index = lookups++;
                final isFavorite = writes.isNotEmpty;
                await statusReads.elementAtOrNull(index)?.future;
                data = {
                  'bookmark_detail': {
                    'is_bookmarked': isFavorite,
                    if (isFavorite) 'restrict': 'public',
                  },
                };
              } else {
                writes.add(request);
              }
              handler.resolve(
                Response(requestOptions: request, statusCode: 200, data: data),
              );
            },
          ),
        );
      final harness = _Harness(
        posts: const [],
        entries: [entry],
        configurations: [config],
        overrides: [
          pixivClientProvider.overrideWith(
            (ref, _) => PixivClient(accessToken: 'fixture-access', dio: dio),
          ),
        ],
        mediaCapability: BooruGroupCapability(
          engine: BooruType.pixiv,
          keyCodec: const BooruContentKeyCodec(BooruType.pixiv),
          presentation: const PixivWorkPresentation(),
          createSource: (_, actor) => PixivWorkSource(
            access: actor,
            fetchWork: (_) async {
              await manifest.future;
              return dto;
            },
          ),
        ),
      );
      final heart = find.byType(FavoritePostButton).hitTestable();
      PixivFavoriteEntry favorite() => harness.container
          .read(pixivFavoriteStateProvider(config.id))
          .entry(120);
      Future<void> until(bool Function() ready, String reason) async {
        await tester.runAsync(() => pumpUntil(tester, ready, reason: reason));
      }

      try {
        await tester.pumpWidget(harness.build());
        await until(
          () => heart.evaluate().isNotEmpty && lookups == 1,
          'Work Favorite is visible while both the manifest and status are held',
        );
        expect(
          find.byType(PixivPostFavoriteToolbar).hitTestable(),
          findsNothing,
        );
        await tester.tap(heart.first);
        await tester.pump();
        expect(tester.widget<FavoritePostButton>(heart.first).isFaved, isTrue);
        expect(favorite().detail, isNull);
        expect(writes, isEmpty);
        await until(
          () => lookups == 2,
          'tap supersedes the pending status lookup',
        );

        manifest.complete();
        await until(
          () =>
              find.byType(PostMedia<Post>).evaluate().isNotEmpty &&
              heart.evaluate().isNotEmpty,
          'Page toolbar is available while mutation preflight is held',
        );
        expect(tester.widget<FavoritePostButton>(heart.first).isFaved, isTrue);
        statusReads[1].complete();
        await until(
          () => lookups == 3,
          'the write survives the toolbar transition',
        );
        expect(writes.single.path, '/v2/illust/bookmark/add');
        expect(writes.single.data, {'illust_id': 120, 'restrict': 'public'});
        expect(favorite().pending, isTrue);
        expect(favorite().detail, isNull);

        statusReads[0].complete();
        statusReads[2].complete();
        await until(() => !favorite().pending, 'Favorite is confirmed');
        expect(favorite().detail?.isBookmarked, isTrue);
        expect(favorite().detail?.visibility, PixivBookmarkVisibility.public);
        expect(tester.widget<FavoritePostButton>(heart.first).isFaved, isTrue);
        expect(tester.takeException(), isNull);
      } finally {
        for (final gate in [manifest, ...statusReads]) {
          if (!gate.isCompleted) gate.complete();
        }
        await tester.pumpWidget(const SizedBox.shrink());
        harness.dispose();
        dio.close(force: true);
        await tester.pumpAndSettle();
      }
    },
  );

  for (final readablePage in [true, false]) {
    testWidgets(
      'Pixiv Work information shows saved creator avatar with readable Page=$readablePage at enlarged text',
      (tester) async {
        _mobileViewport(tester);
        const avatar = 'https://i.pximg.net/user-profile/artist.jpg';
        final access = ContentAccessContext.profile(
          config: _configs[2],
          authEpoch: 1,
          policyEpoch: 1,
        );
        final dto = works.work(
          pageCount: 1,
          avatar: avatar,
          pages: readablePage
              ? null
              : [
                  {
                    'image_urls': {'original': 'invalid'},
                  },
                ],
        );
        const codec = GroupMetadataCodec();
        final stored = codec.decodeDetails(
          codec.encodeDetails(pixivWorkDetails(dto, access)),
        );
        var metadataCalls = 0;
        final harness = _Harness(
          posts: const [],
          loadMedia: false,
          entries: [
            GroupViewerEntry(
              summary: stored.summary,
              storedDetails: stored,
              occurrenceId: 'avatar-information',
              source: ViewerSourceBinding(_configs[2]),
            ),
          ],
          mediaCapability: BooruGroupCapability(
            engine: BooruType.pixiv,
            keyCodec: const BooruContentKeyCodec(BooruType.pixiv),
            presentation: const PixivWorkPresentation(),
            createSource: (_, actor) => PixivWorkSource(
              access: actor,
              fetchWork: (_) async {
                metadataCalls++;
                return dto;
              },
            )..seedWork(dto),
          ),
        );
        try {
          await tester.pumpWidget(harness.build(textScale: 2));
          await tester.pumpAndSettle();
          await _pageViewController(tester).expandToSnapPoint();
          await tester.pumpAndSettle();
          final sections = tester
              .widgetList<ArtistSection>(
                find.byType(ArtistSection, skipOffstage: false),
              )
              .where((section) => section.artistTags.contains('Artist'))
              .toList();
          expect(sections, isNotEmpty);
          expect(
            sections.first.commentary.originalDescription,
            '<p>Work caption</p>',
          );
          if (!readablePage) expect(sections.first.source, PostSource.none());
          final images = tester
              .widgetList<BooruImage>(
                find.byType(BooruImage, skipOffstage: false),
              )
              .where((image) => image.imageUrl == avatar)
              .toList();
          expect(images, isNotEmpty);
          expect(images.first.config, _configs[2].auth);
          expect(metadataCalls, 0);
          expect(tester.takeException(), isNull);
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          harness.dispose();
          await tester.pump();
        }
      },
    );
  }

  testWidgets(
    'Pixiv Work Details show listing metadata before its manifest loads',
    (tester) async {
      _mobileViewport(tester);
      final access = ContentAccessContext.profile(
        config: _configs[2],
        authEpoch: 1,
        policyEpoch: 1,
      );
      final manifestReady = Completer<void>();
      final harness = _Harness(
        posts: const [],
        entries: [
          GroupViewerEntry(
            summary: pixivWorkSummary(
              works.work(pageCount: 2),
              access,
            ),
            occurrenceId: 'summary-first',
            source: ViewerSourceBinding(_configs[2]),
          ),
        ],
        loadMedia: false,
        mediaCapability: BooruGroupCapability(
          engine: BooruType.pixiv,
          keyCodec: const BooruContentKeyCodec(BooruType.pixiv),
          presentation: const PixivWorkPresentation(),
          createSource: (_, actor) => PixivWorkSource(
            access: actor,
            fetchWork: (_) async {
              await manifestReady.future;
              return works.work(pageCount: 2);
            },
          ),
        ),
      );
      try {
        await tester.pumpWidget(harness.build());
        await _pageViewController(tester).expandToSnapPoint();
        await tester.runAsync(
          () => pumpUntil(
            tester,
            () => tester
                .widgetList<ArtistSection>(
                  find.byType(ArtistSection, skipOffstage: false),
                )
                .any(
                  (section) => section.commentary.originalTitle == 'Work 120',
                ),
            reason: 'listing Work title is visible before detail metadata',
          ),
        );
        expect(manifestReady.isCompleted, isFalse);
        expect(
          find.byType(RawTagsTile, skipOffstage: false),
          findsWidgets,
          reason: 'known listing tags are available in Details immediately',
        );
        expect(
          find.byType(SimplePostActionToolbar<Post>).hitTestable(),
          findsNothing,
          reason: 'unresolved Pages cannot expose Post actions',
        );
        manifestReady.complete();
        await tester.pumpAndSettle();
        expect(
          tester
              .widgetList<ArtistSection>(
                find.byType(ArtistSection, skipOffstage: false),
              )
              .any(
                (section) =>
                    section.commentary.originalTitle == 'Work 120' &&
                    section.commentary.originalDescription ==
                        '<p>Work caption</p>',
              ),
          isTrue,
          reason: 'detail fields enrich the existing Work information',
        );
        expect(tester.takeException(), isNull);
      } finally {
        if (!manifestReady.isCompleted) manifestReady.complete();
        await tester.pumpWidget(const SizedBox.shrink());
        harness.dispose();
        await tester.pump();
      }
    },
  );

  testWidgets(
    'unresolved neighboring Pixiv Work shows Summary without Post-only Details',
    (tester) async {
      _mobileViewport(tester);
      final access = ContentAccessContext.profile(
        config: _configs[2],
        authEpoch: 1,
        policyEpoch: 1,
      );
      final nextWorkReady = Completer<void>();
      final harness = _Harness(
        posts: const [],
        loadMedia: false,
        entries: [
          for (final id in [120, 121])
            GroupViewerEntry(
              summary: pixivWorkSummary(
                works.work(id: id, pageCount: 2),
                access,
              ),
              occurrenceId: id,
              source: ViewerSourceBinding(_configs[2]),
            ),
        ],
        mediaCapability: BooruGroupCapability(
          engine: BooruType.pixiv,
          keyCodec: const BooruContentKeyCodec(BooruType.pixiv),
          presentation: const PixivWorkPresentation(),
          createSource: (_, actor) => PixivWorkSource(
            access: actor,
            fetchWork: (id) async {
              if (id == 121) await nextWorkReady.future;
              return works.work(id: id, pageCount: 2);
            },
          ),
        ),
      );
      try {
        await tester.pumpWidget(harness.build());
        await tester.pumpAndSettle();
        final pager = _pageViewController(tester);
        await pager.expandToSnapPoint();
        await tester.pumpAndSettle();
        await pager.nextPage(duration: Duration.zero);
        await tester.runAsync(
          () => pumpUntil(
            tester,
            () => pager.page == 1,
            reason:
                'outer entry settles while the Work manifest remains pending',
          ),
        );
        expect(pager.page, 1);
        final nextDetails = find.byKey(
          const ValueKey(('viewer-details-scroll', 1)),
          skipOffstage: false,
        );
        await tester.runAsync(
          () => pumpUntil(
            tester,
            () => tester
                .widgetList<ArtistSection>(
                  find.descendant(
                    of: nextDetails,
                    matching: find.byType(
                      ArtistSection,
                      skipOffstage: false,
                    ),
                  ),
                )
                .any(
                  (section) => section.commentary.originalTitle == 'Work 121',
                ),
            reason: 'neighbor Work displays its listing summary while loading',
          ),
        );
        expect(
          find.descendant(
            of: nextDetails,
            matching: find.byType(
              SimplePostStatsTile,
              skipOffstage: false,
            ),
          ),
          findsNothing,
          reason: 'a Work without a Post cannot build Post statistics',
        );
        expect(tester.takeException(), isNull);
        nextWorkReady.complete();
        await tester.pumpAndSettle();
        final pageToolbar = find.descendant(
          of: nextDetails,
          matching: find.byType(
            SimplePostActionToolbar<Post>,
            skipOffstage: false,
          ),
        );
        expect(pageToolbar, findsWidgets);
        expect(
          tester
              .widget<SimplePostActionToolbar<Post>>(pageToolbar.first)
              .post
              .id,
          121000,
        );
        expect(tester.takeException(), isNull);
      } finally {
        if (!nextWorkReady.isCompleted) nextWorkReady.complete();
        await tester.pumpWidget(const SizedBox.shrink());
        harness.dispose();
        await tester.pump();
      }
    },
  );

  for (final mode in ['high', 'original', 'failed']) {
    testWidgets(
      'initial Pixiv cover hands off to a decoded Page or error ($mode)',
      (tester) async {
        _mobileViewport(tester);
        final access = ContentAccessContext.profile(
          config: _configs[2],
          authEpoch: 1,
          policyEpoch: 1,
        );
        const pagePreviewUrl = 'https://i.pximg.net/large/120_first_page.jpg';
        final work = works.work(
          // Detail metadata can replace the listing's cover URL. Page zero
          // resolves from the top-level image_urls, not meta_pages.
          sample: pagePreviewUrl,
          pages: [
            {
              'image_urls': {
                'large': pagePreviewUrl,
                'square_medium': 'https://i.pximg.net/thumb/120_p0.jpg',
                'original': 'https://i.pximg.net/original/120_p0.jpg',
              },
            },
            works.page(120, 1),
            works.page(120, 2),
          ],
        );
        final adapter = _ReplayableImageAdapter();
        final manifestReady = Completer<void>();
        final harness = _Harness(
          posts: const [],
          entries: [
            GroupViewerEntry(
              summary: pixivWorkSummary(works.work(), access),
              occurrenceId: 'first-cover',
              source: ViewerSourceBinding(_configs[2]),
            ),
          ],
          imageAdapter: adapter,
          imageCache: TestImageCache({}),
          postQuality: mode == 'original'
              ? PostQuality.original
              : PostQuality.high,
          mediaCapability: BooruGroupCapability(
            engine: BooruType.pixiv,
            keyCodec: const BooruContentKeyCodec(BooruType.pixiv),
            presentation: const PixivWorkPresentation(),
            createSource: (_, actor) => PixivWorkSource(
              access: actor,
              fetchWork: (_) async {
                await manifestReady.future;
                return work;
              },
            ),
          ),
        );
        Finder coverPixels() => find.descendant(
          of: find.byType(BooruImage, skipOffstage: false),
          matching: find.byType(ExtendedRawImage, skipOffstage: false),
        );
        try {
          await tester.pumpWidget(harness.build());
          await tester.runAsync(
            () => pumpUntil(
              tester,
              () => adapter.pending.keys.any(
                (url) => url.contains('/large/120_p0.jpg'),
              ),
              reason: 'the timeline cover begins loading',
            ),
          );
          adapter.complete(
            adapter.pending.keys.firstWhere(
              (url) => url.contains('/large/120_p0.jpg'),
            ),
            lowerPng,
          );
          await tester.runAsync(
            () => pumpUntil(
              tester,
              () => tester
                  .widgetList<ExtendedRawImage>(coverPixels())
                  .any((image) => image.image != null),
              reason: 'the first Work cover decodes',
            ),
          );
          final coverElement = coverPixels().evaluate().first;
          manifestReady.complete();
          await tester.runAsync(
            () => pumpUntil(
              tester,
              () => tester
                  .widgetList<MediaGroupPage>(
                    find.byType(MediaGroupPage, skipOffstage: false),
                  )
                  .any((page) => page.checkpoint.pages != null),
              reason: 'the first Work PageView is mounted',
            ),
          );
          expect(
            coverPixels().evaluate(),
            contains(coverElement),
            reason: 'manifest handoff must retain the decoded cover element',
          );
          expect(
            tester
                .widget<ExtendedRawImage>(
                  find.byElementPredicate((element) => element == coverElement),
                )
                .image,
            isNotNull,
            reason: 'the cover still has image pixels while Page media loads',
          );
          await tester.runAsync(
            () => pumpUntil(
              tester,
              () => adapter.pending.keys.any(
                (url) => url.contains('/large/120_first_page.jpg'),
              ),
              reason: 'the first Page starts decoding its own preview',
            ),
          );
          adapter.complete(
            adapter.pending.keys.firstWhere(
              (url) => url.contains('/large/120_first_page.jpg'),
            ),
            mode == 'failed' ? Uint8List.fromList([1, 2, 3]) : targetPng,
          );
          if (mode == 'failed') {
            // Both the preview and the target must fail before the image
            // pipeline declares terminal failure. A pending target is not
            // proof that the display has no recoverable image.
            await tester.runAsync(
              () => pumpUntil(
                tester,
                () => adapter.pending.keys.any(
                  (url) => url.contains('media/120000'),
                ),
                reason: 'the failed Page target is requested',
              ),
            );
            for (final url in adapter.pending.keys.toList()) {
              if (url.contains('media/120000')) {
                adapter.complete(url, Uint8List.fromList([1, 2, 3]));
              }
            }
          }
          await tester.runAsync(
            () => pumpUntil(
              tester,
              () =>
                  coverPixels().evaluate().isEmpty &&
                  (mode == 'failed'
                      ? find
                            .byType(ErrorPlaceholder, skipOffstage: false)
                            .evaluate()
                            .isNotEmpty
                      : tester
                            .widgetList<PostMedia<Post>>(
                              find.byType(PostMedia<Post>, skipOffstage: false),
                            )
                            .any(
                              (media) =>
                                  media.post.id == 120000 &&
                                  media.imageController?.imageInfo.value !=
                                      null,
                            )),
              reason: 'the Page replaces its still-mounted cover',
            ),
          );
          if (mode == 'original') {
            await tester.runAsync(
              () => pumpUntil(
                tester,
                () => adapter.pending.keys.any(
                  (url) => url.contains('/original/120_p0.jpg'),
                ),
                reason:
                    'original download is still pending after preview handoff',
              ),
            );
            final page = tester
                .widgetList<PostMedia<Post>>(
                  find.byType(PostMedia<Post>, skipOffstage: false),
                )
                .firstWhere((media) => media.post.id == 120000);
            expect(page.imageController?.imageInfo.value?.image.width, 8);
            expect(
              adapter.pending.entries
                  .where((entry) => entry.key.contains('/original/120_p0.jpg'))
                  .single
                  .value
                  .isCompleted,
              isFalse,
            );
          }
          expect(find.byType(MediaGroupPageIndicator), findsOneWidget);
          expect(tester.takeException(), isNull);
        } finally {
          if (!manifestReady.isCompleted) manifestReady.complete();
          for (final pending in adapter.pending.values) {
            if (!pending.isCompleted) pending.complete(targetPng);
          }
          await tester.pumpWidget(const SizedBox.shrink());
          harness.dispose();
          await tester.pump();
        }
      },
    );
  }

  testWidgets('Pixiv cover does not obscure manually blocked media', (
    tester,
  ) async {
    _mobileViewport(tester);
    final access = ContentAccessContext.profile(
      config: _configs[2],
      authEpoch: 1,
      policyEpoch: 1,
    );
    final adapter = _ReplayableImageAdapter();
    final harness = _Harness(
      posts: const [],
      entries: [
        GroupViewerEntry(
          summary: pixivWorkSummary(works.work(pageCount: 1), access),
          occurrenceId: 'manual-media',
          source: ViewerSourceBinding(_configs[2]),
        ),
      ],
      loadMedia: false,
      imageAdapter: adapter,
      imageCache: TestImageCache({}),
      mediaCapability: BooruGroupCapability(
        engine: BooruType.pixiv,
        keyCodec: const BooruContentKeyCodec(BooruType.pixiv),
        presentation: const PixivWorkPresentation(),
        createSource: (_, actor) => PixivWorkSource(
          access: actor,
          fetchWork: (id) async => works.work(id: id, pageCount: 1),
        ),
      ),
    );
    try {
      await tester.pumpWidget(harness.build());
      await tester.pumpAndSettle();
      expect(find.byType(BooruImage, skipOffstage: false), findsNothing);
      expect(
        find.byType(BlockedMediaPlaceholder, skipOffstage: false),
        findsWidgets,
      );
      expect(adapter.requests, isEmpty);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      harness.dispose();
    }
  });

  for (final quality in [PostQuality.high, PostQuality.original]) {
    testWidgets(
      'adjacent Work images paint before crossing half the outer swipe ($quality)',
      (tester) async {
        _mobileViewport(tester);
        final access = ContentAccessContext.profile(
          config: _configs[2],
          authEpoch: 1,
          policyEpoch: 1,
        );
        final adapter = _PageImageAdapter();
        final displayed = <Object>{};
        final harness = _Harness(
          onEntryDisplayed: (entry) => displayed.add(entry.occurrenceId),
          posts: const [],
          initialIndex: 1,
          entries: [
            for (final id in [120, 121, 122])
              GroupViewerEntry(
                summary: pixivWorkSummary(
                  works.work(id: id, pageCount: 1),
                  access,
                ),
                occurrenceId: id,
                source: ViewerSourceBinding(_configs[2]),
              ),
          ],
          imageAdapter: adapter,
          postQuality: quality,
          imageCache: TestImageCache({}),
          mediaCapability: BooruGroupCapability(
            engine: BooruType.pixiv,
            keyCodec: const BooruContentKeyCodec(BooruType.pixiv),
            presentation: const PixivWorkPresentation(),
            createSource: (_, actor) => PixivWorkSource(
              access: actor,
              fetchWork: (id) async => works.work(id: id, pageCount: 1),
            ),
          ),
        );
        final captureKey = GlobalKey();
        try {
          await tester.pumpWidget(
            RepaintBoundary(key: captureKey, child: harness.build()),
          );
          await tester.pumpAndSettle();
          PostMedia<Post>? neighbor(int id) => tester
              .widgetList<PostMedia<Post>>(
                find.byType(PostMedia<Post>, skipOffstage: false),
              )
              .where((media) => media.post.id == id)
              .firstOrNull;
          expect(
            neighbor(120000),
            isNotNull,
            reason: 'previous Work prepares its real image before selection',
          );
          expect(
            neighbor(122000),
            isNotNull,
            reason: 'next Work prepares its real image before selection',
          );
          await tester.runAsync(
            () => pumpUntil(
              tester,
              () =>
                  neighbor(120000)?.imageController?.loadState.value ==
                      LoadState.completed &&
                  neighbor(122000)?.imageController?.loadState.value ==
                      LoadState.completed &&
                  displayed.contains(121),
              reason: 'the current Work is displayed and both neighbors have decoded images',
            ),
          );
          if (quality == PostQuality.original) {
            await tester.runAsync(
              () => pumpUntil(
                tester,
                () => [120, 122].every(
                  (id) => adapter.requests.any(
                    (url) => url.endsWith('/original/${id}_p0.jpg'),
                  ),
                ),
                reason: 'both neighbors request Original before selection',
              ),
            );
          }
          expect(displayed, {
            121,
          }, reason: 'decoded preloads must not mark adjacent Works read');
          final pager = _pageViewController(tester);
          for (final direction in [-1.0, 1.0]) {
            final drag = await tester.startGesture(
              Offset(direction < 0 ? 330 : 70, 200),
            );
            await drag.moveBy(Offset(direction * 24, 0));
            await drag.moveBy(Offset(direction * 76, 0));
            await tester.pump();
            expect(
              pager.page,
              1,
              reason: 'the selected Work has not changed below half way',
            );
            final media = neighbor(direction < 0 ? 122000 : 120000)!;
            final raw = find.descendant(
              // Rebuilding the neighbor replaces its PostMedia widget object
              // even when the decoded image remains mounted. Find by identity
              // of the Page rather than the previous widget instance.
              of: find.byWidgetPredicate(
                (widget) =>
                    widget is PostMedia<Post> &&
                    widget.post.id == media.post.id,
                skipOffstage: false,
              ),
              matching: find.byType(
                ExtendedRawImage,
                skipOffstage: false,
              ),
            );
            expect(
              tester
                  .getRect(raw.first)
                  .overlaps(const Rect.fromLTWH(0, 0, 400, 800)),
              isTrue,
            );
            await drag.moveBy(Offset(direction * 135, 0));
            await tester.pump();
            expect(
              (pager.precisePage.value! - 1).abs(),
              greaterThan(0.5),
              reason: 'the held outer swipe crossed the halfway threshold',
            );
            expect(
              pager.page,
              1,
              reason: 'a held swipe must not commit the new Work at halfway',
            );
            expect(
              raw,
              findsWidgets,
              reason: 'the decoded neighbor remains mounted during the swipe',
            );
            await drag.cancel();
            await tester.pumpAndSettle();
            pager.pageController.jumpToPage(1);
            await tester.pumpAndSettle();
          }
          final viewerScaffold = tester.state(
            find.byType(PostDetailsPageScaffold<Post>),
          );
          final destinationWork = find.byWidgetPredicate(
            (widget) =>
                widget is MediaGroupPage && widget.entry.occurrenceId == 122,
            skipOffstage: false,
          );
          final destinationPage = tester.state(destinationWork);
          final settleGesture = await tester.startGesture(
            const Offset(200, 700),
          );
          await settleGesture.moveBy(const Offset(-24, 0));
          await settleGesture.moveBy(const Offset(-266, 0));
          await tester.pump();
          await settleGesture.up();
          var paintedFrames = 0;
          var settled = false;
          for (var frame = 0; frame < 120; frame++) {
            await tester.pump(const Duration(milliseconds: 16));
            final selectedImage = neighbor(122000);
            expect(
              selectedImage?.imageController?.loadState.value,
              LoadState.completed,
              reason:
                  'the target image remains decoded in settlement frame $frame',
            );
            final targetRaw = find.descendant(
              of: find.byWidget(selectedImage!),
              matching: find.byType(ExtendedRawImage),
            );
            expect(
              targetRaw,
              findsWidgets,
              reason: 'the decoded target remains mounted in frame $frame',
            );
            expect(
              tester
                  .widgetList<ExtendedRawImage>(targetRaw)
                  .any(
                    (image) => image.image != null,
                  ),
              isTrue,
              reason: 'the decoded target has pixels in frame $frame',
            );
            if (pager.page == 2) {
              paintedFrames++;
              final pixelsVisible = await tester.runAsync(() async {
                final boundary =
                    captureKey.currentContext!.findRenderObject()!
                        as RenderRepaintBoundary;
                final image = await boundary.toImage();
                try {
                  final data = await image.toByteData();
                  if (data == null) return false;
                  final bytes = data.buffer.asUint8List();
                  final center =
                      tester.getRect(targetRaw.first).center -
                      tester.getTopLeft(find.byKey(captureKey));
                  final x = center.dx.round().clamp(0, image.width - 1);
                  final y = center.dy.round().clamp(0, image.height - 1);
                  final pixelIndex = (y * image.width + x) * 4;
                  return bytes[pixelIndex] == 0 &&
                      bytes[pixelIndex + 1] == 0 &&
                      bytes[pixelIndex + 2] == 255 &&
                      bytes[pixelIndex + 3] == 255;
                } finally {
                  image.dispose();
                }
              });
              expect(
                pixelsVisible,
                isTrue,
                reason:
                    'the selected Work must render blue pixels in settlement frame $frame',
              );
            }
            if (paintedFrames >= 4 &&
                !pager.pageController.position.isScrollingNotifier.value) {
              settled = true;
              break;
            }
          }
          expect(
            settled,
            isTrue,
            reason: 'the pager must settle within the bounded frame guard',
          );
          expect(paintedFrames, greaterThanOrEqualTo(4));
          await tester.pumpAndSettle();
          expect(pager.page, 2);
          expect(
            tester.state(destinationWork),
            same(destinationPage),
            reason: 'the selected Work must keep its media state',
          );
          expect(
            tester.state(find.byType(PostDetailsPageScaffold<Post>)),
            same(viewerScaffold),
            reason: 'settlement must not remount decoded neighboring media',
          );
          expect(
            neighbor(122000)?.imageController?.loadState.value,
            LoadState.completed,
          );
          expect(
            adapter.requests
                .where((url) => url.contains('/original/'))
                .map((url) => Uri.parse(url).pathSegments.last)
                .toSet(),
            quality == PostQuality.original
                ? {'120_p0.jpg', '121_p0.jpg', '122_p0.jpg'}
                : <String>{},
          );
          expect(displayed, containsAll([121, 122]));
          expect(displayed, isNot(contains(120)));
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          harness.dispose();
          await tester.pumpAndSettle();
        }
      },
    );
  }

  for (final size in [const Size(400, 800), const Size(844, 390)]) {
    testWidgets('tapping Details letterboxing returns to Immersive at $size', (
      tester,
    ) async {
      _mobileViewport(tester, size: size);
      final post = _post(
        id: 1,
        booruType: BooruType.danbooru,
        host: 'https://danbooru.example',
        data: _posts.first.booruData,
        width: 400,
        height: 1600,
      );
      final harness = _Harness(
        posts: [post],
        hideOverlay: true,
        reduceAnimations: false,
        imageAdapter: _TestImageAdapter(false, bytes: portraitPng),
        imageCache: TestImageCache({}),
      );
      try {
        await tester.pumpWidget(harness.build());
        await _waitForCurrentImage(tester);
        final pager = _pageViewController(tester);
        final shared = tester.state(find.byType(PostDetailsPageView));
        await pager.expandToSnapPoint();
        await tester.pumpAndSettle();
        final rect = tester.getRect(
          find.byKey(const ValueKey(('viewer-media', 0))),
        );
        final point = Offset(rect.left + 8, rect.top + rect.height * .5);
        // This point is in the media frame, outside the transformed Post widget.
        expect(
          tester.getRect(find.byType(PostDetailsItem<Post>)).contains(point),
          isFalse,
        );
        await tester.tapAt(point);
        await tester.pumpAndSettle();
        expect(pager.isExpanded, isFalse);
        expect(pager.overlay.value, isFalse);
        expect(tester.state(find.byType(PostDetailsPageView)), same(shared));
        expect(tester.takeException(), isNull);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        harness.dispose();
        await tester.pump();
      }
    });
  }

  for (final fromDetails in [false, true]) {
    testWidgets(
      'actual media retains visible snap frames near endpoint, Details=$fromDetails',
      (tester) async {
        _mobileViewport(tester);
        final post = _post(
          id: 1,
          booruType: BooruType.danbooru,
          host: 'https://danbooru.example',
          data: _posts.first.booruData,
          width: 800,
          height: 800,
        );
        final harness = _Harness(posts: [post], reduceAnimations: false);
        _disposeAfterUnmount(tester, harness.dispose);
        await tester.pumpWidget(harness.build());
        await tester.pumpAndSettle();
        await _waitForCurrentImage(tester);
        final pager = _pageViewController(tester);
        if (fromDetails) {
          await pager.expandToSnapPoint();
          await tester.pumpAndSettle();
        }
        double progress() => tester
            .widgetList<ViewerPresentationTransition>(
              find.byType(ViewerPresentationTransition),
            )
            .first
            .progress;
        final gesture = await tester.startGesture(
          Offset(200, fromDetails ? 200 : 500),
        );
        await gesture.moveBy(Offset(0, fromDetails ? 360 : -360));
        await tester.pump();
        final held = progress();
        expect(held, inExclusiveRange(0, 1));
        await gesture.up();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 35));
        expect(progress(), inExclusiveRange(0, 1));
        expect(progress(), fromDetails ? lessThan(held) : greaterThan(held));
        await tester.pumpAndSettle();
        expect(progress(), fromDetails ? 0 : 1);
        await tester.pumpWidget(const SizedBox.shrink());
        harness.dispose();
        await tester.pump();
      },
    );
  }

  for (final size in [const Size(400, 800), const Size(844, 390)]) {
    testWidgets('video quick actions have an opaque surface at $size', (
      tester,
    ) async {
      VisibilityDetectorController.instance.updateInterval = Duration.zero;
      _mobileViewport(tester, size: size);
      final post = _post(
        id: 1,
        booruType: BooruType.danbooru,
        host: 'https://danbooru.example',
        data: _posts.first.booruData,
        format: 'mp4',
        videoUrl: 'https://danbooru.example/video/1',
        duration: 90,
      );
      final harness = _Harness(posts: [post], loadMedia: false);
      _disposeAfterUnmount(tester, harness.dispose);
      await tester.pumpWidget(harness.build());
      await tester.pumpAndSettle();
      final preview = find.byWidgetPredicate(
        (widget) => widget is CustomScrollView && widget.shrinkWrap,
      );
      expect(preview, findsOneWidget);
      final surfaces = tester.widgetList<DecoratedSliver>(
        find.descendant(of: preview, matching: find.byType(DecoratedSliver)),
      );
      expect(surfaces.length, greaterThanOrEqualTo(2));
      for (final surface in surfaces) {
        expect((surface.decoration as BoxDecoration).color?.a, 1);
      }
      await tester.pumpWidget(const SizedBox.shrink());
      harness.dispose();
      await tester.pump();
    });
  }

  testWidgets('repeated video controls activate only the settled occurrence', (
    tester,
  ) async {
    _mobileViewport(tester);
    final post = _post(
      id: 1,
      booruType: BooruType.danbooru,
      host: 'https://danbooru.example',
      data: _posts.first.booruData,
      format: 'mp4',
      videoUrl: 'https://danbooru.example/video/1',
      duration: 90,
    );
    final harness = _Harness(posts: [post, post], loadMedia: false);
    _disposeAfterUnmount(tester, harness.dispose);
    await tester.pumpWidget(harness.build());
    await tester.pumpAndSettle();
    final controller = _detailsController(tester);
    final pager = _pageViewController(tester);
    await pager.expandToSnapPoint();
    await tester.pumpAndSettle();

    Finder controls(int index) => find.byWidgetPredicate(
      (widget) =>
          widget is PostDetailsVideoControlsMobile && widget.pageIndex == index,
      skipOffstage: false,
    );
    PlayPauseButton play(int index) => tester.widget<PlayPauseButton>(
      find.descendant(
        of: controls(index),
        matching: find.byType(PlayPauseButton, skipOffstage: false),
      ),
    );
    for (final active in [0, 1]) {
      pager.jumpToPage(active);
      await tester.pumpAndSettle();
      controller.videoProgress.value = const VideoProgress(
        Duration(seconds: 90),
        Duration(seconds: 17),
      );
      controller.isVideoPlaying.value = true;
      await tester.pump();
      expect(play(active).isPlaying, same(controller.isVideoPlaying));
      expect(play(1 - active).isPlaying.value, isFalse);
      final activeTimes = tester.widgetList<VideoTimeText>(
        find.descendant(
          of: controls(active),
          matching: find.byType(VideoTimeText, skipOffstage: false),
        ),
      );
      final inactiveTimes = tester.widgetList<VideoTimeText>(
        find.descendant(
          of: controls(1 - active),
          matching: find.byType(VideoTimeText, skipOffstage: false),
        ),
      );
      expect(
        activeTimes.map((time) => time.duration),
        contains(const Duration(seconds: 17)),
      );
      expect(
        inactiveTimes.map((time) => time.duration),
        orderedEquals([Duration.zero, const Duration(seconds: 90)]),
      );
      expect(
        find.ancestor(
          of: find.descendant(
            of: controls(1 - active),
            matching: find.byType(PlayPauseButton, skipOffstage: false),
          ),
          matching: find.byWidgetPredicate(
            (widget) => widget is IgnorePointer && widget.ignoring,
            skipOffstage: false,
          ),
        ),
        findsWidgets,
      );
    }
    await tester.pumpWidget(const SizedBox.shrink());
    harness.dispose();
    await tester.pump();
  });

  for (final reduced in [false, true]) {
    testWidgets(
      'Details preserves Classic Comic return position, reduced=$reduced',
      (tester) async {
        _mobileViewport(tester);
        final comic = _post(
          id: 1,
          booruType: BooruType.danbooru,
          host: 'https://danbooru.example',
          data: _posts.first.booruData,
          height: 600,
        );
        final harness = _Harness(posts: [comic], reduceAnimations: reduced);
        _disposeAfterUnmount(tester, harness.dispose);
        await tester.pumpWidget(harness.build());
        await tester.pumpAndSettle();
        await _waitForCurrentImage(tester);
        final immersive = tester
            .widget<PostViewerTransformationScope>(
              find.byType(PostViewerTransformationScope),
            )
            .controller
            .transformationController;
        final reading = immersive.value.clone()
          ..setTranslationRaw(-400, -500, 0);
        immersive.value = reading;
        await tester.pumpAndSettle();
        final usableReading = immersive.value.clone();
        Future<void> classicTap() async {
          final detector = tester.widget<GestureDetector>(
            find.byWidgetPredicate(
              (widget) =>
                  widget is GestureDetector &&
                  widget.onDoubleTapDown != null &&
                  widget.onDoubleTap != null,
            ),
          );
          detector.onDoubleTapDown!(
            TapDownDetails(localPosition: const Offset(200, 400)),
          );
          detector.onDoubleTap!();
          await tester.pumpAndSettle();
        }

        await classicTap();
        expect(
          immersive.value.getMaxScaleOnAxis(),
          greaterThan(usableReading.getMaxScaleOnAxis()),
        );
        final detailZoom = immersive.value.clone();
        final pager = _pageViewController(tester);
        await pager.expandToSnapPoint();
        await tester.pumpAndSettle();
        await pager.resetSheet();
        await tester.pumpAndSettle();
        expect(immersive.value, detailZoom);
        await classicTap();
        expect(immersive.value.storage, orderedEquals(usableReading.storage));
        await tester.pumpWidget(const SizedBox.shrink());
        harness.dispose();
        await tester.pump();
      },
    );
  }

  testWidgets(
    'Back closes a child popup first and then exits the Details viewer',
    (tester) async {
      VisibilityDetectorController.instance.updateInterval = Duration.zero;
      _mobileViewport(tester);
      final live = _LiveRouteHarness(
        loadNext: (_) async => PostResult<Post>.empty(),
      );
      _disposeAfterUnmount(tester, live.dispose);
      await live.grid.refresh();
      await tester.pumpWidget(live.build());
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      final pager = _pageViewController(tester);
      await pager.expandToSnapPoint();
      await tester.pumpAndSettle();
      final popup = showDialog<void>(
        context: tester.element(find.byType(PostDetailsPageView)),
        builder: (context) =>
            const KurumiDialog(child: Text('Viewer child popup')),
      );
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await popup;
      expect(find.text('Viewer child popup'), findsNothing);
      expect(find.byType(PostDetailsPageView), findsOneWidget);
      expect(pager.isExpanded, isTrue);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(PostDetailsPageView), findsNothing);
      expect(find.text('Open'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      live.dispose();
      await tester.pump();
    },
  );

  testWidgets(
    'Details interpolates zoom and pan on the same loaded media in both directions',
    (tester) async {
      VisibilityDetectorController.instance.updateInterval = Duration.zero;
      _mobileViewport(tester);
      final harness = _Harness(posts: [_posts.first], reduceAnimations: false);
      _disposeAfterUnmount(tester, harness.dispose);
      await tester.pumpWidget(harness.build());
      await tester.pumpAndSettle();
      await _waitForCurrentImage(tester);
      final pager = _pageViewController(tester);
      final immersive = tester
          .widget<PostViewerTransformationScope>(
            find.byType(PostViewerTransformationScope),
          )
          .controller
          .transformationController;
      immersive.value = Matrix4.diagonal3Values(2, 2, 1)
        ..setTranslationRaw(-80, -300, 0);
      await tester.pumpAndSettle();
      final saved = immersive.value.clone();
      final imageController = tester
          .widget<PostMedia<Post>>(find.byType(PostMedia<Post>))
          .imageController;
      final display = tester
          .widget<InteractiveViewerExtended>(
            find.byType(InteractiveViewerExtended),
          )
          .controller!;

      await pager.expandToSnapPoint();
      await tester.pump();
      expect(
        display.value,
        saved,
        reason: 'the first frame must not snap zoom to identity',
      );
      await tester.pump(const Duration(milliseconds: 70));
      expect(display.value.getMaxScaleOnAxis(), greaterThan(1));
      expect(
        display.value.getMaxScaleOnAxis(),
        lessThan(saved.getMaxScaleOnAxis()),
      );
      expect(immersive.value, saved);
      await tester.pumpAndSettle();
      expect(display.value, Matrix4.identity());
      expect(
        tester
            .widget<PostMedia<Post>>(find.byType(PostMedia<Post>))
            .imageController,
        same(imageController),
      );

      await pager.resetSheet();
      await tester.pump();
      expect(
        display.value,
        Matrix4.identity(),
        reason: 'return must start at the Details transform',
      );
      await tester.pump(const Duration(milliseconds: 70));
      expect(display.value.getMaxScaleOnAxis(), greaterThan(1));
      expect(
        display.value.getMaxScaleOnAxis(),
        lessThan(saved.getMaxScaleOnAxis()),
      );
      await tester.pumpAndSettle();
      expect(display.value, saved);
      expect(
        tester
            .widget<InteractiveViewerExtended>(
              find.byType(InteractiveViewerExtended),
            )
            .controller,
        same(display),
      );
      expect(
        tester
            .widget<PostMedia<Post>>(find.byType(PostMedia<Post>))
            .imageController,
        same(imageController),
      );
      await pager.expandToSnapPoint();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      await pager.resetSheet();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 20));
      await pager.expandToSnapPoint();
      await tester.pumpAndSettle();
      expect(pager.isExpanded, isTrue);
      expect(display.value, Matrix4.identity());
      expect(immersive.value, saved);
      await pager.resetSheet();
      await tester.pumpAndSettle();
      expect(display.value, saved);
      await tester.pumpWidget(const SizedBox.shrink());
      harness.dispose();
      await tester.pump();
    },
  );

  for (final initialHide in [false, true]) {
    testWidgets(
      'zoomed single tap keeps UI visible and fit resumes paging, initialHide=$initialHide',
      (tester) async {
        _mobileViewport(tester);
        final harness = _Harness(
          posts: [_posts.first],
          hideOverlay: initialHide,
        );
        _disposeAfterUnmount(tester, harness.dispose);
        await tester.pumpWidget(harness.build());
        await tester.pumpAndSettle();
        await _waitForCurrentImage(tester);
        final pager = _pageViewController(tester);
        pager.hideAllUI();
        final transform = tester
            .widget<PostViewerTransformationScope>(
              find.byType(PostViewerTransformationScope),
            )
            .controller
            .transformationController;
        transform.value = Matrix4.diagonal3Values(2, 2, 1)
          ..setTranslationRaw(-200, -400, 0);
        await tester.pumpAndSettle();
        expect(pager.zoom.value, isTrue);
        await tester.tapAt(const Offset(200, 400));
        await tester.pump(kDoubleTapTimeout);
        await tester.pumpAndSettle();
        expect(pager.overlay.value, isTrue);
        transform.value = Matrix4.diagonal3Values(2.1, 2.1, 1)
          ..setTranslationRaw(-210, -420, 0);
        await tester.pumpAndSettle();
        expect(pager.overlay.value, isTrue);
        pager.hideAllUI();
        transform.value = Matrix4.diagonal3Values(1.000001, 1.000001, 1)
          ..setTranslationRaw(0.25, -0.125, 0);
        await tester.pumpAndSettle();
        expect(pager.zoom.value, isFalse);
        expect(pager.swipe.value, isTrue);
        expect(pager.overlay.value, isFalse);
        await tester.pumpWidget(const SizedBox.shrink());
        harness.dispose();
        await tester.pump();
      },
    );
  }

  for (final visible in [false, true]) {
    testWidgets(
      'double-tap zoom preserves overlay and system bars, visible=$visible',
      (tester) async {
        _mobileViewport(tester);
        final harness = _Harness(posts: [_posts.first], hideOverlay: !visible);
        _disposeAfterUnmount(tester, harness.dispose);
        await tester.pumpWidget(harness.build());
        await tester.pumpAndSettle();
        await _waitForCurrentImage(tester);
        final pager = _pageViewController(tester);
        final systemCalls = <MethodCall>[];
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (call) async {
            if (call.method == 'SystemChrome.setEnabledSystemUIMode') {
              systemCalls.add(call);
            }
            return null;
          },
        );
        addTearDown(
          () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            SystemChannels.platform,
            null,
          ),
        );
        for (final zoomed in [true, false]) {
          await tester.tapAt(const Offset(200, 400));
          await tester.pump(kDoubleTapMinTime);
          await tester.tapAt(const Offset(200, 400));
          await tester.pumpAndSettle();
          expect(pager.zoom.value, zoomed);
          expect(pager.overlay.value, visible);
          expect(pager.bottomSheet.value, visible);
          expect(systemCalls, isEmpty);
          await tester.pump(kDoubleTapTimeout);
        }
      },
    );
  }

  testWidgets('a pending media tap is discarded when the Viewer unmounts', (
    tester,
  ) async {
    _mobileViewport(tester);
    final harness = _Harness(posts: [_posts.first]);
    _disposeAfterUnmount(tester, harness.dispose);
    await tester.pumpWidget(harness.build());
    await tester.pumpAndSettle();
    await _waitForCurrentImage(tester);
    await tester.tap(find.byKey(const ValueKey(('viewer-media', 0))));
    await tester.pumpWidget(const SizedBox.shrink());
    harness.dispose();
    await tester.pump(kDoubleTapMinTime);
    expect(tester.takeException(), isNull);
  });

  testWidgets('distant navigation evicts ordinary Post zoom checkpoints', (
    tester,
  ) async {
    _mobileViewport(tester);
    final posts = [
      for (var id = 10; id < 22; id++)
        _post(
          id: id,
          booruType: BooruType.danbooru,
          host: 'https://danbooru.example',
          data: _posts.first.booruData,
        ),
    ];
    final harness = _Harness(posts: posts);
    _disposeAfterUnmount(tester, harness.dispose);
    await tester.pumpWidget(harness.build());
    await tester.pumpAndSettle();
    await _waitForCurrentImage(tester);
    final pager = _pageViewController(tester);
    final firstScope = find.ancestor(
      of: find.byKey(const ValueKey(('viewer-media', 0))),
      matching: find.byType(PostViewerTransformationScope),
    );
    final first = tester
        .widget<PostViewerTransformationScope>(firstScope)
        .controller
        .transformationController;
    first.value = Matrix4.diagonal3Values(2, 2, 1)
      ..setTranslationRaw(-100, -400, 0);
    await tester.pumpAndSettle();
    pager.jumpToPage(8);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey(('viewer-media', 0))), findsNothing);
    expect(
      find.byType(PostViewerOccurrence).evaluate().length,
      lessThanOrEqualTo(3),
    );
    final distantScope = find.ancestor(
      of: find.byKey(const ValueKey(('viewer-media', 8))),
      matching: find.byType(PostViewerTransformationScope),
    );
    expect(
      tester
          .widget<PostViewerTransformationScope>(distantScope)
          .controller
          .transformationController
          .value
          .isIdentity(),
      isTrue,
    );
    pager.jumpToPage(0);
    await tester.pumpAndSettle();
    final restored = tester
        .widget<PostViewerTransformationScope>(firstScope)
        .controller
        .transformationController;
    expect(restored, isNot(same(first)));
    expect(restored.value.isIdentity(), isTrue);
    expect(
      find.byType(PostViewerOccurrence).evaluate().length,
      lessThanOrEqualTo(3),
    );
    await tester.pumpWidget(const SizedBox.shrink());
    harness.dispose();
    await tester.pump();
  });

  testWidgets('24 repeated Works bound checkpoints and controller lifetime', (
    tester,
  ) async {
    _mobileViewport(tester);
    final access = ContentAccessContext.profile(
      config: _configs[2],
      authEpoch: 1,
      policyEpoch: 1,
    );
    final entries = <ViewerEntry>[
      for (var i = 0; i < 24; i++)
        GroupViewerEntry(
          summary: pixivWorkSummary(works.work(), access),
          occurrenceId: ('repeat', i),
          initialMemberKey: i == 0 ? 'work-page:120:1' : null,
          source: ViewerSourceBinding(_configs[2]),
        ),
    ];
    var requests = 0;
    final harness = _Harness(
      posts: const [],
      entries: entries,
      mediaCapability: BooruGroupCapability(
        engine: BooruType.pixiv,
        keyCodec: const BooruContentKeyCodec(BooruType.pixiv),
        presentation: const PixivWorkPresentation(),
        createSource: (_, actor) => PixivWorkSource(
          access: actor,
          fetchWork: (_) async {
            requests++;
            return works.work();
          },
        ),
      ),
    );
    _disposeAfterUnmount(tester, harness.dispose);
    await tester.pumpWidget(harness.build());
    await tester.pumpAndSettle();
    final pager = _pageViewController(tester);
    final controllers = <PostDetailsController<Post>>{};
    MediaGroupPage workAt(int index) => tester
        .widgetList<MediaGroupPage>(
          find.byType(MediaGroupPage),
        )
        .singleWhere((work) => work.index == index);
    TransformationController transformAt(int index, int page) => tester
        .widget<PostViewerTransformationScope>(
          find.ancestor(
            of: find.descendant(
              of: find.byWidgetPredicate(
                (widget) => widget is MediaGroupPage && widget.index == index,
              ),
              matching: find.byWidgetPredicate(
                (widget) =>
                    widget is PostDetailsItem<Post> &&
                    (widget.post!.booruData as PixivPostData).pageIndex == page,
              ),
            ),
            matching: find.byType(PostViewerTransformationScope),
          ),
        )
        .controller
        .transformationController;
    Matrix4? nearbyZoom;
    for (var i = 0; i < 24; i++) {
      pager.jumpToPage(i);
      await tester.pumpAndSettle();
      workAt(i).checkpoint.pages!.jumpToPage(2);
      await tester.pumpAndSettle();
      if (i == 0) {
        transformAt(0, 2).value = Matrix4.diagonal3Values(2, 2, 1)
          ..setTranslationRaw(-100, -400, 0);
        await tester.pumpAndSettle();
        nearbyZoom = transformAt(0, 2).value.clone();
      }
      controllers.addAll(
        tester
            .widgetList<PostDetailsItem<Post>>(
              find.byType(PostDetailsItem<Post>, skipOffstage: false),
            )
            .map((item) => item.detailsController),
      );
      final diagnostics = _viewerDiagnostics(tester);
      expect(diagnostics['mediaCheckpoints'], lessThanOrEqualTo(5));
      expect(diagnostics['selectedMediaControllers'], lessThanOrEqualTo(5));
      expect(
        diagnostics['mediaControllers'],
        lessThanOrEqualTo(
          diagnostics['mountedMediaControllers']! + 5,
        ),
      );
      expect(
        controllers.where(_controllerAlive).length,
        lessThanOrEqualTo(diagnostics['mediaControllers']!),
      );
      // One/two-entry reversals preserve the selection for each occurrence.
      if (i >= 2) {
        pager.jumpToPage(i - 2);
        await tester.pumpAndSettle();
        expect(workAt(i - 2).checkpoint.memberKey, 'work-page:120:2');
        if (i == 2) expect(transformAt(0, 2).value, nearbyZoom);
        pager.jumpToPage(i);
        await tester.pumpAndSettle();
        expect(workAt(i).checkpoint.memberKey, 'work-page:120:2');
      }
      expect(tester.takeException(), isNull);
    }
    pager.jumpToPage(3);
    await tester.pumpAndSettle();
    expect(workAt(3).checkpoint.memberKey, isNull);
    expect(workAt(3).checkpoint.pages!.page, 0);
    expect(workAt(3).checkpoint.transforms, isEmpty);
    expect(transformAt(3, 0).value.isIdentity(), isTrue);
    pager.jumpToPage(0);
    await tester.pumpAndSettle();
    expect(workAt(0).checkpoint.memberKey, 'work-page:120:1');
    expect(workAt(0).checkpoint.pages!.page, 1);
    expect(
      requests,
      1,
      reason: 'evicting reading state keeps the shared envelope',
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    expect(controllers.where(_controllerAlive), isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('24 Posts retain nearby scroll and zoom and evict distant state', (
    tester,
  ) async {
    _mobileViewport(tester);
    final posts = [
      for (var i = 0; i < 24; i++)
        _post(
          id: 10 + i,
          booruType: BooruType.danbooru,
          host: 'https://danbooru.example',
          data: _posts.first.booruData,
        ),
    ];
    final harness = _Harness(
      posts: posts,
      postPresentation: const _Presentation('danbooru', detailsHeight: 1800),
    );
    _disposeAfterUnmount(tester, harness.dispose);
    await tester.pumpWidget(harness.build());
    await tester.pumpAndSettle();
    final pager = _pageViewController(tester);
    TransformationController transformAt(int index) => tester
        .widget<PostViewerTransformationScope>(
          find.ancestor(
            of: find.byKey(ValueKey(('viewer-media', index))),
            matching: find.byType(PostViewerTransformationScope),
          ),
        )
        .controller
        .transformationController;
    ScrollController scrollAt(int index) => tester
        .widget<CustomScrollView>(
          find.byKey(ValueKey(('viewer-details-scroll', index))),
        )
        .controller!;
    await _waitForCurrentImage(tester);
    transformAt(0).value = Matrix4.diagonal3Values(2, 2, 1)
      ..setTranslationRaw(-100, -400, 0);
    await tester.pumpAndSettle();
    final saved = transformAt(0).value.clone();
    await pager.expandToSnapPoint();
    await tester.pumpAndSettle();
    final offset = scrollAt(0).position.maxScrollExtent.clamp(0.0, 80.0);
    expect(offset, greaterThan(0));
    scrollAt(0).jumpTo(offset);
    await tester.pumpAndSettle();
    for (final index in [1, 2, 0]) {
      pager.jumpToPage(index);
      await tester.pumpAndSettle();
    }
    expect(scrollAt(0).offset, offset);
    // Details uses contain-fit; returning to Immersive restores its saved zoom.
    await pager.resetSheet();
    await tester.pumpAndSettle();
    expect(transformAt(0).value, saved);
    await pager.expandToSnapPoint();
    await tester.pumpAndSettle();
    for (var i = 1; i < 24; i++) {
      pager.jumpToPage(i);
      await tester.pumpAndSettle();
      scrollAt(i).jumpTo(scrollAt(i).position.maxScrollExtent.clamp(0.0, 50.0));
      await tester.pump();
      expect(
        _diagnosticCount(
          tester.state(find.byType(PostDetailsPageView)),
          'scrollOffsets',
        ),
        lessThanOrEqualTo(5),
      );
      expect(
        _diagnosticCount(
          tester.state(find.byType(PostDetailsPageScaffold<Post>)),
          'transformCheckpoints',
        ),
        lessThanOrEqualTo(5),
      );
    }
    pager.jumpToPage(0);
    await tester.pumpAndSettle();
    expect(scrollAt(0).offset, 0);
    await pager.resetSheet();
    await tester.pumpAndSettle();
    expect(transformAt(0).value.isIdentity(), isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'same-actor Page hydration updates media, toolbar and fallback popup',
    (
      tester,
    ) async {
      _mobileViewport(tester);
      final access = ContentAccessContext.profile(
        config: _configs[2],
        authEpoch: 1,
        policyEpoch: 1,
      );
      MediaGroupState snapshot({required bool updated}) {
        final dto = works.work(
          pages: [
            works.page(120, 0),
            works.page(
              120,
              1,
              original: updated ? 'https://i.pximg.net/new/120_p1.jpg' : null,
            ),
            works.page(120, 2),
          ],
          tags: [
            {'name': updated ? 'updated-tag' : 'old-tag'},
          ],
        );
        final posts = pixivWorkPagePosts(dto, access);
        return MediaGroupState(
          access: access,
          details: pixivWorkDetails(dto, access),
          members: GroupMembersState(
            members: [
              for (var i = 0; i < posts.length; i++)
                GroupMember(
                  reference: pixivPageReference(access, 120, i),
                  memberKey: 'work-page:120:$i',
                  sourcePosition: i,
                  availability: MemberAvailability.available,
                ),
            ],
            resolved: {
              for (var i = 0; i < posts.length; i++)
                pixivPageReference(access, 120, i).identity: PostContentEntry(
                  reference: pixivPageReference(access, 120, i),
                  post: posts[i],
                ),
            },
            firstPageLoaded: true,
            generation: 1,
          ),
        );
      }

      final initial = snapshot(updated: false);
      final state = StateProvider((ref) => initial);
      final harness = _Harness(
        posts: const [],
        entries: [
          GroupViewerEntry(
            summary: initial.details!.summary,
            occurrenceId: 'refreshing-work',
            initialMemberKey: 'work-page:120:1',
            source: ViewerSourceBinding(_configs[2]),
          ),
        ],
        mediaState: state,
        postQuality: PostQuality.original,
        imageAdapter: _PageImageAdapter(),
        imageCache: TestImageCache({}),
      );
      _disposeAfterUnmount(tester, harness.dispose);
      await tester.pumpWidget(
        harness.build(
          theme: ThemeData(extensions: const [KurumiExtendedColorScheme()]),
        ),
      );
      await tester.pumpAndSettle();
      final work = tester.widget<MediaGroupPage>(find.byType(MediaGroupPage));
      final checkpoint = work.checkpoint;
      final details = tester
          .widgetList<PostDetailsItem<Post>>(
            find.byType(PostDetailsItem<Post>),
          )
          .singleWhere(
            (item) => (item.post!.booruData as PixivPostData).pageIndex == 1,
          )
          .detailsController;
      final pager = _pageViewController(tester);
      final transform = tester
          .widget<PostViewerTransformationScope>(
            find.ancestor(
              of: find.byWidgetPredicate(
                (widget) =>
                    widget is PostDetailsItem<Post> &&
                    identical(widget.detailsController, details),
              ),
              matching: find.byType(PostViewerTransformationScope),
            ),
          )
          .controller
          .transformationController;
      transform.value = Matrix4.diagonal3Values(2, 2, 1)
        ..setTranslationRaw(-100, -400, 0);
      await tester.pumpAndSettle();
      final matrix = transform.value.clone();
      const popupKey = ValueKey('snapshot-fallback');
      final popup = OverlayEntry(
        builder: (context) => UncontrolledProviderScope(
          container: harness.container,
          child: ProviderScope(
            overrides: [hasPremiumLayoutProvider.overrideWithValue(true)],
            child: KurumiTheme(
              data: KurumiThemeData.fromMaterial(Theme.of(context)),
              child: PostDetailsPageViewScope(
                controller: pager,
                child: Align(
                  alignment: Alignment.topLeft,
                  child: DefaultFallbackBackupMoreButton<Post>(
                    key: popupKey,
                    controller: details,
                    layoutConfig: const LayoutConfigs(
                      home: null,
                      details: null,
                      previewDetails: [],
                    ),
                    authConfig: _configs[2].auth,
                    viewerConfig: _configs[2].viewer,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      Overlay.of(tester.element(find.byType(PostDetailsPageView)))
          .insert(popup);
      await tester.pumpAndSettle();
      final updated = snapshot(updated: true);
      harness.container.read(state.notifier).state = updated;
      await tester.pumpAndSettle();
      final post = updated.postAt(1)!;
      expect(details.currentPost.value, same(post));
      expect(details.posts.single, same(post));
      expect(
        tester
            .widget<CommonPostPopupMenu>(
              find.descendant(
                of: find.byKey(popupKey),
                matching: find.byType(CommonPostPopupMenu),
              ),
            )
            .post,
        same(post),
      );
      expect(
        tester
            .widgetList<SimplePostActionToolbar<Post>>(
              find.byType(SimplePostActionToolbar<Post>),
            )
            .any((toolbar) => identical(toolbar.post, post)),
        isTrue,
      );
      final item = tester
          .widgetList<PostDetailsItem<Post>>(
            find.byType(PostDetailsItem<Post>),
          )
          .singleWhere((item) => identical(item.post, post));
      expect(item.detailsController, same(details));
      expect(item.imageUrlBuilder(post), post.originalImageUrl);
      expect(
        tester.widget<MediaGroupPage>(find.byType(MediaGroupPage)).checkpoint,
        same(checkpoint),
      );
      expect(checkpoint.memberKey, 'work-page:120:1');
      expect(transform.value, matrix);
      popup.remove();
      popup.dispose();
      await tester.pumpAndSettle();
      // Optional Details failure currently remains fail-closed, even with members.
      // This is the documented capability limit, not a Pixiv-only rewrite.
      for (final failed in [false, true]) {
        harness.container.read(state.notifier).state = MediaGroupState(
          access: access,
          members: updated.members,
          failed: failed,
        );
        // Pending optional metadata deliberately keeps its loading animation.
        await tester.pump();
        await tester.pump();
        expect(
          find.byType(SimplePostActionToolbar<Post>).hitTestable(),
          findsNothing,
        );
        expect(_viewerDiagnostics(tester)['selectedMediaControllers'], 0);
      }
      harness.container.read(state.notifier).state = updated;
      await tester.pumpAndSettle();
      final held = await tester.startGesture(const Offset(200, 400));
      await held.moveBy(const Offset(0, 60));
      await tester.pump();
      harness.container.read(state.notifier).state = const MediaGroupState(
        failed: true,
      );
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox.shrink());
      await held.up();
      await tester.pump();
      expect(tester.takeException(), isNull);
    },
  );

  for (final (size, scale) in [
    (const Size(400, 800), 1.0),
    (const Size(320, 844), 2.0),
    (const Size(844, 390), 1.0),
  ]) {
    testWidgets(
      'Work Pages reuse shared modes, retain holes and independent checkpoints ($size, $scale)',
      (tester) async {
        _mobileViewport(tester);
        tester.view.physicalSize = size;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final access = ContentAccessContext.profile(
          config: _configs[2],
          authEpoch: 1,
          policyEpoch: 1,
        );
        final entries = <ViewerEntry>[
          for (final occurrence in ['first', 'repeat'])
            GroupViewerEntry(
              summary: pixivWorkSummary(works.work(), access),
              occurrenceId: occurrence,
              source: ViewerSourceBinding(_configs[2]),
            ),
          PostViewerEntry(
            post: _posts[2],
            occurrenceId: 'ordinary-post',
            source: ViewerSourceBinding(_configs[2]),
          ),
        ];
        var requests = 0;
        final harness = _Harness(
          posts: const [],
          entries: entries,
          hideOverlay: true,
          reduceAnimations: false,
          mediaCapability: BooruGroupCapability(
            engine: BooruType.pixiv,
            keyCodec: const BooruContentKeyCodec(BooruType.pixiv),
            presentation: const PixivWorkPresentation(),
            createSource: (_, actor) => PixivWorkSource(
              access: actor,
              fetchWork: (_) async {
                requests++;
                return works.work(
                  pages: [works.page(120, 0), null, works.page(120, 2)],
                );
              },
            ),
          ),
        );
        _disposeAfterUnmount(tester, harness.dispose);
        await tester.pumpWidget(harness.build());
        await tester.pumpAndSettle();
        final pager = _pageViewController(tester);
        final shared = tester.state(find.byType(PostDetailsPageView));
        expect(requests, 1);
        expect(pager.overlay.value, isFalse);
        final media = find.descendant(
          of: find.byType(MediaGroupPage).first,
          matching: find.byType(PageView),
        );
        await tester.drag(media, Offset(-size.width * .8, 0));
        await tester.pumpAndSettle();
        expect(pager.page, 0);
        expect(find.text('Page unavailable'), findsWidgets);
        expect(
          tester
              .widget<MediaGroupPage>(find.byType(MediaGroupPage).first)
              .checkpoint
              .memberKey,
          'work-page:120:1',
        );
        // A missing original slot exposes no neighboring Page as an action target.
        expect(
          find.byType(SimplePostActionToolbar<Post>).hitTestable(),
          findsNothing,
        );
        await tester.drag(media, Offset(-size.width * .8, 0));
        await tester.pumpAndSettle();
        expect(pager.page, 0);
        if (size.width == 400 && scale == 1) {
          double progress() => tester
              .widgetList<ViewerPresentationTransition>(
                find.byType(ViewerPresentationTransition),
              )
              .first
              .progress;
          final drag = await tester.startGesture(const Offset(200, 500));
          await drag.moveBy(const Offset(0, -200));
          await tester.pump();
          final held = progress();
          expect(held, inExclusiveRange(0, 1));
          await drag.up();
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 35));
          expect(progress(), inExclusiveRange(held, 1));
        } else {
          await pager.expandToSnapPoint();
        }
        await tester.pumpAndSettle();
        expect(pager.isExpanded, isTrue);
        expect(
          find.byType(PixivPostFavoriteToolbar),
          findsWidgets,
        );
        final normalToolbar = find
            .byType(SimplePostActionToolbar<Post>)
            .hitTestable()
            .first;
        final toolbarContext = tester.element(normalToolbar);
        expect(
          find.descendant(
            of: normalToolbar,
            matching: find.byType(PixivScopedBookmarkButton),
          ),
          findsNWidgets(2),
          reason: 'the shared toolbar exposes separate Work and Page targets',
        );
        final toolbarPost = tester
            .widget<SimplePostActionToolbar<Post>>(normalToolbar)
            .post;
        final pageDetails = PostDetails.of<Post>(toolbarContext);
        final item = tester
            .widgetList<PostDetailsItem<Post>>(
              find.byType(PostDetailsItem<Post>),
            )
            .singleWhere((item) => item.post == toolbarPost);
        expect(pageDetails.controller, same(item.detailsController));
        expect((toolbarPost.booruData as PixivPostData).pageIndex, 2);
        final toolbarScope = ProviderScope.containerOf(
          toolbarContext,
          listen: false,
        );
        expect(toolbarScope.read(contentAccessRequiredProvider), isTrue);
        expect(
          toolbarScope.read(currentContentAccessKeyProvider)?.profileId,
          _configs[2].id,
        );
        final configuration = PostDetailsPageConfiguration.maybeOf(
          toolbarContext,
        )!;
        expect(
          configuration.uiBuilder!.full.keys,
          containsAll([
            DetailsPart.toolbar,
            DetailsPart.tags,
            DetailsPart.fileDetails,
          ]),
        );
        if (size.width == 400 && scale == 1) {
          final work = tester
              .widgetList<MediaGroupPage>(
                find.byType(MediaGroupPage, skipOffstage: false),
              )
              .singleWhere((page) => page.entry.occurrenceId == 'first');
          final selectedPage = work.checkpoint.memberKey;
          expect(selectedPage, 'work-page:120:2');
          await tester.drag(
            find.text('File Details').hitTestable().first,
            Offset(-size.width * .8, 0),
          );
          expect(
            work.checkpoint.memberKey,
            selectedPage,
            reason: 'a swipe over Details must switch Works, not Work Pages',
          );
        } else {
          pager.jumpToPage(1);
        }
        await tester.pumpAndSettle();
        expect(pager.page, 1);
        expect(tester.state(find.byType(PostDetailsPageView)), same(shared));
        expect(pager.isExpanded, isTrue);
        expect(requests, 1);
        expect(
          tester
              .widget<MediaGroupPageIndicator>(
                find.byType(MediaGroupPageIndicator),
              )
              .page,
          1,
        );
        pager.jumpToPage(2);
        await tester.pumpAndSettle();
        expect(tester.state(find.byType(PostDetailsPageView)), same(shared));
        expect(pager.isExpanded, isTrue);
        final ordinaryItem = tester
            .widgetList<PostDetailsItem<Post>>(
              find.byType(PostDetailsItem<Post>),
            )
            .singleWhere((item) => item.post == _posts[2]);
        expect(
          ordinaryItem.detailsController.currentPost.value,
          same(_posts[2]),
        );
        expect(ordinaryItem.detailsController.postAtPage(2), same(_posts[2]));
        expect(ordinaryItem.detailsController.currentPage.value, 2);
        expect(ordinaryItem.detailsController.currentSettledPage.value, 2);
        pager.jumpToPage(0);
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<MediaGroupPageIndicator>(
                find.byType(MediaGroupPageIndicator),
              )
              .page,
          3,
        );
        // Returning from Details preserves the normal overlay setting.
        if (size.width == 400 && scale == 1) {
          final drag = await tester.startGesture(const Offset(200, 200));
          await drag.moveBy(const Offset(0, 200));
          await tester.pump();
          expect(
            tester
                .widgetList<ViewerPresentationTransition>(
                  find.byType(ViewerPresentationTransition),
                )
                .first
                .progress,
            inExclusiveRange(0, 1),
          );
          await drag.up();
        } else {
          await pager.resetSheet();
        }
        await tester.pumpAndSettle();
        expect(pager.overlay.value, isFalse);
        expect(find.text('3 / 3'), findsOneWidget);
        await tester.drag(media, Offset(size.width * .8, 0));
        await tester.pumpAndSettle();
        expect(find.text('Page unavailable'), findsWidgets);
        expect(find.byType(MediaGroupPageIndicator), findsNothing);
        expect(pager.overlay.value, isFalse);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'Details on the next regular Post are ready on the first swipe',
    (tester) async {
      _mobileViewport(tester);
      final harness = _Harness(posts: _posts.take(3).toList());
      try {
        await tester.pumpWidget(harness.build());
        await tester.pumpAndSettle();
        final pager = _pageViewController(tester);
        await pager.expandToSnapPoint();
        await tester.pumpAndSettle();
        await tester.flingFrom(
          const Offset(200, 650),
          const Offset(-275, 0),
          5000,
        );
        await tester.pumpAndSettle();
        expect(pager.page, 1);
        expect(pager.isExpanded, isTrue);
        expect(
          find.descendant(
            of: find.byKey(const ValueKey(('viewer-details-scroll', 1))),
            matching: find.byType(DefaultInheritedInformationSection<Post>),
          ),
          findsWidgets,
          reason: 'Details must render on first arrival, not after revisiting',
        );
        expect(tester.takeException(), isNull);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        harness.dispose();
        await tester.pump();
      }
    },
  );

  testWidgets(
    'a new Pixiv Work shows its Details before being revisited',
    (tester) async {
      _mobileViewport(tester);
      final access = ContentAccessContext.profile(
        config: _configs[2],
        authEpoch: 1,
        policyEpoch: 1,
      );
      final harness = _Harness(
        posts: const [],
        entries: [
          for (final id in [120, 121])
            GroupViewerEntry(
              summary: pixivWorkSummary(
                works.work(id: id, pageCount: 2),
                access,
              ),
              occurrenceId: id,
              source: ViewerSourceBinding(_configs[2]),
            ),
        ],
        reduceAnimations: false,
        mediaCapability: BooruGroupCapability(
          engine: BooruType.pixiv,
          keyCodec: const BooruContentKeyCodec(BooruType.pixiv),
          presentation: const PixivWorkPresentation(),
          createSource: (_, actor) => PixivWorkSource(
            access: actor,
            fetchWork: (id) async => works.work(id: id, pageCount: 2),
          ),
        ),
      );
      try {
        await tester.pumpWidget(harness.build());
        await tester.pumpAndSettle();
        final pager = _pageViewController(tester);
        await pager.expandToSnapPoint();
        await tester.pumpAndSettle();
        // Swipe the Details gutter, outside selectable commentary text.
        await tester.flingFrom(
          Offset(
            4,
            tester.getCenter(find.text('Work 120').hitTestable().first).dy,
          ),
          const Offset(-275, 0),
          5000,
        );
        await tester.pumpAndSettle();
        expect(pager.page, 1);
        expect(pager.isExpanded, isTrue);
        final targetDetails = find.descendant(
          of: find.byKey(
            const ValueKey(('viewer-details-scroll', 1)),
            skipOffstage: false,
          ),
          matching: find.byType(
            SimplePostActionToolbar<Post>,
            skipOffstage: false,
          ),
        );
        expect(
          targetDetails,
          findsWidgets,
          reason: 'the target Work must build Details on its first visit',
        );
        expect(
          tester
              .widget<SimplePostActionToolbar<Post>>(targetDetails.first)
              .post
              .id,
          121000,
        );
        expect(tester.takeException(), isNull);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        harness.dispose();
        await tester.pump();
      }
    },
  );

  for (final backwards in [false, true]) {
    testWidgets(
      'fast flings cannot skip a Work whose Page manifest is still loading, backwards=$backwards',
      (tester) async {
        _mobileViewport(tester);
        final ready = Completer<void>();
        final access = ContentAccessContext.profile(
          config: _configs[2],
          authEpoch: 1,
          policyEpoch: 1,
        );
        final entry = GroupViewerEntry(
          summary: pixivWorkSummary(works.work(), access),
          occurrenceId: 'loading-work',
          source: ViewerSourceBinding(_configs[2]),
          initialMemberKey: backwards ? 'work-page:120:2' : null,
        );
        final harness = _Harness(
          posts: const [],
          initialIndex: backwards ? 2 : 0,
          hideOverlay: true,
          reduceAnimations: false,
          loadMedia: false,
          entries: [
            PostViewerEntry(
              post: _posts[2],
              occurrenceId: 'before',
              source: ViewerSourceBinding(_configs[2]),
            ),
            entry,
            PostViewerEntry(
              post: _posts[2],
              occurrenceId: 'after',
              source: ViewerSourceBinding(_configs[2]),
            ),
          ],
          mediaCapability: BooruGroupCapability(
            engine: BooruType.pixiv,
            keyCodec: const BooruContentKeyCodec(BooruType.pixiv),
            presentation: const PixivWorkPresentation(),
            createSource: (_, actor) => PixivWorkSource(
              access: actor,
              fetchWork: (_) async {
                await ready.future;
                return works.work();
              },
            ),
          ),
        );
        try {
          await tester.pumpWidget(harness.build());
          await tester.pump();
          final pager = _pageViewController(tester);
          final offset = Offset(backwards ? 260 : -260, 0);
          Future<void> fastSwipe() async {
            await tester.flingFrom(const Offset(200, 40), offset, 5000);
            // Wait for outer settlement without waiting for the pending manifest's spinner.
            for (
              var frame = 0;
              frame < 80 &&
                  pager.pageController.position.isScrollingNotifier.value;
              frame++
            ) {
              await tester.pump(const Duration(milliseconds: 16));
            }
            await tester.pump();
            expect(
              pager.pageController.position.isScrollingNotifier.value,
              isFalse,
            );
          }

          await fastSwipe();
          expect(pager.page, 1, reason: 'the first fling enters the Work');
          expect(ready.isCompleted, isFalse);
          await fastSwipe();
          expect(
            pager.page,
            1,
            reason: 'loading is not a proven first/last Page boundary',
          );
          ready.complete();
          await tester.pumpAndSettle();
          final media = tester
              .widgetList<MediaGroupPage>(find.byType(MediaGroupPage))
              .singleWhere(
                (widget) => widget.entry.occurrenceId == 'loading-work',
              );
          expect(media.checkpoint.pages!.page, backwards ? 2 : 0);
          await tester.flingFrom(const Offset(200, 40), offset, 5000);
          for (
            var frame = 0;
            frame < 80 && media.checkpoint.memberKey != 'work-page:120:1';
            frame++
          ) {
            await tester.pump(const Duration(milliseconds: 16));
          }
          expect(pager.page, 1);
          expect(media.checkpoint.memberKey, 'work-page:120:1');
          expect(
            media.checkpoint.pages!.position.isScrollingNotifier.value,
            isTrue,
          );
          // Start the next fast fling before the preceding Page has settled.
          await tester.flingFrom(const Offset(200, 40), offset, 5000);
          await tester.pumpAndSettle();
          expect(pager.page, 1);
          expect(
            media.checkpoint.memberKey,
            backwards ? 'work-page:120:0' : 'work-page:120:2',
          );
          await fastSwipe();
          await tester.pumpAndSettle();
          expect(
            pager.page,
            backwards ? 0 : 2,
            reason: 'a real Page boundary still reaches its neighboring entry',
          );
          expect(tester.takeException(), isNull);
        } finally {
          if (!ready.isCompleted) ready.complete();
          await tester.pumpWidget(const SizedBox.shrink());
          harness.dispose();
          await tester.pump();
        }
      },
    );
  }

  testWidgets('a Work with a failed Page manifest remains escapable', (
    tester,
  ) async {
    _mobileViewport(tester);
    final access = ContentAccessContext.profile(
      config: _configs[2],
      authEpoch: 1,
      policyEpoch: 1,
    );
    final entry = GroupViewerEntry(
      summary: pixivWorkSummary(works.work(), access),
      occurrenceId: 'failed-work',
      source: ViewerSourceBinding(_configs[2]),
    );
    final harness = _Harness(
      posts: const [],
      initialIndex: 1,
      hideOverlay: true,
      loadMedia: false,
      entries: [
        PostViewerEntry(
          post: _posts[2],
          occurrenceId: 'before',
          source: ViewerSourceBinding(_configs[2]),
        ),
        entry,
        PostViewerEntry(
          post: _posts[2],
          occurrenceId: 'after',
          source: ViewerSourceBinding(_configs[2]),
        ),
      ],
      mediaCapability: BooruGroupCapability(
        engine: BooruType.pixiv,
        keyCodec: const BooruContentKeyCodec(BooruType.pixiv),
        presentation: const PixivWorkPresentation(),
        createSource: (_, actor) => PixivWorkSource(
          access: actor,
          fetchWork: (_) async =>
              throw StateError('fixture manifest unavailable'),
        ),
      ),
    );
    try {
      await tester.pumpWidget(harness.build());
      await tester.pumpAndSettle();
      final pager = _pageViewController(tester);
      expect(find.text('Page unavailable'), findsWidgets);
      await tester.flingFrom(
        const Offset(200, 40),
        const Offset(-260, 0),
        5000,
      );
      await tester.pumpAndSettle();
      expect(pager.page, 2);
      expect(tester.takeException(), isNull);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      harness.dispose();
      await tester.pump();
    }
  });

  for (final size in [
    const Size(400, 800),
    const Size(320, 640),
    const Size(844, 390),
  ]) {
    testWidgets(
      'each Work Page fills its own Details frame and travels full width at $size',
      (tester) async {
        _mobileViewport(tester, size: size);
        final access = ContentAccessContext.profile(
          config: _configs[2],
          authEpoch: 1,
          policyEpoch: 1,
        );
        final adapter = _PageImageAdapter();
        final harness = _Harness(
          posts: const [],
          entries: [
            GroupViewerEntry(
              summary: pixivWorkSummary(works.work(), access),
              occurrenceId: 'geometry',
              source: ViewerSourceBinding(_configs[2]),
            ),
          ],
          imageAdapter: adapter,
          imageCache: TestImageCache({}),
          reduceAnimations: false,
          mediaCapability: BooruGroupCapability(
            engine: BooruType.pixiv,
            keyCodec: const BooruContentKeyCodec(BooruType.pixiv),
            presentation: const PixivWorkPresentation(),
            createSource: (_, actor) => PixivWorkSource(
              access: actor,
              fetchWork: (_) async => works.work(),
            ),
          ),
        );
        try {
          await tester.pumpWidget(harness.build());
          await tester.pumpAndSettle();
          final pager = _pageViewController(tester);
          await pager.expandToSnapPoint();
          await tester.pumpAndSettle();
          Future<void> decoded(int page, Size expected) => tester.runAsync(
            () => pumpUntil(
              tester,
              () => tester
                  .widgetList<PostMedia<Post>>(find.byType(PostMedia<Post>))
                  .any(
                    (media) =>
                        media.post.id == 120000 + page &&
                        media.contentSize == expected,
                  ),
              reason: 'Page $page actual geometry',
            ),
          );
          await decoded(0, const Size(2, 8));
          final mediaFrame = find.byKey(const ValueKey(('viewer-media', 0)));
          final frame = tester.getRect(mediaFrame);
          final workPage = tester.widget<MediaGroupPage>(
            find.byType(MediaGroupPage),
          );
          expect(
            workPage.checkpoint.pages!.position.viewportDimension,
            closeTo(size.width, .01),
          );
          final drag = await tester.startGesture(frame.center);
          await drag.moveBy(const Offset(-24, 0));
          await drag.moveBy(Offset(-size.width * .2, 0));
          await tester.pump();
          final scroll = workPage.checkpoint.pages!.position;
          expect(
            scroll.pixels,
            greaterThan(size.width * .15),
            reason: 'the carousel uses unscaled full-width gesture coordinates',
          );
          await drag.up();
          await tester.pumpAndSettle();
          if (workPage.checkpoint.memberKey != 'work-page:120:1') {
            workPage.checkpoint.pages!.jumpToPage(1);
            await tester.pumpAndSettle();
          }
          await decoded(1, const Size(8, 8));
          final image = tester
              .widgetList<PostMedia<Post>>(find.byType(PostMedia<Post>))
              .firstWhere((media) => media.post.id == 120001);
          expect(
            image.contentSize,
            const Size(8, 8),
            reason: 'the cover metadata must not constrain a later Page',
          );
          final raw = find.descendant(
            of: find.byWidget(image),
            matching: find.byType(ExtendedRawImage),
          );
          await tester.runAsync(
            () => pumpUntil(
              tester,
              () => raw.evaluate().isNotEmpty,
              reason: 'square Page painted',
            ),
          );
          final rect = tester.getRect(raw.first);
          final hint = find.text('2 / 3');
          expect(hint, findsOneWidget);
          final label = find
              .ancestor(of: hint, matching: find.byType(AnimatedOpacity))
              .first;
          expect(tester.getBottomRight(label).dx, closeTo(frame.right - 8, 1));
          expect(tester.getBottomRight(label).dy, closeTo(frame.bottom - 8, 1));
          final expected = size.width < frame.height
              ? size.width
              : frame.height;
          expect(rect.width, closeTo(expected, 1));
          expect(rect.height, closeTo(expected, 1));
          expect(
            tester.getRect(mediaFrame),
            frame,
            reason: 'Page geometry never shrinks the carousel',
          );
          expect(tester.takeException(), isNull);
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          harness.dispose();
          await tester.pumpAndSettle();
        }
      },
    );
  }

  for (final (enabled, quality) in [
    (false, PostQuality.original),
    (true, PostQuality.high),
    (true, PostQuality.original),
  ]) {
    testWidgets(
      'Work preloads the configured rendition within the window ($quality, enabled=$enabled)',
      (tester) async {
        _mobileViewport(tester);
        final access = ContentAccessContext.profile(
          config: _configs[2],
          authEpoch: 1,
          policyEpoch: 1,
        );
        final fetched = <int>[];
        final adapter = _PageImageAdapter();
        final cache = TestImageCache({});
        final harness = _Harness(
          posts: const [],
          initialIndex: 2,
          loadMedia: enabled,
          entries: [
            for (var id = 120; id < 127; id++)
              GroupViewerEntry(
                summary: pixivWorkSummary(
                  works.work(id: id, pageCount: 5),
                  access,
                ),
                occurrenceId: id,
                source: ViewerSourceBinding(_configs[2]),
              ),
          ],
          imageAdapter: adapter,
          imageCache: cache,
          postQuality: quality,
          mediaCapability: BooruGroupCapability(
            engine: BooruType.pixiv,
            keyCodec: const BooruContentKeyCodec(BooruType.pixiv),
            presentation: const PixivWorkPresentation(),
            createSource: (_, actor) => PixivWorkSource(
              access: actor,
              fetchWork: (id) async {
                fetched.add(id);
                return works.work(id: id, pageCount: 5);
              },
            ),
          ),
        );
        try {
          await tester.pumpWidget(harness.build());
          await tester.pumpAndSettle();
          if (enabled) {
            String renditionPath(int work, int page) =>
                quality == PostQuality.original
                ? '/original/${work}_p$page.jpg'
                : '/media/${work * 1000 + page}';
            await tester.runAsync(
              () => pumpUntil(
                tester,
                () => [(121, 0), (123, 0), (122, 1), (122, 2)].every(
                  (page) => cache.bytes.keys.any(
                    (url) => url.endsWith(renditionPath(page.$1, page.$2)),
                  ),
                ),
                reason: 'adjacent Work covers and next two Page display renditions before navigation',
              ),
            );
            expect(fetched.toSet(), {121, 122, 123});
            expect(
              adapter.requests.any(
                (url) => url.endsWith(renditionPath(122, 3)),
              ),
              isFalse,
            );
            if (quality == PostQuality.original) {
              final work = tester
                  .widgetList<MediaGroupPage>(find.byType(MediaGroupPage))
                  .singleWhere((widget) => widget.index == 2);
              work.checkpoint.pages!.jumpToPage(1);
              await tester.runAsync(
                () => pumpUntil(
                  tester,
                  () => adapter.requests.any(
                    (url) => url.endsWith(renditionPath(122, 3)),
                  ),
                  reason: 'the inner lookahead advances after navigation',
                ),
              );
              expect(
                adapter.requests.where(
                  (url) => url.endsWith(renditionPath(122, 1)),
                ),
                hasLength(1),
              );
            } else {
              expect(
                adapter.requests.any((url) => url.contains('/original/')),
                isFalse,
              );
            }
          } else {
            expect(fetched.toSet(), {
              122,
            }, reason: 'only the foreground loads metadata');
            expect(adapter.requests, isEmpty);
          }
          expect(_pageViewController(tester).page, 2);
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          harness.dispose();
          await tester.pumpAndSettle();
        }
      },
    );
  }

  testWidgets(
    'Gallery preloads the next two pages and the next Gallery landing page',
    (tester) async {
      _mobileViewport(tester);
      final access = galleries.galleryAccess();
      final config = access.config!;
      final policy = galleries.galleryPolicy();
      final adapter = _PageImageAdapter();
      final cache = TestImageCache({});
      final entries = <GroupViewerEntry>[];
      final fixtures = <int, NhentaiGalleryDetails>{};
      for (final id in [101, 102]) {
        final mediaId = 7000 + id - 100;
        final gallery = fixtures[id] = NhentaiGalleryDetails.fromJson({
          ...galleries.galleryJson(),
          'id': id,
          'media_id': '$mediaId',
          'num_pages': 5,
          'thumbnail': {'path': 'galleries/$mediaId/thumb.webp'},
          'pages': [
            for (var page = 1; page <= 5; page++)
              {
                'number': page,
                'path': 'galleries/$mediaId/$page.webp',
                'width': 100,
                'height': 200,
              },
          ],
        });
        entries.add(
          GroupViewerEntry(
            summary: nhentaiGalleryDetails(gallery, access, policy).summary,
            occurrenceId: id,
            source: ViewerSourceBinding(config),
            initialMemberKey: id == 102 ? 'gallery-page:102:2' : null,
          ),
        );
      }
      final harness = _Harness(
        posts: const [],
        configurations: [config],
        entries: entries,
        imageAdapter: adapter,
        imageCache: cache,
        postQuality: PostQuality.original,
        overrides: [
          nhentaiAvailableProvider.overrideWithValue(true),
          nhentaiRelatedGalleriesProvider.overrideWith((ref, key) => const []),
        ],
        mediaCapability: BooruGroupCapability(
          engine: BooruType.nhentai,
          keyCodec: const BooruContentKeyCodec(BooruType.nhentai),
          presentation: const NhentaiGroupPresentation(),
          createSource: (_, actor) => NhentaiGallerySource(
            access: actor,
            fetchGallery: (id) async => fixtures[id]!,
            mediaPolicy: () async => policy,
          ),
        ),
      );
      const page2 = 'https://i1.nhentai.net/galleries/7001/2.webp';
      const page3 = 'https://i1.nhentai.net/galleries/7001/3.webp';
      const nextLanding = 'https://i1.nhentai.net/galleries/7002/2.webp';
      try {
        await tester.pumpWidget(harness.build());
        await tester.runAsync(
          () => pumpUntil(
            tester,
            () => cache.bytes.keys.toSet().containsAll([
              page2,
              page3,
              nextLanding,
            ]),
            reason: 'the configured Gallery pages are ready before moving',
          ),
        );
        expect(
          adapter.requests,
          isNot(contains('https://i1.nhentai.net/galleries/7001/4.webp')),
        );
        expect(
          adapter.requests,
          isNot(contains('https://i1.nhentai.net/galleries/7002/1.webp')),
        );
        final pager = _pageViewController(tester);
        expect(pager.page, 0);
        pager.jumpToPage(1);
        await tester.pumpAndSettle();
        expect(pager.page, 1);
        final gallery = tester
            .widgetList<MediaGroupPage>(find.byType(MediaGroupPage))
            .singleWhere((widget) => widget.index == 1);
        expect(gallery.checkpoint.pages!.page, 1);
        expect(
          adapter.requests.where((url) => url == nextLanding),
          hasLength(1),
        );
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        harness.dispose();
      }
    },
  );

  testWidgets(
    'Danbooru Related preloads Original within Single before navigation',
    (tester) async {
      _mobileViewport(tester);
      final adapter = _PageImageAdapter();
      final fixture = _relatedReadingFixture(
        imageAdapter: adapter,
        postQuality: PostQuality.original,
      );
      final harness = fixture.harness;
      try {
        await tester.pumpWidget(harness.build());
        await tester.runAsync(
          () => pumpUntil(
            tester,
            () => adapter.requests.any((url) => url.endsWith('/original-2')),
            reason: 'the next Related member requests Original in Single',
          ),
        );
        final group = tester.widget<MediaGroupPage>(
          find.byType(MediaGroupPage),
        );
        expect(group.checkpoint.pages!.page, 0);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        harness.dispose();
      }
    },
  );

  testWidgets(
    'uncropped Work preview survives metadata handoff and never displays the square thumbnail',
    (tester) async {
      _mobileViewport(tester);
      final access = ContentAccessContext.profile(
        config: _configs[2],
        authEpoch: 1,
        policyEpoch: 1,
      );
      final gate = Completer<void>();
      const square = 'https://i.pximg.net/thumb/120_p0.jpg';
      const preview = 'https://i.pximg.net/large/120_p0.jpg';
      final adapter = ControlledImageAdapter();
      final harness = _Harness(
        posts: const [],
        initialThumbnailUrl: square,
        entries: [
          GroupViewerEntry(
            summary: pixivWorkSummary(works.work(), access),
            occurrenceId: 'pending-cover',
            source: ViewerSourceBinding(_configs[2]),
          ),
        ],
        imageAdapter: adapter,
        imageCache: TestImageCache({square: lowerPng, preview: portraitPng}),
        mediaCapability: BooruGroupCapability(
          engine: BooruType.pixiv,
          keyCodec: const BooruContentKeyCodec(BooruType.pixiv),
          presentation: const PixivWorkPresentation(),
          createSource: (_, actor) => PixivWorkSource(
            access: actor,
            fetchWork: (_) async {
              await gate.future;
              return works.work();
            },
          ),
        ),
      );
      try {
        await tester.pumpWidget(harness.build());
        await tester.runAsync(
          () => pumpUntil(
            tester,
            () => tester
                .widgetList<ExtendedRawImage>(find.byType(ExtendedRawImage))
                .any(
                  (image) =>
                      image.image?.width == 2 && image.image?.height == 8,
                ),
            reason: 'full-aspect preview before metadata',
          ),
        );
        expect(gate.isCompleted, isFalse);
        expect(find.byType(PostMedia<Post>), findsNothing);
        gate.complete();
        await tester.pumpAndSettle();
        final media = tester.widget<PostMedia<Post>>(
          find.byType(PostMedia<Post>).first,
        );
        expect(media.placeholderMediaBuilder?.call(media.post).url, preview);
        await tester.runAsync(
          () => pumpUntil(
            tester,
            () =>
                media.imageController?.imageInfo.value?.image.width == 2 &&
                media.imageController?.imageInfo.value?.image.height == 8,
            reason: 'same uncropped preview in the real Page while target remains pending',
          ),
        );
        expect(
          adapter.requests.any((request) => request.uri.toString() == square),
          isFalse,
        );
        expect(tester.takeException(), isNull);
      } finally {
        if (!gate.isCompleted) gate.complete();
        await tester.pumpWidget(const SizedBox.shrink());
        harness.dispose();
        await tester.pumpAndSettle();
      }
    },
  );

  for (final (size, direction) in [
    (const Size(400, 800), TextDirection.ltr),
    (const Size(844, 390), TextDirection.ltr),
    (const Size(400, 800), TextDirection.rtl),
  ]) {
    testWidgets(
      'Work media frame routes black margins to Pages and crosses entry boundaries at $size, $direction',
      (tester) async {
        _mobileViewport(tester, size: size);
        final access = ContentAccessContext.profile(
          config: _configs[2],
          authEpoch: 1,
          policyEpoch: 1,
        );
        final entries = <ViewerEntry>[
          PostViewerEntry(
            post: _posts[2],
            occurrenceId: 'before',
            source: ViewerSourceBinding(_configs[2]),
          ),
          for (final id in [120, 121])
            GroupViewerEntry(
              summary: pixivWorkSummary(
                works.work(id: id, pageCount: id == 121 ? 1 : 3),
                access,
              ),
              occurrenceId: 'work:$id',
              source: ViewerSourceBinding(_configs[2]),
            ),
          PostViewerEntry(
            post: _posts[2],
            occurrenceId: 'after',
            source: ViewerSourceBinding(_configs[2]),
          ),
        ];
        final harness = _Harness(
          posts: const [],
          entries: entries,
          initialIndex: 1,
          direction: direction,
          hideOverlay: true,
          reduceAnimations: false,
          mediaCapability: BooruGroupCapability(
            engine: BooruType.pixiv,
            keyCodec: const BooruContentKeyCodec(BooruType.pixiv),
            presentation: const PixivWorkPresentation(),
            createSource: (_, actor) => PixivWorkSource(
              access: actor,
              fetchWork: (id) async =>
                  works.work(id: id, pageCount: id == 121 ? 1 : 3),
            ),
          ),
        );
        try {
          await tester.pumpWidget(harness.build());
          await tester.pumpAndSettle();
          final pager = _pageViewController(tester);
          final previousSign = direction == TextDirection.ltr ? 1.0 : -1.0;
          Future<void> swipe(bool next) async {
            await tester.dragFrom(
              Offset(size.width * .5, 40),
              Offset(
                (next ? -previousSign : previousSign) * size.width * .7,
                0,
              ),
            );
            await tester.pumpAndSettle();
          }

          String? page(int id) => tester
              .widgetList<MediaGroupPage>(find.byType(MediaGroupPage))
              .firstWhere((widget) => widget.entry.occurrenceId == 'work:$id')
              .checkpoint
              .memberKey;
          // Include the return from Details, where media has a smaller frame.
          await pager.expandToSnapPoint();
          await tester.pumpAndSettle();
          final detailsFrame = tester.getRect(
            find.byKey(const ValueKey(('viewer-media', 1))),
          );
          await tester.dragFrom(
            Offset(8, detailsFrame.center.dy),
            Offset(-previousSign * size.width * .7, 0),
          );
          await tester.pumpAndSettle();
          expect(
            pager.page,
            1,
            reason: 'Details letterboxing belongs to the media Page pager',
          );
          expect(page(120), 'work-page:120:1');
          await tester.dragFrom(
            Offset(8, detailsFrame.center.dy),
            Offset(previousSign * size.width * .7, 0),
          );
          await tester.pumpAndSettle();
          expect(pager.page, 1);
          expect(page(120), 'work-page:120:0');
          await pager.resetSheet();
          await tester.pumpAndSettle();
          await swipe(true);
          expect(pager.page, 1);
          expect(page(120), 'work-page:120:1');
          await swipe(false);
          expect(pager.page, 1);
          expect(page(120), 'work-page:120:0');
          final boundary = await tester.startGesture(
            Offset(size.width * .4, 40),
          );
          await boundary.moveBy(Offset(previousSign * 30, 0));
          await boundary.moveBy(Offset(previousSign * size.width * .25, 0));
          await tester.pump();
          expect(
            pager.precisePage.value,
            inExclusiveRange(0, 1),
            reason: 'the outer entry follows the finger at a Work boundary',
          );
          await boundary.moveBy(Offset(previousSign * size.width * .4, 0));
          await boundary.up();
          await tester.pumpAndSettle();
          expect(
            pager.page,
            0,
            reason: 'outward swipe on the first Page reaches the previous Post',
          );
          await swipe(false);
          expect(
            pager.page,
            0,
            reason: 'the first entry has no previous neighbor',
          );
          await swipe(true);
          expect(pager.page, 1);
          await swipe(true);
          await swipe(true);
          expect(
            pager.page,
            1,
            reason: 'arriving at the last Page does not skip a Work in the same gesture',
          );
          expect(page(120), 'work-page:120:2');
          await swipe(true);
          expect(
            pager.page,
            2,
            reason: 'a fresh outward swipe reaches the next Work',
          );
          await swipe(true);
          expect(
            pager.page,
            3,
            reason: 'a single-image Work passes through to the following Post',
          );
          await swipe(true);
          expect(pager.page, 3, reason: 'the last entry has no next neighbor');
          await swipe(false);
          expect(pager.page, 2);
          await swipe(false);
          expect(pager.page, 1);
          expect(page(120), 'work-page:120:2');
          await swipe(false);
          expect(pager.page, 1);
          expect(page(120), 'work-page:120:1');
          if (size.width == 400 && direction == TextDirection.ltr) {
            await tester.runAsync(
              () => pumpUntil(
                tester,
                () => tester
                    .widgetList<PostMedia<Post>>(find.byType(PostMedia<Post>))
                    .any(
                      (media) =>
                          media.post.booruData is PixivPostData &&
                          (media.post.booruData as PixivPostData).pageIndex ==
                              1 &&
                          media.imageController?.loadState.value ==
                              LoadState.completed,
                    ),
                reason: 'decoded current Work Page before pinch',
              ),
            );
            final upper = await tester.startGesture(
              const Offset(200, 300),
              pointer: 21,
            );
            final lower = await tester.startGesture(
              const Offset(200, 500),
              pointer: 22,
            );
            await upper.moveBy(const Offset(0, -60));
            await lower.moveBy(const Offset(0, 60));
            await tester.pump();
            await upper.moveBy(const Offset(0, -40));
            await lower.moveBy(const Offset(0, 40));
            await upper.up();
            await lower.up();
            await tester.pumpAndSettle();
            expect(pager.zoom.value, isTrue);
            expect(pager.page, 1);
            expect(page(120), 'work-page:120:1');
            expect(pager.isExpanded, isFalse);
            final pinchTop = await tester.startGesture(
              const Offset(200, 250),
              pointer: 23,
            );
            final pinchBottom = await tester.startGesture(
              const Offset(200, 550),
              pointer: 24,
            );
            await pinchTop.moveBy(const Offset(0, 100));
            await pinchBottom.moveBy(const Offset(0, -100));
            await tester.pump();
            await pinchTop.up();
            await pinchBottom.up();
            await tester.pumpAndSettle();
            expect(pager.zoom.value, isFalse);
            expect(pager.overlay.value, isFalse);
            final held = await tester.startGesture(
              const Offset(200, 40),
              pointer: 25,
            );
            await held.moveBy(const Offset(-30, 0));
            await held.moveBy(const Offset(-60, 0));
            await tester.pump();
            final interrupt = await tester.startGesture(
              const Offset(200, 300),
              pointer: 26,
            );
            await interrupt.up();
            await held.up();
            await tester.pumpAndSettle();
            expect(pager.page, 1);
            expect(
              page(120),
              'work-page:120:1',
              reason: 'multi-touch cancels a partially dragged Page',
            );
          }
          expect(tester.takeException(), isNull);
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          harness.dispose();
          await tester.pump();
        }
      },
    );
  }

  VisibilityDetectorController.instance.updateInterval = Duration.zero;
  testWidgets(
    'live entries append a Post to a group-only viewer without replacing its pager',
    (tester) async {
      _mobileViewport(tester);
      final changes = ChangeNotifier();
      addTearDown(changes.dispose);
      final entries = <ViewerEntry>[
        _groupEntry('group', 10, BookmarkedPoolCategory.series),
      ];
      final harness = _Harness(
        posts: const [],
        entries: entries,
        repository: const _GalleryRepository(),
        entrySource: ViewerEntryLiveSource(
          changes: changes,
          entries: () => entries,
          pagination: PostDetailsLiveSource(
            changes: changes,
            posts: () => const [],
            hasMore: () => false,
            loading: () => false,
            failed: () => false,
            fetchMore: () async {},
          ),
        ),
      );
      _disposeAfterUnmount(tester, harness.dispose);
      await tester.pumpWidget(harness.build());
      await tester.pumpAndSettle();
      final pager = _pageViewController(tester);
      final state = tester.state(find.byType(PostDetailsPageView));
      entries.add(PostViewerEntry(post: _posts.first, occurrenceId: 'post'));
      changes.notifyListeners();
      await tester.pumpAndSettle();
      expect(_pageViewController(tester), same(pager));
      expect(tester.state(find.byType(PostDetailsPageView)), same(state));
      expect(pager.totalPage, 2);
      expect(pager.page, 0);
      pager.jumpToPage(1);
      await tester.pumpAndSettle();
      expect(_detailsController(tester).postAtPage(1), _posts.first);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('slideshow stops before advancing from a Post into a group', (
    tester,
  ) async {
    _mobileViewport(tester);
    final harness = _Harness(
      entries: [
        PostViewerEntry(post: _posts.first, occurrenceId: 'post'),
        _groupEntry('group', 10, BookmarkedPoolCategory.series),
      ],
      repository: const _GalleryRepository(),
    );
    _disposeAfterUnmount(tester, harness.dispose);
    await tester.pumpWidget(harness.build());
    await tester.pumpAndSettle();
    final pager = _pageViewController(tester);
    await pager.startSlideshow();
    await tester.pump(pager.slideshowOptions.duration);
    await tester.pumpAndSettle();
    expect(pager.slideshowController.state.value.isPaused, isTrue);
    expect(pager.page, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'mixed entries keep one pager through Post, Series, Post, Collection, Post',
    (tester) async {
      VisibilityDetectorController.instance.updateInterval = Duration.zero;
      _mobileViewport(tester);
      final entries = <ViewerEntry>[
        PostViewerEntry(post: _posts[0], occurrenceId: 'a'),
        _groupEntry('b', 10, BookmarkedPoolCategory.series),
        PostViewerEntry(post: _posts[1], occurrenceId: 'c'),
        _groupEntry('d', 20, BookmarkedPoolCategory.collection),
        PostViewerEntry(post: _posts[0], occurrenceId: 'e'),
      ];
      final harness = _Harness(
        entries: entries,
        repository: const _GalleryRepository(),
      );
      _disposeAfterUnmount(tester, harness.dispose);
      await tester.pumpWidget(harness.build());
      await tester.pumpAndSettle();
      final pager = _pageViewController(tester);
      final controller = _detailsController(tester);
      final pagerState = tester.state(find.byType(PostDetailsPageView));
      for (var i = 1; i < entries.length; i++) {
        await tester.drag(find.byType(PageView).first, const Offset(-300, 0));
        await tester.pumpAndSettle();
        expect(pager.page, i);
        expect(_pageViewController(tester), same(pager));
        expect(
          tester.state(find.byType(PostDetailsPageView)),
          same(pagerState),
        );
        expect(_detailsController(tester), same(controller));
        if (entries[i] is GroupViewerEntry) {
          expect(
            find.text('gallery-${entries[i].occurrenceId}'),
            findsOneWidget,
          );
          expect(find.byType(PostDetailsFullInfoSheet), findsNothing);
          expect(
            InheritedPost.maybeOf(
              tester.element(find.text('gallery-${entries[i].occurrenceId}')),
            ),
            isNull,
          );
          final before = pager.page;
          await tester.drag(
            find.text('gallery-${entries[i].occurrenceId}'),
            const Offset(0, -250),
          );
          await tester.pumpAndSettle();
          expect(pager.page, before);
        } else {
          expect(
            controller.postAtPage(i),
            (entries[i] as PostViewerEntry).post,
          );
        }
      }
      await tester.drag(find.byType(PageView).first, const Offset(300, 0));
      await tester.pumpAndSettle();
      expect(pager.page, 3);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'a group-only sequence starts directly on a repeated Pool without a Post controller',
    (tester) async {
      _mobileViewport(tester);
      final harness = _Harness(
        posts: const [],
        initialIndex: 1,
        hideOverlay: true,
        reduceAnimations: false,
        entries: [
          _groupEntry('first', 10, BookmarkedPoolCategory.series),
          _groupEntry('second', 10, BookmarkedPoolCategory.series),
        ],
        repository: const _GalleryRepository(),
      );
      _disposeAfterUnmount(tester, harness.dispose);
      await tester.pumpWidget(harness.build());
      await tester.pumpAndSettle();
      expect(find.text('gallery-second'), findsOneWidget);
      expect(_pageViewController(tester).overlay.value, isFalse);
      // Gallery navigation remains available independently of Post overlay
      // state, including delayed media/route transitions and the O shortcut.
      _pageViewController(tester).hideOverlay();
      await tester.pumpAndSettle();
      expect(
        find.byIcon(Symbols.arrow_back_ios_new).hitTestable(),
        findsOneWidget,
      );
      expect(find.byType(PostDetailsItem<Post>), findsNothing);
      final context = tester.element(find.text('gallery-second'));
      expect(PostDetails.maybeOf<Post>(context), isNull);
      expect(InheritedPost.maybeOf(context), isNull);
      await tester.drag(find.byType(PageView).first, const Offset(700, 0));
      await tester.pumpAndSettle();
      expect(_pageViewController(tester).page, 0);
      expect(_pageViewController(tester).overlay.value, isFalse);
      expect(
        find.byIcon(Symbols.arrow_back_ios_new).hitTestable(),
        findsOneWidget,
      );
      expect(find.text('gallery-first'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  for (final success in [false, true]) {
    testWidgets(
      'mixed viewer retains pixels and matrix through ${success ? 'successful' : 'failed'} decoded upgrade',
      (tester) async {
        VisibilityDetectorController.instance.updateInterval = Duration.zero;
        _mobileViewport(tester, size: const Size(800, 1200));
        final adapter = ControlledImageAdapter();
        final harness = _Harness(
          imageAdapter: adapter,
          imageCache: TestImageCache({'thumbnail-1': lowerPng}),
          initialThumbnailUrl: 'thumbnail-1',
        );
        _disposeAfterUnmount(tester, harness.dispose);
        await tester.pumpWidget(harness.build());
        await decodePump(tester);
        final media = tester
            .widgetList<PostMedia<Post>>(find.byType(PostMedia<Post>))
            .firstWhere(
              (media) => media.config.url == 'https://danbooru.example',
            );
        final imageController = media.imageController!;
        expect(await paintedPixel(tester), [255, 0, 0, 255]);
        expect(
          imageController.imageInfo.value?.image.width,
          2,
          reason: 'controller must describe the visible decoded lower image',
        );
        final details = _detailsController(tester);
        final pages = _pageViewController(tester);
        final transform = tester
            .widget<PostViewerTransformationScope>(
              find.byType(PostViewerTransformationScope),
            )
            .controller
            .transformationController;
        transform.value = Matrix4.diagonal3Values(2, 2, 1)
          ..setTranslationRaw(-400, -300, 0);
        await tester.pump();
        final matrix = transform.value.storage.toList();
        final lower = find.descendant(
          of: find.byType(RawPostDetailsImage<Post>).first,
          matching: find.byType(ExtendedRawImage),
        );
        final bounds = tester.getSize(lower.first);
        final target = adapter.pending.keys.singleWhere(
          (url) => url.contains('danbooru.example/media/1'),
        );
        adapter.complete(
          target,
          success ? targetPng : Uint8List.fromList([1, 2, 3]),
        );
        await decodePump(tester);
        expect(transform.value.storage, matrix);
        expect(_detailsController(tester), same(details));
        expect(_pageViewController(tester), same(pages));
        expect(pages.page, 0);
        final currentMedia = tester
            .widgetList<PostMedia<Post>>(find.byType(PostMedia<Post>))
            .firstWhere(
              (media) => media.config.url == 'https://danbooru.example',
            );
        expect(currentMedia.imageController, same(imageController));
        expect(imageController.imageInfo.value!.image.width, success ? 8 : 2);
        expect(
          await paintedPixel(tester),
          success ? [0, 0, 255, 255] : [255, 0, 0, 255],
        );
        expect(tester.getSize(lower.first), bounds);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  testWidgets(
    'decoded replacement cancels a held edge drag without cancelling a new drag',
    (tester) async {
      VisibilityDetectorController.instance.updateInterval = Duration.zero;
      _mobileViewport(tester, size: const Size(800, 1200));
      final adapter = _ReplayableImageAdapter();
      final harness = _Harness(
        imageAdapter: adapter,
        imageCache: TestImageCache({'thumbnail-1': lowerPng}),
      );
      _disposeAfterUnmount(tester, harness.dispose);
      await tester.pumpWidget(harness.build());
      await decodePump(tester);
      final pages = _pageViewController(tester);
      final transform = tester
          .widget<PostViewerTransformationScope>(
            find.byType(PostViewerTransformationScope),
          )
          .controller
          .transformationController;
      transform.value = Matrix4.diagonal3Values(2, 2, 1)
        ..setTranslationRaw(-800, -400, 0);
      await tester.pump();
      final held = await tester.startGesture(const Offset(400, 550));
      await held.moveBy(const Offset(-170, 0));
      final target = adapter.pending.keys.singleWhere(
        (url) => url.contains('danbooru.example/media/1'),
      );
      adapter.complete(target, targetPng);
      await decodePump(tester);
      await held.up();
      await tester.pumpAndSettle();
      expect(
        pages.page,
        0,
        reason: 'completion while a finger is held must cancel that navigation drag',
      );
      await _swipeOutwardAtRightEdge(tester);
      expect(pages.page, 1);
      await tester.pumpWidget(const SizedBox());
      final pendingRequests = adapter.requests
          .where(
            (request) => !adapter.pending[request.uri.toString()]!.isCompleted,
          )
          .toList();
      expect(pendingRequests, isNotEmpty);
      expect(
        pendingRequests.every(
          (request) => request.cancelToken?.isCancelled ?? false,
        ),
        isTrue,
      );
      // Drain the cancellation callbacks after unmount, in both callback zones.
      await decodePump(tester);
    },
  );

  testWidgets(
    'duplicate post IDs keep pending decoded media within their origin page',
    (tester) async {
      VisibilityDetectorController.instance.updateInterval = Duration.zero;
      _mobileViewport(tester);
      final adapter = ControlledImageAdapter();
      final harness = _Harness(
        posts: _posts.take(2).toList(),
        thumbnailQuality: ImageQuality.low,
        imageAdapter: adapter,
        imageCache: TestImageCache({'thumbnail-1': lowerPng}),
      );
      _disposeAfterUnmount(tester, harness.dispose);
      await tester.pumpWidget(harness.build());
      await decodePump(tester);
      final firstTarget = adapter.pending.keys.singleWhere(
        (url) => url.contains('danbooru.example/media/1'),
      );
      _pageViewController(tester).jumpToPage(1);
      await tester.pumpAndSettle();
      await decodePump(tester);
      final current = _detailsController(tester).currentPost.value;
      expect(current.id, 1);
      expect(current.origin.sourceHost, 'e621.example');
      final secondTarget = adapter.pending.keys.singleWhere(
        (url) => url.contains('e621.example/media/1'),
      );
      adapter.complete(firstTarget, originalPng);
      await decodePump(tester);
      final visibleMedia = tester
          .widgetList<PostMedia<Post>>(find.byType(PostMedia<Post>))
          .singleWhere((media) => media.post == current);
      expect(visibleMedia.imageController!.imageInfo.value!.image.width, 2);
      adapter.complete(secondTarget, targetPng);
      await decodePump(tester);
      expect(visibleMedia.imageController!.imageInfo.value!.image.width, 8);
      expect(_pageViewController(tester).page, 1);
      expect(_detailsController(tester).currentPost.value, current);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'sample-to-Original with different representation ratios keeps post geometry and viewer bounds',
    (tester) async {
      VisibilityDetectorController.instance.updateInterval = Duration.zero;
      _mobileViewport(tester, size: const Size(800, 1200));
      final adapter = ControlledImageAdapter();
      final post = _post(
        id: 1,
        booruType: BooruType.danbooru,
        host: 'https://danbooru.example',
        data: _posts.first.booruData,
        height: 400,
      );
      final harness = _Harness(
        posts: [post],
        loadOriginalOnZoom: true,
        imageAdapter: adapter,
        imageCache: TestImageCache({'thumbnail-1': lowerPng}),
      );
      _disposeAfterUnmount(tester, harness.dispose);
      await tester.pumpWidget(harness.build());
      await decodePump(tester);
      adapter.complete(
        adapter.pending.keys.singleWhere((url) => url.contains('/media/1')),
        targetPng,
      );
      await decodePump(tester);
      final bounds = tester.getSize(
        find.byType(RawPostDetailsImage<Post>).first,
      );
      final media = tester.widget<PostMedia<Post>>(
        find.byType(PostMedia<Post>).first,
      );
      final controller = media.imageController!;
      final contentSize = tester
          .widget<InteractiveViewerExtended>(
            find.byType(InteractiveViewerExtended).first,
          )
          .contentSize;
      final first = await tester.startGesture(
        const Offset(300, 550),
        pointer: 21,
      );
      final second = await tester.startGesture(
        const Offset(500, 550),
        pointer: 22,
      );
      await tester.pump();
      await first.moveTo(const Offset(180, 550));
      await second.moveTo(const Offset(620, 550));
      await tester.pump();
      await first.up();
      await second.up();
      await decodePump(tester);
      expect(
        _zoomAction('Next Page'),
        findsNothing,
        reason: 'the cropped sample does not prove full-image edges',
      );
      final transform = tester
          .widget<PostViewerTransformationScope>(
            find.byType(PostViewerTransformationScope),
          )
          .controller
          .transformationController;
      final matrix = transform.value.storage.toList();
      adapter.complete(
        adapter.pending.keys.singleWhere((url) => url.endsWith('/original-1')),
        portraitPng,
      );
      await decodePump(tester);
      expect(
        tester.getSize(find.byType(RawPostDetailsImage<Post>).first),
        bounds,
      );
      expect(
        tester
            .widget<InteractiveViewerExtended>(
              find.byType(InteractiveViewerExtended).first,
            )
            .contentSize,
        contentSize,
      );
      expect(
        tester
            .widget<PostMedia<Post>>(find.byType(PostMedia<Post>).first)
            .imageController,
        same(controller),
      );
      expect(transform.value.storage, matrix);
      expect(await paintedPixel(tester), [0, 255, 0, 255]);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('missing post geometry follows decoded representation changes', (
    tester,
  ) async {
    VisibilityDetectorController.instance.updateInterval = Duration.zero;
    _mobileViewport(tester, size: const Size(800, 1200));
    final adapter = ControlledImageAdapter();
    final post = _post(
      id: 1,
      booruType: BooruType.danbooru,
      host: 'https://danbooru.example',
      data: _posts.first.booruData,
      height: 0,
    );
    final harness = _Harness(
      posts: [post],
      imageAdapter: adapter,
      imageCache: TestImageCache({'thumbnail-1': lowerPng}),
    );
    _disposeAfterUnmount(tester, harness.dispose);
    await tester.pumpWidget(harness.build());
    await tester.runAsync(
      () => pumpUntil(
        tester,
        () => adapter.pending.keys.any((url) => url.contains('/media/1')),
        reason: 'sample request',
      ),
    );
    adapter.complete(
      adapter.pending.keys.singleWhere((url) => url.contains('/media/1')),
      targetPng,
    );
    await tester.runAsync(() => waitForPixel(tester, [0, 0, 255, 255]));
    await tester.pump();
    Size? geometry() => tester
        .widget<InteractiveViewerExtended>(
          find.byType(InteractiveViewerExtended).first,
        )
        .contentSize;
    expect(geometry(), const Size(8, 8));

    _detailsController(tester).loadOriginalImage(post);
    await tester.runAsync(
      () => pumpUntil(
        tester,
        () => adapter.pending.keys.any((url) => url.endsWith('/original-1')),
        reason: 'original request',
      ),
    );
    adapter.complete(
      adapter.pending.keys.singleWhere((url) => url.endsWith('/original-1')),
      portraitPng,
    );
    await tester.runAsync(() => waitForPixel(tester, [0, 255, 0, 255]));
    await tester.pump();
    expect(geometry(), const Size(2, 8));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('representation metadata cannot resize known post content', (
    tester,
  ) async {
    final post = _post(
      id: 1,
      booruType: BooruType.danbooru,
      host: 'https://danbooru.example',
      data: _posts.first.booruData,
      height: 400,
    );
    final harness = _Harness(
      imageCache: TestImageCache({
        'thumbnail-1': lowerPng,
        'sample-1': targetPng,
        'original-1': portraitPng,
      }),
    );
    _disposeAfterUnmount(tester, harness.dispose);
    final controller = ExtendedImageController();
    addTearDown(controller.dispose);
    Widget build(bool original) => UncontrolledProviderScope(
      container: harness.container,
      child: testApp(
        Center(
          child: PostDetailsImage<Post>(
            config: _configs.first.auth,
            post: post,
            imageController: controller,
            placeholderMediaBuilder: null,
            imageUrlBuilder: (_) => original ? 'original-1' : 'sample-1',
            mediaAspectRatioBuilder: (_) => original ? 0.25 : 1,
          ),
        ),
      ),
    );
    await tester.pumpWidget(build(false));
    await decodePump(tester);
    final bounds = tester.getSize(find.byType(PostDetailsImage<Post>));
    expect(controller.imageInfo.value!.image.width, 8);
    await tester.pumpWidget(build(true));
    await decodePump(tester);
    expect(tester.getSize(find.byType(PostDetailsImage<Post>)), bounds);
    expect(controller.imageInfo.value!.image.height, 8);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'AutoComic keeps a cropped decoded preview visible and preserves its matrix on completion',
    (tester) async {
      VisibilityDetectorController.instance.updateInterval = Duration.zero;
      _mobileViewport(tester);
      final adapter = ControlledImageAdapter();
      final post = _post(
        id: 1,
        booruType: BooruType.danbooru,
        host: 'https://danbooru.example',
        data: _posts.first.booruData,
        height: 600,
      );
      final harness = _Harness(
        thumbnailQuality: ImageQuality.low,
        posts: [post],
        imageAdapter: adapter,
        imageCache: TestImageCache({'thumbnail-1': lowerPng}),
      );
      _disposeAfterUnmount(tester, harness.dispose);
      final boundaryKey = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(key: boundaryKey, child: harness.build()),
      );
      await decodePump(tester);
      final transform = tester
          .widget<PostViewerTransformationScope>(
            find.byType(PostViewerTransformationScope),
          )
          .controller
          .transformationController;
      final matrix = transform.value.storage.toList();
      expect(_pageViewController(tester).zoom.value, isTrue);
      final boundary =
          boundaryKey.currentContext!.findRenderObject()!
              as RenderRepaintBoundary;
      final screenshot = await tester.runAsync(() => boundary.toImage());
      final bytes = await tester.runAsync(
        () => screenshot!.toByteData(),
      );
      final offset = (250 * screenshot!.width + 200) * 4;
      expect(
        bytes!.buffer.asUint8List().sublist(offset, offset + 4),
        [255, 0, 0, 255],
        reason: 'the available preview must paint inside the actual AutoComic viewport',
      );
      screenshot.dispose();
      expect(_zoomAction('Next Page'), findsNothing);
      adapter.complete(
        adapter.pending.keys.singleWhere((url) => url.contains('/media/1')),
        comicPng,
      );
      await decodePump(tester);
      expect(
        transform.value.storage,
        matrix,
        reason: 'the first full-compatible frame must not reapply AutoComic',
      );
      expect(await paintedPixel(tester), [0, 0, 255, 255]);
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpWidget(const SizedBox());
    },
  );

  for (final success in [false, true]) {
    testWidgets(
      'original-on-zoom ${success ? 'success' : 'failure'} preserves the decoded sample and matrix',
      (tester) async {
        VisibilityDetectorController.instance.updateInterval = Duration.zero;
        _mobileViewport(tester, size: const Size(800, 1200));
        final adapter = ControlledImageAdapter();
        final harness = _Harness(
          loadOriginalOnZoom: true,
          imageAdapter: adapter,
          imageCache: TestImageCache({'thumbnail-1': lowerPng}),
        );
        _disposeAfterUnmount(tester, harness.dispose);
        await tester.pumpWidget(harness.build());
        await decodePump(tester);
        adapter.complete(
          adapter.pending.keys.singleWhere(
            (url) => url.contains('danbooru.example/media/1'),
          ),
          targetPng,
        );
        await decodePump(tester);
        final media = tester
            .widgetList<PostMedia<Post>>(find.byType(PostMedia<Post>))
            .first;
        final imageController = media.imageController!;
        final transform = tester
            .widget<PostViewerTransformationScope>(
              find.byType(PostViewerTransformationScope),
            )
            .controller
            .transformationController;
        final firstFinger = await tester.startGesture(
          const Offset(300, 550),
          pointer: 21,
        );
        final secondFinger = await tester.startGesture(
          const Offset(500, 550),
          pointer: 22,
        );
        await tester.pump();
        await firstFinger.moveTo(const Offset(180, 550));
        await secondFinger.moveTo(const Offset(620, 550));
        await tester.pump();
        await firstFinger.up();
        await secondFinger.up();
        await decodePump(tester);
        transform.value = Matrix4.diagonal3Values(2, 2, 1)
          ..setTranslationRaw(-400, -400, 0);
        await decodePump(tester);
        final matrix = transform.value.storage.toList();
        expect(imageController.imageInfo.value!.image.width, 8);
        expect(await paintedPixel(tester), [0, 0, 255, 255]);
        final original = adapter.pending.keys.singleWhere(
          (url) => url.endsWith('/original-1'),
        );
        adapter.complete(
          original,
          success ? originalPng : Uint8List(0),
          status: success ? 200 : 404,
        );
        await decodePump(tester);
        expect(transform.value.storage, matrix);
        expect(_pageViewController(tester).page, 0);
        expect(imageController.imageInfo.value!.image.width, success ? 16 : 8);
        expect(
          await paintedPixel(tester),
          success ? [0, 255, 0, 255] : [0, 0, 255, 255],
        );
        await tester.pumpWidget(const SizedBox());
      },
    );
  }
  testWidgets('zoom is inert when Original is the default quality', (
    tester,
  ) async {
    VisibilityDetectorController.instance.updateInterval = Duration.zero;
    _mobileViewport(tester, size: const Size(800, 1200));
    final adapter = ControlledImageAdapter();
    final harness = _Harness(
      posts: [_posts.first],
      loadOriginalOnZoom: true,
      postQuality: PostQuality.original,
      imageAdapter: adapter,
      imageCache: TestImageCache({
        'thumbnail-1': lowerPng,
        'sample-1': targetPng,
      }),
    );
    _disposeAfterUnmount(tester, harness.dispose);
    await tester.pumpWidget(harness.build());
    await tester.runAsync(
      () => pumpUntil(
        tester,
        () => adapter.pending.keys.any((url) => url.endsWith('/original-1')),
        reason: 'default Original request',
      ),
    );
    final original = adapter.pending.keys.singleWhere(
      (url) => url.endsWith('/original-1'),
    );
    adapter.complete(original, originalPng);
    await tester.runAsync(() => waitForPixel(tester, [0, 255, 0, 255]));
    final details = _detailsController(tester);
    expect(details.originalImagePostKeys.value, isEmpty);
    final first = await tester.startGesture(
      const Offset(300, 550),
      pointer: 21,
    );
    final second = await tester.startGesture(
      const Offset(500, 550),
      pointer: 22,
    );
    await tester.pump();
    await first.moveTo(const Offset(180, 550));
    await second.moveTo(const Offset(620, 550));
    await tester.pump();
    await first.up();
    await second.up();
    await tester.pumpAndSettle();
    expect(_pageViewController(tester).zoom.value, isTrue);
    expect(details.originalImagePostKeys.value, isEmpty);
    expect(
      adapter.requests.where((r) => r.uri.toString() == original),
      hasLength(1),
    );
    expect(await paintedPixel(tester), [0, 255, 0, 255]);
    await tester.pumpWidget(const SizedBox());
  });

  for (final placeholder in ['blocked', 'empty URL']) {
    testWidgets('$placeholder media cannot edge-navigate while zoomed', (
      tester,
    ) async {
      VisibilityDetectorController.instance.updateInterval = Duration.zero;
      _mobileViewport(tester, size: const Size(800, 1200));
      final harness = _Harness(
        loadMedia: placeholder == 'empty URL',
        emptyFirstImage: placeholder == 'empty URL',
      );
      _disposeAfterUnmount(tester, harness.dispose);
      await tester.pumpWidget(harness.build());
      await tester.pumpAndSettle();

      expect(find.byType(ZoomEdgePageGesture), findsWidgets);
      if (placeholder == 'blocked') {
        expect(find.byType(BlockedMediaPlaceholder), findsWidgets);
      } else {
        final image = tester.widget<RawPostDetailsImage<Post>>(
          find.byType(RawPostDetailsImage<Post>).first,
        );
        expect(image.imageUrlBuilder?.call(image.post), '');
      }
      await _swipeOutwardAtRightEdge(tester);
      expect(_pageViewController(tester).page, 0);
      expect(_zoomAction('Next Page'), findsNothing);
    });
  }

  testWidgets('failed image media cannot edge-navigate while zoomed', (
    tester,
  ) async {
    VisibilityDetectorController.instance.updateInterval = Duration.zero;
    _mobileViewport(tester, size: const Size(800, 1200));
    final harness = _Harness(invalidImage: true);
    _disposeAfterUnmount(tester, harness.dispose);
    await tester.pumpWidget(harness.build());
    await tester.pumpAndSettle();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pumpAndSettle();
    expect(find.byType(ErrorPlaceholder), findsWidgets);

    await _swipeOutwardAtRightEdge(tester);
    expect(_pageViewController(tester).page, 0);
    expect(_zoomAction('Next Page'), findsNothing);
  });

  testWidgets('changes one post only after releasing an outward edge drag', (
    tester,
  ) async {
    VisibilityDetectorController.instance.updateInterval = Duration.zero;
    _mobileViewport(tester, size: const Size(800, 1200));
    final harness = _Harness();
    _disposeAfterUnmount(tester, harness.dispose);
    await tester.pumpWidget(harness.build());
    await tester.pumpAndSettle();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pumpAndSettle();
    expect(find.byType(ExtendedImage), findsWidgets);
    expect(
      tester
          .widget<PostMedia<Post>>(find.byType(PostMedia<Post>).first)
          .imageController
          ?.loadState
          .value,
      LoadState.completed,
    );

    final pageView = _pageViewController(tester);
    final transform = tester
        .widget<PostViewerTransformationScope>(
          find.byType(PostViewerTransformationScope),
        )
        .controller
        .transformationController;
    transform.value = Matrix4.diagonal3Values(2, 2, 1)
      ..setTranslationRaw(-800, -400, 0);
    await tester.pump();
    expect(pageView.zoom.value, isTrue);
    expect(pageView.swipe.value, isFalse);
    expect(_comicButton('Next Page'), findsNothing);
    expect(
      tester
          .widget<ZoomEdgePageGesture>(find.byType(ZoomEdgePageGesture).first)
          .enabled,
      isTrue,
    );

    final drag = await tester.startGesture(const Offset(400, 550));
    await drag.moveBy(const Offset(-170, 0));
    await tester.pump();
    expect(pageView.page, 0);
    await drag.up();
    await tester.pumpAndSettle();
    expect(pageView.page, 1);
  });

  for (final scenario in [
    (
      name: 'Next with a restored vertical preference in LTR',
      legacyVertical: true,
      direction: TextDirection.ltr,
      source: 0,
      target: 1,
      drag: -170.0,
    ),
    (
      name: 'Previous with a restored vertical preference in LTR',
      legacyVertical: true,
      direction: TextDirection.ltr,
      source: 1,
      target: 0,
      drag: 170.0,
    ),
    (
      name: 'Next in horizontal RTL mode',
      legacyVertical: false,
      direction: TextDirection.rtl,
      source: 0,
      target: 1,
      drag: 170.0,
    ),
    (
      name: 'Previous in horizontal RTL mode',
      legacyVertical: false,
      direction: TextDirection.rtl,
      source: 1,
      target: 0,
      drag: -170.0,
    ),
  ]) {
    testWidgets(
      'slides adjacent posts with the edge drag for ${scenario.name}',
      (
        tester,
      ) async {
        VisibilityDetectorController.instance.updateInterval = Duration.zero;
        _mobileViewport(tester);
        final harness = _Harness(
          legacyVertical: scenario.legacyVertical,
          direction: scenario.direction,
          initialIndex: scenario.source,
          reduceAnimations: false,
        );
        _disposeAfterUnmount(tester, harness.dispose);
        await tester.pumpWidget(harness.build());
        await tester.pumpAndSettle();
        await _waitForCurrentImage(tester);

        final pageController = _pageViewController(tester);
        final transform = tester
            .widget<PostViewerTransformationScope>(
              find.byType(PostViewerTransformationScope),
            )
            .controller
            .transformationController;
        transform.value = Matrix4.diagonal3Values(2, 2, 1)
          ..setTranslationRaw(scenario.drag < 0 ? -400 : 0, -200, 0);
        await tester.pump();
        expect(pageController.zoom.value, isTrue);

        final drag = await tester.startGesture(const Offset(200, 400));
        await drag.moveBy(Offset(scenario.drag, 0));
        await drag.up();
        await tester.pump();
        expect(pageController.page, scenario.source);

        await tester.pump(const Duration(milliseconds: 40));
        expect(pageController.page, scenario.source);
        final outgoingOffset = _edgeSlideOffset(tester);
        expect(outgoingOffset * scenario.drag, greaterThan(0));
        expect(_edgeContentIsFaded(tester), isTrue);

        await tester.pump(const Duration(milliseconds: 75));
        expect(pageController.page, scenario.target);
        await tester.pump(const Duration(milliseconds: 20));
        final incomingOffset = _edgeSlideOffset(tester);
        expect(incomingOffset * scenario.drag, lessThan(0));

        await tester.pumpAndSettle();
        expect(pageController.page, scenario.target);
        expect(_edgeContentIsFaded(tester), isFalse);
      },
    );
  }

  testWidgets(
    'a long comic opened on a later post paints the adjacent image after an edge slide',
    (
      tester,
    ) async {
      VisibilityDetectorController.instance.updateInterval = Duration.zero;
      _mobileViewport(tester);
      final posts = [
        _post(
          id: 101,
          booruType: BooruType.danbooru,
          host: 'https://danbooru.example',
          data: _posts[0].booruData,
        ),
        _post(
          id: 102,
          booruType: BooruType.e621,
          host: 'https://e621.example',
          data: _posts[1].booruData,
          height: 600,
        ),
        _post(
          id: 103,
          booruType: BooruType.pixiv,
          host: 'https://pixiv.example',
          data: _posts[2].booruData,
          height: 600,
        ),
      ];
      final harness = _Harness(
        initialIndex: 1,
        reduceAnimations: false,
        posts: posts,
      );
      _disposeAfterUnmount(tester, harness.dispose);
      await tester.pumpWidget(harness.build());
      await tester.pumpAndSettle();
      await _waitForCurrentImage(tester);

      final pageView = _pageViewController(tester);
      final details = _detailsController(tester);

      void expectVisiblePost(int index, String host) {
        expect(pageView.page, index);
        expect(pageView.pageController.page, closeTo(index.toDouble(), 0.001));
        expect(details.currentSettledPage.value, index);
        expect(details.currentPost.value, posts[index]);
        expect(_visibleImageHost(tester), host);
      }

      Future<void> swipeEdge(double dx) async {
        final drag = await tester.startGesture(const Offset(200, 400));
        await drag.moveBy(Offset(dx, 0));
        await drag.up();
        await tester.pumpAndSettle();
        await _waitForCurrentImage(tester);
      }

      expect(pageView.zoom.value, isTrue);
      expectVisiblePost(1, 'e621.example');

      await swipeEdge(-170);
      expectVisiblePost(2, 'pixiv.example');
      expect(pageView.zoom.value, isTrue);

      await swipeEdge(170);
      expectVisiblePost(1, 'e621.example');
      expect(pageView.zoom.value, isTrue);

      await swipeEdge(170);
      expectVisiblePost(0, 'danbooru.example');

      await tester.drag(_postPageView(tester), const Offset(-300, 0));
      await tester.pumpAndSettle();
      expectVisiblePost(1, 'e621.example');
      expect(pageView.zoom.value, isTrue);

      await tester.pump(const Duration(seconds: 3));
    },
  );

  testWidgets(
    'an external page change during a horizontal edge slide keeps image and metadata together',
    (
      tester,
    ) async {
      VisibilityDetectorController.instance.updateInterval = Duration.zero;
      _mobileViewport(tester);
      final harness = _Harness(initialIndex: 1, reduceAnimations: false);
      _disposeAfterUnmount(tester, harness.dispose);
      await tester.pumpWidget(harness.build());
      await tester.pumpAndSettle();
      await _waitForCurrentImage(tester);

      final pageView = _pageViewController(tester);
      final details = _detailsController(tester);
      final transform = tester
          .widget<PostViewerTransformationScope>(
            find.byType(PostViewerTransformationScope),
          )
          .controller
          .transformationController;
      transform.value = Matrix4.diagonal3Values(2, 2, 1)
        ..setTranslationRaw(-400, -200, 0);
      await tester.pump();

      final drag = await tester.startGesture(const Offset(200, 400));
      await drag.moveBy(const Offset(-170, 0));
      await drag.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      expect(pageView.page, 1);
      expect(_edgeContentIsFaded(tester), isTrue);

      pageView.jumpToPage(0);
      await tester.pumpAndSettle();
      await _waitForCurrentImage(tester);
      expect(pageView.page, 0);
      expect(pageView.pageController.page, closeTo(0, 0.001));
      expect(details.currentSettledPage.value, 0);
      expect(details.currentPost.value, _posts[0]);
      expect(_visibleImageHost(tester), 'danbooru.example');
      expect(_edgeContentIsFaded(tester), isFalse);
    },
  );

  testWidgets('reduced motion changes the post without sliding', (
    tester,
  ) async {
    VisibilityDetectorController.instance.updateInterval = Duration.zero;
    _mobileViewport(tester);
    final harness = _Harness(legacyVertical: true);
    _disposeAfterUnmount(tester, harness.dispose);
    await tester.pumpWidget(harness.build());
    await tester.pumpAndSettle();
    await _waitForCurrentImage(tester);

    final transform = tester
        .widget<PostViewerTransformationScope>(
          find.byType(PostViewerTransformationScope),
        )
        .controller
        .transformationController;
    transform.value = Matrix4.diagonal3Values(2, 2, 1)
      ..setTranslationRaw(-400, -200, 0);
    await tester.pump();

    final drag = await tester.startGesture(const Offset(200, 400));
    await drag.moveBy(const Offset(-170, 0));
    await drag.up();
    await tester.pump();
    expect(_pageViewController(tester).page, 1);
    await tester.pump(const Duration(milliseconds: 50));
    expect(_edgeContentIsFaded(tester), isFalse);
  });

  testWidgets('an external page change cancels an edge slide', (tester) async {
    VisibilityDetectorController.instance.updateInterval = Duration.zero;
    _mobileViewport(tester);
    final harness = _Harness(legacyVertical: true, reduceAnimations: false);
    _disposeAfterUnmount(tester, harness.dispose);
    await tester.pumpWidget(harness.build());
    await tester.pumpAndSettle();
    await _waitForCurrentImage(tester);

    final pageController = _pageViewController(tester);
    final transform = tester
        .widget<PostViewerTransformationScope>(
          find.byType(PostViewerTransformationScope),
        )
        .controller
        .transformationController;
    transform.value = Matrix4.diagonal3Values(2, 2, 1)
      ..setTranslationRaw(-400, -200, 0);
    await tester.pump();

    final drag = await tester.startGesture(const Offset(200, 400));
    await drag.moveBy(const Offset(-170, 0));
    await drag.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));
    expect(_edgeSlideOffset(tester), lessThan(0));

    pageController.jumpToPage(2);
    await tester.pump();
    expect(_edgeContentIsFaded(tester), isFalse);
    await tester.pumpAndSettle();
    expect(pageController.page, 2);
  });

  testWidgets('a second edge drag cannot advance again during a slide', (
    tester,
  ) async {
    VisibilityDetectorController.instance.updateInterval = Duration.zero;
    _mobileViewport(tester);
    final harness = _Harness(legacyVertical: true, reduceAnimations: false);
    _disposeAfterUnmount(tester, harness.dispose);
    await tester.pumpWidget(harness.build());
    await tester.pumpAndSettle();
    await _waitForCurrentImage(tester);

    final pageController = _pageViewController(tester);
    final transform = tester
        .widget<PostViewerTransformationScope>(
          find.byType(PostViewerTransformationScope),
        )
        .controller
        .transformationController;
    transform.value = Matrix4.diagonal3Values(2, 2, 1)
      ..setTranslationRaw(-400, -200, 0);
    await tester.pump();

    final first = await tester.startGesture(const Offset(200, 400));
    await first.moveBy(const Offset(-170, 0));
    await first.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));

    final second = await tester.startGesture(const Offset(200, 400));
    await second.moveBy(const Offset(-170, 0));
    await second.up();
    await tester.pumpAndSettle();
    expect(pageController.page, 1);
  });

  testWidgets('a transient image failure cancels a held edge drag', (
    tester,
  ) async {
    VisibilityDetectorController.instance.updateInterval = Duration.zero;
    _mobileViewport(tester, size: const Size(800, 1200));
    final harness = _Harness();
    _disposeAfterUnmount(tester, harness.dispose);
    await tester.pumpWidget(harness.build());
    await tester.pumpAndSettle();
    await _waitForCurrentImage(tester);

    final pageView = _pageViewController(tester);
    final transform = tester
        .widget<PostViewerTransformationScope>(
          find.byType(PostViewerTransformationScope),
        )
        .controller
        .transformationController;
    transform.value = Matrix4.diagonal3Values(2, 2, 1)
      ..setTranslationRaw(-800, -400, 0);
    await tester.pump();
    final image = tester
        .widget<PostMedia<Post>>(find.byType(PostMedia<Post>).first)
        .imageController!;
    expect(image.loadState.value, LoadState.completed);

    final held = await tester.startGesture(const Offset(400, 550));
    await held.moveBy(const Offset(-170, 0));
    image.changeLoadState(LoadState.failed);
    image.changeLoadState(LoadState.completed);
    await held.up();
    await tester.pumpAndSettle();
    expect(pageView.page, 0);
  });

  testWidgets('a new frame of a loaded image does not cancel an edge drag', (
    tester,
  ) async {
    VisibilityDetectorController.instance.updateInterval = Duration.zero;
    _mobileViewport(tester, size: const Size(800, 1200));
    final harness = _Harness();
    _disposeAfterUnmount(tester, harness.dispose);
    await tester.pumpWidget(harness.build());
    await tester.pumpAndSettle();
    await _waitForCurrentImage(tester);

    final pageView = _pageViewController(tester);
    final transform = tester
        .widget<PostViewerTransformationScope>(
          find.byType(PostViewerTransformationScope),
        )
        .controller
        .transformationController;
    transform.value = Matrix4.diagonal3Values(2, 2, 1)
      ..setTranslationRaw(-800, -400, 0);
    await tester.pump();
    final image = tester
        .widget<PostMedia<Post>>(find.byType(PostMedia<Post>).first)
        .imageController!;
    final currentFrame = image.imageInfo.value!;

    final held = await tester.startGesture(const Offset(400, 550));
    await held.moveBy(const Offset(-170, 0));
    image.replaceImage(
      info: ImageInfo(
        image: currentFrame.image.clone(),
        scale: currentFrame.scale,
        debugLabel: 'next frame',
      ),
    );
    await held.up();
    await tester.pumpAndSettle();
    expect(pageView.page, 1);
  });

  for (final lateSecondPointer in [false, true]) {
    testWidgets('vertical pinch, pan, and return to fit retain ownership, '
        'late second pointer=$lateSecondPointer', (tester) async {
      VisibilityDetectorController.instance.updateInterval = Duration.zero;
      _mobileViewport(tester, size: const Size(800, 1200));
      final harness = _Harness();
      _disposeAfterUnmount(tester, harness.dispose);
      await tester.pumpWidget(harness.build());
      await tester.pumpAndSettle();
      await _waitForCurrentImage(tester);
      final pager = _pageViewController(tester);
      pager.hideAllUI();
      await tester.pumpAndSettle();
      final first = await tester.startGesture(
        const Offset(400, 450),
        pointer: 1,
      );
      if (lateSecondPointer) {
        await first.moveBy(const Offset(0, -40));
        await tester.pump();
      }
      final second = await tester.startGesture(
        const Offset(400, 650),
        pointer: 2,
      );
      await tester.pump();
      await first.moveBy(const Offset(0, -80));
      await second.moveBy(const Offset(0, 80));
      await tester.pump();
      await first.moveBy(const Offset(0, -40));
      await second.moveBy(const Offset(0, 40));
      await tester.pump();
      await first.moveBy(const Offset(0, -80));
      await second.moveBy(const Offset(0, 80));
      await first.up();
      await second.up();
      await tester.pumpAndSettle();
      final transform = tester
          .widget<PostViewerTransformationScope>(
            find.byType(PostViewerTransformationScope),
          )
          .controller
          .transformationController;
      expect(kurumiIsZoomed(transform.value), isTrue);
      expect(pager.zoom.value, isTrue);
      expect(pager.isExpanded, isFalse);
      expect(pager.overlay.value, isFalse);
      final beforePan = transform.value.storage[13];
      final pan = await tester.startGesture(const Offset(400, 550));
      await pan.moveBy(const Offset(0, -40));
      await tester.pump();
      await pan.moveBy(const Offset(0, -80));
      await pan.up();
      await tester.pumpAndSettle();
      expect(transform.value.storage[13], lessThan(beforePan - 20));
      expect(pager.isExpanded, isFalse);
      final top = await tester.startGesture(const Offset(400, 350), pointer: 3);
      final bottom = await tester.startGesture(
        const Offset(400, 750),
        pointer: 4,
      );
      await tester.pump();
      await top.moveBy(const Offset(0, 150));
      await bottom.moveBy(const Offset(0, -150));
      await tester.pump();
      await top.up();
      await bottom.up();
      await tester.pumpAndSettle();
      expect(kurumiIsZoomed(transform.value), isFalse);
      expect(pager.zoom.value, isFalse);
      expect(pager.swipe.value, isTrue);
      expect(pager.overlay.value, isFalse);
      await tester.dragFrom(const Offset(650, 550), const Offset(-700, 0));
      await tester.pumpAndSettle();
      expect(pager.page, 1);
      await tester.pumpWidget(const SizedBox.shrink());
      harness.dispose();
      await tester.pump();
    });
  }

  testWidgets(
    'pinching retains image pan and enables bounded navigation',
    (
      tester,
    ) async {
      VisibilityDetectorController.instance.updateInterval = Duration.zero;
      _mobileViewport(tester, size: const Size(800, 1200));
      final harness = _Harness();
      _disposeAfterUnmount(tester, harness.dispose);
      await tester.pumpWidget(harness.build());
      await tester.pumpAndSettle();
      await _waitForCurrentImage(tester);

      final pageView = _pageViewController(tester);
      final first = await tester.startGesture(
        const Offset(300, 550),
        pointer: 1,
      );
      final second = await tester.startGesture(
        const Offset(500, 550),
        pointer: 2,
      );
      await tester.pump();
      await first.moveTo(const Offset(180, 550));
      await second.moveTo(const Offset(620, 550));
      await tester.pump();
      await first.up();
      await second.up();
      await tester.pumpAndSettle();

      expect(pageView.zoom.value, isTrue);
      expect(_zoomAction('Previous Page'), findsNothing);
      expect(_zoomAction('Next Page'), findsOneWidget);
      final transform = tester
          .widget<PostViewerTransformationScope>(
            find.byType(PostViewerTransformationScope),
          )
          .controller
          .transformationController;
      transform.value = Matrix4.diagonal3Values(2, 2, 1)
        ..setTranslationRaw(-400, -400, 0);
      await tester.pump();
      final pan = await tester.startGesture(const Offset(400, 550));
      await pan.moveBy(const Offset(-80, 0));
      await pan.up();
      await tester.pumpAndSettle();
      expect(pageView.page, 0);
      _invokeZoomAction(tester, 'Next Page');
      await tester.pumpAndSettle();
      expect(pageView.page, 1);
    },
  );

  testWidgets(
    'uses horizontal paging and zoom controls with a restored vertical preference',
    (
      tester,
    ) async {
      VisibilityDetectorController.instance.updateInterval = Duration.zero;
      _mobileViewport(tester);
      final harness = _Harness(legacyVertical: true);
      _disposeAfterUnmount(tester, harness.dispose);
      await tester.pumpWidget(harness.build());
      await tester.pumpAndSettle();
      await _waitForCurrentImage(tester);

      final pageView = _pageViewController(tester);
      final transform = tester
          .widget<PostViewerTransformationScope>(
            find.byType(PostViewerTransformationScope),
          )
          .controller
          .transformationController;
      expect(pageView.overlay.value, isTrue);
      expect(_comicButton('Next Page'), findsNothing);

      transform.value = Matrix4.diagonal3Values(2, 2, 1);
      await tester.pump();

      expect(pageView.zoom.value, isTrue);
      expect(pageView.overlay.value, isTrue);
      expect(_zoomAction('Next Page'), findsOneWidget);

      tester
          .widget<InteractiveViewerExtended>(
            find.byType(InteractiveViewerExtended).first,
          )
          .onTap
          ?.call();
      await tester.pump();
      expect(pageView.overlay.value, isFalse);
      expect(_zoomAction('Next Page'), findsOneWidget);

      tester
          .widget<InteractiveViewerExtended>(
            find.byType(InteractiveViewerExtended).first,
          )
          .onTap
          ?.call();
      await tester.pump();
      expect(pageView.overlay.value, isTrue);
      expect(_zoomAction('Next Page'), findsOneWidget);

      transform.value = Matrix4.identity();
      await tester.pumpAndSettle();
      expect(pageView.zoom.value, isFalse);
      await tester.drag(_postPageView(tester), const Offset(-300, 0));
      await tester.pumpAndSettle();
      expect(pageView.page, 1);
    },
  );

  testWidgets(
    'keeps initially hidden toolbar hidden through zoom with a restored vertical preference',
    (
      tester,
    ) async {
      VisibilityDetectorController.instance.updateInterval = Duration.zero;
      _mobileViewport(tester);
      final harness = _Harness(legacyVertical: true, hideOverlay: true);
      _disposeAfterUnmount(tester, harness.dispose);
      await tester.pumpWidget(harness.build());
      await tester.pumpAndSettle();
      await _waitForCurrentImage(tester);

      final pageView = _pageViewController(tester);
      final transform = tester
          .widget<PostViewerTransformationScope>(
            find.byType(PostViewerTransformationScope),
          )
          .controller
          .transformationController;
      expect(pageView.overlay.value, isFalse);

      transform.value = Matrix4.diagonal3Values(2, 2, 1);
      await tester.pump();
      expect(pageView.zoom.value, isTrue);
      expect(pageView.overlay.value, isFalse);
      expect(_zoomAction('Next Page'), findsOneWidget);

      tester
          .widget<InteractiveViewerExtended>(
            find.byType(InteractiveViewerExtended).first,
          )
          .onTap
          ?.call();
      await tester.pump();
      expect(pageView.overlay.value, isTrue);
      expect(_zoomAction('Next Page'), findsOneWidget);
    },
  );

  testWidgets(
    'grid details keep the same mixed viewer while Next waits for and opens appended posts',
    (tester) async {
      VisibilityDetectorController.instance.updateInterval = Duration.zero;
      _mobileViewport(tester);
      final pending = Completer<PostResult<Post>>();
      final live = _LiveRouteHarness(loadNext: (_) => pending.future);
      _disposeAfterUnmount(tester, live.dispose);
      await live.grid.refresh();
      await tester.pumpWidget(live.build());
      await tester.tap(find.text('Open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();

      final details = _detailsController(tester);
      final pageView = _pageViewController(tester);
      final transform = tester
          .widget<PostViewerTransformationScope>(
            find.byType(PostViewerTransformationScope),
          )
          .controller
          .transformationController;
      expect(_comicButton('Next Page'), findsNothing);
      details.loadOriginalImage(_liveInitial[1]);
      await _waitForCurrentImage(tester);
      _zoomCurrentPost(tester);
      await tester.pump();

      expect(live.requestedPages, [2]);
      expect(_zoomAction('Next Page'), findsNothing);
      await tester.pump();
      expect(details.currentPost.value.id, 22);

      pending.complete(PostResult(posts: [_liveNext], total: 3));
      await tester.pumpAndSettle();
      expect(pageView.totalPage, 3);
      expect(_zoomAction('Next Page'), findsOneWidget);
      transform.value = Matrix4.diagonal3Values(2, 2, 1);
      _invokeZoomAction(tester, 'Next Page');
      await tester.pumpAndSettle();

      expect(details.currentPost.value.id, 33);
      expect(_detailsController(tester), same(details));
      expect(_pageViewController(tester), same(pageView));
      expect(transform.value.getMaxScaleOnAxis(), 2);
      final nextTransform = tester
          .widget<PostViewerTransformationScope>(
            find.byType(PostViewerTransformationScope),
          )
          .controller
          .transformationController;
      expect(nextTransform, isNot(same(transform)));
      expect(nextTransform.value, Matrix4.identity());
      expect(details.usesOriginalImage(_liveInitial[1]), isTrue);
      _expectMedia(tester, postId: 33, host: 'pixiv.example');
      await tester.pump(const Duration(milliseconds: 200));
    },
  );

  testWidgets('failed grid loading retries through an outward edge drag', (
    tester,
  ) async {
    VisibilityDetectorController.instance.updateInterval = Duration.zero;
    _mobileViewport(tester);
    final live = _LiveRouteHarness(
      reduceAnimations: false,
      loadNext: (attempt) async {
        if (attempt == 1) throw StateError('offline');
        return PostResult(posts: [_liveNext], total: 3);
      },
    );
    _disposeAfterUnmount(tester, live.dispose);
    await live.grid.refresh();
    await tester.pumpWidget(live.build());
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await _waitForCurrentImage(tester);
    final details = _detailsController(tester);
    final pageView = _pageViewController(tester);
    _zoomCurrentPost(tester);
    await tester.pump();

    expect(details.currentPost.value.id, 22);
    expect(_zoomAction('Retry'), findsOneWidget);
    await _swipeOutwardAtRightEdge(
      tester,
      settle: false,
      indicatorIcon: Icons.refresh,
      indicatorLabel: 'Retry',
    );
    await tester.pump(const Duration(milliseconds: 40));
    expect(_edgeContentIsFaded(tester), isFalse);
    expect(pageView.page, 1);
    await tester.pumpAndSettle();
    expect(live.requestedPages, [2, 2]);
    expect(_zoomAction('Next Page'), findsOneWidget);
    expect(_detailsController(tester), same(details));
  });

  testWidgets(
    'a fetch completing during a held edge drag requires a new drag',
    (
      tester,
    ) async {
      VisibilityDetectorController.instance.updateInterval = Duration.zero;
      _mobileViewport(tester);
      final pending = Completer<PostResult<Post>>();
      final live = _LiveRouteHarness(loadNext: (_) => pending.future);
      _disposeAfterUnmount(tester, live.dispose);
      await live.grid.refresh();
      await tester.pumpWidget(live.build());
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await _waitForCurrentImage(tester);

      final pageView = _pageViewController(tester);
      final transform = tester
          .widget<PostViewerTransformationScope>(
            find.byType(PostViewerTransformationScope),
          )
          .controller
          .transformationController;
      transform.value = Matrix4.diagonal3Values(2, 2, 1)
        ..setTranslationRaw(-400, -200, 0);
      await tester.pump();
      expect(_zoomAction('Next Page'), findsNothing);

      final held = await tester.startGesture(const Offset(200, 400));
      await held.moveBy(const Offset(-170, 0));
      pending.complete(PostResult(posts: [_liveNext], total: 3));
      await tester.pumpAndSettle();
      expect(_zoomAction('Next Page'), findsOneWidget);
      await held.up();
      await tester.pumpAndSettle();
      expect(pageView.page, 1);

      await _swipeOutwardAtRightEdge(tester);
      expect(pageView.page, 2);
      await tester.pump(const Duration(milliseconds: 200));
    },
  );

  testWidgets(
    'the final grid bound hides Next without leaving the current post',
    (
      tester,
    ) async {
      _mobileViewport(tester);
      final live = _LiveRouteHarness(
        loadNext: (_) async => PostResult<Post>.empty(),
      );
      _disposeAfterUnmount(tester, live.dispose);
      await live.grid.refresh();
      await tester.pumpWidget(live.build());
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      final details = _detailsController(tester);
      final pageView = _pageViewController(tester);
      _zoomCurrentPost(tester);
      await tester.pump();

      expect(live.requestedPages, [2]);
      expect(_comicButton('Next Page'), findsNothing);
      expect(details.currentPost.value.id, 22);
      expect(pageView.page, 1);
    },
  );

  testWidgets(
    'grid details pass duplicate and blacklisted pages before opening the next visible post',
    (tester) async {
      _mobileViewport(tester);
      final hidden = _post(
        id: 44,
        booruType: BooruType.pixiv,
        host: 'https://pixiv.example',
        data: _liveNext.booruData,
      );
      final live = _LiveRouteHarness(
        hiddenUrls: {'original-44'},
        loadNext: (attempt) async => switch (attempt) {
          1 => PostResult(posts: [_liveInitial[1]], total: 4),
          2 => PostResult(posts: [hidden], total: 4),
          _ => PostResult(posts: [_liveNext], total: 4),
        },
      );
      _disposeAfterUnmount(tester, live.dispose);
      await live.grid.refresh();
      await tester.pumpWidget(live.build());
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await _waitForCurrentImage(tester);

      final details = _detailsController(tester);
      final pageView = _pageViewController(tester);
      _zoomCurrentPost(tester);
      await tester.pumpAndSettle();

      expect(live.requestedPages, [2, 3, 4]);
      expect(pageView.totalPage, 3);
      expect(details.currentPost.value.id, 22);
      _invokeZoomAction(tester, 'Next Page');
      await tester.pumpAndSettle();
      expect(details.currentPost.value.id, 33);
      expect(_detailsController(tester), same(details));
      await tester.pump(const Duration(milliseconds: 200));
    },
  );

  testWidgets(
    'empty-page budget waits for an outward edge drag before loading more',
    (tester) async {
      VisibilityDetectorController.instance.updateInterval = Duration.zero;
      _mobileViewport(tester);
      final live = _LiveRouteHarness(
        reduceAnimations: false,
        loadNext: (attempt) async => attempt <= 3
            ? PostResult(posts: [_liveInitial[1]], total: 3)
            : PostResult(posts: [_liveNext], total: 3),
      );
      _disposeAfterUnmount(tester, live.dispose);
      await live.grid.refresh();
      await tester.pumpWidget(live.build());
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await _waitForCurrentImage(tester);
      final details = _detailsController(tester);
      final pageView = _pageViewController(tester);
      _zoomCurrentPost(tester);
      await tester.pumpAndSettle();

      expect(live.requestedPages, [2, 3, 4]);
      expect(_zoomAction('Load More'), findsOneWidget);
      expect(_comicButton('Next Page'), findsNothing);
      expect(pageView.totalPage, 2);
      await tester.pump(const Duration(seconds: 2));
      expect(live.requestedPages, [2, 3, 4]);

      await _swipeOutwardAtRightEdge(
        tester,
        settle: false,
        indicatorIcon: Icons.expand_more,
        indicatorLabel: 'Load More',
      );
      await tester.pump(const Duration(milliseconds: 40));
      expect(_edgeContentIsFaded(tester), isFalse);
      expect(pageView.page, 1);
      await tester.pumpAndSettle();
      expect(live.requestedPages, [2, 3, 4, 5]);
      expect(_zoomAction('Next Page'), findsOneWidget);
      expect(details.currentPost.value.id, 22);
    },
  );

  testWidgets(
    'an empty page followed by failure offers Retry on the same page',
    (
      tester,
    ) async {
      _mobileViewport(tester);
      final live = _LiveRouteHarness(
        loadNext: (attempt) async => switch (attempt) {
          1 => PostResult(posts: [_liveInitial[1]], total: 3),
          2 => throw StateError('offline'),
          _ => PostResult(posts: [_liveNext], total: 3),
        },
      );
      _disposeAfterUnmount(tester, live.dispose);
      await live.grid.refresh();
      await tester.pumpWidget(live.build());
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await _waitForCurrentImage(tester);
      final details = _detailsController(tester);
      _zoomCurrentPost(tester);
      await tester.pump();

      expect(live.requestedPages, [2, 3]);
      expect(_zoomAction('Retry'), findsOneWidget);
      _invokeZoomAction(tester, 'Retry');
      await tester.pumpAndSettle();
      expect(live.requestedPages, [2, 3, 3]);
      expect(_zoomAction('Next Page'), findsOneWidget);
      expect(details.currentPost.value.id, 22);
    },
  );

  testWidgets('an empty page followed by the final page hides Next', (
    tester,
  ) async {
    _mobileViewport(tester);
    final live = _LiveRouteHarness(
      loadNext: (attempt) async => attempt == 1
          ? PostResult(posts: [_liveInitial[1]], total: null, hasMore: true)
          : PostResult<Post>.empty(),
    );
    _disposeAfterUnmount(tester, live.dispose);
    await live.grid.refresh();
    await tester.pumpWidget(live.build());
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await _waitForCurrentImage(tester);
    final details = _detailsController(tester);
    _zoomCurrentPost(tester);
    await tester.pump();

    expect(live.requestedPages, [2, 3]);
    expect(_comicButton('Next Page'), findsNothing);
    expect(_comicButton('Load More'), findsNothing);
    expect(details.currentPost.value.id, 22);
  });

  testWidgets(
    'leaving during an empty-page cooldown cancels further requests',
    (
      tester,
    ) async {
      _mobileViewport(tester);
      final pending = Completer<PostResult<Post>>();
      final live = _LiveRouteHarness(
        loadNext: (attempt) => attempt == 1
            ? pending.future
            : Future.value(PostResult(posts: [_liveNext], total: 3)),
      );
      _disposeAfterUnmount(tester, live.dispose);
      await live.grid.refresh();
      await tester.pumpWidget(live.build());
      await tester.tap(find.text('Open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(live.requestedPages, [2]);

      pending.complete(PostResult(posts: [_liveInitial[1]], total: 3));
      await tester.pump();
      live.router.pop();
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 1));

      expect(live.requestedPages, [2]);
    },
  );

  testWidgets(
    'opening during an existing grid fetch continues after its duplicate-only result',
    (tester) async {
      VisibilityDetectorController.instance.updateInterval = Duration.zero;
      _mobileViewport(tester);
      final pending = Completer<PostResult<Post>>();
      final live = _LiveRouteHarness(
        loadNext: (attempt) => attempt == 1
            ? pending.future
            : Future.value(PostResult(posts: [_liveNext], total: 3)),
      );
      _disposeAfterUnmount(tester, live.dispose);
      await live.grid.refresh();
      unawaited(live.grid.fetchMore());
      await tester.pumpWidget(live.build());
      await tester.tap(find.text('Open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(live.requestedPages, [2]);

      pending.complete(PostResult(posts: [_liveInitial[1]], total: 3));
      // A duplicate-only page schedules a cooldown without requesting frames.
      // Advance the controlled clock until the next request, since settling
      // frames alone can finish before that timer fires.
      for (
        var frame = 0;
        live.requestedPages.length < 2 && frame < 100;
        frame++
      ) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      await tester.pumpAndSettle();

      expect(live.requestedPages, [2, 3]);
      expect(_pageViewController(tester).totalPage, 3);
      expect(_detailsController(tester).currentPost.value.id, 22);
    },
  );

  testWidgets('Danbooru uploader details use the page-scoped profile', (
    tester,
  ) async {
    final harness = _Harness();
    _disposeAfterUnmount(tester, harness.dispose);
    final post = _post(
      id: 1,
      booruType: BooruType.danbooru,
      host: 'https://danbooru.example',
      uploaderId: 101372,
      data: const DanbooruPostData(
        lastCommentAt: null,
        upScore: 1,
        downScore: 0,
        favCount: 2,
        approverId: null,
        generalTags: {},
        metaTags: {},
        hasChildren: false,
        hasLarge: true,
        pixelHash: '',
      ),
    );

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: harness.container,
        child: MaterialApp(
          home: CurrentBooruConfigScope(
            config: _configs.first,
            child: Consumer(
              builder: (context, ref, _) {
                ref.watch(danbooruUploaderQueryProvider(post));
                return const Text('Uploader details');
              },
            ),
          ),
        ),
      ),
    );

    expect(find.text('Uploader details'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('tag colors follow a page-scoped profile after a root read', (
    tester,
  ) async {
    final harness = _Harness();
    _disposeAfterUnmount(tester, harness.dispose);
    final request = (_configs.first.auth, 'artist');

    harness.container.read(chipColorsFromTagStringProvider(request));
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: harness.container,
        child: MaterialApp(
          home: CurrentBooruConfigScope(
            config: _configs.first,
            child: Consumer(
              builder: (context, ref, _) {
                ref.watch(chipColorsFromTagStringProvider(request));
                return const SizedBox();
              },
            ),
          ),
        ),
      ),
    );

    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'mixed pages switch presentation profile and media without changing the global profile',
    (tester) async {
      VisibilityDetectorController.instance.updateInterval = Duration.zero;
      final harness = _Harness();
      _disposeAfterUnmount(tester, harness.dispose);

      harness.container.read(
        chipColorsFromTagStringProvider((_configs.first.auth, 'artist')),
      );
      await tester.pumpWidget(harness.build());
      await tester.pumpAndSettle();

      final globalBefore = harness.container.read(currentBooruConfigProvider);
      final details = _detailsController(tester);
      final pageView = _pageViewController(tester);
      final slideshow = pageView.slideshowController;

      expect(find.byType(DanbooruInformationSection), findsWidgets);
      expect(
        find.byType(DanbooruCreatorPreloader, skipOffstage: false),
        findsOneWidget,
      );
      expect(find.byType(CurrentPostDetailsNotes), findsOneWidget);
      expect(find.byType(MixedPostDetailsImagePreloader), findsOneWidget);
      expect(
        tester
            .widget<CurrentPostDetailsNotes>(
              find.byType(CurrentPostDetailsNotes),
            )
            .enabled,
        isTrue,
      );
      _expectMedia(tester, postId: 1, host: 'danbooru.example');

      details.loadOriginalImage(_posts[0]);
      await _nextPage(tester);
      expect(find.byType(DanbooruInformationSection), findsNothing);
      expect(
        find.byType(DefaultInheritedInformationSection<Post>),
        findsWidgets,
      );
      _expectMedia(tester, postId: 1, host: 'e621.example');

      final expand = pageView.expandToSnapPoint();
      await tester.pumpAndSettle();
      await expand;

      await pageView.nextPage(duration: Duration.zero);
      await tester.pumpAndSettle();
      expect(
        find.byType(PixivPostFavoriteToolbar),
        findsWidgets,
      );
      _expectMedia(tester, postId: 1, host: 'pixiv.example');
      expect(_detailsController(tester), same(details));
      expect(_pageViewController(tester), same(pageView));
      expect(_pageViewController(tester).slideshowController, same(slideshow));
      expect(details.usesOriginalImage(_posts[0]), isTrue);
      expect(details.usesOriginalImage(_posts[1]), isFalse);
      // Details is the shared presentation mode across ordinary Post pages.
      expect(pageView.sheetState.value, SheetState.expanded);
      expect(pageView.sheetController.isAttached, isFalse);
      expect(pageView.displacement.value, 0);
      expect(pageView.zoom.value, isFalse);

      await pageView.nextPage(duration: Duration.zero);
      await tester.pumpAndSettle();
      expect(
        find.text('The original site profile is no longer available.'),
        findsOneWidget,
      );
      expect(
        tester
            .widget<CurrentPostDetailsNotes>(
              find.byType(CurrentPostDetailsNotes),
            )
            .enabled,
        isFalse,
      );
      // Unsupported sources retain Details with their own generic metadata.
      expect(find.text('Tags'), findsOneWidget);
      expect(find.textContaining('unknown@'), findsNothing);
      _expectMedia(tester, postId: 1, host: '');

      expect(details.currentPage.value, 3);
      expect(details.currentPost.value, _posts[3]);
      expect(pageView.currentPage.value, 3);
      expect(harness.container.read(currentBooruConfigProvider), globalBefore);
      await tester.pumpWidget(const SizedBox.shrink());
      harness.dispose();
      await tester.pump();
    },
  );

  final fallbackCases =
      <
        ({
          String name,
          List<BooruConfig> configs,
          Post post,
          BooruPostPresentation presentation,
          PostPresentationFallbackReason reason,
          String effectiveUrl,
        })
      >[
        (
          name: 'missing profile',
          configs: <BooruConfig>[],
          post: _posts.first,
          presentation: const _Presentation('danbooru'),
          reason: PostPresentationFallbackReason.missingProfile,
          effectiveUrl: '',
        ),
        (
          name: 'ambiguous profile',
          configs: [_configs.first, _configs.first],
          post: _posts.first,
          presentation: const _Presentation('danbooru'),
          reason: PostPresentationFallbackReason.ambiguousProfile,
          effectiveUrl: '',
        ),
        (
          name: 'engine mismatch',
          configs: [_configs.first],
          post: _posts.first,
          presentation: const GenericPostPresentation(),
          reason: PostPresentationFallbackReason.incompatiblePresentation,
          effectiveUrl: 'https://danbooru.example',
        ),
        (
          name: 'unknown payload',
          configs: [_configs.first],
          post: _post(
            id: 5,
            booruType: BooruType.danbooru,
            host: 'https://danbooru.example',
            data: const UnknownPostData(
              typeKey: 'danbooru',
              schemaVersion: 9,
              custom: {},
              reason: UnknownPostDataReason.malformedData,
            ),
          ),
          presentation: const GenericPostPresentation(),
          reason: PostPresentationFallbackReason.malformedData,
          effectiveUrl: 'https://danbooru.example',
        ),
      ];

  for (final fallbackCase in fallbackCases) {
    testWidgets('${fallbackCase.name} uses a safe generic page scope', (
      tester,
    ) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            booruConfigProvider.overrideWith(
              () => BooruConfigNotifier(
                initialConfigs: fallbackCase.configs,
              ),
            ),
            booruPostPresentationProvider.overrideWith(
              (ref, request) => fallbackCase.presentation,
            ),
          ],
          child: MaterialApp(
            home: PostPagePresentationScope(
              post: fallbackCase.post,
              builder: (context, ref, presentation) => Text(
                '${presentation.fallbackReason}|'
                '${ref.watchConfig.url}|'
                '${presentation.context.presentation.runtimeType}',
              ),
            ),
          ),
        ),
      );

      expect(
        find.text(
          '${fallbackCase.reason}|'
          '${fallbackCase.effectiveUrl}|'
          'GenericPostPresentation',
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'launching profile restores native presentation when origin is unspecified',
    (tester) async {
      BooruType? requestedType;
      final post = _posts.first.copyWith(
        origin: PostOrigin.fromSource(
          booruType: BooruType.unknown,
          booruId: 0,
          source: '',
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            booruConfigProvider.overrideWith(
              () => BooruConfigNotifier(initialConfigs: [_configs.first]),
            ),
            booruPostPresentationProvider.overrideWith((ref, request) {
              requestedType = request.origin.booruType;
              return const _Presentation('danbooru');
            }),
          ],
          child: MaterialApp(
            home: PostPagePresentationScope(
              post: post,
              fallbackConfig: _configs.first,
              builder: (context, ref, presentation) => Text(
                '${presentation.fallbackReason}|${ref.watchConfig.url}|'
                '${presentation.context.presentation.runtimeType}',
              ),
            ),
          ),
        ),
      );

      expect(requestedType, BooruType.danbooru);
      expect(
        find.text(
          'null|https://danbooru.example|_Presentation',
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );
}

void _disposeAfterUnmount(
  WidgetTester tester,
  VoidCallback dispose, {
  bool drainGridCaches = false,
}) {
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    dispose();
    await tester.pump();
    if (drainGridCaches) await tester.pump(const Duration(minutes: 1));
  });
}

void _zoomCurrentPost(WidgetTester tester) {
  final transform = tester
      .widget<PostViewerTransformationScope>(
        find.byType(PostViewerTransformationScope),
      )
      .controller
      .transformationController;
  transform.value = Matrix4.diagonal3Values(2, 2, 1);
}

int _diagnosticCount(State state, String name) {
  final properties = DiagnosticPropertiesBuilder();
  state.debugFillProperties(properties);
  return properties.properties
          .singleWhere((property) => property.name == name)
          .value!
      as int;
}

Map<String, int> _viewerDiagnostics(WidgetTester tester) {
  final state = tester.state(
    find.byWidgetPredicate(
      (widget) => widget.runtimeType.toString() == '_MixedPostDetailsView',
    ),
  );
  return {
    for (final name in [
      'mediaCheckpoints',
      'selectedMediaControllers',
      'mediaControllers',
      'mountedMediaControllers',
    ])
      name: _diagnosticCount(state, name),
  };
}

bool _controllerAlive(PostDetailsController<Post> controller) {
  try {
    return ChangeNotifier.debugAssertNotDisposed(controller);
    // Disposal is a debug assertion; catching it lets this test count live actors.
    // ignore: avoid_catching_errors
  } on FlutterError {
    return false;
  }
}

PostDetailsController<Post> _detailsController(WidgetTester tester) {
  final details = tester.widget<PostDetails>(find.byType(PostDetails));
  return (details.data! as PostDetailsData<Post>).controller;
}

PostDetailsPageViewController _pageViewController(WidgetTester tester) => tester
    .widget<PostDetailsPageViewScope>(find.byType(PostDetailsPageViewScope))
    .controller;

Finder _postPageView(WidgetTester tester) {
  final controller = _pageViewController(tester).pageController;
  return find.byWidgetPredicate(
    (widget) => widget is PageView && widget.controller == controller,
  );
}

double _edgeSlideOffset(WidgetTester tester) {
  final pageView = _postPageView(tester);
  final slide = tester.widget<Transform>(
    find.ancestor(of: pageView, matching: find.byType(Transform)).first,
  );
  return slide.transform.getTranslation().x;
}

bool _edgeContentIsFaded(WidgetTester tester) {
  final pageView = _postPageView(tester);
  return tester
      .widgetList<Opacity>(
        find.ancestor(of: pageView, matching: find.byType(Opacity)),
      )
      .any((opacity) => opacity.opacity < 1);
}

void _expectMedia(
  WidgetTester tester, {
  required int postId,
  required String host,
}) {
  final media = tester
      .widgetList<PostMedia<Post>>(find.byType(PostMedia<Post>))
      .firstWhere(
        (media) => (Uri.tryParse(media.config.url)?.host ?? '') == host,
      );
  expect(Uri.tryParse(media.config.url)?.host ?? '', host);
  expect(media.imageUrlBuilder?.call(media.post), '$host/media/$postId');
}

Future<void> _nextPage(WidgetTester tester) async {
  await tester.drag(find.byType(PageView).first, const Offset(-700, 0));
  await tester.pumpAndSettle();
}

class _LocalTagTypes implements TagTypeStore {
  @override
  Future<String?> getTagCategory(String siteHost, String tagName) async =>
      tagName == 'example' ? '1' : null;

  @override
  Future<void> clear() async {}

  @override
  Future<void> saveTag(tag_cache.TagInfo tagInfo) async {}

  @override
  Future<void> saveOrUpdateTagsBatch(List<tag_cache.TagInfo> tagInfos) async {}
}

class _Harness {
  _Harness({
    GoRouter? router,
    List<Override> overrides = const [],
    bool legacyVertical = false,
    this.direction = TextDirection.ltr,
    this.initialIndex = 0,
    this.posts,
    this.entries,
    this.onEntryDisplayed,
    this.entrySource,
    Future<ContentGroupDetails> Function(GroupMetadataKey)? loadGroupDetails,
    BooruRepository? repository,
    BooruGroupCapability? mediaCapability,
    List<BooruGroupCapability> groupCapabilities = const [],
    bool hasPremiumLayout = false,
    bool allowCustomize = false,
    BooruPostPresentation? postPresentation,
    StateProvider<MediaGroupState>? mediaState,
    bool reduceAnimations = true,
    bool hideOverlay = false,
    bool loadMedia = true,
    bool emptyFirstImage = false,
    bool invalidImage = false,
    bool loadOriginalOnZoom = false,
    bool darkTheme = false,
    List<BooruConfig>? configurations,
    PostQuality postQuality = PostQuality.high,
    HttpClientAdapter? imageAdapter,
    MediaUrlResolver? mediaResolver,
    VideoPlayerEngine? videoEngine,
    ImageCacheManager? imageCache,
    this.initialThumbnailUrl,
    ImageQuality thumbnailQuality = ImageQuality.automatic,
  }) : container = ProviderContainer(
         overrides: [
           if (loadGroupDetails != null)
             groupDetailsProvider.overrideWith(
               (ref, key) => loadGroupDetails(key),
             ),
           if (mediaState != null)
             mediaGroupProvider.overrideWith(
               (ref, entry) => ref.watch(mediaState),
             ),
           ...overrides,
           settingsNotifierProvider.overrideWith(
             () => SettingsNotifier(Settings.defaultSettings),
           ),
           miscDataStoreProvider.overrideWithValue(MemoryMiscDataStore()),
           if (router != null) routerProvider.overrideWithValue(router),
           settingsProvider.overrideWithValue(
             Settings.defaultSettings.copyWith(
               reduceAnimations: reduceAnimations,
               listing: Settings.defaultSettings.listing.copyWith(
                 imageQuality: thumbnailQuality,
               ),
               viewer: ImageViewerSettings.fromJson({
                 ...Settings.defaultSettings.viewer
                     .copyWith(
                       loadOriginalOnZoom: loadOriginalOnZoom,
                       videoPlayerEngine: videoEngine,
                       postQuality: postQuality,
                       postDetailsOverlayInitialState: hideOverlay
                           ? PostDetailsOverlayInitialState.hide
                           : PostDetailsOverlayInitialState.show,
                     )
                     .toJson(),
                 if (legacyVertical) 'swipeMode': 1,
               }),
             ),
           ),
           colorSchemeProvider.overrideWithValue(
             ColorScheme.fromSeed(
               seedColor: Colors.blue,
               brightness: darkTheme ? Brightness.dark : Brightness.light,
             ),
           ),
           initialSettingsBooruConfigProvider.overrideWithValue(_globalConfig),
           booruConfigProvider.overrideWith(
             () => BooruConfigNotifier(
               initialConfigs: configurations ?? _configs,
             ),
           ),
           globalBlacklistedTagsProvider.overrideWith(_EmptyBlacklist.new),
           contentEffectivePolicyProvider.overrideWith(
             (ref, profileId) => const AsyncData('test-empty-policy'),
           ),
           booruEngineRegistryProvider.overrideWith(_createEngineRegistry),
           booruGroupCapabilityProvider.overrideWith((ref, type) {
             if (groupCapabilities
                     .where((capability) => capability.engine == type)
                     .firstOrNull
                 case final capability?) {
               return capability;
             }
             if (mediaCapability != null && type == mediaCapability.engine) {
               return mediaCapability;
             }
             if (repository is _GalleryRepository &&
                 type == BooruType.danbooru) {
               return _galleryGroupCapability();
             }
             return ref
                 .watch(booruEngineRegistryProvider)
                 .getGroupCapability(type);
           }),
           booruPostPresentationProvider.overrideWith((ref, request) {
             return postPresentation ??
                 switch (request.data) {
                   DanbooruPostData() => DanbooruBuilder().postPresentation,
                   E621PostData() => E621Builder().postPresentation,
                   PixivPostData() => PixivBuilder().postPresentation,
                   _ => const GenericPostPresentation(),
                 };
           }),
           mediaUrlResolverProvider.overrideWith(
             (ref, config) =>
                 mediaResolver ??
                 _MediaResolver(
                   Uri.tryParse(config.url)?.host ?? '',
                   emptyFirstImage: emptyFirstImage,
                   postQuality: postQuality,
                 ),
           ),
           booruRepoProvider.overrideWith((ref, config) => repository),
           booruBuilderProvider.overrideWith((ref, config) => null),
           automaticMediaLoadingEnabledProvider.overrideWithValue(loadMedia),
           zoomStudyEnabledProvider.overrideWithValue(false),
           dioForWidgetProvider.overrideWith(
             (ref, config) =>
                 Dio(BaseOptions(baseUrl: 'https://images.example/'))
                   ..httpClientAdapter =
                       imageAdapter ?? _TestImageAdapter(invalidImage),
           ),
           mediaOverrideDioProvider.overrideWith(
             (ref, config) => Dio()
               ..httpClientAdapter =
                   imageAdapter ?? _TestImageAdapter(invalidImage),
           ),
           defaultImageCacheManagerProvider.overrideWithValue(
             imageCache ??
                 _NoImageCache(
                   invalidImage,
                   comicIds: (posts ?? _posts)
                       .where((post) => post.height > post.width * 4)
                       .map((post) => post.id)
                       .toSet(),
                 ),
           ),
           deviceInfoProvider.overrideWithValue(DeviceInfo.empty()),
           hasPremiumLayoutProvider.overrideWithValue(hasPremiumLayout),
           showPremiumFeatsProvider.overrideWithValue(allowCustomize),
           downloadServiceProvider.overrideWithValue(_DownloadService()),
           httpHeadersProvider.overrideWith((ref, config) => const {}),
           loggerProvider.overrideWithValue(const _Logger()),
           appPlatformProvider.overrideWithValue(AppPlatform.android),
           externalUrlLauncherProvider.overrideWithValue(
             RecordingExternalUrlLauncher(),
           ),
           favoriteRepoProvider.overrideWith(
             (ref, config) => EmptyFavoriteRepository(),
           ),
         ],
       );

  final ProviderContainer container;
  final TextDirection direction;
  final int initialIndex;
  final List<Post>? posts;
  final List<ViewerEntry>? entries;
  final ValueChanged<ViewerEntry>? onEntryDisplayed;
  final ViewerEntryLiveSource? entrySource;
  final String? initialThumbnailUrl;

  Widget build({
    ThemeData? theme,
    double? textScale,
    EdgeInsets? padding,
    bool withNavigationChrome = false,
  }) => UncontrolledProviderScope(
    container: container,
    child: BooruLocalization(
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: theme,
        builder: (context, child) =>
            // ignore: deprecated_member_use
            MaterialUiCompatibilityBridge(
              child: KurumiTheme(
                data: KurumiThemeData.fromMaterial(Theme.of(context)),
                child: withNavigationChrome
                    ? NavigationOverlayInsetsScope(
                        systemMediaQuery: MediaQuery.of(context),
                        extent: 64,
                        child: DestinationScope(
                          id: const DestinationId.app(AppDestination.bookmarks),
                          child: child!,
                        ),
                      )
                    : textScale == null && padding == null
                    ? child!
                    : MediaQuery(
                        data: MediaQuery.of(context).copyWith(
                          textScaler: textScale == null
                              ? null
                              : TextScaler.linear(textScale),
                          padding: padding,
                          viewPadding: padding,
                        ),
                        child: child!,
                      ),
              ),
            ),
        home: Directionality(
          textDirection: direction,
          child: MixedPostDetailsPage(
            onEntryDisplayed: onEntryDisplayed,
            posts: posts ?? _posts,
            entries: entries,
            entrySource: entrySource,
            initialIndex: initialIndex,
            initialThumbnailUrl: initialThumbnailUrl,
            scrollController: null,
            disclaimer: null,
          ),
        ),
      ),
    ),
  );

  Widget buildRouter(GoRouter router, {ThemeData? theme, double? textScale}) =>
      UncontrolledProviderScope(
        container: container,
        child: BooruLocalization(
          child: OKToast(
            child: MaterialApp.router(
              debugShowCheckedModeBanner: false,
              routerConfig: router,
              theme: theme,
              builder: (context, child) =>
                  // ignore: deprecated_member_use
                  MaterialUiCompatibilityBridge(
                    child: KurumiTheme(
                      data: KurumiThemeData.fromMaterial(Theme.of(context)),
                      child: textScale == null
                          ? child!
                          : MediaQuery(
                              data: MediaQuery.of(context).copyWith(
                                textScaler: TextScaler.linear(textScale),
                              ),
                              child: child!,
                            ),
                    ),
                  ),
            ),
          ),
        ),
      );

  var _disposed = false;
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    container.dispose();
  }
}

class _DeletingLocalLibrary implements LocalMediaLibrary {
  final deleted = <LocalMediaReference>[];

  @override
  BoorusamaPostLink? originalPost(LocalMediaItem item) => null;

  @override
  Future<void> delete(LocalMediaReference reference) {
    deleted.add(reference);
    return Future.value();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _EmptyBlacklist extends GlobalBlacklistedTagsNotifier {
  @override
  IList<BlacklistedTag> build() => <BlacklistedTag>[].lock;
}

Finder _comicButton(String label) => find.byWidgetPredicate(
  (widget) => widget is KurumiTooltip && widget.message == label,
);

String _visibleImageHost(WidgetTester tester) {
  final images = find.byType(RawPostDetailsImage<Post>);
  final center = tester.view.physicalSize.center(Offset.zero);
  for (var index = 0; index < images.evaluate().length; index++) {
    final current = images.at(index);
    if (tester.getRect(current).contains(center)) {
      final image = tester.widget<RawPostDetailsImage<Post>>(current);
      return Uri.parse(image.config.url).host;
    }
  }
  throw StateError('No image covers the viewer center');
}

Finder _zoomAction(String label) => find.byWidgetPredicate(
  (widget) =>
      widget is Semantics &&
      (widget.properties.customSemanticsActions?.keys.any(
            (action) => action.label == label,
          ) ??
          false),
);

void _invokeZoomAction(WidgetTester tester, String label) {
  final widget = tester.widget<Semantics>(_zoomAction(label));
  widget.properties.customSemanticsActions!.entries
      .singleWhere((entry) => entry.key.label == label)
      .value();
}

Future<void> _swipeOutwardAtRightEdge(
  WidgetTester tester, {
  bool settle = true,
  IconData? indicatorIcon,
  String? indicatorLabel,
}) async {
  await decodePump(tester);
  final width = tester.view.physicalSize.width;
  final transform = tester
      .widget<PostViewerTransformationScope>(
        find.byType(PostViewerTransformationScope),
      )
      .controller
      .transformationController;
  transform.value = Matrix4.diagonal3Values(2, 2, 1)
    ..setTranslationRaw(-width, -200, 0);
  await tester.pump();
  final drag = await tester.startGesture(
    Offset(width / 2, tester.view.physicalSize.height / 2),
  );
  await drag.moveBy(const Offset(-170, 0));
  if (indicatorIcon != null) {
    await tester.pump();
    final indicator = find.byWidgetPredicate(
      (widget) =>
          widget is Semantics && widget.properties.label == indicatorLabel,
    );
    expect(indicator, findsOneWidget);
    expect(
      find.descendant(of: indicator, matching: find.byIcon(indicatorIcon)),
      findsOneWidget,
    );
  }
  await drag.up();
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
  }
}

Future<void> _waitForCurrentImage(WidgetTester tester) async {
  LoadState? state;
  for (var attempt = 0; attempt < 5; attempt++) {
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pumpAndSettle();
    final currentPost = _detailsController(tester).currentPost.value;
    final media = tester
        .widgetList<PostMedia<Post>>(find.byType(PostMedia<Post>))
        .firstWhere((item) => item.post == currentPost);
    state = media.imageController?.loadState.value;
    if (state == LoadState.completed) return;
  }
  expect(state, LoadState.completed);
}

void _mobileViewport(
  WidgetTester tester, {
  Size size = const Size(400, 800),
}) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

final _liveInitial = <Post>[
  _post(
    id: 11,
    booruType: BooruType.danbooru,
    host: 'https://danbooru.example',
    data: _posts[0].booruData,
  ),
  _post(
    id: 22,
    booruType: BooruType.e621,
    host: 'https://e621.example',
    data: _posts[1].booruData,
  ),
];
final _liveNext = _post(
  id: 33,
  booruType: BooruType.pixiv,
  host: 'https://pixiv.example',
  data: _posts[2].booruData,
);

class _LiveRouteHarness {
  _LiveRouteHarness({
    required this.loadNext,
    this.hiddenUrls = const {},
    this.reduceAnimations = true,
  }) {
    grid = PostGridController<Post>(
      fetcher: (page) => page == 1
          ? TaskEither.right(
              PostResult(posts: _liveInitial, total: null, hasMore: true),
            )
          : TaskEither.tryCatch(
              () {
                requestedPages.add(page);
                return loadNext(requestedPages.length);
              },
              (error, _) => UnknownError(error: error, message: 'load failed'),
            ),
      blacklistedTagsFetcher: () async => const {},
      blacklistedUrlsFetcher: () async => hiddenUrls,
      mountedChecker: () => true,
      duplicateTracker: PostDuplicateTracker(),
      onError: (_) {},
      debounceDuration: Duration.zero,
    );
    router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) => Consumer(
            builder: (context, ref, _) => Scaffold(
              body: TextButton(
                onPressed: () => goToPostDetailsPageFromController(
                  ref: ref,
                  initialIndex: 1,
                  controller: grid,
                  initialThumbnailUrl: null,
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
        GoRoute(
          path: '/details',
          builder: (context, state) => InheritedDetailsContext<Post>(
            context: state.extra! as DetailsRouteContext<Post>,
            child: const CurrentPostDetailsPage<Post>(),
          ),
        ),
      ],
    );
    harness = _Harness(
      router: router,
      legacyVertical: true,
      reduceAnimations: reduceAnimations,
    );
  }

  final Future<PostResult<Post>> Function(int attempt) loadNext;
  final bool reduceAnimations;
  final Set<String> hiddenUrls;
  late final PostGridController<Post> grid;
  late final GoRouter router;
  late final _Harness harness;
  final requestedPages = <int>[];

  Widget build() => harness.buildRouter(router);

  var _disposed = false;
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    harness.dispose();
    router.dispose();
    grid.dispose();
  }
}

BooruEngineRegistry _createEngineRegistry(Ref ref) {
  final registry = BooruEngineRegistry();
  for (final components in [createDanbooru(), createE621(), createPixiv()]) {
    final booru = components.parser.parse();
    registry.register(
      booru.type,
      BooruEngine(
        booru: booru,
        builder: components.createBuilder(),
        repository: components.createRepository(ref),
        groupCapability: components.createGroupCapability?.call(ref),
      ),
    );
  }
  return registry;
}

final class _DownloadService implements DownloadService {
  @override
  Future<DownloadResult> download(DownloadOptions options) async =>
      DownloadEnqueued(DownloadTaskInfo(path: '', id: options.url));

  @override
  Future<bool> cancelAll(String group) async => true;

  @override
  Future<void> pauseAll(String group) async {}

  @override
  Future<void> resumeAll(String group) async {}
}

final class _Logger implements Logger {
  const _Logger();

  @override
  String getDebugName() => 'mixed post details test';

  @override
  void debug(String serviceName, String message, {String? sensitiveMessage}) {}

  @override
  void error(String serviceName, String message, {String? sensitiveMessage}) {}

  @override
  void info(String serviceName, String message, {String? sensitiveMessage}) {}

  @override
  void verbose(
    String serviceName,
    String message, {
    String? sensitiveMessage,
  }) {}

  @override
  void warn(String serviceName, String message, {String? sensitiveMessage}) {}
}

final _globalConfig = BooruConfig.defaultConfig(
  booruType: BooruType.gelbooru,
  url: 'https://global.example',
  customDownloadFileNameFormat: null,
);

final _configs =
    [
          BooruConfig.defaultConfig(
            booruType: BooruType.danbooru,
            url: 'https://danbooru.example',
            customDownloadFileNameFormat: null,
          ),
          BooruConfig.defaultConfig(
            booruType: BooruType.e621,
            url: 'https://e621.example',
            customDownloadFileNameFormat: null,
          ),
          BooruConfig.defaultConfig(
            booruType: BooruType.pixiv,
            url: 'https://pixiv.example',
            customDownloadFileNameFormat: null,
          ),
        ].indexed
        .map(
          (entry) => BooruConfig.fromJson({
            ...entry.$2.toJson(),
            'id': '00000000-0000-4000-8000-00000000000${entry.$1 + 1}',
          }),
        )
        .toList();

final _posts = <Post>[
  _post(
    id: 1,
    booruType: BooruType.danbooru,
    host: 'https://danbooru.example',
    data: const DanbooruPostData(
      lastCommentAt: null,
      upScore: 1,
      downScore: 0,
      favCount: 2,
      approverId: null,
      generalTags: {},
      metaTags: {},
      hasChildren: false,
      hasLarge: true,
      pixelHash: '',
    ),
  ),
  _post(
    id: 1,
    booruType: BooruType.e621,
    host: 'https://e621.example',
    data: const E621PostData(
      generalTags: {},
      metaTags: {},
      speciesTags: {},
      invalidTags: {},
      loreTags: {},
      upScore: 1,
      downScore: 0,
      favCount: 2,
      isFavorited: false,
      sources: [],
      description: '',
      videoVariants: [],
    ),
  ),
  _post(
    id: 1,
    booruType: BooruType.pixiv,
    host: 'https://pixiv.example',
    data: const PixivPostData(
      illustId: 3,
      pageIndex: 0,
      pageCount: 1,
      userId: 1,
      userName: 'user',
      userAccount: 'account',
      illustType: PixivIllustType.illust,
      totalBookmarks: 1,
      totalView: 2,
      aiType: 0,
      seriesTitle: null,
      isUgoira: false,
      isRestricted: false,
    ),
  ),
  _post(
    id: 1,
    booruType: BooruType.unknown,
    host: 'https://missing.example',
    data: const UnknownPostData(
      typeKey: 'unknown',
      schemaVersion: 9,
      custom: {},
      reason: UnknownPostDataReason.unsupportedVersion,
    ),
  ),
];

Post _post({
  required int id,
  required BooruType booruType,
  required String host,
  required BooruPostData data,
  int? uploaderId,
  double height = 100,
  double width = 100,
  Set<String>? artistTags,
  Set<String> tags = const {},
  Set<String>? characterTags,
  Set<String>? copyrightTags,
  String format = 'jpg',
  String videoUrl = '',
  double duration = 0,
}) => Post(
  origin: PostOrigin.fromSource(
    booruType: booruType,
    booruId: booruType.id,
    source: host,
  ),
  core: PostCoreData(
    id: id,
    thumbnailImageUrl: 'thumbnail-$id',
    sampleImageUrl: 'sample-$id',
    originalImageUrl: 'original-$id',
    videoUrl: videoUrl,
    videoThumbnailUrl: '',
    width: width,
    height: height,
    artistTags: artistTags,
    characterTags: characterTags,
    copyrightTags: copyrightTags,
    format: format,
    md5: 'md5-$id',
    fileSize: 1,
    duration: duration,
    tags: tags,
    rating: Rating.general,
    hasComment: false,
    isTranslated: false,
    hasParentOrChildren: false,
    source: PostSource.none(),
    score: 0,
    uploaderId: uploaderId,
  ),
  booruData: data,
);

final class _Presentation implements BooruPostPresentation {
  const _Presentation(this.name, {this.detailsHeight, this.commentary = false});

  final double? detailsHeight;
  final bool commentary;

  final String name;

  @override
  PostDetailsWrapperBuilder? get detailsWrapperBuilder => null;

  @override
  bool supports(BooruPostData data) => data.typeKey == name;

  @override
  PostDetailsUIBuilder detailsBuilder(Post post) => PostDetailsUIBuilder(
    preview: {
      DetailsPart.toolbar: (context) => _PresentationProbe(name: name),
    },
    full: {
      DetailsPart.toolbar: (context) => _PresentationProbe(name: name),
      if (commentary)
        DetailsPart.artistInfo: (context) => SliverToBoxAdapter(
          child: ArtistSection(
            commentary: ArtistCommentary(
              originalTitle: 'Post ${post.id}',
              originalDescription: 'Swipe this commentary',
              translatedTitle: '',
              translatedDescription: '',
            ),
            artistTags: const {},
            source: post.source,
          ),
        ),
      if (detailsHeight case final height?)
        DetailsPart.tags: (context) =>
            SliverToBoxAdapter(child: SizedBox(height: height)),
    },
  );
}

class _PresentationProbe extends ConsumerWidget {
  const _PresentationProbe({required this.name});

  final String name;

  @override
  Widget build(BuildContext context, WidgetRef ref) => SliverToBoxAdapter(
    child: Text('$name@${ref.watchConfig.url.replaceFirst('https://', '')}'),
  );
}

final class _MediaResolver implements MediaUrlResolver {
  const _MediaResolver(
    this.host, {
    this.emptyFirstImage = false,
    this.postQuality = PostQuality.high,
  });
  final PostQuality postQuality;

  final String host;
  final bool emptyFirstImage;

  @override
  String resolveMediaUrl(Post post, BooruConfigViewer config) =>
      emptyFirstImage && post.id == 1
      ? ''
      : postQuality == PostQuality.original
      ? post.originalImageUrl
      : '$host/media/${post.id}';

  @override
  double? resolveMediaAspectRatio(Post post, BooruConfigViewer config) =>
      post.aspectRatio;

  @override
  String resolveVideoUrl(Post post, BooruConfigViewer config) =>
      '$host/video/${post.id}';

  @override
  double? resolveVideoAspectRatio(Post post, BooruConfigViewer config) => 1;
}

final class _TestImageAdapter implements HttpClientAdapter {
  _TestImageAdapter(this.invalidImage, {this.bytes, this.onRequest});

  final bool invalidImage;
  final Uint8List? bytes;
  final void Function(RequestOptions)? onRequest;
  static final _png = File('assets/images/logo.png').readAsBytesSync();

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    onRequest?.call(options);
    return ResponseBody.fromBytes(
      invalidImage ? Uint8List.fromList([1, 2, 3]) : bytes ?? _png,
      200,
      headers: {
        Headers.contentTypeHeader: ['image/png'],
      },
    );
  }
}

final class _NoImageCache implements ImageCacheManager {
  _NoImageCache(this.invalidImage, {this.comicIds = const {}});

  final Set<int> comicIds;

  final bool invalidImage;

  @override
  FutureOr<String?> getCachedFilePath(String key, {Duration? maxAge}) => null;

  @override
  FutureOr<Uint8List?> getCachedFileBytes(String key, {Duration? maxAge}) =>
      invalidImage
      ? Uint8List.fromList([1, 2, 3])
      : comicIds.any((id) => key.endsWith('/$id') || key.endsWith('-$id'))
      ? comicPng
      : lowerPng;

  @override
  String generateCacheKey(String url, {String? customKey}) => url;

  @override
  Future<void> saveFile(String key, Uint8List bytes) async {}

  @override
  Future<void> clearAllCache() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

// A URL barrier controls payload delivery, while each actual HTTP request gets
// its own response stream. Adjacent-page preloads can request the staged URL.
class _ReplayableImageAdapter implements HttpClientAdapter {
  final pending = <String, Completer<Uint8List>>{};
  final requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final bytes =
        await (pending[options.uri.toString()] ??= Completer<Uint8List>())
            .future;
    return ResponseBody.fromBytes(
      bytes,
      200,
      headers: {
        Headers.contentTypeHeader: ['image/png'],
      },
    );
  }

  void complete(String url, Uint8List bytes) => pending[url]!.complete(bytes);

  @override
  void close({bool force = false}) {}
}

GroupViewerEntry _groupEntry(
  String occurrence,
  int id,
  BookmarkedPoolCategory category,
) => GroupViewerEntry(
  summary: ContentGroupSummary(
    reference: const ContentReferenceCodec().parse(
      engine: BooruType.danbooru,
      site: Uri.parse(_configs.first.url),
      kind: ContentKind.group,
      sourceKey: 'pool:$id',
    ),
    title: 'Pool $id',
    memberCount: 2,
    displayCategory: switch (category) {
      BookmarkedPoolCategory.series => 'series',
      BookmarkedPoolCategory.collection => 'collection',
      BookmarkedPoolCategory.unknown => null,
    },
  ),
  occurrenceId: occurrence,
  source: ViewerSourceBinding(_configs.first),
);

class _GalleryRepository extends BooruRepositoryDefault {
  const _GalleryRepository();
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

BooruGroupCapability _galleryGroupCapability() => BooruGroupCapability(
  engine: BooruType.danbooru,
  keyCodec: const BooruContentKeyCodec(BooruType.danbooru),
  createSource: (_, access) => _GalleryGroupSource(access),
  presentation: const _GalleryGroupPresentation(),
);

class _GalleryGroupSource extends ContentGroupSource {
  _GalleryGroupSource(this.access, {this.fetch});

  final Future<GroupMemberBatch> Function(GroupMemberQuery)? fetch;

  @override
  final ContentAccessContext access;

  @override
  TaskEither<BooruError, ContentGroupSummary> loadSummary(
    ContentReference reference,
  ) => TaskEither.right(ContentGroupSummary(reference: reference));

  @override
  TaskEither<BooruError, ContentGroupDetails> loadDetails(
    ContentReference reference,
  ) => TaskEither.right(
    ContentGroupDetails(summary: ContentGroupSummary(reference: reference)),
  );

  @override
  TaskEither<BooruError, GroupMemberBatch> loadMembers(
    GroupMemberQuery query,
  ) {
    final loader = fetch;
    if (loader != null) {
      return TaskEither(() async => Either.of(await loader(query)));
    }
    return TaskEither.right((
      page: ContentPage<GroupMember>(items: const [], total: 0),
      resolved: const <ContentEntry>[],
    ));
  }
}

class _GalleryGroupPresentation implements BooruGroupPresentation {
  const _GalleryGroupPresentation();

  @override
  bool supports(ContentGroupSummary summary) => true;

  @override
  GroupLayout layoutFor(ContentGroupSummary summary) => GroupLayout.memberGrid;

  @override
  String memberLabel(BuildContext context, ContentGroupSummary summary) =>
      'members';

  @override
  Widget buildCard(BuildContext context, ContentGroupSummary summary) =>
      const SizedBox.shrink();

  @override
  Widget buildDetails(BuildContext context, ContentGroupDetails details) {
    final entry = GroupViewerScope.maybeEntryOf(context)!;
    return CustomScrollView(
      slivers: [
        const ViewerEntryNavigationHeader(),
        SliverToBoxAdapter(child: Text('gallery-${entry.occurrenceId}')),
        SliverList.list(
          children: [
            for (var i = 0; i < 60; i++)
              SizedBox(height: 50, child: Text('member-$i')),
          ],
        ),
      ],
    );
  }
}

final class _PlaybackProbe implements BooruPlayer {
  var playing = false;
  var disposed = false;
  var plays = 0;
  @override
  bool get isPlaying => playing;
  @override
  Future<void> play() async {
    playing = true;
    plays++;
  }

  @override
  Future<void> pause() async {
    playing = false;
  }

  @override
  Future<void> dispose() async => disposed = true;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<void> _captureViewerModes(WidgetTester tester) async {
  final previousHitWarning = WidgetController.hitTestWarningShouldBeFatal;
  WidgetController.hitTestWarningShouldBeFatal = true;
  addTearDown(
    () => WidgetController.hitTestWarningShouldBeFatal = previousHitWarning,
  );
  await _loadViewerCaptureFonts(tester);
  final html = File('docs/designs/mockups/2026-11-10-unified-viewer.html')
      .readAsStringSync();
  final art = base64Decode(
    RegExp('data:image/[^;]+;base64,([A-Za-z0-9+/=]+)')
        .firstMatch(html)!
        .group(1)!,
  );
  final cases = [
    (
      name: 'square-414',
      viewport: const Size(414, 915),
      media: const Size(930, 926),
      scale: 1.0,
      bytes: art,
    ),
    (
      name: 'portrait-320',
      viewport: const Size(320, 800),
      media: const Size(2, 8),
      scale: 2.0,
      bytes: portraitPng,
    ),
    (
      name: 'panorama-landscape',
      viewport: const Size(844, 390),
      media: const Size(1200, 160),
      scale: 1.0,
      bytes:
          await tester.runAsync(() async {
            final recorder = ui.PictureRecorder();
            final canvas = ui.Canvas(recorder);
            canvas.drawRect(
              const Rect.fromLTWH(0, 0, 1200, 160),
              ui.Paint()..color = const Color(0xff49667d),
            );
            canvas.drawRect(
              const Rect.fromLTWH(0, 0, 400, 160),
              ui.Paint()..color = const Color(0xffceae8b),
            );
            canvas.drawRect(
              const Rect.fromLTWH(800, 0, 400, 160),
              ui.Paint()..color = const Color(0xff7b8e69),
            );
            final picture = recorder.endRecording();
            final image = await picture.toImage(1200, 160);
            final data = await image.toByteData(format: ui.ImageByteFormat.png);
            image.dispose();
            picture.dispose();
            return data!.buffer.asUint8List();
          }) ??
          Uint8List(0),
    ),
  ];
  final directory = Directory(_viewerCaptureDirectory)
    ..createSync(recursive: true);
  for (final item in cases) {
    tester.view.physicalSize = item.viewport;
    tester.view.devicePixelRatio = 1;
    tester.view.viewPadding = const FakeViewPadding(top: 24, bottom: 24);
    final post = _post(
      id: 1,
      booruType: BooruType.danbooru,
      host: 'https://danbooru.example',
      data: DanbooruPostData(
        lastCommentAt: null,
        upScore: 1,
        downScore: 0,
        favCount: 2,
        approverId: null,
        generalTags: {for (var i = 1; i <= 32; i++) 'reference_tag_$i'},
        metaTags: const {},
        hasChildren: false,
        hasLarge: true,
        pixelHash: '',
      ),
      tags: {for (var i = 1; i <= 32; i++) 'reference_tag_$i'},
      artistTags: {'punziebunnie'},
      width: item.media.width,
      height: item.media.height,
      characterTags: {'aerith_gainsborough', 'princess_peach'},
      copyrightTags: {'final_fantasy', 'super_mario'},
    );
    final harness = _Harness(
      posts: [post],
      darkTheme: true,
      hideOverlay: true,
      reduceAnimations: false,
      imageAdapter: _TestImageAdapter(false, bytes: item.bytes),
      imageCache: TestImageCache({}),
    );
    final boundaryKey = GlobalKey();
    try {
      await tester.pumpWidget(
        RepaintBoundary(
          key: boundaryKey,
          child: harness.build(
            theme: ThemeData(
              fontFamily: 'Roboto',
              colorScheme: harness.container.read(colorSchemeProvider),
            ),
            textScale: item.scale,
            padding: const EdgeInsets.only(top: 24, bottom: 24),
          ),
        ),
      );
      await tester.runAsync(
        () => pumpUntil(
          tester,
          () => tester
              .widgetList<PostMedia<Post>>(find.byType(PostMedia<Post>))
              .any(
                (media) =>
                    media.imageController?.imageInfo.value?.image.width ==
                    item.media.width,
              ),
          reason: 'capture media decoded',
        ),
      );
      await tester.pumpAndSettle();
      final pager = _pageViewController(tester);
      Future<void> capture(String mode) async {
        final boundary =
            boundaryKey.currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
        await tester.runAsync(() async {
          final image = await boundary.toImage();
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          image.dispose();
          await File(
            '${directory.path}/flutter-${item.name}-$mode.png',
          ).writeAsBytes(bytes!.buffer.asUint8List());
        });
      }

      expect(find.byType(KurumiInfoCircleIcon).hitTestable(), findsNothing);
      await capture('immersive');
      pager.showAllUI();
      await tester.pumpAndSettle();
      await capture('overlay');
      if (item.name == 'square-414') {
        final gesture = await tester.startGesture(const Offset(200, 560));
        await gesture.moveBy(const Offset(0, -100));
        await tester.pump();
        await capture('drag-early');
        await gesture.moveBy(const Offset(0, -160));
        await tester.pump();
        await capture('drag-late');
        await gesture.up();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 35));
        await capture('snap-mid');
        await tester.pumpAndSettle();
      }
      await pager.expandToSnapPoint();
      await tester.pumpAndSettle();
      await capture('details-top');
      final mediaHeight = tester
          .getSize(find.byKey(const ValueKey(('viewer-media', 0))))
          .height;
      await tester.scrollUntilVisible(
        find.text('File Details').hitTestable(),
        120,
        scrollable: find
            .descendant(
              of: find.byKey(const ValueKey(('viewer-details-scroll', 0))),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.tap(find.text('File Details'));
      await tester.pumpAndSettle();
      final scroll = tester
          .widget<CustomScrollView>(
            find.byKey(const ValueKey(('viewer-details-scroll', 0))),
          )
          .controller!;
      expect(
        scroll.position.maxScrollExtent,
        greaterThan(mediaHeight),
      );
      scroll.jumpTo(scroll.position.maxScrollExtent.clamp(0, 650));
      await tester.pumpAndSettle();
      await capture('details-scrolled');
      expect(tester.takeException(), isNull);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      harness.dispose();
      await tester.pump();
    }
  }
  tester.view.reset();
}

Future<void> _loadViewerCaptureFonts(WidgetTester tester) async {
  await tester.runAsync(() async {
    final configFile = File('.dart_tool/package_config.json');
    final packages =
        (jsonDecode(await configFile.readAsString())
                as Map<String, dynamic>)['packages']
            as List;
    final flutter = packages.cast<Map<String, dynamic>>().singleWhere(
      (p) => p['name'] == 'flutter',
    );
    final sdk = configFile.absolute.uri
        .resolve('${flutter['rootUri']}/')
        .resolve('../../');
    for (final font in [
      ('Roboto', 'Roboto-Regular.ttf'),
      ('MaterialIcons', 'MaterialIcons-Regular.otf'),
    ]) {
      await (FontLoader(font.$1)..addFont(
            File.fromUri(
              sdk.resolve('bin/cache/artifacts/material_fonts/${font.$2}'),
            ).readAsBytes().then(ByteData.sublistView),
          ))
          .load();
    }
    await (FontLoader('packages/material_symbols_icons/MaterialSymbolsOutlined')
          ..addFont(
            rootBundle.load(
              'packages/material_symbols_icons/lib/fonts/MaterialSymbolsOutlined.ttf',
            ),
          ))
        .load();
  });
}

Future<void> _capturePixivWorkModes(WidgetTester tester) async {
  await _loadViewerCaptureFonts(tester);
  final art = base64Decode(
    RegExp('data:image/[^;]+;base64,([A-Za-z0-9+/=]+)')
        .firstMatch(
          File('docs/designs/mockups/2026-11-10-unified-viewer.html')
              .readAsStringSync(),
        )!
        .group(1)!,
  );
  final directory = Directory(_viewerCaptureDirectory)
    ..createSync(recursive: true);
  final access = ContentAccessContext.profile(
    config: _configs[2],
    authEpoch: 1,
    policyEpoch: 1,
  );
  for (final (name, viewport, scale) in [
    ('pixiv-414', const Size(414, 915), 1.0),
    ('pixiv-320', const Size(320, 800), 2.0),
    ('pixiv-landscape', const Size(844, 390), 1.0),
  ]) {
    _mobileViewport(tester, size: viewport);
    tester.view.viewPadding = const FakeViewPadding(top: 24, bottom: 24);
    addTearDown(tester.view.resetViewPadding);
    final harness = _Harness(
      posts: const [],
      entries: [
        GroupViewerEntry(
          summary: pixivWorkSummary(works.work(), access),
          occurrenceId: 'capture',
          source: ViewerSourceBinding(_configs[2]),
        ),
      ],
      hideOverlay: true,
      darkTheme: true,
      reduceAnimations: false,
      imageAdapter: _TestImageAdapter(false, bytes: art),
      imageCache: TestImageCache({}),
      mediaCapability: BooruGroupCapability(
        engine: BooruType.pixiv,
        keyCodec: const BooruContentKeyCodec(BooruType.pixiv),
        presentation: const PixivWorkPresentation(),
        createSource: (_, actor) => PixivWorkSource(
          access: actor,
          fetchWork: (_) async => works.work(),
        ),
      ),
    );
    final key = GlobalKey();
    try {
      await tester.pumpWidget(
        RepaintBoundary(
          key: key,
          child: harness.build(
            theme: ThemeData(
              fontFamily: 'Roboto',
              colorScheme: harness.container.read(colorSchemeProvider),
            ),
            textScale: scale,
            padding: const EdgeInsets.only(top: 24, bottom: 24),
          ),
        ),
      );
      await tester.runAsync(
        () => pumpUntil(
          tester,
          () => tester
              .widgetList<PostMedia<Post>>(find.byType(PostMedia<Post>))
              .any(
                (media) =>
                    media.imageController?.loadState.value ==
                    LoadState.completed,
              ),
          reason: 'decoded Work Page',
        ),
      );
      await tester.pumpAndSettle();
      final pager = _pageViewController(tester);
      Future<void> capture(String mode) async {
        final boundary =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        await tester.runAsync(() async {
          final image = await boundary.toImage();
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          image.dispose();
          await File('${directory.path}/flutter-$name-$mode.png')
              .writeAsBytes(bytes!.buffer.asUint8List());
        });
      }

      await capture('immersive');
      pager.showAllUI();
      await tester.pumpAndSettle();
      expect(
        find.byType(PixivPostFavoriteToolbar),
        findsWidgets,
      );
      await capture('overlay');
      await pager.expandToSnapPoint();
      await tester.pumpAndSettle();
      expect(
        find.byType(PixivPostFavoriteToolbar),
        findsWidgets,
      );
      await capture('details');
      await tester.pump(const Duration(seconds: 3));
      await tester.pump(const Duration(milliseconds: 180));
      await capture('details-counter-expired');
      expect(tester.takeException(), isNull);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      harness.dispose();
      await tester.pump();
    }
  }
}

final class _PageImageAdapter extends _TestImageAdapter {
  _PageImageAdapter() : super(false);
  final requests = <String>[];
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final url = options.uri.toString();
    requests.add(url);
    return ResponseBody.fromBytes(
      url.endsWith('/media/120000') ? portraitPng : targetPng,
      200,
      headers: {
        Headers.contentTypeHeader: ['image/png'],
      },
    );
  }
}

class _ViewerBookmarks extends BookmarkLibraryNotifier {
  @override
  Future<BookmarkLibraryState> build() async => BookmarkLibraryState(
    bookmarks: const [],
    groups: const [],
    records: const [],
  );
}

({_Harness harness, GroupViewerEntry entry}) _relatedReadingFixture({
  bool reducedMotion = true,
  bool hideOverlay = false,
  bool? profileHideOverlay,
  Future<void>? orderGate,
  int memberCount = 3,
  int? targetPageSize,
  void Function(int)? onTargetPage,
  HttpClientAdapter? imageAdapter,
  PostQuality postQuality = PostQuality.high,
}) {
  final config = profileHideOverlay == null
      ? _configs.first
      : _configs.first.copyWith(
          viewerConfigs: () => ViewerConfigs(
            enable: true,
            settings: Settings.defaultSettings.viewer.copyWith(
              postDetailsOverlayInitialState: profileHideOverlay
                  ? PostDetailsOverlayInitialState.hide
                  : PostDetailsOverlayInitialState.show,
            ),
          ),
        );
  final reference = const ContentReferenceCodec().parse(
    engine: BooruType.danbooru,
    site: Uri.parse(config.url),
    kind: ContentKind.group,
    sourceKey: 'related:1',
  );
  final entry = GroupViewerEntry(
    summary: ContentGroupSummary(reference: reference),
    occurrenceId: 'related-followup',
    source: ViewerSourceBinding(config),
  );
  return (
    entry: entry,
    harness: _Harness(
      posts: const [],
      entries: [entry],
      reduceAnimations: reducedMotion,
      configurations: [config, ..._configs.skip(1)],
      hideOverlay: hideOverlay,
      imageAdapter: imageAdapter,
      postQuality: postQuality,
      overrides: [bookmarkProvider.overrideWith(_ViewerBookmarks.new)],
      mediaCapability: BooruGroupCapability(
        engine: BooruType.danbooru,
        keyCodec: const BooruContentKeyCodec(BooruType.danbooru),
        presentation: const DanbooruGroupPresentation(),
        createSource: (_, access) => _ReadingGroupSource(
          access,
          entry.summary,
          orderGate: orderGate,
          memberCount: memberCount,
          targetPageSize: targetPageSize,
          onTargetPage: onTargetPage,
        ),
      ),
    ),
  );
}

class _ReadingGroupSource extends ContentGroupSource {
  _ReadingGroupSource(
    this.access,
    this.summary, {
    this.orderGate,
    this.detailsGate,
    this.memberCount = 3,
    this.summaries = const {},
    this.targetPageSize,
    this.onTargetPage,
    this.onMemberQuery,
  });
  @override
  final ContentAccessContext access;
  final ContentGroupSummary summary;
  final Map<ContentReference, ContentGroupSummary> summaries;
  final Future<void>? orderGate;
  final Future<void>? detailsGate;
  final int memberCount;
  final int? targetPageSize;
  final void Function(int)? onTargetPage;
  final void Function(GroupMemberQuery)? onMemberQuery;
  var fail = false;
  @override
  TaskEither<BooruError, ContentGroupSummary> loadSummary(
    ContentReference reference,
  ) => TaskEither.right(summaries[reference] ?? summary);
  @override
  TaskEither<BooruError, ContentGroupDetails> loadDetails(
    ContentReference reference,
  ) => TaskEither.tryCatch(
    () async {
      await detailsGate;
      return ContentGroupDetails(summary: summaries[reference] ?? summary);
    },
    (error, _) =>
        UnknownError(error: error, message: 'Fixture metadata failed'),
  );
  @override
  TaskEither<BooruError, GroupMemberBatch> loadMembers(GroupMemberQuery query) {
    onMemberQuery?.call(query);
    if (fail) {
      return TaskEither.left(
        UnknownError(
          error: StateError('fixture'),
          message: 'Fixture member load failed',
        ),
      );
    }
    final posts = [
      for (var i = 0; i < 2; i++)
        _post(
          id: i + 1,
          booruType: BooruType.danbooru,
          host: access.baseUrl.toString(),
          data: _posts.first.booruData,
        ).copyWith(
          origin: PostOrigin.fromSource(
            booruType: BooruType.danbooru,
            booruId: BooruType.danbooru.id,
            source: access.baseUrl.toString(),
            profileIdHint: access.key.profileId,
          ),
        ),
    ];
    final members = [
      for (var i = 0; i < memberCount; i++)
        GroupMember(
          reference: const ContentReferenceCodec().fromPost(
            posts[i % 2],
            site: access.baseUrl,
          )!,
          memberKey: 'slot:$i',
          availability: MemberAvailability.available,
        ),
    ];
    final reverse = query.orderKey == 'newest' || query.orderKey == 'latest';
    final offset = int.tryParse(query.cursor?.token ?? '') ?? 0;
    final size = reverse ? (targetPageSize ?? memberCount) : memberCount;
    final end = offset + size;
    final ordered = (reverse ? members.reversed : members)
        .skip(offset)
        .take(size)
        .toList();
    final identities = ordered
        .map((member) => member.reference.identity)
        .toSet();
    final batch = (
      page: ContentPage(
        items: ordered,
        total: memberCount,
        next: end < memberCount ? ContentCursor('$end') : null,
      ),
      resolved: [
        for (final post in posts)
          if (const ContentReferenceCodec().fromPost(
                post,
                site: access.baseUrl,
              )
              case final ref? when identities.contains(ref.identity))
            PostContentEntry(reference: ref, post: post),
      ],
    );
    return TaskEither.tryCatch(
      () async {
        if (reverse) {
          onTargetPage?.call(offset);
          await orderGate;
        }
        return batch;
      },
      (error, _) => UnknownError(error: error, message: 'Fixture order failed'),
    );
  }
}

final _captionPreview = find.byWidgetPredicate(
  (widget) => widget is CustomPaint && widget.painter is CaptionPainter,
);

CaptionPainter _captionPainter(WidgetTester tester) =>
    tester.widget<CustomPaint>(_captionPreview).painter! as CaptionPainter;

Future<void> _waitForCaption(WidgetTester tester) async {
  await tester.runAsync(
    () => pumpUntil(
      tester,
      () => _captionPreview.evaluate().isNotEmpty,
      reason: 'caption preview decoded',
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _openCaptionFromViewer(WidgetTester tester) async {
  await tester.pumpAndSettle();
  await _pageViewController(tester).expandToSnapPoint();
  await tester.pumpAndSettle();
  await tester.tap(find.byIcon(Icons.more_horiz).hitTestable().first);
  await tester.pumpAndSettle();
  final action = find.text('Remix').hitTestable();
  expect(action, findsOneWidget);
  await tester.runAsync(() async {
    await tester.tap(action);
    await pumpUntil(
      tester,
      () => find.byType(CaptionEditorPage).evaluate().isNotEmpty,
      reason: 'editor opened from the Viewer menu',
    );
  });
}

GoRouter _captionViewerRouter(Post initial) {
  Widget viewer(List<Post> posts) => MixedPostDetailsPage(
    posts: posts,
    initialIndex: 0,
    initialThumbnailUrl: null,
    scrollController: null,
    disclaimer: null,
  );
  return GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (_, _) => viewer([initial]),
        routes: [boorusamaPostLinkRoute()],
      ),
      GoRoute(
        path: '/details',
        builder: (_, state) =>
            viewer((state.extra! as DetailsRouteContext<Post>).posts),
      ),
    ],
  );
}

class _CaptionTransport implements HttpClientAdapter {
  _CaptionTransport(this.load);

  final Future<ResponseBody> Function(RequestOptions) load;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) => load(options);

  @override
  void close({bool force = false}) {}
}

Offset _captionPoint(WidgetTester tester, ImageCaption caption) {
  final painter = _captionPainter(tester);
  final stage = tester.getRect(_captionPreview);
  final image = captionImageSize(painter.image);
  final fitted = painter.camera.imageRect(stage.size, image);
  final layout = CaptionLayout(caption, image);
  try {
    return stage.topLeft +
        fitted.topLeft +
        layout.center * (fitted.width / image.width);
  } finally {
    layout.dispose();
  }
}

class _RemixFileSystem implements AppFileSystem {
  _RemixFileSystem(this.root);

  final String root;
  var temporaryReads = 0;

  @override
  Future<String?> getTemporaryPath() async {
    temporaryReads++;
    return root;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _RemixScopes extends ContentAccessScopes {
  _RemixScopes(this.revoked, this.id);
  final StateProvider<bool> revoked;
  final String id;

  @override
  Map<String, ContentProfileScope> build() {
    final scopes = super.build();
    return ref.watch(revoked) ? ({...scopes}..remove(id)) : scopes;
  }
}

class _RemixGifEncoder implements GifEncoderBackend {
  _RemixGifEncoder(
    this.input, {
    this.long = false,
    this.conversionGate,
    this.inspectionGate,
  });

  final Future<void>? inspectionGate;
  final Future<void>? conversionGate;

  final bool long;

  final Uint8List input;
  var inspections = 0;
  var conversions = 0;
  Uint8List? expectedOutput;
  String? outputPath;

  @override
  Future<GifSourceMetadata> inspect(
    String path, {
    required CancelToken cancelToken,
  }) async {
    expect(await File(path).readAsBytes(), orderedEquals(input));
    inspections++;
    if (inspectionGate != null) await inspectionGate;
    return GifSourceMetadata(
      duration: Duration(seconds: long ? 26 : 2),
      complete: true,
      width: 32,
      height: 24,
      rotationDegrees: 0,
      sampleAspectRatio: 1,
      frameRate: long ? 24 : 12,
    );
  }

  @override
  Future<void> encode(
    GifEncodeRequest request, {
    required CancelToken cancelToken,
    void Function(double?)? onProgress,
  }) async {
    expect(await File(request.sourcePath).readAsBytes(), orderedEquals(input));
    conversions++;
    await conversionGate;
    expect(cancelToken.isCancelled, isFalse);
    final plan = request.plan;
    final encoder = image_tools.GifEncoder();
    final frames =
        (plan.duration.inMicroseconds / 1000000 * plan.encodedSourceFrameRate)
            .ceil();
    final delay = 100 / plan.encodedPlaybackFrameRate;
    for (var index = 0; index < frames; index++) {
      final frame = image_tools.Image(width: plan.width, height: plan.height);
      image_tools.fill(
        frame,
        color: image_tools.ColorRgb8(20 + index % 220, 100, 150),
      );
      encoder.addFrame(
        frame,
        duration: ((index + 1) * delay).round() - (index * delay).round(),
      );
    }
    final bytes = encoder.finish();
    if (bytes == null) throw StateError('The test GIF has no frames.');
    expectedOutput = bytes;
    outputPath = request.outputPath;
    await File(request.outputPath).writeAsBytes(bytes);
  }

  @override
  Future<GifOutputValidation> validateOutput(
    GifEncodeRequest request, {
    required CancelToken cancelToken,
  }) async => inspectGifOutput(await File(request.outputPath).readAsBytes());
}

const _remixCaptureDirectory = String.fromEnvironment('REMIX_CAPTURE_DIR');

Future<void> _renderRemixResult(WidgetTester tester) async {
  await tester.runAsync(() async {
    await tester.tap(find.text('Preview').hitTestable());
    await pumpUntil(
      tester,
      () => find.text('Remix Ready').evaluate().isNotEmpty,
      reason: 'encoded preview before import',
    );
  });
}

Future<void> _saveRemixResult(WidgetTester tester, {bool fail = false}) async {
  final save = find.widgetWithText(FilledButton, 'Save to Local Media');
  final toast = find.byKey(const ValueKey('kurumi-success-toast'));
  await tester.ensureVisible(save);
  await tester.pump();
  await tester.runAsync(() async {
    await tester.tap(save.hitTestable());
    await pumpUntil(
      tester,
      () => fail
          ? find.text('Could not update Local Media').evaluate().isNotEmpty
          : _remixResultOpen.evaluate().isNotEmpty &&
                toast.evaluate().isNotEmpty,
      reason: 'explicit import outcome',
    );
  });
  expect(find.byType(SnackBar), findsNothing);
  if (!fail) {
    expect(toast, findsOneWidget);
    dismissAllToast();
    await tester.pump();
  }
}

Finder get _remixResultOpen => find.descendant(
  of: find.byType(RemixResult),
  matching: find.text('Open in Local Media'),
);

Future<void> _openSavedRemixItem(
  WidgetTester tester,
  LocalMediaItem item,
) async {
  final open = find.byType(RemixResult).evaluate().isNotEmpty
      ? _remixResultOpen
      : find.descendant(
          of: find.byType(GifEditorPage),
          matching: find.text('Open in Local Media'),
        );
  await tester.ensureVisible(open);
  await tester.pumpAndSettle();
  await tester.runAsync(() async {
    await tester.tap(open.hitTestable());
    await pumpUntil(
      tester,
      () {
        final viewer = find.byType(MixedPostDetailsPage);
        return viewer.evaluate().length == 1 &&
            tester.widget<MixedPostDetailsPage>(viewer).posts.single.id ==
                item.id &&
            tester
                .widgetList<ExtendedRawImage>(find.byType(ExtendedRawImage))
                .any((image) => image.image?.width == item.probe.width);
      },
      reason: 'exact saved Local Media item is decoded',
    );
  });
}

Future<void> _shareUnsavedRemix(WidgetTester tester, bool animated) async {
  final temporary = Directory.systemTemp.createTempSync('remix-share-test');
  final messenger = tester.binding.defaultBinaryMessenger;
  const share = MethodChannel('dev.fluttercommunity.plus/share');
  const path = MethodChannel('plugins.flutter.io/path_provider');
  Uint8List? bytes;
  String? mime;
  messenger.setMockMethodCallHandler(path, (_) async => temporary.path);
  messenger.setMockMethodCallHandler(share, (call) async {
    final arguments = call.arguments as Map;
    mime = (arguments['mimeTypes'] as List).single as String;
    bytes = await File((arguments['paths'] as List).single as String)
        .readAsBytes();
    return 'test';
  });
  try {
    final preview = find.byWidgetPredicate(
      (w) => w is Image && w.semanticLabel == 'Image Preview',
    );
    final provider = tester.widget<Image>(preview).image as ResizeImage;
    final button = find.widgetWithText(OutlinedButton, 'Share');
    await tester.ensureVisible(button);
    await tester.pump();
    await tester.runAsync(() async {
      await tester.tap(button.hitTestable());
      await pumpUntil(
        tester,
        () => bytes != null,
        reason: 'share encoded result bytes',
      );
    });
    expect(mime, animated ? 'image/gif' : 'image/jpeg');
    expect(bytes, (provider.imageProvider as MemoryImage).bytes);
  } finally {
    messenger.setMockMethodCallHandler(share, null);
    messenger.setMockMethodCallHandler(path, null);
    temporary.deleteSync(recursive: true);
  }
}

Future<void> _captureRemix(
  WidgetTester tester,
  GlobalKey key,
  String name,
) async {
  if (_remixCaptureDirectory.isEmpty) return;
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pump();
  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final semantics = boundary.owner?.semanticsOwner?.rootSemanticsNode;
  await tester.runAsync(() async {
    if (semantics != null) {
      await File('$_remixCaptureDirectory/$name.txt')
          .writeAsString(semantics.toStringDeep());
    }
    final capture = await boundary.toImage();
    try {
      final png = (await capture.toByteData(format: ui.ImageByteFormat.png))!;
      await File('$_remixCaptureDirectory/$name').writeAsBytes(
        png.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes),
      );
    } finally {
      capture.dispose();
    }
  });
}

Future<ThemeData?> _remixCaptureTheme(WidgetTester tester) async {
  if (_remixCaptureDirectory.isEmpty) return null;
  await _loadViewerCaptureFonts(tester);
  await tester.runAsync(() async {
    for (final font in CaptionFont.values.skip(3)) {
      await (FontLoader(
        font.family,
      )..addFont(rootBundle.load('assets/remix/${font.family}.ttf'))).load();
    }
    for (final (family, name) in [
      ('sans-serif', 'DejaVuSans-Bold.ttf'),
      ('serif', 'DejaVuSerif-Bold.ttf'),
      ('monospace', 'DejaVuSansMono-Bold.ttf'),
    ]) {
      final font = File('/usr/share/fonts/truetype/dejavu/$name');
      if (font.existsSync()) {
        await (FontLoader(
          family,
        )..addFont(font.readAsBytes().then(ByteData.sublistView))).load();
      }
    }
  });
  return ThemeData(
    fontFamily: 'Roboto',
    fontFamilyFallback: const ['sans-serif'],
  );
}

class _OriginalPostRepo implements PostRepository<Post> {
  _OriginalPostRepo(this.post);
  final Post post;
  var offline = false;
  Future<void>? hold;
  var requests = 0;

  @override
  PostOrError<Post> getPost(PostId id, {PostFetchOptions? options}) {
    expect(id, PostId.from(post.sitePostId!));
    requests++;
    return TaskEither(() async {
      await hold;
      if (offline) {
        return Either.left(
          AppError(type: AppErrorType.cannotReachServer, message: 'offline'),
        );
      }
      return Either.of(post);
    });
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
