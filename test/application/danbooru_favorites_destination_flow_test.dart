import 'dart:async';

import 'package:boorusama/boorus/danbooru/client_provider.dart';
import 'package:boorusama/boorus/danbooru/posts/favorites/src/data/providers.dart';
import 'package:boorusama/boorus/danbooru/posts/favorites/src/favorites_page.dart';
import 'package:boorusama/boorus/danbooru/posts/post/providers.dart';
import 'package:boorusama/boorus/danbooru/users/user/providers.dart';
import 'package:boorusama/boorus/danbooru/users/user/types.dart';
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
import 'package:boorusama/core/posts/favorites/providers.dart';
import 'package:boorusama/core/posts/favorites/src/data/providers.dart';
import 'package:boorusama/core/posts/listing/providers.dart';
import 'package:boorusama/core/posts/listing/types.dart';
import 'package:boorusama/core/posts/listing/widgets.dart';
import 'package:boorusama/core/posts/post/providers.dart';
import 'package:boorusama/core/posts/post/types.dart';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/boorusama_test_runtime.dart';
import '../support/fakes/danbooru_api_transport.dart';
import 'support/fake_booru_backend.dart';
import 'support/headless_app_harness.dart';

const _postId = 501;

void main() {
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
    a = backend.config.copyWith(login: 'alice', apiKey: 'fixture');
    b = backend.configB.copyWith(login: 'bob', apiKey: 'fixture');
  }

  static Future<_Fixture> mount(WidgetTester tester) async {
    final fixture = _Fixture();
    final profiles = [fixture.a, fixture.b];
    fixture.harness = await HeadlessAppHarness.mount(
      tester,
      booruBackend: fixture.backend,
      viewportSize: const Size(390, 720),
      runtime: fixture.backend.createRuntime(
        configs: profiles,
        booruConfigRepository: MemoryBooruConfigRepository(configs: profiles),
      ),
      additionalOverrides: [
        booruBuilderProvider.overrideWith((_, _) => _FavoritesBuilder()),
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
        favoriteRepoProvider.overrideWith(
          (ref, auth) => ref.watch(danbooruFavoriteRepoProvider(auth)),
        ),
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
  final ineligible = StateProvider<Set<String>>((_) => {});
  final pages = <_Request>[];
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
    expect(options.method, 'GET');
    if (options.path == '/posts.json' &&
        options.queryParameters['tags'] == 'ordfav:${auth.login}') {
      final page = _Request(auth, options, ApiRequestContext.current());
      pages.add(page);
      return page.response.future;
    }

    if (options.path == '/profile.json') {
      return fixtureDanbooruProfile(auth == a.auth ? 42 : 43, auth.login!);
    }
    if (options.path == '/favorites.json') favoriteLookups.add(auth.url);
    expect(
      options.path,
      isIn(['/posts.json', '/favorites.json', '/post_votes.json']),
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
          'image_width': 100,
          'image_height': 100,
        },
    ],
  );
}
