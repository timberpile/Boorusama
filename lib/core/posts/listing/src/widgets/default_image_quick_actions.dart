// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';
import 'package:material_symbols_icons/symbols.dart';

// Project imports:
import '../../../../boorus/engine/providers.dart';
import '../../../../configs/config/providers.dart';
import '../../../../configs/config/types.dart';
import '../../../../configs/listing/providers.dart';
import '../../../../configs/listing/types.dart';
import '../../../../downloads/downloader/providers.dart';
import '../../../../routers/routers.dart';
import '../../../details_parts/widgets.dart';
import '../../../post/src/widgets/thumbnail_overlay.dart';
import '../../../post/types.dart';

class DefaultImagePreviewQuickActions extends ConsumerWidget {
  const DefaultImagePreviewQuickActions({
    required this.post,
    required this.config,
    super.key,
    this.defaultActionButton,
  });
  final Post post;
  final BooruConfigAuth config;
  final Widget? defaultActionButton;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final builder = ref.watch(booruBuilderProvider(config));
    final actions = ref.watch(thumbnailActionsProvider);
    final artist = (post.artistTags?.isNotEmpty ?? false)
        ? chooseArtistTag(post.artistTags!)
        : null;
    final isPublicActor = config.anonymousReadScope != null;
    final buttons = <Widget>[];
    for (final action in actions.actions) {
      final button = switch (action) {
        ThumbnailAction.defaultAction =>
          isPublicActor
              ? null
              : defaultActionButton ??
                    builder?.quickFavoriteButtonBuilder?.call(
                      context,
                      ref,
                      post,
                    ),
        ThumbnailAction.bookmark => _CompactActionBackground(
          diameter: 33,
          child: KurumiTooltip(
            message: context.t.post.action.bookmark,
            child: BookmarkPostLikeButtonButton(post: post),
          ),
        ),
        ThumbnailAction.download when !isPublicActor =>
          _CompactActionBackground(
            diameter: 32,
            child: _ThumbnailDownloadButton(post: post, config: config),
          ),
        ThumbnailAction.download => null,
        ThumbnailAction.artist =>
          isPublicActor || artist == null
              ? null
              : _CompactActionBackground(
                  diameter: 32,
                  child: IconButton(
                    padding: const EdgeInsets.all(4),
                    tooltip: '${context.t.post.action.view_artist}: $artist',
                    onPressed: () => goToArtistPage(ref, artist),
                    icon: const Icon(Symbols.person),
                  ),
                ),
      };
      if (button != null) {
        buttons.add(KeyedSubtree(key: ValueKey(action), child: button));
      }
    }
    return ThumbnailActionGroup(children: buttons);
  }
}

class _ThumbnailDownloadButton extends ConsumerWidget {
  const _ThumbnailDownloadButton({required this.post, required this.config});

  final Post post;
  final BooruConfigAuth config;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notifier = ref.watch(
      downloadNotifierProvider(
        ref.watch(
          downloadNotifierParamsProvider((
            config,
            ref.watchConfigDownload,
          )),
        ),
      ).notifier,
    );

    return IconButton(
      padding: const EdgeInsets.all(4),
      tooltip: context.t.download.download,
      onPressed: () => notifier.download(post),
      icon: const Icon(Symbols.download),
    );
  }
}

class _CompactActionBackground extends StatelessWidget {
  const _CompactActionBackground({required this.diameter, required this.child});

  final double diameter;
  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
    alignment: Alignment.center,
    children: [
      Container(
        width: diameter,
        height: diameter,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: context.extendedColorScheme.surfaceContainerOverlay,
        ),
      ),
      child,
    ],
  );
}

/// The parent supplies the space left after reserving grid overlays.
class ThumbnailActionGroup extends StatelessWidget {
  const ThumbnailActionGroup({required this.children, super.key});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      const extent = 33.0;
      const gap = 4.0;
      if (constraints.maxWidth < extent ||
          constraints.maxHeight < extent ||
          children.isEmpty) {
        return const SizedBox.shrink();
      }
      final fitsVertically = constraints.maxHeight >= extent * 2 + gap;
      final fitsHorizontally = constraints.maxWidth >= extent * 2 + gap;
      final horizontal =
          fitsHorizontally &&
          (!fitsVertically ||
              constraints.maxWidth >= constraints.maxHeight * 1.5);
      final count = fitsVertically || fitsHorizontally
          ? children.length.clamp(0, 2)
          : 1;
      final along = horizontal ? constraints.maxWidth : constraints.maxHeight;
      final across = horizontal ? constraints.maxHeight : constraints.maxWidth;
      final slot = ((along - gap * (count - 1)) / count)
          .clamp(extent, ThumbnailOverlayDimensions.favoriteTouchTarget)
          .clamp(extent, across);
      return Flex(
        direction: horizontal ? Axis.horizontal : Axis.vertical,
        mainAxisSize: MainAxisSize.min,
        spacing: gap,
        children: [
          for (final child in children.take(count).toList().reversed)
            SizedBox.square(dimension: slot, child: child),
        ],
      );
    },
  );
}
