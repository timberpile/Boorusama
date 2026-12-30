import 'dart:async';

import 'package:booru_clients/pixiv.dart';
import 'package:boorusama/boorus/pixiv/posts/types.dart';
import 'package:boorusama/boorus/pixiv/works/work_mapper.dart';
import 'package:boorusama/boorus/pixiv/works/work_presentation.dart';
import 'package:boorusama/core/content/groups/group_source_provider.dart';
import 'package:boorusama/core/posts/details/src/routes/details_route_context.dart';
import 'package:boorusama/core/posts/listing/src/widgets/post_grid_item.dart';
import 'package:boorusama/core/router.dart';
import 'package:boorusama/core/selection/collection_selection_bar.dart';
import 'package:flutter/services.dart';
import 'package:boorusama/core/content/types.dart';
import 'package:boorusama/core/content/widgets/native_content_grid.dart';
import 'package:boorusama/core/navigation/destination_activity.dart';
import 'package:boorusama/core/posts/filter/src/types/post_media_filter.dart';
import 'package:boorusama/core/posts/listing/src/types/page_mode.dart';
import 'package:boorusama/core/posts/listing/src/widgets/post_grid_prefetch.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:boorusama/core/content/content_access_provider.dart';
import 'package:boorusama/core/posts/listing/src/widgets/sliver_post_grid_place_holder.dart';

import '../search/following_topics/following_topic_test_utils.dart';

import 'package:flutter_test/flutter_test.dart';

import '../../boorus/pixiv/works/work_test_fixtures.dart';

GroupContentEntry entry(int id) => GroupContentEntry(
  summary: ContentGroupSummary(
    reference: const ContentReferenceCodec().parse(
      engine: workAccess().key.engine,
      site: Uri.parse('https://www.pixiv.net'),
      kind: ContentKind.group,
      sourceKey: 'work:$id',
    ),
    title: 'Fixture $id',
    memberCount: 3,
  ),
);

class _RecordingRouter extends Fake implements GoRouter {
  final opened = <DetailsRouteContext<Post>>[];

  @override
  Future<T?> push<T extends Object?>(String location, {Object? extra}) async {
    opened.add(extra! as DetailsRouteContext<Post>);
    return null;
  }
}

void main() {
  testWidgets('a skipped Post never aliases a selectable native card', (
    tester,
  ) async {
    final config = workAccess().config!;
    final harness = FollowingTopicHarness(
      profiles: [config],
      overrides: [
        booruGroupCapabilityProvider.overrideWith(
          (ref, _) => createPixivGroupCapability(ref),
        ),
      ],
    );
    addTearDown(harness.dispose);
    final calls = <List<String>>[];
    await harness.pump(
      tester,
      Scaffold(
        body: Consumer(
          builder: (_, ref, _) {
            final access = ref.watch(contentProfileAccessProvider(config.id));
            if (access == null) return const SizedBox.shrink();
            return NativeContentGrid(
              access: access,
              canSelectPost: (post) => post.illustId == 103,
              groupSelectionActions: (_, groups) {
                calls.add([
                  for (final group in groups) group.summary.reference.sourceKey,
                ]);
                return [];
              },
              fetchPage: (_) async => NativeContentPage(
                entries: pixivWorkListingEntries(
                  PixivIllustListResult(
                    illusts: [
                      work(id: 101, type: 'ugoira'),
                      work(id: 102),
                      work(id: 103, type: 'ugoira'),
                    ],
                  ),
                  access: access,
                ),
                hasMore: false,
              ),
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    final cards = find.byType(PostGridItem);
    final grid = NativeContentGrid.controllerOf(tester.element(cards.first));
    final router = _RecordingRouter();
    harness.router = router;
    await tester.tap(cards.first);
    await tester.pumpAndSettle();
    final opened = router.opened.single;
    expect(opened.initialIndex, 0);
    expect(
      opened.entries!.first.occurrenceId,
      grid.viewerEntries.first.occurrenceId,
    );
    final b = grid.viewerEntries[1].occurrenceId;
    final c = grid.viewerEntries[2].occurrenceId;
    await tester.longPress(find.text('Work 102'));
    await tester.pumpAndSettle();
    final selection = tester
        .widget<CollectionSelectionBar>(find.byType(CollectionSelectionBar))
        .controller;
    expect(selection.entries, [b, c]);
    expect(calls.last, ['work:102']);
    await tester.tap(cards.first);
    await tester.pumpAndSettle();
    expect(selection.selectedKeys, {b});
    expect(router.opened, hasLength(1));
    calls.clear();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.tap(cards.last);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pumpAndSettle();
    expect(selection.selectedKeys, {b, c});
    expect(calls, isEmpty);
    grid.setMediaFilter(const PostMediaFilter(mediaType: MediaType.gif));
    await tester.pumpAndSettle();
    expect(selection.entries, [c]);
    expect(selection.selectedKeys, {c});
    expect(calls, isEmpty);
    await tester.tap(cards.last);
    await tester.pumpAndSettle();
    expect(selection.isActive, isFalse);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test(
    'group formats reproject loaded entries and retain viewer identities',
    () async {
      final known = GroupContentEntry(
        summary: entry(101).summary,
        loadedOriginalFormats: const {
          OriginalMediaFormat.jpg,
          OriginalMediaFormat.png,
        },
      );
      final unknown = entry(102);
      var requests = 0;
      final controller = NativeContentController(
        access: workAccess(),
        current: () => true,
        fetchPage: (_) async {
          requests++;
          return NativeContentPage(entries: [known, unknown], hasMore: true);
        },
      );
      addTearDown(controller.dispose);
      await controller.refresh();
      final knownOccurrence = controller.viewerEntries.first;
      controller.setMediaFilter(
        const PostMediaFilter(formats: {OriginalMediaFormat.webp}),
      );
      expect(controller.entries, isEmpty);
      expect(controller.hasMore, isTrue);
      controller.setMediaFilter(
        const PostMediaFilter(mediaType: MediaType.gif),
      );
      expect(controller.entries, isEmpty);
      controller.setMediaFilter(
        const PostMediaFilter(formats: {OriginalMediaFormat.png}),
      );
      expect(controller.entries, [known]);
      expect(controller.viewerEntries.first, same(knownOccurrence));
      controller.setMediaFilter(const PostMediaFilter(maximumSeconds: 5));
      expect(controller.entries, isEmpty);
      expect(controller.viewerEntries, isEmpty);
      expect(controller.hasMore, isTrue);
      expect(requests, 1);
    },
  );

  testWidgets(
    'initial placeholders and retained refresh avoid a competing spinner',
    (tester) async {
      final config = workAccess().config!;
      final harness = FollowingTopicHarness(profiles: [config]);
      addTearDown(harness.dispose);
      final replies = <Completer<NativeContentPage>>[];
      await harness.pump(
        tester,
        Scaffold(
          body: Consumer(
            builder: (_, ref, _) {
              final access = ref.watch(contentProfileAccessProvider(config.id));
              if (access == null) return const SizedBox.shrink();
              return NativeContentGrid(
                access: access,
                fetchPage: (_) {
                  final reply = Completer<NativeContentPage>();
                  replies.add(reply);
                  return reply.future;
                },
              );
            },
          ),
        ),
      );
      await tester.pump();
      expect(replies, hasLength(1));
      expect(find.byType(SliverPostGridPlaceHolder), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      replies.single.complete(
        NativeContentPage(entries: [entry(101)], hasMore: false),
      );
      await tester.pump();
      await tester.pump();
      expect(find.byType(SliverPostGridPlaceHolder), findsNothing);
      final view = find.descendant(
        of: find.byType(NativeContentGrid),
        matching: find.byType(CustomScrollView),
      );
      final controller = NativeContentGrid.controllerOf(tester.element(view));
      final refresh = controller.refresh();
      await tester.pump();
      expect(controller.entries, hasLength(1));
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.byType(SliverPostGridPlaceHolder), findsNothing);
      replies.last.completeError(StateError('offline fixture'));
      await refresh;
      await tester.pump();
      expect(controller.entries, hasLength(1));
      expect(find.text('Retry'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  test(
    'filtered empty continuation advances and a nonempty terminal batch stops',
    () async {
      final pages = <int>[];
      final controller = NativeContentController(
        access: workAccess(),
        current: () => true,
        fetchPage: (page) async {
          pages.add(page);
          return NativeContentPage(
            entries: page == 1 ? const [] : [entry(101)],
            hasMore: page == 1,
            rawCount: 25,
          );
        },
      );
      addTearDown(controller.dispose);
      await controller.refresh();
      expect(controller.entries, isEmpty);
      expect(controller.hasMore, isTrue);
      await controller.fetchMore();
      expect(controller.entries, hasLength(1));
      expect(controller.hasMore, isFalse);
      await controller.fetchMore();
      expect(pages, [1, 2]);
    },
  );

  test(
    'refresh retains entries and viewer identity until successful replacement',
    () async {
      final replacement = Completer<NativeContentPage>();
      var calls = 0;
      final controller = NativeContentController(
        access: workAccess(),
        current: () => true,
        fetchPage: (_) async => ++calls == 1
            ? NativeContentPage(entries: [entry(101)], hasMore: false)
            : replacement.future,
      );
      addTearDown(controller.dispose);
      await controller.refresh();
      final occurrence = controller.viewerEntries.single.occurrenceId;
      final pending = controller.refresh();
      expect(controller.refreshing, isTrue);
      expect(controller.entries.single.reference.sourceKey, 'work:101');
      expect(controller.viewerEntries.single.occurrenceId, same(occurrence));
      expect(controller.hasMore, isFalse);
      replacement.complete(
        NativeContentPage(entries: [entry(102)], hasMore: true),
      );
      await pending;
      expect(controller.entries.single.reference.sourceKey, 'work:102');
      expect(controller.refreshing, isFalse);
      expect(controller.hasMore, isTrue);
    },
  );

  for (final manual in [false, true]) {
    test(
      'failed refresh retains results and ${manual ? 'continuation' : 'retry'} replaces',
      () async {
        var calls = 0;
        final pages = <int>[];
        final controller = NativeContentController(
          access: workAccess(),
          current: () => true,
          fetchPage: (page) async {
            pages.add(page);
            if (++calls == 2) throw StateError('fixture');
            return NativeContentPage(entries: [entry(101)], hasMore: true);
          },
        );
        addTearDown(controller.dispose);
        await controller.refresh();
        final occurrence = controller.viewerEntries.single.occurrenceId;
        await controller.refresh();
        expect(controller.errors.value, isA<StateError>());
        expect(controller.viewerEntries.single.occurrenceId, same(occurrence));
        expect(controller.entries, hasLength(1));
        if (manual) {
          await controller.fetchMore();
        } else {
          await controller.retry();
        }
        expect(controller.errors.value, isNull);
        expect(controller.entries, hasLength(1));
        expect(pages, [1, 1, 1]);
      },
    );
  }

  test('refresh rejects late earlier results and preserves each occurrence identity', () async {
    final first = Completer<NativeContentPage>();
    final second = Completer<NativeContentPage>();
    var count = 0;
    final controller = NativeContentController(
      access: workAccess(),
      current: () => true,
      fetchPage: (_) => (++count == 1 ? first : second).future,
    );
    addTearDown(controller.dispose);
    final old = controller.refresh();
    final fresh = controller.refresh();
    second.complete(
      NativeContentPage(entries: [entry(101), entry(101)], hasMore: false),
    );
    await fresh;
    expect(controller.viewerEntries, hasLength(2));
    expect(
      controller.viewerEntries[0].occurrenceId,
      isNot(controller.viewerEntries[1].occurrenceId),
    );
    first.complete(NativeContentPage(entries: [entry(999)], hasMore: false));
    await old;
    expect(controller.entries.map((entry) => entry.reference.sourceKey), [
      'work:101',
      'work:101',
    ]);
  });

  test('native continuation consumes the dispatch gate exactly once', () async {
    var grant = true;
    final requested = <int>[];
    final controller = NativeContentController(
      access: workAccess(),
      current: () => true,
      fetchPage: (page) async {
        requested.add(page);
        return NativeContentPage(
          entries: [entry(100 + page)],
          hasMore: page == 1,
        );
      },
    );
    addTearDown(controller.dispose);
    await controller.refresh();
    controller.addListener(() {
      if (controller.loadingMore) grant = false;
    });
    await controller.fetchMore(canStart: () => grant);
    expect(requested, [1, 2]);
    expect(controller.entries, hasLength(2));
    expect(controller.hasMore, isFalse);
  });

  test('revocation and delayed dispatch do not issue a request under another actor', () async {
    var current = true;
    var allowed = true;
    var calls = 0;
    final controller = NativeContentController(
      access: workAccess(),
      current: () => current,
      fetchPage: (_) async {
        calls++;
        return NativeContentPage(entries: [entry(101)], hasMore: true);
      },
    );
    addTearDown(controller.dispose);
    await controller.refresh();
    current = false;
    await controller.fetchMore();
    expect(calls, 1);
    current = true;
    allowed = false;
    await controller.fetchMore(canStart: () => allowed);
    expect(calls, 1);
  });

  test('paginated retry retains the failing previous page and page requests never overlap', () async {
    final requested = <int>[];
    var fail = true;
    final controller = NativeContentController(
      access: workAccess(),
      current: () => true,
      initialPage: 3,
      pageMode: PageMode.paginated,
      fetchPage: (page) async {
        requested.add(page);
        if (page == 2 && fail) throw StateError('fixture');
        return NativeContentPage(entries: [entry(100 + page)], hasMore: true);
      },
    );
    addTearDown(controller.dispose);
    await controller.refresh();
    await controller.loadPage(2);
    expect(controller.errors.value, isNotNull);
    fail = false;
    await controller.retry();
    expect(requested, [3, 2, 2]);
    expect(controller.page, 2);
    expect(controller.entries.single.reference.sourceKey, 'work:102');
  });

  testWidgets(
    'native timeline uses the same bounded viewport continuation and manual retry',
    (tester) async {
      final requests = <int>[];
      final replies = <Completer<NativeContentPage>>[];
      final scroll = ScrollController();
      final active = ValueNotifier(true);
      final controller = NativeContentController(
        access: workAccess(),
        current: () => true,
        fetchPage: (page) {
          requests.add(page);
          final reply = Completer<NativeContentPage>();
          replies.add(reply);
          return reply.future;
        },
      );
      addTearDown(() {
        controller.dispose();
        scroll.dispose();
        active.dispose();
      });
      final first = controller.refresh();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ValueListenableBuilder<bool>(
              valueListenable: active,
              builder: (_, enabled, _) => NavigationActivity(
                active: enabled,
                child: PostGridPrefetch(
                  controller: controller,
                  scrollController: scroll,
                  child: ListView(
                    controller: scroll,
                    children: const [SizedBox(height: 1)],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      for (var i = 0; i < 4; i++) {
        expect(requests.last, i + 1);
        replies[i].complete(
          NativeContentPage(entries: const [], hasMore: true, rawCount: 25),
        );
        await tester.pump();
        await tester.pump();
      }
      await first;
      expect(requests, [1, 2, 3, 4]);
      await tester.pump();
      expect(requests, [1, 2, 3, 4]);
      final manual = controller.fetchMore();
      expect(requests.last, 5);
      replies[4].completeError(StateError('fixture unavailable'));
      await manual;
      await tester.pump();
      expect(requests, [1, 2, 3, 4, 5]);
      final retry = controller.retry();
      expect(requests.last, 5);
      replies[5].complete(
        NativeContentPage(entries: [entry(101)], hasMore: false),
      );
      await retry;
      await tester.pump();
      expect(controller.hasMore, isFalse);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
