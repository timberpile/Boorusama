import 'dart:convert';

import 'package:booru_clients/pixiv.dart';
import 'package:dio/dio.dart';
import 'package:test/test.dart';

import 'mock_pixiv_server.dart';

void main() {
  late MockPixivServer server;
  late PixivClient client;
  const path = '/v2/illust/related';

  setUp(() async {
    server = MockPixivServer();
    client = PixivClient(baseUrl: await server.start(), accessToken: 'fixture');
  });
  tearDown(() => server.stop());

  test(
    'uses the anchor and preserves each indexed continuation value',
    () async {
      server.responseBody = jsonEncode({
        'illusts': [
          {'id': 100},
          {'id': 200},
        ],
        'next_url':
            '$kPixivApiBaseUrl$path?illust_id=42&filter=for_ios'
            '&seed_illust_ids%5B0%5D=42&viewed%5B0%5D=100&viewed%5B1%5D=200',
      });

      final first = await client.getRelatedIllusts(illustId: 42);
      expect(first.illusts.map((dto) => dto.id), [100, 200]);
      expect(server.lastRequest!.requestedUri.path, path);
      expect(server.lastRequest!.requestedUri.queryParameters, {
        'illust_id': '42',
        'filter': 'for_ios',
      });

      server.responseBody = '{"illusts":[{"id":300}],"next_url":null}';
      final next = await client.getRelatedIllusts(
        illustId: 42,
        cursor: first.nextCursor,
      );
      expect(next.illusts.single.id, 300);
      expect(next.nextCursor, isNull);
      expect(server.lastRequest!.headers['authorization'], 'Bearer fixture');
      expect(server.lastRequest!.requestedUri.queryParameters, {
        'illust_id': '42',
        'filter': 'for_ios',
        'seed_illust_ids[0]': '42',
        'viewed[0]': '100',
        'viewed[1]': '200',
      });

      await expectLater(
        client.getRelatedIllusts(illustId: 43, cursor: first.nextCursor),
        throwsArgumentError,
      );
    },
  );

  const scope = '$kPixivApiBaseUrl$path?illust_id=42&filter=for_ios';

  test(
    'preserves numeric wire order without making cursor identity order-sensitive',
    () async {
      final viewed = [for (var i = 0; i < 30; i++) 'viewed%5B$i%5D=${100 + i}'];
      final seed = [
        for (var i = 0; i < 12; i++) 'seed_illust_ids%5B$i%5D=${200 + i}',
      ];
      Future<PixivRelatedCursor> cursor(List<String> fields) async {
        server.responseBody = jsonEncode({
          'illusts': [],
          'next_url': '$scope&offset=30&${fields.join('&')}',
        });
        return (await client.getRelatedIllusts(illustId: 42)).nextCursor!;
      }

      final fields = [...seed, ...viewed];
      final first = await cursor(fields);
      final reversed = await cursor(fields.reversed.toList());
      expect({first, reversed}, hasLength(1));
      server.responseBody = '{"illusts":[]}';
      await client.getRelatedIllusts(illustId: 42, cursor: first);
      final sent = server.lastRequest!.requestedUri;
      expect(sent.queryParameters.keys.where((k) => k.startsWith('viewed')), [
        for (var i = 0; i < 30; i++) 'viewed[$i]',
      ]);
      expect(sent.queryParameters['offset'], '30');
      expect(sent.queryParameters['seed_illust_ids[10]'], '210');
    },
  );

  test(
    'preserves repeated bracket values, including duplicates, on the fixed endpoint',
    () async {
      server.responseBody = jsonEncode({
        'illusts': [],
        'next_url':
            '$scope&seed_illust_ids%5B%5D=42&seed_illust_ids[]=43&viewed[]=103&viewed%5B%5D=101&viewed[]=103',
      });
      final first = await client.getRelatedIllusts(illustId: 42);
      server.responseBody = '{"illusts":[],"next_url":null}';
      final last = await client.getRelatedIllusts(
        illustId: 42,
        cursor: first.nextCursor,
      );
      final sent = server.lastRequest!.requestedUri;
      expect(sent.path, path);
      expect(sent.queryParametersAll['viewed[]'], ['103', '101', '103']);
      expect(sent.queryParametersAll['seed_illust_ids[]'], ['42', '43']);
      expect(last.nextCursor, isNull);
    },
  );

  for (final end in <Map<String, Object?>>[
    {},
    {'next_url': null},
    {'next_url': ''},
  ]) {
    test('empty recommendations terminate for $end', () async {
      server.responseBody = jsonEncode({'illusts': [], ...end});
      final page = await client.getRelatedIllusts(illustId: 42);
      expect(page.illusts, isEmpty);
      expect(page.nextCursor, isNull);
    });
  }

  for (final tail in [
    '',
    '&offset=0',
    '&offset=30&offset=60',
    '&offset=30&filter=for_ios',
    '&viewed[]=1&viewed[0]=2',
    '&viewed[]=1&viewed[]=0',
    '&viewed[01]=1',
    '&unexpected=1',
    '&offset=30#fragment',
  ]) {
    test('rejects invalid continuation fields "$tail"', () async {
      server.responseBody = jsonEncode({
        'illusts': [],
        'next_url': '$scope$tail',
      });
      await expectLater(
        client.getRelatedIllusts(illustId: 42),
        throwsFormatException,
      );
    });
  }

  test(
    'invalid list entries and HTTP 200 errors cannot look like the end',
    () async {
      for (final body in [
        '{}',
        '{"illusts":[null]}',
        '{"illusts":[false]}',
        '{"illusts":[],"next_url":false}',
      ]) {
        server.responseBody = body;
        await expectLater(
          client.getRelatedIllusts(illustId: 42),
          throwsFormatException,
        );
      }
      server.responseBody = '{"illusts":[],"error":{"message":"unavailable"}}';
      await expectLater(
        client.getRelatedIllusts(illustId: 42),
        throwsA(isA<PixivApiException>()),
      );
    },
  );

  for (final url in [
    'https://other.example$path?illust_id=42&filter=for_ios',
    '$kPixivApiBaseUrl/v1/illust/detail?illust_id=42&filter=for_ios',
    '$kPixivApiBaseUrl$path?illust_id=43&filter=for_ios',
    '$kPixivApiBaseUrl$path?illust_id=42&filter=for_ios&viewed[0]=1&viewed[0]=2',
  ]) {
    test('rejects a mismatched or ambiguous continuation $url', () async {
      server.responseBody = jsonEncode({'illusts': [], 'next_url': url});
      await expectLater(
        client.getRelatedIllusts(illustId: 42),
        throwsFormatException,
      );
    });
  }

  test(
    'does not follow redirects with the Pixiv authorization header',
    () async {
      server.statusCode = 302;
      server.responseHeaders = {'location': 'https://other.example/related'};
      await expectLater(
        client.getRelatedIllusts(illustId: 42, cancelToken: CancelToken()),
        throwsA(isA<PixivException>()),
      );
    },
  );
}
