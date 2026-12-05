import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';

/// Set by transports that expose the effective URL of the media response.
const effectiveMediaUriKey = 'boorusama.response.effectiveMediaUri';

/// Evidence from a completed, unencoded media transfer. The cached form
/// contains URL digests so signed URLs never enter the cache index.
final class CompletedMediaTransfer {
  const CompletedMediaTransfer._(
    this.requestDigest,
    this.responseDigest,
    this.contentType,
    this.byteLength,
  );

  static CompletedMediaTransfer? fromResponse(
    Response<dynamic> response,
    int byteLength,
  ) {
    final request = response.requestOptions;
    final effective = response.extra[effectiveMediaUriKey];
    if (request.method.toUpperCase() != 'GET' ||
        effective is! Uri ||
        request.headers.keys.any((key) => key.toLowerCase() == 'range')) {
      return null;
    }
    final requested = request.uri;
    final headers = response.headers.map;
    if (response.statusCode != 200 ||
        byteLength <= 0 ||
        !_isMediaUri(requested) ||
        !_isMediaUri(effective)) {
      return null;
    }

    List<String> values(String name) => [
      for (final entry in headers.entries)
        if (entry.key.toLowerCase() == name) ...entry.value,
    ];
    final encoding = values('content-encoding');
    final length = values('content-length');
    final mediaType = values('content-type');
    if (values('content-range').isNotEmpty ||
        (encoding.isNotEmpty &&
            (encoding.length != 1 ||
                encoding.single.trim().toLowerCase() != 'identity')) ||
        (length.isNotEmpty &&
            (length.length != 1 ||
                int.tryParse(length.single.trim()) != byteLength)) ||
        mediaType.length != 1) {
      return null;
    }
    final contentType = mediaType.single.split(';').first.trim().toLowerCase();
    if (!_isMediaType(contentType)) return null;
    final requestDigest = mediaUriDigest(requested);
    return CompletedMediaTransfer._(
      requestDigest,
      requested == effective ? requestDigest : mediaUriDigest(effective),
      contentType,
      byteLength,
    );
  }

  final String requestDigest;
  final String responseDigest;
  final String contentType;
  final int byteLength;

  Map<String, String> toJson() => {
    'request': requestDigest,
    'response': responseDigest,
    'mime': contentType,
  };

  static CompletedMediaTransfer? fromJson(Object? value, int byteLength) {
    if (value
        case {
          'request': final String request,
          'response': final String response,
          'mime': final String mime,
        }
        when _isDigest(request) &&
            _isDigest(response) &&
            _isMediaType(mime) &&
            byteLength > 0) {
      return CompletedMediaTransfer._(request, response, mime, byteLength);
    }
    return null;
  }

  static bool _isDigest(String value) => _digestPattern.hasMatch(value);
  static final _digestPattern = RegExp(r'^[0-9a-f]{64}$');

  static bool _isMediaType(String value) =>
      value.startsWith('image/') || value.startsWith('video/');

  static bool _isMediaUri(Uri uri) =>
      (uri.scheme == 'https' || uri.scheme == 'http') &&
      uri.host.isNotEmpty &&
      uri.userInfo.isEmpty;
}

String mediaUriDigest(Uri uri) =>
    sha256.convert(utf8.encode(uri.removeFragment().toString())).toString();
