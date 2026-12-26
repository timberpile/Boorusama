import 'dart:ui' show SemanticsAction;

import 'package:flutter/services.dart';

import 'package:boorusama/core/posts/filter/src/types/post_media_filter.dart';
import 'package:boorusama/core/posts/filter/src/widgets/media_filter_view.dart';
import 'package:boorusama/core/posts/listing/widgets.dart';

import '../../../support/fakes/test_post.dart';

import 'package:boorusama/core/tags/configs/providers.dart';
import 'package:boorusama/core/tags/configs/src/tag_info.dart';

import 'dart:async';

import 'package:boorusama/core/analytics/providers.dart';
import 'package:boorusama/core/blacklists/providers.dart';
import 'package:boorusama/core/boorus/booru/types.dart';
import 'package:boorusama/core/boorus/engine/providers.dart';
import 'package:boorusama/core/boorus/engine/types.dart';
import 'package:boorusama/core/configs/config/types.dart';
import 'package:boorusama/core/configs/manage/providers.dart';
import 'package:boorusama/core/errors/types.dart';
import 'package:boorusama/core/posts/count/providers.dart';
import 'package:boorusama/core/posts/count/src/post_count_repository.dart';
import 'package:boorusama/core/posts/links/boorusama_link_file.dart';
import 'package:boorusama/core/posts/links/boorusama_search_link.dart';
import 'package:boorusama/core/posts/links/share_search_link_button.dart';
import 'package:boorusama/core/posts/shares/src/share_action_adapter.dart';
import 'package:share_plus/share_plus.dart';
import 'package:boorusama/core/posts/post/types.dart';
import 'package:boorusama/core/posts/listing/providers.dart';
import 'package:boorusama/core/search/search/src/routes/params.dart';
import 'package:boorusama/core/search/search/src/widgets/search_controller.dart';
import 'package:boorusama/core/search/search/src/widgets/search_page_scaffold.dart';
import 'package:boorusama/core/search/selected_tags/types.dart';
import 'package:boorusama/core/search/following_topics/providers.dart';
import 'package:boorusama/core/search/following_topics/src/data/providers.dart';
import 'package:boorusama/core/search/following_topics/src/data/hive/following_topic_hive_object.dart';
import 'package:boorusama/core/search/following_topics/src/data/hive/following_topic_repository_hive.dart';
import 'package:boorusama/core/search/following_topics/src/refresh/chronological_search_scanner.dart';
import 'package:boorusama/core/search/following_topics/src/refresh/search_refresh_query_adapter.dart';
import 'package:boorusama/core/search/following_topics/src/services/search_refresh_service.dart';
import 'package:boorusama/core/search/following_topics/types.dart';
import 'package:boorusama/core/settings/providers.dart';
import 'package:boorusama/core/settings/src/types/settings.dart';
import 'package:material_ui/material_ui.dart';
import 'package:boorusama/foundation/filesystem.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:foundation/foundation.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';

import 'topic_test_utils.dart';
import '../../../support/fakes/memory_app_file_system.dart';

void main() {
  const checkWarning =
      'Topic saved, but an initial check failed. Retry in Following.';
  var config = BooruConfig.empty;
  int? searchResultCount = 0;
  int? exactSearchResultCount;
  int? rawSearchPostCount;
  var resultFetches = 0;
  late List<Post> searchPosts;
  Future<Either<BooruError, PostResult<Post>>> Function(String)? postResponse;
  late List<String> countQueries;
  var snapshotCalls = 0;
  const query = 'cat  rating:safe';
  late _FailingBox box;
  late _FailingOrganizationBox organizationBox;
  late FollowingTopicRepository repository;
  late SearchPageController controller;
  late ValueNotifier<PostGridController<Post>?> postController;
  late ProviderContainer container;
  late Completer<Either<BooruError, PostResult<Post>>> snapshot;

  Future<void> initialize({
    bool supported = true,
    BooruType? booruType,
    int? endpointCount,
    int? resultCount = 0,
    int? exactResultCount,
    int? rawPostCount,
    List<Post> posts = const [],
    Set<String> blacklist = const {},
    ShareActionAdapter? shareAdapter,
    Future<Either<BooruError, PostResult<Post>>> Function(String)?
    resultByQuery,
    bool showListConfiguration = true,
  }) async {
    searchResultCount = resultCount;
    exactSearchResultCount = exactResultCount;
    rawSearchPostCount = rawPostCount;
    resultFetches = 0;
    searchPosts = posts;
    postResponse = resultByQuery;
    countQueries = [];
    final template = switch (booruType) {
      final type? => BooruConfig.defaultConfig(
        booruType: type,
        url: 'https://example.com',
        customDownloadFileNameFormat: null,
      ),
      null => BooruConfig.empty,
    };
    config = BooruConfig.fromJson({
      ...template.toJson(),
      'id': '00000000-0000-4000-8000-00000000000c',
    });
    box = _FailingBox();
    organizationBox = _FailingOrganizationBox();
    repository = HiveFollowingTopicRepository(
      box: box,
      organizationBox: organizationBox,
    );
    snapshot = Completer();
    snapshotCalls = 0;
    container = ProviderContainer(
      overrides: [
        tagInfoProvider.overrideWithValue(
          const TagInfo(metatags: {}, defaultBlacklistedTags: {}, r18Tags: {}),
        ),
        followingTopicTrackingSupportedProvider.overrideWith(
          (ref, config) => supported,
        ),
        initialSettingsBooruConfigProvider.overrideWithValue(config),
        currentReadOnlyBooruConfigProvider.overrideWithValue(config),
        currentReadOnlyBooruConfigAuthProvider.overrideWithValue(config.auth),
        currentReadOnlyBooruConfigSearchProvider.overrideWithValue(
          config.search,
        ),
        currentReadOnlyBooruConfigFilterProvider.overrideWithValue(
          config.filter,
        ),
        settingsProvider.overrideWithValue(Settings.defaultSettings),
        settingsNotifierProvider.overrideWith(
          () => SettingsNotifier(Settings.defaultSettings),
        ),
        appFileSystemProvider.overrideWithValue(MemoryAppFileSystem()),
        if (shareAdapter != null)
          searchLinkShareAdapterProvider.overrideWithValue(shareAdapter),
        imageListingSettingsProvider.overrideWithValue(
          Settings.defaultSettings.listing.copyWith(
            showPostListConfigHeader: showListConfiguration,
          ),
        ),
        booruEngineRegistryProvider.overrideWithValue(BooruEngineRegistry()),
        if (endpointCount != null)
          postCountRepoProvider.overrideWith(
            (ref, _) => PostCountRepositoryBuilder(
              countTags: (tags) async {
                countQueries.add(tags.join(' '));
                return endpointCount;
              },
            ),
          ),
        analyticsProvider.overrideWith((ref) => null),
        blacklistTagsProvider.overrideWith((ref, config) => blacklist),
        blacklistTagEntriesProvider.overrideWith(
          (ref, config) => {
            for (final rule in blacklist)
              BlacklistedTagEntry(tag: rule, source: BlacklistSource.global),
          },
        ),
        booruConfigProvider.overrideWith(
          () => BooruConfigNotifier(initialConfigs: [config]),
        ),
        followingTopicRepositoryProvider.overrideWith(
          () => _RepositoryNotifier(repository),
        ),
        followingTopicsProvider.overrideWith(
          () => FollowingTopicsNotifier(
            refreshService: SearchRefreshService(
              repository: repository,
              resolvePostRepository: (_) => TestSearchPostRepository((_, _, _) {
                snapshotCalls++;
                return snapshot.future;
              }),
              resolveQueryAdapter: (_) =>
                  const DefaultSearchRefreshQueryAdapter(),
              scanner: ChronologicalSearchScanner(),
            ),
          ),
        ),
      ],
    );
    await repository.getAll();
    addTearDown(container.dispose);
  }

  Future<void> pump(WidgetTester tester, {double textScale = 1}) async {
    await container.read(followingTopicsProvider.future);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: BooruLocalization(
          child: MaterialApp(
            builder: (context, child) =>
                // ignore: deprecated_member_use
                MaterialUiCompatibilityBridge(
                  child: KurumiTheme(
                    data: KurumiThemeData.fromMaterial(Theme.of(context)),
                    child: MediaQuery(
                      data: MediaQuery.of(context).copyWith(
                        textScaler: TextScaler.linear(textScale),
                      ),
                      child: child!,
                    ),
                  ),
                ),
            home: Scaffold(
              body: SearchPageScaffold<Post>(
                params: const SearchParams(),
                fetcher: (_, tags) => TaskEither(() {
                  resultFetches++;
                  return postResponse?.call(tags.rawTagsString) ??
                      Future.value(
                        Either.of(
                          PostResult(
                            posts: searchPosts,
                            total: searchResultCount,
                            exactResultCount: exactSearchResultCount,
                            rawPostCount: rawSearchPostCount,
                            hasMore: false,
                          ),
                        ),
                      );
                }),
                itemBuilder: (_, index, _, _, _) => Text('Post $index'),
                landingViewBuilder: (_) => const SizedBox.shrink(),
                searchRegionBuilder: (posts, value) {
                  postController = posts;
                  controller = value;
                  return const SizedBox.shrink();
                },
                extraHeaders: (_, _) => [
                  const SliverToBoxAdapter(child: Text('Engine header')),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  Future<void> load(WidgetTester tester, [String value = query]) async {
    controller.skipToResultWithTag(value);
    await tester.pump();
    await tester.runAsync(() => postController.value!.refresh());
    await tester.pump(const Duration(milliseconds: 500));
  }

  final layouts = [
    (width: 800.0, textScale: 1.0),
    (width: 320.0, textScale: 1.0),
    (width: 320.0, textScale: 2.0),
    (width: 240.0, textScale: 2.0),
  ];
  for (final layout in layouts) {
    testWidgets(
      'keeps known counts and Search actions on one row at ${layout.width} / ${layout.textScale}x',
      (tester) async {
        await tester.binding.setSurfaceSize(Size(layout.width, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await initialize(
          booruType: BooruType.hybooru,
          resultCount: 1200,
          exactResultCount: 1200,
          rawPostCount: 200,
          posts: [for (var i = 1; i <= 199; i++) TestPost(id: i)],
          showListConfiguration: false,
        );
        await pump(tester, textScale: layout.textScale);
        await load(tester);
        final semantics = tester.ensureSemantics();
        final count = find.byType(TimelineCountPopup);
        final countText = find.descendant(
          of: count,
          matching: find.byType(Text),
        );
        final topic = find.byTooltip('Follow');
        final wide = layout.width >= 600;
        final last = find.byTooltip(wide ? 'Timeline settings' : 'More');
        final share = find.byTooltip('Share');
        expect(count.hitTestable(), findsOneWidget);
        expect(topic.hitTestable(), findsOneWidget);
        expect(last.hitTestable(), findsOneWidget);
        expect(share, wide ? findsOneWidget : findsNothing);
        expect(tester.widget<TimelineCountPopup>(count).count, 1200);
        expect(
          tester
              .getSemantics(find.bySemanticsLabel('1,200 Posts'))
              .getSemanticsData()
              .hasAction(SemanticsAction.tap),
          isTrue,
        );
        final primaryText = tester.widget<Text>(countText).data;
        expect(primaryText, anyOf('1,200 Posts', '1,200', '1200', '—'));
        expect(tester.widget<Text>(countText).style, isNull);
        final countBounds = tester.getRect(count);
        final followBounds = tester.getRect(topic);
        final overflowBounds = tester.getRect(last);
        expect(countBounds.center.dy, closeTo(followBounds.center.dy, 1));
        expect(countBounds.right, lessThanOrEqualTo(followBounds.left));
        expect(followBounds.right, lessThanOrEqualTo(overflowBounds.left));
        expect(overflowBounds.right, lessThanOrEqualTo(layout.width));
        if (wide) {
          final shareBounds = tester.getRect(share);
          expect(followBounds.right, lessThanOrEqualTo(shareBounds.left));
          expect(shareBounds.right, lessThanOrEqualTo(overflowBounds.left));
        }
        final row = find.byType(PostListConfigurationHeader);
        final rowHeight = tester.getSize(row).height;
        final compactKeyboard = layout.width == 320 && layout.textScale == 2;
        if (compactKeyboard) {
          await tester.sendKeyEvent(LogicalKeyboardKey.tab);
          await tester.pump();
          await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        } else {
          await tester.tap(count);
        }
        await pumpTransitions(tester);
        expect(find.text('199 Loaded Posts'), findsOneWidget);
        expect(find.text('200 Loaded Posts'), findsNothing);
        expect(
          find.text('1,200 Posts'),
          primaryText == '1,200 Posts' ? findsOneWidget : findsNothing,
        );
        expect(find.bySemanticsLabel('1,200 Posts'), findsOneWidget);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await pumpTransitions(tester);
        expect(find.text('199 Loaded Posts'), findsNothing);
        expect(tester.getSize(row).height, rowHeight);
        expect(tester.getRect(last), overflowBounds);
        if (compactKeyboard) {
          for (var i = 0; i < 2; i++) {
            await tester.sendKeyEvent(LogicalKeyboardKey.tab);
            await tester.pump();
          }
          await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        } else {
          await tester.tap(last);
        }
        await pumpTransitions(tester);
        expect(find.text('Timeline settings'), findsOneWidget);
        expect(find.text('Share'), wide ? findsNothing : findsOneWidget);
        await tester.tap(find.text('Timeline settings'));
        await pumpTransitions(tester);
        expect(find.byType(PostGridActionSheet), findsOneWidget);
        debugPrint(
          'Search ${layout.width}dp / ${layout.textScale}x row=$rowHeight count=$countBounds follow=$followBounds trailing=$overflowBounds',
        );
        expect(tester.takeException(), isNull);
        semantics.dispose();
      },
    );
  }

  for (final (exact, loaded) in [(0, 0), (null, 0), (null, 2), (2, 2)]) {
    final label = '$loaded Posts';
    testWidgets('keeps $label plain with verified total $exact', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(320, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final semantics = tester.ensureSemantics();
      await initialize(
        booruType: BooruType.danbooru,
        showListConfiguration: false,
        endpointCount: 0,
        resultCount: exact ?? (loaded == 0 ? 730 : null),
        exactResultCount: exact,
        posts: [for (var id = 1; id <= loaded; id++) TestPost(id: id)],
      );
      await pump(tester, textScale: 2);
      await load(tester);
      final count = find.byType(TimelineCountPopup);
      final labelNode = find.bySemanticsLabel(label);
      expect(tester.widget<TimelineCountPopup>(count).count, loaded);
      expect(postController.value!.exactResultCount, exact);
      expect(
        tester
            .getSemantics(labelNode)
            .getSemanticsData()
            .hasAction(SemanticsAction.tap),
        isFalse,
      );
      await tester.tapAt(tester.getCenter(count));
      await pumpTransitions(tester);
      expect(
        find.descendant(
          of: count,
          matching: find.byType(KurumiPopupMenuButton),
        ),
        findsNothing,
      );
      expect(find.byTooltip('More').hitTestable(), findsOneWidget);
      expect(find.byTooltip('Follow').hitTestable(), findsOneWidget);
      expect(countQueries, hasLength(exact == null && loaded > 0 ? 1 : 0));
      expect(tester.takeException(), isNull);
      semantics.dispose();
    });
  }

  testWidgets(
    'local media and blacklist keep count on the displayed projection',
    (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(320, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await initialize(
        booruType: BooruType.danbooru,
        endpointCount: 12345,
        resultCount: 12345,
        exactResultCount: 12345,
        posts: [
          TestPost(id: 1),
          TestPost(id: 2, tags: const {'blocked'}),
        ],
        blacklist: {'blocked'},
      );
      await pump(tester, textScale: 2);
      controller.skipToResultWithTag('cat');
      await pumpUntil(
        tester,
        () => postController.value?.hasLoadedPage ?? false,
      );
      final button = find.byType(TimelineCountPopup);
      final scope = find.byType(MediaFilterScope);
      TimelineCountPopup model() => tester.widget<TimelineCountPopup>(button);
      expect(model().count, 12345);
      expect(model().siteEstimate, isTrue);
      await tester.tap(button);
      await pumpTransitions(tester);
      expect(find.text('Blacklisted'), findsOneWidget);
      expect(find.text('1 Loaded Post'), findsOneWidget);
      expect(find.text('2 Loaded Posts'), findsNothing);
      expect(find.text('1 of 2'), findsOneWidget);
      final show = find.text('Pause All');
      await tester.ensureVisible(show);
      await tester.tap(show);
      await pumpUntil(tester, () => !model().siteEstimate);
      expect(model().count, 12345);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await pumpTransitions(tester);
      final requestsBeforeLocalFilter = resultFetches;
      tester
          .widget<MediaFilterScope>(scope)
          .change(
            (filter) => const PostMediaFilter(mediaType: MediaType.video),
          );
      await pumpUntil(tester, () => model().count == 0);
      expect(model().count, 0);
      expect(model().label!(0), '0 Posts');
      tester
          .widget<MediaFilterScope>(scope)
          .change((_) => const PostMediaFilter());
      await pumpUntil(tester, () => model().count == 12345);
      expect(countQueries, isEmpty);
      expect(resultFetches, requestsBeforeLocalFilter);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'a replaced query clears its certified count until the new projection arrives',
    (
      tester,
    ) async {
      final newPage = Completer<Either<BooruError, PostResult<Post>>>();
      final projectionQueries = <String>[];
      await initialize(
        booruType: BooruType.danbooru,
        endpointCount: 12345,
        resultByQuery: (tags) {
          projectionQueries.add(tags);
          return tags == 'new'
              ? newPage.future
              : Future.value(
                  Either.of(
                    PostResult(
                      posts: [TestPost(id: 1)],
                      hasMore: false,
                      total: 1,
                      exactResultCount: 1,
                    ),
                  ),
                );
        },
      );
      await pump(tester);
      controller.skipToResultWithTag('old');
      await tester.pump();
      await pumpTransitions(tester);
      final button = find.byType(TimelineCountPopup);
      TimelineCountPopup model() => tester.widget<TimelineCountPopup>(button);
      expect(model().count, 1);
      expect(model().label!(1), '1 Post');
      controller.skipToResultWithTag('new');
      await pumpTransitions(tester);
      expect(model().count, isNull);
      expect(model().loading, isTrue);
      newPage.complete(
        Either.of(const PostResult(posts: [], hasMore: false, total: null)),
      );
      await pumpTransitions(tester);
      expect(model().count, 0);
      expect(model().label!(0), '0 Posts');
      expect(projectionQueries, ['old', 'new']);
      expect(countQueries, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  for (final (width, scale) in [(320.0, 2.0), (800.0, 1.0)]) {
    testWidgets(
      'Search Share exports only the applied query at $width / $scale',
      (
        tester,
      ) async {
        await tester.binding.setSurfaceSize(Size(width, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final sharedLinks = <BoorusamaSearchLink>[];
        await initialize(
          booruType: BooruType.danbooru,
          endpointCount: 0,
          shareAdapter: ShareActionAdapter((params) async {
            final file = params.files!.single;
            final fs = container.read(appFileSystemProvider);
            final payload = BoorusamaLinkFile.decode(
              await fs.readBytes(file.path),
            );
            sharedLinks.add(BoorusamaSearchLink.parse(payload.uri.toString()));
            return const ShareResult('', ShareResultStatus.success);
          }),
        );
        await pump(tester, textScale: scale);
        await load(tester);
        controller.textController.text = 'not applied';
        await pumpTransitions(tester);
        if (width < 600) {
          await tester.tap(find.byTooltip('More'));
          await pumpTransitions(tester);
          await tester.tap(find.text('Share'));
        } else {
          await tester.tap(find.byTooltip('Share'));
        }
        await pumpUntil(tester, () => sharedLinks.isNotEmpty);
        expect(sharedLinks.single.query, query);
        expect(sharedLinks.single.site.host, 'example.com');
        await pumpTransitions(tester);
        expect(find.text('Share'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'a failed projection keeps exact count unknown and actions available',
    (
      tester,
    ) async {
      await initialize(
        booruType: BooruType.danbooru,
        endpointCount: 0,
        resultByQuery: (_) async => Either.left(
          AppError(
            type: AppErrorType.loadDataFromServerFailed,
            message: 'Fixture offline',
          ),
        ),
      );
      await pump(tester);
      controller.skipToResultWithTag('cat');
      final button = find.byType(TimelineCountPopup);
      await pumpUntil(
        tester,
        () =>
            postController.value?.errors.value != null &&
            button.evaluate().isNotEmpty,
      );
      final count = tester.widget<TimelineCountPopup>(button);
      expect(count.count, isNull);
      expect(count.loading, isFalse);
      final semantics = tester.ensureSemantics();
      await tester.pump();
      expect(
        tester
            .getSemantics(find.bySemanticsLabel('Count unavailable'))
            .getSemanticsData()
            .hasAction(SemanticsAction.tap),
        isFalse,
      );
      expect(tester.takeException(), isNull);
      semantics.dispose();
    },
  );

  testWidgets('Following opens the destination picker at 240px and 2x text', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(240, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await initialize(
      booruType: BooruType.danbooru,
      endpointCount: 12345,
      showListConfiguration: false,
    );
    await repository.create(profileId: config.id, query: query, name: null);
    await pump(tester, textScale: 2);
    await load(tester);
    await tester.runAsync(() async {});
    await tester.pump();
    final count = find.byType(TimelineCountPopup);
    final topic = find.byTooltip('Following');
    expect(count, findsOneWidget);
    expect(topic, findsOneWidget);
    expect(find.text('1'), findsNothing);
    expect(tester.getCenter(count).dy, closeTo(tester.getCenter(topic).dy, 1));
    await tester.tap(topic);
    await pumpTransitions(tester);
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.text('Home'), findsOneWidget);
    expect(find.byType(Checkbox), findsOneWidget);
    expect(find.text('Manage Topic'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('manual-only follow remains reachable at narrow width', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await initialize(
      booruType: BooruType.danbooru,
      endpointCount: 12345,
      supported: false,
      showListConfiguration: false,
    );
    await pump(tester, textScale: 2);
    await load(tester);
    await tester.runAsync(() async {});
    await tester.pump();
    await tester.tap(find.byTooltip('Follow'));
    await pumpTransitions(tester);
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.text(query), findsOneWidget);
    expect(find.byType(Checkbox), findsOneWidget);
    expect(find.text('Done'), findsOneWidget);
    expect(
      find.textContaining('Automatic tracking is unavailable'),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  Future<void> followAtHome(WidgetTester tester) async {
    await tester.tap(find.byTooltip('Follow'));
    await pumpTransitions(tester);
    await tester.tap(find.text('Home'));
    await tester.tap(find.widgetWithText(FilledButton, 'Done'));
    await pumpTransitions(tester);
  }

  for (final startRaw in [false, true]) {
    testWidgets(
      'same-text applied changes discard a late check when raw=$startRaw',
      (tester) async {
        await initialize(
          booruType: BooruType.danbooru,
          endpointCount: 0,
          resultCount: null,
          posts: [TestPost(id: 1), TestPost(id: 2)],
        );
        await pump(tester);
        void choose({required bool raw}) {
          controller.tagsController
            ..clear()
            ..addTag(
              raw
                  ? const TagSearchItem.raw(tag: 'cat')
                  : TagSearchItem.fromString('cat'),
            );
        }

        await load(tester, 'cat');
        if (startRaw) {
          choose(raw: true);
          await pumpTransitions(tester);
        }
        expect(controller.appliedTags.tags.single.isRaw, startRaw);
        final before = resultFetches;
        expect(countQueries, ['cat']);
        await followAtHome(tester);
        expect(snapshotCalls, 1);
        final saved = (await repository.getAll()).single;
        expect(saved.query, 'cat');
        expect(saved.queryStructure == null, startRaw);
        choose(raw: !startRaw);
        await pumpTransitions(tester);
        expect(controller.tagString.value, 'cat');
        expect(controller.appliedTags.tags.single.isRaw, !startRaw);
        snapshot.completeError(Exception('obsolete check'));
        await pumpTransitions(tester);
        expect((await repository.getAll()).single.lastErrorKind, isNotNull);
        expect(snapshotCalls, 1);
        expect(resultFetches, before);
        expect(countQueries, ['cat']);
        expect(find.text(checkWarning), findsNothing);
      },
    );
  }

  testWidgets('draft text keeps the applied Follow and its pending check', (
    tester,
  ) async {
    await initialize();
    await pump(tester);
    await load(tester, 'cat');
    controller.textController.text = 'unapplied';
    await pumpTransitions(tester);
    await followAtHome(tester);
    final saved = (await repository.getAll()).single;
    expect(saved.query, 'cat');
    expect(saved.queryStructure, SearchQueryStructure.typedTags(const ['cat']));
    controller.textController.text = 'another draft';
    snapshot.completeError(Exception('current check'));
    await pumpTransitions(tester);
    expect(controller.textController.text, 'another draft');
    expect(snapshotCalls, 1);
    expect(find.text(checkWarning), findsOneWidget);
    controller.tagsController
      ..clear()
      ..addTag(const TagSearchItem.raw(tag: 'cat'));
    await pumpTransitions(tester);
    expect(controller.appliedTags.tags.single.isRaw, isTrue);
    expect(find.text(checkWarning), findsNothing);
    expect(snapshotCalls, 1);
  });

  for (final typed in [false, true]) {
    testWidgets(
      'following a ${typed ? 'typed' : 'mixed'} query retains its structure and profile while the preview is pending',
      (tester) async {
        await initialize();
        await pump(tester);
        controller.skipToResultWithTags(
          SearchTagSet.fromList(typed ? ['cat', 'rating:safe'] : ['cat']),
        );
        if (!typed) {
          controller.tagsController.addTag(
            const TagSearchItem.raw(tag: 'rating:safe'),
          );
          controller.search();
        }
        await tester.pump();
        await tester.runAsync(() => postController.value!.refresh());
        await pumpTransitions(tester);
        await followAtHome(tester);
        final saved = (await repository.getAll()).single;
        expect(saved.profileId, config.id);
        expect(
          saved.query,
          'cat rating:safe',
        );
        expect(
          saved.queryStructure,
          typed
              ? SearchQueryStructure.typedTags(const ['cat', 'rating:safe'])
              : null,
        );
        expect(saved.lastSuccessfulCheckAt, isNull);
        expect(snapshotCalls, 1);
        expect(find.byTooltip('Following'), findsOneWidget);
        snapshot.complete(
          Either.of(const PostResult(posts: <Post>[], total: 0)),
        );
        await pumpTransitions(tester);
      },
    );
  }

  testWidgets(
    'manual-only following saves locally without requesting a preview',
    (tester) async {
      await initialize(supported: false);
      await pump(tester);
      await load(tester);
      await followAtHome(tester);
      expect((await repository.getAll()).single.query, query);
      expect(snapshotCalls, 0);
      expect(find.byTooltip('Following'), findsOneWidget);
    },
  );

  testWidgets('a failed destination save leaves no topic or preview request', (
    tester,
  ) async {
    await initialize();
    await pump(tester);
    await load(tester);
    box.failWrites = true;
    await followAtHome(tester);
    expect(await repository.getAll(), isEmpty);
    expect(snapshotCalls, 0);
    expect(find.text('Could not save the topic. Try again.'), findsOneWidget);
    expect(find.byTooltip('Follow'), findsOneWidget);
  });

  testWidgets(
    'an initial check failure preserves the saved topic and can be dismissed',
    (tester) async {
      await initialize();
      await pump(tester);
      await load(tester);
      await followAtHome(tester);
      snapshot.completeError(Exception('offline'));
      await pumpTransitions(tester);
      expect((await repository.getAll()).single.query, query);
      expect((await repository.getAll()).single.lastSuccessfulCheckAt, isNull);
      await tester.pump(const Duration(seconds: 6));
      expect(find.text(checkWarning), findsOneWidget);
      expect(find.byTooltip('Following'), findsOneWidget);
      await tester.tap(find.byTooltip('Close'));
      await tester.pump();
      expect(find.text(checkWarning), findsNothing);
      expect((await repository.getAll()).single.query, query);
    },
  );

  testWidgets(
    'a delayed check failure stays in its originating search view',
    (tester) async {
      await initialize();
      await pump(tester);
      await load(tester);
      await followAtHome(tester);
      final navigator = Navigator.of(
        tester.element(find.byType(SearchPageScaffold<Post>)),
      );
      navigator.push<void>(
        MaterialPageRoute(
          builder: (_) => const Scaffold(body: Text('Opened post')),
        ),
      );
      await pumpTransitions(tester);
      snapshot.completeError(Exception('offline'));
      await pumpTransitions(tester);
      expect(find.text('Opened post'), findsOneWidget);
      expect(find.text(checkWarning), findsNothing);
      navigator.pop();
      await pumpTransitions(tester);
      expect(find.text(checkWarning), findsOneWidget);
      expect((await repository.getAll()).single.query, query);
    },
  );

  testWidgets(
    'an old check failure stays obsolete after changing and returning to a query',
    (tester) async {
      await initialize();
      await pump(tester);
      await load(tester);
      await followAtHome(tester);
      await load(tester, 'dog');
      await load(tester);
      snapshot.completeError(Exception('offline'));
      await pumpTransitions(tester);
      expect(find.text(checkWarning), findsNothing);
      expect(find.byTooltip('Following'), findsOneWidget);
      expect((await repository.getAll()).single.query, query);
    },
  );
}

Future<void> pumpUntil(WidgetTester tester, bool Function() ready) async {
  for (var i = 0; i < 50 && !ready(); i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
    await tester.pump(const Duration(milliseconds: 20));
  }
  expect(ready(), isTrue);
}

Future<void> pumpTransitions(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
}

class _RepositoryNotifier extends FollowingTopicRepositoryNotifier {
  _RepositoryNotifier(this.repository);
  final FollowingTopicRepository repository;
  @override
  Future<FollowingTopicRepository> build() async => repository;
}

class _FailingBox extends MemorySubscriptionBox {
  var failWrites = false;
  Completer<void>? beforeWrite;
  @override
  Future<void> put(dynamic key, FollowingTopicHiveObject value) async {
    if (failWrites) throw StateError('disk full');
    await beforeWrite?.future;
    await super.put(key, value);
  }
}

class _FailingOrganizationBox extends MemoryBox<dynamic> {
  var failWrites = false;
  var failAfterWrite = false;
  @override
  Future<void> put(dynamic key, dynamic value) async {
    if (failWrites) throw StateError('disk full');
    await super.put(key, value);
    if (failAfterWrite) {
      failAfterWrite = false;
      throw StateError('disk full after write');
    }
  }
}
