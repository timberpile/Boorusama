import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:booru_clients/rule34video.dart';
import 'package:boorusama/boorus/rule34video/account/client_provider.dart';
import 'package:boorusama/boorus/rule34video/account/session.dart';
import 'package:boorusama/core/http/client/coordination.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late _Transport delegate;
  late Dio dio;
  late Rule34VideoSessionCookies session;
  late bool current;
  setUp(() {
    delegate = _Transport();
    session = Rule34VideoSessionCookies(
      member: 'fixture-member',
      phpSession: 'fixture-session',
      csrfToken: 'fixture-csrf',
    );
    current = true;
    dio =
        Dio(
            BaseOptions(
              headers: const {
                'Cookie': 'unbound-cookie',
                'Authorization': 'unbound-authorization',
                'Origin': 'https://example.invalid',
                'Referer': 'https://example.invalid/',
              },
            ),
          )
          ..httpClientAdapter = createRule34VideoAccountHttpAdapter(
            delegate,
            cookies: session,
            current: () => current,
          );
  });
  tearDown(() => dio.close(force: true));

  test(
    'account transport sends the pinned credentials and exact checked forms',
    () async {
      final playlistToken = 'b' * 64;
      delegate.respond = (request) =>
          request.uri.path == rule34VideoPlaylistSecurityPath
          ? _json('{"status":"success","csrf_token":"$playlistToken"}')
          : _json('{"status":"success"}');
      final client = Rule34VideoAccountClient(dio);
      await client.setFavorite(41, true, path: '/videos/41/study/');
      await client.setVote(41, Rule34VideoVote.down, path: '/videos/41/study/');
      final [bootstrap, favorite, vote] = delegate.requests;
      for (final request in delegate.requests) {
        final headers = request.headers;
        expect(headers['cookie'], session.cookieHeader);
        expect(headers.containsKey('authorization'), isFalse);
        expect(request.options.followRedirects, isFalse);
      }
      expect(bootstrap.headers['referer'], rule34VideoSite.toString());
      expect(bootstrap.headers.containsKey('origin'), isFalse);
      expect(bootstrap.form, isEmpty);

      expect(
        favorite.headers['referer'],
        'https://rule34video.com/videos/41/study/',
      );
      expect(favorite.headers['origin'], rule34VideoSite.origin);
      expect(favorite.headers['x-playlist-csrf'], playlistToken);
      expect(favorite.form, {
        'mode': 'async',
        'format': 'json',
        'action': 'add_to_favourites',
        'video_id': '41',
        'fav_type': '0',
        'playlist_id': '0',
      });
      expect(vote.headers.containsKey('x-playlist-csrf'), isFalse);
      expect(vote.options.uri.queryParameters, {
        'mode': 'async',
        'format': 'json',
      });
      expect(vote.form, {
        'action': 'rate',
        'video_id': '41',
        'vote': '0',
        'csrf_token': session.csrfToken,
      });
    },
  );

  test(
    'account cookies cannot be sent to media, public or passive requests',
    () async {
      for (final uri in [
        'https://rule34video.com/contents/41/thumbnail.jpg',
        'https://rule34video.com/get_file/1/test/41/video.mp4/',
        'https://eu-cdn10-prem.boomio-cdn.com/remote_control.php',
        'https://rule34video.com/latest-updates/',
        'https://rule34video.com.example.invalid/my/favourites/videos/',
        'https://rule34video.com/my/favourites/videos/?from_my_fav_videos=2&action=delete',
        'https://rule34video.com/my/favourites/videos/?from_my_fav_videos=2&from_my_fav_videos=3',
      ]) {
        await expectLater(
          dio.getUri<String>(Uri.parse(uri)),
          throwsA(isA<DioException>()),
        );
      }
      await expectLater(
        runWithApiRequestContext(
          const ApiRequestContext(requestClass: ApiRequestClass.automatic),
          () => Rule34VideoAccountClient(dio).favorites(page: 1),
        ),
        throwsA(isA<DioException>()),
      );
      await expectLater(
        runWithApiRequestContext(
          const ApiRequestContext(requestClass: ApiRequestClass.automatic),
          () => Rule34VideoAccountClient(dio).videoState(41),
        ),
        throwsA(isA<DioException>()),
      );
      expect(delegate.requests, isEmpty);
      await expectLater(
        dio.postUri<String>(
          rule34VideoSite.resolve('/videos/41/study/?mode=async&format=json'),
          data: const {'action': 'rate', 'video_id': '42', 'vote': '5'},
          options: Options(contentType: Headers.formUrlEncodedContentType),
        ),
        throwsA(isA<DioException>()),
      );
      expect(delegate.requests, isEmpty);
    },
  );

  for (final revoke in [false, true]) {
    test(
      'signed preload rechecks its grant on redirect (revoked: $revoke)',
      () async {
        final token = CancelToken();
        var allowed = true;
        final context = ApiRequestContext(
          requestClass: ApiRequestClass.preload,
          cancelToken: token,
          canStart: () => allowed,
          allowCooldownRetry: false,
        );
        delegate.respond = (request) {
          expect(ApiRequestContext.current(), same(context));
          expect(request.cancelToken, same(token));
          if (delegate.requests.length == 1) {
            allowed = !revoke;
            return ResponseBody.fromString(
              '',
              302,
              headers: {
                'location': ['/video/41/new/'],
              },
            );
          }
          return ResponseBody.fromString(
            '''
<link rel="canonical" href="https://rule34video.com/video/41/new/">
<div class="hd-acct"><a class="hd-acct__who" href="/members/10/">Fixture</a></div>
<h1>Fixture</h1>
<script>var flashvars = {video_url: '/get_file/fake/41_360p.mp4/?mark=fixture', video_url_text: '360p'};</script>
''',
            200,
            headers: {
              'content-type': ['text/html'],
            },
          );
        };
        final client = Rule34VideoAccountClient(dio, expectedAccountId: '10');
        final result = readRule34VideoViewerDetail(
          client,
          Rule34VideoSession(accountId: '10', cookies: session),
          id: 41,
          path: '/video/41/old/',
          context: context,
          retry: false,
        );
        if (revoke) {
          await expectLater(result, throwsA(isA<DioException>()));
        } else {
          final page = await result;
          expect(page.detail.item.id, 41);
          expect(page.status.favorite, isNull);
          expect(page.status.vote, isNull);
        }
        await expectLater(
          runWithApiRequestContext(
            context,
            () => client.viewerDetail(
              41,
              path: '/video/41/old/',
              cancelToken: token,
            ),
          ),
          throwsA(isA<DioException>()),
        );
        expect(delegate.requests.map((request) => request.options.uri.path), [
          '/video/41/old/',
          if (!revoke) '/video/41/new/',
        ]);
      },
    );
  }

  test(
    'revocation rejects started and later work from the old transport',
    () async {
      final arrival = Completer<void>();
      final outgoing = Completer<ResponseBody>();
      delegate.respond = (_) {
        arrival.complete();
        return outgoing.future;
      };
      final operation = Rule34VideoAccountClient(dio).identity();
      final cancelled = throwsA(
        isA<DioException>()
            .having((error) => error.type, 'type', DioExceptionType.cancel)
            .having(
              (error) => error.requestOptions.headers.keys.map(
                (key) => key.toLowerCase(),
              ),
              'redacted request headers',
              isNot(contains('cookie')),
            ),
      );
      final result = expectLater(operation, cancelled);
      await arrival.future;
      current = false;
      outgoing.complete(_json('{"status":"success"}'));
      await result;
      await expectLater(Rule34VideoAccountClient(dio).identity(), cancelled);
      expect(delegate.requests, hasLength(1));
    },
  );
}

ResponseBody _json(String source) => ResponseBody.fromString(
  source,
  200,
  headers: {
    Headers.contentTypeHeader: ['application/json'],
  },
);

class _Captured {
  const _Captured(this.options, this.form);

  final RequestOptions options;
  final Map<String, String> form;

  Map<String, dynamic> get headers => options.headers.map(
    (key, value) => MapEntry(key.toLowerCase(), value),
  );
}

class _Transport implements HttpClientAdapter {
  late FutureOr<ResponseBody> Function(RequestOptions) respond;
  final requests = <_Captured>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final bytes = await requestStream?.expand((buffer) => buffer).toList();
    requests.add(
      _Captured(
        options,
        bytes == null ? {} : Uri.splitQueryString(utf8.decode(bytes)),
      ),
    );
    return await respond(options);
  }

  @override
  void close({bool force = false}) {}
}
