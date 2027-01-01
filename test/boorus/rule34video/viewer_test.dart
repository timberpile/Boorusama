import 'package:boorusama/core/blacklists/providers.dart';
import 'package:boorusama/core/blacklists/session.dart';
import 'package:boorusama/core/posts/post/src/widgets/image_grid_item.dart';
import 'package:boorusama/core/images/booru_image.dart';
import 'package:boorusama/core/widgets/date_tooltip.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:booru_clients/rule34video.dart';
import 'package:boorusama/boorus/rule34video/account/automatic_sign_in.dart';
import 'package:boorusama/boorus/rule34video/account/client_provider.dart';
import 'package:boorusama/boorus/rule34video/account/member_page.dart';
import 'package:boorusama/boorus/rule34video/account/member_avatars.dart';
import 'package:boorusama/boorus/rule34video/account/session.dart';
import 'package:boorusama/boorus/rule34video/account/sign_in.dart';
import 'package:boorusama/boorus/rule34video/account/toolbar.dart';
import 'package:boorusama/boorus/rule34video/rule34video.dart';
import 'package:boorusama/core/posts/details_parts/types.dart';
import 'package:boorusama/boorus/rule34video/client_provider.dart';
import 'package:boorusama/boorus/rule34video/rule34video_builder.dart';
import 'package:boorusama/boorus/rule34video/posts.dart';
import 'package:boorusama/boorus/rule34video/viewer/comments.dart';
import 'package:boorusama/boorus/rule34video/viewer/details.dart';
import 'package:boorusama/boorus/rule34video/viewer/providers.dart';
import 'package:boorusama/boorus/rule34video/viewer/related.dart';
import 'package:boorusama/boorus/rule34video/viewer/widgets.dart';
import 'package:boorusama/core/boorus/booru/types.dart';
import 'package:boorusama/core/boorus/engine/providers.dart';
import 'package:boorusama/core/boorus/engine/types.dart';
import 'package:boorusama/core/bookmarks/src/providers/bookmark_button_state_provider.dart';
import 'package:boorusama/core/http/client/providers.dart';
import 'package:boorusama/core/http/client/coordination.dart';
import 'package:boorusama/core/posts/details/src/widgets/post_details_image_preloader.dart';
import 'package:boorusama/core/posts/details/src/widgets/post_details_scope.dart';
import 'package:boorusama/core/posts/post/types.dart';
import 'package:boorusama/core/comments/providers.dart';
import 'package:boorusama/core/comments/src/widgets/comment_side_sheet_container.dart';
import 'package:boorusama/core/posts/details_parts/src/toolbars/customizable_post_toolbar.dart';
import 'package:boorusama/core/posts/votes/widgets.dart';
import 'package:boorusama/core/comments/types.dart';
import 'package:boorusama/core/comments/widgets.dart';
import 'package:boorusama/core/content/media_access_placeholder.dart';
import 'package:boorusama/core/posts/details/routes.dart'
    show DetailsRouteContext;
import 'package:boorusama/core/posts/details/src/types/viewer_entry.dart';
import 'package:boorusama/core/router.dart';
import 'package:boorusama/core/configs/config/types.dart';
import 'package:boorusama/core/configs/create/providers.dart';
import 'package:boorusama/core/configs/create/create.dart';
import 'package:boorusama/core/configs/manage/providers.dart';
import 'package:boorusama/core/configs/manage/widgets.dart';
import 'package:boorusama/core/content/content_access_provider.dart';
import 'package:boorusama/core/developer_options/providers.dart';
import 'package:boorusama/core/posts/details/src/widgets/post_details_controller.dart';
import 'package:boorusama/core/posts/details/types.dart';
import 'package:boorusama/core/settings/providers.dart';
import 'package:boorusama/core/settings/types.dart';
import 'package:boorusama/core/videos/engines/types.dart';
import 'package:boorusama/core/videos/player/providers.dart';
import 'package:boorusama/core/videos/player/widgets.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:boorusama/core/themes/colors/types.dart';
import 'package:kurumi/kurumi.dart' show KurumiDurations;
import 'package:kurumi/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:oktoast/oktoast.dart';
import 'package:visibility_detector/visibility_detector.dart';

import '../../core/posts/details/progressive_image_test_utils.dart'
    show testApp;

const _item = Rule34VideoItem(
  id: 18,
  detailPath: '/video/18/synthetic/',
  title: 'Fixture video',
);

const _page = '''
<link rel="canonical" href="https://rule34video.com/video/18/synthetic/">
<h1>Fixture video</h1>
<a class="tag_item" href="/tags/example/">example tag</a>
<script>
  var flashvars = {
    video_url: '/get_file/fake/18_360p.mp4/?mark=TEST-NEVER-PERSIST',
    video_url_text: '360p',
    video_alt_url: '/get_file/fake/18_720p.mp4/?mark=TEST-NEVER-PERSIST',
    video_alt_url_text: '720p'
  };
</script>
''';

const _detailsMarkup = '''
<script type="application/ld+json">
{"@type":"VideoObject","uploadDate":"2026-01-01","interactionStatistic":[
  {"interactionType":"https://schema.org/WatchAction","userInteractionCount":530}
]}
</script>
<div class="vp-info">
  <div class="vp-desc"><p>First line.<br>Second line.</p></div>
  <div class="vp-credits"><a href="/members/10/">Fixture uploader</a></div>
  <div class="vp-group" data-cap-noun="characters">
    <span data-item-id="4" data-item-type="tag" data-video-id="18">
      <a href="/tags/fixture-character/">Fixture Character</a>
    </span>
  </div>
</div>
<div class="vp-rating"><span class="vp-score">95%</span></div>
<div id="video_comments_video_comments_items">
  <div data-comment-id="1"><div class="coment-text">An embedded comment.</div></div>
</div>
<section id="custom_list_videos_related_videos" data-display-limit="1">
  <div id="custom_list_videos_related_videos_items">
    <div data-video-card-id="19">
      <a class="th" href="/video/19/related-first/" title="First related clip">
        <span class="time">2:34</span>
      </a>
    </div>
    <div data-video-card-id="20">
      <a class="th" href="/video/20/related-second/" title="Second related clip">
        <span class="time">4:06</span>
      </a>
    </div>
  </div>
</section>
''';

class _Profiles extends BooruConfigNotifier {
  _Profiles(List<BooruConfig> configs) : super(initialConfigs: configs);

  void replace(BooruConfig profile) => state = [profile];

  void setProfiles(List<BooruConfig> profiles) => state = profiles;
}

class _Request {
  _Request(this.options);

  final RequestOptions options;
  Uri get uri => options.uri;
  String? get action => switch (options.data) {
    {'action': final String action} => action,
    _ => null,
  };
  final complete = Completer<ResponseBody>();
  var cancelled = false;

  void respond(
    int status, {
    String markup = _page,
    String contentType = 'text/html',
  }) => complete.complete(
    ResponseBody.fromString(
      markup,
      status,
      headers: {
        Headers.contentTypeHeader: [contentType],
      },
    ),
  );
}

class _Player extends Fake implements BooruPlayer {
  final played = Completer<void>();

  @override
  Future<void> play() async => played.complete();

  @override
  Future<void> dispose() async {}
}

class _Adapter implements HttpClientAdapter {
  final requests = <_Request>[];
  final started = Completer<void>();

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    final request = _Request(options);
    requests.add(request);
    if (!started.isCompleted) started.complete();
    if (cancelFuture != null) {
      unawaited(cancelFuture.then((_) => request.cancelled = true));
    }
    return request.complete.future;
  }

  @override
  void close({bool force = false}) {}
}

class _Harness {
  _Harness({List<Override> overrides = const []}) {
    profiles = _Profiles([config]);
    dio.httpClientAdapter = adapter;
    container = ProviderContainer(
      overrides: [
        booruConfigProvider.overrideWith(() => profiles),
        currentReadOnlyBooruConfigProvider.overrideWithValue(config),
        settingsProvider.overrideWithValue(
          Settings.defaultSettings.copyWith(
            viewer: Settings.defaultSettings.viewer.copyWith(
              postQuality: PostQuality.medium,
            ),
          ),
        ),
        rule34VideoClientProvider.overrideWith(
          (ref, auth) => Rule34VideoClient(dio),
        ),
        rule34VideoViewerPreloadClientProvider.overrideWith(
          (ref, auth) => Rule34VideoClient(dio),
        ),
        ...overrides,
      ],
    );
    addTearDown(dio.close);
    addTearDown(container.dispose);
  }

  final adapter = _Adapter();
  final dio = Dio();
  final config = BooruConfig.fromJson({
    ...BooruConfig.defaultConfig(
      booruType: BooruType.rule34video,
      url: rule34VideoSite.toString(),
      customDownloadFileNameFormat: null,
    ).toJson(),
    'id': '52883565-b1b5-4650-b340-3bd316aa4692',
  });
  late final post = rule34VideoPostFromItem(_item, profileId: config.id);
  late final request = rule34VideoViewerRequest(post, config)!;
  late final _Profiles profiles;
  late final ProviderContainer container;
  late final provider = rule34VideoViewerProvider(request);

  Widget app(Widget child, {bool withToast = false}) {
    final app = testApp(child);
    return UncontrolledProviderScope(
      container: container,
      child: withToast ? OKToast(child: app) : app,
    );
  }

  Widget media({required bool canStart, required bool canRetain}) => app(
    mediaWidget(request: request, canStart: canStart, canRetain: canRetain),
  );

  Widget mediaWidget({
    required Rule34VideoViewerRequest request,
    required bool canStart,
    required bool canRetain,
    bool canPrepare = false,
  }) => Rule34VideoMedia(
    request: request,
    post: post,
    poster: const Text('Fixture poster'),
    canStart: canStart,
    canRetain: canRetain,
    canPrepare: canPrepare,
    aspectRatio: 1.5,
    heroTag: 'fixture',
    onPosition: (_, _) {},
    onPlayerCreated: (_) {},
    onPlayerDisposed: () {},
    onFrameRendered: () {},
    play: () {},
  );
}

class _LoginTransport extends HttpOverrides {
  _LoginTransport({required this.firstStatus});

  final int firstStatus;
  final starts = <String>[];

  @override
  HttpClient createHttpClient(SecurityContext? context) => _LoginClient(this);
}

class _LoginClient extends Fake implements HttpClient {
  _LoginClient(this.transport);

  final _LoginTransport transport;

  @override
  set idleTimeout(Duration value) {}

  @override
  set connectionTimeout(Duration? value) {}

  @override
  void close({bool force = false}) {}

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async {
    final leg = '$method ${url.path}';
    transport.starts.add(leg);
    if (url.origin != rule34VideoSite.origin) throw StateError('Wrong origin');
    return _LoginRequest(
      leg,
      transport.starts.length == 1 ? transport.firstStatus : 200,
    );
  }
}

class _LoginRequest extends Fake implements HttpClientRequest {
  _LoginRequest(this.leg, this.status);

  final String leg;
  final int status;
  @override
  final headers = _LoginHeaders();
  @override
  var followRedirects = false;
  @override
  var maxRedirects = 0;
  @override
  var persistentConnection = false;

  @override
  void abort([Object? exception, StackTrace? stackTrace]) {}

  @override
  Future<void> addStream(Stream<List<int>> stream) => stream.drain<void>();

  @override
  Future<HttpClientResponse> close() async => switch (leg) {
    _ when status != 200 => _LoginResponse('', statusCode: status),
    'GET /login/' => _LoginResponse('''
<form method="post"><input name="username"><input name="pass">
<input name="remember_me_csrf_token" value="fixture"></form>'''),
    'POST /login/' => _LoginResponse(
      'ok',
      cookies: [
        'PHPSESSID=fixture; Path=/',
        '__Host-kt_member_v2=fixture; Secure; Path=/',
      ],
    ),
    'GET /video/18/synthetic/' => _LoginResponse(
      _page +
          _accountMarkup(
            18,
            'synthetic',
            favorite: true,
          ).replaceFirst(RegExp('<link[^>]*>'), ''),
    ),
    'GET /' => _LoginResponse(
      _accountMarkup(18, 'synthetic', favorite: true),
    ),
    _ => throw StateError('Unexpected fixture request'),
  };
}

class _LoginHeaders extends Fake implements HttpHeaders {
  _LoginHeaders([this.cookies = const []]);

  final List<String> cookies;
  // Dio queries the concrete IO headers dynamically.
  String get protocolVersion => '1.1';

  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {}

  @override
  void forEach(void Function(String, List<String>) action) {
    action('content-type', ['text/html']);
    if (cookies.isNotEmpty) action('set-cookie', cookies);
  }
}

class _LoginResponse extends StreamView<List<int>>
    implements HttpClientResponse {
  _LoginResponse(
    String body, {
    List<String> cookies = const [],
    this.statusCode = 200,
  }) : headers = _LoginHeaders(cookies),
       super(_body(body));

  static Stream<List<int>> _body(String body) {
    final controller = StreamController<Uint8List>(
      onCancel: Future<void>.value,
    );
    controller.add(utf8.encode(body));
    unawaited(controller.close());
    return controller.stream;
  }

  @override
  final HttpHeaders headers;
  @override
  final int statusCode;
  @override
  String get reasonPhrase => 'OK';
  @override
  bool get isRedirect => false;
  @override
  List<RedirectInfo> get redirects => const [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  setUp(() {
    final visibility = VisibilityDetectorController.instance;
    final previous = visibility.updateInterval;
    visibility.updateInterval = Duration.zero;
    addTearDown(() => visibility.updateInterval = previous);
  });

  // Index of the queued login leg when the second denial lands, if any.
  for (final (scenario, queuedLeg) in const [
    ('idle', null),
    ('delayed tap', null),
    ('delayed background', null),
    ('queued GET', 0),
    ('queued POST', 1),
    ('queued identity', 2),
    ('cancelled explicit waiter while queued', 0),
    ('tap while queued', 0),
    ('joined status denied', null),
    ('passive budget', null),
    ('passive budget with session', null),
    ('passive budget explicit caller', null),
    ('expired', null),
    ('cooldown', null),
    ('login denied', null),
    ('queued renewal', 0),
  ]) {
    testWidgets('toolbar restoration respects the site pause: $scenario', (
      tester,
    ) async {
      final transport = _LoginTransport(
        firstStatus: switch (scenario) {
          'login denied' || 'joined status denied' => 403,
          'queued renewal' => 401,
          _ => 200,
        },
      );
      final previous = HttpOverrides.current;
      HttpOverrides.global = transport;
      addTearDown(() => HttpOverrides.global = previous);
      final clock = tester.binding.clock;
      final start = clock.now();
      final budget = ApiRequestCoordinator(
        now: clock.now,
        elapsed: () => clock.now().difference(start),
        jitter: () => 0,
      );
      addTearDown(budget.dispose);
      final key = ApiQuotaKey.fromUri(rule34VideoSite);
      final sessions = _ViewerSessionStore();
      final exhausted = scenario.startsWith('passive budget');
      final joinedDenial = scenario == 'joined status denied';
      final delayed = scenario.startsWith('delayed');
      final visibility = VisibilityDetectorController.instance;
      if (delayed) visibility.updateInterval = const Duration(seconds: 5);
      final saved =
          delayed ||
              scenario == 'queued renewal' ||
              joinedDenial ||
              scenario == 'passive budget with session'
          ? _viewerSession()
          : null;
      sessions.session = saved;
      final harness = _Harness(
        overrides: [
          apiRequestCoordinatorProvider.overrideWithValue(budget),
          defaultUserAgentProvider.overrideWithValue('fixture'),
          booruEngineRegistryProvider.overrideWithValue(BooruEngineRegistry()),
          bookmarkButtonStateProvider.overrideWith(
            (_, _) => const BookmarkButtonState(isLoading: false),
          ),
          booruBuilderProvider.overrideWith((_, _) => Rule34VideoBuilder()),
          booruRepoProvider.overrideWith((_, _) => null),
          rule34VideoSessionStoreProvider.overrideWithValue(sessions),
          rule34VideoCredentialStoreProvider.overrideWithValue(
            _ViewerCredentials(),
          ),
        ],
      );
      final id = harness.config.id;
      final status = rule34VideoRecoveryStatusProvider(id);
      final listener = harness.container.listen(harness.provider, (_, _) {});
      addTearDown(listener.close);
      harness.container.read(harness.provider.notifier).activate(Object());
      await tester.pump(Duration.zero);
      harness.adapter.requests.single.respond(200);
      await tester.pump(Duration.zero);
      expect(listener.read().presentation, isNotNull);
      expect(harness.container.read(status), Rule34VideoRecoveryStatus.idle);
      if (exhausted) {
        const passive = ApiRequestContext(
          requestClass: ApiRequestClass.automatic,
        );
        for (
          var i = 0;
          i < ApiQuotaPolicy.forOrigin(key).passiveWindow.capacity;
          i++
        ) {
          (await budget.acquire(key, context: passive)).release();
          await tester.pump(const Duration(seconds: 2));
        }
      } else if (!joinedDenial && !delayed) {
        budget.recordForbidden(key);
        if (queuedLeg == null && scenario != 'login denied') {
          budget.recordForbidden(key);
        }
      }
      if (scenario == 'expired') await tester.pump(const Duration(minutes: 1));
      if (scenario == 'cooldown') budget.recordRateLimit(key, retryAfter: '30');
      final hold = joinedDenial || (queuedLeg == 0 && saved == null)
          ? await budget.acquire(key)
          : null;
      Future<void> mount() => tester.pumpWidget(
        harness.app(
          Builder(
            builder: (context) => Theme(
              data: Theme.of(context).withBoorusamaColors(),
              child: CurrentBooruConfigScope(
                config: harness.config,
                child: PostDetailsScope<Post>(
                  initialIndex: 0,
                  initialThumbnailUrl: null,
                  posts: [harness.post],
                  dislclaimer: null,
                  scrollController: null,
                  child: Rule34VideoViewerAccount(
                    key: UniqueKey(),
                    profile: harness.config,
                    post: harness.post,
                    child: InheritedPost(
                      presentationContext: PostPresentationContext.generic(
                        harness.post,
                      ),
                      child: const CustomScrollView(
                        slivers: [Rule34VideoActionToolbar()],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          withToast: true,
        ),
      );
      await mount();
      await tester.pumpAndSettle();
      final heart = find.widgetWithIcon(IconButton, Symbols.favorite);
      expect(heart.hitTestable(), findsOneWidget);
      expect(MediaQuery.textScalerOf(tester.element(heart)).scale(10), 10);
      const step = Duration(seconds: 2);
      const login = ['GET /login/', 'POST /login/', 'GET /'];
      final video = 'GET ${_item.detailPath}';
      if (delayed) {
        expect(transport.starts, isEmpty);
        if (scenario == 'delayed tap') {
          // The server already has this favorite. Joining the observer must
          // never turn an intended add into a removal.
          await tester.tap(heart);
          await tester.pump(Duration.zero);
        } else {
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.inactive,
          );
          visibility.notifyNow();
          await tester.pump(step);
          expect(transport.starts, isEmpty);
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.resumed,
          );
          await tester.pump();
        }
        visibility.notifyNow();
        await tester.pump(const Duration(seconds: 6));
        await tester.pumpAndSettle();
        expect(transport.starts, [video]);
        expect((tester.widget<IconButton>(heart).icon as Icon).fill, 1);
        await tester.pumpWidget(const SizedBox.shrink());
        visibility.notifyNow();
        return;
      }
      if (joinedDenial) {
        expect(budget.snapshot(key).queued, 1);
        await tester.tap(heart);
        await tester.pump();
        hold!.release();
        for (var i = 0; i < 3; i++) {
          await tester.pump(step);
        }
        expect(transport.starts, [video]);
        dismissAllToast();
        await tester.tap(heart);
        await tester.pump(Duration.zero);
        expect(transport.starts, [video, video]);
        await tester.pumpWidget(const SizedBox.shrink());
        return;
      }
      if (scenario == 'login denied') {
        expect(transport.starts, [login.first]);
        expect(
          harness.container.read(status),
          Rule34VideoRecoveryStatus.failed,
        );
        await tester.pump(const Duration(minutes: 1));
        await mount();
        await tester.pumpAndSettle();
        expect(transport.starts, [login.first]);
        await tester.tap(heart);
        await tester.pump(Duration.zero);
      }
      final beforePause = [
        if (saved != null) video,
        ...login.take(queuedLeg ?? 0),
      ];
      if (queuedLeg != null) {
        if (queuedLeg == 2) await tester.pump(step);
        expect(transport.starts, beforePause);
        expect(budget.snapshot(key).queued, 1);
        expect(
          harness.container.read(status),
          Rule34VideoRecoveryStatus.signingIn,
        );
        if (scenario == 'tap while queued') {
          await tester.tap(heart);
          await tester.pump();
        }
        if (scenario == 'cancelled explicit waiter while queued') {
          final token = CancelToken();
          final pending = harness.container
              .read(rule34VideoSessionProvider(id).notifier)
              .recover(expected: null, token: token);
          token.cancel();
          await tester.pump();
          expect(await pending, isFalse);
        }
        budget.recordForbidden(key);
        hold?.release();
        await tester.pump(step);
      }
      if (exhausted) {
        expect(budget.snapshot(key).waiting[ApiWaitReason.passiveBudget], 1);
        if (scenario == 'passive budget explicit caller') {
          final pending = harness.container
              .read(rule34VideoSessionProvider(id).notifier)
              .recover(expected: null, token: CancelToken());
          await tester.pump(Duration.zero);
          expect(transport.starts, [login.first]);
          await tester.pump(step);
          await tester.pump(step);
          expect(await pending, isTrue);
          expect(transport.starts, login);
          await tester.pumpWidget(const SizedBox.shrink());
          return;
        }
        await tester.tap(heart);
        await tester.pump(Duration.zero);
        expect(transport.starts, [saved == null ? login.first : video]);
      } else if (scenario != 'expired' &&
          scenario != 'login denied' &&
          scenario != 'tap while queued') {
        expect(transport.starts, beforePause);
        expect(budget.snapshot(key).queued, 0);
        expect(sessions.session, same(saved));
        expect(harness.container.read(status), Rule34VideoRecoveryStatus.idle);
        expect(
          harness.container.read(rule34VideoSessionExpiredProvider(id)),
          isFalse,
        );
        if (queuedLeg != null) {
          await tester.pump(const Duration(minutes: 1));
          expect(transport.starts, beforePause);
          await tester.pumpWidget(const SizedBox.shrink());
          return;
        }
        await tester.tap(heart);
        await tester.pump(Duration.zero);
      }
      for (var i = 0; i < 4; i++) {
        await tester.pump(step);
      }
      if (scenario != 'cooldown') {
        expect(transport.starts, [
          if (scenario == 'login denied') login.first,
          if (saved == null) ...login,
          video,
        ]);
        expect(sessions.session?.accountId, '10');
        expect((tester.widget<IconButton>(heart).icon as Icon).fill, 1);
      } else {
        expect(transport.starts, isEmpty);
        expect(harness.container.read(status), Rule34VideoRecoveryStatus.idle);
      }
      dismissAllToast();
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
  testWidgets('the viewer prepares only the neighbor in the drag direction', (
    tester,
  ) async {
    final harness = _Harness(
      overrides: [
        contentEffectiveBlacklistProvider.overrideWith(
          (_, _) => const AsyncData(<String>{}),
        ),
        booruRepoProvider.overrideWith((_, _) => null),
        dioForWidgetProvider.overrideWith((_, _) => Dio()),
        automaticMediaLoadingEnabledProvider.overrideWithValue(true),
      ],
    );
    final posts = [
      for (final id in [17, 18, 19])
        rule34VideoPostFromItem(
          Rule34VideoItem(
            id: id,
            detailPath: '/video/$id/synthetic/',
            title: 'Video $id',
          ),
          profileId: harness.config.id,
        ),
    ];
    late BuildContext viewerContext;
    await tester.pumpWidget(
      harness.app(
        PostDetailsScope<Post>(
          initialIndex: 1,
          initialThumbnailUrl: null,
          posts: posts,
          dislclaimer: null,
          scrollController: null,
          child: Builder(
            builder: (context) {
              viewerContext = context;
              return MixedPostDetailsImagePreloader(
                posts: posts,
                child: const SizedBox.shrink(),
              );
            },
          ),
        ),
      ),
    );
    final details = PostDetails.of<Post>(viewerContext).controller;
    final pager = PostDetailsPageViewScope.of(viewerContext);
    details.currentSettledPage.value = 1;
    await tester.pump(Duration.zero);
    await tester.pump(Duration.zero);
    expect(harness.adapter.requests, isEmpty);
    expect(find.byType(BooruVideo), findsNothing);

    pager.precisePage.value = 1.2;
    await tester.pump(Duration.zero);
    await tester.pump(Duration.zero);
    expect(harness.adapter.requests.single.uri.path, '/video/19/synthetic/');
    pager.precisePage.value = .8;
    await tester.pump(Duration.zero);
    await tester.pump(Duration.zero);
    expect(harness.adapter.requests, hasLength(2));
    expect(harness.adapter.requests.first.cancelled, isTrue);
    expect(harness.adapter.requests.last.uri.path, '/video/17/synthetic/');
    final request = rule34VideoViewerRequest(posts.first, harness.config)!;
    final provider = rule34VideoViewerProvider(request);
    final state = harness.container.listen(provider, (_, _) {});
    addTearDown(state.close);
    harness.container.read(provider.notifier).activate(Object());
    harness.adapter.requests.last.respond(
      200,
      markup: _page.replaceAll('/18/', '/17/'),
    );
    await tester.pump(Duration.zero);
    expect(harness.adapter.requests, hasLength(2));
    expect(state.read().presentation?.item.id, 17);
    expect(state.read().variant, isNotNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('saved sign-in survives a swipe and dialog before account read', (
    tester,
  ) async {
    final sessionReply = Completer<Rule34VideoSession?>();
    final attempts = <CancelToken>[];
    final account = _Adapter();
    final dio = Dio()..httpClientAdapter = account;
    addTearDown(dio.close);
    final harness = _Harness(
      overrides: [
        booruEngineRegistryProvider.overrideWithValue(BooruEngineRegistry()),
        bookmarkButtonStateProvider.overrideWith(
          (_, _) => const BookmarkButtonState(isLoading: false),
        ),
        booruBuilderProvider.overrideWith((_, _) => Rule34VideoBuilder()),
        booruRepoProvider.overrideWith((_, _) => null),
        rule34VideoSessionStoreProvider.overrideWithValue(
          _ViewerSessionStore(),
        ),
        rule34VideoCredentialStoreProvider.overrideWithValue(
          _ViewerCredentials(),
        ),
        rule34VideoAccountClientProvider.overrideWith(
          (_, _) => Rule34VideoAccountClient(dio, expectedAccountId: '10'),
        ),
        rule34VideoAutomaticSignInProvider.overrideWithValue(
          (_, token, _, owner) {
            expect(owner, '10');
            attempts.add(token);
            return sessionReply.future;
          },
        ),
      ],
    );
    final selected = ValueNotifier<Post>(harness.post);
    addTearDown(selected.dispose);
    final neighbor = rule34VideoPostFromItem(
      const Rule34VideoItem(
        id: 19,
        detailPath: '/video/19/next/',
        title: 'Next fixture',
      ),
      profileId: harness.config.id,
    );
    await tester.pumpWidget(
      harness.app(
        Builder(
          builder: (context) => Theme(
            data: Theme.of(context).withBoorusamaColors(),
            child: CurrentBooruConfigScope(
              config: harness.config,
              child: PostDetailsScope<Post>(
                initialIndex: 0,
                initialThumbnailUrl: null,
                posts: [harness.post, neighbor],
                dislclaimer: null,
                scrollController: null,
                child: ValueListenableBuilder(
                  valueListenable: selected,
                  builder: (_, post, _) => Rule34VideoViewerAccount(
                    profile: harness.config,
                    post: post,
                    child: InheritedPost(
                      presentationContext: PostPresentationContext.generic(
                        post,
                      ),
                      child: const CustomScrollView(
                        slivers: [Rule34VideoActionToolbar()],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        withToast: true,
      ),
    );
    await tester.pumpAndSettle();
    expect(attempts, hasLength(1));
    expect(account.requests, isEmpty);

    selected.value = neighbor;
    await tester.pump();
    final context = tester.element(find.byType(Rule34VideoActionToolbar));
    final dialog = showDialog<void>(
      context: context,
      builder: (_) => const AlertDialog(content: Text('Viewer menu')),
    );
    await tester.pumpAndSettle();
    expect(attempts.single.isCancelled, isFalse);
    final session = Rule34VideoSession(
      accountId: '10',
      cookies: Rule34VideoSessionCookies(
        member: 'fixture-member',
        phpSession: 'fixture-session',
        csrfToken: 'fixture-csrf',
      ),
    );
    sessionReply.complete(session);
    await tester.pump();
    expect(account.requests, isEmpty);
    Navigator.of(context).pop();
    await tester.pumpAndSettle();
    await dialog;
    expect(attempts, hasLength(1));
    expect(account.requests.single.uri.path, '/video/19/next/');
    account.requests.single.respond(
      200,
      markup: '''
<link rel="canonical" href="https://rule34video.com/video/19/next/">
<div class="hd-acct"><a class="hd-acct__who" href="/members/10/">Fixture member</a></div>
<div class="vp-actions">
  <a class="button_fav" data-video-id="19" data-fav-type="0" href="#add_to_fav">Add</a>
  <div class="hidden"><a class="delete button_fav" data-video-id="19" data-fav-type="0" href="#delete">Delete</a></div>
  <a class="button_rate rate-like" data-video-id="19" data-vote="5">Like</a>
  <a class="button_rate rate-dislike" data-video-id="19" data-vote="0">Dislike</a>
</div>
''',
    );
    await tester.pumpAndSettle();
    expect(
      harness.container
          .read(rule34VideoSessionProvider(harness.config.id))
          .requireValue
          ?.accountId,
      '10',
    );
    expect(account.requests, hasLength(1));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'the two toolbars keep controls and pending favorites across selection',
    (
      tester,
    ) async {
      final registered = createRule34video().createBuilder();
      final ui = registered.postDetailsUIBuilder;
      final sessionReply = Completer<Rule34VideoSession?>();
      final account = _Adapter();
      final dio = Dio()..httpClientAdapter = account;
      addTearDown(dio.close);
      final harness = _Harness(
        overrides: [
          booruEngineRegistryProvider.overrideWithValue(BooruEngineRegistry()),
          bookmarkButtonStateProvider.overrideWith(
            (_, _) => const BookmarkButtonState(isLoading: false),
          ),
          booruBuilderProvider.overrideWith((_, _) => registered),
          booruRepoProvider.overrideWith((_, _) => null),
          rule34VideoSessionStoreProvider.overrideWithValue(
            _ViewerSessionStore(),
          ),
          rule34VideoCredentialStoreProvider.overrideWithValue(
            _ViewerCredentials(),
          ),
          rule34VideoAccountClientProvider.overrideWith(
            (_, _) => Rule34VideoAccountClient(dio, expectedAccountId: '10'),
          ),
          rule34VideoAutomaticSignInProvider.overrideWithValue(
            (_, _, _, _) => sessionReply.future,
          ),
        ],
      );
      final selected = ValueNotifier<Post>(harness.post);
      addTearDown(selected.dispose);
      final neighbor = rule34VideoPostFromItem(
        const Rule34VideoItem(
          id: 19,
          detailPath: '/video/19/next/',
          title: 'Next fixture',
        ),
        profileId: harness.config.id,
      );
      await tester.pumpWidget(
        harness.app(
          Builder(
            builder: (context) => Theme(
              data: Theme.of(context).withBoorusamaColors(),
              child: CurrentBooruConfigScope(
                config: harness.config,
                child: PostDetailsScope<Post>(
                  initialIndex: 0,
                  initialThumbnailUrl: null,
                  posts: [harness.post, neighbor],
                  dislclaimer: null,
                  scrollController: null,
                  child: ValueListenableBuilder(
                    valueListenable: selected,
                    builder: (_, post, _) => Rule34VideoViewerAccount(
                      profile: harness.config,
                      post: post,
                      child: InheritedPost(
                        presentationContext: PostPresentationContext.generic(
                          post,
                        ),
                        child: Column(
                          children: [
                            for (final parts in [ui.preview, ui.full])
                              Expanded(
                                child: CustomScrollView(
                                  slivers: [
                                    Builder(
                                      builder: parts[DetailsPart.toolbar]!,
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          withToast: true,
        ),
      );
      await tester.pumpAndSettle();
      final heart = find.widgetWithIcon(IconButton, Symbols.favorite);
      final voteControl = find.byType(VotePostButton);
      void expectVoteEnabled(bool enabled) {
        expect(voteControl, findsNWidgets(2));
        for (final button in tester.widgetList<VotePostButton>(voteControl)) {
          expect(button.tapAction != null, enabled);
          expect(button.holdAction != null, enabled);
        }
      }

      void expectControls({required bool favorite}) {
        expect(heart, findsNWidgets(2));
        expect(voteControl, findsNWidgets(2));
        for (final button in tester.widgetList<IconButton>(heart)) {
          expect(button.onPressed, isNotNull);
          expect((button.icon as Icon).fill ?? 0, favorite ? 1 : 0);
        }
      }

      expectControls(favorite: false);
      expectVoteEnabled(true);
      await tester.tap(heart.first);
      await tester.pump();
      expectControls(favorite: true);
      selected.value = neighbor;
      await tester.pump();
      expectControls(favorite: false);

      sessionReply.complete(_viewerSession());
      await tester.pumpAndSettle();
      expect(
        account.requests.map((r) => r.uri.path),
        unorderedEquals([
          '/video/18/synthetic/',
          '/video/19/next/',
        ]),
      );
      expectControls(favorite: false);
      final firstRead = account.requests.singleWhere(
        (r) => r.uri.path == '/video/18/synthetic/',
      );
      final nextRead = account.requests.singleWhere(
        (r) => r.uri.path == '/video/19/next/',
      );
      firstRead.respond(
        200,
        markup: _accountMarkup(18, 'synthetic', favorite: false),
      );
      nextRead.respond(
        200,
        markup: _accountMarkup(
          19,
          'next',
          favorite: false,
        ).replaceAll('button_rate rate-', 'button_rate disabled rate-'),
      );
      await tester.pumpAndSettle();
      expectVoteEnabled(false);
      final toolbars = find.byType(CustomizablePostToolbar);
      expect(toolbars, findsNWidgets(2));
      for (final element in toolbars.evaluate()) {
        final toolbar = element.widget as CustomizablePostToolbar;
        final menuButtons = toolbar.buttons
            .whereType<ViewerToolbarButtonData>()
            .singleWhere((button) => button.action == ViewerToolbarAction.vote)
            .overflowEntries;
        expect(menuButtons, hasLength(2));
        for (final button in menuButtons) {
          expect(button.onTap, isNull);
        }
      }
      await tester.tap(voteControl.first);
      await tester.pump();
      expect(account.requests, hasLength(3));

      void allowPlaylistWrite() {
        expect(account.requests.last.uri.path, rule34VideoPlaylistSecurityPath);
        account.requests.last.respond(
          200,
          contentType: 'application/json',
          markup: '{"status":"success","csrf_token":"0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"}',
        );
      }

      void acknowledge(_Request request) {
        request.respond(
          200,
          contentType: 'application/json',
          markup: '{"status":"success"}',
        );
      }

      allowPlaylistWrite();
      await tester.pumpAndSettle();
      final add = account.requests.last;
      expect(add.action, 'add_to_favourites');
      expect(add.uri.path, '/video/18/synthetic/');
      acknowledge(add);
      await tester.pumpAndSettle();
      expectControls(favorite: false);

      selected.value = harness.post;
      await tester.pumpAndSettle();
      expectControls(favorite: true);
      account.requests.last.respond(
        200,
        markup: _accountMarkup(18, 'synthetic', favorite: true),
      );
      await tester.pumpAndSettle();
      await tester.tap(heart.first);
      await tester.pumpAndSettle();
      expectControls(favorite: false);
      allowPlaylistWrite();
      await tester.pumpAndSettle();
      final remove = account.requests.last;
      expect(remove.action, 'delete_from_favourites');
      await tester.tap(heart.last);
      await tester.pumpAndSettle();
      expectControls(favorite: true);
      expect(account.requests.last, same(remove));

      await tester.tap(voteControl.first);
      await tester.pumpAndSettle();
      final vote = account.requests.last;
      expect(vote.action, 'rate');
      expect(vote.uri.path, '/video/18/synthetic/');
      acknowledge(vote);
      acknowledge(remove);
      await tester.pumpAndSettle();
      expectControls(favorite: true);
      expectVoteEnabled(false);
      allowPlaylistWrite();
      await tester.pumpAndSettle();
      final latest = account.requests.last;
      expect(latest.action, 'add_to_favourites');
      latest.respond(
        200,
        contentType: 'application/json',
        markup: '{"status":"failure"}',
      );
      await tester.pumpAndSettle();
      expectControls(favorite: false);
      expect(
        find.textContaining('The site declined this action'),
        findsOneWidget,
      );
      await tester.pump(KurumiDurations.longToast);
      await tester.pumpAndSettle();
      await tester.tap(heart.first);
      await tester.pumpAndSettle();
      allowPlaylistWrite();
      await tester.pumpAndSettle();
      final revoked = account.requests.last;
      expect(revoked.action, 'add_to_favourites');
      await harness.container
          .read(rule34VideoSessionProvider(harness.config.id).notifier)
          .clear(forgetCredentials: true);
      await tester.pumpAndSettle();
      expect(revoked.cancelled, isTrue);
      expect(heart, findsNothing);
      expect(voteControl, findsNothing);
      acknowledge(revoked);
      await tester.pumpAndSettle();
      expect(heart, findsNothing);
      dismissAllToast();
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  for (final (code, label) in const [
    (200, 'Signed in'),
    (401, 'Session expired'),
    (503, 'Couldn’t verify session'),
  ]) {
    testWidgets(
      'profile verifies persisted session and can sign in again after $code',
      (tester) async {
        final saved = _viewerSession();
        final sessions = _ViewerSessionStore()..session = saved;
        final transport = _Adapter();
        final dio = Dio()..httpClientAdapter = transport;
        addTearDown(dio.close);
        final renewed = Completer<Rule34VideoSession?>();
        var attempts = 0;
        final harness = _Harness(
          overrides: [
            rule34VideoSessionStoreProvider.overrideWithValue(sessions),
            rule34VideoCredentialStoreProvider.overrideWithValue(
              _ViewerCredentials(),
            ),
            rule34VideoAccountClientProvider.overrideWith(
              (_, _) => Rule34VideoAccountClient(dio, expectedAccountId: '10'),
            ),
            rule34VideoAutomaticSignInProvider.overrideWithValue((
              credentials,
              _,
              current,
              expected,
            ) {
              expect(credentials.username, 'fixture-account');
              expect(expected, '10');
              expect(current(), isTrue);
              attempts++;
              return renewed.future;
            }),
          ],
        );
        await harness.container.read(
          rule34VideoSessionProvider(harness.config.id).future,
        );
        await tester.pumpWidget(
          harness.app(
            ProviderScope(
              overrides: [
                editBooruConfigIdProvider.overrideWithValue(
                  EditBooruConfigId.fromConfig(harness.config),
                ),
              ],
              child: const Rule34VideoAuthView(),
            ),
          ),
        );
        await tester.pump();
        expect(find.text('Checking session…'), findsOneWidget);
        for (var frame = 0; frame < 10 && transport.requests.isEmpty; frame++) {
          await tester.pump(Duration.zero);
        }
        expect(transport.requests, hasLength(1));
        expect(transport.requests.single.uri, rule34VideoSite);
        transport.requests.single.respond(
          code,
          markup: _accountMarkup(42, 'fixture', favorite: false),
        );
        await tester.pumpAndSettle();
        expect(find.text(label), findsOneWidget);
        expect(attempts, 0);
        await tester.tap(find.text('Sign in again'));
        await tester.pump();
        expect(find.text('Signing in…'), findsOneWidget);
        for (var frame = 0; frame < 10 && attempts == 0; frame++) {
          await tester.pump(Duration.zero);
        }
        expect(attempts, 1);
        renewed.complete(_viewerSession());
        await tester.pumpAndSettle();
        expect(find.text('Signed in'), findsOneWidget);
        expect(transport.requests, hasLength(1));
        expect(sessions.session, same(saved));
      },
    );
  }

  testWidgets('credential sign-in is the only form and has vertical gaps', (
    tester,
  ) async {
    final sessions = _ViewerSessionStore()..session = _viewerSession();
    final harness = _Harness(
      overrides: [
        rule34VideoSessionStoreProvider.overrideWithValue(sessions),
        rule34VideoCredentialStoreProvider.overrideWithValue(
          _ViewerCredentials(configured: false),
        ),
      ],
    );
    await harness.container.read(
      rule34VideoSessionProvider(harness.config.id).future,
    );
    await tester.pumpWidget(
      harness.app(
        ProviderScope(
          overrides: [
            editBooruConfigIdProvider.overrideWithValue(
              EditBooruConfigId.fromConfig(harness.config),
            ),
          ],
          child: const Rule34VideoAuthView(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Automatic Sign-In'), findsNothing);
    expect(find.text('Sign out'), findsNothing);
    await tester.tap(find.text('Sign in'));
    await tester.pumpAndSettle();
    final fields = find.byType(TextField);
    expect(fields, findsNWidgets(2));
    expect(
      tester.getTopLeft(fields.last).dy - tester.getBottomLeft(fields.first).dy,
      12,
    );
    final description = find.text(
      'Boorusama saves your credentials securely on this device to renew your session.',
    );
    expect(
      tester.getTopLeft(fields.first).dy - tester.getBottomLeft(description).dy,
      12,
    );
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
  });

  testWidgets('bound detail-only blacklist blocks presentation and playback', (
    tester,
  ) async {
    final harness = _Harness(
      overrides: [
        contentEffectiveBlacklistProvider.overrideWith(
          (ref, id) => const AsyncData({'denied'}),
        ),
      ],
    );
    final access = harness.container.read(
      contentProfileAccessProvider(harness.config.id),
    )!;
    final request = rule34VideoViewerRequest(
      harness.post,
      harness.config,
      access: access.key,
    )!;
    final provider = rule34VideoViewerProvider(request);
    final subscription = harness.container.listen(provider, (_, _) {});
    addTearDown(subscription.close);
    expect(
      harness.container
          .read(
            contentPostVisibilityProvider(
              (access: access.key, post: harness.post),
            ),
          )
          .requireValue,
      isTrue,
    );
    harness.container.read(provider.notifier).activate(Object());
    await tester.pump(Duration.zero);
    harness.adapter.requests.single.respond(
      200,
      markup: _page.replaceFirst('example tag', 'denied'),
    );
    await tester.pump(Duration.zero);
    expect(
      subscription.read().failure,
      Rule34VideoViewerFailure.contentBlocked,
    );
    expect(subscription.read().blacklisted, isTrue);
    expect(subscription.read().presentation, isNull);
    expect(subscription.read().variant, isNull);
  });

  testWidgets(
    'an incoming occurrence prepares details and promotes the same in-flight read',
    (tester) async {
      final harness = _Harness();
      Widget media({required bool selected}) => harness.app(
        harness.mediaWidget(
          request: harness.request,
          canStart: selected,
          canRetain: selected,
          canPrepare: !selected,
        ),
      );
      await tester.pumpWidget(media(selected: false));
      await tester.pump(Duration.zero);
      expect(harness.adapter.requests, hasLength(1));
      expect(find.byType(BooruVideo), findsNothing);
      // Observe promotion directly so the fixture does not initialize an
      // actual media engine or request the signed video.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(Duration.zero);
      final promoted = _Harness();
      final subscription = promoted.container.listen(
        promoted.provider,
        (_, _) {},
      );
      addTearDown(subscription.close);
      final owner = Object();
      final controller = promoted.container.read(promoted.provider.notifier);
      controller.activate(owner, playback: false);
      await tester.pump(Duration.zero);
      controller.activate(owner);
      promoted.adapter.requests.single.respond(200);
      await tester.pump(Duration.zero);
      expect(promoted.adapter.requests, hasLength(1));
      expect(subscription.read().variant, isNotNull);
    },
  );

  testWidgets(
    'an unbound viewer hides its poster for Hide Explicit and restores it when allowed',
    (
      tester,
    ) async {
      final harness = _Harness();
      final hidden = _hideExplicit(harness.config);
      await tester.pumpWidget(harness.media(canStart: true, canRetain: true));
      await tester.pump(Duration.zero);
      expect(find.text('Fixture poster'), findsOneWidget);
      harness.profiles.replace(hidden);
      await tester.pump(Duration.zero);
      await tester.pump(Duration.zero);
      expect(harness.adapter.requests.single.cancelled, isTrue);
      expect(
        tester
            .widget<MediaAccessPlaceholder>(find.byType(MediaAccessPlaceholder))
            .blacklisted,
        isFalse,
      );
      expect(find.text('Fixture poster'), findsNothing);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(harness.media(canStart: true, canRetain: true));
      await tester.pump(Duration.zero);
      expect(find.text('Fixture poster'), findsNothing);
      expect(harness.adapter.requests, hasLength(1));
      harness.profiles.replace(harness.config);
      await tester.pump(Duration.zero);
      await tester.pump(Duration.zero);
      expect(find.text('Fixture poster'), findsOneWidget);
      expect(harness.adapter.requests, hasLength(2));
    },
  );

  testWidgets(
    'the existing video stream accepts a seek after a rebuild and rejects it after a swipe',
    (
      tester,
    ) async {
      final mediaDio = Dio();
      addTearDown(mediaDio.close);
      var seeks = 0;
      mediaDio.httpClientAdapter = _MediaAdapter((options) {
        expect(options.headers[HttpHeaders.rangeHeader], 'bytes=1-2');
        seeks++;
        return ResponseBody.fromBytes(
          [2, 3],
          206,
          headers: {
            HttpHeaders.contentRangeHeader: ['bytes 1-2/3'],
            HttpHeaders.contentLengthHeader: ['2'],
          },
        );
      });
      final harness = _Harness(
        overrides: [
          rule34VideoMediaDioProvider.overrideWith((_, _) => mediaDio),
        ],
      );
      await tester.pumpWidget(harness.media(canStart: true, canRetain: true));
      await tester.pump(Duration.zero);
      harness.adapter.requests.single.respond(200);
      await tester.pump(Duration.zero);
      await tester.pump(Duration.zero);
      final loader = tester
          .widget<BooruVideo>(find.byType(BooruVideo))
          .sourceLoader!;
      final media = (await tester.runAsync(() => loader(CancelToken())))!;
      addTearDown(() => media.release?.call());
      final url = (media.source as GuardedStreamingVideoSource).playbackUrl;
      Future<int> seek() => HttpOverrides.runWithHttpOverrides(() async {
        final client = HttpClient();
        try {
          final request = await client.getUrl(Uri.parse(url));
          request.headers.set(HttpHeaders.rangeHeader, 'bytes=1-2');
          final response = await request.close();
          await response.drain<void>();
          return response.statusCode;
        } finally {
          client.close(force: true);
        }
      }, _RealHttpOverrides());

      await tester.pumpWidget(harness.media(canStart: true, canRetain: true));
      expect(await tester.runAsync(seek), HttpStatus.partialContent);
      expect(seeks, 1);
      expect(harness.adapter.requests, hasLength(1));

      await tester.pumpWidget(harness.media(canStart: false, canRetain: false));
      expect(await tester.runAsync(seek), HttpStatus.forbidden);
      expect(seeks, 1);
    },
  );

  testWidgets('an allowed filter edit restarts a cancelled active detail', (
    tester,
  ) async {
    final harness = _Harness();
    await tester.pumpWidget(harness.media(canStart: true, canRetain: true));
    await tester.pump(Duration.zero);
    final edited = BooruConfig.fromJson({
      ...harness.config.toJson(),
      'ratingFilter': BooruConfigRatingFilter.custom.index,
    });
    harness.profiles.replace(edited);
    await tester.pump(Duration.zero);
    await tester.pump(Duration.zero);
    expect(harness.adapter.requests, hasLength(2));
    expect(harness.adapter.requests.first.cancelled, isTrue);
  });

  test('refresh consumes the embedded Comments batch only once', () async {
    final harness = _Harness();
    final repository = Rule34VideoCommentRepository(
      Rule34VideoClient(harness.dio),
      embedded: const Rule34VideoComments(
        items: [Rule34VideoComment(id: 1, body: 'seed')],
      ),
    );
    const key = InitialCommentPageKey();
    expect(
      (await repository.getCommentPage(18, pageKey: key)).items.single.body,
      'seed',
    );
    final refreshed = repository.getCommentPage(18, pageKey: key);
    await harness.adapter.started.future;
    harness.adapter.requests.single.respond(
      200,
      markup: _page + _detailsMarkup,
    );
    expect((await refreshed).items.single.body, isNot('seed'));
  });

  test('quality caps choose known heights before site fallbacks', () {
    Rule34VideoDetail detail(List<int?> heights, {int? fallback}) {
      final variants = [
        for (final (index, height) in heights.indexed)
          Rule34VideoVariant(
            label: '$index',
            url: Uri(path: '/$index'),
            height: height,
          ),
      ];
      return Rule34VideoDetail(
        item: _item,
        tags: const {},
        playback: variants,
        defaultPlayback: fallback == null ? null : variants[fallback],
        downloads: const [],
      );
    }

    final ranked = detail([720, null, 1440, 360, 480, 1080], fallback: 1);
    expect(rule34VideoInitialQuality(ranked, PostQuality.medium), 4);
    expect(rule34VideoInitialQuality(ranked, PostQuality.high), 0);
    expect(rule34VideoInitialQuality(ranked, PostQuality.original), 2);
    expect(
      rule34VideoInitialQuality(detail([1080, 720, null]), PostQuality.medium),
      1,
    );
    expect(
      rule34VideoInitialQuality(
        detail([null, null], fallback: 1),
        PostQuality.high,
      ),
      1,
    );
    expect(
      rule34VideoInitialQuality(detail([null, null]), PostQuality.original),
      0,
    );
    expect(rule34VideoInitialQuality(detail([]), PostQuality.original), isNull);
  });

  testWidgets(
    'identical auth does not merge bound viewer quality preferences',
    (tester) async {
      final harness = _Harness();
      ViewerConfigs viewer(PostQuality quality) => ViewerConfigs(
        settings: Settings.defaultSettings.viewer.copyWith(
          postQuality: quality,
        ),
        enable: true,
      );
      final medium = harness.config.copyWith(
        viewerConfigs: () => viewer(PostQuality.medium),
      );
      final original = BooruConfig.fromJson({
        ...harness.config.toJson(),
        'id': 'bf14edfa-886c-4be2-b64f-743a82d05771',
      }).copyWith(viewerConfigs: () => viewer(PostQuality.original));
      expect(medium.auth, original.auth);
      harness.container.read(booruConfigProvider);
      harness.profiles.setProfiles([medium, original]);

      for (final (config, height) in [(medium, 360), (original, 720)]) {
        final provider = rule34VideoViewerProvider(
          rule34VideoViewerRequest(harness.post, config)!,
        );
        final listener = harness.container.listen(provider, (_, _) {});
        final owner = Object();
        final controller = harness.container.read(provider.notifier);
        controller.activate(owner);
        await tester.pump(Duration.zero);
        harness.adapter.requests.last.respond(200);
        await tester.pump(Duration.zero);
        expect(listener.read().variant?.height, height);
        controller.release(owner);
        listener.close();
        await tester.pump(Duration.zero);
      }
    },
  );

  for (final scenario in [
    'queued logout',
    'prepared logout',
    'active removal',
    '403',
    '429',
  ]) {
    testWidgets('signed viewer reader scope: $scenario', (tester) async {
      final status = int.tryParse(scenario) ?? 200;
      final transport = _LoginTransport(firstStatus: status);
      final previous = HttpOverrides.current;
      HttpOverrides.global = transport;
      addTearDown(() => HttpOverrides.global = previous);
      final clock = tester.binding.clock;
      final start = clock.now();
      final budget = ApiRequestCoordinator(
        now: clock.now,
        elapsed: () => clock.now().difference(start),
        jitter: () => 0,
      );
      addTearDown(budget.dispose);
      final session = _viewerSession();
      final h = _Harness(
        overrides: [
          defaultUserAgentProvider.overrideWithValue('fixture'),
          apiRequestCoordinatorProvider.overrideWithValue(budget),
          rule34VideoSessionStoreProvider.overrideWithValue(
            _ViewerSessionStore()..session = session,
          ),
          rule34VideoCredentialStoreProvider.overrideWithValue(
            _ViewerCredentials(),
          ),
        ],
      );
      final cache = Rule34VideoViewerCache();
      addTearDown(cache.close);
      final request = rule34VideoViewerRequest(
        h.post,
        h.config,
        viewer: cache,
      )!;
      final provider = rule34VideoViewerProvider(request);
      final listener = h.container.listen(provider, (_, _) {});
      addTearDown(listener.close);
      final controller = h.container.read(provider.notifier);
      final key = ApiQuotaKey.fromUri(rule34VideoSite);
      final hold = scenario == 'queued logout'
          ? await budget.acquire(key)
          : null;
      final owner = Object();
      controller.prepare(owner);
      await tester.pump(Duration.zero);
      if (hold != null) {
        expect(budget.snapshot(key).queued, 1);
      } else {
        expect(transport.starts, ['GET /video/18/synthetic/']);
        if (status != 200) {
          expect(
            listener.read().failure,
            status == 403
                ? Rule34VideoViewerFailure.accessDenied
                : Rule34VideoViewerFailure.rateLimited,
          );
          controller.stopPreparing(owner);
          await tester.pump(const Duration(minutes: 2));
          await tester.pump(Duration.zero);
          controller.prepare(owner);
          controller.prepare(Object());
          await tester.pump(const Duration(minutes: 2));
          controller.activate(owner);
          await tester.pump(const Duration(minutes: 2));
          expect(transport.starts, hasLength(1));
          expect(h.adapter.requests, isEmpty);
          return;
        }
        expect(controller.statusFor(session.generation)?.favorite, isTrue);
        expect(controller.statusFor(Object()), isNull);
        expect(cache.read(request, h.config.search.filter), isNull);
      }
      if (scenario == 'active removal') {
        controller.activate(owner);
        expect(listener.read().variant, isNotNull);
        h.profiles.setProfiles([]);
      } else {
        unawaited(
          h.container
              .read(rule34VideoSessionProvider(h.config.id).notifier)
              .clear(expected: session),
        );
      }
      await tester.pump(Duration.zero);
      hold?.release();
      await tester.pump(const Duration(seconds: 4));
      expect(controller.ownsPlayback(owner), isFalse);
      expect(controller.statusFor(session.generation), isNull);
      expect(listener.read().variant, isNull);
      expect(listener.read().presentation, isNull);
      expect(transport.starts, hasLength(hold == null ? 1 : 0));
      expect(h.adapter.requests, isEmpty);
    });
  }

  testWidgets('reader change during resolution prevents later reuse', (
    tester,
  ) async {
    final harness = _Harness(
      overrides: [
        rule34VideoSessionStoreProvider.overrideWithValue(
          _ViewerSessionStore(),
        ),
        rule34VideoCredentialStoreProvider.overrideWithValue(
          _ViewerCredentials(configured: false),
        ),
      ],
    );
    final cache = Rule34VideoViewerCache();
    addTearDown(cache.close);
    final provider = rule34VideoViewerProvider(
      rule34VideoViewerRequest(harness.post, harness.config, viewer: cache)!,
    );
    final listener = harness.container.listen(provider, (_, _) {});
    addTearDown(listener.close);
    final controller = harness.container.read(provider.notifier);
    final owner = Object();
    controller.activate(owner);
    await tester.pump(Duration.zero);
    harness.container
        .read(rule34VideoReaderRevisionProvider(harness.config.id).notifier)
        .state++;
    harness.adapter.requests.single.respond(200);
    await tester.pump(Duration.zero);
    controller.release(owner, covered: true);
    controller.activate(owner);
    await tester.pump(Duration.zero);
    expect(harness.adapter.requests, hasLength(2));
    harness.adapter.requests.last.respond(200);
    await tester.pump(Duration.zero);
    expect(listener.read().variant, isNotNull);
  });

  testWidgets('a fresh covered source preserves the chosen rendition', (
    tester,
  ) async {
    final harness = _Harness(
      overrides: [
        rule34VideoSessionStoreProvider.overrideWithValue(
          _ViewerSessionStore(),
        ),
        rule34VideoCredentialStoreProvider.overrideWithValue(
          _ViewerCredentials(configured: false),
        ),
      ],
    );
    final cache = Rule34VideoViewerCache();
    addTearDown(cache.close);
    final provider = rule34VideoViewerProvider(
      rule34VideoViewerRequest(harness.post, harness.config, viewer: cache)!,
    );
    final listener = harness.container.listen(provider, (_, _) {});
    addTearDown(listener.close);
    final controller = harness.container.read(provider.notifier);
    final owner = Object();
    controller.activate(owner);
    await tester.pump(Duration.zero);
    harness.adapter.requests.single.respond(200);
    await tester.pump(Duration.zero);
    controller.selectQuality(1, revision: listener.read().revision);
    controller.release(owner, covered: true);
    await tester.pump(Duration.zero);
    expect(listener.read().detail, isNull);
    controller.activate(owner);
    expect(listener.read().variant?.height, 720);
    expect(harness.adapter.requests, hasLength(1));
  });

  testWidgets(
    'manual rendition survives a failed refresh and receives a fresh URL',
    (tester) async {
      final harness = _Harness();
      final listener = harness.container.listen(harness.provider, (_, _) {});
      addTearDown(listener.close);
      final owner = Object();
      final controller = harness.container.read(harness.provider.notifier);
      controller.activate(owner);
      await tester.pump(Duration.zero);
      harness.adapter.requests.last.respond(200);
      await tester.pump(Duration.zero);
      controller.selectQuality(1, revision: listener.read().revision);
      expect(listener.read().variant?.height, 720);

      controller.release(owner);
      await tester.pump(Duration.zero);
      expect(listener.read().detail, isNull);
      final presentation = listener.read().presentation;
      expect(presentation?.tags, {'example tag'});

      controller.activate(owner);
      await tester.pump(Duration.zero);
      harness.adapter.requests.last.respond(403);
      await tester.pump(Duration.zero);
      expect(listener.read().failure, Rule34VideoViewerFailure.accessDenied);
      expect(listener.read().presentation, same(presentation));
      expect(listener.read().variant, isNull);

      controller.retry(owner);
      await tester.pump(Duration.zero);
      harness.adapter.requests.last.respond(
        200,
        markup: _page.replaceAll('TEST-NEVER-PERSIST', 'fresh-fixture'),
      );
      await tester.pump(Duration.zero);
      expect(listener.read().variant?.height, 720);
      expect(
        listener.read().variant?.url.queryParameters['mark'],
        'fresh-fixture',
      );
      expect(harness.adapter.requests, hasLength(3));
    },
  );

  test('read-only comment paging starts with the captured detail batch', () async {
    final harness = _Harness();
    final next = rule34VideoSite.resolve(
      '/video/18/synthetic/?mode=async&function=get_block&block_id=$rule34VideoCommentsBlock&from_comments=2',
    );
    final cancellation = CancelToken();
    final repo = Rule34VideoCommentRepository(Rule34VideoClient(harness.dio))
        .forVideo(
          detailPath: _item.detailPath,
          embedded: Rule34VideoComments(
            items: const [Rule34VideoComment(id: 1, body: 'Embedded.')],
            next: next,
          ),
          cancellation: () => cancellation,
          current: () => true,
        );
    final first = await repo.getCommentPage(
      18,
      pageKey: const InitialCommentPageKey(),
    );
    expect(first.items.single.body, 'Embedded.');
    expect(harness.adapter.requests, isEmpty);
    expect(await repo.createComment(18, 'Mutation not authorized'), isFalse);

    final second = repo.getCommentPage(18, pageKey: first.nextPageKey!);
    // Wait for Dio to dispatch the held fixture transport request.
    await harness.adapter.started.future;
    harness.adapter.requests.single.respond(
      200,
      markup:
          '<div id="${rule34VideoCommentsBlock}_items"><div data-comment-id="2"><div class="coment-text">Second.</div></div></div>',
    );
    expect((await second).items.single.body, 'Second.');
  });

  testWidgets('a settled autoplay request reaches the late native player', (
    tester,
  ) async {
    final post = rule34VideoPostFromItem(_item);
    final viewer = PostDetailsController(
      scrollController: null,
      initialPage: 0,
      posts: [post],
      initialThumbnailUrl: null,
      reduceAnimations: true,
      dislclaimer: null,
      doubleTapSeekDuration: 5,
    );
    addTearDown(viewer.dispose);
    viewer.onPageSettled(0);
    await tester.pump();
    final player = _Player();
    viewer.onBooruVideoPlayerCreated(player, post);
    await tester.pump();
    expect(player.played.isCompleted, isTrue);
  });

  test('blank media URLs still have independent stable speed controls', () {
    final post = rule34VideoPostFromItem(_item);
    final other = rule34VideoPostFromItem(
      const Rule34VideoItem(
        id: 19,
        detailPath: '/video/19/other/',
        title: 'Another video',
      ),
    );
    expect(post.videoUrl, isEmpty);
    expect(other.videoUrl, isEmpty);
    expect(playbackSpeedKeyForPost(post), 'rule34video:18');
    expect(playbackSpeedKeyForPost(other), 'rule34video:19');
  });

  testWidgets('only a settled page starts HTML and leaving cancels it', (
    tester,
  ) async {
    final harness = _Harness();
    await tester.pumpWidget(harness.media(canStart: false, canRetain: false));
    expect(find.text('Fixture poster'), findsOneWidget);
    expect(harness.adapter.requests, isEmpty);

    await tester.pumpWidget(harness.media(canStart: true, canRetain: true));
    // Dio schedules zero-duration interceptor events in the fake clock.
    await tester.pump(Duration.zero);
    expect(harness.adapter.requests, hasLength(1));
    final opened = harness.adapter.requests.single;
    expect(find.text('Fixture poster'), findsOneWidget);

    // A quality popup belongs to the settled page and uses its active state.
    await tester.pumpWidget(harness.media(canStart: false, canRetain: true));
    expect(opened.cancelled, isFalse);
    expect(harness.adapter.requests, hasLength(1));

    await tester.pumpWidget(harness.media(canStart: false, canRetain: false));
    await tester.pump(Duration.zero);
    expect(opened.cancelled, isTrue);
    opened.respond(200);
    await tester.pump(Duration.zero);
    expect(harness.container.read(harness.provider).detail, isNull);
    expect(find.byType(BooruVideo), findsNothing);
    expect(find.text('Fixture poster'), findsOneWidget);
  });

  testWidgets(
    'a covered viewer retains display data until the returned page refreshes',
    (tester) async {
      final visibility = VisibilityDetectorController.instance;
      final interval = visibility.updateInterval;
      visibility.updateInterval = Duration.zero;
      addTearDown(() => visibility.updateInterval = interval);
      final memberLookups = <int>[];
      final harness = _Harness(
        overrides: [
          rule34VideoMemberProvider.overrideWith(
            (_, key) {
              memberLookups.add(key.$2);
              return Future.value(
                Rule34VideoMember(id: key.$2, name: 'Fixture uploader'),
              );
            },
          ),
        ],
      );
      final scope = Object();
      final request = rule34VideoViewerRequest(
        harness.post,
        harness.config,
        viewer: scope,
      )!;
      final provider = rule34VideoViewerProvider(request);
      final other = rule34VideoViewerProvider(
        rule34VideoViewerRequest(
          harness.post,
          harness.config,
          viewer: Object(),
        )!,
      );
      await tester.pumpWidget(
        harness.app(
          ProviderScope(
            overrides: [
              rule34VideoViewerScopeProvider.overrideWithValue(scope),
            ],
            child: Builder(
              builder: (context) => Rule34VideoRetainedDetails(
                post: harness.post,
                child: ModalRoute.isCurrentOf(context) == false
                    ? const SizedBox.shrink()
                    : InheritedPost(
                        presentationContext: PostPresentationContext.generic(
                          harness.post,
                        ),
                        child: Column(
                          children: [
                            TextButton(
                              onPressed: () => Navigator.of(context).push<void>(
                                PageRouteBuilder(
                                  transitionDuration: Duration.zero,
                                  reverseTransitionDuration: Duration.zero,
                                  pageBuilder: (_, _, _) => const Scaffold(
                                    body: Text('Covering page'),
                                  ),
                                ),
                              ),
                              child: const Text('Cover viewer'),
                            ),
                            SizedBox(
                              height: 80,
                              child: harness.mediaWidget(
                                request: request,
                                canStart: true,
                                canRetain: true,
                              ),
                            ),
                            const Expanded(
                              child: CustomScrollView(
                                slivers: [
                                  Rule34VideoInfo(),
                                  Rule34VideoStats(),
                                ],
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
      await tester.pump(Duration.zero);
      final markup =
          _page.substring(0, _page.indexOf('<script>')) + _detailsMarkup;
      harness.adapter.requests.single.respond(200, markup: markup);
      await tester.pump(Duration.zero);
      final presentation = harness.container.read(provider).presentation!;
      expect(presentation.groupedTags.single.name, 'Fixture Character');
      expect(presentation.comments?.items.single.body, 'An embedded comment.');
      expect(presentation.related?.items.first.title, 'First related clip');
      expect(
        find.descendant(
          of: find.byType(Rule34VideoInfo),
          matching: find.byType(DateTooltip),
        ),
        findsOneWidget,
      );
      expect(find.text('About'), findsOneWidget);
      expect(find.byType(Rule34VideoMemberAvatar), findsOneWidget);
      await tester.pump(Duration.zero);
      expect(memberLookups, isEmpty);
      expect(find.text('First line.\nSecond line.'), findsOneWidget);
      expect(harness.container.read(other).presentation, isNull);

      await tester.tap(find.text('Cover viewer'));
      await tester.pumpAndSettle();
      expect(find.text('Covering page'), findsOneWidget);
      expect(find.byType(Rule34VideoMedia, skipOffstage: false), findsNothing);
      expect(harness.container.read(provider).detail, isNull);
      expect(harness.container.read(provider).presentation, same(presentation));
      expect(harness.adapter.requests, hasLength(1));

      Navigator.of(tester.element(find.text('Covering page'))).pop();
      await tester.pump();
      await tester.pump(Duration.zero);
      expect(harness.adapter.requests, hasLength(2));
      expect(harness.container.read(provider).loading, isTrue);
      expect(find.text('About'), findsOneWidget);
      expect(find.text('First line.\nSecond line.'), findsOneWidget);
      expect(harness.container.read(provider).presentation, same(presentation));

      harness.adapter.requests.last.respond(
        200,
        markup: markup.replaceFirst(
          '<div class="vp-desc"><p>First line.<br>Second line.</p></div>',
          '',
        ),
      );
      await tester.pump(Duration.zero);
      expect(find.text('First line.\nSecond line.'), findsNothing);
      expect(find.text('About'), findsOneWidget);
      expect(find.widgetWithText(ListTile, 'Fixture uploader'), findsOneWidget);

      final retained = harness.container.listen(provider, (_, _) {});
      addTearDown(retained.close);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      expect(retained.read().presentation, isNull);
    },
  );

  test(
    'a swiped-away video restores presentation after provider disposal',
    () async {
      final harness = _Harness();
      final cache = Rule34VideoViewerCache();
      addTearDown(cache.close);
      final provider = rule34VideoViewerProvider(
        rule34VideoViewerRequest(harness.post, harness.config, viewer: cache)!,
      );
      final loaded = Completer<Rule34VideoViewerState>();
      final first = harness.container.listen(provider, (_, state) {
        if (!loaded.isCompleted &&
            (state.detail != null || state.failure != null)) {
          loaded.complete(state);
        }
      });
      final controller = harness.container.read(provider.notifier);
      final owner = Object();
      controller.activate(owner);
      await harness.adapter.started.future;
      harness.adapter.requests.single.respond(
        200,
        markup: _page + _detailsMarkup,
      );

      final presentation = (await loaded.future).presentation;
      expect(presentation?.comments?.items.single.body, 'An embedded comment.');
      expect(first.read().detail, isNotNull);
      controller.release(owner);
      first.close();
      await harness.container.pump();

      final returned = harness.container.listen(provider, (_, _) {});
      addTearDown(returned.close);
      expect(
        harness.container.read(provider.notifier),
        isNot(same(controller)),
      );
      expect(returned.read().presentation, same(presentation));
      expect(returned.read().detail, isNull);
      expect(harness.adapter.requests, hasLength(1));
    },
  );

  test(
    'learned member URLs expire on removal, session or reader change',
    () async {
      final h = _Harness(
        overrides: [
          contentEffectiveBlacklistProvider.overrideWith(
            (_, _) => const AsyncData(<String>{}),
          ),
          rule34VideoSessionStoreProvider.overrideWithValue(
            _ViewerSessionStore(),
          ),
          rule34VideoCredentialStoreProvider.overrideWithValue(
            _ViewerCredentials(configured: false),
          ),
        ],
      );
      final profile = h.config;
      final index = rule34VideoAvatarIndexProvider(profile.id);
      final member = rule34VideoMemberProvider((profile, 10));
      Future<void> visit(String? avatar, {bool clear = false}) async {
        final before = h.adapter.requests.length;
        final subscription = h.container.listen(member, (_, _) {});
        final result = h.container.read(member.future);
        for (var i = 0; i < 10 && h.adapter.requests.length == before; i++) {
          await Future<void>.delayed(Duration.zero);
        }
        expect(h.adapter.requests, hasLength(before + 1));
        expect(h.adapter.requests.last.uri.path, '/members/10/');
        if (clear) {
          await h.container
              .read(rule34VideoSessionProvider(profile.id).notifier)
              .clear();
        }
        h.adapter.requests.last.respond(
          200,
          markup:
              '''
        <section class="ma-hero" data-rdp-hero data-user-id="10">
          <h1 id="rdp-name">Studio</h1>
          <span class="ma-av"><img src="/contents/avatars/$avatar"></span>
        </section>''',
        );
        await result;
        subscription.close();
        h.container.invalidate(member);
      }

      await visit('a.png');
      expect(h.container.read(index)[10]?.path, '/contents/avatars/a.png');
      expect(h.container.read(index)[11], isNull);
      expect(
        h.container.read(
          rule34VideoAvatarIndexProvider(
            '52883565-b1b5-4650-b340-3bd316aa4693',
          ),
        ),
        isEmpty,
      );
      await visit('b.png');
      expect(h.container.read(index)[10]?.path, '/contents/avatars/b.png');
      await visit(null);
      expect(h.container.read(index), isEmpty);
      await visit('c.png');
      await visit('stale.png', clear: true);
      expect(h.container.read(index), isEmpty);
      await visit('d.png');
      h.profiles.replace(_hideExplicit(profile));
      expect(h.container.read(index), isEmpty);
      h.profiles.setProfiles([]);
      expect(h.container.read(index), isEmpty);
    },
  );

  const cursor =
      '  <a rel="next" href="?mode=async&amp;function=get_block&amp;block_id=custom_list_videos_related_videos&amp;from_videos=2&amp;video_id=18">Next</a>';
  for (final empty in [true, false]) {
    testWidgets(
      'Related cursor requires inline items and explicit tap (empty $empty)',
      (tester) async {
        final harness = _Harness(
          overrides: [
            contentEffectiveBlacklistProvider.overrideWith(
              (_, _) => const AsyncData(<String>{}),
            ),
            automaticMediaLoadingEnabledProvider.overrideWithValue(false),
          ],
        );
        await tester.pumpWidget(
          harness.app(
            InheritedPost(
              presentationContext: PostPresentationContext.generic(
                harness.post,
              ),
              child: const CustomScrollView(
                slivers: [Rule34VideoRelatedSection()],
              ),
            ),
          ),
        );
        harness.container.read(harness.provider.notifier).activate(Object());
        await tester.pump(Duration.zero);
        final markup = _detailsMarkup.replaceFirst(
          '</section>',
          '$cursor</section>',
        );
        harness.adapter.requests.single.respond(
          200,
          markup:
              _page +
              (empty
                  ? markup.replaceAll('data-video-card-id', 'data-ignored')
                  : markup),
        );
        await tester.pumpAndSettle();
        await tester.drag(find.byType(CustomScrollView), const Offset(0, -180));
        await tester.pumpAndSettle();
        await tester.pump(const Duration(minutes: 2));
        expect(harness.adapter.requests, hasLength(1));
        final heading = find.text('Related Videos');
        if (empty) {
          expect(heading, findsNothing);
          return;
        }
        await tester.tap(heading);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump();
        expect(harness.adapter.requests, hasLength(2));
        final continuation = harness.adapter.requests.last;
        expect(continuation.uri.queryParameters['from_videos'], '2');
        continuation.respond(200, markup: _detailsMarkup);
        await tester.pumpAndSettle();
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.text('First related clip'), findsOneWidget);
        expect(harness.adapter.requests, hasLength(2));
      },
    );
  }

  testWidgets(
    'related preview and full grid show each card title and duration',
    (
      tester,
    ) async {
      final harness = _Harness(
        overrides: [
          contentEffectiveBlacklistProvider.overrideWith(
            (_, _) => const AsyncData(<String>{}),
          ),
          automaticMediaLoadingEnabledProvider.overrideWithValue(false),
        ],
      );
      await tester.pumpWidget(
        harness.app(
          InheritedPost(
            presentationContext: PostPresentationContext.generic(harness.post),
            child: Builder(
              builder: (context) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: const TextScaler.linear(1.5)),
                child: const CustomScrollView(
                  slivers: [
                    Rule34VideoRelatedSection(),
                    SliverToBoxAdapter(
                      child: SizedBox(
                        key: ValueKey('after previews'),
                        height: 1,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      final controller = harness.container.read(harness.provider.notifier);
      controller.activate(Object());
      await tester.pump(Duration.zero);
      const firstTitle = 'First related clip with a longer title';
      harness.adapter.requests.single.respond(
        200,
        markup:
            _page +
            _detailsMarkup.replaceFirst('First related clip', firstTitle),
      );
      await tester.pumpAndSettle();
      final title = find.text(firstTitle);
      final card = find.ancestor(
        of: title,
        matching: find.byType(ImageGridItem),
      );
      final thumbnail = find.descendant(
        of: card,
        matching: find.byType(BooruImage),
      );
      expect(
        tester.getTopLeft(title).dy - tester.getBottomLeft(thumbnail).dy,
        2,
      );
      final paragraph = tester.renderObject<RenderParagraph>(
        find.descendant(of: title, matching: find.byType(RichText)),
      );
      expect(
        paragraph
            .getBoxesForSelection(
              const TextSelection(
                baseOffset: 0,
                extentOffset: firstTitle.length,
              ),
            )
            .map((box) => box.top)
            .toSet(),
        hasLength(2),
      );
      expect(
        tester.getTopLeft(find.byKey(const ValueKey('after previews'))).dy,
        tester.getBottomLeft(card).dy,
      );
      final divider = find.byType(Divider);
      expect(tester.getTopLeft(divider).dy, tester.getBottomLeft(card).dy);
      expect(divider, paints..path());
      expect(find.text('2:34'), findsOneWidget);
      expect(find.text('Second related clip'), findsNothing);

      await tester.tap(find.text('Related Videos'));
      await tester.pumpAndSettle();
      expect(title, findsOneWidget);
      expect(find.text('2:34'), findsOneWidget);
      expect(find.text('Second related clip'), findsOneWidget);
      expect(
        tester.getTopLeft(title).dy,
        greaterThanOrEqualTo(tester.getBottomLeft(thumbnail).dy),
      );
      expect(find.text('4:06'), findsOneWidget);
      expect(harness.adapter.requests, hasLength(1));
    },
  );

  testWidgets(
    'explicit File Details uploads keep their cursor',
    (tester) async {
      final harness = _Harness(
        overrides: [
          contentEffectiveBlacklistProvider.overrideWith(
            (_, _) => const AsyncData(<String>{}),
          ),

          automaticMediaLoadingEnabledProvider.overrideWithValue(false),
        ],
      );
      await tester.pumpWidget(harness.app(const Text('Open')));
      final context = tester.element(find.text('Open'));
      openRule34VideoUploader(context, harness.config, 'Fixture uploader', 10);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(harness.adapter.requests, hasLength(1));
      expect(harness.adapter.requests.last.uri.path, '/members/10/');
      harness.adapter.requests.last.respond(
        200,
        markup: _uploads([21, 22, 46], nextPage: 2),
      );
      for (
        var frame = 0;
        frame < 20 && harness.adapter.requests.length < 2;
        frame++
      ) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(harness.adapter.requests, hasLength(2));
      expect(
        harness.adapter.requests.last.uri.queryParameters['from_videos'],
        '2',
      );
      harness.adapter.requests.last.respond(503, markup: '');
      await tester.pumpAndSettle();
      expect(harness.adapter.requests, hasLength(2));
      await tester.tap(find.text('Retry'));
      await tester.pump(Duration.zero);
      expect(harness.adapter.requests, hasLength(3));
      expect(
        harness.adapter.requests.last.uri.queryParameters['from_videos'],
        '2',
      );
      harness.adapter.requests.last.respond(
        200,
        markup: _uploads([for (var id = 22; id <= 43; id++) id], nextPage: 3),
      );
      await tester.pumpAndSettle();
      expect(find.text('Upload 22'), findsOneWidget);
      expect(find.text('Upload 23'), findsOneWidget);
      expect(harness.adapter.requests, hasLength(3));

      await tester.drag(find.byType(CustomScrollView), const Offset(0, -180));
      await tester.pump(const Duration(milliseconds: 350));
      expect(harness.adapter.requests, hasLength(4));
      expect(
        harness.adapter.requests.last.uri.queryParameters['from_videos'],
        '3',
      );
      harness.adapter.requests.last.respond(200, markup: _uploads([44, 45]));
      await tester.pumpAndSettle();
      expect(harness.adapter.requests, hasLength(4));
      Navigator.of(tester.element(find.byType(CustomScrollView))).pop();
      await tester.pumpAndSettle();
      expect(find.text('Open'), findsOneWidget);
      expect(harness.adapter.requests, hasLength(4));
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('quality and tags share one completed active detail request', (
    tester,
  ) async {
    final harness = _Harness();
    final sheet = ValueNotifier<Widget?>(null);
    addTearDown(sheet.dispose);
    await tester.pumpWidget(
      harness.app(
        Column(
          children: [
            Rule34VideoQualitySelector(
              post: harness.post,
              onPushPage: (page) => sheet.value = page,
              onPopPage: () => sheet.value = null,
            ),
            ValueListenableBuilder(
              valueListenable: sheet,
              builder: (_, page, _) => page ?? const SizedBox.shrink(),
            ),
          ],
        ),
      ),
    );
    final tagReader = harness.container.listen(
      harness.provider.select((state) => state.detail?.tags),
      (_, _) {},
    );
    addTearDown(tagReader.close);
    expect(harness.adapter.requests, isEmpty);
    final owner = Object();
    final controller = harness.container.read(harness.provider.notifier);
    controller.activate(owner);
    controller.activate(owner);
    await tester.pump(Duration.zero);
    expect(harness.adapter.requests, hasLength(1));
    harness.adapter.requests.single.respond(200);
    await tester.pump(Duration.zero);
    expect(tagReader.read(), {'example tag'});
    expect(find.text('360p'), findsOneWidget);
    await tester.tap(find.text('360p'));
    await tester.pump(Duration.zero);
    await tester.tap(find.text('720p'));
    await tester.pump(Duration.zero);

    expect(harness.container.read(harness.provider).variant?.height, 720);
    expect(find.text('720p'), findsOneWidget);
    expect(harness.adapter.requests, hasLength(1));
  });

  testWidgets('profile replacement revokes a detail read before it completes', (
    tester,
  ) async {
    final harness = _Harness();
    await tester.pumpWidget(harness.media(canStart: true, canRetain: true));
    await tester.pump(Duration.zero);
    final opened = harness.adapter.requests.single;
    harness.profiles.replace(
      harness.config.copyWith(url: 'https://example.invalid/'),
    );
    await tester.pump(Duration.zero);
    expect(opened.cancelled, isTrue);
    opened.respond(200);
    await tester.pump(Duration.zero);

    expect(find.byType(BooruVideo), findsNothing);
    expect(harness.container.read(harness.provider).detail, isNull);
    expect(find.text('Fixture poster'), findsOneWidget);
  });

  testWidgets(
    'Related strip responds to session pause, Reset and mandatory promotion without fetching again',
    (tester) async {
      const rule = '-example_tag';
      final mandatory = StateProvider<bool>((_) => false);
      final harness = _Harness(
        overrides: [
          contentEffectiveBlacklistProvider.overrideWith(
            (_, _) => const AsyncData({rule}),
          ),
          blacklistTagEntriesProvider.overrideWith(
            (ref, _) => {
              const BlacklistedTagEntry(
                tag: rule,
                source: BlacklistSource.global,
              ),
              if (ref.watch(mandatory))
                const BlacklistedTagEntry(
                  tag: rule,
                  source: BlacklistSource.mandatory,
                ),
            },
          ),
          automaticMediaLoadingEnabledProvider.overrideWithValue(false),
        ],
      );
      await harness.container.read(
        blacklistTagEntriesProvider(harness.config.filter).future,
      );
      final access = harness.container.read(
        contentProfileAccessProvider(harness.config.id),
      )!;
      final provider = rule34VideoViewerProvider(
        rule34VideoViewerRequest(
          harness.post,
          harness.config,
          access: access.key,
        )!,
      );
      await tester.pumpWidget(
        harness.app(
          CurrentBooruConfigScope(
            config: harness.config,
            accessKey: access.key,
            requireAccess: true,
            child: InheritedPost(
              presentationContext: PostPresentationContext.generic(
                harness.post,
              ),
              child: const CustomScrollView(
                slivers: [Rule34VideoRelatedSection()],
              ),
            ),
          ),
        ),
      );
      harness.container.read(provider.notifier).activate(Object());
      await tester.pump(Duration.zero);
      harness.adapter.requests.single.respond(
        200,
        markup:
            _page +
            _detailsMarkup.replaceFirst('</section>', '$cursor</section>'),
      );
      await tester.pumpAndSettle();
      final title = find.text('First related clip');
      expect(title, findsNothing);
      expect(find.text('Related Videos'), findsNothing);
      final store = harness.container.read(blacklistSessionProvider.notifier);
      store.pause(access.key, [rule], true);
      await tester.pumpAndSettle();
      expect(title, findsOneWidget);
      store.reset();
      await tester.pumpAndSettle();
      expect(title, findsNothing);
      store.pause(access.key, [rule], true);
      await tester.pumpAndSettle();
      expect(title, findsOneWidget);
      harness.container.read(mandatory.notifier).state = true;
      await tester.pumpAndSettle();
      expect(title, findsNothing);
      expect(harness.adapter.requests, hasLength(1));
    },
  );

  testWidgets('Related strip and grid open bound child entries', (
    tester,
  ) async {
    final router = _CapturingRouter();
    final blacklist = StateProvider<Set<String>>((_) => {'denied'});
    final harness = _Harness(
      overrides: [
        routerProvider.overrideWithValue(router),
        contentEffectiveBlacklistProvider.overrideWith(
          (ref, _) => AsyncData(ref.watch(blacklist)),
        ),
        automaticMediaLoadingEnabledProvider.overrideWithValue(false),
      ],
    );
    final access = harness.container.read(
      contentProfileAccessProvider(harness.config.id),
    )!;
    final provider = rule34VideoViewerProvider(
      rule34VideoViewerRequest(
        harness.post,
        harness.config,
        access: access.key,
      )!,
    );
    await tester.pumpWidget(
      harness.app(
        CurrentBooruConfigScope(
          config: harness.config,
          accessKey: access.key,
          requireAccess: true,
          child: InheritedPost(
            presentationContext: PostPresentationContext.generic(harness.post),
            child: const CustomScrollView(
              slivers: [Rule34VideoRelatedSection()],
            ),
          ),
        ),
      ),
    );
    harness.container.read(provider.notifier).activate(Object());
    await tester.pump(Duration.zero);
    harness.adapter.requests.single.respond(
      200,
      markup: _page + _detailsMarkup,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('First related clip'));
    await tester.pump(Duration.zero);
    final denied = router.last!.entries!.single as PostViewerEntry;
    expect(denied.source!.resolve([harness.config]), harness.config);
    expect(denied.post.id, 19);

    await tester.tap(find.text('Related Videos'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Second related clip'));
    await tester.pump(Duration.zero);
    final allowed = router.last!.entries!.last as PostViewerEntry;
    expect(allowed.source!.resolve([harness.config]), harness.config);
    expect(allowed.post.id, 20);

    for (final (entry, tag) in [(denied, 'denied'), (allowed, 'allowed')]) {
      final child = rule34VideoViewerProvider(
        rule34VideoViewerRequest(
          entry.post,
          entry.source!.config,
          access: access.key,
        )!,
      );
      final listener = harness.container.listen(child, (_, _) {});
      addTearDown(listener.close);
      harness.container.read(child.notifier).activate(Object());
      await tester.pump(Duration.zero);
      harness.adapter.requests.last.respond(
        200,
        markup: _page
            .replaceFirst('/18/synthetic/', '/${entry.post.id}/fixture/')
            .replaceFirst('example tag', tag),
      );
      await tester.pumpAndSettle();
      expect(
        listener.read().presentation?.tags,
        tag == 'allowed' ? {tag} : null,
      );
    }

    final child = rule34VideoViewerProvider(
      rule34VideoViewerRequest(
        allowed.post,
        allowed.source!.config,
        viewer: Object(),
        access: access.key,
      )!,
    );
    final listener = harness.container.listen(child, (_, _) {});
    addTearDown(listener.close);
    harness.container.read(child.notifier).activate(Object());
    await tester.pump(Duration.zero);
    final pending = harness.adapter.requests.last;
    harness.container.read(blacklist.notifier).state = {'allowed'};
    await tester.pumpAndSettle();
    expect(pending.cancelled, isTrue);
    expect(listener.read().failure, Rule34VideoViewerFailure.contentBlocked);
  });

  for (final wide in [false, true]) {
    testWidgets(
      'Comments clears rows and revokes reads on the ${wide ? 'side sheet' : 'phone route'}',
      (tester) async {
        tester.view.physicalSize = wide
            ? const Size(1250, 800)
            : const Size(375, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final blacklist = StateProvider<Set<String>>((_) => {});
        late final _Harness harness;
        harness = _Harness(
          overrides: [
            booruBuilderProvider.overrideWith((_, _) => Rule34VideoBuilder()),
            commentRepoProvider.overrideWith(
              (_, _) =>
                  Rule34VideoCommentRepository(Rule34VideoClient(harness.dio)),
            ),
            contentEffectiveBlacklistProvider.overrideWith(
              (ref, _) => AsyncData(ref.watch(blacklist)),
            ),
          ],
        );
        final access = wide
            ? harness.container
                  .read(
                    contentProfileAccessProvider(harness.config.id),
                  )!
                  .key
            : null;
        final provider = rule34VideoViewerProvider(
          rule34VideoViewerRequest(
            harness.post,
            harness.config,
            access: access,
          )!,
        );
        final listener = harness.container.listen(provider, (_, _) {});
        addTearDown(listener.close);
        await tester.pumpWidget(
          harness.app(
            CurrentBooruConfigScope(
              config: harness.config,
              accessKey: access,
              requireAccess: access != null,
              child: Consumer(
                builder: (context, ref, _) => TextButton(
                  onPressed: () => goToCommentPage(context, ref, harness.post),
                  child: const Text('Open comments'),
                ),
              ),
            ),
          ),
        );
        harness.container.read(provider.notifier).activate(Object());
        await tester.pump(Duration.zero);
        harness.adapter.requests.single.respond(
          200,
          markup: _page + _detailsMarkup,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Open comments'));
        await tester.pumpAndSettle();
        expect(find.text('An embedded comment.'), findsOneWidget);
        expect(
          find.byType(CommentSideSheetContainer),
          wide ? findsOneWidget : findsNothing,
        );
        final page = tester.widget<CommentPageScaffold>(
          find.byType(CommentPageScaffold),
        );
        final repository = page.repository!;
        const firstPage = InitialCommentPageKey();
        final refresh = repository.getCommentPage(
          harness.post.id,
          pageKey: firstPage,
        );
        await tester.pump(Duration.zero);
        final pending = harness.adapter.requests.last;
        expect(harness.adapter.requests, hasLength(2));
        if (wide) {
          harness.container.read(blacklist.notifier).state = {'example_tag'};
        } else {
          harness.profiles.replace(_hideExplicit(harness.config));
        }
        await tester.pumpAndSettle();
        expect(pending.cancelled, isTrue);
        pending.respond(200, markup: _page + _detailsMarkup);
        expect((await refresh).items, isEmpty);
        expect(find.text('An embedded comment.'), findsNothing);
        expect(
          (await repository.getCommentPage(
            harness.post.id,
            pageKey: firstPage,
          )).items,
          isEmpty,
        );
        expect(harness.adapter.requests, hasLength(2));
      },
    );
  }

  testWidgets(
    'a creator list accepts a renamed profile and cancels on policy change',
    (tester) async {
      final harness = _Harness(
        overrides: [
          contentEffectiveBlacklistProvider.overrideWith(
            (_, _) => const AsyncData(<String>{}),
          ),
        ],
      );
      final cached = harness.container.read(
        contentProfileAccessProvider(harness.config.id),
      )!;
      final renamed = BooruConfig.fromJson({
        ...harness.config.toJson(),
        'name': 'Renamed profile',
      });
      harness.profiles.replace(renamed);
      expect(
        harness.container.read(contentProfileAccessProvider(renamed.id))?.key,
        cached.key,
      );
      await tester.pumpWidget(
        harness.app(
          Builder(
            builder: (context) => TextButton(
              onPressed: () => openRule34VideoUploader(
                context,
                renamed,
                'Fixture uploader',
                10,
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pump(Duration.zero);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(Duration.zero);
      expect(
        harness.adapter.requests.single.uri.path,
        contains('/members/10/'),
      );
      final pending = harness.adapter.requests.single;
      harness.profiles.replace(_hideExplicit(renamed));
      await tester.pumpAndSettle();
      expect(pending.cancelled, isTrue);
      expect(find.text('Load more'), findsNothing);
    },
  );

  for (final listingTitle in ['', 'Old title']) {
    testWidgets('detail title and date replace listing title "$listingTitle"', (
      tester,
    ) async {
      final harness = _Harness();
      final post = rule34VideoPostFromItem(
        Rule34VideoItem(
          id: 18,
          detailPath: _item.detailPath,
          title: listingTitle,
        ),
        profileId: harness.config.id,
      );
      await tester.pumpWidget(
        harness.app(
          InheritedPost(
            presentationContext: PostPresentationContext.generic(post),
            child: const CustomScrollView(slivers: [Rule34VideoInfo()]),
          ),
        ),
      );
      if (listingTitle.isNotEmpty) {
        expect(find.text(listingTitle), findsOneWidget);
      }
      expect(find.byType(DateTooltip), findsNothing);
      harness.container.read(harness.provider.notifier).activate(Object());
      await tester.pump(Duration.zero);
      harness.adapter.requests.single.respond(
        200,
        markup: _page + _detailsMarkup,
      );
      await tester.pumpAndSettle();
      expect(find.text('Fixture video'), findsOneWidget);
      expect(find.byType(DateTooltip), findsOneWidget);
    });
  }

  testWidgets('access denial shows retry which starts a fresh detail read', (
    tester,
  ) async {
    final harness = _Harness();
    await tester.pumpWidget(harness.media(canStart: true, canRetain: true));
    await tester.pump(Duration.zero);
    harness.adapter.requests.single.respond(403);
    await tester.pump(Duration.zero);
    expect(find.text('Access denied'), findsOneWidget);
    expect(find.text('View in Browser'), findsOneWidget);
    await tester.tap(find.text('Retry'));
    await tester.pump(Duration.zero);
    expect(harness.adapter.requests, hasLength(2));
    harness.adapter.requests.last.respond(429);
    await tester.pump(Duration.zero);
    expect(
      harness.container.read(harness.provider).failure,
      Rule34VideoViewerFailure.rateLimited,
    );
  });
}

BooruConfig _hideExplicit(BooruConfig config) => BooruConfig.fromJson({
  ...config.toJson(),
  'ratingFilter': 'hideExplicit',
});

class _CapturingRouter extends Fake implements GoRouter {
  DetailsRouteContext? last;

  @override
  Future<T?> push<T extends Object?>(String location, {Object? extra}) async {
    if (extra is DetailsRouteContext) last = extra;
    return null;
  }
}

class _RealHttpOverrides extends HttpOverrides {}

class _MediaAdapter implements HttpClientAdapter {
  _MediaAdapter(this.respond);

  final ResponseBody Function(RequestOptions) respond;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async => respond(options);

  @override
  void close({bool force = false}) {}
}

String _uploads(List<int> ids, {int? nextPage}) =>
    '<div id="list_videos_uploaded_videos_items">'
    '${ids.map((id) => '<article class="item ma-v"><a class="ma-thumb" href="/video/$id/sample/"></a><a class="ma-v__t" href="/video/$id/sample/">Upload $id</a></article>').join()}'
    '</div>'
    '<div id="list_videos_uploaded_videos_pagination">'
    '${nextPage == null ? '' : '<a data-block-id="list_videos_uploaded_videos" data-parameters="sort_by:;from_videos:$nextPage" href="#videos">Next</a>'}'
    '</div>';

Rule34VideoSession _viewerSession() => Rule34VideoSession(
  accountId: '10',
  cookies: Rule34VideoSessionCookies(
    member: 'fixture-member',
    phpSession: 'fixture-session',
    csrfToken: 'fixture-csrf',
  ),
);

String _accountMarkup(int id, String slug, {required bool favorite}) =>
    '''
<link rel="canonical" href="https://rule34video.com/video/$id/$slug/">
<div class="hd-acct"><a class="hd-acct__who" href="/members/10/">Fixture member</a></div>
<div class="vp-actions">
  <div class="${favorite ? 'hidden' : ''}"><a class="button_fav" data-video-id="$id" data-fav-type="0" href="#add_to_fav">Add</a></div>
  <div class="${favorite ? '' : 'hidden'}"><a class="delete button_fav" data-video-id="$id" data-fav-type="0" href="#delete">Delete</a></div>
  <a class="button_rate rate-like" data-video-id="$id" data-vote="5">Like</a>
  <a class="button_rate rate-dislike" data-video-id="$id" data-vote="0">Dislike</a>
</div>
''';

class _ViewerSessionStore implements Rule34VideoSessionStore {
  Rule34VideoSession? session;

  @override
  bool get isAvailable => true;

  @override
  Future<Rule34VideoSession?> load(String profileId) async => session;

  @override
  Future<void> save(String profileId, Rule34VideoSession session) async {
    this.session = session;
  }

  @override
  Future<void> remove(String profileId) async {
    session = null;
  }
}

class _ViewerCredentials implements Rule34VideoCredentialStore {
  _ViewerCredentials({this.configured = true});

  final bool configured;

  @override
  bool get isAvailable => true;

  @override
  Future<Rule34VideoSavedLogin?> load(String id) async => configured
      ? (
          login: const Rule34VideoLoginCredentials(
            'fixture-account',
            'fixture-secret',
          ),
          accountId: '10',
        )
      : null;

  @override
  Future<void> save(
    String id,
    Rule34VideoLoginCredentials login,
    String accountId,
  ) async {}

  @override
  Future<void> remove(String id) async {}
}
