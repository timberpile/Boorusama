import 'package:equatable/equatable.dart';

import '../../../../boorus/booru/types.dart';
import '../../../post/types.dart';

/// Conditions belong to the current view and never become stored search terms.
final class PostMediaFilter extends Equatable {
  const PostMediaFilter({this.minimumSeconds, this.maximumSeconds});

  final double? minimumSeconds;
  final double? maximumSeconds;

  bool get filtersDuration => minimumSeconds != null || maximumSeconds != null;
  bool get isActive => filtersDuration;

  bool needsGifTiming(Post post) =>
      isActive &&
      post.detailFacts.originalFormat == 'gif' &&
      !_originalMayBeStillCover(post) &&
      !_isStaticOriginal(post) &&
      _durationSeconds(post) == null;

  bool matches(Post post, {double? gifSeconds}) {
    if (!isActive) return true;
    if (_isStaticOriginal(post)) return false;
    final seconds = _durationSeconds(post) ?? gifSeconds;
    if (seconds != null) {
      if (seconds == 0) return false;
      final min = minimumSeconds;
      final max = maximumSeconds;
      return (min == null || seconds >= min) && (max == null || seconds <= max);
    }
    return true;
  }

  @override
  List<Object?> get props => [minimumSeconds, maximumSeconds];
}

double? _durationSeconds(Post post) {
  // These adapters use playback length from the original media or a
  // source-provided video card. Older snapshots preserve the adapter units.
  final seconds = switch (post.origin.booruType) {
    BooruType.hydrus => post.duration / 1000,
    BooruType.philomena
        when (post.detailFacts.originalAnimated ?? false) ||
            const {'mp4', 'webm'}.contains(post.detailFacts.originalFormat) =>
      post.duration,
    BooruType.danbooru ||
    BooruType.e621 ||
    BooruType.localMedia ||
    BooruType.rule34video ||
    BooruType.sankaku => post.duration,
    _ => null,
  };
  return seconds != null && seconds.isFinite && seconds > 0 ? seconds : null;
}

bool _isStaticOriginal(Post post) {
  // Some sources supply a still cover while the playable original is unknown.
  if (_originalMayBeStillCover(post)) return false;
  if (post.detailFacts.originalAnimated case final animated?) return !animated;
  // PNG, WebP, AVIF and GIF are deliberately absent. Their extension alone
  // cannot distinguish a still from an animation.
  return const {'jpg', 'jpeg', 'bmp'}.contains(post.detailFacts.originalFormat);
}

bool _originalMayBeStillCover(Post post) => switch (post.booruData) {
  GifPreviewPostData(isGifPreview: true) ||
  VideoPreviewPostData(isVideoPreview: true) => true,
  _ => false,
};
