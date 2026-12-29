import 'dart:typed_data';

import 'package:booru_clients/rule34video.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/boorus/booru/types.dart';
import '../../core/configs/config/types.dart';
import '../../core/http/client/coordination.dart';
import '../../core/http/client/providers.dart';
import '../../core/http/client/src/data/source_media_http_adapter.dart';

bool isRule34VideoProfile(BooruConfigAuth config) {
  final uri = Uri.tryParse(config.url);
  return config.booruType == BooruType.rule34video &&
      config.anonymousReadScope == null &&
      uri != null &&
      isRule34VideoOrigin(uri) &&
      (uri.path.isEmpty || uri.path == '/') &&
      !uri.hasQuery;
}

final rule34VideoDioProvider = Provider.family<Dio, BooruConfigAuth>(
  (ref, auth) => _publicDio(ref, auth),
);

Dio _publicDio(Ref ref, BooruConfigAuth auth, {bool viewerPreload = false}) {
  final dio = newGenericDio(
    baseUrl: rule34VideoSite.toString(),
    userAgent: ref.watch(defaultUserAgentProvider),
    apiCoordinator: ref.watch(apiRequestCoordinatorProvider),
    headers: {'Referer': rule34VideoSite.toString()},
  );
  dio.options.followRedirects = false;
  dio.httpClientAdapter = createRule34VideoPublicHttpAdapter(
    dio.httpClientAdapter,
    auth,
    viewerPreload: viewerPreload,
  );
  ref.onDispose(() => dio.close(force: true));
  return dio;
}

HttpClientAdapter createRule34VideoPublicHttpAdapter(
  HttpClientAdapter delegate,
  BooruConfigAuth auth, {
  bool viewerPreload = false,
}) => _Rule34VideoAdapter(
  delegate,
  (request) =>
      isRule34VideoProfile(auth) &&
      (viewerPreload
          ? request.extra[apiMediaRequestKey] != true &&
                request.method == 'GET' &&
                _isCanonicalDetail(request.uri)
          : (rule34VideoAllowsPoster(request.uri) ||
                (request.extra[apiMediaRequestKey] != true &&
                    _allowsPublicRead(request.uri)))),
  viewerPreload: viewerPreload,
);

final rule34VideoViewerPreloadClientProvider =
    Provider.family<Rule34VideoClient, BooruConfigAuth>(
      (ref, auth) => Rule34VideoClient(
        _publicDio(ref, auth, viewerPreload: true),
      ),
    );

final rule34VideoClientProvider =
    Provider.family<Rule34VideoClient, BooruConfigAuth>(
      (ref, auth) => Rule34VideoClient(ref.watch(rule34VideoDioProvider(auth))),
    );

final rule34VideoMediaDioProvider = Provider.family<Dio, BooruConfigAuth>(
  (ref, auth) {
    // Media reads use the media adapter directly. The HTML coordinator remains
    // responsible for HTML cooldown and pacing, including across profiles.
    final raw = newGenericDio(
      baseUrl: rule34VideoSite.toString(),
      userAgent: ref.watch(defaultUserAgentProvider),
      headers: {'Referer': rule34VideoSite.toString()},
    );
    var current = true;
    final dio = createRule34VideoMediaTransport(
      raw,
      current: () => current && isRule34VideoProfile(auth),
    );
    ref.onDispose(() {
      current = false;
      dio.close(force: true);
      raw.close(force: true);
    });
    return dio;
  },
);

Dio createRule34VideoMediaTransport(
  Dio source, {
  required bool Function() current,
}) =>
    Dio(source.options.copyWith(maxRedirects: 3))
      ..httpClientAdapter = SourceMediaHttpClientAdapter(
        delegate: _Rule34VideoAdapter(
          source.httpClientAdapter,
          (options) => rule34VideoAllowsMedia(options.uri),
        ),
        source: rule34VideoSite,
        current: current,
      );

final _browsePath = RegExp(r'^/latest-updates/(?:[1-9][0-9]*/)?$');

const _listingSorts = {
  '',
  'post_date',
  'video_viewed',
  'rating',
  'duration',
  'pseudo_rand',
};

const _searchCriteria = {
  'q',
  'sort_by',
  'tag_ids',
  'category_ids',
  'model_ids',
  'temp_skip_items',
  'flag1',
  'rd_flag1',
  'post_date_from',
  'post_date_to',
  'duration_from',
  'duration_to',
  'is_hd',
  'flag2',
};

const _searchContinuation = {
  'mode',
  'function',
  'block_id',
  'from_videos',
  'from_albums',
};

bool _allowsPublicRead(Uri uri) =>
    _allowsHtml(uri) || rule34VideoAllowsSuggestions(uri);

bool _isCanonicalDetail(Uri uri) =>
    isRule34VideoOrigin(uri) &&
    !uri.hasQuery &&
    rule34VideoIdFromPath(uri.path) != null;

bool _allowsHtml(Uri uri) {
  if (!isRule34VideoOrigin(uri)) return false;
  if (rule34VideoAllowsMemberUploads(uri) || rule34VideoAllowsCollection(uri)) {
    return true;
  }
  if (_browsePath.hasMatch(uri.path)) {
    final params = uri.queryParametersAll;
    return !uri.hasQuery ||
        (params.length == 1 &&
            _listingSorts.contains(params['sort_by']?.singleOrNull));
  }
  if (uri.path != '/search/') {
    return _isCanonicalDetail(uri) || rule34VideoAllowsDetailBlock(uri);
  }

  final params = uri.queryParametersAll;
  if (params.values.any((values) => values.length != 1)) return false;
  final values = uri.queryParameters;
  final sort = values['sort_by'];
  if (!values.containsKey('q') ||
      (sort != null && !_listingSorts.contains(sort)) ||
      values.keys.any(
        (key) =>
            !_searchCriteria.contains(key) &&
            !_searchContinuation.contains(key),
      )) {
    return false;
  }
  if (!values.keys.any(_searchContinuation.contains)) return true;
  final page = int.tryParse(values['from_videos'] ?? '');
  return values['mode'] == 'async' &&
      values['function'] == 'get_block' &&
      values['block_id'] == 'custom_list_videos_videos_list_search' &&
      page != null &&
      page > 1 &&
      values['from_videos'] == values['from_albums'];
}

final class _Rule34VideoAdapter implements HttpClientAdapter {
  const _Rule34VideoAdapter(
    this.delegate,
    this.allows, {
    this.viewerPreload = false,
  });

  final HttpClientAdapter delegate;
  final bool Function(RequestOptions) allows;
  final bool viewerPreload;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    if (!allows(options) ||
        !const ['GET', 'HEAD'].contains(options.method) ||
        options.data != null ||
        requestStream != null) {
      throw DioException(
        requestOptions: options,
        message: 'Rule34Video request destination unavailable',
      );
    }
    final poster = rule34VideoAllowsPoster(options.uri);
    if (!poster && _allowsPublicRead(options.uri)) {
      final context =
          options.extra[apiRequestContextKey] as ApiRequestContext? ??
          ApiRequestContext.current();
      final isListing =
          options.uri.path == '/search/' ||
          rule34VideoAllowsMemberVideoListing(options.uri) ||
          _browsePath.hasMatch(options.uri.path);
      final preparing =
          viewerPreload &&
          context.requestClass == ApiRequestClass.preload &&
          context.canStart != null &&
          context.cancelToken != null;
      if (context.isPassive && !preparing && (!isListing || context.isBulk)) {
        throw DioException(
          requestOptions: options,
          error: const ApiRequestDeferredException(ApiWaitReason.passiveBudget),
        );
      }
    }
    final headers = Map<String, dynamic>.of(options.headers)
      ..removeWhere(
        (name, _) => const {
          'authorization',
          'cookie',
          'proxy-authorization',
        }.contains(name.toLowerCase()),
      );
    // The media adapter calls this method again for every redirect. Disabling
    // adapter-level redirects keeps each destination under the same policy.
    final response = delegate.fetch(
      options.copyWith(
        followRedirects: false,
        headers: headers,
        extra: {...options.extra, if (poster) apiMediaRequestKey: true},
      ),
      null,
      cancelFuture,
    );
    if (!poster) return response;
    return response.then((body) async {
      final type = body.headers.entries
          .where(
            (header) => header.key.toLowerCase() == Headers.contentTypeHeader,
          )
          .expand((header) => header.value)
          .firstOrNull
          ?.split(';')
          .first
          .trim()
          .toLowerCase();
      if (body.statusCode == 200 &&
          type != null &&
          !type.startsWith('image/') &&
          type != 'application/octet-stream') {
        await body.stream.listen(null).cancel();
        throw DioException(
          requestOptions: options,
          message: 'Rule34Video expected an image',
        );
      }
      return body;
    });
  }

  @override
  void close({bool force = false}) => delegate.close(force: force);
}
