import 'package:equatable/equatable.dart';

import '../../../../boorus/booru/types.dart';
import '../../../post/types.dart';

enum MediaType { image, video, gif }

enum OriginalMediaFormat {
  jpg,
  png,
  gif,
  webp,
  avif,
  bmp,
  heic,
  ico,
  jxl,
  svg,
  tiff,
  mp4,
  webm,
  mov,
  mkv,
  avi,
  swf,
  zip;

  static final _byExtension = {
    for (final format in values) format.name: format,
  };

  String get label => this == jpg ? 'JPEG' : name.toUpperCase();
  bool get isAlwaysStatic => this == jpg || this == bmp;

  MediaType? get mediaType => switch (this) {
    jpg ||
    png ||
    webp ||
    avif ||
    bmp ||
    heic ||
    ico ||
    jxl ||
    svg ||
    tiff => MediaType.image,
    gif => MediaType.gif,
    mp4 || webm || mov || mkv || avi => MediaType.video,
    swf || zip => null,
  };

  static OriginalMediaFormat? fromExtension(String? extension) =>
      switch (extension) {
        'jpeg' => jpg,
        'tif' => tiff,
        _ => _byExtension[extension],
      };
}

typedef MediaFilterPlan = ({
  List<String> nativeTerms,
  PostMediaFilter localFilter,
});

/// Conditions belong to the current view and never become stored search terms.
final class PostMediaFilter extends Equatable {
  const PostMediaFilter({
    this.minimumSeconds,
    this.maximumSeconds,
    this.formats = const {},
    this.mediaType,
  });

  final double? minimumSeconds;
  final double? maximumSeconds;
  final Set<OriginalMediaFormat> formats;
  final MediaType? mediaType;

  bool get filtersDuration => minimumSeconds != null || maximumSeconds != null;
  bool get isActive =>
      filtersDuration || formats.isNotEmpty || mediaType != null;

  bool needsGifTiming(Post post) =>
      filtersDuration &&
      originalMediaFormatOf(post) == OriginalMediaFormat.gif &&
      _matchesFormatAndType(post, OriginalMediaFormat.gif) &&
      !_originalMayBeStillCover(post) &&
      !_isStaticOriginal(post) &&
      _durationSeconds(post) == null;

  bool matches(Post post, {double? gifSeconds}) {
    if ((formats.isNotEmpty || mediaType != null) &&
        !_matchesFormatAndType(post, originalMediaFormatOf(post))) {
      return false;
    }
    if (!filtersDuration) return true;
    if (_isStaticOriginal(post)) return false;
    final seconds = _durationSeconds(post) ?? gifSeconds;
    if (seconds == null || !seconds.isFinite || seconds <= 0) return false;
    final min = minimumSeconds;
    final max = maximumSeconds;
    return (min == null || seconds >= min) && (max == null || seconds <= max);
  }

  bool _matchesFormatAndType(Post post, OriginalMediaFormat? original) =>
      (formats.isEmpty || formats.contains(original)) &&
      (mediaType == null || mediaType == _mediaTypeOf(post, original));

  /// Group summaries only establish original formats and media types.
  bool matchesGroup({
    Iterable<OriginalMediaFormat>? originals,
    MediaType? type,
  }) {
    if (filtersDuration) return false;
    if (originals != null && originals.isNotEmpty) {
      return originals.any(
        (original) =>
            (formats.isEmpty || formats.contains(original)) &&
            (mediaType == null || original.mediaType == mediaType),
      );
    }
    return formats.isEmpty && (mediaType == null || mediaType == type);
  }

  @override
  List<Object?> get props => [
    minimumSeconds,
    maximumSeconds,
    formats,
    mediaType,
  ];
}

OriginalMediaFormat? originalMediaFormatOf(Post post) {
  final format = OriginalMediaFormat.fromExtension(
    post.detailFacts.originalFormat,
  );
  if (post.booruData case GifPreviewPostData(isGifPreview: true)) {
    // Pixiv Ugoira delivers an illustration as the poster and resolves its
    // animation separately. The poster supplies no original format.
    return null;
  }
  if (post.booruData case VideoPreviewPostData(isVideoPreview: true)) {
    return format?.mediaType == MediaType.video ? format : null;
  }
  if (format != null || post.detailFacts.originalFormat != null) return format;
  if (post.booruData is! LegacyPostData) return null;

  final url = post.originalImageUrl;
  final uri = Uri.tryParse(url);
  if (uri == null ||
      (!uri.isScheme('https') && !uri.isScheme('http')) ||
      uri.host.isEmpty ||
      (post.origin.booruType == BooruType.pixiv &&
          (!uri.path.contains('/img-original/') ||
              uri.path.contains('_ugoira')))) {
    return null;
  }
  bool isSameResource(String rendition) {
    final other = Uri.tryParse(rendition);
    return other != null && other.host == uri.host && other.path == uri.path;
  }

  if (isSameResource(post.thumbnailImageUrl) ||
      isSameResource(post.sampleImageUrl)) {
    return null;
  }
  return OriginalMediaFormat.fromExtension(originalFormatFromUrl(url));
}

MediaType? _mediaTypeOf(Post post, OriginalMediaFormat? original) {
  if (post.booruData case GifPreviewPostData(isGifPreview: true)
      when post.origin.booruType == BooruType.pixiv) {
    return MediaType.gif;
  }
  if (original != null) return original.mediaType;
  if (post.booruData case VideoPreviewPostData(isVideoPreview: true)) {
    return MediaType.video;
  }
  return post.origin.booruType == BooruType.rule34video
      ? MediaType.video
      : null;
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
  return originalMediaFormatOf(post)?.isAlwaysStatic ?? false;
}

bool _originalMayBeStillCover(Post post) => switch (post.booruData) {
  GifPreviewPostData(isGifPreview: true) ||
  VideoPreviewPostData(isVideoPreview: true) => true,
  _ => false,
};
