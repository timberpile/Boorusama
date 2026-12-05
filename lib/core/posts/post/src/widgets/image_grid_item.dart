// Package imports:
import 'package:foundation/widgets.dart';
import 'package:intl/intl.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:scroll_to_index/scroll_to_index.dart';

// Project imports:
import '../../../../themes/theme/types.dart';
import '../../../../videos/player/widgets.dart';
import '../../../../widgets/widgets.dart';
import 'image_overlay_icon.dart';
import 'thumbnail_overlay.dart';

class AutoScrollOptions {
  const AutoScrollOptions({
    required this.controller,
    required this.index,
  });

  final AutoScrollController controller;
  final int index;
}

class ImageGridItem extends StatelessWidget {
  const ImageGridItem({
    required this.image,
    super.key,
    this.onTap,
    this.isAnimated,
    this.hasComments,
    this.hasParentOrChildren,
    this.isTranslated,
    this.autoScrollOptions,
    this.hideOverlay = false,
    this.duration,
    this.hasSound,
    this.scoreWidget,
    this.isAI = false,
    this.isGif = false,
    this.quickActionButton,
    this.borderRadius,
    this.leadingIcons,
    this.splashColor,
    this.allowImageActions = false,
    this.title,
    this.captionVerticalPadding = 4,
    this.captionHeight,
  });

  final AutoScrollOptions? autoScrollOptions;
  final void Function()? onTap;
  final Widget image;

  final bool? isAnimated;
  final bool? hasComments;
  final bool? hasParentOrChildren;
  final bool? isTranslated;
  final bool hideOverlay;
  final double? duration;
  final bool? hasSound;
  final Widget? scoreWidget;
  final bool isAI;
  final bool isGif;
  final Widget? quickActionButton;
  final BorderRadius? borderRadius;
  final List<Widget>? leadingIcons;
  final Color? splashColor;
  final bool allowImageActions;
  final String? title;
  final double captionVerticalPadding;
  final double? captionHeight;

  static const _captionHorizontalPadding = 4.0;
  static const _captionMaxLines = 2;

  static double captionExtent(
    BuildContext context, {
    double verticalPadding = 4,
  }) {
    final painter = TextPainter(
      text: TextSpan(
        text: 'M',
        style: Kurumi.themeOf(context).textTheme.labelSmall,
      ),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final extent =
        (painter.preferredLineHeight * _captionMaxLines).ceilToDouble() +
        verticalPadding * 2;
    painter.dispose();
    return extent;
  }

  static double captionExtentForTitles(
    BuildContext context,
    Iterable<String?> titles, {
    required double width,
    required double verticalPadding,
  }) {
    final style = DefaultTextStyle.of(context).style.merge(
      Kurumi.themeOf(context).textTheme.labelSmall,
    );
    final textWidth = (width - _captionHorizontalPadding * 2).clamp(
      0.0,
      double.infinity,
    );
    final painter = TextPainter(
      maxLines: _captionMaxLines,
      ellipsis: '…',
      locale: Localizations.maybeLocaleOf(context),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    );
    var height = 0.0;
    for (final title in titles) {
      final caption = title?.trim();
      if (caption == null || caption.isEmpty) continue;
      painter
        ..text = TextSpan(text: caption, style: style)
        ..layout(maxWidth: textWidth);
      if (painter.height > height) height = painter.height;
    }
    painter.dispose();
    return height == 0 ? 0 : height.ceilToDouble() + verticalPadding * 2;
  }

  @override
  Widget build(BuildContext context) {
    return ConditionalParentWidget(
      condition: autoScrollOptions != null,
      conditionalBuilder: (child) => AutoScrollTag(
        index: autoScrollOptions!.index,
        controller: autoScrollOptions!.controller,
        key: ValueKey(autoScrollOptions!.index),
        child: child,
      ),
      child: Material(
        color: Colors.transparent,
        child: _withCaption(
          context,
          Stack(
            children: [
              _buildImage(context),
              Positioned.fill(
                child: LayoutBuilder(
                  builder: (context, tileConstraints) => Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Bound metadata without clipping the quick-action burst.
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          maxHeight: tileConstraints.maxHeight,
                        ),
                        child: ClipRect(
                          child: Padding(
                            padding: const EdgeInsets.only(top: 1, left: 1),
                            child: _buildOverlayIcon(context),
                          ),
                        ),
                      ),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.all(4),
                          child: LayoutBuilder(
                            builder: (context, constraints) => Row(
                              children: [
                                if (scoreWidget != null)
                                  ConstrainedBox(
                                    constraints: BoxConstraints(
                                      maxWidth: constraints.maxWidth,
                                    ),
                                    child: ClipRect(
                                      child: Align(
                                        widthFactor: 1,
                                        alignment: Alignment.bottomLeft,
                                        child: scoreWidget,
                                      ),
                                    ),
                                  ),
                                Expanded(
                                  child: Padding(
                                    padding: EdgeInsets.only(
                                      left: scoreWidget == null ? 0 : 4,
                                    ),
                                    child: Align(
                                      alignment: Alignment.bottomRight,
                                      child: hideOverlay
                                          ? null
                                          : quickActionButton,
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
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _withCaption(BuildContext context, Widget thumbnail) {
    final caption = title?.trim();
    final hasCaption = caption != null && caption.isNotEmpty;
    if (!hasCaption && (captionHeight ?? 0) == 0) return thumbnail;
    return LayoutBuilder(
      builder: (context, constraints) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (constraints.hasBoundedHeight)
            Expanded(child: thumbnail)
          else
            thumbnail,
          SizedBox(
            height:
                captionHeight ??
                captionExtent(context, verticalPadding: captionVerticalPadding),
            child: hasCaption
                ? InkWell(
                    onTap: onTap,
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: _captionHorizontalPadding,
                        vertical: captionVerticalPadding,
                      ),
                      child: Text(
                        caption,
                        style: Kurumi.themeOf(context).textTheme.labelSmall,
                        maxLines: _captionMaxLines,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  )
                : null,
          ),
        ],
      ),
    );
  }

  Widget _buildOverlayIcon(BuildContext context) {
    final duration = this.duration;

    return IgnorePointer(
      child: Padding(
        padding: const EdgeInsets.all(2),
        child: Wrap(
          spacing: 1,
          children: [
            for (final icon in leadingIcons ?? <Widget>[])
              ThumbnailOverlayBox(child: icon),
            if (isGif)
              const ImageOverlayIcon(
                icon: Symbols.gif,
                size: ThumbnailOverlayDimensions.extent,
              )
            else if (isAnimated ?? false)
              if (duration == null || duration < 0)
                const ImageOverlayIcon(
                  icon: Symbols.play_circle,
                )
              else
                VideoPlayDurationIcon(
                  duration: duration,
                  hasSound: hasSound,
                ),
            if (isTranslated ?? false)
              const ImageOverlayIcon(icon: Symbols.g_translate),
            if (hasComments ?? false)
              const ImageOverlayIcon(icon: Symbols.comment),
            if (hasParentOrChildren ?? false)
              const ImageOverlayIcon(icon: Symbols.photo_library),
            if (isAI)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                height: ThumbnailOverlayDimensions.extent,
                decoration: BoxDecoration(
                  color: context.extendedColorScheme.surfaceContainerOverlayDim,
                  borderRadius: const BorderRadius.all(Radius.circular(4)),
                ),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    'AI',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: context
                          .extendedColorScheme
                          .onSurfaceContainerOverlayDim,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildImage(BuildContext context) {
    final tapTarget = Material(
      color: Colors.transparent,
      child: InkWell(
        focusColor: Kurumi.themeOf(context).colorScheme.primary.withAlpha(50),
        highlightColor: Colors.transparent,
        splashFactory: FasterInkSplash.splashFactory,
        splashColor: splashColor ?? Colors.black38,
        onTap: onTap,
        child: allowImageActions ? image : null,
      ),
    );
    // A child action such as Retry needs to receive taps before navigation.
    return allowImageActions
        ? tapTarget
        : Stack(
            children: [
              image,
              Positioned.fill(child: tapTarget),
            ],
          );
  }
}

class ImageScoreWidget extends StatelessWidget {
  const ImageScoreWidget({
    required this.score,
    super.key,
  });

  final int score;

  @override
  Widget build(BuildContext context) {
    if (score == 0) return const SizedBox.shrink();

    return Container(
      constraints: const BoxConstraints(minWidth: 28),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      decoration: const BoxDecoration(
        color: Colors.black54,
        borderRadius: BorderRadius.all(Radius.circular(8)),
      ),
      child: Text(
        NumberFormat.compact().format(score),
        maxLines: 1,
        softWrap: false,
        overflow: TextOverflow.ellipsis,
        textAlign: TextAlign.center,
        style: TextStyle(
          color: switch (score) {
            > 0 => context.colors.upvoteColor,
            < 0 => context.colors.downvoteColor,
            _ => Colors.white,
          },
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}
