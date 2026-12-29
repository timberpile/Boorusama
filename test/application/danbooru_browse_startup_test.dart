import 'dart:async';
import 'dart:io';
import 'dart:ui' show ImageByteFormat;

import 'package:boorusama/boorus/danbooru/blacklist/src/providers/blacklisted_tags_notifier.dart';
import 'package:boorusama/boorus/danbooru/client_provider.dart';
import 'package:boorusama/boorus/danbooru/danbooru.dart';
import 'package:boorusama/boorus/danbooru/danbooru_builder.dart';
import 'package:boorusama/boorus/danbooru/home/widgets.dart';
import 'package:boorusama/boorus/danbooru/pools/bookmarks.dart';
import 'package:boorusama/boorus/danbooru/posts/count/providers.dart';
import 'package:boorusama/boorus/danbooru/posts/favorites/providers.dart';
import 'package:boorusama/boorus/danbooru/posts/post/providers.dart';
import 'package:boorusama/boorus/danbooru/posts/post/types.dart'
    show kCensoredTags;
import 'package:boorusama/boorus/danbooru/tags/trending/providers.dart';
import 'package:boorusama/boorus/danbooru/users/user/providers.dart';
import 'package:boorusama/core/blacklists/providers.dart';
import 'package:boorusama/core/boorus/engine/providers.dart';
import 'package:boorusama/core/bookmarks/src/providers/pool_bookmark_provider.dart';
import 'package:boorusama/core/cache/persistent/providers.dart';
import 'package:boorusama/core/configs/config/providers.dart';
import 'package:boorusama/core/configs/config/types.dart';
import 'package:boorusama/core/configs/search/types.dart';
import 'package:boorusama/core/posts/count/providers.dart';
import 'package:boorusama/core/posts/favorites/providers.dart';
import 'package:boorusama/core/posts/favorites/src/data/providers.dart';
import 'package:boorusama/core/posts/post/providers.dart';
import 'package:boorusama/core/posts/post/types.dart';
import 'package:boorusama/core/settings/types.dart';
import 'package:boorusama/core/home/widgets.dart';
import 'package:boorusama/core/navigation/app_navigation_shell.dart';
import 'package:boorusama/core/navigation/destination_id.dart';
import 'package:boorusama/core/navigation/destination_profile_scope.dart';
import 'package:boorusama/core/navigation/navigation_controller.dart';
import 'package:boorusama/core/navigation/navigation_destination_pages.dart';
import 'package:boorusama/core/search/search/routes.dart';
import 'package:boorusama/core/search/search/src/widgets/search_app_bar.dart';
import 'package:boorusama/core/search/search/widgets.dart';
import 'package:boorusama/core/search/selected_tags/types.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show debugPrintSynchronously;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart' show ButtonStyleButton, IconButton;

import '../support/boorusama_test_runtime.dart';
import '../support/fakes/danbooru_api_transport.dart';
import 'support/app_flow_driver.dart';
import 'support/app_flow_finders.dart';
import 'support/fake_booru_backend.dart';
import 'support/fake_image_dio.dart';
import 'support/headless_app_harness.dart';

const _viewport = Size(390, 720);
const _postsPerPage = 100;
final _variant = TargetPlatformVariant.only(TargetPlatform.android);
final _captureDirectory = Platform.environment['BOORUSAMA_224_CAPTURE'];

void main() {
  if (_captureDirectory != null) {
    setUpAll(() async {
      for (final (family, file) in [
        ('Roboto', 'Roboto-Regular.ttf'),
        ('MaterialIcons', 'MaterialIcons-Regular.otf'),
      ]) {
        await (FontLoader(family)..addFont(
              File('.fvm/flutter_sdk/bin/cache/artifacts/material_fonts/$file')
                  .readAsBytes()
                  .then(ByteData.sublistView),
            ))
            .load();
      }
      await (FontLoader('packages/font_awesome_flutter/FontAwesomeSolid')
            ..addFont(
              rootBundle.load(
                'packages/font_awesome_flutter/lib/fonts/Font-Awesome-7-Free-Solid-900.otf',
              ),
            ))
          .load();
      await (FontLoader(
            'packages/material_symbols_icons/MaterialSymbolsOutlined',
          )..addFont(
            rootBundle.load(
              'packages/material_symbols_icons/lib/fonts/MaterialSymbolsOutlined.ttf',
            ),
          ))
          .load();
    });
  }
  for (final wide in [false, true]) {
    final mode = wide ? 'wide' : 'compact';
    final viewport = wide ? const Size(1024, 768) : const Size(320, 720);

    void setup(WidgetTester tester) {
      tester.platformDispatcher.textScaleFactorTestValue = wide ? 1 : 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      addTearDown(tester.view.resetViewInsets);
    }

    testWidgets('Startup UX keeps untouched Replace tiles stable ($mode)', (
      tester,
    ) async {
      setup(tester);
      final fixture = await _BrowseFixture.mount(tester, viewport: viewport);
      final grid = postController(tester);
      final tile = postTile(502).hitTestable();
      fixture.posts.complete(fixture.page);
      expect(await fixture.waitFor(() => tile.evaluate().isNotEmpty), isTrue);
      final first = tester.getRect(tile);
      await fixture.capture(tester, '$mode-first');
      final positions = {first};
      for (var frame = 0; frame < 5; frame++) {
        await fixture.pumpFrame();
        positions.add(tester.getRect(tile));
        expect(postTile(501), findsNothing);
      }
      await fixture.capture(tester, '$mode-untouched');
      debugPrintSynchronously(
        'Browse $mode, no input, account pending, tile 502: $positions',
      );
      expect(grid.allItems, hasLength(_postsPerPage));
      expect(fixture.account.isCompleted, isFalse);

      final field = find.byType(EditableText).hitTestable();
      if (wide) {
        await tester.tap(field.first);
      } else {
        await fixture.openSearch(tester);
        tester.view.viewInsets = const FakeViewPadding(bottom: 280);
      }
      await tester.pump(const Duration(milliseconds: 450));
      await tester.enterText(field.first, 'fixture');
      await tester.pump(const Duration(milliseconds: 350));
      expect(
        tester.widget<EditableText>(field.first).focusNode.hasFocus,
        isTrue,
      );
      expect(
        tester.getRect(field.first).bottom,
        lessThan(viewport.height - tester.view.viewInsets.bottom),
      );
      await fixture.capture(tester, '$mode-search');
      if (wide) {
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      } else {
        await tester.tap(
          find.byType(SearchAppBarBackButton).hitTestable().first,
        );
        tester.view.resetViewInsets();
      }
      for (var frame = 0; frame < 10; frame++) {
        await fixture.pumpFrame();
      }
      await fixture.capture(tester, '$mode-return');
      expect(postController(tester), same(grid));
      expect(tester.testTextInput.isVisible, isFalse);
      fixture.account.complete(fixture.user);
      expect(
        await fixture.waitFor(() => fixture.count('/favorites.json') == 1),
        isTrue,
      );
      await fixture.pumpFrame();
      debugPrintSynchronously(
        'Browse $mode Posts pages/queries: ${fixture.requests.where((r) => r.path == "/posts.json").map((r) => (r.queryParameters["page"], r.queryParameters["tags"]))}',
      );
      expect(grid.errors.value, isNull);
      expect(positions, {first});
      expect(tester.getRect(tile), first);
    }, variant: _variant);

    testWidgets('Startup UX offers one visible Merge retry ($mode)', (
      tester,
    ) async {
      setup(tester);
      final rules = Completer<void>();
      final fixture = await _BrowseFixture.mount(
        tester,
        viewport: viewport,
        replaceBlacklist: false,
        combinedRules: rules,
      );
      final grid = postController(tester);
      final retry = find.text('Retry');
      final eligible = postTile(503).hitTestable();
      Future<void> step() async {
        await fixture.pumpFrame();
        for (final id in [501, 502, 504, if (!rules.isCompleted) 503]) {
          expect(postTile(id), findsNothing);
        }
      }

      fixture.posts.complete(fixture.page);
      for (var frame = 0; frame < 6; frame++) {
        await step();
      }
      final announced = find.text('Checking filters…').evaluate().length;
      await fixture.capture(tester, '$mode-held');
      fixture.account.complete(fixture.user..remove('blacklisted_tags'));
      for (var frame = 0; frame < 40 && retry.evaluate().isEmpty; frame++) {
        await step();
      }
      await step();
      await fixture.capture(tester, '$mode-error');
      final button = find.ancestor(
        of: retry,
        matching: find.bySubtype<ButtonStyleButton>(),
      );
      final bounds = tester.getRect(button);
      debugPrintSynchronously(
        'Browse $mode Retry $bounds, reachable=${retry.hitTestable().evaluate().isNotEmpty}, Load More=${find.text("Load More").evaluate().length}, status=$announced',
      );
      expect(retry.hitTestable(), findsOneWidget);
      expect(
        bounds.bottom,
        lessThanOrEqualTo(viewport.height - (wide ? 0 : 64)),
      );
      expect(find.text('Load More'), findsNothing);
      expect(find.text('100 Results'), findsNothing);
      expect(announced, 1);
      expect(find.textContaining('blacklist'), findsOneWidget);
      fixture.retryUser = fixture.user;
      await tester.tap(retry);
      for (var frame = 0; frame < 6; frame++) {
        await step();
      }
      await fixture.capture(tester, '$mode-retrying');
      expect(find.text('Checking filters…'), findsOneWidget);
      expect(fixture.count('/users/42.json'), 2);
      rules.complete();
      for (var frame = 0; frame < 40 && eligible.evaluate().isEmpty; frame++) {
        await step();
      }
      final first = tester.getRect(eligible);
      await step();
      await fixture.capture(tester, '$mode-recovered');
      expect(tester.getRect(eligible), first);
      expect(grid.errors.value, isNull);
      expect(grid.allItems, hasLength(_postsPerPage));
      expect(find.text('Checking filters…'), findsNothing);
    }, variant: _variant);
  }

  testWidgets('Startup UX resolves an untouched favorite without a burst', (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final fixture = await _BrowseFixture.mount(
      tester,
      viewport: const Size(320, 720),
      searchPostId: 502,
    );
    final tile = postTile(502);
    final heart = find.descendant(
      of: tile,
      matching: find.byType(KurumiLikeButton),
    );
    fixture.posts.complete(fixture.page);
    expect(
      await fixture.waitFor(() => tile.hitTestable().evaluate().isNotEmpty),
      isTrue,
    );
    final premature =
        heart.evaluate().isNotEmpty &&
        tester.widget<KurumiLikeButton>(heart).enabled;
    await fixture.capture(tester, 'heart-pending');
    fixture.account.complete(fixture.user);
    expect(
      await fixture.waitFor(() => fixture.count('/favorites.json') == 1),
      isTrue,
    );
    await fixture.pumpFrame();
    final pending = find.descendant(
      of: tile,
      matching: find.bySemanticsLabel('Checking favorite status'),
    );
    final labeled = pending.evaluate().isNotEmpty;
    fixture.browseFavorites.complete([favoriteRecord(502)]);
    expect(
      await fixture.waitFor(
        () =>
            heart.evaluate().isNotEmpty &&
            tester.widget<KurumiLikeButton>(heart).isLiked,
      ),
      isTrue,
    );
    final scales = <double>{};
    for (var frame = 0; frame < 10; frame++) {
      await fixture.pumpFrame();
      final transform = find.descendant(
        of: heart,
        matching: find.byType(Transform),
      );
      scales.add(
        tester.widget<Transform>(transform.first).transform.entry(0, 0),
      );
      if (frame == 4) await fixture.capture(tester, 'heart-resolved');
    }
    debugPrintSynchronously(
      'Browse untouched favorite 502 premature=$premature labeled=$labeled scales=$scales',
    );
    expect(scales, {1.0});
    expect(premature, isFalse);
    expect(labeled, isTrue);
    expect(tester.getSemantics(heart).label, isNotEmpty);
    expect(fixture.count('/favorites.json'), 1);
    expect(fixture.requests.every((r) => r.method == 'GET'), isTrue);
  }, variant: _variant);

  testWidgets('Startup UX retries only the unknown favorite on demand', (
    tester,
  ) async {
    final fixture = await _BrowseFixture.mount(tester, searchPostId: 502);
    final tile = postTile(502);
    final check = _statusButton('Check favorite status');
    fixture.posts.complete(fixture.page);
    fixture.account.complete(fixture.user);
    // An unrelated user cannot establish this page's favorite state.
    fixture.browseFavorites.complete([favoriteRecord(502)..['user_id'] = 7]);
    expect(
      await fixture.waitFor(() => check.hitTestable().evaluate().isNotEmpty),
      isTrue,
    );
    expect(fixture.count('/favorites.json'), 1);
    await fixture.capture(tester, 'heart-unknown');
    expect(tester.getSemantics(check).label, 'Check favorite status');
    await tester.tap(check);
    await fixture.pumpFrame();
    expect(fixture.favoriteIds.last, [502]);
    final pending = _statusButton('Checking favorite status');
    await tester.tap(pending);
    await tester.pump(const Duration(milliseconds: 350));
    expect(tile.hitTestable(), findsOneWidget);
    expect(fixture.count('/favorites.json'), 2);
    fixture.searchFavorites.complete([favoriteRecord(502)]);
    final heart = find.descendant(
      of: tile,
      matching: find.byType(KurumiLikeButton),
    );
    expect(await fixture.waitFor(() => heart.evaluate().isNotEmpty), isTrue);
    expect(tester.widget<KurumiLikeButton>(heart).isLiked, isTrue);
    expect(fixture.count('/favorites.json'), 2);
    expect(fixture.requests.every((r) => r.method == 'GET'), isTrue);
  }, variant: _variant);

  testWidgets('Startup UX drops a status check after leaving its profile', (
    tester,
  ) async {
    final fixture = await _BrowseFixture.mount(
      tester,
      searchPostId: 502,
      includeOtherProfile: true,
    );
    final original = postController(tester);
    final check = _statusButton('Check favorite status');
    fixture.posts.complete(fixture.page);
    fixture.account.complete(fixture.user);
    fixture.browseFavorites.complete([favoriteRecord(502)..['user_id'] = 7]);
    expect(
      await fixture.waitFor(() => check.hitTestable().evaluate().isNotEmpty),
      isTrue,
    );
    await tester.tap(check);
    expect(
      await fixture.waitFor(() => fixture.count('/favorites.json') == 2),
      isTrue,
    );
    await fixture.selectProfile(fixture.otherProfile.id);
    expect(
      await fixture.waitFor(
        () => postTile(702).hitTestable().evaluate().isNotEmpty,
      ),
      isTrue,
    );
    await fixture.selectProfile(fixture.profile.id);
    expect(postController(tester), same(original));
    fixture.searchFavorites.complete([favoriteRecord(502)]);
    await fixture.harness.settle(tester);
    expect(check.hitTestable(), findsOneWidget);
    expect(fixture.count('/favorites.json'), 2);
    expect(fixture.requests.every((r) => r.method == 'GET'), isTrue);
  }, variant: _variant);

  testWidgets(
    'Startup UX animates a deliberate favorite only after confirmation',
    (tester) async {
      final fixture = await _BrowseFixture.mount(tester);
      final heart = find.descendant(
        of: postTile(502),
        matching: find.byType(KurumiLikeButton),
      );
      fixture.posts.complete(fixture.page);
      fixture.account.complete(fixture.user);
      expect(
        await fixture.waitFor(
          () =>
              heart.hitTestable().evaluate().isNotEmpty &&
              fixture.count('/favorites.json') == 1,
        ),
        isTrue,
      );
      expect(tester.widget<KurumiLikeButton>(heart).isLiked, isFalse);
      await tester.tap(heart);
      await fixture.pumpFrame();
      await tester.tap(heart);
      await fixture.pumpFrame();
      final actions = fixture.requests.where((r) => r.method == 'POST');
      expect(actions.single.path, '/favorites.json');
      expect(actions.single.queryParameters['post_id'], '502');
      expect(tester.widget<KurumiLikeButton>(heart).isLiked, isFalse);
      fixture.addFavorite.complete(favoriteRecord(502));
      expect(
        await fixture.waitFor(
          () => tester.widget<KurumiLikeButton>(heart).isLiked,
        ),
        isTrue,
      );
      await tester.pump(const Duration(milliseconds: 250));
      final transform = find.descendant(
        of: heart,
        matching: find.byType(Transform),
      );
      expect(
        tester.widget<Transform>(transform.first).transform.entry(0, 0),
        lessThan(1),
      );
      await fixture.capture(tester, 'heart-confirmed-tap');
      await tester.pump(const Duration(seconds: 1));
    },
    variant: _variant,
  );

  for (final warmId in [false, true]) {
    final cache = warmId ? 'cached-id' : 'empty-cache';
    testWidgets(
      'Browse renders and responds during optional user-self ($cache)',
      (
        tester,
      ) async {
        final fixture = await _BrowseFixture.mount(tester, warmId: warmId);
        final grid = postController(tester);
        grid.addListener(() {
          if (grid.hasLoadedPage && grid.items.isNotEmpty) {
            fixture.mark('page published');
          }
        });
        await fixture.harness.pumpUntil(
          tester,
          () => fixture.count('/posts.json') == 1 && fixture.accountRequested,
        );
        await tester.pump(const Duration(milliseconds: 100));
        fixture.posts.complete(fixture.page);
        final visible = postTile(502).hitTestable();
        final renderedWhilePending = await fixture.waitFor(
          () => grid.hasLoadedPage && visible.evaluate().isNotEmpty,
          frames: 6,
        );
        if (renderedWhilePending) {
          fixture.mark('usable tile rendered');
          await fixture.capture(tester, '$cache-browse');
          await fixture.openSearch(tester);
          fixture.mark('search opened');
          await fixture.capture(
            tester,
            '$cache-search',
            finishTransition: true,
          );
        }

        // Finish the same exchange even on the red baseline to record where that
        // tree eventually publishes the page.
        final accountRelease = fixture.events['/posts.json response']! + 800;
        await tester.pump(
          Duration(milliseconds: accountRelease - fixture.elapsed),
        );
        fixture.account.complete(fixture.user);
        if (!renderedWhilePending) {
          expect(
            await fixture.waitFor(
              () => grid.hasLoadedPage && visible.evaluate().isNotEmpty,
            ),
            isTrue,
          );
        }
        if (!renderedWhilePending) {
          fixture.mark('usable tile rendered');
          await fixture.capture(tester, '$cache-browse');
          await fixture.openSearch(tester);
          fixture.mark('search opened');
          await fixture.capture(
            tester,
            '$cache-search',
            finishTransition: true,
          );
        }
        await fixture.harness.pumpUntil(
          tester,
          () =>
              fixture.count('/post_votes.json') == 1 &&
              fixture.count('/favorites.json') == 1,
        );
        fixture.printTrace(cache);

        expect(grid.allItems, hasLength(_postsPerPage));
        expect(grid.items.map((post) => post.id), isNot(contains(501)));
        expect(grid.items.first.id, 502);
        expect(fixture.count('/posts.json'), 1);
        expect(fixture.count('/profile.json'), warmId ? 0 : 1);
        expect(fixture.count('/users/42.json'), 1);
        expect(fixture.count('/favorites.json'), 1);
        expect(fixture.count('/post_votes.json'), 1);
        expect(
          renderedWhilePending,
          isTrue,
          reason:
              'Usable Browse tiles and view controls should be ready while '
              'optional user-self is still pending.',
        );
      },
      variant: _variant,
    );
  }

  testWidgets('Browse waits for the server blacklist when it applies', (
    tester,
  ) async {
    final fixture = await _BrowseFixture.mount(tester, replaceBlacklist: false);
    await fixture.harness.pumpUntil(
      tester,
      () => fixture.count('/posts.json') == 1 && fixture.accountRequested,
    );
    fixture.posts.complete(fixture.page);
    await tester.pump(const Duration(milliseconds: 300));
    expect(postTile(503), findsNothing);
    expect(postController(tester).hasLoadedPage, isFalse);

    fixture.account.complete(fixture.user);
    expect(
      await fixture.waitFor(
        () =>
            postController(tester).hasLoadedPage &&
            postTile(503).hitTestable().evaluate().isNotEmpty &&
            !postController(tester).items.any((post) => post.id == 502),
      ),
      isTrue,
      reason: 'Gate trace: ${fixture.events}',
    );
    expect(
      postController(tester).items.map((post) => post.id),
      isNot(contains(502)),
    );
  }, variant: _variant);

  testWidgets('a retained Browse profile cannot resume obsolete enrichment', (
    tester,
  ) async {
    final fixture = await _BrowseFixture.mount(
      tester,
      includeOtherProfile: true,
    );
    final original = postController(tester);
    fixture.posts.complete(fixture.page);
    expect(await fixture.waitFor(() => original.hasLoadedPage), isTrue);
    expect(fixture.accountRequested, isTrue);

    await fixture.selectProfile(fixture.otherProfile.id);
    expect(
      await fixture.waitFor(
        () => postTile(702).hitTestable().evaluate().isNotEmpty,
      ),
      isTrue,
    );
    await fixture.selectProfile(fixture.profile.id);
    expect(postController(tester), same(original));
    fixture.account.complete(fixture.user);
    await fixture.harness.settle(tester);

    expect(fixture.count('/users/42.json'), 1);
    expect(fixture.count('/posts.json'), 2);
    expect(fixture.count('/favorites.json'), 0);
    expect(fixture.count('/post_votes.json'), 0);
    expect(postTile(502).hitTestable(), findsOneWidget);
  }, variant: _variant);

  for (final (label, postId, pageSize) in [
    ('same post', 502, 100),
    ('disjoint post', 701, 100),
    ('same post across two coordinated slices', 502, 200),
  ]) {
    testWidgets(
      'a real Search menu resolves a held Browse favorite lookup ($label)',
      (
        tester,
      ) async {
        final fixture = await _BrowseFixture.mount(
          tester,
          searchPostId: postId,
          pageSize: pageSize,
          coordinated: postId == 502,
        );
        fixture.posts.complete(fixture.page);
        fixture.account.complete(fixture.user);
        expect(
          await fixture.waitFor(
            () =>
                fixture.count('/favorites.json') == 1 &&
                postController(tester).hasLoadedPage,
          ),
          isTrue,
        );
        expect(fixture.favoriteIds.single, containsAll([502, 503]));
        if (pageSize == 200) {
          expect(postController(tester).allItems, hasLength(200));
          expect(fixture.favoriteIds.single, hasLength(100));
        }

        final browse = tester.element(find.byType(LatestView));
        await fixture.openSearchFromFollowing();
        expect(browse.mounted, isTrue);
        expect(
          browse.getInheritedWidgetOfExactType<DestinationScope>()?.active,
          isFalse,
        );
        final result = postTile(postId).hitTestable();
        expect(
          await fixture.waitFor(() => result.evaluate().isNotEmpty),
          isTrue,
        );
        final search =
            tester.element(find.byType(SearchPageScaffold)) as WidgetRef;
        expect(search.readConfigAuth, fixture.profile.auth);
        bool? status(int id) =>
            search.read(favoriteStatusProvider((fixture.profile.auth, id)));

        final driver = AppFlowDriver(tester: tester, harness: fixture.harness);
        await driver.openPostMenu(postId, via: PostMenuOpener.rightClick);
        final strings = appStrings(tester).post.action;
        final favorite = find.widgetWithText(
          KurumiContextMenuTile,
          strings.favorite,
        );
        final unfavorite = find.widgetWithText(
          KurumiContextMenuTile,
          strings.unfavorite,
        );
        expect(tester.widget<KurumiContextMenuTile>(favorite).enabled, isFalse);
        expect(status(postId), isNull);
        expect(fixture.count('/favorites.json'), postId == 502 ? 1 : 2);
        if (postId != 502) expect(fixture.favoriteIds.last, [postId]);

        fixture.browseFavorites.complete([
          favoriteRecord(502),
          favoriteRecord(503),
        ]);
        await tester.pump();
        if (postId != 502) {
          expect(status(502), isNull);
          expect(
            tester.widget<KurumiContextMenuTile>(favorite).enabled,
            isFalse,
          );
          fixture.searchFavorites.complete([favoriteRecord(postId)]);
        }
        bool actionEnabled(Finder menuItem) => tester
            .widgetList<KurumiContextMenuTile>(menuItem)
            .any((tile) => tile.enabled);
        if (pageSize == 200) {
          expect(
            await fixture.waitFor(
              () => fixture.favoriteIds.length > 1 || actionEnabled(favorite),
            ),
            isTrue,
          );
          if (fixture.favoriteIds.length > 1) {
            expect(fixture.favoriteIds.last, [postId]);
            expect(actionEnabled(favorite), isFalse);
          }
          fixture.searchFavorites.complete([favoriteRecord(postId)]);
        }
        expect(
          await fixture.waitFor(
            () => actionEnabled(favorite) || actionEnabled(unfavorite),
          ),
          isTrue,
          reason:
              'The menu must settle after its lookup, status: ${status(postId)}.',
        );
        expect(status(503), isNull, reason: 'Search did not join for this ID.');
        if (pageSize == 200) {
          final attempts = fixture.favoriteAttempts;
          debugPrintSynchronously(
            'Favorites 200 fixture: attempted ${attempts.map((ids) => (ids.first, ids.length)).toList()}, '
            'sent ${fixture.favoriteIds.map((ids) => (ids.first, ids.length)).toList()}, '
            '502 cache ${status(502)}, Favorite enabled ${actionEnabled(favorite)}.',
          );
          expect(attempts.take(2).map((ids) => (ids.first, ids.length)), [
            (501, 100),
            (601, 100),
          ]);
          expect(status(601), isNull);
        }
        expect(
          unfavorite,
          findsOneWidget,
          reason:
              'Search should resolve post $postId as favorited. '
              'Observed ${status(postId)}, Favorite enabled: '
              '${tester.widgetList<KurumiContextMenuTile>(favorite).any((tile) => tile.enabled)}.',
        );
        expect(
          tester.widget<KurumiContextMenuTile>(unfavorite).enabled,
          isTrue,
        );
        expect(status(postId), isTrue);
        if (postId == 502) {
          await tester.ensureVisible(unfavorite);
          expect(
            await fixture.waitFor(
              () => unfavorite.hitTestable().evaluate().isNotEmpty,
            ),
            isTrue,
            reason: 'Unfavorite row bounds: ${tester.getRect(unfavorite)}.',
          );
          await tester.tap(unfavorite.hitTestable());
          expect(
            await fixture.waitFor(
              () => fixture.count('/favorites/502.json') == 1,
            ),
            isTrue,
          );
          expect(
            fixture.requests
                .singleWhere((r) => r.path == '/favorites/502.json')
                .method,
            'DELETE',
          );
          expect(fixture.count('/favorites.json'), pageSize == 200 ? 2 : 1);
          expect(
            fixture.favoriteAttempts.map((ids) => (ids.first, ids.length)),
            [
              (501, 100),
              if (pageSize == 200) ...[(601, 100), (502, 1)],
            ],
          );
          expect(status(postId), isFalse);
        }
      },
      variant: _variant,
    );
  }

  testWidgets('Merge Browse admits no tiles before the combined blacklist', (
    tester,
  ) async {
    final combinedRules = Completer<void>();
    final fixture = await _BrowseFixture.mount(
      tester,
      replaceBlacklist: false,
      combinedRules: combinedRules,
    );
    final grid = postController(tester);
    final blocked = postTile(502);
    final mountedBlockedFrames = <int>[];
    final tappableBlockedFrames = <int>[];
    void inspectFrame() {
      if (blocked.evaluate().isNotEmpty) {
        mountedBlockedFrames.add(fixture.elapsed);
      }
      if (blocked.hitTestable().evaluate().isNotEmpty) {
        tappableBlockedFrames.add(fixture.elapsed);
      }
    }

    fixture.posts.complete(fixture.page);
    for (var frame = 0; frame < 4; frame++) {
      await fixture.pumpFrame();
      inspectFrame();
    }
    expect(grid.hasLoadedPage, isFalse);
    fixture.account.complete(fixture.user);
    for (var frame = 0; frame < 8; frame++) {
      await fixture.pumpFrame();
      inspectFrame();
    }
    final loadedBeforeRules = grid.hasLoadedPage;
    final releasedAt = fixture.elapsed;
    combinedRules.complete();
    expect(
      await fixture.waitFor(() {
        inspectFrame();
        return grid.hasLoadedPage &&
            postTile(503).hitTestable().evaluate().isNotEmpty &&
            postTile(502).evaluate().isEmpty;
      }),
      isTrue,
    );
    expect(
      postTile(501),
      findsNothing,
      reason: 'Profile blacklist still applies.',
    );
    expect(
      postTile(502),
      findsNothing,
      reason: 'Server blacklist still applies.',
    );
    expect(grid.blacklistedTags, contains(kCensoredTags.first));
    expect(
      postTile(504),
      findsNothing,
      reason: 'Site censor rules still apply.',
    );
    expect(grid.allItems, hasLength(_postsPerPage));
    expect(fixture.count('/users/42.json'), 1);
    debugPrintSynchronously(
      'Merge Browse fixture ms: rules released $releasedAt, eligible tile '
      'rendered ${fixture.elapsed}, mounted blocked frames $mountedBlockedFrames, '
      'hit-testable blocked frames $tappableBlockedFrames.',
    );
    expect(
      mountedBlockedFrames,
      isEmpty,
      reason: 'Mounted post 502 at fixture ms',
    );
    expect(
      tappableBlockedFrames,
      isEmpty,
      reason: 'Hit-testable post 502 at fixture ms',
    );
    expect(loadedBeforeRules, isFalse);
  }, variant: _variant);

  for (final (label, serverTags) in [
    ('verified empty', ''),
    ('unavailable', null),
  ]) {
    testWidgets('Merge Browse distinguishes $label server blacklist', (
      tester,
    ) async {
      final fixture = await _BrowseFixture.mount(
        tester,
        replaceBlacklist: false,
      );
      fixture.posts.complete(fixture.page);
      final user = fixture.user..remove('blacklisted_tags');
      if (serverTags != null) user['blacklisted_tags'] = serverTags;
      fixture.account.complete(user);
      final grid = postController(tester);
      expect(
        await fixture.waitFor(
          () => grid.hasLoadedPage || grid.errors.value != null,
        ),
        isTrue,
      );
      if (serverTags == null) {
        expect(grid.errors.value, isNotNull);
        expect(postTile(502).hitTestable(), findsNothing);
        expect(grid.items, isEmpty);
        expect(fixture.count('/users/42.json'), 1);

        final browse = tester.element(find.byType(LatestView));
        final container = ProviderScope.containerOf(browse, listen: false);
        final ordinaryBlacklist = blacklistTagsProvider(fixture.profile.filter);
        final retained = container.listen(ordinaryBlacklist, (_, _) {});
        addTearDown(retained.close);
        expect(
          await fixture.waitFor(
            () => container.read(ordinaryBlacklist).hasValue,
          ),
          isTrue,
        );
        expect(
          container.read(ordinaryBlacklist).value,
          isNot(contains('server_hidden')),
        );

        fixture.retryUser = fixture.user;
        var refreshFinished = false;
        var blockedTileMounted = false;
        final refresh = grid.refresh().whenComplete(
          () => refreshFinished = true,
        );
        expect(
          await fixture.waitFor(() {
            blockedTileMounted |= postTile(502).evaluate().isNotEmpty;
            return refreshFinished;
          }),
          isTrue,
          reason:
              'Retry request trace: ${fixture.requests.map((r) => r.path)}.',
        );
        await refresh;
        expect(
          await fixture.waitFor(
            () {
              blockedTileMounted |= postTile(502).evaluate().isNotEmpty;
              return postTile(503).hitTestable().evaluate().isNotEmpty;
            },
          ),
          isTrue,
          reason:
              'Retry error: ${grid.errors.value}. '
              'IDs: ${grid.items.map((post) => post.id)}. '
              'Requests: ${fixture.requests.map((request) => request.path)}.',
        );
        expect(grid.errors.value, isNull);
        expect(blockedTileMounted, isFalse);
        expect(postTile(502), findsNothing);
        expect(fixture.count('/users/42.json'), 2);
      } else {
        expect(grid.errors.value, isNull);
        expect(
          await fixture.waitFor(
            () => postTile(502).hitTestable().evaluate().isNotEmpty,
          ),
          isTrue,
        );
        expect(postTile(501), findsNothing);
        expect(fixture.count('/users/42.json'), 1);
      }
    }, variant: _variant);
  }

  for (final hasWireName in [false, true]) {
    testWidgets(
      'strict Merge identifies a User login from the wire name ($hasWireName)',
      (
        tester,
      ) async {
        final fixture = await _BrowseFixture.mount(
          tester,
          replaceBlacklist: false,
          login: 'User',
        );
        final user = fixture.user..['blacklisted_tags'] = '';
        if (!hasWireName) user.remove('name');
        fixture.posts.complete(fixture.page);
        fixture.account.complete(user);

        final grid = postController(tester);
        expect(
          await fixture.waitFor(
            () => grid.hasLoadedPage || grid.errors.value != null,
          ),
          isTrue,
        );
        final browse = tester.element(find.byType(LatestView)) as WidgetRef;
        expect(
          browse
              .read(danbooruCurrentUserProvider(fixture.profile.auth))
              .valueOrNull
              ?.name,
          'User',
        );
        if (hasWireName) {
          expect(grid.errors.value, isNull);
          expect(
            await fixture.waitFor(
              () => postTile(502).hitTestable().evaluate().isNotEmpty,
            ),
            isTrue,
          );
        } else {
          expect(grid.errors.value, isNotNull);
          expect(grid.items, isEmpty);
          expect(postTile(502), findsNothing);
        }
        expect(fixture.count('/users/42.json'), 1);
      },
      variant: _variant,
    );
  }
}

Finder _statusButton(String label) => find.descendant(
  of: postTile(502),
  matching: find.byWidgetPredicate(
    (widget) => switch (widget) {
      IconButton(icon: Icon(:final semanticLabel)) => semanticLabel == label,
      _ => false,
    },
  ),
);

Map<String, int> favoriteRecord(int id) => {
  'id': id,
  'post_id': id,
  'user_id': 42,
};

class _SearchMenuRepository extends OriginAwarePostRepository {
  _SearchMenuRepository({required super.delegate, required BooruConfig profile})
    : super(origin: postOriginFromConfig(profile));

  @override
  PostsOrError<Post> getPostsFromController(
    SearchTagSet controller,
    int page, {
    int? limit,
    PostFetchOptions? options,
  }) => super.getPostsFromController(
    controller,
    page,
    limit: limit,
    // Let the menu be the only Search consumer of the favorite lookup.
    options: options ?? PostFetchOptions.raw,
  );
}

final class _BrowseFixture {
  _BrowseFixture(this.tester, this.pageSize)
    : start = tester.binding.clock.now();

  final WidgetTester tester;
  final int pageSize;
  final DateTime start;
  final _paintKey = GlobalKey();
  final cache = MemoryPersistentCacheStore(suppressChangelog: true);
  final posts = Completer<Object>();
  final account = Completer<Object>();
  Map<String, Object>? retryUser;
  final browseFavorites = Completer<Object>();
  final searchFavorites = Completer<Object>();
  final addFavorite = Completer<Object>();
  final requests = <RequestOptions>[];
  final favoriteAttempts = <List<int>>[];
  final events = <String, int>{};
  late final HeadlessAppHarness harness;
  late final BooruConfig profile;
  late final BooruConfig otherProfile;
  int? searchPostId;

  static Future<_BrowseFixture> mount(
    WidgetTester tester, {
    Size viewport = _viewport,
    bool warmId = false,
    String login = 'alice',
    bool replaceBlacklist = true,
    bool includeOtherProfile = false,
    int? searchPostId,
    int pageSize = _postsPerPage,
    bool coordinated = false,
    Completer<void>? combinedRules,
  }) async {
    final fixture = _BrowseFixture(tester, pageSize)
      ..searchPostId = searchPostId;
    final backend = FakeBooruBackend();
    final config = backend.config.copyWith(login: login, apiKey: 'fixture');
    fixture.profile = BooruConfig.fromJson({
      ...config.toJson(),
      'blacklistedTags': BlacklistConfigs(
        combinationMode: replaceBlacklist
            ? BlacklistCombinationMode.replace.id
            : BlacklistCombinationMode.merge.id,
        blacklistedTags: '["profile_hidden"]',
        enable: true,
      ).toJson(),
    });
    final profile = fixture.profile;
    fixture.otherProfile = backend.configB;
    final profiles = [profile, if (includeOtherProfile) fixture.otherProfile];
    if (warmId) {
      await fixture.cache.put(
        '_current_uid_${Uri.encodeComponent(profile.url)}_${profile.login}',
        '42',
      );
    }
    const settings = Settings.defaultSettings;
    fixture.harness = await HeadlessAppHarness.mount(
      tester,
      booruBackend: backend,
      viewportSize: viewport,
      appWrapper: (child) => RepaintBoundary(
        key: fixture._paintKey,
        child: child,
      ),
      runtime: backend.createRuntime(
        settings: settings.copyWith(
          listing: settings.listing.copyWith(postsPerPage: pageSize),
        ),
        configs: profiles,
        booruConfigRepository: MemoryBooruConfigRepository(configs: profiles),
      ),
      additionalOverrides: [
        if (viewport.width >= 1024)
          postCountRepoProvider.overrideWith(
            (ref, config) => ref.watch(danbooruPostCountRepoProvider(config)),
          ),
        deterministicImageDioOverride(),
        deterministicFaviconDioOverride(),
        booruBuilderProvider.overrideWith((_, _) => DanbooruBuilder()),
        originAwarePostRepoProvider.overrideWith((ref, config) {
          final repo = ref.watch(danbooruPostRepoProvider(config.search));
          return searchPostId == null
              ? OriginAwarePostRepository.fromConfig(
                  delegate: repo,
                  config: config,
                )
              : _SearchMenuRepository(delegate: repo, profile: config);
        }),
        favoriteRepoProvider.overrideWith(
          (ref, auth) => ref.watch(danbooruFavoriteRepoProvider(auth)),
        ),
        blacklistTagsRefRepoProvider.overrideWith(
          (ref, auth) => const DanbooruBlacklistTagRepository(),
        ),
        if (combinedRules != null)
          danbooruProvider.overrideWithValue(
            Danbooru(
              config: backend.booruDb.getBooru(profile.auth.booruType)!.config,
              sites: [
                (
                  url: profile.url,
                  aiTagSupport: null,
                  censoredTagsBanned: true,
                ),
              ],
            ),
          ),
        if (combinedRules != null)
          blacklistTagsProvider.overrideWith((ref, config) async {
            final state = await ref.watch(
              blacklistedTagsNotifierProvider(config).future,
            );
            final tags = state.tags.map((entry) => entry.tag).toSet();
            if (tags.contains('server_hidden')) await combinedRules.future;
            return tags;
          }),
        poolBookmarkCapabilityProvider.overrideWith(
          (ref, _) => DanbooruPoolBookmarks(ref),
        ),
        trendingTagsProvider.overrideWith((_, _) => Future.value([])),
        persistentCacheStoreProvider.overrideWithValue(fixture.cache),
        danbooruDioProvider.overrideWith((ref, auth) {
          if (coordinated) {
            final transport = fixtureDanbooruDio(
              auth.url,
              (request) async =>
                  fixtureDanbooruJson(await fixture.respond(request)),
            );
            transport.dio.interceptors.add(
              InterceptorsWrapper(
                onRequest: (request, handler) {
                  if (request.path == '/favorites.json') {
                    fixture.favoriteAttempts.add(_favoriteIds(request));
                  }
                  handler.next(request);
                },
              ),
            );
            ref.onDispose(transport.dispose);
            return transport.dio;
          }
          final dio = fixtureDirectDanbooruDio(auth.url, fixture.respond);
          ref.onDispose(() => dio.close(force: true));
          return dio;
        }),
      ],
    );
    await fixture.harness.pumpUntilFound(tester, find.byType(LatestView));
    fixture.mark('Browse mounted');
    return fixture;
  }

  bool get accountRequested => count('/users/42.json') == 1;
  int count(String path) => requests.where((r) => r.path == path).length;
  List<List<int>> get favoriteIds => [
    for (final request in requests.where(
      (r) => r.path == '/favorites.json' && r.method == 'GET',
    ))
      _favoriteIds(request),
  ];
  static List<int> _favoriteIds(RequestOptions request) =>
      (request.queryParameters['search[post_id]'] as String)
          .split(' ')
          .map(int.parse)
          .toList();

  void mark(String event) {
    events.putIfAbsent(
      event,
      () => tester.binding.clock.now().difference(start).inMilliseconds,
    );
  }

  void printTrace(String mode) =>
      debugPrintSynchronously('Browse fixture ($mode), fake ms: $events');

  List<Map<String, Object>> get page => _pageStartingAt(501);

  List<Map<String, Object>> _pageStartingAt(int firstId) => [
    for (var index = 0; index < pageSize; index++)
      {
        'id': firstId + index,
        'tag_string': switch (index) {
          0 => 'profile_hidden',
          1 => 'server_hidden',
          3 => kCensoredTags.first,
          _ => 'fixture_post',
        },
        'rating': 'g',
        'image_width': 600,
        'image_height': 400,
        'file_ext': 'jpg',
        'preview_file_url': 'https://media.booru.test/$index.jpg',
        'file_url': 'https://media.booru.test/$index.jpg',
      },
  ];

  Map<String, Object> get user => {
    ...fixtureDanbooruProfile(42, profile.login!),
    'level': 20,
    'blacklisted_tags': 'server_hidden',
  };

  Future<Object> respond(RequestOptions request) async {
    requests.add(request);
    mark('${request.path} dispatch');
    final Object payload;
    switch (request.path) {
      case '/posts.json':
        expectSync(request.queryParameters['limit'], pageSize);
        if (request.queryParameters['page'] == 2 &&
            tester.view.physicalSize.width >= 1024) {
          payload = const [];
          break;
        }
        expectSync(request.queryParameters['page'], 1);
        if (request.uri.host == Uri.parse(otherProfile.url).host) {
          expectSync(request.headers['authorization'], isNull);
          payload = _pageStartingAt(701);
        } else {
          expectSync(request.headers['authorization'], isNotNull);
          payload =
              searchPostId != null &&
                  request.queryParameters['tags'] == 'fixture_search'
              ? [
                  _pageStartingAt(searchPostId!).first
                    ..['tag_string'] = 'fixture_post',
                ]
              : await posts.future;
        }
      case '/counts/posts.json':
        payload = {
          'counts': {'posts': pageSize},
        };
      case '/profile.json':
        payload = user;
      case '/users/42.json':
        payload = retryUser ?? await account.future;
      case '/favorites.json':
        expectSync(request.headers['authorization'], isNotNull);
        if (request.method == 'POST') {
          payload = await addFavorite.future;
          break;
        }
        expectSync(request.queryParameters['search[user_id]'], 42);
        payload = searchPostId == null
            ? const []
            : await (favoriteIds.last.length == 1
                      ? searchFavorites
                      : browseFavorites)
                  .future;
      case '/favorites/502.json':
      case '/post_votes.json':
      case '/dmails.json':
      case '/pools.json':
      case '/related_tag.json':
        payload = const [];
      default:
        throw StateError('Unexpected fixture request ${request.path}');
    }
    mark('${request.path} response');
    return payload;
  }

  int get elapsed =>
      tester.binding.clock.now().difference(start).inMilliseconds;

  // Blacklist matching runs on a real worker isolate. Let its completion
  // messages arrive before advancing the next controlled frame.
  Future<bool> waitFor(bool Function() condition, {int frames = 40}) async {
    for (var index = 0; index < frames && !condition(); index++) {
      await pumpFrame();
    }
    return condition();
  }

  Future<void> pumpFrame() async {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
    await tester.pump(const Duration(milliseconds: 50));
  }

  Future<void> openSearch(WidgetTester tester) async {
    await tester.tap(find.byType(HomeSearchBar).hitTestable().first);
    await harness.pumpUntilFound(tester, find.byType(SearchPageScaffold));
  }

  Future<void> selectProfile(String id) async {
    final shell = tester.element(find.byType(AppNavigationShell)) as WidgetRef;
    final controller = shell.read(navigationControllerProvider.notifier);
    expect(
      await harness.pumpUntilComplete(
        tester,
        controller.selectBrowseProfile(id),
      ),
      isTrue,
    );
  }

  Future<void> openSearchFromFollowing() async {
    const following = DestinationId.app(AppDestination.following);
    final shell = tester.element(find.byType(AppNavigationShell)) as WidgetRef;
    final navigation = shell.read(navigationControllerProvider.notifier);
    expect(
      await harness.pumpUntilComplete(
        tester,
        navigation.selectDestination(following),
      ),
      isTrue,
    );
    final page = find.byWidgetPredicate(
      (widget) => widget is NavigationDestinationPage && widget.id == following,
    );
    final ref = tester.element(page) as WidgetRef;
    unawaited(goToSearchPage(ref, tag: 'fixture_search', config: profile));
    await harness.pumpUntilFound(tester, find.byType(SearchPageScaffold));
  }

  Future<void> capture(
    WidgetTester tester,
    String name, {
    bool finishTransition = false,
  }) async {
    final dir = _captureDirectory;
    if (dir == null) return;
    if (finishTransition) await tester.pump(const Duration(milliseconds: 300));
    final boundary =
        _paintKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    await tester.runAsync(() async {
      final image = await boundary.toImage();
      try {
        final bytes = await image.toByteData(format: ImageByteFormat.png);
        File('$dir/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
      } finally {
        image.dispose();
      }
    });
  }
}
