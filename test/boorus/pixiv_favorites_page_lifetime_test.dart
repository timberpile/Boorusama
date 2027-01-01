import 'package:boorusama/core/images/booru_image.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:booru_clients/pixiv.dart';
import 'package:boorusama/boorus/pixiv/client_provider.dart';
import 'package:boorusama/boorus/pixiv/configs/extra_data.dart';
import 'package:boorusama/boorus/pixiv/explore/widgets.dart';
import 'package:boorusama/boorus/pixiv/favorites/favorite_control.dart';
import 'package:boorusama/boorus/pixiv/favorites/page.dart';
import 'package:boorusama/boorus/pixiv/works/work_presentation.dart';
import 'package:boorusama/boorus/pixiv/works/related_page.dart';
import 'package:boorusama/boorus/pixiv/works/search_page.dart';
import 'package:boorusama/core/search/search/routes.dart';
import 'package:boorusama/boorus/pixiv/works/bookmark_actions.dart';
import 'package:boorusama/boorus/pixiv/pixiv_builder.dart';
import 'package:boorusama/boorus/pixiv/pixiv_repository.dart';
import 'package:boorusama/core/boorus/engine/providers.dart';
import 'package:flutter/gestures.dart' show kLongPressTimeout;
import 'package:boorusama/core/bookmarks/providers.dart';
import 'package:boorusama/core/bookmarks/src/types/bookmark_library_state.dart';
import 'package:boorusama/core/bookmarks/src/widgets/bookmark_group_picker.dart';
import 'package:boorusama/core/posts/details/src/routes/details_route_context.dart';
import 'package:boorusama/core/posts/post/types.dart';
import 'package:boorusama/core/router.dart';
import 'package:boorusama/core/selection/collection_selection_bar.dart';
import 'package:boorusama/core/selection/ordered_selection_canvas.dart';
import 'package:boorusama/core/selection/ordered_selection_controller.dart';
import 'package:boorusama/core/settings/src/types/settings.dart';
import 'package:boorusama/core/configs/gesture/types.dart';
import 'package:boorusama/core/posts/listing/src/widgets/post_grid_item.dart';
import 'package:scroll_to_index/scroll_to_index.dart';
import 'package:boorusama/core/content/groups/group_source_provider.dart';
import 'package:boorusama/core/content/widgets/native_content_grid.dart';
import 'package:boorusama/core/content/widgets/native_content_configuration_header.dart';
import 'package:boorusama/core/boorus/booru/types.dart';
import 'package:boorusama/core/configs/config/types.dart';
import 'package:boorusama/core/configs/manage/providers.dart';
import 'package:boorusama/core/content/content_media_dio.dart';
import 'package:boorusama/core/cache/misc_data_store.dart';
import 'package:boorusama/core/content/content_access_provider.dart';
import 'package:boorusama/core/content/content_media_access.dart';
import 'package:boorusama/core/content/types.dart';
import 'package:boorusama/core/posts/filter/src/types/post_media_filter.dart';
import 'package:boorusama/core/posts/listing/src/pages/quick_preview_image_dialog.dart';
import 'package:boorusama/core/posts/pools/pool_grid_item.dart';
import 'package:boorusama/core/widgets/multi_select_button.dart';
import 'package:boorusama/core/http/client/providers.dart';
import 'package:boorusama/core/posts/favorites/widgets.dart';
import 'package:boorusama/core/posts/filter/src/widgets/media_filter_view.dart';
import 'package:dio/dio.dart';
import 'package:flutter/rendering.dart' show CacheExtentStyle, RenderParagraph;
import 'package:flutter/services.dart'
    show LogicalKeyboardKey, SystemChannels, TextSelection;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/material.dart';
import 'package:kurumi/kurumi.dart';

import '../core/search/following_topics/following_topic_test_utils.dart';
import '../support/native_favorite_selection_capture.dart';
import '../support/fakes/memory_repositories.dart' show MemoryMiscDataStore;

final _a = _profile(100, testProfile.id);
final _b = _profile(200, otherTestProfile.id);
final _current = StateProvider<BooruConfig>((ref) => _a);
final _visible = StateProvider<bool>((ref) => true);

void main() {
  for (final route in ['Favorites', 'Explore', 'Search', 'Related']) {
    testWidgets('native Favorites covers animation and still on $route', (
      tester,
    ) async {
      await loadNativeFavoriteSelectionCaptureFonts(tester, forLayout: true);
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final page = _Harness(selection: true);
      final own = route == 'Favorites';
      final rows = [
        for (final id in [101, 102])
          <String, dynamic>{
            'id': id,
            'title': id == 101 ? 'Animation 101' : 'Still 102',
            'width': 100,
            'height': 100,
            'type': id == 101 ? 'ugoira' : 'illust',
            'page_count': 1,
            'visible': true,
            if (!own) 'is_bookmarked': id == 102,
            'user': {'id': 99, 'name': 'Fixture'},
            'image_urls': {'medium': 'https://i.pximg.net/$id.jpg'},
            'meta_single_page': {
              'original_image_url': 'https://i.pximg.net/original/$id.jpg',
            },
          },
      ];
      if (own) {
        await page.pump(tester);
        await _selectPrivate(tester);
        await _until(tester, () => page.calls.length == 2);
        page.calls.first.reply({'illusts': []});
      } else {
        await page.harness.pump(tester, switch (route) {
          'Explore' => const PixivExplorePage(),
          'Search' => const PixivWorkSearchPage(
            params: SearchParams(query: 'cat'),
          ),
          _ => Consumer(
            builder: (_, ref, _) {
              final access = ref.watch(contentProfileAccessProvider(_a.id));
              if (access == null) return const SizedBox.shrink();
              return PixivRelatedTimelinePage(
                args: (
                  query: (access: access.key, illustId: 77),
                  firstPage: PixivRelatedPage(
                    rows.map(PixivIllustDto.fromJson).toList(),
                  ),
                ),
              );
            },
          ),
        });
      }
      if (route != 'Related') {
        await _until(tester, () => page.calls.isNotEmpty);
        page.calls.last.reply({'illusts': rows});
      }
      await tester.pumpAndSettle();
      final grid = page.controller(tester);
      expect(grid.entries.map((e) => e.reference.sourceKey), [
        'work-page:101:0',
        'work:102',
      ]);
      final start = page.calls.length;
      final action = find.byKey(const Key('native-favorite-selection'));
      await tester.longPress(find.byType(PostGridItem));
      await tester.pumpAndSettle();
      expect(action, findsOneWidget);
      expect(find.byType(PixivSelectedWorksBookmarkButton), findsNothing);
      await tester.tap(find.byType(PoolGridItem));
      await tester.pumpAndSettle();
      expect(find.text('2 items selected'), findsOneWidget);
      expect(find.byType(PixivSelectedWorksBookmarkButton), findsNothing);
      expect(page.calls, hasLength(start));
      await captureNativeFavoriteSelection(tester, '$route-mixed');
      await tester.tap(action);
      await tester.pumpAndSettle();
      if (!own) {
        expect(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.textContaining('2 Works'),
          ),
          findsOneWidget,
        );
        expect(find.textContaining('Favorited: 1'), findsOneWidget);
        await captureNativeFavoriteSelection(tester, '$route-choice');
        final choice = find.textContaining('Add Private Favorite');
        final button = tester.widget<TextButton>(
          find.ancestor(of: choice, matching: find.byType(TextButton)),
        );
        final navigator = Navigator.of(tester.element(choice));
        unawaited(
          showDialog<void>(
            context: tester.element(choice),
            builder: (_) => const AlertDialog(title: Text('Cover')),
          ),
        );
        await tester.pumpAndSettle();
        button.onPressed!();
        await tester.idle();
        expect(page.calls, hasLength(start));
        navigator.pop();
        await tester.pumpAndSettle();
        await tester.tap(choice);
      }
      var index = start;
      Future<_Request> next() async {
        await _until(tester, () => page.calls.length > index);
        return page.calls[index++];
      }

      for (final id in [101, if (own) 102]) {
        final read = await next();
        expect(read.options.queryParameters['illust_id'].toString(), '$id');
        read.reply({
          'bookmark_detail': {
            'is_bookmarked': own,
            if (own) 'restrict': 'private',
          },
        });
        final write = await next();
        expect(
          write.options.path,
          own ? '/v1/illust/bookmark/delete' : '/v2/illust/bookmark/add',
        );
        expect(write.options.data, containsPair('illust_id', id));
        if (!own) {
          expect(write.options.data, containsPair('restrict', 'private'));
        }
        write.reply({});
        final verify = await next();
        expect(verify.options.queryParameters['illust_id'].toString(), '$id');
        verify.reply({
          'bookmark_detail': {
            'is_bookmarked': !own,
            if (!own) 'restrict': 'private',
          },
        });
      }
      if (own) {
        final refresh = await next();
        expect(refresh.options.path, '/v1/user/bookmarks/illust');
        expect(refresh.options.queryParameters['restrict'], 'private');
        refresh.reply({'illusts': []});
        await _until(tester, () => grid.entries.isEmpty);
      }
      await tester.pumpAndSettle();
      expect(page.calls, hasLength(index));
      expect(find.byType(AlertDialog), findsNothing);
      if (!own) {
        const label = 'Unfavorite (Public/Private?)';
        expect(find.bySemanticsLabel(label), findsOneWidget);
        final caption = tester.renderObject<RenderParagraph>(find.text(label));
        expect(caption.didExceedMaxLines, isFalse);
      }
      await captureNativeFavoriteSelection(tester, '$route-settled');
      await page.close(tester);
    });
  }

  for (final change in [
    'visibility',
    'filter',
    'profile',
    'private',
    'restore',
    'cover',
  ]) {
    testWidgets('native Favorites rejects retained mixed action on $change', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final page = _Harness(selection: true, visibility: true);
      await page.pump(tester);
      page.calls.single.complete(101, count: 2, animations: {101});
      await tester.pumpAndSettle();
      final grid = page.controller(tester);
      await tester.longPress(find.byType(PostGridItem));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(PoolGridItem));
      await tester.pumpAndSettle();
      final heart = find.byKey(const Key('native-favorite-selection'));
      final action = tester.widget<MultiSelectButton>(heart);
      expect(action.onPressed, isNotNull);
      final selection = tester
          .widget<CollectionSelectionBar>(find.byType(CollectionSelectionBar))
          .controller;
      switch (change) {
        case 'visibility':
          page.harness.container.read(_visible.notifier).state = false;
        case 'filter':
          grid.setMediaFilter(
            const PostMediaFilter(mediaType: MediaType.image),
          );
        case 'profile':
          page.harness.container.read(_current.notifier).state = _b;
        case 'private':
          await tester.tap(find.text('Private'));
        case 'restore':
          selection.toggleItem(0);
          selection.toggleItem(0);
        case 'cover':
          unawaited(
            showDialog<void>(
              context: tester.element(heart),
              builder: (_) => const AlertDialog(title: Text('Cover')),
            ),
          );
      }
      action.onPressed!();
      await tester.idle();
      expect(page.calls, hasLength(1));
      await tester.pumpAndSettle();
      expect(
        page.calls.where(
          (request) => request.options.path != '/v1/user/bookmarks/illust',
        ),
        isEmpty,
      );
      await page.close(tester);
    });
  }
  testWidgets('Selection Manager removes a Work from own Private Favorites', (
    tester,
  ) async {
    await loadNativeFavoriteSelectionCaptureFonts(tester);
    tester.view.physicalSize = const Size(320, 800);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final page = _Harness();
    await page.pump(tester);
    final public = page.calls.single;
    await _selectPrivate(tester);
    await _until(tester, () => page.calls.length == 2);
    public.reply({'illusts': []});
    page.calls.last.complete(10);
    final controller = page.controller(tester);
    await _until(tester, () => controller.entries.length == 1);
    final card = find.byType(PoolGridItem);
    await tester.longPressAt(tester.getTopLeft(card) + const Offset(24, 24));
    await tester.pumpAndSettle();
    final favorites = find.byKey(const Key('native-favorite-selection'));
    expect(find.bySemanticsLabel('Unfavorite (Private)'), findsOneWidget);
    await captureNativeFavoriteSelection(
      tester,
      'pixiv-own-private-favorites-remove',
    );
    await tester.tap(favorites);
    await tester.pump();
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    await _until(tester, () => page.calls.length == 3);
    page.calls.last.reply({
      'bookmark_detail': {'is_bookmarked': true, 'restrict': 'private'},
    });
    await _until(tester, () => page.calls.length == 4);
    expect(page.calls.last.options.path, '/v1/illust/bookmark/delete');
    expect(page.calls.last.options.data, {'illust_id': 10});
    page.calls.last.reply({});
    await _until(tester, () => page.calls.length == 5);
    page.calls.last.reply({
      'bookmark_detail': {'is_bookmarked': false},
    });
    await _until(tester, () => page.calls.length == 6);
    expect(page.calls.last.options.path, '/v1/user/bookmarks/illust');
    expect(page.calls.last.options.queryParameters['restrict'], 'private');
    page.calls.last.reply({'illusts': []});
    await _until(tester, () => controller.entries.isEmpty);
    await page.close(tester);
  });

  for (final input in ['title', 'image', 'Select All', 'Ctrl+A']) {
    for (final change in [
      'same',
      'private',
      'profile',
      if (input != 'image') 'append',
    ]) {
      testWidgets('Following selection input: $input across $change', (
        tester,
      ) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final actions = <(String?, Post)>[];
        final page = _Harness(selection: true, gestures: actions);
        final router = _RecordingRouter();
        page.harness.router = router;
        final haptics = <Object?>[];
        final messenger = tester.binding.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(SystemChannels.platform, (
          call,
        ) async {
          if (call.method.startsWith('HapticFeedback')) {
            haptics.add(call.arguments);
          }
          return null;
        });
        addTearDown(
          () =>
              messenger.setMockMethodCallHandler(SystemChannels.platform, null),
        );
        final append = change == 'append';
        final retired = change == 'private' || change == 'profile';
        final keyboard = input == 'Ctrl+A';
        final bulk = keyboard || input == 'Select All';
        Future<void> load(int request, int id) async {
          await _until(tester, () => page.calls.length == request);
          final more = append && request == 3;
          page.calls.last.complete(
            id,
            count: more ? 34 : 3,
            more: more,
            animations: {id, id + 2},
            titles: {id + 1: 'B · Still'},
          );
          await _until(
            tester,
            () => page.controller(tester).entries.isNotEmpty,
          );
          await tester.pumpAndSettle();
        }

        await page.harness.pump(tester, const PixivExplorePage());
        await load(1, 1);
        await tester.tap(find.text('Following'));
        await load(2, 11);
        await tester.tap(find.text('Public'));
        await load(3, 101);
        expect(page.calls.last.options.queryParameters['restrict'], 'public');
        final grid = page.controller(tester);
        final current = tester
            .widget<NativeContentGrid>(find.byType(NativeContentGrid))
            .selectionSourceCurrent!;
        OrderedSelectionController selection() =>
            tester
                    .widget<OrderedSelectionCanvas>(
                      find.byType(OrderedSelectionCanvas),
                    )
                    .controller
                as OrderedSelectionController;
        final old = selection();
        final keys = grid.viewerEntries.map((e) => e.occurrenceId).toList();
        expect(old.entries, keys);
        expect(keys, hasLength(append ? 34 : 3));
        Future<void> seed(Object key) async {
          await tester.longPress(find.byKey(ValueKey(key)));
          await tester.pumpAndSettle();
          expect(selection().selectedKeys, {key});
          expect(find.text('1 item selected'), findsOneWidget);
        }

        Offset point() {
          if (bulk) {
            return tester.getCenter(find.byTooltip('Select All').hitTestable());
          }
          final tile = tester.widget<PoolGridItem>(
            find.ancestor(
              of: find.text('B · Still'),
              matching: find.byType(PoolGridItem),
            ),
          );
          final image = tester.getRect(find.byWidget(tile.image));
          if (input == 'image') return image.center;
          // The image InkWell does not cover the title. Hit the S itself.
          final text = tester.renderObject<RenderParagraph>(
            find.text('B · Still'),
          );
          final glyph = text
              .getBoxesForSelection(
                const TextSelection(baseOffset: 4, extentOffset: 5),
              )
              .single;
          final spot = text.localToGlobal(glyph.toRect().center);
          expect(spot.dy, greaterThan(image.bottom));
          expect(
            tester
                .hitTestOnBinding(spot)
                .path
                .any((e) => identical(e.target, text)),
            isTrue,
          );
          return spot;
        }

        Future<void> shortcut() async {
          await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
          final handled = await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
          await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
          expect(handled, isTrue);
        }

        if (keyboard && change == 'same') {
          expect(old.isActive, isFalse);
          await shortcut();
          await tester.pumpAndSettle();
          expect(old.selectedKeys, keys.toSet());
          await tester.tap(find.byTooltip('Close'));
          await tester.pumpAndSettle();
          expect(old.isActive, isFalse);
        }
        await seed(keys.first);
        if (append) {
          unawaited(grid.fetchMore());
          await _until(tester, () => page.calls.length == 4);
        }
        final held = keyboard ? null : await tester.startGesture(point());
        await tester.pump(const Duration(milliseconds: 45));
        switch (change) {
          case 'private':
            await tester.tap(find.text('Private'));
          case 'profile':
            page.harness.container.read(_current.notifier).state = _b;
          case 'append':
            page.calls.last.complete(999);
            await tester.idle();
            expect(grid.entries, hasLength(35));
            expect(old.entries, keys);
        }
        expect(current(), !retired);
        expect(selection(), same(old));
        expect(old.selectedKeys, {keys.first});
        expect(old.isDragInProgress, isFalse);
        final changes = <Set<Object>>[];
        old.addListener(() => changes.add(old.selectedKeys));
        haptics.clear();
        if (held == null) {
          await shortcut();
        } else {
          await held.up();
        }
        final count = bulk ? keys.length : 2;
        if (retired) {
          // The old controller can change without painting another frame.
          expect(old.selectedKeys, {keys.first});
          expect(changes, isEmpty);
          expect(haptics, isEmpty);
          late Set<Object> atFrame;
          tester.binding.scheduleFrameCallback(
            (_) => atFrame = old.selectedKeys,
          );
          await tester.pump();
          expect(atFrame, {keys.first});
          expect(changes, isEmpty);
          expect(haptics, isEmpty);
          expect(find.byType(CollectionSelectionBar), findsNothing);
          await load(4, 999);
          final fresh = selection();
          expect(fresh, isNot(same(old)));
          expect(fresh.selectedKeys, isEmpty);
          expect(fresh.entries.toSet().intersection(keys.toSet()), isEmpty);
          await seed(fresh.entries.first);
          fresh.addListener(() => changes.add(fresh.selectedKeys));
          if (keyboard) {
            await shortcut();
          } else {
            await tester.tapAt(point());
          }
          await tester.pumpAndSettle();
          expect(changes, [fresh.entries.take(count).toSet()]);
        } else {
          final expected = keys.take(count).toSet();
          expect(changes, [expected]);
          await tester.pumpAndSettle();
          expect(selection(), same(old));
          expect(old.selectedKeys, expected);
          if (append) expect(old.entries, hasLength(35));
        }
        expect(find.text('$count items selected'), findsOneWidget);
        expect(router.opened, isEmpty);
        expect(actions, isEmpty);
        expect(find.byType(QuickPreviewImageDialog), findsNothing);
        expect(find.byType(BookmarkGroupPicker), findsNothing);
        expect(
          Navigator.canPop(tester.element(find.byType(NativeContentGrid))),
          isFalse,
        );
        expect(page.calls.every((r) => r.options.method == 'GET'), isTrue);
        await page.close(tester);
      });
    }
  }

  for (final change in [
    'same',
    'private',
    'profile',
    'append',
    'visibility',
    'filter',
  ]) {
    for (final phase in ['claim', 'move', 'edge']) {
      for (final anchor in [0, 1]) {
        final kind = anchor == 0 ? 'animation' : 'work';
        testWidgets('Following range $phase on $kind across $change', (
          tester,
        ) async {
          tester.view.physicalSize = const Size(390, 844);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          final calls = <(String?, Post)>[];
          final page = _Harness(
            selection: true,
            gestures: calls,
            visibility: change == 'visibility',
          );
          final router = _RecordingRouter();
          page.harness.router = router;
          final feedback = <Object?>[];
          final messenger = tester.binding.defaultBinaryMessenger;
          messenger.setMockMethodCallHandler(SystemChannels.platform, (
            call,
          ) async {
            if (call.method.startsWith('HapticFeedback') ||
                call.method.startsWith('SystemSound')) {
              feedback.add(call.arguments);
            }
            return null;
          });
          addTearDown(
            () => messenger.setMockMethodCallHandler(
              SystemChannels.platform,
              null,
            ),
          );
          final retired = change == 'private' || change == 'profile';
          final invalidated = change == 'visibility' || change == 'filter';
          final append = change == 'append';
          final edge = phase == 'edge';
          final claim = phase == 'claim';
          await page.harness.pump(tester, const PixivExplorePage());
          Future<void> load(int request, int id, {int count = 2}) async {
            await _until(tester, () => page.calls.length == request);
            page.calls.last.complete(
              id,
              count: count,
              animations: {id, id + 2, id + 4},
              more: request == 3 && append,
            );
            await _until(
              tester,
              () => page.controller(tester).entries.isNotEmpty,
            );
            await tester.pumpAndSettle();
          }

          await load(1, 1);
          await tester.tap(find.text('Following'));
          await load(2, 11);
          await tester.tap(find.text('Public'));
          await load(3, 101, count: 34);
          expect(page.calls.last.options.queryParameters['restrict'], 'public');
          final grid = page.controller(tester);
          final keys = grid.viewerEntries.map((e) => e.occurrenceId).toList();
          Finder card(int index) =>
              find.byKey(ValueKey(keys[index]), skipOffstage: false);
          final canvas = find.byType(OrderedSelectionCanvas);
          OrderedSelectionController selection() =>
              tester.widget<OrderedSelectionCanvas>(canvas).controller
                  as OrderedSelectionController;
          final old = selection();
          final current = tester
              .widget<NativeContentGrid>(find.byType(NativeContentGrid))
              .selectionSourceCurrent!;
          expect(current(), isTrue);
          await tester.longPress(card(1 - anchor));
          await tester.pumpAndSettle();
          final scroll = tester
              .widget<CustomScrollView>(find.byType(CustomScrollView).first)
              .controller!;
          final edgeIndex = 4 + anchor;
          if (append) {
            unawaited(grid.fetchMore());
            await _until(tester, () => page.calls.length == 4);
          }
          final origin = tester.getCenter(card(anchor));
          final held = await tester.startGesture(origin);
          const margin = Duration(milliseconds: 20);
          await tester.pump(
            claim ? kLongPressTimeout - margin : kLongPressTimeout + margin,
          );
          expect(old.isDragInProgress, !claim);
          expect(old.selectedKeys, {
            keys[1 - anchor],
            if (!claim) keys[anchor],
          });
          if (edge) {
            // Measure after the single-Work action bar has gone. One tick
            // brings the next row under the pointer; the next selects it.
            final gap = tester.getTopLeft(card(edgeIndex)).dy - 1;
            final delta = gap + 6 - tester.getBottomLeft(canvas).dy;
            tester.view.physicalSize = Size(390, 844 + delta);
            await tester.pump();
            final point = Offset(
              origin.dx,
              tester.getTopLeft(card(edgeIndex)).dy - 1,
            );
            expect(tester.getBottomLeft(canvas).dy - point.dy, closeTo(6, 1));
            expect(tester.getRect(card(edgeIndex)).contains(point), isFalse);
            await held.moveTo(point);
            await tester.pump(const Duration(milliseconds: 16));
            expect(old.isAutoScrolling, isTrue);
            expect(tester.getRect(card(edgeIndex)).contains(point), isTrue);
            expect(old.selectedKeys, keys.take(2).toSet());
          }
          final before = old.selectedKeys;
          final changes = <Set<Object>>[];
          old.addListener(() => changes.add(old.selectedKeys));
          switch (change) {
            case 'visibility':
              page.harness.container.read(_visible.notifier).state = false;
            case 'filter':
              grid.setMediaFilter(
                const PostMediaFilter(mediaType: MediaType.image),
              );
              expect(grid.viewerEntries.first.occurrenceId, keys[1]);
            case 'private':
              await tester.tap(find.text('Private'));
            case 'profile':
              page.harness.container.read(_current.notifier).state = _b;
            case 'append':
              page.calls.last.complete(999);
              await tester.idle();
              expect(grid.entries, hasLength(35));
          }
          expect(current(), !retired);
          expect(selection(), same(old));
          expect(old.selectedKeys, before);
          feedback.clear(); // Exclude the header tap itself.
          if (phase == 'move') await held.moveTo(tester.getCenter(card(2)));
          // Sample after timers and the already scheduled edge tick, before
          // rebuilding the outgoing grid can erase a transient selection.
          late Set<Object> atFrame;
          late bool dragging;
          late bool scrolling;
          late List<Object?> requests;
          late List<Set<Object>> notifications;
          final offset = scroll.offset;
          var jumps = 0;
          if (edge) scroll.addListener(() => jumps++);
          late double nextOffset;
          tester.binding.scheduleFrameCallback((_) {
            atFrame = old.selectedKeys;
            dragging = old.isDragInProgress;
            scrolling = old.isAutoScrolling;
            requests = [...feedback];
            notifications = [...changes];
            nextOffset = scroll.offset;
          });
          await tester.pump(margin * 2);
          await held.up();
          if (edge) {
            // The pinned manager jumps before calling the selection hook.
            expect(nextOffset, greaterThan(offset));
            expect(jumps, 1);
          }
          if (retired || invalidated) {
            expect(requests, isEmpty, reason: 'No feedback on a retired range');
            expect(notifications, isEmpty);
            expect(atFrame, before);
            expect(dragging, isFalse);
            expect(scrolling, isFalse);
          }
          if (retired) {
            await load(4, 999);
            expect(selection(), isNot(same(old)));
            expect(selection().selectedKeys, isEmpty);
            expect(old.isAutoScrolling, isFalse);
            expect(feedback, isEmpty);
            if (edge) expect(jumps, 1);
            final next = page
                .controller(tester)
                .viewerEntries[anchor]
                .occurrenceId;
            expect(next, isNot(same(keys[anchor])));
            await tester.longPress(find.byKey(ValueKey(next)));
            await tester.pumpAndSettle();
            expect(selection().selectedKeys, {next});
          } else if (!invalidated) {
            final count = claim
                ? 2
                : edge
                ? edgeIndex + 1
                : 3;
            expect(atFrame, keys.take(count).toSet());
            expect(dragging, isTrue);
            expect(scrolling, edge);
            expect(requests, [
              claim
                  ? 'HapticFeedbackType.mediumImpact'
                  : 'HapticFeedbackType.selectionClick',
            ]);
            await tester.pumpAndSettle();
            expect(selection(), same(old));
            expect(old.selectedKeys, atFrame);
            expect(old.isDragInProgress, isFalse);
            expect(old.isAutoScrolling, isFalse);
          }
          expect(router.opened, isEmpty);
          expect(calls, isEmpty);
          expect(find.byType(QuickPreviewImageDialog), findsNothing);
          expect(
            page.calls.every((request) => request.options.method == 'GET'),
            isTrue,
          );
          await page.close(tester);
        });
      }
    }
  }

  for (final change in ['private', 'profile', 'append']) {
    for (final target in [
      'animation',
      'work',
      if (change == 'private') 'toggle',
    ]) {
      testWidgets('Explore Following $target across $change before paint', (
        tester,
      ) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final page = _Harness(selection: true);
        await page.harness.pump(tester, const PixivExplorePage());
        final append = change == 'append';
        Future<void> load(int request, int id, {bool more = false}) async {
          await _until(tester, () => page.calls.length == request);
          page.calls.last.complete(
            id,
            count: more ? 34 : 2,
            animations: {id},
            more: more,
          );
          await _until(
            tester,
            () => page.controller(tester).entries.isNotEmpty,
          );
          await tester.pumpAndSettle();
        }

        await load(1, 1);
        await tester.tap(find.text('Following'));
        await load(2, 11);
        await tester.tap(find.text('Public'));
        await load(3, 101, more: append);
        expect(page.calls.last.options.queryParameters['restrict'], 'public');
        final grid = page.controller(tester);
        final keys = grid.viewerEntries.map((e) => e.occurrenceId).toList();
        final index = target == 'animation' ? 0 : 1;
        Finder card(Object key) => find.byKey(ValueKey(key));
        OrderedSelectionController selection() =>
            tester
                    .widget<OrderedSelectionCanvas>(
                      find.byType(OrderedSelectionCanvas),
                    )
                    .controller
                as OrderedSelectionController;
        final old = selection();
        final toggle = target == 'toggle';
        if (toggle) {
          await tester.longPress(card(keys.first));
          await tester.pumpAndSettle();
          expect(old.selectedKeys, {keys.first});
        }
        if (append) {
          unawaited(grid.fetchMore());
          await _until(tester, () => page.calls.length == 4);
        }
        // Catch transient changes even when the next frame disposes the grid.
        var admitted = false;
        old.addListener(
          () => admitted |= old.selectedKeys.contains(keys[index]),
        );
        final held = await tester.startGesture(
          tester.getCenter(card(keys[index])),
        );
        const margin = Duration(milliseconds: 20);
        if (!toggle) await tester.pump(kLongPressTimeout - margin);
        expect(admitted, isFalse);
        switch (change) {
          case 'private':
            await tester.tap(find.text('Private'));
          case 'profile':
            page.harness.container.read(_current.notifier).state = _b;
          case 'append':
            page.calls.last.complete(999);
            await tester.idle();
            expect(grid.entries, hasLength(35));
        }
        if (!toggle) await tester.pump(margin * 2);
        await held.up();
        expect(admitted, append);
        if (append) {
          expect(old.selectedKeys, {keys[index]});
        } else {
          await load(4, 999);
          expect(selection().selectedKeys, isEmpty);
          final next = page
              .controller(tester)
              .viewerEntries[index]
              .occurrenceId;
          expect(next, isNot(same(keys[index])));
          await tester.longPress(card(next));
          await tester.pumpAndSettle();
          expect(selection().selectedKeys, {next});
        }
        await page.close(tester);
      });
    }
  }

  for (final gesture in ['tap', 'long press', 'default', 'select']) {
    final custom = gesture == 'tap' || gesture == 'long press';
    for (final change in [
      'private',
      'profile',
      if (custom) ...['filter', 'append'],
    ]) {
      testWidgets('Favorites animation $gesture across $change before paint', (
        tester,
      ) async {
        final config = BooruConfig.fromJson({
          ..._a.toJson(),
          'postGestures': const PostGestureConfig.undefined()
              .withPreviewTap(gesture == 'tap' ? kToggleBookmarkAction : null)
              .withPreviewLongPress(switch (gesture) {
                'long press' => kToggleBookmarkAction,
                'select' => kSelectAction,
                _ => null,
              })
              .toJson(),
        });
        final calls = <(String?, Post)>[];
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final page = _Harness(
          selection: true,
          profile: config,
          gestures: calls,
        );
        page.harness.container.read(_current.notifier).state = config;
        await page.pump(tester);
        final append = change == 'append';
        page.calls.single.complete(
          101,
          count: append ? 34 : 1,
          animations: {101},
          more: append,
        );
        final grid = page.controller(tester);
        await _until(tester, () => grid.entries.isNotEmpty);
        if (append) {
          unawaited(grid.fetchMore());
          await _until(tester, () => page.calls.length == 2);
        }
        final tile = find.byType(PostGridItem);
        final post = tester.widget<PostGridItem>(tile).post;
        final selection = tester
            .widget<OrderedSelectionCanvas>(
              find.byType(OrderedSelectionCanvas),
            )
            .controller;
        var activated = false;
        selection.addListener(() => activated |= selection.isActive);
        final finger = await tester.startGesture(tester.getCenter(tile));
        const margin = Duration(milliseconds: 20);
        if (gesture != 'tap') await tester.pump(kLongPressTimeout - margin);
        expect(calls, isEmpty);
        switch (change) {
          case 'private':
            await tester.tap(find.text('Private'));
          case 'profile':
            page.harness.container.read(_current.notifier).state = _b;
          case 'filter':
            grid.setMediaFilter(
              const PostMediaFilter(mediaType: MediaType.image),
            );
            expect(grid.viewerEntries, isEmpty);
          case 'append':
            page.calls.last.complete(999);
            await tester.idle();
            expect(grid.entries, hasLength(35));
            expect(calls, isEmpty);
        }
        // The deadline runs before the frame that replaces the old grid.
        if (gesture != 'tap') await tester.pump(margin * 2);
        await finger.up();
        expect(activated, isFalse);
        expect(calls, append ? [(kToggleBookmarkAction, post)] : isEmpty);
        if (change == 'private' || change == 'profile') {
          await _until(tester, () => page.calls.length == 2);
          page.calls.last.complete(999, artworkType: 'ugoira');
          await tester.pumpAndSettle();
          expect(find.byType(CollectionSelectionBar), findsNothing);
          expect(calls, isEmpty);
        }
        await page.close(tester);
      });
    }
  }

  for (final change in ['private', 'profile']) {
    for (final animation in [true, false]) {
      testWidgets(
        'ordinary Favorites release before $change paint, animation=$animation',
        (tester) async {
          final page = _Harness(selection: true);
          final router = _RecordingRouter();
          page.harness.router = router;
          await page.pump(tester);
          page.calls.single.complete(101, count: 2, animations: {101});
          await tester.pumpAndSettle();
          final target = animation
              ? find.byType(PostGridItem)
              : find.byType(PoolGridItem);
          final index = animation ? 0 : 1;
          final old = page.controller(tester).viewerEntries[index].occurrenceId;
          final finger = await tester.startGesture(tester.getCenter(target));
          if (change == 'private') {
            await tester.tap(find.text('Private'));
          } else {
            page.harness.container.read(_current.notifier).state = _b;
          }
          await finger.up();
          await _until(tester, () => page.calls.length == 2);
          page.calls.last.complete(101, count: 2, animations: {101});
          await tester.pumpAndSettle();
          expect(router.opened, isEmpty);
          final next = page
              .controller(tester)
              .viewerEntries[index]
              .occurrenceId;
          expect(next, isNot(same(old)));
          await tester.tap(target);
          await tester.pumpAndSettle();
          final fresh = router.opened.single;
          expect(fresh.initialIndex, index);
          expect(fresh.entries![index].occurrenceId, same(next));
          expect(fresh.config?.id, change == 'private' ? _a.id : _b.id);
          await page.close(tester);
        },
      );
    }
  }

  for (final reopen in [false, true]) {
    testWidgets(
      'stationary Favorites range crosses cached animations, reopened=$reopen',
      (tester) async {
        // Land inside the third row, with the next two rows cached offscreen.
        tester.view.physicalSize = const Size(390, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final page = _Harness(selection: true);
        await page.pump(tester);
        page.calls.single.complete(
          101,
          count: 34,
          animations: {
            101,
            for (var id = 103; id <= 134; id++) id,
          },
        );
        await tester.pumpAndSettle();
        final grid = page.controller(tester);
        final keys = grid.viewerEntries.map((e) => e.occurrenceId).toList();
        Finder card(int index) =>
            find.byKey(ValueKey(keys[index]), skipOffstage: false);
        final canvas = find.byType(OrderedSelectionCanvas);
        final selection =
            tester.widget<OrderedSelectionCanvas>(canvas).controller
                as OrderedSelectionController;
        final scroll = tester
            .widget<CustomScrollView>(find.byType(CustomScrollView).first)
            .controller!;
        Future<void> start() async {
          await tester.longPress(card(1));
          await tester.pumpAndSettle();
          expect(selection.selectedKeys, {keys[1]});
        }

        await start();
        if (reopen) {
          await tester.tap(find.byTooltip('Close'));
          await tester.pumpAndSettle();
          expect(selection.isActive, isFalse);
          await start();
        }
        final bounds = tester.getRect(canvas);
        final origin = tester.getCenter(card(0));
        final edge = Offset(origin.dx, bounds.bottom - 6);
        for (final index in [6, 8]) {
          expect(bounds.overlaps(tester.getRect(card(index))), isFalse);
        }
        void check(int count) {
          expect(selection.selectedKeys, unorderedEquals(keys.take(count)));
          expect(find.text('$count items selected'), findsOneWidget);
          for (var i = 0; i < 10; i++) {
            final mark = find.descendant(
              of: card(i),
              matching: find.byType(KurumiSelectableItem, skipOffstage: false),
              skipOffstage: false,
            );
            expect(
              tester.widget<KurumiSelectableItem>(mark).isSelected,
              i < count,
              reason: 'card $i',
            );
          }
        }

        final finger = await tester.startGesture(origin);
        await tester.pump(kLongPressTimeout + const Duration(milliseconds: 40));
        expect(selection.isDragInProgress, isTrue);
        expect(
          tester.getRect(card(4)).deflate(32).contains(edge),
          isTrue,
          reason:
              'edge $edge in $bounds, card 4 ${tester.getRect(card(4))}, card 6 ${tester.getRect(card(6))}',
        );
        await finger.moveTo(edge);
        // Wait for geometry, never for a selection that could arrive too late.
        for (final index in [4, 6, 8]) {
          bool underFinger() =>
              tester.getRect(card(index)).deflate(32).contains(edge);
          for (var tick = 0; tick < 400; tick++) {
            await tester.pump(const Duration(milliseconds: 16));
            if (underFinger()) break;
          }
          expect(underFinger(), isTrue, reason: 'card $index');
          expect(selection.isAutoScrolling, isTrue);
          check(index + 1);
        }
        final offset = scroll.offset;
        await finger.up();
        await tester.pump(const Duration(milliseconds: 500));
        expect(scroll.offset, offset);
        expect(selection.isDragInProgress, isFalse);
        expect(selection.isAutoScrolling, isFalse);
        check(9);
        expect(page.controller(tester), same(grid));
        expect(page.calls, hasLength(1));
        await page.close(tester);
      },
    );
  }

  for (final target in ['anchor', 'work', 'outside', 'preview']) {
    for (final timing in [
      'stay',
      'move',
      'late up',
      if (target == 'outside' || target == 'preview') 'early down',
      'span',
      'span painted',
      if (target == 'outside') ...[
        'span reverse',
        'span cancel',
        'span selected anchor',
        'no claim',
      ],
    ]) {
      testWidgets('Favorites range and competing $target tap: $timing', (
        tester,
      ) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final calls = <(String?, Post)>[];
        final config = BooruConfig.fromJson({
          ..._a.toJson(),
          'postGestures': const PostGestureConfig.undefined()
              .withPreviewTap(kToggleBookmarkAction)
              .toJson(),
        });
        final page = _Harness(
          selection: true,
          gestures: calls,
          profile: config,
        );
        page.harness.container.read(_current.notifier).state = config;
        final router = _RecordingRouter();
        page.harness.router = router;
        await page.pump(tester);
        page.calls.single.complete(101, count: 3, animations: {101, 103});
        await tester.pumpAndSettle();
        final grid = page.controller(tester);
        final keys = grid.viewerEntries.map((e) => e.occurrenceId).toList();
        Finder card(int i) => find.byKey(ValueKey(keys[i]));
        await tester.longPress(card(1));
        await tester.pumpAndSettle();
        final selection = tester
            .widget<CollectionSelectionBar>(find.byType(CollectionSelectionBar))
            .controller;
        expect(selection.selectedKeys, {keys[1]});
        final preselected = timing == 'span selected anchor';
        if (preselected) {
          await tester.tap(card(0));
          await tester.pumpAndSettle();
        }
        final changes = <Set<Object>>[];
        selection.addListener(() => changes.add(selection.selectedKeys));
        final primary = await tester.startGesture(tester.getCenter(card(0)));
        const margin = Duration(milliseconds: 20);
        final span = timing.startsWith('span');
        final noClaim = timing == 'no claim';
        final early = span || noClaim || timing == 'early down';
        await tester.pump(
          early ? kLongPressTimeout - margin : kLongPressTimeout + margin,
        );
        expect(selection.isDragInProgress, !early);
        if (early) {
          expect(selection.selectedKeys, {
            if (preselected) keys.first,
            keys[1],
          });
        }
        final other = await tester.startGesture(
          tester.getCenter(switch (target) {
            'anchor' => card(0),
            'work' => card(1),
            'preview' => find.descendant(
              of: card(2),
              matching: find.byIcon(Icons.zoom_in),
            ),
            _ => card(2),
          }),
        );
        if (noClaim) await primary.cancel();
        await tester.pump(
          span || noClaim ? margin * 2 : const Duration(milliseconds: 50),
        );
        void check({bool dragging = true, int count = 2, int from = 0}) {
          expect(selection.isDragInProgress, dragging);
          expect(
            selection.selectedKeys,
            unorderedEquals(keys.skip(from).take(count)),
          );
          expect(
            find.text(count == 1 ? '1 item selected' : '$count items selected'),
            findsOneWidget,
          );
          for (var i = 0; i < keys.length; i++) {
            final mark = find.descendant(
              of: card(i),
              matching: find.byType(KurumiSelectableItem),
            );
            expect(
              tester.widget<KurumiSelectableItem>(mark).isSelected,
              i >= from && i < from + count,
            );
          }
          expect(calls, isEmpty);
          expect(router.opened, isEmpty);
          expect(find.byType(QuickPreviewImageDialog), findsNothing);
          expect(Navigator.canPop(tester.element(card(1))), isFalse);
          expect(page.calls, hasLength(1));
        }

        if (noClaim) {
          check(dragging: false, from: 1, count: 1);
          await other.up();
          await tester.pumpAndSettle();
          check(dragging: false, from: 1);
          await tester.tap(card(2));
          await tester.pumpAndSettle();
          check(dragging: false, from: 1, count: 1);
          await page.close(tester);
          return;
        }
        check();
        if (preselected) expect(changes, isEmpty);
        if (timing == 'span reverse') {
          for (final index in [2, 1]) {
            await primary.moveTo(tester.getCenter(card(index)));
            await tester.pump();
            check(count: index + 1);
          }
        }
        changes.clear();
        final lateUp = span || timing == 'late up';
        if (lateUp) {
          if (timing == 'span cancel') {
            await primary.cancel();
          } else {
            await primary.up();
          }
          if (timing == 'span painted') {
            await tester.pump(const Duration(milliseconds: 16));
          }
          check(dragging: false);
        }
        await other.up();
        check(dragging: !lateUp);
        await tester.pump();
        check(dragging: !lateUp);
        if (timing == 'move') {
          for (final index in [1, 0]) {
            await primary.moveTo(tester.getCenter(card(index)));
            await tester.pump();
            check();
          }
        }
        if (!lateUp) await primary.up();
        check(dragging: false);
        expect(changes, isEmpty);
        await tester.tap(card(2));
        await tester.pumpAndSettle();
        check(dragging: false, count: 3);
        expect(changes, [keys.toSet()]);
        await page.close(tester);
      });
    }
  }

  for (final interruption in [
    'still',
    'up',
    'cancel',
    'first-move',
    'close',
    'replace',
  ]) {
    testWidgets('Favorites range keeps its initiating pointer: $interruption', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final page = _Harness(selection: true);
      final router = _RecordingRouter();
      page.harness.router = router;
      await page.pump(tester);
      void respond() =>
          page.calls.last.complete(101, count: 3, animations: {101, 103});
      respond();
      await tester.pumpAndSettle();
      final work = find.byType(PoolGridItem);
      final canvas = find.byType(OrderedSelectionCanvas);
      final reverse = interruption == 'up';
      final start = reverse ? 2 : 0;
      final end = reverse ? 0 : 2;
      List<Offset> points() => [
        tester.getCenter(find.byType(PostGridItem).first),
        tester.getCenter(work),
        tester.getCenter(find.byType(PostGridItem).last),
      ];
      Future<TestGesture> begin() async {
        await tester.longPress(work);
        await tester.pumpAndSettle();
        final finger = await tester.startGesture(points()[start]);
        await tester.pump(const Duration(milliseconds: 540));
        expect(
          tester
              .widget<CollectionSelectionBar>(
                find.byType(CollectionSelectionBar),
              )
              .controller
              .isDragInProgress,
          isTrue,
          reason:
              'The card must have initiated a range before the interruption',
        );
        return finger;
      }

      Future<void> check(Set<int> wanted, {bool dragging = true}) async {
        await tester.pump(const Duration(milliseconds: 16));
        final bar = tester.widget<CollectionSelectionBar>(
          find.byType(CollectionSelectionBar),
        );
        final entries = page.controller(tester).viewerEntries;
        expect(
          bar.controller.selectedKeys,
          unorderedEquals(wanted.map((i) => entries[i].occurrenceId)),
        );
        expect(find.text('${wanted.length} items selected'), findsOneWidget);
        expect(
          tester
              .widgetList<KurumiSelectableItem>(
                find.byType(KurumiSelectableItem),
              )
              .where((item) => item.isSelected),
          hasLength(wanted.length),
        );
        expect(bar.controller.isDragInProgress, dragging);
        expect(router.opened, isEmpty);
      }

      var primary = await begin();
      final positions = points();
      final blank = Offset(positions[1].dx, positions[2].dy);
      expect(tester.getRect(canvas).contains(blank), isTrue);
      for (final card in [
        work,
        find.byType(PostGridItem).first,
        find.byType(PostGridItem).last,
      ]) {
        expect(tester.getRect(card).contains(blank), isFalse);
      }
      if (interruption != 'first-move') {
        await primary.moveTo(positions[1]);
        await check({start, 1});
      }
      if (interruption == 'close' || interruption == 'replace') {
        final old = primary;
        if (interruption == 'close') {
          await tester.tap(find.byTooltip('Close'));
        } else {
          await tester.tap(find.text('Private'));
          await _until(tester, () => page.calls.length == 2);
          respond();
        }
        await tester.pumpAndSettle();
        expect(find.byType(CollectionSelectionBar), findsNothing);
        primary = await begin();
        await primary.moveTo(positions[1]);
        await check({start, 1});
        await old.moveTo(positions[end]);
        await old.up();
        await check({start, 1});
      } else {
        final other = await tester.startGesture(blank);
        if (interruption != 'still') await other.moveTo(positions[end]);
        await check({start, 1});
        if (interruption == 'up') {
          await other.up();
        } else {
          await other.cancel();
        }
      }
      await primary.moveTo(positions[end]);
      await check({0, 1, 2});
      await primary.moveTo(positions[1]);
      await check({start, 1});
      await primary.cancel();
      await check({start, 1}, dragging: false);
      await page.close(tester);
    });
  }

  for (final change in ['private', 'profile', 'close', 'close-painted']) {
    for (final animation in [true, false]) {
      testWidgets(
        'interrupted Favorites pointer: $change, animation=$animation',
        (tester) async {
          final page = _Harness(selection: true);
          final router = _RecordingRouter();
          page.harness.router = router;
          await page.pump(tester);
          page.calls.single.complete(101, count: 3, animations: {101, 103});
          await tester.pumpAndSettle();
          final still = find.byType(PoolGridItem);
          final animated = find.byType(PostGridItem);
          await tester.longPress(still);
          await tester.pumpAndSettle();
          final finger = await tester.startGesture(
            tester.getCenter(animation ? animated.last : still),
          );
          if (change == 'private') {
            await _selectPrivate(tester);
          } else if (change == 'profile') {
            page.harness.container.read(_current.notifier).state = _b;
            await tester.pump();
          } else {
            await tester.tap(find.byTooltip('Close'));
            if (change == 'close-painted') await tester.pump();
          }
          await finger.up();
          expect(tester.takeException(), isNull);
          if (!change.startsWith('close')) {
            await _until(tester, () => page.calls.length == 2);
            page.calls.last.complete(101, artworkType: 'ugoira');
          }
          await tester.pumpAndSettle();
          expect(router.opened, isEmpty);
          expect(find.byType(CollectionSelectionBar), findsNothing);
          await tester.longPress(animated.first);
          await tester.pumpAndSettle();
          expect(find.text('1 item selected'), findsOneWidget);
          await page.close(tester);
        },
      );
    }
  }

  for (final animation in [true, false]) {
    testWidgets(
      'retained Favorites lookup rejects changed selection, animation=$animation',
      (tester) async {
        final page = _Harness(selection: true, lookup: true);
        await page.pump(tester);
        page.calls.single.complete(101, count: 2, animations: {101});
        await tester.pumpAndSettle();
        final post = find.byType(PostGridItem);
        final work = find.byType(PoolGridItem);
        await tester.longPress(animation ? post : work);
        await tester.pumpAndSettle();
        final bar = tester.widget<CollectionSelectionBar>(
          find.byType(CollectionSelectionBar),
        );
        final action = bar.actions.whereType<MultiSelectButton>().singleWhere(
          (button) => button.menuOnly,
        );
        final navigator = tester.state<NavigatorState>(find.byType(Navigator));
        await tester.tap(animation ? work : post);
        expect(bar.controller.selection, hasLength(2));
        action.onPressed!();
        await tester.pumpAndSettle();
        expect(navigator.canPop(), isFalse);
        await tester.tap(animation ? work : post);
        await tester.pumpAndSettle();
        // Even with the original occurrence selected again, only the new
        // single-item callback may dispatch.
        action.onPressed!();
        await tester.pumpAndSettle();
        expect(navigator.canPop(), isFalse);
        final fresh = tester.widget<CollectionSelectionBar>(
          find.byType(CollectionSelectionBar),
        );
        fresh.actions
            .whereType<MultiSelectButton>()
            .singleWhere((button) => button.menuOnly)
            .onPressed!();
        await tester.pumpAndSettle();
        expect(navigator.canPop(), isTrue);
        navigator.pop();
        await tester.pumpAndSettle();
        await page.close(tester);
      },
    );
  }

  for (final change in ['profile', 'private']) {
    testWidgets(
      'held Bookmark checks the Favorites source before paint: $change',
      (tester) async {
        final page = _Harness(selection: true);
        await page.pump(tester);
        page.calls.single.complete(101, count: 2, animations: {101});
        await tester.pumpAndSettle();
        await tester.longPress(find.byType(PoolGridItem));
        await tester.pumpAndSettle();
        final finger = await tester.startGesture(
          tester.getCenter(find.text('Bookmark')),
        );
        if (change == 'private') {
          await tester.tap(find.text('Private'));
        } else {
          page.harness.container.read(_current.notifier).state = _b;
        }
        await finger.up();
        final opened = tester
            .state<NavigatorState>(find.byType(Navigator))
            .canPop();
        await _until(tester, () => page.calls.length == 2);
        page.calls.last.complete(101, artworkType: 'ugoira');
        await tester.pumpAndSettle();
        expect(opened, isFalse);
        expect(
          tester.state<NavigatorState>(find.byType(Navigator)).canPop(),
          isFalse,
        );
        expect(find.byType(CollectionSelectionBar), findsNothing);
        await page.close(tester);
      },
    );
  }

  for (final input in [
    'Select All',
    'Deselect All',
    'Ctrl+A',
    'inactive Ctrl+A',
  ]) {
    testWidgets(
      'Favorites bulk input rejects a filtered grid before paint: $input',
      (
        tester,
      ) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final page = _Harness(selection: true);
        await page.pump(tester);
        page.calls.single.complete(101, count: 3, animations: {101});
        await tester.pumpAndSettle();
        final grid = page.controller(tester);
        final keys = grid.viewerEntries.map((e) => e.occurrenceId).toList();
        final keyboard = input.endsWith('Ctrl+A');
        final inactive = input == 'inactive Ctrl+A';
        if (!inactive) await tester.longPress(find.byKey(ValueKey(keys[1])));
        await tester.pumpAndSettle();
        final selection =
            tester
                    .widget<OrderedSelectionCanvas>(
                      find.byType(OrderedSelectionCanvas),
                    )
                    .controller
                as OrderedSelectionController;
        final all = find.byTooltip('Select All');
        if (input == 'Deselect All') {
          await tester.tap(all);
          await tester.pumpAndSettle();
        }
        final before = selection.selectedKeys;
        expect(
          before,
          inactive
              ? isEmpty
              : input == 'Deselect All'
              ? keys.toSet()
              : {keys[1]},
        );
        final finger = keyboard
            ? null
            : await tester.startGesture(
                tester.getCenter(find.byTooltip(input)),
              );
        grid.setMediaFilter(const PostMediaFilter(mediaType: MediaType.image));
        expect(grid.entries, hasLength(2));
        if (finger == null) {
          await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
          await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
          await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        } else {
          await finger.up();
        }
        expect(selection.isActive, !inactive);
        expect(selection.selectedKeys, before);
        await tester.pumpAndSettle();
        expect(
          selection.selectedKeys,
          before.intersection(
            grid.viewerEntries.map((e) => e.occurrenceId).toSet(),
          ),
        );
        if (inactive) {
          await tester.longPress(find.byKey(ValueKey(keys[1])));
          await tester.pumpAndSettle();
        }
        if (input != 'Deselect All') await tester.tap(all);
        await tester.pumpAndSettle();
        expect(selection.selectedKeys, {keys[1], keys[2]});
        await page.close(tester);
      },
    );
  }

  testWidgets('Shift tap ignores a filtered animation anchor before paint', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final page = _Harness(selection: true);
    await page.pump(tester);
    page.calls.single.complete(101, count: 3, animations: {103});
    await tester.pumpAndSettle();
    final grid = page.controller(tester);
    final keys = grid.viewerEntries.map((e) => e.occurrenceId).toList();
    await tester.longPress(find.byKey(ValueKey(keys.last)));
    await tester.pumpAndSettle();
    final selection = tester
        .widget<CollectionSelectionBar>(find.byType(CollectionSelectionBar))
        .controller;
    expect(selection.selectedKeys, {keys.last});
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    grid.setMediaFilter(const PostMediaFilter(mediaType: MediaType.image));
    expect(grid.entries, hasLength(2));
    await tester.tap(find.byKey(ValueKey(keys.first)));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    expect(selection.selectedKeys, {keys.last});
    await tester.pumpAndSettle();
    expect(selection.isActive, isFalse);
    await page.close(tester);
  });

  testWidgets('interrupted Favorites Bookmark cannot save only the still', (
    tester,
  ) async {
    final page = _Harness(selection: true);
    await page.pump(tester);
    page.calls.single.complete(101, count: 2, animations: {101});
    await tester.pumpAndSettle();
    await tester.longPress(find.byType(PoolGridItem));
    await tester.pumpAndSettle();
    final finger = await tester.startGesture(
      tester.getCenter(find.text('Bookmark')),
    );
    await tester.tap(find.byType(PostGridItem));
    await finger.up();
    await tester.pumpAndSettle();
    expect(
      tester.state<NavigatorState>(find.byType(Navigator)).canPop(),
      isFalse,
    );
    expect(find.text('2 items selected'), findsOneWidget);
    await page.close(tester);
  });

  for (final revoke in ['visibility', 'profile', 'filter', 'authorization']) {
    testWidgets(
      'native preview binds the second profile and retires on $revoke change',
      (tester) async {
        final requests = <ContentAccessKey?>[];
        final paths = <String>[];
        final page = _Harness(
          selection: true,
          loadImages: true,
          mediaKeys: requests,
          visibility: true,
          onMediaRequest: (options) => paths.add(options.uri.path),
        );
        final container = page.harness.container;
        container.read(_current.notifier).state = _b;
        await page.pump(tester);
        page.calls.single.complete(101, artworkType: 'ugoira');
        await tester.pumpAndSettle();
        final access = page.controller(tester).access.key;
        expect(access.profileId, _b.id);
        await tester.longPress(find.byType(PostGridItem));
        await tester.pumpAndSettle();
        requests.clear();
        paths.clear();
        await tester.tap(find.byIcon(Icons.zoom_in));
        await tester.pumpAndSettle();
        expect(paths, contains('/original/101.jpg'));
        final preview = find.byType(QuickPreviewImageDialog);
        final scope = ProviderScope.containerOf(
          tester.element(preview),
          listen: false,
        );
        final required = scope.read(contentAccessRequiredProvider);
        final key = scope.read(currentContentAccessKeyProvider);
        final started = requests.toList();
        requests.clear();
        if (revoke == 'visibility') {
          container.read(_visible.notifier).state = false;
        } else if (revoke == 'filter') {
          page
              .controller(tester)
              .setMediaFilter(
                const PostMediaFilter(mediaType: MediaType.image),
              );
        } else if (revoke == 'authorization') {
          (container.read(booruConfigProvider.notifier) as _PreviewProfiles)
              .revoke();
          expect(container.read(contentAccessContextProvider(access)), isNull);
        } else {
          container.read(_current.notifier).state = _a;
        }
        // The grid deliberately shows an indefinite loader after access loss.
        await _until(tester, () => preview.evaluate().isEmpty);
        await tester.pump();
        expect(required, isTrue);
        expect(key, access);
        expect(started, isNotEmpty);
        expect(started, everyElement(access));
        expect(requests, isEmpty);
        expect(
          tester.state<NavigatorState>(find.byType(Navigator)).canPop(),
          isFalse,
        );
        await page.close(tester);
      },
    );
  }

  testWidgets('native projection releases visibility watches after filtering', (
    tester,
  ) async {
    var disposed = 0;
    final page = _Harness(
      selection: true,
      visibility: true,
      onVisibilityDispose: () => disposed++,
    );
    await page.pump(tester);
    page.calls.single.complete(101, count: 2, animations: {101});
    await tester.pumpAndSettle();
    final before = disposed;
    page
        .controller(tester)
        .setMediaFilter(const PostMediaFilter(mediaType: MediaType.image));
    await tester.pumpAndSettle();
    await tester.pump();
    expect(find.byType(PostGridItem), findsNothing);
    expect(disposed, greaterThan(before));
    await page.close(tester);
  });

  for (final action in [null, kDisabledAction, kSelectAction]) {
    testWidgets(
      'animation respects the Post Menu preference and ${action ?? 'default'} long press',
      (tester) async {
        final config = BooruConfig.fromJson({
          ..._a.toJson(),
          'postGestures': const PostGestureConfig.undefined()
              .withPreviewLongPress(action)
              .toJson(),
        });
        final page = _Harness(selection: true, postMenu: true, profile: config);
        final router = _RecordingRouter();
        page.harness.router = router;
        page.harness.container.read(_current.notifier).state = config;
        await page.pump(tester);
        page.calls.single.complete(101, artworkType: 'ugoira');
        await tester.pumpAndSettle();
        await tester.longPress(find.byType(PostGridItem));
        await tester.pumpAndSettle();
        expect(router.opened, isEmpty);
        if (action == null) {
          expect(find.byType(CollectionSelectionBar), findsNothing);
          await tester.tap(find.text('Select'));
          await tester.pumpAndSettle();
        }
        expect(find.text('Select'), findsNothing);
        expect(
          find.text('1 item selected'),
          action == kDisabledAction ? findsNothing : findsOneWidget,
        );
        expect(page.calls, hasLength(1));
        await page.close(tester);
      },
    );
  }

  testWidgets(
    'animation selection cannot follow the same Work into another privacy or profile',
    (tester) async {
      final page = _Harness(selection: true);
      await page.pump(tester);
      Future<void> open(int request, String profileId, String privacy) async {
        await _until(tester, () => page.calls.length == request);
        expect(page.calls.last.options.queryParameters['restrict'], privacy);
        page.calls.last.complete(101, artworkType: 'ugoira');
        await tester.pumpAndSettle();
        expect(page.controller(tester).access.key.profileId, profileId);
        expect(find.byType(PostGridItem), findsOneWidget);
        expect(find.byType(CollectionSelectionBar), findsNothing);
      }

      Future<void> select() async {
        await tester.longPress(find.byType(PostGridItem));
        await tester.pumpAndSettle();
        expect(find.text('1 item selected'), findsOneWidget);
      }

      await open(1, _a.id, 'public');
      await select();
      await _selectPrivate(tester);
      await open(2, _a.id, 'private');
      await select();
      page.harness.container.read(_current.notifier).state = _b;
      await open(3, _b.id, 'public');
      await page.close(tester);
    },
  );

  for (final (first, second) in [(0, 1), (1, 0)]) {
    testWidgets(
      'mixed Favorites toggle only the touched card, starting at $first',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final page = _Harness(selection: true);
        final router = _RecordingRouter();
        page.harness.router = router;
        await page.pump(tester);
        page.calls.single.complete(
          101,
          count: 3,
          animations: {101, 103},
          titles: {102: 'B · Still'},
        );
        await tester.pumpAndSettle();
        final grid = page.controller(tester);
        expect(grid.entries.map((entry) => entry.reference.sourceKey), [
          'work-page:101:0',
          'work:102',
          'work-page:103:0',
        ]);
        final selection =
            tester
                    .widget<OrderedSelectionCanvas>(
                      find.byType(OrderedSelectionCanvas),
                    )
                    .controller
                as OrderedSelectionController;
        final keys = grid.viewerEntries
            .map((entry) => entry.occurrenceId)
            .toList();
        Finder card(int index) => find.byWidgetPredicate(
          (widget) =>
              widget is AutoScrollTag && widget.key == ValueKey(keys[index]),
        );
        void verify(Set<int> wanted) {
          expect(router.opened, isEmpty);
          expect(
            selection.selectedKeys,
            unorderedEquals(wanted.map((i) => keys[i])),
          );
          expect(
            find.byType(CollectionSelectionBar),
            wanted.isEmpty ? findsNothing : findsOneWidget,
          );
          for (final i in [0, 1, 2]) {
            final mark = find.descendant(
              of: card(i),
              matching: find.byType(KurumiSelectableItem),
            );
            expect(
              tester.widget<KurumiSelectableItem>(mark).isSelected,
              wanted.contains(i),
            );
            if (i == 1 && wanted.isNotEmpty) {
              final still = tester.widget<PoolGridItem>(
                find.byType(PoolGridItem),
              );
              expect(
                tester.getRect(mark).bottom,
                lessThanOrEqualTo(
                  tester.getRect(find.byWidget(still.image)).bottom,
                ),
                reason:
                    'The still selection indicator must stay inside the cover',
              );
            }
          }
          expect(
            find.byType(PixivFavoriteControl),
            wanted.isEmpty ? findsNWidgets(3) : findsNothing,
          );
          final works = find.byType(PixivSelectedWorksBookmarkButton);
          if (wanted.length == 1 && wanted.contains(1)) {
            expect(
              tester
                  .widget<PixivSelectedWorksBookmarkButton>(works)
                  .groups
                  .single
                  .summary
                  .reference
                  .sourceKey,
              'work:102',
            );
          } else {
            expect(
              works,
              findsNothing,
              reason: 'A Work-only action cannot represent selected Posts',
            );
          }
        }

        await tester.longPress(card(first));
        await tester.pumpAndSettle();
        verify({first});
        await tester.tap(card(second));
        await tester.pumpAndSettle();
        verify({first, second});
        await tester.tap(card(first));
        await tester.pumpAndSettle();
        verify({second});
        await tester.tap(card(second));
        await tester.pumpAndSettle();
        verify({});
        await tester.tap(card(2));
        await tester.pumpAndSettle();
        final opened = router.opened.single;
        expect(opened.initialIndex, 2);
        expect(opened.entries![2].occurrenceId, keys[2]);
        expect(opened.config?.id, _a.id);
        expect(page.calls, hasLength(1));
        await page.close(tester);
      },
    );
  }

  testWidgets('a confirmed removal refreshes the matching list on return', (
    tester,
  ) async {
    final page = _Harness();
    await page.pump(tester);
    page.calls.single.complete(10);
    final controller = page.controller(tester);
    await _until(tester, () => controller.entries.length == 1);
    final navigator = Navigator.of(
      tester.element(find.byType(PixivFavoritesPage)),
    );
    navigator.push<void>(
      MaterialPageRoute(
        builder: (_) => Scaffold(
          body: Center(
            child: PixivFavoriteControl(
              access: controller.access,
              illustId: 10,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final heart = find.byType(FavoritePostButton);
    final glyph = find.descendant(of: heart, matching: find.byType(Icon));
    expect(tester.widget<FavoritePostButton>(heart).isFaved, isTrue);
    await tester.tap(heart);
    await _until(tester, () => page.calls.length == 2);
    expect(tester.widget<Icon>(glyph).fill, isNull);
    expect(
      tester
          .widget<IconButton>(
            find.descendant(of: heart, matching: find.byType(IconButton)),
          )
          .onPressed,
      isNull,
    );
    page.calls.last.reply({
      'bookmark_detail': {'is_bookmarked': true, 'restrict': 'public'},
    });
    await _until(tester, () => page.calls.length == 3);
    expect(page.calls.last.options.path, '/v1/illust/bookmark/delete');
    expect(page.calls.last.options.data, {'illust_id': 10});
    page.calls.last.reply({});
    await _until(tester, () => page.calls.length == 4);
    expect(tester.widget<Icon>(glyph).fill, isNull);
    page.calls.last.reply({
      'bookmark_detail': {'is_bookmarked': false},
    });
    await _until(
      tester,
      () => tester.widget<FavoritePostButton>(heart).enabled,
    );
    await tester.pumpAndSettle();
    expect(page.calls, hasLength(4));
    expect(controller.entries.single.reference.sourceKey, 'work:10');

    navigator.pop();
    await _until(tester, () => page.calls.length == 5);
    expect(page.calls.last.options.path, '/v1/user/bookmarks/illust');
    expect(page.calls.last.options.queryParameters['restrict'], 'public');
    expect(page.calls.last.options.queryParameters['max_bookmark_id'], isNull);
    page.calls.last.reply({'illusts': []});
    await _until(tester, () => controller.entries.isEmpty);
    await page.close(tester);
  });

  testWidgets('a filtered Pixiv Favorites page follows its cursor to a GIF', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final page = _Harness(mediaFilters: true);
    await page.pump(tester);
    page.calls.single.complete(1, count: 60, more: true, cursor: '120');
    final controller = page.controller(tester);
    await _until(tester, () => !controller.loadingMore);
    expect(page.calls, hasLength(1));

    final type = find.byKey(const ValueKey('timeline-media-media_type'));
    await tester.ensureVisible(type);
    await tester.tap(type);
    await _until(
      tester,
      () => find.text('GIFs').hitTestable().evaluate().isNotEmpty,
    );
    await tester.tap(find.text('GIFs').hitTestable());
    await _until(tester, () => page.calls.length == 2);
    expect(controller.entries, isEmpty);
    expect(page.calls.last.options.queryParameters['max_bookmark_id'], '120');
    page.calls.last.complete(22, originalFormat: 'gif');
    await _until(tester, () => !controller.loadingMore);
    expect(controller.entries.single.reference.sourceKey, 'work:22');
    expect(controller.hasMore, isFalse);
    expect(page.calls, hasLength(2));
    await page.close(tester);
  });

  testWidgets('Pixiv Ugoira matches GIFs while video and PNG yield zero', (
    tester,
  ) async {
    final page = _Harness(mediaFilters: true);
    await page.pump(tester);
    page.calls.single.complete(1, artworkType: 'ugoira');
    final controller = page.controller(tester);
    await _until(tester, () => !controller.loadingMore);
    expect(controller.entries, hasLength(1));

    final type = find.byKey(const ValueKey('timeline-media-media_type'));
    await tester.tap(type);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Videos'));
    await tester.pumpAndSettle();
    expect(controller.entries, isEmpty);
    await tester.tap(find.text('GIFs'));
    await tester.pumpAndSettle();
    expect(controller.entries, hasLength(1));
    await tester.tap(find.text('All'));
    await tester.pumpAndSettle();
    expect(find.text('Videos'), findsOneWidget);
    await tester.tapAt(const Offset(350, 480));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('timeline-media-filetype')));
    await tester.pumpAndSettle();
    expect(find.text('AVIF'), findsNothing);
    expect(find.text('MP4'), findsNothing);
    await tester.tap(find.text('PNG'));
    await tester.pumpAndSettle();
    expect(controller.entries, isEmpty);
    await page.close(tester);
  });

  testWidgets('File Type toggles formats in one Favorites dropdown', (
    tester,
  ) async {
    final page = _Harness(mediaFilters: true);
    await page.pump(tester);
    page.calls.single.complete(1);
    final controller = page.controller(tester);
    await _until(tester, () => !controller.loadingMore);
    final fileType = find.byKey(const ValueKey('timeline-media-filetype'));
    await tester.tap(fileType);
    await tester.pumpAndSettle();
    expect(find.text('Search expression'), findsNothing);
    await tester.tap(find.text('PNG'));
    await tester.pumpAndSettle();
    expect(controller.mediaFilter.formats.map((format) => format.name), [
      'png',
    ]);
    expect(controller.entries, isEmpty);
    await tester.tap(find.text('JPEG'));
    await tester.pumpAndSettle();
    expect(
      controller.mediaFilter.formats.map((format) => format.name),
      unorderedEquals(['png', 'jpg']),
    );
    expect(controller.entries, hasLength(1));
    expect(find.text('JPEG +1'), findsOneWidget);
    await tester.tap(find.text('All'));
    await tester.pumpAndSettle();
    expect(controller.mediaFilter.formats, isEmpty);
    expect(find.text('Search expression'), findsNothing);
    await page.close(tester);
  });

  testWidgets(
    'Favorites starts a bounded thumbnail range before those posts enter the viewport',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final starts = <(String, DateTime)>[];
      final page = _Harness(
        loadImages: true,
        onMediaRequest: (options) {
          if (options.uri.host == 'i.pximg.net') {
            starts.add((options.uri.toString(), tester.binding.clock.now()));
          }
        },
      );
      await page.pump(tester);
      expect(find.byKey(const ValueKey('favorites-page-menu')), findsOneWidget);
      page.calls.single.complete(1, count: 60);
      await _until(tester, () => !page.controller(tester).refreshing);
      await drain(tester);
      await _until(tester, () => starts.isNotEmpty);
      final requested = starts.map((s) => s.$1).toSet();
      expect(requested, isNotEmpty);
      expect(requested.length, lessThan(60));
      final images = find.byType(BooruImage, skipOffstage: false);
      final ahead = images.evaluate().where(
        (e) =>
            requested.contains((e.widget as BooruImage).imageUrl) &&
            tester.getRect(find.byWidget(e.widget, skipOffstage: false)).top >=
                844,
      );
      expect(
        ahead,
        isNotEmpty,
        reason: 'An HTTP request must begin while its cached tile is still below the viewport.',
      );
      final scrollView = tester.widget<CustomScrollView>(
        find.descendant(
          of: find.byType(NativeContentGrid),
          matching: find.byType(CustomScrollView),
        ),
      );
      expect(scrollView.scrollCacheExtent?.style, CacheExtentStyle.viewport);
      expect(scrollView.scrollCacheExtent?.value, 1);
      expect(page.calls, hasLength(1));
      await page.close(tester);
    },
  );

  testWidgets(
    'automatic Favorites failure stops, explicit retry retains the cursor, and refresh renews the budget',
    (tester) async {
      final page = _Harness();
      await page.pump(tester);
      page.calls.single.complete(1, more: true);
      await tester.pump();
      await tester.pump();
      await _until(tester, () => page.calls.length == 2);
      page.calls.last.response.complete(ResponseBody.fromString('{}', 503));
      await _until(tester, () => !page.controller(tester).loadingMore);
      expect(page.controller(tester).errors.value, isNotNull);
      await tester.pump();
      expect(
        find.text(
          tester
              .element(find.byType(PixivFavoritesPage))
              .t
              .search
              .errors
              .failed_to_load_data,
        ),
        findsOneWidget,
      );
      expect(page.calls, hasLength(2));
      final retry = page.controller(tester).fetchMore();
      await tester.pump();
      await _until(tester, () => page.calls.length == 3);
      expect(page.calls.last.options.queryParameters['max_bookmark_id'], '90');
      page.calls.last.complete(2);
      await _until(tester, () => !page.controller(tester).loadingMore);
      await retry;
      expect(page.controller(tester).entries, hasLength(2));
      final refresh = page.controller(tester).refresh();
      await _until(tester, () => page.calls.length == 4);
      expect(
        page.calls.last.options.queryParameters['max_bookmark_id'],
        isNull,
      );
      page.calls.last.complete(11, more: true, cursor: '50');
      await _until(tester, () => !page.controller(tester).refreshing);
      await refresh;
      await tester.pump();
      await tester.pump();
      await _until(tester, () => page.calls.length == 5);
      expect(page.calls.last.options.queryParameters['max_bookmark_id'], '50');
      page.calls.last.complete(12);
      await _until(tester, () => !page.controller(tester).loadingMore);
      expect(
        page
            .controller(tester)
            .entries
            .map((p) => int.parse(p.reference.sourceKey.split(':').last)),
        [11, 12],
      );
      await page.close(tester);
    },
  );

  testWidgets(
    'short Favorites pages prefetch at most three cursors and retain manual continuation',
    (tester) async {
      tester.view.physicalSize = const Size(390, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final page = _Harness();
      await page.pump(tester);
      for (var number = 1; number <= 4; number++) {
        page.calls.last.complete(number, more: true, cursor: '${100 - number}');
        final controller = page.controller(tester);
        if (number < 4) {
          await _until(tester, () => page.calls.length == number + 1);
        } else {
          await _until(tester, () => !controller.loadingMore);
        }
      }
      await tester.pumpAndSettle();
      expect(page.calls, hasLength(4));
      expect(page.controller(tester).entries, hasLength(4));
      expect(
        page.calls
            .skip(1)
            .map((c) => c.options.queryParameters['max_bookmark_id']),
        ['99', '98', '97'],
      );
      await tester.tap(
        find
            .text(
              tester
                  .element(find.byType(PixivFavoritesPage))
                  .t
                  .infinite_scroll
                  .load_more,
            )
            .last,
      );
      await tester.pump();
      await _until(tester, () => page.calls.length == 5);
      expect(page.calls.last.options.queryParameters['max_bookmark_id'], '96');
      page.calls.last.complete(5);
      await _until(tester, () => !page.controller(tester).loadingMore);
      expect(page.controller(tester).entries, hasLength(5));
      expect(page.controller(tester).hasMore, isFalse);
      await page.close(tester);
    },
  );

  testWidgets(
    'populated Favorites prefetch but title and privacy return only at the top',
    (tester) async {
      final page = _Harness();
      await page.pump(tester);
      page.calls.single.complete(1, count: 60, more: true);
      await _until(tester, () => !page.controller(tester).refreshing);
      await tester.pumpAndSettle();
      final scrollable = find
          .byWidgetPredicate(
            (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
          )
          .first;
      final position = tester.state<ScrollableState>(scrollable).position;
      expect(page.calls, hasLength(1));
      position.jumpTo(
        // Keep the request ahead of the end, allowing masonry to refine the
        // estimate for Work captions as further cards enter its layout cache.
        position.maxScrollExtent - position.viewportDimension * 1.5,
      );
      await tester.pump();
      await tester.pump();
      await _until(tester, () => page.calls.length == 2);
      expect(position.extentAfter, greaterThan(0));
      expect(page.calls.last.options.queryParameters['max_bookmark_id'], '90');
      page.calls.last.complete(101, count: 60);
      await _until(tester, () => !page.controller(tester).loadingMore);
      final privacy = find.byKey(
        const ValueKey('pixiv-favorites-privacy'),
        skipOffstage: false,
      );
      final title = find.text('Favorites', skipOffstage: false);
      await tester.drag(scrollable, const Offset(0, -400));
      await tester.pumpAndSettle();
      expect(privacy.hitTestable(), findsNothing);
      expect(title.hitTestable(), findsNothing);
      await tester.drag(scrollable, const Offset(0, 40));
      await tester.pumpAndSettle();
      expect(privacy.hitTestable(), findsNothing);
      expect(title.hitTestable(), findsNothing);
      expect(
        find.byType(NativeContentConfigurationHeader).hitTestable(),
        findsOneWidget,
      );
      expect(position.pixels, greaterThan(200));
      position.jumpTo(0);
      await tester.pumpAndSettle();
      expect(privacy.hitTestable(), findsOneWidget);
      expect(title.hitTestable(), findsOneWidget);
      expect(page.calls, hasLength(2));
      expect(tester.takeException(), isNull);
      await page.close(tester);
    },
  );

  for (final private in [false, true]) {
    testWidgets(
      'real Favorites continues empty pages and stops a nonempty terminal page (private=$private)',
      (tester) async {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final page = _Harness();
        await page.pump(tester);
        if (private) {
          final old = page.calls.single;
          await _selectPrivate(tester);
          await _until(tester, () => page.calls.length == 2);
          old.complete(99);
        }
        final start = page.calls.length;
        page.calls.last.complete(1, visible: false, more: true);
        final controller = page.controller(tester);
        await _until(tester, () => !controller.refreshing);
        expect(controller.entries, isEmpty);
        expect(controller.hasMore, isTrue);
        for (final (requested, cursor, visible) in [
          ('90', '80', false),
          ('80', '70', true),
        ]) {
          // Empty-but-continuing pages now use the shared bounded fill cycle.
          await tester.pump();
          await tester.pump();
          await _until(tester, () => !page.calls.last.response.isCompleted);
          expect(
            page.calls.last.options.queryParameters['restrict'],
            private ? 'private' : 'public',
          );
          expect(
            page.calls.last.options.queryParameters['max_bookmark_id'],
            requested,
          );
          page.calls.last.complete(
            3,
            visible: visible,
            more: !visible,
            cursor: cursor,
          );
          await tester.pump();
          if (visible) {
            await _until(tester, () => !controller.loadingMore);
          } else {
            await _until(tester, () => page.calls.length == start + 2);
          }
          expect(controller.hasMore, !visible);
          expect(
            controller.entries.map(
              (entry) => int.parse(entry.reference.sourceKey.split(':').last),
            ),
            visible ? [3] : <int>[],
          );
        }
        expect(page.calls, hasLength(start + 2));
        final label = tester
            .element(find.byType(PixivFavoritesPage))
            .t
            .infinite_scroll
            .load_more;
        expect(find.widgetWithText(FilledButton, label), findsNothing);
        expect(tester.takeException(), isNull);
        await page.close(tester);
      },
    );
  }

  testWidgets(
    'Favorites privacy buttons work at 320 dp, enlarged text and keyboard while loading',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      tester.view.viewInsets = const FakeViewPadding(bottom: 220);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final page = _Harness();
      await page.pump(tester);
      final old = page.calls.single;
      await _selectPrivate(tester);
      await _until(tester, () => page.calls.length == 2);
      expect(old.cancelled, isTrue);
      expect(page.calls.last.options.queryParameters['restrict'], 'private');
      page.calls.last.complete(2, visible: false);
      old.complete(99);
      await _until(tester, () => !page.controller(tester).refreshing);
      expect(page.controller(tester).entries, isEmpty);
      expect(tester.takeException(), isNull);
      await page.close(tester);
    },
  );

  testWidgets(
    'an unverified replacement credential issues no old-account Favorites request',
    (tester) async {
      final page = _Harness();
      await page.pump(tester);
      final old = page.calls.single;
      page.harness.container
          .read(_current.notifier)
          .state = BooruConfig.fromJson({
        ..._a.toJson(),
        'apiKey': 'fixture-new-account',
        'login': '',
        'passHash': null,
      });
      await _until(
        tester,
        () => find.byType(NativeContentGrid).evaluate().isEmpty,
      );
      await _until(tester, () => old.cancelled);
      expect(page.calls, hasLength(1));
      old.complete(99);
      await tester.pumpAndSettle();
      expect(page.calls, hasLength(1));
      page.harness.container.read(_current.notifier).state = _b;
      await _until(tester, () => page.calls.length == 2);
      expect(page.calls.last.options.queryParameters['user_id'], 200);
      page.calls.last.complete(20);
      await _until(tester, () => page.controller(tester).entries.isNotEmpty);
      expect(
        page.controller(tester).entries.single.reference.sourceKey,
        'work:20',
      );
      await page.close(tester);
    },
  );
  for (final whileLoadingMore in [false, true]) {
    testWidgets(
      'cosmetic profile changes replace the captured Favorites session ($whileLoadingMore)',
      (tester) async {
        final page = _Harness();
        await page.pump(tester);
        final first = page.controller(tester);
        Future<void>? loading;
        if (whileLoadingMore) {
          page.calls[0].complete(1, more: true);
          await _until(tester, () => first.entries.isNotEmpty);
          loading = first.fetchMore();
          await tester.pump();
          await _until(tester, () => page.calls.length == 2);
        }
        final oldCall = page.calls.last;
        page.harness.container.read(_current.notifier).state = _a.copyWith(
          name: 'Renamed',
        );
        await _until(
          tester,
          () => page.calls.length == (whileLoadingMore ? 3 : 2),
        );
        final current = page.controller(tester);
        expect(current, isNot(same(first)));
        expect(oldCall.cancelled, isTrue);
        expect(page.calls.last.options.queryParameters['user_id'], 100);
        page.calls.last.complete(2);
        oldCall.complete(99);
        if (loading != null) await loading;
        await _until(tester, () => current.entries.isNotEmpty);
        expect(
          current.entries.map(
            (entry) => int.parse(entry.reference.sourceKey.split(':').last),
          ),
          [2],
        );
        expect(current.errors.value, isNull);
        final refreshed = current.refresh();
        await _until(
          tester,
          () => !page.calls.last.response.isCompleted,
        );
        page.calls.last.complete(3);
        await tester.pumpAndSettle();
        await refreshed;
        expect(
          current.entries.map(
            (entry) => int.parse(entry.reference.sourceKey.split(':').last),
          ),
          [3],
        );
        await page.close(tester);
      },
    );
  }

  testWidgets(
    'privacy and account changes cancel old Favorites requests and results',
    (tester) async {
      final page = _Harness();
      await page.pump(tester);
      final public = page.calls.single;
      final context = tester.element(find.byType(PixivFavoritesPage));
      await _selectPrivate(tester);
      await _until(tester, () => page.calls.length == 2);
      expect(public.cancelled, isTrue);
      expect(page.calls.last.options.queryParameters['restrict'], 'private');
      final private = page.calls.last;
      page.harness.container.read(_current.notifier).state = _b;
      await _until(tester, () => page.calls.length == 3);
      expect(private.cancelled, isTrue);
      expect(page.calls.last.options.queryParameters['user_id'], 200);
      expect(page.calls.last.options.queryParameters['restrict'], 'public');
      page.calls.last.complete(20);
      public.complete(10);
      private.complete(11);
      final current = page.controller(tester);
      await _until(tester, () => current.entries.isNotEmpty);
      expect(current.entries.single.reference.sourceKey, 'work:20');
      expect(current.access.key.profileId, _b.id);
      expect(context.mounted, isTrue);
      expect(tester.takeException(), isNull);
      await page.close(tester);
    },
  );
}

Future<void> _selectPrivate(WidgetTester tester) async {
  final selector = find.byType(KurumiSegmentedButton<PixivBookmarkVisibility>);
  expect(selector, findsOneWidget);
  expect(find.text('Public').hitTestable(), findsOneWidget);
  expect(find.text('Private').hitTestable(), findsOneWidget);
  final public = tester.getRect(find.text('Public'));
  final private = tester.getRect(find.text('Private'));
  expect(public.center.dy, closeTo(private.center.dy, .5));
  expect(public.right, lessThan(private.left));
  await tester.tap(find.text('Private'));
  await tester.pump();
}

BooruConfig _profile(int account, String id) => BooruConfig.fromJson({
  ...BooruConfig.defaultConfig(
    booruType: BooruType.pixiv,
    url: 'https://www.pixiv.net',
    customDownloadFileNameFormat: null,
  ).toJson(),
  'id': id,
  'apiKey': 'fixture-refresh-$account',
  'passHash': PixivExtraData(userId: '$account').toPassHash(),
});

Future<void> _until(WidgetTester tester, bool Function() condition) async {
  for (var frame = 0; frame < 100 && !condition(); frame++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
  expect(condition(), isTrue);
}

class _RecordingRouter implements GoRouter {
  final opened = <DetailsRouteContext<Post>>[];
  @override
  Future<T?> push<T extends Object?>(String location, {Object? extra}) async {
    opened.add(extra! as DetailsRouteContext<Post>);
    return null;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _EmptyLibrary extends BookmarkLibraryNotifier {
  @override
  BookmarkLibraryState build() =>
      BookmarkLibraryState(bookmarks: const [], groups: const []);
}

class _PreviewProfiles extends BooruConfigNotifier {
  _PreviewProfiles() : super(initialConfigs: [_a, _b]);
  void revoke() => state = [_a];
}

class _GestureRecorder extends PixivRepository {
  _GestureRecorder({required super.ref, required this.calls});

  final List<(String?, Post)> calls;

  @override
  bool handlePostGesture(WidgetRef ref, String? action, Post post) {
    calls.add((action, post));
    return true;
  }
}

class _Harness {
  _Harness({
    this.lookup = false,
    this.visibility = false,
    this.onVisibilityDispose,
    this.mediaKeys,
    this.profile,
    this.selection = false,
    this.gestures,
    this.postMenu = false,
    this.loadImages = false,
    this.onMediaRequest,
    this.mediaFilters = false,
  });
  final bool mediaFilters;
  final bool lookup;
  final bool visibility;
  final VoidCallback? onVisibilityDispose;
  final List<ContentAccessKey?>? mediaKeys;
  final bool selection;
  final List<(String?, Post)>? gestures;
  final bool postMenu;
  final BooruConfig? profile;
  final bool loadImages;
  final void Function(RequestOptions)? onMediaRequest;
  final calls = <_Request>[];
  final clients = <Dio>[];
  late final harness = FollowingTopicHarness(
    loadImages: loadImages,
    onMediaRequest: (options) {
      mediaKeys?.add(null);
      onMediaRequest?.call(options);
    },
    profiles: [
      profile ?? _a,
      _b,
      if (lookup)
        BooruConfig.fromJson({
          ...BooruConfig.defaultConfig(
            booruType: BooruType.danbooru,
            url: 'https://danbooru.donmai.us',
            customDownloadFileNameFormat: null,
          ).toJson(),
          'id': '11111111-1111-4111-8111-111111111111',
        }),
    ],
    settings: postMenu
        ? Settings.defaultSettings.copyWith(postLongPressContextMenu: true)
        : null,
    booruBuilder: selection ? (_) => PixivBuilder() : null,
    overrides: [
      if (gestures case final calls?)
        booruRepoProvider.overrideWith(
          (ref, _) => _GestureRecorder(ref: ref, calls: calls),
        ),
      if (lookup)
        miscDataStoreProvider.overrideWithValue(MemoryMiscDataStore()),
      if (mediaKeys != null)
        booruConfigProvider.overrideWith(_PreviewProfiles.new),
      if (selection) bookmarkProvider.overrideWith(_EmptyLibrary.new),
      if (visibility)
        contentPostVisibilityProvider.overrideWith((ref, request) {
          if (onVisibilityDispose != null) ref.onDispose(onVisibilityDispose!);
          return AsyncData(ref.watch(_visible));
        }),
      booruGroupCapabilityProvider.overrideWith(
        (ref, _) => createPixivGroupCapability(ref),
      ),
      currentReadOnlyBooruConfigProvider.overrideWith(
        (ref) => ref.watch(_current),
      ),
      contentMediaDioProvider.overrideWith((ref, key) {
        final dio = Dio()
          ..httpClientAdapter = _MediaAdapter((options) {
            mediaKeys?.add(key);
            onMediaRequest?.call(options);
          }, serveImage: mediaKeys != null);
        ref.onDispose(dio.close);
        return dio;
      }),
      mediaOverrideDioProvider.overrideWith((ref, auth) {
        final dio = Dio()
          ..httpClientAdapter = _MediaAdapter((options) {
            mediaKeys?.add(null);
            onMediaRequest?.call(options);
          });
        ref.onDispose(dio.close);
        return dio;
      }),
      pixivClientProvider.overrideWith((ref, auth) {
        final dio = Dio(BaseOptions(baseUrl: kPixivApiBaseUrl));
        clients.add(dio);
        dio.httpClientAdapter = _Adapter(calls);
        return PixivClient(accessToken: 'fixture-access', dio: dio);
      }),
    ],
  );

  Future<void> pump(WidgetTester tester) async {
    await harness.pump(
      tester,
      mediaFilters
          ? const MediaFilterView(
              collectionControls: true,
              child: PixivFavoritesPage(),
            )
          : const PixivFavoritesPage(),
    );

    await _until(tester, () => calls.isNotEmpty);
  }

  NativeContentController controller(WidgetTester tester) =>
      NativeContentGrid.controllerOf(
        tester.element(find.byType(CustomScrollView).first),
      );

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    harness.dispose();
    for (final dio in clients) {
      dio.close(force: true);
    }
  }
}

class _Request {
  _Request(this.options, Future<void>? cancellation) {
    cancellation?.then((_) => cancelled = true);
  }
  final RequestOptions options;
  final response = Completer<ResponseBody>();
  var cancelled = false;

  void reply(Map<String, dynamic> body) => response.complete(
    ResponseBody.fromString(
      jsonEncode(body),
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    ),
  );

  void complete(
    int id, {
    bool more = false,
    bool visible = true,
    String cursor = '90',
    int count = 1,
    String originalFormat = 'jpg',
    String artworkType = 'illust',
    Set<int> animations = const {},
    Map<int, String> titles = const {},
  }) => response.complete(
    ResponseBody.fromString(
      jsonEncode({
        'illusts': [
          for (var artworkId = id; artworkId < id + count; artworkId++)
            {
              'id': artworkId,
              'title': ?titles[artworkId],
              'width': 100,
              'height': 100,
              'type': animations.contains(artworkId) ? 'ugoira' : artworkType,
              'page_count': 1,
              'visible': visible,
              'user': {'id': 99, 'name': 'Fixture'},
              'image_urls': {'medium': 'https://i.pximg.net/$artworkId.jpg'},
              'meta_single_page': {
                'original_image_url':
                    'https://i.pximg.net/original/$artworkId.$originalFormat',
              },
            },
        ],
        if (more)
          'next_url':
              'https://app-api.pixiv.net/v1/user/bookmarks/illust?user_id=${options.queryParameters['user_id']}&restrict=${options.queryParameters['restrict']}&max_bookmark_id=$cursor',
      }),
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    ),
  );
}

class _Adapter implements HttpClientAdapter {
  _Adapter(this.calls);
  final List<_Request> calls;
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? stream,
    Future<void>? cancellation,
  ) {
    final call = _Request(options, cancellation);
    calls.add(call);
    return call.response.future;
  }

  @override
  void close({bool force = false}) {}
}

class _MediaAdapter implements HttpClientAdapter {
  _MediaAdapter(this.onRequest, {this.serveImage = false});
  final bool serveImage;
  final void Function(RequestOptions)? onRequest;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? stream,
    Future<void>? cancellation,
  ) async {
    onRequest?.call(options);
    if (serveImage) {
      return ResponseBody.fromBytes(
        base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR4nGP6zwAAAgcBApocMXEAAAAASUVORK5CYII=',
        ),
        200,
        headers: const {
          Headers.contentTypeHeader: ['image/png'],
        },
      );
    }
    return ResponseBody.fromString('', 404);
  }

  @override
  void close({bool force = false}) {}
}
