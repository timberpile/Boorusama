import 'dart:io' show FileSystemException;

import 'package:booru_clients/rule34video.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart' show BuildContext;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/blacklists/providers.dart';
import '../../../core/boorus/booru/types.dart';
import '../../../core/configs/config/providers.dart';
import '../../../core/configs/config/types.dart';
import '../../../core/configs/manage/providers.dart';
import '../../../core/content/content_access.dart';
import '../../../core/content/content_access_provider.dart';
import '../../../core/downloads/downloader/types.dart';
import '../../../core/downloads/urls/types.dart';
import '../../../core/http/client/coordination.dart';
import '../../../core/posts/post/types.dart';
import '../../../foundation/filesystem.dart';
import '../../../foundation/networking/network_provider.dart';
import '../client_provider.dart';
import '../posts.dart';
import '../viewer/providers.dart';

final class Rule34VideoDownloadExtractor
    implements ProtectedDownloadFileUrlExtractor {
  const Rule34VideoDownloadExtractor(this.auth);

  final BooruConfigAuth auth;

  // Sharing and the background queue must never receive a signed address.
  @override
  Future<DownloadUrlData?> getDownloadFileUrl({
    required Post post,
    required String quality,
  }) async => null;

  @override
  Future<({DownloadUrlData source, ProtectedDownloadTransfer transfer})?>
  prepareProtectedDownload({
    required Ref ref,
    required Post post,
    required String quality,
    required DownloadNetworkConstraint constraint,
    required bool Function() isCurrent,
  }) async {
    final data = post.booruData;
    if (data is! Rule34VideoPostData ||
        post.id <= 0 ||
        post.origin.booruType != BooruType.rule34video ||
        post.origin.sourceHost != rule34VideoSite.host ||
        !isRule34VideoProfile(auth) ||
        !isCurrent()) {
      return null;
    }
    final profile = switch (const PostOriginResolver().resolve(
      post.origin,
      ref.read(booruConfigProvider),
      allowProfileHintFallback: false,
    )) {
      ResolvedPostOrigin(:final config) when config.auth == auth => config,
      _ => null,
    };
    if (profile == null) return null;
    await ref.read(blacklistTagsProvider(profile.filter).future);
    if (constraint.requiresWiFi) {
      await ref.read(currentConnectivityProvider.future);
    }
    final access = ref.read(contentProfileAccessProvider(profile.id));
    if (access == null || access.config?.auth != auth) return null;

    var visiblePost = post;
    bool current() {
      try {
        return isCurrent() &&
            (ref
                    .read(contentAccessContextProvider(access.key))
                    ?.hasSameAuthorization(access) ??
                false) &&
            (ref
                    .read(
                      contentPostVisibilityProvider((
                        access: access.key,
                        post: visiblePost,
                      )),
                    )
                    .valueOrNull ??
                false) &&
            (!constraint.requiresWiFi ||
                (ref
                        .read(currentConnectivityProvider)
                        .valueOrNull
                        ?.contains(ConnectivityResult.wifi) ??
                    false));
      } catch (_) {
        return false;
      }
    }

    if (!current()) return null;
    final Rule34VideoDetail detail;
    try {
      detail = await _whileCurrent(
        ref,
        access.key,
        constraint,
        current,
        (token) => runWithApiRequestContext(
          ApiRequestContext(
            requestClass: ApiRequestClass.userInitiated,
            replaySafety: ApiReplaySafety.safeRead,
            cancelToken: token,
            canStart: current,
            canAdmit: current,
            allowCooldownRetry: false,
          ),
          () => ref
              .read(rule34VideoClientProvider(auth))
              .detail(post.id, path: data.detailPath, cancelToken: token),
        ),
      );
    } catch (_) {
      // Parser/transport exceptions may carry upstream response data.
      return null;
    }
    visiblePost = rule34VideoPostFromItem(
      detail.item,
      tags: detail.tags,
      profileId: profile.id,
    );
    final variant = _selectVariant(detail, quality);
    if (variant == null || !current()) return null;
    return (
      source: DownloadUrlData.urlOnly(
        rule34VideoSite.resolve('/video/${post.id}/video/').toString(),
        resolvedQuality: _quality(variant.height),
      ),
      transfer: (
        isCurrent: current,
        write: (path) => _whileCurrent(
          ref,
          access.key,
          constraint,
          current,
          (token) => _writeVariant(ref, variant.url, path, token, current),
        ),
      ),
    );
  }

  Future<T> _whileCurrent<T>(
    Ref ref,
    ContentAccessKey access,
    DownloadNetworkConstraint constraint,
    bool Function() current,
    Future<T> Function(CancelToken) work,
  ) async {
    final token = CancelToken();
    void revokeIfStale() {
      if (!token.isCancelled && !current()) {
        token.cancel('Download access changed');
      }
    }

    final source = ref.listen(
      contentAccessContextProvider(access),
      (_, _) => revokeIfStale(),
    );
    final wifi = constraint.requiresWiFi
        ? ref.listen(currentConnectivityProvider, (_, _) => revokeIfStale())
        : null;
    try {
      if (!current()) throw StateError('Download access changed');
      return await work(token);
    } finally {
      source.close();
      wifi?.close();
      if (!token.isCancelled) token.cancel();
    }
  }

  Future<void> _writeVariant(
    Ref ref,
    Uri url,
    String path,
    CancelToken token,
    bool Function() current,
  ) async {
    try {
      final dio = ref.read(rule34VideoMediaDioProvider(auth));
      final request = Options(
        method: 'GET',
        responseType: ResponseType.stream,
        extra: const {apiMediaRequestKey: true},
      ).compose(dio.options, url.toString(), cancelToken: token);
      // The guarded adapter owns body cancellation. Dio's response-stream
      // wrapper can emit a second, uncaught error when the same token cancels.
      final body = await dio.httpClientAdapter.fetch(
        request,
        null,
        token.whenCancel,
      );
      final headers = Headers.fromMap(body.headers);
      final type = headers
          .value('content-type')
          ?.split(';')
          .first
          .trim()
          .toLowerCase();
      if (body.statusCode != 200 || type != 'video/mp4' || !current()) {
        await body.stream.listen(null, onError: (Object _) {}).cancel();
        throw StateError('Video download unavailable');
      }

      final fs = ref.read(appFileSystemProvider);
      final output = await fs.openWrite(path).onError<Object>((
        error,
        stackTrace,
      ) async {
        await body.stream.listen(null, onError: (Object _) {}).cancel();
        Error.throwWithStackTrace(error, stackTrace);
      });
      var streamFailed = false;
      try {
        // Keep a remote error out of the file consumer, which can close the
        // native file concurrently when its input reports an error.
        await output.addStream(
          body.stream.takeWhile((_) => current()).handleError((Object _) {
            streamFailed = true;
          }),
        );
      } finally {
        await output.close();
      }
      final length = await fs.fileSize(path);
      final expectedLength = int.tryParse(
        headers.value('content-length') ?? '',
      );
      if (streamFailed ||
          !current() ||
          length <= 0 ||
          (expectedLength != null && length != expectedLength)) {
        throw StateError('Video download incomplete');
      }
    } on FileSystemException {
      rethrow;
    } catch (_) {
      // Never let signed addresses inside transport exceptions reach status.
      throw StateError('Video download unavailable');
    }
  }
}

String _quality(int? height) => switch (height) {
  final height? => '${height}p',
  null => 'source',
};

Rule34VideoVariant? _selectVariant(
  Rule34VideoDetail detail,
  String quality,
) {
  final variants = detail.downloads;
  if (variants.isEmpty) return null;
  if (!const ['original', 'sample', 'preview'].contains(quality)) {
    return variants
        .where((variant) => _quality(variant.height) == quality)
        .firstOrNull;
  }
  if ((quality, detail.defaultPlayback?.height) case (
    'sample',
    final height?,
  )) {
    final sample = variants
        .where((variant) => variant.height == height)
        .firstOrNull;
    if (sample != null) return sample;
  }
  return variants.reduce((best, variant) {
    final chosen = best.height ?? 0;
    final candidate = variant.height ?? 0;
    final preferred = quality == 'original'
        ? candidate > chosen
        : candidate > 0 && (chosen == 0 || candidate < chosen);
    return preferred ? variant : best;
  });
}

final class Rule34VideoDownloadSource
    implements ReactiveDownloadSourceProvider {
  const Rule34VideoDownloadSource();

  @override
  List<DownloadSource> getDownloadSources(BuildContext context, Post post) =>
      const [];

  @override
  List<DownloadSource>? watchDownloadSources(WidgetRef ref, Post post) {
    final request = watchRule34VideoViewerRequest(ref, post, ref.watchConfig);
    if (request == null) return null;
    final variants = ref.watch(
      rule34VideoViewerProvider(request)
          .select((state) => state.presentation?.downloadQualities),
    );
    if (variants == null) return null;
    final seen = <String>{};
    return [
      for (final variant in variants)
        if (seen.add(_quality(variant.height)))
          DownloadSource.quality(
            quality: _quality(variant.height),
            name: variant.label,
          ),
    ];
  }
}
