import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/material.dart';

import '../../configs/config/types.dart';
import '../../content/content_access.dart';
import '../../downloads/urls/providers.dart';
import '../../local_media/local_media_library.dart';
import '../../local_media/local_media_models.dart';
import '../../local_media/local_media_providers.dart';
import '../links/boorusama_post_link.dart';
import '../post/types.dart';
import '../shares/src/gif_conversion_service.dart';
import '../shares/src/gif_editor_launch.dart';
import '../shares/src/gif_editor_page.dart';
import '../shares/src/gif_error_message.dart';
import '../shares/src/gif_export_contract.dart';
import '../shares/src/gif_ffmpeg_runner.dart';
import '../shares/src/gif_video_access.dart';
import '../shares/src/share_media_preparation.dart';
import '../shares/src/share_media_url_resolution.dart';
import '../shares/src/share_payloads.dart';
import '../shares/src/share_resolution_control.dart';
import 'caption_source.dart';
import 'remix_feedback.dart';

bool isLocalGifSource(LocalMediaItem item) => switch (item.format) {
  LocalMediaFormat.mp4 || LocalMediaFormat.webm => true,
  _ => false,
};

bool isRemoteGifSource(WidgetRef ref, Post post, BooruConfigAuth auth) =>
    !post.requiresDetailLookup &&
    post.isVideo &&
    !post.isGif &&
    hasExactVideoSource(post, ref.read(downloadFileUrlExtractorProvider(auth)));

class GifRemixPage extends ConsumerStatefulWidget {
  const GifRemixPage.local(LocalMediaItem item, {super.key}) : source = item;

  const GifRemixPage.remote(Post post, ContentAccessContext access, {super.key})
    : source = (post, access);

  final Object source;

  @override
  ConsumerState<GifRemixPage> createState() => _GifRemixPageState();
}

class _GifRemixPageState extends ConsumerState<GifRemixPage>
    with WidgetsBindingObserver {
  ({
    GifPreparedSource source,
    GifConversionService service,
    GifVideoOrigin origin,
  })?
  _ready;

  CancelToken? _pending;
  Object? _error;
  var _revoked = false;
  LocalMediaLibrary? _library;
  var _converted = false;
  double? _progress;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.source case final LocalMediaItem item) {
      ref.listenManual(localMediaPresentationProvider(item.reference), (
        _,
        next,
      ) {
        if (!next.isLoading) _checkRevoked();
      });
    }
    unawaited(_prepare());
  }

  bool _localCurrent(LocalMediaItem item, LocalMediaPresentation? current) =>
      current?.file != null &&
      current?.item.id == item.id &&
      current?.item.libraryGeneration == item.libraryGeneration;

  bool _hasVideo(LocalMediaItem item) => _localCurrent(
    item,
    ref.read(localMediaPresentationProvider(item.reference)).valueOrNull,
  );

  void _localResultChanged(bool ready) {
    if (!mounted || _revoked) return;
    final item = _ready!.origin.local!.item;
    // Presentation updates can lag a deletion. Check once at the handoff.
    if (ready &&
        (!_current() || _library!.find(item.reference)?.id != item.id)) {
      _revoke();
      return;
    }
    _converted = ready;
    _checkRevoked();
  }

  bool _current() =>
      mounted &&
      !_revoked &&
      switch (widget.source) {
        (final Post post, final ContentAccessContext access) =>
          matchesGifVideoSource(post, access.key) &&
              ref.read(gifVideoAuthProvider(access.key)) ==
                  access.config!.auth &&
              (access.config!.anonymousReadScope?.isCurrent ?? true),
        final LocalMediaItem item =>
          (_library == null ||
                  (_library!.generation == item.libraryGeneration &&
                      identical(
                        _library,
                        ref.read(localMediaLibraryProvider).asData?.value,
                      ))) &&
              (_converted || _hasVideo(item)),
        _ => false,
      };

  void _requireAccess() {
    if (!_current()) {
      throw const ShareMediaException(ShareMediaFailure.cancelled);
    }
  }

  void _checkRevoked() {
    if (!_current()) _revoke();
  }

  void _revoke() {
    if (!mounted || _revoked) return;
    _pending?.cancel();
    final ready = _ready;
    setState(() {
      _revoked = true;
      _ready = null;
    });
    if (ready != null) {
      // Let the editor dispose its preview and cancel any conversion first.
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => unawaited(ready.source.release()),
      );
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _pending?.cancel();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pending?.cancel();
    unawaited(_ready?.source.release());
    super.dispose();
  }

  Future<void> _prepare() async {
    if (_pending != null) return;
    final token = _pending = CancelToken();
    ProviderSubscription<Dio?>? videoTransport;
    setState(() {
      _progress = null;
      _error = null;
    });
    try {
      final backend = ref.read(gifEncoderBackendProvider);
      if (backend == null) {
        throw const GifConversionException(
          GifConversionFailure.encoderUnavailable,
        );
      }
      final GifConversionService service;
      final GifPreparedSource prepared;
      final GifVideoOrigin origin;
      switch (widget.source) {
        case (final Post post, final ContentAccessContext access):
          _requireAccess();
          videoTransport = ref.listenManual(
            gifVideoDioProvider(access.key),
            (_, _) => _checkRevoked(),
          );
          final auth = access.config!.auth;
          if (!isRemoteGifSource(ref, post, auth)) {
            throw const ShareMediaException(ShareMediaFailure.unavailable);
          }
          final request = await prepareRemoteShareRequest(
            ref: ref,
            post: post,
            auth: auth,
            accessKey: access.key,
            asGif: true,
            payload: SharePayload(
              id: SharePayloadId.video,
              value: post.videoUrl,
              canCopy: true,
              canShare: true,
              deferred: true,
            ),
            token: token,
            checkAccess: _requireAccess,
          );
          service = GifConversionService(
            preparation: request.service,
            backend: backend,
          );
          origin = (
            post: post,
            local: null,
            originalPost: BoorusamaPostLink.fromPost(post, auth: auth),
          );
          prepared = await service.prepareSource(
            sourceUrl: request.url,
            headers: request.headers,
            cancelToken: token,
            onAcquired: () {
              _requireAccess();
              videoTransport?.close();
              videoTransport = null;
            },
            onProgress: (value) {
              if (mounted && !token.isCancelled) {
                setState(() => _progress = value.fraction);
              }
            },
          );
        case final LocalMediaItem item:
          final current = await ref.read(
            localMediaPresentationProvider(item.reference).future,
          );
          if (!mounted) return;
          checkShareCancellation(token);
          final file = current?.file;
          if (!isLocalGifSource(item) ||
              !_localCurrent(item, current) ||
              file == null) {
            throw const ShareMediaException(ShareMediaFailure.unavailable);
          }
          final rootPath = await shareTemporaryPath(ref, token);
          _requireAccess();
          final library = await ref.read(localMediaLibraryProvider.future);
          checkShareCancellation(token);
          _requireAccess();
          if (library == null) throw const LocalMediaUnsupported();
          _library = library;
          final snapshot = LocalCaptionSource(item).capture(library);
          origin = (
            post: item.toPost(),
            local: snapshot,
            originalPost: snapshot.originalPost,
          );
          final dio = Dio();
          service = GifConversionService(
            preparation: ShareMediaPreparation(
              rootPath: rootPath,
              dio: dio,
              cachedBytes: (_) async => null,
            ),
            backend: backend,
          );
          try {
            prepared = await service.prepareLocalSource(
              path: file.path,
              extension: item.format.extension,
              expectedSha256: item.reference.sha256,
              cancelToken: token,
            );
          } finally {
            dio.close();
          }
        default:
          throw const ShareMediaException(ShareMediaFailure.unavailable);
      }
      if (token.isCancelled ||
          !mounted ||
          (origin.local != null && !_current())) {
        await prepared.release();
        checkShareCancellation(token);
        if (mounted && !_revoked) _revoke();
        return;
      }
      setState(
        () => _ready = (source: prepared, service: service, origin: origin),
      );
    } catch (error) {
      if (mounted && !_revoked) setState(() => _error = error);
    } finally {
      videoTransport?.close();
      _pending = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_ready case final ready?) {
      final origin = ready.origin;
      final item = origin.local?.item;
      return GifEditorPage(
        source: ready.source,
        preferRemix: true,
        origin: origin,
        onResultChanged: origin.local == null ? null : _localResultChanged,
        canAdjust:
            item == null ||
            _localCurrent(
              item,
              ref
                  .watch(localMediaPresentationProvider(item.reference))
                  .valueOrNull,
            ),
        service: ready.service,
        fileName: 'boorusama_${origin.post.id}.gif',
        canExport: item == null ? null : _current,
        backLabel: context.t.generic.action.back,
        share: (output) {
          if (item != null) _requireAccess();
          return shareGifOutput(output);
        },
      );
    }
    final error = _error;
    return PopScope<void>(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) _pending?.cancel();
      },
      child: Scaffold(
        appBar: KurumiAppBar(title: Text(context.t.post.action.remix)),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: _revoked || error != null
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        _revoked
                            ? context.t.post.action.share_media_unavailable
                            : switch (error) {
                                final GifConversionException error =>
                                  gifErrorMessage(context, error),
                                final ShareMediaException error =>
                                  shareMediaError(context, error.failure),
                                _ =>
                                  context.t.post.action.share_media_unavailable,
                              },
                        textAlign: TextAlign.center,
                      ),
                      if (!_revoked)
                        TextButton(
                          onPressed: () => unawaited(_prepare()),
                          child: Text(context.t.generic.action.retry),
                        ),
                    ],
                  )
                : RemixFeedback(
                    busy: true,
                    builder: (_, visible) => visible
                        ? CircularProgressIndicator(
                            value: (_progress ?? -1) < 0 ? null : _progress,
                          )
                        : const SizedBox.shrink(),
                  ),
          ),
        ),
      ),
    );
  }
}
