import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:booru_clients/nhentai.dart';
import 'package:boorusama/boorus/nhentai/availability.dart';
import 'package:boorusama/boorus/nhentai/client_provider.dart';
import 'package:boorusama/boorus/nhentai/favorites/account.dart';
import 'package:boorusama/boorus/nhentai/favorites/cache.dart';
import 'package:boorusama/boorus/nhentai/galleries/capability.dart';
import 'package:boorusama/boorus/nhentai/galleries/listing.dart';
import 'package:boorusama/boorus/nhentai/galleries/source.dart';
import 'package:boorusama/boorus/nhentai/search/page.dart';
import 'package:boorusama/boorus/nhentai/tags/store.dart';
import 'package:boorusama/core/bookmarks/src/data/hive/bookmark_group_hive_object.dart';
import 'package:boorusama/core/bookmarks/src/data/hive/bookmark_group_repository_hive.dart';
import 'package:boorusama/core/bookmarks/src/data/hive/bookmark_hive_object.dart';
import 'package:boorusama/core/bookmarks/src/data/hive/unified_bookmark_group_repository.dart';
import 'package:boorusama/core/bookmarks/src/data/hive/unified_bookmark_repository.dart';
import 'package:boorusama/core/bookmarks/src/data/providers.dart';
import 'package:boorusama/core/bookmarks/src/providers/bookmark_provider.dart';
import 'package:boorusama/core/bookmarks/src/providers/bookmark_read_access.dart';
import 'package:boorusama/core/bookmarks/src/widgets/bookmark_native_group_card.dart';
import 'package:boorusama/core/bookmarks/src/types/bookmark_group.dart';
import 'package:boorusama/core/bookmarks/src/types/bookmark_mirror_state.dart';
import 'package:boorusama/core/bookmarks/src/types/content_group_bookmark.dart';
import 'package:boorusama/core/bookmarks/src/types/stored_group_snapshot.dart';
import 'package:boorusama/core/bookmarks/src/widgets/bookmark_batch_dialog.dart';
import 'package:boorusama/core/bookmarks/src/widgets/selected_content_groups_bookmark_button.dart';
import 'package:boorusama/core/boorus/booru/types.dart';
import 'package:boorusama/core/cache/providers.dart';
import 'package:boorusama/core/configs/config/types.dart';
import 'package:boorusama/core/configs/manage/providers.dart';
import 'package:boorusama/core/content/anonymous_source_policy.dart';
import 'package:boorusama/core/content/content_access_provider.dart';
import 'package:boorusama/core/content/nhentai_public_transport.dart';
import 'package:boorusama/core/content/groups/group_source_provider.dart';
import 'package:boorusama/core/content/types.dart';
import 'package:boorusama/core/content/groups/group_capability.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:boorusama/core/content/widgets/native_content_grid.dart';
import 'package:boorusama/core/hive/hive_adapters.dart';
import 'package:boorusama/core/http/client/coordination.dart';
import 'package:boorusama/core/posts/favorites/widgets.dart';
import 'package:boorusama/core/posts/filter/src/types/post_media_filter.dart';
import 'package:boorusama/core/selection/collection_selection_bar.dart';
import 'package:boorusama/core/posts/pools/pool_grid_item.dart';
import 'package:boorusama/core/posts/post/types.dart';
import 'package:boorusama/foundation/data_mutation_coordinator.dart';
import 'package:dio/dio.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:boorusama/core/bookmarks/src/widgets/scoped_bookmark_button.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:kurumi/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../core/search/following_topics/following_topic_test_utils.dart';
import '../../support/fakes/memory_repositories.dart'
    show MemoryPersistentCacheStore;
import '../../support/native_favorite_selection_capture.dart';
import 'fixtures.dart';
import 'tag_store_test.dart' show Cache;

const _targetName = 'Local bookmark group';
const _targetId = '12345678-1234-4234-8234-123456789abc';
const _otherId = '55555555-5555-4555-8555-555555555555';
const _receivedName = 'Received bookmark group';
const _receivedId = '22222222-2222-4222-8222-222222222222';
const _favoriteIds = {101, 102};

void main() {
  testWidgets(
    'a received Gallery reopens with its own remote favorite account',
    (tester) async {
      addTearDown(Hive.close);
      final (coordinator, repository, groups) = (await tester.runAsync(
        _openBookmarkLibrary,
      ))!;
      final config = galleryAccess().config!.copyWith(
        apiKey: 'fixture-gallery-api-key',
      );
      final access = ContentAccessContext.profile(
        config: config,
        authEpoch: 1,
        policyEpoch: 1,
      );
      final reference = const ContentReferenceCodec().parse(
        engine: BooruType.nhentai,
        site: Uri.parse(config.url),
        kind: ContentKind.group,
        sourceKey: 'gallery:101',
      );
      final draft = ContentGroupBookmark(
        id: 0,
        snapshot: StoredGroupSnapshot(
          summary: ContentGroupSummary(reference: reference),
        ),
        createdAt: DateTime.utc(2026),
        observedAt: DateTime.utc(2026),
      );
      final receivedRecordId = (await tester.runAsync(
        () => _storeReceivedGallery(repository, draft),
      ))!;
      final requests = <(String, String)>[];
      final accountDio = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (request, handler) {
              requests.add((request.method, request.uri.path));
              handler.resolve(
                Response(
                  requestOptions: request,
                  statusCode: 200,
                  data: {'favorited': false},
                ),
              );
            },
          ),
        );
      addTearDown(() => accountDio.close(force: true));
      final harness = FollowingTopicHarness(
        profiles: [config],
        overrides: [
          dataMutationCoordinatorProvider.overrideWithValue(coordinator),
          currentReadOnlyBooruConfigProvider.overrideWithValue(config),
          contentProfileAccessProvider.overrideWith(
            () => _ProfileAccess(access),
          ),
          contentAccessContextProvider(access.key).overrideWithValue(access),
          booruGroupCapabilityProvider(BooruType.nhentai)
              .overrideWith(createNhentaiGroupCapability),
          nhentaiAvailableProvider.overrideWithValue(true),
          persistentCacheStoreProvider.overrideWithValue(
            MemoryPersistentCacheStore(),
          ),
          nhentaiAccountClientProvider(access.key)
              .overrideWithValue(NhentaiAccountClient(dio: accountDio)),
          bookmarkRepoProvider.overrideWith((_) => repository),
          bookmarkGroupRepoProvider.overrideWith((_) => groups),
          bookmarkUrlResolverProvider.overrideWith(
            (_, _) => const DefaultImageUrlResolver(),
          ),
        ],
      );
      addTearDown(harness.dispose);
      final container = harness.container;
      final remoteState = nhentaiFavoriteCacheProvider(
        nhentaiFavoriteOwner(access),
      );
      final cache = container.read(remoteState.notifier);
      await cache.observeFavorites(_favoriteIds, cache.beginRead());
      final record = (await tester.runAsync(() async {
        await container
            .read(bookmarkProvider.notifier)
            .addContentGroupDraftsToGroup([draft], _targetId);
        return (await repository.readAll())
            .whereType<ContentGroupBookmark>()
            .single;
      }))!;
      expect(record.id, receivedRecordId);
      final replacement = config.copyWith(apiKey: 'replacement-fixture');
      await harness.pump(
        tester,
        Scaffold(
          body: Center(
            child: Consumer(
              builder: (_, ref, _) {
                final entry = nativeGroupViewerEntryForBookmark(
                  ref,
                  record,
                  occurrenceId: 'received-gallery',
                );
                final binding = entry.source!;
                final reader = ref.watch(
                  bookmarkReadAccessProvider(
                    BookmarkReaderRequest.reference(record.reference),
                  ),
                )!;
                expect(binding.bookmarkId, receivedRecordId);
                expect(binding.resolve([replacement]), isNull);
                expect(binding.resolve([config])?.id, reader.key.profileId);
                final presentation =
                    ref
                            .watch(
                              booruGroupCapabilityProvider(
                                record.reference.engine,
                              ),
                            )!
                            .presentation
                        as BooruMediaGroupFavoritePresentation;
                return presentation.buildFavoriteActions(
                  reader,
                  entry.summary,
                  detailsVerified: true,
                  isCurrent: () =>
                      binding.resolve(ref.read(booruConfigProvider)) != null,
                  builder: (_, actions) => Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [for (final action in actions) action.widget],
                  ),
                );
              },
            ),
          ),
        ),
      );
      final heart = find.byType(FavoritePostButton).hitTestable();
      expect(tester.widget<FavoritePostButton>(heart).isFaved, isTrue);
      await tester.tap(heart);
      await tester.pumpAndSettle();
      expect(tester.widget<FavoritePostButton>(heart).isFaved, isFalse);

      expect(container.read(remoteState).ids, {102});
      expect(requests, [('DELETE', '/api/v2/galleries/101/favorite')]);
      for (final groupId in [_receivedId, _targetId]) {
        final group = await tester.runAsync(() => groups.getGroup(groupId));
        expect(group!.bookmarkIds, {receivedRecordId});
      }
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets('received collection Gallery remains separate from its Pages', (
    tester,
  ) async {
    addTearDown(Hive.close);
    final (coordinator, repository, groups) = await _openBookmarkLibrary();
    final access = galleryAccess();
    final config = access.config!;
    final reference = const ContentReferenceCodec().parse(
      engine: BooruType.nhentai,
      site: Uri.parse(config.url),
      kind: ContentKind.group,
      sourceKey: 'gallery:101',
    );
    final summary = ContentGroupSummary(reference: reference);
    final at = DateTime.utc(2026);
    final id = await _storeReceivedGallery(
      repository,
      ContentGroupBookmark(
        id: 0,
        snapshot: StoredGroupSnapshot(summary: summary),
        createdAt: at,
        observedAt: at,
      ),
    );
    final harness = FollowingTopicHarness(
      profiles: [config],
      overrides: [
        dataMutationCoordinatorProvider.overrideWithValue(coordinator),
        currentReadOnlyBooruConfigProvider.overrideWithValue(config),
        contentProfileAccessProvider.overrideWith(() => _ProfileAccess(access)),
        contentAccessContextProvider(access.key).overrideWithValue(access),
        bookmarkRepoProvider.overrideWith((_) => repository),
        bookmarkGroupRepoProvider.overrideWith((_) => groups),
        bookmarkUrlResolverProvider.overrideWith(
          (_, _) => const DefaultImageUrlResolver(),
        ),
      ],
    );
    addTearDown(harness.dispose);
    await harness.pump(
      tester,
      Scaffold(
        body: Builder(
          builder: (context) =>
              const NhentaiGroupPresentation().buildScopedBookmarkButton(
                context,
                GroupBookmarkPresentationData(access: access, summary: summary),
                wholeGroup: true,
              ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final initial = harness.container.read(bookmarkProvider).requireValue;
    for (final saved in [false, true]) {
      expect(
        tester
            .widget<ScopedBookmarkIcon>(find.byType(ScopedBookmarkIcon))
            .saved,
        saved,
      );
      await tester.tap(find.byType(ScopedBookmarkButton));
      await tester.pumpAndSettle();
      expect(find.text(_receivedName), findsNothing);
      await tester.tap(
        find.byKey(const ValueKey(('bookmark-picker-group', _targetId))).first,
      );
      await tester.pumpAndSettle();
    }
    expect(
      tester.widget<ScopedBookmarkIcon>(find.byType(ScopedBookmarkIcon)).saved,
      isFalse,
    );
    expect((await repository.readAll()).single.id, id);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    final restored = harness.container.read(bookmarkProvider).requireValue;
    expect(restored.records.single, initial.records.single);
    expect(restored.mirrors, initial.mirrors);
    expect(restored.membershipsForId(id), {_targetId, _receivedId});
    expect(
      tester.widget<ScopedBookmarkIcon>(find.byType(ScopedBookmarkIcon)).saved,
      isTrue,
    );
    expect((await groups.getGroup(_receivedId))!.bookmarkIds, {id});
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
  });

  for (final (label, selection, previouslySavedId, narrow) in [
    ('one Gallery', [101], 102, false),
    ('multiple Galleries', [101, 102], 101, false),
    (
      'multiple Galleries at narrow width and enlarged text',
      [101, 102],
      101,
      true,
    ),
  ]) {
    testWidgets('Favorites reflects local bookmark membership for $label', (
      tester,
    ) async {
      if (narrow) {
        await loadNativeFavoriteSelectionCaptureFonts(tester, forLayout: true);
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(320, 800);
        tester.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      }
      final bulk = selection.length > 1;
      // Repository walks can yield to event timers even with memory boxes.
      addTearDown(Hive.close);
      final (coordinator, repository, groups) = (await tester.runAsync(
        _openBookmarkLibrary,
      ))!;
      final config = galleryAccess().config!.copyWith(
        apiKey: 'fixture-gallery-api-key',
      );
      final access = ContentAccessContext.profile(
        config: config,
        authEpoch: 1,
        policyEpoch: 1,
      );
      final accountRequests = <(String, String, String?)>[];
      final remoteIds = {..._favoriteIds};
      final accountDio = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (request, handler) {
              accountRequests.add((
                request.method,
                request.uri.path,
                request.uri.queryParameters['page'],
              ));
              if (request.uri.pathSegments
                  case [
                    'api',
                    'v2',
                    'galleries',
                    final id,
                    'favorite',
                  ]
                  when request.method == 'DELETE') {
                remoteIds.remove(int.parse(id));
                handler.resolve(
                  Response(
                    requestOptions: request,
                    statusCode: 200,
                    data: {'favorited': false},
                  ),
                );
                return;
              }
              if (request.method != 'GET' ||
                  request.uri.path != '/api/v2/favorites') {
                handler.reject(DioException(requestOptions: request));
                return;
              }
              handler.resolve(
                Response(
                  requestOptions: request,
                  statusCode: 200,
                  data: {
                    'result': [
                      for (final id in remoteIds)
                        {'id': id, 'english_title': 'Fixture Gallery $id'},
                    ],
                    'num_pages': 1,
                    'total': remoteIds.length,
                    'per_page': _favoriteIds.length,
                  },
                ),
              );
            },
          ),
        );
      final publicDio = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (request, handler) {
              handler.reject(DioException(requestOptions: request));
            },
          ),
        );
      publicDio.httpClientAdapter = NhentaiPublicTransport(
        dio: publicDio,
        source: const AnonymousSourcePolicy(nhentaiEnabled: true)
            .resolve(BooruType.nhentai, Uri.parse(config.url))!,
        current: () => true,
      );
      final tags = NhentaiTagCache(
        store: NhentaiPersistentTagStore(Cache()),
        lookup: (_, _) async => throw StateError('unexpected tag request'),
        catalog: (_, _, _, _) async =>
            throw StateError('unexpected catalog request'),
      );
      final source = NhentaiGallerySource(
        access: access,
        fetchGallery: (_) async => throw StateError('unexpected Gallery read'),
        mediaPolicy: () async => galleryPolicy(),
      );
      final harness = FollowingTopicHarness(
        profiles: [config],
        overrides: [
          dataMutationCoordinatorProvider.overrideWithValue(coordinator),
          currentReadOnlyBooruConfigProvider.overrideWithValue(config),
          contentProfileAccessProvider.overrideWith(
            () => _ProfileAccess(access),
          ),
          contentAccessContextProvider(access.key).overrideWithValue(access),
          booruGroupCapabilityProvider(BooruType.nhentai).overrideWith(
            createNhentaiGroupCapability,
          ),
          nhentaiAvailableProvider.overrideWithValue(true),
          persistentCacheStoreProvider.overrideWithValue(
            MemoryPersistentCacheStore(),
          ),
          nhentaiAccountClientProvider(access.key).overrideWithValue(
            NhentaiAccountClient(dio: accountDio),
          ),
          nhentaiDioProvider(config.auth).overrideWithValue(publicDio),
          nhentaiGalleryListingProvider(access.key).overrideWithValue(
            NhentaiGalleryListing(
              source: source,
              blacklist: const {},
              cache: tags,
              current: () => true,
            ),
          ),
          bookmarkRepoProvider.overrideWith((_) => repository),
          bookmarkGroupRepoProvider.overrideWith((_) => groups),
          bookmarkUrlResolverProvider.overrideWith(
            (_, _) => const DefaultImageUrlResolver(),
          ),
        ],
      );
      addTearDown(() {
        harness.dispose();
        source.dispose();
        tags.dispose();
        publicDio.close(force: true);
        accountDio.close(force: true);
      });

      final container = harness.container;
      final remoteState = nhentaiFavoriteCacheProvider(
        nhentaiFavoriteOwner(access),
      );
      ContentReference gallery(int id) => const ContentReferenceCodec().parse(
        engine: BooruType.nhentai,
        site: Uri.parse(config.url),
        kind: ContentKind.group,
        sourceKey: 'gallery:$id',
      );
      final at = DateTime.utc(2026);
      ContentGroupBookmark draft(int id) => ContentGroupBookmark(
        id: 0,
        snapshot: StoredGroupSnapshot(
          summary: ContentGroupSummary(reference: gallery(id)),
        ),
        createdAt: at,
        observedAt: at,
      );
      final receivedGallery = selection.singleWhere(
        (id) => id != previouslySavedId,
      );
      final receivedRecordId = (await tester.runAsync(() async {
        final receivedRecordId = await _storeReceivedGallery(
          repository,
          draft(receivedGallery),
        );
        if (bulk) {
          await groups.createGroup('Other local group', id: _otherId);
        }
        final notifier = container.read(bookmarkProvider.notifier);
        await notifier.addContentGroupDraftsToGroup(
          [draft(previouslySavedId), if (bulk) draft(103)],
          _targetId,
        );
        if (bulk) {
          await notifier.addContentGroupDraftsToGroup(
            [draft(previouslySavedId)],
            _otherId,
          );
        }
        return receivedRecordId;
      }))!;

      await harness.pump(tester, const NhentaiFavoritesPage());
      await tester.pumpAndSettle();
      final grid = tester.element(find.byType(NativeContentGrid));
      expect(
        tester
            .widgetList<QuickFavoriteButton>(find.byType(QuickFavoriteButton))
            .map((heart) => heart.isFaved),
        [true, true],
      );

      Offset cardPoint(int id) {
        final card = find.byWidgetPredicate(
          (widget) =>
              widget is PoolGridItem && widget.name == 'Fixture Gallery $id',
        );
        return tester.getTopLeft(card) + const Offset(24, 24);
      }

      await tester.longPressAt(cardPoint(selection.first));
      await tester.pumpAndSettle();
      if (!bulk) {
        final controller = NativeContentGrid.controllerOf(
          tester.element(find.byType(PoolGridItem).first),
        );
        final selected = tester
            .widget<CollectionSelectionBar>(find.byType(CollectionSelectionBar))
            .controller;
        final before = selected.selectedKeys;
        final finger = await tester.startGesture(
          tester.getCenter(find.byTooltip('Select All')),
        );
        controller.setMediaFilter(
          const PostMediaFilter(mediaType: MediaType.video),
        );
        expect(controller.entries, isEmpty);
        await finger.up();
        expect(selected.selectedKeys, before);
        controller.setMediaFilter(const PostMediaFilter());
        await tester.pumpAndSettle();
      }
      for (final id in selection.skip(1)) {
        await tester.tapAt(cardPoint(id));
        await tester.pumpAndSettle();
      }

      expect(
        find.byKey(const Key('native-favorite-selection')),
        findsOneWidget,
      );
      final control = find.byType(SelectedContentGroupsBookmarkButton);
      expect(
        tester
            .widget<SelectedContentGroupsBookmarkButton>(control)
            .groups
            .map((group) => group.summary.reference.identity),
        unorderedEquals(selection.map((id) => gallery(id).identity)),
      );
      final glyph = find.descendant(
        of: control,
        matching: find.byIcon(Symbols.bookmark),
      );
      expect(
        tester.widget<Icon>(glyph).fill ?? 0,
        0,
        reason: 'A received-only Gallery does not count as locally saved',
      );

      final dialog = find.byType(BookmarkBatchDialog);
      Future<BookmarkGroup> readGroup(String id) async =>
          (await tester.runAsync(() async => (await groups.getGroup(id))!))!;

      Future<void> settleMembership(int expectedCount) async {
        // A quiet frame does not mean the async bookmark write has published.
        for (var attempt = 0; attempt < 50; attempt++) {
          await tester.runAsync(() => Future<void>.delayed(Duration.zero));
          await tester.pump(const Duration(milliseconds: 16));
          final library = container.read(bookmarkProvider);
          final count = library.hasValue
              ? library.value?.groupsById[_targetId]?.bookmarkIds.length
              : null;
          if (count == expectedCount && dialog.evaluate().isEmpty) {
            await tester.pumpAndSettle();
            return;
          }
        }
        fail(
          'Expected $expectedCount local memberships after the picker action',
        );
      }

      Future<void> openPicker(String operation, String title) async {
        await tester.tap(control);
        await tester.pumpAndSettle();
        if (bulk) {
          expect(find.text('Add To'), findsOneWidget);
          expect(find.text('Remove From'), findsOneWidget);
          expect(dialog, findsNothing);
          await tester.tap(find.text(operation));
          await tester.pumpAndSettle();
          expect(find.text(title), findsOneWidget);
        }
      }

      await openPicker('Add To', 'Add Bookmarks to Group');
      expect(dialog, findsOneWidget);
      expect(find.text(_receivedName), findsNothing);
      final target = find
          .descendant(
            of: dialog,
            matching: find.byKey(
              const ValueKey(('bookmark-picker-group', _targetId)),
            ),
          )
          .hitTestable();
      await tester.tap(target);
      await settleMembership(bulk ? 3 : 2);

      expect(dialog, findsNothing);
      expect(tester.element(find.byType(NativeContentGrid)), same(grid));
      final saved = (await tester.runAsync(repository.readAll))!
          .whereType<ContentGroupBookmark>();
      expect(
        saved.map((row) => row.reference.identity),
        unorderedEquals([
          for (final id in _favoriteIds) gallery(id).identity,
          if (bulk) gallery(103).identity,
        ]),
      );
      final addedGroup = await readGroup(_targetId);
      expect(
        addedGroup.bookmarkIds,
        saved.map((row) => row.id).toSet(),
      );
      expect((await readGroup(_receivedId)).bookmarkIds, {
        receivedRecordId,
      });
      expect(
        tester.widget<Icon>(glyph).fill,
        1,
        reason:
            'Selection shows its saved memberships while Favorites is mounted',
      );
      if (bulk) {
        expect(find.text('Added 1 bookmarks to $_targetName'), findsOneWidget);
      }
      // Advance the controlled clock past the add confirmation.
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();

      if (bulk) {
        final otherGroup = await readGroup(_otherId);
        final unselected = saved.singleWhere(
          (row) => row.reference.identity == gallery(103).identity,
        );
        await openPicker('Remove From', 'Remove Bookmarks from Group');
        expect(find.text(_receivedName), findsNothing);
        await tester.tap(target);
        await settleMembership(1);
        expect(dialog, findsNothing);
        expect(tester.element(find.byType(NativeContentGrid)), same(grid));
        expect(tester.widget<Icon>(glyph).fill, 0);
        expect((await readGroup(_targetId)).bookmarkIds, {
          unselected.id,
        });
        expect(await readGroup(_otherId), otherGroup);
        expect(find.text('Undo'), findsOneWidget);
        await tester.tap(find.text('Undo'));
        await settleMembership(3);
        expect(tester.widget<Icon>(glyph).fill, 1);
        expect(await readGroup(_targetId), addedGroup);
        expect(await readGroup(_otherId), otherGroup);
        expect((await readGroup(_receivedId)).bookmarkIds, {
          receivedRecordId,
        });
        await tester.pump(const Duration(seconds: 6));
        await tester.pumpAndSettle();

        await openPicker('Remove From', 'Remove Bookmarks from Group');
        expect(
          find.descendant(of: target, matching: find.text('2 of 2 selected')),
          findsOneWidget,
        );
        await tester.tap(target);
        await settleMembership(1);
        await tester.pump(const Duration(seconds: 6));
        await tester.pumpAndSettle();
        await openPicker('Remove From', 'Remove Bookmarks from Group');
        expect(target, findsNothing);
        expect(find.text('Other local group'), findsOneWidget);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
      }

      expect(tester.element(find.byType(NativeContentGrid)), same(grid));
      expect(container.read(remoteState).ids, _favoriteIds);
      expect(accountRequests, [('GET', '/api/v2/favorites', '1')]);
      final remoteControl = find.byKey(const Key('native-favorite-selection'));
      if (narrow) {
        for (final id in selection) {
          final caption = find.text('Fixture Gallery $id');
          expect(
            tester.renderObject<RenderParagraph>(caption).didExceedMaxLines,
            isFalse,
          );
          final preview = find.byWidgetPredicate(
            (w) => w is Tooltip && w.message == 'Preview Fixture Gallery $id',
          );
          expect(
            find.bySemanticsLabel('Preview Fixture Gallery $id'),
            findsOneWidget,
          );
          expect(tester.getSize(preview), const Size.square(48));
          expect(preview.hitTestable(), findsOneWidget);
        }
        await captureNativeFavoriteSelection(tester, 'nhentai-selected');
      }
      final localBeforeRefresh = await readGroup(_targetId);
      expect(find.bySemanticsLabel('Unfavorite'), findsOneWidget);
      await tester.tap(remoteControl);
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      if (narrow) {
        await captureNativeFavoriteSelection(
          tester,
          'nhentai-own-favorites-remove',
        );
      }
      expect(
        accountRequests,
        [
          ('GET', '/api/v2/favorites', '1'),
          for (final id in selection)
            ('DELETE', '/api/v2/galleries/$id/favorite', null),
          ('GET', '/api/v2/favorites', '1'),
        ],
      );
      expect(
        container.read(remoteState).ids,
        _favoriteIds.difference(selection.toSet()),
      );
      expect(accountRequests.last, ('GET', '/api/v2/favorites', '1'));
      expect(
        find.byType(PoolGridItem),
        findsNWidgets(_favoriteIds.length - selection.length),
      );
      expect(await readGroup(_targetId), localBeforeRefresh);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  for (final (signedIn, failRemoval, interruption) in [
    (false, false, null),
    (true, false, null),
    (true, true, null),
    (true, false, 'dispatched'),
    (true, false, 'uncertain'),
    (true, false, 'queued'),
  ]) {
    testWidgets(
      interruption != null
          ? 'Gallery selection change settles only the $interruption removal'
          : 'Popular Gallery selection uses the native account (signed in: $signedIn, removal failure: $failRemoval)',
      (
        tester,
      ) async {
        await loadNativeFavoriteSelectionCaptureFonts(tester, forLayout: true);
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);
        final config = galleryAccess().config!.copyWith(
          apiKey: signedIn ? 'fixture-gallery-api-key' : null,
        );
        final access = ContentAccessContext.profile(
          config: config,
          authEpoch: 1,
          policyEpoch: 1,
        );
        final public = Dio()
          ..interceptors.add(
            InterceptorsWrapper(
              onRequest: (request, handler) {
                expect(request.uri.path, '/api/v2/galleries/popular');
                handler.resolve(
                  Response(
                    requestOptions: request,
                    statusCode: 200,
                    data: [
                      {'id': 101, 'english_title': 'Popular fixture'},
                      {'id': 102, 'english_title': 'Second fixture'},
                    ],
                  ),
                );
              },
            ),
          );
        public.httpClientAdapter = NhentaiPublicTransport(
          dio: public,
          source: const AnonymousSourcePolicy(nhentaiEnabled: true)
              .resolve(BooruType.nhentai, Uri.parse(config.url))!,
          current: () => true,
        );
        final writes = <(String, String)>[];
        var reject = failRemoval;
        final response = Completer<void>();
        RequestOptions? held;
        final account = Dio()
          ..interceptors.add(
            InterceptorsWrapper(
              onRequest: (request, handler) async {
                if (request.method == 'GET') {
                  expect(request.uri.path, '/api/v2/favorites');
                  return handler.resolve(
                    Response(
                      requestOptions: request,
                      statusCode: 200,
                      data: {
                        'result': [
                          if (interruption == 'queued')
                            {'id': 101, 'english_title': 'Popular fixture'},
                          {'id': 102, 'english_title': 'Second fixture'},
                        ],
                        'num_pages': 1,
                        'total': interruption == 'queued' ? 2 : 1,
                        'per_page': 2,
                      },
                    ),
                  );
                }
                if (interruption != null && request.method == 'DELETE') {
                  held = request;
                  if (interruption == 'queued') {
                    await response.future;
                    if (request.cancelToken?.cancelError case final error?) {
                      return handler.reject(error);
                    }
                  }
                  if (interruption == 'dispatched') {
                    ApiRequestContext.current().onStarted?.call();
                  }
                }
                writes.add((request.method, request.uri.path));
                if (identical(request, held)) await response.future;
                final failed =
                    reject &&
                    request.method == 'DELETE' &&
                    request.uri.path.contains('/102/');
                handler.resolve(
                  Response(
                    requestOptions: request,
                    statusCode: 200,
                    data: {'favorited': failed || request.method == 'POST'},
                  ),
                );
              },
            ),
          );
        final tags = NhentaiTagCache(
          store: NhentaiPersistentTagStore(Cache()),
          lookup: (_, _) async => throw StateError('Unexpected tag request'),
          catalog: (_, _, _, _) async =>
              throw StateError('Unexpected catalog request'),
        );
        final source = NhentaiGallerySource(
          access: access,
          fetchGallery: (_) async =>
              throw StateError('Unexpected Gallery read'),
          mediaPolicy: () async => galleryPolicy(),
        );
        final harness = FollowingTopicHarness(
          profiles: [config],
          overrides: [
            currentReadOnlyBooruConfigProvider.overrideWithValue(config),
            contentProfileAccessProvider.overrideWith(
              () => _ProfileAccess(access),
            ),
            contentAccessContextProvider(access.key).overrideWithValue(access),
            booruGroupCapabilityProvider(BooruType.nhentai).overrideWith(
              createNhentaiGroupCapability,
            ),
            nhentaiAvailableProvider.overrideWithValue(true),
            persistentCacheStoreProvider.overrideWithValue(
              MemoryPersistentCacheStore(),
            ),
            nhentaiDioProvider(config.auth).overrideWithValue(public),
            nhentaiAccountClientProvider(access.key).overrideWithValue(
              signedIn ? NhentaiAccountClient(dio: account) : null,
            ),
            nhentaiGalleryListingProvider(access.key).overrideWithValue(
              NhentaiGalleryListing(
                source: source,
                blacklist: const {},
                cache: tags,
                current: () => true,
              ),
            ),
          ],
        );
        addTearDown(() {
          harness.dispose();
          source.dispose();
          tags.dispose();
          public.close(force: true);
          account.close(force: true);
        });
        await harness.pump(
          tester,
          Scaffold(body: NhentaiPopularPage(config: config)),
        );
        await tester.pumpAndSettle();
        final card = find.byType(PoolGridItem);
        await tester.longPressAt(
          tester.getTopLeft(card.first) + const Offset(24, 24),
        );
        await tester.pumpAndSettle();
        final favorite = find.byKey(const Key('native-favorite-selection'));
        expect(
          find.byType(SelectedContentGroupsBookmarkButton),
          findsOneWidget,
        );
        if (signedIn) {
          expect(favorite, findsOneWidget);
          const first = '/api/v2/galleries/101/favorite';
          const second = '/api/v2/galleries/102/favorite';
          expect(find.bySemanticsLabel('Favorite'), findsOneWidget);
          await captureNativeFavoriteSelection(tester, 'gallery-single');
          await tester.tap(favorite);
          await tester.pumpAndSettle();
          expect(find.bySemanticsLabel('Unfavorite'), findsOneWidget);
          expect(writes, [('POST', first)]);
          await tester.tapAt(
            tester.getTopLeft(card.last) + const Offset(24, 24),
          );
          await tester.pumpAndSettle();
          expect(find.bySemanticsLabel('Favorite'), findsOneWidget);
          await captureNativeFavoriteSelection(tester, 'gallery-mixed');
          await tester.tap(favorite);
          await tester.pumpAndSettle();
          expect(writes, [('POST', first), ('POST', second)]);
          expect(find.bySemanticsLabel('Unfavorite'), findsOneWidget);
          final provider = nhentaiFavoriteCacheProvider(
            nhentaiFavoriteOwner(access),
          );
          await captureNativeFavoriteSelection(tester, 'gallery-all');
          await tester.tap(favorite);
          await tester.pumpAndSettle();
          if (interruption != null) {
            expect(held?.uri.path, first);
            expect(harness.container.read(provider).pending, {101});
            final point = tester.getTopLeft(card.last) + const Offset(24, 24);
            await tester.tapAt(point);
            await tester.pump();
            response.complete();
            await tester.pumpAndSettle();
            expect(harness.container.read(provider).pending, isEmpty);
            if (interruption == 'queued') {
              expect(writes, [('POST', first), ('POST', second)]);
              expect(harness.container.read(provider).ids, {101, 102});
              return;
            }
            expect(
              harness.container.read(provider).status(101),
              interruption == 'dispatched' ? isFalse : isNull,
            );
            expect(harness.container.read(provider).status(102), isTrue);
            await tester.tapAt(point);
            await tester.pumpAndSettle();
            expect(find.bySemanticsLabel('Favorite'), findsOneWidget);
            await tester.tap(favorite);
            await tester.pumpAndSettle();
            expect(find.byType(AlertDialog), findsNothing);
            expect(writes, [
              ('POST', first),
              ('POST', second),
              ('DELETE', first),
              ('POST', first),
            ]);
            return;
          }
          if (failRemoval) {
            expect(harness.container.read(provider).status(101), isFalse);
            expect(harness.container.read(provider).status(102), isTrue);
            final failed = find.textContaining('Failed: 1');
            expect(
              tester.getSemantics(failed),
              isSemantics(isLiveRegion: true),
            );
            expect(find.text('View Gallery #102'), findsOneWidget);
            expect(find.text('View Gallery #101'), findsNothing);
            await captureNativeFavoriteSelection(
              tester,
              'gallery-failed-removal',
            );
            reject = false;
            await tester.tap(find.text('Retry Removal (1)'));
            await tester.pumpAndSettle();
          }
          expect(find.byType(AlertDialog), findsNothing);
          expect(find.bySemanticsLabel('Favorite'), findsOneWidget);
          expect(harness.container.read(provider).status(102), isFalse);
          await captureNativeFavoriteSelection(tester, 'gallery-removed');
          expect(writes, [
            ('POST', first),
            ('POST', second),
            ('DELETE', first),
            ('DELETE', second),
            if (failRemoval) ('DELETE', second),
          ]);
        } else {
          expect(favorite, findsNothing);
          expect(writes, isEmpty);
        }
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }
}

Future<int> _storeReceivedGallery(
  BookmarkHiveRepository repository,
  ContentGroupBookmark draft,
) async {
  const publisher = '33333333-3333-4333-8333-333333333333';
  const source = '44444444-4444-4444-8444-444444444444';
  final id = (await repository.reserveIds(1)).single;
  final group = BookmarkGroup(
    id: _receivedId,
    name: _receivedName,
    bookmarkIds: {id},
    addedAt: {id: draft.createdAt},
  );
  await repository.commitMirrorOrganization(
    expected: const BookmarkMirrorState.empty(),
    next: BookmarkMirrorState(
      epoch: 1,
      owners: {
        _receivedId: BookmarkMirrorOwner(
          publisher: publisher,
          source: source,
          revision: 1,
          payloadDigest: 'a' * 64,
          groupDigest: bookmarkMirrorGroupDigest(group),
        ),
      },
      subscriptions: const {
        publisher: {source},
      },
    ),
    records: [draft.copyWith(id: id)],
    groups: [group],
  );
  return id;
}

Future<
  (
    DataMutationCoordinator,
    BookmarkHiveRepository,
    UnifiedBookmarkGroupRepository,
  )
>
_openBookmarkLibrary() async {
  final hiveRoot = '${Directory.current.parent.path}/memory_hive';
  Hive.init(hiveRoot);
  if (!Hive.isAdapterRegistered(4)) {
    Hive.registerAdapter(BookmarkHiveObjectAdapter());
  }
  if (!Hive.isAdapterRegistered(5)) {
    Hive.registerAdapter(BookmarkGroupHiveObjectAdapter());
  }
  Future<Box<T>> open<T>(String name) =>
      Hive.openBox<T>(name, bytes: Uint8List(0));
  final postRows = await open<BookmarkHiveObject>('posts');
  final payloads = await open<dynamic>('payloads');
  final metadata = await open<dynamic>('metadata');
  const groupName = 'groups_hierarchy_v2';
  const organizationName = 'organization_hierarchy_v2';
  final groupRows = await open<BookmarkGroupHiveObject>(groupName);
  final organization = await open<dynamic>(organizationName);
  final coordinator = DataMutationCoordinator();
  final repository = BookmarkHiveRepository(
    postRows,
    groupPayloadBox: payloads,
    metadataBox: metadata,
    coordinator: coordinator,
    syncBoxes: (_) async {},
  );
  await repository.readAll();
  // Declare the hierarchy generation backed by the already-open memory boxes.
  await metadata.put('activeOrganization', {
    'version': 2,
    'hierarchyPlanHash': 'fixture',
    'generation': {'groups': groupName, 'organization': organizationName},
  });
  // The generation check normally confirms both backing files exist.
  await IOOverrides.runZoned(
    repository.readAll,
    createFile: (path) {
      if (path == '$hiveRoot/$groupName.hive' ||
          path == '$hiveRoot/$organizationName.hive') {
        return _PresentGenerationFile();
      }
      throw StateError('Unexpected fixture file access: $path');
    },
  );
  final groups = UnifiedBookmarkGroupRepository(
    bookmarks: repository,
    reader: BookmarkGroupRepositoryHive(
      groupRows,
      organizationBox: organization,
    ),
  );
  await groups.createGroup(_targetName, id: _targetId);
  return (coordinator, repository, groups);
}

class _ProfileAccess extends ContentProfileAccess {
  _ProfileAccess(this.access);
  final ContentAccessContext access;

  @override
  ContentAccessContext build(String profileId) => access;
}

class _PresentGenerationFile implements File {
  @override
  Future<bool> exists() async => true;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
