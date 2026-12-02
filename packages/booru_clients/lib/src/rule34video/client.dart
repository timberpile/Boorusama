import 'package:html/parser.dart' show parse;
import 'package:dio/dio.dart';

import 'detail_models.dart';
import 'filters.dart';
import 'models.dart';
import 'collections.dart';
import 'parsers.dart';
import 'suggestions.dart';
import 'urls.dart';

/// Anonymous HTML reads through the application's coordinated transport.
final class Rule34VideoClient {
  const Rule34VideoClient(this._dio);

  static const _redirectStatuses = {301, 302, 303, 307, 308};
  final Dio _dio;

  Future<Rule34VideoPage> list({
    required int page,
    required String query,
    Rule34VideoFilters filters = const Rule34VideoFilters(),
    CancelToken? cancelToken,
  }) async {
    if (page < 1) throw ArgumentError.value(page, 'page');
    final filterParameters = rule34VideoFilterParameters(filters);
    final hasText = query.trim().isNotEmpty;
    final searching =
        hasText ||
        filterParameters.isNotEmpty ||
        filters.sort == Rule34VideoSort.mostRelevant;
    final sort = filters.sort == null
        ? null
        : rule34VideoSortParameter(filters.sort!);
    final pageNumber = page.toString().padLeft(2, '0');
    final path = searching
        ? '/search/'
        : page == 1
        ? '/latest-updates/'
        : '/latest-updates/$page/';
    final uri = rule34VideoSite
        .resolve(path)
        .replace(
          queryParameters: searching
              ? {
                  'q': query,
                  ...filterParameters,
                  'sort_by': ?sort,
                  // The search pager's numbered link lacks the query. The site's
                  // own pager requests an HTML block with these page parameters.
                  if (page > 1) ...{
                    'mode': 'async',
                    'function': 'get_block',
                    'block_id': rule34VideoSearchBlock,
                    'from_videos': pageNumber,
                    'from_albums': pageNumber,
                    'sort_by': sort ?? (hasText ? '' : 'post_date'),
                  },
                }
              : sort == null
              ? null
              : {'sort_by': sort},
        );
    return parseRule34VideoPage(
      await _get(uri, cancelToken: cancelToken),
      page: page,
      searching: searching,
    );
  }

  Future<Rule34VideoPage> memberUploads(
    int memberId, {
    required int page,
    CancelToken? cancelToken,
  }) async {
    final base = rule34VideoSite.resolve('/members/$memberId/');
    if (rule34VideoMemberId(base) != memberId || page < 1) {
      throw const FormatException('Invalid Rule34Video uploader request');
    }
    final target = page == 1
        ? base
        : base.replace(queryParameters: {'from_videos': '$page'});
    return parseRule34VideoMemberUploads(
      await _get(target, cancelToken: cancelToken),
      page,
    );
  }

  Future<Rule34VideoMember> member(int id, {CancelToken? cancelToken}) async {
    final uri = rule34VideoSite.resolve('/members/$id/');
    if (rule34VideoMemberId(uri) != id) throw ArgumentError.value(id, 'id');
    return parseRule34VideoMember(
      await _get(uri, cancelToken: cancelToken),
      id,
    );
  }

  Future<Rule34VideoPage> memberVideos(
    int id, {
    required int page,
    CancelToken? cancelToken,
  }) => _memberVideoList(
    id,
    'videos',
    rule34VideoMemberVideosBlock,
    page,
    cancelToken,
  );

  Future<Rule34VideoPage> memberFavorites(
    int id, {
    required int page,
    CancelToken? cancelToken,
  }) => _memberVideoList(
    id,
    'favourites/videos',
    rule34VideoMemberFavoritesBlock,
    page,
    cancelToken,
  );

  Future<Rule34VideoPage> _memberVideoList(
    int id,
    String path,
    String block,
    int page,
    CancelToken? cancelToken,
  ) async {
    final uri = rule34VideoCollectionUri('/members/$id/$path/', block, page);
    if (!rule34VideoAllowsCollection(uri)) throw ArgumentError.value(id, 'id');
    return parseRule34VideoMemberVideoList(
      await _get(uri, cancelToken: cancelToken),
      block,
      page,
    );
  }

  Future<Rule34VideoPlaylistsPage> memberPlaylists(
    int id, {
    required int page,
    String? from,
    CancelToken? cancelToken,
  }) async {
    final uri = rule34VideoCollectionUri(
      '/members/$id/playlists/',
      rule34VideoMemberPlaylistsBlock,
      page,
      from: from,
    );
    if (!rule34VideoAllowsCollection(uri)) throw ArgumentError.value(id, 'id');
    return parseRule34VideoPlaylists(
      parse(await _get(uri, cancelToken: cancelToken)),
      rule34VideoMemberPlaylistsBlock,
      page,
    );
  }

  Future<Rule34VideoPage> playlistVideos(
    Rule34VideoPlaylist playlist, {
    required int page,
    CancelToken? cancelToken,
  }) async {
    if (rule34VideoPlaylistId(playlist.path) != playlist.id) {
      throw ArgumentError.value(playlist.id, 'id');
    }
    final uri = rule34VideoCollectionUri(
      playlist.path,
      rule34VideoPlaylistBlock,
      page,
    );
    return parseRule34VideoPlaylistVideos(
      parse(await _get(uri, cancelToken: cancelToken)),
      page,
    );
  }

  Future<List<Rule34VideoSuggestion>> suggest({
    required Rule34VideoTermKind kind,
    required String query,
    CancelToken? cancelToken,
  }) async {
    final term = query.trim();
    if (term.isEmpty) return const [];
    final uri = rule34VideoSuggestionUri(kind, term);
    final response = await _request(
      uri,
      accept: 'application/json',
      cancelToken: cancelToken,
    );
    return parseRule34VideoSuggestions(
      _responseBody(response, 'application/json'),
      kind,
    );
  }

  Future<Rule34VideoDetail> detail(
    int id, {
    String? path,
    CancelToken? cancelToken,
  }) async {
    // A slug is required by the site route. This fixed placeholder yields the
    // same canonical video as a real slug and keeps shared links ID-based.
    final idPath = '/video/$id/video/';
    if (rule34VideoIdFromPath(idPath) == null) {
      throw ArgumentError.value(id, 'id');
    }
    if (path != null && rule34VideoIdFromPath(path) != id) {
      throw const FormatException('Invalid Rule34Video detail path');
    }
    String markup;
    try {
      markup = await _get(
        rule34VideoSite.resolve(path ?? idPath),
        detailId: id,
        cancelToken: cancelToken,
      );
    } on DioException catch (error) {
      // A saved slug can become stale. Access and rate errors are terminal.
      if (path == null || path == idPath || error.response?.statusCode != 404) {
        rethrow;
      }
      markup = await _get(
        rule34VideoSite.resolve(idPath),
        detailId: id,
        cancelToken: cancelToken,
      );
    }
    return parseRule34VideoDetail(markup, id);
  }

  Future<Rule34VideoComments> continueComments(
    int videoId,
    Uri uri, {
    CancelToken? cancelToken,
  }) async => parseRule34VideoCommentContinuation(
    await _detailBlock(videoId, uri, rule34VideoCommentsBlock, cancelToken),
    uri,
  );

  Future<Rule34VideoRelated> continueRelated(
    int videoId,
    Uri uri, {
    CancelToken? cancelToken,
  }) async => parseRule34VideoRelatedContinuation(
    await _detailBlock(videoId, uri, rule34VideoRelatedBlock, cancelToken),
    uri,
    videoId,
  );

  Future<String> _detailBlock(
    int videoId,
    Uri uri,
    String block,
    CancelToken? token,
  ) async {
    if (!rule34VideoAllowsDetailBlock(uri, videoId: videoId, block: block)) {
      throw const FormatException('Invalid Rule34Video detail continuation');
    }
    return _get(uri, cancelToken: token);
  }

  Future<String> _get(
    Uri uri, {
    int? detailId,
    CancelToken? cancelToken,
  }) async {
    var response = await _request(
      uri,
      acceptRedirect: detailId != null,
      cancelToken: cancelToken,
    );
    if (_redirectStatuses.contains(response.statusCode)) {
      final location = response.headers.value('location');
      final target = location == null ? null : uri.resolve(location);
      if (detailId == null ||
          target == null ||
          target == uri ||
          !isRule34VideoOrigin(target) ||
          target.hasQuery ||
          rule34VideoIdFromPath(target.path) != detailId) {
        throw const FormatException('Invalid Rule34Video detail redirect');
      }
      response = await _request(target, cancelToken: cancelToken);
    }
    return _responseBody(response, 'text/html');
  }

  Future<Response<String>> _request(
    Uri uri, {
    String accept = 'text/html',
    bool acceptRedirect = false,
    CancelToken? cancelToken,
  }) => _dio.getUri<String>(
    uri,
    cancelToken: cancelToken,
    options: Options(
      responseType: ResponseType.plain,
      followRedirects: false,
      receiveDataWhenStatusError: false,
      validateStatus: (status) =>
          status == 200 ||
          (acceptRedirect && _redirectStatuses.contains(status)),
      headers: {'Accept': accept},
    ),
  );
}

String _responseBody(Response<String> response, String expectedMime) {
  final mime = response.headers.value(Headers.contentTypeHeader);
  final body = response.data;
  if (mime?.split(';').first.trim().toLowerCase() != expectedMime ||
      body == null) {
    throw FormatException('Expected Rule34Video $expectedMime');
  }
  return body;
}
