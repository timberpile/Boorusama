import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';
import 'package:share_plus/share_plus.dart';

import '../../content/content_access_provider.dart';
import '../../content/content_media_dio.dart';
import '../../local_media/local_media_actions.dart' show shareLocalMedia;
import '../../local_media/local_media_library.dart';
import '../../local_media/local_media_models.dart';
import '../../local_media/local_media_providers.dart';
import '../../local_media/open_local_media_item.dart';
import 'caption_composition.dart';
import 'caption_source.dart';
import 'remix_feedback.dart';
import 'caption_stage.dart';
import 'remix_choices.dart';
import 'remix_colors.dart';
import 'remix_exit.dart';
import 'remix_gif.dart';
import 'remix_result.dart';

Future<void> openCaptionEditor(WidgetRef ref, CaptionSource source) async {
  final context = ref.context;
  final route = MaterialPageRoute<void>(
    builder: (_) => CaptionEditorPage(source: source),
  );
  await Navigator.of(context).push(route);
  if (source is ConvertedGifSource) await route.completed;
}

class _AlignmentButton extends StatefulWidget {
  const _AlignmentButton({
    required this.inputFocus,
    required this.alignment,
    required this.onChanged,
    super.key,
  });

  final FocusNode inputFocus;
  final TextAlign alignment;
  final ValueChanged<TextAlign> onChanged;

  @override
  State<_AlignmentButton> createState() => _AlignmentButtonState();
}

class _AlignmentButtonState extends State<_AlignmentButton> {
  final _controller = AnchorController();
  TextAlign? _highlight;

  // When the caption retains focus, handle popup keys on its focus path.
  KeyEventResult handleKey(KeyEvent event) {
    if (!_controller.isShowing || event is KeyUpEvent) {
      return KeyEventResult.ignored;
    }
    final keyboard = HardwareKeyboard.instance;
    if (keyboard.isControlPressed ||
        keyboard.isAltPressed ||
        keyboard.isMetaPressed) {
      return KeyEventResult.ignored;
    }
    switch (event.logicalKey) {
      case LogicalKeyboardKey.tab:
        const order = [TextAlign.left, TextAlign.center, TextAlign.right];
        final index = order.indexOf(_highlight ?? widget.alignment);
        setState(
          () => _highlight =
              order[(index + (keyboard.isShiftPressed ? -1 : 1)) %
                  order.length],
        );
      case LogicalKeyboardKey.enter:
      case LogicalKeyboardKey.numpadEnter:
        final chosen = _highlight ?? widget.alignment;
        _controller.hide();
        widget.onChanged(chosen);
      case LogicalKeyboardKey.escape:
        _controller.hide();
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.t.image_text_editor;
    final options = [
      (TextAlign.left, Icons.format_align_left, t.align_left),
      (TextAlign.center, Icons.format_align_center, t.align_center),
      (TextAlign.right, Icons.format_align_right, t.align_right),
    ];
    final current = options.firstWhere((item) => item.$1 == widget.alignment);
    return KurumiAnchor(
      controller: _controller,
      placement: Placement.top,
      onHide: () => _highlight = null,
      backdropColor: Colors.transparent,
      constrainToViewport: true,
      // Do not let the anchor's automatic focus traversal close the IME.
      overlayBuilder: (_) => ExcludeFocus(
        excluding: widget.inputFocus.hasFocus,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (alignment, icon, label) in options)
              IconButton(
                tooltip: label,
                icon: Icon(icon),
                isSelected: widget.alignment == alignment,
                style: IconButton.styleFrom(
                  minimumSize: const Size.square(48),
                  side: _highlight == alignment
                      ? BorderSide(
                          color: Theme.of(context).colorScheme.primary,
                          width: 2,
                        )
                      : null,
                  backgroundColor: widget.alignment == alignment
                      ? Theme.of(context).colorScheme.primaryContainer
                      : null,
                ),
                onPressed: () {
                  _controller.hide();
                  widget.onChanged(alignment);
                },
              ),
          ],
        ),
      ),
      child: Semantics(
        value: current.$3,
        child: IconButton(
          tooltip: t.alignment,
          icon: Icon(current.$2),
          onPressed: _controller.show,
        ),
      ),
    );
  }
}

class CaptionEditorPage extends ConsumerStatefulWidget {
  const CaptionEditorPage({required this.source, super.key});

  final CaptionSource source;

  @override
  ConsumerState<CaptionEditorPage> createState() => _CaptionEditorPageState();
}

enum _TextPicker { font, background }

class _CaptionEditorPageState extends ConsumerState<CaptionEditorPage> {
  final _stage = GlobalKey<CaptionStageState>();
  final _panel = GlobalKey();
  final _trash = GlobalKey();
  bool? _trashHovered;
  final _strokes = <InkStroke>[];
  final _redo = <InkStroke>[];
  Pen _pen = (color: Colors.white, width: 4);
  RemixTool? _tool;
  late RemixFrame _frame;
  late RemixFrame _beforeCrop;
  late CaptionCamera _beforeCamera;
  int? _freshId;
  Timer? _gestureHint;
  CaptionCamera? _beforeReveal;
  var _followSelection = false;

  void _restoreCamera() {
    final prior = _beforeReveal;
    _beforeReveal = null;
    _followSelection = false;
    if (prior != null) _camera.value = prior;
  }

  void _pan(CaptionCamera camera) {
    // User navigation takes ownership of the displayed view, including any
    // temporary translation. Dismissing a tool must not undo their gesture.
    _beforeReveal = null;
    _followSelection = false;
    _freshId = null;
    _camera.value = camera;
  }

  void _reveal(ImageCaption caption) {
    final prior = _beforeReveal;
    if (!mounted ||
        !_followSelection ||
        prior == null ||
        _editingId != caption.id ||
        _image == null) {
      return;
    }
    final stage = _stage.currentContext!.findRenderObject()! as RenderBox;
    final bottom = _visibleBottom();
    if (bottom <= 0) return;
    final projected = _frame.project(stage.size, prior);
    final layout = CaptionLayout(
      caption,
      _full.size,
      canvasSize: _frame.crop.size,
    );
    final center = _frame.screen(layout.center, projected);
    final halfHeight =
        (layout.bounds.right * math.sin(layout.angle).abs() +
            layout.bounds.bottom * math.cos(layout.angle).abs()) *
        projected.width /
        _frame.crop.width;
    layout.dispose();
    // A taller selection cannot fit. Keep its center within reach.
    final lift = halfHeight * 2 > bottom
        ? center.dy - bottom / 2
        : center.dy + halfHeight - bottom;
    if (caption.isEmpty || lift <= 0) {
      _camera.value = prior;
    } else if (_camera.value.lift != prior.lift + lift) {
      _camera.value = CaptionCamera(
        focus: prior.focus,
        zoom: prior.zoom,
        lift: prior.lift + lift,
      );
    }
  }

  Rect get _full => Offset.zero & captionImageSize(_image!);
  RemixEdits? _savedEdits;
  RemixEdits get _edits => RemixEdits(_frame, _captions, _strokes);
  bool get _unsaved =>
      _hasEdits && (_savedEdits == null || _savedEdits != _edits);

  Future<void> _exit() async {
    if (ModalRoute.isCurrentOf(context) != true) return;
    if (_unsaved && await confirmRemixDiscard(context) != true) return;
    if (mounted && (ModalRoute.isCurrentOf(context) ?? false)) {
      Navigator.pop(context);
    }
  }

  bool get _hasEdits =>
      _image != null &&
      (_frame.crop != _full ||
          _frame.mirror ||
          _strokes.isNotEmpty ||
          _captions.any((c) => !c.isEmpty));

  void _switch(RemixTool? requested, {bool cancelCrop = false}) {
    if (_saving || _image == null) return;
    final next = requested == _tool ? null : requested;
    if (next == RemixTool.text) {
      _editText();
      return;
    }
    if (next != null) _gestureHint?.cancel();
    _closeText();
    setState(() {
      if (_tool == RemixTool.crop) {
        if (cancelCrop) _frame = _beforeCrop;
        if (_frame.crop == _beforeCrop.crop) _camera.value = _beforeCamera;
      }
      if (next == RemixTool.crop) {
        _beforeCrop = _frame;
        _beforeCamera = _camera.value;
        _camera.value = const CaptionCamera();
      }
      _tool = next;
      _choosingColor = false;
      _selected = null;
      _cancelDrag();
    });
  }

  double _visibleBottom() {
    final stage = _stage.currentContext!.findRenderObject()! as RenderBox;
    final panel = _panel.currentContext!.findRenderObject()! as RenderBox;
    return stage
        .globalToLocal(panel.localToGlobal(Offset.zero))
        .dy
        .clamp(0, stage.size.height);
  }

  void _placeNewCaption(int id) {
    if (!mounted || _freshId != id || _image == null) return;
    final stage = _stage.currentContext!.findRenderObject()! as RenderBox;
    final bottom = _visibleBottom();
    final projected = _frame.project(
      stage.size,
      _beforeReveal ?? _camera.value,
    );
    final visible = projected.intersect(
      Offset.zero & Size(stage.size.width, bottom),
    );
    final caption = _captions.where((c) => c.id == id).firstOrNull;
    if (caption == null) return;
    var target = visible.isEmpty ? projected.center : visible.center;
    // Keep new captions inside the crop even when zoom or the keyboard
    // leaves only part of the image visible.
    if (!caption.isEmpty) {
      // Only the first text layout chooses an image position. Subsequent
      // inset and style changes may move the camera, never the caption.
      _freshId = null;
      final layout = CaptionLayout(
        caption,
        _full.size,
        canvasSize: _frame.crop.size,
      );
      final scale = projected.width / _frame.crop.width;
      final horizontal = math.min(
        projected.width / 2,
        layout.bounds.right * scale,
      );
      final inset = math.min(
        projected.height / 2,
        layout.bounds.bottom * scale,
      );
      layout.dispose();
      target = Offset(
        horizontal >= projected.width / 2
            ? projected.center.dx
            : target.dx.clamp(
                projected.left + horizontal,
                projected.right - horizontal,
              ),
        inset >= projected.height / 2
            ? projected.center.dy
            : target.dy.clamp(projected.top + inset, projected.bottom - inset),
      );
    }
    final point = _frame.source(target, projected);
    final center = Offset(point.dx / _full.width, point.dy / _full.height);
    if (caption.center != center) {
      final placed = caption.copyWith(center: center);
      setState(() => _updateCaption(id, (_) => placed));
      _reveal(placed);
    } else {
      _reveal(caption);
    }
  }

  var _captions = <ImageCaption>[];
  final _text = TextEditingController();
  final _alignment = GlobalKey<_AlignmentButtonState>();
  late final _inputFocus = FocusNode(
    onKeyEvent: (_, event) =>
        _alignment.currentState?.handleKey(event) ?? KeyEventResult.ignored,
  );
  final _camera = ValueNotifier(const CaptionCamera());
  int? _editingId;
  _TextPicker? _picker;
  var _choosingColor = false;
  // The dialog may outlive its palette. Only Apply changes the document.
  Color? _colorPreview;

  int? _selected;
  var _nextId = 0;
  ui.Image? _still;
  RemixPlayback? _animation;
  ui.Image? get _image => _animation?.value ?? _still;

  // A pointer can still deliver events before the next rebuild or after retry.
  void _cancelDrag() {
    _stage.currentState?.cancelGestures();
    _trashHovered = null;
  }

  void _disposeMedia() {
    _cancelDrag();
    _still?.dispose();
    _still = null;
    _animation?.dispose();
    _animation = null;
  }

  void _playbackFailed() {
    _saveCancellation?.cancel();
    _closeText();
    setState(() {
      _disposeMedia();
      _loadFailed = true;
      _choosingColor = false;
      _colorPreview = null;
      _tool = null;
    });
  }

  late String _sourceMd5;
  LocalCaptionSource? _localSnapshot;
  LocalMediaLibrary? _library;
  StreamSubscription<Object?>? _libraryChanges;
  CancelToken? _request;
  LocalMediaCancellation? _loadCancellation;
  LocalMediaCancellation? _saveCancellation;
  var _loadFailed = false;
  var _saveFailed = false;
  var _revoked = false;
  var _saving = false;
  ({Uint8List encoded, LocalMediaFormat format, LocalMediaProbe probe})?
  _result;
  LocalMediaItem? _savedResult;
  double? _progress;
  var _resultAction = false;

  bool _isCurrent() =>
      !_revoked &&
      mounted &&
      switch (widget.source) {
        final RemoteCaptionSource source => source.isCurrent(ref),
        final ConvertedGifSource source => source.isCurrent(),
        final LocalCaptionSource source =>
          _library?.generation == source.item.libraryGeneration &&
              identical(
                _library,
                ref.read(localMediaLibraryProvider).asData?.value,
              ),
      };

  @override
  void initState() {
    super.initState();
    if (widget.source case final RemoteCaptionSource source) {
      ref.listenManual(contentAccessContextProvider(source.access.key), (_, _) {
        if (!_isCurrent()) _revoke();
      });
      ref.listenManual(source.visibility, (_, _) {
        if (!_isCurrent()) _revoke();
      });
      // Keep the access-scoped transport alive while the request is streaming.
      ref.listenManual(contentMediaDioProvider(source.access.key), (_, _) {});
    }

    unawaited(_load());
  }

  var _keyboardVisible = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final visible = MediaQuery.viewInsetsOf(context).bottom > 0;
    final id = _editingId;
    // Android Back can dismiss just the IME, leaving the field focused.
    // Keep a populated caption and the controls for styling it.
    if (_keyboardVisible &&
        !visible &&
        id != null &&
        (ModalRoute.isCurrentOf(context) ?? false)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            !_keyboardVisible &&
            _editingId == id &&
            _text.text.trim().isEmpty &&
            (ModalRoute.isCurrentOf(context) ?? false)) {
          _closeText();
        }
      });
    }
    _keyboardVisible = visible;
  }

  void _revoke() {
    if (!mounted || _revoked) return;
    _request?.cancel();
    _loadCancellation?.cancel();
    _saveCancellation?.cancel();
    _disposeMedia();
    _inputFocus.unfocus();
    setState(() {
      _revoked = true;
      _result = null;
      _tool = null;
      _freshId = null;
      _editingId = null;
      _picker = null;
    });
  }

  @override
  void dispose() {
    _request?.cancel();
    _loadCancellation?.cancel();
    _saveCancellation?.cancel();
    unawaited(_libraryChanges?.cancel());
    _disposeMedia();
    _text.dispose();
    _inputFocus.dispose();
    _gestureHint?.cancel();
    _camera.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (_loadCancellation != null || _revoked) return;
    final cancellation = _loadCancellation = LocalMediaCancellation(
      canContinue: _isCurrent,
    );
    final token = _request = CancelToken();
    setState(() => _loadFailed = false);
    ui.Image? decoded;
    RemixPlayback? animation;
    try {
      final library = await ref.read(localMediaLibraryProvider.future);
      if (!mounted || cancellation.isCancelled) return;
      if (library == null) throw StateError('Local Media unavailable');
      _library = library;
      cancellation.check();
      final source = widget.source;
      final Stream<List<int>> stream;
      _libraryChanges ??= library.changes.listen((changed) {
        if (!_isCurrent()) return _revoke();
        final saved = _savedResult;
        if (saved == null || (changed != null && changed != saved.reference)) {
          return;
        }
        // A reimport can reuse the digest without being the same saved copy.
        final current = library.find(saved.reference);
        if (current?.id != saved.id ||
            current?.libraryGeneration != saved.libraryGeneration) {
          setState(() {
            _savedResult = null;
            _savedEdits = null;
          });
        }
      });
      switch (source) {
        case LocalCaptionSource(:final item):
          final file = await library.resolve(item.reference);
          cancellation.check();
          if (file == null) throw const LocalMediaUnsupported();
          _localSnapshot = source.capture(library);
          stream = file.openRead();
        case ConvertedGifSource(:final path):
          stream = File(path).openRead();
        case final RemoteCaptionSource remote:
          stream = await remote.open(ref, token);
      }
      final bytes = await readCaptionBytes(stream, cancellation);
      if (source is ConvertedGifSource) await source.verify(bytes);
      // Validate acquired bytes, not a row which may already be gone.
      final digest = source is LocalCaptionSource
          ? await source.verifiedMd5(bytes)
          : await compute(captionSourceMd5, bytes);
      cancellation.check();
      final isGif = LocalMediaFormat.detect(bytes) == LocalMediaFormat.gif;
      if (isGif) {
        final gif = await RemixGif.open(bytes);
        cancellation.check();
        animation = await RemixPlayback.open(gif);
      } else {
        if (source is ConvertedGifSource ||
            source is RemoteCaptionSource && expectsGif(source.post) ||
            source is LocalCaptionSource &&
                source.item.format == LocalMediaFormat.gif) {
          throw const LocalMediaUnsupported();
        }
        decoded = await decodeCaptionImage(bytes);
      }
      cancellation.check();
      setState(() {
        _still = decoded;
        _animation = animation;
        decoded = null;
        animation = null;
        _animation?.play(_playbackFailed);
        _frame = RemixFrame(_full);
        _sourceMd5 = digest;
      });
    } catch (_) {
      if (mounted && !_revoked) {
        setState(() => _loadFailed = true);
      }
    } finally {
      token.cancel();
      decoded?.dispose();
      animation?.dispose();
      _request = null;
      _loadCancellation = null;
    }
  }

  Future<void> _preview() async {
    if (_saving || _image == null) return;
    _switch(null);
    _gestureHint?.cancel();
    final captions = _captions;
    if (!_hasEdits) return;
    if (!_isCurrent()) {
      _revoke();
      return;
    }
    final image = _still?.clone();
    final animation = _animation;
    animation?.pause();
    final gif = animation?.gif;
    final cancellation = _saveCancellation = LocalMediaCancellation(
      canContinue: _isCurrent,
    );
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _saving = true;
      _saveFailed = false;
      _progress = null;
    });
    try {
      final encoded = gif != null
          ? await gif.render(
              captions,
              frame: _frame,
              strokes: List.of(_strokes),
              cancellation: cancellation,
              onFrame: (completed, total) {
                if (mounted && !cancellation.isCancelled) {
                  setState(() => _progress = completed / total);
                }
              },
            )
          : await renderCaptionJpeg(
              image!,
              captions,
              frame: _frame,
              strokes: List.of(_strokes),
            );
      cancellation.check();
      if (!mounted) return;
      if (!_isCurrent()) return _revoke();
      setState(() {
        _result = (
          encoded: encoded,
          format: gif == null ? LocalMediaFormat.jpeg : LocalMediaFormat.gif,
          probe: (
            width: _frame.crop.width.toInt(),
            height: _frame.crop.height.toInt(),
            durationMs: gif?.durationMs,
          ),
        );
      });
    } catch (_) {
      if (mounted && !_revoked && !cancellation.isCancelled) {
        setState(() => _saveFailed = true);
      }
    } finally {
      image?.dispose();
      if (mounted && _result == null) _animation?.play(_playbackFailed);
      _saveCancellation = null;
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _saveResult() async {
    final result = _result;
    if (result == null || _saving || !_unsaved || _resultAction) {
      return;
    }
    if (!_isCurrent()) return _revoke();
    final cancellation = _saveCancellation = LocalMediaCancellation(
      canContinue: _isCurrent,
    );
    setState(() {
      _progress = null;
      _saving = true;
    });
    try {
      final item = await saveCaptionCopy(
        library: _library!,
        source: _localSnapshot ?? widget.source,
        sourceMd5: _sourceMd5,
        encoded: result.encoded,
        outputFormat: result.format,
        probe: result.probe,
        cancellation: cancellation,
        onProgress: (fraction) {
          if (mounted && !cancellation.isCancelled) {
            setState(() => _progress = fraction);
          }
        },
      );
      if (!mounted || !_isCurrent()) return;
      setState(() {
        _savedResult = item;
        _savedEdits = _edits;
      });
      if (!cancellation.isCancelled) {
        Kurumi.showSuccessToast(context, context.t.image_text_editor.saved);
      }
    } catch (_) {
      if (mounted && _isCurrent() && !cancellation.isCancelled) {
        Kurumi.showErrorToast(context, context.t.local_media.operation_failed);
      }
    } finally {
      _saveCancellation = null;
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _openResult(BuildContext resultContext) async {
    final item = _savedResult;
    if (item == null || _resultAction || !_isCurrent()) return;
    final route = ModalRoute.of(resultContext);
    _resultAction = true;
    try {
      await openLocalMediaItem(
        resultContext,
        _library!,
        item,
        isCurrent: () =>
            _isCurrent() && _savedResult == item && (route?.isCurrent ?? false),
      );
    } finally {
      _resultAction = false;
    }
  }

  Future<void> _shareResult(BuildContext resultContext) async {
    final result = _result;
    if (result == null || _resultAction || !_isCurrent()) return;
    _resultAction = true;
    try {
      if (_savedResult case final item? when !_unsaved) {
        await shareLocalMedia(resultContext, _library!, [item.reference]);
        return;
      }
      final shared = await SharePlus.instance.share(
        ShareParams(
          files: [XFile.fromData(result.encoded, mimeType: result.format.mime)],
          fileNameOverrides: ['remix.${result.format.extension}'],
        ),
      );
      if (shared.status != ShareResultStatus.unavailable) return;
      if (resultContext.mounted && _isCurrent()) {
        Kurumi.showErrorToast(
          resultContext,
          resultContext.t.local_media.share_failed,
        );
      }
    } catch (_) {
      if (resultContext.mounted && _isCurrent()) {
        Kurumi.showErrorToast(
          resultContext,
          resultContext.t.local_media.share_failed,
        );
      }
    } finally {
      _resultAction = false;
    }
  }

  void _editText([ImageCaption? caption]) {
    if (_saving || _image == null || _trashHovered != null) return;
    _gestureHint?.cancel();
    if (_tool == RemixTool.crop) _switch(null);
    if (caption != null && caption.id == _editingId) {
      _inputFocus.requestFocus();
      return;
    }
    _restoreCamera();
    _beforeReveal = _camera.value;
    _followSelection = true;
    final next =
        caption ??
        ImageCaption(
          id: _nextId++,
          center: _camera.value.zoom > 1
              ? _camera.value.focus
              : const Offset(.5, .68),
          direction: Directionality.of(context),
        );
    _text.value = TextEditingValue(
      text: next.text,
      selection: TextSelection.collapsed(offset: next.text.length),
    );
    setState(() {
      _captions = [
        for (final existing in _captions)
          if (!existing.isEmpty || existing.id == next.id) existing,
        if (caption == null) next,
      ];
      _tool = RemixTool.text;
      _freshId = caption == null ? next.id : null;
      _editingId = next.id;
      _choosingColor = false;
      _picker = null;
      _selected = next.id;
    });
    _inputFocus.requestFocus();
  }

  void _closeText() {
    final editingId = _editingId;
    if (editingId == null && _selected == null) return;
    _restoreCamera();
    _inputFocus.unfocus();
    setState(() {
      _captions = [
        for (final caption in _captions)
          if (!caption.isEmpty) caption,
      ];
      if (editingId != null && _captions.isNotEmpty) {
        _gestureHint ??= Timer(
          const Duration(seconds: 6),
          () => setState(() {}),
        );
      }
      _editingId = null;
      _picker = null;
      _freshId = null;
      _colorPreview = null;
      _choosingColor = false;
      if (_tool == RemixTool.text) _tool = null;
      _selected = null;
    });
  }

  bool _overTrash(Offset position) {
    final box = _trash.currentContext?.findRenderObject();
    return box is RenderBox &&
        (Offset.zero & box.size).contains(box.globalToLocal(position));
  }

  void _dragCaption(Offset? position) {
    _gestureHint?.cancel();
    final hovered = position == null ? null : _overTrash(position);
    if (_trashHovered != hovered) setState(() => _trashHovered = hovered);
  }

  void _dropCaption(int id, Offset position) {
    if (_trashHovered != null && _overTrash(position)) _removeCaption(id);
  }

  void _removeCaption(int id) {
    if (_editingId == id) _closeText();
    setState(() {
      _captions = _captions.where((caption) => caption.id != id).toList();
      if (_selected == id) _selected = null;
    });
  }

  void _updateCaption(int id, ImageCaption Function(ImageCaption) update) {
    _captions = [
      for (final caption in _captions)
        if (caption.id == id) update(caption) else caption,
    ];
  }

  void _transform(ImageCaption changed) => setState(() {
    _freshId = null;
    _followSelection = false;
    _selected = _editingId ?? changed.id;
    _updateCaption(
      changed.id,
      (caption) => caption.copyWith(
        center: changed.center,
        size: changed.size,
        angle: changed.angle,
      ),
    );
  });

  @override
  Widget build(BuildContext context) {
    final t = context.t.image_text_editor;
    if (_result case final result?) {
      return RemixResult(
        source: widget.source,
        format: result.format,
        probe: result.probe,
        saved: _savedResult != null && !_unsaved,
        encoded: result.encoded,
        busy: _saving,
        progress: _progress,
        onSave: () => unawaited(_saveResult()),
        onCancel: () => _saveCancellation?.cancel(),
        onOpen: () => unawaited(_openResult(context)),
        onShare: (resultContext) => unawaited(_shareResult(resultContext)),
        onEdit: () {
          if (!_isCurrent()) return _revoke();
          if (_resultAction) return;
          setState(() => _result = null);
          _animation?.play(_playbackFailed);
        },
      );
    }
    final colors = Theme.of(context).colorScheme;
    final action = context.t.generic.action;
    final editing = _captions.where((c) => c.id == _editingId).firstOrNull;
    final image = _image;
    final visibleCaptions = switch (_colorPreview) {
      final color? when editing != null => [
        for (final caption in _captions)
          if (caption.id == editing.id)
            caption.copyWith(color: color)
          else
            caption,
      ],
      _ => _captions,
    };
    final keyboardOverlap = math.max<double>(
      0,
      MediaQuery.viewInsetsOf(context).bottom -
          MediaQuery.viewPaddingOf(context).bottom,
    );
    if (_freshId case final id?) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _placeNewCaption(id));
    } else if (editing != null && _followSelection) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _reveal(editing));
    }
    final compactActions =
        MediaQuery.sizeOf(context).width < 400 &&
        MediaQuery.textScalerOf(context).scale(14) >= 24;
    final cancel = _saving
        ? (_animation == null ? null : _saveCancellation?.cancel)
        : () => unawaited(_exit());
    return PopScope<void>(
      canPop: !_saving && _tool == null && !_unsaved,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_saving) {
          if (_animation != null) _saveCancellation?.cancel();
        } else if (_choosingColor) {
          setState(() => _choosingColor = false);
        } else if (_picker != null) {
          setState(() => _picker = null);
        } else if (_tool != null) {
          _switch(null, cancelCrop: true);
        } else if (_unsaved) {
          unawaited(_exit());
        }
      },
      child: Scaffold(
        resizeToAvoidBottomInset: false,
        appBar: KurumiAppBar(
          automaticallyImplyLeading: false,
          title: Text(context.t.post.action.remix),
          actions: [
            if (compactActions)
              IconButton(
                tooltip: action.cancel,
                onPressed: cancel,
                icon: const Icon(Icons.close),
              )
            else
              TextButton(onPressed: cancel, child: Text(action.cancel)),
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 8),
              child: FilledButton(
                onPressed: _saving || image == null || !_hasEdits
                    ? null
                    : () => unawaited(_preview()),
                child: Text(t.preview_action),
              ),
            ),
          ],
        ),
        body: SafeArea(
          maintainBottomViewPadding: true,
          child: image == null
              ? Center(
                  child: (_loadFailed || _revoked)
                      ? SingleChildScrollView(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                _revoked ? t.unavailable : t.load_failed,
                                textAlign: TextAlign.center,
                              ),
                              if (!_revoked)
                                TextButton(
                                  onPressed: () => unawaited(_load()),
                                  child: Text(action.retry),
                                ),
                            ],
                          ),
                        )
                      : RemixFeedback(
                          busy: true,
                          builder: (_, visible) => visible
                              ? const CircularProgressIndicator()
                              : const SizedBox.shrink(),
                        ),
                )
              : LayoutBuilder(
                  builder: (context, constraints) => Stack(
                    fit: StackFit.expand,
                    children: [
                      Positioned.fill(
                        child: ColoredBox(
                          color: Theme.of(context)
                              .colorScheme
                              .surfaceContainerLowest,
                          child: ListenableBuilder(
                            listenable:
                                _animation ??
                                const AlwaysStoppedAnimation(null),
                            builder: (context, _) => CaptionStage(
                              key: _stage,
                              visibleBottom: _visibleBottom,
                              image: _animation?.value ?? image,
                              transparent: _animation != null,
                              tool: _tool,
                              frame: _frame,
                              strokes: _strokes,
                              pen: (
                                color: _tool == RemixTool.draw
                                    ? _colorPreview ?? _pen.color
                                    : _pen.color,
                                width: _pen.width * _full.shortestSide / 320,
                              ),
                              onStroke: (stroke) => setState(() {
                                _strokes.add(stroke);
                                _redo.clear();
                              }),
                              onCrop: (rect) => setState(
                                () => _frame = RemixFrame(
                                  rect,
                                  mirror: _frame.mirror,
                                ),
                              ),
                              camera: _camera,
                              onPan: _pan,
                              captions: visibleCaptions,
                              selectedId: _selected,
                              onEdit: _saving || _trashHovered != null
                                  ? null
                                  : _editText,
                              onChange: _saving ? null : _transform,
                              onImageTap: _saving ? null : _closeText,
                              onCaptionDrag: _dragCaption,
                              onCaptionDrop: _dropCaption,
                              onRemove: _saving || _trashHovered != null
                                  ? null
                                  : _removeCaption,
                            ),
                          ),
                        ),
                      ),
                      if (_saving)
                        Align(
                          alignment: Alignment.topCenter,
                          child: RemixFeedback(
                            busy: true,
                            builder: (_, visible) => visible
                                ? LinearProgressIndicator(value: _progress)
                                : const SizedBox.shrink(),
                          ),
                        ),
                      if (_saveFailed)
                        Positioned(
                          top: 0,
                          left: 0,
                          right: 0,
                          child: Material(
                            color: Theme.of(context).colorScheme.surface,
                            child: Padding(
                              padding: const EdgeInsets.all(12),
                              child: Semantics(
                                liveRegion: true,
                                child: Text(
                                  t.save_failed,
                                  style: TextStyle(
                                    color: Theme.of(context).colorScheme.error,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      Positioned(
                        bottom: editing == null ? 0 : keyboardOverlap,
                        left: 0,
                        right: 0,
                        child: _toolPanel(
                          children: [
                            if (_tool != null)
                              Material(
                                color: colors.surfaceContainerHigh,
                                borderRadius: _tool == RemixTool.text
                                    ? const BorderRadius.vertical(
                                        top: Radius.circular(20),
                                      )
                                    : BorderRadius.circular(20),
                                child: ConstrainedBox(
                                  constraints: BoxConstraints(
                                    maxHeight:
                                        math.max<double>(
                                          0,
                                          constraints.maxHeight -
                                              (editing == null
                                                  ? 0
                                                  : keyboardOverlap) -
                                              (_tool == RemixTool.text
                                                  ? 0
                                                  : 70),
                                        ) *
                                        .70,
                                  ),
                                  child: SingleChildScrollView(
                                    key: ValueKey(_tool!),
                                    padding: _tool == RemixTool.text
                                        ? const EdgeInsets.fromLTRB(
                                            12,
                                            12,
                                            12,
                                            4,
                                          )
                                        : const EdgeInsets.symmetric(
                                            horizontal: 8,
                                          ),
                                    child: switch (_tool) {
                                      RemixTool.text => _textSheet(
                                        context,
                                        editing!,
                                      ),
                                      RemixTool.draw => SizedBox(
                                        height: _toolbarHeight,
                                        child: _drawPanel(context),
                                      ),
                                      RemixTool.crop => _cropPanel(context),
                                      null => const SizedBox.shrink(),
                                    },
                                  ),
                                ),
                              ),
                            if (_tool != null && editing == null)
                              const SizedBox(height: 6),
                            if (editing == null)
                              SizedBox(
                                height: 64,
                                child: Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceAround,
                                  children: [
                                    for (final (tool, icon, label) in [
                                      (RemixTool.text, Icons.title, t.text),
                                      (
                                        RemixTool.draw,
                                        Icons.brush_outlined,
                                        t.draw,
                                      ),
                                      (RemixTool.crop, Icons.crop, t.crop),
                                    ])
                                      Flexible(
                                        child: Semantics(
                                          selected: _tool == tool,
                                          child: TextButton(
                                            style: TextButton.styleFrom(
                                              minimumSize: const Size(64, 56),
                                              padding: EdgeInsets.zero,
                                            ),
                                            onPressed: _saving
                                                ? null
                                                : () => _switch(tool),
                                            child: Column(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Material(
                                                  elevation: 1,
                                                  shadowColor: Colors.black38,
                                                  shape: const CircleBorder(),
                                                  color: _tool == tool
                                                      ? colors.primary
                                                      : colors
                                                            .surfaceContainerHigh,
                                                  child: SizedBox.square(
                                                    dimension: 40,
                                                    child: Icon(
                                                      icon,
                                                      size: 23,
                                                      color: _tool == tool
                                                          ? colors.onPrimary
                                                          : colors.onSurface,
                                                    ),
                                                  ),
                                                ),
                                                Flexible(
                                                  child: FittedBox(
                                                    fit: BoxFit.scaleDown,
                                                    child: Text(
                                                      label,
                                                      style: const TextStyle(
                                                        fontSize: 13,
                                                        fontWeight:
                                                            FontWeight.w600,
                                                        color: Colors.white,
                                                        shadows: [
                                                          Shadow(blurRadius: 3),
                                                          Shadow(blurRadius: 2),
                                                          Shadow(blurRadius: 1),
                                                        ],
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ),
                      if ((_gestureHint?.isActive ?? false) &&
                          _tool == null &&
                          !_saveFailed &&
                          _captions.isNotEmpty)
                        const RemixGestureHint(),
                      if (_trashHovered case final hovered?)
                        Positioned(
                          bottom: keyboardOverlap + 8,
                          left: 0,
                          right: 0,
                          child: Center(
                            child: IgnorePointer(
                              child: Semantics(
                                label: t.remove_text,
                                child: SizedBox.square(
                                  key: _trash,
                                  dimension: 60,
                                  child: AnimatedScale(
                                    scale: hovered ? 1.4 : 1,
                                    duration:
                                        MediaQuery.disableAnimationsOf(
                                          context,
                                        )
                                        ? Duration.zero
                                        : Durations.short4,
                                    curve: Curves.easeOut,
                                    child: Center(
                                      child: DecoratedBox(
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          color: hovered
                                              ? colors.error
                                              : colors.inverseSurface,
                                        ),
                                        child: Padding(
                                          padding: const EdgeInsets.all(6),
                                          child: Icon(
                                            hovered
                                                ? Icons.delete
                                                : Icons.delete_outline,
                                            color: hovered
                                                ? colors.onError
                                                : colors.onInverseSurface,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
        ),
      ),
    );
  }

  // Keep the measured panel and IME client in place while dragging.
  Widget _toolPanel({required List<Widget> children}) => Visibility(
    visible: _trashHovered == null,
    maintainState: true,
    maintainAnimation: true,
    maintainSize: true,
    maintainFocusability: true,
    child: ExcludeFocusTraversal(
      excluding: _trashHovered != null,
      child: Column(
        key: _panel,
        mainAxisSize: MainAxisSize.min,
        children: children,
      ),
    ),
  );

  Widget _cropPanel(BuildContext context) {
    final t = context.t.image_text_editor;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          IconButton(
            tooltip: t.mirror,
            isSelected: _frame.mirror,
            icon: const Icon(Icons.flip),
            onPressed: () => setState(
              () => _frame = RemixFrame(_frame.crop, mirror: !_frame.mirror),
            ),
          ),
          TextButton(
            onPressed: () => setState(() => _frame = RemixFrame(_full)),
            child: Text(t.reset),
          ),
          FilledButton(onPressed: () => _switch(null), child: Text(t.apply)),
        ],
      ),
    );
  }

  static const _toolbarHeight = 52.0;

  void _previewColor(Color? color) {
    if (mounted && _choosingColor) setState(() => _colorPreview = color);
  }

  void _applyColor(Color color, {int? captionId}) {
    // Playback can fail before Flutter unmounts the originating palette.
    if (!mounted || !_choosingColor || _editingId != captionId) return;
    setState(() {
      if (captionId != null) {
        _updateCaption(captionId, (c) => c.copyWith(color: color));
      } else {
        _pen = (color: color, width: _pen.width);
      }
    });
  }

  Widget _drawPanel(BuildContext context) {
    final t = context.t.image_text_editor;
    if (_choosingColor) {
      return RemixColors(
        color: _colorPreview ?? _pen.color,
        onPreview: _previewColor,
        onBack: () => setState(() => _choosingColor = false),
        onChanged: _applyColor,
      );
    }
    return Row(
      children: [
        RemixColorButton(
          color: _pen.color,
          onPressed: () => setState(() => _choosingColor = true),
        ),
        Expanded(
          child: Semantics(
            label: t.thickness,
            child: Slider(
              min: 1,
              max: 32,
              value: _pen.width,
              onChanged: (width) =>
                  setState(() => _pen = (color: _pen.color, width: width)),
            ),
          ),
        ),
        ExcludeSemantics(
          child: SizedBox.square(
            dimension: 32,
            child: Center(
              child: DecoratedBox(
                key: const ValueKey('remix-stroke-size'),
                decoration: BoxDecoration(
                  color: _pen.color,
                  shape: BoxShape.circle,
                ),
                child: SizedBox.square(dimension: _pen.width),
              ),
            ),
          ),
        ),
        IconButton(
          tooltip: t.undo,
          icon: const Icon(Icons.undo),
          onPressed: _strokes.isEmpty
              ? null
              : () => setState(() => _redo.add(_strokes.removeLast())),
        ),
        IconButton(
          tooltip: t.redo,
          icon: const Icon(Icons.redo),
          onPressed: _redo.isEmpty
              ? null
              : () => setState(() => _strokes.add(_redo.removeLast())),
        ),
      ],
    );
  }

  Widget _textSheet(BuildContext context, ImageCaption caption) {
    final t = context.t.image_text_editor;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CallbackShortcuts(
          bindings: {
            const SingleActivator(
              LogicalKeyboardKey.delete,
              control: true,
              shift: true,
            ): () {
              if (_trashHovered == null) _removeCaption(caption.id);
            },
          },
          child: LayoutBuilder(
            builder: (context, constraints) => SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minWidth: constraints.maxWidth,
                ),
                child: IntrinsicWidth(
                  stepWidth: 1,
                  child: KurumiTextField(
                    controller: _text,
                    keyboardType: TextInputType.multiline,
                    textInputAction: TextInputAction.newline,
                    textAlign: TextAlign.left,
                    focusNode: _inputFocus,
                    decoration: InputDecoration(
                      hintText: t.text,
                      counterText: '',
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      border: const OutlineInputBorder(),
                    ),
                    textCapitalization: TextCapitalization.sentences,
                    minLines: 1,
                    maxLines: 2,
                    maxLength: 120,
                    scrollPadding: const EdgeInsets.all(4),
                    onTapOutside: (_) {},
                    onChanged: (text) => setState(
                      () => _updateCaption(
                        caption.id,
                        (c) => c.copyWith(text: text),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        SizedBox(
          height: _toolbarHeight,
          child: _choosingColor
              ? RemixColors(
                  color: _colorPreview ?? caption.color,
                  onPreview: _previewColor,
                  // Restoring focus after the dialog would reopen a dismissed IME.
                  onOpenCustom: () {
                    if (!_keyboardVisible) _inputFocus.unfocus();
                  },
                  onBack: () => setState(() => _choosingColor = false),
                  onChanged: (color) =>
                      _applyColor(color, captionId: caption.id),
                )
              : _textActions(caption),
        ),
      ],
    );
  }

  Widget _textActions(ImageCaption caption) {
    final t = context.t.image_text_editor;
    final picker = _picker;
    if (picker == null) {
      return Row(
        children: [
          Expanded(
            child: IconButton(
              tooltip: t.font,
              icon: const Icon(Icons.text_fields),
              onPressed: () => setState(() => _picker = _TextPicker.font),
            ),
          ),
          Expanded(
            child: IconButton(
              tooltip: t.background,
              icon: const Icon(Icons.chat_bubble_outline),
              onPressed: () => setState(() => _picker = _TextPicker.background),
            ),
          ),
          Expanded(
            child: _AlignmentButton(
              key: _alignment,
              inputFocus: _inputFocus,
              alignment: caption.alignment,
              onChanged: (alignment) {
                if (!mounted || _editingId != caption.id) return;
                setState(
                  () => _updateCaption(
                    caption.id,
                    (c) => c.copyWith(alignment: alignment),
                  ),
                );
              },
            ),
          ),
          Expanded(
            child: RemixColorButton(
              color: caption.color,
              onPressed: () => setState(() => _choosingColor = true),
            ),
          ),
        ],
      );
    }
    return Row(
      children: [
        IconButton(
          tooltip: MaterialLocalizations.of(context).backButtonTooltip,
          icon: const BackButtonIcon(),
          onPressed: () => setState(() => _picker = null),
        ),
        Expanded(
          child: RemixChoices(
            key: ValueKey(picker),
            child: switch (picker) {
              _TextPicker.font => _fontChoices(caption),
              _TextPicker.background => _backgroundChoices(caption),
            },
          ),
        ),
        if (picker == _TextPicker.background) ...[
          VerticalDivider(
            width: 12,
            thickness: 1,
            indent: 8,
            endIndent: 8,
            color: Theme.of(context).colorScheme.outline,
          ),
          _mirrorButton(caption, vertical: false),
          _mirrorButton(caption, vertical: true),
        ],
      ],
    );
  }

  Widget _fontChoices(ImageCaption caption) {
    final t = context.t.image_text_editor;
    return Row(
      spacing: 8,
      children: [
        for (final font in CaptionFont.values)
          ChoiceChip(
            label: Text(switch (font) {
              CaptionFont.sans => t.sans,
              CaptionFont.serif => t.serif,
              CaptionFont.mono => t.mono,
              CaptionFont.lilita => 'Lilita One',
              CaptionFont.cormorant => 'Cormorant Garamond Italic',
              _ => font.family,
            }, style: font.style),
            selected: caption.font == font,
            showCheckmark: false,
            onSelected: (_) => setState(
              () => _updateCaption(
                caption.id,
                (c) => c.copyWith(font: font),
              ),
            ),
          ),
      ],
    );
  }

  Widget _backgroundChoices(ImageCaption caption) {
    final t = context.t.image_text_editor;
    return Row(
      children: [
        for (final background in CaptionBackground.values)
          IconButton(
            tooltip: switch (background) {
              CaptionBackground.plain => t.plain,
              CaptionBackground.speech => t.speech,
              CaptionBackground.thought => t.thought,
              CaptionBackground.shout => t.shout,
              CaptionBackground.caption => t.caption,
            },
            style: IconButton.styleFrom(
              minimumSize: const Size.square(48),
              backgroundColor: caption.background == background
                  ? Theme.of(context).colorScheme.primaryContainer
                  : null,
            ),
            isSelected: caption.background == background,
            icon: background == CaptionBackground.plain
                ? const Icon(Icons.format_clear)
                : CustomPaint(
                    size: const Size(32, 28),
                    painter: CaptionBackgroundPreview(
                      background,
                    ),
                  ),
            onPressed: () => setState(() {
              _updateCaption(
                caption.id,
                (c) => c.copyWith(
                  background: background,
                ),
              );
            }),
          ),
      ],
    );
  }

  Widget _mirrorButton(ImageCaption caption, {required bool vertical}) {
    final t = context.t.image_text_editor;
    final enabled = caption.background != CaptionBackground.plain;
    final selected =
        enabled &&
        (vertical
            ? caption.mirrorBackgroundVertical
            : caption.mirrorBackground);
    return IconButton(
      tooltip: vertical ? t.mirror_background_vertical : t.mirror_background,
      isSelected: selected,
      style: IconButton.styleFrom(
        backgroundColor: selected
            ? Theme.of(context).colorScheme.primaryContainer
            : null,
      ),
      icon: RotatedBox(
        quarterTurns: vertical ? 1 : 0,
        child: const Icon(Icons.flip),
      ),
      onPressed: !enabled
          ? null
          : () => setState(
              () => _updateCaption(
                caption.id,
                (c) => vertical
                    ? c.copyWith(
                        mirrorBackgroundVertical: !c.mirrorBackgroundVertical,
                      )
                    : c.copyWith(mirrorBackground: !c.mirrorBackground),
              ),
            ),
    );
  }
}
