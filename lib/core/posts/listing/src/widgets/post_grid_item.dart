import '../../../details/src/widgets/group_viewer_scope.dart';

// Package imports:
import 'dart:typed_data';

import 'package:cache_manager/cache_manager.dart';
import 'package:extended_image/extended_image.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

// Project imports:
import '../../../../local_media/local_media_reference.dart';
import '../../../../local_media/local_media_thumbnail.dart';
import '../../../../boorus/engine/providers.dart';
import '../../../../configs/config/types.dart';
import '../../../../content/content_media_access.dart';
import '../../../../content/content_access.dart';
import '../../../../images/booru_image.dart';
import '../../../../images/booru_image_candidates.dart';
import '../../../../images/providers.dart';
import '../../../../configs/network/providers.dart';
import '../../../../http/client/providers.dart';
import '../../../../developer_options/providers.dart';
import '../../../../settings/providers.dart';
import '../../../post/types.dart';
import '../../../post/widgets.dart';
import '../providers/providers.dart';
import '../providers/cached_grid_gif.dart';
import '../types/grid_thumbnail_url_generator_default.dart';
import '../types/animated_posts_default_state.dart';
import '../types/grid_thumbnail_url_generator.dart';
import '../types/image_list_type.dart';
import '../types/grid_utils.dart';
import 'default_image_quick_actions.dart';
import 'default_selectable_item.dart';
import 'post_preview.dart';
import 'sliver_post_grid_image_grid_item.dart';

typedef PostGridImageBuilder = Widget Function(GridThumbnailMedia media);
typedef PostGridTooltipBuilder = Widget Function(Widget child);

abstract interface class BooruPostGridPresentation {
  PostGridItemAdditions buildGridItemAdditions(
    BuildContext context, {
    required WidgetRef ref,
    required Post post,
    required BooruConfigAuth config,
  });
}

abstract interface class BooruPostSingleActionsPresentation {
  List<Widget> buildSingleSelectionActions(
    BuildContext context, {
    required WidgetRef ref,
    required Post post,
  });
}

abstract interface class BooruPostGridContextMenuPresentation {
  Widget buildGridContextMenu(
    BuildContext context, {
    required Post post,
    required int index,
    int? selectionIndex,
    required Widget child,
  });
}

final class PostGridItemAdditions {
  const PostGridItemAdditions({
    this.quickActionButton,
    this.blockOverlay,
    this.tooltipBuilder,
    this.disablePostInteraction = false,
    this.hideScore = false,
    this.imageAspectRatio,
    this.title,
  });

  static const empty = PostGridItemAdditions();

  final Widget? quickActionButton;
  final BlockOverlayItem? blockOverlay;
  final PostGridTooltipBuilder? tooltipBuilder;
  final bool disablePostInteraction;
  final bool hideScore;
  final double? imageAspectRatio;
  final String? title;
}

class PostGridItem extends ConsumerWidget {
  const PostGridItem({
    required this.post,
    required this.index,
    required this.useHero,
    required this.multiSelectEnabled,
    required this.config,
    required this.onTap,
    super.key,
    this.autoScrollOptions,
    this.leadingIcons,
    this.imageUrl,
    this.imageCacheManager,
    this.imageConfig,
    this.imageBuilder,
    this.quickActionButton,
    this.blockOverlay,
    this.presentation,
    this.additions,
    this.disablePostInteraction,
    this.selectionEnabled = true,
    this.showRelatedBadge = true,
  });

  final Post post;
  final int index;
  final bool useHero;
  final bool multiSelectEnabled;
  final bool selectionEnabled;
  final bool showRelatedBadge;
  final BooruConfigAuth config;
  final ValueChanged<GridThumbnailMedia>? onTap;
  final AutoScrollOptions? autoScrollOptions;
  final List<Widget>? leadingIcons;
  final String? imageUrl;
  final ImageCacheManager? imageCacheManager;
  final BooruConfigAuth? imageConfig;
  final PostGridImageBuilder? imageBuilder;
  final Widget? quickActionButton;
  final BlockOverlayItem? blockOverlay;
  final BooruPostPresentation? presentation;
  final PostGridItemAdditions? additions;
  final bool? disablePostInteraction;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final local = post.booruData is LocalMediaPostData;
    final access = local
        ? (allowed: true, key: null, context: null)
        : watchContentMediaAccess(
            ref,
            imageConfig ?? config,
            post: post,
          );
    if (!access.allowed) return const KurumiImagePlaceholder();
    final publicSource = (imageConfig ?? config).anonymousReadScope?.source;
    bool safeMedia(String url) {
      final uri = Uri.tryParse(url);
      return publicSource == null ||
          (uri != null && publicSource.allowsMedia(uri));
    }

    final gridThumbnailUrlBuilder = ref.watch(
      gridThumbnailUrlGeneratorProvider(config),
    );
    final thumbnailSettings = ref.watch(
      gridThumbnailSettingsProvider(config),
    );
    var resolvedMedia = imageUrl != null
        ? GridThumbnailMedia(
            url: imageUrl!,
            aspectRatio: post.aspectRatio,
            placeholderUrl: post.thumbnailImageUrl,
            placeholderAspectRatio: post.aspectRatio,
          )
        : gridThumbnailUrlBuilder.resolve(
            post,
            settings: thumbnailSettings,
          );
    final passiveGallery = GroupViewerScope.maybeOf(context)?.passive ?? false;
    if (passiveGallery) {
      bool staticMedia(String url) =>
          url != post.originalImageUrl &&
          safeMedia(url) &&
          RegExp(
            r'\.(jpg|jpeg|png|bmp)$',
            caseSensitive: false,
          ).hasMatch(Uri.tryParse(url)?.path ?? '');
      final columns = calculateGridCount(
        MediaQuery.sizeOf(context).width,
        thumbnailSettings.gridSize,
      );
      final url = index >= (columns * 2).clamp(0, 8)
          ? ''
          : staticMedia(resolvedMedia.url)
          ? resolvedMedia.url
          : staticMedia(post.thumbnailImageUrl)
          ? post.thumbnailImageUrl
          : '';
      resolvedMedia = GridThumbnailMedia(
        url: url,
        aspectRatio: resolvedMedia.aspectRatio,
      );
    }
    Uint8List? cachedGif;
    if (access.allowed &&
        !passiveGallery &&
        imageUrl == null &&
        imageBuilder == null &&
        isOriginalGridGif(post) &&
        post.fileSize > maxAutoplayGridGifBytes &&
        thumbnailSettings.animatedPostsDefaultState ==
            AnimatedPostsDefaultState.autoplay &&
        ref.watch(automaticMediaLoadingEnabledProvider) &&
        TickerMode.valuesOf(context).enabled &&
        (ModalRoute.of(context)?.isCurrent ?? true)) {
      final candidate = gridThumbnailUrlBuilder.resolve(
        post,
        settings: GridThumbnailSettings(
          imageQuality: thumbnailSettings.imageQuality,
          animatedPostsDefaultState:
              thumbnailSettings.animatedPostsDefaultState,
          gridSize: thumbnailSettings.gridSize,
          allowLargeCachedGif: true,
        ),
      );
      if (candidate.url.isNotEmpty &&
          safeMedia(candidate.url) &&
          (candidate.url != resolvedMedia.url ||
              candidate.url == post.originalImageUrl)) {
        final sourceConfig = imageConfig ?? config;
        final request = ref
            .watch(networkSettingsProvider(sourceConfig))
            .resolveMedia(
              candidate.url,
              headers: ref.watch(httpHeadersProvider(sourceConfig)),
              sourceUrl: sourceConfig.url,
            );
        final fallbackManager = ref.watch(defaultImageCacheManagerProvider);
        final delegate = imageCacheManager ?? fallbackManager;
        final manager = access.key == null
            ? delegate
            : ref.watch(
                contentMediaCacheManagerProvider((
                  manager: delegate,
                  access: access.key!,
                )),
              );
        cachedGif = ref
            .watch(
              cachedGridGifProvider((
                manager: manager,
                url: request.url,
                originalSize: candidate.url == post.originalImageUrl
                    ? post.fileSize
                    : null,
              )),
            )
            .valueOrNull;
        if (cachedGif != null) {
          resolvedMedia = candidate;
        }
      }
    }
    if (cachedGif == null &&
        isOriginalGridGif(post) &&
        post.fileSize > maxAutoplayGridGifBytes &&
        resolvedMedia.url == post.originalImageUrl) {
      resolvedMedia = GridThumbnailMedia(
        url: '',
        aspectRatio: resolvedMedia.aspectRatio,
      );
    }
    final resolvedAdditions =
        additions ??
        (local
            ? const PostGridItemAdditions(hideScore: true)
            : _resolveAdditions(context, ref));
    final media = switch (resolvedAdditions.imageAspectRatio) {
      final aspectRatio? => GridThumbnailMedia(
        url: resolvedMedia.url,
        aspectRatio: aspectRatio,
        fallbackUrl: resolvedMedia.fallbackUrl,
        fallbackUrls: resolvedMedia.fallbackUrls,
        probeImageFormats: resolvedMedia.probeImageFormats,
        placeholderUrl: resolvedMedia.placeholderUrl,
        placeholderAspectRatio: resolvedMedia.placeholderAspectRatio,
        placeholderFit: resolvedMedia.placeholderFit,
      ),
      null => resolvedMedia,
    };
    final effectiveQuickAction = switch ((
      multiSelectEnabled,
      quickActionButton,
      resolvedAdditions.quickActionButton,
    )) {
      (true, _, _) => null,
      (false, final Widget quickAction, _) => quickAction,
      _ when local => null,
      _ => DefaultImagePreviewQuickActions(
        post: post,
        config: config,
        defaultActionButton: resolvedAdditions.quickActionButton,
      ),
    };
    final effectiveBlockOverlay =
        blockOverlay ?? resolvedAdditions.blockOverlay;
    final image =
        (passiveGallery && media.url.isEmpty
            ? AspectRatio(
                aspectRatio: media.aspectRatio ?? 1,
                child: const KurumiImagePlaceholder(),
              )
            : imageBuilder?.call(media)) ??
        PostGridImage(
          post: post,
          media: media,
          imageCacheManager: imageCacheManager,
          config: imageConfig ?? config,
          cachedImageBytes: cachedGif,
          cachedImageAccessKey: access.key,
        );

    final item = SliverPostGridImageGridItem(
      post: post,
      index: index,
      config: config,
      multiSelectEnabled: multiSelectEnabled,
      selectionEnabled: selectionEnabled,
      showRelatedBadge: showRelatedBadge,
      onTap:
          (disablePostInteraction ?? resolvedAdditions.disablePostInteraction)
          ? null
          : () => onTap?.call(media),
      quickActionButton: effectiveQuickAction,
      autoScrollOptions: autoScrollOptions,
      score: resolvedAdditions.hideScore ? null : post.score,
      title: resolvedAdditions.title,
      image: image,
      leadingIcons: leadingIcons,
      blockOverlay: effectiveBlockOverlay,
    );
    final selectableItem = !selectionEnabled
        ? item
        : DefaultSelectableItem(
            index: index,
            post: post,
            item: item,
            config: config,
            indicatorSize: ref.watch(selectionIndicatorSizeProvider),
          );
    final tooltip =
        resolvedAdditions.tooltipBuilder?.call(selectableItem) ??
        DefaultTagListPrevewTooltip(
          post: post,
          config: config,
          child: selectableItem,
        );

    return HeroMode(
      enabled: useHero,
      child: KurumiHero(
        tag: postHeroTag(post),
        child: ExplicitContentBlockOverlay(rating: post.rating, child: tooltip),
      ),
    );
  }

  PostGridItemAdditions _resolveAdditions(
    BuildContext context,
    WidgetRef ref,
  ) {
    final resolvedPresentation = switch (presentation) {
      final presentation? => presentation,
      null => ref.watch(
        booruPostPresentationProvider(
          PostPresentationRequest(
            origin: post.origin,
            data: post.booruData,
          ),
        ),
      ),
    };
    if (!resolvedPresentation.supports(post.booruData)) {
      return PostGridItemAdditions.empty;
    }
    if (resolvedPresentation is! BooruPostGridPresentation) {
      return PostGridItemAdditions.empty;
    }
    final gridPresentation = resolvedPresentation as BooruPostGridPresentation;

    return gridPresentation.buildGridItemAdditions(
      context,
      ref: ref,
      post: post,
      config: config,
    );
  }
}

/// Shared source-resolved image rendering for grid cells and saved group covers.
class PostGridImage extends ConsumerWidget {
  const PostGridImage({
    required this.media,
    required this.config,
    super.key,
    this.borderRadius,
    this.forceCover,
    this.fit,
    this.imageCacheManager,
    this.cachedImageBytes,
    this.cachedImageAccessKey,
    this.post,
    this.decodeAtLayoutSize = false,
  });

  final GridThumbnailMedia media;
  final Post? post;
  final bool decodeAtLayoutSize;
  final BorderRadius? borderRadius;
  final bool? forceCover;
  final BoxFit? fit;
  final ImageCacheManager? imageCacheManager;
  final Uint8List? cachedImageBytes;
  final ContentAccessKey? cachedImageAccessKey;
  final BooruConfigAuth config;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (post?.booruData case LocalMediaPostData(:final reference)) {
      return AspectRatio(
        aspectRatio: media.aspectRatio ?? 1,
        child: LocalMediaThumbnail(
          reference: reference,
          animateGif: true,
          fit: this.fit ?? BoxFit.cover,
        ),
      );
    }
    final access = watchContentMediaAccess(ref, config, post: post);
    if (!access.allowed) return const KurumiImagePlaceholder();
    final imageBorderRadius = ref.watch(
      imageListingSettingsProvider.select((v) => v.imageBorderRadius),
    );
    final imageListType = ref.watch(
      imageListingSettingsProvider.select((v) => v.imageListType),
    );
    final borderRadius =
        this.borderRadius ?? BorderRadius.circular(imageBorderRadius);
    final cover = forceCover ?? imageListType == ImageListType.standard;
    final fit =
        this.fit ??
        (imageListType == ImageListType.classic ? BoxFit.contain : null);
    Widget normal(String url, {bool fallback = false}) => BooruImage(
      config: config,
      decodeAtLayoutSize: decodeAtLayoutSize,
      imageWidth: decodeAtLayoutSize ? post?.width : null,
      imageHeight: decodeAtLayoutSize ? post?.height : null,
      aspectRatio: media.aspectRatio,
      imageUrl: url,
      fallbackUrl: fallback ? null : media.fallbackUrl,
      fallbackUrls: fallback ? const [] : media.fallbackUrls,
      retainThumbnailOnUpgradeFailure:
          !fallback &&
          !media.probeImageFormats &&
          cachedImageBytes == null &&
          media.fallbackUrls.isEmpty &&
          (media.fallbackUrl?.isNotEmpty ?? false) &&
          media.fallbackUrl == media.placeholderUrl &&
          media.fallbackUrl != url,
      borderRadius: borderRadius,
      forceCover: cover,
      fit: fit,
      placeholderUrl: media.placeholderUrl,
      placeholderAspectRatio: media.placeholderAspectRatio,
      placeholderFit: media.placeholderFit,
      imageCacheManager: imageCacheManager,
      cachedImageBytes: cachedImageBytes,
      cachedImageAccessKey: cachedImageAccessKey,
    );
    if (!media.probeImageFormats || cachedImageBytes != null) {
      return normal(media.url);
    }

    final placeholder = normal(
      media.fallbackUrl ?? media.placeholderUrl ?? '',
      fallback: true,
    );
    final ratio =
        media.aspectRatio ??
        ref.watch(
          imageListingSettingsProvider.select((v) => v.imageGridAspectRatio),
        );
    Widget candidates(({int? width, int? height})? size) =>
        BooruImageCandidates(
          decodeSize: size,
          config: config,
          urls: [media.url, ...media.fallbackUrls],
          imageCacheManager: imageCacheManager,
          placeholder: placeholder,
          builder: (provider) {
            // Preserve grid sizing while reusing the already decoded provider.
            // Going through a second network provider would repeat decoding.
            final image = LayoutBuilder(
              builder: (context, constraints) => ExtendedImage(
                image: provider,
                width: constraints.maxWidth.roundToDouble(),
                height: constraints.maxHeight.roundToDouble(),
                fit: fit ?? (cover ? BoxFit.cover : BoxFit.contain),
                borderRadius: borderRadius,
                placeholderWidget: placeholder,
                errorWidget: placeholder,
              ),
            );
            return cover || fit == BoxFit.contain || ratio == null
                ? image
                : AspectRatio(aspectRatio: ratio, child: image);
          },
        );
    if (!decodeAtLayoutSize) return candidates(null);
    return LayoutBuilder(
      builder: (context, constraints) => candidates(
        layoutDecodeSize(
          layout: constraints.biggest,
          pixelRatio: MediaQuery.devicePixelRatioOf(context),
          fit: fit ?? (cover ? BoxFit.cover : BoxFit.contain),
          imageWidth: post?.width,
          imageHeight: post?.height,
        ),
      ),
    );
  }
}
