import 'package:equatable/equatable.dart';

import '../posts/post/types.dart';
import '../posts/filter/src/types/post_media_filter.dart';
import 'content_reference.dart';
import 'groups/group_summary.dart';

sealed class ContentEntry extends Equatable {
  const ContentEntry();
  ContentReference get reference;
}

final class PostContentEntry extends ContentEntry {
  PostContentEntry({
    required this.reference,
    required this.post,
    this.title,
    ContentKeyCodec? keyCodec,
  }) {
    final codec = keyCodec ?? BooruContentKeyCodec(reference.engine);
    if (reference.kind != ContentKind.post ||
        reference.engine != post.origin.booruType ||
        reference.siteNamespace != post.origin.sourceHost ||
        codec.engine != reference.engine ||
        codec.keyForPost(post) != reference.sourceKey) {
      throw const FormatException('Incompatible hydrated Post');
    }
  }
  @override
  final ContentReference reference;
  final Post post;

  /// Title supplied by the listing for this card.
  final String? title;

  @override
  List<Object?> get props => [reference, post, title];
}

final class GroupContentEntry extends ContentEntry {
  const GroupContentEntry({
    required this.summary,
    this.loadedOriginalFormats,
    this.mediaType,
  });
  final ContentGroupSummary summary;

  /// Verified originals from any member supplied by the listing.
  final Set<OriginalMediaFormat>? loadedOriginalFormats;

  /// A category guaranteed by the source even without member file metadata.
  final MediaType? mediaType;
  @override
  ContentReference get reference => summary.reference;
  @override
  List<Object?> get props => [summary, loadedOriginalFormats];
}
