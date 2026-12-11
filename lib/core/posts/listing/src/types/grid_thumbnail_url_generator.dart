// Flutter imports:
import 'package:flutter/widgets.dart';

// Package imports:
import 'package:equatable/equatable.dart';

// Project imports:
import '../../../../images/types.dart';
import '../../../post/types.dart';
import 'animated_posts_default_state.dart';
import 'grid_size.dart';
import 'grid_thumbnail_static_media.dart';

export 'grid_thumbnail_static_media.dart';

abstract class GridThumbnailUrlGenerator {
  GridThumbnailMedia resolve(
    Post post, {
    required GridThumbnailSettings settings,
  });
}

/// Optional source-specific selection for saved static covers.
abstract interface class GridThumbnailStaticCoverResolver
    implements GridThumbnailUrlGenerator {
  GridThumbnailMedia resolveStaticCover(
    GridThumbnailStaticMedia cover, {
    required GridThumbnailSettings settings,
  });
}

class GridThumbnailMedia extends Equatable {
  const GridThumbnailMedia({
    required this.url,
    required this.aspectRatio,
    this.placeholderUrl,
    this.fallbackUrl,
    this.fallbackUrls = const [],
    this.probeImageFormats = false,
    this.placeholderAspectRatio,
    this.placeholderFit,
  });

  final String url;
  final double? aspectRatio;
  final String? placeholderUrl;
  final String? fallbackUrl;
  // Tried in order before the final fallbackUrl unless format probing is enabled.
  final List<String> fallbackUrls;

  /// Opts unknown static-image formats into a bounded decoded-image race.
  final bool probeImageFormats;
  final double? placeholderAspectRatio;
  final BoxFit? placeholderFit;

  @override
  List<Object?> get props => [
    url,
    aspectRatio,
    placeholderUrl,
    fallbackUrl,
    fallbackUrls,
    probeImageFormats,
    placeholderAspectRatio,
    placeholderFit,
  ];
}

typedef GridThumbnailMediaMapper = GridThumbnailMedia Function(
  Post post,
  GridThumbnailSettings settings,
);

abstract class GridLoadingPlaceholderAspectRatioResolver {
  double? resolveLoadingPlaceholderAspectRatio({
    required GridThumbnailSettings settings,
  });
}

extension GridLoadingPlaceholderAspectRatioResolverX
    on GridThumbnailUrlGenerator {
  double? resolveLoadingPlaceholderAspectRatio({
    required GridThumbnailSettings settings,
  }) {
    final generator = this;

    if (generator is GridLoadingPlaceholderAspectRatioResolver) {
      return (generator as GridLoadingPlaceholderAspectRatioResolver)
          .resolveLoadingPlaceholderAspectRatio(settings: settings);
    }

    return null;
  }
}

class GridThumbnailSettings extends Equatable {
  const GridThumbnailSettings({
    required this.imageQuality,
    required this.animatedPostsDefaultState,
    required this.gridSize,
    this.resolveGifCacheCandidate = false,
  });

  final ImageQuality imageQuality;
  final AnimatedPostsDefaultState animatedPostsDefaultState;
  final GridSize gridSize;

  /// Selects the animated rendition for a cache-only probe when its size
  /// would prevent autoplay over the network. The caller must validate and
  /// retain the cached bytes before using the candidate for playback.
  final bool resolveGifCacheCandidate;

  // GIF Auto retains each generator's existing animation policy.
  ImageQuality get resolvedImageQuality =>
      imageQuality == ImageQuality.automatic
      ? switch (gridSize) {
          GridSize.large => ImageQuality.highest,
          GridSize.normal || GridSize.small => ImageQuality.high,
          GridSize.tiny || GridSize.micro => ImageQuality.low,
        }
      : imageQuality;

  @override
  List<Object?> get props => [
    imageQuality,
    animatedPostsDefaultState,
    gridSize,
    resolveGifCacheCandidate,
  ];
}
