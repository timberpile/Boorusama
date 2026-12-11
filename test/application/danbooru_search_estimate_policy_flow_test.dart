import 'dart:async';

import 'package:boorusama/boorus/danbooru/client_provider.dart';
import 'package:boorusama/boorus/danbooru/users/user/providers.dart';
import 'package:boorusama/boorus/registry.dart';
import 'package:boorusama/core/blacklists/providers.dart';
import 'package:boorusama/core/configs/config/types.dart';
import 'package:boorusama/core/posts/listing/types.dart';
import 'package:boorusama/core/posts/listing/widgets.dart';
import 'package:boorusama/core/search/search/src/widgets/desktop_search_bar.dart';
import 'package:boorusama/core/search/search/src/widgets/search_app_bar.dart';
import 'package:boorusama/core/search/suggestions/tag_suggestion_item.dart';
import 'package:boorusama/core/settings/providers.dart';
import 'package:boorusama/core/settings/types.dart';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/boorusama_test_runtime.dart';
import 'support/app_flow_driver.dart';
import 'support/app_flow_finders.dart';
import 'support/fake_booru_backend.dart';
import 'support/fake_image_dio.dart';
import 'support/headless_app_harness.dart';

void main() {
  const estimate = 8620000;
  const guard = 'blocked';
  final variants = [
    (desktop: false, hideBanned: true, blacklist: false),
    (desktop: false, hideBanned: false, blacklist: true),
    (desktop: true, hideBanned: true, blacklist: true),
  ];
  for (final (desktop: desktop, hideBanned: hideBanned, blacklist: blacklist)
      in variants) {
    testWidgets(
      'Browse highres suggestion opens an estimated count, '
      'wide=$desktop hideBanned=$hideBanned blacklist=$blacklist',
      (tester) async {
        if (!desktop) {
          tester.platformDispatcher.textScaleFactorTestValue = 2;
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        }
        final backend = FakeBooruBackend();
        final profile = BooruConfig.fromJson({
          ...backend.config.toJson(),
          'bannedPostVisibility': hideBanned ? 'hide' : 'show',
          'ratingFilter': BooruConfigRatingFilter.hideNSFW.index,
        });
        const settings = Settings.defaultSettings;
        final runtime = createTestBoorusamaRuntime(
          initialState: backend
              .createRuntime(
                configs: [profile],
                settings: settings.copyWith(
                  listing: settings.listing.copyWith(
                    postsPerPage: 200,
                    pageMode: PageMode.paginated,
                  ),
                ),
              )
              .initialState,
          booruDb: backend.booruDb,
          booruRegistry: createBooruRegistry(),
        );
        final requests = <RequestOptions>[];
        final countResponse = Completer<int>();
        addTearDown(() {
          if (!countResponse.isCompleted) countResponse.complete(estimate);
        });
        final harness = await HeadlessAppHarness.mount(
          tester,
          runtime: runtime,
          booruBackend: backend,
          phone: desktop ? null : TestPhone.smallPortrait,
          viewportSize: desktop ? const Size(1280, 800) : null,
          additionalOverrides: [
            deterministicImageDioOverride(),
            deterministicFaviconDioOverride(),
            danbooruCurrentUserProvider.overrideWith((ref, auth) => null),
            blacklistTagsProvider.overrideWith(
              (ref, config) => blacklist ? const {guard} : const {},
            ),
            danbooruDioProvider.overrideWith((ref, auth) {
              final dio = Dio(BaseOptions(baseUrl: auth.url));
              dio.interceptors.add(
                InterceptorsWrapper(
                  onRequest: (request, handler) async {
                    requests.add(request);
                    final tags =
                        request.queryParameters['tags'] as String? ?? '';
                    final highres = tags.split(' ').contains('highres');
                    final data = switch (request.path) {
                      '/autocomplete.json' => [
                        {
                          'type': 'tag',
                          'label': 'highres',
                          'value': 'highres',
                          'category': 0,
                          'post_count': estimate,
                        },
                      ],
                      '/counts/posts.json' => {
                        'counts': {
                          'posts': highres ? await countResponse.future : null,
                        },
                      },
                      '/posts.json' => [
                        for (
                          var index = 0;
                          index < (highres ? 200 : 1);
                          index++
                        )
                          {
                            'id': highres ? 201 + index : 101,
                            'tag_string': highres
                                ? (blacklist && !desktop && index == 199
                                      ? 'highres $guard'
                                      : 'highres')
                                : 'cat',
                            'file_ext': 'jpg',
                            'rating': 'g',
                            'image_width': 100,
                            'image_height': 100,
                          },
                      ],
                      _ => const [],
                    };
                    handler.resolve(
                      Response(
                        requestOptions: request,
                        data: data,
                        statusCode: 200,
                      ),
                    );
                  },
                ),
              );
              ref.onDispose(() => dio.close(force: true));
              return dio;
            }),
          ],
        );
        final semantics = tester.ensureSemantics();
        try {
          await _waitForPost(tester, 101);
          if (!desktop) {
            await AppFlowDriver(tester: tester, harness: harness).openSearch();
          }
          final searchBar = desktop
              ? find.byType(DesktopSearchbar)
              : find.byType(SearchAppBar);
          final field = find
              .descendant(of: searchBar, matching: find.byType(EditableText))
              .hitTestable();
          await tester.tap(field);
          await tester.enterText(field, 'highres');
          final suggestion = find
              .byKey(const ValueKey('highres'))
              .hitTestable();
          await harness.pumpUntilFound(tester, suggestion);
          expect(
            tester.widget<TagSuggestionItem>(suggestion).tag.postCount,
            estimate,
          );
          expect(
            find.descendant(of: suggestion, matching: find.text('8.62M')),
            findsOneWidget,
          );
          await tester.tap(suggestion);
          await harness.settle(tester);
          if (desktop) {
            final bar = tester.widget<SearchAppBar>(
              find.descendant(
                of: searchBar,
                matching: find.byType(SearchAppBar),
              ),
            );
            await tester.tap(find.byWidget(bar.trailingSearchButton!));
          }
          await _waitForPost(tester, 201);
          await harness.settle(tester);
          final popup = find.byType(TimelineCountPopup).hitTestable();
          TimelineCountPopup model() =>
              tester.widget<TimelineCountPopup>(popup);
          final visible = blacklist && !desktop ? 199 : 200;
          final controller = postController(tester);
          expect(controller.visibleCount, visible);
          expect(controller.activeFilters.value.containsValue(true), blacklist);
          expect(model().count, visible);
          expect(model().siteEstimate, isFalse);

          countResponse.complete(estimate);
          await harness.settle(tester);
          expect(model().count, estimate);
          expect(model().siteEstimate, isTrue);
          expect(
            find.bySemanticsLabel('Site estimate: 8,620,000 Posts'),
            findsOneWidget,
          );
          expect(
            find.descendant(of: popup, matching: find.textContaining('≈')),
            findsOneWidget,
          );
          expect(
            tester
                .widget<Text>(
                  find.descendant(
                    of: popup,
                    matching: find.textContaining('≈'),
                  ),
                )
                .data,
            anyOf('≈8,620,000 Posts', '≈8.62M Posts', '≈8.62M'),
          );
          expect(
            requests
                .where((request) => request.path == '/autocomplete.json')
                .any(
                  (request) =>
                      request.queryParameters['search[query]'] == 'highres',
                ),
            isTrue,
          );
          final highresRequests = requests.where(
            (request) => (request.queryParameters['tags'] as String? ?? '')
                .split(' ')
                .contains('highres'),
          );
          final postRequest = highresRequests.firstWhere(
            (request) => request.path == '/posts.json',
          );
          final counts = highresRequests.where(
            (request) => request.path == '/counts/posts.json',
          );
          expect(counts, hasLength(1));
          expect(postRequest.queryParameters['limit'], 200);
          expect(
            counts.single.queryParameters['tags'],
            postRequest.queryParameters['tags'],
          );
          expect(counts.single.queryParameters['tags'], contains('rating:g'));
          expect(counts.single.baseUrl, profile.url);
          expect(counts.single.queryParameters, isNot(contains('skip_cache')));
          await tester.tap(popup);
          await harness.settle(tester);
          expect(find.text('$visible Loaded Posts'), findsOneWidget);
          if (blacklist && !desktop) {
            expect(find.text('Blacklisted'), findsOneWidget);
          }
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await harness.settle(tester);
          if (blacklist) {
            await tester.runAsync(
              () => controller
                  .setBlacklistedTags({'highres'})
                  .timeout(const Duration(seconds: 5)),
            );
            await harness.settle(tester);
            expect(model().count, 0);
            expect(model().siteEstimate, isFalse);
            expect(counts, hasLength(1));
          } else {
            final preferences = ProviderScope.containerOf(tester.element(popup))
                .read(settingsNotifierProvider.notifier);
            Future<void> setBookmarkFilter(BookmarkFilterType filter) async {
              final saved = await harness.pumpUntilComplete(
                tester,
                preferences.updateWith(
                  (value) => value.copyWith(bookmarkFilterType: filter),
                ),
              );
              expect(saved, isTrue);
            }

            await setBookmarkFilter(BookmarkFilterType.hideAll);
            expect(model().count, 200);
            expect(model().siteEstimate, isFalse);
            await setBookmarkFilter(BookmarkFilterType.none);
            expect(model().count, estimate);
            expect(counts, hasLength(1));
          }
          expect(tester.takeException(), isNull);
        } finally {
          semantics.dispose();
        }
      },
    );
  }
}

Future<void> _waitForPost(WidgetTester tester, int id) async {
  final tile = postTile(id);
  final deadline = Stopwatch()..start();
  while (tile.evaluate().isEmpty &&
      deadline.elapsed < const Duration(seconds: 5)) {
    // Let the production blacklist isolate answer between widget frames.
    await tester.runAsync(() => Future<void>(() {}));
    await tester.pump(const Duration(milliseconds: 50));
  }
  expect(tile, findsOneWidget);
}
