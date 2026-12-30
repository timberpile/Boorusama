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
import 'package:boorusama/core/content/widgets/native_content_grid.dart';
import 'package:boorusama/core/hive/hive_adapters.dart';
import 'package:boorusama/core/posts/favorites/widgets.dart';
import 'package:boorusama/core/posts/filter/src/types/post_media_filter.dart';
import 'package:boorusama/core/selection/collection_selection_bar.dart';
import 'package:boorusama/core/posts/pools/pool_grid_item.dart';
import 'package:boorusama/core/posts/post/types.dart';
import 'package:boorusama/foundation/data_mutation_coordinator.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:boorusama/core/content/groups/group_capability.dart';
import 'package:boorusama/core/bookmarks/src/widgets/scoped_bookmark_button.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:kurumi/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../core/search/following_topics/following_topic_test_utils.dart';
import '../../support/fakes/memory_repositories.dart'
    show MemoryPersistentCacheStore;
import 'fixtures.dart';
import 'tag_store_test.dart' show Cache;

const _targetName = 'Local bookmark group';
const _targetId = '12345678-1234-4234-8234-123456789abc';
const _otherId = '55555555-5555-4555-8555-555555555555';
const _receivedName = 'Received bookmark group';
const _receivedId = '22222222-2222-4222-8222-222222222222';
const _favoriteIds = {101, 102};

void main() {
  testWidgets('received collection Gallery remains separate from its Pages', (
    tester,
  ) async {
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
        await tester.binding.setSurfaceSize(const Size(320, 800));
        tester.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(() => tester.binding.setSurfaceSize(null));
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      }
      final bulk = selection.length > 1;
      final (coordinator, repository, groups) = await _openBookmarkLibrary();
      final config = galleryAccess().config!.copyWith(
        apiKey: 'fixture-gallery-api-key',
      );
      final access = ContentAccessContext.profile(
        config: config,
        authEpoch: 1,
        policyEpoch: 1,
      );
      final accountRequests = <(String, String, String?)>[];
      final accountDio = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (request, handler) {
              accountRequests.add((
                request.method,
                request.uri.path,
                request.uri.queryParameters['page'],
              ));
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
                      for (final id in _favoriteIds)
                        {'id': id, 'english_title': 'Fixture Gallery $id'},
                    ],
                    'num_pages': 1,
                    'total': _favoriteIds.length,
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
      await tester.pumpAndSettle();

      expect(dialog, findsNothing);
      expect(tester.element(find.byType(NativeContentGrid)), same(grid));
      final saved = (await repository.readAll())
          .whereType<ContentGroupBookmark>();
      expect(
        saved.map((row) => row.reference.identity),
        unorderedEquals([
          for (final id in _favoriteIds) gallery(id).identity,
          if (bulk) gallery(103).identity,
        ]),
      );
      final addedGroup = (await groups.getGroup(_targetId))!;
      expect(
        addedGroup.bookmarkIds,
        saved.map((row) => row.id).toSet(),
      );
      expect((await groups.getGroup(_receivedId))!.bookmarkIds, {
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
        final otherGroup = (await groups.getGroup(_otherId))!;
        final unselected = saved.singleWhere(
          (row) => row.reference.identity == gallery(103).identity,
        );
        await openPicker('Remove From', 'Remove Bookmarks from Group');
        expect(find.text(_receivedName), findsNothing);
        await tester.tap(target);
        await tester.pumpAndSettle();
        expect(dialog, findsNothing);
        expect(tester.element(find.byType(NativeContentGrid)), same(grid));
        expect(tester.widget<Icon>(glyph).fill, 0);
        expect((await groups.getGroup(_targetId))!.bookmarkIds, {
          unselected.id,
        });
        expect(await groups.getGroup(_otherId), otherGroup);
        expect(find.text('Undo'), findsOneWidget);
        await tester.tap(find.text('Undo'));
        await tester.pumpAndSettle();
        expect(tester.widget<Icon>(glyph).fill, 1);
        expect(await groups.getGroup(_targetId), addedGroup);
        expect(await groups.getGroup(_otherId), otherGroup);
        expect((await groups.getGroup(_receivedId))!.bookmarkIds, {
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
        await tester.pumpAndSettle();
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
      await tester.pumpWidget(const SizedBox.shrink());
    });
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
  addTearDown(Hive.close);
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
