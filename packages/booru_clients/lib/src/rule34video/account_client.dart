import 'dart:convert';

import 'package:coreutils/coreutils.dart';
import 'package:dio/dio.dart';
import 'package:html/parser.dart' show parse;

import 'account_markup.dart';
import 'account_protocol.dart';
import 'account_types.dart';
import 'collections.dart';
import 'filters.dart';
import 'models.dart';
import 'parsers.dart' show parseRule34VideoDetailDocument;
import 'subscriptions.dart';
import 'urls.dart';

/// Requires a dedicated session-bound transport that injects account cookies and
/// the video vote's cookie-derived form token.
final class Rule34VideoAccountClient {
  const Rule34VideoAccountClient(this._dio, {this.expectedAccountId});

  final Dio _dio;
  final String? expectedAccountId;

  Future<Rule34VideoAccountIdentity> identity({
    CancelToken? cancelToken,
  }) async {
    final response = await _get(rule34VideoSite, cancelToken: cancelToken);
    return parseRule34VideoAccountIdentity(
      _body(response, 'text/html'),
      expectedAccountId: expectedAccountId,
    );
  }

  /// Use the protected status response when the homepage is inconclusive.
  Future<Rule34VideoAccountIdentity> verifyIdentity({
    CancelToken? cancelToken,
  }) async {
    try {
      return await identity(cancelToken: cancelToken);
    } on Rule34VideoAccountIdentityUnavailable {
      final response = await _get(
        rule34VideoSite.resolve(rule34VideoPlaylistSecurityPath),
        accept: 'application/json',
        checkSession: false,
        cancelToken: cancelToken,
      );
      if (response.statusCode == 401) {
        final payload = _json(response);
        if (payload['status'] == 'failure' &&
            payload['error_code'] == 'not_logged_in') {
          throw const Rule34VideoSessionExpiredException();
        }
      }
      rethrow;
    }
  }

  Future<Rule34VideoPage> favorites({
    required int page,
    CancelToken? cancelToken,
  }) async {
    if (page < 1) throw ArgumentError.value(page, 'page');
    final base = rule34VideoSite.resolve(rule34VideoFavoritePath);
    final uri = page == 1
        ? base
        : base.replace(queryParameters: {'from_my_fav_videos': '$page'});
    final response = await _get(uri, cancelToken: cancelToken);
    return _checkAmbiguousIdentity(
      () => parseRule34VideoFavorites(
        _body(response, 'text/html'),
        page,
        expectedAccountId: expectedAccountId,
      ),
      cancelToken,
    );
  }

  Future<Rule34VideoPage> subscriptions({
    required int page,
    required String query,
    required Rule34VideoFilters filters,
    CancelToken? cancelToken,
  }) => _readAccountPage(
    rule34VideoSubscriptionsUri(page: page, query: query, filters: filters),
    (markup) => parseRule34VideoSubscriptions(
      markup,
      page,
      expectedAccountId: expectedAccountId,
    ),
    fragment: page > 1,
    cancelToken: cancelToken,
  );

  Future<Rule34VideoPlaylistsPage> playlists({
    required int page,
    String? from,
    CancelToken? cancelToken,
  }) => _readAccountPage(
    rule34VideoCollectionUri(
      rule34VideoOwnPlaylistsPath,
      rule34VideoOwnPlaylistsBlock,
      page,
      from: from,
    ),
    (markup) {
      final doc = parse(markup);
      if (page == 1 || doc.querySelector('.hd, header, .hd-acct') != null) {
        parseRule34VideoAccountIdentity(
          markup,
          expectedAccountId: expectedAccountId,
        );
      }
      return parseRule34VideoPlaylists(doc, rule34VideoOwnPlaylistsBlock, page);
    },
    fragment: page > 1,
    cancelToken: cancelToken,
  );

  Future<Rule34VideoPage> playlistVideos(
    Rule34VideoPlaylist playlist, {
    required int page,
    CancelToken? cancelToken,
  }) {
    final owned = rule34VideoOwnedPlaylistId(playlist.path) == playlist.id;
    if (!owned && rule34VideoPlaylistId(playlist.path) != playlist.id) {
      throw ArgumentError.value(playlist.id, 'id');
    }
    final uri = rule34VideoCollectionUri(
      playlist.path,
      owned ? rule34VideoOwnedPlaylistVideosBlock : rule34VideoPlaylistBlock,
      page,
    );
    return _readAccountPage(
      uri,
      (markup) {
        final doc = parse(markup);
        if (owned ||
            page == 1 ||
            doc.querySelector('.hd, header, .hd-acct') != null) {
          parseRule34VideoAccountIdentity(
            markup,
            expectedAccountId: expectedAccountId,
          );
        }
        return owned
            ? parseRule34VideoOwnedPlaylistVideos(doc, uri, page)
            : parseRule34VideoPlaylistVideos(doc, page);
      },
      fragment: !owned && page > 1,
      cancelToken: cancelToken,
    );
  }

  Future<T> _readAccountPage<T>(
    Uri uri,
    T Function(String) parse, {
    required bool fragment,
    CancelToken? cancelToken,
  }) async {
    Future<Response<String>> fetch() => _get(
      uri,
      fragment: fragment,
      checkSession: false,
      cancelToken: cancelToken,
    );
    T parseResponse(Response<String> response) {
      _requireSession(response);
      return parse(_body(response, 'text/html'));
    }

    final response = await fetch();
    // A redirect to the homepage can occur before the session is refreshed.
    // Validate the account at the fixed endpoint and only replay the safe read.
    final target = _redirectStatuses.contains(response.statusCode)
        ? _redirectTarget(response)
        : null;
    if (target != null && isRule34VideoOrigin(target) && target.path == '/') {
      await verifyIdentity(cancelToken: cancelToken);
      return parseResponse(await fetch());
    }

    try {
      return parseResponse(response);
    } on Rule34VideoAccountIdentityUnavailable {
      // The listing can lack the account header even with a usable session.
      // Confirmation also detects expiry if the homepage lacks that header.
      await verifyIdentity(cancelToken: cancelToken);
      return parseResponse(await fetch());
    }
  }

  Future<bool?> subscriptionState(int id, {CancelToken? cancelToken}) async {
    final uri = _memberUri(id);
    final response = await _get(uri, cancelToken: cancelToken);
    return _checkAmbiguousIdentity(
      () => parseRule34VideoSubscriptionState(
        _body(response, 'text/html'),
        id,
        expectedAccountId: expectedAccountId,
      ),
      cancelToken,
    );
  }

  Future<void> setSubscription(
    int id,
    bool selected, {
    CancelToken? cancelToken,
  }) async {
    final uri = _memberUri(id);
    final action = selected ? 'subscribe' : 'unsubscribe';
    final token = await _playlistToken(cancelToken);
    await _mutate(
      uri,
      {
        'action': action,
        'mode': 'async',
        'format': 'json',
        '${action}_user_id': '$id',
      },
      headers: {rule34VideoPlaylistCsrfHeader: token},
      cancelToken: cancelToken,
    );
  }

  /// Playback and account controls from one signed page. Automatic viewer
  /// reads never retry stale slugs or probe another page to confirm identity.
  Future<({Rule34VideoDetail detail, Rule34VideoAccountVideoState status})>
  viewerDetail(int id, {String? path, CancelToken? cancelToken}) async {
    final account = expectedAccountId;
    if (account == null || account.isEmpty) {
      throw const Rule34VideoAccountIdentityUnavailable();
    }
    final response = await _readVideo(
      _videoUri(id, path),
      id,
      cancelToken: cancelToken,
    );
    final document = parse(_body(response, 'text/html'));
    final status = parseRule34VideoAccountVideoState(
      document,
      id,
      expectedAccountId: account,
    );
    return (
      detail: parseRule34VideoDetailDocument(document, id),
      status: status,
    );
  }

  Future<Rule34VideoAccountVideoState> videoState(
    int id, {
    String? path,
    CancelToken? cancelToken,
  }) async {
    final video = _videoUri(id, path);
    final fallback = _videoUri(id, null);
    Response<String> response;
    try {
      response = await _readVideo(video, id, cancelToken: cancelToken);
    } on DioException catch (error) {
      if (video == fallback || error.response?.statusCode != 404) rethrow;
      response = await _readVideo(fallback, id, cancelToken: cancelToken);
    }
    return _checkAmbiguousIdentity(
      () => parseRule34VideoAccountVideoState(
        parse(_body(response, 'text/html')),
        id,
        expectedAccountId: expectedAccountId,
      ),
      cancelToken,
    );
  }

  Future<T> _checkAmbiguousIdentity<T>(
    T Function() parse,
    CancelToken? cancelToken,
  ) async {
    try {
      return parse();
    } on Rule34VideoAccountIdentityUnavailable {
      try {
        await identity(cancelToken: cancelToken);
      } on Rule34VideoSessionExpiredException {
        rethrow;
      } on DioException catch (error) {
        if (error.type == DioExceptionType.cancel) rethrow;
      } on FormatException {
        // An unavailable identity is insufficient evidence of expiry.
      }
      rethrow;
    }
  }

  Future<void> setFavorite(
    int id,
    bool selected, {
    String? path,
    CancelToken? cancelToken,
  }) async {
    final uri = await _mutationUri(id, path, cancelToken: cancelToken);
    final token = await _playlistToken(cancelToken);
    await _mutate(
      uri,
      {
        'mode': 'async',
        'format': 'json',
        'action': selected ? 'add_to_favourites' : 'delete_from_favourites',
        'video_id': '$id',
        'fav_type': '0',
        'playlist_id': '0',
        if (!selected) 'album_id': '0',
      },
      headers: {rule34VideoPlaylistCsrfHeader: token},
      cancelToken: cancelToken,
    );
  }

  Future<String> _playlistToken(CancelToken? cancelToken) async {
    final Map<String, Object?> payload;
    try {
      final security = await _get(
        rule34VideoSite.resolve(rule34VideoPlaylistSecurityPath),
        accept: 'application/json',
        cancelToken: cancelToken,
      );
      payload = _json(security);
    } on FormatException {
      throw const Rule34VideoAccountMutationPreparationException();
    }
    final token = payload['csrf_token'];
    if (payload['status'] != 'success' ||
        token is! String ||
        !isRule34VideoPlaylistCsrf(token)) {
      throw const Rule34VideoAccountMutationPreparationException();
    }
    return token;
  }

  Future<void> setVote(
    int id,
    Rule34VideoVote vote, {
    String? path,
    CancelToken? cancelToken,
  }) async {
    final value = switch (vote) {
      Rule34VideoVote.up => '5',
      Rule34VideoVote.down => '0',
      Rule34VideoVote.none => throw ArgumentError.value(vote, 'vote'),
    };
    final uri = await _mutationUri(id, path, cancelToken: cancelToken);
    await _mutate(
      uri.replace(queryParameters: const {'mode': 'async', 'format': 'json'}),
      {'action': 'rate', 'video_id': '$id', 'vote': value},
      cancelToken: cancelToken,
    );
  }

  Future<void> logout({CancelToken? cancelToken}) async {
    final uri = rule34VideoSite.resolve(rule34VideoLogoutPath);
    final response = await _get(
      uri,
      checkSession: false,
      mutation: true,
      cancelToken: cancelToken,
    );
    if (response.statusCode == 302) {
      final location = response.headers['location']?.singleOrNull;
      final reference = location == null ? null : Uri.tryParse(location);
      if (reference != null && uri.resolveUri(reference) == rule34VideoSite) {
        return;
      }
    }
    if (response.statusCode == 401) {
      throw const Rule34VideoSessionExpiredException();
    }
    // An unexpected acknowledgement can still follow server-side revocation.
    // Verify with a fixed, read-only endpoint before clearing the session.
    try {
      await _get(
        rule34VideoSite.resolve(rule34VideoPlaylistSecurityPath),
        accept: 'application/json',
        cancelToken: cancelToken,
      );
    } on Rule34VideoSessionExpiredException {
      return;
    }
    throw const FormatException('Rule34Video logout response unknown');
  }

  Future<Response<String>> _readVideo(
    Uri uri,
    int id, {
    CancelToken? cancelToken,
  }) async {
    final response = await _get(
      uri,
      checkSession: false,
      cancelToken: cancelToken,
    );
    if (_redirectStatuses.contains(response.statusCode)) {
      final target = _redirectTarget(response);
      if (target != null &&
          target != uri &&
          isRule34VideoOrigin(target) &&
          !target.hasQuery &&
          rule34VideoIdFromPath(target.path) == id) {
        return _get(target, cancelToken: cancelToken);
      }
    }
    _requireSession(response);
    return response;
  }

  Future<Uri> _mutationUri(
    int id,
    String? path, {
    CancelToken? cancelToken,
  }) async {
    if (path != null) return _videoUri(id, path);
    final state = await videoState(id, cancelToken: cancelToken);
    return _videoUri(id, state.detailPath);
  }

  Future<void> _mutate(
    Uri uri,
    Map<String, String> data, {
    Map<String, String> headers = const {},
    CancelToken? cancelToken,
  }) async {
    final response = await _dio.postUri<String>(
      uri,
      data: data,
      cancelToken: cancelToken,
      options: Options(
        headers: {
          'Accept': 'application/json',
          'X-Requested-With': 'XMLHttpRequest',
          ...headers,
        },
        extra: const {
          ...stateChangingRequestExtra,
          privateRequestDiagnosticsKey: true,
        },
        contentType: Headers.formUrlEncodedContentType,
        responseType: ResponseType.plain,
        validateStatus: _normalStatus,
        receiveDataWhenStatusError: false,
        followRedirects: false,
      ),
    );
    try {
      _requireSession(response);
    } on Rule34VideoSessionExpiredException {
      throw const Rule34VideoSessionExpiredException(beforeMutation: false);
    }
    final payload = _json(response);
    if (payload['status'] != 'success') {
      if (payload['status'] == 'failure') {
        throw const Rule34VideoAccountMutationRejectedException();
      }
      throw const FormatException(
        'Rule34Video account action response unknown',
      );
    }
  }

  Future<Response<String>> _get(
    Uri uri, {
    String accept = 'text/html',
    bool checkSession = true,
    bool mutation = false,
    bool fragment = false,
    CancelToken? cancelToken,
  }) async {
    final response = await _dio.getUri<String>(
      uri,
      cancelToken: cancelToken,
      options: Options(
        headers: {
          'Accept': accept,
          'Referer': rule34VideoSite.toString(),
          if (fragment) 'X-Requested-With': 'XMLHttpRequest',
        },
        extra: {
          if (mutation) ...stateChangingRequestExtra,
          privateRequestDiagnosticsKey: true,
        },
        responseType: ResponseType.plain,
        validateStatus: _normalStatus,
        receiveDataWhenStatusError: false,
        followRedirects: false,
      ),
    );
    if (checkSession) _requireSession(response);
    return response;
  }
}

const _redirectStatuses = {301, 302, 303, 307, 308};

bool _normalStatus(int? status) =>
    status == 200 || status == 401 || _redirectStatuses.contains(status);

void _requireSession(Response<String> response) {
  if (response.statusCode == 401) {
    throw const Rule34VideoSessionExpiredException();
  }
  if (_redirectStatuses.contains(response.statusCode)) {
    final target = _redirectTarget(response);
    if (target != null &&
        isRule34VideoOrigin(target) &&
        target.path == '/login/') {
      throw const Rule34VideoSessionExpiredException();
    }
    throw const FormatException('Unexpected Rule34Video account redirect');
  }
}

Uri? _redirectTarget(Response<String> response) {
  final location = response.headers['location']?.singleOrNull;
  final reference = location == null ? null : Uri.tryParse(location);
  return reference == null
      ? null
      : response.requestOptions.uri.resolveUri(reference);
}

Map<String, Object?> _json(Response<String> response) {
  final payload = jsonDecode(_body(response, 'application/json'));
  if (payload is! Map<String, Object?>) {
    throw const FormatException('Rule34Video account JSON missing');
  }
  return payload;
}

String _body(Response<String> response, String expectedMime) {
  final mime = response.headers.value(Headers.contentTypeHeader);
  final body = response.data;
  if (mime?.split(';').first.trim().toLowerCase() != expectedMime ||
      body == null) {
    throw FormatException('Expected Rule34Video account $expectedMime');
  }
  return body;
}

Uri _videoUri(int id, String? path) {
  final selected = path ?? '/video/$id/video/';
  if (rule34VideoIdFromPath(selected) != id) {
    throw const FormatException('Rule34Video account video identity mismatch');
  }
  return rule34VideoSite.resolve(selected);
}

Uri _memberUri(int id) {
  final uri = rule34VideoSite.resolve('/members/$id/');
  if (rule34VideoMemberId(uri) != id) throw ArgumentError.value(id, 'id');
  return uri;
}
