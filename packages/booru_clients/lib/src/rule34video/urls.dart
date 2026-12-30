import 'package:coreutils/coreutils.dart' show tryPathSegments;

final rule34VideoSite = Uri.https('rule34video.com', '/');

final _detailPath = RegExp(
  r'^/videos?/([1-9][0-9]*)/([^/?#\\\s]+)/$',
);
final _playlistPath = RegExp(r'^/playlists/([1-9][0-9]*)/([^/?#\\\s]+)/$');
final _ownedPlaylistPath = RegExp(r'^/my/playlists/([1-9][0-9]*)/$');
final _cdnHost = RegExp(r'^[a-z]{2}-cdn[0-9]+-prem\.boomio-cdn\.com$');
final _videoExtension = RegExp(r'\.mp4/?$', caseSensitive: false);
final _posterExtension = RegExp(
  r'\.(?:jpe?g|png|webp|avif)$',
  caseSensitive: false,
);
final _unsafeSegment = RegExp(r'[/\\?#\x00-\x1f\x7f]');

int? rule34VideoIdFromPath(String path) => _sluggedId(path, _detailPath);

int? rule34VideoPlaylistId(String path) => _sluggedId(path, _playlistPath);

int? rule34VideoOwnedPlaylistId(String path) {
  final id = int.tryParse(_ownedPlaylistPath.firstMatch(path)?.group(1) ?? '');
  return id != null && id <= 9007199254740991 ? id : null;
}

int? _sluggedId(String path, RegExp pattern) {
  final match = pattern.firstMatch(path);
  if (match == null) return null;

  final String slug;
  try {
    slug = Uri.decodeComponent(match.group(2)!);
  } on ArgumentError {
    return null;
  } on FormatException {
    return null;
  }
  if (!_safeSegment(slug)) return null;
  final id = int.tryParse(match.group(1)!);
  return id != null && id <= 9007199254740991 ? id : null;
}

bool isRule34VideoOrigin(Uri uri) =>
    _safeHttps(uri) && uri.host == rule34VideoSite.host;

final _publicMemberPath = RegExp(r'^/members/([1-9][0-9]{0,15})/$');

int? rule34VideoMemberId(Uri uri) {
  if (!isRule34VideoOrigin(uri) || uri.hasQuery) return null;
  final id = int.tryParse(
    _publicMemberPath.firstMatch(uri.path)?.group(1) ?? '',
  );
  return id != null && id <= 9007199254740991 ? id : null;
}

bool rule34VideoAllowsMemberUploads(Uri uri) {
  if (!isRule34VideoOrigin(uri) || !_publicMemberPath.hasMatch(uri.path)) {
    return false;
  }
  if (!uri.hasQuery) return true;
  final query = uri.queryParametersAll;
  final value = query['from_videos']?.singleOrNull;
  final page = int.tryParse(value ?? '');
  return query.length == 1 &&
      page != null &&
      page >= 2 &&
      page <= 9007199254740991;
}

const rule34VideoCommentsBlock = 'video_comments_video_comments';
const rule34VideoRelatedBlock = 'custom_list_videos_related_videos';

bool rule34VideoAllowsDetailBlock(Uri uri, {int? videoId, String? block}) {
  if (!isRule34VideoOrigin(uri)) return false;
  final origin = rule34VideoIdFromPath(uri.path);
  final query = uri.queryParametersAll;
  final requestedBlock = query['block_id']?.singleOrNull;
  if (origin == null ||
      (videoId != null && videoId != origin) ||
      (block != null && block != requestedBlock) ||
      query['mode']?.singleOrNull != 'async' ||
      query['function']?.singleOrNull != 'get_block' ||
      query.values.any((values) => values.length != 1)) {
    return false;
  }
  final from = switch (requestedBlock) {
    rule34VideoCommentsBlock => 'from_comments',
    rule34VideoRelatedBlock => 'from_videos',
    _ => null,
  };
  if (from == null) return false;
  final page = int.tryParse(query[from]?.single ?? '');
  return page != null &&
      page > 1 &&
      (query['video_id']?.single ?? '$origin') == '$origin' &&
      query.keys.every(
        (key) =>
            {'mode', 'function', 'block_id', 'video_id', from}.contains(key),
      );
}

bool rule34VideoAllowsMedia(Uri uri) =>
    _safeHttps(uri) &&
    ((uri.host == rule34VideoSite.host &&
            uri.path.startsWith('/get_file/') &&
            _videoExtension.hasMatch(uri.path) &&
            tryPathSegments(
                  uri,
                )?.where((part) => part.isNotEmpty).every(_safeSegment) ==
                true) ||
        (_cdnHost.hasMatch(uri.host) && uri.path == '/remote_control.php'));

bool rule34VideoAllowsPoster(Uri uri) =>
    isRule34VideoOrigin(uri) &&
    !uri.hasQuery &&
    uri.path.startsWith('/contents/') &&
    _posterExtension.hasMatch(uri.path) &&
    tryPathSegments(uri)?.every(_safeSegment) == true;

bool _safeHttps(Uri uri) =>
    uri.scheme == 'https' &&
    uri.port == 443 &&
    uri.userInfo.isEmpty &&
    !uri.hasFragment;

bool _safeSegment(String segment) =>
    segment.isNotEmpty &&
    segment != '.' &&
    segment != '..' &&
    !_unsafeSegment.hasMatch(segment);
