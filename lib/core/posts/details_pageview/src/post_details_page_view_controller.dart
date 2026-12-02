// Dart imports:
import 'dart:async';

// Package imports:
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

// Project imports:
import '../../../../foundation/mobile.dart';
import '../../slideshow/types.dart';
import 'constants.dart';

// Dart imports:
// ignore_for_file: prefer_int_literals

class PostDetailsPageViewController extends ChangeNotifier {
  PostDetailsPageViewController({
    required this.initialPage,
    required this.totalPage,
    required this.checkIfLargeScreen,
    this.disableAnimation = false,
    this.initialHideOverlay = false,
    bool hoverToControlOverlay = false,
    this.maxSize = 0.7,
    this.thresholdSizeToExpand = 0.02,
    SlideshowOptions slideshowOptions = const SlideshowOptions(),
    this.onBeforeSlideshowAdvance,
  }) : currentPage = ValueNotifier(initialPage),
       overlay = ValueNotifier(!initialHideOverlay),
       bottomSheet = ValueNotifier(!initialHideOverlay),
       hoverToControlOverlay = ValueNotifier(hoverToControlOverlay),
       sheetState = ValueNotifier(SheetState.collapsed),
       _initialSlideshowOptions = slideshowOptions;

  final int initialPage;
  int totalPage;
  final bool initialHideOverlay;
  final double maxSize;
  final double thresholdSizeToExpand;
  final bool disableAnimation;
  final SlideshowOptions _initialSlideshowOptions;
  final SlideshowAdvanceCallback? onBeforeSlideshowAdvance;

  // Use for large screen when details is on the side to prevent spamming
  Timer? _debounceTimer;

  late final _pageController = PageController(
    initialPage: initialPage,
  );
  final _sheetController = DraggableScrollableController();
  late final _slideshowController = SlideshowController(
    onNavigateToPage: createDefaultSlideshowNavigateCallback(_pageController),
    options: _initialSlideshowOptions,
    onBeforeAdvance: onBeforeSlideshowAdvance,
  );

  final bool Function() checkIfLargeScreen;

  int get page => currentPage.value;
  // Interaction checkpoints are short-lived conveniences for nearby entries.
  bool retainsStateFor(int index) => (index - page).abs() <= 2;

  Iterable<int> get retainedStatePages sync* {
    for (
      var index = (page - 2).clamp(0, totalPage);
      index < (page + 3).clamp(0, totalPage);
      index++
    ) {
      yield index;
    }
  }

  var detailsAvailable = true;
  bool get detailsPreferred => sheetState.value.isExpanded;
  bool get isExpanded => detailsAvailable && detailsPreferred;

  PageController get pageController => _pageController;
  DraggableScrollableController get sheetController => _sheetController;
  SlideshowController get slideshowController => _slideshowController;

  AnimationController? _overlayAnimController;
  AnimationController? _bottomSheetAnimController;

  SlideshowOptions get slideshowOptions => _slideshowController.options;
  set slideshowOptions(SlideshowOptions value) {
    _slideshowController.options = value;
  }

  late final ValueNotifier<SheetState> sheetState;
  late final ValueNotifier<int> currentPage;
  late final ValueNotifier<bool> overlay;
  late final ValueNotifier<bool> bottomSheet;
  late final ValueNotifier<bool> hoverToControlOverlay;

  late final verticalPosition = ValueNotifier(0.0);
  late final displacement = ValueNotifier(0.0);
  late final animating = ValueNotifier(false);
  late final sheetMaxSize = ValueNotifier(maxSize);
  late final precisePage = ValueNotifier<double?>(initialPage.toDouble());

  final swipe = ValueNotifier(true);
  final canPull = ValueNotifier(true);
  final pulling = ValueNotifier(false);
  final zoom = ValueNotifier(false);
  final freestyleMoveOffset = ValueNotifier(Offset.zero);
  final freestyleMoving = ValueNotifier(false);
  Object? _dismissGestureOwner;
  Object? _modeTransitionOwner;
  var _disposed = false;

  void beginDismissGesture(Object owner) {
    _dismissGestureOwner = owner;
    freestyleMoving.value = true;
  }

  void endDismissGesture(Object owner) {
    if (!identical(_dismissGestureOwner, owner)) return;
    _dismissGestureOwner = null;
    _clearDismissGesture();
  }

  // A Page can unmount during a route transition while the widget tree is
  // locked. Release ownership immediately, but notify surviving listeners
  // only after the teardown frame has finished.
  void abandonDismissGesture(Object owner, {VoidCallback? onReleased}) {
    if (!identical(_dismissGestureOwner, owner)) return;
    _dismissGestureOwner = null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_disposed && _dismissGestureOwner == null) {
        _clearDismissGesture();
        onReleased?.call();
      }
    });
  }

  void beginModeTransition(Object owner) {
    _modeTransitionOwner = owner;
    animating.value = true;
  }

  void endModeTransition(Object owner) {
    if (!identical(_modeTransitionOwner, owner)) return;
    _modeTransitionOwner = null;
    animating.value = false;
  }

  void abandonModeTransition(Object owner) {
    if (!identical(_modeTransitionOwner, owner)) return;
    _modeTransitionOwner = null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_disposed && _modeTransitionOwner == null) animating.value = false;
    });
  }

  void _clearDismissGesture() {
    freestyleMoving.value = false;
    freestyleMoveOffset.value = Offset.zero;
  }

  final isItemPushed = ValueNotifier(false);
  final forceHideOverlay = ValueNotifier(false);
  final forceHideBottomSheet = ValueNotifier(false);
  // Measured visible preview, including any system padding in its content.
  final bottomObstruction = ValueNotifier(0.0);
  final cooldown = ValueNotifier(false);
  final keyboardShortcutsEnabled = ValueNotifier(true);
  final presentationProgress = ValueNotifier(0.0);
  final videoGeometry = ValueNotifier<Map<int, Size>>(const {});

  void setVideoAspectRatio(int index, double ratio) {
    if (_disposed || !ratio.isFinite || ratio <= 0) return;
    final size = Size(ratio, 1);
    if (videoGeometry.value[index] == size) return;
    videoGeometry.value = {
      for (final entry in videoGeometry.value.entries)
        if (retainsStateFor(entry.key)) entry.key: entry.value,
      index: size,
    };
  }

  var previouslyForcedShowUIByDrag = false;

  /// The mounted occurrence owns its Details scroll position.
  VoidCallback? scrollDetailsToTop;

  void attachOverlayAnimController(AnimationController? controller) {
    _overlayAnimController = controller;

    if (Kurumi.enableHeroTransition) {
      if (!initialHideOverlay) {
        _showOverlayAnim(
          animationDelay: const Duration(milliseconds: 150),
        );
      } else {
        _hideOverlayAnim();
      }
    } else {
      if (!initialHideOverlay) {
        controller?.value = 1.0;
      } else {
        controller?.value = 0.0;
      }
    }
  }

  void attachBottomSheetAnimController(AnimationController? controller) {
    _bottomSheetAnimController = controller;

    if (Kurumi.enableHeroTransition) {
      if (!initialHideOverlay) {
        _showBottomSheetAnim(
          animationDelay: const Duration(milliseconds: 150),
        );
      } else {
        _hideBottomSheetAnim();
      }
    } else {
      if (!initialHideOverlay) {
        controller?.value = 1.0;
      } else {
        controller?.value = 0.0;
      }
    }
  }

  void detachOverlayAnimController() {
    _overlayAnimController = null;
  }

  void detachBottomSheetAnimController() {
    _bottomSheetAnimController = null;
  }

  void enableHoverToControlOverlay() {
    hoverToControlOverlay.value = true;
  }

  void disableHoverToControlOverlay() {
    hoverToControlOverlay.value = false;

    // if overlay is hidden, show it
    if (!overlay.value) {
      showOverlay();
    }
  }

  void showOverlay({
    bool includeSystemStatus = true,
  }) {
    if (overlay.value) return;

    overlay.value = true;

    _showOverlayAnim();

    if (includeSystemStatus) {
      showSystemStatus();
    }
  }

  void hideOverlay({
    bool includeSystemStatus = true,
  }) {
    // ignore if overlay is already hidden
    if (!overlay.value) return;

    overlay.value = false;

    _hideOverlayAnim();

    if (includeSystemStatus) {
      hideSystemStatus();
    }
  }

  void _showOverlayAnim({
    Duration? animationDelay,
  }) {
    if (!disableAnimation) {
      if (animationDelay != null) {
        Future.delayed(
          animationDelay,
          () {
            _overlayAnimController?.forward();
          },
        );
      } else {
        _overlayAnimController?.forward();
      }
    } else {
      forceHideOverlay.value = false;
    }
  }

  void showBottomSheet({
    Duration? animationDelay,
  }) {
    if (bottomSheet.value) return;

    bottomSheet.value = true;

    _showBottomSheetAnim(
      animationDelay: animationDelay,
    );
  }

  void _showBottomSheetAnim({
    Duration? animationDelay,
  }) {
    if (!disableAnimation) {
      if (animationDelay != null) {
        Future.delayed(
          animationDelay,
          () {
            _bottomSheetAnimController?.forward();
          },
        );
      } else {
        _bottomSheetAnimController?.forward();
      }
    } else {
      forceHideBottomSheet.value = false;
    }
  }

  void hideBottomSheet() {
    if (!bottomSheet.value) return;

    bottomSheet.value = false;

    _hideBottomSheetAnim();
  }

  void _hideBottomSheetAnim() {
    if (!disableAnimation) {
      _bottomSheetAnimController?.reverse();
    } else {
      forceHideBottomSheet.value = true;
    }
  }

  void _hideOverlayAnim() {
    if (!disableAnimation) {
      _overlayAnimController?.reverse();
    } else {
      forceHideOverlay.value = true;
    }
  }

  void toggleOverlay({
    bool includeSystemStatus = true,
  }) {
    if (isExpanded) return;
    final oldValue = overlay.value;

    if (oldValue) {
      hideOverlay(
        includeSystemStatus: includeSystemStatus,
      );
      hideBottomSheet();
    } else {
      showOverlay(
        includeSystemStatus: includeSystemStatus,
      );
      showBottomSheet();
    }
  }

  void showAllUI({bool immediately = false}) {
    showOverlay();
    showBottomSheet();
    if (immediately) {
      _overlayAnimController?.value = 1;
      _bottomSheetAnimController?.value = 1;
      forceHideOverlay.value = false;
      forceHideBottomSheet.value = false;
    }
  }

  void hideAllUI({bool immediately = false}) {
    if (overlay.value) hideOverlay();
    if (bottomSheet.value) hideBottomSheet();
    if (immediately) {
      _overlayAnimController?.value = 0;
      _bottomSheetAnimController?.value = 0;
      forceHideOverlay.value = disableAnimation;
      forceHideBottomSheet.value = disableAnimation;
    }
  }

  void dragUpdate(DragUpdateDetails details) {
    if (isExpanded) return;

    final dy = details.delta.dy;
    verticalPosition.value = verticalPosition.value + dy;

    freestyleMoving.value = verticalPosition.value > 0;

    if (freestyleMoving.value) {
      hideOverlay(
        includeSystemStatus: false,
      );
      hideBottomSheet();
    } else {
      // This is needed to prevent showing the UI when it is previously hidden
      if (!bottomSheet.value && !overlay.value) {
        previouslyForcedShowUIByDrag = true;
      }
      showOverlay();
    }

    if (verticalPosition.value < 0) {
      hideBottomSheet();
    }
  }

  Future<void> dragEnd() async {
    final size = sheetController.size;

    if (size > thresholdSizeToExpand) {
      unawaited(expandToSnapPoint());

      return;
    }

    final threshold = _sheetController.sizeToPixels(thresholdSizeToExpand);

    if (verticalPosition.value.abs() <= threshold) {
      // Animate back to original position
      await resetSheet(
        duration: const Duration(milliseconds: 150),
      );
    } else {
      verticalPosition.value = 0.0;
    }

    if (previouslyForcedShowUIByDrag) {
      previouslyForcedShowUIByDrag = false;
      hideOverlay();
    } else {
      showBottomSheet();
    }
  }

  void jumpToPage(int page) {
    _pageController.jumpToPage(page);
  }

  Future<void> nextPage({
    Duration? duration,
    Curve? curve,
  }) async {
    final nextPage = page + 1;

    if (duration == Duration.zero) {
      jumpToPage(nextPage);
      return;
    }

    return animateToPage(
      nextPage,
      duration: duration,
      curve: curve,
    );
  }

  Future<void> previousPage({
    Duration? duration,
    Curve? curve,
  }) async {
    final prevPage = page - 1;

    if (duration == Duration.zero) {
      jumpToPage(prevPage);
      return;
    }

    return animateToPage(
      page - 1,
      duration: duration,
      curve: curve,
    );
  }

  Future<void> animateToPage(
    int page, {
    Duration? duration,
    Curve? curve,
  }) => _pageController.animateToPage(
    page,
    duration: duration ?? const Duration(milliseconds: 300),
    curve: curve ?? Curves.easeInOut,
  );

  Future<void> resetSheet({
    Duration? duration,
    Curve? curve,
  }) async {
    verticalPosition.value = 0;
    setDisplacement(0);
    hideAllUI();
    sheetState.value = SheetState.hidden;
  }

  Future<void> expandToFullSheetSize() async {
    await expandToSnapPoint();
  }

  Future<void> expandToSnapPoint() async {
    if (!detailsAvailable || detailsPreferred) return;
    zoom.value = false;
    enableAllSwiping();
    verticalPosition.value = 0;
    sheetState.value = SheetState.expanded;
    showOverlay();
    hideBottomSheet();
  }

  void disableAllSwiping() {
    swipe.value = false;
    canPull.value = false;
  }

  void enableAllSwiping() {
    swipe.value = true;
    canPull.value = true;
  }

  void enableKeyboardShortcuts() {
    keyboardShortcutsEnabled.value = true;
  }

  void disableKeyboardShortcuts() {
    keyboardShortcutsEnabled.value = false;
  }

  void setDisplacement(double value) {
    displacement.value = value;
    isItemPushed.value = value > 0;
  }

  Future<void> toggleExpanded(
    double longestSide,
    Future<void> Function() anim,
  ) async {
    void setSheetState() {
      sheetState.value = switch (sheetState.value) {
        SheetState.collapsed => SheetState.expanded,
        SheetState.expanded => SheetState.hidden,
        SheetState.hidden => SheetState.expanded,
      };
    }

    if (sheetState.value.isExpanded) {
      sheetMaxSize.value = maxSize;
      setDisplacement(0.0);
    } else {
      setDisplacement(maxSize * longestSide);
    }

    await anim();

    setSheetState();
  }

  void onTransformationChanged(KurumiTransformationDetails details) {
    if (isExpanded) return;
    synchronizeZoom(details.isZoomed);
  }

  void synchronizeZoom(bool isZoomed) {
    // ignore same value
    if (zoom.value == isZoomed) return;

    zoom.value = isZoomed;
    if (isZoomed) {
      disableAllSwiping();
    } else {
      enableAllSwiping();
    }
  }

  void restoreSystemStatus() {
    showSystemStatus();
  }

  Future<void> startSlideshow() async {
    final isLargeScreen = checkIfLargeScreen();

    // if in expanded mode, exit expanded mode first
    if (isExpanded) {
      if (!isLargeScreen) {
        await resetSheet();

        const maxWaitTime = Duration(seconds: 2);
        final startTime = DateTime.now();

        // wait for sheet to be fully collapsed with timeout
        while (sheetState.value != SheetState.hidden) {
          if (DateTime.now().difference(startTime) > maxWaitTime) {
            // Timeout reached, force the state
            sheetState.value = SheetState.hidden;
            break;
          }
          await Future.delayed(const Duration(milliseconds: 50));
        }
      } else {
        sheetState.value = SheetState.hidden;
      }
    }

    hideAllUI();

    _slideshowController.start(
      page,
      totalPage,
    );
  }

  void stopSlideshow({bool restoreUI = true}) {
    if (restoreUI && !initialHideOverlay) {
      showAllUI();
    }

    _slideshowController.stop();
  }

  void _cancelCooldown() {
    _debounceTimer?.cancel();
    _debounceTimer = null;
    cooldown.value = false;
  }

  void startCooldownTimer([
    Duration? duration,
  ]) {
    _cancelCooldown();

    cooldown.value = true;
    _debounceTimer = Timer(
      duration ?? kDefaultCooldownDuration,
      () {
        cooldown.value = false;
      },
    );
  }

  @override
  void dispose() {
    _disposed = true;
    _slideshowController.dispose();
    _cancelCooldown();

    _pageController.dispose();
    _sheetController.dispose();

    currentPage.dispose();
    overlay.dispose();
    hoverToControlOverlay.dispose();
    sheetState.dispose();
    verticalPosition.dispose();
    displacement.dispose();
    animating.dispose();
    sheetMaxSize.dispose();
    precisePage.dispose();
    swipe.dispose();
    canPull.dispose();
    pulling.dispose();
    zoom.dispose();
    freestyleMoveOffset.dispose();
    freestyleMoving.dispose();
    isItemPushed.dispose();
    forceHideOverlay.dispose();
    forceHideBottomSheet.dispose();
    bottomObstruction.dispose();
    keyboardShortcutsEnabled.dispose();
    presentationProgress.dispose();
    videoGeometry.dispose();

    super.dispose();
  }
}

enum SheetState {
  /// When the sheet is completely expanded
  expanded,

  /// When the sheet haven't expanded yet
  collapsed,

  /// When the sheet has exanded once and then collapsed
  hidden,
}

extension SheetExpansionStateX on SheetState {
  bool get isExpanded => this == SheetState.expanded;
}
