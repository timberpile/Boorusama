import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:booru_clients/pixiv.dart';
import 'package:boorusama/boorus/pixiv/client_provider.dart';
import 'package:boorusama/boorus/pixiv/pixiv.dart';
import 'package:boorusama/boorus/pixiv/posts/types.dart' show PixivPostDataX;
import 'package:boorusama/boorus/pixiv/works/related_page.dart';
import 'package:boorusama/boorus/pixiv/works/related_section.dart';
import 'package:boorusama/boorus/pixiv/works/work_mapper.dart';
import 'package:boorusama/boorus/pixiv/works/work_source.dart';
import 'package:boorusama/core/blacklists/providers.dart';
import 'package:boorusama/core/blacklists/session.dart';
import 'package:boorusama/core/blacklists/types.dart';
import 'package:boorusama/core/boorus/booru/types.dart';
import 'package:boorusama/core/configs/config/types.dart';
import 'package:boorusama/core/configs/manage/providers.dart';
import 'package:boorusama/core/content/content_access_provider.dart';
import 'package:boorusama/core/content/groups/group_source_provider.dart';
import 'package:boorusama/core/content/widgets/native_content_grid.dart';
import 'package:boorusama/core/debug/src/logging/app_logger.dart';
import 'package:boorusama/core/http/client/coordination.dart';
import 'package:boorusama/core/navigation/app_navigation_shell.dart';
import 'package:boorusama/core/navigation/destination_router.dart';
import 'package:boorusama/core/navigation/navigation_controller.dart';
import 'package:boorusama/core/posts/details/routes.dart';
import 'package:boorusama/core/posts/details/src/providers/media_group_provider.dart';
import 'package:boorusama/core/posts/details/src/types/viewer_entry.dart';
import 'package:boorusama/core/posts/details/src/widgets/media_group_page.dart';
import 'package:boorusama/core/posts/details/widgets.dart';
import 'package:boorusama/core/posts/details_pageview/widgets.dart';
import 'package:boorusama/core/posts/listing/src/widgets/post_grid_prefetch.dart';
import 'package:boorusama/core/posts/pools/pool_grid_item.dart';
import 'package:boorusama/core/posts/post/types.dart';
import 'package:boorusama/core/router.dart';
import 'package:boorusama/core/settings/types.dart';
import 'package:boorusama/foundation/loggers.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kurumi/material.dart';

import '../boorus/pixiv/works/work_test_fixtures.dart';
import 'support/app_flow_finders.dart';
import 'support/fake_booru_backend.dart';
import 'support/fake_image_dio.dart';
import 'support/headless_app_harness.dart';

Map<String, Object?> _item(int id, {int pages = 1}) => {
  'id': id,
  'title': 'Recommendation $id',
  'page_count': pages,
  'type': pages == 1 ? 'illust' : 'manga',
  'user': {'id': 7},
  'width': 1200,
  'height': 1800,
  if (pages == 1)
    'meta_single_page': {
      'original_image_url': 'https://i.pximg.net/original/${id}_p0.jpg',
    },
  'tags': [],
  'x_restrict': 0,
};

Map<String, Object?> _batch(List<Map<String, Object?>> items, {int? next}) => {
  'illusts': items,
  'next_url': next == null
      ? null
      : '$kPixivApiBaseUrl/v2/illust/related?illust_id=42&filter=for_ios&viewed[0]=$next',
};

final _rules = StateProvider<Set<String>>((_) => {'blocked'});

class _MandatoryRule implements BlacklistTagRefRepository {
  const _MandatoryRule();

  @override
  ({Set<String> personal, Set<String> mandatory}) getBlacklistedTags(
    Ref ref,
    BooruConfigAuth config,
  ) => (personal: {'personal'}, mandatory: ref.watch(_rules));
}

class _RelatedTransport implements HttpClientAdapter {
  _RelatedTransport(this.respond);
  final Map<String, Object?> Function(Uri) respond;
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? data,
    Future<void>? cancelFuture,
  ) async {
    expect(options.followRedirects, isFalse);
    // Complete stream cancellation in the widget test's fake async zone.
    final body = StreamController<Uint8List>(
      onCancel: () => Future<void>.value(),
    );
    body.add(Uint8List.fromList(utf8.encode(jsonEncode(respond(options.uri)))));
    unawaited(body.close());
    return ResponseBody(
      body.stream,
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

typedef _Details = ({
  HeadlessAppHarness harness,
  DestinationRouterBinding binding,
  Finder scrollable,
  AppLogger logger,
  List<Map<String, String>> relatedRequests,
});

Future<_Details> _openDetails(
  WidgetTester tester,
  FutureOr<Map<String, Object?>> Function(int? viewed) respond, {
  bool reduceMotion = false,
  int? multiPageId,
  int? failOnceAt,
  Map<String, Object?> Function(Uri)? wire,
}) async {
  final backend = FakeBooruBackend(
    additionalBoorus: {BooruType.pixiv: createPixiv().parser.parse()},
  )..registry.register(BooruType.pixiv, createPixiv());
  final pixiv = workAccess().config!.copyWith(apiKey: 'fixture');
  final anchor = work(id: 42);
  final relatedRequests = <Map<String, String>>[];
  var pendingFailure = failOnceAt;
  final logger = AppLogger();
  addTearDown(logger.dispose);
  final dio = Dio(BaseOptions(baseUrl: kPixivApiBaseUrl));
  if (wire != null) {
    final coordinator = ApiRequestCoordinator();
    dio.httpClientAdapter = _RelatedTransport(wire);
    coordinateApiDio(dio, coordinator);
    addTearDown(coordinator.dispose);
  }
  dio.interceptors.add(
    InterceptorsWrapper(
      onRequest: (request, handler) async {
        final related = request.path == '/v2/illust/related';
        if (related) relatedRequests.add(request.uri.queryParameters);
        if (related && wire != null) {
          handler.next(request);
          return;
        }
        if (related &&
            pendingFailure != null &&
            request.uri.queryParameters['viewed[0]'] == '$pendingFailure') {
          pendingFailure = null;
          handler.reject(
            DioException.connectionError(
              requestOptions: request,
              reason: 'Offline',
            ),
          );
          return;
        }
        handler.resolve(
          Response(
            requestOptions: request,
            data: related
                ? await respond(
                    int.tryParse(
                      request.uri.queryParameters['viewed[0]'] ?? '',
                    ),
                  )
                : _batch([]),
          ),
        );
      },
    ),
  );
  final harness = await HeadlessAppHarness.mount(
    tester,
    booruBackend: backend,
    viewportSize: const Size(390, 844),
    runtime: backend.createRuntime(
      configs: [backend.config, pixiv],
      settings: Settings.defaultSettings.copyWith(
        reduceAnimations: reduceMotion,
      ),
    ),
    additionalOverrides: [
      blacklistTagsRefRepoProvider(pixiv.auth).overrideWithValue(
        const _MandatoryRule(),
      ),
      loggerProvider.overrideWithValue(logger),
      deterministicImageDioOverride(),
      deterministicFaviconDioOverride(),
      pixivClientProvider.overrideWith(
        (_, _) => PixivClient(accessToken: 'fixture', dio: dio),
      ),
      contentGroupSourceProvider.overrideWith((ref, key) {
        final source = PixivWorkSource(
          access: ref.watch(contentAccessContextProvider(key))!,
          fetchWork: (id) async => id == anchor.id
              ? anchor
              : work(id: id, pageCount: id == multiPageId ? 3 : 1),
        );
        ref.onDispose(source.dispose);
        return source;
      }),
    ],
  );
  await harness.pumpUntilFound(tester, postTile(101));
  final container = ProviderScope.containerOf(
    tester.element(find.byType(AppNavigationShell)),
    listen: false,
  );
  final binding = container
      .read(navigationControllerProvider.notifier)
      .binding!;
  final router = container.read(routerProvider);
  unawaited(
    router.push<void>(
      '${binding.currentDestination!.location}/details',
      extra: DetailsRouteContext<Post>(
        initialIndex: 0,
        posts: const [],
        scrollController: null,
        isDesktop: false,
        hero: false,
        initialThumbnailUrl: null,
        config: pixiv,
        useMixedViewer: true,
        entries: [
          GroupViewerEntry(
            summary: pixivWorkSummary(anchor, workAccess()),
            occurrenceId: Object(),
            source: ViewerSourceBinding(pixiv),
          ),
        ],
      ),
    ),
  );
  await harness.pumpUntilFound(tester, find.byType(PostDetailsPageView));
  expect(relatedRequests, isEmpty);
  final pager = tester
      .widget<PostDetailsPageView>(find.byType(PostDetailsPageView))
      .controller!;
  await harness.pumpUntilComplete(tester, pager.expandToSnapPoint());
  final section = find.byType(PixivRelatedWorksSection);
  await harness.pumpUntilFound(tester, section);
  await tester.ensureVisible(section);
  final scrollable = find.descendant(
    of: find.byType(PostDetailsPageView),
    matching: find.byWidgetPredicate(
      (widget) =>
          widget is Scrollable && widget.axisDirection == AxisDirection.down,
    ),
  );
  await harness.pumpUntil(tester, () => relatedRequests.isNotEmpty);
  await harness.settle(tester);
  return (
    harness: harness,
    binding: binding,
    scrollable: scrollable,
    logger: logger,
    relatedRequests: relatedRequests,
  );
}

Finder _inside(Finder finder) => find.descendant(
  of: find.byType(PixivRelatedWorksSection),
  matching: finder,
);

Future<void> _reveal(WidgetTester tester, _Details app, Finder target) async {
  await tester.scrollUntilVisible(
    target.hitTestable(),
    140,
    scrollable: app.scrollable,
    maxScrolls: 12,
  );
  await app.harness.settle(tester);
  expect(target.hitTestable(), findsOneWidget);
}

Future<void> _scrollTimeline(
  WidgetTester tester,
  _Details app,
  bool Function() done,
) async {
  for (var i = 0; i < 24 && !done(); i++) {
    await tester.drag(
      find.byType(PixivRelatedTimelinePage),
      const Offset(0, -450),
    );
    await app.harness.settle(tester);
  }
  expect(done(), isTrue);
}

PostGridPrefetch _grid(WidgetTester tester) => tester.widget<PostGridPrefetch>(
  find.descendant(
    of: find.byType(PixivRelatedTimelinePage),
    matching: find.byType(PostGridPrefetch),
  ),
);

void main() {
  for (final mode in ['terminal', 'continue', 'retry', 'api error']) {
    testWidgets('Related 30 raw to 28 eligible via Dio: $mode', (tester) async {
      const path = '/v2/illust/related';
      const scope = '$kPixivApiBaseUrl$path?illust_id=42&filter=for_ios';
      final indexed = [
        for (var i = 0; i < 30; i++) 'viewed%5B$i%5D=${100 + i}',
      ].join('&');
      final requests = <Uri>[];
      final app = await _openDetails(
        tester,
        (_) => throw StateError('Expected wire transport'),
        wire: (uri) {
          requests.add(uri);
          if (requests.length == 1) {
            return {
              'illusts': [
                for (var id = 100; id < 128; id++) _item(id),
                _item(100),
                {..._item(129), 'is_muted': true},
              ],
              'next_url': mode == 'terminal'
                  ? null
                  : '$scope&seed_illust_ids%5B0%5D=42&offset=30&$indexed',
            };
          }
          if (mode == 'api error' && requests.length == 2) {
            return {
              'error': {'message': 'fixture error'},
            };
          }
          if (uri.queryParameters['offset'] == '30') {
            return {
              'illusts': [_item(42), _item(127), _item(130), _item(131)],
              'next_url': mode == 'retry' && requests.length == 2
                  ? '$scope&viewed[0]=1&viewed[0]=2'
                  : '$scope&offset=60&viewed%5B%5D=130&viewed%5B%5D=131',
            };
          }
          return {
            'illusts': [_item(131), _item(132)],
          };
        },
      );
      final original = app.binding.currentRoute;
      final header = _inside(find.text('Related Works'));
      final footer = _inside(find.text('View All'));
      await app.harness.pumpUntilFound(tester, header);
      for (final n in [6, 6, 6, 4]) {
        final more = _inside(find.text('Show $n more'));
        await _reveal(tester, app, more);
        await tester.tap(more);
        await app.harness.settle(tester);
      }
      expect(requests, hasLength(1));
      expect(footer, mode == 'terminal' ? findsNothing : findsOneWidget);
      final open = mode == 'terminal' ? header : footer;
      if (mode == 'terminal') {
        await Scrollable.ensureVisible(tester.element(header), alignment: 0.35);
        await app.harness.settle(tester);
        expect(header.hitTestable(), findsOneWidget);
      } else {
        await _reveal(tester, app, open);
      }
      final y = tester.getCenter(open).dy;
      await tester.tap(open);
      final timeline = find.byType(PixivRelatedTimelinePage);
      await app.harness.pumpUntilFound(tester, timeline);
      await app.harness.settle(tester);
      final grid = _grid(tester);
      final c = grid.controller as NativeContentController;
      final scroll = grid.scrollController;
      final seed = [for (var id = 100; id < 128; id++) 'work:$id'];
      expect(c.entries.map((e) => e.reference.sourceKey), seed);
      final first = c.viewerEntries.first.occurrenceId;
      if (mode == 'retry' || mode == 'api error') {
        final retry = find.descendant(
          of: timeline,
          matching: find.text('Retry'),
        );
        await _scrollTimeline(
          tester,
          app,
          () => retry.hitTestable().evaluate().isNotEmpty,
        );
        expect(
          c.errors.value,
          mode == 'retry' ? isA<FormatException>() : isA<PixivApiException>(),
        );
        expect(c.entries.map((e) => e.reference.sourceKey), seed);
        expect(requests, hasLength(2));
        final offset = scroll.offset;
        expect(offset, greaterThan(0));
        await tester.tap(retry);
        await app.harness.settle(tester);
        expect(scroll.offset, closeTo(offset, 1));
        expect(requests[2], requests[1]);
      }
      await _scrollTimeline(
        tester,
        app,
        () =>
            c.errors.value != null ||
            (!c.hasMore && scroll.position.extentAfter == 0),
      );
      expect(c.errors.value, isNull);
      expect(c.viewerEntries.first.occurrenceId, same(first));
      expect(c.entries.map((e) => e.reference.sourceKey), [
        ...seed,
        if (mode != 'terminal') ...['work:130', 'work:131', 'work:132'],
      ]);
      await tester.drag(timeline, const Offset(0, -150));
      await app.harness.settle(tester);
      expect(requests.map((u) => u.queryParameters['offset']), [
        null,
        if (mode != 'terminal') '30',
        if (mode == 'retry' || mode == 'api error') '30',
        if (mode != 'terminal') '60',
      ]);
      if (mode != 'terminal') {
        expect(
          requests[1].queryParameters.keys.where((k) => k.startsWith('viewed')),
          [for (var i = 0; i < 30; i++) 'viewed[$i]'],
        );
        expect(requests.last.queryParametersAll['viewed[]'], ['130', '131']);
      }
      expect(
        requests.every(
          (u) =>
              u.origin == kPixivApiBaseUrl &&
              u.path == path &&
              u.queryParameters['illust_id'] == '42' &&
              u.queryParameters['filter'] == 'for_ios',
        ),
        isTrue,
      );
      await tester.binding.handlePopRoute();
      await app.harness.settle(tester);
      expect(app.binding.currentRoute, same(original));
      expect(tester.getCenter(open.hitTestable()).dy, closeTo(y, 1));
    });
  }

  testWidgets('empty batches pause for Load More and a cursor cycle ends', (
    tester,
  ) async {
    final app = await _openDetails(tester, (viewed) {
      final cursor = viewed ?? 0;
      if (cursor < 4) return _batch([_item(42)], next: cursor + 1);
      return _batch([_item(200), _item(200)], next: 2);
    });
    final footer = _inside(find.text('View All'));
    await _reveal(tester, app, footer);
    await tester.tap(footer);
    await app.harness.pumpUntil(tester, () => app.relatedRequests.length >= 4);
    await app.harness.settle(tester);
    final grid = _grid(tester).controller as NativeContentController;
    expect(grid.entries, isEmpty);
    expect(grid.hasMore, isTrue);
    expect(grid.loadingMore, isFalse);
    expect(app.relatedRequests, hasLength(4));
    final more = find.text('Load More').hitTestable();
    await tester.tap(more);
    await app.harness.settle(tester);
    expect(grid.entries.single.reference.sourceKey, 'work:200');
    expect(grid.hasMore, isFalse);
    expect(more, findsNothing);
    expect(app.relatedRequests.map((q) => q['viewed[0]']), [
      null,
      '1',
      '2',
      '3',
      '4',
    ]);
  });

  testWidgets('a changed blacklist revokes loaded and pending Related Works', (
    tester,
  ) async {
    final release = Completer<void>();
    final app = await _openDetails(tester, (viewed) async {
      if (viewed == null) return _batch([_item(100)], next: 100);
      await release.future;
      return _batch([_item(101)]);
    });
    final footer = _inside(find.text('View All'));
    await _reveal(tester, app, footer);
    await tester.tap(footer);
    await app.harness.pumpUntil(tester, () => app.relatedRequests.length == 2);
    await app.harness.settle(tester);
    final timeline = find.byType(PixivRelatedTimelinePage);
    final scope = ProviderScope.containerOf(
      tester.element(timeline),
      listen: false,
    );
    final grid = _grid(tester).controller as NativeContentController;
    expect(grid.entries.single.reference.sourceKey, 'work:100');
    expect(grid.loadingMore, isTrue);
    final key = grid.access.key;
    final active = scope.read(currentBooruConfigProvider);
    expect(active.id, isNot(key.profileId));
    final profiles = scope.read(currentBooruConfigProvider.notifier);
    for (final config in [grid.access.config!, active]) {
      await app.harness.pumpUntilComplete(tester, profiles.update(config));
      await app.harness.settle(tester);
      expect(scope.read(currentBooruConfigProvider).id, config.id);
      expect(_grid(tester).controller, same(grid));
      expect(grid.viewerEntries.single.source!.config.id, key.profileId);
      expect(app.relatedRequests, hasLength(2));
    }
    await scope.read(
      blacklistTagEntriesProvider(grid.access.config!.filter).future,
    );
    final session = scope.read(blacklistSessionProvider.notifier);
    session.pause(key, ['blocked'], true);
    expect(scope.read(blacklistSessionProvider)[key], isNull);
    session.pause(key, ['personal'], true);
    expect(scope.read(blacklistSessionProvider)[key]?.paused, {'personal'});
    scope.read(_rules.notifier).state = {'blocked', 'new_rule'};
    await app.harness.settle(tester);
    expect(scope.read(contentAccessContextProvider(key)), isNull);
    expect(scope.read(blacklistSessionProvider)[key], isNull);
    expect(find.byType(PixivRelatedTimelinePage), findsOneWidget);
    expect(find.byType(NativeContentGrid), findsNothing);
    release.complete();
    await app.harness.settle(tester);
    expect(find.byType(NativeContentGrid), findsNothing);
    expect(grid.entries.single.reference.sourceKey, 'work:100');
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'View All retries after a blacklisted batch and stops at the last Work',
    (tester) async {
      Map<String, Object?> blocked(int id) => {
        ..._item(id),
        'tags': [
          {'name': 'blocked'},
        ],
      };
      final app = await _openDetails(
        tester,
        (viewed) => switch (viewed) {
          null => _batch([
            blocked(99),
            for (var id = 100; id < 106; id++) _item(id),
          ], next: 105),
          105 => _batch([blocked(106)], next: 106),
          106 => _batch([_item(105), blocked(107), _item(108), _item(108)]),
          _ => throw StateError('Unexpected cursor'),
        },
        failOnceAt: 106,
      );
      final footer = _inside(find.text('View All'));
      await _reveal(tester, app, footer);
      expect(_inside(find.byType(PoolGridItem)), findsNWidgets(6));
      await tester.tap(footer);
      final timeline = find.byType(PixivRelatedTimelinePage);
      await app.harness.pumpUntilFound(tester, timeline);
      await app.harness.settle(tester);
      final controller = _grid(tester).controller as NativeContentController;
      final retry = find.descendant(of: timeline, matching: find.text('Retry'));
      await _scrollTimeline(
        tester,
        app,
        () => retry.hitTestable().evaluate().isNotEmpty,
      );
      final retained = [for (var id = 100; id < 106; id++) 'work:$id'];
      Iterable<String> works() =>
          controller.entries.map((e) => e.reference.sourceKey);
      expect(works(), retained);
      expect(controller.hasMore, isTrue);
      expect(controller.errors.value, isNotNull);
      expect(app.relatedRequests, hasLength(3));
      await tester.tap(retry);
      await app.harness.settle(tester);
      await tester.drag(timeline, const Offset(0, -450));
      await app.harness.settle(tester);
      expect(works(), [...retained, 'work:108']);
      expect(controller.errors.value, isNull);
      expect(controller.hasMore, isFalse);
      expect(retry, findsNothing);
      expect(app.relatedRequests.map((q) => q['viewed[0]']), [
        null,
        '105',
        '106',
        '106',
      ]);
      expect(app.relatedRequests.last, app.relatedRequests[2]);
    },
  );

  testWidgets(
    'View All keeps a pending continuation across an appended Work and Back',
    (tester) async {
      final release = Completer<void>();
      const multi = 208;
      final app = await _openDetails(tester, (viewed) async {
        switch (viewed) {
          case null:
            return _batch([
              for (var id = 100; id < 118; id++) _item(id),
            ], next: 100);
          case 100:
            return _batch([_item(100), _item(101)], next: 101);
          case 101:
            return _batch([
              _item(42),
              {..._item(301), 'visible': false},
              {..._item(302), 'is_muted': true},
            ], next: 102);
          case 102:
            return _batch([
              for (var id = 200; id < 212; id++)
                _item(id, pages: id == multi ? 3 : 1),
            ], next: 211);
          case 211:
            await release.future;
            return _batch([_item(211), _item(212)], next: 212);
          default:
            return _batch([_item(213)]);
        }
      }, multiPageId: multi);
      final original = app.binding.currentRoute;
      final harness = app.harness;
      final more = _inside(find.text('Show 6 more'));
      final view = _inside(find.byTooltip('View All'));
      await _reveal(tester, app, more);
      await tester.tap(more);
      await harness.settle(tester);
      await _reveal(tester, app, view);
      final previewY = tester.getCenter(view).dy;
      final previewOffset = tester
          .state<ScrollableState>(app.scrollable)
          .position
          .pixels;
      expect(_inside(find.byType(PoolGridItem)), findsNWidgets(12));
      expect(app.relatedRequests, hasLength(1));
      await tester.tap(view);
      final timeline = find.byType(PixivRelatedTimelinePage);
      await harness.pumpUntilFound(tester, timeline);
      await harness.settle(tester);
      final route = app.binding.currentRoute;
      final grid = _grid(tester);
      final c = grid.controller as NativeContentController;
      final scroll = grid.scrollController;
      await _scrollTimeline(
        tester,
        app,
        () =>
            app.relatedRequests.length == 5 && scroll.position.extentAfter == 0,
      );
      final expected = [
        for (var i = 100; i < 118; i++) 'work:$i',
        for (var i = 200; i < 212; i++) 'work:$i',
      ];
      const pending = [null, '100', '101', '102', '211'];
      Iterable<String?> requests() =>
          app.relatedRequests.map((q) => q['viewed[0]']);
      expect(requests(), pending);
      expect(c.loadingMore, isTrue);
      expect(c.entries.map((e) => e.reference.sourceKey), expected);
      final profile = workAccess().config!.id;
      expect(c.access.key.profileId, profile);
      final occurrences = c.viewerEntries.map((e) => e.occurrenceId).toList();
      final card = find
          .descendant(
            of: timeline,
            matching: find.byWidgetPredicate(
              (w) => w is PoolGridItem && w.total == 3,
            ),
          )
          .hitTestable();
      final offset = scroll.offset;
      final y = tester.getCenter(card).dy;
      await tester.tap(card);
      await harness.pumpUntil(tester, () => app.binding.currentRoute != route);
      await harness.settle(tester);
      final selected = find.byWidgetPredicate(
        (w) =>
            w is MediaGroupPage &&
            w.entry.contentReference.sourceKey == 'work:$multi',
      );
      final entry = tester.widget<MediaGroupPage>(selected).entry;
      expect(
        entry.occurrenceId,
        same(occurrences[expected.indexOf('work:$multi')]),
      );
      expect(entry.source!.config.id, profile);
      final scope = ProviderScope.containerOf(
        tester.element(selected),
        listen: false,
      );
      final group = mediaGroupProvider(entry);
      await harness.pumpUntil(
        tester,
        () => scope.read(group).postAt(2) != null,
      );
      final state = scope.read(group);
      expect(state.access!.key, c.access.key);
      expect(state.members!.members.map((m) => m.memberKey), [
        for (var i = 0; i < 3; i++) 'work-page:$multi:$i',
      ]);
      final current = tester
          .widget<PostDetailsPageScaffold>(postDetailsScaffold().last)
          .controller!
          .currentPost
          .value;
      expect(current.pixivData!.stableBookmarkPostKey, 'work-page:$multi:0');
      expect(c.loadingMore, isTrue);
      await tester.binding.handlePopRoute();
      await harness.settle(tester);
      expect(app.binding.currentRoute, same(route));
      expect(_grid(tester).controller, same(c));
      expect(c.viewerEntries.map((e) => e.occurrenceId), occurrences);
      expect(c.loadingMore, isTrue);
      expect(scroll.offset, closeTo(offset, 1));
      expect(tester.getCenter(card).dy, closeTo(y, 1));
      expect(requests(), pending);
      release.complete();
      await harness.pumpUntil(tester, () => c.page >= 5);
      await _scrollTimeline(
        tester,
        app,
        () => !c.hasMore && scroll.position.extentAfter == 0,
      );
      await tester.drag(timeline, const Offset(0, -150));
      await harness.settle(tester);
      expect(c.errors.value, isNull);
      expect(c.entries.map((e) => e.reference.sourceKey), [
        ...expected,
        'work:212',
        'work:213',
      ]);
      expect(
        c.viewerEntries.every((e) => e.source?.config.id == profile),
        isTrue,
      );
      await tester.binding.handlePopRoute();
      await harness.settle(tester);
      expect(app.binding.currentRoute, same(original));
      expect(_inside(find.byType(PoolGridItem)), findsNWidgets(12));
      expect(tester.getCenter(view.hitTestable()).dy, closeTo(previewY, 1));
      expect(
        tester.state<ScrollableState>(app.scrollable).position.pixels,
        closeTo(previewOffset, 1),
      );
      expect(requests(), [...pending, '212']);
      expect(
        app.relatedRequests.every(
          (q) => q['illust_id'] == '42' && q['filter'] == 'for_ios',
        ),
        isTrue,
      );
    },
  );

  for (final (visible, hasMore) in [
    (30, true),
    (8, true),
    (0, true),
    (8, false),
    (0, false),
  ]) {
    testWidgets(
      'Related preview with $visible eligible Works and hasMore=$hasMore',
      (tester) async {
        final app = await _openDetails(
          tester,
          (viewed) => viewed == null
              ? _batch([
                  for (var i = 0; i < visible; i++) _item(100 + i),
                  _item(42),
                  {..._item(500), 'is_muted': true},
                  {..._item(501), 'visible': false},
                ], next: hasMore ? 100 : null)
              : _batch([_item(200)]),
        );
        final original = app.binding.currentRoute;
        final footer = _inside(find.text('View All'));
        final chevron = _inside(find.byTooltip('View All'));
        final header = _inside(find.text('Related Works'));
        expect(
          header,
          visible == 0 && !hasMore ? findsNothing : findsOneWidget,
        );
        expect(chevron, findsNothing);
        for (var shown = 6; shown < visible; shown += 6) {
          final more = _inside(
            find.text('Show ${(visible - shown).clamp(1, 6)} more'),
          );
          await _reveal(tester, app, more);
          if (shown == 6) {
            expect(_inside(find.byType(PoolGridItem)), findsNWidgets(6));
          }
          expect(footer, findsNothing);
          expect(chevron, shown == 6 ? findsNothing : findsOneWidget);
          await tester.tap(more);
          await app.harness.settle(tester);
        }
        expect(
          _inside(find.textContaining(RegExp(r'^Show \d+ more$'))),
          findsNothing,
        );
        expect(chevron, findsNothing);
        expect(app.relatedRequests, hasLength(1));
        expect(footer, hasMore ? findsOneWidget : findsNothing);
        if (!hasMore) return;
        await _reveal(tester, app, footer);
        final y = tester.getCenter(footer).dy;
        expect(app.relatedRequests, hasLength(1));
        await tester.tap(footer);
        await app.harness.pumpUntilFound(
          tester,
          find.byType(PixivRelatedTimelinePage),
        );
        await app.harness.settle(tester);
        final controller = _grid(tester).controller as NativeContentController;
        await _scrollTimeline(tester, app, () => !controller.hasMore);
        expect(controller.entries.map((e) => e.reference.sourceKey), [
          for (var i = 0; i < visible; i++) 'work:${100 + i}',
          'work:200',
        ]);
        await tester.binding.handlePopRoute();
        await app.harness.settle(tester);
        expect(app.binding.currentRoute, same(original));
        expect(footer.hitTestable(), findsOneWidget);
        expect(tester.getCenter(footer).dy, closeTo(y, 1));
        expect(app.relatedRequests.map((q) => q['viewed[0]']), [null, '100']);
      },
    );
  }

  for (final (:reduceMotion, :retry) in [
    (reduceMotion: false, retry: false),
    (reduceMotion: true, retry: false),
    (reduceMotion: false, retry: true),
  ]) {
    testWidgets(
      'Pixiv Work opens related timeline and returns, reduced=$reduceMotion, retry=$retry',
      (tester) async {
        var reject = retry;
        final (
          :harness,
          :binding,
          :scrollable,
          :logger,
          :relatedRequests,
        ) = await _openDetails(tester, (viewed) {
          if (viewed == null) {
            return _batch([
              for (var id = 100; id < 108; id++) _item(id),
            ], next: 100);
          }
          // Decode a valid integer outside the native Group key range once.
          final result = _batch([
            _item(100),
            _item(200),
            if (reject) _item(9007199254740992),
          ]);
          reject = false;
          return result;
        }, reduceMotion: reduceMotion);
        final original = binding.currentRoute;
        final section = find.byType(PixivRelatedWorksSection);
        final header = find.text('Related Works');
        await harness.pumpUntilFound(tester, header);
        await tester.scrollUntilVisible(
          header.hitTestable(),
          140,
          scrollable: scrollable,
          maxScrolls: 6,
        );
        await harness.settle(tester);
        expect(header.hitTestable(), findsOneWidget);
        expect(relatedRequests, hasLength(1));
        expect(relatedRequests.single['illust_id'], '42');

        await tester.tap(header);
        await harness.pumpUntilFound(
          tester,
          find.byType(PixivRelatedTimelinePage),
        );
        await harness.pumpUntil(tester, () => relatedRequests.length == 2);
        expect(relatedRequests.last['viewed[0]'], '100');
        final timeline = find.byType(PixivRelatedTimelinePage);
        final controller = _grid(tester).controller as NativeContentController;
        await harness.pumpUntil(tester, () => !controller.loadingMore);
        if (retry) {
          expect(controller.errors.value, isA<FormatException>());
          expect(controller.entries, hasLength(8));
          final button = find.descendant(
            of: timeline,
            matching: find.text('Retry'),
          );
          await harness.settle(tester);
          await tester.dragUntilVisible(
            button.hitTestable(),
            timeline,
            const Offset(0, -350),
            maxIteration: 10,
          );
          await harness.settle(tester);
          expect(relatedRequests, hasLength(2));
          await tester.tap(button);
          await harness.settle(tester);
          expect(relatedRequests, hasLength(3));
          expect(relatedRequests.last, relatedRequests[1]);
          final events = logger.logs.where(
            (log) => log.eventId == 'load_related_works',
          );
          expect(events, hasLength(1));
          final event = events.single;
          expect(event.message, contains('FormatException'));
          expect(event.message, isNot(contains('9007199254740992')));
          expect(event.sensitiveMessage, isNull);
        }
        expect(controller.errors.value, isNull);
        expect(
          controller.entries.map((entry) => entry.reference.sourceKey),
          [for (var id = 100; id < 108; id++) 'work:$id', 'work:200'],
        );

        binding.currentNavigator!.pop();
        await harness.settle(tester);
        expect(binding.currentRoute, same(original));
        expect(header.hitTestable(), findsOneWidget);
        expect(relatedRequests, hasLength(retry ? 3 : 2));

        final previewTile = find
            .descendant(
              of: section,
              matching: find.byType(PoolGridItem),
            )
            .first;
        await tester.scrollUntilVisible(
          previewTile.hitTestable(),
          90,
          scrollable: scrollable,
          maxScrolls: 6,
        );
        await harness.settle(tester);
        await tester.tap(previewTile);
        await harness.pumpUntil(tester, () => binding.currentRoute != original);
        await harness.settle(tester);
        final previewViewer = find.byType(PostDetailsPageView).last;
        final previewPager = tester
            .widget<PostDetailsPageView>(previewViewer)
            .controller!;
        expect(previewPager.totalPage, 8);
        expect(previewPager.page, 0);
        int? previewArtworkId() => tester
            .widget<PostDetailsPageScaffold>(postDetailsScaffold().last)
            .controller
            ?.currentPost
            .value
            .pixivData
            ?.illustId;
        await harness.pumpUntil(tester, () => previewArtworkId() == 100);
        await tester.dragFrom(const Offset(270, 350), const Offset(-235, 0));
        await harness.pumpUntil(tester, () => previewPager.page == 1);
        await harness.pumpUntil(tester, () => previewArtworkId() == 101);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
