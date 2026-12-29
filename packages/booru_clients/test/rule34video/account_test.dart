import 'dart:async';
import 'dart:typed_data';

import 'package:booru_clients/rule34video.dart';
import 'package:coreutils/coreutils.dart';
import 'package:dio/dio.dart';
import 'package:test/test.dart';

void main() {
  late _FixtureAdapter adapter;
  late Dio dio;
  late Rule34VideoAccountClient client;

  setUp(() {
    adapter = _FixtureAdapter();
    dio = Dio()..httpClientAdapter = adapter;
    client = Rule34VideoAccountClient(dio, expectedAccountId: '7');
  });
  tearDown(() => dio.close(force: true));

  test(
    'identity comes from the account control and is pinned to its owner',
    () async {
      adapter.respond = (_) => _response(_account);
      expect((await client.identity()).accountId, '7');
      expect(adapter.requests.single.uri, rule34VideoSite);
      expect(
        adapter.requests.single.headers['Referer'],
        rule34VideoSite.toString(),
      );
      expect(adapter.requests.single.followRedirects, isFalse);

      adapter.respond = (_) =>
          _response(_account.replaceFirst('/members/7/', '/members/8/'));
      await expectLater(
        client.identity(),
        throwsA(isA<Rule34VideoSessionExpiredException>()),
      );

      adapter.respond = (_) =>
          _response('<main><a href="/members/7/">Ordinary link</a></main>');
      await expectLater(client.identity(), throwsFormatException);

      adapter.respond = (_) =>
          _response('<header><a href="/login/">Sign in</a></header>');
      await expectLater(
        client.identity(),
        throwsA(isA<Rule34VideoSessionExpiredException>()),
      );
    },
  );

  test(
    'private collection homepage redirect distinguishes expiry from other errors',
    () async {
      var accountActive = false;
      adapter.respond = (request) => switch (request.uri.path) {
        '/' => _response(
          accountActive ? _account : '<main>Account control missing</main>',
        ),
        '/playlist_security.php' => _response(
          '{"status":"failure","error_code":"not_logged_in"}',
          status: 401,
          json: true,
        ),
        _ => _response('', status: 302, location: '/?fixture=login'),
      };
      await expectLater(
        client.subscriptions(
          page: 2,
          query: 'title',
          filters: const Rule34VideoFilters(),
        ),
        throwsA(isA<Rule34VideoSessionExpiredException>()),
      );
      expect(adapter.requests.map((request) => request.uri.path), [
        rule34VideoSubscriptionsPath,
        '/',
        rule34VideoPlaylistSecurityPath,
      ]);
      expect(adapter.requests[1].uri, rule34VideoSite);
      adapter.requests.clear();
      accountActive = true;
      await expectLater(client.playlists(page: 1), throwsFormatException);
      expect(adapter.requests.map((request) => request.uri.path), [
        '/my/playlists/',
        '/',
        '/my/playlists/',
      ]);
      adapter.requests.clear();
      adapter.respond = (_) => _response('', status: 503);
      await expectLater(
        client.playlists(page: 1),
        throwsA(isA<DioException>()),
      );
      expect(adapter.requests.single.uri.path, '/my/playlists/');
    },
  );

  for (final (label, firstResponse) in [
    (
      'homepage redirect',
      () => _response('', status: 302, location: '/?discard=this'),
    ),
    ('missing account header', () => _response('<main>Loading</main>')),
  ]) {
    test(
      'first Subscriptions read retries a $label after verifying its owner',
      () async {
        const block = rule34VideoSubscriptionsBlock;
        var reads = 0;
        adapter.respond = (request) {
          if (request.uri == rule34VideoSite) return _response(_account);
          expect(request.uri.path, rule34VideoSubscriptionsPath);
          if (++reads == 1) return firstResponse();
          return _response(
            '$_account <section id="$block" data-rdm-list="public-subscriptions" '
            'data-rdm-total="0"><div id="${block}_items"></div></section>',
          );
        };
        final page = await client.subscriptions(
          page: 1,
          query: '',
          filters: const Rule34VideoFilters(),
        );
        expect(page.total, 0);
        expect(adapter.requests.map((request) => request.uri), [
          rule34VideoSite.resolve(rule34VideoSubscriptionsPath),
          rule34VideoSite,
          rule34VideoSite.resolve(rule34VideoSubscriptionsPath),
        ]);
        expect(
          adapter.requests.every((request) => !request.followRedirects),
          isTrue,
        );
      },
    );
  }

  test(
    'private playlist reads replay a homepage redirect once after verification',
    () async {
      const path = '/my/playlists/';
      var reads = 0;
      adapter.respond = (request) {
        if (request.uri.path == '/') return _response(_account);
        expect(request.uri.path, path);
        return ++reads == 1
            ? _response('', status: 302, location: '/')
            : _response(
                '$_account<div id="list_playlists_my_created_playlists_items"></div>',
              );
      };
      final result = await client.playlists(page: 1);
      expect(result.items, isEmpty);
      expect(adapter.requests.map((request) => request.uri.path), [
        path,
        '/',
        path,
      ]);
    },
  );

  test(
    'owned playlist resolves numeric private links and loads its rows with the same owner',
    () async {
      const block = 'list_videos_my_favourite_videos';
      const path = '/my/playlists/29/';
      var wrongOwner = false;
      adapter.respond = (request) {
        if (request.uri.path == '/my/playlists/') {
          return _response('''
          $_account<div id="list_playlists_my_created_playlists_items">
          <a class="ma-newcard" href="/create-playlist/">New playlist</a>
          <div class="item ma-pl" data-id="29" data-title="List" data-count="2" data-public-url="/playlists/29/public/">
           <a class="ma-thumb" href="$path"></a></div>
          <div class="item ma-pl" data-id="30" data-title="Wrong ID"><a class="ma-thumb" href="$path"></a></div>
          </div>
        ''');
        }
        final next = request.uri.hasQuery;
        expect(request.uri.path, path);
        if (next) {
          expect(request.uri.queryParameters, {'from_my_fav_videos': '2'});
        }
        final owner = wrongOwner
            ? _account.replaceFirst('/members/7/', '/members/8/')
            : _account;
        return _response('''
        $owner<section id="$block" data-rdm-list="playlist" data-rdm-total="2">
        <form id="${block}_playlist_order_form"><div id="${block}_items" class="ma-list ma-list--pl">
        <div class="item ma-prow" data-video-card-id="${next ? 8 : 9}" data-title="Fixture video" data-dur="62"
            data-url="/video/${next ? 8 : 9}/fixture/" data-playlist-video-id="41">
          <img class="thumb" data-src="/contents/videos_screenshots/9.jpg"></div>
        </div></form>
        ${next ? '' : '<nav class="ma-pager"><a rel="next" href="?from_my_fav_videos=2">Next</a></nav>'}
        </section>
      ''');
      };
      final playlist = (await client.playlists(page: 1)).items.single;
      expect(playlist.path, path);
      final first = await client.playlistVideos(playlist, page: 1);
      expect(first.hasMore, isTrue);
      expect(first.items.single.detailPath, '/video/9/fixture/');
      expect(first.items.single.durationSeconds, 62);
      expect(
        first.items.single.thumbnail?.path,
        '/contents/videos_screenshots/9.jpg',
      );
      final second = await client.playlistVideos(playlist, page: 2);
      expect(second.items.single.id, 8);
      expect(second.hasMore, isFalse);
      wrongOwner = true;
      await expectLater(
        client.playlistVideos(playlist, page: 2),
        throwsA(isA<Rule34VideoSessionExpiredException>()),
      );
      for (final request in adapter.requests) {
        expect(
          rule34VideoAccountRequest(uri: request.uri, method: 'GET'),
          Rule34VideoAccountRequest.playlists,
        );
        expect(rule34VideoAllowsCollection(request.uri), isFalse);
      }
    },
  );

  test('owned playlist empty markup returns an empty grid', () async {
    adapter.respond = (_) => _response(
      '$_account<section id="list_videos_my_favourite_videos" data-rdm-list="playlist" data-rdm-total="0"></section>',
    );
    const playlist = Rule34VideoPlaylist(
      id: 29,
      path: '/my/playlists/29/',
      title: 'Empty',
    );
    final page = await client.playlistVideos(playlist, page: 1);
    expect(page.items, isEmpty);
    expect(page.hasMore, isFalse);
  });

  test('member uploads use the scoped public listing and its forward page', () async {
    adapter.respond = (_) => _response(
      '<div id="list_videos_uploaded_videos_items">'
      '<article class="item ma-v"><a class="ma-thumb" href="/video/2/one/"></a></article></div>'
      '<div id="list_videos_uploaded_videos_pagination">'
      '<a data-block-id="list_videos_uploaded_videos" data-parameters="sort_by:;from_videos:2" href="#videos">Next</a></div>'
      '<div id="list_videos_other_items">'
      '<article class="item ma-v"><a class="ma-thumb" href="/video/3/two/"></a></article></div>',
    );
    final uploader = Rule34VideoClient(dio);
    final first = await uploader.memberUploads(7, page: 1);
    final second = await uploader.memberUploads(7, page: 2);
    expect(first.items.map((item) => item.id), [2]);
    expect(first.hasMore, isTrue);
    expect(second.hasMore, isFalse);
    expect(adapter.requests.last.uri.queryParameters, {'from_videos': '2'});
    expect(rule34VideoAllowsMemberUploads(adapter.requests.last.uri), isTrue);
  });

  test(
    'Subscriptions applies signed filters and continues the same search',
    () async {
      const block = rule34VideoSubscriptionsBlock;
      adapter.respond = (request) {
        final continuation = request.uri.queryParameters.containsKey('from');
        return _response('''
        ${continuation ? '' : _account}
        <section id="$block" data-rdm-list="public-subscriptions" data-rdm-total="4">
          <form data-rdx data-groups="3:type:Fixture type"></form>
          <div id="${block}_items">
            <div class="item ma-v" data-idx="0" data-title="Example" data-dur="60" data-views="40" data-rating="88">
              <a class="ma-thumb" href="/video/${continuation ? 3 : 2}/example/"></a>
            </div>
          </div>
          ${continuation ? '' : '<nav id="${block}_pagination"><a data-block-id="$block" data-parameters="from:02">Next</a></nav>'}
        </section>
      ''');
      };
      const filters = Rule34VideoFilters(
        includeTags: {12},
        excludeTags: {30},
        includeCategories: {42},
        includeArtists: {50},
        excludeArtists: {51},
        typeIds: {3},
      );
      final first = await client.subscriptions(
        page: 1,
        query: 'plain title',
        filters: filters,
      );
      final next = await client.subscriptions(
        page: 2,
        query: 'plain title',
        filters: filters,
      );
      const fields = {
        'q': 'plain title',
        'tag_ids': 'all,12,-30',
        'category_ids': 'all,42',
        'model_ids': '50,-51',
        'groups': '3',
      };
      expect(first.hasMore, isTrue);
      expect(next.hasMore, isFalse);
      expect(first.total, 4);
      expect(first.videoTypes.single.label, 'Fixture type');
      expect(first.items.single.listingDurationSeconds, 60);
      expect(first.items.single.views, 40);
      expect(first.items.single.rating, 88);
      expect(next.items.single.id, 3);
      expect(adapter.requests.first.uri.queryParameters, fields);
      expect(adapter.requests.last.uri.queryParameters, {
        ...fields,
        'from': '2',
        'mode': 'async',
        'function': 'get_block',
        'block_id': block,
        'sort_by': '',
      });
      expect(rule34VideoAllowsSubscriptions(adapter.requests.last.uri), isTrue);
      final wrongBlock = adapter.requests.last.uri.replace(
        queryParameters: {
          ...adapter.requests.last.uri.queryParameters,
          'block_id': 'other_block',
        },
      );
      expect(rule34VideoAllowsSubscriptions(wrongBlock), isFalse);
    },
  );

  test(
    'Subscriptions distinguishes empty search from sign-out or a different account',
    () async {
      const empty =
          '<section id="$rule34VideoSubscriptionsBlock" '
          'data-rdm-list="public-subscriptions" data-rdm-total="0"><div class="ma-empty"></div></section>';
      Future<Rule34VideoPage> fetch() => client.subscriptions(
        page: 1,
        query: '',
        filters: const Rule34VideoFilters(),
      );
      adapter.respond = (_) => _response('$_account$empty');
      expect((await fetch()).items, isEmpty);
      adapter.respond = (_) => _response(
        '${_account.replaceFirst('/members/7/', '/members/8/')}$empty',
      );
      await expectLater(
        fetch(),
        throwsA(isA<Rule34VideoSessionExpiredException>()),
      );
      adapter.respond = (_) =>
          _response('<header><a href="/login/">Sign in</a></header>');
      await expectLater(
        fetch(),
        throwsA(isA<Rule34VideoSessionExpiredException>()),
      );
    },
  );

  test(
    'Member actions pin the target and use the website form token',
    () async {
      const member =
          '<div class="ma-hero" data-rdp-hero data-user-id="9">'
          '<div class="subscribe_holder">'
          '<a data-subscribe-to="user" data-id="9"></a>'
          '<a data-unsubscribe-to="user" data-id="9" class="hidden"></a>'
          '</div></div>';
      final token = 'a' * 64;
      adapter.respond = (request) =>
          switch ((request.uri.path, request.method)) {
            ('/members/9/', 'GET') => _response('$_account$member'),
            ('/playlist_security.php', 'GET') => _response(
              '{"status":"success","csrf_token":"$token"}',
              json: true,
            ),
            _ => _response('{"status":"success"}', json: true),
          };
      expect(await client.subscriptionState(9), isFalse);
      await client.setSubscription(9, true);
      final request = adapter.requests.last;
      expect(request.uri.path, '/members/9/');
      expect(request.uri.hasQuery, isFalse);
      expect(request.headers[rule34VideoPlaylistCsrfHeader], token);
      expect(request.data, {
        'mode': 'async',
        'format': 'json',
        'action': 'subscribe',
        'subscribe_user_id': '9',
      });
      expect(
        rule34VideoAccountRequest(
          uri: request.uri,
          method: 'POST',
          data: request.data,
        ),
        Rule34VideoAccountRequest.subscriptionMutation,
      );
      expect(
        rule34VideoAccountRequest(
          uri: request.uri,
          method: 'POST',
          data: {
            ...request.data as Map<String, Object?>,
            'subscribe_user_id': '10',
          },
        ),
        isNull,
      );
    },
  );

  test('an oversized duration leaves both favorite cards intact', () async {
    adapter.respond = (_) => _response(
      '$_account<div id="list_videos_my_favourite_videos_items">'
      '<article class="item ma-v"><a class="ma-thumb" href="/video/2/one/"></a></article>'
      '<article class="item ma-v"><a class="ma-thumb" href="/video/3/two/"></a>'
      '<span class="ma-dur">9999999999999999999999999:10</span></article></div>',
    );
    final page = await client.favorites(page: 1);
    expect(page.items.map((item) => item.id), [2, 3]);
    expect(page.items.map((item) => item.durationSeconds), [null, null]);
  });

  test('an ambiguous listing checks identity before flagging expiry', () async {
    const missing = '<main>Temporarily unavailable</main>';
    adapter.respond = (request) => _response(
      request.uri == rule34VideoSite
          ? '<header><a href="/login/">Sign in</a></header>'
          : missing,
    );
    await expectLater(
      client.favorites(page: 1),
      throwsA(isA<Rule34VideoSessionExpiredException>()),
    );
    expect(adapter.requests, hasLength(2));
    expect(adapter.requests.last.uri, rule34VideoSite);

    adapter.respond = (request) =>
        _response(request.uri == rule34VideoSite ? _account : missing);
    await expectLater(client.videoState(41), throwsFormatException);
    expect(adapter.requests, hasLength(4));
    expect(adapter.requests.last.uri, rule34VideoSite);
  });

  test('Favorites binds owner, card scope and published next page', () async {
    adapter.respond = (request) => _response(
      request.uri.hasQuery
          ? _favorites(42)
          : _favorites(41, next: '?from_my_fav_videos=2'),
    );
    final first = await client.favorites(page: 1);
    expect(first.hasMore, isTrue);
    final row = first.items.single;
    expect(row.id, 41);
    expect(row.title, 'Study 41');
    expect(row.durationSeconds, 65);
    expect(row.detailPath, '/videos/41/study/');
    expect(row.thumbnail?.path, '/contents/41/preview.jpg');
    expect(row.thumbnailAspectRatio, closeTo(16 / 9, 0.00001));
    final next = await client.favorites(page: 2);
    expect(next.items.single.id, 42);
    expect(next.hasMore, isFalse);
    expect(adapter.requests.last.uri.queryParameters, {
      'from_my_fav_videos': '2',
    });

    adapter.respond = (_) => _response(
      '$_account<div id="list_videos_my_favourite_videos_items"></div>',
    );
    expect((await client.favorites(page: 1)).items, isEmpty);

    adapter.respond = (_) =>
        _response(_favorites(41).replaceFirst('/members/7/', '/members/8/'));
    await expectLater(
      client.favorites(page: 1),
      throwsA(isA<Rule34VideoSessionExpiredException>()),
    );
  });

  group('signed viewer detail', () {
    for (final label in ['Favourite', 'Favorite']) {
      for (final favorite in [true, false]) {
        test(
          'one private GET returns playback and ${favorite ? '${label}d' : label}',
          () async {
            adapter.respond = (_) =>
                _response(_viewer(favorite: favorite, label: label));
            final token = CancelToken();
            final result = await client.viewerDetail(
              41,
              path: '/videos/41/study/',
              cancelToken: token,
            );
            final request = adapter.requests.single;
            expect(request.method, 'GET');
            expect(request.uri.path, '/videos/41/study/');
            expect(request.followRedirects, isFalse);
            expect(request.cancelToken, same(token));
            expect(request.extra[privateRequestDiagnosticsKey], isTrue);
            expect(request.extra[stateChangingRequestKey], isNull);
            expect(result.detail.item.id, 41);
            expect(result.detail.item.detailPath, result.status.detailPath);
            expect(
              result.detail.defaultPlayback?.url.path,
              '/get_file/41/study.mp4',
            );
            expect(result.status.favorite, favorite);
            expect(result.status.vote, Rule34VideoVote.none);
          },
        );
      }
    }

    test('incomplete or conflicting favorites never imply false', () async {
      final markup = _viewer(favorite: false);
      for (final page in [
        markup.replaceFirst('class="hidden"', 'class=""'),
        markup.replaceFirst('<li class="">', '<li hidden>'),
        markup.replaceFirst('delete button_fav', 'delete'),
        markup.replaceFirst('data-fav-type="0"', 'data-fav-type="1"'),
        markup.replaceFirst('aria-pressed="true"', 'aria-pressed="false"'),
        markup.replaceFirst('aria-pressed="false"', 'data-fancybox="ajax"'),
        markup.replaceFirst('href="#add_to_fav"', 'href="/login/"'),
        markup.replaceFirst('aria-pressed="false"', 'aria-disabled="true"'),
        markup.replaceFirst(
          'aria-pressed="false" data-video-id="41"',
          'data-video-id="42"',
        ),
        markup.replaceFirst(
          'class="btn-favourites vp-fav"',
          'style="display: none"',
        ),
      ]) {
        adapter.requests.clear();
        adapter.respond = (_) => _response(page);
        final result = await client.viewerDetail(41);
        expect(result.status.favorite, isNull);
        expect(result.status.vote, Rule34VideoVote.none);
        expect(adapter.requests, hasLength(1));
      }
    });

    test('unknown vote is independent of a confirmed favorite', () async {
      final markup = _viewer();
      for (final page in [
        markup.replaceFirst('rate-like vp-btn', 'rate-like vp-btn disabled'),
        markup.replaceFirst(
          'data-vote="0"',
          'data-vote="0" data-fancybox="ajax"',
        ),
        markup.replaceFirst('data-vote="0"', 'data-vote="0" hidden'),
        markup.replaceFirst('data-vote="0"', 'data-vote="1"'),
        markup.replaceFirst(
          'rate-like vp-btn" data-video-id="41"',
          'rate-like vp-btn" data-video-id="42"',
        ),
        markup.replaceAll('vp-btn"', 'vp-btn voted"'),
        markup.replaceFirst('button_rate rate-dislike', 'rate-dislike'),
      ]) {
        adapter.requests.clear();
        adapter.respond = (_) => _response(page);
        final result = await client.viewerDetail(41);
        expect(result.status.favorite, isTrue);
        expect(result.status.vote, isNull);
        expect(adapter.requests, hasLength(1));
      }
    });

    test('missing or hidden actions leave both statuses unknown', () async {
      for (final region in ['<div hidden class="vp-actions">', '<div>']) {
        adapter.requests.clear();
        adapter.respond = (_) => _response(
          _viewer().replaceFirst('<div class="vp-actions">', region),
        );
        final result = await client.viewerDetail(41);
        expect(result.status.favorite, isNull);
        expect(result.status.vote, isNull);
        expect(result.detail.item.id, 41);
        expect(adapter.requests, hasLength(1));
      }
    });

    test('missing account pin or invalid path cannot dispatch', () async {
      await expectLater(
        Rule34VideoAccountClient(dio).viewerDetail(41),
        throwsA(isA<Rule34VideoAccountIdentityUnavailable>()),
      );
      await expectLater(
        client.viewerDetail(41, path: '/videos/42/study/'),
        throwsFormatException,
      );
      expect(adapter.requests, isEmpty);
    });

    test(
      'identity and canonical failures never probe another endpoint',
      () async {
        final page = _viewer();
        for (final (body, error) in [
          (
            page.replaceFirst(_account, ''),
            throwsA(isA<Rule34VideoAccountIdentityUnavailable>()),
          ),
          (
            page.replaceFirst(
              _account,
              '<header><a href="/login/">Login</a></header>',
            ),
            throwsA(isA<Rule34VideoSessionExpiredException>()),
          ),
          (
            page.replaceFirst('/members/7/', '/members/8/'),
            throwsA(isA<Rule34VideoSessionExpiredException>()),
          ),
          (
            page.replaceFirst('/videos/41/', '/videos/42/'),
            throwsFormatException,
          ),
          (
            page.replaceFirst('rel="canonical"', 'rel="alternate"'),
            throwsFormatException,
          ),
          (
            '$page<link rel="canonical" href="/videos/42/study/">',
            throwsFormatException,
          ),
        ]) {
          adapter.requests.clear();
          adapter.respond = (_) => _response(body);
          await expectLater(client.viewerDetail(41), error);
          expect(adapter.requests.single.uri.path, '/video/41/video/');
        }
      },
    );

    test(
      'cancellation and login redirects never start recovery reads',
      () async {
        final token = CancelToken()..cancel();
        await expectLater(
          client.viewerDetail(41, cancelToken: token),
          throwsA(
            isA<DioException>().having(
              (e) => e.type,
              'type',
              DioExceptionType.cancel,
            ),
          ),
        );
        expect(adapter.requests, isEmpty);
        adapter.respond = (_) =>
            _response('', status: 302, location: '/login/');
        await expectLater(
          client.viewerDetail(41),
          throwsA(isA<Rule34VideoSessionExpiredException>()),
        );
        expect(adapter.requests, hasLength(1));
      },
    );

    test('no stale-slug fallback or unsafe redirects', () async {
      adapter.respond = (_) => _response('', status: 404);
      await expectLater(
        client.viewerDetail(41, path: '/videos/41/stale/'),
        throwsA(isA<DioException>()),
      );
      expect(adapter.requests.single.uri.path, '/videos/41/stale/');
      for (final target in [
        '/videos/42/wrong/',
        'https://other.invalid/videos/41/study/',
        '/videos/41/study/?a=1',
      ]) {
        adapter.requests.clear();
        adapter.respond = (_) => _response('', status: 302, location: target);
        await expectLater(client.viewerDetail(41), throwsFormatException);
        expect(adapter.requests, hasLength(1));
      }
    });

    test('same-ID redirect stays guarded and uses final controls', () async {
      adapter.respond = (request) => request.uri.path.endsWith('/video/')
          ? _response('', status: 302, location: '/videos/41/study/')
          : _response(
              _viewer().replaceFirst(
                'rate-dislike vp-btn',
                'rate-dislike vp-btn voted',
              ),
            );
      final result = await client.viewerDetail(41);
      expect(result.status.vote, Rule34VideoVote.down);
      expect(adapter.requests.map((request) => request.uri.path), [
        '/video/41/video/',
        '/videos/41/study/',
      ]);
      for (final request in adapter.requests) {
        expect(request.followRedirects, isFalse);
        expect(request.extra[privateRequestDiagnosticsKey], isTrue);
      }
    });
  });

  test('signed readback ignores unrelated votes and sticky controls', () async {
    adapter.respond = (_) => _response(_viewer());
    final state = await client.videoState(41);
    expect(state.favorite, isTrue);
    expect(state.vote, Rule34VideoVote.none);
    expect(adapter.requests, hasLength(1));
  });

  test('signed readback rejects duplicate favorite controls', () async {
    adapter.respond = (_) => _response(
      _viewer(favorite: false).replaceFirst(
        '<ul>',
        '<ul><li><a class="delete button_fav" href="#delete" data-video-id="41" data-fav-type="0">Favourited</a></li>',
      ),
    );
    final state = await client.videoState(41);
    expect(state.favorite, isNull);
    expect(adapter.requests, hasLength(1));
  });

  test(
    'readback detects visible favorite controls and video vote only',
    () async {
      adapter.respond = (_) => _response(_detail(favorite: false));
      var state = await client.videoState(41);
      expect(adapter.requests.single.uri.path, '/video/41/video/');
      expect(state.detailPath, '/videos/41/study/');
      expect(state.favorite, isFalse);
      expect(state.vote, Rule34VideoVote.none);

      adapter.respond = (_) =>
          _response(_detail(favorite: true, vote: Rule34VideoVote.up));
      state = await client.videoState(41, path: state.detailPath);
      expect(state.favorite, isTrue);
      expect(state.vote, Rule34VideoVote.up);

      adapter.respond = (_) =>
          _response(_detail().replaceAll('button_rate', 'private-control'));
      state = await client.videoState(41);
      expect(state.vote, isNull);
      await expectLater(client.videoState(42), throwsFormatException);
    },
  );

  test(
    'readback handles a same-video redirect and rejects cross-ID redirects',
    () async {
      adapter.respond = (request) => request.uri.path.endsWith('/video/')
          ? _response('', status: 302, location: '/videos/41/study/')
          : _response(_detail());
      expect((await client.videoState(41)).detailPath, '/videos/41/study/');
      expect(adapter.requests.map((request) => request.uri.path), [
        '/video/41/video/',
        '/videos/41/study/',
      ]);
      adapter.requests.clear();
      adapter.respond = (_) =>
          _response('', status: 302, location: '/videos/42/unrelated/');
      await expectLater(client.videoState(41), throwsFormatException);
      expect(adapter.requests, hasLength(1));
    },
  );

  test('favorite add and remove use the browser POST shapes', () async {
    final csrf = 'a' * 64;
    adapter.respond = (request) => request.method == 'GET'
        ? _response('{"status":"success","csrf_token":"$csrf"}', json: true)
        : _response('{"status":"success","data":{}}', json: true);
    for (final selected in [true, false]) {
      await client.setFavorite(41, selected, path: '/videos/41/study/');
      expect(
        adapter.requests[adapter.requests.length - 2].uri.path,
        rule34VideoPlaylistSecurityPath,
      );
      final action = adapter.requests.last;
      expect(action.uri.query, isEmpty);
      expect(action.method, 'POST');
      expect(action.headers[rule34VideoPlaylistCsrfHeader], csrf);
      expect(action.extra[stateChangingRequestKey], isTrue);
      expect(action.extra[privateRequestDiagnosticsKey], isTrue);
      expect(action.data, {
        'mode': 'async',
        'format': 'json',
        'action': selected ? 'add_to_favourites' : 'delete_from_favourites',
        'video_id': '41',
        'fav_type': '0',
        'playlist_id': '0',
        if (!selected) 'album_id': '0',
      });
      expect(
        rule34VideoAccountRequest(
          uri: action.uri,
          method: action.method,
          data: action.data,
        ),
        Rule34VideoAccountRequest.favoriteMutation,
      );
    }
    expect(adapter.requests, hasLength(4));
  });

  test(
    'vote uses video-specific codes and never retries an ambiguous write',
    () async {
      adapter.respond = (_) => _response('{"status":"success"}', json: true);
      await client.setVote(41, Rule34VideoVote.up, path: '/videos/41/study/');
      final up = adapter.requests.single;
      expect(up.uri.queryParameters, {'mode': 'async', 'format': 'json'});
      expect(up.data, {'action': 'rate', 'video_id': '41', 'vote': '5'});
      expect(up.extra[stateChangingRequestKey], isTrue);
      expect(
        rule34VideoAccountRequest(
          uri: up.uri,
          method: up.method,
          data: up.data,
        ),
        Rule34VideoAccountRequest.voteMutation,
      );
      adapter.respond = (_) => _response('Unknown outcome');
      await expectLater(
        client.setVote(41, Rule34VideoVote.down, path: '/videos/41/study/'),
        throwsFormatException,
      );
      expect(adapter.requests, hasLength(2));
      expect(adapter.requests.last.data, {
        'action': 'rate',
        'video_id': '41',
        'vote': '0',
      });
      await expectLater(
        client.setVote(41, Rule34VideoVote.none, path: '/videos/41/study/'),
        throwsArgumentError,
      );
      expect(adapter.requests, hasLength(2));
    },
  );

  test(
    'invalid playlist security stops before POST and distinguishes expiry',
    () async {
      adapter.respond = (_) =>
          _response('{"status":"success","csrf_token":"bad"}', json: true);
      await expectLater(
        client.setFavorite(41, true, path: '/videos/41/study/'),
        throwsFormatException,
      );
      expect(adapter.requests.single.method, 'GET');
      adapter.requests.clear();
      adapter.respond = (_) =>
          _response('{"status":"failure"}', status: 401, json: true);
      await expectLater(
        client.setFavorite(41, true, path: '/videos/41/study/'),
        throwsA(isA<Rule34VideoSessionExpiredException>()),
      );
      expect(adapter.requests.single.method, 'GET');
    },
  );

  test(
    'logout acknowledges same-origin location without following or retrying',
    () async {
      adapter.respond = (_) => _response('', status: 302, location: '/');
      await client.logout();
      final request = adapter.requests.single;
      expect(request.uri.path, rule34VideoLogoutPath);
      expect(request.extra[stateChangingRequestKey], isTrue);
      expect(request.extra[privateRequestDiagnosticsKey], isTrue);
      expect(request.followRedirects, isFalse);
    },
  );

  test(
    'unknown logout redirect succeeds only after confirmed revocation',
    () async {
      adapter.respond = (request) => request.uri.path == rule34VideoLogoutPath
          ? _response('', status: 302, location: 'https://example.invalid/')
          : _response('{"status":"failure"}', status: 401, json: true);

      await client.logout();
      expect(adapter.requests.map((request) => request.uri.path), [
        rule34VideoLogoutPath,
        rule34VideoPlaylistSecurityPath,
      ]);
      expect(
        adapter.requests.every(
          (request) => request.uri.host == rule34VideoSite.host,
        ),
        isTrue,
      );
      expect(adapter.requests.last.extra[stateChangingRequestKey], isNull);
      expect(adapter.requests.last.followRedirects, isFalse);
    },
  );

  test('ambiguous logout leaves an active session untouched', () async {
    adapter.respond = (request) => request.uri.path == rule34VideoLogoutPath
        ? _response('', status: 302, location: '/unknown/')
        : _response(
            '{"status":"success","csrf_token":"${'c' * 64}"}',
            json: true,
          );
    await expectLater(client.logout(), throwsFormatException);
    expect(adapter.requests.map((request) => request.uri.path), [
      rule34VideoLogoutPath,
      rule34VideoPlaylistSecurityPath,
    ]);
  });
}

const _account = '''
<header>
  <a href="/members/92/">Unrelated profile link</a>
  <div class="hd-acct">
    <a class="hd-acct__who" href="/members/7/">Account</a>
  </div>
</header>
''';

String _favorites(int id, {String? next}) =>
    '''
$_account
<section>
  <div id="list_videos_my_favourite_videos_items">
    <article class="item ma-v">
      <a class="ma-thumb" href="/videos/$id/study/">
        <img class="thumb" width="320" height="180" src="/contents/$id/placeholder.jpg"
             data-rd-jpg="/contents/$id/preview.jpg">
      </a>
      <a class="ma-v__t" href="/videos/$id/study/" title="Study $id">Study $id</a>
      <span class="ma-dur">1:05</span>
    </article>
    <article class="item ma-v">
      <a class="ma-thumb" href="https://example.invalid/video/47/foreign/">Foreign</a>
    </article>
  </div>
  <a rel="next" href="?from_my_fav_videos=99">Unrelated paginator</a>
  <div class="fs-ui fs-pager ma-pager">
    ${next == null ? '' : '<a rel="next" href="$next">Next</a>'}
  </div>
</section>
''';

String _viewer({bool favorite = true, String label = 'Favourite'}) =>
    '''
<link rel="canonical" href="/videos/41/study/">
$_account
<h1>Study</h1>
<script>var flashvars = {video_url: '/get_file/41/study.mp4', video_url_text: '720p'};</script>
<nav><a class="button_rate rate-like voted" data-video-id="41" data-vote="5"></a></nav>
<a class="vp-sticky__btn is-fav is-on">Favourited</a>
<div class="vp-actions">
  <div class="action_rating rating-container vp-rating">
    <a class="button_rate rate-like vp-btn" data-video-id="41" data-vote="5"></a>
    <a class="button_rate rate-dislike vp-btn" data-video-id="41" data-vote="0"></a>
    <div class="voters count vp-voters">12</div>
  </div>
  <div class="btn-favourites vp-fav"><ul>
    <li class="${favorite ? '' : 'hidden'}"><span>
      <a class="delete button_fav vp-btn is-on" href="#delete" data-fav-type="0" aria-pressed="true" data-video-id="41"><svg></svg>${label}d</a>
    </span></li>
    <li class="${favorite ? 'hidden' : ''}"><span>
      <a class="button_fav vp-btn" href="#add_to_fav" data-fav-type="0" aria-pressed="false" data-video-id="41">$label</a>
    </span></li>
  </ul></div>
</div>
''';

String _detail({
  bool favorite = false,
  Rule34VideoVote vote = Rule34VideoVote.none,
}) =>
    '''
<link rel="canonical" href="/videos/41/study/">
$_account
<div class="vp-actions">
  <div class="${favorite ? 'hidden' : ''}"><span>
    <a class="button_fav" href="#add_to_fav" data-video-id="41" data-fav-type="0" aria-pressed="false"></a>
  </span></div>
  <div class="${favorite ? '' : 'hidden'}"><span>
    <a class="delete button_fav" href="#delete" data-video-id="41" data-fav-type="0" aria-pressed="true"></a>
  </span></div>
  <a class="button_rate rate-like ${vote == Rule34VideoVote.up ? 'voted' : ''}" data-video-id="41" data-vote="5"></a>
  <a class="button_rate rate-dislike ${vote == Rule34VideoVote.down ? 'voted' : ''}" data-video-id="41" data-vote="0"></a>
  <button class="voted" data-video-id="41" data-vote="1">Tag vote</button>
</div>
''';

ResponseBody _response(
  String body, {
  int status = 200,
  bool json = false,
  String? location,
}) => ResponseBody.fromString(
  body,
  status,
  headers: {
    Headers.contentTypeHeader: [json ? 'application/json' : 'text/html'],
    if (location != null) 'location': [location],
  },
);

final class _FixtureAdapter implements HttpClientAdapter {
  late FutureOr<ResponseBody> Function(RequestOptions) respond;
  final requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return await respond(options);
  }

  @override
  void close({bool force = false}) {}
}
