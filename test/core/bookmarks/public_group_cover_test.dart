import 'package:boorusama/core/content/groups/group_visibility.dart';
import 'package:boorusama/boorus/nhentai/availability.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:boorusama/core/bookmarks/src/types/bookmark_grid_entry.dart';
import 'package:boorusama/core/bookmarks/src/widgets/bookmark_native_group_card.dart';
import 'package:boorusama/core/bookmarks/src/widgets/bookmark_local_group_card.dart';
import 'package:boorusama/core/content/types.dart';
import 'package:boorusama/core/content/groups/related_group_counts.dart';
import 'package:boorusama/core/content/groups/group_source_provider.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:boorusama/core/images/providers.dart';
import 'package:boorusama/foundation/info/device_info.dart';
import 'package:boorusama/core/http/client/providers.dart';
import 'package:boorusama/core/content/content_media_dio.dart';
import 'package:dio/dio.dart';
import 'package:extended_image/src/image/raw_image.dart';

import '../posts/details/progressive_image_test_utils.dart'
    show
        ControlledImageAdapter,
        lowerPng,
        portraitPng,
        pumpUntil,
        TestImageCache,
        waitForPixel;

import 'package:boorusama/core/images/types.dart';

import 'dart:async';

import 'package:selection_mode/selection_mode.dart';
import 'package:boorusama/core/posts/related/related_family.dart';
import 'package:boorusama/core/posts/listing/types.dart';
import 'package:boorusama/core/posts/listing/src/widgets/related_grid_card.dart';
import 'package:boorusama/core/posts/pools/pool_grid_item.dart';

import 'dart:convert';

import 'package:boorusama/core/bookmarks/providers.dart';
import 'package:boorusama/core/bookmarks/types.dart';
import 'package:boorusama/core/bookmarks/src/types/bookmark_mirror_state.dart';
import 'package:boorusama/core/bookmarks/src/services/bookmark_presentation_covers.dart';

import '../../support/fakes/memory_repositories.dart';
import '../../support/fakes/test_post.dart';

import 'package:boorusama/core/blacklists/providers.dart';
import 'package:boorusama/core/bookmarks/src/providers/bookmark_read_access.dart';
import 'package:boorusama/core/blacklists/src/types/blacklisted_tag.dart';
import 'package:boorusama/core/bookmarks/src/providers/pool_bookmark_provider.dart';
import 'package:boorusama/core/bookmarks/src/types/pool_bookmark_cover.dart';
import 'package:boorusama/core/bookmarks/src/widgets/bookmark_pool_card.dart';
import 'package:boorusama/core/boorus/booru/types.dart';
import 'package:boorusama/core/configs/config/types.dart';
import 'package:boorusama/core/configs/manage/providers.dart';
import 'package:boorusama/core/content/anonymous_access_provider.dart';
import 'package:boorusama/core/content/anonymous_read_scope.dart';
import 'package:boorusama/core/content/anonymous_source_policy.dart';
import 'package:boorusama/core/content/content_access_provider.dart';
import 'package:boorusama/core/content/content_media_access.dart';
import 'package:boorusama/core/developer_options/providers.dart';
import 'package:boorusama/core/images/booru_image.dart';
import 'package:boorusama/core/posts/listing/providers.dart';
import 'package:boorusama/core/posts/post/types.dart';
import 'package:boorusama/core/settings/providers.dart';
import 'package:boorusama/core/settings/src/types/settings.dart';
import 'package:boorusama/core/themes/colors/src/colors.dart';
import 'package:foundation/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:i18n/src/gen/strings.g.dart' show TranslationProvider;
import 'package:kurumi/material.dart';
import 'package:kurumi/kurumi.dart';
import 'package:material_ui/material_ui.dart';

const _publicSite = 'https://safebooru.donmai.us';
const _privateSite = 'https://private.example.test';
const _publicId = '00000000-0000-4000-8000-000000000000';
const _profileId = '11111111-1111-4111-8111-111111111111';
const _otherProfileId = '22222222-2222-4222-8222-222222222222';
const _savedPolicy = 'approved-cover-policy';

final _currentBlacklist = StateProvider<Set<String>>((ref) => {});
final _coverVisible = StateProvider<bool>((ref) => true);

final _cover = PoolBookmarkCover(
  thumbnail: 'https://cdn.donmai.us/thumb/pool-cover.jpg',
  sample: 'https://cdn.donmai.us/sample/pool-cover.jpg',
  original: 'https://cdn.donmai.us/original/pool-cover.jpg',
  visibility: GroupCoverVisibility(
    tags: const {'visible'},
    rating: 'general',
    deleted: false,
    banned: false,
  ),
  variants: const {
    '180x180': 'https://cdn.donmai.us/180/pool-cover.jpg',
  },
);

class _Configs extends BooruConfigNotifier {
  _Configs(List<BooruConfig> configs) : super(initialConfigs: configs);
  void replace(List<BooruConfig> profiles) => state = profiles;
}

class _Library extends BookmarkLibraryNotifier {
  _Library(this.library);
  final BookmarkLibraryState library;
  @override
  Future<BookmarkLibraryState> build() async => library;
}

class _EmptyBlacklist extends GlobalBlacklistedTagsNotifier {
  @override
  IList<BlacklistedTag> build() => <BlacklistedTag>[].lock;
}

class _CoverResolver implements GridThumbnailStaticCoverResolver {
  _CoverResolver(this.result);
  final GridThumbnailMedia result;

  @override
  GridThumbnailMedia resolve(
    Post post, {
    required GridThumbnailSettings settings,
  }) => throw StateError('Pool cover must not construct a synthetic Post');

  @override
  GridThumbnailMedia resolveStaticCover(
    GridThumbnailStaticMedia cover, {
    required GridThumbnailSettings settings,
  }) => result;
}

BooruConfig _config(String id, String site, {String? login}) =>
    BooruConfig.fromJson({
      ...BooruConfig.defaultConfig(
        booruType: BooruType.danbooru,
        url: site,
        customDownloadFileNameFormat: null,
      ).toJson(),
      'id': id,
      'login': login,
    });

PoolBookmark _pool({
  BooruType engine = BooruType.danbooru,
  required String site,
  String? profileHint,
  bool proveSite = true,
  String coverPolicy = _savedPolicy,
}) => PoolBookmark(
  localId: '33333333-3333-4333-8333-333333333333',
  origin: PostOrigin.fromSource(
    booruType: engine,
    booruId: engine.id,
    source: site,
    profileIdHint: profileHint,
  ),
  poolId: 42,
  sourceSite: proveSite ? Uri.parse(site) : null,
  category: BookmarkedPoolCategory.collection,
  title: 'Pool cover fixture',
  createdAt: DateTime.utc(2026),
  observedAt: DateTime.utc(2026, 1, 2),
  groupIds: const {},
  tags: const {},
  coverage: PoolTagCoverage.unknown,
  total: 3,
  coverUrl: _cover.thumbnail,
  cover: _cover,
  coverPolicy: coverPolicy,
);

final class _Mounted {
  const _Mounted({required this.container, this.scope, this.access});
  final ProviderContainer container;
  final AnonymousReadScope? scope;
  final ContentAccessContext? access;
}

Future<_Mounted> _pumpCover(
  WidgetTester tester, {
  required CollectionBookmark pool,
  Widget Function(CollectionBookmark pool)? coverBuilder,
  ImageListingSettings? listing,
  GridThumbnailUrlGenerator? resolver,
  bool preloadLibrary = false,
  List<BooruConfig> profiles = const [],
  AsyncValue<String> coverPolicyState = const AsyncData(_savedPolicy),
  bool allowPublic = true,
  bool privatePolicyReady = true,
  List<Override> additionalOverrides = const [],
}) async {
  final sourcePolicy = AnonymousSourcePolicy(enabled: allowPublic);
  final publicSource = const AnonymousSourcePolicy().resolve(
    BooruType.danbooru,
    Uri.parse(_publicSite),
  )!;
  var clientCreations = 0;
  final key = ContentAccessKey(
    engine: BooruType.danbooru,
    siteNamespace: publicSource.site.host,
    authEpoch: 1,
    policyEpoch: 1,
  );
  final scope = AnonymousReadScope(
    source: publicSource,
    key: key,
    createDio: () {
      clientCreations++;
      throw StateError('Cover fixture must not issue media requests');
    },
    current: () => true,
  );
  final publicConfig = BooruConfig.fromJson({
    ...BooruConfig.empty.toJson(),
    'id': _publicId,
    'booruId': BooruType.danbooru.id,
    'booruIdHint': BooruType.danbooru.id,
    'url': _publicSite,
  }).copyWith(anonymousReadScope: scope);
  final publicAccess = ContentAccessContext.anonymous(
    config: publicConfig,
    scope: scope,
  );
  final private = profiles
      .where((profile) => profile.url == pool.sourceSite.toString())
      .firstOrNull;
  final privateAccess = private == null
      ? null
      : ContentAccessContext.profile(
          config: private,
          authEpoch: 1,
          policyEpoch: 1,
        );
  final container = ProviderContainer(
    overrides: [
      settingsNotifierProvider.overrideWith(
        () => SettingsNotifier(Settings.defaultSettings),
      ),
      bookmarkReadAdapterProvider.overrideWith((ref, request) => true),
      blacklistTagsProvider.overrideWith(
        (ref, filter) => Future.sync(() => ref.watch(_currentBlacklist)),
      ),
      booruConfigProvider.overrideWith(() => _Configs(profiles)),
      globalBlacklistedTagsProvider.overrideWith(_EmptyBlacklist.new),
      anonymousSourcePolicyProvider.overrideWith((ref) => sourcePolicy),
      anonymousContentAccessProvider(publicSource).overrideWith(
        (ref) => publicAccess,
      ),
      contentEffectivePolicyProvider.overrideWith(
        (ref, profileId) => privatePolicyReady
            ? const AsyncData('private-visibility-policy')
            : const AsyncLoading(),
      ),
      poolCoverPolicyProvider.overrideWith(
        (ref, config) => coverPolicyState,
      ),
      imageListingSettingsProvider.overrideWithValue(
        listing ?? Settings.defaultSettings.listing,
      ),
      automaticMediaLoadingEnabledProvider.overrideWithValue(false),
      ...additionalOverrides,
      gridThumbnailUrlGeneratorProvider.overrideWith(
        (ref, config) =>
            resolver ??
            _CoverResolver(
              GridThumbnailMedia(url: _cover.sample, aspectRatio: 1),
            ),
      ),
    ],
  );
  if (preloadLibrary) await container.read(bookmarkProvider.future);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: TranslationProvider(
        child: MaterialApp(
          theme: ThemeData(extensions: const [KurumiExtendedColorScheme()])
              .withBoorusamaColors(),
          builder: (context, child) => KurumiTheme(
            data: KurumiThemeData.fromMaterial(
              Theme.of(context).withBoorusamaColors(),
            ),
            child: child!,
          ),
          home: Scaffold(
            body: Consumer(
              builder: (_, ref, _) => TickerMode(
                enabled: ref.watch(_coverVisible),
                child:
                    coverBuilder?.call(pool) ??
                    BookmarkPoolCoverImage(pool: pool),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  if (clientCreations != 0) {
    throw StateError('Cover created a network client during fixture pump');
  }
  return _Mounted(
    container: container,
    scope: scope,
    access: privateAccess ?? publicAccess,
  );
}

Future<void> _close(WidgetTester tester, _Mounted mounted) async {
  await tester.pumpWidget(const SizedBox.shrink());
  mounted.container.dispose();
  mounted.scope?.dispose();
}

BookmarkPostEntry _mosaicPost(
  int id, {
  String? thumbnail,
  String? sample,
  String original = '',
  String format = '.jpg',
  int fileSize = 1024,
}) {
  final post = TestPost(
    id: id,
    booruData: const LegacyPostData(typeKey: 'legacy_danbooru', custom: {}),
    origin: PostOrigin.fromSource(
      booruType: BooruType.danbooru,
      booruId: BooruType.danbooru.id,
      source: _publicSite,
    ),
    thumbnailImageUrl: thumbnail ?? _cover.thumbnail,
    sampleImageUrl: sample ?? _cover.sample,
    originalImageUrl: original,
    format: format,
    fileSize: fileSize,
  );
  return BookmarkPostEntry(
    PostBookmark.fromSnapshot(
      id: id,
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
      postId: id,
      snapshot: const StoredPostCodec().encode(post),
      post: post,
    ),
  );
}

const _mosaicResolver = DefaultGridThumbnailUrlGenerator();

Widget _folderMosaic(List<BookmarkGridEntry> entries) => Center(
  child: SizedBox.square(
    dimension: 200,
    child: BookmarkLocalGroupCard(
      title: 'Mixed folder',
      mosaicCandidates: entries,
      onTap: () {},
      onRename: null,
      onDuplicate: null,
      onDelete: null,
    ),
  ),
);

List<Key?> _mosaicKeys(WidgetTester tester) => tester
    .widget<BookmarkGroupPreviewGrid>(find.byType(BookmarkGroupPreviewGrid))
    .cells
    .map((cell) => cell.key)
    .toList();

void main() {
  testWidgets(
    'four newer Posts outrank an older Pool without cover discovery',
    (
      tester,
    ) async {
      final eligible = _pool(site: _publicSite)
          .copyWith(groupIds: {_otherProfileId});
      final missing = CollectionBookmark.fromJson({
        ...eligible.toJson(),
        'localId': 'missing',
        'cover': null,
        'coverUrl': null,
      });
      final posts = [for (var id = 1; id <= 4; id++) _mosaicPost(id)];
      final discoveries = <String>[];
      final mounted = await _pumpCover(
        tester,
        pool: eligible,
        resolver: _mosaicResolver,
        coverBuilder: (_) => _folderMosaic([
          ...posts,
          BookmarkPoolEntry(missing),
          BookmarkPoolEntry(eligible),
        ]),
        additionalOverrides: [
          missingPoolCoverProvider.overrideWith((ref, request) {
            discoveries.add(request.$2.localId);
            return null;
          }),
        ],
      );
      addTearDown(() => _close(tester, mounted));
      await tester.pumpAndSettle();
      expect(_mosaicKeys(tester), posts.map((entry) => ValueKey(entry.key)));
      expect(find.byType(BookmarkPoolCoverImage), findsNothing);
      expect(discoveries, isEmpty);
    },
  );

  testWidgets(
    'repair waits for visibility and restores the original position',
    (
      tester,
    ) async {
      final original = _pool(site: _publicSite)
          .copyWith(groupIds: {_otherProfileId});
      final missing = CollectionBookmark.fromJson({
        ...original.toJson(),
        'cover': null,
        'coverUrl': null,
      });
      final blocked = original.copyWith(
        localId: 'blocked',
        cover: PoolBookmarkCover.fromJson({
          ..._cover.toJson(),
          'visibility': _cover.visibility!.toJson()..['banned'] = true,
        }),
      );
      final posts = [for (var id = 1; id <= 4; id++) _mosaicPost(id)];
      final repair = Completer<CollectionBookmark?>();
      final discoveries = <String>[];
      final mounted = await _pumpCover(
        tester,
        pool: original,
        resolver: _mosaicResolver,
        coverBuilder: (_) => _folderMosaic([
          BookmarkPoolEntry(blocked),
          posts.first,
          BookmarkPoolEntry(missing),
          ...posts.skip(1),
          BookmarkPoolEntry(missing.copyWith(localId: 'older')),
        ]),
        additionalOverrides: [
          _coverVisible.overrideWith((ref) => false),
          missingPoolCoverProvider.overrideWith((ref, request) {
            discoveries.add(request.$2.localId);
            return repair.future;
          }),
        ],
      );
      addTearDown(() => _close(tester, mounted));
      await tester.pumpAndSettle();
      expect(discoveries, isEmpty);
      expect(_mosaicKeys(tester), posts.map((entry) => ValueKey(entry.key)));

      mounted.container.read(_coverVisible.notifier).state = true;
      await tester.pumpAndSettle();
      expect(discoveries, [missing.localId]);
      expect(_mosaicKeys(tester), posts.map((entry) => ValueKey(entry.key)));

      repair.complete(original);
      await tester.pumpAndSettle();
      expect(_mosaicKeys(tester), [
        ValueKey(posts[0].key),
        ValueKey(BookmarkPoolEntry(original).key),
        ValueKey(posts[1].key),
        ValueKey(posts[2].key),
      ]);
      expect(discoveries, [missing.localId]);
      expect(tester.takeException(), isNull);
    },
  );

  test('URL-only serialized Pool can fill missing cover facts', () {
    final verified = _pool(site: _publicSite);
    final old = CollectionBookmark.fromJson({
      ...verified.toJson(),
      'cover': null,
    });
    expect(old.coverUrl, isNotNull);
    expect(old.needsCoverFacts, isTrue);
    final repaired = old.withMissingCoverFrom(verified);
    expect(repaired.cover, verified.cover);
    expect(repaired.needsCoverFacts, isFalse);
    expect(repaired.createdAt, old.createdAt);
    expect(repaired.addedAt, old.addedAt);
  });

  test(
    'unsupported expressions remain whole and cannot mask a proven cover match',
    () {
      final facts = _cover.visibility!;
      expect(facts.postFacts, isNull);
      for (final unknown in ['score:>20', 'status:deleted']) {
        expect(groupCoverBlacklistMatch(facts, {unknown}), isNull);
        expect(groupCoverBlacklistMatch(facts, {'visible $unknown'}), isNull);
        expect(groupCoverBlacklistMatch(facts, {unknown, 'visible'}), isTrue);
        expect(groupCoverBlacklistMatch(facts, {'visible', unknown}), isTrue);
        expect(groupCoverPassesBlacklist(facts, {unknown}), isFalse);
        expect(groupCoverBlacklistMatch(facts, {'other'}), isFalse);
      }
    },
  );

  for (final (engine, site, key) in [
    (BooruType.pixiv, 'https://www.pixiv.net', 'work:1001'),
    (BooruType.nhentai, 'https://nhentai.net', 'gallery:1001'),
    (BooruType.szurubooru, 'https://szuru.example.test', 'pool:42'),
    (BooruType.danbooru, 'https://danbooru.donmai.us', 'pool:42'),
  ]) {
    testWidgets(
      '$key on $site keeps its designated cover across rule changes',
      (tester) async {
        final profile = BooruConfig.fromJson({
          ...BooruConfig.empty.toJson(),
          'id': _profileId,
          'url': site,
          'booruId': engine.id,
          'booruIdHint': engine.id,
        });
        final pool = _pool(site: site, engine: engine, profileHint: _profileId);
        final mounted = await _pumpCover(
          tester,
          pool: pool,
          profiles: [profile],
          additionalOverrides: [
            if (engine == BooruType.nhentai)
              nhentaiAvailableProvider.overrideWithValue(true),
          ],
          coverBuilder: key.startsWith('pool:')
              ? null
              : (_) => BookmarkNativeGroupCover(
                  bookmark: ContentGroupBookmark(
                    id: 1,
                    createdAt: DateTime.utc(2024),
                    observedAt: DateTime.utc(2024),
                    snapshot: StoredGroupSnapshot(
                      summary: ContentGroupSummary(
                        reference: const ContentReferenceCodec().parse(
                          engine: engine,
                          site: Uri.parse(site),
                          kind: ContentKind.group,
                          sourceKey: key,
                        ),
                        cover: GroupCover(
                          thumbnail: Uri.parse(
                            engine == BooruType.nhentai
                                ? 'https://t1.nhentai.net/galleries/7001/thumb.webp'
                                : 'https://i.pximg.net/cover.jpg',
                          ),
                          visibility: GroupCoverVisibility(
                            tags: const {'visible'},
                            rating: 'g',
                            deleted: false,
                            banned: false,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
        );
        addTearDown(() => _close(tester, mounted));
        await tester.pumpAndSettle();
        final url = tester.widget<BooruImage>(find.byType(BooruImage)).imageUrl;
        for (final rules in <Set<String>>[
          {'score:>20', 'visible'},
          {},
          {'visible', 'status:deleted'},
          {},
          {'visible'},
        ]) {
          final blocked = rules.isNotEmpty;
          mounted.container.read(_currentBlacklist.notifier).state = rules;
          await tester.pumpAndSettle();
          expect(
            find.byIcon(Symbols.visibility_off),
            blocked ? findsOneWidget : findsNothing,
          );
          if (blocked) {
            expect(find.byType(BooruImage), findsNothing);
            expect(find.text('No cover image'), findsNothing);
          } else {
            expect(
              tester.widget<BooruImage>(find.byType(BooruImage)).imageUrl,
              url,
            );
          }
        }
      },
    );
  }

  testWidgets('a Pixiv Work and Pool use their positions among Posts', (
    tester,
  ) async {
    final pool = _pool(site: _publicSite).copyWith(groupIds: {_otherProfileId});
    final pixiv = BooruConfig.fromJson({
      ...BooruConfig.empty.toJson(),
      'id': _profileId,
      'url': 'https://www.pixiv.net',
      'booruId': BooruType.pixiv.id,
      'booruIdHint': BooruType.pixiv.id,
    });
    ContentGroupBookmark work(int id, {bool eligible = false}) =>
        ContentGroupBookmark(
          id: id,
          createdAt: DateTime.utc(2024),
          observedAt: DateTime.utc(2024),
          snapshot: StoredGroupSnapshot(
            summary: ContentGroupSummary(
              reference: const ContentReferenceCodec().parse(
                engine: BooruType.pixiv,
                site: Uri.parse(pixiv.url),
                kind: ContentKind.group,
                sourceKey: 'work:${1000 + id}',
              ),
              cover: eligible
                  ? GroupCover(
                      thumbnail: Uri.parse('https://i.pximg.net/cover.jpg'),
                      visibility: GroupCoverVisibility(
                        tags: const {},
                        rating: 'g',
                        deleted: false,
                        banned: false,
                      ),
                    )
                  : null,
            ),
          ),
        );
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final selected = work(14, eligible: true);
    final entries = [
      _mosaicPost(1),
      BookmarkNativeGroupEntry(selected),
      BookmarkPoolEntry(pool),
      _mosaicPost(2),
      _mosaicPost(3),
      BookmarkNativeGroupEntry(work(15, eligible: true)),
    ];
    final mounted = await _pumpCover(
      tester,
      pool: pool,
      profiles: [pixiv],
      resolver: _mosaicResolver,
      coverBuilder: (_) => _folderMosaic(entries),
    );
    addTearDown(() => _close(tester, mounted));
    await tester.pumpAndSettle();
    expect(
      _mosaicKeys(tester),
      entries.take(4).map((entry) => ValueKey(entry.key)),
    );
    expect(
      tester
          .widget<BookmarkNativeGroupCover>(
            find.byType(BookmarkNativeGroupCover),
          )
          .bookmark,
      selected,
    );
    expect(
      tester
          .widget<BookmarkPoolCoverImage>(find.byType(BookmarkPoolCoverImage))
          .pool,
      pool,
    );
    expect(
      tester.getSize(find.byType(BookmarkGroupPreviewGrid)),
      const Size(200, 200),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'mosaic receiver choice survives policy suppression and restoration without discovery',
    (tester) async {
      final pool = _relatedPool(null, groups: {_otherProfileId});
      final library = BookmarkLibraryState(
        bookmarks: const [],
        groups: const [],
        pools: [pool],
        mirrors: BookmarkMirrorState(
          epoch: 1,
          owners: {
            _otherProfileId: BookmarkMirrorOwner(
              publisher: _profileId,
              source: _otherProfileId,
              revision: 1,
              payloadDigest: 'a' * 64,
              groupDigest: 'b' * 64,
            ),
          },
        ),
      );
      final choices = BookmarkPresentationCovers(MemoryPersistentCacheStore());
      final key = bookmarkPresentationCoverKey(library, pool);
      await choices.remember(key, _cover, current: () => true);
      final mounted = await _pumpCover(
        tester,
        pool: pool,
        preloadLibrary: true,
        coverBuilder: (_) => _folderMosaic([BookmarkPoolEntry(pool)]),
        additionalOverrides: [
          bookmarkProvider.overrideWith(() => _Library(library)),
          bookmarkPresentationCoversProvider.overrideWithValue(choices),
          missingPoolCoverProvider.overrideWith(
            (ref, request) => throw StateError('No mosaic discovery'),
          ),
        ],
      );
      addTearDown(() => _close(tester, mounted));
      await tester.pumpAndSettle();
      expect(find.byType(BookmarkPoolCoverImage), findsOneWidget);
      mounted.container.read(_currentBlacklist.notifier).state = {'visible'};
      await tester.pumpAndSettle();
      expect(find.byType(BookmarkPoolCoverImage), findsNothing);
      mounted.container.read(_currentBlacklist.notifier).state = {};
      await tester.pumpAndSettle();
      expect(find.byType(BookmarkPoolCoverImage), findsOneWidget);
      expect(choices.selected(key), _cover);
      expect(
        mounted.container.read(bookmarkProvider).requireValue,
        same(library),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Related counts update all occurrences and stay scoped to current access',
    (tester) async {
      final config = _config(_profileId, _publicSite);
      final first = ContentAccessContext.profile(
        config: config,
        authEpoch: 1,
        policyEpoch: 1,
      );
      final actor = StateProvider<ContentAccessContext?>((ref) => first);
      final pool = _relatedPool(_cover, groups: {_otherProfileId});
      final library = BookmarkLibraryState(
        bookmarks: const [],
        groups: const [],
        pools: [pool],
        mirrors: BookmarkMirrorState(
          epoch: 1,
          owners: {
            _otherProfileId: BookmarkMirrorOwner(
              publisher: _profileId,
              source: _otherProfileId,
              revision: 1,
              payloadDigest: 'a' * 64,
              groupDigest: 'b' * 64,
            ),
          },
        ),
      );
      final reference = const ContentReferenceCodec().parse(
        engine: BooruType.danbooru,
        site: Uri.parse(_publicSite),
        kind: ContentKind.group,
        sourceKey: 'related:42',
      );
      final mounted = await _pumpCover(
        tester,
        pool: pool,
        profiles: [config],
        preloadLibrary: true,
        coverBuilder: (pool) => Row(
          children: [
            Expanded(child: _cardBox(pool, ImageListType.standard)),
            Expanded(
              child: _cardBox(
                pool.copyWith(localId: _otherProfileId),
                ImageListType.standard,
              ),
            ),
          ],
        ),
        additionalOverrides: [
          bookmarkProvider.overrideWith(() => _Library(library)),
          bookmarkReadAccessProvider.overrideWith(
            (ref, request) => ref.watch(actor),
          ),
          contentAccessContextProvider.overrideWith((ref, key) {
            final current = ref.watch(actor);
            return current?.key == key ? current : null;
          }),
          contentGroupSourceProvider.overrideWith(
            (ref, key) => throw StateError('Cards cannot fetch a Group count'),
          ),
          groupSummaryProvider.overrideWith(
            (ref, key) => throw StateError('Cards cannot load a Summary'),
          ),
        ],
      );
      addTearDown(() => _close(tester, mounted));
      await tester.pumpAndSettle();
      List<int?> totals() => tester
          .widgetList<PoolGridItem>(find.byType(PoolGridItem))
          .map((card) => card.total)
          .toList();
      expect(totals(), [3, 3]);
      final cache = mounted.container.read(relatedGroupCountsProvider.notifier);
      final firstKey = GroupMetadataKey(
        reference: reference,
        access: first.key,
      );
      cache.publish(cache.begin(firstKey), 17);
      await tester.pumpAndSettle();
      expect(totals(), [17, 17]);
      cache.invalidate(firstKey);
      await tester.pumpAndSettle();
      expect(totals(), [null, null]);
      cache.publish(cache.begin(firstKey), 18);
      await tester.pumpAndSettle();
      expect(totals(), [18, 18]);
      mounted.container.read(actor.notifier).state = null;
      await tester.pumpAndSettle();
      expect(totals(), [null, null]);
      final next = ContentAccessContext.profile(
        config: config,
        authEpoch: 2,
        policyEpoch: 2,
      );
      mounted.container.read(actor.notifier).state = next;
      cache.publish(cache.begin(firstKey), 999);
      await tester.pumpAndSettle();
      expect(totals(), [3, 3]);
      cache.publish(
        cache.begin(GroupMetadataKey(reference: reference, access: next.key)),
        11,
      );
      await tester.pumpAndSettle();
      expect(totals(), [11, 11]);
      expect(pool.total, 3);
      expect(library.mirrors.isReceived(_otherProfileId), isTrue);
      expect(
        identical(
          mounted.container.read(bookmarkProvider).requireValue,
          library,
        ),
        isTrue,
      );
      expect(library.pools.single.total, 3);
      expect(tester.takeException(), isNull);
    },
  );

  for (final mode in ImageListType.values) {
    for (final ratio in <double?>[.5, 1, 2, null]) {
      testWidgets('saved Related $mode ratio=$ratio matches the Post cell', (
        tester,
      ) async {
        final cover = PoolBookmarkCover.fromJson({
          ..._cover.toJson(),
          if (ratio != null)
            'aspectRatios': {
              'thumbnail': ratio,
              'sample': ratio,
              'original': ratio,
            },
        });
        final pool = _relatedPool(cover);
        final mounted = await _pumpCover(
          tester,
          pool: pool,
          listing: Settings.defaultSettings.listing.copyWith(
            imageListType: mode,
          ),
          resolver: const DefaultGridThumbnailUrlGenerator(),
          coverBuilder: (pool) => _cardBox(pool, mode),
        );
        addTearDown(() => _close(tester, mounted));
        await tester.pumpAndSettle();
        final image = tester.widget<BooruImage>(find.byType(BooruImage));
        final cell = find.byType(PoolGridItem);
        expect(
          tester.getSize(cell),
          Size(240, mode == ImageListType.masonry ? 240 / (ratio ?? .6) : 160),
        );
        expect(tester.getRect(find.byType(BooruImage)), tester.getRect(cell));
        expect(
          image.fit,
          mode == ImageListType.standard ? BoxFit.cover : BoxFit.contain,
        );
        expect(image.forceCover, mode == ImageListType.standard);
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets(
    'saved Masonry locks before discovery, quality and stale cover updates',
    (tester) async {
      final completion = Completer<CollectionBookmark?>();
      var pool = _relatedPool(null, groups: {_otherProfileId});
      final geometry = RelatedGridGeometry();
      late StateSetter update;
      var visible = true;
      final quality = StateProvider((ref) => ImageQuality.low);
      final mounted = await _pumpCover(
        tester,
        pool: pool,
        resolver: const DefaultGridThumbnailUrlGenerator(),
        additionalOverrides: [
          missingPoolCoverProvider.overrideWith(
            (ref, request) => completion.future,
          ),
          imageListingSettingsProvider.overrideWith(
            (ref) => Settings.defaultSettings.listing.copyWith(
              imageListType: ImageListType.masonry,
              imageQuality: ref.watch(quality),
            ),
          ),
        ],
        coverBuilder: (_) => StatefulBuilder(
          builder: (_, setState) {
            update = setState;
            return visible
                ? _cardBox(pool, ImageListType.masonry, geometry: geometry)
                : const SizedBox.shrink();
          },
        ),
      );
      addTearDown(() => _close(tester, mounted));
      final initial = tester.getRect(find.byType(PoolGridItem));
      expect(initial.size, const Size(240, 400));
      final selected = PoolBookmarkCover.fromJson({
        ..._cover.toJson(),
        'aspectRatios': const {'thumbnail': .5, 'sample': 1, 'original': 2},
      });
      completion.complete(
        pool.copyWith(cover: selected, coverUrl: selected.thumbnail),
      );
      await tester.pumpAndSettle();
      expect(find.byType(BooruImage), findsOneWidget);
      expect(tester.getRect(find.byType(PoolGridItem)), initial);
      mounted.container.read(quality.notifier).state = ImageQuality.original;
      await tester.pumpAndSettle();
      expect(
        tester.widget<BooruImage>(find.byType(BooruImage)).imageUrl,
        selected.original,
      );
      expect(tester.getRect(find.byType(PoolGridItem)), initial);
      // A newer selected cover cannot resize this occurrence, nor can a stale
      // metadata rebuild restore a different geometry.
      update(
        () =>
            pool = pool.copyWith(cover: selected, coverUrl: selected.thumbnail),
      );
      await tester.pumpAndSettle();
      expect(tester.getRect(find.byType(PoolGridItem)), initial);
      update(() => visible = false);
      await tester.pump();
      update(() => visible = true);
      await tester.pumpAndSettle();
      expect(tester.getRect(find.byType(PoolGridItem)), initial);
      expect(tester.takeException(), isNull);
    },
  );

  for (final category in [
    BookmarkedPoolCategory.series,
    BookmarkedPoolCategory.collection,
  ]) {
    testWidgets('$category preserves its portrait cover presentation', (
      tester,
    ) async {
      final pool = CollectionBookmark.fromJson({
        ..._pool(site: _publicSite).toJson(),
        'category': category.name,
      });
      final mounted = await _pumpCover(
        tester,
        pool: pool,
        coverBuilder: (pool) => Center(
          child: SizedBox(
            width: 240,
            child: SelectionMode(child: BookmarkPoolCard(pool: pool, index: 0)),
          ),
        ),
      );
      addTearDown(() => _close(tester, mounted));
      await tester.pumpAndSettle();
      expect(
        tester.widget<PoolGridItem>(find.byType(PoolGridItem)).padding,
        const EdgeInsets.all(2),
      );
      final image = tester.widget<BooruImage>(find.byType(BooruImage));
      expect(image.aspectRatio, .6);
      expect(image.fit, BoxFit.cover);
    });
  }

  testWidgets('received Related uses the receiver-selected cover metadata', (
    tester,
  ) async {
    final pool = _relatedPool(null, groups: {_otherProfileId});
    final library = BookmarkLibraryState(
      bookmarks: const [],
      groups: const [],
      pools: [pool],
      mirrors: BookmarkMirrorState(
        epoch: 1,
        owners: {
          _otherProfileId: BookmarkMirrorOwner(
            publisher: _profileId,
            source: _otherProfileId,
            revision: 1,
            payloadDigest: 'a' * 64,
            groupDigest: 'b' * 64,
          ),
        },
      ),
    );
    final selected = PoolBookmarkCover.fromJson({
      ..._cover.toJson(),
      'aspectRatios': const {'thumbnail': 2, 'sample': .5, 'original': 1},
    });
    final choices = BookmarkPresentationCovers(MemoryPersistentCacheStore());
    final key = bookmarkPresentationCoverKey(library, pool);
    await choices.remember(key, selected, current: () => true);
    final mounted = await _pumpCover(
      tester,
      pool: pool,
      preloadLibrary: true,
      resolver: const DefaultGridThumbnailUrlGenerator(),
      listing: Settings.defaultSettings.listing.copyWith(
        imageListType: ImageListType.masonry,
        imageQuality: ImageQuality.high,
      ),
      coverBuilder: (pool) => _cardBox(pool, ImageListType.masonry),
      additionalOverrides: [
        bookmarkProvider.overrideWith(() => _Library(library)),
        bookmarkPresentationCoversProvider.overrideWithValue(choices),
        missingPoolCoverProvider.overrideWith(
          (ref, request) =>
              throw StateError('Sticky cover must not be rediscovered'),
        ),
      ],
    );
    addTearDown(() => _close(tester, mounted));
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byType(PoolGridItem)), const Size(240, 480));
    expect(
      tester.widget<BooruImage>(find.byType(BooruImage)).imageUrl,
      selected.sample,
    );
    for (final blocked in [true, false, true]) {
      mounted.container.read(_currentBlacklist.notifier).state = blocked
          ? {'visible'}
          : {};
      await tester.pumpAndSettle();
      expect(
        find.byIcon(Symbols.visibility_off),
        blocked ? findsOneWidget : findsNothing,
      );
      expect(find.byType(BooruImage), blocked ? findsNothing : findsOneWidget);
      expect(choices.selected(key), selected);
    }
    expect(
      identical(mounted.container.read(bookmarkProvider).requireValue, library),
      isTrue,
    );
  });

  testWidgets(
    'late discovery cannot replace a changed cover or resize Masonry',
    (tester) async {
      final pending = Completer<CollectionBookmark?>();
      var pool = _relatedPool(null, groups: {_otherProfileId});
      late StateSetter update;
      final mounted = await _pumpCover(
        tester,
        pool: pool,
        resolver: const DefaultGridThumbnailUrlGenerator(),
        listing: Settings.defaultSettings.listing.copyWith(
          imageListType: ImageListType.masonry,
        ),
        coverBuilder: (_) => StatefulBuilder(
          builder: (_, setState) {
            update = setState;
            return _cardBox(pool, ImageListType.masonry);
          },
        ),
        additionalOverrides: [
          missingPoolCoverProvider.overrideWith(
            (ref, request) => pending.future,
          ),
        ],
      );
      addTearDown(() => _close(tester, mounted));
      final initial = tester.getRect(find.byType(PoolGridItem));
      final newer = PoolBookmarkCover.fromJson({
        ..._cover.toJson(),
        'aspectRatios': const {'sample': 2},
      });
      update(
        () => pool = pool.copyWith(cover: newer, coverUrl: newer.thumbnail),
      );
      await tester.pumpAndSettle();
      final stale = PoolBookmarkCover.fromJson({
        ..._cover.toJson(),
        'sample': 'https://cdn.donmai.us/stale.jpg',
        'aspectRatios': const {'sample': .5},
      });
      pending.complete(pool.copyWith(cover: stale, coverUrl: stale.thumbnail));
      await tester.pumpAndSettle();
      expect(
        tester.widget<BooruImage>(find.byType(BooruImage)).imageUrl,
        newer.sample,
      );
      expect(tester.getRect(find.byType(PoolGridItem)), initial);
    },
  );

  testWidgets(
    'decoded cover cannot resize the unknown-ratio Masonry fallback',
    (tester) async {
      final adapter = ControlledImageAdapter();
      final dio = Dio()..httpClientAdapter = adapter;
      addTearDown(() => dio.close(force: true));
      final pool = _relatedPool(_cover);
      final mounted = await _pumpCover(
        tester,
        pool: pool,
        resolver: const DefaultGridThumbnailUrlGenerator(),
        listing: Settings.defaultSettings.listing.copyWith(
          imageListType: ImageListType.masonry,
          imageQuality: ImageQuality.low,
        ),
        coverBuilder: (pool) => _cardBox(pool, ImageListType.masonry),
        additionalOverrides: [
          automaticMediaLoadingEnabledProvider.overrideWithValue(true),
          contentMediaDioProvider.overrideWith((ref, key) => dio),
          deviceInfoProvider.overrideWithValue(DeviceInfo.empty()),
          defaultImageCacheManagerProvider.overrideWithValue(
            TestImageCache({}),
          ),
          httpHeadersProvider.overrideWith((ref, config) => const {}),
        ],
      );
      addTearDown(() => _close(tester, mounted));
      final initial = tester.getRect(find.byType(PoolGridItem));
      await tester.runAsync(
        () => pumpUntil(
          tester,
          () => adapter.pending.containsKey(_cover.thumbnail),
          reason: 'controlled cover request',
        ),
      );
      adapter.complete(_cover.thumbnail, portraitPng);
      await tester.runAsync(
        () => pumpUntil(
          tester,
          () => tester
              .widgetList<ExtendedRawImage>(find.byType(ExtendedRawImage))
              .any((image) => image.image != null),
          reason: 'decoded cover image',
        ),
      );
      expect(tester.getRect(find.byType(PoolGridItem)), initial);
      expect(
        tester.widget<BooruImage>(find.byType(BooruImage)).fit,
        BoxFit.contain,
      );
    },
  );

  testWidgets('Masonry geometry survives actual offscreen tile disposal', (
    tester,
  ) async {
    final geometry = RelatedGridGeometry();
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    var pool = _relatedPool(_cover);
    late StateSetter update;
    final mounted = await _pumpCover(
      tester,
      pool: pool,
      resolver: const DefaultGridThumbnailUrlGenerator(),
      listing: Settings.defaultSettings.listing.copyWith(
        imageListType: ImageListType.masonry,
      ),
      coverBuilder: (_) => StatefulBuilder(
        builder: (_, setState) {
          update = setState;
          return Center(
            child: SizedBox(
              width: 240,
              height: 500,
              child: SelectionMode(
                child: ListView.builder(
                  controller: scroll,
                  scrollCacheExtent: const ScrollCacheExtent.pixels(0),
                  itemCount: 30,
                  itemBuilder: (_, i) => i == 0
                      ? BookmarkPoolCard(
                          pool: pool,
                          index: 0,
                          relatedGeometry: geometry,
                        )
                      : const SizedBox(height: 150),
                ),
              ),
            ),
          );
        },
      ),
    );
    addTearDown(() => _close(tester, mounted));
    await tester.pumpAndSettle();
    final initial = tester.getSize(find.byType(PoolGridItem));
    scroll.jumpTo(2000);
    await tester.pumpAndSettle();
    expect(find.byType(PoolGridItem), findsNothing);
    update(
      () => pool = pool.copyWith(
        cover: PoolBookmarkCover.fromJson({
          ..._cover.toJson(),
          'aspectRatios': const {'sample': 2},
        }),
        coverUrl: _cover.thumbnail,
      ),
    );
    await tester.pump();
    scroll.jumpTo(0);
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byType(PoolGridItem)), initial);
  });

  testWidgets(
    'received sticky choice survives a visible reader change without discovery',
    (tester) async {
      final pool = PoolBookmark.fromJson({
        ..._pool(site: _publicSite, profileHint: _profileId).toJson(),
        'cover': null,
        'coverUrl': null,
        'groupIds': const [_otherProfileId],
      });
      final library = BookmarkLibraryState(
        bookmarks: const [],
        groups: const [],
        pools: [pool],
        mirrors: BookmarkMirrorState(
          epoch: 1,
          owners: {
            _otherProfileId: BookmarkMirrorOwner(
              publisher: _profileId,
              source: _otherProfileId,
              revision: 1,
              payloadDigest: 'a' * 64,
              groupDigest: 'b' * 64,
            ),
          },
        ),
      );
      final choices = BookmarkPresentationCovers(MemoryPersistentCacheStore());
      final key = bookmarkPresentationCoverKey(library, pool);
      await choices.remember(key, _cover, current: () => true);
      final mounted = await _pumpCover(
        tester,
        pool: pool,
        additionalOverrides: [
          bookmarkProvider.overrideWith(() => _Library(library)),
          bookmarkPresentationCoversProvider.overrideWithValue(choices),
          missingPoolCoverProvider.overrideWith(
            (ref, request) =>
                throw StateError('A selected cover cannot be rediscovered'),
          ),
        ],
      );
      addTearDown(() => _close(tester, mounted));
      await tester.pumpAndSettle();
      expect(find.byType(BooruImage), findsOneWidget);
      (mounted.container.read(booruConfigProvider.notifier) as _Configs)
          .replace([_config(_profileId, _publicSite, login: 'local-reader')]);
      await tester.pumpAndSettle();
      expect(
        tester.widget<BooruImage>(find.byType(BooruImage)).imageUrl,
        _cover.sample,
      );
      expect(
        tester.widget<BooruImage>(find.byType(BooruImage)).config.login,
        'local-reader',
      );
      expect(choices.selected(key), _cover);
      expect(
        identical(
          mounted.container.read(bookmarkProvider).requireValue,
          library,
        ),
        isTrue,
      );
    },
  );
  testWidgets(
    'fresh visibility selects a reader after a covered attempt is revoked',
    (tester) async {
      final pool = PoolBookmark.fromJson({
        ..._pool(site: _publicSite).toJson(),
        'cover': null,
        'coverUrl': null,
        'groupIds': const [_otherProfileId],
      });
      final readers = <BooruConfig>[];
      final mounted = await _pumpCover(
        tester,
        pool: pool,
        additionalOverrides: [
          bookmarkProvider.overrideWith(
            () => _Library(
              BookmarkLibraryState(
                bookmarks: const [],
                groups: const [],
                pools: [pool],
              ),
            ),
          ),
          missingPoolCoverProvider.overrideWith(
            (ref, request) => Future.sync(() {
              readers.add(request.$1);
              return null;
            }),
          ),
        ],
      );
      addTearDown(() => _close(tester, mounted));
      await tester.pumpAndSettle();
      expect(readers, hasLength(1));
      expect(readers.single.anonymousReadScope, isNotNull);
      mounted.container.read(_coverVisible.notifier).state = false;
      await tester.pump();
      (mounted.container.read(booruConfigProvider.notifier) as _Configs)
          .replace([_config(_profileId, _publicSite)]);
      await tester.pumpAndSettle();
      expect(
        readers,
        hasLength(1),
        reason: 'Covered tiles cannot start another actor',
      );
      mounted.container.read(_coverVisible.notifier).state = true;
      await tester.pumpAndSettle();
      expect(readers, hasLength(2));
      expect(readers.last.id, _profileId);
      expect(readers.last.anonymousReadScope, isNull);
    },
  );
  for (final (label, fileSize) in [
    ('unknown-size', 0),
    ('oversized', maxAutoplayGridGifBytes + 1),
  ]) {
    testWidgets('anonymous $label GIF cover uses an allowed static sample', (
      tester,
    ) async {
      const thumbnail = 'https://blocked.example.test/thumbnail.jpg';
      final sample = 'https://cdn.donmai.us/sample/gif-poster-$fileSize.jpg';
      const original = 'https://cdn.donmai.us/original/animation.gif';
      final entry = _mosaicPost(
        19,
        thumbnail: thumbnail,
        sample: sample,
        original: original,
        format: 'gif',
        fileSize: fileSize,
      );
      final adapter = ControlledImageAdapter();
      final dio = Dio()..httpClientAdapter = adapter;
      addTearDown(() => dio.close(force: true));
      final mounted = await _pumpCover(
        tester,
        pool: _pool(site: _publicSite),
        listing: Settings.defaultSettings.listing.copyWith(
          animatedPostsDefaultState: AnimatedPostsDefaultState.autoplay,
        ),
        coverBuilder: (_) => _folderMosaic([entry]),
        additionalOverrides: [
          automaticMediaLoadingEnabledProvider.overrideWithValue(true),
          contentMediaDioProvider.overrideWith((ref, key) => dio),
          deviceInfoProvider.overrideWithValue(DeviceInfo.empty()),
          defaultImageCacheManagerProvider.overrideWithValue(
            TestImageCache({}),
          ),
          httpHeadersProvider.overrideWith((ref, config) => const {}),
        ],
      );
      addTearDown(() => _close(tester, mounted));
      final source = mounted.scope!.source;
      expect(source.allowsMedia(Uri.parse(thumbnail)), isFalse);
      expect(source.allowsMedia(Uri.parse(sample)), isTrue);
      expect(source.allowsMedia(Uri.parse(original)), isTrue);
      final cover = find.descendant(
        of: find.byType(BookmarkGroupPreviewGrid),
        matching: find.byType(BooruImage),
      );
      expect(cover, findsOneWidget);
      final image = tester.widget<BooruImage>(cover);
      expect(image.config.anonymousReadScope, same(mounted.scope));
      expect(image.imageUrl, sample);

      await tester.runAsync(() async {
        await pumpUntil(
          tester,
          () => adapter.pending.containsKey(sample),
          reason: 'authorized static sample request',
        );
        adapter.complete(sample, lowerPng);
        await waitForPixel(
          tester,
          [255, 0, 0, 255],
          within: find.byType(BookmarkGroupPreviewGrid),
        );
      });
      expect(adapter.requests.map((request) => request.uri.toString()), [
        sample,
      ]);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'approved public native cover uses the access-scoped image path',
    (
      tester,
    ) async {
      final mounted = await _pumpCover(
        tester,
        pool: _pool(site: _publicSite),
      );
      addTearDown(() => _close(tester, mounted));

      expect(find.byType(BooruImage), findsOneWidget);
      final image = tester.widget<BooruImage>(find.byType(BooruImage));
      expect(image.imageUrl, _cover.sample);
      expect(
        image.config.anonymousReadScope,
        same(mounted.access!.config!.anonymousReadScope),
      );
      expect(mounted.access!.key.profileId, isNull);
      expect(mounted.access!.config!.anonymousReadScope!.isCurrent, isTrue);
      final scoped = ProviderScope.containerOf(
        tester.element(find.byType(BooruImage)),
        listen: false,
      );
      expect(scoped.read(currentContentAccessKeyProvider), mounted.access!.key);
      expect(scoped.read(contentAccessRequiredProvider), isTrue);
    },
  );

  testWidgets(
    'policy changes hide and reveal the same sticky image without rewriting selection',
    (tester) async {
      final pool = _pool(site: _publicSite, profileHint: _profileId);
      final bytes = jsonEncode(pool.cover!.toJson());
      final mounted = await _pumpCover(tester, pool: pool);
      addTearDown(() => _close(tester, mounted));
      expect(find.byType(BooruImage), findsOneWidget);
      mounted.container.read(_currentBlacklist.notifier).state = {'visible'};
      await tester.pumpAndSettle();
      expect(find.byType(BooruImage), findsNothing);
      expect(jsonEncode(pool.cover!.toJson()), bytes);
      mounted.container.read(_currentBlacklist.notifier).state = {};
      await tester.pumpAndSettle();
      expect(
        tester.widget<BooruImage>(find.byType(BooruImage)).imageUrl,
        _cover.sample,
      );
      expect(jsonEncode(pool.cover!.toJson()), bytes);
    },
  );

  testWidgets('saved cover survives obsolete policy hashes', (
    tester,
  ) async {
    final stale = await _pumpCover(
      tester,
      pool: _pool(site: _publicSite, coverPolicy: 'old-policy'),
    );
    expect(find.byType(BooruImage), findsOneWidget);
    await _close(tester, stale);

    final loading = await _pumpCover(
      tester,
      pool: _pool(site: _publicSite),
      coverPolicyState: const AsyncLoading(),
    );
    addTearDown(() => _close(tester, loading));
    expect(find.byType(BooruImage), findsOneWidget);
  });

  testWidgets('unsafe or unproven public source never creates an image', (
    tester,
  ) async {
    for (final pool in [
      _pool(site: 'http://safebooru.donmai.us'),
      _pool(site: 'https://unapproved.example.test'),
    ]) {
      final mounted = await _pumpCover(tester, pool: pool);
      expect(find.byType(BooruImage), findsNothing);
      await _close(tester, mounted);
    }

    final policyDisabled = await _pumpCover(
      tester,
      pool: _pool(site: _publicSite),
      allowPublic: false,
    );
    addTearDown(() => _close(tester, policyDisabled));
    expect(find.byType(BooruImage), findsNothing);
  });

  testWidgets('a matching private profile keeps its saved cover available', (
    tester,
  ) async {
    final profile = _config(_profileId, _privateSite, login: 'private-user');
    final mounted = await _pumpCover(
      tester,
      pool: _pool(site: _privateSite, profileHint: _profileId),
      profiles: [profile],
    );
    addTearDown(() => _close(tester, mounted));

    expect(find.byType(BooruImage), findsOneWidget);
    final image = tester.widget<BooruImage>(find.byType(BooruImage));
    expect(image.config.login, profile.login);
    expect(image.imageUrl, _cover.sample);
  });

  testWidgets(
    'a foreign private hint uses the first exact-source local profile',
    (
      tester,
    ) async {
      final profile = _config(
        _otherProfileId,
        _privateSite,
        login: 'other-user',
      );
      final mounted = await _pumpCover(
        tester,
        pool: _pool(site: _privateSite, profileHint: _profileId),
        profiles: [profile],
      );
      addTearDown(() => _close(tester, mounted));

      expect(find.byType(BooruImage), findsOneWidget);
    },
  );
}

CollectionBookmark _relatedPool(
  PoolBookmarkCover? cover, {
  Set<String> groups = const {},
}) {
  final base = _pool(site: _publicSite);
  return RelatedCollectionBookmark(
    family: RelatedFamilyReference(origin: base.origin, anchorId: 42),
    localId: base.localId,
    sourceSite: base.sourceSite,
    createdAt: base.createdAt,
    observedAt: base.observedAt,
    groupIds: groups,
    cover: cover,
    total: 3,
  );
}

Widget _cardBox(
  CollectionBookmark pool,
  ImageListType mode, {
  RelatedGridGeometry? geometry,
}) => Center(
  child: SizedBox(
    width: 240,
    height: mode == ImageListType.masonry ? null : 160,
    child: SelectionMode(
      child: BookmarkPoolCard(pool: pool, index: 0, relatedGeometry: geometry),
    ),
  ),
);
