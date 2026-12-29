import '../../../core/blacklists/viewer_rules.dart';

import 'package:booru_clients/rule34video.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../core/configs/config/providers.dart';
import '../../../core/content/content_media_failures.dart';
import '../../../core/content/media_access_placeholder.dart';
import '../../../core/posts/post/types.dart';
import '../../../core/settings/providers.dart';
import '../../../core/settings/routes.dart';
import '../../../core/videos/cache/prepare_bound_video.dart';
import '../../../core/videos/engines/types.dart';
import '../../../core/videos/player/providers.dart';
import '../../../core/videos/player/widgets.dart';
import '../../../foundation/url_launcher.dart';
import '../client_provider.dart';
import 'providers.dart';

/// Keeps the selected post's presentation available while the page is alive,
/// including when its media or full details are temporarily unmounted.
class Rule34VideoRetainedDetails extends ConsumerWidget {
  const Rule34VideoRetainedDetails({
    required this.post,
    required this.child,
    super.key,
  });

  final Post post;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final request = watchRule34VideoViewerRequest(ref, post, ref.watchConfig);
    return request == null
        ? child
        : _RetainVideoDetails(
            key: ValueKey(request),
            request: request,
            child: child,
          );
  }
}

class _RetainVideoDetails extends ConsumerStatefulWidget {
  const _RetainVideoDetails({
    required this.request,
    required this.child,
    super.key,
  });

  final Rule34VideoViewerRequest request;
  final Widget child;

  @override
  ConsumerState<_RetainVideoDetails> createState() =>
      _RetainVideoDetailsState();
}

class _RetainVideoDetailsState extends ConsumerState<_RetainVideoDetails> {
  late final Rule34VideoViewerController _controller;

  @override
  void initState() {
    super.initState();
    final notifier = rule34VideoViewerProvider(widget.request).notifier;
    _controller = ref.listenManual(notifier, (_, _) {}).read();
  }

  @override
  void dispose() {
    _controller.detach();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class Rule34VideoMedia extends ConsumerStatefulWidget {
  const Rule34VideoMedia({
    required this.request,
    required this.post,
    required this.poster,
    required this.canStart,
    required this.canRetain,
    this.canPrepare = false,
    this.covered = false,
    this.onAspectRatio,
    required this.aspectRatio,
    required this.heroTag,
    required this.onPosition,
    required this.onPlayerCreated,
    required this.onPlayerDisposed,
    required this.onFrameRendered,
    required this.play,
    super.key,
  });

  final Rule34VideoViewerRequest request;
  final Post post;
  final Widget poster;
  final bool canStart;
  final bool canRetain;
  final bool canPrepare;
  final bool covered;
  final ValueChanged<double>? onAspectRatio;
  final double? aspectRatio;
  final String heroTag;
  final PositionCallback onPosition;
  final VideoPlayerCreatedCallback onPlayerCreated;
  final VoidCallback onPlayerDisposed;
  final VoidCallback onFrameRendered;
  final VoidCallback play;

  @override
  ConsumerState<Rule34VideoMedia> createState() => _Rule34VideoMediaState();
}

class _Rule34VideoMediaState extends ConsumerState<Rule34VideoMedia>
    with WidgetsBindingObserver {
  ({Rule34VideoViewerController controller, Object owner})? _session;
  var _scheduled = false;
  var _playOnReady = false;
  BooruPlayer? _player;
  double? _lastRatio;

  bool get _foreground =>
      WidgetsBinding.instance.lifecycleState == null ||
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _updateSession();
  }

  @override
  void didUpdateWidget(covariant Rule34VideoMedia oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.request != oldWidget.request) {
      _release();
      _lastRatio = null;
    }
    _updateSession();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_foreground) {
      ref
          .read(rule34VideoViewerProvider(widget.request).notifier)
          .forgetPreparation();
    }
    _updateSession();
    setState(() {});
  }

  void _updateSession() {
    if ((!widget.canRetain && !widget.canPrepare) || !_foreground) {
      _release(covered: widget.covered && _foreground);
      return;
    }
    if (_scheduled || (!widget.canStart && !widget.canPrepare)) return;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (!mounted ||
          !_foreground ||
          (!widget.canStart && !widget.canPrepare)) {
        return;
      }
      final controller = ref.read(
        rule34VideoViewerProvider(widget.request).notifier,
      );
      final session = _session;
      if (session != null &&
          identical(session.controller, controller) &&
          controller.owns(session.owner)) {
        controller.activate(session.owner, playback: widget.canStart);
      } else {
        final owner = Object();
        _session = (controller: controller, owner: owner);
        controller.activate(owner, playback: widget.canStart);
      }
    });
  }

  void _reportRatio(double? ratio) {
    if (ratio == null || !ratio.isFinite || ratio <= 0 || _lastRatio == ratio) {
      return;
    }
    _lastRatio = ratio;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _lastRatio == ratio) widget.onAspectRatio?.call(ratio);
    });
  }

  void _release({bool covered = false}) {
    final session = _session;
    _session = null;
    _playOnReady = false;
    _player = null;
    session?.controller.release(session.owner, covered: covered);
  }

  @override
  void deactivate() {
    // A Navigator overlay can reparent this element before isCurrent changes.
    // Revoke the stream now, keeping only the live controller's fresh source.
    _release(covered: _foreground && widget.canStart);
    super.deactivate();
  }

  @override
  void activate() {
    super.activate();
    _updateSession();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _release();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(rule34VideoViewerProvider(widget.request));
    if (_session case final session?
        when !session.controller.owns(session.owner)) {
      _updateSession();
    }
    if (_player == null) _reportRatio(_aspectRatio(state.presentation));
    if (state.failure == Rule34VideoViewerFailure.contentBlocked) {
      final access = widget.request.access;
      final post = state.hiddenPost;
      if (access != null && post != null) {
        return ViewerBlacklist(
          access: access,
          posts: [post],
          selected: post,
          hidden: true,
        );
      }
      return MediaAccessPlaceholder(blacklisted: state.blacklisted);
    }
    final session = _session;
    if (!widget.canRetain ||
        !_foreground ||
        session == null ||
        !session.controller.owns(session.owner)) {
      return _buildPoster(state.presentation);
    }

    void retry() {
      _playOnReady = true;
      session.controller.retry(session.owner);
    }

    Widget failure(Rule34VideoViewerFailure failure) => _VideoFailure(
      request: widget.request,
      failure: failure,
      retry: retry,
    );

    if (state.failure case final error?) return failure(error);
    if (state.detail != null && state.variant == null) {
      return failure(Rule34VideoViewerFailure.unavailable);
    }

    final variant = state.variant;
    if (variant == null) {
      return Stack(
        fit: StackFit.expand,
        children: [
          _buildPoster(state.presentation),
          if (state.loading) const Center(child: CircularProgressIndicator()),
        ],
      );
    }

    final transport = ref.watch(
      rule34VideoMediaDioProvider(widget.request.auth),
    );
    final settings = ref.watch(imageViewerSettingsProvider);
    return BooruVideo(
      url: '${widget.request.id}/${state.qualityIndex}.mp4',
      heroTag: widget.heroTag,
      aspectRatio: _aspectRatio(state.presentation),
      thumbnailUrl: widget.post.videoThumbnailUrl.isEmpty
          ? state.presentation?.item.thumbnail?.toString()
          : widget.post.videoThumbnailUrl,
      sound: ref.watch(globalSoundStateProvider),
      speed: ref.watch(
        playbackSpeedProvider(playbackSpeedKeyForPost(widget.post)),
      ),
      videoPlayerEngine: settings.videoPlayerEngine,
      preservePositionOnSourceChange: true,
      sourceLoader: (cancellation) => prepareBoundVideo(
        url: variant.url.toString(),
        namespace: 'rule34video',
        transport: transport,
        headers: const {},
        isCurrent: () =>
            mounted &&
            identical(_session, session) &&
            session.controller.ownsPlayback(session.owner),
        cancellation: cancellation,
        fileSize: null,
      ),
      onCurrentPositionChanged: widget.onPosition,
      onVideoPlayerCreated: (player) {
        _player = player;
        widget.onPlayerCreated(player);
        if (_playOnReady) {
          _playOnReady = false;
          widget.play();
        }
      },
      onVideoPlayerDisposed: () {
        _player = null;
        widget.onPlayerDisposed();
      },
      onFrameRendered: () {
        _reportRatio(_player?.aspectRatio);
        widget.onFrameRendered();
      },
      errorBuilder: (_) {
        session.controller.playbackFailed(session.owner, state.revision);
        return failure(Rule34VideoViewerFailure.unavailable);
      },
      onOpenSettings: () => openImageViewerSettingsPage(ref),
    );
  }

  double? _aspectRatio(Rule34VideoViewerPresentation? presentation) =>
      presentation?.metadata.aspectRatio ?? widget.aspectRatio;

  Widget _buildPoster(Rule34VideoViewerPresentation? presentation) {
    final aspectRatio = _aspectRatio(presentation);
    return Center(
      child: aspectRatio == null
          ? widget.poster
          : AspectRatio(aspectRatio: aspectRatio, child: widget.poster),
    );
  }
}

class _VideoFailure extends ConsumerWidget {
  const _VideoFailure({
    required this.request,
    required this.failure,
    required this.retry,
  });

  final Rule34VideoViewerRequest request;
  final Rule34VideoViewerFailure failure;
  final VoidCallback retry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Kurumi.themeOf(context);
    final message = switch (failure) {
      Rule34VideoViewerFailure.contentBlocked ||
      Rule34VideoViewerFailure.accessDenied =>
        context.t.search.errors.access_denied,
      Rule34VideoViewerFailure.rateLimited =>
        context.t.search.errors.rate_limited,
      Rule34VideoViewerFailure.unavailable =>
        context.t.post.action.share_media_unavailable,
    };
    return ContentMediaOutcome(
      failed: true,
      video: true,
      child: ColoredBox(
        color: theme.colorScheme.surface,
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(message, textAlign: TextAlign.center),
                const SizedBox(height: 8),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 8,
                  children: [
                    FilledButton(
                      onPressed: retry,
                      child: Text(context.t.post.action.retry),
                    ),
                    TextButton(
                      onPressed: () => launchExternalUrl(
                        rule34VideoSite.resolve(request.path),
                        launcher: ref.read(externalUrlLauncherProvider),
                      ),
                      child: Text(context.t.post.action.view_in_browser),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class Rule34VideoQualitySelector extends ConsumerWidget {
  const Rule34VideoQualitySelector({
    required this.post,
    this.onPushPage,
    this.onPopPage,
    super.key,
  });

  final Post post;
  final void Function(Widget page)? onPushPage;
  final VoidCallback? onPopPage;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final request = watchRule34VideoViewerRequest(ref, post, ref.watchConfig);
    if (request == null) return const SizedBox.shrink();
    final provider = rule34VideoViewerProvider(request);
    final state = ref.watch(provider);
    final variants = state.detail?.playback;
    final selected = state.qualityIndex;
    if (variants == null || variants.length < 2 || selected == null) {
      return const SizedBox.shrink();
    }

    final title = context.t.video_player.video_quality;
    final labels = variants.map((variant) => variant.label).toList();
    final revision = state.revision;
    final controller = ref.read(provider.notifier);
    void select(int index) {
      controller.selectQuality(index, revision: revision);
    }

    if (onPushPage case final push?) {
      return DesktopVideoOptionTile(
        icon: Symbols.video_settings,
        title: title,
        value: labels[selected],
        onTap: () => push(
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DesktopVideoOptionTile(
                icon: Symbols.arrow_back,
                title: title,
                onTap: onPopPage ?? () {},
              ),
              const Divider(height: 1),
              for (final (index, label) in labels.indexed)
                KurumiDesktopSelectionTile(
                  title: label,
                  isSelected: selected == index,
                  onTap: () {
                    select(index);
                    onPopPage?.call();
                  },
                ),
            ],
          ),
        ),
      );
    }

    return MobileConfigTile(
      title: title,
      value: labels[selected],
      onTap: () {
        final navigator = Navigator.of(context);
        navigator.pop();
        Kurumi.showModalBottomSheet<void>(
          context: context,
          isScrollControlled: true,
          useSafeArea: true,
          builder: (context) => SafeArea(
            top: false,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final (index, label) in labels.indexed)
                    ListTile(
                      title: Text(label),
                      selected: selected == index,
                      trailing: selected == index
                          ? const Icon(Icons.check)
                          : null,
                      onTap: () {
                        select(index);
                        Navigator.of(context).pop();
                      },
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
