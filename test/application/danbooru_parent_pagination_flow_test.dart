import 'dart:async';

import 'package:booru_clients/danbooru.dart';
import 'package:boorusama/boorus/danbooru/client_provider.dart';
import 'package:boorusama/boorus/danbooru/posts/count/src/count_providers.dart';
import 'package:boorusama/core/posts/count/providers.dart';
import 'package:boorusama/core/posts/filter/src/types/post_media_filter.dart';
import 'package:boorusama/core/posts/filter/src/widgets/media_filter_view.dart';
import 'package:boorusama/core/posts/listing/types.dart';
import 'package:boorusama/core/posts/listing/widgets.dart';
import 'package:boorusama/core/search/search/src/widgets/search_context_profile_picker.dart';
import 'package:boorusama/core/search/search/widgets.dart';
import 'package:boorusama/core/settings/types.dart';
import 'package:boorusama/boorus/danbooru/posts/post/providers.dart';
import 'package:boorusama/boorus/danbooru/users/user/providers.dart';
import 'package:boorusama/core/posts/post/providers.dart';
import 'package:boorusama/core/configs/config/types.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app_flow_driver.dart';
import 'support/app_flow_finders.dart';
import 'support/fake_booru_backend.dart';
import 'support/headless_app_harness.dart';

void main() {
  testWidgets('Browse Search restores the current Danbooru site estimate', (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final requests = <RequestOptions>[];
    final oldProfileCount = Completer<int>();
    final oldQueryCount = Completer<int>();
    final backend = FakeBooruBackend();
    Dio clientDio(String url) => Dio(BaseOptions(baseUrl: url))
      ..interceptors.add(
        InterceptorsWrapper(
          onRequest: (request, handler) async {
            requests.add(request);
            final tags = request.queryParameters['tags'] as String? ?? '';
            final broad = tags.contains('broad');
            final count = request.path != '/counts/posts.json'
                ? null
                : switch (tags) {
                    _ when broad => 1200,
                    _ when tags.contains('slow') =>
                      url == backend.config.url
                          ? await oldProfileCount.future
                          : 2400,
                    _ when tags.contains('late') => await oldQueryCount.future,
                    _ => null,
                  };
            handler.resolve(
              Response<dynamic>(
                requestOptions: request,
                statusCode: 200,
                data: switch (request.path) {
                  '/posts.json' => [
                    for (var id = 101; id <= (broad ? 300 : 101); id++)
                      {
                        'id': id,
                        'tag_string': 'cat',
                        'file_ext': id == 300 ? 'swf' : 'jpg',
                        'image_width': 100,
                        'image_height': 100,
                      },
                  ],
                  '/counts/posts.json' => {
                    'counts': {'posts': count},
                  },
                  _ => const [],
                },
              ),
            );
          },
        ),
      );
    addTearDown(() {
      if (!oldProfileCount.isCompleted) oldProfileCount.complete(9000);
      if (!oldQueryCount.isCompleted) oldQueryCount.complete(8000);
    });
    final harness = await HeadlessAppHarness.mount(
      tester,
      booruBackend: backend,
      runtime: backend.createRuntime(
        configs: [backend.config, backend.configB],
      ),
      phone: TestPhone.smallPortrait,
      additionalOverrides: [
        originAwarePostRepoProvider.overrideWith(
          (ref, config) => OriginAwarePostRepository(
            delegate: ref.watch(danbooruPostRepoProvider(config.search)),
            origin: postOriginFromConfig(config),
          ),
        ),
        postRepoProvider.overrideWith(
          (ref, config) => ref.watch(danbooruPostRepoProvider(config)),
        ),
        postCountRepoProvider.overrideWith(
          (ref, config) => ref.watch(danbooruPostCountRepoProvider(config)),
        ),
        danbooruClientProvider.overrideWith((ref, auth) {
          final dio = clientDio(auth.url);
          ref.onDispose(() => dio.close(force: true));
          return DanbooruClient(baseUrl: auth.url, dio: dio);
        }),
        danbooruCurrentUserProvider.overrideWith((ref, auth) => null),
      ],
    );
    final semantics = tester.ensureSemantics();
    try {
      await harness.pumpUntilFound(tester, postTile(101));
      final driver = AppFlowDriver(tester: tester, harness: harness);
      await driver.openSearch();
      await driver.submitSearch('broad', waitForRequest: false);
      await harness.pumpUntil(
        tester,
        () =>
            postGrid().evaluate().isNotEmpty &&
            postController(tester).hasLoadedPage,
      );
      await harness.settle(tester);
      final count = find.byType(TimelineCountPopup).hitTestable();
      expect(tester.widget<TimelineCountPopup>(count).count, 1200);
      expect(postController(tester).visibleCount, 199);
      expect(
        find.bySemanticsLabel('Site estimate: 1,200 Posts'),
        findsOneWidget,
      );
      expect(
        find.descendant(of: count, matching: find.textContaining('≈')),
        findsOneWidget,
      );
      await tester.tap(count);
      await harness.settle(tester);
      expect(find.text('199 Loaded Posts'), findsOneWidget);
      expect(find.text('200 Loaded Posts'), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await harness.settle(tester);
      final initialCountRequests = requests.where(
        (request) =>
            request.path == '/counts/posts.json' &&
            (request.queryParameters['tags'] as String? ?? '').contains(
              'broad',
            ),
      );
      expect(initialCountRequests, hasLength(1));
      expect(
        initialCountRequests.single.queryParameters,
        isNot(contains('skip_cache')),
      );
      expect(
        initialCountRequests.single.queryParameters,
        isNot(contains('estimate_count')),
      );

      MediaFilterScope filter() =>
          tester.widget<MediaFilterScope>(find.byType(MediaFilterScope).last);
      filter().change((_) => const PostMediaFilter(mediaType: MediaType.video));
      await harness.settle(tester);
      expect(find.bySemanticsLabel('0 Posts'), findsOneWidget);
      expect(find.bySemanticsLabel('Site estimate: 1,200 Posts'), findsNothing);
      filter().change((_) => const PostMediaFilter());
      await harness.settle(tester);
      expect(
        find.bySemanticsLabel('Site estimate: 1,200 Posts'),
        findsOneWidget,
      );
      expect(initialCountRequests, hasLength(1));

      final picker = find.byType(SearchContextProfilePicker).hitTestable();
      SearchPageController search() =>
          InheritedSearchPageController.of(tester.element(picker));
      search().skipToResultWithTag('slow');
      await harness.pumpUntil(
        tester,
        () => requests.any(
          (request) =>
              request.path == '/counts/posts.json' &&
              (request.queryParameters['tags'] as String? ?? '').contains(
                'slow',
              ),
        ),
      );
      await tester.tap(picker);
      await harness.settle(tester);
      await tester.tap(find.text(backend.configB.name).hitTestable());
      await harness.pumpUntilFound(
        tester,
        find.bySemanticsLabel('Site estimate: 2,400 Posts'),
      );
      oldProfileCount.complete(9000);
      await harness.settle(tester);
      expect(
        find.bySemanticsLabel('Site estimate: 2,400 Posts'),
        findsOneWidget,
      );

      search().skipToResultWithTag('late');
      await harness.pumpUntil(
        tester,
        () => requests.any(
          (request) =>
              request.path == '/counts/posts.json' &&
              (request.queryParameters['tags'] as String? ?? '').contains(
                'late',
              ),
        ),
      );
      search().skipToResultWithTag('unavailable');
      oldQueryCount.complete(8000);
      await harness.settle(tester);
      expect(find.bySemanticsLabel('Site estimate: 9,000 Posts'), findsNothing);
      expect(find.bySemanticsLabel('Site estimate: 8,000 Posts'), findsNothing);
      expect(find.bySemanticsLabel('Site estimate: 2,400 Posts'), findsNothing);
      expect(find.bySemanticsLabel('1 Post'), findsOneWidget);
    } finally {
      semantics.dispose();
    }
  });

  for (final delayed in [true, false]) {
    final initial = delayed ? 'delayed' : 'unavailable';
    testWidgets('explicit Search refresh replaces the $initial estimate', (
      tester,
    ) async {
      const query = 'refresh_count';
      final oldCount = Completer<int?>();
      final currentCount = Completer<int?>();
      if (!delayed) oldCount.complete(null);
      final countRequests = <RequestOptions>[];
      var postRequests = 0;
      final dio = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (request, handler) async {
              final tags = request.queryParameters['tags'] as String? ?? '';
              final matches = tags.contains(query);
              final Object data;
              if (request.path == '/posts.json') {
                final id = matches ? 201 + postRequests++ : 101;
                data = [
                  {
                    'id': id,
                    'tag_string': 'cat',
                    'file_ext': 'jpg',
                    'image_width': 100,
                    'image_height': 100,
                  },
                ];
              } else if (request.path == '/counts/posts.json' && matches) {
                countRequests.add(request);
                final count = countRequests.length == 1
                    ? oldCount
                    : currentCount;
                data = {
                  'counts': {'posts': await count.future},
                };
              } else {
                data = const [];
              }
              handler.resolve(
                Response(requestOptions: request, data: data, statusCode: 200),
              );
            },
          ),
        );
      addTearDown(() {
        if (!oldCount.isCompleted) oldCount.complete(9000);
        if (!currentCount.isCompleted) currentCount.complete(2400);
        dio.close(force: true);
      });
      final backend = FakeBooruBackend();
      const settings = Settings.defaultSettings;
      final harness = await HeadlessAppHarness.mount(
        tester,
        booruBackend: backend,
        runtime: backend.createRuntime(
          settings: settings.copyWith(
            listing: settings.listing.copyWith(pageMode: PageMode.paginated),
          ),
        ),
        phone: TestPhone.smallPortrait,
        additionalOverrides: [
          originAwarePostRepoProvider.overrideWith(
            (ref, config) => OriginAwarePostRepository(
              delegate: ref.watch(danbooruPostRepoProvider(config.search)),
              origin: postOriginFromConfig(config),
            ),
          ),
          postRepoProvider.overrideWith(
            (ref, config) => ref.watch(danbooruPostRepoProvider(config)),
          ),
          postCountRepoProvider.overrideWith(
            (ref, config) => ref.watch(danbooruPostCountRepoProvider(config)),
          ),
          danbooruClientProvider.overrideWith(
            (ref, auth) => DanbooruClient(baseUrl: auth.url, dio: dio),
          ),
          danbooruCurrentUserProvider.overrideWith((ref, auth) => null),
        ],
      );
      await harness.pumpUntilFound(tester, postTile(101));
      final driver = AppFlowDriver(tester: tester, harness: harness);
      await driver.openSearch();
      await driver.submitSearch(query, waitForRequest: false);
      await harness.pumpUntil(tester, () => countRequests.length == 1);
      await harness.settle(tester);
      expect(postTile(201), findsOneWidget);
      TimelineCountPopup model() => tester.widget<TimelineCountPopup>(
        find.byType(TimelineCountPopup).hitTestable(),
      );
      expect(model().count, 1);
      expect(model().siteEstimate, isFalse);

      await tester.sendKeyEvent(LogicalKeyboardKey.f5);
      await harness.pumpUntilFound(tester, postTile(202));
      if (delayed) oldCount.complete(9000);
      await harness.settle(tester);
      expect(model().count, 1, reason: 'older estimate must stay retired');
      expect(model().siteEstimate, isFalse);
      expect(countRequests, hasLength(2));
      currentCount.complete(2400);
      await harness.pumpUntil(tester, () => model().count == 2400);
      expect(model().siteEstimate, isTrue);

      if (delayed) {
        final controller = postController(tester);
        await harness.pumpUntilComplete(tester, controller.jumpToPage(2));
        await harness.pumpUntilFound(tester, postTile(203));
        expect(model().count, 2400);
        expect(countRequests, hasLength(2));
      }
      for (final request in countRequests) {
        expect(request.queryParameters, isNot(contains('skip_cache')));
        expect(request.queryParameters, isNot(contains('estimate_count')));
      }
      expect(tester.takeException(), isNull);
    });
  }

  const splitParentQuery = 'parent:12480552';
  for (final query in [
    'rare_flash',
    'rare_banned',
    'parent:12480551',
    'rare_empty',
    splitParentQuery,
  ]) {
    testWidgets('Search policy count for $query', (tester) async {
      final splitResponse = query == splitParentQuery;
      final emptyPage = query == 'rare_empty' || splitResponse;
      final requests = <RequestOptions>[];
      final dio = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (request, handler) {
              requests.add(request);
              final tags = request.queryParameters['tags'] as String? ?? '';
              final matches = tags.contains(query);
              handler.resolve(
                Response<dynamic>(
                  requestOptions: request,
                  statusCode: 200,
                  data: request.path == '/posts.json'
                      ? [
                          if (!matches || !emptyPage)
                            {
                              'id': matches ? 102 : 101,
                              'tag_string': 'cat',
                              'file_ext': matches && query != 'rare_banned'
                                  ? 'swf'
                                  : 'jpg',
                              'is_banned': matches && query == 'rare_banned',
                              'image_width': 100,
                              'image_height': 100,
                            },
                        ]
                      : {
                          'counts': {'posts': query == 'rare_empty' ? 0 : 1},
                        },
                ),
              );
            },
          ),
        );
      addTearDown(() => dio.close(force: true));
      final backend = FakeBooruBackend();
      final harness = await HeadlessAppHarness.mount(
        tester,
        booruBackend: backend,
        phone: TestPhone.smallPortrait,
        additionalOverrides: [
          originAwarePostRepoProvider.overrideWith(
            (ref, config) => OriginAwarePostRepository(
              delegate: ref.watch(
                danbooruPostRepoProvider(
                  query == 'rare_banned'
                      ? BooruConfig.fromJson({
                          ...config.toJson(),
                          'bannedPostVisibility': 'hide',
                        }).search
                      : config.search,
                ),
              ),
              origin: postOriginFromConfig(config),
            ),
          ),
          postRepoProvider.overrideWith(
            (ref, config) => ref.watch(danbooruPostRepoProvider(config)),
          ),
          postCountRepoProvider.overrideWith(
            (ref, config) => ref.watch(danbooruPostCountRepoProvider(config)),
          ),
          danbooruClientProvider.overrideWith(
            (ref, auth) => DanbooruClient(baseUrl: auth.url, dio: dio),
          ),
          danbooruCurrentUserProvider.overrideWith(
            (ref, auth) => Future.sync(() => null),
          ),
        ],
      );
      await harness.pumpUntilFound(tester, postTile(101));
      final driver = AppFlowDriver(tester: tester, harness: harness);
      await driver.openSearch();
      await driver.submitSearch(query, waitForRequest: false);
      await harness.pumpUntil(
        tester,
        () =>
            postGrid().evaluate().isNotEmpty &&
            postController(tester).hasLoadedPage,
        description: 'settled Search page',
      );
      await harness.settle(tester);
      expect(loadedPostIds(tester), isEmpty);
      final model = tester.widget<TimelineCountPopup>(
        find.byType(TimelineCountPopup).hitTestable(),
      );
      final label = model.label!(model.count!);
      debugPrint('Policy count for $query = $label');
      expect(label, '0 Posts');
      expect(model.details, isEmpty);
      expect(model.loading, isFalse);
      final countRequests = requests.where(
        (request) =>
            request.path == '/counts/posts.json' &&
            (request.queryParameters['tags'] as String).contains(query),
      );
      expect(countRequests, hasLength(query.startsWith('parent:') ? 1 : 0));
      if (countRequests.isNotEmpty) {
        expect(countRequests.single.queryParameters['estimate_count'], false);
        expect(countRequests.single.queryParameters['skip_cache'], isTrue);
        expect(postController(tester).hasMore, isFalse);
      }
      if (splitResponse) {
        expect(postController(tester).count.value, 1);
        expect(find.text('0 Posts').hitTestable(), findsOneWidget);
        expect(find.byTooltip('Follow').hitTestable(), findsOneWidget);
        final overflow = find.byTooltip('More').hitTestable();
        expect(overflow, findsOneWidget);
        await tester.tap(overflow);
        await harness.settle(tester);
        expect(find.text('Share').hitTestable(), findsOneWidget);
        expect(find.text('Timeline settings').hitTestable(), findsOneWidget);
      }
      expect(
        postController(tester).exactResultCount,
        query == 'rare_flash' || query == 'rare_banned' || splitResponse
            ? null
            : 0,
      );
      expect(tester.takeException(), isNull);
    });
  }

  for (final complete in [true, false]) {
    testWidgets('actual Search parent footer knows complete=$complete', (
      tester,
    ) async {
      final requests = <RequestOptions>[];
      final dio = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (request, handler) {
              requests.add(request);
              handler.resolve(
                Response<dynamic>(
                  requestOptions: request,
                  statusCode: 200,
                  data: request.path == '/posts.json'
                      ? [
                          for (var id = 101; id <= 103; id++)
                            {
                              'id': id,
                              'tag_string': 'cat',
                              'file_ext': 'jpg',
                              'image_width': 100,
                              'image_height': 100,
                            },
                        ]
                      : {
                          'counts': {'posts': complete ? 3 : 4},
                        },
                ),
              );
            },
          ),
        );
      final backend = FakeBooruBackend();
      final harness = await HeadlessAppHarness.mount(
        tester,
        booruBackend: backend,
        phone: TestPhone.portrait,
        additionalOverrides: [
          originAwarePostRepoProvider.overrideWith(
            (ref, config) => OriginAwarePostRepository(
              delegate: ref.watch(danbooruPostRepoProvider(config.search)),
              origin: postOriginFromConfig(config),
            ),
          ),
          postRepoProvider.overrideWith(
            (ref, config) => ref.watch(danbooruPostRepoProvider(config)),
          ),
          danbooruClientProvider.overrideWith(
            (ref, auth) => DanbooruClient(baseUrl: auth.url, dio: dio),
          ),
          danbooruCurrentUserProvider.overrideWith(
            (ref, auth) => Future.sync(() => null),
          ),
        ],
      );
      await harness.pumpUntilFound(tester, postTile(101));
      final driver = AppFlowDriver(tester: tester, harness: harness);
      await driver.openSearch();
      await driver.submitSearch('parent:12480551', waitForRequest: false);
      await harness.pumpUntilFound(tester, postTile(101));
      await harness.settle(tester);
      expect(postController(tester).hasMore, !complete);
      final count = tester.widget<TimelineCountPopup>(
        find.descendant(
          of: find.byType(SearchPageScaffold),
          matching: find.byType(TimelineCountPopup),
        ),
      );
      expect(count.label!(count.count!), complete ? '3 Posts' : '4 Posts');
      expect(count.siteEstimate, !complete);
      expect(postController(tester).exactResultCount, complete ? 3 : null);
      expect(
        find.descendant(
          of: postGrid().first,
          matching: find.text(appStrings(tester).infinite_scroll.load_more),
        ),
        complete ? findsNothing : findsOneWidget,
      );
      final exact = requests
          .where(
            (request) =>
                request.path == '/counts/posts.json' &&
                request.queryParameters['skip_cache'] == true,
          )
          .toList();
      expect(exact, isNotEmpty);
      expect(exact.last.queryParameters['estimate_count'], false);
      expect(exact.last.queryParameters['tags'], contains('parent:12480551'));
      expect(tester.takeException(), isNull);
    });
  }
}
