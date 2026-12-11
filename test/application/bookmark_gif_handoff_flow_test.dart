import 'dart:io';

import 'package:boorusama/core/content/content_media_dio.dart';
import 'package:boorusama/core/changelogs/notifier.dart';
import 'package:boorusama/core/changelogs/providers.dart';
import 'package:boorusama/core/developer_options/providers.dart';
import 'package:boorusama/core/http/client/providers.dart';
import 'package:boorusama/core/images/providers.dart';
import 'package:boorusama/core/images/types.dart';
import 'package:boorusama/core/posts/listing/types.dart';
import 'package:boorusama/foundation/info/device_info.dart';
import 'package:dio/dio.dart';

import '../core/posts/details/progressive_image_test_utils.dart';
import '../core/posts/listing/grid_gif_handoff_test_utils.dart';
import '../core/posts/listing/large_grid_gif_fixture.dart';

import 'package:boorusama/core/bookmarks/src/pages/bookmark_group_browser_page.dart';
import 'package:boorusama/core/bookmarks/src/providers/bookmark_provider.dart';
import 'package:boorusama/core/bookmarks/src/types/bookmark_group.dart';
import 'package:boorusama/core/bookmarks/src/types/bookmark_library_state.dart';
import 'package:boorusama/core/bookmarks/src/types/post_bookmark.dart';
import 'package:boorusama/core/posts/post/types.dart';
import 'package:boorusama/core/settings/providers.dart';
import 'package:boorusama/core/settings/types.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kurumi/material.dart';

import 'support/app_flow_finders.dart';
import 'support/fake_booru_backend.dart';
import 'support/headless_app_harness.dart';

const _groupId = '10000000-0000-4000-8000-000000000001';

void main() {
  final binding = GridDecodeBinding();

  testWidgets('a saved Bookmark Group GIF keeps its poster until playback', (
    tester,
  ) async {
    const original = 'https://bookmark-transition.test/original.gif';
    const poster = 'https://bookmark-transition.test/poster.png';
    final gif = largeGridGif(frameCount: 2, distinctFrames: true)
      ..setAll(13, [255, 255, 0, 0, 255, 0]);
    final gate = GridCodecGate(gif.length, fail: false);
    await tester.runAsync(() async {
      final directory = await Directory.systemTemp.createTemp(
        'bookmark-gif-handoff-',
      );
      final cache = HeldGridReadCache(() => directory.path, original);
      final adapter = ControlledImageAdapter();
      final dio = Dio()..httpClientAdapter = adapter;
      addTearDown(
        () => tester.runAsync(() async {
          dio.close(force: true);
          await cache.drain();
          await cache.dispose();
          await directory.delete(recursive: true);
        }),
      );
      binding.codecGate = gate;
      try {
        await cache.saveFile(cache.generateCacheKey(original), gif);
        await cache.saveFile(cache.generateCacheKey(poster), lowerPng);
        final backend = FakeBooruBackend();
        final config = backend.config;
        final now = DateTime.utc(2026);
        final library = BookmarkLibraryState(
          bookmarks: [
            PostBookmark(
              id: 101,
              booruId: config.booruId,
              createdAt: now,
              updatedAt: now,
              thumbnailUrl: poster,
              sampleUrl: original,
              originalUrl: original,
              sourceUrl: config.url,
              width: 100,
              height: 100,
              md5: '',
              tags: const {},
              realSourceUrl: null,
              format: 'gif',
              imageUrlResolver: const DefaultImageUrlResolver(),
              postId: 101,
              metadata: const {},
            ),
          ],
          groups: [
            BookmarkGroup(
              id: _groupId,
              name: 'Saved GIFs',
              bookmarkIds: const {101},
            ),
          ],
        );
        final harness = await HeadlessAppHarness.mount(
          tester,
          booruBackend: backend,
          viewportSize: kMobileViewport,
          additionalOverrides: [
            bookmarkProvider.overrideWith(() => _SavedBookmarks(library)),
            changelogVisibilityNotifierProvider.overrideWith(
              _HiddenChangelog.new,
            ),
            automaticMediaLoadingEnabledProvider.overrideWithValue(true),
            imageListingSettingsProvider.overrideWithValue(
              Settings.defaultSettings.listing.copyWith(
                imageQuality: ImageQuality.highest,
                animatedPostsDefaultState: AnimatedPostsDefaultState.autoplay,
              ),
            ),
            contentMediaDioProvider.overrideWith((ref, _) => dio),
            dioForWidgetProvider.overrideWith((ref, _) => dio),
            mediaOverrideDioProvider.overrideWith((ref, _) => dio),
            httpHeadersProvider.overrideWith((ref, _) => const {}),
            defaultImageCacheManagerProvider.overrideWithValue(cache),
            deviceInfoProvider.overrideWithValue(DeviceInfo.empty()),
          ],
        );
        await harness.pumpUntilFound(tester, postTile(101));
        Navigator.of(tester.element(postTile(101))).push(
          MaterialPageRoute<void>(
            builder: (_) => const BookmarkGroupBrowserPage(groupId: _groupId),
          ),
        );
        await harness.pumpUntilFound(
          tester,
          find.byType(BookmarkGroupBrowserPage),
        );
        await harness.settle(tester);
        final grid = find.descendant(
          of: find.byType(BookmarkGroupBrowserPage),
          matching: postTile(101),
        );
        await waitForPixel(tester, [255, 0, 0, 255], within: grid);
        cache.releaseRead.complete();
        await pumpUntil(
          tester,
          () => gate.started,
          reason: 'saved group GIF awaiting its first decoded frame',
        );
        await tester.pump(const Duration(milliseconds: 16));
        await waitForPixel(tester, [255, 0, 0, 255], within: grid);
        gate.release.complete();
        await waitForPixel(tester, [255, 255, 0, 255], within: grid);
        await waitForPixel(tester, [0, 255, 0, 255], within: grid);
        expect(
          adapter.requests.where(
            (request) => request.uri.host == 'bookmark-transition.test',
          ),
          isEmpty,
        );
        expect(tester.takeException(), isNull);
      } finally {
        if (!cache.releaseRead.isCompleted) cache.releaseRead.complete();
        if (!gate.release.isCompleted) gate.release.complete();
        binding.codecGate = null;
      }
    });
  });
}

final class _HiddenChangelog extends ChangelogVisibilityNotifier {
  @override
  Future<bool> build() async => false;
}

final class _SavedBookmarks extends BookmarkLibraryNotifier {
  _SavedBookmarks(this.library);

  final BookmarkLibraryState library;

  @override
  BookmarkLibraryState build() => library;
}
