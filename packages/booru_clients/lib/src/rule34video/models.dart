import 'detail_models.dart';
import 'filters.dart';

final class Rule34VideoPage {
  const Rule34VideoPage({
    required this.items,
    required this.hasMore,
    this.total,
    this.videoTypes = const [],
  });

  final List<Rule34VideoItem> items;
  final bool hasMore;
  final int? total;
  final List<Rule34VideoType> videoTypes;
}

final class Rule34VideoItem {
  const Rule34VideoItem({
    required this.id,
    required this.detailPath,
    required this.title,
    this.thumbnail,
    this.durationSeconds,
    this.thumbnailAspectRatio,
    this.listingDurationSeconds,
    this.views,
    this.rating,
    this.listingIndex,
    this.listingTitle,
  });

  final int id;
  final String detailPath;
  final String title;
  final Uri? thumbnail;
  final double? durationSeconds;
  final double? thumbnailAspectRatio;
  final double? listingDurationSeconds;
  final double? views;
  final double? rating;
  final int? listingIndex;
  final String? listingTitle;
}

/// Detail data includes short-lived URLs for use only during an active operation.
final class Rule34VideoDetail {
  const Rule34VideoDetail({
    required this.item,
    required this.tags,
    required this.playback,
    required this.defaultPlayback,
    required this.downloads,
    this.groupedTags = const [],
    this.metadata = const Rule34VideoMetadata(),
    this.comments,
    this.related,
  });

  final Rule34VideoItem item;
  final Set<String> tags;
  final List<Rule34VideoVariant> playback;
  final Rule34VideoVariant? defaultPlayback;
  final List<Rule34VideoVariant> downloads;
  final List<Rule34VideoDetailTag> groupedTags;
  final Rule34VideoMetadata metadata;
  final Rule34VideoComments? comments;
  final Rule34VideoRelated? related;
}

final class Rule34VideoVariant {
  const Rule34VideoVariant({
    required this.label,
    required this.url,
    this.height,
  });

  final String label;
  final Uri url;
  final int? height;
}

final class Rule34VideoRelated {
  const Rule34VideoRelated({required this.items, this.next, this.previewLimit});

  final List<Rule34VideoItem> items;
  final Uri? next;
  final int? previewLimit;
}
