import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:booru_clients/rule34video.dart';
import 'package:boorusama/boorus/rule34video/client_provider.dart';
import 'package:boorusama/boorus/rule34video/posts.dart';
import 'package:boorusama/boorus/rule34video/rule34video_repository.dart';
import 'package:boorusama/core/bookmarks/src/types/bookmark_identity.dart';
import 'package:boorusama/core/boorus/booru/types.dart';
import 'package:boorusama/core/configs/config/types.dart';
import 'package:boorusama/core/configs/create/src/types/quick_profile_site.dart';
import 'package:boorusama/core/configs/manage/providers.dart';
import 'package:boorusama/core/http/client/coordination.dart';
import 'package:boorusama/core/posts/links/boorusama_post_link.dart';
import 'package:boorusama/core/posts/links/linked_post_provider.dart';
import 'package:boorusama/core/posts/post/providers.dart';
import 'package:boorusama/core/posts/post/types.dart';
import 'package:boorusama/core/posts/rating/types.dart';
import 'package:boorusama/core/search/selected_tags/types.dart';
import 'package:boorusama/core/settings/providers.dart';
import 'package:boorusama/core/settings/types.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const _signature = 'unique-test-signature';
final _profile = BooruConfig.defaultConfig(
  booruType: BooruType.rule34video,
  url: 'https://rule34video.com/',
  customDownloadFileNameFormat: null,
);

void main() {
  test('artist paging reuses the lookup only for the current search', () async {
    final adapter = _FixtureAdapter((request) {
      if (request.uri.path == '/models_json.php') {
        return ResponseBody.fromString(
          '{"items":[{"model_id":42,"name":"Studio A"}]}',
          200,
          headers: {
            'content-type': ['application/json'],
          },
        );
      }
      expect(request.uri.queryParameters['model_ids'], '42');
      return _html(_search);
    });
    final container = _container(adapter);
    addTearDown(container.dispose);
    final repo = _repository(container, _profile);
    for (final page in [1, 2, 1]) {
      final result = await repo.getPosts('artist:"Studio A"', page).run();
      expect(result.fold((e) => throw e, (value) => value.posts), hasLength(1));
    }
    expect(adapter.requests.map((request) => request.uri.path), [
      '/models_json.php',
      '/search/',
      '/search/',
      '/models_json.php',
      '/search/',
    ]);
  });

  test('the quick profile uses the credential-free single-site engine', () {
    expect(BooruType.fromLegacyId(40), BooruType.rule34video);
    const booru = BooruScaffold(config: BooruYamlConfigs.rule34video);
    final site = QuickProfileSiteCatalog.fromBoorus([booru]).single;
    expect(site.url, rule34VideoSite.toString());
    expect(site.authentication, QuickProfileAuthentication.unnecessary);
    expect(site.toEditId().initialName, 'Rule34Video');
    expect(site.booruType.isSingleSite, isTrue);
    expect(site.booruType.canDownloadMultipleFiles, isFalse);
    expect(isRule34VideoProfile(_profile.auth), isTrue);
  });

  test(
    'listing request preserves the search phrase and source pager',
    () async {
      final adapter = _FixtureAdapter((request) {
        expect(request.uri.path, '/search/');
        expect(
          request.uri.queryParameters['q'],
          'animated animated short clip',
        );
        expect(request.uri.queryParameters['from_videos'], '02');
        return _html(_search);
      });
      final container = _container(adapter);
      addTearDown(container.dispose);
      final results =
          (await _repository(
            container,
            _profile,
          ).getPosts('animated animated short clip', 2, limit: 99).run()).fold(
            (error) => throw error,
            (result) => result,
          );

      expect(results.hasMore, isTrue);
      expect(results.maxPage, 3);
      final post = results.posts.single;
      expect(post.id, 42);
      expect(post.duration, 65);
      expect(post.rating, Rating.explicit);
      expect(post.isVideo, isTrue);
      expect(post.videoUrl, isEmpty);
      expect(post.booruData, isA<Rule34VideoPostData>());
      expect(adapter.requests, hasLength(1));
    },
  );

  test(
    'only a covered public listing count is exact for parsed cards',
    () async {
      for (final total in [1, 2]) {
        final markup = _search
            .replaceFirst(_nextPage, '')
            .replaceFirst(
              '<section id=',
              '<section class="fs-list" data-total="$total" id=',
            );
        final adapter = _FixtureAdapter((_) => _html(markup));
        final container = _container(adapter);
        addTearDown(container.dispose);
        final result = await _repository(
          container,
          _profile,
        ).getPosts('short clip', 1).run();
        final page = result.fold((error) => throw error, (value) => value);
        expect(page.posts, hasLength(1));
        expect(page.total, total);
        expect(page.exactResultCount, total == 1 ? 1 : null);
        expect(adapter.requests, hasLength(1));
      }
    },
  );

  test('search chips preserve word spaces and literal underscores', () async {
    final adapter = _FixtureAdapter((request) {
      final terminal = request.uri.queryParameters['q'] == 'maid_service';
      return _html(terminal ? _search.replaceFirst(_nextPage, '') : _search);
    });
    final container = _container(adapter);
    addTearDown(container.dispose);
    final repository = _repository(container, _profile);
    final phrase = SearchTagSet.fromList(const ['maid service']);
    final underscored = SearchTagSet.fromList(const ['maid_service']);
    final raw = SearchTagSet.empty()
      ..addTag(const TagSearchItem.raw(tag: 'maid service | maid_service'));

    expect(phrase.rawTags, underscored.rawTags);
    for (final (controller, page, maxPage) in [
      (phrase, 2, 3),
      (underscored, 1, 1),
      (raw, 2, 3),
    ]) {
      final result = await repository
          .getPostsFromController(controller, page)
          .run();
      final posts = result.fold((error) => throw error, (posts) => posts);
      expect(posts.maxPage, maxPage);
      expect(posts.hasMore, page < maxPage);
    }

    expect(
      adapter.requests.map((request) => request.uri.queryParameters['q']),
      ['maid service', 'maid_service', 'maid service | maid_service'],
    );
    expect(
      adapter.requests.map(
        (request) => request.uri.queryParameters['from_videos'],
      ),
      ['02', null, '02'],
    );
  });

  test('hide explicit returns before transport', () async {
    final adapter = _FixtureAdapter(
      (request) => throw StateError('unexpected'),
    );
    final container = _container(adapter);
    addTearDown(container.dispose);
    final profile = BooruConfig.fromJson({
      ..._profile.toJson(),
      'id': 'df500858-cdb6-4a18-92ab-97cf183bb7a0',
      'ratingFilter': 'hideExplicit',
    });
    final result =
        (await _repository(
          container,
          profile,
        ).getPosts('', 1, limit: 20).run()).fold(
          (error) => throw error,
          (result) => result,
        );
    expect(result.posts, isEmpty);
    expect(result.hasMore, isFalse);
    expect(result.maxPage, 1);
    expect(result.exactResultCount, 0);
    expect(adapter.requests, isEmpty);
  });

  test(
    'a shared link loads on its own and keeps volatile URLs out of snapshots',
    () async {
      final adapter = _FixtureAdapter((request) {
        expect(request.uri.path, '/video/42/video/');
        return _html(_detail);
      });
      final container = _container(adapter);
      addTearDown(container.dispose);

      const codec = StoredPostCodec();
      const payload = Rule34VideoPostCodec();
      final initial = rule34VideoPostFromItem(
        const Rule34VideoItem(
          id: 42,
          title: 'Short clip',
          detailPath: '/video/42/earlier-title/',
        ),
      );
      final link = BoorusamaPostLink.fromPost(initial)!;
      expect(link.key, 'id:42');
      expect(link.uri.toString(), isNot(contains('earlier-title')));
      final provider = linkedPostProvider((
        BoorusamaPostLink.parse(link.uri.toString()),
        _profile,
      ));
      final listener = container.listen(provider, (_, _) {});
      addTearDown(listener.close);
      final reopened = (await container.read(provider.future))!;
      expect(reopened.tags, {'short clip'});
      expect(
        const Rule34VideoPostLinkGenerator().getLink(reopened),
        'https://rule34video.com/video/42/updated-title/',
      );
      expect(
        BookmarkIdentity.fromPost(initial),
        BookmarkIdentity.fromPost(reopened),
      );

      final snapshot = codec.encode(reopened, dataCodec: payload);
      final encoded = jsonEncode(snapshot.toJson());
      expect(encoded, isNot(contains(_signature)));
      expect(encoded, isNot(contains('/get_file/')));
      expect(snapshot.codecVersion, 1);
      final decoded = codec.decode(
        StoredPostSnapshot.fromJson(
          jsonDecode(encoded) as Map<String, dynamic>,
        ),
        dataCodec: payload,
      );
      expect(
        (decoded as StoredPostDecodeSuccess).post.booruData,
        reopened.booruData,
      );
      expect(
        BookmarkIdentity.fromPost(decoded.post),
        BookmarkIdentity.fromPost(initial),
      );
      expect(adapter.requests, hasLength(1));
    },
  );

  for (final removeProfile in [false, true]) {
    test(
      'a pending shared link cancels its HTML when ${removeProfile ? 'the profile is removed' : 'the route closes'}',
      () async {
        final started = Completer<void>();
        final response = Completer<ResponseBody>();
        final adapter = _FixtureAdapter((request) {
          expect(request.uri.path, '/video/42/video/');
          started.complete();
          return response.future;
        });
        final profiles = _Profiles();
        final coordinator = ApiRequestCoordinator();
        addTearDown(coordinator.dispose);
        final container = _container(
          adapter,
          profiles: profiles,
          coordinator: coordinator,
        );
        addTearDown(container.dispose);
        expect(container.read(booruConfigProvider), [_profile]);
        final link = BoorusamaPostLink.fromPost(
          rule34VideoPostFromItem(
            const Rule34VideoItem(
              id: 42,
              title: 'Short clip',
              detailPath: '/video/42/updated-title/',
            ),
          ),
        )!;
        final provider = linkedPostProvider((link, _profile));
        final subscription = container.listen(provider, (_, _) {});

        await started.future;
        addTearDown(() => response.complete(_html(_detail)));
        final cancellation = adapter.cancellations.single;
        expect(cancellation, isNotNull);

        if (removeProfile) {
          profiles.removeAll();
        } else {
          subscription.close();
        }

        await cancellation!.timeout(const Duration(seconds: 10));
        if (removeProfile) {
          expect(await container.read(provider.future), isNull);
        }
      },
    );
  }

  test('media transport confines every hop and drops credentials', () async {
    const origin =
        'https://rule34video.com/get_file/1/test/42/video_360.mp4/?v-acctoken=$_signature';
    const allowed =
        'https://eu-cdn10-prem.boomio-cdn.com/remote_control.php?k=test';
    const denied =
        'https://eu-cdn10-prem.boomio-cdn.com.example/remote_control.php';
    var redirect = allowed;
    final adapter = _FixtureAdapter((request) {
      expect(request.followRedirects, isFalse);
      expect(
        request.headers.keys.map((key) => key.toLowerCase()),
        isNot(contains('cookie')),
      );
      expect(
        request.headers.keys.map((key) => key.toLowerCase()),
        isNot(contains('authorization')),
      );
      expect(request.headers['Range'], 'bytes=0-31');
      return request.uri.host == rule34VideoSite.host
          ? ResponseBody.fromString(
              '',
              302,
              headers: {
                'location': [redirect],
              },
            )
          : ResponseBody.fromString('mp4 fixture', 206);
    });
    final source = Dio()..httpClientAdapter = adapter;
    var current = true;
    final dio = createRule34VideoMediaTransport(source, current: () => current);
    addTearDown(() => dio.close(force: true));
    addTearDown(() => source.close(force: true));

    Future<Response<String>> fetch(String url) => dio.get<String>(
      url,
      options: Options(
        extra: const {apiMediaRequestKey: true},
        headers: const {
          'Range': 'bytes=0-31',
          'Cookie': 'test',
          'Authorization': 'test',
        },
      ),
    );

    expect((await fetch(origin)).statusCode, 206);
    expect(adapter.requests.map((r) => r.uri), [
      Uri.parse(origin),
      Uri.parse(allowed),
    ]);
    adapter.requests.clear();
    redirect = denied;
    await expectLater(fetch(origin), throwsA(isA<DioException>()));
    expect(adapter.requests.map((r) => r.uri), [Uri.parse(origin)]);
    adapter.requests.clear();
    await expectLater(fetch(denied), throwsA(isA<DioException>()));
    current = false;
    await expectLater(fetch(origin), throwsA(isA<DioException>()));
    expect(adapter.requests, isEmpty);
  });
}

ProviderContainer _container(
  _FixtureAdapter adapter, {
  _Profiles? profiles,
  ApiRequestCoordinator? coordinator,
}) {
  final dio = Dio()..httpClientAdapter = adapter;
  if (coordinator != null) coordinateApiDio(dio, coordinator);
  addTearDown(() => dio.close(force: true));
  return ProviderContainer(
    overrides: [
      booruConfigProvider.overrideWith(() => profiles ?? _Profiles()),
      listingSettingsForAuthProvider.overrideWith(
        (ref, auth) => Settings.defaultSettings.listing,
      ),
      rule34VideoClientProvider.overrideWith(
        (ref, auth) => Rule34VideoClient(dio),
      ),
      originAwarePostRepoProvider.overrideWith(
        (ref, config) => OriginAwarePostRepository.fromConfig(
          delegate: Rule34VideoRepository(ref: ref).post(config.search),
          config: config,
        ),
      ),
    ],
  );
}

class _Profiles extends BooruConfigNotifier {
  _Profiles() : super(initialConfigs: [_profile]);

  void removeAll() => state = [];
}

PostRepository<Post> _repository(
  ProviderContainer container,
  BooruConfig config,
) => container.read(originAwarePostRepoProvider(config));

ResponseBody _html(String body) => ResponseBody.fromString(
  body,
  200,
  headers: {
    'content-type': ['text/html; charset=utf-8'],
  },
);

class _FixtureAdapter implements HttpClientAdapter {
  _FixtureAdapter(this.respond);

  final FutureOr<ResponseBody> Function(RequestOptions) respond;
  final requests = <RequestOptions>[];
  final cancellations = <Future<void>?>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    cancellations.add(cancelFuture);
    return respond(options);
  }

  @override
  void close({bool force = false}) {}
}

const _nextPage =
    '<nav class="fs-pager"><a rel="next" data-page="3" href="/search/3/">Next</a></nav>';
const _search =
    '''
<section id="custom_list_videos_videos_list_search">
  <div id="custom_list_videos_videos_list_search_items">
    <article data-video-card-id="42">
      <a class="th" title="Short clip" href="/video/42/updated-title/">
        <img class="thumb" src="/contents/42/poster.jpg" width="320" height="180">
        <span class="time">1:05</span>
      </a>
    </article>
  </div>
  $_nextPage
</section>
''';

const _detail =
    '''
<link rel="canonical" href="https://rule34video.com/video/42/updated-title/">
<h1>Short clip</h1>
<a class="tag_item" href="/tags/short-clip/">short clip</a>
<script>
  var flashvars = {
    video_url: "https://rule34video.com/get_file/1/test/42/video_360.mp4/?v-acctoken=$_signature",
    video_url_text: "360p",
    preview_url: "https://rule34video.com/contents/42/poster.jpg"
  };
</script>
''';
