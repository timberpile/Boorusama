import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:booru_clients/pixiv.dart';
import 'package:clock/clock.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http_parser/http_parser.dart' show parseHttpDate;

final pixivPublicArtistAvatarProvider = Provider<PixivPublicArtistAvatar>((
  ref,
) {
  // A dedicated Dio has no account interceptors, cookies or profile settings.
  final dio = Dio(BaseOptions(connectTimeout: const Duration(seconds: 8)));
  ref.onDispose(() => dio.close(force: true));
  return PixivPublicArtistAvatar(dio);
});

/// The undocumented Web API is used only for the creator ID and avatar fields.
final class PixivPublicArtistAvatar {
  PixivPublicArtistAvatar(this._dio);

  final Dio _dio;
  final _rateLimitedUntil = <String, DateTime>{};
  static const _webHost = 'www.pixiv.net';

  Future<int?> creatorOf(int artworkId) async {
    if (artworkId <= 0) return null;
    final body = await _body('/ajax/illust/$artworkId');
    if (body?['illustId'] case final Object id
        when _positiveId(id) != artworkId) {
      return null;
    }
    return _positiveId(body?['userId']);
  }

  Future<({Uri? large, Uri? small})> imagesOf(int userId) async {
    if (userId <= 0) return (large: null, small: null);
    final body = await _body('/ajax/user/$userId');
    if (body?['userId'] case final Object id when _positiveId(id) != userId) {
      return (large: null, small: null);
    }
    return (
      large: pixivArtistAvatarUri(body?['imageBig']),
      small: pixivArtistAvatarUri(body?['image']),
    );
  }

  Future<Uint8List?> download(Uri url) async {
    if (pixivArtistAvatarUri(url.toString()) == null) return null;
    return _get(url, accept: 'image/*');
  }

  Future<Map<String, Object?>?> _body(String path) async {
    final bytes = await _get(
      Uri.https(_webHost, path),
      accept: 'application/json',
    );
    if (bytes == null) return null;
    try {
      final json = jsonDecode(utf8.decode(bytes));
      return switch (json) {
        {'error': false, 'body': final Map<String, Object?> body} => body,
        _ => null,
      };
    } on FormatException {
      return null;
    }
  }

  Future<Uint8List?> _get(Uri url, {required String accept}) async {
    final now = clock.now();
    if (_rateLimitedUntil[url.host]?.isAfter(now) ?? false) return null;

    final cancel = CancelToken();
    final timeout = Timer(const Duration(seconds: 8), cancel.cancel);
    try {
      final response = await _dio.getUri<ResponseBody>(
        url,
        cancelToken: cancel,
        options: Options(
          responseType: ResponseType.stream,
          followRedirects: false,
          validateStatus: (status) => status != null,
          headers: {
            'Accept': accept,
            'Referer': kPixivImageReferer,
            'User-Agent': 'Boorusama',
          },
        ),
      );
      if (response.statusCode != 200) {
        if (response.statusCode == 429) {
          _recordRateLimit(
            url.host,
            response.headers['retry-after']?.firstOrNull,
          );
        }
        await response.data?.stream.listen(null).cancel();
        return null;
      }

      const byteLimit = 512 * 1024;
      final data = BytesBuilder(copy: false);
      await for (final chunk in response.data!.stream) {
        if (data.length + chunk.length > byteLimit) return null;
        data.add(chunk);
      }
      return data.takeBytes();
    } on Exception {
      return null;
    } finally {
      timeout.cancel();
      cancel.cancel();
    }
  }

  void _recordRateLimit(String host, String? header) {
    final now = clock.now();
    var seconds = int.tryParse(header ?? '');
    if (seconds == null && header != null) {
      try {
        seconds = parseHttpDate(header).difference(now).inSeconds;
      } on FormatException {
        // Use the ordinary cooldown when Pixiv sends no usable Retry-After.
      }
    }
    final until = now.add(Duration(seconds: (seconds ?? 60).clamp(30, 1800)));
    if (!(_rateLimitedUntil[host]?.isAfter(until) ?? false)) {
      _rateLimitedUntil[host] = until;
    }
  }
}

int? _positiveId(Object? value) {
  final id = switch (value) {
    final int id => id,
    final String text when RegExp(r'^[1-9][0-9]*$').hasMatch(text) =>
      int.tryParse(text),
    _ => null,
  };
  return id != null && id > 0 ? id : null;
}

/// Accept only the CDN and path used by actual Pixiv user avatars. Reject
/// artwork, default icons on other hosts, fragments and nonstandard origins.
Uri? pixivArtistAvatarUri(Object? value) {
  if (value is! String || value.length > 2048) return null;
  final uri = Uri.tryParse(value);
  return uri != null &&
          uri.scheme == 'https' &&
          uri.host == 'i.pximg.net' &&
          uri.port == 443 &&
          !uri.authority.contains('@') &&
          !uri.hasFragment &&
          uri.path.startsWith('/user-profile/')
      ? uri
      : null;
}
