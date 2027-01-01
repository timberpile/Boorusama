import 'dart:async';

// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:foundation/foundation.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

// Project imports:
import 'package:boorusama/boorus/gelbooru/posts/post_codec.dart';
import 'package:boorusama/boorus/gelbooru/posts/types.dart';
import 'package:boorusama/boorus/gelbooru/gelbooru.dart';
import 'package:boorusama/boorus/gelbooru/favorites/widgets.dart';
import 'package:boorusama/boorus/gelbooru_v2/favorites/providers.dart';
import 'package:boorusama/boorus/gelbooru_v2/favorites/widgets.dart';
import 'package:boorusama/core/errors/types.dart';
import 'package:boorusama/core/analytics/providers.dart';
import 'package:boorusama/core/blacklists/providers.dart';
import 'package:boorusama/core/boorus/booru/types.dart';
import 'package:boorusama/core/boorus/engine/providers.dart';
import 'package:boorusama/core/boorus/engine/types.dart';
import 'package:boorusama/core/configs/config/types.dart';
import 'package:boorusama/core/configs/manage/providers.dart';
import 'package:boorusama/core/configs/manage/widgets.dart';
import 'package:boorusama/core/developer_options/providers.dart';
import 'package:boorusama/core/downloads/downloader/providers.dart';
import 'package:boorusama/core/downloads/downloader/types.dart';
import 'package:boorusama/core/http/client/providers.dart';
import 'package:boorusama/core/posts/details/routes.dart';
import 'package:boorusama/core/posts/details_parts/types.dart';
import 'package:boorusama/core/posts/favorites/providers.dart';
import 'package:boorusama/core/posts/favorites/widgets.dart';
import 'package:boorusama/core/posts/listing/providers.dart';
import 'package:boorusama/core/posts/listing/types.dart';
import 'package:boorusama/core/posts/listing/widgets.dart';
import 'package:boorusama/core/posts/post/providers.dart';
import 'package:boorusama/core/posts/post/types.dart';
import 'package:boorusama/core/posts/post/widgets.dart';
import 'package:boorusama/core/router.dart';
import 'package:boorusama/core/search/queries/types.dart';
import 'package:boorusama/core/search/search/routes.dart';
import 'package:boorusama/core/search/search/widgets.dart';
import 'package:boorusama/core/search/selected_tags/types.dart';
import 'package:boorusama/core/settings/providers.dart';
import 'package:boorusama/core/settings/types.dart';
import 'package:boorusama/core/themes/colors/types.dart';
import 'package:boorusama/foundation/filesystem.dart';
import 'package:boorusama/foundation/loggers.dart';

import 'package:booru_clients/sankaku.dart' as sk;
import 'package:boorusama/boorus/sankaku/client_provider.dart';
import 'package:boorusama/boorus/sankaku/sankaku.dart';
import 'package:boorusama/core/configs/listing/providers.dart';
import 'package:boorusama/core/configs/listing/types.dart';
import 'package:boorusama/core/posts/favorites/src/pages/favorites_page.dart';

import '../../../application/support/fake_image_dio.dart';
import '../../../support/fakes/memory_app_file_system.dart';
import '../../../support/fakes/test_post.dart';

void main() {
  testWidgets(
    'filtered Sankaku Favorites removes on the first tap despite a late page',
    (tester) async {
      final profile = BooruConfig.fromJson({
        ..._favoriteProfile(
          BooruType.sankaku,
          'https://chan.sankakucomplex.com/',
        ).toJson(),
        'login': 'reader',
        'alwaysIncludeTags': '["landscape"]',
      });
      final client = _SankakuClient();
      final router = GoRouter(
        routes: [GoRoute(path: '/', builder: (_, _) => const FavoritesPage())],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        _TestApp(router: router, globalConfig: profile, sankaku: client),
      );
      await tester.pumpAndSettle();
      expect(find.byType(FavoritesPageScaffold), findsOneWidget);
      final heart = find.byType(QuickFavoriteButton).hitTestable();
      expect(tester.widget<QuickFavoriteButton>(heart).isFaved, isTrue);
      expect(client.requests.first, '1:landscape fav:reader');
      client.holdNextPage = true;
      final delayed = tester
          .widget<PostScope<Post>>(find.byType(PostScope<Post>))
          .fetcher(2)
          .run();
      await tester.pump();
      expect(client.pending, isTrue, reason: client.requests.toString());
      expect(client.requests.last, '2:landscape fav:reader');
      await tester.tap(heart);
      await tester.pumpAndSettle();
      expect(client.removed, [const sk.StringId('native-id')]);
      client.release.complete();
      expect((await delayed).isRight(), isTrue);
      await tester.pumpAndSettle();
      expect(tester.widget<QuickFavoriteButton>(heart).isFaved, isFalse);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  for (final (name, openPage, profile, query) in [
    (
      'Gelbooru',
      GelbooruFavoritesPageInternal.new,
      _favoriteProfile(BooruType.gelbooru, 'https://gelbooru.example'),
      'fav:42',
    ),
    (
      'Gelbooru V2 API',
      GelbooruV2FavoritesPageApi.new,
      _favoriteProfile(BooruType.gelbooruV2, 'https://api-booru.example'),
      'fav:42',
    ),
    (
      'Gelbooru V2 HTML',
      GelbooruV2FavoritesPageHtml.new,
      _favoriteProfile(BooruType.gelbooruV2, 'https://rule34.xxx/'),
      '',
    ),
  ]) {
    testWidgets(
      '$name observes actual own-page results and leaves other IDs unknown',
      (
        tester,
      ) async {
        var owner = '42';
        final fetched = <(String, int)>[];
        final post = gelbooruPostFromRecord(
          GelbooruPostRecord.empty(),
          _origin,
        );
        final deferred = Completer<PostResult<Post>>();
        final obsolete = Completer<PostResult<Post>>();
        final second = TestPost(
          id: 17,
          origin: _origin,
          booruData: post.booruData,
        );
        final repo = _OriginAwareRepository(
          post,
          fetch: (tags, page) {
            fetched.add((tags, page));
            return switch (page) {
              1 => TaskEither.right(PostResult(posts: [post], total: 1)),
              2 => TaskEither.tryCatch(
                () => deferred.future,
                (error, _) => UnknownError(error: error, message: 'Fake error'),
              ),
              3 => TaskEither.right(PostResult<Post>.empty()),
              5 => TaskEither.tryCatch(
                () => obsolete.future,
                (error, _) => UnknownError(error: error, message: 'Fake error'),
              ),
              _ => TaskEither.left(
                UnknownError(
                  error: StateError('fake failure'),
                  message: 'Fake error',
                ),
              ),
            };
          },
        );
        final router = GoRouter(
          routes: [
            GoRoute(
              path: '/',
              builder: (_, _) => openPage(uid: owner),
            ),
            GoRoute(
              path: '/foreign',
              builder: (_, _) => openPage(uid: owner),
            ),
          ],
        );
        addTearDown(router.dispose);
        await tester.pumpWidget(
          _TestApp(
            router: router,
            globalConfig: profile,
            originAwareRepository: repo,
          ),
        );
        await tester.pumpAndSettle();
        final grid = tester.element(find.byType(PostScope<Post>));
        final container = ProviderScope.containerOf(grid);
        bool? status(int id) =>
            container.read(favoriteStatusProvider((profile.auth, id)));
        expect(fetched, [(query, 1)]);
        expect(status(post.id), true);
        expect(status(17), isNull);

        final fetch = tester
            .widget<PostScope<Post>>(find.byType(PostScope<Post>))
            .fetcher;
        final task = fetch(2);
        expect(fetched, [(query, 1)]);
        // Only a fence captured at run() sees this intervening local change.
        final observer = container.read(
          favoritesProvider(profile.auth).notifier,
        );
        observer.removeLocalFavorite(17);
        final result = task.run();
        expect(status(17), false);
        deferred.complete(PostResult(posts: [second, post], total: 2));
        expect((await result).isRight(), true);
        expect(status(17), true);
        expect((await fetch(3).run()).isRight(), true);
        expect((await fetch(4).run()).isLeft(), true);
        expect(status(17), true);
        expect(status(18), isNull);

        final stale = fetch(5).run();
        owner = '43';
        router.go('/foreign');
        await tester.pumpAndSettle();
        obsolete.complete(PostResult(posts: [TestPost(id: 18)], total: 1));
        expect((await stale).isRight(), true);
        expect(status(18), isNull);
        expect(status(post.id), true);
        container.invalidate(favoritesProvider(profile.auth));
        await tester.pump();
        final foreign = tester
            .widget<PostScope<Post>>(find.byType(PostScope<Post>))
            .fetcher;
        expect((await foreign(1).run()).isRight(), true);
        expect(status(post.id), isNull);
      },
    );
  }

  testWidgets('server favorites use native cards and open the mixed viewer', (
    tester,
  ) async {
    DetailsRouteContext? opened;
    final router = GoRouter(
      initialLocation: '/',
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => FavoritesPageScaffold(
            favQueryBuilder: null,
            fetcher: (_) => TaskEither.right(
              PostResult(
                posts: [
                  gelbooruPostFromRecord(GelbooruPostRecord.empty(), _origin),
                ],
                total: 1,
              ),
            ),
          ),
        ),
        GoRoute(
          path: '/details',
          builder: (_, state) {
            opened = state.extra! as DetailsRouteContext;
            return const Scaffold(body: Text('mixed viewer'));
          },
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(_TestApp(router: router, globalConfig: _config));
    await tester.pumpAndSettle();

    expect(find.text('native@gelbooru.example'), findsOneWidget);
    expect(find.text('native context menu'), findsOneWidget);
    final card = tester.widget<PostGridItem>(find.byType(PostGridItem));
    expect(card.post, isA<Post>());
    expect(
      card.post.origin.profileIdHint,
      '00000000-0000-4000-8000-00000000002a',
    );

    await tester.tap(find.byType(ImageGridItem));
    await tester.pumpAndSettle();

    expect(find.text('mixed viewer'), findsOneWidget);
    expect(opened?.useMixedViewer, isTrue);
    expect(opened?.config, _config);
    expect(opened?.posts.single, isA<Post>());
  });

  testWidgets('search uses native cards and opens the mixed viewer', (
    tester,
  ) async {
    DetailsRouteContext? opened;
    final post = gelbooruPostFromRecord(GelbooruPostRecord.empty(), _origin);
    final router = GoRouter(
      initialLocation: '/',
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => CurrentBooruConfigScope(
            config: _config,
            child: const Scaffold(
              body: DefaultSearchPage(
                params: SearchParams(query: 'cat', page: 1),
              ),
            ),
          ),
        ),
        GoRoute(
          path: '/details',
          builder: (_, state) {
            opened = state.extra! as DetailsRouteContext;
            return const Scaffold(body: Text('mixed viewer'));
          },
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      _TestApp(
        router: router,
        globalConfig: _globalConfig,
        originAwareRepository: _OriginAwareRepository(post),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('native@gelbooru.example'), findsOneWidget);
    expect(find.text('native context menu'), findsOneWidget);
    final card = tester.widget<PostGridItem>(find.byType(PostGridItem));
    expect(card.post, same(post));

    await tester.tap(find.byType(ImageGridItem));
    await tester.pumpAndSettle();

    expect(find.text('mixed viewer'), findsOneWidget);
    expect(opened?.useMixedViewer, isTrue);
    expect(opened?.config, _config);
    expect(opened?.posts.single, same(post));
  });
}

final _config = BooruConfig.fromJson({
  ...BooruConfig.defaultConfig(
    booruType: BooruType.gelbooru,
    url: 'https://gelbooru.example',
    customDownloadFileNameFormat: null,
  ).toJson(),
  'id': '00000000-0000-4000-8000-00000000002a',
});

BooruConfig _favoriteProfile(BooruType type, String url) =>
    BooruConfig.fromJson({
      ...BooruConfig.defaultConfig(
        booruType: type,
        url: url,
        customDownloadFileNameFormat: null,
      ).toJson(),
      'id': '00000000-0000-4000-8000-00000000002c',
      'login': '42',
      'apiKey': 'fake-api-key',
    });

final _globalConfig = BooruConfig.fromJson({
  ...BooruConfig.defaultConfig(
    booruType: BooruType.danbooru,
    url: 'https://global.example',
    customDownloadFileNameFormat: null,
  ).toJson(),
  'id': '00000000-0000-4000-8000-00000000002b',
});

final _origin = PostOrigin.fromSource(
  booruType: BooruType.gelbooru,
  booruId: _config.booruId,
  source: _config.url,
  profileIdHint: _config.id,
);

class _SankakuClient extends Fake implements sk.SankakuClient {
  final removed = <sk.SankakuId>[];
  final release = Completer<void>();
  final requests = <String>[];
  var holdNextPage = false;
  var pending = false;

  @override
  Future<List<sk.PostDto>> getPosts({
    List<String>? tags,
    int? page = 1,
    int? limit = 60,
  }) async {
    requests.add('$page:${tags!.join(' ')}');
    if (page != 1) {
      if (page != 2 || !holdNextPage) return [];
      pending = true;
      await release.future;
    }
    return [
      sk.PostDto(
        id: const sk.StringId('native-id'),
        previewUrl: 'https://example.invalid/a.png',
        fileUrl: 'https://example.invalid/a.png',
      ),
    ];
  }

  @override
  Future<bool> removeFromFavorites({required sk.SankakuId postId}) async {
    removed.add(postId);
    return true;
  }
}

final class _TestApp extends StatelessWidget {
  const _TestApp({
    required this.router,
    required this.globalConfig,
    this.originAwareRepository,
    this.sankaku,
  });

  final _SankakuClient? sankaku;

  final GoRouter router;
  final PostRepository<Post>? originAwareRepository;
  final BooruConfig globalConfig;

  @override
  Widget build(BuildContext context) => ProviderScope(
    overrides: [
      routerProvider.overrideWithValue(router),
      currentReadOnlyBooruConfigProvider.overrideWithValue(globalConfig),
      currentReadOnlyBooruConfigAuthProvider.overrideWithValue(
        globalConfig.auth,
      ),
      currentReadOnlyBooruConfigSearchProvider.overrideWithValue(
        globalConfig.search,
      ),
      currentReadOnlyBooruConfigFilterProvider.overrideWithValue(
        globalConfig.filter,
      ),
      currentReadOnlyBooruConfigGestureProvider.overrideWithValue(
        globalConfig.postGestures,
      ),
      currentReadOnlyBooruConfigDownloadProvider.overrideWithValue(
        globalConfig.download,
      ),
      booruConfigProvider.overrideWith(
        () => BooruConfigNotifier(
          initialConfigs: globalConfig.id == _config.id
              ? [_config]
              : [globalConfig, _config],
        ),
      ),
      settingsProvider.overrideWithValue(Settings.defaultSettings),
      settingsNotifierProvider.overrideWith(
        () => SettingsNotifier(Settings.defaultSettings),
      ),
      imageListingSettingsProvider.overrideWithValue(
        Settings.defaultSettings.listing,
      ),
      deterministicFaviconDioOverride(),
      if (sankaku case final client?) ...[
        sankakuClientProvider.overrideWith((_, _) => client),
        thumbnailActionsProvider.overrideWithValue(
          const ThumbnailActions.defaultActions(),
        ),
      ] else ...[
        booruPostPresentationProvider.overrideWith(
          (ref, request) => const _Presentation(),
        ),
        booruBuilderProvider.overrideWith((ref, config) => null),
        booruRepoProvider.overrideWith((ref, config) => null),
        canFavoriteProvider.overrideWith((ref, config) => false),
      ],
      if (originAwareRepository case final repository?) ...[
        originAwarePostRepoProvider.overrideWith((ref, config) => repository),
        gelbooruV2FavoritesPostRepoProvider.overrideWith(
          (ref, key) => repository,
        ),
      ],
      gridThumbnailUrlGeneratorProvider.overrideWith(
        (ref, config) => const _ThumbnailGenerator(),
      ),
      booruEngineRegistryProvider.overrideWith((ref) {
        final components = sankaku == null ? createGelbooru() : createSankaku();
        final booru = components.parser.parse();
        return BooruEngineRegistry()..register(
          booru.type,
          BooruEngine(
            booru: booru,
            builder: components.createBuilder(),
            repository: components.createRepository(ref),
          ),
        );
      }),
      analyticsProvider.overrideWith((ref) => null),
      downloadServiceProvider.overrideWithValue(_DownloadService()),
      httpHeadersProvider.overrideWith((ref, config) => const {}),
      loggerProvider.overrideWithValue(const _Logger()),
      blacklistTagsProvider.overrideWith((ref, config) => {}),
      blacklistTagEntriesProvider.overrideWith((ref, config) => {}),
      automaticMediaLoadingEnabledProvider.overrideWithValue(false),
      appFileSystemProvider.overrideWithValue(MemoryAppFileSystem()),
    ],
    child: BooruLocalization(
      child: MaterialApp.router(
        routerConfig: router,
        theme: Kurumi.themeFrom(
          KurumiThemeMode.light,
          colorScheme: ColorScheme.fromSeed(seedColor: Colors.blue),
          systemDarkMode: false,
        ).withBoorusamaColors(),
        builder: (context, child) => KurumiTheme(
          data: KurumiThemeData.fromMaterial(Theme.of(context)),
          child: child!,
        ),
      ),
    ),
  );
}

final class _OriginAwareRepository implements PostRepository<Post> {
  const _OriginAwareRepository(this.post, {this.fetch});

  final Post post;
  final PostsOrError<Post> Function(String, int)? fetch;

  @override
  TagQueryComposer get tagComposer => EmptyTagQueryComposer();

  @override
  PostsOrError<Post> getPosts(
    String tags,
    int page, {
    int? limit,
    PostFetchOptions? options,
  }) =>
      fetch?.call(tags, page) ??
      TaskEither.right(PostResult(posts: [post], total: 1));

  @override
  PostsOrError<Post> getPostsFromController(
    SearchTagSet controller,
    int page, {
    int? limit,
    PostFetchOptions? options,
  }) => TaskEither.right(PostResult(posts: [post], total: 1));

  @override
  PostOrError<Post> getPost(
    PostId id, {
    PostFetchOptions? options,
  }) => TaskEither.right(post);
}

final class _Presentation
    implements
        BooruPostPresentation,
        BooruPostGridPresentation,
        BooruPostGridContextMenuPresentation {
  const _Presentation();

  @override
  PostDetailsWrapperBuilder? get detailsWrapperBuilder => null;

  @override
  bool supports(BooruPostData data) => data.typeKey == 'gelbooru';

  @override
  PostDetailsUIBuilder detailsBuilder(Post post) =>
      const PostDetailsUIBuilder();

  @override
  PostGridItemAdditions buildGridItemAdditions(
    BuildContext context, {
    required WidgetRef ref,
    required Post post,
    required BooruConfigAuth config,
  }) => PostGridItemAdditions(
    quickActionButton: Text('native@${Uri.parse(config.url).host}'),
  );

  @override
  Widget buildGridContextMenu(
    BuildContext context, {
    required Post post,
    required int index,
    int? selectionIndex,
    required Widget child,
  }) => Stack(
    children: [
      child,
      const Text('native context menu'),
    ],
  );
}

final class _ThumbnailGenerator implements GridThumbnailUrlGenerator {
  const _ThumbnailGenerator();

  @override
  GridThumbnailMedia resolve(
    Post post, {
    required GridThumbnailSettings settings,
  }) => const GridThumbnailMedia(url: 'thumbnail', aspectRatio: 1);
}

final class _DownloadService implements DownloadService {
  @override
  Future<DownloadResult> download(DownloadOptions options) async =>
      DownloadEnqueued(DownloadTaskInfo(path: '', id: options.url));

  @override
  Future<bool> cancelAll(String group) async => true;

  @override
  Future<void> pauseAll(String group) async {}

  @override
  Future<void> resumeAll(String group) async {}
}

final class _Logger implements Logger {
  const _Logger();

  @override
  String getDebugName() => 'favorite post presentation test';

  @override
  void debug(String serviceName, String message, {String? sensitiveMessage}) {}

  @override
  void error(String serviceName, String message, {String? sensitiveMessage}) {}

  @override
  void info(String serviceName, String message, {String? sensitiveMessage}) {}

  @override
  void verbose(
    String serviceName,
    String message, {
    String? sensitiveMessage,
  }) {}

  @override
  void warn(String serviceName, String message, {String? sensitiveMessage}) {}
}
