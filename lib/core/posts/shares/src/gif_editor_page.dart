import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

import '../../../../foundation/platform.dart';
import '../../../images/private_image_provider.dart';
import '../../../local_media/local_media_library.dart';
import '../../../local_media/local_media_models.dart';
import '../../../local_media/local_media_providers.dart';
import '../../../local_media/open_local_media_item.dart';
import '../../image_text_editor/caption_editor_page.dart';
import '../../image_text_editor/caption_source.dart';
import '../../image_text_editor/remix_feedback.dart';
import '../../image_text_editor/remix_gif.dart';
import 'gif_conversion_service.dart';
import 'gif_background_execution.dart';
import 'gif_editor_controller.dart';
import 'gif_editor_selection.dart';
import 'gif_error_message.dart';
import 'gif_export_contract.dart';
import 'gif_ffmpeg_runner.dart';
import 'gif_loop_video_preview.dart';
import 'gif_preview_frame.dart';
import 'gif_trim_editor.dart';
import 'gif_trim_navigation.dart';
import 'gif_save_service.dart';
import 'share_action_adapter.dart';
import 'share_media_preparation.dart';

String _seconds(Duration value) =>
    (value.inMicroseconds / 1000000).toStringAsFixed(1);
String _fps(double value) => value == value.roundToDouble()
    ? value.toInt().toString()
    : value.toStringAsFixed(2);

class GifEditorPage extends ConsumerStatefulWidget {
  const GifEditorPage({
    required this.source,
    required this.service,
    required this.fileName,
    required this.share,
    this.canExport,
    this.origin,
    this.preferRemix = false,
    this.onResultChanged,
    this.canAdjust = true,
    this.backLabel,
    super.key,
  });
  final GifPreparedSource source;
  final GifConversionService service;
  final String fileName;
  final GifVideoOrigin? origin;
  final bool preferRemix;
  final ValueChanged<bool>? onResultChanged;
  final bool canAdjust;
  final bool Function()? canExport;
  final String? backLabel;
  final Future<ShareActionOutcome> Function(ShareMediaLease) share;

  @override
  ConsumerState<GifEditorPage> createState() => _GifEditorPageState();
}

class _GifEditorPageState extends ConsumerState<GifEditorPage>
    with WidgetsBindingObserver {
  late final _controller = GifEditorController(
    source: widget.source,
    service: widget.service,
    onResultChanged: widget.onResultChanged,
    loopRefiner: ref.read(gifLoopRefinerProvider),
    background: GifBackgroundExecution(
      title: context.t.post.gif_editor.encoding,
      cancelLabel: MaterialLocalizations.of(context).cancelButtonLabel,
    ),
  );
  var _handoff = false;
  var _showHandoff = false;
  double? _handoffProgress;
  ({ShareMediaLease output, LocalMediaItem item})? _savedLocal;
  var _trimming = false;
  MaterialPageRoute<(Duration, Duration)>? _trimRoute;
  var _previewPlaying = true;
  var _previewUnavailable = false;
  late final _trimNavigation = GifTrimNavigation(
    _controller.selection.sourceDuration,
  );
  final _position = ValueNotifier(Duration.zero);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // The foreground service keeps conversion running through overlays,
    // backgrounding, and screen-off. Engine removal still cancels ownership.
    if (state == AppLifecycleState.detached) {
      _controller.cancel();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (_trimRoute case final route?) {
      final navigation = _trimNavigation;
      unawaited(route.completed.then((_) => navigation.dispose()));
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final navigator = route.navigator;
        if (route.isActive && (navigator?.mounted ?? false)) {
          navigator!.removeRoute(route);
        }
      });
    } else {
      _trimNavigation.dispose();
    }
    if (_controller.result case final output?) {
      unawaited(FileImage(File(output.path)).evict());
    }
    _controller.dispose();
    _position.dispose();
    super.dispose();
  }

  Future<void> _adjust() async {
    if (!widget.canAdjust) return;
    _savedLocal = null;
    if (_controller.result case final output?) {
      await FileImage(File(output.path)).evict();
    }
    if (!mounted || !widget.canAdjust) return;
    await _controller.adjust();
    if (mounted) {
      _trimNavigation.focus(
        _controller.selection.start,
        _controller.selection.end,
      );
    }
  }

  Future<void> _trim() async {
    if (_trimming || _controller.phase != GifEditorPhase.editing) return;
    setState(() => _trimming = true);
    final source = widget.source;
    source.lease.retain();
    final route = _trimRoute = MaterialPageRoute<(Duration, Duration)>(
      fullscreenDialog: true,
      builder: (_) => GifTrimEditor(
        source: source,
        service: widget.service,
        selection: _controller.selection,
        navigation: _trimNavigation,
        refiner: _controller.loopRefiner,
      ),
    );
    try {
      final result = await Navigator.of(context).push(route);
      if (mounted && result != null) {
        _controller.update(
          _controller.selection.copyWith(start: result.$1, end: result.$2),
        );
      }
    } finally {
      await route.completed;
      _trimRoute = null;
      await source.lease.release();
      if (mounted) {
        setState(() {
          _trimming = false;
          _previewUnavailable = false;
        });
      }
    }
  }

  GifHandoffLimit? _limit(GifOutputLease output) => GifHandoffLimit.check(
    byteSize: _controller.resultBytes!,
    width: output.width,
    height: output.height,
    frameCount: output.frames,
  );

  Future<void> _useGif({required bool remix}) async {
    final output = _controller.result;
    final origin = widget.origin;
    if (output == null || origin == null || _handoff) return;
    final limit = _limit(output);
    if (limit != null && (remix || !limit.allowsImport)) return;
    final route = ModalRoute.of(context);
    bool current() =>
        mounted &&
        (route?.isActive ?? false) &&
        identical(output, _controller.result) &&
        (widget.canExport?.call() ?? true);
    if (!current()) return;
    output.retain();
    setState(() {
      _showHandoff = !remix;
      _handoffProgress = null;
      _handoff = true;
    });
    try {
      final digest = output.validatedSha256;
      if (digest == null) throw const LocalMediaUnsupported();
      final source = ConvertedGifSource(
        origin,
        output.path,
        current,
        digest,
      );
      if (remix) {
        await openCaptionEditor(ref, source);
        return;
      }
      final cancellation = LocalMediaCancellation(canContinue: current);
      final library = await ref.read(localMediaLibraryProvider.future);
      cancellation.check();
      if (library == null) throw const LocalMediaUnsupported();
      final bytes = await readCaptionBytes(
        File(output.path).openRead(),
        cancellation,
      );
      final verifiedReference = await source.verify(bytes);
      cancellation.check();
      // SHA binds this copy to the fully decoded converter output. Import
      // needs the verified probe, not the editor's frame working budget.
      final item = await saveCaptionCopy(
        library: library,
        source: source,
        sourceMd5: origin.local?.item.md5,
        encoded: bytes,
        outputFormat: LocalMediaFormat.gif,
        probe: (
          width: output.width,
          height: output.height,
          durationMs: output.durationMs,
        ),
        cancellation: cancellation,
        verifiedReference: verifiedReference,
        onProgress: (fraction) {
          if (current()) setState(() => _handoffProgress = fraction);
        },
      );
      if (mounted && current()) {
        setState(() => _savedLocal = (output: output, item: item));
        if (!cancellation.isCancelled) {
          Kurumi.showSuccessToast(context, context.t.image_text_editor.saved);
        }
      }
    } on LocalMediaCancelled {
      // The owner went away or lost permission during import.
    } catch (_) {
      if (mounted && current()) {
        Kurumi.showErrorToast(context, context.t.local_media.operation_failed);
      }
    } finally {
      await output.release();
      if (mounted) setState(() => _handoff = false);
    }
  }

  LocalMediaItem? get _savedItem {
    final saved = _savedLocal;
    return identical(saved?.output, _controller.result) ? saved?.item : null;
  }

  Future<void> _openLocal(LocalMediaItem item) async {
    if (!mounted || _handoff || widget.canExport?.call() == false) return;
    final route = ModalRoute.of(context);
    final library = _revalidateSavedItem(item);
    if (library == null) return;
    setState(() {
      _showHandoff = false;
      _handoff = true;
    });
    try {
      await openLocalMediaItem(
        context,
        library,
        item,
        isCurrent: () =>
            mounted &&
            (route?.isCurrent ?? false) &&
            identical(_savedItem, item) &&
            (widget.canExport?.call() ?? true),
      );
      // The viewer may have deleted the saved copy before popping.
      if (mounted) _revalidateSavedItem(item);
    } finally {
      if (mounted) setState(() => _handoff = false);
    }
  }

  LocalMediaLibrary? _revalidateSavedItem(LocalMediaItem item) {
    if (!identical(_savedItem, item)) return null;
    final library = ref.read(localMediaLibraryProvider).asData?.value;
    if (library == null) return null;
    try {
      final current = library.find(item.reference);
      if (current != null &&
          current.reference == item.reference &&
          current.id == item.id &&
          current.libraryGeneration == item.libraryGeneration) {
        return library;
      }
    } on Exception {
      // An unavailable library is not evidence that the copy was removed.
      return null;
    }
    setState(() => _savedLocal = null);
    return null;
  }

  Future<void> _export({required bool save}) async {
    final output = _controller.result;
    if (output == null || _handoff || widget.canExport?.call() == false) return;
    final route = ModalRoute.of(context);
    bool current() =>
        mounted &&
        (route?.isActive ?? false) &&
        identical(output, _controller.result) &&
        (widget.canExport?.call() ?? true);
    output.retain();
    setState(() {
      _showHandoff = true;
      _handoffProgress = null;
      _handoff = true;
    });
    try {
      String? message;
      if (save) {
        final saved = await ref
            .read(gifSaveServiceProvider)
            .save(
              output.path,
              widget.fileName,
              canSave: current,
              onProgress: (value) {
                if (current()) setState(() => _handoffProgress = value);
              },
            );
        if (mounted && current() && saved) {
          message = context.t.post.gif_editor.saved;
        }
      } else {
        final outcome = await widget.share(output);
        if (mounted && outcome == ShareActionOutcome.unavailable) {
          message = context.t.post.action.share_unsupported_format;
        }
        if (mounted && outcome == ShareActionOutcome.unsupported) {
          message = context.t.post.action.share_storage_error;
        }
      }
      if (mounted && current() && message != null) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(message)));
      }
    } catch (_) {
      if (mounted && current()) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              save
                  ? context.t.post.gif_editor.save_error
                  : context.t.post.action.share_storage_error,
            ),
          ),
        );
      }
    } finally {
      await output.release();
      if (mounted) setState(() => _handoff = false);
    }
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _controller,
    builder: (context, _) => _feedback(),
  );

  Widget _feedback() => RemixFeedback(
    busy:
        _controller.phase == GifEditorPhase.converting ||
        (_handoff && _showHandoff),
    builder: (context, showProgress) {
      final converting = _controller.phase == GifEditorPhase.converting;
      final phase = converting && !showProgress
          ? GifEditorPhase.editing
          : _controller.phase;
      final t = context.t.post.gif_editor;
      final output = _controller.result;
      final compactFallback = _previewUnavailable && output == null;
      final offerLocal =
          isAndroid() &&
          output?.validatedSha256 != null &&
          widget.origin != null &&
          (widget.origin!.local != null ||
              ref.watch(localMediaAvailableProvider));
      final limit = offerLocal ? _limit(output!) : null;
      final localSave = offerLocal && (limit?.allowsImport ?? true);
      final savedItem = _savedItem;
      final remix = offerLocal && limit == null
          ? FilledButton.icon(
              key: const ValueKey('gif-remix'),
              icon: const Icon(Icons.auto_fix_high, size: 18),
              onPressed: _handoff ? null : () => _useGif(remix: true),
              label: Text(
                context.t.post.action.remix,
                textAlign: TextAlign.center,
              ),
              style: widget.preferRemix
                  ? null
                  : FilledButton.styleFrom(
                      backgroundColor: Theme.of(context)
                          .colorScheme
                          .secondaryContainer,
                      foregroundColor: Theme.of(context)
                          .colorScheme
                          .onSecondaryContainer,
                    ),
            )
          : null;
      final compactResult =
          offerLocal &&
          _controller.phase == GifEditorPhase.preview &&
          MediaQuery.sizeOf(context).width <
              MediaQuery.textScalerOf(context).scale(240);
      final selected = _controller.selection;
      final (width, height) = selected.dimensions;
      final editing = _controller.phase == GifEditorPhase.editing;
      final estimatedBytes = selected.estimatedBytes;
      final largeEstimate = estimatedBytes > 20 * 1000 * 1000;
      return Scaffold(
        appBar: KurumiAppBar(
          title: Text(context.t.post.action.create_gif),
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(4),
            child: SizedBox(
              height: 4,
              child: showProgress && _handoff
                  ? LinearProgressIndicator(value: _handoffProgress)
                  : null,
            ),
          ),
          actions: [
            if (phase == GifEditorPhase.editing)
              IconButton(
                tooltip: t.reset,
                icon: const Icon(Icons.restart_alt),
                onPressed: !editing
                    ? null
                    : () => _controller.update(
                        GifEditorSelection.initial(
                          widget.source.metadata,
                          widget.source.lease.mimeType,
                        ),
                      ),
              ),
          ],
        ),
        body: SliderTheme(
          data: SliderTheme.of(context).copyWith(
            trackHeight: 4,
            tickMarkShape: const _GifSliderStepShape(),
            activeTickMarkColor: Theme.of(
              context,
            ).colorScheme.onPrimary.withValues(alpha: .35),
            inactiveTickMarkColor: Theme.of(
              context,
            ).colorScheme.onSurface.withValues(alpha: .25),
          ),
          child: SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) => Column(
                children: [
                  Padding(
                    key: const ValueKey('gif-preview'),
                    padding: compactFallback
                        ? EdgeInsets.zero
                        : const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 8,
                          ),
                    // Keep the player mounted across result/adjust transitions.
                    child: Align(
                      heightFactor: compactFallback ? 0 : 1,
                      child: GifPreviewFrame(
                        aspectRatio: selected.displayAspectRatio,
                        maxHeight:
                            (constraints.maxHeight *
                                    (compactResult ? .21 : .35))
                                .clamp(80, 220),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            if (!_trimming)
                              Offstage(
                                offstage:
                                    _controller.phase == GifEditorPhase.preview,
                                child: GifLoopVideoPreview(
                                  key: ObjectKey(widget.source),
                                  source: widget.source,
                                  position: _position,
                                  selection: selected,
                                  enabled: editing,
                                  autoplay: _previewPlaying,
                                  onUnavailable: () => setState(
                                    () => _previewUnavailable = true,
                                  ),
                                  onPlaybackIntent: (value) =>
                                      _previewPlaying = value,
                                ),
                              ),
                            if (_controller.phase == GifEditorPhase.preview)
                              _GifOutputPreview(
                                key: ValueKey(_controller.result!.path),
                                output: _controller.result!,
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const Divider(height: 1),
                  Expanded(
                    child: ListView(
                      key: ValueKey(phase),
                      padding: const EdgeInsets.all(16),
                      children: [
                        if (compactFallback &&
                            phase == GifEditorPhase.editing) ...[
                          Text(
                            t.conversion_available,
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 12),
                        ],
                        if (_controller.phase == GifEditorPhase.preview) ...[
                          Wrap(
                            spacing: 12,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                t.ready,
                                style: Theme.of(context).textTheme.titleLarge,
                              ),
                              if (_controller.resultBytes case final bytes?)
                                Text(
                                  bytes < 1000000
                                      ? t.kilobytes(
                                          value: (bytes / 1000).ceil(),
                                        )
                                      : t.megabytes(
                                          value: (bytes / 1000000)
                                              .toStringAsFixed(1),
                                        ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            t.summary(
                              duration: _seconds(selected.outputDuration),
                              width: width,
                              height: height,
                              sourceFps: _fps(selected.sourceFrameRate),
                              playbackFps: _fps(selected.playbackFrameRate),
                              percent: (selected.speed * 100).round(),
                            ),
                          ),
                          if (limit != null) ...[
                            const SizedBox(height: 8),
                            Text(switch (limit) {
                              GifHandoffLimit.frames => t.frame_limit,
                              GifHandoffLimit.pixels => t.pixel_limit,
                              _ => t.local_limit,
                            }),
                          ],
                          SizedBox(height: compactResult ? 8 : 16),
                          if (widget.preferRemix && remix != null) ...[
                            remix,
                            const SizedBox(height: 8),
                          ],
                          IntrinsicHeight(
                            child: Row(
                              key: const ValueKey('gif-result-actions'),
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Expanded(
                                  child: OutlinedButton(
                                    key: const ValueKey('gif-adjust'),
                                    style: OutlinedButton.styleFrom(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 4,
                                        vertical: 12,
                                      ),
                                    ),
                                    onPressed: _handoff || !widget.canAdjust
                                        ? null
                                        : _adjust,
                                    child: Text(
                                      t.adjust,
                                      textAlign: TextAlign.center,
                                    ),
                                  ),
                                ),
                                if (!offerLocal) ...[
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: FilledButton(
                                      key: const ValueKey('gif-save'),
                                      onPressed: _handoff
                                          ? null
                                          : () => _export(save: true),
                                      style: FilledButton.styleFrom(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 4,
                                          vertical: 12,
                                        ),
                                      ),
                                      child: Wrap(
                                        alignment: WrapAlignment.center,
                                        crossAxisAlignment:
                                            WrapCrossAlignment.center,
                                        spacing: 6,
                                        runSpacing: 4,
                                        children: [
                                          const Icon(Icons.save_alt, size: 18),
                                          Text(
                                            t.save,
                                            textAlign: TextAlign.center,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                                const SizedBox(width: 8),
                                Expanded(
                                  child: FilledButton(
                                    key: const ValueKey('gif-share'),
                                    onPressed: _handoff
                                        ? null
                                        : () => _export(save: false),
                                    style: FilledButton.styleFrom(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 4,
                                        vertical: 12,
                                      ),
                                    ),
                                    child: Wrap(
                                      alignment: WrapAlignment.center,
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
                                      spacing: 6,
                                      runSpacing: 4,
                                      children: [
                                        const Icon(Icons.share, size: 18),
                                        Text(
                                          t.share,
                                          textAlign: TextAlign.center,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (offerLocal) ...[
                            const SizedBox(height: 8),
                            OutlinedButton.icon(
                              key: const ValueKey('gif-save'),
                              icon: const Icon(Icons.save_alt, size: 18),
                              onPressed: _handoff
                                  ? null
                                  : () => _export(save: true),
                              label: Text(t.save, textAlign: TextAlign.center),
                            ),
                          ],
                          if (localSave) ...[
                            const SizedBox(height: 8),
                            OutlinedButton.icon(
                              key: ValueKey(
                                savedItem == null
                                    ? 'gif-save-local'
                                    : 'gif-open-local',
                              ),
                              icon: const Icon(
                                Icons.photo_library_outlined,
                                size: 18,
                              ),
                              onPressed: _handoff
                                  ? null
                                  : savedItem == null
                                  ? () => _useGif(remix: false)
                                  : () => _openLocal(savedItem),
                              label: Text(
                                savedItem == null
                                    ? t.save_local
                                    : context.t.image_text_editor.open_local,
                                textAlign: TextAlign.center,
                              ),
                            ),
                            if (!widget.preferRemix && remix != null) ...[
                              const SizedBox(height: 8),
                              remix,
                            ],
                          ],
                        ] else if (phase == GifEditorPhase.converting) ...[
                          Text(switch (_controller.progress?.stage) {
                            GifConversionStage.checking => t.checking,
                            _ => t.encoding,
                          }, style: Theme.of(context).textTheme.titleLarge),
                          const SizedBox(height: 24),
                          LinearProgressIndicator(
                            value: _controller.progress?.fraction,
                          ),
                          const SizedBox(height: 16),
                          Text(t.foreground),
                          const SizedBox(height: 16),
                          OutlinedButton(
                            key: const ValueKey('gif-cancel'),
                            onPressed: _controller.cancel,
                            child: Text(
                              MaterialLocalizations.of(
                                context,
                              ).cancelButtonLabel,
                            ),
                          ),
                        ] else if (_controller.phase ==
                            GifEditorPhase.error) ...[
                          if (_controller.error?.failure ==
                              GifConversionFailure.oversized)
                            Text(
                              t.too_large_title,
                              style: Theme.of(context).textTheme.titleLarge,
                            ),
                          const SizedBox(height: 12),
                          Text(
                            _controller.error?.failure ==
                                    GifConversionFailure.oversized
                                ? t.too_large_body
                                : gifErrorMessage(context, _controller.error!),
                          ),
                          Text(t.selection_kept),
                          const SizedBox(height: 16),
                          FilledButton(
                            onPressed: _controller.retrySmaller,
                            child: Text(t.smaller),
                          ),
                          OutlinedButton(
                            onPressed: _adjust,
                            child: Text(t.adjust),
                          ),
                          TextButton(
                            onPressed: () => Navigator.of(context).pop(),
                            child: Text(widget.backLabel ?? t.back_to_share),
                          ),
                        ] else ...[
                          OutlinedButton.icon(
                            key: const ValueKey('gif-open-trim'),
                            onPressed: editing ? _trim : null,
                            icon: const Icon(Icons.content_cut),
                            label: Text(context.t.gif_trim.title),
                          ),
                          Text(
                            '${(selected.start.inMicroseconds / 1000000).toStringAsFixed(3)} s → '
                            '${(selected.end.inMicroseconds / 1000000).toStringAsFixed(3)} s',
                          ),
                          Text(
                            t.selected(seconds: _seconds(selected.duration)),
                          ),
                          const SizedBox(height: 24),
                          Text(
                            t.size,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          SingleChildScrollView(
                            key: const ValueKey('gif-size-options'),
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              spacing: 8,
                              children: [
                                for (final resolution in selected.resolutions)
                                  ChoiceChip(
                                    key: ValueKey(
                                      'gif-size-${resolution.longestEdge ?? 'original'}',
                                    ),
                                    showCheckmark: false,
                                    selected: selected.resolution == resolution,
                                    label: Text(
                                      resolution.longestEdge == null
                                          ? t.original
                                          : '${resolution.longestEdge}',
                                    ),
                                    onSelected: !editing
                                        ? null
                                        : (_) => _controller.update(
                                            selected.copyWith(
                                              resolution: resolution,
                                            ),
                                          ),
                                  ),
                              ],
                            ),
                          ),
                          Text(t.dimensions(width: width, height: height)),
                          const SizedBox(height: 20),
                          Text(
                            t.frames,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          Text(
                            _fps(selected.sourceFrameRate) ==
                                    _fps(selected.source.frameRate!)
                                ? t.original_fps(
                                    value: _fps(selected.sourceFrameRate),
                                  )
                                : t.fps(value: _fps(selected.sourceFrameRate)),
                          ),
                          Slider(
                            key: const ValueKey('gif-source-fps'),
                            max: (selected.sourceFrameRates.length - 1)
                                .toDouble()
                                .clamp(
                                  1,
                                  double.infinity,
                                ),
                            divisions: selected.sourceFrameRates.length > 1
                                ? selected.sourceFrameRates.length - 1
                                : null,
                            value: selected.sourceFrameRates
                                .indexOf(selected.sourceFrameRate)
                                .toDouble(),
                            label: t.fps(value: _fps(selected.sourceFrameRate)),
                            onChanged:
                                !editing || selected.sourceFrameRates.length < 2
                                ? null
                                : (value) => _controller.update(
                                    selected.copyWith(
                                      sourceFrameRate: selected
                                          .sourceFrameRates[value.round()],
                                    ),
                                  ),
                          ),
                          const SizedBox(height: 20),
                          Text(
                            t.speed,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          Text(
                            t.playback(
                              fps: _fps(selected.playbackFrameRate),
                              percent: (selected.speed * 100).round(),
                            ),
                          ),
                          Slider(
                            key: const ValueKey('gif-speed'),
                            max: (selected.speedChoices.length - 1).toDouble(),
                            divisions: selected.speedChoices.length - 1,
                            value: selected.speedIndex.toDouble(),
                            label: '${(selected.speed * 100).round()}%',
                            onChanged: !editing
                                ? null
                                : (value) => _controller.update(
                                    selected.copyWith(
                                      speedPreset: selected
                                          .speedChoices[value.round()]
                                          .ratio,
                                    ),
                                  ),
                          ),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                '${(selected.speedChoices.first.frameRate / selected.sourceFrameRate * 100).round()}%',
                              ),
                              Text(
                                '${(selected.speedChoices.last.frameRate / selected.sourceFrameRate * 100).round()}%',
                              ),
                            ],
                          ),
                          Text(
                            t.duration_change(
                              source: _seconds(selected.duration),
                              gif: _seconds(selected.outputDuration),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        bottomNavigationBar: phase == GifEditorPhase.editing
            ? SafeArea(
                top: false,
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    16,
                    16,
                    16,
                    16 + MediaQuery.viewInsetsOf(context).bottom,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text.rich(
                        key: const ValueKey('gif-estimated-size'),
                        TextSpan(
                          text: estimatedBytes < 1000000
                              ? t.estimate_small
                              : t.estimate(
                                  megabytes: (estimatedBytes / 1000000).round(),
                                ),
                          children: [
                            if (largeEstimate)
                              WidgetSpan(
                                alignment: PlaceholderAlignment.middle,
                                child: Padding(
                                  padding: const EdgeInsets.only(left: 6),
                                  child: Icon(
                                    Icons.warning_amber_rounded,
                                    size: 18,
                                    color: Colors.amber,
                                    semanticLabel: context.t.generic.warning,
                                  ),
                                ),
                              ),
                          ],
                        ),
                        style: largeEstimate
                            ? const TextStyle(color: Colors.amber)
                            : null,
                      ),
                      if (!selected.canCreate) Text(t.invalid_selection),
                      const SizedBox(height: 8),
                      FilledButton(
                        key: const ValueKey('gif-convert'),
                        onPressed: editing && selected.canCreate
                            ? _controller.create
                            : null,
                        child: Text(context.t.post.action.create_gif),
                      ),
                    ],
                  ),
                ),
              )
            : null,
      );
    },
  );
}

class _GifSliderStepShape extends SliderTickMarkShape {
  const _GifSliderStepShape();

  @override
  Size getPreferredSize({
    required SliderThemeData sliderTheme,
    required bool isEnabled,
  }) => const Size(.5, 6);

  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required Animation<double> enableAnimation,
    required Offset thumbCenter,
    required bool isEnabled,
    required TextDirection textDirection,
  }) {
    final active = textDirection == TextDirection.ltr
        ? center.dx <= thumbCenter.dx
        : center.dx >= thumbCenter.dx;
    final color = active
        ? sliderTheme.activeTickMarkColor
        : sliderTheme.inactiveTickMarkColor;
    if (color == null) return;
    context.canvas.drawLine(
      center.translate(0, -3),
      center.translate(0, 3),
      Paint()
        ..color = color.withValues(alpha: color.a * enableAnimation.value)
        ..strokeWidth = 1,
    );
  }
}

/// Keeps the file alive through image-codec loading even if the route closes
/// before its first frame arrives. Subsequent animation frames use loaded bytes.
class _GifOutputPreview extends StatefulWidget {
  const _GifOutputPreview({required this.output, super.key});
  final ShareMediaLease output;
  @override
  State<_GifOutputPreview> createState() => _GifOutputPreviewState();
}

class _GifOutputPreviewState extends State<_GifOutputPreview> {
  late final _image = PrivateImageProvider(FileImage(File(widget.output.path)));
  final _loaded = Completer<void>();
  ImageStream? _stream;
  late final _listener = ImageStreamListener(
    (info, _) {
      if (!_loaded.isCompleted) _loaded.complete();
      info.dispose();
    },
    onError: (error, stack) {
      if (!_loaded.isCompleted) _loaded.complete();
    },
  );

  @override
  void initState() {
    super.initState();
    widget.output.retain();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_stream != null) return;
    _stream = _image.resolve(createLocalImageConfiguration(context));
    _stream!.addListener(_listener);
  }

  @override
  void dispose() {
    unawaited(_release());
    super.dispose();
  }

  Future<void> _release() async {
    await _loaded.future;
    _stream?.removeListener(_listener);
    try {
      await _image.evict();
    } finally {
      await widget.output.release();
    }
  }

  @override
  Widget build(BuildContext context) => Image(
    image: _image,
    fit: BoxFit.contain,
    errorBuilder: (_, _, _) =>
        Center(child: Text(context.t.post.gif_editor.preview_unavailable)),
  );
}
