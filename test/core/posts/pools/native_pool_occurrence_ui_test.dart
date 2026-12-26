import 'package:boorusama/core/posts/details/src/widgets/media_group_page.dart';
import 'package:boorusama/core/posts/details/src/widgets/content_group_page.dart';

import '../../../application/support/fake_image_dio.dart';

import 'package:boorusama/foundation/info/package_info.dart';
import 'package:boorusama/foundation/platform.dart';
import 'package:boorusama/foundation/url_launcher.dart';

import '../../../support/fakes/test_platform_services.dart';

import 'package:boorusama/core/posts/details/src/widgets/post_details_item.dart';
import 'package:boorusama/core/posts/pools/group_post_scope.dart';

import '../../../support/fakes/test_post.dart';

import 'package:boorusama/core/posts/details/src/widgets/mixed_post_details_page.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:extended_image/src/image/raw_image.dart';
import 'package:boorusama/core/blacklists/providers.dart';
import 'package:boorusama/core/router.dart' show GoRouter;
import 'package:boorusama/core/posts/details/src/routes/details_route_context.dart';
import 'package:boorusama/core/posts/details/src/types/viewer_entry.dart';
import 'package:boorusama/core/posts/details/src/providers/viewer_source_access_provider.dart';
import 'package:boorusama/core/content/types.dart';
import 'package:visibility_detector/visibility_detector.dart';
import 'package:booru_clients/szurubooru.dart' as szuru;
import 'package:boorusama/boorus/danbooru/pools/details/src/widgets/danbooru_infinite_post_id_list.dart';
import 'package:boorusama/boorus/danbooru/pools/group_capability.dart';
import 'package:boorusama/boorus/danbooru/pools/content_group_source.dart';
import 'package:boorusama/boorus/danbooru/pools/details/src/pool_detail_page.dart';
import 'package:boorusama/core/content/content_access_provider.dart';
import 'package:boorusama/boorus/danbooru/pools/pool/types.dart';
import 'package:boorusama/boorus/danbooru/posts/post/providers.dart';
import 'package:boorusama/boorus/szurubooru/pools/group_capability.dart';
import 'package:boorusama/boorus/szurubooru/pools/providers.dart';
import 'package:boorusama/boorus/szurubooru/pools/src/pool_detail_page.dart';
import 'package:boorusama/boorus/szurubooru/pools/types.dart';
import 'package:boorusama/boorus/szurubooru/posts/providers.dart';
import 'package:boorusama/core/boorus/booru/types.dart';
import 'package:boorusama/core/configs/config/types.dart';
import 'package:boorusama/core/content/groups/group_source_provider.dart';
import 'package:boorusama/core/posts/details/src/routes/viewer_navigation_scope.dart';
import 'package:boorusama/core/posts/listing/widgets.dart';
import 'package:boorusama/core/posts/listing/types.dart';
import 'package:boorusama/core/posts/listing/src/widgets/post_grid_controller.dart';
import 'package:boorusama/core/posts/post/types.dart';
import 'package:boorusama/core/posts/post/src/data/origin_aware_post_repository.dart';
import 'package:boorusama/core/settings/providers.dart';
import 'package:boorusama/core/settings/types.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:foundation/foundation.dart';
import 'package:kurumi/material.dart';

import '../../bookmarks/pool_bookmark_test_utils.dart';
import '../../search/following_topics/following_topic_test_utils.dart';

const _ids = [3, 2, 3, 1];
const _szuruPool = SzurubooruPool(
  id: 1,
  names: ['Pool'],
  category: null,
  description: null,
  postCount: 4,
  postIds: _ids,
  thumbnailUrls: [],
  createdAt: null,
  updatedAt: null,
);

void main() {
  testWidgets(
    'native ContentGroupPage refresh updates Header and members without reseeding',
    (tester) async {
      final detector = VisibilityDetectorController.instance;
      final interval = detector.updateInterval;
      detector.updateInterval = Duration.zero;
      addTearDown(() => detector.updateInterval = interval);
      final config = BooruConfig.fromJson({
        ...testProfile.toJson(),
        'booruId': BooruType.danbooru.id,
        'booruIdHint': BooruType.danbooru.id,
      });
      DanbooruPool pool(int version) => DanbooruPool(
        id: 1,
        name: version == 1 ? 'Before' : 'After',
        postIds: version == 1 ? [1, 2, 3] : [1, 3, 2, 3],
        postCount: version == 1 ? 3 : 4,
        description: version == 1 ? 'old description' : 'new description',
        category: DanbooruPoolCategory.collection,
        createdAt: null,
        updatedAt: null,
      );
      final original = pool(1);
      var version = 1;
      var fetches = 0;
      final repo = _Posts();
      final harness = FollowingTopicHarness(
        profiles: [config],
        overrides: [
          booruGroupCapabilityProvider.overrideWith(
            (ref, type) => type == BooruType.danbooru
                ? createDanbooruGroupCapability(ref)
                : null,
          ),
          contentGroupSourceProvider.overrideWith(
            (ref, key) => DanbooruGroupSource(
              access: ref.read(contentAccessContextProvider(key))!,
              postRepository: () => OriginAwarePostRepository.fromConfig(
                delegate: repo,
                config: config,
              ),
              fetchPool: (_) async {
                fetches++;
                return version == 1 ? original : pool(2);
              },
            ),
          ),
          imageListingSettingsProvider.overrideWith(
            (ref) => Settings.defaultSettings.listing.copyWith(
              postsPerPage: 2,
              pageMode: PageMode.paginated,
            ),
          ),
        ],
      );
      addTearDown(harness.dispose);
      harness.container
          .read(selectedTestProfileProvider.notifier)
          .select(config);
      await harness.pump(
        tester,
        Scaffold(body: PoolDetailPage(pool: original)),
      );
      for (
        var i = 0;
        i < 100 && find.byType(PostGrid<Post>).evaluate().isEmpty;
        i++
      ) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      PostGridController<Post> controller() =>
          tester.widget<PostGrid<Post>>(find.byType(PostGrid<Post>)).controller;
      for (var i = 0; i < 100 && controller().refreshing; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      }
      expect(controller().errors.value, isNull);
      expect(controller().items.map((p) => p.id), [1, 2]);
      expect(find.text('Before'), findsWidgets);
      var jumped = false;
      final jump = controller().jumpToPage(2).whenComplete(() => jumped = true);
      for (var i = 0; i < 100 && !jumped; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(jumped, isTrue);
      await jump;
      await tester.pump();
      expect(controller().page, 2);
      version = 2;
      var done = false;
      final refreshed = controller()
          .refresh(maintainPage: true)
          .whenComplete(() => done = true);
      for (var i = 0; i < 100 && !done; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(done, isTrue);
      await refreshed;
      for (var i = 0; i < 100 && find.text('After').evaluate().isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.pump();
      for (
        var i = 0;
        i < 100 && (controller().refreshing || controller().items.isEmpty);
        i++
      ) {
        await tester.pump(const Duration(milliseconds: 100));
        await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      }
      expect(find.text('After'), findsWidgets);
      expect(find.text('Before'), findsNothing);
      expect(
        find.textContaining('new description', findRichText: true),
        findsOneWidget,
      );
      expect(
        find.textContaining('old description', findRichText: true),
        findsNothing,
      );
      expect(controller().page, 2);
      expect(controller().items.map((p) => p.id), [2, 3]);
      expect(
        fetches,
        1,
        reason: 'Metadata and manifest share exactly one new envelope',
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      harness.dispose();
      await tester.pump();
    },
  );

  for (final (peerRefresh, shared) in [
    (true, false),
    (false, false),
    (false, true),
  ]) {
    testWidgets(
      'Szuru Pool passes only current display grants to the pushed viewer (peer refresh: $peerRefresh, shared: $shared)',
      (tester) async {
        final config = BooruConfig.fromJson({
          ...testProfile.toJson(),
          'booruId': BooruType.szurubooru.id,
          'booruIdHint': BooruType.szurubooru.id,
        });
        final requests = <Uri>[];
        final detector = VisibilityDetectorController.instance;
        final interval = detector.updateInterval;
        detector.updateInterval = Duration.zero;
        addTearDown(() => detector.updateInterval = interval);
        final mandatory = StateProvider<bool>((_) => false);
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final harness = FollowingTopicHarness(
          loadImages: true,
          profiles: [config],
          overrides: [
            deterministicImageDioOverride(onRequest: requests.add),
            deterministicFaviconDioOverride(),
            appPlatformProvider.overrideWithValue(AppPlatform.android),
            isDevEnvironmentProvider.overrideWithValue(false),
            externalUrlLauncherProvider.overrideWithValue(
              RecordingExternalUrlLauncher(),
            ),
            szurubooruPostRepoProvider.overrideWith(
              (_, _) => _Posts(blocked: true),
            ),
            szurubooruPoolRepoProvider(config.auth)
                .overrideWithValue(_SzuruRepository()),
            booruGroupCapabilityProvider.overrideWith(
              (ref, type) => type == BooruType.szurubooru
                  ? createSzurubooruGroupCapability(ref)
                  : null,
            ),
            blacklistTagsProvider.overrideWith((ref, config) => {'blocked'}),
            blacklistTagEntriesProvider.overrideWith(
              (ref, config) => {
                const BlacklistedTagEntry(
                  tag: 'blocked',
                  source: BlacklistSource.booruSpecific,
                ),
                if (ref.watch(mandatory))
                  const BlacklistedTagEntry(
                    tag: 'blocked',
                    source: BlacklistSource.mandatory,
                  ),
              },
            ),
          ],
        );
        addTearDown(harness.dispose);
        final router = _CaptureRouter();
        harness.router = router;
        harness.container
            .read(selectedTestProfileProvider.notifier)
            .select(config);
        await harness.pump(
          tester,
          Scaffold(
            body: shared
                ? const SzurubooruPoolDetailPage(
                    poolId: 1,
                    initialPool: _szuruPool,
                  )
                : ContentGroupPage(
                    embedded: false,
                    entry: GroupViewerEntry(
                      occurrenceId: 'direct',
                      summary: ContentGroupSummary(
                        reference: const ContentReferenceCodec().parse(
                          engine: BooruType.szurubooru,
                          site: Uri.parse(config.url),
                          kind: ContentKind.group,
                          sourceKey: 'pool:1',
                        ),
                      ),
                      source: ViewerSourceBinding(config),
                    ),
                  ),
          ),
        );
        Future<PostGridController<Post>> filteredGrid({
          bool paused = false,
        }) async {
          final grid = tester
              .widget<PostGrid<Post>>(find.byType(PostGrid<Post>))
              .controller;
          for (var i = 0; i < 80 && !grid.hasBlacklist.value; i++) {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 20)),
            );
            await tester.pump(const Duration(milliseconds: 50));
          }
          expect(grid.items.map((p) => p.id), paused ? _ids : [2, 1]);
          return grid;
        }

        final grid = await filteredGrid();
        final button = find
            .byKey(const ValueKey('timeline-blacklist-button'))
            .hitTestable();
        await tester.pumpAndSettle();
        expect(requests.where((url) => url.path.endsWith('-3.jpg')), isEmpty);
        await tester.tap(button);
        await tester.pumpAndSettle();
        await tester.tap(find.text('blocked').hitTestable().last);
        await tester.pumpAndSettle();
        await tester.tapAt(const Offset(20, 800));
        await tester.pumpAndSettle();
        expect(grid.items.map((p) => p.id), _ids);
        await tester.tap(find.byType(PostGridItem).at(2));
        if (shared) {
          await tester.pumpAndSettle();
          final page = tester.widget<MediaGroupPage>(
            find.byType(MediaGroupPage),
          );
          expect(page.checkpoint.memberKey, endsWith(':2'));
          expect(find.text('3 / 4'), findsOneWidget);
          final decoded = find
              .descendant(
                of: find.byWidgetPredicate(
                  (w) => w is PostDetailsItem<Post> && w.post?.id == 3,
                ),
                matching: find.byWidgetPredicate(
                  (w) => w is ExtendedRawImage && w.image != null,
                ),
              )
              .hitTestable();
          for (var i = 0; i < 80 && decoded.evaluate().isEmpty; i++) {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 20)),
            );
            await tester.pump(const Duration(milliseconds: 50));
          }
          expect(decoded, findsWidgets);
          harness.container.read(mandatory.notifier).state = true;
          await tester.pumpAndSettle();
          expect(find.text('Hidden by Blacklist'), findsOneWidget);
          expect(find.text('Show Post'), findsNothing);
          expect(
            find.byWidgetPredicate(
              (w) => w is PostDetailsItem<Post> && w.post?.id == 3,
            ),
            findsNothing,
          );
          await tester.pumpWidget(const SizedBox.shrink());
          return;
        }
        final route = router.opened!;
        expect(route.initialIndex, 2);
        final entry = route.entries![2] as PostViewerEntry;
        expect(entry.post.id, 3);
        final source = entry.source!;
        expect(source.bookmarkId, isNull);
        expect(source.requiresPostVisibility, isTrue);
        final key = harness.container
            .read(viewerSourceAccessProvider(source))!
            .key;
        final grant = source.displayExceptions!;
        expect(grant(key, entry.post), {'blocked'});
        expect(grant(key, testPoolPost(3, tags: {'blocked'}).post), isEmpty);
        expect(
          grant(
            ContentAccessKey(
              engine: key.engine,
              siteNamespace: key.siteNamespace,
              profileId: key.profileId,
              authEpoch: key.authEpoch,
              policyEpoch: key.policyEpoch + 1,
            ),
            entry.post,
          ),
          isEmpty,
        );
        final reference = tester
            .widget<GroupPostScope>(find.byType(GroupPostScope))
            .reference;
        final refresh = groupRefreshRevisionProvider(
          GroupMetadataKey(reference: reference, access: key),
        );
        final withdrawn = find.byWidgetPredicate(
          (w) => w is PostDetailsItem<Post> && w.post?.id == 3,
        );
        final decoded = find
            .descendant(
              of: withdrawn,
              matching: find.byWidgetPredicate(
                (w) => w is ExtendedRawImage && w.image != null,
              ),
            )
            .hitTestable();
        // Mount the captured detail payload above the real grid. Its access
        // callback must expire even when the profile and rule text stay equal.
        Future<void> openMember() async {
          Navigator.of(tester.element(find.byType(PostGrid<Post>).first)).push(
            MaterialPageRoute<void>(
              builder: (_) => MixedPostDetailsPage(
                posts: route.posts,
                initialIndex: route.initialIndex,
                initialThumbnailUrl: null,
                scrollController: route.scrollController,
                disclaimer: null,
                entries: route.entries,
                entrySource: route.entrySource,
                fallbackConfig: route.config,
              ),
            ),
          );
          await tester.pumpAndSettle();
          for (var i = 0; i < 80 && decoded.evaluate().isEmpty; i++) {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 20)),
            );
            await tester.pump(const Duration(milliseconds: 60));
          }
          expect(decoded, findsWidgets);
          expect(
            requests.any((url) => url.path.endsWith('sample-3.jpg')),
            isTrue,
          );
        }

        await openMember();
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(grid.items.map((p) => p.id), _ids);
        await openMember();
        if (peerRefresh) {
          harness.container.read(refresh.notifier).advance();
        } else {
          harness.container.read(mandatory.notifier).state = true;
        }
        await tester.pump();
        expect(decoded, findsNothing);
        await tester.pumpAndSettle();
        expect(withdrawn.hitTestable(), findsNothing);
        expect(decoded, findsNothing);
        expect(
          harness.container.read(savedViewerPostVisibleProvider(entry)),
          isFalse,
        );
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(grant(key, entry.post), isEmpty);
        await filteredGrid(paused: peerRefresh);
        await tester.pumpWidget(const SizedBox.shrink());
        expect(grant(key, entry.post), isEmpty);
      },
    );
  }

  for (final engine in [BooruType.danbooru, BooruType.szurubooru]) {
    for (final embedded in [false, true]) {
      testWidgets(
        '$engine Pool repeated occurrence opens its own index without Heroes (embedded=$embedded)',
        (tester) async {
          final config = BooruConfig.fromJson({
            ...testProfile.toJson(),
            'booruId': engine.id,
            'booruIdHint': engine.id,
          });
          final repo = _Posts();
          int? opened;
          final harness = FollowingTopicHarness(
            profiles: [config],
            overrides: [
              danbooruPostRepoProvider.overrideWith((_, _) => repo),
              szurubooruPostRepoProvider.overrideWith((_, _) => repo),
              szurubooruPoolRepoProvider(config.auth)
                  .overrideWithValue(_SzuruRepository()),
              booruGroupCapabilityProvider.overrideWith(
                (ref, type) => switch (type) {
                  BooruType.danbooru => createDanbooruGroupCapability(ref),
                  BooruType.szurubooru => createSzurubooruGroupCapability(ref),
                  _ => null,
                },
              ),
              imageListingSettingsProvider.overrideWith(
                (ref) =>
                    Settings.defaultSettings.listing.copyWith(postsPerPage: 4),
              ),
            ],
          );
          addTearDown(harness.dispose);
          harness.container
              .read(selectedTestProfileProvider.notifier)
              .select(config);
          await harness.pump(
            tester,
            MediaQuery(
              data: const MediaQueryData(
                size: Size(800, 600),
                padding: EdgeInsets.only(top: 24),
                viewPadding: EdgeInsets.only(top: 24),
              ),
              child: Scaffold(
                body: ViewerNavigationScope(
                  open: (index, _) => opened = index,
                  child: engine == BooruType.danbooru
                      ? DanbooruInfinitePostIdList(
                          pool: DanbooruPool.empty().copyWith(
                            id: 1,
                            postIds: _ids,
                          ),
                        )
                      : SzurubooruPoolDetailContent(
                          pool: _szuruPool,
                          embedded: embedded,
                          storageId: 'occurrence',
                        ),
                ),
              ),
            ),
          );
          final grid = tester.widget<PostGrid<Post>>(
            find.byType(PostGrid<Post>),
          );
          for (var i = 0; i < 50 && grid.controller.items.length != 4; i++) {
            await tester.pump(const Duration(milliseconds: 100));
          }
          expect(grid.controller.items.map((p) => p.id), _ids);
          if (engine == BooruType.danbooru) {
            expect(grid.safeArea, isTrue);
            final view = find
                .descendant(
                  of: find.byType(PostGrid<Post>),
                  matching: find.byType(CustomScrollView),
                )
                .first;
            expect(tester.getTopLeft(view).dy, greaterThanOrEqualTo(24));
          }
          await tester.pump();
          final items = tester
              .widgetList<PostGridItem>(find.byType(PostGridItem))
              .toList();
          expect(items.map((item) => item.post.id), _ids);
          expect(items.every((item) => !item.useHero), isTrue);
          expect(
            find.descendant(
              of: find.byType(PostGridItem),
              matching: find.byType(Hero),
            ),
            findsNothing,
          );
          await tester.tap(find.byType(PostGridItem).at(2));
          expect(opened, 2);
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox.shrink());
        },
      );
    }
  }
}

class _CaptureRouter extends Fake implements GoRouter {
  DetailsRouteContext? opened;
  @override
  Future<T?> push<T extends Object?>(String location, {Object? extra}) async {
    opened = extra! as DetailsRouteContext;
    return null;
  }
}

class _Posts implements PostRepository<Post> {
  _Posts({this.blocked = false});
  final bool blocked;
  @override
  PostsOrError<Post> getPosts(
    String tags,
    int page, {
    int? limit,
    PostFetchOptions? options,
  }) => TaskEither.right(
    PostResult<Post>(
      posts: [
        for (final id in [1, 2, 3])
          if (!blocked)
            testPoolPost(id).post
          else
            TestPost(
              id: id,
              tags: id == 3 ? {'blocked'} : const {},
              thumbnailImageUrl: 'https://active.example/thumb-$id.jpg',
              sampleImageUrl: 'https://active.example/sample-$id.jpg',
              originalImageUrl: 'https://active.example/file-$id.jpg',
            ),
      ],
      total: null,
    ),
  );
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _SzuruRepository extends SzurubooruPoolRepository {
  _SzuruRepository()
    : super(szuru.SzurubooruClient(baseUrl: 'https://active.example'));
  @override
  Future<SzurubooruPool?> getPool(int id) async => _szuruPool;
}
