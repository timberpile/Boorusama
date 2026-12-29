// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:sliver_tools/sliver_tools.dart';

// Project imports:
import '../../../../foundation/display/media_query_utils.dart';
import '../../../configs/config/types.dart';
import '../../../images/booru_image.dart';
import '../../details/routes.dart';
import '../../details/types.dart';
import '../../details/widgets.dart';
import '../../listing/types.dart';
import '../../listing/widgets.dart';
import '../../post/tags.dart';
import '../../post/types.dart';
import '../../post/widgets.dart';
import 'expandable_sliver_grid.dart';

class SliverDetailsPostList extends ConsumerWidget {
  const SliverDetailsPostList({
    required this.title,
    this.subtitle,
    this.childPadding = const EdgeInsets.symmetric(horizontal: 8),
    this.compact = false,
    required this.onTap,
    required this.child,
    super.key,
  });

  final bool compact;
  final String title;
  final String? subtitle;
  final EdgeInsetsGeometry childPadding;
  final Widget child;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return SliverPadding(
      padding: compact
          ? const EdgeInsets.only(top: 4)
          : const EdgeInsets.symmetric(vertical: 8),
      sliver: MultiSliver(
        children: [
          SliverToBoxAdapter(
            child: Material(
              color: Colors.transparent,
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: 4,
                  vertical: compact ? 4 : 8,
                ),
                child: InkWell(
                  onTap: onTap,
                  customBorder: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: RemoveLeftPaddingOnLargeScreen(
                    child: ListTile(
                      contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                      visualDensity: VisualDensity.compact,
                      minVerticalPadding: 0,
                      minTileHeight: compact ? 48 : null,
                      trailing: const Icon(
                        Symbols.arrow_right_alt,
                      ),
                      title: Text(
                        title,
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.5,
                        ),
                      ),
                      subtitle: subtitle == null ? null : Text(subtitle!),
                    ),
                  ),
                ),
              ),
            ),
          ),
          SliverPadding(
            padding: childPadding,
            sliver: child,
          ),
        ],
      ),
    );
  }
}

class SliverPreviewPostGrid<T extends Post> extends ConsumerWidget {
  const SliverPreviewPostGrid({
    required this.posts,
    required String Function(T item) imageUrl,
    required this.auth,
    this.limit,
    this.onShowAll,
    super.key,
  }) : _imageUrl = imageUrl,
       _thumbnailMedia = null;

  const SliverPreviewPostGrid.withThumbnailMedia({
    required this.posts,
    required GridThumbnailMedia Function(T item) thumbnailMedia,
    required this.auth,
    this.limit,
    this.onShowAll,
    super.key,
  }) : _thumbnailMedia = thumbnailMedia,
       _imageUrl = null;

  final List<T> posts;
  final String Function(T item)? _imageUrl;
  final GridThumbnailMedia Function(T item)? _thumbnailMedia;
  final BooruConfigAuth auth;
  final PreviewLimit? limit;
  final VoidCallback? onShowAll;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final constraints = PostDetailsSheetConstraints.of(context);
    final effectiveLimit = limit ?? const UnlimitedPreview();

    return switch (effectiveLimit) {
      UnlimitedPreview() => SliverGrid.builder(
        itemCount: posts.length,
        gridDelegate: _getGridDelegate(constraints?.maxWidth),
        itemBuilder: (context, index) => _buildGridItem(ref, index),
      ),
      final FixedCountPreview fixedCount => SliverGrid.builder(
        itemCount: fixedCount.calculateItemCount(posts.length),
        gridDelegate: _getGridDelegate(constraints?.maxWidth),
        itemBuilder: (context, index) => _buildGridItem(ref, index),
      ),
      final BatchedPreview batch => BatchedDetailsPreviewGrid(
        itemCount: posts.length,
        builder: (context, index) => _buildGridItem(ref, index),
        limit: batch,
        onShowAll: onShowAll,
      ),
      final LimitedPreview limitConfig => ExpandableSliverGrid(
        itemCount: posts.length,
        gridDelegate: _getGridDelegate(constraints?.maxWidth),
        builder: (context, index) => _buildGridItem(ref, index),
        shouldLimit: (totalCount, expandCount) =>
            limitConfig.calculateProgressiveLimit(
              totalCount: totalCount,
              expandCount: expandCount,
              crossAxisCount: calculateGridCount(
                constraints?.maxWidth,
                GridSize.small,
              ),
            ),
        onShowAll: onShowAll,
      ),
    };
  }

  Widget _buildGridItem(WidgetRef ref, int index) {
    final post = posts[index];

    return ImageGridItem(
      allowImageActions: _thumbnailMedia != null,
      isGif: post.isGif,
      isAI: post.isAI,
      onTap: () => goToPostDetailsPageFromPosts(
        ref: ref,
        posts: posts,
        initialIndex: index,
        initialThumbnailUrl: post.thumbnailImageUrl,
      ),
      isAnimated: post.isAnimated,
      isTranslated: post.isTranslated,
      image: switch (_thumbnailMedia?.call(post)) {
        final media? => PostGridImage(
          config: auth,
          decodeAtLayoutSize: true,
          post: post,
          // These previews crop every rendition to the same square tile.
          media: GridThumbnailMedia(
            url: media.url,
            aspectRatio: null,
            fallbackUrl: media.fallbackUrl,
            fallbackUrls: media.fallbackUrls,
            probeImageFormats: media.probeImageFormats,
            placeholderUrl: media.placeholderUrl ?? post.thumbnailImageUrl,
          ),
          borderRadius: const BorderRadius.all(Radius.circular(8)),
          forceCover: true,
          fit: BoxFit.cover,
        ),
        null => BooruImage(
          config: auth,
          decodeAtLayoutSize: true,
          forceCover: true,
          imageUrl: _imageUrl!(post),
          imageWidth: post.width,
          imageHeight: post.height,
          placeholderUrl: post.thumbnailImageUrl,
          fit: BoxFit.cover,
        ),
      },
    );
  }
}

/// Shared Details grid that progressively reveals already loaded entries.
class BatchedDetailsPreviewGrid extends StatelessWidget {
  const BatchedDetailsPreviewGrid({
    required this.itemCount,
    required this.builder,
    required this.limit,
    this.onShowAll,
    this.hasMoreBeyondPreview = false,
    super.key,
  });

  final int itemCount;
  final Widget Function(BuildContext, int) builder;
  final BatchedPreview limit;
  final VoidCallback? onShowAll;
  final bool hasMoreBeyondPreview;

  @override
  Widget build(BuildContext context) => ExpandableSliverGrid(
    itemCount: itemCount,
    gridDelegate: _getGridDelegate(
      PostDetailsSheetConstraints.of(context)?.maxWidth,
    ),
    builder: builder,
    shouldLimit: (totalCount, expandCount) => limit.calculateProgressiveLimit(
      totalCount: totalCount,
      expandCount: expandCount,
    ),
    onShowAll: onShowAll,
    hasMoreBeyondPreview: hasMoreBeyondPreview,
    showCollapseButtonWhenExpanded: false,
  );
}

class SliverPreviewPostGridPlaceholder extends StatelessWidget {
  const SliverPreviewPostGridPlaceholder({
    super.key,
    this.itemCount = 30,
    this.limit,
  });

  final int itemCount;
  final PreviewLimit? limit;

  @override
  Widget build(BuildContext context) {
    final constraints = PostDetailsSheetConstraints.of(context);
    final colorScheme = Kurumi.themeOf(context).colorScheme;
    final effectiveLimit = limit ?? const UnlimitedPreview();

    return switch (effectiveLimit) {
      UnlimitedPreview() => SliverGrid.builder(
        itemCount: itemCount,
        addRepaintBoundaries: false,
        addSemanticIndexes: false,
        addAutomaticKeepAlives: false,
        gridDelegate: _getGridDelegate(constraints?.maxWidth),
        itemBuilder: (context, index) => Container(
          decoration: BoxDecoration(
            color: colorScheme.surfaceContainerHigh.withValues(alpha: 0.5),
            borderRadius: const BorderRadius.all(Radius.circular(8)),
          ),
        ),
      ),
      final FixedCountPreview fixedCount => SliverGrid.builder(
        itemCount: fixedCount.calculateItemCount(itemCount),
        addRepaintBoundaries: false,
        addSemanticIndexes: false,
        addAutomaticKeepAlives: false,
        gridDelegate: _getGridDelegate(constraints?.maxWidth),
        itemBuilder: (context, index) => Container(
          decoration: BoxDecoration(
            color: colorScheme.surfaceContainerHigh.withValues(alpha: 0.5),
            borderRadius: const BorderRadius.all(Radius.circular(8)),
          ),
        ),
      ),
      final BatchedPreview batch => SliverGrid.builder(
        itemCount: batch.calculateItemCount(itemCount),
        addRepaintBoundaries: false,
        addSemanticIndexes: false,
        addAutomaticKeepAlives: false,
        gridDelegate: _getGridDelegate(constraints?.maxWidth),
        itemBuilder: (context, index) => Container(
          decoration: BoxDecoration(
            color: colorScheme.surfaceContainerHigh.withValues(alpha: 0.5),
            borderRadius: const BorderRadius.all(Radius.circular(8)),
          ),
        ),
      ),
      final LimitedPreview limitConfig => _buildLimitedPlaceholder(
        context,
        constraints,
        limitConfig,
        colorScheme,
      ),
    };
  }

  Widget _buildLimitedPlaceholder(
    BuildContext context,
    PostDetailsSheetConstraints? constraints,
    LimitedPreview limitConfig,
    ColorScheme colorScheme,
  ) {
    final crossAxisCount = calculateGridCount(
      constraints?.maxWidth,
      GridSize.small,
    );
    final state = limitConfig.calculateState(
      totalCount: itemCount,
      crossAxisCount: crossAxisCount,
      isExpanded: false,
    );

    return SliverGrid.builder(
      itemCount: state.displayCount,
      addRepaintBoundaries: false,
      addSemanticIndexes: false,
      addAutomaticKeepAlives: false,
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: crossAxisCount,
        mainAxisSpacing: 4,
        crossAxisSpacing: 4,
      ),
      itemBuilder: (context, index) => Container(
        decoration: BoxDecoration(
          color: colorScheme.surfaceContainerHigh.withValues(alpha: 0.5),
          borderRadius: const BorderRadius.all(Radius.circular(8)),
        ),
      ),
    );
  }
}

const artistUploaderPreviewPostLimit = 6;

SliverGridDelegate _getGridDelegate(double? width) {
  return SliverGridDelegateWithFixedCrossAxisCount(
    crossAxisCount: calculateGridCount(
      width,
      GridSize.small,
    ),
    mainAxisSpacing: 4,
    crossAxisSpacing: 4,
  );
}
