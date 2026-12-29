import 'dart:convert';

import 'package:dio/dio.dart';

import '../../core/configs/config/types.dart';
import '../../core/http/client/coordination.dart';
import '../../foundation/platform.dart';

typedef DanbooruResponseListener = void Function(Response<dynamic>);

/// Checks a complete request without changing how its response is delivered.
Future<({T value, bool verified})> readDanbooruWithAuthority<T>(
  BooruConfigAuth auth,
  String path, {
  Map<String, dynamic> query = const {},
  required Future<T> Function(DanbooruResponseListener) fetch,
}) async {
  final login = auth.login;
  final key = auth.apiKey;
  // XHR does not expose a redirect chain that ends at the original URL.
  if (isWeb() || login == null || key == null) {
    return (value: await fetch((_) {}), verified: false);
  }

  final expected = RequestOptions(
    baseUrl: auth.url,
    path: path,
    queryParameters: query,
  ).uri;
  final expectedAuthorization =
      'Basic ${base64Encode(utf8.encode('$login:$key'))}';
  var dispatches = 0;
  var exact = true;
  var verified = false;
  final caller = ApiRequestContext.current();
  final value = await runWithApiRequestContext(
    ApiRequestContext(
      requestClass: caller.requestClass,
      requestClassResolver: caller.requestClassResolver,
      admissionBehavior: caller.admissionBehavior,
      replaySafety: caller.replaySafety,
      cancelToken: caller.cancelToken,
      canStart: caller.canStart,
      canAdmit: caller.canAdmit,
      onStarted: caller.onStarted,
      allowCooldownRetry: caller.allowCooldownRetry,
      allowCooldownRetryResolver: caller.allowCooldownRetryResolver,
      changes: caller.changes,
      onDataTransport: (uri, running) {
        if (running) {
          dispatches++;
          exact = exact && uri == expected;
        }
        caller.onDataTransport?.call(uri, running);
      },
    ),
    () => fetch((response) {
      final request = response.requestOptions;
      final authorization = request.headers.entries
          .where((header) => header.key.toLowerCase() == 'authorization')
          .singleOrNull;
      verified =
          response.statusCode == 200 &&
          !response.isRedirect &&
          response.redirects.isEmpty &&
          request.method == 'GET' &&
          request.uri == expected &&
          authorization?.value == expectedAuthorization;
    }),
  );
  // Even a redirect chain that returns to the original URI is inconclusive.
  return (value: value, verified: verified && exact && dispatches == 1);
}
