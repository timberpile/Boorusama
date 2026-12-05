// Dart imports:
import 'dart:async';

// Flutter imports:
import 'package:flutter/foundation.dart';

// Package imports:
import 'package:cache_manager/cache_manager.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';
import 'package:path/path.dart' as p;

// Project imports:
import '../../../../../foundation/filesystem.dart';
import '../../../../../foundation/loggers.dart';
import '../../../../../foundation/platform.dart';
import '../../../../configs/config/providers.dart';
import '../../../../images/booru_image.dart';
import '../../../../content/content_media_failures.dart';
import '../../../engines/providers.dart';
import '../../../engines/types.dart';
import '../types/local_mp4_playback_compatibility.dart';
import '../types/video_player_state.dart';
import 'video_player_error_container.dart';

typedef PlayerDisposer = Future<void> Function(BooruPlayer player);
typedef PreparedVideoSourceLoader =
    Future<({VideoSource source, Future<void> Function()? release})> Function(
      CancelToken cancellation,
    );

Future<void> defaultPlayerDisposer(BooruPlayer player) async {
  try {
    await player.setVolume(0);
  } catch (_) {
    // The native player may already be invalid.
  }
  try {
    await player.pause();
  } catch (_) {
    // Still release the player if stopping it failed.
  }
  try {
    await player.dispose();
  } catch (_) {
    // Ignore errors during disposal.
  }
}

class BooruVideo extends ConsumerStatefulWidget {
  const BooruVideo({
    required this.url,
    required this.aspectRatio,
    super.key,
    this.cacheManager,
    this.onCurrentPositionChanged,
    this.onVideoPlayerCreated,
    this.onVideoPlayerDisposed,
    this.onFrameRendered,
    this.sound = true,
    this.speed = 1.0,
    this.thumbnailUrl,
    this.onOpenSettings,
    this.headers,
    this.heroTag,
    this.userAgent,
    this.videoPlayerEngine,
    this.logger,
    this.cacheDelay,
    this.fileSize,
    this.shouldInitialize = true,
    this.sourceLoader,
    this.errorBuilder,
    this.preservePositionOnSourceChange = false,
    @visibleForTesting this.playerDisposer,
    @visibleForTesting this.playerFactory,
  });

  final String url;
  final double? aspectRatio;
  final VideoCacheManager? cacheManager;
  final PositionCallback? onCurrentPositionChanged;
  final VideoPlayerCreatedCallback? onVideoPlayerCreated;
  final VideoPlayerDisposedCallback? onVideoPlayerDisposed;

  /// A frame from the current source has reached the visible media surface.
  final VoidCallback? onFrameRendered;
  final bool sound;
  final double speed;
  final String? thumbnailUrl;
  final int? fileSize;
  final VoidCallback? onOpenSettings;
  final Map<String, String>? headers;
  final String? heroTag;
  final String? userAgent;
  final VideoPlayerEngine? videoPlayerEngine;
  final Logger? logger;
  final CacheDelayCallback? cacheDelay;
  final bool shouldInitialize;
  final PreparedVideoSourceLoader? sourceLoader;
  final WidgetBuilder? errorBuilder;
  final bool preservePositionOnSourceChange;
  final PlayerDisposer? playerDisposer;
  final BooruPlayer Function(VideoPlayerEngine engine)? playerFactory;

  @override
  ConsumerState<BooruVideo> createState() => _BooruVideoState();
}

class _BooruVideoState extends ConsumerState<BooruVideo> {
  BooruPlayer? _player;
  VideoPlayerEngine? _playerEngine;
  String? _error;
  StreamSubscription<Duration>? _positionSubscription;
  StreamSubscription<Duration>? _durationSubscription;
  StreamSubscription<bool>? _bufferingSubscription;
  StreamSubscription<void>? _sourceFailureSubscription;
  var _isBuffering = false;
  var _isDisposing = false;
  var _isPreparingSource = false;
  var _isPreparingLocalSource = false;
  var _sourceNeedsInitialization = true;
  Timer? _cacheDelayTimer;
  String? _cachingUrl;
  Future<void> Function()? _releaseVideoSource;
  CancelToken? _sourceCancellation;
  var _sourceGeneration = 0;
  int? _reportedFrameGeneration;
  Future<void>? _playerTransition;

  VideoPlayerEngine get _resolvedEngine => VideoPlayerState.resolveVideoEngine(
    engine: widget.videoPlayerEngine,
    url: widget.url,
    isAndroid: ref.read(appPlatformProvider).isAndroid,
  );

  VideoPlayerState get _currentState => VideoPlayerState.fromPlayerState(
    player: widget.preservePositionOnSourceChange && _error != null
        ? null
        : _player,
    error: _error,
    thumbnailUrl: widget.thumbnailUrl,
    isBuffering: _isBuffering,
    aspectRatio: _metadataAspectRatio,
  );

  double? get _metadataAspectRatio {
    final ratio = widget.aspectRatio;
    return ratio != null && ratio.isFinite && ratio > 0 ? ratio : null;
  }

  void _log(
    void Function(String tag, String message)? logMethod,
    String message,
  ) => logMethod?.call('VideoPlayer', message);

  @override
  void initState() {
    super.initState();
    if (widget.shouldInitialize) {
      _initializePlayer();
    }
  }

  @override
  void didUpdateWidget(BooruVideo oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (widget.url != oldWidget.url ||
        !mapEquals(widget.headers, oldWidget.headers) ||
        widget.videoPlayerEngine != oldWidget.videoPlayerEngine) {
      _sourceNeedsInitialization = true;
      _log(
        widget.logger?.verbose,
        'Widget updated, reinitializing player. URL: ${widget.url}',
      );

      _cacheDelayTimer?.cancel();
      _cacheDelayTimer = null;
      _cachingUrl = null;

      // Reset disposing flag for new initialization
      _isDisposing = false;
      _error = null;

      if (widget.shouldInitialize) {
        _initializePlayer();
      } else {
        // A deferred replacement invalidates preparation for the previous URL
        // too. Retaining a ready player must not suppress a later source change.
        _sourceGeneration++;
        _sourceCancellation?.cancel('Inactive video source replaced');
        _isPreparingSource = false;
        _isPreparingLocalSource = false;
      }
    } else if (!widget.shouldInitialize && _isPreparingLocalSource) {
      _sourceCancellation?.cancel('Local video page became inactive');
      _isPreparingLocalSource = false;
      _isPreparingSource = false;
    } else if (widget.shouldInitialize != oldWidget.shouldInitialize &&
        widget.shouldInitialize &&
        (_sourceNeedsInitialization || _player == null) &&
        !_isPreparingSource) {
      _initializePlayer();
    } else {
      _log(
        widget.logger?.debug,
        'Widget updated, updating player settings only',
      );
      _updatePlayerSettings();
    }
  }

  void _updatePlayerSettings() {
    if (_player == null) {
      _log(
        widget.logger?.warn,
        'Cannot update player settings: player is null',
      );
      return;
    }

    _log(
      widget.logger?.debug,
      'Updating player settings - Volume: ${widget.sound ? 1.0 : 0.0}, Speed: ${widget.speed}',
    );
    if (_player case final player?) {
      player
        ..setVolume(widget.sound ? 1.0 : 0.0)
        ..setPlaybackSpeed(widget.speed);
    }
  }

  Future<void> _initializePlayer() async {
    if (!mounted || _isDisposing) return;
    final previousPosition = widget.preservePositionOnSourceChange
        ? _player?.position
        : null;
    final previousPlaying = widget.preservePositionOnSourceChange
        ? _player?.isPlaying
        : null;
    final generation = ++_sourceGeneration;
    _sourceCancellation?.cancel('Video source replaced');
    _sourceFailureSubscription?.cancel().ignore();
    _sourceFailureSubscription = null;
    final cancellation = _sourceCancellation = CancelToken();
    bool current() =>
        mounted &&
        !_isDisposing &&
        !cancellation.isCancelled &&
        generation == _sourceGeneration;

    setState(() {
      _isPreparingSource = true;
      _isPreparingLocalSource = false;
      _error = null;
    });
    Future<void> Function()? releasePrepared;
    BooruPlayer? pendingPlayer;
    Completer<void>? transition;

    try {
      final prepared = widget.sourceLoader == null
          ? await _createVideoSource()
          : await widget.sourceLoader!(cancellation);
      var source = prepared.source;
      releasePrepared = prepared.release;
      if (!current()) {
        return;
      }
      _isPreparingLocalSource = source is LocalFileVideoSource;
      if (_isPreparingLocalSource && !widget.shouldInitialize) {
        _isPreparingSource = false;
        return;
      }
      var engine = _resolvedEngine;
      var useLocalFallback = false;
      if (source case LocalFileVideoSource(:final file)
          when (widget.videoPlayerEngine ?? VideoPlayerEngine.auto) ==
                  VideoPlayerEngine.auto &&
              ref.read(appPlatformProvider).isAndroid &&
              p.extension(file.path).toLowerCase() == '.mp4') {
        final restartedTimeline = await ref.read(
          localMp4RestartedTimelineProvider,
        )(file);
        if (!current()) return;
        if (restartedTimeline != null) {
          useLocalFallback = true;
          engine = VideoPlayerEngine.mpv;
          _log(widget.logger?.debug, 'Using MPV for a restarted MP4 timeline');
          if (restartedTimeline.firstStreamLength case final length?) {
            source = LocalFileVideoSource(file, firstStreamLength: length);
          }
        }
      }
      if (_playerTransition case final previous?) {
        await previous;
        if (!current()) return;
      }
      final replacePlayer =
          _player != null && (_playerEngine != engine || useLocalFallback);
      if (source is LocalFileVideoSource || replacePlayer) {
        transition = Completer<void>();
        _playerTransition = transition.future;
      }
      final config = VideoConfig(
        headers: source is GuardedStreamingVideoSource
            ? const {}
            : widget.headers,
        localFallbackCancelled: useLocalFallback
            ? cancellation.whenCancel.then((_) {})
            : null,
      );
      if (source case GuardedStreamingVideoSource(:final failures)) {
        _sourceFailureSubscription = failures.listen((_) {
          if (!current()) return;
          cancellation.cancel('Guarded video failed');
          final failedPlayer = _player;
          _player = null;
          if (failedPlayer != null) {
            unawaited(_disposePlayerSafely(failedPlayer));
          }
          setState(() {
            _error = context.t.post.action.share_media_unavailable;
            _isPreparingSource = false;
          });
        });
      }
      if (_player case final previous? when replacePlayer) {
        final release = _releaseVideoSource;
        _player = null;
        _releaseVideoSource = null;
        setState(() => _isBuffering = false);
        await Future.wait<void>([
          _cancelPlayerSubscriptions(),
          _disposePlayerSafely(previous),
        ]);
        await release?.call();
        if (!current()) return;
      }
      final releasePrevious = _releaseVideoSource;

      // If we already have a player, try fast URL switching first
      if (_player != null && !_isDisposing) {
        _log(
          widget.logger?.debug,
          'Using fast URL switching',
        );

        try {
          if (_player case final player?) {
            final previouslyPlaying = previousPlaying ?? player.isPlaying;

            await player.switchUrl(
              source,
              config: config,
            );
            if (!current()) return;

            // Switching sources can replace the native controller, whose loop
            // setting defaults to false even when the previous source looped.
            await player.setLooping(true);
            if (!current()) return;

            if (previousPosition case final position?
                when position > Duration.zero && position < player.duration) {
              await player.seek(position);
              if (!current()) return;
            }

            if (previouslyPlaying) {
              await player.play();
              if (!current()) return;
            } else if (widget.preservePositionOnSourceChange &&
                player.isPlaying) {
              await player.pause();
              if (!current()) return;
            }
          } else {
            return;
          }

          _updatePlayerSettings();

          if (current()) {
            _releaseVideoSource = releasePrepared;
            releasePrepared = null;
            _isPreparingSource = false;
            _sourceNeedsInitialization = false;
            setState(() {});
            if (_player case final player?) {
              widget.onVideoPlayerCreated?.call(player);
            }
            await releasePrevious?.call();
          }

          _log(
            widget.logger?.verbose,
            'Fast URL switching successful for: ${widget.url}',
          );
          return;
        } catch (error) {
          if (!current()) return;
          _log(
            widget.logger?.warn,
            'Fast URL switching failed for ${widget.url}, falling back to full initialization. Error: $error',
          );
          // Fall through to full initialization
        }
      }

      // First initialization or no existing player, create new one
      final oldPlayer = _player;
      final player =
          widget.playerFactory?.call(engine) ??
          createBooruPlayer(
            engine: engine,
            platform: ref.read(appPlatformProvider),
            fileSystem: ref.read(appFileSystemProvider),
            userAgent: widget.userAgent,
          );
      pendingPlayer = player;

      if (!player.isPlatformSupported()) {
        return;
      }

      _log(
        widget.logger?.debug,
        'Initializing new player with URL: ${widget.url}',
      );

      await player.initialize(
        source,
        config: config,
      );
      if (!current()) return;

      _log(
        widget.logger?.debug,
        'Setting initial player configuration - Volume: ${widget.sound ? 1.0 : 0.0}, Speed: ${widget.speed}, Looping: true',
      );
      await player.setVolume(widget.sound ? 1.0 : 0.0);
      await player.setPlaybackSpeed(widget.speed);
      await player.setLooping(true);
      if (!current()) return;
      if (previousPosition case final position?
          when position > Duration.zero && position < player.duration) {
        await player.seek(position);
        if (!current()) return;
      }

      _log(
        widget.logger?.debug,
        'Setting up position stream listener',
      );
      void reportProgress(Duration position) {
        if (mounted && identical(_player, player)) {
          final seconds = position.inMilliseconds / 1000.0;
          final total = player.duration.inMilliseconds / 1000.0;
          widget.onCurrentPositionChanged?.call(seconds, total);
        }
      }

      _positionSubscription?.cancel().ignore();
      _durationSubscription?.cancel().ignore();
      _positionSubscription = player.positionStream.listen(reportProgress);
      _durationSubscription = useLocalFallback
          ? player.durationStream.listen((_) => reportProgress(player.position))
          : null;

      _log(
        widget.logger?.debug,
        'Setting up buffering stream listener',
      );
      _bufferingSubscription?.cancel().ignore();
      _bufferingSubscription = player.bufferingStream.listen((buffering) {
        if (mounted && identical(_player, player)) {
          setState(() {
            _isBuffering = buffering;
          });
        }
      });

      if (current()) {
        _log(
          widget.logger?.verbose,
          'Player successfully initialized for URL: ${widget.url}',
        );

        _player = player;
        _playerEngine = engine;
        pendingPlayer = null;
        _releaseVideoSource = releasePrepared;
        releasePrepared = null;
        _isPreparingSource = false;
        _sourceNeedsInitialization = false;
        setState(() {});
        widget.onVideoPlayerCreated?.call(player);
        if (widget.onVideoPlayerCreated == null && (previousPlaying ?? false)) {
          await player.play();
        }
        if (useLocalFallback) reportProgress(player.position);

        if (oldPlayer != null) {
          await _disposePlayerSafely(oldPlayer);
        }
        await releasePrevious?.call();

        if (current()) _scheduleDelayedCaching();
      }
    } catch (error) {
      _log(
        widget.logger?.error,
        'Failed to initialize player for URL: ${widget.url}. Error: $error',
      );
      if (current()) {
        setState(() {
          _error = error.toString();
          _isPreparingSource = false;
        });
      }
    } finally {
      try {
        if (pendingPlayer case final player?) {
          await _disposePlayerSafely(player);
        }
        await releasePrepared?.call();
      } finally {
        if (current()) _isPreparingLocalSource = false;
        if (transition != null) {
          _playerTransition = null;
          transition.complete();
        }
      }
    }
  }

  Future<void> _cancelPlayerSubscriptions() {
    final position = _positionSubscription?.cancel();
    final duration = _durationSubscription?.cancel();
    final buffering = _bufferingSubscription?.cancel();
    _positionSubscription = null;
    _durationSubscription = null;
    _bufferingSubscription = null;
    return Future.wait<void>([?position, ?duration, ?buffering]);
  }

  Future<void> _disposePlayer() async {
    if (_isDisposing) return;
    _isDisposing = true;

    _log(
      widget.logger?.debug,
      'Disposing player for URL: ${widget.url}',
    );

    _cacheDelayTimer?.cancel();
    _cacheDelayTimer = null;

    // Capture ownership before yielding. Stream cancellation must not postpone
    // muting the native player or releasing its local-file lease.
    final playerSubscriptions = _cancelPlayerSubscriptions();
    final failureCancellation = _sourceFailureSubscription?.cancel();
    _sourceFailureSubscription = null;
    final player = _player;
    final release = _releaseVideoSource;
    _player = null;
    _releaseVideoSource = null;

    // Immediately mute and stop the player before disposal
    if (player != null) {
      await defaultPlayerDisposer(player);
    }

    await release?.call();
    await playerSubscriptions;
    await failureCancellation;
    _error = null;
    _isBuffering = false;
  }

  Future<void> _disposePlayerSafely(BooruPlayer player) async {
    _log(
      widget.logger?.debug,
      'Safely disposing background player',
    );

    final disposer = widget.playerDisposer ?? defaultPlayerDisposer;
    await disposer(player);
  }

  @override
  void dispose() {
    _sourceGeneration++;
    _sourceCancellation?.cancel('Video route disposed');
    _log(
      widget.logger?.debug,
      'Disposing BooruVideo widget',
    );
    widget.onVideoPlayerDisposed?.call();
    _disposePlayer();
    super.dispose();
  }

  /// Creates a VideoSource, preferring a valid cached file
  Future<({VideoSource source, Future<void> Function()? release})>
  _createVideoSource() async {
    final cacheManager = widget.cacheManager;
    if (cacheManager == null) {
      return (source: StreamingVideoSource(widget.url), release: null);
    }

    final lease = await cacheManager.acquireVideo(
      widget.url,
      maxAge: const Duration(days: 7),
    );

    return switch (lease) {
      null => (source: StreamingVideoSource(widget.url), release: null),
      final lease => (
        source: CachedVideoSource(
          filePath: lease.path,
          originalUrl: widget.url,
        ),
        release: lease.release,
      ),
    };
  }

  void _scheduleDelayedCaching() {
    if (widget.sourceLoader != null) return;
    final cacheManager = widget.cacheManager;
    if (cacheManager == null || _cachingUrl == widget.url) return;

    _cacheDelayTimer?.cancel();
    _cachingUrl = widget.url;

    final cacheDelay =
        widget.cacheDelay?.call(widget.url, _currentState) ??
        const Duration(seconds: 3);
    _log(
      widget.logger?.debug,
      'Scheduling delayed caching for ${widget.url} after ${cacheDelay.inSeconds}s of playback',
    );

    _cacheDelayTimer = Timer(cacheDelay, () {
      if (!mounted || _isDisposing || _cachingUrl != widget.url) return;

      _log(
        widget.logger?.debug,
        'Starting background cache for ${widget.url}',
      );

      unawaited(
        cacheManager
            .cacheVideo(
              widget.url,
              headers: widget.headers,
              fileSize: widget.fileSize,
            )
            .catchError(
              (e) {
                _log(
                  widget.logger?.warn,
                  'Background caching failed for ${widget.url}: $e',
                );
                return null;
              },
            ),
      );
    });
  }

  double? _readyPosterAspectRatio(BooruPlayer player, double videoAspectRatio) {
    if (_metadataAspectRatio case final ratio?) return ratio;
    if (_isPreparingSource || _sourceNeedsInitialization) return null;

    // Some engines return a default ratio when dimensions are unknown.
    // Use the viewport for the poster until the current source has dimensions.
    final width = player.width;
    final height = player.height;
    return width != null && height != null && width > 0 && height > 0
        ? videoAspectRatio
        : null;
  }

  Widget _buildMedia({
    required BooruPlayer? player,
    required String? thumbnailUrl,
    required double? posterAspectRatio,
    double? videoAspectRatio,
    bool isBuffering = false,
  }) {
    final media = NullableAspectRatio(
      aspectRatio: thumbnailUrl == null ? videoAspectRatio : posterAspectRatio,
      child: KurumiHero(
        tag: widget.heroTag,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (player != null && videoAspectRatio != null)
              Center(
                child: AspectRatio(
                  aspectRatio: videoAspectRatio,
                  child: player.buildPlayerWidget(context),
                ),
              ),
            if (thumbnailUrl case final url?)
              ValueListenableBuilder(
                valueListenable:
                    player?.firstFrameRendered ??
                    const AlwaysStoppedAnimation(false),
                builder: (_, rendered, child) => IgnorePointer(
                  child: Opacity(
                    opacity: rendered && !_isPreparingSource && !isBuffering
                        ? 0
                        : 1,
                    child: child,
                  ),
                ),
                child: Consumer(
                  builder: (_, ref, _) => BooruImage(
                    config: ref.watchConfigAuth,
                    borderRadius: BorderRadius.zero,
                    fit: BoxFit.contain,
                    aspectRatio: posterAspectRatio,
                    imageUrl: url,
                  ),
                ),
              ),
            if (isBuffering) const _BufferingOverlay(),
          ],
        ),
      ),
    );
    if (player == null || widget.onFrameRendered == null) return media;
    return ValueListenableBuilder<bool>(
      valueListenable: player.firstFrameRendered,
      child: media,
      builder: (_, rendered, child) {
        final generation = _sourceGeneration;
        if (rendered && _reportedFrameGeneration != generation) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted ||
                generation != _sourceGeneration ||
                !identical(player, _player) ||
                !player.firstFrameRendered.value ||
                !widget.shouldInitialize ||
                _isPreparingSource ||
                _error != null ||
                _reportedFrameGeneration == generation) {
              return;
            }
            _reportedFrameGeneration = generation;
            widget.onFrameRendered?.call();
          });
        }
        return child!;
      },
    );
  }

  Widget _buildReadyMedia(VideoPlayerReady ready) {
    final player = ready.player;
    Widget media(double ratio, {double? nativeRatio}) => _buildMedia(
      player: player,
      thumbnailUrl: ready.thumbnailUrl,
      posterAspectRatio: nativeRatio ?? _readyPosterAspectRatio(player, ratio),
      videoAspectRatio: ratio,
      isBuffering: ready.isBuffering,
    );
    if (!widget.preservePositionOnSourceChange) {
      return media(ready.aspectRatio);
    }
    // Fit both surfaces to the decoded frame as soon as its size is known.
    // The thumbnail can have different dimensions from the video.
    return ValueListenableBuilder<bool>(
      valueListenable: player.firstFrameRendered,
      builder: (_, rendered, _) {
        final ratio = player.aspectRatio;
        final nativeSizeKnown =
            rendered &&
            !_isPreparingSource &&
            !_sourceNeedsInitialization &&
            (player.width ?? 0) > 0 &&
            (player.height ?? 0) > 0 &&
            ratio.isFinite &&
            ratio > 0;
        return nativeSizeKnown
            ? media(ratio, nativeRatio: ratio)
            : media(ready.aspectRatio);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return ContentMediaOutcome(
      video: true,
      failed: switch (_currentState) {
        VideoPlayerError() || VideoPlayerUnsupported() => true,
        VideoPlayerReady() => false,
        _ => null,
      },
      child: Center(
        child: switch (_currentState) {
          final VideoPlayerReady ready => _buildReadyMedia(ready),
          VideoPlayerUnsupported() => VideoPlayerErrorContainer(
            title: context.t.video_player.engine_not_supported,
            subtitle: context.t.video_player.change_video_player_engine_request,
            onOpenSettings: widget.onOpenSettings,
          ),
          VideoPlayerError(:final error) =>
            widget.errorBuilder?.call(context) ??
                VideoPlayerErrorContainer(
                  title: error,
                  subtitle:
                      context.t.video_player.change_video_player_engine_suggest,
                  onOpenSettings: widget.onOpenSettings,
                ),
          VideoPlayerLoadingWithThumbnail(
            :final thumbnailUrl,
            :final aspectRatio,
          ) =>
            _buildMedia(
              player: null,
              thumbnailUrl: thumbnailUrl,
              posterAspectRatio: aspectRatio,
            ),
          VideoPlayerLoading() => const KurumiHero(
            tag: null,
            child: SizedBox(
              height: 24,
              width: 24,
              child: CircularProgressIndicator(),
            ),
          ),
        },
      ),
    );
  }
}

class _BufferingOverlay extends StatelessWidget {
  const _BufferingOverlay();

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: Colors.black.withValues(alpha: 0.3),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(
              color: Colors.white,
            ),
            const SizedBox(height: 8),
            Text(
              context.t.video_player.buffering,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 14,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
