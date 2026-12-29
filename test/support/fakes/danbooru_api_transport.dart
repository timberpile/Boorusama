import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:boorusama/core/http/client/coordination.dart';
import 'package:dio/dio.dart';

/// Keeps the production coordinator in the request path while replacing I/O.
({Dio dio, void Function() dispose}) fixtureDanbooruDio(
  String baseUrl,
  FutureOr<ResponseBody> Function(RequestOptions) respond,
) {
  final coordinator = ApiRequestCoordinator();
  final dio = Dio(BaseOptions(baseUrl: baseUrl))
    ..httpClientAdapter = _FixtureAdapter(respond)
    ..transformer = SyncTransformer();
  coordinateApiDio(dio, coordinator);
  return (
    dio: dio,
    dispose: () {
      dio.close(force: true);
      coordinator.dispose();
    },
  );
}

ResponseBody fixtureDanbooruJson(Object? payload) => ResponseBody.fromString(
  jsonEncode(payload),
  200,
  headers: {
    'content-type': ['application/json'],
  },
);

/// Gives widget fixtures a direct exchange without asynchronous body streams.
Dio fixtureDirectDanbooruDio(
  String baseUrl,
  Future<Object?> Function(RequestOptions) respond,
) => Dio(BaseOptions(baseUrl: baseUrl))
  ..interceptors.add(
    InterceptorsWrapper(
      onRequest: (options, handler) async {
        final track = ApiRequestContext.current().onDataTransport;
        track?.call(options.uri, true);
        try {
          final data = await respond(options);
          handler.resolve(
            Response(requestOptions: options, data: data, statusCode: 200),
          );
        } on DioException catch (error) {
          handler.reject(error);
        } finally {
          track?.call(options.uri, false);
        }
      },
    ),
  );

Map<String, Object> fixtureDanbooruProfile(int id, String name) => {
  'id': id,
  'name': name,
  'blacklisted_tags': '',
  'enable_private_favorites': false,
};

class _FixtureAdapter implements HttpClientAdapter {
  _FixtureAdapter(this.respond);
  final FutureOr<ResponseBody> Function(RequestOptions) respond;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) => Future.value(respond(options));

  @override
  void close({bool force = false}) {}
}
