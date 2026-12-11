// Package imports:
import 'package:booru_clients/szurubooru.dart';
import 'package:collection/collection.dart';

// Project imports:
import '../../../core/boorus/booru/types.dart';
import '../../../core/posts/post/types.dart';
import '../../../core/posts/rating/types.dart';
import '../../../core/posts/sources/types.dart';
import '../../../core/tags/categories/types.dart';
import '../../../core/tags/tag/types.dart';
import '../../../foundation/path.dart';
import '../pools/providers.dart';
import 'post_codec.dart';
import 'types.dart';

Post postDtoToPost(
  PostDto e,
  PostMetadata? metadata,
  List<TagCategory>? categories,
) {
  final record = SzurubooruPostRecord(
    id: e.id ?? 0,
    thumbnailImageUrl: e.thumbnailUrl ?? '',
    sampleImageUrl: e.contentUrl ?? '',
    originalImageUrl: e.contentUrl ?? '',
    tags: e.tags?.map((e) => e.names?.firstOrNull).nonNulls.toSet() ?? {},
    tagDetails:
        e.tags
            ?.map(
              (e) => Tag(
                name: e.names?.firstOrNull ?? '???',
                category:
                    categories?.firstWhereOrNull(
                      (element) => element.name == e.category,
                    ) ??
                    TagCategory.general(),
                postCount: e.usages ?? 0,
              ),
            )
            .toList() ??
        [],
    rating: switch (e.safety?.toLowerCase()) {
      'safe' => Rating.general,
      'questionable' => Rating.questionable,
      'sketchy' => Rating.questionable,
      'unsafe' => Rating.explicit,
      _ => Rating.unknown,
    },
    hasComment: (e.commentCount ?? 0) > 0,
    isTranslated: (e.noteCount ?? 0) > 0,
    hasParentOrChildren: (e.relationCount ?? 0) > 0,
    source: PostSource.from(e.source),
    score: e.score ?? 0,
    duration: kNoduration,
    fileSize: e.fileSize ?? 0,
    format: extension(e.contentUrl ?? ''),
    hasSound: e.flags?.contains('sound'),
    height: e.canvasHeight?.toDouble() ?? 0,
    md5: e.checksumMD5 ?? '',
    videoThumbnailUrl: e.thumbnailUrl ?? '',
    videoUrl: e.contentUrl ?? '',
    width: e.canvasWidth?.toDouble() ?? 0,
    createdAt: e.creationTime != null
        ? DateTime.tryParse(e.creationTime!)
        : null,
    uploaderName: e.user?.name,
    ownFavorite: e.ownFavorite ?? false,
    favoriteCount: e.favoriteCount ?? 0,
    commentCount: e.commentCount ?? 0,
    metadata: metadata,
    status: null,
    pools: e.pools?.map(poolDtoToSzurubooruPool).nonNulls.toList() ?? const [],
  );
  return szurubooruPostFromRecord(
    record,
    PostOrigin.forBooruType(BooruType.szurubooru),
    ownScore: e.ownScore,
  ).withDetailFacts(
    PostDetailFacts(
      originalByteSize: e.fileSize,
      originalWidth: e.canvasWidth?.toDouble(),
      originalHeight: e.canvasHeight?.toDouble(),
      originalFormat:
          originalFormatFromMime(e.mimeType) ??
          originalFormatFromUrl(e.contentUrl),
      score: e.score,
      favoriteCount: e.favoriteCount,
      commentCount: e.commentCount,
    ),
  );
}
