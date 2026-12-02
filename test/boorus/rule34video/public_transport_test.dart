import 'dart:typed_data';

import 'package:boorusama/boorus/rule34video/client_provider.dart';
import 'package:boorusama/core/boorus/booru/types.dart';
import 'package:boorusama/core/configs/config/types.dart';
import 'package:boorusama/core/http/client/coordination.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Dio dio;
  late _CaptureAdapter delegate;
  late BooruConfig profile;

  setUp(() {
    delegate = _CaptureAdapter();
    profile = BooruConfig.defaultConfig(
      booruType: BooruType.rule34video,
      url: 'https://rule34video.com/',
      customDownloadFileNameFormat: null,
    );
    dio = Dio(BaseOptions(followRedirects: true))
      ..httpClientAdapter = createRule34VideoPublicHttpAdapter(
        delegate,
        profile.auth,
      );
  });
  tearDown(() => dio.close(force: true));

  test(
    'public reads remove credentials and disallow redirects at transport',
    () async {
      for (final path in [
        '/tags_json.php?q=study&id=true',
        '/categories_json.php?q=study',
        '/models_json.php?q=study',
        '/tag_wiki.php?q=study&action=tags&view=search&g=characters',
        '/search/?q=&tag_ids=all%2C2&temp_skip_items=cat%3A3&sort_by=post_date'
            '&mode=async&function=get_block&block_id=custom_list_videos_videos_list_search'
            '&from_videos=02&from_albums=02',
        '/latest-updates/2/?sort_by=rating',
        '/video/7/study/?mode=async&function=get_block'
            '&block_id=video_comments_video_comments&from_comments=2',
      ]) {
        await dio.getUri<String>(
          Uri.parse('https://rule34video.com$path'),
          options: Options(
            headers: const {
              'Cookie': 'fixture-cookie',
              'Authorization': 'fixture-authorization',
              'Proxy-Authorization': 'fixture-proxy-authorization',
              'Referer': 'https://rule34video.com/',
            },
          ),
        );
        final request = delegate.requests.last;
        expect(request.uri.path, path.split('?').first);
        expect(request.followRedirects, isFalse);
        final headers = request.headers.map(
          (name, value) => MapEntry(name.toLowerCase(), value),
        );
        expect(headers, isNot(contains('cookie')));
        expect(headers, isNot(contains('authorization')));
        expect(headers, isNot(contains('proxy-authorization')));
        expect(headers['referer'], 'https://rule34video.com/');
      }
      expect(delegate.requests, hasLength(7));
    },
  );

  test(
    'scheduled jobs can read a listing while passive details stay blocked',
    () async {
      await runWithApiRequestContext(
        const ApiRequestContext(requestClass: ApiRequestClass.automatic),
        () async {
          await dio.get<String>(
            'https://rule34video.com/search/?q=study&sort_by=post_date',
          );
          await expectLater(
            dio.get<String>('https://rule34video.com/video/41/still-life/'),
            throwsA(
              isA<DioException>().having(
                (error) => error.error,
                'reason',
                isA<ApiRequestDeferredException>(),
              ),
            ),
          );
        },
      );
      expect(delegate.requests.single.uri.path, '/search/');
    },
  );

  test(
    'viewer preloading admits only guarded canonical detail reads',
    () async {
      final preload = Dio()
        ..httpClientAdapter = createRule34VideoPublicHttpAdapter(
          delegate,
          profile.auth,
          viewerPreload: true,
        );
      addTearDown(preload.close);
      await runWithApiRequestContext(
        ApiRequestContext(
          requestClass: ApiRequestClass.preload,
          cancelToken: CancelToken(),
          canStart: () => true,
        ),
        () async {
          await preload.get<String>('https://rule34video.com/video/41/study/');
          for (final url in [
            'https://rule34video.com/search/?q=study',
            'https://rule34video.com/video/41/study/?mode=async',
            'https://example.invalid/video/41/study/',
          ]) {
            await expectLater(
              preload.get<String>(url),
              throwsA(isA<DioException>()),
            );
          }
        },
      );
      expect(delegate.requests.single.uri.path, '/video/41/study/');
    },
  );

  test('unrelated endpoints and passive suggestions never reach the delegate', () async {
    for (final url in [
      'https://rule34video.com/other.php?q=study',
      'https://rule34video.com/tags_json.php?q=study&id=true&q=other',
      'https://rule34video.com/tag_wiki.php?q=study&view=search&g=characters&action=edit',
      'https://rule34video.com/search/?q=study&action=write',
      'https://rule34video.com/search/?q=study&mode=async&function=get_block'
          '&block_id=user_favorites&from_videos=02&from_albums=02',
      'https://rule34video.com/video/7/study/?mode=async&function=get_block'
          '&block_id=video_comments_video_comments&from_comments=2&video_id=9',
      'https://rule34video.com/latest-updates/?sort_by=unknown',
      'https://rule34video.com.example.invalid/tags_json.php?q=study&id=true',
    ]) {
      await expectLater(
        dio.getUri<String>(Uri.parse(url)),
        throwsA(isA<DioException>()),
      );
    }
    final allowed = Uri.parse(
      'https://rule34video.com/tags_json.php?q=study&id=true',
    );
    await expectLater(
      dio.postUri<String>(allowed),
      throwsA(isA<DioException>()),
    );
    await expectLater(
      dio.getUri<String>(
        allowed,
        options: Options(extra: const {apiMediaRequestKey: true}),
      ),
      throwsA(isA<DioException>()),
    );
    await expectLater(
      runWithApiRequestContext(
        const ApiRequestContext(requestClass: ApiRequestClass.automatic),
        () => dio.getUri<String>(allowed),
      ),
      throwsA(
        isA<DioException>().having(
          (error) => error.error,
          'passive-budget result',
          isA<ApiRequestDeferredException>(),
        ),
      ),
    );
    expect(delegate.requests, isEmpty);
  });
}

class _CaptureAdapter implements HttpClientAdapter {
  final requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return ResponseBody.fromString('fixture', 200);
  }

  @override
  void close({bool force = false}) {}
}
