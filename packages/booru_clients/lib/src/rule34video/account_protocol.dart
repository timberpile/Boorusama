import 'collections.dart';
import 'urls.dart';
import 'subscriptions.dart';

const rule34VideoFavoritePath = '/my/favourites/videos/';
const rule34VideoPlaylistSecurityPath = '/playlist_security.php';
const rule34VideoLogoutPath = '/logout/';
const rule34VideoPlaylistCsrfHeader = 'X-Playlist-CSRF';

enum Rule34VideoAccountRequest {
  identity,
  favorites,
  subscriptions,
  playlists,
  memberState,
  subscriptionMutation,
  playlistSecurity,
  logout,
  videoState,
  favoriteMutation,
  voteMutation,
}

bool isRule34VideoPlaylistCsrf(String? value) =>
    value != null && _playlistCsrf.hasMatch(value);

final _playlistCsrf = RegExp(r'^[a-f0-9]{64}$');
final _pageNumber = RegExp(r'^[0-9]+$');

Rule34VideoAccountRequest? rule34VideoAccountRequest({
  required Uri uri,
  required String method,
  Object? data,
}) {
  if (!isRule34VideoOrigin(uri)) return null;

  final id = rule34VideoIdFromPath(uri.path);
  final params = uri.queryParametersAll;
  if (method == 'GET' && data == null) {
    if (rule34VideoAllowsSubscriptions(uri)) {
      return Rule34VideoAccountRequest.subscriptions;
    }
    if (rule34VideoAllowsCollection(uri, private: true)) {
      return Rule34VideoAccountRequest.playlists;
    }
    if (rule34VideoMemberId(uri) != null) {
      return Rule34VideoAccountRequest.memberState;
    }
    if (!uri.hasQuery) {
      return switch (uri.path) {
        '/' => Rule34VideoAccountRequest.identity,
        rule34VideoFavoritePath => Rule34VideoAccountRequest.favorites,
        rule34VideoPlaylistSecurityPath =>
          Rule34VideoAccountRequest.playlistSecurity,
        rule34VideoLogoutPath => Rule34VideoAccountRequest.logout,
        _ => id == null ? null : Rule34VideoAccountRequest.videoState,
      };
    }
    final pageText = params['from_my_fav_videos']?.singleOrNull;
    final page = pageText != null && _pageNumber.hasMatch(pageText)
        ? int.tryParse(pageText)
        : null;
    return uri.path == rule34VideoFavoritePath &&
            params.length == 1 &&
            page != null &&
            page > 1
        ? Rule34VideoAccountRequest.favorites
        : null;
  }

  final memberId = rule34VideoMemberId(uri);
  if (method == 'POST' && memberId != null && data is Map<String, Object?>) {
    final action = data['action'];
    if ((action == 'subscribe' || action == 'unsubscribe') &&
        data.length == 4 &&
        data['mode'] == 'async' &&
        data['format'] == 'json' &&
        data['${action}_user_id'] == '$memberId') {
      return Rule34VideoAccountRequest.subscriptionMutation;
    }
  }

  if (method != 'POST' ||
      id == null ||
      data is! Map<String, Object?> ||
      data['video_id'] != '$id') {
    return null;
  }
  final action = data['action'];
  final add = action == 'add_to_favourites';
  final remove = action == 'delete_from_favourites';
  if (!uri.hasQuery &&
      ((add && data.length == 6) ||
          (remove && data.length == 7 && data['album_id'] == '0')) &&
      data['mode'] == 'async' &&
      data['format'] == 'json' &&
      data['fav_type'] == '0' &&
      data['playlist_id'] == '0') {
    return Rule34VideoAccountRequest.favoriteMutation;
  }
  if (params.length == 2 &&
      params['mode']?.singleOrNull == 'async' &&
      params['format']?.singleOrNull == 'json' &&
      data.length == 3 &&
      action == 'rate' &&
      const {'5', '0'}.contains(data['vote'])) {
    return Rule34VideoAccountRequest.voteMutation;
  }
  return null;
}
