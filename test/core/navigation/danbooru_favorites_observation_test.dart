import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:boorusama/boorus/danbooru/client_provider.dart';
import 'package:boorusama/boorus/danbooru/posts/favorites/src/data/providers.dart';
import 'package:boorusama/boorus/danbooru/posts/favorites/src/favorites_page.dart';
import 'package:boorusama/boorus/danbooru/posts/post/providers.dart';
import 'package:boorusama/boorus/danbooru/users/user/providers.dart';
import 'package:boorusama/boorus/danbooru/users/user/types.dart';
import 'package:boorusama/core/boorus/booru/types.dart';
import 'package:boorusama/core/configs/config/types.dart';
import 'package:boorusama/core/configs/manage/providers.dart';
import 'package:boorusama/core/http/client/coordination.dart';
import 'package:boorusama/core/posts/favorites/src/data/providers.dart';
import 'package:boorusama/core/posts/favorites/providers.dart';
import 'package:boorusama/core/posts/favorites/widgets.dart';
import 'package:boorusama/core/posts/listing/providers.dart';
import 'package:boorusama/core/posts/listing/widgets.dart';
import 'package:boorusama/core/posts/filter/src/types/post_media_filter.dart';
import 'package:boorusama/core/posts/post/providers.dart';
import 'package:boorusama/core/posts/post/types.dart';
import 'package:dio/dio.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

import '../../support/fakes/danbooru_api_transport.dart';
import '../../support/fakes/test_post.dart';
import '../search/following_topics/following_topic_test_utils.dart';

const _bookmarkedId = 501;
const _captureKey = ValueKey('favorites-observation-capture');
const _menuTrigger = ValueKey('bookmarked-post-menu-trigger');
const _captureDirectory = String.fromEnvironment(
  'DANBOORU_FAVORITES_CAPTURE_DIR',
);

void main() {
  if (_captureDirectory.isNotEmpty) {
    setUpAll(() async {
      for (final (family, file) in [
        ('Roboto', 'Roboto-Regular.ttf'),
        ('MaterialIcons', 'MaterialIcons-Regular.otf'),
      ]) {
        await (FontLoader(family)..addFont(
              File(
                '.fvm/flutter_sdk/bin/cache/artifacts/material_fonts/$file',
              ).readAsBytes().then(ByteData.sublistView),
            ))
            .load();
      }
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
  testWidgets('own Favorites updates a cached heart and its shared action', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final fixture = _Fixture();
    addTearDown(fixture.dispose);
    fixture.remoteFavorites.add(503);
    await fixture.lookup(tester, [_bookmarkedId, 503]);
    expect(fixture.status(_bookmarkedId), isFalse);
    expect(fixture.status(503), isTrue);

    await ensureI18nInitialized('en-US');
    await tester.pumpWidget(
      fixture.harness.wrap(
        RepaintBoundary(
          key: _captureKey,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            builder: themeBuilder,
            theme: ThemeData(
              extensions: const [KurumiExtendedColorScheme()],
            ),
            home: Scaffold(
              body: Column(
                children: [
                  KurumiContextMenu(
                    menuItemsBuilder: (_) => [
                      FavoriteContextMenuTile(
                        post: TestPost(id: _bookmarkedId),
                      ),
                    ],
                    child: const ListTile(
                      key: _menuTrigger,
                      title: Text('Bookmarked post 501'),
                    ),
                  ),
                  const Expanded(child: DanbooruFavoritesPage()),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.longPress(find.byKey(_menuTrigger));
    await settle(tester);
    final strings = tester.element(find.byType(FavoriteContextMenuTile)).t;
    expect(
      find.text(strings.post.action.favorite).hitTestable(),
      findsOneWidget,
    );
    expect(find.byIcon(Icons.favorite_border), findsOneWidget);
    expect(fixture.pages.single.query, 'ordfav:fixture');
    await _capture(tester, 'before-own-favorites');

    fixture.remoteFavorites.addAll([_bookmarkedId, 502]);
    fixture.pages.single.complete([_bookmarkedId, 502]);
    await settle(tester);

    expect(fixture.controller(tester).items.map((post) => post.id), [501, 502]);
    expect(fixture.status(_bookmarkedId), isTrue);
    expect(fixture.status(502), isTrue);
    expect(fixture.status(503), isTrue);
    expect(fixture.favoriteLookups, ['501 503']);
    expect(fixture.mutations, isEmpty);
    final remove = find.text(strings.post.action.unfavorite).hitTestable();
    expect(remove, findsOneWidget);
    expect(find.byIcon(Icons.favorite), findsOneWidget);
    await _capture(tester, 'after-own-favorites');

    await tester.tap(remove);
    await settle(tester);
    expect(fixture.mutations, ['DELETE /favorites/501.json']);
    expect(fixture.status(_bookmarkedId), isFalse);
    await tester.longPress(find.byKey(_menuTrigger));
    await settle(tester);
    expect(
      find.text(strings.post.action.favorite).hitTestable(),
      findsOneWidget,
    );
    await _capture(tester, 'after-unfavorite');
    expect(tester.takeException(), isNull);
  });

  testWidgets('foreign Favorites cannot seed the signed-in account', (
    tester,
  ) async {
    final fixture = _Fixture();
    addTearDown(fixture.dispose);
    await fixture.lookup(tester, [_bookmarkedId]);
    await fixture.open(tester, owner: 'other');

    expect(fixture.pages.single.query, 'ordfav:other');
    fixture.pages.single.complete([_bookmarkedId]);
    await settle(tester);

    expect(fixture.controller(tester).items.single.id, _bookmarkedId);
    expect(fixture.status(_bookmarkedId), isFalse);
    expect(fixture.mutations, isEmpty);
  });

  testWidgets('own-list evidence requires the verified account name', (
    tester,
  ) async {
    final fixture = _Fixture(verifiedName: 'other');
    addTearDown(fixture.dispose);
    final notifier = fixture.notifier;
    notifier.observeFavorites({_bookmarkedId: false}, notifier.beginRead());
    await fixture.lookup(tester, [502]);
    expect(fixture.status(502), isNull);
    expect(fixture.favoriteLookups, isEmpty);
    await fixture.open(tester);

    fixture.pages.single.complete([_bookmarkedId, 502]);
    await settle(tester);

    expect(fixture.controller(tester).items.map((post) => post.id), [
      _bookmarkedId,
      502,
    ]);
    expect(fixture.status(_bookmarkedId), isFalse);
    expect(fixture.status(502), isNull);
    expect(fixture.favoriteLookups, isEmpty);
  });

  testWidgets('a late own page preserves a newer unfavorite and lookup', (
    tester,
  ) async {
    final fixture = _Fixture();
    addTearDown(fixture.dispose);
    fixture.remoteFavorites.add(_bookmarkedId);
    await fixture.lookup(tester, [_bookmarkedId]);
    await fixture.open(tester);
    final olderPage = fixture.pages.single;

    final mutation = fixture.notifier.remove(_bookmarkedId);
    await settle(tester);
    expect(await mutation, isTrue);
    await fixture.lookup(tester, [502]);
    olderPage.complete([_bookmarkedId, 502, 503]);
    await settle(tester);

    expect(fixture.status(_bookmarkedId), isFalse);
    expect(fixture.status(502), isFalse);
    expect(fixture.status(503), isTrue);
    expect(fixture.favoriteLookups, ['501', '502']);
    expect(fixture.mutations, ['DELETE /favorites/501.json']);
  });

  for (final (label, replacement) in [
    ('account', _profile(user: 'other')),
    ('host', _profile(host: 'mirror.example')),
  ]) {
    testWidgets('late own Favorites stays isolated after changing $label', (
      tester,
    ) async {
      final fixture = _Fixture();
      addTearDown(fixture.dispose);
      await fixture.lookup(tester, [_bookmarkedId]);
      await fixture.open(tester);
      final old = fixture.pages.single;

      fixture.harness.container
          .read(selectedTestProfileProvider.notifier)
          .select(replacement);
      // Complete while the old widget is still mounted.
      old.complete([_bookmarkedId]);
      await settle(tester);
      expect(fixture.status(_bookmarkedId), isFalse);
      expect(fixture.status(_bookmarkedId, replacement), isNull);

      final current = fixture.pages.last;
      expect(current, isNot(same(old)));
      expect(current.request.uri.host, Uri.parse(replacement.url).host);
      current.complete([_bookmarkedId]);
      await settle(tester);
      expect(fixture.status(_bookmarkedId), isFalse);
      expect(fixture.status(_bookmarkedId, replacement), isTrue);
    });
  }

  testWidgets('cancelled continuation cannot observe its returned IDs', (
    tester,
  ) async {
    final fixture = _Fixture();
    addTearDown(fixture.dispose);
    await fixture.lookup(tester, [_bookmarkedId]);
    await fixture.open(tester);
    fixture.pages.single.complete([502]);
    await settle(tester);

    final grid = fixture.controller(tester);
    final continuation = grid.fetchMore(immediately: true);
    await settle(tester);
    final old = fixture.pages.last;
    expect(old.request.queryParameters['page'], 2);

    final refresh = grid.replaceQuery(
      filter: const PostMediaFilter(),
      retainedFilter: const PostMediaFilter(),
    );
    await settle(tester);
    expect(old.context.cancelToken?.isCancelled, isTrue);
    final newer = fixture.pages.last;
    expect(newer, isNot(same(old)));
    newer.complete([]);
    await settle(tester);
    await refresh;
    old.complete([_bookmarkedId]);
    await continuation;
    await settle(tester);

    expect(grid.items, isEmpty);
    expect(fixture.status(_bookmarkedId), isFalse);
    expect(fixture.status(502), isTrue);
  });

  testWidgets('failed own Favorites keeps an unknown favorite unknown', (
    tester,
  ) async {
    final fixture = _Fixture();
    addTearDown(fixture.dispose);
    await fixture.open(tester);
    fixture.pages.single.failRequest();
    await settle(tester);

    expect(fixture.controller(tester).errors.value, isNotNull);
    expect(fixture.status(_bookmarkedId), isNull);
    expect(fixture.favoriteLookups, isEmpty);
    expect(fixture.mutations, isEmpty);
  });
}

BooruConfig _profile({
  String user = 'fixture',
  String host = 'danbooru.example',
}) => BooruConfig.fromJson({
  ...BooruConfig.defaultConfig(
    booruType: BooruType.danbooru,
    url: 'https://$host',
    customDownloadFileNameFormat: null,
  ).toJson(),
  'id': testProfile.id,
  'login': user,
  'apiKey': 'offline-fixture',
});

class _Fixture {
  _Fixture({String? verifiedName}) {
    harness = FollowingTopicHarness(
      profiles: [profile],
      overrides: [
        currentReadOnlyBooruConfigAuthProvider.overrideWith(
          (ref) => ref.watch(selectedTestProfileProvider).auth,
        ),
        currentReadOnlyBooruConfigFilterProvider.overrideWith(
          (ref) => ref.watch(selectedTestProfileProvider).filter,
        ),
        canFavoriteProvider.overrideWith(
          (ref, auth) => ref.watch(favoriteRepoProvider(auth)).canFavorite(),
        ),
        favoriteRepoProvider.overrideWith(
          (ref, auth) => ref.watch(danbooruFavoriteRepoProvider(auth)),
        ),
        profileFavoriteRepoProvider.overrideWith(
          (ref, key) => ref.watch(favoriteRepoProvider(key.$1)),
        ),
        originAwarePostRepoProvider.overrideWith(
          (ref, config) => OriginAwarePostRepository.fromConfig(
            delegate: ref.watch(danbooruPostRepoProvider(config.search)),
            config: config,
          ),
        ),
        danbooruCurrentUserProvider.overrideWith(
          (ref, auth) => Future.value(
            UserSelf(
              id: 42,
              name: verifiedName ?? auth.login!,
              level: UserLevel.member,
              blacklistedTags: const {},
            ),
          ),
        ),
        danbooruDioProvider.overrideWith((ref, auth) {
          final dio = fixtureDirectDanbooruDio(
            auth.url,
            (request) => _respond(
              request,
              verifiedName ?? auth.login!,
            ),
          );
          ref.onDispose(() => dio.close(force: true));
          return dio;
        }),
      ],
    );
    harness.container
        .read(selectedTestProfileProvider.notifier)
        .select(profile);
  }

  final profile = _profile();
  late final FollowingTopicHarness harness;
  final pages = <_PageRequest>[];
  final remoteFavorites = <int>{};
  final favoriteLookups = <String>[];
  final mutations = <String>[];

  FavoritesNotifier get notifier =>
      harness.container.read(favoritesProvider(profile.auth).notifier);

  Future<void> lookup(WidgetTester tester, List<int> ids) async {
    final lookup = notifier.checkFavorites(ids);
    await settle(tester);
    await lookup;
  }

  bool? status(int postId, [BooruConfig? config]) => harness.container.read(
    favoriteStatusProvider(((config ?? profile).auth, postId)),
  );

  PostGridController<Post> controller(WidgetTester tester) =>
      tester.widget<PostGrid<Post>>(find.byType(PostGrid<Post>)).controller;

  Future<void> open(WidgetTester tester, {String? owner}) => harness.pump(
    tester,
    Scaffold(
      body: owner == null
          ? const DanbooruFavoritesPage()
          : DanbooruFavoritesPageInternal(username: owner),
    ),
  );

  Future<Object?> _respond(
    RequestOptions request,
    String profileName,
  ) async {
    switch ((request.method, request.path)) {
      case ('GET', '/posts.json'):
        final page = _PageRequest(request, ApiRequestContext.current());
        pages.add(page);
        return page.response.future;
      case ('GET', '/profile.json'):
        return fixtureDanbooruProfile(42, profileName);
      case ('GET', '/favorites.json'):
        final ids = request.queryParameters['search[post_id]'] as String;
        favoriteLookups.add(ids);
        return [
          for (final id in ids.split(' ').map(int.parse))
            if (remoteFavorites.contains(id))
              {'id': id, 'post_id': id, 'user_id': 42},
        ];
      case ('GET', '/post_votes.json'):
        return [];
      case ('DELETE', '/favorites/501.json'):
        mutations.add('${request.method} ${request.path}');
        remoteFavorites.remove(_bookmarkedId);
        return null;
      default:
        fail('Unexpected fixture request ${request.method} ${request.path}');
    }
  }

  void dispose() => harness.dispose();
}

class _PageRequest {
  _PageRequest(this.request, this.context);

  final RequestOptions request;
  final ApiRequestContext context;
  final response = Completer<List<Map<String, Object>>>();
  String get query => request.queryParameters['tags'] as String;

  void failRequest() => response.completeError(
    DioException(
      requestOptions: request,
      type: DioExceptionType.connectionError,
    ),
  );

  void complete(List<int> ids) => response.complete(
    [
      for (final id in ids)
        {
          'id': id,
          'tag_string': 'fixture_art',
          'file_ext': 'jpg',
          'image_width': 100,
          'image_height': 100,
        },
    ],
  );
}

Future<void> _capture(WidgetTester tester, String name) async {
  if (_captureDirectory.isEmpty) return;
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(_captureKey),
  );
  await tester.runAsync(() async {
    final image = await boundary.toImage();
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    await File('$_captureDirectory/$name.png').writeAsBytes(
      bytes!.buffer.asUint8List(),
    );
  });
}
