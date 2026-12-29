import 'dart:async';
import 'dart:typed_data';

import 'package:booru_clients/rule34video.dart';
import 'package:boorusama/boorus/rule34video/account/automatic_sign_in.dart';
import 'package:boorusama/boorus/rule34video/account/client_provider.dart';
import 'package:boorusama/boorus/rule34video/account/session.dart';
import 'package:boorusama/boorus/rule34video/client_provider.dart';
import 'package:boorusama/boorus/rule34video/rule34video.dart';
import 'package:boorusama/core/boorus/booru/types.dart';
import 'package:boorusama/core/configs/config/data.dart';
import 'package:boorusama/core/configs/config/types.dart';
import 'package:boorusama/core/http/client/coordination.dart';
import 'package:boorusama/core/http/client/providers.dart';
import 'package:boorusama/core/posts/listing/widgets.dart';
import 'package:boorusama/core/settings/types.dart';
import 'package:boorusama/core/videos/engines/types.dart';
import 'package:boorusama/core/videos/player/widgets.dart';
import 'package:boorusama/foundation/platform.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kurumi/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:boorusama/core/posts/votes/widgets.dart';

import '../../application/support/fake_booru_backend.dart';
import '../../application/support/headless_app_harness.dart';
import '../../core/posts/details/progressive_image_test_utils.dart'
    show lowerPng;
import '../../support/boorusama_test_runtime.dart';

String _cards(int start, {int count = 24}) => List.generate(count, (i) {
  final id = start + i;
  return '<div class="item thumb" data-video-card-id="$id"><a class="th" href="/video/$id/sample/" title="Clip $id"><div class="wrap_image"><img class="thumb" src="/contents/$id/preview.jpg" width="320" height="180"><div class="time">2:01</div></div><div class="thumb_title">Clip $id</div></a></div>';
}).join();

class _Transport implements HttpClientAdapter {
  _Transport(this.label, this.trace, {this.count = 24});
  final int count;
  var partial = false;
  final String label;
  final void Function(String) trace;
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? stream,
    Future<void>? cancelFuture,
  ) async {
    final uri = options.uri;
    if (label == 'icon' || uri.path.startsWith('/contents/')) {
      return ResponseBody.fromBytes(
        lowerPng,
        200,
        headers: {
          'content-type': ['image/png'],
        },
      );
    }
    if (label == 'account' && options.method == 'POST') {
      await stream?.drain<void>();
      trace('write ${uri.path}');
      return ResponseBody.fromString(
        '{"status":"success"}',
        200,
        headers: {
          Headers.contentTypeHeader: ['application/json'],
        },
      );
    }
    if (label == 'account') {
      final context =
          options.extra[apiRequestContextKey] as ApiRequestContext? ??
          ApiRequestContext.current();
      final kind = context.requestClass == ApiRequestClass.preload
          ? 'preload'
          : 'visible';
      trace('account-$kind ${uri.path}');
    } else {
      trace('$label ${uri.path}');
    }
    await Future<void>.delayed(const Duration(milliseconds: 100));
    final id = uri.pathSegments.elementAtOrNull(1);
    final markup = uri.path == '/latest-updates/'
        ? '<div id="custom_list_videos_latest_videos_list"><div id="custom_list_videos_latest_videos_list_items">${_cards(18, count: count)}</div></div>'
        : '''
<link rel="canonical" href="https://rule34video.com/video/$id/sample/">
${label == 'account' ? _accountMarkup(int.parse(id!), partial: partial) : ''}
<h1>Clip $id</h1>
<script>var flashvars = {video_url: '/get_file/fake/${id}_360p.mp4/?mark=fixture', video_url_text: '360p'};</script>
<div class="vp-info"><div class="vp-group" data-cap-noun="artists">
${List.generate(4, (i) => '<span data-item-type="model" data-video-id="$id" data-item-id="${i + 1}"><a href="/models/a$i/">Artist $i</a></span>').join()}
</div></div>
<div class="js-related-filter" id="custom_list_videos_related_videos" data-display-limit="8">
<div class="thumbs clearfix" id="custom_list_videos_related_videos_items">${_cards(81)}</div></div>''';
    final body = StreamController<Uint8List>(onCancel: Future<void>.value)
      ..add(Uint8List.fromList(markup.codeUnits));
    unawaited(body.close());
    return ResponseBody(
      body.stream,
      200,
      headers: {
        'content-type': ['text/html'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  for (final (signed, short) in [
    (false, false),
    (true, false),
    (false, true),
    (true, true),
  ]) {
    testWidgets(
      'Browse, swipe and both Related routes share fresh playback (signed in: $signed, last: $short)',
      (tester) async {
        final config =
            BooruConfig.defaultConfig(
              booruType: BooruType.rule34video,
              url: rule34VideoSite.toString(),
              customDownloadFileNameFormat: null,
            ).toBooruConfigData().toBooruConfig(
              id: '52883565-b1b5-4650-b340-3bd316aa4692',
            )!;
        final clock = tester.binding.clock;
        final start = clock.now();
        Duration elapsed() => clock.now().difference(start);
        final budget = ApiRequestCoordinator(elapsed: elapsed);
        addTearDown(budget.dispose);
        final events = <String>[];

        Dio client(bool preload) {
          final d = Dio()
            ..httpClientAdapter = _Transport(
              preload ? 'preload' : 'public',
              events.add,
              count: short ? 2 : 24,
            );
          coordinateApiDio(d, budget);
          d.httpClientAdapter = createRule34VideoPublicHttpAdapter(
            d.httpClientAdapter,
            config.auth,
            viewerPreload: preload,
          );
          addTearDown(d.close);
          return d;
        }

        final dio = client(false);
        final pre = client(true);
        final session = _viewerSession();
        final signedTransport = _Transport('account', events.add);
        final account = Dio()
          ..httpClientAdapter = createRule34VideoAccountHttpAdapter(
            signedTransport,
            cookies: session.cookies,
            current: () => true,
          );
        coordinateApiDio(account, budget);
        addTearDown(account.close);
        final backend = FakeBooruBackend(
          additionalBoorus: {
            BooruType.rule34video: const BooruScaffold(
              config: BooruYamlConfigs.rule34video,
            ),
          },
        );
        backend.registry.register(BooruType.rule34video, createRule34video());
        final profiles = [config];
        final icons = Dio()..httpClientAdapter = _Transport('icon', events.add);
        addTearDown(icons.close);
        // Exercise real source preparation without requiring native video decoding.
        final harness = await HeadlessAppHarness.mount(
          tester,
          viewportSize: kMobileViewport,
          booruBackend: backend,
          runtime: backend.createRuntime(
            platform: AppPlatform.linux,
            settings: Settings.defaultSettings.copyWith(
              viewer: Settings.defaultSettings.viewer.copyWith(
                videoPlayerEngine: VideoPlayerEngine.webview,
              ),
            ),
            configs: profiles,
            booruConfigRepository: MemoryBooruConfigRepository(
              configs: profiles,
            ),
          ),
          additionalOverrides: [
            rule34VideoSessionStoreProvider.overrideWithValue(
              _ViewerSessionStore()..session = signed ? session : null,
            ),
            rule34VideoCredentialStoreProvider.overrideWithValue(
              _ViewerCredentials(configured: signed),
            ),
            rule34VideoAccountClientProvider.overrideWith(
              (_, _) => signed
                  ? Rule34VideoAccountClient(account, expectedAccountId: '10')
                  : null,
            ),
            apiRequestCoordinatorProvider.overrideWith((_) => budget),
            faviconDioProvider.overrideWithValue(icons),
            rule34VideoDioProvider.overrideWith((_, _) => dio),
            rule34VideoViewerPreloadClientProvider.overrideWith(
              (_, _) => Rule34VideoClient(pre),
            ),
            rule34VideoMediaDioProvider.overrideWith(
              (_, _) =>
                  createRule34VideoMediaTransport(dio, current: () => true),
            ),
          ],
        );

        // Advance past the origin spacing even when the screen looks settled.
        Future<void> settle() async {
          for (var i = 0; i < 45; i++) {
            await tester.pump(const Duration(milliseconds: 100));
          }
        }

        void expectSource(int id) {
          expect(
            tester
                .widgetList<BooruVideo>(find.byType(BooruVideo))
                .map((video) => video.url),
            ['$id/0.mp4'],
          );
        }

        Future<void> back() async {
          await tester.binding.handlePopRoute();
          await settle();
        }

        final visible = signed ? 'account-visible' : 'public';
        final neighbor = signed ? 'account-preload' : 'preload';
        final related = find.text('Related Videos');
        final clip = find.text('Clip 81');

        await harness.pumpUntilFound(tester, find.byType(PostGridItem));
        final early = signed && short;
        if (!early) await settle();
        expect(events, ['public /latest-updates/']);
        events.clear();
        await tester.tap(find.byType(PostGridItem).first);
        if (early) {
          // Swipe before the queued passive read can take the second slot.
          await harness.pumpUntilFound(tester, find.byType(BooruVideo));
        } else {
          await settle();
        }
        expectSource(18);
        expect(events, [
          '$visible /video/18/sample/',
          if (!early) '$neighbor /video/19/sample/',
        ]);
        events.clear();
        if (signed && !short) {
          await tester.dragFrom(const Offset(194, 688), const Offset(0, -570));
          await settle();
          final firstHeart = find.widgetWithIcon(IconButton, Symbols.favorite);
          expect(firstHeart, findsWidgets);
          expect(
            (tester.widget<IconButton>(firstHeart.last).icon as Icon).fill ?? 0,
            0,
          );
          expect(
            tester
                .widget<VotePostButton>(find.byType(VotePostButton).last)
                .tapAction,
            isNull,
          );
          await tester.dragFrom(const Offset(194, 170), const Offset(0, 620));
          await settle();
          expect(events, isEmpty);
        }
        if (signed || short) {
          await tester.dragFrom(const Offset(340, 424), const Offset(-310, 0));
          await settle();
          expectSource(19);
          expect(events, [
            if (early) '$visible /video/19/sample/',
            if (!short) '$neighbor /video/20/sample/',
          ]);
          if (short) return;
          events.clear();
        }
        final parent = signed ? 19 : 18;
        await tester.dragFrom(const Offset(194, 688), const Offset(0, -570));
        await settle();
        await tester.ensureVisible(related.first);
        await harness.settle(tester);
        expect(events, isEmpty);
        if (signed) {
          final hearts = find.widgetWithIcon(IconButton, Symbols.favorite);
          expect(hearts, findsWidgets);
          for (final heart in tester.widgetList<IconButton>(hearts)) {
            expect((heart.icon as Icon).fill, 1);
          }
          final votes = find.byType(VotePostButton);
          expect(votes, findsWidgets);
          for (final vote in tester.widgetList<VotePostButton>(votes)) {
            expect(vote.tapAction, isNotNull);
            expect(vote.holdAction, isNotNull);
          }
          await tester.ensureVisible(votes.last);
          await settle();
          await tester.tap(votes.last);
          await settle();
          expect(events, ['write /video/19/sample/']);
          expect(tester.widget<VotePostButton>(votes.last).tapAction, isNull);
          await tester.ensureVisible(related.first);
          await settle();
        }
        events.clear();

        await tester.tap(clip.last);
        await settle();
        expectSource(81);
        await back();
        expectSource(parent);
        expect(events, [
          '$visible /video/81/sample/',
          '$neighbor /video/82/sample/',
        ]);
        events.clear();

        await tester.tap(related.last);
        await settle();
        expect(find.byType(BooruVideo), findsNothing);
        await back();
        expectSource(parent);
        expect(events, isEmpty);

        await tester.tap(related.last);
        await settle();
        await tester.tap(clip.last);
        await settle();
        expectSource(81);
        await back();
        await back();
        expectSource(parent);
        expect(events, [
          '$visible /video/81/sample/',
          '$neighbor /video/82/sample/',
        ]);

        if (signed) {
          expect(
            tester
                .widget<VotePostButton>(find.byType(VotePostButton).last)
                .tapAction,
            isNull,
          );
          // A covered, completed neighbor still supplies the next swipe.
          events.clear();
          await tester.dragFrom(const Offset(194, 170), const Offset(0, 620));
          await settle();
          await tester.dragFrom(const Offset(340, 424), const Offset(-310, 0));
          await settle();
          expectSource(20);
          expect(events, ['$neighbor /video/21/sample/']);
          events.clear();
          await tester.dragFrom(const Offset(194, 688), const Offset(0, -570));
          await settle();
          await tester.ensureVisible(related.first);
          await harness.settle(tester);
          final heart = find.widgetWithIcon(IconButton, Symbols.favorite);
          expect((tester.widget<IconButton>(heart.last).icon as Icon).fill, 1);
          await tester.tap(related.last);
          await settle();
          signedTransport.partial = true;
          await tester.pump(const Duration(minutes: 15));
          await back();
          expectSource(20);
          expect(events, ['$visible /video/20/sample/']);
          expect(
            (tester.widget<IconButton>(heart.last).icon as Icon).fill ?? 0,
            0,
          );
          expect(
            tester
                .widget<VotePostButton>(find.byType(VotePostButton).last)
                .tapAction,
            isNull,
          );
          events.clear();
          signedTransport.partial = false;
          await tester.ensureVisible(heart.last);
          await settle();
          await tester.tap(heart.last);
          await settle();
          expect(events, ['$visible /video/20/sample/']);
          expect((tester.widget<IconButton>(heart.last).icon as Icon).fill, 1);
        } else {
          events.clear();
          await tester.tap(related.last);
          await settle();
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.inactive,
          );
          await tester.pump();
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.resumed,
          );
          await settle();
          expect(events, isEmpty);
          await back();
          expectSource(parent);
          expect(events, ['$visible /video/18/sample/']);
        }
      },
    );
  }
}

Rule34VideoSession _viewerSession() => Rule34VideoSession(
  accountId: '10',
  cookies: Rule34VideoSessionCookies(
    member: 'fixture-member',
    phpSession: 'fixture-session',
    csrfToken: 'fixture-csrf',
  ),
);

String _accountMarkup(int id, {required bool partial}) => partial
    ? '<div class="hd-acct"><a class="hd-acct__who" href="/members/10/">Fixture member</a></div>'
    : '''
<div class="hd-acct"><a class="hd-acct__who" href="/members/10/">Fixture member</a></div>
<div class="vp-actions">
  <div class="action_rating rating-container vp-rating">
    <a class="button_rate rate-like vp-btn${id == 18 ? ' voted' : ''}" data-video-id="$id" data-vote="5">Like</a>
    <a class="button_rate rate-dislike vp-btn" data-video-id="$id" data-vote="0">Dislike</a>
    <div class="voters count vp-voters">10</div>
  </div>
  <div class="btn-favourites vp-fav"><ul>
    <li class="${id == 18 ? 'hidden' : ''}"><span><a class="delete button_fav vp-btn${id == 18 ? '' : ' is-on'}" href="#delete" data-fav-type="0" aria-pressed="${id != 18}" data-video-id="$id">Favourited</a></span></li>
    <li class="${id == 18 ? '' : 'hidden'}"><span><a class="button_fav vp-btn" href="#add_to_fav" data-fav-type="0" aria-pressed="${id == 18}" data-video-id="$id">Favourite</a></span></li>
  </ul></div>
</div>
<button class="vp-sticky__btn is-fav is-on">Favourited</button>
''';

class _ViewerSessionStore extends Fake implements Rule34VideoSessionStore {
  Rule34VideoSession? session;

  @override
  bool get isAvailable => true;

  @override
  Future<Rule34VideoSession?> load(String profileId) async => session;
}

class _ViewerCredentials extends Fake implements Rule34VideoCredentialStore {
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
}
