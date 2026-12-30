import 'package:cache_manager/cache_manager.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/material.dart';
import 'package:share_plus/share_plus.dart';

import '../../../../foundation/clipboard.dart';
import '../../../../foundation/filesystem.dart';
import '../../../../foundation/platform.dart';
import '../../../boorus/booru/types.dart';
import '../../../configs/config/types.dart';
import '../../../configs/network/providers.dart';
import '../../../content/content_access.dart';
import '../../../content/content_media_dio.dart';
import '../../../ddos/handler/providers.dart';
import '../../../downloads/urls/providers.dart';
import '../../../http/client/providers.dart';
import '../../../http/client/types.dart';
import '../../post/types.dart';
import 'gif_video_access.dart';
import 'share_action_adapter.dart';
import 'share_media_preparation.dart';
import 'share_media_url_resolution.dart';
import 'share_payloads.dart';
import 'share_resolution_control.dart';

bool permittedShareMedia(BooruConfigAuth auth, String url) {
  final source = auth.anonymousReadScope?.source;
  if (source == null) return true;
  final uri = Uri.tryParse(url);
  return uri != null && source.allowsMedia(uri);
}

Future<String> shareTemporaryPath(WidgetRef ref, CancelToken? token) async {
  try {
    final path = await awaitShareOrCancellation(
      ref.read(appFileSystemProvider).getTemporaryPath(),
      token,
    );
    if (path == null) {
      throw const ShareMediaException(ShareMediaFailure.storage);
    }
    return path;
  } on ShareMediaException {
    rethrow;
  } on Exception {
    throw const ShareMediaException(ShareMediaFailure.storage);
  }
}

/// Shared by the Media sheet and Viewer's direct GIF launch. Resolve the exact
/// payload and acquire transport credentials only after the user acts.
Future<
  ({
    ShareMediaPreparation service,
    ProviderSubscription<Dio>? overrideClient,
    String url,
    Map<String, String> headers,
    String originalUrl,
  })
>
prepareRemoteShareRequest({
  required WidgetRef ref,
  required Post post,
  required BooruConfigAuth auth,
  required ContentAccessKey? accessKey,
  required SharePayload payload,
  bool asGif = false,
  ImageCacheManager? imageCacheManager,
  required CancelToken? token,
  required void Function() checkAccess,
}) async {
  void check() {
    checkShareCancellation(token);
    checkAccess();
  }

  check();
  final rootPath = await shareTemporaryPath(ref, token);
  check();
  final request = await resolveShareMediaUrl(
    payload: payload,
    post: post,
    extractor: ref.read(downloadFileUrlExtractorProvider(auth)),
    cancelToken: token,
  );
  check();
  if (!permittedShareMedia(auth, request.url)) {
    throw const ShareMediaException(ShareMediaFailure.unavailable);
  }
  final public =
      auth.anonymousReadScope != null || auth.booruType == BooruType.nhentai;
  final media = ref
      .read(networkSettingsProvider(auth))
      .resolveMedia(
        request.url,
        headers: ref.read(httpHeadersProvider(auth)),
        sourceUrl: auth.url,
      );
  if (!permittedShareMedia(auth, media.url)) {
    throw const ShareMediaException(ShareMediaFailure.unavailable);
  }
  var bypassHeaders = const <String, String>{};
  // The profile jar can also match sibling installations. Replacement clients
  // handle their own public clearance without borrowing profile cookies.
  if (!public && !media.overridden) {
    try {
      bypassHeaders = await awaitShareOrCancellation(
        ref.read(bypassDdosHeadersProvider(media.url).future),
        token,
      );
    } on ShareMediaException {
      rethrow;
    } on DioException catch (error) {
      if (CancelToken.isCancel(error)) {
        throw const ShareMediaException(ShareMediaFailure.cancelled);
      }
      if (error.response?.statusCode == 401 ||
          error.response?.statusCode == 403) {
        throw const ShareMediaException(ShareMediaFailure.authentication);
      }
      throw const ShareMediaException(ShareMediaFailure.network);
    } on Exception {
      throw const ShareMediaException(ShareMediaFailure.network);
    }
  }
  check();
  // Only unbound shares borrow an auto-disposed replacement client. Bound
  // callers already pin their scoped transport for the acquisition.
  final overrideClient = accessKey == null && !public && media.overridden
      ? ref.listenManual(mediaOverrideDioProvider(auth), (_, _) {})
      : null;
  final service = ShareMediaPreparation(
    rootPath: rootPath,
    dio: asGif && accessKey != null
        ? ref.read(gifVideoDioProvider(accessKey)) ??
              (throw const ShareMediaException(ShareMediaFailure.cancelled))
        : accessKey != null
        ? ref.read(contentMediaDioProvider(accessKey))
        : overrideClient?.read() ?? ref.read(dioForWidgetProvider(auth)),
    cachedBytes: (url) async => imageCacheManager?.getCachedFileBytes(
      imageCacheManager.generateCacheKey(url),
    ),
    imageCacheManager: imageCacheManager,
  );
  return (
    service: service,
    overrideClient: overrideClient,
    url: media.url,
    headers: {
      ...media.headers,
      ...bypassHeaders,
      if (!public && !media.overridden && request.cookie != null)
        AppHttpHeaders.cookieHeader: request.cookie!,
    },
    originalUrl: request.url,
  );
}

Future<ShareActionOutcome> shareGifOutput(
  ShareMediaLease output, {
  ShareActionAdapter? adapter,
}) async {
  if (isAndroid() && adapter == null) {
    await AppClipboard.shareImageFile(output.path, output.mimeType);
    return ShareActionOutcome.success;
  }
  return (adapter ?? ShareActionAdapter(SharePlus.instance.share)).shareMedia(
    output.path,
    output.mimeType,
  );
}

String shareMediaError(BuildContext context, ShareMediaFailure failure) =>
    switch (failure) {
      ShareMediaFailure.network => context.t.post.action.share_network_error,
      ShareMediaFailure.unavailable =>
        context.t.post.action.share_media_unavailable,
      ShareMediaFailure.authentication =>
        context.t.post.action.share_authentication_error,
      ShareMediaFailure.storage => context.t.post.action.share_storage_error,
      ShareMediaFailure.unsupported =>
        context.t.post.action.share_unsupported_format,
      ShareMediaFailure.empty => context.t.post.action.share_empty_file,
      ShareMediaFailure.cancelled => context.t.post.action.share_cancelled,
    };
