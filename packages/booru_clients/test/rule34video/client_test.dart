import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:booru_clients/rule34video.dart';
import 'package:dio/dio.dart';
import 'package:test/test.dart';

void main() {
  for (final (name, check, path) in [
    ('video', rule34VideoAllowsMedia, 'get_file/1/file.mp4'),
    ('poster', rule34VideoAllowsPoster, 'contents/1/file.jpg'),
  ]) {
    test('undecodable Rule34Video $name path is denied', () {
      final url = 'https://rule34video.com/$path';
      expect(check(Uri.parse(url.replaceFirst('file.', '%E2%82.'))), isFalse);
      expect(check(Uri.parse(url.replaceFirst('file.', '%C3%A9.'))), isTrue);
    });
  }

  late Dio dio;
  late Rule34VideoClient client;
  late _FixtureAdapter adapter;

  setUp(() {
    adapter = _FixtureAdapter();
    dio = Dio(BaseOptions(baseUrl: 'https://wrong.example'));
    dio.httpClientAdapter = adapter;
    client = Rule34VideoClient(dio);
  });
  tearDown(() => dio.close(force: true));

  test('browse keeps metadata and uses the pager on a short listing', () async {
    adapter.respond = (request) => _fixture(
      request.uri.path == '/latest-updates/2/' ? 'browse-page2' : 'browse',
    );

    final first = await client.list(page: 1, query: '');
    expect(first.hasMore, isTrue);
    expect(
      first.videoTypes.map((type) => (type.id, type.label)),
      [(5, 'Type A'), (6, 'Source: A')],
    );
    final item = first.items.single;
    expect(item.id, 41);
    expect(item.detailPath, '/video/41/still-life/');
    expect(item.title, 'Still life & study');
    expect(item.durationSeconds, 65);
    expect(item.thumbnailAspectRatio, closeTo(16 / 9, 0.000001));
    expect(item.thumbnail!.path, '/contents/41/preview.jpg');

    final second = await client.list(page: 2, query: '');
    expect(second.hasMore, isFalse);
    expect(second.items.single.id, 43);
    expect(second.items.single.title, 'Study two');
    expect(second.items.single.durationSeconds, 3784);
    expect(second.items.single.thumbnail, isNull);

    expect(adapter.requests.map((r) => r.uri.path), [
      '/latest-updates/',
      '/latest-updates/2/',
    ]);
    expect(adapter.requests.map((r) => r.uri.host).toSet(), {
      'rule34video.com',
    });
    expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
    expect(adapter.requests.every((r) => !r.followRedirects), isTrue);
  });

  test('search keeps the exact phrase on native HTML continuation', () async {
    adapter.respond = (request) => _fixture(
      request.uri.queryParameters['mode'] == 'async'
          ? 'search-page2'
          : 'search',
    );
    const query = 'still life & lighting /?';

    final first = await client.list(page: 1, query: query);
    expect(first.items.single.id, 41);
    expect(first.total, 53754);
    expect(first.hasMore, isTrue);
    expect(adapter.requests.single.uri.queryParameters, {'q': query});

    final second = await client.list(page: 2, query: query);
    expect(second.items.single.id, 43);
    expect(second.total, isNull);
    expect(second.hasMore, isFalse);
    expect(adapter.requests.last.uri.path, '/search/');
    expect(adapter.requests.last.uri.queryParameters, {
      'q': query,
      'mode': 'async',
      'function': 'get_block',
      'block_id': 'custom_list_videos_videos_list_search',
      'from_videos': '02',
      'from_albums': '02',
      'sort_by': '',
    });
  });

  test('filtered search carries all criteria through each page', () async {
    adapter.respond = (request) => _fixture(
      request.uri.queryParameters['mode'] == 'async'
          ? 'search-page2'
          : 'search',
    );
    final filters = Rule34VideoFilters(
      includeTags: const {11, 12},
      excludeTags: const {22},
      includeCategories: const {11, 14},
      excludeCategories: const {40},
      includeArtists: const {41, 42},
      excludeArtists: const {3},
      tagMatch: Rule34VideoMatchMode.any,
      typeIds: const {5, 6},
      date: Rule34VideoDatePreset.custom,
      dateFrom: DateTime.utc(2024, 2, 29),
      dateTo: DateTime.utc(2024, 3, 9),
      durationFrom: 60,
      durationTo: 300,
      quality: Rule34VideoQuality.fullHd,
      uploaders: Rule34VideoUploaderFilter.verified,
      sort: Rule34VideoSort.longest,
    );
    const query = '  literal studio_phrase & light  ';
    expect(
      (await client.list(page: 1, query: query, filters: filters)).hasMore,
      isTrue,
    );
    expect(
      (await client.list(page: 2, query: query, filters: filters)).hasMore,
      isFalse,
    );
    const initial = {
      'q': query,
      'tag_ids': '11,12',
      'category_ids': 'all,11,14',
      'model_ids': '41,42',
      'temp_skip_items': 'tag:22,cat:40,model:3',
      'flag1': '5,6',
      'rd_flag1': '1',
      'post_date_from': '2024-02-29',
      'post_date_to': '2024-03-09',
      'duration_from': '60',
      'duration_to': '300',
      'is_hd': '2',
      'flag2': '1',
      'sort_by': 'duration',
    };
    expect(adapter.requests.first.uri.queryParameters, initial);
    expect(adapter.requests.last.uri.queryParameters, {
      ...initial,
      'mode': 'async',
      'function': 'get_block',
      'block_id': 'custom_list_videos_videos_list_search',
      'from_videos': '02',
      'from_albums': '02',
    });
  });

  test(
    'empty-phrase filters use the Search block with newest continuation',
    () async {
      adapter.respond = (_) => _fixture('search-empty');
      const filters = Rule34VideoFilters(
        includeTags: {37},
        date: Rule34VideoDatePreset.past2Days,
      );
      final result = await client.list(page: 1, query: '', filters: filters);
      expect(result.items, isEmpty);
      expect(result.hasMore, isFalse);
      expect(adapter.requests.first.uri.path, '/search/');
      expect(adapter.requests.first.uri.queryParameters, {
        'q': '',
        'tag_ids': 'all,37',
        'post_date_from': '2',
      });

      await client.list(page: 2, query: '', filters: filters);
      expect(adapter.requests.last.uri.queryParameters['sort_by'], 'post_date');
    },
  );

  test(
    'Browse sort stays on Browse and uses the native Random value',
    () async {
      adapter.respond = (_) => _fixture('browse-page2');
      final result = await client.list(
        page: 1,
        query: '',
        filters: const Rule34VideoFilters(sort: Rule34VideoSort.random),
      );
      expect(result.hasMore, isFalse);
      expect(adapter.requests.single.uri.path, '/latest-updates/');
      expect(adapter.requests.single.uri.queryParameters, {
        'sort_by': 'pseudo_rand',
      });
    },
  );

  test('invalid filter IDs and ranges fail before transport', () async {
    for (final filter in [
      const Rule34VideoFilters(includeArtists: {0}),
      Rule34VideoFilters(includeTags: {for (var i = 1; i <= 21; i++) i}),
      const Rule34VideoFilters(durationFrom: -1),
      const Rule34VideoFilters(durationFrom: 60, durationTo: 60),
      const Rule34VideoFilters(date: Rule34VideoDatePreset.custom),
      Rule34VideoFilters(
        date: Rule34VideoDatePreset.custom,
        dateFrom: DateTime(2026, 3, 1),
        dateTo: DateTime(2026, 2, 12),
      ),
    ]) {
      await expectLater(
        client.list(page: 1, query: '', filters: filter),
        throwsFormatException,
      );
    }
    expect(adapter.requests, isEmpty);
  });

  test(
    'public suggestions use distinct kinds and numeric filter IDs',
    () async {
      adapter.respond = (request) => _response(
        switch (request.uri.path) {
          '/tags_json.php' =>
            '{"items":[{"id":"40","title":"Workshop","total":3}]}',
          '/categories_json.php' => '{"items":[{"id":41,"title":"Workshop"}]}',
          '/models_json.php' => '{"items":[{"model_id":42,"name":"Studio A"}]}',
          _ =>
            '''
{"status":"ok","names":{"items":[
  {"id":"wiki-77","oid":43,"n":"Study Character","g":"character","v":7},
  {"id":"wiki-78","oid":44,"n":"Unrelated tag","g":"tag","v":10},
  {"id":"wiki-79","oid":null,"n":"No video ID","g":"character"}
]}}
''',
        },
        contentType: 'application/json; charset=utf-8',
      );
      for (final (kind, path, filters, id, name, count) in [
        (
          Rule34VideoTermKind.tag,
          '/tags_json.php',
          const {'id': 'true'},
          40,
          'Workshop',
          3,
        ),
        (
          Rule34VideoTermKind.category,
          '/categories_json.php',
          const <String, String>{},
          41,
          'Workshop',
          null,
        ),
        (
          Rule34VideoTermKind.artist,
          '/models_json.php',
          const <String, String>{},
          42,
          'Studio A',
          null,
        ),
        (
          Rule34VideoTermKind.character,
          '/tag_wiki.php',
          const {
            'action': 'tags',
            'view': 'search',
            'g': 'characters',
          },
          43,
          'Study Character',
          7,
        ),
      ]) {
        final suggestions = await client.suggest(
          kind: kind,
          query: '  A & B  ',
        );
        final suggestion = suggestions.single;
        expect(
          (suggestion.kind, suggestion.id, suggestion.name, suggestion.count),
          (kind, id, name, count),
        );
        final request = adapter.requests.last;
        expect(request.uri.path, path);
        expect(request.uri.queryParameters, {'q': 'A & B', ...filters});
        expect(request.headers['Accept'], 'application/json');
        expect(rule34VideoAllowsSuggestions(request.uri), isTrue);
        expect(request.followRedirects, isFalse);
      }
    },
  );

  test(
    'suggestions distinguish empty, denied, rate limited, and malformed',
    () async {
      Future<List<Rule34VideoSuggestion>> lookup(String query) =>
          client.suggest(kind: Rule34VideoTermKind.tag, query: query);
      expect(await lookup(' '), isEmpty);
      expect(adapter.requests, isEmpty);
      adapter.respond = (_) => _response(
        '{"total_count":0,"items":"","pagination":""}',
        contentType: 'application/json',
      );
      expect(await lookup('missing'), isEmpty);

      for (final body in ['{"items":""}', '{"items":[{}]}', 'Access check']) {
        adapter.respond = (_) =>
            _response(body, contentType: 'application/json');
        await expectLater(lookup('broken'), throwsFormatException);
      }
      adapter.respond = (_) => _response('{"items":[]}');
      await expectLater(lookup('wrong mime'), throwsFormatException);

      for (final status in [302, 403, 429]) {
        adapter.respond = (_) => _response(
          'Access check',
          status: status,
          retryAfter: '17',
          location: 'https://example.invalid/',
        );
        await expectLater(
          lookup('blocked'),
          throwsA(
            isA<DioException>()
                .having((error) => error.response?.statusCode, 'status', status)
                .having(
                  (error) => error.response?.headers.value('retry-after'),
                  'retry-after',
                  '17',
                ),
          ),
        );
      }
    },
  );

  test('suggestion destinations enforce exact public route parameters', () {
    for (final raw in [
      'http://rule34video.com/tags_json.php?q=a&id=true',
      'https://rule34video.com/tags_json.php?q=a&id=false',
      'https://rule34video.com/tags_json.php?q=a&q=b&id=true',
      'https://rule34video.com/tag_wiki.php?q=a&action=update&view=search&g=characters',
      'https://rule34video.com/tag_wiki.php?q=a&action=tags&view=search&g=characters&user=4',
      'https://example.invalid/categories_json.php?q=a',
      'https://rule34video.com/models_json.php?q=',
    ]) {
      expect(
        rule34VideoAllowsSuggestions(Uri.parse(raw)),
        isFalse,
        reason: raw,
      );
    }
  });

  test(
    'only the expected search empty marker yields a terminal empty page',
    () async {
      adapter.respond = (_) => _fixture('search-empty');
      final result = await client.list(page: 1, query: 'missing');
      expect(result.items, isEmpty);
      expect(result.hasMore, isFalse);

      adapter.respond = (_) => _response('<main>Access check</main>');
      await expectLater(
        client.list(page: 1, query: 'missing'),
        throwsFormatException,
      );

      adapter.respond = (_) => _response(
        '<div id="custom_list_videos_videos_list_search_items"></div>'
        '<div class="fs-ui fs-empty">Empty unrelated panel</div>',
      );
      await expectLater(
        client.list(page: 1, query: 'missing'),
        throwsFormatException,
      );
    },
  );

  test(
    '403 and 429 retain status and Retry-After rather than empty results',
    () async {
      for (final status in [403, 429]) {
        adapter.respond = (_) =>
            _response('Access denied', status: status, retryAfter: '17');
        await expectLater(
          client.list(page: 1, query: ''),
          throwsA(
            isA<DioException>()
                .having((e) => e.response?.statusCode, 'status', status)
                .having(
                  (e) => e.response?.headers.value('retry-after'),
                  'Retry-After',
                  '17',
                ),
          ),
        );
      }
    },
  );

  test('unsupported response content type fails the HTML contract', () async {
    adapter.respond = (_) => _response('{}', contentType: 'application/json');
    await expectLater(client.list(page: 1, query: ''), throwsFormatException);
  });

  test(
    'detail verifies identity and separates playback and download links',
    () async {
      adapter.respond = (_) => _fixture('detail');
      final detail = await client.detail(41);
      expect(adapter.requests.single.uri.path, '/video/41/video/');
      expect(detail.item.id, 41);
      expect(detail.item.detailPath, '/video/41/revised-still-life/');
      expect(detail.item.title, 'Still life & study');
      expect(detail.item.durationSeconds, 65);
      expect(detail.item.thumbnail!.path, '/contents/41/preview.jpg');
      expect(detail.tags, {'still life', 'lighting'});
      expect(detail.playback.map((v) => v.label), ['360p', '720p']);
      expect(detail.defaultPlayback, same(detail.playback.first));
      expect(
        detail.defaultPlayback!.url.queryParameters['v-acctoken'],
        'fixture-playback',
      );
      final download = detail.downloads.single;
      expect(download.height, 720);
      expect(download.label, '720p');
      expect(download.url.queryParameters['v-acctoken'], 'fixture-download');
      expect(download.url.queryParameters['download'], '1');
    },
  );

  test(
    'an unsupported declared default leaves valid alternatives available',
    () async {
      final markup = _read('detail').replaceFirst(
        'https://rule34video.com/get_file/41/41_360.mp4/',
        'https://example.invalid/get_file/41/41_360.mp4/',
      );
      adapter.respond = (_) => _response(markup);
      final detail = await client.detail(41);
      expect(detail.defaultPlayback, isNull);
      expect(detail.playback.single.label, '720p');
    },
  );

  test('a playable video can have zero explicit download links', () async {
    adapter.respond = (_) => _response(
      _read('detail').replaceAll('tag_item_download', 'tag_item_unavailable'),
    );
    final detail = await client.detail(41);
    expect(detail.defaultPlayback?.label, '360p');
    expect(detail.downloads, isEmpty);
  });

  test('a stale canonical slug falls back to the numeric route once', () async {
    adapter.respond = (request) => request.uri.path.endsWith('/old/')
        ? _response('Missing', status: 404)
        : _fixture('detail');
    final result = await client.detail(41, path: '/video/41/old/');
    expect(result.item.detailPath, '/video/41/revised-still-life/');
    expect(adapter.requests.map((r) => r.uri.path), [
      '/video/41/old/',
      '/video/41/video/',
    ]);
  });

  test(
    'numeric resolution can follow one same-ID canonical redirect',
    () async {
      adapter.respond = (request) => request.uri.path.endsWith('/video/')
          ? _response(
              '',
              status: 301,
              location: '/video/41/revised-still-life/',
            )
          : _fixture('detail');

      final detail = await client.detail(41);
      expect(detail.item.detailPath, '/video/41/revised-still-life/');
      expect(adapter.requests.map((r) => r.uri.path), [
        '/video/41/video/',
        '/video/41/revised-still-life/',
      ]);
      expect(adapter.requests.every((r) => !r.followRedirects), isTrue);
    },
  );

  test('a detail redirect cannot change authority or video identity', () async {
    for (final location in [
      'https://example.invalid/video/41/still-life/',
      'http://rule34video.com/video/41/still-life/',
      '/video/42/wrong-id/',
      '/video/41/still-life/?token=fixture',
      '/video/41/video/',
    ]) {
      adapter.requests.clear();
      adapter.respond = (_) => _response('', status: 301, location: location);
      await expectLater(client.detail(41), throwsFormatException);
      expect(adapter.requests, hasLength(1));
    }
  });

  test('listing and secondary detail redirects remain disabled', () async {
    adapter.respond = (_) => _response(
      '',
      status: 301,
      location: '/video/41/revised-still-life/',
    );
    await expectLater(
      client.list(page: 1, query: ''),
      throwsA(isA<DioException>()),
    );
    expect(adapter.requests, hasLength(1));
    adapter.requests.clear();

    await expectLater(client.detail(41), throwsA(isA<DioException>()));
    expect(adapter.requests, hasLength(2));
  });

  test('a denied detail does not try another route', () async {
    adapter.respond = (_) => _response('Access denied', status: 403);
    await expectLater(
      client.detail(41, path: '/video/41/still-life/'),
      throwsA(
        isA<DioException>().having(
          (e) => e.response?.statusCode,
          'status',
          403,
        ),
      ),
    );
    expect(adapter.requests, hasLength(1));
  });

  test(
    'invalid detail paths and returned identities cannot change video ID',
    () async {
      for (final path in [
        'https://rule34video.com/video/41/still-life/',
        '/video/42/wrong-id/',
        '/video/41/not%2Fa-slug/',
        '/video/41/still-life/?token=fixture',
      ]) {
        await expectLater(client.detail(41, path: path), throwsFormatException);
      }
      expect(adapter.requests, isEmpty);

      adapter.respond = (_) => _fixture('detail');
      await expectLater(client.detail(42), throwsFormatException);
      expect(adapter.requests, hasLength(1));
    },
  );

  test('cancels an outstanding detail request', () async {
    final arrived = Completer<void>();
    adapter.respond = (_) async {
      arrived.complete();
      return await Completer<ResponseBody>().future;
    };
    final cancel = CancelToken();
    final result = client.detail(41, cancelToken: cancel);
    final validation = expectLater(
      result,
      throwsA(
        isA<DioException>().having(
          (e) => e.type,
          'type',
          DioExceptionType.cancel,
        ),
      ),
    );
    await arrived.future;
    cancel.cancel();
    await validation;
    expect(adapter.requests, hasLength(1));
  });

  test('playback permits the observed HTTPS site and CDN paths only', () {
    bool allowed(String raw) => rule34VideoAllowsMedia(Uri.parse(raw));
    expect(
      allowed('https://rule34video.com/get_file/41/video.mp4/?token=fixture'),
      isTrue,
    );
    expect(
      allowed(
        'https://eu-cdn10-prem.boomio-cdn.com/remote_control.php?token=fixture',
      ),
      isTrue,
    );
    for (final raw in [
      'http://rule34video.com/get_file/41/video.mp4/',
      'https://rule34video.com:8443/get_file/41/video.mp4/',
      'https://fake@rule34video.com/get_file/41/video.mp4/',
      'https://rule34video.com/get_file/41/video.mp4/#fragment',
      'https://rule34video.com/get_file/41/folder%2Fvideo.mp4/',
      'https://rule34video.com/other/video.mp4',
      'https://rule34video.com/get_file/41/video.webm/',
      'https://eu-cdn10-prem.boomio-cdn.com/elsewhere',
      'https://eu-cdn10-prem.boomio-cdn.com.example/remote_control.php',
      'https://unverified.boomio-cdn.com/remote_control.php',
    ]) {
      expect(allowed(raw), isFalse, reason: raw);
    }
  });
}

String _read(String name) =>
    File('test/rule34video/fixtures/$name.html').readAsStringSync();

ResponseBody _fixture(String name) => _response(_read(name));

ResponseBody _response(
  String body, {
  int status = 200,
  String contentType = 'text/html; charset=utf-8',
  String? retryAfter,
  String? location,
}) => ResponseBody.fromString(
  body,
  status,
  headers: {
    Headers.contentTypeHeader: [contentType],
    if (retryAfter != null) 'retry-after': [retryAfter],
    if (location != null) 'location': [location],
  },
);

final class _FixtureAdapter implements HttpClientAdapter {
  final requests = <RequestOptions>[];
  late FutureOr<ResponseBody> Function(RequestOptions) respond;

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
