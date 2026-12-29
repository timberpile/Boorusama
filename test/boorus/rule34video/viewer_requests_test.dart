import 'dart:async';
import 'dart:typed_data';

import 'package:booru_clients/rule34video.dart';
import 'package:boorusama/boorus/rule34video/account/member_page.dart';
import 'package:boorusama/boorus/rule34video/account/session.dart';
import 'package:boorusama/boorus/rule34video/client_provider.dart';
import 'package:boorusama/boorus/rule34video/posts.dart';
import 'package:boorusama/boorus/rule34video/rule34video_builder.dart';
import 'package:boorusama/boorus/rule34video/rule34video_repository.dart';
import 'package:boorusama/boorus/rule34video/viewer/details.dart';
import 'package:boorusama/boorus/rule34video/viewer/providers.dart';
import 'package:boorusama/core/boorus/booru/types.dart';
import 'package:boorusama/core/boorus/engine/providers.dart';
import 'package:boorusama/core/configs/config/data.dart';
import 'package:boorusama/core/configs/config/types.dart';
import 'package:boorusama/core/configs/manage/providers.dart';
import 'package:boorusama/core/configs/manage/widgets.dart';
import 'package:boorusama/core/content/content_access_provider.dart';
import 'package:boorusama/core/developer_options/providers.dart';
import 'package:boorusama/core/http/client/coordination.dart';
import 'package:boorusama/core/http/client/providers.dart';
import 'package:boorusama/core/images/providers.dart';
import 'package:boorusama/core/http/client/src/interceptors/dio_image_deduplicate_interceptor.dart';
import 'package:boorusama/boorus/rule34video/account/collections_page.dart';
import 'package:boorusama/core/search/following_topics/src/widgets/topic_follow_control.dart';
import 'package:boorusama/core/search/following_topics/src/providers/following_topics_notifier.dart';
import 'package:boorusama/core/navigation/app_navigation_shell.dart';
import 'package:boorusama/core/posts/details/src/widgets/post_details_full_info_sheet.dart';
import 'package:boorusama/core/posts/details/types.dart';
import 'package:boorusama/core/posts/details_parts/types.dart';
import 'package:boorusama/core/posts/details_parts/widgets.dart';
import 'package:boorusama/core/posts/listing/widgets.dart';
import 'package:boorusama/core/posts/post/src/widgets/image_grid_item.dart';
import 'package:boorusama/core/posts/post/providers.dart';
import 'package:boorusama/core/posts/post/types.dart';
import 'package:boorusama/core/search/search/widgets.dart';
import 'package:boorusama/core/settings/providers.dart';
import 'package:boorusama/core/settings/types.dart';
import 'package:dio/dio.dart';
import 'package:extended_image/src/image/raw_image.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kurumi/material.dart';

import '../../application/support/fake_booru_backend.dart';
import '../../application/support/headless_app_harness.dart';
import '../../core/posts/details/progressive_image_test_utils.dart'
    show TestImageCache, lowerPng, targetPng, originalPng, testApp;
import '../../support/boorusama_test_runtime.dart';

class _Profiles extends BooruConfigNotifier {
  _Profiles(BooruConfig config) : super(initialConfigs: [config]);
}

class _Transport implements HttpClientAdapter {
  final starts = <Uri>[];
  var status = 200;
  var artistCount = 4;
  var inline = false;
  var related = false;

  String get relatedMarkup =>
      '''
<div class="js-related-filter" id="custom_list_videos_related_videos" data-display-limit="8">
  <div class="headline">Related videos</div>
  <div class="thumbs clearfix" id="custom_list_videos_related_videos_items">
    ${List.generate(24, (index) {
        final id = 900001 + index;
        final path = '/contents/videos_screenshots/900000/$id/preview';
        return '''
        <div class="item thumb" data-video-card-id="$id">
          <a class="th" href="/video/$id/sample-${index + 1}/" title="Sample ${index + 1}">
            <div class="wrap_image">
              <img class="thumb rd-lz" src="${index < 8 ? '$path.webp' : 'data:,'}" data-rd-jpg="$path.jpg" width="320" height="180">
              <div class="time">2:01</div>
            </div>
          </a>
        </div>''';
      }).join()}
  </div>
</div>''';
  final images = <Uri>[];
  Completer<void>? delay;
  String? memberImage = '/contents/avatars/10.png';
  String image(String path) =>
      inline ? '<div class="wrap_image"><img src="/contents/$path"></div>' : '';

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (options.uri.path.startsWith('/contents/')) {
      images.add(options.uri);
      expect(options.extra[apiMediaRequestKey], true);
      expect(options.followRedirects, false);
      expect(
        options.headers.keys.map((key) => key.toLowerCase()),
        isNot(contains('cookie')),
      );
      await delay?.future;
      return ResponseBody.fromBytes(
        switch (options.uri.pathSegments[1]) {
          'models' => targetPng,
          'categories' => originalPng,
          _ => lowerPng,
        },
        200,
        headers: {
          Headers.contentTypeHeader: ['image/png'],
        },
      );
    }
    starts.add(options.uri);
    final markup = options.uri.path == '/members/10/'
        ? '''
        <section class="ma-hero" data-rdp-hero data-user-id="10">
        <h1 id="rdp-name">Fixture uploader with a very long display name</h1>
        <span class="ma-av"><img src="$memberImage"></span>
        <div class="ma-about">Sample profile description.</div>
        <div id="list_videos_uploaded_videos" data-rdm-total="1"></div>
        <div id="list_videos_uploaded_videos_items">
          <article class="item ma-v"><a class="ma-thumb" href="/video/21/sample/"></a><a class="ma-v__t" href="/video/21/sample/">Studio</a></article>
        </div>
        </section>'''
        : options.uri.path == '/search/'
        ? '''
<div class="fs-list" data-total="1" id="custom_list_videos_videos_list_search">
  <div id="custom_list_videos_videos_list_search_items">
    <div data-video-card-id="52">
      <a class="th" href="/video/52/studio/"></a>
      <span class="thumb_title">Studio</span>
    </div>
  </div>
</div>'''
        : '''
<link rel="canonical" href="https://rule34video.com/video/18/sample/">
<h1>Fixture</h1>
<script>var flashvars = {video_url: '/get_file/fake/18_360p.mp4/?mark=fixture', video_url_text: '360p'};</script>
<div class="vp-info">
  <div class="vp-credits"><a href="/members/10/">${image('avatars/10.png')}Fixture uploader</a></div>
  <div class="vp-group" data-cap-noun="categories">
    <span data-item-type="category" data-video-id="18" data-item-id="1"><a href="/categories/sample/">${image('categories/1.png')}Studio</a></span>
  </div>
  <div class="vp-group" data-cap-noun="artists">
    ${List.generate(artistCount, (i) => '<span data-item-type="model" data-video-id="18" data-item-id="${i + 1}"><a href="/models/a$i/">${image("models/$i.png")}Artist $i</a></span>').join()}
  </div>
</div>
${related ? relatedMarkup : ''}''';
    final body = StreamController<Uint8List>(onCancel: Future<void>.value)
      ..add(Uint8List.fromList(markup.codeUnits));
    unawaited(body.close());
    return ResponseBody(
      body.stream,
      status,
      headers: {
        Headers.contentTypeHeader: ['text/html'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _NoSessionStore extends Fake implements Rule34VideoSessionStore {
  @override
  bool get isAvailable => false;
}

void main() {
  late _Transport transport;
  late Dio dio;
  late ApiRequestCoordinator budget;
  late ProviderContainer container;
  late BooruConfig config;
  late Post post;
  late Rule34VideoViewerController controller;
  late ProviderSubscription<Rule34VideoViewerState> state;
  final owner = Object();
  final avatar = Uri.https('rule34video.com', '/contents/avatars/10.png');

  setUp(() {
    config = BooruConfig.fromJson({
      ...BooruConfig.defaultConfig(
        booruType: BooruType.rule34video,
        url: rule34VideoSite.toString(),
        customDownloadFileNameFormat: null,
      ).toJson(),
      'id': '52883565-b1b5-4650-b340-3bd316aa4692',
    });
    post = rule34VideoPostFromItem(
      const Rule34VideoItem(
        id: 18,
        detailPath: '/video/18/sample/',
        title: 'Fixture',
      ),
      profileId: config.id,
    );
    transport = _Transport();
    dio = Dio()..httpClientAdapter = transport;
    addTearDown(dio.close);
    final cache = Rule34VideoViewerCache();
    addTearDown(cache.close);
    container = ProviderContainer(
      overrides: [
        rule34VideoSessionStoreProvider.overrideWithValue(_NoSessionStore()),
        apiRequestCoordinatorProvider.overrideWith((_) => budget),
        booruConfigProvider.overrideWith(() => _Profiles(config)),
        currentReadOnlyBooruConfigProvider.overrideWithValue(config),
        settingsProvider.overrideWithValue(Settings.defaultSettings),
        rule34VideoClientProvider.overrideWith(
          (_, _) => Rule34VideoClient(dio),
        ),
        rule34VideoViewerPreloadClientProvider.overrideWith(
          (_, _) => Rule34VideoClient(dio),
        ),
        rule34VideoViewerScopeProvider.overrideWithValue(cache),
        contentEffectiveBlacklistProvider.overrideWith(
          (_, _) => const AsyncData(<String>{}),
        ),
        automaticMediaLoadingEnabledProvider.overrideWithValue(false),
      ],
    );
    addTearDown(container.dispose);
    final provider = rule34VideoViewerProvider(
      rule34VideoViewerRequest(post, config, viewer: cache)!,
    );
    state = container.listen(provider, (_, _) {});
    addTearDown(state.close);
    controller = container.read(provider.notifier);
  });

  testWidgets('artist posts are absent even in saved details layouts', (
    tester,
  ) async {
    final builder = Rule34VideoBuilder();
    await tester.pumpWidget(testApp(const SizedBox()));
    final context = tester.element(find.byType(Scaffold));
    for (final ui in [
      builder.postDetailsUIBuilder,
      builder.postPresentation.detailsBuilder(post),
    ]) {
      expect(ui.buildableFullParts, isNot(contains(DetailsPart.artistPosts)));
      expect(
        ui.buildablePreviewParts,
        isNot(contains(DetailsPart.artistPosts)),
      );
      expect(ui.buildPart(context, DetailsPart.artistPosts), isNull);
      expect(ui.buildableFullParts, isNot(contains(DetailsPart.uploaderPosts)));
      expect(ui.buildPart(context, DetailsPart.uploaderPosts), isNull);
      expect(
        ui.buildableFullParts,
        containsAll([
          DetailsPart.tags,
          DetailsPart.relatedPosts,
        ]),
      );
    }
  });

  testWidgets('visible playback wakes a passive-budget waiter', (tester) async {
    final clock = tester.binding.clock;
    final start = clock.now();
    budget = ApiRequestCoordinator(
      elapsed: () => clock.now().difference(start),
    );
    addTearDown(budget.dispose);
    coordinateApiDio(dio, budget);
    final key = ApiQuotaKey.fromUri(rule34VideoSite);
    const passive = ApiRequestContext(requestClass: ApiRequestClass.automatic);
    for (
      var i = 0;
      i < ApiQuotaPolicy.forOrigin(key).passiveWindow.capacity;
      i++
    ) {
      (await budget.acquire(key, context: passive)).release();
      await tester.pump(const Duration(seconds: 2));
    }
    controller.prepare(owner);
    await tester.pump(Duration.zero);
    expect(budget.snapshot(key).waiting[ApiWaitReason.passiveBudget], 1);
    expect(transport.starts, isEmpty);
    controller.activate(owner);
    await tester.pump(Duration.zero);
    expect(transport.starts, hasLength(1));
    expect(state.read().variant, isNotNull);
    await tester.pump(const Duration(minutes: 1));
    expect(transport.starts, hasLength(1));
  });

  testWidgets(
    'a completed preparation supplies playback only to its live viewer',
    (tester) async {
      controller.prepare(owner);
      await tester.pump(Duration.zero);
      expect(state.read().presentation, isNotNull);
      expect(state.read().variant, isNull);
      controller.activate(owner);
      await tester.pump(Duration.zero);
      expect(state.read().variant, isNotNull);
      expect(transport.starts, hasLength(1));
      controller.release(owner);
      await tester.pump(Duration.zero);
      expect(state.read().detail, isNull);
      controller.activate(owner);
      await tester.pump(Duration.zero);
      expect(transport.starts, hasLength(2));
    },
  );

  testWidgets('covered playback expires from the original resolution', (
    tester,
  ) async {
    controller.prepare(owner);
    await tester.pump(const Duration(minutes: 1));
    controller.activate(owner);
    await tester.pump(Duration.zero);
    final original = state.read().detail;
    expect(original, isNotNull);
    for (var i = 0; i < 2; i++) {
      controller.release(owner, covered: true);
      expect(controller.ownsPlayback(owner), isFalse);
      await tester.pump(Duration(seconds: i == 0 ? 390 : 449));
      expect(state.read().variant, isNull);
      controller.activate(owner);
      expect(state.read().detail, same(original));
    }
    expect(transport.starts, hasLength(1));
    controller.release(owner, covered: true);
    await tester.pump(const Duration(seconds: 1));
    controller.activate(owner);
    await tester.pump(Duration.zero);
    expect(transport.starts, hasLength(2));
    expect(state.read().detail, isNot(same(original)));
  });

  testWidgets('failed playback waits for Retry and ignores stale errors', (
    tester,
  ) async {
    controller.activate(owner);
    await tester.pump(Duration.zero);
    final original = state.read();
    controller.playbackFailed(owner, original.revision);
    controller.release(owner, covered: true);
    await tester.pump(Duration.zero);
    controller.activate(owner);
    await tester.pump(Duration.zero);
    expect(transport.starts, hasLength(1));
    expect(state.read().variant, isNull);
    expect(state.read().failure, Rule34VideoViewerFailure.unavailable);
    controller.retry(owner);
    await tester.pump(Duration.zero);
    expect(transport.starts, hasLength(2));
    expect(state.read().variant, isNotNull);
    controller.playbackFailed(owner, original.revision);
    controller.release(owner, covered: true);
    await tester.pump(Duration.zero);
    controller.activate(owner);
    expect(state.read().variant, isNotNull);
    expect(transport.starts, hasLength(2));
  });

  testWidgets('a reader change revokes a covered resolution', (tester) async {
    controller.activate(owner);
    await tester.pump(Duration.zero);
    controller.release(owner, covered: true);
    await tester.pump(Duration.zero);
    container
        .read(rule34VideoReaderRevisionProvider(config.id).notifier)
        .state++;
    controller.activate(owner);
    await tester.pump(Duration.zero);
    expect(transport.starts, hasLength(2));
    expect(state.read().variant, isNotNull);
  });

  testWidgets('expired preparation keeps metadata but refreshes playback', (
    tester,
  ) async {
    controller.prepare(owner);
    await tester.pump(Duration.zero);
    final metadata = state.read().presentation;
    expect(metadata, isNotNull);
    await tester.pump(const Duration(minutes: 15));
    controller.activate(owner);
    expect(state.read().presentation, same(metadata));
    expect(state.read().variant, isNull);
    await tester.pump(Duration.zero);
    expect(state.read().variant, isNotNull);
    expect(transport.starts, hasLength(2));
  });

  testWidgets('a denied preparation waits for explicit retry', (tester) async {
    transport.status = 403;
    controller.prepare(owner);
    await tester.pump(Duration.zero);
    controller.activate(owner);
    await tester.pump(const Duration(minutes: 2));
    expect(state.read().failure, Rule34VideoViewerFailure.accessDenied);
    expect(transport.starts, hasLength(1));
    transport.status = 200;
    controller.retry(owner);
    await tester.pump(Duration.zero);
    expect(state.read().variant, isNotNull);
    expect(transport.starts, hasLength(2));
  });

  for (final (count, visit, related) in [
    (4, true, false),
    (4, false, false),
    (30, false, false),
    (4, false, true),
  ]) {
    testWidgets(
      related
          ? 'Related shows 8 then 24 inline cards with no listing requests'
          : visit
          ? 'member visit learns an avatar across Back and reopen'
          : '$count artists use grouped tags and return from search',
      (
        tester,
      ) async {
        transport.artistCount = count;
        transport.related = related;
        transport.inline = !visit && !related;
        final icons = Dio()
          ..interceptors.add(
            InterceptorsWrapper(
              onRequest: (options, handler) => handler.resolve(
                Response(
                  requestOptions: options,
                  data: lowerPng,
                  statusCode: 200,
                ),
              ),
            ),
          );
        addTearDown(icons.close);
        dio.interceptors.add(ImageRequestDeduplicateInterceptor());

        final clock = tester.binding.clock;
        final start = clock.now();
        budget = ApiRequestCoordinator(
          elapsed: () => clock.now().difference(start),
        );
        addTearDown(budget.dispose);
        coordinateApiDio(dio, budget);
        dio.httpClientAdapter = createRule34VideoPublicHttpAdapter(
          dio.httpClientAdapter,
          config.auth,
        );
        final quota = ApiQuotaKey.fromUri(rule34VideoSite);
        final backend = FakeBooruBackend();
        final profile = config.toBooruConfigData().toBooruConfig(
          id: config.id,
        )!;
        final profiles = [backend.config, profile];
        final builder = Rule34VideoBuilder();
        final harness = await HeadlessAppHarness.mount(
          tester,
          viewportSize: kMobileViewport,
          appWrapper: (app) => count == 30 || related
              ? ProviderScope(
                  overrides: [
                    defaultImageCacheManagerProvider.overrideWithValue(
                      TestImageCache({}),
                    ),
                  ],
                  child: app,
                )
              : app,
          booruBackend: backend,
          runtime: backend.createRuntime(
            configs: profiles,
            booruConfigRepository: MemoryBooruConfigRepository(
              configs: profiles,
            ),
          ),
          additionalOverrides: [
            automaticMediaLoadingEnabledProvider.overrideWithValue(true),
            faviconDioProvider.overrideWithValue(icons),
            dioForWidgetProvider.overrideWith((_, _) => dio),
            booruBuilderProvider.overrideWith((_, _) => builder),
            booruPostPresentationProvider.overrideWith(
              (_, _) => builder.postPresentation,
            ),
            originAwarePostRepoProvider(profile).overrideWith(
              (ref) => Rule34VideoRepository(ref: ref).post(profile.search),
            ),
            rule34VideoClientProvider.overrideWith(
              (_, _) => Rule34VideoClient(dio),
            ),
          ],
        );
        final shell = find.byType(AppNavigationShell);
        await harness.pumpUntilFound(tester, shell);
        await harness.settle(tester);
        await harness.pumpUntilFound(tester, find.byType(PostGridItem));
        final context = tester.element(find.byType(PostGridItem).first);
        final root = ProviderScope.containerOf(context, listen: false);
        final provider = rule34VideoViewerProvider(
          rule34VideoViewerRequest(post, profile)!,
        );
        final listener = root.listen(provider, (_, _) {});
        addTearDown(listener.close);
        root.read(provider.notifier).activate(owner);
        await harness.pumpUntil(
          tester,
          () => listener.read().presentation != null,
        );
        final metadata = listener.read().presentation;
        final ui = builder.postPresentation.detailsBuilder(post);
        void openDetails() {
          Navigator.of(context, rootNavigator: related).push<void>(
            MaterialPageRoute(
              builder: (_) => CurrentBooruConfigScope(
                config: profile,
                child: Scaffold(
                  body: InheritedPost(
                    presentationContext: PostPresentationContext.generic(post),
                    child: Builder(
                      builder: (context) => CustomScrollView(
                        slivers: [
                          ...buildPostDetailsInfoSlivers(
                            context,
                            uiBuilder: ui,
                            preferredParts: const {
                              DetailsPart.info,
                              DetailsPart.stats,
                              DetailsPart.artistPosts,
                              DetailsPart.uploaderPosts,
                              DetailsPart.tags,
                              DetailsPart.relatedPosts,
                            },
                            canCustomize: false,
                          ),
                          // Allow scrolling past the shell bottom navigation.
                          const SliverToBoxAdapter(
                            child: SizedBox(
                              height: kBottomNavigationBarHeight + 16,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        }

        Future<void> decoded(int count) async {
          for (var i = 0; i < 360; i++) {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 20)),
            );
            await tester.pump(const Duration(milliseconds: 50));
            if (find
                    .descendant(
                      of: related
                          ? find.byType(ImageGridItem)
                          : find.byType(Rule34VideoCollectionImage),
                      matching: find.byWidgetPredicate(
                        (w) => w is ExtendedRawImage && w.image != null,
                      ),
                    )
                    .evaluate()
                    .length >=
                count) {
              return;
            }
          }
          fail(
            'Expected $count decoded images after ${transport.images.length} starts ${transport.images.map((u) => u.path)}',
          );
        }

        openDetails();
        await harness.settle(tester);
        if (related) {
          final page = metadata!.related!;
          expect(page.next, isNull);
          expect(page.items, hasLength(24));
          expect(page.previewLimit, 8);
          expect(
            page.items.last.thumbnail?.path,
            endsWith('/900024/preview.jpg'),
          );
          final strip = find.byWidgetPredicate(
            (w) => w is ListView && w.scrollDirection == Axis.horizontal,
          );
          await decoded(2);
          await tester.drag(strip, const Offset(-1800, 0));
          await harness.settle(tester);
          await tester.pump(const Duration(minutes: 2));
          expect(find.text('Sample 8'), findsOneWidget);
          expect(find.text('Sample 9'), findsNothing);
          expect(transport.starts, hasLength(1));
          await tester.tap(find.text('Related Videos'));
          await harness.settle(tester);
          await decoded(8);
          await tester.scrollUntilVisible(
            find.text('Sample 24'),
            240,
            scrollable: find.byType(Scrollable).first,
          );
          await harness.settle(tester);
          await decoded(10);
          expect(find.text('Sample 24').hitTestable(), findsOneWidget);
          await tester.pump(const Duration(minutes: 2));
          expect(
            transport.images,
            unorderedEquals(page.items.map((item) => item.thumbnail)),
          );
          expect(
            transport.images.every(
              (u) => u.path.startsWith('/contents/videos_screenshots/'),
            ),
            isTrue,
          );
          await tester.binding.handlePopRoute();
          await harness.settle(tester);
          expect(find.text('Sample 8'), findsOneWidget);
          expect(transport.starts.map((uri) => uri.path), [
            '/video/18/sample/',
          ]);
          return;
        }
        if (visit) {
          expect(transport.images, isEmpty);
          final avatarWidget = find.byType(Rule34VideoMemberAvatar);
          final size = tester.getSize(avatarWidget);
          transport.delay = Completer<void>();
          await tester.pump(const Duration(seconds: 3));
          await tester.tap(avatarWidget);
          await tester.pump(const Duration(seconds: 2));
          await tester.pump(const Duration(seconds: 2));
          await harness.pumpUntilFound(tester, find.text('Follow'));
          await harness.settle(tester);
          for (var i = 0; i < 100 && transport.images.isEmpty; i++) {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 15)),
            );
            await tester.pump(const Duration(milliseconds: 30));
          }
          expect(transport.images, [avatar]);
          final follow = find.byType(FollowTopicButton);
          expect(
            tester.widget<FollowTopicButton>(follow).query,
            'uploader:#10',
          );
          expect(tester.getCenter(follow).dx, greaterThan(250));
          expect(
            tester.getBottomLeft(follow).dy,
            lessThan(
              tester.getTopLeft(find.text('Sample profile description.')).dy,
            ),
          );
          await tester.tap(find.text('Follow'));
          await harness.settle(tester);
          expect(find.text('uploader:#10'), findsOneWidget);
          await tester.binding.handlePopRoute();
          await harness.settle(tester);
          // Seed the followed state without starting the background feed refresh.
          await root
              .read(followingTopicsProvider.notifier)
              .followLocally(
                profileId: profile.id,
                query: 'uploader:#10',
                name: null,
              );
          await harness.settle(tester);
          expect(
            find.descendant(of: follow, matching: find.text('Following')),
            findsOneWidget,
          );
          await tester.binding.handlePopRoute();
          await harness.settle(tester);
          transport.delay!.complete();
          await decoded(1);
          expect(tester.getSize(avatarWidget), size);
          expect(transport.images, [avatar]);
          await tester.binding.handlePopRoute();
          await harness.settle(tester);
          openDetails();
          await harness.settle(tester);
          await decoded(1);
          await tester.pump(const Duration(minutes: 2));
          expect(transport.starts.map((u) => u.path), [
            '/video/18/sample/',
            '/members/10/',
          ]);
          expect(transport.images, [avatar]);
          return;
        }
        await decoded(1);
        expect(transport.images, [avatar]);
        final tags = find.byType(Rule34VideoTagsTile);
        expect(MediaQuery.textScalerOf(tester.element(tags)).scale(10), 10);
        expect(find.text('Artist 0', findRichText: true), findsOneWidget);
        expect(find.text('Artists'), findsNothing);
        final expand = find.descendant(
          of: tags,
          matching: find.byType(ExpansionTile),
        );
        final stats = find.descendant(
          of: find.byType(Rule34VideoStats),
          matching: find.byType(DetailsWidgetSeparator),
        );
        expect(tester.getBottomLeft(stats).dy, tester.getTopLeft(expand).dy);
        budget.recordRateLimit(quota, retryAfter: '60');
        await tester.tap(expand);
        await harness.settle(tester);
        await decoded(count + 2);
        expect(budget.cooldownRemaining(quota), greaterThan(Duration.zero));
        expect(transport.images, hasLength(count + 2));
        await harness.settle(tester);
        final last = find.descendant(
          of: tags,
          matching: find.text('Artist ${count - 1}', findRichText: true),
        );
        expect(
          find.descendant(of: tags, matching: find.byType(TagChip)),
          findsNWidgets(count + 1),
        );
        final thumbnails = find.descendant(
          of: tags,
          matching: find.byType(Rule34VideoCollectionImage),
        );
        expect(thumbnails, findsNWidgets(count + 1));
        for (final image in thumbnails.evaluate()) {
          expect(image.size, const Size.square(24));
          final clip = image.findAncestorWidgetOfExactType<ClipRRect>()!;
          expect(clip.borderRadius, BorderRadius.circular(12));
        }
        await tester.drag(expand, const Offset(0, -180));
        await harness.settle(tester);
        await tester.ensureVisible(last);
        await harness.settle(tester);
        await tester.pump(const Duration(minutes: 2));
        expect(transport.starts.map((uri) => uri.path), ['/video/18/sample/']);
        final position = tester.getCenter(last);
        expect(last.hitTestable(), findsOneWidget);
        await tester.tap(last);
        final result = find.descendant(
          of: find.byType(SearchPage),
          matching: find.byType(PostGridItem),
        );
        await harness.pumpUntilFound(tester, result);
        expect(tester.widget<PostGridItem>(result).post.id, 52);
        await harness.settle(tester);
        expect(transport.starts.map((uri) => uri.path), [
          '/video/18/sample/',
          '/search/',
        ]);
        expect(transport.starts.last.queryParameters['model_ids'], '$count');
        await tester.binding.handlePopRoute();
        await harness.settle(tester);
        await tester.pump(const Duration(minutes: 2));
        expect(find.byType(SearchPage), findsNothing);
        expect(last.hitTestable(), findsOneWidget);
        expect(tester.getCenter(last), position);
        expect(listener.read().presentation, same(metadata));
        expect(transport.starts, hasLength(2));

        if (count == 4) {
          final category = find.descendant(
            of: tags,
            matching: find.text('Studio', findRichText: true),
          );
          await tester.ensureVisible(category);
          await harness.settle(tester);
          await tester.tap(category);
          await harness.pumpUntilFound(tester, result);
          expect(
            transport.starts.last.queryParameters['category_ids'],
            'all,1',
          );
          expect(
            transport.starts.last.queryParameters,
            isNot(contains('model_ids')),
          );
          await tester.binding.handlePopRoute();
          await harness.settle(tester);
          expect(category.hitTestable(), findsOneWidget);
          expect(listener.read().presentation, same(metadata));
          expect(transport.starts, hasLength(3));
        }
      },
    );
  }
}
