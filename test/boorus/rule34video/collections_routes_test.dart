import 'package:boorusama/boorus/rule34video/account/automatic_sign_in.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show ImageByteFormat;
import 'dart:typed_data';

import 'package:booru_clients/rule34video.dart';
import 'package:boorusama/boorus/rule34video/account/client_provider.dart';
import 'package:boorusama/boorus/rule34video/account/member_page.dart';
import 'package:boorusama/boorus/rule34video/client_provider.dart';
import 'package:boorusama/boorus/rule34video/account/subscriptions_page.dart';
import 'package:boorusama/core/navigation/destination_id.dart';
import 'package:boorusama/core/search/search/widgets.dart';
import 'package:boorusama/core/settings/types.dart';
import 'package:kurumi/kurumi.dart' show KurumiPopupMenuItem, KurumiThemeMode;
import 'package:kurumi/material.dart';
import 'package:boorusama/boorus/rule34video/account/session.dart';
import 'package:boorusama/boorus/rule34video/rule34video_builder.dart';
import 'package:boorusama/boorus/rule34video/rule34video_repository.dart';
import 'package:boorusama/core/http/client/coordination.dart';
import 'package:boorusama/core/http/client/providers.dart';
import 'package:boorusama/core/tags/autocompletes/providers.dart';
import 'package:boorusama/boorus/rule34video/posts.dart';
import 'package:boorusama/core/boorus/booru/types.dart';
import 'package:boorusama/core/boorus/engine/providers.dart';
import 'package:boorusama/core/configs/config/data.dart';
import 'package:boorusama/core/configs/config/types.dart';
import 'package:boorusama/core/configs/manage/providers.dart';
import 'package:boorusama/core/navigation/app_navigation_shell.dart';
import 'package:boorusama/core/navigation/navigation_controller.dart';
import 'package:boorusama/core/posts/listing/types.dart';
import 'package:boorusama/core/posts/listing/src/widgets/timeline_option_selector.dart';
import 'package:boorusama/core/posts/listing/widgets.dart';
import 'package:boorusama/core/posts/post/providers.dart';
import 'package:boorusama/core/posts/post/types.dart';
import 'package:dio/dio.dart';
import 'package:flutter/rendering.dart'
    show RenderParagraph, RenderRepaintBoundary;
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../application/support/fake_booru_backend.dart';
import '../../application/support/headless_app_harness.dart';
import '../../support/boorusama_test_runtime.dart';

final _profile = BooruConfig.fromJson({
  ...BooruConfig.defaultConfig(
    booruType: BooruType.rule34video,
    url: rule34VideoSite.toString(),
    customDownloadFileNameFormat: null,
  ).toJson(),
  'id': '60520c89-4ffa-4035-9d1c-31adfd93aaf7',
});
const _path = '/video/42/fixture/';

void main() {
  testWidgets('Subscription and playlist routes retain and isolate their account state', (
    tester,
  ) async {
    const captures = String.fromEnvironment('SUBSCRIPTIONS_SCREENSHOTS');
    const captureKey = ValueKey('subscriptions-capture');
    if (captures.isNotEmpty) {
      await tester.runAsync(() async {
        final loader = FontLoader('Roboto');
        for (final weight in ['Regular', 'Medium', 'Bold']) {
          final file = File(
            '.fvm/flutter_sdk/bin/cache/artifacts/material_fonts/Roboto-$weight.ttf',
          );
          loader.addFont(
            Future.value(ByteData.sublistView(file.readAsBytesSync())),
          );
        }
        await loader.load();
        for (final (family, asset) in [
          ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
          (
            'packages/material_symbols_icons/MaterialSymbolsOutlined',
            'packages/material_symbols_icons/lib/fonts/MaterialSymbolsOutlined.ttf',
          ),
        ]) {
          final icons = FontLoader(family)
            ..addFont(
              Future.value(
                ByteData.sublistView(
                  File('build/unit_test_assets/$asset').readAsBytesSync(),
                ),
              ),
            );
          await icons.load();
        }
      });
    }

    Future<void> capture(String state) async {
      if (captures.isEmpty) return;
      await tester.pump(const Duration(milliseconds: 220));
      await tester.pump(const Duration(milliseconds: 220));
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(captureKey),
      );
      await tester.runAsync(() async {
        final image = await boundary.toImage(pixelRatio: 2);
        try {
          final data = (await image.toByteData(format: ImageByteFormat.png))!;
          File('$captures/$state.png')
            ..createSync(recursive: true)
            ..writeAsBytesSync(data.buffer.asUint8List());
        } finally {
          image.dispose();
        }
      });
    }

    final backend = FakeBooruBackend();
    final profile = _profile.toBooruConfigData().toBooruConfig(
      id: _profile.id,
    )!;
    final profiles = [backend.config, profile];
    final editableProfiles = _Profiles(profiles);
    const block = rule34VideoSubscriptionsBlock;
    const owner =
        '<div class="hd-acct"><a class="hd-acct__who" href="/members/58/">Synthetic member</a></div>';
    ResponseBody responseBody(
      String body,
      int status, {
      Map<String, List<String>>? headers,
    }) {
      // Keep stream acknowledgement inside the widget test's simulated clock.
      final stream = StreamController<Uint8List>(
        onCancel: () => Future<void>.value(),
        sync: true,
      );
      stream.add(Uint8List.fromList(utf8.encode(body)));
      unawaited(stream.close());
      return ResponseBody(stream.stream, status, headers: headers);
    }

    ResponseBody html(String body) => responseBody(
      body,
      200,
      headers: {
        Headers.contentTypeHeader: ['text/html'],
      },
    );
    ResponseBody json(String body, {int status = 200}) => responseBody(
      body,
      status,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
    String videos(String block, int id, String title, {int count = 1}) =>
        '<section id="$block" data-rdm-total="$count"><div id="${block}_items">'
        '${List.generate(count, (i) {
          final path = '/video/${id + i}/fixture/';
          final name = i == 0 ? title : '$title ${i + 1}';
          return '<div class="item ma-v"><a class="ma-thumb" href="$path"></a> '
              '<a class="ma-v__t" href="$path">$name</a> '
              '<span class="ma-dur">1:05</span></div>';
        }).join()}</div></section>';
    String playlists(
      String block,
      String title, {
      String path = '/playlists/29/fixture/',
    }) =>
        '<div id="${block}_items"><div class="item ma-pl" data-id="29" data-count="1">'
        ' <a class="ma-thumb" href="$path"></a><a class="ma-v__t">$title</a></div></div>';
    String playlistRows(String title) =>
        '<aside id="playlist_view_playlist_view" data-rd-plp-pages="1" data-rd-plp-total="1"><div id="playlist_view_playlist_view_items">'
        ' <div class="item rd-plr" data-rd-vid="7" data-rd-plp-sec="61"><a class="rd-plr__a" href="/video/7/example/?playlist_id=29">'
        ' <span class="rd-plr__t">$title</span></a></div></div></aside>';
    final pendingSubscription = Completer<ResponseBody>();
    final pendingRejection = Completer<ResponseBody>();
    final coldRead = Completer<void>();
    Completer<void>? revisitRead;
    var initialReads = 0;
    var renewalCount = 0;
    var expiredReads = 0;
    var rateLimitNextContinuation = false;
    final superseded = Completer<ResponseBody>();
    var obsoleteCancelled = false;
    var subscribed = false;
    var matchMemberArtist = true;
    final public = _Adapter((options, _) {
      if (rule34VideoAllowsSuggestions(options.uri)) {
        return switch (options.uri.path) {
          '/tag_wiki.php' => json(
            '{"status":"ok","names":{"items":[{"oid":21,"g":"character","n":"Studio Character"}]}}',
          ),
          '/categories_json.php' => json(
            '{"items":[{"id":22,"title":"Studio Category"}]}',
          ),
          '/models_json.php'
              when options.uri.queryParameters['q'] == 'Fixture member' =>
            json(
              matchMemberArtist
                  ? '{"items":[{"id":72,"title":"Fixture member"},{"id":73,"title":"Fixture member extra"}]}'
                  : '{"items":[{"id":73,"title":"Fixture member extra"}]}',
            ),
          '/models_json.php' => json(
            '{"items":[{"id":23,"title":"Studio Artist"}]}',
          ),
          _ => json(
            '{"items":[{"id":12,"title":"Studio Art"},{"id":13,"title":"Studio Motion"}]}',
          ),
        };
      }
      switch (options.uri.path) {
        case '/members/42/':
          return html(
            '<section class="ma-hero" data-rdp-hero data-user-id="42"><h1 id="rdp-name">Fixture member</h1></section> '
            '<dl class="ma-dl"><dt>Joined</dt><dd>2 months ago</dd></dl> '
            '<div class="ma-stats--pub"> '
            '<div class="ma-stat"><b>8</b><span>Videos</span></div> '
            '<div class="ma-stat"><b>427</b><span>Subscribers</span></div> '
            '</div><p class="ma-about">Member biography</p> '
            '${videos('list_videos_uploaded_videos', 43, 'Member upload', count: 8)}',
          );
        case '/members/42/favourites/videos/':
          return html(
            videos('list_videos_favourite_videos', 44, 'Member favorite'),
          );
        case '/members/42/videos/':
          return html(
            videos('list_videos_uploaded_videos', 53, 'Uploader search result'),
          );
        case '/search/':
          expectSync(options.uri.queryParameters['model_ids'], '72');
          return html('''
            <div class="fs-list" data-total="1" id="custom_list_videos_videos_list_search">
              <div id="custom_list_videos_videos_list_search_items">
                <div data-video-card-id="52">
                  <a class="th" href="/video/52/fixture/"></a>
                  <span class="thumb_title">Artist search result</span>
                </div>
              </div>
            </div>
          ''');
        case '/members/42/playlists/':
          return html(
            playlists('list_playlists_created_playlists', 'Fixture playlist'),
          );
        case '/playlists/29/fixture/':
          return html(playlistRows('Playlist video'));
      }
      throw StateError('Unexpected public path');
    });
    final adapter = _Adapter((options, cancelled) {
      switch (options.uri.path) {
        case '/members/42/':
          if (options.method == 'POST') {
            if (subscribed) return pendingRejection.future;
            return pendingSubscription.future;
          }
          return html(
            '$owner<section class="ma-hero" data-rdp-hero data-user-id="42"><div class="subscribe_holder">'
            ' <a ${subscribed ? 'class="hidden"' : ''} data-subscribe-to="user" data-id="42"></a>'
            ' <a ${subscribed ? '' : 'class="hidden"'} data-unsubscribe-to="user" data-id="42"></a>'
            ' </div></section>',
          );
        case '/':
          return html('<main>Account control missing</main>');
        case '/playlist_security.php':
          if (expiredReads == 1) {
            return json(
              '{"status":"failure","error_code":"not_logged_in"}',
              status: 401,
            );
          }
          return json('{"status":"success","csrf_token":"${'a' * 64}"}');
        case '/my/playlists/':
          return html(
            '$owner${playlists('list_playlists_my_created_playlists', 'Account playlist', path: '/my/playlists/29/')}',
          );
        case '/my/playlists/29/':
          return html('''
            $owner
            <section id="list_videos_my_favourite_videos" data-rdm-list="playlist" data-rdm-total="1">
              <form><div id="list_videos_my_favourite_videos_items">
                <div class="item ma-prow" data-video-card-id="7" data-url="/video/7/example/"
                    data-title="Private playlist video" data-dur="61"></div>
              </div></form>
            </section>
          ''');
      }
      expectSync(options.uri.path, rule34VideoSubscriptionsPath);
      final q = options.uri.queryParameters['q'];
      final group = options.uri.queryParameters['groups'];
      final firstPage = !options.uri.queryParameters.containsKey('from');
      if (q == null && group == null && firstPage && ++initialReads == 1) {
        return responseBody(
          '',
          429,
          headers: {
            'retry-after': ['3'],
          },
        );
      }
      if (q == 'failure') return responseBody('', 403);
      if (!firstPage && rateLimitNextContinuation) {
        rateLimitNextContinuation = false;
        return responseBody(
          '',
          429,
          headers: {
            'retry-after': ['8'],
          },
        );
      }
      if (q == 'expired' && ++expiredReads == 1) {
        return responseBody(
          '',
          302,
          headers: {
            'location': ['/?fixture=login'],
          },
        );
      }
      if (q == 'superseded') {
        return Future.any([
          superseded.future,
          cancelled!.then<ResponseBody>((_) {
            obsoleteCancelled = true;
            throw DioException(
              requestOptions: options,
              type: DioExceptionType.cancel,
            );
          }),
        ]);
      }
      final title = q != null
          ? firstPage
                ? 'Title result'
                : 'Continued result'
          : group == '7'
          ? 'Filtered result'
          : 'Fixture video';
      final next = q != null && firstPage
          ? '<nav id="${block}_pagination"><a data-block-id="$block" data-parameters="from:02">Next</a></nav>'
          : '';
      final response = responseBody(
        '''
        <div class="hd-acct"><a class="hd-acct__who" href="/members/58/">Synthetic member</a></div>
        <section id="$block" data-rdm-list="public-subscriptions" data-rdm-total="${q != null
            ? 2
            : group == null
            ? 664
            : 1}">
          <form data-rdx data-groups="7:type:Fixture type"></form>
          <div id="${block}_items"><div class="item ma-v" data-idx="0" data-title="$title" data-dur="${firstPage ? 60 : 59}" data-views="40" data-rating="88">
            <a class="ma-thumb" href="${firstPage ? _path : '/video/45/fixture/'}"></a><a class="ma-v__t" href="$_path">$title</a>
          </div></div>$next
        </section>
        ''',
        200,
        headers: {
          Headers.contentTypeHeader: ['text/html'],
        },
      );
      if (q == null && group == null && firstPage) {
        final wait = initialReads == 2 ? coldRead : revisitRead;
        if (wait != null) return wait.future.then((_) => response);
      }
      return response;
    });
    final savedSession = _testSession();
    final dio = Dio()
      ..httpClientAdapter = createRule34VideoAccountHttpAdapter(
        adapter,
        cookies: savedSession.cookies,
        readCookies: () => savedSession.cookies,
        current: () => true,
      );
    final clock = tester.binding.clock;
    final start = clock.now();
    final coordinator = ApiRequestCoordinator(
      elapsed: () => clock.now().difference(start),
      policy: (_) => const ApiQuotaPolicy(maxInFlight: 1),
    );
    coordinateApiDio(dio, coordinator);
    addTearDown(dio.close);
    addTearDown(coordinator.dispose);
    final publicDio = Dio()..httpClientAdapter = public;
    addTearDown(publicDio.close);
    final history = MemorySearchHistoryRepository();
    final harness = await HeadlessAppHarness.mount(
      tester,
      booruBackend: backend,
      phone: TestPhone.portrait,
      appWrapper: captures.isEmpty
          ? null
          : (app) => RepaintBoundary(key: captureKey, child: app),
      runtime: backend.createRuntime(
        searchHistoryRepository: history,
        settings: Settings.defaultSettings.copyWith(
          themeMode: KurumiThemeMode.dark,
        ),
        configs: profiles,
        booruConfigRepository: MemoryBooruConfigRepository(configs: profiles),
      ),
      additionalOverrides: [
        booruConfigProvider.overrideWith(() => editableProfiles),
        booruBuilderProvider.overrideWith((_, _) => Rule34VideoBuilder()),
        booruPostPresentationProvider.overrideWith(
          (_, _) => Rule34VideoBuilder().postPresentation,
        ),
        originAwarePostRepoProvider(profile).overrideWith(
          (ref) => Rule34VideoRepository(ref: ref).post(profile.search),
        ),
        apiRequestCoordinatorProvider.overrideWithValue(coordinator),
        autocompleteRepoProvider.overrideWith(
          (ref, auth) => Rule34VideoRepository(ref: ref).autocomplete(auth),
        ),
        rule34VideoCredentialStoreProvider.overrideWithValue(
          const _SavedCredentials(),
        ),
        rule34VideoSessionStoreProvider.overrideWithValue(
          _SessionStore(savedSession),
        ),
        rule34VideoAccountClientProvider.overrideWith(
          (_, _) => Rule34VideoAccountClient(dio, expectedAccountId: '58'),
        ),
        rule34VideoAutomaticSignInProvider.overrideWithValue((
          _,
          _,
          current,
          expected,
        ) async {
          expectSync(current(), isTrue);
          expectSync(expected, '58');
          renewalCount++;
          return _testSession();
        }),
        rule34VideoClientProvider.overrideWith(
          (_, _) => Rule34VideoClient(publicDio),
        ),
      ],
    );
    await harness.pumpUntilFound(tester, find.byType(AppNavigationShell));
    await harness.settle(tester);
    final ref = tester.element(find.byType(AppNavigationShell)) as WidgetRef;
    await capture('01-browse');
    final subscription = DestinationId.tool(
      profile.id,
      'rule34video.subscriptions',
    );
    Future<void> openSubscriptions() async {
      await tester.tap(find.byKey(const ValueKey('nav-menu-toggle')));
      final row = find.byKey(
        ValueKey('nav-destination:${subscription.toStorageKey()}'),
      );
      await harness.pumpUntilFound(tester, row);
      await tester.ensureVisible(row);
      await harness.pumpUntilFound(tester, row.hitTestable());
      await tester.tap(row.hitTestable());
    }

    await openSubscriptions();
    await harness.pumpUntil(tester, () => initialReads == 1);
    await tester.pump(const Duration(seconds: 1));
    expect(initialReads, 1);
    expect(find.text('Retry'), findsNothing);
    await harness.pumpUntil(tester, () => initialReads == 2);
    expect(find.text('Retry'), findsNothing);
    coldRead.complete();
    final page = find.byType(Rule34VideoSubscriptionsPage);
    final card = find.descendant(of: page, matching: find.byType(PostGridItem));
    await harness.pumpUntilFound(tester, card);
    expect(
      find.descendant(of: page, matching: find.text('Subscriptions')),
      findsOneWidget,
    );
    await harness.settle(tester);
    Finder video(String title) => find.byWidgetPredicate(
      (w) =>
          w is PostGridItem &&
          w.post.booruData is Rule34VideoPostData &&
          (w.post.booruData as Rule34VideoPostData).title == title,
    );
    expect(video('Fixture video'), findsOneWidget);
    await capture('02-subscriptions');
    expect(
      adapter.requests.map((request) => request.uri).toList(),
      hasLength(2),
    );
    expect(find.text('664 Results'), findsOneWidget);
    expect(find.text('1 post'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('nav-shortcut-browse')));
    await harness.settle(tester);
    final revisiting = revisitRead = Completer<void>();
    await openSubscriptions();
    await harness.pumpUntil(tester, () => initialReads == 3);
    expect(video('Fixture video'), findsOneWidget);
    revisiting.complete();
    revisitRead = null;
    await harness.settle(tester);
    await capture('02b-subscriptions-revisited');
    final sortMenu = find.byType(
      TimelineOptionSelector<Rule34VideoSubscriptionSort>,
    );
    Finder choice(String label) =>
        find.widgetWithText(KurumiPopupMenuItem, label).hitTestable();
    await tester.tap(sortMenu.hitTestable());
    await harness.pumpUntilFound(tester, choice('Oldest'));
    for (final (label, icon) in [
      ('Newest', Icons.schedule),
      ('Oldest', Icons.history),
      ('Most viewed', Icons.visibility_outlined),
      ('Top rated', Icons.star_outline),
      ('Longest', Icons.timelapse),
      ('Title A–Z', Icons.sort_by_alpha),
    ]) {
      expect(
        find.descendant(
          of: find.widgetWithText(KurumiPopupMenuItem, label),
          matching: find.byIcon(icon),
        ),
        findsOneWidget,
      );
    }
    await capture('09-sort-menu');
    await tester.tap(choice('Oldest'));
    await harness.settle(tester);
    expect(adapter.requests, hasLength(3));
    final navigator = Navigator.of(tester.element(page));
    navigator.push<void>(
      MaterialPageRoute(
        builder: (_) =>
            const Scaffold(body: Center(child: Text('Covering route'))),
      ),
    );
    await harness.pumpUntilFound(
      tester,
      find.text('Covering route').hitTestable(),
    );
    navigator.pop();
    await harness.settle(tester);
    await harness.pumpUntilFound(tester, video('Fixture video'));
    expect(adapter.requests, hasLength(3));

    final searchOptions = find.byTooltip('Search Options');
    await harness.pumpUntilFound(tester, searchOptions.hitTestable());
    await tester.tap(searchOptions.hitTestable());
    await harness.pumpUntilFound(
      tester,
      find.text('Characters').hitTestable(),
    );
    expect(find.text('Filter'), findsNothing);
    expect(find.text('Tags').hitTestable(), findsOneWidget);
    await capture('03-search-options');
    await tester.tap(find.text('Characters').hitTestable());
    final characterInput = find.widgetWithText(TextField, 'Find a filter');
    await harness.pumpUntilFound(tester, characterInput.hitTestable());
    await tester.enterText(characterInput, 'studio');
    await harness.pumpUntilFound(
      tester,
      find.text('Studio Character').hitTestable(),
    );
    expect(find.text('Studio Art'), findsNothing);
    await tester.tap(find.byType(CloseButton).hitTestable());
    await harness.settle(tester);
    await tester.tap(find.text('Tags').hitTestable());
    final filterInput = find.widgetWithText(TextField, 'Find a filter');
    await harness.pumpUntilFound(tester, filterInput.hitTestable());
    await tester.enterText(filterInput, 'studio');
    await harness.pumpUntilFound(tester, find.text('Studio Art').hitTestable());
    await capture('04-keyboard-and-suggestions');
    expect(harness.keyboard.isShown, isTrue);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    harness.keyboard
      ..phone = TestPhone.smallPortrait
      ..apply();
    await harness.settle(tester);
    final done = find.widgetWithText(FilledButton, 'Done');
    expect(
      harness.keyboard.coveredTargets({
        'Done': done,
        'Filter search': filterInput,
      }),
      isEmpty,
    );
    expect(tester.takeException(), isNull);
    await capture('04b-narrow-keyboard-large-text');
    tester.platformDispatcher.clearTextScaleFactorTestValue();
    harness.keyboard
      ..phone = TestPhone.portrait
      ..apply();
    await harness.settle(tester);

    await tester.tap(find.text('Studio Art').hitTestable());
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();
    expect(find.text('Match all'), findsNothing);
    await tester.enterText(filterInput, 'studio');
    await harness.pumpUntilFound(
      tester,
      find.text('Studio Motion').hitTestable(),
    );
    await tester.tap(find.text('Studio Motion').hitTestable());
    FocusManager.instance.primaryFocus?.unfocus();
    await harness.settle(tester);
    expect(find.text('Match all'), findsOneWidget);
    await capture('05-selected-filters');
    await tester.tap(find.byType(CloseButton).hitTestable());
    await harness.pumpUntilFound(tester, find.text('Type').hitTestable());
    expect(find.text('Studio Art'), findsNothing);
    await tester.tap(find.text('Type').hitTestable());
    await harness.pumpUntilFound(
      tester,
      find.text('Fixture type').hitTestable(),
    );
    await tester.tap(find.text('Fixture type').hitTestable());
    await harness.pumpUntilFound(tester, done.hitTestable());
    await tester.tap(done.hitTestable());
    await harness.pumpUntil(
      tester,
      () => adapter.requests.any((r) => r.uri.queryParameters['groups'] == '7'),
    );
    await harness.pumpUntilFound(tester, find.text('Apply (1)').hitTestable());
    final count = adapter.requests.length;
    await tester.tap(find.text('Apply (1)'));
    await harness.pumpUntilFound(tester, video('Filtered result'));
    expect(adapter.requests.length, count);

    final mainInput = find.descendant(
      of: page,
      matching: find.byType(TextField),
    );
    await tester.enterText(mainInput, 'studio');
    await harness.pumpUntilFound(tester, find.text('Studio Art').hitTestable());
    await capture('07-search-bar-suggestions');
    for (final (tab, label) in [
      ('Character', 'Studio Character'),
      ('Category', 'Studio Category'),
      ('Artist', 'Studio Artist'),
      ('Tag', 'Studio Art'),
    ]) {
      final chip = find.widgetWithText(ChoiceChip, tab);
      await harness.pumpUntilFound(tester, chip);
      await tester.ensureVisible(chip);
      await harness.pumpUntilFound(tester, chip.hitTestable());
      await tester.tap(chip.hitTestable());
      await harness.pumpUntilFound(tester, find.text(label).hitTestable());
    }
    await tester.enterText(mainInput, 'title words artist:studio');
    await harness.pumpUntilFound(
      tester,
      find.text('Studio Artist').hitTestable(),
    );
    await tester.tap(find.text('Studio Artist').hitTestable());
    await harness.pumpUntil(
      tester,
      () => adapter.requests.any(
        (r) =>
            r.uri.queryParameters['q'] == 'title words' &&
            r.uri.queryParameters['model_ids'] == '23',
      ),
    );

    final search = InheritedSearchPageController.of(
      tester.element(find.byType(BooruSearchBar).first),
    );
    void searchFor(String value) {
      search.tagsController.clear();
      search.updateQuery(value);
      search.submit(value);
      search.commitSelection();
    }

    searchFor('failure');
    await harness.pumpUntilFound(tester, find.text('Retry').hitTestable());
    expect(
      adapter.requests.where((r) => r.uri.queryParameters['q'] == 'failure'),
      hasLength(1),
    );
    expect(find.text('Load More'), findsNothing);
    await capture('06-error');

    searchFor('expired');
    await harness.pumpUntilFound(tester, video('Title result'));
    expect(
      history.historiesForTest,
      isEmpty,
      reason: 'Subscription searches are site-local',
    );
    expect(renewalCount, 1);
    expect(expiredReads, greaterThanOrEqualTo(2));
    searchFor('superseded');
    await harness.pumpUntil(
      tester,
      () => adapter.requests.any(
        (r) => r.uri.queryParameters['q'] == 'superseded',
      ),
    );
    searchFor(
      'plain title tag:#12="Fixture Tag" -category:#13="Fixture Category" artist:#14="Fixture Artist" type:7',
    );
    await harness.pumpUntilFound(tester, video('Title result'));
    await harness.pumpUntil(tester, () => obsoleteCancelled);
    superseded.complete(html(owner));
    const filters = {
      'q': 'plain title',
      'tag_ids': 'all,12',
      'category_ids': '-13',
      'model_ids': '14',
      'groups': '7',
    };
    expect(
      adapter.requests
          .firstWhere((r) => r.uri.queryParameters['q'] == 'plain title')
          .uri
          .queryParameters,
      filters,
    );
    final durationMenu = find.byType(
      TimelineOptionSelector<Rule34VideoSubscriptionDuration>,
    );
    await tester.ensureVisible(durationMenu);
    await harness.pumpUntilFound(tester, durationMenu.hitTestable());
    await tester.tap(durationMenu.hitTestable());
    await harness.pumpUntilFound(tester, choice('Under 1 min'));
    await tester.tap(choice('Under 1 min'));
    await harness.pumpUntilFound(tester, video('Continued result'));
    expect(video('Title result'), findsNothing);
    expect(
      find.textContaining(
        RegExp('results|videos? loaded', caseSensitive: false),
      ),
      findsNothing,
    );
    await capture('08-duration-filter');
    expect(adapter.requests.last.uri.queryParameters, {
      ...filters,
      'from': '2',
      'mode': 'async',
      'function': 'get_block',
      'block_id': block,
      'sort_by': '',
    });
    await harness.settle(tester);
    final grid = tester
        .widget<PostGrid<Post>>(
          find.descendant(of: page, matching: find.byType(PostGrid<Post>)),
        )
        .controller;
    grid.setPageMode(PageMode.paginated);
    await harness.pumpUntil(tester, () => !grid.refreshing);
    expect(grid.pageMode, PageMode.paginated);
    expect(grid.errors.value, isNull);
    if (grid.page == 1) {
      await harness.pumpUntilComplete(tester, grid.goToNextPage());
    }
    await harness.pumpUntilFound(tester, video('Continued result'));
    expect(grid.page, 2);
    final requestsBeforeSort = adapter.requests.length;
    await tester.ensureVisible(sortMenu);
    await tester.tap(sortMenu.hitTestable());
    await harness.pumpUntilFound(tester, choice('Newest'));
    await tester.tap(choice('Newest'));
    await harness.pumpUntilFound(tester, video('Continued result'));
    expect(grid.page, 2);
    expect(adapter.requests.length, requestsBeforeSort);

    await harness.pumpUntilComplete(tester, grid.goToPreviousPage());
    rateLimitNextContinuation = true;
    await harness.pumpUntilComplete(tester, grid.goToNextPage());
    expect(grid.page, 2);
    expect(grid.hasNextPage(), isFalse);
    final retryPage = find.text('Retry').hitTestable();
    await harness.pumpUntilFound(tester, retryPage);
    await tester.pump(const Duration(seconds: 8));
    await tester.tap(retryPage);
    await harness.pumpUntilFound(tester, video('Continued result'));
    expect(grid.page, 2);
    expect(adapter.requests.last.uri.queryParameters['from'], '2');

    openRule34VideoMember(tester.element(page), profile, 42, 'Fixture member');
    await harness.pumpUntilFound(tester, video('Member upload'));
    expect(find.text('Fixture member'), findsOneWidget);
    final titleInToolbar = find.descendant(
      of: find.byType(KurumiAppBar),
      matching: find.text('Fixture member'),
    );
    expect(titleInToolbar, findsNothing);
    expect(find.text('Member biography'), findsOneWidget);
    expect(find.text('427 subscribers'), findsOneWidget);
    expect(find.text('Videos 8'), findsOneWidget);
    expect(find.text('Member upload'), findsOneWidget);
    expect(find.text('8 posts'), findsNothing);
    expect(
      find.byType(PostGridConfigIconButton<Post>).hitTestable(),
      findsOneWidget,
    );
    expect(find.text('Follow'), findsOneWidget);
    await harness.pumpUntilFound(tester, find.text('Subscribe').hitTestable());
    final searchArtist = find
        .byWidgetPredicate(
          (widget) =>
              widget is IconButton &&
              widget.tooltip == 'Search' &&
              widget.onPressed != null,
        )
        .hitTestable();
    expect(searchArtist, findsOneWidget);
    await capture('10-member-videos');

    final about = find.text('About').hitTestable();
    expect(find.text('2 months ago'), findsNothing);
    await tester.tap(about);
    await harness.pumpUntilFound(
      tester,
      find.text('2 months ago').hitTestable(),
    );
    await capture('11-member-about');
    await tester.tap(about);
    await harness.settle(tester);
    expect(find.text('2 months ago'), findsNothing);

    final memberScroll = find.ancestor(
      of: video('Member upload').hitTestable(),
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is Scrollable && widget.axisDirection == AxisDirection.down,
      ),
    );
    final position = tester.state<ScrollableState>(memberScroll).position;
    position.jumpTo(300);
    await harness.pumpUntilFound(tester, titleInToolbar.hitTestable());
    expect(find.text('Videos 8').hitTestable(), findsOneWidget);
    await capture('12-member-scrolled');
    position.jumpTo(0);
    await harness.settle(tester);
    expect(titleInToolbar, findsNothing);

    tester.platformDispatcher.textScaleFactorTestValue = 2;
    harness.keyboard
      ..phone = TestPhone.smallPortrait
      ..apply();
    await harness.settle(tester);
    expect(find.text('Follow').hitTestable(), findsOneWidget);
    final subscribeLabel = find.text('Subscribe');
    if (subscribeLabel.hitTestable().evaluate().isEmpty) {
      await tester.ensureVisible(subscribeLabel);
    }
    await harness.pumpUntilFound(tester, subscribeLabel.hitTestable());
    if (captures.isNotEmpty) {
      expect(
        tester.renderObject<RenderParagraph>(subscribeLabel).didExceedMaxLines,
        isFalse,
      );
    }
    expect(tester.takeException(), isNull);
    await capture('13-member-narrow');
    tester.platformDispatcher.clearTextScaleFactorTestValue();
    position.jumpTo(0);
    harness.keyboard
      ..phone = TestPhone.largeLandscape
      ..apply();
    await harness.settle(tester);
    expect(find.text('Fixture member').hitTestable(), findsOneWidget);
    expect(find.text('Subscribe').hitTestable(), findsOneWidget);
    expect(video('Member upload').hitTestable(), findsOneWidget);
    expect(
      public.requests.where((r) => r.uri.path == '/members/42/videos/'),
      isEmpty,
    );
    expect(
      tester.getCenter(find.text('Follow').hitTestable()).dx,
      lessThan(tester.getCenter(find.text('Videos 8').hitTestable()).dx),
    );
    expect(tester.takeException(), isNull);
    await capture('14-member-wide');
    harness.keyboard
      ..phone = TestPhone.portrait
      ..apply();
    await harness.settle(tester);
    position.jumpTo(0);
    await harness.settle(tester);

    Future<void> checkCreatorSearch(String result) async {
      await tester.tap(searchArtist);
      final resultCard = video(result).hitTestable();
      await harness.pumpUntilFound(tester, resultCard);
      final searchRoute = find.ancestor(
        of: resultCard,
        matching: find.byType(SearchPage),
      );
      expect(searchRoute, findsOneWidget);
      if (matchMemberArtist) {
        expect(
          find.descendant(
            of: searchRoute,
            matching: find.textContaining(
              RegExp(r'^Fixture member\s*$'),
              findRichText: true,
            ),
          ),
          findsOneWidget,
        );
        await capture('15-member-search-results');
      }
      Navigator.of(tester.element(searchRoute)).pop();
      await harness.settle(tester);
      await harness.pumpUntilFound(tester, searchArtist);
      await harness.pumpUntilFound(
        tester,
        video('Member upload').hitTestable(),
      );
    }

    await checkCreatorSearch('Artist search result');
    matchMemberArtist = false;
    await checkCreatorSearch('Uploader search result');

    await tester.tap(find.text('Subscribe').hitTestable());
    await harness.pumpUntil(
      tester,
      () => adapter.requests.any((r) => r.method == 'POST'),
    );
    expect(find.text('Subscribed'), findsOneWidget);
    Future<void> tapTab(String name) async {
      await harness.settle(tester);
      final label = find.descendant(
        of: find.byType(TabBar),
        matching: find.text(name),
      );
      final target = label.hitTestable();
      if (target.evaluate().isEmpty) await tester.ensureVisible(label);
      await harness.pumpUntilFound(tester, target);
      await tester.tap(target);
    }

    await tapTab('Favorites');
    await harness.pumpUntilFound(tester, video('Member favorite'));
    expect(find.text('Subscribed'), findsOneWidget);
    expect(
      adapter.requests.where(
        (r) => r.uri.path == '/members/42/' && r.method == 'GET',
      ),
      hasLength(1),
    );
    subscribed = true;
    pendingSubscription.complete(json('{"status":"success"}'));
    await harness.settle(tester);
    await tester.tap(find.text('Subscribed').hitTestable());
    await harness.pumpUntil(
      tester,
      () => adapter.requests.where((r) => r.method == 'POST').length == 2,
    );
    expect(find.text('Subscribe'), findsOneWidget);
    pendingRejection.complete(json('{"status":"failure"}'));
    await harness.pumpUntilFound(tester, find.text('Subscribed').hitTestable());
    await tapTab('Videos 8');
    await harness.pumpUntilFound(tester, video('Member upload'));
    await tapTab('Favorites');
    await harness.pumpUntilFound(tester, video('Member favorite'));
    expect(
      public.requests.where(
        (r) => r.uri.path == '/members/42/favourites/videos/',
      ),
      hasLength(1),
    );
    await tapTab('Playlists');
    await harness.pumpUntilFound(
      tester,
      find.text('Fixture playlist').hitTestable(),
    );
    await tester.tap(find.text('Fixture playlist').hitTestable());
    await harness.pumpUntilFound(tester, video('Playlist video'));
    editableProfiles.replace(
      BooruConfig.fromJson({
        ...profile.toJson(),
        'ratingFilter': 'hideExplicit',
      }),
    );
    await harness.settle(tester);
    expect(video('Playlist video'), findsNothing);
    editableProfiles.replace(profile);
    await harness.pumpUntilFound(tester, video('Playlist video'));
    final selectedPlaylists = ref
        .read(navigationControllerProvider.notifier)
        .selectDestination(
          DestinationId.tool(profile.id, 'rule34video.playlists'),
        );
    expect(await harness.pumpUntilComplete(tester, selectedPlaylists), isTrue);
    await harness.pumpUntilFound(
      tester,
      find.text('Account playlist').hitTestable(),
    );
    await tester.tap(find.text('Account playlist').hitTestable());
    await harness.pumpUntilFound(tester, video('Private playlist video'));
    expect(adapter.requests.last.uri.path, '/my/playlists/29/');
    final reads = adapter.requests.length;
    ref
        .read(rule34VideoCredentialAccountProvider(profile.id).notifier)
        .updateAccount('59');
    await harness.settle(tester);
    expect(video('Private playlist video'), findsNothing);
    expect(adapter.requests.length, reads);
  });
}

class _Profiles extends BooruConfigNotifier {
  _Profiles(List<BooruConfig> profiles) : super(initialConfigs: profiles);

  void replace(BooruConfig profile) {
    state = [
      for (final config in state)
        if (config.id == profile.id) profile else config,
    ];
  }
}

Rule34VideoSession _testSession() => Rule34VideoSession(
  accountId: '58',
  cookies: Rule34VideoSessionCookies(
    member: 'synthetic-member',
    phpSession: 'synthetic-session',
    csrfToken: 'synthetic-csrf',
  ),
);

class _Adapter implements HttpClientAdapter {
  _Adapter(this.respond);

  final FutureOr<ResponseBody> Function(RequestOptions, Future<void>?) respond;
  final requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return respond(options, cancelFuture);
  }

  @override
  void close({bool force = false}) {}
}

class _SessionStore implements Rule34VideoSessionStore {
  _SessionStore(this.session);
  Rule34VideoSession? session;

  @override
  bool get isAvailable => true;

  @override
  Future<Rule34VideoSession?> load(String profileId) async => session;

  @override
  Future<void> save(String profileId, Rule34VideoSession session) async =>
      this.session = session;

  @override
  Future<void> remove(String profileId) async => session = null;
}

class _SavedCredentials implements Rule34VideoCredentialStore {
  const _SavedCredentials();

  @override
  bool get isAvailable => true;

  @override
  Future<Rule34VideoSavedLogin?> load(String id) async => id == _profile.id
      ? (
          login: const Rule34VideoLoginCredentials('fixture', 'fixture-secret'),
          accountId: '58',
        )
      : null;

  @override
  Future<void> remove(String id) => Future.value();

  @override
  Future<void> save(
    String id,
    Rule34VideoLoginCredentials login,
    String accountId,
  ) => throw UnsupportedError('Credentials are unavailable in this fixture.');
}
