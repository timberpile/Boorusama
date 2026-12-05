import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../../../../download_manager/providers.dart';
import '../../../../download_manager/types.dart';
import 'pending_downloads_provider.dart';
import '../../../../bookmarks/src/providers/bookmark_hydration_provider.dart';
import '../../../../configs/manage/providers.dart';
import '../../../../content/content_access_provider.dart';
import '../../../../http/client/coordination.dart';

// Package imports:
import 'package:cache_manager/cache_manager.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:foundation/foundation.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';
import 'package:oktoast/oktoast.dart';

// Project imports:
import '../../../../../foundation/filesystem.dart';
import '../../../../../foundation/loggers.dart';
import '../../../../../foundation/networking/network_provider.dart';
import '../../../../boorus/booru/types.dart';
import '../../../../http/client/providers.dart';
import '../../../../../foundation/permissions.dart';
import '../../../../../foundation/platform.dart';
import '../../../../configs/config/types.dart';
import '../../../../configs/network/providers.dart';
import '../../../../configs/network/types.dart';
import '../../../../ddos/handler/providers.dart';
import '../../../../download_activity/activity.dart';
import '../../../../http/client/types.dart';
import '../../../../posts/post/providers.dart';
import '../../../../posts/post/src/data/original_media_size.dart';
import '../../../../posts/post/types.dart';
import '../../../../router.dart';
import '../../../../settings/types.dart';
import '../../../filename/types.dart';
import '../../../sidecar/types.dart';
import '../../../urls/types.dart';
import '../types/download.dart';
import '../types/download_network_policy.dart';
import '../types/metadata.dart';
import '../types/observer.dart';
import 'download_network_policy_provider.dart';

final downloadNotifierProvider =
    NotifierProvider.family<DownloadNotifier, void, DownloadNotifierParams>(
      DownloadNotifier.new,
    );

typedef DownloadNotifierParams = ({
  BooruConfigAuth auth,
  BooruConfigDownload download,
  String? profileIconUrl,
  DownloadFileUrlExtractor downloadFileUrlExtractor,
  DownloadFilenameGenerator? filenameBuilder,
  DownloadObserver? observer,
  MultipleFileDownloadCheck canDownloadMultipleFiles,
  Map<String, String> headers,
  Settings settings,
  DownloadService downloader,
  Logger logger,
});

typedef MultipleFileDownloadCheck = bool Function();

class DownloadNotifier extends FamilyNotifier<void, DownloadNotifierParams> {
  @override
  void build(DownloadNotifierParams arg) {
    return;
  }

  Future<PermissionStatus?> _getPermissionStatus() async {
    final perm = await ref.read(deviceStoragePermissionProvider.future);
    return ref.read(appPlatformProvider).isMobile
        ? perm.storagePermission
        : null;
  }

  Future<DownloadTaskInfo?> download(
    Post post, {
    String? overrideUrl,
    String? quality,
    String? postUrl,
    bool Function()? isCurrent,
  }) async {
    if (arg.auth.anonymousReadScope != null || !(isCurrent?.call() ?? true)) {
      return null;
    }

    final perm = await _getPermissionStatus();
    if (!(isCurrent?.call() ?? true)) return null;
    final observer = arg.observer;

    final info = await _download(
      ref,
      post,
      params: arg,
      permission: perm,
      overrideUrl: overrideUrl,
      quality: quality,
      postUrl: postUrl,
      isCurrent: isCurrent,
      onStarted: () {
        observer?.onSingleDownloadStart();
      },
    );

    return info;
  }

  Future<void> bulkDownload(
    List<Post> posts, {
    String? group,
    String? downloadPath,
    String? Function(Post)? postUrlBuilder,
    int? totalCount,
    int Function(Post)? indexOf,
    bool Function()? isCurrent,
  }) async {
    if (arg.auth.anonymousReadScope != null || !(isCurrent?.call() ?? true)) {
      return;
    }

    // ensure that the booru supports bulk download
    if (arg.downloadFileUrlExtractor is ProtectedDownloadFileUrlExtractor ||
        !arg.canDownloadMultipleFiles()) {
      final context = ref
          .read(appNavigationProvider)
          .navigatorKey
          .currentState
          ?.context;

      showBulkDownloadUnsupportErrorToast(context);
      return;
    }

    final perm = await _getPermissionStatus();
    if (!(isCurrent?.call() ?? true)) return;
    final networkConstraint = await resolveDownloadNetworkConstraint(
      ref,
      arg.settings.downloadNetworkPolicy,
    );
    if (networkConstraint == null || !(isCurrent?.call() ?? true)) return;

    arg.observer?.onBulkDownloadStart(
      total: posts.length,
    );

    for (var i = 0; i < posts.length; i++) {
      if (!(isCurrent?.call() ?? true)) return;
      final post = posts[i];
      await _download(
        ref,
        post,
        postUrl: postUrlBuilder?.call(post),
        params: arg,
        permission: perm,
        group: group,
        downloadPath: downloadPath,
        bulkMetadata: {
          'total': (totalCount ?? posts.length).toString(),
          'index': (indexOf?.call(post) ?? i).toString(),
        },
        networkConstraint: networkConstraint,
        isCurrent: isCurrent,
      );
    }
  }
}

Future<DownloadTaskInfo?> _download(
  Ref ref,
  Post requestedPost, {
  required DownloadNotifierParams params,
  PermissionStatus? permission,
  String? group,
  String? downloadPath,
  Map<String, String>? bulkMetadata,
  void Function()? onStarted,
  //FIXME: bad solution, need better design
  String? overrideUrl,
  String? quality,
  String? postUrl,
  DownloadNetworkConstraint? networkConstraint,
  bool Function()? isCurrent,
}) async {
  if (!(isCurrent?.call() ?? true)) return null;
  final protectedExtractor = switch (params.downloadFileUrlExtractor) {
    final ProtectedDownloadFileUrlExtractor extractor => extractor,
    _ => null,
  };
  if (protectedExtractor != null && overrideUrl != null) return null;
  var downloadable = requestedPost;
  final requestedQuality =
      quality ??
      (overrideUrl != null ? 'custom' : params.settings.downloadQuality.name);
  if (downloadable.requiresDetailLookup && requestedQuality != 'preview') {
    final profiles = ref.read(booruConfigProvider);
    final reader = switch (const PostOriginResolver().resolve(
      downloadable.origin,
      profiles,
      allowProfileHintFallback: false,
    )) {
      ResolvedPostOrigin(:final config) when config.auth == params.auth =>
        config,
      _ => null,
    };
    if (reader != null) {
      final access = ref.read(contentProfileAccessProvider(reader.id));
      bool current() =>
          (isCurrent?.call() ?? true) &&
          access != null &&
          (ref
                  .read(contentAccessContextProvider(access.key))
                  ?.hasSameAuthorization(access) ??
              false);
      if (current()) {
        final resolved = await runWithApiRequestContext(
          ApiRequestContext(canStart: current, canAdmit: current),
          () => ref
              .read(bookmarkRecoveryServiceProvider)
              .resolveListedPost(downloadable, reader),
        );
        if (!current()) return null;
        if (resolved != null) downloadable = resolved;
      }
    }
  }
  final downloadConfig = params.download;
  final service = params.downloader;
  final fileNameBuilder = params.filenameBuilder;
  final logger = params.logger;

  final headers = params.headers;

  final deviceStoragePermissionNotifier = ref.read(
    deviceStoragePermissionProvider.notifier,
  );

  final effectiveQuality =
      quality ??
      (overrideUrl != null ? 'custom' : params.settings.downloadQuality.name);
  final unavailable =
      (downloadable.requiresDetailLookup && effectiveQuality != 'preview') ||
      (downloadable.isRealbooru &&
          effectiveQuality == 'original' &&
          !downloadable.hasOriginalMedia);
  final ordinaryUrlData = unavailable || protectedExtractor != null
      ? null
      : overrideUrl != null
      ? DownloadUrlData.urlOnly(overrideUrl, resolvedQuality: effectiveQuality)
      : await params.downloadFileUrlExtractor.getDownloadFileUrl(
          post: downloadable,
          quality: effectiveQuality,
        );

  if (!(isCurrent?.call() ?? true)) return null;
  if (fileNameBuilder == null) {
    logger.error('Download', 'No file name builder found, aborting...');
    // if (ref.context.mounted) {
    //   Kurumi.showErrorToast(ref.context, 'Download aborted, cannot create file name');
    // }
    return null;
  }

  if (protectedExtractor == null &&
      (ordinaryUrlData == null || ordinaryUrlData.url.isEmpty)) {
    _showDownloadUnavailable(ref, logger, downloadable);
    return null;
  }

  final resolvedNetworkConstraint =
      networkConstraint ??
      await resolveDownloadNetworkConstraint(
        ref,
        params.settings.downloadNetworkPolicy,
      );
  if (resolvedNetworkConstraint == null || !(isCurrent?.call() ?? true)) {
    return null;
  }

  Future<DownloadTaskInfo?> download() async {
    if (!(isCurrent?.call() ?? true)) return null;
    final prepared = protectedExtractor == null || unavailable
        ? null
        : await protectedExtractor.prepareProtectedDownload(
            ref: ref,
            post: downloadable,
            quality: effectiveQuality,
            constraint: resolvedNetworkConstraint,
            isCurrent: () => isCurrent?.call() ?? true,
          );
    if (!(isCurrent?.call() ?? true)) return null;
    final urlData = prepared?.source ?? ordinaryUrlData;
    if (urlData == null || urlData.url.isEmpty) {
      _showDownloadUnavailable(ref, logger, downloadable);
      return null;
    }
    if (prepared != null && !prepared.transfer.isCurrent()) return null;
    final fileNameFuture = bulkMetadata != null
        ? fileNameBuilder.generateForBulkDownload(
            params.settings,
            downloadConfig,
            downloadable,
            metadata: bulkMetadata,
            downloadUrl: urlData.url,
          )
        : fileNameBuilder.generate(
            params.settings,
            downloadConfig,
            downloadable,
            downloadUrl: urlData.url,
          );

    final fileName = qualifyRenditionFileName(
      await fileNameFuture,
      quality: urlData.resolvedQuality,
      downloadUrl: urlData.url,
    );
    if (!(isCurrent?.call() ?? true)) return null;

    final request = prepared != null
        ? MediaRequest.resolve(urlData.url, overrides: const [])
        : ref
              .read(networkSettingsProvider(params.auth))
              .resolveMedia(
                urlData.url,
                // Source-bound work carries an explicit actor guard. Ordinary extractor
                // flows retain their existing destination-specific cookie contract.
                sourceUrl: isCurrent == null ? null : params.auth.url,
                headers: {
                  ...headers,
                  if (urlData.cookie != null)
                    AppHttpHeaders.cookieHeader: urlData.cookie!,
                },
              );
    final destination = DownloadOptions.fromSettings(
      params.settings,
      config: downloadConfig,
      customPath: downloadPath,
      url: request.url,
      filename: fileName,
    );
    final profileId =
        downloadable.origin.profileIdHint ??
        params.settings.currentBooruConfigId;
    final admissionId = sha256
        .convert(
          utf8.encode(
            jsonEncode([
              profileId,
              params.auth.computeHash(),
              request.url,
              destination.path,
              fileName,
              urlData.resolvedQuality ?? effectiveQuality,
            ]),
          ),
        )
        .toString();
    final claims = ref.read(pendingDownloadsProvider);
    if (!claims.claim(admissionId)) return null;
    try {
      final isNhentai = params.auth.booruType == BooruType.nhentai;
      final bypassHeaders = isNhentai || prepared != null
          ? const <String, String>{}
          : await ref.read(bypassDdosHeadersProvider(request.url).future);
      CompletedMediaTransfer? completedTransfer;
      final protectedTransfer =
          prepared?.transfer ??
          (isNhentai
              ? await _galleryDownloadTransfer(
                  ref,
                  downloadable,
                  params.auth,
                  request.url,
                  resolvedNetworkConstraint,
                  isCurrent,
                  onTransfer: (value) => completedTransfer = value,
                )
              : null);
      if (isNhentai && protectedTransfer == null) return null;
      if (!(isCurrent?.call() ?? true) ||
          !(protectedTransfer?.isCurrent() ?? true)) {
        return null;
      }

      final result = await service.download(
        DownloadOptions.fromSettings(
          params.settings,
          config: downloadConfig,
          sidecar: params.settings.downloadSidecarFormat == SidecarFormat.off
              ? null
              : SidecarSnapshot.fromPost(
                  downloadable,
                  format: params.settings.downloadSidecarFormat,
                  quality: urlData.resolvedQuality ?? 'custom',
                  site: params.auth.url,
                  postUrl:
                      (prepared == null ? postUrl : null) ??
                      ref
                          .read(postLinkGeneratorProvider(params.auth))
                          .getLink(downloadable),
                ),
          metadata: DownloaderMetadata(
            admissionId: admissionId,
            mediaHostOverridden: request.overridden,
            thumbnailUrl: downloadable.thumbnailImageUrl,
            fileSize:
                urlData.resolvedQuality == 'original' &&
                    downloadable.fileSize > 0
                ? downloadable.fileSize
                : null,
            siteUrl: params.auth.url,
            profileIconUrl: params.profileIconUrl,
            group: group,
            isVideo: downloadable.isVideo,
          ),
          url: request.url,
          filename: fileName,
          protectedTransfer: protectedTransfer,
          headers: {
            ...request.headers,
            ...bypassHeaders,
            if (prepared == null &&
                !request.overridden &&
                urlData.cookie != null)
              AppHttpHeaders.cookieHeader: urlData.cookie!,
          },
          customPath: downloadPath,
          networkConstraint: resolvedNetworkConstraint,
        ),
      );

      if (result is DownloadCompleted &&
          completedTransfer != null &&
          (isCurrent?.call() ?? true) &&
          (protectedTransfer?.isCurrent() ?? true)) {
        final target = OriginalMediaTarget.fromPost(
          downloadable,
          params.auth,
          profileId: profileId,
        );
        if (target != null && target.acceptsUrl(request.url)) {
          unawaited(
            ref
                .read(originalMediaSizesProvider.notifier)
                .remember(target, target.sizeFromTransfer(completedTransfer)),
          );
        }
      }
      if (result case DownloadEnqueued(:final info)) {
        final updates = ref
            .read(downloadTaskUpdatesProvider)
            .tasks
            .values
            .expand((items) => items);
        final finished = updates.any(
          (item) =>
              item.task.taskId == info.id && isTerminalDownloadUpdate(item),
        );
        if (!finished) claims.observe(admissionId, info.id, terminal: false);
      }
      ref
          .read(immediateDownloadActivitiesProvider.notifier)
          .recordImmediateOutcome(
            result,
            label: fileName,
            thumbnailUrl: downloadable.thumbnailImageUrl,
          );

      return switch (result) {
        DownloadEnqueued(:final info) || DownloadCompleted(:final info) => () {
          onStarted?.call();
          if (info.metadataSkipped && bulkMetadata == null) {
            _showMetadataSkippedToast(ref);
          }
          return info;
        }(),
        DownloadSkipped(:final info) => () {
          onStarted?.call();
          return info;
        }(),
        final DownloadFailure e => () {
          final cause = switch (e.error) {
            HttpDownloadError(:final exception) => exception,
            FileSystemDownloadError(:final error) => error,
            final error => error,
          };
          logger.handledError(
            'Download',
            'save_media',
            error: cause,
            outcome: switch (e.error) {
              FileSystemDownloadError(:final type) => type.name,
              _ => 'download_failed',
            },
          );
        }(),
      };
    } finally {
      claims.release(admissionId);
    }
  }

  // Platform doesn't require permissions, just download it right away
  if (permission == null) {
    return download();
  }

  if (permission == PermissionStatus.granted) {
    return download();
  } else {
    logger.info('Download', 'Permission not granted, requesting...');
    DownloadTaskInfo? info;

    await deviceStoragePermissionNotifier.requestPermission(
      onDone: (isGranted) async {
        if (isGranted) {
          info = await download();
        } else {
          logger.info(
            'Download',
            'Storage permission request denied, aborting...',
          );
        }
      },
    );

    return info;
  }
}

void _showDownloadUnavailable(Ref ref, Logger logger, Post post) {
  logger.error('Download', 'No download url found, aborting...');
  final context = ref.read(appNavigationProvider).navigatorKey.currentContext;
  final message =
      (context?.t ?? Translations()).post.action.share_media_unavailable;
  final label = post.sitePostId ?? post.id.toString();
  ref
      .read(immediateDownloadActivitiesProvider.notifier)
      .recordImmediateOutcome(
        DownloadFailure(
          GenericDownloadError(
            savedPath: const None(),
            fileName: label,
            message: message,
          ),
        ),
        label: label,
        thumbnailUrl: post.thumbnailImageUrl,
      );
  showDownloadErrorToast(context, message);
}

var _metadataSkippedToastShown = false;

void _showMetadataSkippedToast(Ref ref) {
  if (_metadataSkippedToastShown) return;
  final context = ref
      .read(appNavigationProvider)
      .navigatorKey
      .currentState
      ?.context;
  if (context == null || !context.mounted) return;
  _metadataSkippedToastShown = true;

  Kurumi.showErrorToast(
    context,
    duration: const Duration(seconds: 6),
    context.t.settings.download.sidecar.skipped_for_folder,
  );
}

void showDownloadErrorToast(
  BuildContext? context,
  String message,
) {
  if (context == null) return;
  if (!context.mounted) return;

  Kurumi.showErrorToast(
    context,
    duration: const Duration(seconds: 5),
    message,
  );
}

void showDownloadStartToast(BuildContext context, {String? message}) {
  final colorScheme = Theme.of(context).colorScheme;

  showToast(
    message ?? context.t.download.notification.started,
    position: ToastPosition.bottom,
    margin: const EdgeInsets.symmetric(
      horizontal: 20,
      vertical: 60,
    ),
    textPadding: const EdgeInsets.symmetric(
      horizontal: 8,
      vertical: 4,
    ),
    duration: const Duration(seconds: 2),
    backgroundColor: colorScheme.surfaceContainerHigh,
    textStyle: TextStyle(
      color: colorScheme.onSurfaceVariant,
      fontSize: 14,
      fontWeight: FontWeight.w500,
    ),
  );
}

void showBulkDownloadUnsupportErrorToast(BuildContext? context) {
  if (context == null) return;

  Kurumi.showErrorToast(
    context,
    duration: const Duration(seconds: 3),
    'This booru does not support downloading multiple files',
  );
}

Future<ProtectedDownloadTransfer?> _galleryDownloadTransfer(
  Ref ref,
  Post post,
  BooruConfigAuth auth,
  String url,
  DownloadNetworkConstraint constraint,
  bool Function()? isCurrent, {
  required void Function(CompletedMediaTransfer?) onTransfer,
}) async {
  final profileId = post.origin.profileIdHint;
  if (profileId == null) return null;
  final access = ref.read(contentProfileAccessProvider(profileId));
  if (access == null ||
      access.config?.auth != auth ||
      ![
        post.originalImageUrl,
        post.sampleImageUrl,
        post.thumbnailImageUrl,
      ].contains(url)) {
    return null;
  }
  if (constraint.requiresWiFi) {
    await ref.read(currentConnectivityProvider.future);
  }
  bool current() =>
      (isCurrent?.call() ?? true) &&
      identical(ref.read(contentAccessContextProvider(access.key)), access) &&
      (!constraint.requiresWiFi ||
          (ref
                  .read(currentConnectivityProvider)
                  .valueOrNull
                  ?.contains(ConnectivityResult.wifi) ??
              false));
  if (!current()) return null;
  final dio = ref.read(dioForWidgetProvider(auth));
  final fs = ref.read(appFileSystemProvider);
  return (
    isCurrent: current,
    write: (path) async {
      final token = CancelToken();
      final response = await runWithApiRequestContext(
        ApiRequestContext(
          requestClass: ApiRequestClass.userInitiated,
          replaySafety: ApiReplaySafety.safeRead,
          cancelToken: token,
          canStart: current,
          canAdmit: current,
          allowCooldownRetry: false,
        ),
        () => dio.get<ResponseBody>(
          url,
          cancelToken: token,
          options: Options(
            responseType: ResponseType.stream,
            followRedirects: false,
            extra: const {apiMediaRequestKey: true},
          ),
        ),
      );
      final body = response.data;
      final type = response.headers.value('content-type');
      if (body == null ||
          !(type?.startsWith('image/') ?? false) ||
          !current()) {
        await body?.stream.listen(null).cancel();
        throw StateError('Gallery image unavailable');
      }
      final output = await fs.openWrite(path);
      try {
        await output.addStream(
          body.stream.map((chunk) {
            if (!current()) throw StateError('Gallery download access changed');
            return chunk;
          }),
        );
      } finally {
        await output.close();
        token.cancel();
      }
      final byteLength = await fs.fileSize(path);
      if (byteLength == 0) {
        throw StateError('Gallery image is empty');
      }
      if (current()) {
        onTransfer(CompletedMediaTransfer.fromResponse(response, byteLength));
      }
    },
  );
}
