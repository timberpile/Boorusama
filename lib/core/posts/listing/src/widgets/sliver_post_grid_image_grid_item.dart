import '../../../../selection/selection_input.dart';

// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:foundation/foundation.dart';
import 'package:foundation/widgets.dart';
import 'package:kurumi/material.dart';
import 'package:selection_mode/selection_mode.dart';

// Project imports:
import '../../../../boorus/engine/providers.dart';
import '../../../../configs/config/providers.dart';
import '../../../../configs/config/types.dart';
import '../../../../configs/gesture/types.dart';
import '../../../../settings/providers.dart';
import '../../../post/tags.dart';
import '../../../post/types.dart';
import '../../../post/widgets.dart';
import '../types/image_list_type.dart';

class BlockOverlayItem {
  const BlockOverlayItem({
    required this.overlay,
    this.onTap,
  });

  final VoidCallback? onTap;
  final Widget overlay;
}

class SliverPostGridImageGridItem<T extends Post> extends ConsumerWidget {
  const SliverPostGridImageGridItem({
    required this.post,
    required this.index,
    required this.quickActionButton,
    required this.autoScrollOptions,
    required this.onTap,
    required this.image,
    required this.score,
    required this.multiSelectEnabled,
    required this.config,
    super.key,
    this.blockOverlay,
    this.leadingIcons,
    this.selectionEnabled = true,
    this.canHandleGesture,
    this.showRelatedBadge = true,
    this.title,
  });

  final T post;
  final int index;
  final Widget? quickActionButton;
  final AutoScrollOptions? autoScrollOptions;
  final VoidCallback? onTap;
  final Widget image;
  final int? score;
  final BlockOverlayItem? blockOverlay;
  final bool multiSelectEnabled;
  final bool selectionEnabled;
  final bool Function()? canHandleGesture;
  final bool showRelatedBadge;
  final List<Widget>? leadingIcons;
  final BooruConfigAuth config;
  final String? title;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final overlay = blockOverlay;
    final hideOverlay = multiSelectEnabled;

    final booruRepo = ref.watch(booruRepoProvider(config));
    final gestures = ref.watchPostGestures?.preview;
    final longPressOpensMenu = ref.watch(postGridLongPressOpensMenuProvider);

    final imageBorderRadius = ref.watch(
      imageListingSettingsProvider.select(
        (value) => value.imageBorderRadius,
      ),
    );

    final showScoresInGrid = ref.watch(
      imageListingSettingsProvider.select(
        (value) => value.showScoresInGrid,
      ),
    );

    final scoreWidget = showScoresInGrid
        ? score.toOption().fold(
            () => null,
            (s) => s == 0 ? null : ImageScoreWidget(score: s),
          )
        : null;

    final imageListType = ref.watch(
      imageListingSettingsProvider.select((v) => v.imageListType),
    );

    return GestureDetector(
      onLongPress: !selectionEnabled || multiSelectEnabled || longPressOpensMenu
          ? null
          : () {
              final action = gestures?.longPress;
              if (action == kDisabledAction) return;
              if (canHandleGesture?.call() == false) return;
              if (action == null ||
                  action == kSelectAction ||
                  action == kDefaultAction) {
                final selection = SelectionMode.of(context);
                selection.enable(initialSelected: [index]);
              } else if (booruRepo != null) {
                booruRepo.handlePostGesture(ref, action, post);
              }
            },
      child: Stack(
        children: [
          ImageGridItem(
            leadingIcons: leadingIcons,
            title: title,
            borderRadius: BorderRadius.circular(imageBorderRadius),
            isGif: post.showsGifBadge,
            isAI: post.isAI,
            hideOverlay: hideOverlay,
            quickActionButton: quickActionButton,
            autoScrollOptions: autoScrollOptions,
            splashColor: multiSelectEnabled ? Colors.transparent : null,
            onTap: () {
              if (canHandleGesture?.call() == false) return;
              // A non-selectable tile has a display index, not a selection slot.
              if (selectionEnabled) {
                if (handleSelectionTap(context, index)) return;
              }
              // Close can end selection between pointer down and repaint.
              if (multiSelectEnabled) return;
              if (gestures.canTap && booruRepo != null) {
                booruRepo.handlePostGesture(ref, gestures?.tap, post);
              } else {
                onTap?.call();
              }
            },
            image: image,
            isAnimated: post.showsAnimatedBadge,
            isTranslated: post.isTranslated,
            hasComments: post.hasComment,
            hasParentOrChildren:
                showRelatedBadge &&
                !ref.watch(
                  settingsProvider.select((s) => s.groupRelatedPosts),
                ) &&
                (post.hasParent || post.hasParentOrChildren),
            hasSound: post.hasSound,
            duration: post.duration,
            scoreWidget: scoreWidget,
          ),
          if (overlay != null && !multiSelectEnabled) ...[
            Positioned.fill(
              child: InkWell(
                highlightColor: Colors.transparent,
                splashFactory: FasterInkSplash.splashFactory,
                splashColor: Colors.black38,
                onTap: blockOverlay?.onTap,
              ),
            ),
            if (imageListType == ImageListType.masonry)
              Positioned.fill(
                child: Center(
                  child: overlay.overlay,
                ),
              )
            else
              Align(
                child: overlay.overlay,
              ),
          ],
        ],
      ),
    );
  }
}
