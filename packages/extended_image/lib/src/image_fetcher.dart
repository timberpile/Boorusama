// Flutter imports:
import 'package:flutter/foundation.dart';

// Package imports:
import 'package:cache_manager/cache_manager.dart';
import 'package:dio/dio.dart';
import 'package:retriable/retriable.dart';

typedef ImageBytesObserver =
    void Function(
      Uint8List bytes,
      CompletedMediaTransfer? transfer,
    );

class ImageFetcher {
  static Future<Uint8List> fetchImageBytes({
    required String url,
    required Dio dio,
    Map<String, String>? headers,
    FetchStrategyBuilder? fetchStrategy,
    CancelToken? cancelToken,
    void Function(int count, int total)? onReceiveProgress,
    bool printError = true,
    ImageBytesObserver? onBytes,
  }) async {
    try {
      final resolved = Uri.base.resolve(url);

      final response = await tryGetResponse<List<int>>(
        resolved,
        dio: dio,
        cancelToken: cancelToken,
        fetchStrategy: fetchStrategy,
        throwOnSilentFailure: true,
        options: Options(
          responseType: ResponseType.bytes,
          extra: const {'boorusama.request.media': true},
          headers: headers,
        ),
        onReceiveProgress: onReceiveProgress,
      );

      if (response == null || response.data == null) {
        throw StateError('Failed to load image: Empty response');
      }

      final bytes = Uint8List.fromList(response.data!);
      if (bytes.lengthInBytes == 0) {
        throw StateError('NetworkImage is an empty file');
      }

      if (cancelToken?.isCancelled != true) {
        onBytes?.call(
          bytes,
          CompletedMediaTransfer.fromResponse(response, bytes.lengthInBytes),
        );
      }
      return bytes;
    } catch (error) {
      // Exceptions may include signed URLs, headers or response bodies.
      _print(switch (error) {
        FetchFailure() =>
          'FetchFailure: attemptCount: ${error.attemptCount}, '
              'httpStatusCode: ${error.httpStatusCode}, totalDuration: ${error.totalDuration}',
        DioException(type: DioExceptionType.cancel) =>
          'Image request canceled.',
        DioException() =>
          'Failed to load image: ${error.type}, httpStatusCode: ${error.response?.statusCode}',
        _ => 'Failed to fetch image: ${error.runtimeType}',
      }, printError);
      rethrow;
    }
  }

  static void _print(String message, bool printError) {
    if (printError && kDebugMode) {
      debugPrint('[ImageFetcher] $message');
    }
  }
}
