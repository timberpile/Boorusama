import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:boorusama/core/http/client/providers.dart';

/// Returns the same small PNG for every requested image URL in widget tests.
Override deterministicImageDioOverride({
  void Function(Uri)? onRequest,
  Uint8List Function(Uri)? image,
}) => dioForWidgetProvider.overrideWith(
  (ref, _) => _fixedImageDio(ref, onRequest, image),
);

/// Serves site favicons, which otherwise reach the network, as a small PNG.
Override deterministicFaviconDioOverride() =>
    faviconDioProvider.overrideWith(_fixedImageDio);

Dio _fixedImageDio(
  Ref ref, [
  void Function(Uri)? onRequest,
  Uint8List Function(Uri)? image,
]) {
  final dio = Dio()..httpClientAdapter = _FixedImageAdapter(onRequest, image);
  ref.onDispose(dio.close);
  return dio;
}

final class _FixedImageAdapter implements HttpClientAdapter {
  _FixedImageAdapter(this.onRequest, this.image);
  final Uint8List Function(Uri)? image;
  final void Function(Uri)? onRequest;

  static final _png = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR4nGP6zwAAAgcBApocMXEAAAAASUVORK5CYII=',
  );

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    onRequest?.call(options.uri);
    return ResponseBody.fromBytes(
      image?.call(options.uri) ?? _png,
      200,
      headers: const {
        Headers.contentTypeHeader: ['image/png'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
