import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:booru_clients/pixiv.dart';
import 'package:boorusama/boorus/pixiv/client_provider.dart';
import 'package:boorusama/boorus/pixiv/pixiv.dart';
import 'package:boorusama/core/bookmarks/src/data/hive/bookmark_group_hive_object.dart';
import 'package:boorusama/core/bookmarks/src/data/hive/bookmark_group_repository_hive.dart';
import 'package:boorusama/core/bookmarks/src/data/hive/bookmark_hive_object.dart';
import 'package:boorusama/core/bookmarks/src/data/hive/unified_bookmark_group_repository.dart';
import 'package:boorusama/core/bookmarks/src/data/hive/unified_bookmark_repository.dart';
import 'package:boorusama/core/bookmarks/src/data/providers.dart';
import 'package:boorusama/core/bookmarks/src/providers/bookmark_provider.dart';
import 'package:boorusama/core/bookmarks/src/providers/suggestion_provider.dart';
import 'package:boorusama/core/bookmarks/src/types/bookmark_group.dart';
import 'package:boorusama/core/bookmarks/src/types/bookmark_view.dart';
import 'package:boorusama/core/bookmarks/src/types/content_group_bookmark.dart';
import 'package:boorusama/core/bookmarks/src/widgets/bookmark_local_group_card.dart';
import 'package:boorusama/core/bookmarks/src/widgets/bookmark_native_group_card.dart';
import 'package:boorusama/core/bookmarks/src/widgets/bookmark_scroll_view.dart';
import 'package:boorusama/core/boorus/booru/types.dart';
import 'package:boorusama/core/configs/config/types.dart';
import 'package:boorusama/core/configs/manage/providers.dart';
import 'package:boorusama/core/hive/hive_adapters.dart';
import 'package:boorusama/core/local_media/local_media_library.dart';
import 'package:boorusama/core/local_media/local_media_models.dart';
import 'package:boorusama/core/local_media/local_media_providers.dart';
import 'package:boorusama/core/local_media/local_media_reference.dart';
import 'package:boorusama/core/navigation/app_navigation_shell.dart';
import 'package:boorusama/core/navigation/destination_id.dart';
import 'package:boorusama/core/navigation/navigation_controller.dart';
import 'package:boorusama/core/posts/cross_profile_lookup/bulk_lookup_controller.dart';
import 'package:boorusama/core/posts/details_pageview/widgets.dart';
import 'package:boorusama/core/posts/listing/src/widgets/default_image_grid_item.dart';
import 'package:boorusama/core/posts/post/providers.dart';
import 'package:boorusama/core/posts/post/types.dart';
import 'package:boorusama/core/posts/sources/types.dart';
import 'package:boorusama/core/widgets/multi_selection_action_bar.dart';
import 'package:boorusama/foundation/data_mutation_coordinator.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:kurumi/material.dart';
import 'package:selection_mode/selection_mode.dart';

import '../boorus/pixiv/works/work_test_fixtures.dart';
import '../core/posts/details/progressive_image_test_utils.dart'
    show lowerPng, targetPng;
import '../cross_profile_lookup/providers_test.dart' show Profiles;
import 'support/app_flow_finders.dart';
import 'support/fake_booru_backend.dart';
import 'support/fake_image_dio.dart';
import 'support/headless_app_harness.dart';

const _firstHash = '0123456789abcdef0123456789abcdef';
const _secondHash = 'fedcba9876543210fedcba9876543210';
const _thirdHash = '00112233445566778899aabbccddeeff';
const _fourthHash = 'ffeeddccbbaa99887766554433221100';

void main() {
  testWidgets('Local Media selection exports exact matches and misses', (
    tester,
  ) async {
    final directory = Directory.systemTemp.createTempSync('local-bulk-lookup');
    addTearDown(() => directory.deleteSync(recursive: true));
    final library = (await tester.runAsync(
      () => LocalMediaLibrary.open(directory),
    ))!;
    addTearDown(library.close);
    await tester.runAsync(() async {
      for (final bytes in [lowerPng, targetPng]) {
        await library.import(
          Stream.value(bytes),
          inspect: (_, _) async => (width: 1, height: 1, durationMs: null),
          cancellation: LocalMediaCancellation(),
          budget: LocalMediaImportBudget(),
        );
      }
    });
    final [matched, missed] = library.list();
    final backend = FakeBooruBackend();
    for (final profile in [backend.config, backend.configB]) {
      backend.enqueuePosts(
        siteUrl: profile.url,
        query: 'md5:${matched.md5}',
        page: 1,
        posts: profile == backend.configB
            ? [TestPost(id: 201, md5: matched.md5)]
            : [],
      );
      backend.enqueuePosts(
        siteUrl: profile.url,
        query: 'md5:${missed.md5}',
        page: 1,
        posts: [],
      );
    }
    final harness = await _mount(
      tester,
      backend,
      viewportSize: const Size(412, 850),
      extraOverrides: [
        localMediaAvailableProvider.overrideWithValue(true),
        localMediaLibraryProvider.overrideWith((_) => library),
      ],
    );
    final chooseProfile = find.byTooltip('Choose a Profile').hitTestable();
    await harness.pumpUntilFound(tester, chooseProfile);
    await tester.tap(chooseProfile);
    final localMedia = find.text('Local Media').hitTestable();
    await harness.pumpUntilFound(tester, localMedia);
    await tester.tap(localMedia);
    final tiles = find.byType(DefaultImageGridItem<Post>).hitTestable();
    await harness.pumpUntil(tester, () => tiles.evaluate().length == 2);
    final container = ProviderScope.containerOf(tester.element(tiles.first));
    final matchedPost = matched.toPost();
    await harness.pumpUntilComplete(
      tester,
      container
          .read(bookmarkProvider.notifier)
          .addBookmark(
            BooruConfig.empty.auth,
            matchedPost,
          ),
    );
    final initial = container.read(bookmarkProvider).requireValue;
    final saved = initial.storedBookmarkForPost(matchedPost)!;
    expect(initial.membershipsForId(saved.id), {defaultBookmarkGroupId});
    await tester.longPress(tiles.first);
    await tester.pump();
    await tester.tap(tiles.last);
    await tester.pump();
    final lookup = find.byKey(const Key('selection-bulk-lookup')).hitTestable();
    await harness.pumpUntilFound(tester, lookup);
    await tester.tap(lookup);
    final search = find.widgetWithText(FilledButton, 'Search').hitTestable();
    await harness.pumpUntilFound(tester, search);
    await tester.tap(search);
    final allow = find.widgetWithText(FilledButton, 'Allow Once').hitTestable();
    await harness.pumpUntilFound(tester, allow);
    expect(container.read(bulkLookupControllerProvider), isNull);
    await tester.tap(allow);
    await harness.pumpUntilFound(
      tester,
      find.byKey(const Key('bulk-lookup-group-progress')),
    );
    await harness.pumpUntil(
      tester,
      () =>
          container.read(bulkLookupControllerProvider)?.phase ==
          BulkLookupPhase.completed,
    );
    final progress = container.read(bulkLookupControllerProvider)!;
    expect(_activeDestination(tester), _bookmarks);
    expect(progress.checked, 2);
    final state = container.read(bookmarkProvider).requireValue;
    final missId = _group(
      container,
      'No Matches',
      parent: progress.groupId,
    ).bookmarkIds.single;
    expect(
      state.bookmarksById[missId]!.post.booruData,
      LocalMediaPostData(missed.reference),
    );
    final matchId = _group(container, 'Exact MD5').bookmarkIds.single;
    expect(state.bookmarksById[matchId]!.post.id, 201);
    expect(state.bookmarksById[saved.id], saved);
    expect(state.membershipsForId(saved.id), {defaultBookmarkGroupId});
    expect(progress.unresolved, 0);
    await harness.pumpUntil(
      tester,
      () => find.text('Creating result groups…').evaluate().isEmpty,
    );
    await _tapBrowse(tester, harness);
    await harness.pumpUntil(tester, () => tiles.evaluate().length == 2);
    expect(
      _activeDestination(tester),
      const DestinationId.app(AppDestination.localMedia),
    );
    expect(SelectionMode.of(tester.element(tiles.first)).isActive, isFalse);
    await harness.teardown(tester);
  });

  testWidgets(
    'browsing lookup saves before the next request finishes and keeps results on cancel',
    (
      tester,
    ) async {
      final backend = FakeBooruBackend();
      final source = PostSource.pixiv(123456);
      backend.posts
        ..clear()
        ..addAll([
          TestPost(id: 101, md5: _firstHash, source: source),
          TestPost(id: 102, md5: _secondHash),
        ]);
      final first = backend.enqueuePostGate(
        siteUrl: backend.configB.url,
        query: 'md5:$_firstHash',
        page: 1,
      );
      backend.enqueuePosts(
        siteUrl: backend.configB.url,
        query: 'pixiv_id:123456',
        page: 1,
        posts: [TestPost(id: 201, md5: _firstHash, source: source)],
      );
      final pending = backend.enqueuePostGate(
        siteUrl: backend.configB.url,
        query: 'md5:$_secondHash',
        page: 1,
      );
      addTearDown(pending.cancelWithFailure);
      addTearDown(first.cancelWithFailure);
      final harness = await _mount(
        tester,
        backend,
        viewportSize: kMobileViewport,
      );
      await harness.pumpUntilFound(tester, postTile(102));
      final browseController = postController(tester);
      final container = ProviderScope.containerOf(
        tester.element(postTile(101)),
      );
      await _start(tester, harness, [101, 102], includeSource: true);
      final progress = find.byKey(const Key('bulk-lookup-group-progress'));
      await harness.pumpUntilFound(tester, progress);
      expect(_activeDestination(tester), _bookmarks);
      final started = container.read(bulkLookupControllerProvider)!;
      expect(started.phase, BulkLookupPhase.running);
      expect(_sourceIds(container, 'Unprocessed', started.groupId!), {
        101,
        102,
      });
      await tester.tap(find.byKey(const Key('bookmark-group-view-mode')));
      await harness.pumpUntilFound(tester, find.byType(BookmarkScrollView));
      expect(progress, findsOneWidget);
      await tester.tap(find.byKey(const Key('bookmark-group-view-mode')));
      await harness.settle(tester);

      await tester.binding.handlePopRoute();
      await harness.settle(tester);
      expect(progress, findsNothing);
      expect(_activeDestination(tester), _bookmarks);
      expect(
        find
            .widgetWithText(BookmarkLocalGroupCard, started.title)
            .hitTestable(),
        findsOneWidget,
      );
      await _tapBrowse(tester, harness);
      expect(
        _activeDestination(tester),
        DestinationId.browse(backend.config.id),
      );
      expect(postTile(101).hitTestable(), findsOneWidget);
      expect(postController(tester), same(browseController));
      expect(container.read(bulkLookupControllerProvider)?.active, isTrue);
      first.completeSuccess(
        testPostResult([TestPost(id: 201, md5: _firstHash, source: source)]),
      );

      await harness.pumpUntil(
        tester,
        () => container.read(bulkLookupControllerProvider)?.checked == 1,
        description:
            'first result to commit while the second request is pending',
      );
      expect(pending.isCompleted, isFalse);
      expect(_sourceIds(container, 'Unprocessed', started.groupId!), {102});
      expect(
        _group(container, 'No Matches', parent: started.groupId).bookmarkIds,
        isEmpty,
      );
      final nav = find.byKey(const Key('bulk-lookup-navigation')).hitTestable();
      final menu = find.byKey(const Key('nav-menu-toggle')).hitTestable();
      await harness.pumpUntilFound(tester, menu);
      await tester.tap(menu);
      await harness.pumpUntilFound(tester, nav);
      await tester.tap(nav);
      final open = find
          .widgetWithText(TextButton, 'Open Results')
          .hitTestable();
      await harness.pumpUntilFound(tester, open);
      await tester.tap(open);
      await harness.pumpUntilFound(
        tester,
        find.byKey(const Key('bulk-lookup-group-progress')),
      );
      expect(_activeDestination(tester), _bookmarks);
      expect(
        container.read(bulkLookupControllerProvider)?.groupId,
        started.groupId,
      );
      final cancel = find.widgetWithText(TextButton, 'Cancel').hitTestable();
      await harness.pumpUntilFound(tester, cancel);
      await tester.tap(cancel);
      pending.completeSuccess(
        testPostResult([TestPost(id: 202, md5: _secondHash)]),
      );
      await harness.pumpUntil(
        tester,
        () =>
            container.read(bulkLookupControllerProvider)?.phase ==
            BulkLookupPhase.cancelled,
      );
      expect(container.read(bulkLookupControllerProvider)?.checked, 1);
      final results = _group(container, 'Exact MD5').bookmarkIds;
      expect(_group(container, 'Pixiv Artwork ID').bookmarkIds, results);
      final state = container.read(bookmarkProvider).requireValue;
      expect(results.map((id) => state.bookmarksById[id]!.post.id), [201]);
      expect(
        _group(container, 'No Matches', parent: started.groupId).bookmarkIds,
        isEmpty,
      );
      expect(_sourceIds(container, 'Unprocessed', started.groupId!), {102});
      expect(
        state.bookmarksById.values.map((b) => b.post.id),
        unorderedEquals([102, 201]),
      );
      await harness.teardown(tester);
    },
  );

  testWidgets(
    'lookup leaves a destination chosen while result groups are being created',
    (
      tester,
    ) async {
      final backend = FakeBooruBackend();
      backend.posts
        ..clear()
        ..addAll([
          TestPost(id: 101, md5: _firstHash),
          TestPost(id: 102, md5: _secondHash),
        ]);
      for (final hash in [_firstHash, _secondHash]) {
        backend.enqueuePosts(
          siteUrl: backend.configB.url,
          query: 'md5:$hash',
          page: 1,
          posts: [],
        );
      }
      final harness = await _mount(
        tester,
        backend,
        viewportSize: kMobileViewport,
      );
      await harness.pumpUntilFound(tester, postTile(101));
      final element = tester.element(postTile(101));
      final container = ProviderScope.containerOf(element);
      await harness.pumpUntil(
        tester,
        () => container.read(bookmarkProvider).hasValue,
      );
      final release = Completer<void>();
      addTearDown(() {
        if (!release.isCompleted) release.complete();
      });
      final held = container
          .read(dataMutationCoordinatorProvider)
          .runExclusive(
            () => release.future,
          );
      await _start(tester, harness, [101, 102]);
      await harness.pumpUntil(
        tester,
        () =>
            container.read(bulkLookupControllerProvider)?.phase ==
            BulkLookupPhase.starting,
      );
      await tester.binding.handlePopRoute();
      await harness.settle(tester);
      final following = find
          .byKey(const Key('nav-shortcut-following'))
          .hitTestable();
      await harness.pumpUntilFound(tester, following);
      await tester.tap(following);
      await harness.settle(tester);
      const followingDestination = DestinationId.app(AppDestination.following);
      expect(_activeDestination(tester), followingDestination);
      release.complete();
      await harness.pumpUntilComplete(tester, held);
      await harness.pumpUntil(
        tester,
        () =>
            container.read(bulkLookupControllerProvider)?.phase ==
            BulkLookupPhase.completed,
      );
      expect(_activeDestination(tester), followingDestination);
      expect(container.read(bulkLookupControllerProvider)?.unmatched, 2);
      await harness.pumpUntil(
        tester,
        () => find.text('Creating result groups…').evaluate().isEmpty,
      );
      await harness.teardown(tester);
    },
  );

  testWidgets(
    'bookmark lookup binds each source independently and separates misses from failures',
    (
      tester,
    ) async {
      final backend = FakeBooruBackend();
      backend.enqueuePosts(
        siteUrl: backend.configB.url,
        query: 'md5:$_firstHash',
        page: 1,
        posts: [TestPost(id: 301, md5: _firstHash)],
      );
      backend.enqueuePosts(
        siteUrl: backend.config.url,
        query: 'md5:$_secondHash',
        page: 1,
        posts: [TestPost(id: 302, md5: _secondHash)],
      );
      backend.enqueuePosts(
        siteUrl: backend.configB.url,
        query: 'md5:$_thirdHash',
        page: 1,
        posts: [],
      );
      final failure = backend.enqueuePostGate(
        siteUrl: backend.configB.url,
        query: 'md5:$_fourthHash',
        page: 1,
      )..cancelWithFailure();
      expect(failure.isCompleted, isTrue);
      final harness = await _mount(tester, backend);
      await harness.pumpUntilFound(tester, postTile(101));
      final container = ProviderScope.containerOf(
        tester.element(postTile(101)),
      );
      final notifier = container.read(bookmarkProvider.notifier);
      for (final (profile, id, hash) in [
        (backend.config, 101, _firstHash),
        (backend.configB, 102, _secondHash),
        (backend.config, 103, _thirdHash),
        (backend.config, 104, _fourthHash),
      ]) {
        await notifier.addPostsToGroup(
          profile.auth,
          [TestPost(id: id, md5: hash, origin: postOriginFromConfig(profile))],
          defaultBookmarkGroupId,
        );
        await tester.pump();
      }
      final initial = container.read(bookmarkProvider).requireValue;
      final savedMembers =
          initial.groupsById[defaultBookmarkGroupId]!.bookmarkIds;
      expect(savedMembers, contains(0));
      await harness.pumpUntilComplete(
        tester,
        container
            .read(navigationControllerProvider.notifier)
            .selectDestination(
              _bookmarks,
            ),
      );
      final defaultGroup = find
          .byKey(
            const ValueKey(('bookmark-card', defaultBookmarkGroupId)),
          )
          .hitTestable();
      await harness.pumpUntilFound(tester, defaultGroup);
      await tester.tap(defaultGroup);
      await harness.pumpUntilFound(tester, postTile(104).hitTestable());
      await harness.settle(tester);
      await _start(tester, harness, [101, 102, 103, 104]);
      await harness.pumpUntil(
        tester,
        () =>
            container.read(bulkLookupControllerProvider)?.phase ==
            BulkLookupPhase.completed,
      );
      final progress = container.read(bulkLookupControllerProvider)!;
      expect(_activeDestination(tester), _bookmarks);
      expect(
        find.byKey(const Key('bulk-lookup-group-progress')),
        findsOneWidget,
      );
      expect(
        (progress.matched, progress.unmatched, progress.unresolved),
        (2, 1, 1),
      );
      final state = container.read(bookmarkProvider).requireValue;
      expect(
        state.groups.where((group) => group.name == 'Unprocessed'),
        isEmpty,
      );
      expect(
        state.groupsById[defaultBookmarkGroupId]!.bookmarkIds,
        savedMembers,
      );
      for (final (name, postId) in [('No Matches', 103), ('Unresolved', 104)]) {
        expect(
          _group(container, name, parent: progress.groupId).bookmarkIds,
          savedMembers
              .where((id) => state.bookmarksById[id]!.post.id == postId)
              .toSet(),
        );
      }
      final hits = _group(container, 'Matches', parent: progress.groupId);
      for (final (profile, postId) in [
        (backend.configB, 301),
        (backend.config, 302),
      ]) {
        final destination = _group(container, profile.name, parent: hits.id);
        final method = _group(container, 'Exact MD5', parent: destination.id);
        final bookmark = state.bookmarksById[method.bookmarkIds.single]!;
        expect(bookmark.post.id, postId);
        expect(bookmark.post.origin, postOriginFromConfig(profile));
      }
      await harness.pumpUntilComplete(
        tester,
        container.read(
          bookmarkTagIndexProvider(const BookmarkView.defaultGroup()).future,
        ),
      );
      await harness.pumpUntil(
        tester,
        () => find.text('Creating result groups…').evaluate().isEmpty,
      );
      await harness.teardown(tester);
    },
  );

  for (final (duplicate, revoke) in [
    (false, false),
    (true, false),
    (false, true),
  ]) {
    testWidgets(
      'bulk saves native Pixiv Works and the conclusive miss, duplicate=$duplicate, revoke=$revoke',
      (
        tester,
      ) async {
        final backend = FakeBooruBackend(
          additionalBoorus: {BooruType.pixiv: createPixiv().parser.parse()},
        )..registry.register(BooruType.pixiv, createPixiv());
        final pixiv = workAccess().config!.copyWith(
          name: 'Pixiv Profile',
          apiKey: 'fixture-pixiv-token',
        );
        final secondWork = duplicate ? 401 : 402;
        backend.posts
          ..clear()
          ..addAll([
            TestPost(id: 101, md5: _firstHash, source: PostSource.pixiv(401)),
            TestPost(
              id: 102,
              md5: _secondHash,
              source: PostSource.pixiv(secondWork),
            ),
            TestPost(id: 103, md5: _thirdHash),
          ]);
        for (final hash in [_firstHash, _secondHash, _thirdHash]) {
          backend.enqueuePosts(
            siteUrl: backend.configB.url,
            query: 'md5:$hash',
            page: 1,
            posts: [],
          );
        }
        final response = revoke ? Completer<PixivIllustDto?>() : null;
        final client = _ArtworkClient(secondResponse: response?.future);
        final profiles = Profiles([backend.config, backend.configB, pixiv]);
        final harness = await _mount(
          tester,
          backend,
          pixiv: pixiv,
          viewportSize: duplicate || revoke
              ? const Size(1200, 840)
              : kMobileViewport,
          extraOverrides: [
            deterministicImageDioOverride(),
            deterministicFaviconDioOverride(),
            if (revoke) booruConfigProvider.overrideWith(() => profiles),
            pixivClientProvider.overrideWith((_, auth) {
              expect(auth, pixiv.auth);
              return client;
            }),
          ],
        );
        await harness.pumpUntilFound(tester, postTile(103));
        final container = ProviderScope.containerOf(
          tester.element(postTile(101)),
        );
        await _start(tester, harness, [101, 102, 103]);
        await harness.pumpUntilFound(
          tester,
          find.byKey(const Key('bulk-lookup-group-progress')),
        );
        if (revoke) {
          await harness.pumpUntil(
            tester,
            () => container.read(bulkLookupControllerProvider)?.checked == 1,
          );
          profiles.replace([backend.config, backend.configB]);
          response!.complete(work(id: secondWork, pageCount: 2));
        }
        await harness.pumpUntil(
          tester,
          () =>
              container.read(bulkLookupControllerProvider)?.phase ==
              BulkLookupPhase.completed,
        );
        final progress = container.read(bulkLookupControllerProvider)!;
        expect(
          (progress.matched, progress.unmatched, progress.unresolved),
          (revoke ? 1 : 2, 1, revoke ? 1 : 0),
        );
        expect(client.requests, [401, secondWork]);
        expect(_sourceIds(container, 'No Matches', progress.groupId!), {103});
        if (revoke) {
          expect(_sourceIds(container, 'Unresolved', progress.groupId!), {102});
        }
        final hits = _group(container, 'Matches', parent: progress.groupId);
        final target = _group(container, 'Pixiv Profile', parent: hits.id);
        final method = _group(container, 'Pixiv Artwork ID', parent: target.id);
        final library = container.read(bookmarkProvider).requireValue;
        final saved = method.bookmarkIds.map(
          (id) => library.byId[id]! as ContentGroupBookmark,
        );
        expect(
          saved.map((record) => record.reference.sourceKey),
          unorderedEquals({'work:401', if (!revoke) 'work:$secondWork'}),
        );
        expect(saved.map((record) => record.sourceProfileHint).toSet(), {
          pixiv.id,
        });
        await harness.pumpUntil(
          tester,
          () => find.text('Creating result groups…').evaluate().isEmpty,
        );
        if (revoke || duplicate) {
          await harness.teardown(tester);
          return;
        }
        for (final label in ['Matches', 'Pixiv Profile', 'Pixiv Artwork ID']) {
          final card = find
              .widgetWithText(BookmarkLocalGroupCard, label)
              .hitTestable();
          await harness.pumpUntilFound(tester, card);
          await tester.tap(card);
          await harness.settle(tester);
        }
        final artwork = find
            .widgetWithText(BookmarkNativeGroupCard, 'Work 401')
            .hitTestable();
        await harness.pumpUntilFound(tester, artwork);
        await tester.tap(artwork);
        await harness.pumpUntilFound(tester, find.byType(PostDetailsPageView));
        await harness.settle(tester);
        await harness.teardown(tester);
      },
    );
  }
}

const _bookmarks = DestinationId.app(AppDestination.bookmarks);

DestinationId _activeDestination(WidgetTester tester) =>
    tester.widget<AppNavigationShell>(find.byType(AppNavigationShell)).active;

Future<void> _tapBrowse(WidgetTester tester, HeadlessAppHarness harness) async {
  final browse = find.byKey(const Key('nav-shortcut-browse')).hitTestable();
  await harness.pumpUntilFound(tester, browse);
  await tester.tap(browse);
  await harness.settle(tester);
}

class _ArtworkClient extends Fake implements PixivClient {
  _ArtworkClient({this.secondResponse});

  final Future<PixivIllustDto?>? secondResponse;
  final requests = <int>[];

  @override
  Future<PixivIllustDto?> getIllustDetail({required int illustId}) {
    requests.add(illustId);
    return illustId == 402 && secondResponse != null
        ? secondResponse!
        : Future.value(work(id: illustId, pageCount: 2));
  }
}

Set<int> _sourceIds(ProviderContainer container, String name, String parent) {
  final library = container.read(bookmarkProvider).requireValue;
  return _group(
    container,
    name,
    parent: parent,
  ).bookmarkIds.map((id) => library.bookmarksById[id]!.post.id).toSet();
}

BookmarkGroup _group(
  ProviderContainer container,
  String name, {
  String? parent,
}) => container
    .read(bookmarkProvider)
    .requireValue
    .groups
    .singleWhere(
      (group) =>
          group.name == name &&
          (parent == null || group.parentGroupId == parent),
    );

Future<void> _start(
  WidgetTester tester,
  HeadlessAppHarness harness,
  List<int> ids, {
  bool includeSource = false,
}) async {
  await tester.longPress(postTile(ids.first).hitTestable());
  await harness.settle(tester);
  for (final id in ids.skip(1)) {
    await tester.tap(postTile(id).hitTestable());
    await tester.pump();
  }
  final selection = SelectionMode.of(
    tester.element(postTile(ids.first).hitTestable()),
  );
  expect(selection.selection, hasLength(ids.length));
  final more = find
      .descendant(
        of: find.byType(MultiSelectionActionBar),
        matching: find.byIcon(Icons.more_horiz),
      )
      .hitTestable();
  await harness.pumpUntilFound(tester, more);
  await tester.tap(more.last);
  await harness.settle(tester);
  final action = find.text('Find on Other Profiles').hitTestable();
  await harness.pumpUntilFound(tester, action);
  await tester.tap(action);
  await harness.settle(tester);
  expect(find.text('Matching Profiles'), findsOneWidget);
  if (includeSource) {
    await tester.tap(
      find.widgetWithText(FilterChip, 'Pixiv Artwork ID').hitTestable(),
    );
    await tester.pump();
  }
  final search = find.widgetWithText(FilledButton, 'Search').hitTestable();
  await harness.pumpUntilFound(tester, search);
  await tester.tap(search);
}

Future<HeadlessAppHarness> _mount(
  WidgetTester tester,
  FakeBooruBackend backend, {
  BooruConfig? pixiv,
  Size viewportSize = const Size(1200, 840),
  List<Override> extraOverrides = const [],
}) async {
  const path = '/bulk-lookup-flow-memory';
  const groupName = 'groups_hierarchy_v2';
  const organizationName = 'organization_hierarchy_v2';
  Hive.init(path);
  if (!Hive.isAdapterRegistered(4)) {
    Hive.registerAdapter(BookmarkHiveObjectAdapter());
  }
  if (!Hive.isAdapterRegistered(5)) {
    Hive.registerAdapter(BookmarkGroupHiveObjectAdapter());
  }
  final rows = await Hive.openBox<BookmarkHiveObject>(
    'posts',
    bytes: Uint8List(0),
  );
  final payloads = await Hive.openBox<dynamic>('payloads', bytes: Uint8List(0));
  final metadata = await Hive.openBox<dynamic>('metadata', bytes: Uint8List(0));
  final groupRows = await Hive.openBox<BookmarkGroupHiveObject>(
    groupName,
    bytes: Uint8List(0),
  );
  final organization = await Hive.openBox<dynamic>(
    organizationName,
    bytes: Uint8List(0),
  );
  final coordinator = DataMutationCoordinator();
  final posts = BookmarkHiveRepository(
    rows,
    groupPayloadBox: payloads,
    metadataBox: metadata,
    coordinator: coordinator,
    postDataCodec: (_) => const EmptyPostDataCodec('test'),
    syncBoxes: (_) async {},
  );
  await posts.readAll();
  await metadata.put('activeOrganization', {
    'version': 2,
    'hierarchyPlanHash': 'fixture',
    'generation': {'groups': groupName, 'organization': organizationName},
  });
  await IOOverrides.runZoned(
    posts.readAll,
    createFile: (requested) {
      if (requested == '$path/$groupName.hive' ||
          requested == '$path/$organizationName.hive') {
        return _PresentGeneration();
      }
      throw StateError('Unexpected generation path: $requested');
    },
  );
  final groups = UnifiedBookmarkGroupRepository(
    bookmarks: posts,
    reader: BookmarkGroupRepositoryHive(
      groupRows,
      organizationBox: organization,
    ),
  );
  addTearDown(Hive.close);
  return HeadlessAppHarness.mount(
    tester,
    runtime: backend.createRuntime(
      configs: [backend.config, backend.configB, ?pixiv],
      bookmarkRepository: posts,
    ),
    booruBackend: backend,
    viewportSize: viewportSize,
    additionalOverrides: [
      dataMutationCoordinatorProvider.overrideWithValue(coordinator),
      bookmarkGroupRepoProvider.overrideWith((_) => Future.value(groups)),
      ...extraOverrides,
    ],
  );
}

class _PresentGeneration implements File {
  @override
  Future<bool> exists() async => true;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
