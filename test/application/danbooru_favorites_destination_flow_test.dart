import 'dart:async';
import 'dart:ui' show PointerDeviceKind, SemanticsAction, Tristate;

import 'package:boorusama/boorus/danbooru/client_provider.dart';
import 'package:boorusama/boorus/danbooru/configs/providers.dart';
import 'package:boorusama/boorus/danbooru/danbooru_builder.dart';
import 'package:boorusama/boorus/danbooru/posts/favorites/src/data/providers.dart';
import 'package:boorusama/boorus/danbooru/posts/favorites/src/favorites_page.dart';
import 'package:boorusama/boorus/danbooru/posts/listing/widgets.dart';
import 'package:boorusama/boorus/danbooru/posts/post/providers.dart';
import 'package:boorusama/boorus/danbooru/posts/post/src/danbooru_post_codec.dart';
import 'package:boorusama/boorus/danbooru/posts/search/src/danbooru_search_page.dart';
import 'package:boorusama/boorus/danbooru/users/creator/src/providers/local_providers.dart';
import 'package:boorusama/boorus/danbooru/users/creator/src/types/creator_repository.dart';
import 'package:boorusama/boorus/danbooru/users/creator/types.dart';
import 'package:boorusama/boorus/danbooru/users/user/providers.dart';
import 'package:boorusama/boorus/danbooru/users/user/types.dart';
import 'package:boorusama/core/bookmarks/src/providers/bookmark_provider.dart';
import 'package:boorusama/core/boorus/defaults/widgets.dart';
import 'package:boorusama/core/boorus/engine/providers.dart';
import 'package:boorusama/core/boorus/engine/types.dart';
import 'package:boorusama/core/configs/config/providers.dart';
import 'package:boorusama/core/configs/config/types.dart';
import 'package:boorusama/core/configs/manage/providers.dart';
import 'package:boorusama/core/http/client/coordination.dart';
import 'package:boorusama/core/navigation/app_navigation_shell.dart';
import 'package:boorusama/core/navigation/destination_definition.dart';
import 'package:boorusama/core/navigation/destination_id.dart';
import 'package:boorusama/core/navigation/navigation_catalog_provider.dart';
import 'package:boorusama/core/navigation/navigation_controller.dart';
import 'package:boorusama/core/navigation/profile_context_menu.dart';
import 'package:boorusama/core/debug/providers.dart';
import 'package:boorusama/core/posts/favorites/providers.dart';
import 'package:boorusama/core/posts/favorites/src/data/providers.dart';
import 'package:boorusama/core/posts/favorites/widgets.dart';
import 'package:boorusama/core/posts/listing/providers.dart';
import 'package:boorusama/core/posts/listing/types.dart';
import 'package:boorusama/core/posts/listing/widgets.dart';
import 'package:boorusama/core/posts/post/providers.dart';
import 'package:boorusama/core/posts/post/types.dart';
import 'package:boorusama/core/settings/types.dart';
import 'package:boorusama/core/widgets/multi_select_button.dart';
import 'package:dio/dio.dart';
import 'package:flutter/gestures.dart' show kSecondaryMouseButton;
import 'package:flutter/material.dart'
    show DialogRoute, MaterialPageRoute, Scaffold;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kurumi/kurumi.dart'
    show Kurumi, KurumiContextMenuTile, KurumiDurations, KurumiLikeButton;
import 'package:material_symbols_icons/symbols.dart';
import 'package:selection_mode/selection_mode.dart';

import '../support/boorusama_test_runtime.dart';
import '../support/fakes/danbooru_api_transport.dart';
import 'support/app_flow_driver.dart';
import 'support/app_flow_finders.dart' show bookmarkTile;
import 'support/fake_booru_backend.dart';
import 'support/headless_app_harness.dart';

const _postId = 501;

void main() {
  for (final (paged, empty) in [(true, false), (true, true), (false, false)]) {
    testWidgets(
      'Page two retires only replaced checks (paged $paged, empty $empty)',
      (tester) async {
        final f = await _Fixture.mount(
          tester,
          realControls: true,
          paged: paged,
        );
        final first = await f.request(tester, f.a, 1);
        final grid = f.grid(tester, f.a);
        await f.pick(tester, f.b);
        (await f.request(tester, f.b, 1)).complete([]);
        await f.pick(tester, f.a);
        first.complete(_fullPageStartingWith(_postId));
        await f.harness.settle(tester);
        final checks = f.ref.read(
          favoriteListChecksProvider(f.a.auth).notifier,
        );
        final other = Object();
        checks.state = {
          ...checks.state,
          other: {999: FavoriteVerification.failed},
        };
        bool blocked() =>
            checks.state.values.any((rows) => rows.containsKey(_postId));
        expect(blocked(), isTrue);
        ScrollPosition? position;
        if (paged) {
          expect(grid.pageMode, PageMode.paginated);
          expect(grid.hasNextPage(), isTrue);
          unawaited(grid.goToNextPage());
        } else {
          position = tester
              .state<ScrollableState>(
                find
                    .descendant(
                      of: f.page(f.a),
                      matching: find.byWidgetPredicate(
                        (w) =>
                            w is Scrollable &&
                            w.axisDirection == AxisDirection.down,
                      ),
                    )
                    .first,
              )
              .position;
          position.jumpTo(position.maxScrollExtent);
        }
        (await f.request(tester, f.a, 2)).complete(empty ? [] : [502]);
        await f.harness.settle(tester);
        position?.jumpTo(0);
        await f.harness.settle(tester);
        expect(grid.items.any((post) => post.id == _postId), !paged);
        expect(blocked(), !paged);
        expect(checks.state[other], {999: FavoriteVerification.failed});
        expect(
          find.text('Couldn’t verify favorites'),
          paged ? findsNothing : findsOneWidget,
        );
        if (!empty) {
          expect(f.ref.read(favoriteStatusProvider((f.a.auth, 502))), isTrue);
        }
      },
    );
  }
  for (final held in [false, true]) {
    testWidgets('Failed page replacement retires checks (held $held)', (
      tester,
    ) async {
      final f = await _Fixture.mount(tester, realControls: true, paged: true);
      final gate = f.failedProof = Completer<void>();
      (await f.request(
        tester,
        f.a,
        1,
      )).complete(_fullPageStartingWith(_postId));
      if (!held) gate.complete();
      await f.harness.settle(tester);
      final grid = f.grid(tester, f.a);
      final checks = f.ref.read(favoriteListChecksProvider(f.a.auth).notifier);
      final other = Object();
      checks.state = {
        ...checks.state,
        other: {999: FavoriteVerification.failed},
      };
      FavoriteVerification? status() =>
          f.ref.read(favoriteVerificationProvider((f.a.auth, _postId)));
      expect(
        status(),
        held ? FavoriteVerification.checking : FavoriteVerification.failed,
      );
      unawaited(grid.goToNextPage());
      final page = await f.request(tester, f.a, 2);
      page.response.completeError(
        DioException.badResponse(
          statusCode: 500,
          requestOptions: page.options,
          response: Response(requestOptions: page.options, statusCode: 500),
        ),
      );
      await f.harness.settle(tester);
      final before = status();
      if (held) gate.complete();
      await f.harness.settle(tester);
      expect(grid.items, isEmpty);
      expect([before, status()], [null, null]);
      expect(checks.state[other], {999: FavoriteVerification.failed});
      expect(find.text('Checking favorites…'), findsNothing);
      expect(find.text('Couldn’t verify favorites'), findsNothing);
      expect(f.writes, isEmpty);
    });
  }
  final tile = find.byWidgetPredicate(
    (w) => w is PostGridItem && w.post.id == _postId,
  );
  final quick = find.descendant(
    of: tile,
    matching: find.byType(QuickFavoriteButton),
  );
  final icon = find.descendant(
    of: tile,
    matching: find.byIcon(Symbols.favorite),
  );
  final viewer = find.byType(FavoritePostButton).hitTestable();
  testWidgets(
    'Own refresh corrects a retained Bookmark, Viewer and selection without lookup',
    (tester) async {
      final f = await _Fixture.mount(
        tester,
        realControls: true,
      );
      final h = f.harness;
      final first = await f.request(tester, f.a, 1);
      first.complete([_postId]);
      await h.settle(tester);
      final grid = f.grid(tester, f.a);
      final post = grid.items.first;
      await h.pumpUntilComplete(tester, f.ref.read(bookmarkProvider.future));
      f.bookmarks.postDataCodec = (_) => const DanbooruPostCodec();
      await h.pumpUntilComplete(
        tester,
        f.ref.read(bookmarkProvider.notifier).addBookmark(f.a.auth, post),
      );
      expect(
        f.ref.read(bookmarkProvider).requireValue.storedBookmarkForPost(post),
        isNotNull,
      );
      final favorites = f.ref.read(favoritesProvider(f.a.auth).notifier);
      favorites.observeFavorites({
        _postId: false,
        999: true,
      }, favorites.beginRead());
      final driver = AppFlowDriver(tester: tester, harness: h);
      await driver.openBookmarks();
      final saved = bookmarkTile(postId: _postId, booruId: post.origin.booruId);
      await h.pumpUntilFound(tester, saved);
      await h.settle(tester);
      expect(f.status, isFalse);
      expect(tester.widget<QuickFavoriteButton>(quick.first).isFaved, isFalse);
      await h.pumpUntilComplete(
        tester,
        f.navigation.selectDestination(DestinationId.favorites(f.a.id)),
      );
      await h.settle(tester);
      expect(f.grid(tester, f.a), same(grid));
      final refresh = grid.refresh();
      (await f.request(tester, f.a, 1, after: first)).complete([_postId]);
      await h.pumpUntilComplete(tester, refresh);
      await h.settle(tester);
      expect(f.status, isTrue);
      expect(f.ref.read(favoriteStatusProvider((f.a.auth, 999))), isTrue);
      await h.pumpUntilComplete(
        tester,
        f.navigation.selectDestination(
          const DestinationId.app(AppDestination.bookmarks),
        ),
      );
      await h.settle(tester);
      expect(tester.widget<QuickFavoriteButton>(quick.first).isFaved, isTrue);
      await driver.openBookmarkDetails(
        postId: _postId,
        booruId: post.origin.booruId,
        sourceUrl: post.origin.sourceHost,
      );
      await h.showViewerControls(tester);
      expect(tester.widget<FavoritePostButton>(viewer.first).isFaved, isTrue);
      await driver.goBack();
      await h.settle(tester);
      SelectionMode.of(tester.element(saved.first))
          .enable(initialSelected: [0]);
      await h.settle(tester);
      final remove = find.widgetWithText(MultiSelectButton, 'Unfavorite');
      expect(tester.widget<MultiSelectButton>(remove).onPressed, isNotNull);
      expect(f.favoriteLookups, isEmpty);
      expect(f.writes, isEmpty);
      f.rejectRemoval = false;
      await tester.ensureVisible(remove);
      await tester.tap(remove.hitTestable());
      await h.pumpUntilFound(tester, find.text('Favorites updated'));
      expect(find.text('Favorites updated'), findsOneWidget);
      expect(f.writes, ['DELETE /favorites/501.json']);
      expect(f.writeOwners, [f.a.auth]);
      expect(f.favoriteLookups, isEmpty);
      expect(f.status, isFalse);
      await tester.pump(KurumiDurations.longToast);
    },
  );
  testWidgets(
    'Unresolved Danbooru gesture checks once and preserves newer evidence',
    (tester) async {
      final f = await _Fixture.mount(tester, realControls: true);
      final h = f.harness;
      (await f.request(tester, f.a, 1)).complete([_postId]);
      await h.settle(tester);
      f.ref.invalidate(favoritesProvider(f.a.auth));
      await h.settle(tester);
      final owner = tester.element(f.page(f.a)) as WidgetRef;
      final held = f.heldLookup = Completer<void>();
      owner.toggleFavorite(_postId);
      owner.toggleFavorite(_postId);
      await h.pumpUntil(tester, () => f.favoriteLookups.isNotEmpty);
      final notifier = f.ref.read(favoritesProvider(f.a.auth).notifier);
      final done = notifier.pendingLookup(_postId)!;
      notifier.observeOwnFavorites(
        [_postId],
        notifier.beginRead(),
        owner: f.a.login!,
      );
      held.complete();
      await h.pumpUntilComplete(tester, done);
      await h.settle(tester);
      expect(f.status, isTrue);
      expect(f.favoriteLookups, hasLength(1));
      expect(f.writes, isEmpty);
      f.rejectRemoval = false;
      owner.toggleFavorite(_postId);
      await h.pumpUntilFound(tester, find.text('Removed from favorites'));
      expect(f.writes, ['DELETE /favorites/501.json']);
      expect(f.status, isFalse);
      await tester.pump(KurumiDurations.longToast);
    },
  );
  for (final surface in ['Viewer', 'menu', 'selection']) {
    testWidgets('Unresolved Danbooru $surface never defaults to Add', (
      tester,
    ) async {
      final f = await _Fixture.mount(tester, realControls: true);
      final h = f.harness;
      (await f.request(tester, f.a, 1)).complete([_postId]);
      await h.settle(tester);
      f.ref.invalidate(favoritesProvider(f.a.auth));
      f.failLookup = true;
      await h.settle(tester);
      expect(f.status, isNull);
      if (surface == 'Viewer') {
        await tester.tap(tile.hitTestable().first);
        await h.settle(tester);
        await h.showViewerControls(tester);
        final control = tester.widget<FavoritePostButton>(viewer.first);
        expect(control.isFaved, isNull);
        expect(control.tooltip, 'Check favorite status');
        final semantics = tester.getSemantics(viewer.first).getSemanticsData();
        expect(semantics.tooltip, 'Check favorite status');
        expect(semantics.hasAction(SemanticsAction.tap), isTrue);
        expect(f.favoriteLookups, isEmpty);
        final held = f.heldLookup = Completer<void>();
        await tester.tap(viewer.first);
        await h.pumpUntil(tester, () => f.favoriteLookups.isNotEmpty);
        await tester.tap(viewer.first);
        held.complete();
        await h.pumpUntilFound(
          tester,
          find.text('Couldn’t check favorite status.'),
        );
        await tester.pump(const Duration(milliseconds: 250));
        expect(f.status, isNull);
        expect(f.writes, isEmpty);
        expect(f.favoriteLookups, hasLength(1));
        expect(find.text('Couldn’t check favorite status.'), findsOneWidget);
        await tester.pump(KurumiDurations.shortToast);
        f.failLookup = false;
        f.rejectRemoval = false;
        await tester.tap(viewer.first);
        await h.settle(tester);
        expect(f.status, isFalse);
        expect(f.writes, isEmpty);
        expect(f.favoriteLookups, hasLength(2));
        await tester.tap(viewer.first);
        await h.settle(tester);
        expect(f.writes, ['POST /favorites.json']);
        expect(f.status, isTrue);
      } else {
        if (surface == 'menu') {
          await tester.tap(
            tile.hitTestable().first,
            buttons: kSecondaryMouseButton,
            kind: PointerDeviceKind.mouse,
          );
        } else {
          SelectionMode.of(tester.element(tile.first))
              .enable(initialSelected: [0]);
        }
        await h.settle(tester);
        expect(f.favoriteLookups, hasLength(1));
        expect(f.status, isNull);
        if (surface == 'menu') {
          expect(
            tester
                .widget<KurumiContextMenuTile>(
                  find.widgetWithText(KurumiContextMenuTile, 'Favorite'),
                )
                .enabled,
            isFalse,
          );
        } else {
          expect(
            tester
                .widget<MultiSelectButton>(
                  find.widgetWithText(MultiSelectButton, 'Favorite'),
                )
                .onPressed,
            isNull,
          );
        }
        expect(f.writes, isEmpty);
      }
    });
  }
  for (final cover in [
    'foreground',
    'search',
    'root',
    'picker',
    'modal',
    'returned',
  ]) {
    for (final (menu, reject, throwing) in [
      if (cover != 'picker') ...[
        (false, true, false),
        (true, true, false),
        (true, false, false),
      ],
      (true, true, true),
    ]) {
      testWidgets(
        'Favorite feedback on $cover (menu $menu, reject $reject, throws $throwing)',
        (tester) async {
          final f = await _Fixture.mount(
            tester,
            realControls: true,
            throwOnRejection: throwing,
          );
          final h = f.harness;
          (await f.request(
            tester,
            f.a,
            1,
          )).complete(_fullPageStartingWith(_postId));
          await h.settle(tester);
          final owner = tester.element(f.page(f.a));
          final route = ModalRoute.of(owner)!;
          final local = Navigator.of(owner);
          final root = Navigator.of(owner, rootNavigator: true);
          final gate = f.heldWrite = Completer<void>();
          f.rejectRemoval = reject;
          if (menu) {
            await tester.tap(
              tile.hitTestable().first,
              buttons: kSecondaryMouseButton,
              kind: PointerDeviceKind.mouse,
            );
            final remove = find.text('Unfavorite').hitTestable();
            await h.pumpUntilFound(tester, remove);
            await tester.tap(remove);
          } else {
            await tester.tap(icon.hitTestable().first);
          }
          await h.pumpUntil(tester, () => f.writes.isNotEmpty);
          await h.settle(tester);
          expect(find.byType(KurumiContextMenuTile), findsNothing);
          expect(f.status, isFalse);
          if (cover == 'search') {
            await tester.tap(find.byIcon(Symbols.search).hitTestable());
            await h.pumpUntilFound(tester, find.byType(DanbooruSearchPage));
            expect(
              Navigator.of(tester.element(find.byType(DanbooruSearchPage))),
              same(local),
            );
          } else if (cover == 'root') {
            root.push<void>(
              MaterialPageRoute<void>(
                builder: (_) => const Center(child: Text('Root cover')),
              ),
            );
            await h.pumpUntilFound(tester, find.text('Root cover'));
          } else if (cover == 'picker') {
            await f.pick(tester, f.b);
            (await f.request(tester, f.b, 1)).complete([502]);
          }
          await h.settle(tester);
          if (cover == 'modal' || cover == 'returned') {
            root.push<void>(
              DialogRoute<void>(
                context: owner,
                builder: (_) => const Center(child: Text('Dialog cover')),
              ),
            );
            if (cover == 'returned') {
              await h.pumpUntilFound(tester, find.text('Dialog cover'));
              root.pop();
            }
          }
          final visible = cover == 'foreground' || cover == 'returned';
          expect(route.isCurrent, cover != 'search');
          gate.complete();
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 300));
          expect(f.status, reject);
          expect(f.favoriteLogs, [
            if (reject) 'Favorite update not confirmed. Retry the action.',
          ]);
          expect(
            find.text('Failed to update favorites. Try again.'),
            reject && !throwing && visible ? findsOneWidget : findsNothing,
          );
          expect(
            find.text('Could not complete the post action. Try again.'),
            throwing && visible ? findsOneWidget : findsNothing,
          );
          expect(
            find.text('Favorites updated'),
            !reject && visible ? findsOneWidget : findsNothing,
          );
          if (menu && !reject && visible) {
            expect(
              tester
                  .getBottomLeft(
                    find.byKey(const ValueKey('kurumi-success-toast')),
                  )
                  .dy,
              lessThan(
                tester
                    .getTopLeft(
                      find.byKey(
                        const ValueKey('navigation-panel-translation'),
                      ),
                    )
                    .dy,
              ),
            );
          }
          if (cover == 'search') local.pop();
          if (cover == 'root' || cover == 'modal') root.pop();
          if (cover == 'picker') await f.pick(tester, f.a);
          // The generic post-action error uses Kurumi's four-second default.
          await tester.pump(const Duration(seconds: 4));
          await h.settle(tester);
          expect(route.isCurrent, isTrue);
          expect(tester.widget<Icon>(icon.first).fill, reject ? 1 : 0);
          expect(f.writes, ['DELETE /favorites/501.json']);
        },
      );
    }
  }
  for (final (remove, reject, repeat) in [
    (true, true, true),
    (true, false, true),
    (true, true, false),
    (true, false, false),
    (false, false, true),
    (false, true, true),
  ]) {
    testWidgets(
      'Bulk intent stays fixed (remove $remove, reject $reject, repeat $repeat)',
      (tester) async {
        final f = await _Fixture.mount(tester, realControls: true);
        final h = f.harness;
        (await f.request(
          tester,
          f.a,
          1,
        )).complete(_fullPageStartingWith(_postId));
        await h.settle(tester);
        final notifier = f.ref.read(favoritesProvider(f.a.auth).notifier);
        if (!remove) {
          notifier.observeFavorites({
            501: false,
            1000: false,
          }, notifier.beginRead());
        }
        SelectionMode.of(tester.element(tile.first))
            .enable(initialSelected: [0, 1]);
        await h.settle(tester);
        final label = remove ? 'Unfavorite' : 'Favorite';
        final button = find.widgetWithText(MultiSelectButton, label);
        final before = tester.widget<MultiSelectButton>(button);
        final center = tester.getCenter(button);
        final focus = Focus.of(tester.element(find.text(label)));
        focus.requestFocus();
        await tester.pump();
        expect(focus.hasFocus, isTrue);
        f.rejectRemoval = false;
        final gate = f.heldSecond = Completer<void>();
        before.onPressed!();
        if (repeat) before.onPressed!();
        await h.pumpUntil(tester, () => f.writes.length >= 2);
        await h.settle(tester);
        expect(
          f.writes,
          remove
              ? ['DELETE /favorites/501.json', 'DELETE /favorites/1000.json']
              : ['POST /favorites.json', 'POST /favorites.json'],
        );
        expect(f.status, !remove);
        expect(tester.getCenter(button), center);
        final held = tester.widget<MultiSelectButton>(button);
        expect((held.icon as Icon).icon, (before.icon as Icon).icon);
        expect(held.onPressed, isNull);
        final semantics = tester.getSemantics(button).getSemanticsData();
        expect(
          semantics.label,
          remove ? 'Removing favorites' : 'Adding favorites',
        );
        expect(semantics.hasAction(SemanticsAction.tap), isFalse);
        expect(f.favoriteLogs, isEmpty);
        if (repeat) {
          await tester.tapAt(center);
          await tester.sendKeyEvent(LogicalKeyboardKey.enter);
          await tester.sendKeyEvent(LogicalKeyboardKey.space);
          await h.settle(tester);
        }
        expect(f.writes, hasLength(2));
        expect(f.favoriteLogs, isEmpty);
        f.rejectRemoval = reject;
        gate.complete();
        await h.settle(tester);
        expect(f.writes, hasLength(2));
        expect(
          f.ref.read(favoriteStatusProvider((f.a.auth, 1000))),
          reject ? remove : !remove,
        );
        await tester.pump(KurumiDurations.longToast);
        await h.settle(tester);
        if (reject) {
          f.rejectRemoval = false;
          await tester.tap(button);
          await h.settle(tester);
          expect(f.writes, hasLength(3));
          expect(
            f.writes.last,
            remove ? 'DELETE /favorites/1000.json' : 'POST /favorites.json',
          );
          await tester.pump(KurumiDurations.longToast);
        }
        expect(f.status, !remove);
        expect(f.ref.read(favoriteStatusProvider((f.a.auth, 1000))), !remove);
        expect(find.text(remove ? 'Favorite' : 'Unfavorite'), findsOneWidget);
      },
    );
  }
  for (final secondController in [false, true]) {
    testWidgets(
      'A held selection cannot own a new session (second controller $secondController)',
      (tester) async {
        final f = await _Fixture.mount(tester, realControls: true);
        final h = f.harness;
        (await f.request(
          tester,
          f.a,
          1,
        )).complete(_fullPageStartingWith(_postId));
        await h.settle(tester);
        final selection = SelectionMode.of(tester.element(tile.first));
        selection.enable(initialSelected: [0, 1]);
        await h.settle(tester);
        final gate = f.heldSecond = Completer<void>();
        f.rejectRemoval = false;
        await tester.tap(find.text('Unfavorite'));
        await h.pumpUntil(tester, () => f.writes.length == 2);
        await h.settle(tester);
        if (secondController) {
          final other = SelectionModeController(
            initialEnabled: true,
            initialSelected: {2, 3},
          );
          addTearDown(other.dispose);
          final grid = f.grid(tester, f.a);
          Navigator.of(tester.element(tile.first)).push<void>(
            MaterialPageRoute<void>(
              builder: (_) => Scaffold(
                body: SelectionMode(
                  controller: other,
                  child: DefaultMultiSelectionActions(postController: grid),
                ),
              ),
            ),
          );
          await h.settle(tester);
          await tester.tap(find.text('Unfavorite'));
          await h.pumpUntilFound(tester, find.text('Favorites updated'));
          expect(f.writes.skip(2), [
            for (final post in grid.items.skip(2).take(2))
              'DELETE /favorites/${post.id}.json',
          ]);
          await tester.pump(KurumiDurations.longToast);
        } else {
          selection
            ..disable()
            ..enable(initialSelected: [0, 1]);
        }
        f.rejectRemoval = true;
        gate.complete();
        await h.settle(tester);
        expect(find.textContaining('1 of 2 updated'), findsNothing);
        expect(find.text('Favorites updated'), findsNothing);
        expect(
          tester
              .widget<MultiSelectButton>(
                find.widgetWithText(MultiSelectButton, 'Favorite'),
              )
              .onPressed,
          isNotNull,
        );
        expect(f.status, isFalse);
        expect(f.ref.read(favoriteStatusProvider((f.a.auth, 1000))), isTrue);
        expect(f.favoriteLogs, hasLength(1));
      },
    );
  }
  for (final (throwing, reselect) in [
    (false, false),
    (true, false),
    (false, true),
  ]) {
    testWidgets(
      'Partial removal retry (throws $throwing, reselect $reselect)',
      (tester) async {
        final f = await _Fixture.mount(
          tester,
          realControls: true,
          throwOnRejection: throwing,
        );
        final h = f.harness;
        (await f.request(
          tester,
          f.a,
          1,
        )).complete(_fullPageStartingWith(_postId));
        await h.settle(tester);
        final selection = SelectionMode.of(tester.element(tile.first));
        selection.enable(initialSelected: [0, 1]);
        await h.settle(tester);
        f.rejectRemoval = false;
        f.rejectSecond = true;
        final remove = find.text('Unfavorite').hitTestable();
        await tester.tap(remove);
        await h.settle(tester);
        expect(f.writes, [
          'DELETE /favorites/501.json',
          'DELETE /favorites/1000.json',
        ]);
        expect(f.status, isFalse);
        expect(f.ref.read(favoriteStatusProvider((f.a.auth, 1000))), isTrue);
        expect(remove, findsOneWidget);
        final toast = find.text(
          '1 of 2 updated. Couldn’t remove the remaining favorite. Try again.',
        );
        expect(toast, findsOneWidget);
        expect(
          tester.getBottomLeft(toast).dy,
          lessThan(tester.getTopLeft(remove).dy - 56),
        );
        expect(f.favoriteLogs, [
          'Favorite update not confirmed. Retry the action.',
        ]);
        expect(
          f.ref
              .read(appLoggerProvider)
              .logs
              .singleWhere((e) => e.serviceName == 'Favorites')
              .sensitiveMessage,
          isNull,
        );
        await tester.pump(KurumiDurations.longToast);
        await h.settle(tester);
        f.rejectSecond = false;
        if (reselect) {
          // A new selection can contain exactly the same targets before a rebuild.
          selection
            ..disable()
            ..enable(initialSelected: [0, 1]);
          await h.settle(tester);
          await tester.tap(find.text('Favorite').hitTestable());
          await h.pumpUntilFound(tester, find.text('Favorites updated'));
          expect(f.writes, [
            'DELETE /favorites/501.json',
            'DELETE /favorites/1000.json',
            'POST /favorites.json',
          ]);
          expect(f.status, isTrue);
          await tester.pump(KurumiDurations.longToast);
          return;
        }
        await tester.tap(remove);
        await h.pumpUntilFound(tester, find.text('Favorites updated'));
        expect(f.writes, [
          'DELETE /favorites/501.json',
          'DELETE /favorites/1000.json',
          'DELETE /favorites/1000.json',
        ]);
        expect(f.ref.read(favoriteStatusProvider((f.a.auth, 1000))), isFalse);
        expect(find.text('Favorite').hitTestable(), findsOneWidget);
        await tester.pump(KurumiDurations.longToast);
      },
    );
  }
  testWidgets(
    'Unfavorite resumes only unfinished rows after verification clears',
    (tester) async {
      final f = await _Fixture.mount(tester, realControls: true);
      final h = f.harness;
      (await f.request(
        tester,
        f.a,
        1,
      )).complete(_fullPageStartingWith(_postId));
      await h.settle(tester);
      SelectionMode.of(tester.element(tile.first))
          .enable(initialSelected: [0, 1]);
      await h.settle(tester);
      final gate = f.heldWrite = Completer<void>();
      f.rejectRemoval = false;
      await tester.tap(find.text('Unfavorite').hitTestable().first);
      await h.pumpUntil(tester, () => f.writes.isNotEmpty);
      final checks = f.ref.read(favoriteListChecksProvider(f.a.auth).notifier);
      final owner = Object();
      checks.state = {
        ...checks.state,
        owner: {1000: FavoriteVerification.failed},
      };
      gate.complete();
      await h.pumpUntilFound(
        tester,
        find.text('1 of 2 updated. Couldn’t verify favorites'),
      );
      expect(f.status, isFalse);
      expect(f.ref.read(favoriteStatusProvider((f.a.auth, 1000))), isTrue);
      checks.state = {...checks.state}..remove(owner);
      await tester.pump(KurumiDurations.longToast);
      await h.settle(tester);
      expect(f.writes, ['DELETE /favorites/501.json']);
      expect(find.text('Unfavorite').hitTestable(), findsOneWidget);
      await tester.tap(find.text('Unfavorite').hitTestable());
      await h.pumpUntilFound(tester, find.text('Favorites updated'));
      expect(f.writes, [
        'DELETE /favorites/501.json',
        'DELETE /favorites/1000.json',
      ]);
      expect(f.status, isFalse);
      expect(f.ref.read(favoriteStatusProvider((f.a.auth, 1000))), isFalse);
      expect(find.text('Favorite').hitTestable(), findsOneWidget);
      await tester.pump(KurumiDurations.longToast);
    },
  );
  for (final compact in [true, false]) {
    final size = compact ? const Size(320, 640) : const Size(1024, 720);
    Future<_Fixture> mount(WidgetTester tester) {
      tester.platformDispatcher.textScaleFactorTestValue = compact ? 2 : 1;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      return _Fixture.mount(tester, size: size, realControls: true);
    }

    for (final fromMenu in [false, true]) {
      testWidgets(
        'Retained favorite ${fromMenu ? 'menu' : 'grid'} failure belongs '
        'only to Alice at $size',
        (tester) async {
          final f = await mount(tester);
          final h = f.harness;
          (await f.request(tester, f.a, 1)).complete(
            _fullPageStartingWith(_postId),
          );
          await h.settle(tester);
          final grid = f.grid(tester, f.a);
          final oldTap = tester
              .widget<KurumiLikeButton>(
                find.descendant(
                  of: quick.first,
                  matching: find.byType(KurumiLikeButton),
                ),
              )
              .onTap!;
          final held = f.heldWrite = Completer<void>();
          VoidCallback? queuedMenu;
          if (fromMenu) {
            await tester.tap(
              tile.hitTestable().first,
              buttons: kSecondaryMouseButton,
              kind: PointerDeviceKind.mouse,
            );
            final remove = find.text('Unfavorite').hitTestable();
            await h.pumpUntilFound(tester, find.text('Unfavorite'));
            await tester.ensureVisible(find.text('Unfavorite'));
            await h.pumpUntilFound(tester, remove);
            queuedMenu = tester
                .widget<KurumiContextMenuTile>(
                  find.widgetWithText(KurumiContextMenuTile, 'Unfavorite'),
                )
                .onTap!;
            await tester.tap(remove);
          } else {
            await tester.tap(icon.hitTestable().first);
          }
          await h.pumpUntil(tester, () => f.writes.isNotEmpty);
          expect(f.status, isFalse);
          await h.settle(tester);
          expect(find.text('Unfavorite'), findsNothing);

          await f.pick(tester, f.b);
          (await f.request(
            tester,
            f.b,
            1,
          )).complete(_fullPageStartingWith(502));
          await h.settle(tester);
          expect(f.grid(tester, f.a), same(grid));
          final ref = tester.element(f.page(f.a)) as WidgetRef;
          expect(ref.readConfigAuth, f.a.auth);
          expect(f.statusFor(f.b), isNull);
          expect(f.ref.read(favoriteStatusProvider((f.b.auth, 502))), isTrue);
          Kurumi.showSuccessToast(
            tester.element(f.page(f.b)),
            'Bob feedback',
            duration: KurumiDurations.longToast,
          );
          await h.settle(tester);
          expect(find.text('Bob feedback'), findsOneWidget);
          held.complete();
          await h.pumpUntil(tester, () => f.status ?? false);
          await h.settle(tester);
          expect(f.favoriteLogs, [
            'Favorite update not confirmed. Retry the action.',
          ]);
          expect(
            find.text('Failed to update favorites. Try again.'),
            findsNothing,
          );
          // Simulate an already queued gesture on the retained grid.
          expect(await oldTap(true), isNull);
          queuedMenu?.call();
          await h.settle(tester);
          expect(find.text('Bob feedback'), findsOneWidget);
          await tester.pump(KurumiDurations.longToast);
          expect(f.writes, ['DELETE /favorites/501.json']);
          expect(f.writeOwners, [f.a.auth]);
          expect(f.statusFor(f.b), isNull);
          expect(f.ref.read(favoriteStatusProvider((f.b.auth, 502))), isTrue);

          await f.pick(tester, f.a);
          await h.settle(tester);
          expect(f.grid(tester, f.a), same(grid));
          expect(tester.widget<Icon>(icon.first).fill, 1);
          expect(
            tester.getSemantics(icon.first).getSemanticsData().label,
            'Unfavorite',
          );
          expect(
            find.text('Failed to update favorites. Try again.'),
            findsNothing,
          );
          expect(f.favoriteLookups, isEmpty);
        },
      );
    }
    testWidgets(
      'Rejected grid and Viewer removals stay filled and retry at $size',
      (tester) async {
        final f = await mount(tester);
        final h = f.harness;
        (await f.request(
          tester,
          f.a,
          1,
        )).complete(_fullPageStartingWith(_postId));
        await h.settle(tester);
        expect(f.status, isTrue);
        await tester.tap(icon.hitTestable().first);
        await h.settle(tester);
        expect(f.status, isTrue);
        expect(tester.widget<Icon>(icon.first).fill, 1);
        expect(
          find.text('Failed to update favorites. Try again.'),
          findsOneWidget,
        );
        final before = tester.getSemantics(icon.first).getSemanticsData();
        expect(before.label, 'Unfavorite');
        expect(before.flagsCollection.isToggled, Tristate.isTrue);
        expect(tester.getSize(quick.first), const Size.square(48));
        await tester.pump(KurumiDurations.longToast);
        await tester.tap(tile.hitTestable().first);
        await h.settle(tester);
        await h.showViewerControls(tester);
        await h.settle(tester);
        expect(tester.widget<FavoritePostButton>(viewer.first).isFaved, isTrue);
        expect(tester.getSize(viewer.first), const Size.square(48));
        await tester.tap(viewer.first);
        await h.settle(tester);
        expect(tester.widget<FavoritePostButton>(viewer.first).isFaved, isTrue);
        expect(
          find.text('Failed to update favorites. Try again.'),
          findsOneWidget,
        );
        await tester.pump(KurumiDurations.longToast);
        f.rejectRemoval = false;
        await tester.tap(viewer.first);
        await h.settle(tester);
        await tester.binding.handlePopRoute();
        await h.settle(tester);
        expect(tester.widget<Icon>(icon.first).fill, 0);
        final after = tester.getSemantics(icon.first).getSemanticsData();
        expect(after.label, 'Favorite');
        expect(after.flagsCollection.isToggled, Tristate.isFalse);
        expect(f.writes, List.filled(3, 'DELETE /favorites/501.json'));
        expect(f.favoriteLookups, isEmpty);
      },
    );
    testWidgets(
      'Failed self verification blocks stale actions until Retry at $size',
      (tester) async {
        final f = await mount(tester);
        final h = f.harness;
        final proof = Completer<void>();
        f.failedProof = proof;
        final initial = await f.request(tester, f.a, 1);
        initial.complete(_fullPageStartingWith(_postId));
        await h.settle(tester);
        expect(find.text('Checking favorites…'), findsOneWidget);
        expect(
          tester.widget<QuickFavoriteButton>(quick.first).enabled,
          isFalse,
        );
        proof.complete();
        await h.settle(tester);
        expect(find.text('Couldn’t verify favorites'), findsOneWidget);
        expect(f.favoriteLogs, ['List verification failed. Retry Favorites.']);
        expect(find.byTooltip('Choose a Profile · Alice'), findsOneWidget);
        expect(
          tester.widget<QuickFavoriteButton>(quick.first).enabled,
          isFalse,
        );
        await tester.tap(tile.hitTestable().first);
        await h.settle(tester);
        await h.showViewerControls(tester);
        await h.settle(tester);
        expect(
          tester.widget<FavoritePostButton>(viewer.first).enabled,
          isFalse,
        );
        await tester.binding.handlePopRoute();
        await h.settle(tester);
        await tester.tap(find.text('Retry').hitTestable().first);
        (await f.request(
          tester,
          f.a,
          1,
          after: initial,
        )).complete(_fullPageStartingWith(_postId));
        await h.settle(tester);
        expect(find.text('Couldn’t verify favorites'), findsNothing);
        expect(tester.widget<QuickFavoriteButton>(quick.first).enabled, isTrue);
        expect(f.status, isTrue);
        expect(f.statusFor(f.b), isNull);
        expect(f.writes, isEmpty);
        expect(f.favoriteLookups, isEmpty);
      },
    );
  }
  for (final (page, returnBeforeResponse) in [
    (1, false),
    (1, true),
    (2, false),
    (2, true),
  ]) {
    testWidgets(
      'Favorites page $page rejects evidence after '
      '${returnBeforeResponse ? 'A → B → A' : 'A → B'}',
      (tester) async {
        final fixture = await _Fixture.mount(tester);
        final initial = await fixture.request(tester, fixture.a, 1);
        final grid = fixture.grid(tester, fixture.a);
        ScrollPosition? position;
        if (page == 2) {
          initial.complete(_fullPageStartingWith(502));
          await fixture.harness.pumpUntil(
            tester,
            () => grid.hasLoadedPage && !grid.refreshing,
            description: 'the first Favorites page to finish loading',
          );
          expect(grid.items.first.id, 502);
          expect(grid.page, 1);
          expect(grid.pageMode, PageMode.infinite);
          expect(grid.hasMore, isTrue);
          final scrollable = find
              .descendant(
                of: fixture.page(fixture.a),
                matching: find.byWidgetPredicate(
                  (widget) =>
                      widget is Scrollable &&
                      widget.axisDirection == AxisDirection.down,
                ),
              )
              .first;
          position = tester.state<ScrollableState>(scrollable).position;
          position.jumpTo(position.maxScrollExtent);
        }
        final held = page == 1
            ? initial
            : await fixture.request(tester, fixture.a, 2);
        position?.jumpTo(0);

        await fixture.pick(tester, fixture.b);
        final bRequest = await fixture.request(tester, fixture.b, 1);
        bRequest.complete([]);
        if (returnBeforeResponse) await fixture.pick(tester, fixture.a);

        // GoRouter retains the old Navigator and its account-specific scope.
        expect(fixture.grid(tester, fixture.a), same(grid));
        final oldRef = tester.element(fixture.page(fixture.a)) as WidgetRef;
        expect(oldRef.readConfigAuth, fixture.a.auth);
        expect(fixture.status, isFalse);

        held.complete(page == 1 ? _fullPageStartingWith(_postId) : [_postId]);
        if (page == 2) {
          await fixture.harness.pumpUntil(tester, () => !grid.loadingMore);
        } else {
          await fixture.harness.pumpUntil(tester, () => !grid.refreshing);
        }
        expect(fixture.status, isFalse);
        expect(fixture.statusFor(fixture.b), isNull);

        if (!returnBeforeResponse) await fixture.pick(tester, fixture.a);
        await fixture.harness.settle(tester);
        expect(find.text('Couldn’t verify favorites'), findsOneWidget);
        await tester.sendKeyEvent(LogicalKeyboardKey.f5);
        final current = await fixture.request(
          tester,
          fixture.a,
          1,
          after: initial,
        );
        current.complete(_fullPageStartingWith(_postId));
        await fixture.harness.pumpUntil(
          tester,
          () => grid.hasLoadedPage && !grid.refreshing,
        );
        expect(fixture.status, isTrue);
        expect(fixture.favoriteLookups, isEmpty);
        expect(fixture.pages.length, page + 2);
      },
    );
  }

  testWidgets('removing a retained Favorites branch cancels its held read', (
    tester,
  ) async {
    final fixture = await _Fixture.mount(tester);
    final held = await fixture.request(tester, fixture.a, 1);
    await fixture.pick(tester, fixture.b);
    (await fixture.request(tester, fixture.b, 1)).complete([]);

    fixture.revokeEligibility(fixture.a);
    await fixture.harness.pumpUntil(
      tester,
      () => fixture.page(fixture.a).evaluate().isEmpty,
    );
    expect(held.context.cancelToken?.isCancelled, isTrue);
    held.complete([_postId]);
    await fixture.harness.settle(tester);

    expect(fixture.status, isFalse);
    expect(fixture.statusFor(fixture.b), isNull);
    expect(fixture.favoriteLookups, isEmpty);
  });
}

// Keep the viewport far from the automatic continuation threshold. Page two
// in this fixture is a deliberate user continuation, not a layout fill.
List<int> _fullPageStartingWith(int id) => [
  id,
  for (var index = 0; index < 79; index++) 1000 + index,
];

class _FavoritesBuilder extends BaseBooruBuilder {
  @override
  FavoritesPageBuilder get favoritesPageBuilder =>
      (_) => const DanbooruFavoritesPage();
}

class _Fixture {
  _Fixture() {
    a = backend.config.copyWith(
      name: 'Alice',
      login: 'alice',
      apiKey: 'fixture',
    );
    b = backend.configB.copyWith(
      name: 'Bob',
      url: backend.config.url,
      login: 'bob',
      apiKey: 'fixture',
    );
  }

  static Future<_Fixture> mount(
    WidgetTester tester, {
    Size size = const Size(390, 844),
    bool realControls = false,
    bool paged = false,
    bool throwOnRejection = false,
  }) async {
    final fixture = _Fixture();
    final profiles = [fixture.a, fixture.b];
    fixture.harness = await HeadlessAppHarness.mount(
      tester,
      booruBackend: fixture.backend,
      viewportSize: size,
      runtime: fixture.backend.createRuntime(
        settings: paged
            ? Settings.defaultSettings.copyWith(
                listing: Settings.defaultSettings.listing.copyWith(
                  pageMode: PageMode.paginated,
                ),
              )
            : null,
        configs: profiles,
        bookmarkRepository: fixture.bookmarks,
        booruConfigRepository: MemoryBooruConfigRepository(configs: profiles),
      ),
      additionalOverrides: [
        booruBuilderProvider.overrideWith(
          (_, _) => realControls ? DanbooruBuilder() : _FavoritesBuilder(),
        ),
        if (realControls)
          danbooruCreatorRepoProvider.overrideWith(
            (_, _) => Future.value(_NoCreators()),
          ),
        if (realControls)
          booruPostPresentationProvider.overrideWith(
            (_, _) => const DanbooruPostGridPresentation(),
          ),
        if (realControls)
          booruLoginDetailsProvider.overrideWith(
            (ref, auth) => ref.watch(danbooruLoginDetailsProvider(auth)),
          ),
        navigationCapabilitiesProvider.overrideWith(
          (ref) => [
            for (final profile in ref.watch(booruConfigProvider))
              ProfileNavigationCapabilities(
                profileId: profile.id,
                caption: profile.name,
                profileIcon: profile.url,
                tools: [],
                favorites: ref.watch(fixture.ineligible).contains(profile.id)
                    ? NavigationAvailability.requiresAccount
                    : NavigationAvailability.available,
              ),
          ],
        ),
        originAwarePostRepoProvider.overrideWith(
          (ref, config) => OriginAwarePostRepository.fromConfig(
            delegate: ref.watch(danbooruPostRepoProvider(config.search)),
            config: config,
          ),
        ),
        favoriteRepoProvider.overrideWith((ref, auth) {
          final repo = ref.watch(danbooruFavoriteRepoProvider(auth));
          if (!throwOnRejection) return repo;
          return FavoriteRepositoryBuilder(
            canFavorite: repo.canFavorite,
            add: repo.addToFavorites,
            filter: repo.filterFavoritedPosts,
            remove: (id) async {
              if (!await repo.removeFromFavorites(id)) {
                throw StateError('unconfirmed');
              }
              return true;
            },
          );
        }),
        danbooruCurrentUserProvider.overrideWith(
          (ref, auth) => Future.value(
            UserSelf(
              id: auth == fixture.a.auth ? 42 : 43,
              name: auth.login!,
              level: UserLevel.member,
              blacklistedTags: const {},
            ),
          ),
        ),
        danbooruDioProvider.overrideWith((ref, auth) {
          final dio = fixtureDirectDanbooruDio(
            auth.url,
            (request) => fixture._respond(auth, request),
          );
          ref.onDispose(() => dio.close(force: true));
          return dio;
        }),
      ],
    );
    final shell = find.byType(AppNavigationShell);
    await fixture.harness.pumpUntilFound(tester, shell);
    fixture.ref = tester.element(shell) as WidgetRef;
    final favorites = fixture.ref.read(
      favoritesProvider(fixture.a.auth).notifier,
    );
    favorites.observeFavorites({_postId: false}, favorites.beginRead());
    expect(fixture.status, isFalse);
    expect(
      await fixture.harness.pumpUntilComplete(
        tester,
        fixture.navigation.selectFavoritesProfile(
          fixture.a.id,
          profiles.map((profile) => profile.id).toList(),
        ),
      ),
      isTrue,
    );
    return fixture;
  }

  final backend = FakeBooruBackend();
  final bookmarks = MemoryBookmarkRepository();
  final ineligible = StateProvider<Set<String>>((_) => {});
  final pages = <_Request>[];
  final writes = <String>[];
  List<String> get favoriteLogs => ref
      .read(appLoggerProvider)
      .logs
      .where((entry) => entry.serviceName == 'Favorites')
      .map((entry) => entry.message)
      .toList();
  final writeOwners = <BooruConfigAuth>[];
  Completer<void>? heldWrite;
  Completer<void>? heldSecond;
  Completer<void>? failedProof;
  Completer<void>? heldLookup;
  var failLookup = false;
  var rejectRemoval = true;
  var rejectSecond = false;
  final favoriteLookups = <String>[];
  late final BooruConfig a;
  late final BooruConfig b;
  late final HeadlessAppHarness harness;
  late final WidgetRef ref;
  NavigationController get navigation =>
      ref.read(navigationControllerProvider.notifier);

  void revokeEligibility(BooruConfig profile) =>
      ref.read(ineligible.notifier).state = {profile.id};

  bool? get status => statusFor(a);

  bool? statusFor(BooruConfig profile) =>
      ref.read(favoriteStatusProvider((profile.auth, _postId)));

  Finder page(BooruConfig profile) => find.byWidgetPredicate(
    (widget) =>
        widget is DanbooruFavoritesPageInternal &&
        widget.username == profile.login,
    skipOffstage: false,
  );

  PostGridController<Post> grid(WidgetTester tester, BooruConfig profile) =>
      tester
          .widget<PostGrid<Post>>(
            find.descendant(
              of: page(profile),
              matching: find.byType(PostGrid<Post>, skipOffstage: false),
              skipOffstage: false,
            ),
          )
          .controller;

  Future<void> pick(WidgetTester tester, BooruConfig profile) async {
    final picker = find.byType(ProfileContextMenuButton).hitTestable();
    await harness.pumpUntilFound(tester, picker);
    await tester.tap(picker);
    final label = find.text(profile.name).hitTestable();
    await harness.pumpUntilFound(tester, label);
    await tester.tap(label);
    await harness.pumpUntil(
      tester,
      () =>
          navigation.binding!.currentDestination ==
          DestinationId.favorites(profile.id),
    );
  }

  Future<_Request> request(
    WidgetTester tester,
    BooruConfig profile,
    int number, {
    _Request? after,
  }) async {
    _Request? found() => pages
        .skip(after == null ? 0 : pages.indexOf(after) + 1)
        .where(
          (page) =>
              page.auth == profile.auth &&
              page.options.queryParameters['page'] == number,
        )
        .firstOrNull;
    await harness.pumpUntil(
      tester,
      () => found() != null,
      description: 'a Favorites request for ${profile.login}, page $number',
    );
    final result = found()!;
    expect(result.options.queryParameters['tags'], 'ordfav:${profile.login}');
    return result;
  }

  Future<Object?> _respond(
    BooruConfigAuth auth,
    RequestOptions options,
  ) async {
    if (options.method == 'DELETE' || options.method == 'POST') {
      writes.add('${options.method} ${options.path}');
      writeOwners.add(auth);
      if (writes.length == 2 && heldSecond != null) await heldSecond!.future;
      if (heldWrite case final gate?) await gate.future;
      if (rejectRemoval ||
          (rejectSecond && options.path == '/favorites/1000.json')) {
        throw DioException.badResponse(
          statusCode: 500,
          requestOptions: options,
          response: Response(requestOptions: options, statusCode: 500),
        );
      }
      return {};
    }
    expectSync(options.method, 'GET');
    if (options.path == '/posts.json' &&
        options.queryParameters['tags'] == 'ordfav:${auth.login}') {
      final page = _Request(auth, options, ApiRequestContext.current());
      pages.add(page);
      return page.response.future;
    }

    if (options.path == '/profile.json') {
      final proof = failedProof;
      if (auth == a.auth && proof != null) {
        failedProof = null;
        await proof.future;
        throw DioException.badResponse(
          statusCode: 401,
          requestOptions: options,
          response: Response(requestOptions: options, statusCode: 401),
        );
      }
      return fixtureDanbooruProfile(auth == a.auth ? 42 : 43, auth.login!);
    }
    if (options.path == '/favorites.json') {
      favoriteLookups.add(auth.url);
      await heldLookup?.future;
      if (failLookup) {
        throw DioException.connectionError(
          requestOptions: options,
          reason: 'offline',
        );
      }
    }
    expectSync(
      options.path,
      isIn([
        '/posts.json',
        '/favorites.json',
        '/post_votes.json',
        '/dmails.json',
        '/explore/posts/searches.json',
      ]),
    );
    return [];
  }
}

class _Request {
  _Request(this.auth, this.options, this.context);
  final BooruConfigAuth auth;
  final RequestOptions options;
  final ApiRequestContext context;
  final response = Completer<List<Map<String, Object>>>();

  void complete(List<int> ids) => response.complete(
    [
      for (final id in ids)
        {
          'id': id,
          'file_ext': 'jpg',
          'file_url': 'https://headless.booru.test/$id.jpg',
          'preview_file_url': 'https://headless.booru.test/$id.jpg',
          'image_width': 100,
          'image_height': 100,
        },
    ],
  );
}

class _NoCreators implements CreatorRepository {
  @override
  Future<List<Creator>> getCreatorsByIdStringComma(
    String ids, {
    CancelToken? cancelToken,
  }) => Future.value([]);
}
