import 'package:boorusama/boorus/danbooru/posts/post/src/danbooru_post_codec.dart';
import 'package:boorusama/core/bookmarks/src/providers/bookmark_read_access.dart';
import 'package:boorusama/core/cache/misc_data_store.dart';
import 'package:boorusama/core/bookmarks/src/types/bookmark_mirror_state.dart';
import 'package:boorusama/core/bookmarks/src/widgets/bookmark_scroll_view.dart';
import 'package:boorusama/core/bookmarks/src/services/bookmark_seen_projection.dart';
import 'package:boorusama/core/bookmarks/src/widgets/bookmark_seen_filter.dart';
import 'package:boorusama/core/backups/mitemite/seen_state.dart';
import 'package:boorusama/core/backups/mitemite/protocol.dart';
import 'package:scroll_to_index/scroll_to_index.dart';
import 'package:boorusama/core/blacklists/providers.dart';
import 'package:boorusama/core/blacklists/src/types/blacklisted_tag.dart';
import 'package:boorusama/core/content/content_access_provider.dart';
import 'package:boorusama/core/content/content_access.dart';
import 'package:boorusama/core/content/anonymous_read_scope.dart';
import 'package:boorusama/core/content/anonymous_source_policy.dart';
import 'package:boorusama/core/content/content_media_access.dart';
import 'package:boorusama/core/posts/details/src/providers/viewer_source_access_provider.dart';
import 'package:boorusama/core/bookmarks/src/services/bookmark_hierarchy_conversion.dart';
import 'package:uuid/uuid.dart';
import 'package:boorusama/core/groups/folder_tree.dart';
import 'package:boorusama/core/config_widgets/website_logo.dart';

import '../search/following_topics/topic_test_utils.dart';

import 'package:selection_mode/selection_mode.dart';
import 'package:boorusama/core/posts/listing/types.dart';
import 'package:boorusama/core/widgets/multi_select_button.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:flutter/foundation.dart';
import 'package:boorusama/core/bookmarks/src/providers/local_providers.dart';
import 'package:boorusama/core/bookmarks/src/widgets/bookmark_search_bar.dart';
import 'package:boorusama/foundation/networking.dart';
import 'package:boorusama/foundation/filesystem.dart';
import 'package:boorusama/foundation/platform.dart';
import 'package:boorusama/foundation/url_launcher.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:boorusama/core/themes/colors/providers.dart';
import 'package:cache_manager/cache_manager.dart';
import 'package:dio/dio.dart';
import 'package:extended_image/src/image/raw_image.dart';
import 'package:boorusama/core/images/providers.dart';
import 'package:boorusama/core/images/booru_image.dart';
import 'package:boorusama/foundation/info/device_info.dart';
import 'package:boorusama/core/bookmarks/src/pages/bookmark_group_browser_page.dart';
import 'package:boorusama/core/bookmarks/src/pages/bookmark_page.dart';

import '../posts/details/progressive_image_test_utils.dart';
import '../../application/support/fake_image_dio.dart';
import '../../support/fakes/memory_app_file_system.dart';
import '../../support/fakes/test_platform_services.dart';

// Dart imports:
import 'dart:async';
import 'dart:io';

// Flutter imports:
import 'package:material_ui/material_ui.dart';

// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:foundation/foundation.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:visibility_detector/visibility_detector.dart';

// Project imports:
import 'package:boorusama/boorus/gelbooru_v2/posts/post_data.dart';
import 'package:boorusama/boorus/gelbooru_v2/posts/post_codec.dart';
import 'package:boorusama/core/bookmarks/src/providers/bookmark_provider.dart';
import 'package:boorusama/core/bookmarks/src/pages/bookmark_details_page.dart';
import 'package:boorusama/core/bookmarks/src/data/bookmark_convert.dart';
import 'package:boorusama/core/bookmarks/src/data/providers.dart';
import 'package:boorusama/core/bookmarks/src/data/hive/bookmark_hive_object.dart';
import 'package:boorusama/core/bookmarks/src/data/hive/bookmark_group_hive_object.dart';
import 'package:boorusama/core/bookmarks/src/data/hive/bookmark_group_repository_hive.dart';
import 'package:boorusama/core/bookmarks/src/data/hive/repository.dart';
import 'package:boorusama/core/hive/hive_adapters.dart';
import 'package:boorusama/core/bookmarks/types.dart';
import 'package:boorusama/core/boorus/booru/types.dart';
import 'package:boorusama/core/boorus/engine/providers.dart';
import 'package:boorusama/core/boorus/engine/types.dart';
import 'package:boorusama/core/configs/config/providers.dart';
import 'package:boorusama/core/configs/config/types.dart';
import 'package:boorusama/core/configs/manage/providers.dart';
import 'package:boorusama/core/developer_options/providers.dart';
import 'package:boorusama/core/errors/types.dart';
import 'package:boorusama/core/downloads/downloader/providers.dart';
import 'package:boorusama/core/downloads/downloader/types.dart';
import 'package:boorusama/core/http/client/providers.dart';
import 'package:boorusama/core/posts/details/providers.dart';
import 'package:boorusama/core/posts/details/types.dart';
import 'package:boorusama/core/posts/details/widgets.dart';
import 'package:boorusama/core/posts/details_parts/types.dart';
import 'package:boorusama/core/posts/favorites/providers.dart';
import 'package:boorusama/core/posts/favorites/src/data/providers.dart';
import 'package:boorusama/core/posts/listing/providers.dart';
import 'package:boorusama/core/posts/listing/widgets.dart';
import 'package:boorusama/core/posts/post/providers.dart';
import 'package:boorusama/core/posts/post/types.dart';

import '../../support/fakes/bookmark_test_storage.dart';
import '../../support/fakes/test_post.dart';

import 'package:boorusama/core/posts/rating/types.dart';
import 'package:boorusama/core/posts/sources/types.dart';
import 'package:boorusama/core/premiums/providers.dart';
import 'package:boorusama/core/settings/providers.dart';
import 'package:boorusama/core/settings/src/types/settings.dart';
import 'package:boorusama/core/widgets/booru_menu_button_row.dart';
import 'package:boorusama/foundation/loggers.dart';
import 'package:boorusama/core/themes/colors/src/colors.dart';

import '../../support/legacy_material_test_scope.dart';

void main() {
  testWidgets(
    'received read filter preserves raw Post identity and resets empty results',
    (tester) async {
      final records = [
        for (var i = 0; i < 3; i++)
          _legacyBookmark(postId: 91 + i).copyWith(id: 501 + i),
      ];
      const groupId = '11111111-1111-4111-8111-111111111111';
      const publisher = '22222222-2222-4222-8222-222222222222';
      const source = '33333333-3333-4333-8333-333333333333';
      final group = BookmarkGroup(
        id: groupId,
        name: 'Received',
        bookmarkIds: records.map((r) => r.id).toSet(),
      );
      final reading =
          SyncGroupSeenState.empty(
            SyncCollectionId(
              publisher: publisher,
              kind: 'bookmarks',
              source: source,
            ),
          ).applyMembership(
            revision: 1,
            members: records.map(syncBookmarkMemberKey).toSet(),
          );
      BookmarkLibraryState snapshot(SyncGroupSeenState read) =>
          BookmarkLibraryState(
            bookmarks: records,
            groups: [group],
            mirrors: BookmarkMirrorState(
              epoch: 1,
              owners: {
                groupId: BookmarkMirrorOwner(
                  publisher: publisher,
                  source: source,
                  revision: 1,
                  payloadDigest: 'a' * 64,
                  groupDigest: bookmarkMirrorGroupDigest(group),
                  reading: read.toJson(),
                ),
              },
            ),
          );
      final notifier = _CacheBookmarkNotifier(snapshot(reading));
      final controller = _controller(records.map((r) => r.post).toList());
      final scroll = AutoScrollController();
      final search = TextEditingController();
      addTearDown(controller.dispose);
      addTearDown(scroll.dispose);
      addTearDown(search.dispose);
      tester.view.physicalSize = const Size(320, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        _BookmarkViewerHarness(
          controller: controller,
          bookmarkNotifier: notifier,
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(320, 900),
              textScaler: TextScaler.linear(2),
            ),
            child: Scaffold(
              body: BookmarkScrollView(
                scrollController: scroll,
                searchController: search,
                view: BookmarkView.group(groupId),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final selector = find.byType(BookmarkSeenFilterButton);
      expect(
        tester.widget<BookmarkSeenFilterButton>(selector).value,
        BookmarkSeenFilter.all,
        reason: 'All Unseen',
      );
      expect(
        find.byKey(const ValueKey('bookmark-unseen-dot')),
        findsNWidgets(3),
      );
      expect(
        tester.getSize(find.byKey(const ValueKey('bookmark-unseen-dot')).first),
        const Size(14, 14),
      );
      var mixed = reading.markSeen({
        syncBookmarkMemberKey(records.first),
        syncBookmarkMemberKey(records.last),
      });
      notifier.publish(snapshot(mixed));
      await tester.pumpAndSettle();
      expect(find.byType(BookmarkSeenFilterButton), findsOneWidget);
      final allItems = tester
          .widgetList<DefaultImageGridItem>(find.byType(DefaultImageGridItem))
          .toList();
      final expected = allItems.singleWhere(
        (item) => item.controller.items.toList()[item.index].id == 92,
      );
      await tester.ensureVisible(selector);
      await tester.pumpAndSettle();
      await tester.tap(selector.hitTestable());
      await tester.pumpAndSettle();
      await tester.tap(find.text('Unseen').last);
      await tester.pumpAndSettle();
      final filtered = tester.widget<DefaultImageGridItem>(
        find.byType(DefaultImageGridItem),
      );
      expect(filtered.index, expected.index);
      expect(filtered.selectionIndex, 0);
      expect(filtered.controller.items.toList()[filtered.index].id, 92);
      final context = tester.element(find.byType(DefaultImageGridItem));
      final selection = SelectionMode.of(context);
      selection.enable(initialSelected: [0]);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('bookmark-unseen-dot')),
        findsNothing,
        reason: 'Preview owns the top-right during selection',
      );
      mixed = mixed.markSeen({syncBookmarkMemberKey(records[1])});
      notifier.publish(snapshot(mixed));
      // The normal empty-state Lottie loops. Rebuild the provider, then drain
      // the selection reconciliation notification instead of waiting for it.
      await tester.pump();
      await tester.pump();
      expect(find.byType(DefaultImageGridItem), findsNothing);
      expect(
        find.descendant(
          of: find.byType(PostGridConfigIconButton),
          matching: find.byType(KurumiPopupMenuButton),
        ),
        findsNothing,
        reason: 'An empty filtered Timeline has no selectable entries',
      );
      expect(
        find.byType(BookmarkSeenFilterButton),
        findsOneWidget,
        reason: 'Empty active filter can reset',
      );
      expect(selection.isActive, isFalse);
      tester
          .widget<BookmarkSeenFilterButton>(
            find.byType(BookmarkSeenFilterButton),
          )
          .onSelected(BookmarkSeenFilter.all);
      await tester.pumpAndSettle();
      expect(
        tester.widget<BookmarkSeenFilterButton>(selector).value,
        BookmarkSeenFilter.all,
        reason: 'All Seen',
      );
      expect(find.byType(DefaultImageGridItem), findsNWidgets(3));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'arrival receipts describe a rendered current listing, never hidden or stale content',
    (
      tester,
    ) async {
      final bookmark = _legacyBookmark();
      const groupId = '11111111-1111-4111-8111-111111111111';
      BookmarkLibraryState snapshot(int revision, Set<int> members) =>
          BookmarkLibraryState(
            revision: revision,
            bookmarks: [bookmark],
            groups: [
              BookmarkGroup(
                id: groupId,
                name: 'Received',
                bookmarkIds: members,
              ),
            ],
          );
      final notifier = _CacheBookmarkNotifier(snapshot(1, {bookmark.id}));
      final visible = ValueNotifier(false);
      final scroll = AutoScrollController();
      final search = TextEditingController();
      final controller = _controller([bookmark.post]);
      addTearDown(visible.dispose);
      addTearDown(scroll.dispose);
      addTearDown(search.dispose);
      addTearDown(controller.dispose);
      final receipts = <int>[];
      await tester.pumpWidget(
        _BookmarkViewerHarness(
          controller: controller,
          bookmarkNotifier: notifier,
          home: Scaffold(
            body: ValueListenableBuilder(
              valueListenable: visible,
              builder: (_, shown, child) =>
                  TickerMode(enabled: shown, child: child!),
              child: BookmarkScrollView(
                scrollController: scroll,
                searchController: search,
                view: BookmarkView.group(groupId),
                onContentRendered: (library) => receipts.add(library.revision),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(receipts, isEmpty);
      visible.value = true;
      await tester.pumpAndSettle();
      expect(receipts, contains(1));
      notifier.publish(snapshot(2, {}));
      await tester.pump();
      expect(
        receipts,
        isNot(contains(2)),
        reason: 'The previous list is still on screen',
      );
      await tester.runAsync(
        () => pumpUntil(
          tester,
          () => receipts.contains(2),
          reason: 'the updated listing to finish rendering',
        ),
      );
      expect(
        receipts,
        contains(2),
        reason: 'An actually rendered empty state counts',
      );
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'received-only recovery displays media without rewriting its snapshot',
    (
      tester,
    ) async {
      VisibilityDetectorController.instance.updateInterval = Duration.zero;
      final legacy = _legacyBookmark();
      final group = BookmarkGroup(
        id: '11111111-1111-4111-8111-111111111111',
        name: 'Received',
        bookmarkIds: {legacy.id},
      );
      final notifier = _RecoveryBookmarkNotifier(
        legacy,
        group,
        mirrors: BookmarkMirrorState(
          epoch: 1,
          owners: {
            group.id: BookmarkMirrorOwner(
              publisher: '22222222-2222-4222-8222-222222222222',
              source: '33333333-3333-4333-8333-333333333333',
              revision: 1,
              payloadDigest: 'a' * 64,
              groupDigest: bookmarkMirrorGroupDigest(group),
            ),
          },
        ),
      );
      final controller = _controller([legacy.post]);
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _BookmarkViewerHarness(
          controller: controller,
          bookmarkNotifier: notifier,
          recoveryRepository: _RecoveryPostRepository(
            result: TaskEither.right(_nativePost(id: 91)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('post:91'), findsOneWidget);
      expect(find.byType(PostPresentationFallbackWarning), findsNothing);
      expect(notifier.upgrades, 0);
      expect(notifier.state.requireValue.items.single, same(legacy));
      expect(notifier.state.requireValue.mirrors.isReceived(group.id), isTrue);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'bookmark grid scopes a retained null-postId row to its local record ID',
    (tester) async {
      const policy = AnonymousSourcePolicy();
      final source = policy.resolve(
        BooruType.danbooru,
        Uri.parse('https://safebooru.donmai.us'),
      )!;
      final key = ContentAccessKey(
        engine: source.engine,
        siteNamespace: source.site.host,
        authEpoch: 1,
        policyEpoch: 1,
      );
      final scope = AnonymousReadScope(
        source: source,
        key: key,
        createDio: () => throw StateError('The test does not load media'),
        current: () => true,
      );
      addTearDown(scope.dispose);
      final config = BooruConfig.fromJson({
        ...BooruConfig.empty.toJson(),
        'id': '11111111-1111-4111-8111-111111111111',
        'booruId': BooruType.danbooru.id,
        'booruIdHint': BooruType.danbooru.id,
        'url': source.site.toString(),
      }).copyWith(anonymousReadScope: scope);
      final access = ContentAccessContext.anonymous(
        config: config,
        scope: scope,
      );
      final origin = PostOrigin.fromSource(
        booruType: BooruType.danbooru,
        booruId: BooruType.danbooru.id,
        source: source.site.toString(),
      );
      Post rowPost() => TestPost(
        id: 91,
        origin: origin,
        booruData: const LegacyPostData(
          typeKey: 'legacy_danbooru',
          custom: {},
        ),
        thumbnailImageUrl: 'https://cdn.donmai.us/sample/91.jpg',
        sampleImageUrl: 'https://foreign.example.test/91-sample.jpg',
        originalImageUrl: 'https://foreign.example.test/91-original.jpg',
      );
      PostBookmark record(int id, Post post, int? postId) =>
          PostBookmark.fromSnapshot(
            id: id,
            createdAt: DateTime.utc(2024),
            updatedAt: DateTime.utc(2024),
            snapshot: const StoredPostCodec().encode(post),
            post: post,
            postId: postId,
          );

      final known = record(101, rowPost(), 91);
      final retained = record(202, rowPost(), null);
      final group = BookmarkGroup(
        id: '22222222-2222-4222-8222-222222222222',
        name: 'Retained row',
        bookmarkIds: {retained.id},
      );
      final library = BookmarkLibraryState(
        bookmarks: [known, retained],
        records: [known, retained],
        groups: [
          BookmarkGroup(
            id: '33333333-3333-4333-8333-333333333333',
            name: 'Known row',
            bookmarkIds: {known.id},
          ),
          group,
        ],
      );
      final controller = _controller([known.post, retained.post]);
      await tester.pumpWidget(
        _BookmarkViewerHarness(
          controller: controller,
          home: BookmarkGroupBrowserPage(groupId: group.id),
          bookmarkNotifier: _CacheBookmarkNotifier(library),
          fixedAccess: access,
          fixedEpochs: ContentAccessEpochs(),
        ),
      );
      await tester.pumpAndSettle();
      final tileImage = find.byType(BooruImage);
      expect(tileImage, findsOneWidget);
      final tileContainer = ProviderScope.containerOf(
        tester.element(tileImage),
      );
      expect(
        tileContainer.read(currentContentBookmarkIdProvider),
        retained.id,
      );
      expect(tester.takeException(), isNull);
      controller.dispose();
    },
  );

  for (final folder in [false, true]) {
    for (final hasPoster in [false, true]) {
      testWidgets(
        'mounted ${folder ? "folder" : "group"} cover follows GIF autoplay (poster=$hasPoster)',
        (tester) async {
          await tester.runAsync(() async {
            final root = await Directory.systemTemp.createTemp(
              'preview-autoplay-',
            );
            final cache = DrainingImageCacheManager(
              cacheRootPathProvider: () => root.path,
            );
            final adapter = ControlledImageAdapter();
            final dio = Dio()..httpClientAdapter = adapter;
            final post = TestPost(
              id: 42,
              origin: postOriginFromConfig(_config),
              width: 1200,
              height: 1200,
              format: 'gif',
              fileSize: 64 * 1024,
              booruData: const LegacyPostData(
                typeKey: 'legacy_gelbooruV2',
                custom: {},
              ),
              thumbnailImageUrl: hasPoster
                  ? 'https://preview.test/poster.jpg'
                  : 'https://preview.test/poster.gif',
              sampleImageUrl: 'https://preview.test/sample.gif',
              originalImageUrl: 'https://preview.test/original.gif',
            );
            final bookmark = PostBookmark.fromSnapshot(
              id: 42,
              postId: post.id,
              createdAt: DateTime(2026),
              updatedAt: DateTime(2026),
              snapshot: const StoredPostCodec().encode(post),
              post: post,
            );
            final library = BookmarkLibraryState(
              bookmarks: [bookmark],
              folders: folder
                  ? const [CollectionFolder(id: 'folder', name: 'Folder')]
                  : const [],
              groups: [
                BookmarkGroup(
                  id: '550e8400-e29b-41d4-a716-446655440042',
                  name: 'Group',
                  bookmarkIds: {bookmark.id},
                  folderId: folder ? 'folder' : null,
                ),
              ],
            );
            final settings = _PreviewSettingsNotifier(
              Settings.defaultSettings.copyWith(
                reduceAnimations: true,
                listing: Settings.defaultSettings.listing.copyWith(
                  animatedPostsDefaultState: AnimatedPostsDefaultState.static,
                ),
              ),
            );
            final controller = _controller([bookmark.post]);
            try {
              await tester.pumpWidget(
                _BookmarkViewerHarness(
                  controller: controller,
                  home: const BookmarkGroupBrowserPage(),
                  bookmarkNotifier: _CacheBookmarkNotifier(library),
                  commonCache: cache,
                  imageDio: dio,
                  previewSettingsNotifier: settings,
                ),
              );
              await tester.pumpAndSettle();
              if (hasPoster) {
                await pumpUntil(
                  tester,
                  () => adapter.pending.containsKey(bookmark.thumbnailUrl),
                  reason: 'static preview request',
                );
                adapter.complete(bookmark.thumbnailUrl, lowerPng);
                await waitForPixel(tester, [255, 0, 0, 255]);
              } else {
                expect(find.byType(BooruImage), findsNothing);
              }
              expect(
                adapter.requests.map((r) => r.uri.toString()),
                hasPoster ? [bookmark.thumbnailUrl] : isEmpty,
              );
              await settings.updateWith(
                (current) => current.copyWith(
                  listing: current.listing.copyWith(
                    animatedPostsDefaultState:
                        AnimatedPostsDefaultState.autoplay,
                  ),
                ),
              );
              await tester.pump();
              await pumpUntil(
                tester,
                () => adapter.pending.containsKey(bookmark.sampleUrl),
                reason: 'enabled GIF preview request',
              );
              adapter.complete(bookmark.sampleUrl, targetPng);
              await waitForPixel(tester, [0, 0, 255, 255]);
              expect(
                adapter.requests.where(
                  (r) => r.uri.toString() == bookmark.sampleUrl,
                ),
                hasLength(1),
              );
              expect(
                adapter.requests.any(
                  (r) => r.uri.toString() == bookmark.originalUrl,
                ),
                isFalse,
              );
              await settings.updateWith(
                (current) => current.copyWith(
                  listing: current.listing.copyWith(
                    animatedPostsDefaultState: AnimatedPostsDefaultState.static,
                  ),
                ),
              );
              await tester.pumpAndSettle();
              expect(
                tester
                    .widgetList<BooruImage>(find.byType(BooruImage))
                    .any((image) => image.imageUrl == bookmark.sampleUrl),
                isFalse,
              );
              expect(
                adapter.requests.where(
                  (r) => r.uri.toString() == bookmark.sampleUrl,
                ),
                hasLength(1),
              );
              expect(tester.takeException(), isNull);
            } finally {
              await tester.pumpWidget(const SizedBox());
              controller.dispose();
              dio.close(force: true);
              await cache.drain();
              await cache.dispose();
              await root.delete(recursive: true);
            }
          });
        },
      );
    }
  }

  testWidgets(
    'nested bookmark groups render literal leaf names and restore ancestor navigation',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 700));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      const root = CollectionFolder(id: 'root', name: 'Cookie');
      const child = CollectionFolder(
        id: 'child',
        name: 'Deep // literal',
        parentId: 'root',
      );
      final state = BookmarkLibraryState(
        bookmarks: const [],
        folders: const [root, child],
        groups: [
          BookmarkGroup(
            id: '550e8400-e29b-41d4-a716-446655440099',
            name: 'Leaf // literal',
            bookmarkIds: const {},
            folderId: 'child',
          ),
        ],
      );
      final controller = _controller([]);
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _BookmarkViewerHarness(
          controller: controller,
          bookmarkNotifier: _CacheBookmarkNotifier(state),
          home: const MediaQuery(
            data: MediaQueryData(
              size: Size(320, 700),
              textScaler: TextScaler.linear(2),
            ),
            child: BookmarkGroupBrowserPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cookie'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Deep // literal'));
      await tester.pumpAndSettle();
      expect(find.text('Leaf // literal'), findsOneWidget);
      expect(
        find.text('Cookie / Deep // literal / Leaf // literal'),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
      await tester.tap(
        find.byWidgetPredicate(
          (widget) =>
              widget is KurumiPopupMenuButton &&
              widget.semanticLabel == 'Go to ancestor',
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Home'));
      await tester.pumpAndSettle();
      expect(find.text('Bookmark Groups'), findsOneWidget);
      expect(find.text('Leaf // literal'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
  for (final scale in [1.0, 2.0]) {
    testWidgets(
      'long group title fits above search with status inset at ${scale}x',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 700));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        const title =
            'A long bookmark group title that needs several wrapped lines';
        const id = '550e8400-e29b-41d4-a716-446655440000';
        final controller = _controller([]);
        addTearDown(controller.dispose);
        await tester.pumpWidget(
          _BookmarkViewerHarness(
            controller: controller,
            bookmarkNotifier: _CacheBookmarkNotifier(
              BookmarkLibraryState(
                bookmarks: [
                  PostBookmark.empty.copyWith(
                    id: 1,
                    postId: () => 42,
                    sourceUrl: _config.url,
                    width: 1200,
                    height: 1200,
                  ),
                ],
                groups: [
                  BookmarkGroup(id: id, name: title, bookmarkIds: const {1}),
                ],
              ),
            ),
            home: MediaQuery(
              data: MediaQueryData(
                size: const Size(320, 700),
                padding: const EdgeInsets.only(top: 24),
                viewPadding: const EdgeInsets.only(top: 24),
                textScaler: TextScaler.linear(scale),
              ),
              child: BookmarkPage(
                view: BookmarkView.group(id),
                title: title,
              ),
            ),
          ),
        );
        for (var frame = 0; frame < 12; frame++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        final text = tester.widget<Text>(find.text(title));
        final titleRect = tester.getRect(find.text(title));
        final searchRect = tester.getRect(find.byType(BookmarkSearchBar));
        expect(text.style!.fontSize, lessThan(22));
        expect(text.textScaler!.scale(12), 12 * scale);
        expect(titleRect.top, greaterThanOrEqualTo(24));
        expect(titleRect.bottom, lessThanOrEqualTo(24 + kToolbarHeight));
        expect(searchRect.top, 24 + kToolbarHeight);
        expect(titleRect.overlaps(searchRect), isFalse);
        final appBar = tester.getRect(find.byType(KurumiAppBar));
        expect(appBar.top, 24);
        expect(appBar.height, kToolbarHeight);
        expect(appBar.bottom, searchRect.top);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  const compactGroupId = '550e8400-e29b-41d4-a716-446655440000';
  for (final view in [
    const BookmarkView.all(),
    const BookmarkView.defaultGroup(),
    BookmarkView.group(compactGroupId),
  ]) {
    testWidgets('compact bookmark header recovers empty filters in $view', (
      tester,
    ) async {
      VisibilityDetectorController.instance.updateInterval = Duration.zero;
      // Keep focused text-field animations from blocking result assertions.
      Future<void> pumpHeader() async {
        for (var frame = 0; frame < 12; frame++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
      }

      final bookmarks = List.generate(
        8,
        (index) => _legacyBookmark().copyWith(
          id: index + 1,
          postId: () => index + 1,
          sourceUrl: _config.url,
          originalUrl: 'https://gelbooru.example/${index + 1}.jpg',
          width: 1200,
          height: 1200,
          tags: const {'red'},
          createdAt: DateTime(2026, 1, index + 1),
        ),
      );
      final library = BookmarkLibraryState(
        bookmarks: bookmarks,
        groups: [
          BookmarkGroup(
            id: defaultBookmarkGroupId,
            name: 'Default',
            bookmarkIds: const {5, 6, 7, 8},
          ),
          BookmarkGroup(
            id: compactGroupId,
            name: 'Saved',
            bookmarkIds: const {1, 2, 3, 4},
          ),
        ],
      );
      final unusedController = _controller([]);
      addTearDown(unusedController.dispose);
      await tester.pumpWidget(
        _BookmarkViewerHarness(
          controller: unusedController,
          bookmarkNotifier: _CacheBookmarkNotifier(library),
          home: BookmarkPage(view: view),
        ),
      );
      await pumpHeader();
      final search = find.descendant(
        of: find.byType(BookmarkSearchBar),
        matching: find.byType(TextField),
      );
      expect(search, findsOneWidget);
      expect(find.text('Source: All'), findsOneWidget);
      expect(find.text('Newest'), findsOneWidget);
      if (view.kind == BookmarkViewKind.all) {
        expect(
          tester.widget<AppBar>(find.byType(AppBar).first).actions,
          isNull,
        );
      } else {
        expect(
          tester.widget<AppBar>(find.byType(AppBar).first).actions,
          isNotEmpty,
        );
      }
      final pageContext = tester.element(find.byType(BookmarkSearchBar));
      final container = ProviderScope.containerOf(pageContext);
      final controller = PostScope.of<Post>(pageContext);
      final expectedCount = view.kind == BookmarkViewKind.all ? 8 : 4;
      Finder countLabel(int count) => find.descendant(
        of: find.byType(TimelineCountPopup),
        matching: find.text(pageContext.t.posts.counter(n: count)),
      );
      expect(controller.items.length, expectedCount);
      expect(countLabel(expectedCount), findsOneWidget);
      await tester.enterText(search, 'absent_tag');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await pumpHeader();
      expect(controller.items, isEmpty);
      expect(countLabel(0), findsOneWidget);
      expect(search, findsOneWidget);
      expect(find.text('Source: All'), findsOneWidget);
      expect(find.text('Newest'), findsOneWidget);
      await tester.tap(
        find.byTooltip(pageContext.t.search.remove_all_selected),
      );
      await pumpHeader();
      expect(controller.items.length, expectedCount);
      // Loaded structural data rejects a source outside this view and clears
      // the actual selection, so it cannot return after later navigation.
      container.read(selectedBooruUrlProvider.notifier).state =
          'missing.example';
      await pumpHeader();
      expect(container.read(selectedBooruUrlProvider), isNull);
      expect(controller.items.length, expectedCount);
      expect(countLabel(expectedCount), findsOneWidget);
      expect(find.text('Source: All'), findsOneWidget);
      await _tapFilter(tester, 'Source: All');
      await pumpHeader();
      expect(find.byType(ConfigAwareWebsiteLogo), findsWidgets);
      expect(
        find.descendant(
          of: find.byType(KurumiPopupMenuItem),
          matching: find.byIcon(Icons.public),
        ),
        findsOneWidget,
      );
      await tester.tap(
        find.ancestor(
          of: find.text('All'),
          matching: find.byType(KurumiPopupMenuItem),
        ),
      );
      await pumpHeader();
      expect(controller.items.length, expectedCount);
      await tester.enterText(search, 'red');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await pumpHeader();
      container.read(selectedBooruUrlProvider.notifier).state =
          'gelbooru.example';
      await pumpHeader();
      await _tapFilter(tester, 'Newest');
      await pumpHeader();
      await tester.tap(
        find.ancestor(
          of: find.text('Random'),
          matching: find.byType(KurumiPopupMenuItem),
        ),
      );
      await pumpHeader();
      final firstOrder = controller.items.map((post) => post.id).toList();
      // Retry is valid: a random permutation can coincidentally repeat.
      var changed = false;
      for (var attempt = 0; attempt < 8 && !changed; attempt++) {
        await tester.tap(find.byTooltip('Shuffle Bookmarks'));
        await pumpHeader();
        changed = !listEquals(
          firstOrder,
          controller.items.map((post) => post.id).toList(),
        );
      }
      expect(changed, isTrue);
      expect(controller.items.length, expectedCount);
      expect(container.read(selectedBooruUrlProvider), 'gelbooru.example');
      expect(
        tester
            .widget<BookmarkSearchBar>(find.byType(BookmarkSearchBar))
            .controller
            .text,
        'red',
      );
      expect(tester.widget<TextField>(search).controller!.text, isEmpty);
      expect(container.read(bookmarkProvider).requireValue, same(library));
      await tester.tap(
        find.descendant(
          of: find.byType(PostGridConfigIconButton),
          matching: find.byType(KurumiPopupMenuButton),
        ),
      );
      await pumpHeader();
      await tester.tap(
        find.ancestor(
          of: find.text('Select'),
          matching: find.byType(KurumiPopupMenuItem),
        ),
      );
      await pumpHeader();
      final selection = SelectionMode.of(pageContext);
      expect(selection.isActive, isTrue);
      await tester.tap(find.byIcon(Symbols.select_all));
      await pumpHeader();
      expect(selection.selection.length, expectedCount);
      await controller.refresh(preserveSelection: true);
      await pumpHeader();
      expect(selection.isActive, isTrue);
      expect(selection.selection.length, expectedCount);
      final download = tester.widget<MultiSelectButton>(
        find.byWidgetPredicate(
          (widget) => widget is MultiSelectButton && widget.name == 'Download',
        ),
      );
      expect(download.onPressed, isNotNull);
      final groupActions = find.byWidgetPredicate(
        (widget) =>
            widget is MultiSelectPopupButton && widget.name == 'Bookmarks',
      );
      expect(
        tester.widget<MultiSelectPopupButton>(groupActions).enabled,
        isTrue,
      );
      await tester.tap(
        find.descendant(
          of: groupActions,
          matching: find.byType(KurumiPopupMenuButton),
        ),
      );
      await pumpHeader();
      expect(find.text('Remove From'), findsOneWidget);
      expect(find.text('Delete'), findsNothing);
      expect(find.byType(AlertDialog), findsNothing);
      expect(container.read(bookmarkProvider).requireValue, same(library));

      await tester.pumpWidget(const SizedBox.shrink());
      await pumpHeader();
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'bookmark grid group previews and viewer decode from the same scoped cache without a download',
    (tester) async {
      await tester.runAsync(() async {
        VisibilityDetectorController.instance.updateInterval = Duration.zero;
        final root = await Directory.systemTemp.createTemp(
          'bookmark-common-widget-',
        );
        final cache = DefaultImageCacheManager(
          cacheRootPathProvider: () => root.path,
        );
        final bookmark = PostBookmark(
          id: 42,
          postId: 42,
          createdAt: DateTime(2026),
          updatedAt: DateTime(2026),
          width: 1200,
          height: 1200,
          md5: '',
          tags: const {},
          realSourceUrl: null,
          format: 'png',
          metadata: const {},
          imageUrlResolver: const DefaultImageUrlResolver(),
          booruId: _config.booruId,
          sourceUrl: _config.url,
          thumbnailUrl: 'https://bookmark-cache.test/thumb.png',
          sampleUrl: 'https://bookmark-cache.test/sample.png',
          originalUrl: 'https://bookmark-cache.test/original.png',
        );
        final epochs = ContentAccessEpochs();
        final fixedAccess = ContentAccessContext.profile(
          config: _config,
          authEpoch: 1,
          policyEpoch: 2,
        );
        for (final url in [
          bookmark.thumbnailUrl,
          bookmark.sampleUrl,
          bookmark.originalUrl,
        ]) {
          final key = cache.generateCacheKey(url);
          await cache.saveFile(key, lowerPng);
          expect(await cache.getCachedFileBytes(key), lowerPng);
        }
        final favicon = PostSource.from(
          _config.url,
        ).whenWeb((source) => source.faviconUrl, () => '');
        if (favicon.isNotEmpty) {
          await cache.saveFile(cache.generateCacheKey(favicon), lowerPng);
        }
        final adapter = ControlledImageAdapter();
        final dio = Dio()..httpClientAdapter = adapter;
        final state = BookmarkLibraryState(
          bookmarks: [bookmark],
          groups: const [],
        );
        final controller = PostGridController<Post>(
          fetcher: (_) => TaskEither.right(
            PostResult(posts: [bookmark.toPost()], total: 1),
          ),
          blacklistedTagsFetcher: () async => const {},
          mountedChecker: () => true,
          duplicateTracker: PostDuplicateTracker(),
          onError: (_) {},
          debounceDuration: Duration.zero,
        );
        await controller.refresh();
        try {
          for (final home in [
            const BookmarkGroupBrowserPage(),
            const BookmarkPage(),
            null,
          ]) {
            await tester.pumpWidget(
              _BookmarkViewerHarness(
                controller: controller,
                home: home,
                bookmarkNotifier: _CacheBookmarkNotifier(state),
                commonCache: cache,
                imageDio: dio,
                fixedAccess: fixedAccess,
                fixedEpochs: epochs,
              ),
            );
            final deadline = DateTime.now().add(const Duration(seconds: 10));
            while (!tester
                .widgetList<ExtendedRawImage>(
                  find.byType(ExtendedRawImage),
                )
                .any((image) => image.image != null)) {
              if (DateTime.now().isAfter(deadline)) {
                fail(
                  '${home?.runtimeType ?? "BookmarkDetailsPage"} did not decode cached pixels',
                );
              }
              await Future<void>.delayed(const Duration(milliseconds: 10));
              await tester.pump();
            }
            final decoded = tester
                .widgetList<ExtendedRawImage>(find.byType(ExtendedRawImage))
                .where((image) => image.image != null)
                .toList();
            expect(
              decoded,
              isNotEmpty,
              reason:
                  '${home?.runtimeType ?? "BookmarkDetailsPage"} must display actual cached pixels',
            );
            expect(
              (await decoded.first.image!.toByteData())!.buffer
                  .asUint8List()
                  .take(4),
              [255, 0, 0, 255],
            );
            expect(
              adapter.requests,
              isEmpty,
              reason: 'all bookmark surfaces reuse ordinary URL cache files',
            );
            for (final image in tester.widgetList<BooruRawImage>(
              find.byType(BooruRawImage),
            )) {
              expect(image.imageCacheManager, same(cache));
            }
            await tester.pumpWidget(const SizedBox());
          }
        } finally {
          await tester.pumpWidget(const SizedBox());
          controller.dispose();
          dio.close(force: true);
          await cache.dispose();
          await root.delete(recursive: true);
        }
      });
    },
  );

  testWidgets(
    'bookmark viewer renders only the active booru toolbar',
    (tester) async {
      VisibilityDetectorController.instance.updateInterval = Duration.zero;
      var fetchCount = 0;
      final posts = [_nativePost(), _fallbackPost()];
      final controller = PostGridController<Post>(
        fetcher: (_) {
          fetchCount++;
          return TaskEither.right(
            PostResult(posts: posts, total: posts.length),
          );
        },
        blacklistedTagsFetcher: () async => const {},
        mountedChecker: () => true,
        duplicateTracker: PostDuplicateTracker(),
        onError: (_) {},
        debounceDuration: Duration.zero,
      );
      addTearDown(controller.dispose);
      await controller.refresh();

      await tester.pumpWidget(_BookmarkViewerHarness(controller: controller));
      await tester.pumpAndSettle();

      expect(find.text('native@gelbooru.example'), findsOneWidget);
      expect(find.byType(BooruMenuButtonRow), findsOneWidget);
      expect(find.byType(PostPresentationFallbackWarning), findsNothing);
      expect(fetchCount, 1);

      await tester.drag(find.byType(PageView).first, const Offset(-700, 0));
      await tester.pumpAndSettle();

      expect(find.text('native@gelbooru.example'), findsNothing);
      expect(find.byType(PostPresentationFallbackWarning), findsOneWidget);
      expect(find.byType(BooruMenuButtonRow), findsOneWidget);
      expect(fetchCount, 1);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('bookmark viewer keeps its opened posts after the grid changes', (
    tester,
  ) async {
    VisibilityDetectorController.instance.updateInterval = Duration.zero;
    final post = _nativePost();
    final controller = PostGridController<Post>(
      fetcher: (_) => TaskEither.right(PostResult(posts: [post], total: 1)),
      blacklistedTagsFetcher: () async => const {},
      mountedChecker: () => true,
      duplicateTracker: PostDuplicateTracker(),
      onError: (_) {},
      debounceDuration: Duration.zero,
    );
    addTearDown(controller.dispose);
    await controller.refresh();

    await tester.pumpWidget(_BookmarkViewerHarness(controller: controller));
    await tester.pumpAndSettle();
    expect(find.text('native@gelbooru.example'), findsOneWidget);

    controller.remove([post.id], (candidate) => candidate.id);
    await tester.pumpAndSettle();

    expect(find.text('native@gelbooru.example'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('bookmark context menu uses the post origin profile', (
    tester,
  ) async {
    final post = _nativePost();
    final controller = PostGridController<Post>(
      fetcher: (_) => TaskEither.right(PostResult(posts: [post], total: 1)),
      blacklistedTagsFetcher: () async => const {},
      mountedChecker: () => true,
      duplicateTracker: PostDuplicateTracker(),
      onError: (_) {},
      debounceDuration: Duration.zero,
    );
    addTearDown(controller.dispose);
    await controller.refresh();
    final otherConfig = BooruConfig.fromJson({
      ...BooruConfig.defaultConfig(
        booruType: BooruType.gelbooruV2,
        url: 'https://other.example',
        customDownloadFileNameFormat: null,
      ).toJson(),
      'id': '00000000-0000-4000-8000-000000000063',
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          booruConfigProvider.overrideWith(
            () => BooruConfigNotifier(initialConfigs: [_config]),
          ),
          currentReadOnlyBooruConfigAuthProvider.overrideWithValue(
            otherConfig.auth,
          ),
          booruPostPresentationProvider.overrideWith(
            (ref, request) => const _NativePresentation(),
          ),
        ],
        child: MaterialApp(
          home: PostGridContextMenu(
            controller: controller,
            index: 0,
            child: const Text('card'),
          ),
        ),
      ),
    );

    expect(find.text('menu@gelbooru.example'), findsOneWidget);
    expect(find.text('menu@other.example'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final fixture in [
    (name: 'legacy', bookmark: _legacyBookmark()),
    (name: 'malformed', bookmark: _malformedBookmark()),
  ]) {
    testWidgets(
      'opening silently repairs one ${fixture.name} bookmark and preserves viewer order, identity, and groups',
      (tester) async {
        VisibilityDetectorController.instance.updateInterval = Duration.zero;
        final legacy = fixture.bookmark;
        final group = BookmarkGroup(
          id: 'kept',
          name: 'Kept',
          bookmarkIds: {legacy.id},
        );
        final notifier = _RecoveryBookmarkNotifier(legacy, group);
        final repositoryConfigs = <BooruConfig>[];
        final response = Completer<Either<BooruError, Post?>>();
        final repository = _RecoveryPostRepository(
          result: TaskEither(() => response.future),
        );
        final controller = _controller([
          _nativePost(id: 90),
          legacy.post,
          _nativePost(id: 92),
        ]);
        addTearDown(controller.dispose);

        await tester.pumpWidget(
          _BookmarkViewerHarness(
            controller: controller,
            initialIndex: 1,
            bookmarkNotifier: notifier,
            recoveryRepository: repository,
            repositoryConfigs: repositoryConfigs,
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(PostPresentationFallbackWarning), findsNothing);
        expect(find.text('Retry'), findsNothing);
        expect(find.byType(CircularProgressIndicator), findsNothing);
        expect(find.byType(LinearProgressIndicator), findsNothing);
        expect(find.byType(BookmarkPostActionToolbar), findsOneWidget);
        expect(repository.requests, [const NumericPostId(91)]);

        await tester.drag(find.byType(PageView).first, const Offset(-700, 0));
        await tester.pumpAndSettle();
        expect(find.text('post:92'), findsOneWidget);
        await tester.drag(find.byType(PageView).first, const Offset(700, 0));
        await tester.pumpAndSettle();
        expect(find.byType(PostPresentationFallbackWarning), findsNothing);
        expect(repository.requests, hasLength(1));

        await tester.drag(find.byType(PageView).first, const Offset(-700, 0));
        await tester.pumpAndSettle();
        response.complete(Right(_nativePost(id: 91)));
        await tester.pumpAndSettle();
        expect(find.text('post:92'), findsOneWidget);
        await tester.drag(find.byType(PageView).first, const Offset(700, 0));
        await tester.pumpAndSettle();

        expect(find.text('post:91'), findsOneWidget);
        expect(find.byType(PostPresentationFallbackWarning), findsNothing);
        expect(repositoryConfigs, [_config]);
        final persisted = notifier.state.requireValue.items.single;
        expect(persisted.id, legacy.id);
        expect(persisted.createdAt, legacy.createdAt);
        expect(persisted.post.id, 91);
        expect(
          notifier.state.requireValue.groups.single.bookmarkIds,
          {legacy.id},
        );
        expect(
          persisted.snapshot.toJson().toString(),
          isNot(contains('secret')),
        );

        await tester.drag(find.byType(PageView).first, const Offset(-700, 0));
        await tester.pumpAndSettle();
        expect(find.text('post:92'), findsOneWidget);

        await tester.drag(find.byType(PageView).first, const Offset(700, 0));
        await tester.pumpAndSettle();
        await tester.drag(find.byType(PageView).first, const Offset(700, 0));
        await tester.pumpAndSettle();
        expect(find.text('post:90'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'missing refreshed bookmark stays generic with a removed warning',
    (
      tester,
    ) async {
      VisibilityDetectorController.instance.updateInterval = Duration.zero;
      final legacy = _legacyBookmark();
      final notifier = _RecoveryBookmarkNotifier(
        legacy,
        BookmarkGroup(id: 'kept', name: 'Kept', bookmarkIds: {legacy.id}),
      );
      final controller = _controller([legacy.post]);
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        _BookmarkViewerHarness(
          controller: controller,
          bookmarkNotifier: notifier,
          recoveryRepository: _RecoveryPostRepository(
            result: TaskEither.right(null),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Retry'), findsOneWidget);
      expect(
        find.text('The post is no longer available on its original site.'),
        findsOneWidget,
      );
      expect(notifier.upgrades, 0);
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(
        find.text('The post is no longer available on its original site.'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'failed automatic recovery retains manual Retry without a rebuild loop',
    (tester) async {
      VisibilityDetectorController.instance.updateInterval = Duration.zero;
      final legacy = _legacyBookmark();
      final notifier = _RecoveryBookmarkNotifier(
        legacy,
        BookmarkGroup(id: 'kept', name: 'Kept', bookmarkIds: {legacy.id}),
      );
      final response = Completer<Either<BooruError, Post?>>();
      final repository = _RecoveryPostRepository(
        result: TaskEither(() => response.future),
      );
      final controller = _controller([legacy.post, _nativePost(id: 92)]);
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _BookmarkViewerHarness(
          controller: controller,
          bookmarkNotifier: notifier,
          recoveryRepository: repository,
        ),
      );
      expect(find.byType(PostPresentationFallbackWarning), findsNothing);
      await tester.pumpAndSettle();
      expect(repository.requests, [const NumericPostId(91)]);
      expect(find.byType(PostPresentationFallbackWarning), findsNothing);
      response.complete(
        Left(ServerError(httpStatusCode: 503, message: 'unavailable')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Retry'), findsOneWidget);
      expect(find.byType(PostPresentationFallbackWarning), findsOneWidget);
      await tester.drag(find.byType(PageView).first, const Offset(-700, 0));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(PageView).first, const Offset(700, 0));
      await tester.pumpAndSettle();
      expect(repository.requests, hasLength(1));
      expect(notifier.upgrades, 0);
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(repository.requests, hasLength(2));
      expect(find.text('Retry'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('complete bookmarks open without requesting recovery', (
    tester,
  ) async {
    VisibilityDetectorController.instance.updateInterval = Duration.zero;
    final repository = _RecoveryPostRepository(
      result: TaskEither.right(_nativePost(id: 91)),
    );
    final controller = _controller([_nativePost(id: 91)]);
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _BookmarkViewerHarness(
        controller: controller,
        recoveryRepository: repository,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('post:91'), findsOneWidget);
    expect(repository.requests, isEmpty);
    expect(find.byType(PostPresentationFallbackWarning), findsNothing);
  });

  testWidgets('closing the viewer while recovery is pending is safe', (
    tester,
  ) async {
    VisibilityDetectorController.instance.updateInterval = Duration.zero;
    final legacy = _legacyBookmark();
    final notifier = _RecoveryBookmarkNotifier(
      legacy,
      BookmarkGroup(id: 'kept', name: 'Kept', bookmarkIds: {legacy.id}),
    );
    final response = Completer<Either<BooruError, Post?>>();
    final repository = _RecoveryPostRepository(
      result: TaskEither(() => response.future),
    );
    final controller = _controller([legacy.post]);
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _BookmarkViewerHarness(
        controller: controller,
        bookmarkNotifier: notifier,
        recoveryRepository: repository,
      ),
    );
    await tester.pumpAndSettle();
    expect(repository.requests, hasLength(1));
    await tester.pumpWidget(const SizedBox.shrink());
    response.complete(Right(_nativePost(id: 91)));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(repository.requests, hasLength(1));
  });

  testWidgets(
    'repaired snapshot survives a Hive reload and reopening makes no request',
    (tester) async {
      await tester.runAsync(() async {
        VisibilityDetectorController.instance.updateInterval = Duration.zero;
        Future<void> pumpUntilRecoveredPostIsVisible() async {
          final deadline = DateTime.now().add(const Duration(seconds: 5));
          while (find.text('post:91').evaluate().isEmpty &&
              DateTime.now().isBefore(deadline)) {
            await tester.pump(const Duration(milliseconds: 16));
          }
          expect(
            find.text('post:91'),
            findsOneWidget,
            reason: 'recovered post did not render',
          );
        }

        late Directory directory;
        late Box<BookmarkHiveObject> bookmarkBox;
        late Box<BookmarkGroupHiveObject> groupBox;
        late BookmarkHiveRepository bookmarkRepository;
        late BookmarkGroupRepositoryHive groupRepository;
        late BookmarkTestStorage storage;
        final legacy = _legacyBookmark();
        directory = await Directory.systemTemp.createTemp(
          'bookmark_silent_recovery_',
        );
        Hive.init(directory.path);
        if (!Hive.isAdapterRegistered(4)) {
          Hive.registerAdapter(BookmarkHiveObjectAdapter());
        }
        if (!Hive.isAdapterRegistered(5)) {
          Hive.registerAdapter(BookmarkGroupHiveObjectAdapter());
        }
        bookmarkBox = await Hive.openBox<BookmarkHiveObject>(
          'silent_bookmarks',
        );
        groupBox = await Hive.openBox<BookmarkGroupHiveObject>('silent_groups');
        storage = await BookmarkTestStorage.open(bookmarkBox);
        bookmarkRepository = storage.repository(
          bookmarkBox,
          postDataCodec: (_) => const GelbooruV2PostCodec(),
        );
        groupRepository = BookmarkGroupRepositoryHive(
          groupBox,
          organizationBox: MemoryBox<dynamic>(),
        );
        await bookmarkBox.put(legacy.id, favoriteToHiveObject(legacy));
        await groupRepository.createGroup(
          'Kept',
          id: '00000000-0000-4000-8000-000000000051',
        );
        await groupRepository.addBookmarks(
          '00000000-0000-4000-8000-000000000051',
          {legacy.id},
        );
        final repository = _RecoveryPostRepository(
          result: TaskEither.right(_nativePost(id: 91)),
        );
        final controller = _controller([legacy.post]);
        await controller.refresh();
        addTearDown(controller.dispose);
        await tester.pumpWidget(
          _BookmarkViewerHarness(
            controller: controller,
            bookmarkRepository: bookmarkRepository,
            groupRepository: groupRepository,
            bookmarkStorage: storage,
            recoveryRepository: repository,
          ),
        );
        expect(find.byType(PostPresentationFallbackWarning), findsNothing);
        // Wait for the real repository write to finish before asserting the UI.
        final recoveryDeadline = DateTime.now().add(const Duration(seconds: 5));
        var recovered = false;
        while (!recovered && DateTime.now().isBefore(recoveryDeadline)) {
          final saved = await bookmarkRepository.getAllBookmarksOrEmpty(
            imageUrlResolver: (_) => const DefaultImageUrlResolver(),
          );
          recovered = saved.any(
            (bookmark) => bookmark.post.booruData is GelbooruV2PostData,
          );
          if (!recovered) {
            await Future<void>.delayed(const Duration(milliseconds: 10));
          }
        }
        expect(recovered, isTrue, reason: 'recovery write did not complete');
        await pumpUntilRecoveredPostIsVisible();
        await tester.pumpAndSettle();
        expect(find.text('post:91'), findsOneWidget);
        expect(find.byType(PostPresentationFallbackWarning), findsNothing);
        expect(repository.requests, hasLength(1));
        await tester.pumpWidget(const SizedBox.shrink());
        await storage.close();
        late PostBookmark persisted;
        await bookmarkBox.close();
        bookmarkBox = await Hive.openBox<BookmarkHiveObject>(
          'silent_bookmarks',
        );
        storage = await BookmarkTestStorage.open(bookmarkBox);
        bookmarkRepository = storage.repository(
          bookmarkBox,
          postDataCodec: (_) => const GelbooruV2PostCodec(),
        );
        persisted = (await bookmarkRepository.getAllBookmarksOrEmpty(
          imageUrlResolver: (_) => const DefaultImageUrlResolver(),
        )).single;
        expect(
          (await groupRepository.getGroup(
            '00000000-0000-4000-8000-000000000051',
          ))!.bookmarkIds,
          {
            legacy.id,
          },
        );
        expect(persisted.id, legacy.id);
        expect(persisted.createdAt, legacy.createdAt);
        expect(persisted.identity, legacy.identity);
        expect(persisted.post.booruData, isA<GelbooruV2PostData>());
        final reopened = _controller([persisted.post]);
        await reopened.refresh();
        addTearDown(reopened.dispose);
        await tester.pumpWidget(
          _BookmarkViewerHarness(
            controller: reopened,
            bookmarkRepository: bookmarkRepository,
            groupRepository: groupRepository,
            bookmarkStorage: storage,
            recoveryRepository: repository,
          ),
        );
        await pumpUntilRecoveredPostIsVisible();
        await tester.pumpAndSettle();
        expect(find.text('post:91'), findsOneWidget);
        expect(repository.requests, hasLength(1));
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await storage.close();
        await bookmarkBox.close();
        await groupBox.close();
        await directory.delete(recursive: true);
      });
    },
  );

  testWidgets(
    'legacy bookmark without an upstream post ID does not offer retry',
    (tester) async {
      VisibilityDetectorController.instance.updateInterval = Duration.zero;
      final legacy = _legacyBookmark(postId: null);
      final notifier = _RecoveryBookmarkNotifier(
        legacy,
        BookmarkGroup(id: 'kept', name: 'Kept', bookmarkIds: {legacy.id}),
      );
      final controller = _controller([legacy.post]);
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        _BookmarkViewerHarness(
          controller: controller,
          bookmarkNotifier: notifier,
          recoveryRepository: _RecoveryPostRepository(
            result: TaskEither.right(_nativePost(id: 91)),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(PostPresentationFallbackWarning), findsOneWidget);
      expect(find.text('Retry'), findsNothing);
      expect(notifier.upgrades, 0);
    },
  );
}

final _config = BooruConfig.fromJson({
  ...BooruConfig.defaultConfig(
    booruType: BooruType.gelbooruV2,
    url: 'https://gelbooru.example',
    customDownloadFileNameFormat: null,
  ).toJson(),
  'id': '00000000-0000-4000-8000-00000000000c',
});

Post _nativePost({int id = 1}) => _post(
  data: const GelbooruV2PostData(hasNotes: true),
  tags: const {'native'},
  id: id,
);

Post _fallbackPost() => _post(
  data: const UnknownPostData(
    typeKey: 'gelbooru_v2',
    schemaVersion: 99,
    custom: {'broken': true},
    reason: UnknownPostDataReason.malformedData,
  ),
  tags: const {'cached_tag'},
  id: 2,
);

Post _post({
  required BooruPostData data,
  required Set<String> tags,
  int id = 1,
}) => Post(
  origin: PostOrigin.fromSource(
    booruType: BooruType.gelbooruV2,
    booruId: _config.booruId,
    source: _config.url,
    profileIdHint: _config.id,
  ),
  core: PostCoreData(
    id: id,
    thumbnailImageUrl: 'thumbnail-$id',
    sampleImageUrl: 'sample-$id',
    originalImageUrl: 'original-$id',
    videoUrl: '',
    videoThumbnailUrl: '',
    width: 100,
    height: 100,
    format: 'jpg',
    md5: 'md5-$id',
    fileSize: 1,
    duration: 0,
    tags: tags,
    rating: Rating.general,
    hasComment: false,
    isTranslated: false,
    hasParentOrChildren: false,
    source: PostSource.none(),
    score: 0,
  ),
  booruData: data,
);

class _BookmarkViewerHarness extends StatelessWidget {
  const _BookmarkViewerHarness({
    required this.controller,
    this.initialIndex = 0,
    this.bookmarkNotifier,
    this.recoveryRepository,
    this.repositoryConfigs,
    this.bookmarkRepository,
    this.groupRepository,
    this.bookmarkStorage,
    this.home,
    this.commonCache,
    this.imageDio,
    this.previewSettingsNotifier,
    this.fixedAccess,
    this.fixedEpochs,
  });

  final PostGridController<Post> controller;
  final int initialIndex;
  final BookmarkLibraryNotifier? bookmarkNotifier;
  final PostRepository<Post>? recoveryRepository;
  final List<BooruConfig>? repositoryConfigs;
  final BookmarkHiveRepository? bookmarkRepository;
  final BookmarkGroupRepositoryHive? groupRepository;
  final BookmarkTestStorage? bookmarkStorage;
  final Widget? home;
  final ImageCacheManager? commonCache;
  final Dio? imageDio;
  final SettingsNotifier? previewSettingsNotifier;
  final ContentAccessContext? fixedAccess;
  final ContentAccessEpochs? fixedEpochs;

  @override
  Widget build(BuildContext context) => ProviderScope(
    overrides: [
      miscDataStoreProvider.overrideWith((ref) => _ViewModeStore()),
      ...?bookmarkStorage?.overrides,
      settingsNotifierProvider.overrideWith(
        () =>
            previewSettingsNotifier ??
            SettingsNotifier(
              Settings.defaultSettings.copyWith(
                reduceAnimations: true,
                showBookmarkCount: true,
              ),
            ),
      ),
      colorSchemeProvider.overrideWithValue(
        ColorScheme.fromSeed(seedColor: Colors.blue),
      ),
      connectivityProvider.overrideWith(
        (ref) => Stream.value([ConnectivityResult.wifi]),
      ),
      settingsProvider.overrideWith(
        (ref) => ref.watch(settingsNotifierProvider),
      ),
      initialSettingsBooruConfigProvider.overrideWithValue(_config),
      booruConfigProvider.overrideWith(
        () => BooruConfigNotifier(initialConfigs: [_config]),
      ),
      if (fixedAccess case final access?) ...[
        bookmarkReadAccessProvider.overrideWith((ref, target) => access),
        contentAccessEpochsProvider.overrideWithValue(fixedEpochs!),
        contentAccessForOriginProvider.overrideWith((ref, origin) => access),
        contentAccessContextProvider.overrideWith(
          (ref, key) => key == access.key ? access : null,
        ),
        viewerSourceAccessProvider.overrideWith((ref, binding) => access),
        contentProfileAccessProvider.overrideWith(
          () => _FixedProfileAccess(access),
        ),
      ],
      globalBlacklistedTagsProvider.overrideWith(_EmptyBlacklist.new),
      contentEffectivePolicyProvider.overrideWith(
        (ref, profileId) => const AsyncData('test-empty-policy'),
      ),
      booruEngineRegistryProvider.overrideWithValue(_CodecRegistry()),
      if (bookmarkRepository == null)
        bookmarkProvider.overrideWith(
          () => bookmarkNotifier ?? _EmptyBookmarkNotifier(),
        ),
      if (bookmarkRepository case final repository?)
        bookmarkRepoProvider.overrideWith((ref) => repository),
      if (groupRepository case final repository?)
        bookmarkGroupRepoProvider.overrideWith((ref) => repository),
      bookmarkUrlResolverProvider.overrideWith(
        (ref, _) => const DefaultImageUrlResolver(),
      ),
      booruPostPresentationProvider.overrideWith(
        (ref, request) => switch (request.data) {
          GelbooruV2PostData() => const _NativePresentation(),
          _ => const GenericPostPresentation(),
        },
      ),
      mediaUrlResolverProvider.overrideWith(
        (ref, config) => const _MediaResolver(),
      ),
      booruRepoProvider.overrideWith(
        (ref, config) =>
            recoveryRepository == null ? null : _AvailableBooruRepository(),
      ),
      originAwarePostRepoProvider.overrideWith((ref, config) {
        repositoryConfigs?.add(config);
        return recoveryRepository ?? EmptyPostRepository();
      }),
      booruBuilderProvider.overrideWith((ref, config) => null),
      automaticMediaLoadingEnabledProvider.overrideWithValue(
        commonCache != null,
      ),
      zoomStudyEnabledProvider.overrideWithValue(false),
      defaultImageCacheManagerProvider.overrideWithValue(
        commonCache ?? TestImageCache({}),
      ),
      deterministicFaviconDioOverride(),
      appFileSystemProvider.overrideWithValue(MemoryAppFileSystem()),
      appPlatformProvider.overrideWithValue(AppPlatform.android),
      externalUrlLauncherProvider.overrideWithValue(
        RecordingExternalUrlLauncher(),
      ),
      if (imageDio case final dio?) ...[
        dioForWidgetProvider.overrideWith((ref, config) => dio),
        mediaOverrideDioProvider.overrideWith((ref, config) => dio),
      ],
      deviceInfoProvider.overrideWithValue(DeviceInfo.empty()),
      hasPremiumLayoutProvider.overrideWithValue(false),
      showPremiumFeatsProvider.overrideWithValue(false),
      downloadServiceProvider.overrideWithValue(_DownloadService()),
      httpHeadersProvider.overrideWith((ref, config) => const {}),
      loggerProvider.overrideWithValue(const _Logger()),
      favoriteRepoProvider.overrideWith(
        (ref, config) => EmptyFavoriteRepository(),
      ),
    ],
    child: BooruLocalization(
      child: MaterialApp(
        theme: ThemeData(
          extensions: const [KurumiExtendedColorScheme()],
        ).withBoorusamaColors(),
        builder: (context, child) => KurumiTheme(
          data: KurumiThemeData.fromMaterial(
            Theme.of(context).withBoorusamaColors(),
          ),
          child: LegacyMaterialTestScope(child: child!),
        ),
        home:
            home ??
            BookmarkDetailsPage(
              initialIndex: initialIndex,
              initialThumbnailUrl: null,
              controller: controller,
            ),
      ),
    ),
  );
}

final class _EmptyBookmarkNotifier extends BookmarkLibraryNotifier {
  @override
  FutureOr<BookmarkLibraryState> build() => BookmarkLibraryState(
    bookmarks: const [],
    groups: const [],
  );
}

final class _NativePresentation
    implements BooruPostPresentation, BooruPostGridContextMenuPresentation {
  const _NativePresentation();

  @override
  PostDetailsWrapperBuilder? get detailsWrapperBuilder => null;

  @override
  bool supports(BooruPostData data) => data is GelbooruV2PostData;

  @override
  PostDetailsUIBuilder detailsBuilder(Post post) => PostDetailsUIBuilder(
    preview: {
      DetailsPart.toolbar: (context) => SliverToBoxAdapter(
        child: Column(
          children: [
            const Text('native@gelbooru.example'),
            Text('post:${post.id}'),
            const BooruMenuButtonRow(buttons: []),
          ],
        ),
      ),
    },
    full: {
      DetailsPart.toolbar: (context) => SliverToBoxAdapter(
        child: Column(
          children: [
            const Text('native@gelbooru.example'),
            Text('post:${post.id}'),
            const BooruMenuButtonRow(buttons: []),
          ],
        ),
      ),
    },
  );

  @override
  Widget buildGridContextMenu(
    BuildContext context, {
    required Post post,
    required int index,
    int? selectionIndex,
    required Widget child,
  }) => Consumer(
    builder: (context, ref, _) => Text(
      'menu@${Uri.parse(ref.watchConfigAuth.url).host}',
    ),
  );
}

PostGridController<Post> _controller(List<Post> posts) {
  final controller = PostGridController<Post>(
    fetcher: (_) => TaskEither.right(
      PostResult(posts: posts, total: posts.length),
    ),
    blacklistedTagsFetcher: () async => const {},
    mountedChecker: () => true,
    duplicateTracker: PostDuplicateTracker(),
    onError: (_) {},
    debounceDuration: Duration.zero,
  );
  controller.refresh();
  return controller;
}

PostBookmark _legacyBookmark({int? postId = 91}) => PostBookmark(
  id: 501,
  booruId: BooruType.gelbooruV2.id,
  createdAt: DateTime.utc(2025),
  updatedAt: DateTime.utc(2025, 1, 2),
  thumbnailUrl: 'thumbnail-91',
  sampleUrl: 'sample-91',
  originalUrl: 'original-91',
  sourceUrl: _config.url,
  width: 100,
  height: 100,
  md5: 'legacy-91',
  tags: const {'cached'},
  realSourceUrl: null,
  format: 'jpg',
  imageUrlResolver: const DefaultImageUrlResolver(),
  postId: postId,
  metadata: const {},
);

PostBookmark _malformedBookmark() {
  final legacy = _legacyBookmark();
  final post = _post(
    id: 91,
    tags: const {'cached'},
    data: const UnknownPostData(
      typeKey: 'gelbooru_v2',
      schemaVersion: 1,
      custom: {'broken': true},
      reason: UnknownPostDataReason.malformedData,
    ),
  );
  return PostBookmark.fromSnapshot(
    id: legacy.id,
    createdAt: legacy.createdAt,
    updatedAt: legacy.updatedAt,
    snapshot: const StoredPostCodec().encode(post),
    post: post,
    postId: post.id,
    sourceUrl: legacy.sourceUrl,
  );
}

final class _RecoveryBookmarkNotifier extends BookmarkLibraryNotifier {
  _RecoveryBookmarkNotifier(
    this.bookmark,
    this.group, {
    this.mirrors = const BookmarkMirrorState.empty(),
  });

  final PostBookmark bookmark;
  final BookmarkGroup group;
  final BookmarkMirrorState mirrors;
  var upgrades = 0;

  @override
  FutureOr<BookmarkLibraryState> build() => BookmarkLibraryState(
    bookmarks: [bookmark],
    groups: [group],
    mirrors: mirrors,
  );

  @override
  Future<void> upgradeBookmarkSnapshot(
    PostBookmark bookmark,
    Post post, {
    bool Function()? canUpgrade,
  }) async {
    if (canUpgrade?.call() == false) return;
    upgrades++;
    final snapshot = const StoredPostCodec().encode(
      post,
      dataCodec: const GelbooruV2PostCodec(),
    );
    final upgraded = PostBookmark.fromSnapshot(
      id: bookmark.id,
      createdAt: bookmark.createdAt,
      updatedAt: DateTime.utc(2026),
      snapshot: snapshot,
      post: post,
      postId: post.id,
      sourceUrl: bookmark.sourceUrl,
    );
    state = AsyncValue.data(
      BookmarkLibraryState(
        bookmarks: [upgraded],
        groups: [group],
      ),
    );
  }
}

final class _RecoveryPostRepository extends PostRepository<Post> {
  _RecoveryPostRepository({required this.result});

  final PostOrError<Post> result;
  final requests = <PostId>[];

  @override
  PostOrError<Post> getPost(PostId id, {PostFetchOptions? options}) {
    requests.add(id);
    return result;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _AvailableBooruRepository implements BooruRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _MediaResolver implements MediaUrlResolver {
  const _MediaResolver();

  @override
  String resolveMediaUrl(Post post, BooruConfigViewer config) =>
      post.sampleImageUrl;

  @override
  double? resolveMediaAspectRatio(Post post, BooruConfigViewer config) => 1;

  @override
  String resolveVideoUrl(Post post, BooruConfigViewer config) => post.videoUrl;

  @override
  double? resolveVideoAspectRatio(Post post, BooruConfigViewer config) => 1;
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
  String getDebugName() => 'bookmark details test';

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

final class _CodecRegistry extends BooruEngineRegistry {
  @override
  BooruPostCapability<BooruPostData>? getPostCapability(BooruType type) =>
      type == BooruType.gelbooruV2
      ? const BooruPostCapability(
          booruType: BooruType.gelbooruV2,
          codec: GelbooruV2PostCodec(),
          presentation: _NativePresentation(),
        )
      : type == BooruType.danbooru
      ? const BooruPostCapability(
          booruType: BooruType.danbooru,
          codec: DanbooruPostCodec(),
          presentation: GenericPostPresentation(),
        )
      : null;
}

class _CacheBookmarkNotifier extends BookmarkLibraryNotifier {
  _CacheBookmarkNotifier(BookmarkLibraryState input)
    : library = _hierarchyFixture(input);
  final BookmarkLibraryState library;
  @override
  FutureOr<BookmarkLibraryState> build() => library;
  void publish(BookmarkLibraryState value) => state = AsyncData(value);
}

Future<void> _tapFilter(WidgetTester tester, String label) async {
  final button = find.ancestor(
    of: find.text(label),
    matching: find.byType(KurumiPopupMenuButton),
  );
  await tester.ensureVisible(button);
  await tester.pump();
  final viewport = find.byWidgetPredicate(
    (widget) =>
        widget is SingleChildScrollView &&
        widget.scrollDirection == Axis.horizontal,
  );
  final visible = tester.getRect(button).intersect(tester.getRect(viewport));
  expect(visible.isEmpty, isFalse);
  await tester.tapAt(visible.center);
}

class _PreviewSettingsNotifier extends SettingsNotifier {
  _PreviewSettingsNotifier(super.initialSettings);
  @override
  Future<bool> updateWith(Settings Function(Settings) selector) async {
    state = selector(state);
    return true;
  }
}

class _ViewModeStore implements MiscDataStore {
  final _values = <String, String>{};
  @override
  String? get(String key) => _values[key];
  @override
  Future<void> put(String key, String value) async {
    _values[key] = value;
  }
}

BookmarkLibraryState _hierarchyFixture(BookmarkLibraryState input) {
  if (input.folders.isEmpty) return input;
  final ids = {
    for (final folder in input.folders)
      folder.id: Uuid.isValidUUID(fromString: folder.id)
          ? folder.id
          : const Uuid().v5(
              Namespace.url.value,
              'details-hierarchy-fixture/${folder.id}',
            ),
  };
  final converted = BookmarkHierarchyConversion.convert(
    folders: [
      for (final folder in input.folders)
        CollectionFolder(
          id: ids[folder.id]!,
          name: folder.name,
          parentId: ids[folder.parentId],
          position: folder.position,
        ),
    ],
    groups: [
      for (final group in input.groups)
        BookmarkGroup(
          id: group.id,
          name: group.name,
          bookmarkIds: group.bookmarkIds,
          addedAt: group.addedAt,
          folderId: ids[group.folderId],
          position: group.position,
        ),
    ],
  );
  return BookmarkLibraryState(
    bookmarks: input.items,
    records: input.hasUnifiedRecords ? input.records : null,
    groups: converted.groups,
    pools: input.pools,
    legacyFolderGroupIds: {
      for (final entry in ids.entries)
        entry.key: converted.folderIdMapping[entry.value]!,
    },
  );
}

class _EmptyBlacklist extends GlobalBlacklistedTagsNotifier {
  @override
  IList<BlacklistedTag> build() => <BlacklistedTag>[].lock;
}

class _FixedProfileAccess extends ContentProfileAccess {
  _FixedProfileAccess(this.access);
  final ContentAccessContext access;
  @override
  ContentAccessContext? build(String profileId) =>
      profileId == access.key.profileId ? access : null;
}
