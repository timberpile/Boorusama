import 'dart:async';

import 'package:booru_clients/rule34video.dart' show Rule34VideoItem;
import 'package:boorusama/boorus/rule34video/posts.dart';
import 'package:boorusama/boorus/rule34video/rule34video.dart';
import 'package:booru_clients/nhentai.dart' show NhentaiAccountClient;
import 'package:boorusama/boorus/nhentai/favorites/account.dart';
import 'package:boorusama/boorus/nhentai/nhentai.dart';
import 'package:boorusama/boorus/pixiv/pixiv.dart';
import 'package:boorusama/boorus/pixiv/posts/post_codec.dart';
import 'package:boorusama/boorus/pixiv/works/work_mapper.dart';
import 'package:boorusama/core/bookmarks/src/pages/bookmark_page.dart';
import 'package:boorusama/core/bookmarks/src/types/bookmark.dart';
import 'package:boorusama/core/bookmarks/src/types/bookmark_group.dart';
import 'package:boorusama/core/bookmarks/src/types/bookmark_library_state.dart';
import 'package:boorusama/core/bookmarks/src/types/bookmark_view.dart';
import 'package:boorusama/core/bookmarks/src/types/bookmark_mirror_state.dart';
import 'package:boorusama/core/bookmarks/src/types/stored_group_snapshot.dart';
import 'package:boorusama/core/widgets/widgets.dart';

import 'package:booru_clients/pixiv.dart';
import 'package:boorusama/boorus/pixiv/client_provider.dart';
import 'package:boorusama/boorus/pixiv/favorites/favorite_state.dart';
import 'package:boorusama/core/content/content_access_provider.dart';
import 'package:dio/dio.dart';
import 'package:boorusama/boorus/pixiv/works/bookmark_actions.dart';
import 'package:boorusama/core/bookmarks/providers.dart';
import 'package:boorusama/core/bookmarks/src/types/content_group_bookmark.dart';
import 'package:boorusama/core/bookmarks/src/widgets/bookmark_group_picker.dart';
import 'package:boorusama/core/bookmarks/src/widgets/bookmark_group_name_dialog.dart';
import 'package:boorusama/core/boorus/booru/types.dart';
import 'package:boorusama/core/content/groups/group_capability.dart';
import 'package:boorusama/core/content/groups/group_source_provider.dart';
import 'package:boorusama/core/posts/pools/pool_grid_item.dart';
import 'package:boorusama/core/content/types.dart';
import 'package:boorusama/core/content/widgets/native_content_grid.dart';
import 'package:boorusama/core/configs/config/types.dart';
import 'package:boorusama/core/configs/config/providers.dart';
import 'package:boorusama/core/posts/favorites/src/data/providers.dart';
import 'package:boorusama/core/posts/favorites/providers.dart';
import 'package:boorusama/core/posts/favorites/types.dart';
import 'package:boorusama/core/configs/manage/widgets.dart';
import 'package:boorusama/core/developer_options/providers.dart';
import 'package:boorusama/core/navigation/destination_activity.dart';
import 'package:boorusama/core/posts/details/src/routes/details_route_context.dart';
import 'package:boorusama/core/posts/details/src/types/viewer_entry.dart';
import 'package:boorusama/core/posts/post/types.dart';
import 'package:boorusama/core/router.dart';
import 'package:boorusama/foundation/platform.dart';
import 'package:boorusama/core/selection/collection_selection_bar.dart';
import 'package:boorusama/core/widgets/multi_select_button.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:kurumi/material.dart';
import 'package:i18n/i18n.dart';
import 'package:oktoast/oktoast.dart';

import '../../../application/support/fake_image_dio.dart';
import '../../../application/support/app_flow_finders.dart';
import '../../../application/support/fake_booru_backend.dart';
import '../../../application/support/headless_app_harness.dart';
import '../../rule34video/account_actions_test.dart'
    show videoFavoriteSelectionFixture;
import 'work_bookmark_widget_fixture.dart';
import 'work_test_fixtures.dart';
import '../../../support/native_favorite_selection_capture.dart';

Widget timeline(
  WorkBookmarkWidgetFixture fixture, {
  ValueNotifier<int>? generation,
  Completer<NativeContentPage>? nextPage,
}) => Scaffold(
  body: DestinationPageActivity(
    child: ListenableBuilder(
      listenable: Listenable.merge([
        fixture.active,
        ?generation,
      ]),
      builder: (context, _) => NavigationActivity(
        active: fixture.active.value && NavigationActivity.of(context),
        selectionChromeActive:
            fixture.active.value &&
            NavigationActivity.selectionChromeOf(context),
        child: CurrentBooruConfigScope(
          config: fixture.access.config!,
          accessKey: fixture.access.key,
          requireAccess: true,
          child: NativeContentGrid(
            access: fixture.access,
            queryIdentity: generation?.value,
            fetchPage: (page) async => page > 1 && nextPage != null
                ? nextPage.future
                : NativeContentPage(
                    entries: [
                      GroupContentEntry(
                        summary: bookmarkData(fixture.access).summary,
                      ),
                      GroupContentEntry(
                        summary: bookmarkData(fixture.access, id: 220).summary,
                      ),
                      if (nextPage != null)
                        for (var i = 300; i < 340; i++)
                          GroupContentEntry(
                            summary: bookmarkData(
                              fixture.access,
                              id: i,
                            ).summary,
                          ),
                    ],
                    hasMore: nextPage != null,
                  ),
          ),
        ),
      ),
    ),
  ),
);

void main() {
  testWidgets(
    'signed-in Work selection exposes Favorites and retries unfinished intents',
    (
      tester,
    ) async {
      await loadNativeFavoriteSelectionCaptureFonts(tester);
      final access = _favoriteAccess();
      final server = _PixivFavoritesFixture()..holdsWrite = Completer<void>();
      final fixture = await mountWorkBookmarks(
        tester,
        narrow: true,
        sourceAccess: access,
        overrides: [
          ..._favoriteOverrides(access, server),
          automaticMediaLoadingEnabledProvider.overrideWithValue(false),
          deterministicImageDioOverride(),
          deterministicFaviconDioOverride(),
        ],
        homeBuilder: timeline,
      );
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.longPress(find.text('Work 120'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('native-favorite-selection')),
        findsOneWidget,
      );
      expect(find.byType(PixivSelectedWorksBookmarkButton), findsOneWidget);
      await tester.tap(find.text('Work 220'));
      await tester.pumpAndSettle();
      final favorite = find.byKey(const Key('native-favorite-selection'));
      await captureNativeFavoriteSelection(tester, 'pixiv-selected');
      final preview = find.byWidgetPredicate(
        (w) => w is Tooltip && w.message == 'Preview Work 120',
      );
      expect(find.bySemanticsLabel('Preview Work 120'), findsOneWidget);
      expect(tester.getSize(preview), const Size.square(48));
      expect(preview.hitTestable(), findsOneWidget);
      final tapPosition = tester.getCenter(favorite);
      await tester.tap(favorite);
      await tester.tapAt(tapPosition);
      await tester.pumpAndSettle();
      final dialog = find.byType(AlertDialog);
      expect(dialog, findsOneWidget);
      expect(find.textContaining('Favorite status unknown: 2'), findsOneWidget);
      expect(find.textContaining('2 Works'), findsOneWidget);
      expect(find.text('Unfavorite'), findsNothing);
      await captureNativeFavoriteSelection(tester, 'pixiv-work-private-choice');
      await tester.tap(find.text('Add Private Favorite'));
      await tester.pumpAndSettle();
      expect(server.writeIds, [120]);
      expect(find.byType(LinearProgressIndicator), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(dialog, findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Finishing'), findsOneWidget);
      await captureNativeFavoriteSelection(tester, 'pixiv-stopping');
      server.holdsWrite!.complete();
      await tester.pumpAndSettle();
      expect(server.writeIds, [120]);
      final cancelled = find.textContaining('Cancelled');
      expect(tester.getSemantics(cancelled), isSemantics(isLiveRegion: true));
      expect(
        tester.getSemantics(cancelled).label,
        contains('1 added privately'),
      );
      expect(tester.getSemantics(cancelled).label, contains('Resume 1'));
      expect(find.text('View Work #220'), findsOneWidget);
      expect(find.text('Retry (1)'), findsNothing);
      await captureNativeFavoriteSelection(tester, 'pixiv-cancelled');
      server.failId = 220;
      await tester.tap(find.text('Resume 1'));
      await tester.pumpAndSettle();
      expect(server.writeIds, [120, 220]);
      expect(find.text('View Work #220'), findsOneWidget);
      expect(find.textContaining('Remaining: 0'), findsNothing);
      expect(find.text('Check again'), findsNothing);
      await captureNativeFavoriteSelection(tester, 'pixiv-work-partial-retry');
      server.failId = null;
      await tester.tap(find.text('Retry (1)'));
      await tester.pumpAndSettle();
      expect(server.writeIds, [120, 220, 220]);
      expect(server.lookupIds, [120, 120, 220, 220, 220]);
      expect(server.visibility, {
        120: PixivBookmarkVisibility.private,
        220: PixivBookmarkVisibility.private,
      });
      final state = fixture.container.read(
        pixivFavoriteStateProvider(access.config!.id),
      );
      expect(
        state.entry(120).detail?.visibility,
        PixivBookmarkVisibility.private,
      );
      expect(
        state.entry(220).detail?.visibility,
        PixivBookmarkVisibility.private,
      );
      // After an uncertain attempt the existing account retry rechecks both
      // list scopes. Only the Private list receives either new Work.
      expect(state.listRevisions[PixivBookmarkVisibility.private], 2);
      expect(state.listRevisions[PixivBookmarkVisibility.public], 1);
      expect(find.bySemanticsLabel('Unfavorite (Private)'), findsOneWidget);
      expect(find.textContaining('Retry'), findsNothing);
      expect(dialog, findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  for (final size in [
    const Size(320, 480),
    const Size(390, 844),
    const Size(1024, 720),
  ]) {
    testWidgets('keyboard Private retry announces its result at $size', (
      tester,
    ) async {
      await loadNativeFavoriteSelectionCaptureFonts(tester, forLayout: true);
      final access = _favoriteAccess();
      final server = _PixivFavoritesFixture()..failId = 120;
      await mountWorkBookmarks(
        tester,
        narrow: size.width == 320,
        sourceAccess: access,
        overrides: [
          ..._favoriteOverrides(access, server),
          automaticMediaLoadingEnabledProvider.overrideWithValue(false),
          deterministicImageDioOverride(),
          deterministicFaviconDioOverride(),
        ],
        homeBuilder: timeline,
      );
      tester.view.physicalSize = size;
      await tester.pumpAndSettle();
      await tester.longPress(find.text('Work 120'));
      await tester.pumpAndSettle();
      final action = find.byKey(const Key('native-favorite-selection'));
      expect(
        tester.getSemantics(find.bySemanticsLabel('Favorite').first),
        isSemantics(isButton: true, hasTapAction: true),
      );
      final icon = find.descendant(of: action, matching: find.byType(Icon));
      bool focused() => Focus.of(tester.element(icon)).hasFocus;
      for (var i = 0; i < 18 && !focused(); i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
      }
      expect(focused(), isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.textContaining('Favorite status unknown: 1'), findsOneWidget);
      final label = size.width.toInt();
      await captureNativeFavoriteSelection(tester, 'private-choice-$label');
      final close = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.widgetWithText(TextButton, 'Close'),
      );
      expect(
        tester
            .getBottomLeft(find.textContaining('Favorite status unknown: 1'))
            .dy,
        lessThanOrEqualTo(tester.getTopLeft(close).dy),
      );

      Future<void> activate(String name) async {
        final text = find.text(name);
        for (
          var i = 0;
          i < 6 && !Focus.of(tester.element(text)).hasFocus;
          i++
        ) {
          await tester.sendKeyEvent(LogicalKeyboardKey.tab);
          await tester.pumpAndSettle();
        }
        expect(Focus.of(tester.element(text)).hasFocus, isTrue);
        expect(text.hitTestable(), findsOneWidget);
        if (name.startsWith('Retry')) {
          await captureNativeFavoriteSelection(tester, 'private-focus-$label');
        }
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
      }

      await activate('Add Private Favorite');
      expect(server.writeIds, [120]);
      expect(find.textContaining('Failed: 1'), findsOneWidget);
      await captureNativeFavoriteSelection(tester, 'private-retry-$label');
      server.failId = null;
      await activate('Retry (1)');
      expect(server.writeIds, [120, 120]);
      expect(server.visibility, {120: PixivBookmarkVisibility.private});
      expect(find.bySemanticsLabel('Unfavorite (Private)'), findsOneWidget);
      expect(find.textContaining('Retry'), findsNothing);
      expect(find.byType(AlertDialog), findsNothing);
      expect(focused(), isTrue);
      await captureNativeFavoriteSelection(tester, 'returned-$label');
      expect(find.byType(PixivSelectedWorksBookmarkButton), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  for (final requested in PixivBookmarkVisibility.values) {
    testWidgets(
      'Work selection only rechecks an add confirmed with the wrong visibility (${requested.name})',
      (tester) async {
        await loadNativeFavoriteSelectionCaptureFonts(tester, forLayout: true);
        final router = _RecordingRouter();
        addTearDown(router.dispose);
        final access = _favoriteAccess();
        final otherVisibility = requested == PixivBookmarkVisibility.private
            ? PixivBookmarkVisibility.public
            : PixivBookmarkVisibility.private;
        final server = _PixivFavoritesFixture()
          ..addedVisibility = otherVisibility
          ..visibility[220] = otherVisibility;
        final fixture = await mountWorkBookmarks(
          tester,
          narrow: requested == PixivBookmarkVisibility.private,
          sourceAccess: access,
          overrides: [
            routerProvider.overrideWithValue(router),
            ..._favoriteOverrides(access, server),
            automaticMediaLoadingEnabledProvider.overrideWithValue(false),
            deterministicImageDioOverride(),
            deterministicFaviconDioOverride(),
          ],
          homeBuilder: timeline,
        );
        final provider = pixivFavoriteStateProvider(access.config!.id);
        PixivBookmarkVisibility? observedVisibility(int id) =>
            fixture.container.read(provider).entry(id).detail?.visibility;

        await tester.longPress(find.text('Work 120'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Work 220'));
        await tester.pumpAndSettle();
        expect(find.byType(PixivSelectedWorksBookmarkButton), findsOneWidget);
        await tester.tap(find.byKey(const Key('native-favorite-selection')));
        await tester.pumpAndSettle();
        await tester.tap(
          find.text(
            requested == PixivBookmarkVisibility.private
                ? 'Add Private Favorite'
                : 'Add Public Favorite',
          ),
        );
        await tester.pumpAndSettle();

        final recheck = find.text('Check again');
        final requestedLabel = requested == PixivBookmarkVisibility.private
            ? 'Private'
            : 'Public';
        final warning = find.textContaining(
          'Work #120 is ${otherVisibility.name}. You chose $requestedLabel.',
        );
        expect(tester.getSemantics(warning), isSemantics(isLiveRegion: true));
        expect(
          find.textContaining('1 already ${otherVisibility.name}'),
          findsOneWidget,
        );
        expect(find.textContaining('Retry'), findsNothing);
        expect(recheck.hitTestable(), findsOneWidget);
        await captureNativeFavoriteSelection(
          tester,
          'mismatch-${requested.name}',
        );
        expect(observedVisibility(120), otherVisibility);
        expect(observedVisibility(220), otherVisibility);
        final write = server.mutations.single;
        expect(write.path, '/v2/illust/bookmark/add');
        expect(write.data, {'illust_id': 120, 'restrict': requested.name});

        server.lookupIds.clear();
        await tester.tap(recheck);
        await tester.pumpAndSettle();
        expect(warning, findsOneWidget);
        expect(recheck, findsOneWidget);
        expect(server.lookupIds, [120]);
        expect(server.mutations, [write]);
        expect(observedVisibility(120), otherVisibility);

        Future<void> reopen() async {
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const Key('native-favorite-selection')));
          await tester.pumpAndSettle();
        }

        await reopen();
        expect(warning, findsOneWidget);
        expect(recheck.hitTestable(), findsOneWidget);
        expect(find.textContaining('Retry'), findsNothing);
        await captureNativeFavoriteSelection(
          tester,
          'reopened-${requested.name}',
        );
        final inspect = find.text('View Work #120');
        await tester.ensureVisible(inspect);
        await tester.tap(inspect);
        await tester.pumpAndSettle();
        expect(router.opened.single.initialIndex, 0);
        await tester.tap(find.byKey(const Key('native-favorite-selection')));
        await tester.pumpAndSettle();
        expect(warning, findsOneWidget);
        server.visibility[120] = requested;
        server.lookupIds.clear();
        await tester.tap(recheck);
        await tester.pumpAndSettle();
        expect(
          find.textContaining('1 verified ${requested.name}'),
          findsOneWidget,
        );
        expect(recheck, findsNothing);
        expect(warning, findsNothing);
        expect(find.textContaining('1 Work'), findsOneWidget);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(
          find.bySemanticsLabel('Unfavorite (Public/Private)'),
          findsOneWidget,
        );
        expect(recheck, findsNothing);
        expect(warning, findsNothing);
        expect(server.lookupIds, [120]);
        expect(server.mutations, [write]);
        expect(observedVisibility(120), requested);
        expect(observedVisibility(220), otherVisibility);
        expect(server.visibility[220], otherVisibility);
      },
    );
  }

  for (final (width, other) in [
    (320, 'post'),
    (1024, 'post'),
    (320, 'post-video'),
    (320, 'post-both-video'),
    (320, 'post-visible-video'),
    (1024, 'post-video'),
    (390, 'post-video'),
    (390, 'post-retry-video'),
    (390, 'unavailable-video'),
    (390, 'mixed-video'),
    (320, 'gallery'),
    (1024, 'gallery'),
    (320, 'video'),
    (1024, 'video'),
  ]) {
    testWidgets(
      'saved Work and $other expose distinct Favorite choices at $width',
      (tester) async {
        await loadNativeFavoriteSelectionCaptureFonts(tester, forLayout: true);
        tester.platformDispatcher.textScaleFactorTestValue = width == 320
            ? 2
            : 1;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        // A saved entry may outlive the discovery settings that surfaced it.
        BooruConfig filtered(BooruConfig config) => BooruConfig.fromJson({
          ...config.toJson(),
          'ratingFilter': BooruConfigRatingFilter.hideExplicit.index,
        });
        final coverless = other == 'post' && width == 320;
        final access = _favoriteAccess();
        final pixiv = coverless ? filtered(access.config!) : access.config!;
        final unavailable = other == 'unavailable-video';
        final video = other.endsWith('video')
            ? videoFavoriteSelectionFixture(signedIn: !unavailable)
            : null;
        final generic = other.startsWith('post');
        if (other == 'gallery') {
          // nhentai needs the Android capability. Keep startup checks on host.
          const channel = MethodChannel(
            'flutter.baseflow.com/permissions/methods',
          );
          final messenger = tester.binding.defaultBinaryMessenger;
          messenger.setMockMethodCallHandler(
            channel,
            (call) async => call.method == 'checkPermissionStatus' ? 1 : null,
          );
          addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
        }
        final profile = video != null
            ? (width == 320 && other != 'post-visible-video'
                  ? filtered(video.profile)
                  : video.profile)
            : BooruConfig.fromJson({
                ...BooruConfig.empty.toJson(),
                'id': '22222222-2222-4222-8222-222222222222',
                'url': 'https://nhentai.net',
                'booruId': BooruType.nhentai.id,
                'booruIdHint': BooruType.nhentai.id,
                'apiKey': 'fixture-gallery-api-key',
              });
        final engines = {
          BooruType.pixiv: createPixiv(),
          if (other == 'gallery')
            BooruType.nhentai: createNhentai()
          else if (video != null)
            BooruType.rule34video: createRule34video(),
        };
        final backend = FakeBooruBackend(
          additionalBoorus: {
            for (final entry in engines.entries)
              entry.key: entry.value.parser.parse(),
          },
        );
        engines.forEach(backend.registry.register);
        final server = _PixivFavoritesFixture()
          ..addedVisibility = generic || unavailable || other == 'mixed-video'
              ? null
              : PixivBookmarkVisibility.public;
        final galleryRequests = <(String, String)>[];
        final dio = Dio()
          ..interceptors.add(
            InterceptorsWrapper(
              onRequest: (request, handler) {
                galleryRequests.add((request.method, request.uri.path));
                if (galleryRequests.length == 1) {
                  handler.reject(DioException(requestOptions: request));
                  return;
                }
                handler.resolve(
                  Response(
                    requestOptions: request,
                    statusCode: 200,
                    data: {'favorited': true},
                  ),
                );
              },
            ),
          );
        addTearDown(dio.close);
        final retryPosts = other == 'post-retry-video';
        final partial = other == 'post' && width == 1024;
        final removed = <int>[];
        final gate = Completer<void>();
        final reads = <List<int>>[];
        final group = BookmarkGroup(
          id: '00000000-0000-4000-8000-000000000033',
          name: 'Saved groups',
          bookmarkIds: {
            1,
            2,
            if (partial || generic && video != null) 3,
            if (retryPosts) 4,
          },
        );
        final time = DateTime.utc(2026, 12);
        final posts = <PostBookmark>[];
        final added = <int>[];
        for (final (index, item)
            in backend.posts
                .take(
                  !generic
                      ? 0
                      : partial || retryPosts
                      ? 2
                      : 1,
                )
                .indexed) {
          final post = item.copyWith(
            origin: PostOrigin.fromSource(
              booruType: BooruType.danbooru,
              booruId: BooruType.danbooru.id,
              source: backend.config.url,
            ),
          );
          posts.add(
            PostBookmark.fromSnapshot(
              id: index + 2,
              createdAt: time,
              updatedAt: time,
              snapshot: const StoredPostCodec().encode(
                post,
                dataCodec: const EmptyPostDataCodec('test'),
              ),
              post: post,
              postId: post.id,
            ),
          );
        }
        if (video != null) {
          final post = rule34VideoPostFromItem(
            const Rule34VideoItem(
              id: 42,
              detailPath: '/video/42/fixture/',
              title: 'Fixture video',
            ),
            profileId: profile.id,
          );
          posts.add(
            PostBookmark.fromSnapshot(
              id: posts.length + 2,
              createdAt: time,
              updatedAt: time,
              snapshot: const StoredPostCodec().encode(
                post,
                dataCodec: const Rule34VideoPostCodec(),
              ),
              post: post,
              postId: post.id,
            ),
          );
        }
        final summaries = [
          if (coverless)
            ContentGroupSummary(
              reference: pixivWorkReference(access, 120),
              title: 'Work 120',
            )
          else
            pixivWorkSummary(work(), access),
          if (other == 'gallery')
            ContentGroupSummary(
              title: 'Gallery 101',
              reference: const ContentReferenceCodec().parse(
                engine: BooruType.nhentai,
                site: Uri.parse(profile.url),
                kind: ContentKind.group,
                sourceKey: 'gallery:101',
              ),
            ),
        ];
        final saved = BookmarkLibraryState(
          bookmarks: posts,
          records: [
            ...posts,
            for (final (i, summary) in summaries.indexed)
              ContentGroupBookmark(
                id: i + 1,
                snapshot: StoredGroupSnapshot(summary: summary),
                createdAt: time,
                observedAt: time,
                sourceProfileHint: i == 0 ? pixiv.id : profile.id,
              ),
          ],
          groups: [group],
        );
        final harness = await HeadlessAppHarness.mount(
          tester,
          viewportSize: Size(width.toDouble(), width == 390 ? 844 : 800),
          booruBackend: backend,
          runtime: backend.createRuntime(
            platform: other == 'gallery'
                ? AppPlatform.android
                : AppPlatform.unknown,
            configs: [
              backend.config,
              pixiv,
              if (!generic || video != null) profile,
            ],
          ),
          additionalOverrides: [
            ..._favoriteOverrides(access, server),
            bookmarkProvider.overrideWith(() => _SavedWorks(saved)),
            if (generic) ...[
              favoriteRepoProvider(backend.config.auth).overrideWithValue(
                FavoriteRepositoryBuilder(
                  canFavorite: () => true,
                  isFavorited: (_) => retryPosts ? null : false,
                  requiresKnownStatus: retryPosts,
                  filter: retryPosts
                      ? (ids) async {
                          reads.add(ids);
                          return null;
                        }
                      : null,
                  add: (id) async {
                    added.add(id);
                    return AddFavoriteStatus.success;
                  },
                  remove: (id) async {
                    if (!retryPosts) return true;
                    removed.add(id);
                    if (removed.length == 1) await gate.future;
                    return removed.length != 2;
                  },
                ),
              ),
              booruLoginDetailsProvider(backend.config.auth).overrideWithValue(
                DefaultBooruLoginDetails(
                  login: 'fixture',
                  apiKey: 'fixture',
                  url: backend.config.url,
                ),
              ),
            ],
            if (video != null)
              ...video.overrides
            else if (!generic)
              nhentaiAccountClientProvider.overrideWith(
                (_, _) => NhentaiAccountClient(dio: dio),
              ),
          ],
        );
        await harness.pumpUntilFound(tester, postTile(101));
        Navigator.of(tester.element(postTile(101))).push<void>(
          MaterialPageRoute(
            builder: (_) => BookmarkPage(view: BookmarkView.group(group.id)),
          ),
        );
        final workCard = find.byWidgetPredicate(
          (w) => w is PoolGridItem && w.name == 'Work 120',
        );
        await harness.pumpUntilFound(tester, workCard);
        await tester.longPressAt(
          tester.getTopLeft(workCard) + const Offset(24, 24),
        );
        await harness.settle(tester);
        final heart = find.byKey(const Key('native-favorite-selection'));
        final icon = find.descendant(of: heart, matching: find.byType(Icon));
        final dialog = find.byType(AlertDialog);
        Finder button(String name) => find.descendant(
          of: dialog,
          matching: find.widgetWithText(TextButton, name),
        );
        Future<void> key(LogicalKeyboardKey key) async {
          await tester.sendKeyEvent(key);
          await harness.settle(tester);
        }

        Future<void> open() async {
          Focus.of(tester.element(icon)).requestFocus();
          await harness.settle(tester);
          await key(LogicalKeyboardKey.enter);
          expect(dialog, findsOneWidget);
        }

        Future<void> close() async {
          await key(LogicalKeyboardKey.escape);
          expect(dialog, findsNothing);
          expect(Focus.of(tester.element(icon)).hasFocus, isTrue);
        }

        Future<void> activate(String name) async {
          final text = find.descendant(of: dialog, matching: find.text(name));
          for (
            var i = 0;
            i < 10 && !Focus.of(tester.element(text)).hasFocus;
            i++
          ) {
            await key(LogicalKeyboardKey.tab);
          }
          expect(Focus.of(tester.element(text)).hasFocus, isTrue);
          expect(button(name).hitTestable(), findsOneWidget);
          await key(LogicalKeyboardKey.enter);
        }

        if (other == 'mixed-video') {
          await open();
          await activate('Add Private Favorite');
          expect(dialog, findsNothing);
          expect(find.bySemanticsLabel('Unfavorite (Private)'), findsOneWidget);
          server.lookupIds.clear();
          await tester.tap(
            find.byTooltip(appStrings(tester).select.select_all),
          );
          await harness.settle(tester);
          expect(find.bySemanticsLabel('Favorite'), findsOneWidget);
          await captureNativeFavoriteSelection(tester, 'mixed-private-video');
          await tester.tap(heart);
          await harness.settle(tester);
          expect(dialog, findsNothing);
          expect(video!.added(), isTrue);
          expect(find.bySemanticsLabel('Unfavorite (Private)'), findsOneWidget);
          expect(server.lookupIds, isEmpty);
          expect(server.writeIds, [120]);
          expect(server.visibility[120], PixivBookmarkVisibility.private);
          await captureNativeFavoriteSelection(
            tester,
            'mixed-private-video-added',
          );
          return;
        }
        if (unavailable) {
          await tester.tap(
            find.byTooltip(appStrings(tester).select.select_all),
          );
          await harness.settle(tester);
          expect(heart, findsNothing);
          expect(video!.requests, isEmpty);
          expect(server.mutations, isEmpty);
          await captureNativeFavoriteSelection(tester, 'unavailable-video');
          return;
        }
        if (generic) {
          await tester.tap(
            find.byTooltip(appStrings(tester).select.select_all),
          );
          await harness.settle(tester);
          final withWork =
              video == null || other != 'post-video' || width != 320;
          if (!withWork) {
            await tester.tapAt(
              tester.getTopLeft(workCard) + const Offset(24, 24),
            );
            await harness.settle(tester);
          }
          expect(heart, findsOneWidget);
          if (partial) {
            expect(find.bySemanticsLabel('Favorite 2 Posts'), findsOneWidget);
            final notifier = ProviderScope.containerOf(
              tester.element(heart),
              listen: false,
            ).read(favoritesProvider(backend.config.auth).notifier);
            notifier.observeFavorites({
              backend.posts[1].id: true,
            }, notifier.beginRead());
            await harness.settle(tester);
          }

          if (retryPosts) {
            final container = ProviderScope.containerOf(
              tester.element(heart),
              listen: false,
            );
            final auth = backend.config.auth;
            final state = container.read(favoritesProvider(auth).notifier);
            expect(reads, isNotEmpty);
            final failedReadCount = reads.length;
            final disabled = find.byWidgetPredicate(
              (w) =>
                  w is MultiSelectButton &&
                  w.icon is Icon &&
                  (w.icon as Icon).icon == Icons.favorite_border &&
                  w.key != const Key('native-favorite-selection'),
            );
            expect(
              tester.widget<MultiSelectButton>(disabled).onPressed,
              isNull,
            );
            expect(added, isEmpty);
            expect(removed, isEmpty);
            await captureNativeFavoriteSelection(tester, 'round3-0-unknown');
            state.observeFavorites({101: true, 102: true}, state.beginRead());
            await harness.settle(tester);
            final remove = find.bySemanticsLabel('Unfavorite 2 Posts');
            await captureNativeFavoriteSelection(tester, 'round3-1-before');
            expect(remove.hitTestable(), findsOneWidget);
            await tester.tap(remove);
            await harness.settle(tester);
            expect(removed, hasLength(1));
            expect(video!.requests, isEmpty);
            expect(server.mutations, isEmpty);
            gate.complete();
            await harness.settle(tester);
            expect(removed, unorderedEquals([101, 102]));
            expect(find.textContaining('1 of 2 updated.'), findsOneWidget);
            expect(find.text('Favorites updated'), findsNothing);
            final outstanding = removed.last;
            await captureNativeFavoriteSelection(tester, 'round3-2-partial');
            expect(
              container.read(favoriteStatusProvider((auth, removed.first))),
              isFalse,
            );
            expect(
              container.read(favoriteStatusProvider((auth, outstanding))),
              isTrue,
            );
            dismissAllToast();
            await harness.settle(tester);
            final retry = find.bySemanticsLabel('Unfavorite Post');
            expect(retry.hitTestable(), findsOneWidget);
            await captureNativeFavoriteSelection(tester, 'round3-3-retry');
            await tester.tap(retry);
            await harness.pumpUntilFound(
              tester,
              find.text('Favorites updated'),
            );
            await tester.pump(const Duration(milliseconds: 220));
            expect(removed, [removed.first, outstanding, outstanding]);
            expect(reads, hasLength(failedReadCount));
            await captureNativeFavoriteSelection(tester, 'round3-4-complete');
            expect(added, isEmpty);
            expect(find.text('Favorites updated'), findsOneWidget);
            expect(find.bySemanticsLabel('Favorite 2 Posts'), findsOneWidget);
            expect(server.mutations, isEmpty);
            expect(video.requests, isEmpty);
            expect(heart, findsOneWidget);
            dismissAllToast();
            await harness.settle(tester);
            return;
          }
          final direct = find.byWidgetPredicate(
            (w) =>
                w is MultiSelectButton &&
                w.icon is Icon &&
                (w.icon as Icon).icon == Icons.favorite_border &&
                w.key != const Key('native-favorite-selection'),
          );
          await captureNativeFavoriteSelection(tester, '$other-work-$width');
          expect(direct, findsOneWidget);
          expect(
            tester.widget<MultiSelectButton>(direct).name,
            'Favorite Post',
          );
          final nativeLabel = video == null
              ? 'Favorite Work'
              : withWork
              ? 'Favorite (2)'
              : 'Favorite Video';
          expect(tester.widget<MultiSelectButton>(heart).name, nativeLabel);
          expect(find.bySemanticsLabel('Favorite Post'), findsOneWidget);
          expect(find.bySemanticsLabel(nativeLabel), findsOneWidget);
          await tester.tap(direct);
          await harness.settle(tester);
          expect(added, [101]);
          expect(server.mutations, isEmpty);
          if (video != null) expect(video.requests, isEmpty);
          expect(
            find.bySemanticsLabel(
              partial ? 'Unfavorite 2 Posts' : 'Unfavorite Post',
            ),
            findsOneWidget,
          );
          if (!withWork) {
            await tester.tap(heart);
            await harness.settle(tester);
            expect(dialog, findsNothing);
            expect(video.added(), isTrue);
            expect(server.mutations, isEmpty);
            expect(find.bySemanticsLabel('Unfavorite Video'), findsOneWidget);
            return;
          }
          await open();
          expect(find.textContaining('No Favorites access'), findsNothing);
          if (video != null) {
            expect(
              find.text(
                '1 Work · 1 video\nFavorite status unknown: 2',
              ),
              findsOneWidget,
            );
            await captureNativeFavoriteSelection(
              tester,
              'post-video-dialog-$width',
            );
            await activate(
              'Favorite (Pixiv Private) (1 Work · 1 video)',
            );
            expect(video.added(), isTrue);
          } else {
            await activate('Add Private Favorite');
          }
          expect(server.writeIds, [120]);
          expect(added, [101]);
          expect(dialog, findsNothing);
          expect(
            Focus.of(
              tester.element(
                find.descendant(of: heart, matching: find.byType(Text)),
              ),
            ).hasFocus,
            isTrue,
          );
          await captureNativeFavoriteSelection(tester, '$other-updated-$width');
          if (video != null) {
            const scope = 'Unfavorite (1\u00a0Work · 1\u00a0video) (Private)';
            expect(tester.widget<MultiSelectButton>(heart).name, scope);
            expect(find.bySemanticsLabel(scope).hitTestable(), findsOneWidget);
            final caption = tester.renderObject<RenderParagraph>(
              find.descendant(of: heart, matching: find.byType(Text)),
            );
            expect(caption.didExceedMaxLines, isFalse);
            // Account for FittedBox shrinkage, not just the paragraph layout.
            final size = caption.textScaler.scale(
              caption.text.style!.fontSize!,
            );
            final paintedSize =
                (caption.localToGlobal(Offset(0, size)) -
                        caption.localToGlobal(Offset.zero))
                    .distance;
            expect(
              paintedSize,
              greaterThanOrEqualTo(width == 320 ? 11.0 : 9.9),
            );
            final heading = appStrings(tester).select.items_selected(n: 3);
            expect(
              tester.getSemantics(find.text(heading)).label,
              contains(heading),
            );
            if (width == 320) {
              expect(find.text('Download'), findsNothing);
              await tester.tap(find.byIcon(Icons.more_horiz));
              await harness.settle(tester);
              if (other == 'post-visible-video') {
                expect(find.text('Download').hitTestable(), findsOneWidget);
              } else {
                expect(find.text('Download'), findsNothing);
              }
              await captureNativeFavoriteSelection(
                tester,
                'overflow-$other-$width',
              );
              await tester.tapAt(const Offset(12, 72));
              await harness.settle(tester);
              expect(find.text('Download'), findsNothing);
            }
            server.removable.add(120);
            await tester.tap(heart);
            await harness.settle(tester);
            expect(dialog, findsNothing);
            expect(server.deleteIds, [120]);
            expect(video.added(), isFalse);
            expect(
              video.requests.where((r) => r.method == 'POST'),
              hasLength(2),
            );
            expect(added, [101]);
            expect(find.bySemanticsLabel('Unfavorite Post'), findsOneWidget);
          }
          return;
        }
        await open();
        await activate('Add Private Favorite');
        final mismatch = find.textContaining(
          'Work #120 is public. You chose Private.',
        );
        expect(mismatch, findsOneWidget);
        await close();
        await open();
        expect(mismatch, findsOneWidget);
        await activate('Unfavorite');
        expect(server.mutations.map((request) => request.path), [
          '/v2/illust/bookmark/add',
          '/v1/illust/bookmark/delete',
        ]);
        await close();
        await open();
        final unknown = find.textContaining(
          'Visibility unknown for Work #120. You chose Private.',
        );
        expect(tester.getSemantics(unknown), isSemantics(isLiveRegion: true));
        expect(button('View Work #120'), findsOneWidget);
        expect(button('Unfavorite'), findsOneWidget);
        expect(button('Check again'), findsOneWidget);
        if (video == null) {
          await captureNativeFavoriteSelection(
            tester,
            'rejected-removal-$width',
          );
        }
        List<String> addChoices() => [
          for (final label in const [
            'Favorite',
            'Add Public Favorite',
            'Add Private Favorite',
            'Favorite (Pixiv Public)',
            'Favorite (Pixiv Private)',
          ])
            if (button(label).evaluate().isNotEmpty) label,
        ];
        final singleChoices = addChoices();
        server.lookupIds.clear();
        server.failLookup = true;
        await activate('Check again');
        expect(unknown, findsOneWidget);
        expect(server.lookupIds, [120]);
        expect(server.mutations, hasLength(2));
        server.failLookup = false;
        await close();

        await tester.tap(find.byTooltip(appStrings(tester).select.select_all));
        await harness.settle(tester);
        await open();
        expect(
          find.textContaining(video == null ? '1 Gallery' : '1 video'),
          findsOneWidget,
        );
        expect(unknown, findsOneWidget);
        await captureNativeFavoriteSelection(tester, 'warning-$other-$width');
        final scoped = video == null ? 'Favorite Gallery' : 'Favorite Video';
        expect(button('Unfavorite Both'), findsNothing);
        for (final name in [
          scoped,
          'Check Work Visibility',
        ]) {
          expect(button(name).hitTestable(), findsOneWidget);
          expect(tester.getSemantics(button(name)).label, name);
        }
        expect(
          [singleChoices, addChoices()],
          [<String>[], <String>[]],
        );
        server.lookupIds.clear();
        await activate(scoped);
        if (video == null) {
          expect(galleryRequests, [('POST', '/api/v2/galleries/101/favorite')]);
          const retry = 'Retry (1 Gallery)';
          expect(tester.getSemantics(button(retry)).label, retry);
          expect(tester.getSemantics(unknown).label, contains(retry));
          await captureNativeFavoriteSelection(tester, 'gallery-retry-$width');
          await activate(retry);
          expect(galleryRequests.last, galleryRequests.first);
          expect(find.textContaining('1 now favorited'), findsOneWidget);
        } else {
          expect(video.requests.map((request) => request.method), [
            'GET',
            'GET',
            'POST',
          ]);
          expect(video.added(), isTrue);
          expect(find.textContaining('1 added'), findsOneWidget);
        }
        expect(server.lookupIds, isEmpty);
        expect(server.mutations, hasLength(2));
        await activate('Check Work Visibility');
        expect(mismatch, findsOneWidget);
        expect(server.lookupIds, [120]);
        expect(server.mutations, hasLength(2));
        if (video == null) {
          expect(galleryRequests, hasLength(2));
        } else {
          expect(video.requests, hasLength(3));
        }
        await close();
      },
    );
  }

  for (final (cancel, alreadyAbsent) in [
    (true, false),
    (false, false),
    (false, true),
  ]) {
    final recovery = cancel ? 'Resume Removal (1)' : 'Retry Removal (1)';
    final scenario = alreadyAbsent
        ? 'clears Retry on confirmed absence'
        : 'keeps $recovery separate from Check again';
    testWidgets('warned Work removal $scenario', (
      tester,
    ) async {
      await loadNativeFavoriteSelectionCaptureFonts(tester, forLayout: true);
      final access = _favoriteAccess();
      final server = _PixivFavoritesFixture()
        ..addedVisibility = PixivBookmarkVisibility.public
        ..visibility[120] = PixivBookmarkVisibility.private;
      await mountWorkBookmarks(
        tester,
        narrow: true,
        sourceAccess: access,
        overrides: [
          ..._favoriteOverrides(access, server),
          automaticMediaLoadingEnabledProvider.overrideWithValue(false),
          deterministicImageDioOverride(),
          deterministicFaviconDioOverride(),
        ],
        homeBuilder: timeline,
      );
      Future<void> tap(Finder finder) async {
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      final heart = find.byKey(const Key('native-favorite-selection'));
      final warning = find.textContaining(
        'Work #220 is public. You chose Private.',
      );
      await tester.longPress(find.text('Work 120'));
      await tester.pumpAndSettle();
      await tap(find.text('Work 220'));
      await tap(heart);
      await tap(find.text('Add Private Favorite'));
      expect(server.writeIds, [220]);
      expect(warning, findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      await tap(heart);
      expect(warning, findsOneWidget);
      server.removable.add(120);
      if (cancel) server.holdsWrite = Completer<void>();
      await tap(find.widgetWithText(TextButton, 'Unfavorite'));
      if (cancel) {
        expect(server.deleteIds, [120]);
        await tap(find.text('Cancel'));
        server.holdsWrite!.complete();
        await tester.pumpAndSettle();
      }
      final attempts = [120, if (!cancel) 220];
      expect(server.deleteIds, attempts);
      expect(find.textContaining('1 removed'), findsOneWidget);
      expect(find.text(recovery), findsOneWidget);
      expect(find.text('View Work #220'), findsOneWidget);
      expect(find.textContaining('You chose Private.'), findsOneWidget);
      await captureNativeFavoriteSelection(
        tester,
        'removal-${cancel
            ? 'resume'
            : alreadyAbsent
            ? 'uncertain'
            : 'retry'}',
      );
      if (alreadyAbsent) {
        server.failLookup = true;
        server.lookupIds.clear();
        await tap(find.text('Check again'));
        expect(server.lookupIds, [220]);
        expect(server.deleteIds, attempts);
        expect(find.text(recovery), findsOneWidget);
        expect(find.textContaining('You chose Private.'), findsOneWidget);
        server.failLookup = false;
        server.visibility.remove(220);
      }
      server.lookupIds.clear();
      await tap(find.text('Check again'));
      expect(server.lookupIds, [220]);
      expect(server.deleteIds, attempts);
      if (alreadyAbsent) {
        expect(find.textContaining('1 no longer favorited'), findsOneWidget);
        expect(find.text('Check again'), findsNothing);
        expect(find.text(recovery), findsNothing);
        expect(find.text('Resume 1'), findsNothing);
        expect(server.writeIds, [220]);
        return;
      }
      expect(warning, findsOneWidget);
      expect(find.text(recovery), findsOneWidget);
      server.removable.add(220);
      server.lookupIds.clear();
      await tap(find.text(recovery));
      expect(server.lookupIds, [220, 220]);
      expect(server.deleteIds, [...attempts, 220]);
      expect(server.writeIds, [220]);
      expect(server.visibility, isEmpty);
      expect(find.textContaining('2 removed'), findsOneWidget);
      expect(find.text('Check again'), findsNothing);
      expect(find.text(recovery), findsNothing);
    });
  }

  testWidgets(
    'unknown warned Work blocks fresh bulk removal but not single recovery',
    (tester) async {
      await loadNativeFavoriteSelectionCaptureFonts(tester, forLayout: true);
      final access = _favoriteAccess();
      final server = _PixivFavoritesFixture()
        ..addedVisibility = PixivBookmarkVisibility.public
        ..visibility[120] = PixivBookmarkVisibility.private;
      await mountWorkBookmarks(
        tester,
        sourceAccess: access,
        overrides: [
          ..._favoriteOverrides(access, server),
          automaticMediaLoadingEnabledProvider.overrideWithValue(false),
          deterministicImageDioOverride(),
          deterministicFaviconDioOverride(),
        ],
        homeBuilder: timeline,
      );
      Future<void> tap(Finder finder) async {
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      Future<void> close() async {
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
      }

      final first = find.text('Work 120');
      final heart = find.byKey(const Key('native-favorite-selection'));
      final remove = find.widgetWithText(TextButton, 'Unfavorite');
      await tester.longPress(first);
      await tester.pumpAndSettle();
      await tap(find.text('Work 220'));
      await tap(heart);
      await tap(find.text('Add Private Favorite'));
      expect(server.writeIds, [220]);
      await close();
      await tap(first);
      await tap(heart);
      await tap(remove);
      expect(server.deleteIds, [220]);
      await close();
      server.removable.addAll([120, 220]);
      await tap(first);
      await tap(heart);
      expect(
        find.textContaining('Visibility unknown for Work #220'),
        findsOneWidget,
      );
      expect(remove, findsNothing);
      expect(find.text('Check again'), findsOneWidget);
      await captureNativeFavoriteSelection(tester, 'unknown-bulk');
      await close();
      await tap(first);
      await tap(heart);
      await tap(remove);
      expect(server.deleteIds, [220, 220]);
      expect(server.visibility, {120: PixivBookmarkVisibility.private});
    },
  );

  testWidgets('failed writes and visibility checks use disjoint targets', (
    tester,
  ) async {
    await loadNativeFavoriteSelectionCaptureFonts(tester, forLayout: true);
    final access = _favoriteAccess();
    final server = _PixivFavoritesFixture()
      ..addedVisibility = PixivBookmarkVisibility.public
      ..failId = 220;
    await mountWorkBookmarks(
      tester,
      narrow: true,
      sourceAccess: access,
      overrides: [
        ..._favoriteOverrides(access, server),
        automaticMediaLoadingEnabledProvider.overrideWithValue(false),
        deterministicImageDioOverride(),
        deterministicFaviconDioOverride(),
      ],
      homeBuilder: timeline,
    );
    await tester.longPress(find.text('Work 120'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Work 220'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('native-favorite-selection')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add Private Favorite'));
    await tester.pumpAndSettle();
    final warning = find.textContaining(
      'Work #120 is public. You chose Private.',
    );
    final retry = find.text('Retry (1)');
    final check = find.text('Check again');
    expect(warning, findsOneWidget);
    expect(retry.hitTestable(), findsOneWidget);
    expect(
      find.textContaining(RegExp(r'Failed: 1 · Work\s#220')),
      findsOneWidget,
    );
    expect(check.hitTestable(), findsOneWidget);
    await captureNativeFavoriteSelection(tester, 'pixiv-mixed-recovery');
    server
      ..failId = null
      ..addedVisibility = null;
    server.lookupIds.clear();
    await tester.tap(retry);
    await tester.pumpAndSettle();
    expect(server.writeIds, [120, 220, 220]);
    expect(server.lookupIds, isNot(contains(120)));
    expect(warning, findsOneWidget);
    expect(retry, findsNothing);
    expect(find.textContaining('1 added privately'), findsOneWidget);
    server.lookupIds.clear();
    await tester.tap(check);
    await tester.pumpAndSettle();
    expect(server.writeIds, [120, 220, 220]);
    expect(server.lookupIds, [120]);
    expect(server.visibility, {
      120: PixivBookmarkVisibility.public,
      220: PixivBookmarkVisibility.private,
    });
    expect(warning, findsOneWidget);
    expect(retry, findsNothing);
  });

  testWidgets('a visibility check never recreates a missing Favorite', (
    tester,
  ) async {
    await loadNativeFavoriteSelectionCaptureFonts(tester, forLayout: true);
    final access = _favoriteAccess();
    final server = _PixivFavoritesFixture()..omitVisibility = true;
    final fixture = await mountWorkBookmarks(
      tester,
      narrow: true,
      sourceAccess: access,
      overrides: [
        ..._favoriteOverrides(access, server),
        automaticMediaLoadingEnabledProvider.overrideWithValue(false),
        deterministicImageDioOverride(),
        deterministicFaviconDioOverride(),
      ],
      homeBuilder: timeline,
    );
    await tester.longPress(find.text('Work 120'));
    await tester.pumpAndSettle();
    final favorite = find.byKey(const Key('native-favorite-selection'));
    await tester.tap(favorite);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add Private Favorite'));
    await tester.pumpAndSettle();
    final warning = find.textContaining(
      'Visibility unknown for Work #120. You chose Private.',
    );
    expect(warning, findsOneWidget);
    expect(find.textContaining('Retry'), findsNothing);
    await captureNativeFavoriteSelection(tester, 'pixiv-unknown-visibility');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await tester.tap(favorite);
    await tester.pumpAndSettle();
    expect(warning, findsOneWidget);
    server.visibility.clear();
    server.lookupIds.clear();
    await tester.tap(find.text('Check again'));
    await tester.pumpAndSettle();
    expect(server.lookupIds, [120]);
    expect(server.writeIds, [120]);
    expect(find.textContaining('1 no longer favorited'), findsOneWidget);
    expect(find.text('Check again'), findsNothing);
    expect(
      fixture.container
          .read(pixivFavoriteStateProvider(access.config!.id))
          .entry(120)
          .detail
          ?.isBookmarked,
      isFalse,
    );
  });

  for (final pending in [false, true]) {
    testWidgets(
      'account change redacts a visibility warning, pending=$pending',
      (
        tester,
      ) async {
        await loadNativeFavoriteSelectionCaptureFonts(tester, forLayout: true);
        final access = _favoriteAccess();
        final server = _PixivFavoritesFixture()
          ..addedVisibility = PixivBookmarkVisibility.public;
        final fixture = await mountWorkBookmarks(
          tester,
          narrow: true,
          sourceAccess: access,
          overrides: [
            ..._favoriteOverrides(access, server),
            automaticMediaLoadingEnabledProvider.overrideWithValue(false),
            deterministicImageDioOverride(),
            deterministicFaviconDioOverride(),
          ],
          homeBuilder: timeline,
        );
        await tester.longPress(find.text('Work 120'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('native-favorite-selection')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Add Private Favorite'));
        await tester.pumpAndSettle();
        expect(find.textContaining('Work #120 is public'), findsOneWidget);
        server.lookupIds.clear();
        if (pending) {
          server.holdsRead = Completer<void>();
          await tester.tap(find.text('Check again'));
          await tester.pumpAndSettle();
          expect(server.lookupIds, [120]);
        }
        fixture.container.read(fixture.current.notifier).state = null;
        await tester.pumpAndSettle();
        void expectRedacted() {
          final sensitive = RegExp(
            '120|private|public|failed|skipped|added|removed|visibility',
            caseSensitive: false,
          );
          final dialog = find.byType(AlertDialog);
          expect(
            find.descendant(
              of: dialog,
              matching: find.textContaining(sensitive),
            ),
            findsNothing,
          );
          expect(find.bySemanticsLabel(sensitive), findsNothing);
          final stale = tester.getSemantics(
            find.textContaining('Select the items again'),
          );
          expect(stale, isSemantics(isLiveRegion: true));
          expect(find.byType(TextButton).hitTestable(), findsOneWidget);
          expect(find.text('Close').hitTestable(), findsOneWidget);
        }

        expectRedacted();
        server.holdsRead?.complete();
        await tester.pumpAndSettle();
        expectRedacted();
        expect(server.lookupIds, [if (pending) 120]);
        expect(server.writeIds, [120]);
        expect(server.deleteIds, isEmpty);
        await captureNativeFavoriteSelection(tester, 'redacted-$pending');
        await tester.tap(find.text('Close'));
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsNothing);
      },
    );
  }

  testWidgets(
    'revoked Work access during preflight blocks the submitted intent',
    (
      tester,
    ) async {
      final access = _favoriteAccess();
      await loadNativeFavoriteSelectionCaptureFonts(tester);
      final server = _PixivFavoritesFixture()..holdsRead = Completer<void>();
      final fixture = await mountWorkBookmarks(
        tester,
        sourceAccess: access,
        overrides: [
          ..._favoriteOverrides(access, server),
          automaticMediaLoadingEnabledProvider.overrideWithValue(false),
          deterministicImageDioOverride(),
          deterministicFaviconDioOverride(),
        ],
        homeBuilder: timeline,
      );
      await tester.longPress(find.text('Work 120'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('native-favorite-selection')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add Public Favorite'));
      await tester.pumpAndSettle();
      expect(server.lookupIds, [120]);
      fixture.container.read(fixture.current.notifier).state = null;
      await tester.pumpAndSettle();
      server.holdsRead!.complete();
      await tester.pumpAndSettle();
      expect(server.writeIds, isEmpty);
      expect(
        find.textContaining('selection or account changed'),
        findsOneWidget,
      );
      final stale = tester.getSemantics(
        find.textContaining('Select the items again'),
      );
      expect(stale, isSemantics(isLiveRegion: true));
      expect(
        stale.label,
        'The selection or account changed. Select the items again.',
      );
      expect(find.textContaining('Retry'), findsNothing);
      await captureNativeFavoriteSelection(tester, 'pixiv-stale');
    },
  );

  for (final revoke in [true, false]) {
    testWidgets(
      'direct removal stops at a changed ${revoke ? 'account' : 'selection'}',
      (tester) async {
        final access = _favoriteAccess();
        final server = _PixivFavoritesFixture();
        final fixture = await mountWorkBookmarks(
          tester,
          sourceAccess: access,
          overrides: [
            ..._favoriteOverrides(access, server),
            automaticMediaLoadingEnabledProvider.overrideWithValue(false),
            deterministicImageDioOverride(),
            deterministicFaviconDioOverride(),
          ],
          homeBuilder: timeline,
        );
        await tester.longPress(find.text('Work 120'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Work 220'));
        await tester.pumpAndSettle();
        final heart = find.byKey(const Key('native-favorite-selection'));
        await tester.tap(heart);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Add Private Favorite'));
        await tester.pumpAndSettle();
        expect(server.writeIds, [120, 220]);
        server.lookupIds.clear();
        server.holdsRead = Completer<void>();
        server.removable.addAll([120, 220]);
        final remove = tester.widget<MultiSelectButton>(heart);
        expect(remove.name, 'Unfavorite (Private)');
        await tester.tap(heart);
        await tester.pumpAndSettle();
        expect(tester.widget<MultiSelectButton>(heart).onPressed, isNull);
        remove.onPressed!();
        await tester.pumpAndSettle();
        expect(server.lookupIds, [120]);
        expect(find.byType(AlertDialog), findsNothing);
        expect(find.byType(LinearProgressIndicator), findsNothing);
        if (revoke) {
          fixture.container.read(fixture.current.notifier).state = null;
        } else {
          await tester.tap(find.text('Work 220'));
        }
        await tester.pumpAndSettle();
        expect(server.lastRead!.cancelToken!.isCancelled, isTrue);
        server.holdsRead!.complete();
        await tester.pumpAndSettle();
        expect(server.lookupIds, [120]);
        expect(server.deleteIds, isEmpty);
        expect(find.byType(AlertDialog), findsNothing);
        if (!revoke) expect(find.text('1 item selected'), findsOneWidget);
      },
    );
  }

  testWidgets('a stalled Favorite read expires and the same intent can retry', (
    tester,
  ) async {
    final access = _favoriteAccess();
    final pendingRead = Completer<void>();
    final server = _PixivFavoritesFixture()..holdsRead = pendingRead;
    final fixture = await mountWorkBookmarks(
      tester,
      sourceAccess: access,
      overrides: [
        ..._favoriteOverrides(access, server),
        automaticMediaLoadingEnabledProvider.overrideWithValue(false),
        deterministicImageDioOverride(),
        deterministicFaviconDioOverride(),
      ],
      homeBuilder: timeline,
    );
    await tester.longPress(find.text('Work 120'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('native-favorite-selection')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add Private Favorite'));
    await tester.pumpAndSettle();
    expect(server.lookupIds, [120]);
    await tester.pump(const Duration(seconds: 45));
    await tester.pumpAndSettle();
    expect(find.textContaining('Failed: 1'), findsOneWidget);
    expect(server.writeIds, isEmpty);
    final state = fixture.container.read(
      pixivFavoriteStateProvider(access.config!.id),
    );
    expect(state.entry(120).checkingStatus, isFalse);
    server.holdsRead = null;
    pendingRead.complete();
    await tester.tap(find.text('Retry (1)'));
    await tester.pumpAndSettle();
    expect(server.writeIds, [120]);
    expect(server.visibility[120], PixivBookmarkVisibility.private);
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.bySemanticsLabel('Unfavorite (Private)'), findsOneWidget);
  });

  testWidgets(
    'saved Pixiv Work and Page rows coalesce while retaining privacy',
    (
      tester,
    ) async {
      final access = _favoriteAccess();
      await loadNativeFavoriteSelectionCaptureFonts(tester, forLayout: true);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final config = access.config!;
      final server = _PixivFavoritesFixture()
        ..visibility[220] = PixivBookmarkVisibility.public;
      final components = createPixiv();
      final backend = FakeBooruBackend(
        additionalBoorus: {BooruType.pixiv: components.parser.parse()},
      )..registry.register(BooruType.pixiv, components);

      final time = DateTime.utc(2026, 12);
      final posts = [
        for (final (index, post) in pixivWorkPagePosts(
          work(),
          access,
        ).take(2).indexed)
          PostBookmark.fromSnapshot(
            id: index + 1,
            createdAt: time,
            updatedAt: time,
            snapshot: const StoredPostCodec().encode(
              post,
              dataCodec: const PixivPostCodec(),
            ),
            post: post,
            postId: post.id,
          ),
      ];
      final records = <Bookmark>[
        ...posts,
        for (final (recordId, workId, hint) in [
          (3, 120, config.id),
          (4, 220, null),
        ])
          ContentGroupBookmark(
            id: recordId,
            snapshot: StoredGroupSnapshot(
              summary: pixivWorkSummary(work(id: workId), access),
            ),
            createdAt: time,
            observedAt: time,
            sourceProfileHint: hint,
          ),
      ];
      final group = BookmarkGroup(
        id: '00000000-0000-4000-8000-000000000033',
        name: 'Saved fixture Works',
        bookmarkIds: const {1, 2, 3, 4},
      );
      final library = BookmarkLibraryState(
        bookmarks: posts,
        records: records,
        groups: [group],
      );
      final saved = _SavedWorks(library);
      final harness = await HeadlessAppHarness.mount(
        tester,
        viewportSize: const Size(320, 800),
        booruBackend: backend,
        runtime: backend.createRuntime(configs: [backend.config, config]),
        additionalOverrides: [
          ..._favoriteOverrides(access, server),
          bookmarkProvider.overrideWith(() => saved),
        ],
      );
      await harness.pumpUntilFound(tester, postTile(101));
      Navigator.of(tester.element(postTile(101))).push<void>(
        MaterialPageRoute(
          builder: (_) => BookmarkPage(view: BookmarkView.group(group.id)),
        ),
      );
      final page = find.byType(BookmarkPage);
      final tile = find.descendant(
        of: page,
        matching: find.byType(PoolGridItem),
      );
      await harness.pumpUntilFound(tester, tile);
      await tester.longPressAt(
        tester.getTopLeft(tile.first) + const Offset(24, 24),
      );
      await harness.settle(tester);
      await tester.tap(find.byTooltip(appStrings(tester).select.select_all));
      await harness.settle(tester);
      expect(find.text('4 items selected'), findsOneWidget);
      await tester.tap(find.byKey(const Key('native-favorite-selection')));
      await harness.settle(tester);
      expect(find.textContaining('4 items · 2 Works'), findsOneWidget);
      expect(find.textContaining('Favorite status unknown: 2'), findsOneWidget);
      await captureNativeFavoriteSelection(tester, 'saved-selection-counts');
      await tester.tap(find.text('Add Private Favorite'));
      await harness.settle(tester);
      expect(server.writeIds, [120]);
      expect(server.lookupIds.where((id) => id == 220), [220]);
      expect(server.lookupIds.where((id) => id == 120), [120, 120]);
      expect(server.visibility, {
        120: PixivBookmarkVisibility.private,
        220: PixivBookmarkVisibility.public,
      });
      expect(
        find.bySemanticsLabel('Unfavorite (Public/Private)'),
        findsOneWidget,
      );
      await captureNativeFavoriteSelection(tester, 'saved-selection-results');
      final dialog = find.byType(AlertDialog);
      expect(dialog, findsNothing);
      expect(find.byType(MultiSelectPopupButton), findsWidgets);
      final current = ProviderScope.containerOf(
        tester.element(page),
        listen: false,
      ).read(bookmarkProvider).requireValue;
      expect(current.records, library.records);
      expect(current.groups, library.groups);

      // Change ownership without a grid refresh or an index change. The
      // captured toolbar action must revalidate before dispatching even a read.
      final mirror = BookmarkMirrorState(
        epoch: 1,
        owners: {
          group.id: BookmarkMirrorOwner(
            publisher: '00000000-0000-4000-8000-000000000044',
            source: '00000000-0000-4000-8000-000000000055',
            revision: 1,
            payloadDigest: 'a' * 64,
            groupDigest: 'b' * 64,
          ),
        },
      );
      final remove = tester.widget<MultiSelectButton>(
        find.byKey(const Key('native-favorite-selection')),
      );
      expect(remove.name, 'Unfavorite (Public/Private)');
      final caption = tester.renderObject<RenderParagraph>(
        find.text(remove.name),
      );
      expect(caption.didExceedMaxLines, isFalse);
      server.lookupIds.clear();
      saved.replace(library.withMirrors(mirror));
      remove.onPressed!();
      await harness.settle(tester);
      expect(find.byKey(const Key('native-favorite-selection')), findsNothing);
      remove.onPressed!();
      await harness.settle(tester);
      expect(dialog, findsNothing);
      expect(server.lookupIds, isEmpty);
      expect(server.mutations, hasLength(1));
      expect(tester.takeException(), isNull);
    },
  );

  for (final fail in [false, true]) {
    for (final paint in [false, true]) {
      testWidgets(
        'held Bookmark survives continuation: fail=$fail, paint=$paint',
        (tester) async {
          final next = Completer<NativeContentPage>();
          final fixture = await mountWorkBookmarks(
            tester,
            overrides: [
              automaticMediaLoadingEnabledProvider.overrideWithValue(false),
              deterministicImageDioOverride(),
              deterministicFaviconDioOverride(),
            ],
            homeBuilder: (fixture) => timeline(fixture, nextPage: next),
          );
          final work = find.text('Work 120');
          await tester.longPress(work);
          await tester.pumpAndSettle();
          final grid = NativeContentGrid.controllerOf(tester.element(work));
          final selection = tester
              .widget<CollectionSelectionBar>(
                find.byType(CollectionSelectionBar),
              )
              .controller;
          final selected = selection.selectedKeys.single;
          final loading = grid.fetchMore();
          await tester.pump();
          expect(grid.loadingMore, isTrue);
          final button = find.widgetWithText(MultiSelectButton, 'Bookmark');
          final finger = await tester.startGesture(tester.getCenter(button));
          if (fail) {
            next.completeError(StateError('Continuation failed'));
          } else {
            next.complete(
              NativeContentPage(
                entries: [
                  GroupContentEntry(
                    summary: bookmarkData(fixture.access, id: 880).summary,
                  ),
                ],
                hasMore: false,
              ),
            );
          }
          await loading;
          expect(grid.errors.value != null, fail);
          expect(grid.entries.length, fail ? 42 : 43);
          if (paint) await tester.pump();
          expect(selection.selectedKeys.single, same(selected));
          await finger.up();
          await tester.pumpAndSettle();
          expect(find.byType(BookmarkGroupPicker), findsOneWidget);
          await saveBookmark(tester, fixture);
          final library = fixture.container.read(bookmarkProvider).requireValue;
          final saved = library.records.single as ContentGroupBookmark;
          expect(saved.reference.sourceKey, 'work:120');
          expect(library.groupsById[fixture.destinationId]!.bookmarkIds, {
            saved.id,
          });
        },
      );
    }
  }

  for (final change in ['add', 'close', 'restore', 'repaint']) {
    testWidgets('held Bookmark cannot follow a selection change: $change', (
      tester,
    ) async {
      final fixture = await mountWorkBookmarks(
        tester,
        overrides: [
          automaticMediaLoadingEnabledProvider.overrideWithValue(false),
          deterministicImageDioOverride(),
          deterministicFaviconDioOverride(),
        ],
        homeBuilder: timeline,
      );
      await tester.longPress(find.text('Work 120'));
      await tester.pumpAndSettle();
      final button = find.widgetWithText(MultiSelectButton, 'Bookmark');
      final stale = tester.widget<MultiSelectButton>(button).onPressed!;
      final selection = tester
          .widget<CollectionSelectionBar>(find.byType(CollectionSelectionBar))
          .controller;
      final initial = selection.selectedKeys;
      final finger = await tester.startGesture(tester.getCenter(button));
      await tester.tap(
        change == 'close'
            ? find.byTooltip('Close')
            : find.byTooltip('Select All'),
      );
      if (change == 'restore') {
        expect(selection.selectedKeys, hasLength(2));
        await tester.tap(find.text('Work 220'));
        expect(selection.selectedKeys, initial);
      }
      if (change == 'repaint') await tester.pumpAndSettle();
      await finger.up();
      await tester.pumpAndSettle();
      expect(find.byType(BookmarkGroupPicker), findsNothing);
      expect(find.text('Add Bookmarks to Group'), findsNothing);
      stale();
      await tester.pumpAndSettle();
      expect(find.byType(BookmarkGroupPicker), findsNothing);
      expect(
        fixture.container.read(bookmarkProvider).requireValue.records,
        isEmpty,
      );
    });
  }

  testWidgets(
    'a dispatched bulk picker keeps its original Works after deselection',
    (tester) async {
      final fixture = await mountWorkBookmarks(
        tester,
        overrides: [
          automaticMediaLoadingEnabledProvider.overrideWithValue(false),
          deterministicImageDioOverride(),
          deterministicFaviconDioOverride(),
        ],
        homeBuilder: timeline,
      );
      await tester.longPress(find.text('Work 120'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Select All'));
      await tester.pumpAndSettle();
      final selection = tester
          .widget<CollectionSelectionBar>(find.byType(CollectionSelectionBar))
          .controller;
      await tester.tap(find.text('Bookmark'));
      await tester.pumpAndSettle();
      expect(find.text('Add Bookmarks to Group'), findsOneWidget);
      selection.disable();
      await tester.pumpAndSettle();
      await saveBookmark(tester, fixture);
      expect(
        fixture.container.read(bookmarkProvider).requireValue.records,
        hasLength(2),
      );
    },
  );

  for (final narrow in [false, true]) {
    for (final selected in [1, 2]) {
      testWidgets(
        'timeline standard selection bookmarks $selected actual Works, narrow=$narrow',
        (tester) async {
          final router = _RecordingRouter();
          addTearDown(router.dispose);
          final fixture = await mountWorkBookmarks(
            tester,
            narrow: narrow,
            overrides: [
              automaticMediaLoadingEnabledProvider.overrideWithValue(false),
              deterministicImageDioOverride(),
              deterministicFaviconDioOverride(),
              routerProvider.overrideWithValue(router),
            ],
            homeBuilder: timeline,
          );
          expect(find.byType(PixivWorkBookmarkContextMenu), findsNothing);
          await tester.longPress(find.text('Work 120'));
          await tester.pumpAndSettle();
          expect(find.text('1 item selected'), findsOneWidget);
          expect(
            find.byKey(const Key('native-favorite-selection')),
            findsNothing,
          );

          expect(find.text('Entire Work'), findsNothing);
          if (selected == 2) {
            await tester.tap(find.text('Work 220'));
            await tester.pumpAndSettle();
            expect(find.text('2 items selected'), findsOneWidget);
          }
          expect(
            router.opened,
            isEmpty,
            reason: 'Selection taps never open a neighboring Work',
          );
          await tester.tap(find.text('Bookmark'));
          await tester.pumpAndSettle();
          if (selected == 1) {
            final request =
                tester
                        .widget<BookmarkGroupPicker>(
                          find.byType(BookmarkGroupPicker),
                        )
                        .request
                    as ContentGroupBookmarkPickerRequest;
            expect(request.draft.reference.sourceKey, 'work:120');
          } else {
            expect(find.text('Add Bookmarks to Group'), findsOneWidget);
          }
          await saveBookmark(tester, fixture);
          final state = fixture.container.read(bookmarkProvider).requireValue;
          expect(
            state.items,
            isEmpty,
            reason: 'Whole Works never become saved member Pages',
          );
          expect(state.records, hasLength(selected));
          expect(state.records, everyElement(isA<ContentGroupBookmark>()));
          expect(
            state.records
                .cast<ContentGroupBookmark>()
                .map((record) => record.reference.sourceKey)
                .toSet(),
            selected == 1 ? {'work:120'} : {'work:120', 'work:220'},
          );
          expect(
            state.groupsById[fixture.destinationId]!.bookmarkIds,
            state.records.map((record) => record.id).toSet(),
          );
          await tester.tap(find.byTooltip('Close'));
          await tester.pumpAndSettle();
          expect(find.byType(PixivSelectedWorksBookmarkButton), findsNothing);
          await tester.tap(find.text('Work 220'));
          await tester.pumpAndSettle();
          final opened = router.opened.single;
          expect(opened.initialIndex, 1);
          expect(
            (opened.entries![opened.initialIndex] as GroupViewerEntry)
                .summary
                .reference
                .sourceKey,
            'work:220',
          );
          expect(opened.config?.id, fixture.access.config!.id);
          expect(tester.takeException(), isNull);
        },
      );
    }
  }

  testWidgets(
    'refresh clears occurrence selection and revoked profile cannot save a bulk picker',
    (tester) async {
      final generation = ValueNotifier(0);
      addTearDown(generation.dispose);
      final router = _RecordingRouter();
      final fixture = await mountWorkBookmarks(
        tester,
        overrides: [
          automaticMediaLoadingEnabledProvider.overrideWithValue(false),
          deterministicImageDioOverride(),
          deterministicFaviconDioOverride(),
          routerProvider.overrideWithValue(router),
        ],
        homeBuilder: (fixture) => timeline(fixture, generation: generation),
      );
      await tester.longPress(find.text('Work 120'));
      await tester.pumpAndSettle();
      final staleTap = tester
          .widgetList<PoolGridItem>(find.byType(PoolGridItem))
          .first
          .onTap;
      generation.value++;
      await tester.pumpAndSettle();
      expect(find.byType(PixivSelectedWorksBookmarkButton), findsNothing);
      staleTap();
      await tester.pumpAndSettle();
      expect(
        router.opened,
        isEmpty,
        reason:
            'A refreshed occurrence cannot inherit an earlier card callback',
      );
      await tester.longPress(find.text('Work 120'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Work 220'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Bookmark'));
      await tester.pumpAndSettle();
      fixture.container.read(fixture.current.notifier).state = null;
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(ValueKey(('bookmark-picker-group', fixture.destinationId))),
      );
      await tester.pumpAndSettle();
      expect(await tester.runAsync(fixture.repository.readAll), isEmpty);
      expect(
        await tester.runAsync(fixture.groups.getGroups),
        hasLength(2),
        reason: 'Only No Group and the existing destination remain',
      );
      expect(tester.takeException(), isNull);
    },
  );

  for (final revoke in [false, true]) {
    testWidgets(
      'multi-Work creation uses the normal Group picker atomically (revoke=$revoke)',
      (tester) async {
        final fixture = await mountWorkBookmarks(
          tester,
          narrow: true,
          overrides: [
            automaticMediaLoadingEnabledProvider.overrideWithValue(false),
            deterministicFaviconDioOverride(),
          ],
          homeBuilder: timeline,
        );
        await tester.longPress(find.text('Work 120'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Work 220'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Bookmark'));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey('bookmark-picker-create-group')),
        );
        await tester.pumpAndSettle();
        expect(find.byType(BookmarkGroupNameDialog), findsOneWidget);
        await tester.enterText(find.byType(TextField), 'Selected Works');
        tester.view.viewInsets = const FakeViewPadding(bottom: 180);
        await tester.pumpAndSettle();
        if (revoke) {
          fixture.container.read(fixture.current.notifier).state = null;
          await tester.pumpAndSettle();
          await tester.tap(find.text('Save'));
          await tester.pumpAndSettle();
          expect(
            await workBookmarkIO(tester, fixture.repository.readAll),
            isEmpty,
          );
          expect(
            (await workBookmarkIO(
              tester,
              fixture.groups.getGroups,
            )).where((group) => group.name == 'Selected Works'),
            isEmpty,
          );
          expect(
            find.text(Translations().bookmark.groups.operation_failed),
            findsOneWidget,
          );
          dismissAllToast();
          // oktoast retains its delayed animation future after dismissal.
          // Advance the controlled error-toast clock before test invariants.
          await tester.pump(const Duration(seconds: 4));
          await tester.pumpAndSettle();
        } else {
          await commitBookmarkInteraction(
            tester,
            fixture,
            () => tester.tap(find.text('Save')),
          );
          final state = fixture.container.read(bookmarkProvider).requireValue;
          expect(
            state.records
                .cast<ContentGroupBookmark>()
                .map((record) => record.reference.sourceKey)
                .toSet(),
            {'work:120', 'work:220'},
          );
          expect(state.items, isEmpty);
          expect(
            state.groups
                .singleWhere((group) => group.name == 'Selected Works')
                .bookmarkIds,
            state.records.map((record) => record.id).toSet(),
          );
        }
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'a native engine presentation without selection never inherits Pixiv Bookmark actions',
    (tester) async {
      await mountWorkBookmarks(
        tester,
        overrides: [
          automaticMediaLoadingEnabledProvider.overrideWithValue(false),
          booruGroupCapabilityProvider.overrideWith(
            (ref, engine) => BooruGroupCapability(
              engine: BooruType.pixiv,
              keyCodec: const BooruContentKeyCodec(BooruType.pixiv),
              createSource: (_, _) =>
                  throw StateError('Timeline must not load member Pages'),
              presentation: _NoSelectionPresentation(),
            ),
          ),
        ],
        homeBuilder: timeline,
      );
      await tester.longPress(find.text('Work 120'));
      await tester.pumpAndSettle();
      expect(find.byType(PixivSelectedWorksBookmarkButton), findsNothing);
      expect(find.text('Entire Work'), findsNothing);
      expect(find.text('1 item selected'), findsNothing);
    },
  );

  testWidgets(
    'normal desktop selection supports modifier taps and Select All',
    (tester) async {
      final fixture = await mountWorkBookmarks(
        tester,
        overrides: [
          automaticMediaLoadingEnabledProvider.overrideWithValue(false),
          deterministicImageDioOverride(),
          deterministicFaviconDioOverride(),
        ],
        homeBuilder: timeline,
      );
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.tap(find.text('Work 120'));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(find.text('1 item selected'), findsOneWidget);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(find.text('2 items selected'), findsOneWidget);
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      fixture.active.value = false;
      await tester.pumpAndSettle();
      await tester.longPress(find.text('Work 120'));
      await tester.pumpAndSettle();
      expect(find.byType(PixivSelectedWorksBookmarkButton), findsNothing);
      expect(
        fixture.container.read(bookmarkProvider).requireValue.records,
        isEmpty,
      );
    },
  );
}

class _RecordingRouter implements GoRouter {
  @override
  void dispose() {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
  final opened = <DetailsRouteContext<Post>>[];
  @override
  Future<T?> push<T extends Object?>(String location, {Object? extra}) async {
    opened.add(extra! as DetailsRouteContext<Post>);
    return null;
  }
}

class _NoSelectionPresentation implements BooruGroupPresentation {
  @override
  bool supports(ContentGroupSummary summary) => true;
  @override
  GroupLayout layoutFor(ContentGroupSummary summary) => GroupLayout.mediaPager;
  @override
  String memberLabel(BuildContext context, ContentGroupSummary summary) =>
      'Pages';
  @override
  Widget buildCard(BuildContext context, ContentGroupSummary summary) =>
      const SizedBox();
  @override
  Widget buildDetails(BuildContext context, ContentGroupDetails details) =>
      const SizedBox();
}

ContentAccessContext _favoriteAccess() {
  final fixtureAccess = workAccess();
  return ContentAccessContext.profile(
    config: BooruConfig.fromJson({
      ...fixtureAccess.config!.toJson(),
      'apiKey': 'fixture-refresh-token',
      'passHash': '{"userId":"100"}',
    }),
    authEpoch: 1,
    policyEpoch: 2,
  );
}

List<Override> _favoriteOverrides(
  ContentAccessContext access,
  _PixivFavoritesFixture server,
) => [
  contentEffectiveBlacklistProvider(access.config!.id).overrideWithValue(
    const AsyncData(<String>{}),
  ),
  pixivClientProvider.overrideWith((ref, _) {
    final dio = Dio(BaseOptions(baseUrl: kPixivApiBaseUrl))
      ..interceptors.add(InterceptorsWrapper(onRequest: server.respond));
    ref.onDispose(dio.close);
    return PixivClient(accessToken: 'fixture-access', dio: dio);
  }),
];

class _PixivFavoritesFixture {
  final visibility = <int, PixivBookmarkVisibility>{};
  final lookupIds = <int>[];
  final writeIds = <int>[];
  final deleteIds = <int>[];
  RequestOptions? lastRead;
  final removable = <int>{};
  final mutations = <RequestOptions>[];
  PixivBookmarkVisibility? addedVisibility;
  var omitVisibility = false;
  var failLookup = false;
  Completer<void>? holdsRead;
  Completer<void>? holdsWrite;
  int? failId;

  Future<void> respond(
    RequestOptions options,
    RequestInterceptorHandler handler,
  ) async {
    if (options.method != 'GET') mutations.add(options);
    switch ((options.method, options.path)) {
      case ('GET', '/v2/illust/bookmark/detail'):
      case ('GET', '/v1/illust/bookmark/detail'):
        final id = options.queryParameters['illust_id'] as int;
        lookupIds.add(id);
        lastRead = options;
        if (failLookup) {
          handler.reject(DioException(requestOptions: options));
          return;
        }
        await holdsRead?.future;
        handler.resolve(
          Response(
            requestOptions: options,
            statusCode: 200,
            data: {
              'bookmark_detail': {
                'is_bookmarked': visibility.containsKey(id),
                if (!omitVisibility) 'restrict': visibility[id]?.name,
              },
            },
          ),
        );
      case ('POST', '/v1/illust/bookmark/delete'):
        final id = (options.data as Map)['illust_id'] as int;
        deleteIds.add(id);
        await holdsWrite?.future;
        if (!removable.contains(id)) {
          handler.reject(DioException(requestOptions: options));
          return;
        }
        visibility.remove(id);
        handler.resolve(
          Response(
            requestOptions: options,
            statusCode: 200,
            data: <String, dynamic>{},
          ),
        );
      case ('POST', '/v2/illust/bookmark/add'):
      case ('POST', '/v1/illust/bookmark/add'):
        final data = options.data as Map;
        final id = data['illust_id'] as int;
        writeIds.add(id);
        await holdsWrite?.future;
        if (id == failId) {
          handler.reject(DioException(requestOptions: options));
        } else {
          visibility[id] =
              addedVisibility ??
              (data['restrict'] == 'private'
                  ? PixivBookmarkVisibility.private
                  : PixivBookmarkVisibility.public);
          handler.resolve(
            Response(
              requestOptions: options,
              statusCode: 200,
              data: <String, dynamic>{},
            ),
          );
        }
      default:
        handler.reject(DioException(requestOptions: options));
    }
  }
}

final class _SavedWorks extends BookmarkLibraryNotifier {
  _SavedWorks(this.library);

  final BookmarkLibraryState library;

  @override
  BookmarkLibraryState build() => library;

  void replace(BookmarkLibraryState next) => state = AsyncData(next);
}
