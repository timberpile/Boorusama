import 'package:boorusama/core/widgets/multi_select_button.dart';
import 'package:boorusama/core/posts/listing/src/widgets/default_multi_selection_actions.dart';
import 'package:boorusama/core/posts/listing/src/widgets/post_duplicate_checker.dart';
import 'package:boorusama/core/posts/listing/src/widgets/post_grid_controller.dart';
import 'package:selection_mode/selection_mode.dart';
import 'package:boorusama/boorus/danbooru/posts/favorites/src/data/providers.dart';
import 'package:boorusama/boorus/gelbooru/favorites/providers.dart';
import 'package:boorusama/boorus/gelbooru_v2/favorites/providers.dart';
import 'package:boorusama/boorus/e621/favorites/providers.dart';
import 'package:boorusama/boorus/eshuushuu/favorites/providers.dart';
import 'package:boorusama/boorus/shimmie2/favorites/providers.dart';
import 'package:boorusama/boorus/szurubooru/favorites/providers.dart';
import 'package:boorusama/boorus/danbooru/posts/post/src/converter.dart'
    show emptyDanbooruPost;
import 'package:boorusama/boorus/hydrus/favorites/providers.dart';
import 'package:boorusama/boorus/registry.dart';
import 'package:boorusama/core/bookmarks/src/providers/bookmark_provider.dart';
import 'package:boorusama/core/bookmarks/types.dart';
import 'package:boorusama/core/downloads/downloader/providers.dart';
import 'package:boorusama/core/downloads/downloader/types.dart';
import 'package:boorusama/core/downloads/urls/providers.dart';
import 'package:boorusama/core/posts/listing/src/types/post_action_snapshot.dart';
import 'package:boorusama/core/posts/listing/src/widgets/post_actions.dart';
import 'package:boorusama/core/posts/post/types.dart';
import 'package:boorusama/foundation/loggers.dart';
import 'package:boorusama/core/boorus/booru/src/loaders.dart';
import 'package:boorusama/core/configs/listing/providers.dart';
import 'package:boorusama/core/configs/listing/types.dart';
import 'package:boorusama/core/posts/listing/src/widgets/default_image_quick_actions.dart';
import 'package:boorusama/core/boorus/booru/types.dart';
import 'package:boorusama/core/boorus/engine/providers.dart';
import 'package:boorusama/core/boorus/engine/types.dart';
import 'package:boorusama/core/settings/types.dart';
import 'package:boorusama/core/configs/config/providers.dart';
import 'package:boorusama/core/configs/config/types.dart';
import 'package:boorusama/core/configs/manage/providers.dart';
import 'package:boorusama/core/haptics/types.dart';
import 'package:boorusama/core/posts/favorites/providers.dart';
import 'package:boorusama/core/posts/favorites/types.dart';
import 'package:boorusama/core/posts/favorites/widgets.dart';
import 'package:boorusama/core/settings/providers.dart';
import 'package:boorusama/core/themes/colors/types.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:i18n/src/gen/strings.g.dart' show TranslationProvider;
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';
import 'package:oktoast/oktoast.dart';

import '../../../support/fakes/test_post.dart';

void main() {
  final registry = createBooruRegistry();
  for (final type in registry.types) {
    final registration = registry.getFavorites(type)!;
    final sites = {
      ...registration.sites,
      if (registration.selfHosted) 'fixture.invalid': registration.engine,
    };
    for (final MapEntry(key: host, value: capability) in sites.entries) {
      if (capability.actions.adapter != FavoritesActionAdapter.postRepository) {
        continue;
      }
      testWidgets(
        '$type $host registered thumbnail, menu and selection share account state',
        (tester) async {
          final engines = ProviderContainer();
          addTearDown(engines.dispose);
          final engine = engines
              .read(
                booruInitEngineProvider((
                  db: loadBoorus(registry),
                  registry: registry,
                )),
              )
              .getEngine(type)!;
          final profile = BooruConfig.fromJson({
            ..._profile.toJson(),
            'booruId': type.id,
            'booruIdHint': type.id,
            'url': 'https://$host/',
          });
          final other = BooruConfig.fromJson({
            ...profile.toJson(),
            'login': 'other',
          });
          final post = TestPost(
            id: 7,
            booruData: type == BooruType.danbooru
                ? emptyDanbooruPost().booruData
                : const EmptyPostData(typeKey: 'fixture'),
            origin: PostOrigin.fromSource(
              booruType: type,
              booruId: profile.booruId,
              source: profile.url,
              profileIdHint: profile.id,
            ),
          );
          // #226 supplies the custom Danbooru and Hydrus acknowledgement gates.
          final rejectFirst =
              type != BooruType.danbooru && type != BooruType.hydrus;
          final adds = <int>[];
          final removes = <int>[];
          final next = TestPost(
            id: 8,
            origin: post.origin,
            booruData: post.booruData,
          );
          final posts = [post, next];
          final selection = SelectionModeController();
          final grid = PostGridController<Post>(
            fetcher: (_) => fail('Selection must use the current grid'),
            blacklistedTagsFetcher: () async => const {},
            mountedChecker: () => true,
            duplicateTracker: PostDuplicateTracker(),
            onError: fail,
          );
          addTearDown(grid.dispose);
          addTearDown(selection.dispose);
          final active = ValueNotifier(profile);
          final menu = KurumiContextMenuController();
          Future<void> checkMenu(String label) async {
            menu.showAt(const Offset(20, 72));
            await tester.pumpAndSettle();
            expect(find.text(label), findsOneWidget);
            await tester.ensureVisible(find.text(label));
            await tester.pumpAndSettle();
            expect(find.text(label).hitTestable(), findsOneWidget);
          }

          addTearDown(active.dispose);
          final container = await _mount(
            tester,
            FavoriteRepositoryBuilder<Post>(
              canFavorite: () => true,
              add: (id) async {
                adds.add(id);
                return AddFavoriteStatus.success;
              },
              remove: (id) async {
                removes.add(id);
                return !rejectFirst || removes.length > 1;
              },
            ),
            active: active,
            profile: profile,
            builder: engine.builder,
            body: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Consumer(
                  builder: (_, ref, _) => DefaultImagePreviewQuickActions(
                    config: ref.watch(currentReadOnlyBooruConfigAuthProvider),
                    post: post,
                  ),
                ),
                SelectionMode(
                  controller: selection,
                  child: DefaultMultiSelectionActions<Post>(
                    postController: grid,
                    selectedPostsBuilder: (controller) =>
                        controller.selectedFrom(posts).toList(),
                    bookmark: false,
                  ),
                ),
                KurumiContextMenu(
                  controller: menu,
                  menuItemsBuilder: (_) => [
                    PostContextMenuActions(
                      snapshot: PostActionSnapshot([post], [profile]),
                    ),
                  ],
                  child: const Text('Post actions'),
                ),
              ],
            ),
          );
          final notifier = container.read(
            favoritesProvider(profile.auth).notifier,
          );
          notifier.observeOwnFavorites(
            [post.id],
            notifier.beginRead(),
            owner: profile.auth.login!,
          );
          await tester.pumpAndSettle();
          final heart = find.byType(QuickFavoriteButton).hitTestable();
          expect(heart, findsOneWidget);
          expect(tester.widget<QuickFavoriteButton>(heart).isFaved, isTrue);
          await checkMenu('Unfavorite');
          menu.hide();
          await tester.pumpAndSettle();
          await tester.tap(heart);
          await tester.pumpAndSettle();
          if (rejectFirst) {
            expect(removes, [post.id]);
            expect(
              find.textContaining('Failed to update favorites'),
              findsOneWidget,
            );
            expect(tester.widget<QuickFavoriteButton>(heart).isFaved, isTrue);
            await tester.pump(KurumiDurations.longToast);
            await checkMenu('Unfavorite');
            menu.hide();
            await tester.pumpAndSettle();
            await tester.tap(heart);
            await tester.pumpAndSettle();
          }
          expect(removes, [if (rejectFirst) post.id, post.id]);
          await checkMenu('Favorite');
          expect(
            container.read(favoriteStatusProvider((profile.auth, post.id))),
            isFalse,
          );
          await tester.tap(find.text('Favorite').hitTestable());
          await tester.pumpAndSettle();
          expect(tester.widget<QuickFavoriteButton>(heart).isFaved, isTrue);
          expect(adds, [post.id]);
          selection.enable(initialSelected: [0]);
          await tester.pumpAndSettle();
          Future<void> tapSelection(String label) async {
            final buttons = find.byType(MultiSelectButton);
            final action = find.byWidgetPredicate(
              (w) => w is MultiSelectButton && w.name == label,
            );
            expect(
              action,
              findsOneWidget,
              reason: tester
                  .widgetList<MultiSelectButton>(buttons)
                  .map((w) => w.name)
                  .toString(),
            );
            expect(
              tester.widget<MultiSelectButton>(action).onPressed,
              isNotNull,
            );
            await tester.tap(action);
          }

          await tapSelection('Unfavorite');
          await tester.pumpAndSettle();
          expect(removes, [if (rejectFirst) post.id, post.id, post.id]);
          expect(tester.widget<QuickFavoriteButton>(heart).isFaved, isFalse);
          notifier.observeFavorites({next.id: false}, notifier.beginRead());
          selection
            ..disable()
            ..enable(initialSelected: [0, 1]);
          await tester.pumpAndSettle();
          await tapSelection('Favorite');
          await tester.pumpAndSettle();
          expect(adds, [post.id, post.id, next.id]);
          expect(tester.widget<QuickFavoriteButton>(heart).isFaved, isTrue);
          expect(
            container.read(favoriteStatusProvider((profile.auth, next.id))),
            isTrue,
          );
          selection.disable();
          await tester.pumpAndSettle();
          active.value = other;
          await tester.pumpAndSettle();
          if (type == BooruType.danbooru) {
            // An unknown account must check status before a write (#224).
            expect(heart, findsNothing);
            expect(
              find.byIcon(Icons.help_outline).hitTestable(),
              findsOneWidget,
            );
          } else {
            expect(tester.widget<QuickFavoriteButton>(heart).isFaved, isFalse);
          }
          expect(adds, [post.id, post.id, next.id]);
          expect(removes, [if (rejectFirst) post.id, post.id, post.id]);
          expect(
            container.read(favoriteStatusProvider((other.auth, post.id))),
            isNull,
          );
          await tester.pump(KurumiDurations.longToast);
          await tester.pumpAndSettle();
        },
      );
    }
  }
}

class _NoDownloads extends Fake implements DownloadService {}

class _EmptyBookmarks extends BookmarkLibraryNotifier {
  @override
  BookmarkLibraryState build() =>
      BookmarkLibraryState(bookmarks: const [], groups: const []);
}

final _apiOnly = BooruConfig.fromJson({
  ...BooruConfig.defaultConfig(
    booruType: BooruType.gelbooruV2,
    url: 'https://rule34.xxx/',
    customDownloadFileNameFormat: null,
  ).toJson(),
  'id': '00000000-0000-4000-8000-000000000001',
  'login': '42',
  'apiKey': 'fake-api-key',
});
final _profile = BooruConfig.fromJson({
  ..._apiOnly.toJson(),
  'passHash': 'fake-session',
});

Future<ProviderContainer> _mount(
  WidgetTester tester,
  FavoriteRepository<Post> repo, {
  required BooruConfig profile,
  required ValueNotifier<BooruConfig> active,
  required Widget body,
  required BooruBuilder builder,
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final config = StateProvider((ref) => profile);
  // Inject below each real engine repository and both shared command providers.
  final adapter = switch (profile.auth.booruType) {
    BooruType.danbooru => danbooruFavoriteRepoProvider,
    BooruType.gelbooru => gelbooruFavoriteRepoProvider,
    BooruType.gelbooruV2 => gelbooruV2FavoriteRepoProvider,
    BooruType.e621 => e621FavoriteRepoProvider,
    BooruType.eshuushuu => eshuushuuFavoriteRepoProvider,
    BooruType.shimmie2 => shimmie2FavoriteRepoProvider,
    BooruType.szurubooru => szurubooruFavoriteRepoProvider,
    BooruType.hydrus => hydrusFavoriteRepoProvider,
    _ => fail(
      'Missing registered favorite consumer for ${profile.auth.booruType}',
    ),
  };
  final registry = createBooruRegistry();
  final logger = ConsoleLogger(options: const ConsoleLoggerOptions.defaults());
  final container = ProviderContainer(
    overrides: [
      loggerProvider.overrideWithValue(logger),
      adapter.overrideWith((_, _) => repo),
      booruEngineRegistryProvider.overrideWith(
        (ref) => ref.watch(
          booruInitEngineProvider((
            db: loadBoorus(registry),
            registry: registry,
          )),
        ),
      ),
      currentReadOnlyBooruConfigProvider.overrideWith(
        (ref) => ref.watch(config),
      ),
      currentReadOnlyBooruConfigAuthProvider.overrideWith(
        (ref) => ref.watch(config).auth,
      ),
      booruLoginDetailsProvider.overrideWith(
        (ref, auth) => ApiAndCookieBasedLoginDetails(config: auth),
      ),
      currentReadOnlyBooruConfigViewerProvider.overrideWith(
        (ref) => ref.watch(config).viewer,
      ),
      currentReadOnlyBooruConfigDownloadProvider.overrideWith(
        (ref) => ref.watch(config).download,
      ),
      booruBuilderProvider.overrideWith((ref, auth) => builder),
      ...[
        booruConfigProvider.overrideWith(
          () => BooruConfigNotifier(initialConfigs: [profile]),
        ),
        bookmarkProvider.overrideWith(_EmptyBookmarks.new),
        downloadNotifierParamsProvider.overrideWith(
          (ref, params) => (
            auth: params.$1,
            download: params.$2,
            profileIconUrl: null,
            downloadFileUrlExtractor: const UrlInsidePostExtractor(),
            filenameBuilder: null,
            observer: null,
            canDownloadMultipleFiles: () => false,
            headers: const <String, String>{},
            settings: Settings.defaultSettings,
            downloader: _NoDownloads(),
            logger: logger,
          ),
        ),
      ],
      thumbnailActionsProvider.overrideWithValue(
        const ThumbnailActions.defaultActions(),
      ),
      hydrusCanFavoriteProvider.overrideWith((_, _) => Future.value(true)),
      imageViewerSettingsProvider.overrideWithValue(
        Settings.defaultSettings.viewer,
      ),
      settingsProvider.overrideWithValue(Settings.defaultSettings),
      hapticFeedbackLevelProvider.overrideWithValue(HapticFeedbackLevel.full),
    ],
  );
  addTearDown(container.dispose);
  active.addListener(
    () => container.read(config.notifier).state = active.value,
  );
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: TranslationProvider(
        child: MaterialApp(
          theme: Kurumi.themeFrom(
            KurumiThemeMode.light,
            colorScheme: ColorScheme.fromSeed(seedColor: Colors.blue),
            systemDarkMode: false,
          ).withBoorusamaColors(),
          builder: (context, child) => OKToast(
            child: KurumiTheme(
              data: KurumiThemeData.fromMaterial(Theme.of(context)),
              child: MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: TextScaler.noScaling),
                child: child!,
              ),
            ),
          ),
          home: Scaffold(
            body: Center(
              child: body,
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}
