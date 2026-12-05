// Package imports:
import 'package:booru_clients/gelbooru.dart';
import 'package:foundation/foundation.dart';

// Project imports:
import '../../../core/boorus/booru/types.dart';
import '../../../core/posts/post/types.dart';
import '../../../core/posts/rating/types.dart';
import '../../../core/posts/sources/types.dart';
import '../common/parser.dart';
import 'post_codec.dart';
import 'types.dart';

Post gelbooruPostDtoToGelbooruPostNoMetadata(PostDto dto) =>
    gelbooruPostDtoToGelbooruPost(dto, null);

Post gelbooruPostDtoToGelbooruPost(
  PostDto dto,
  PostMetadata? metadata,
) {
  final decodedTags =
      dto.tags?.split(' ').map(decodeHtmlEntities).toSet() ?? {};

  final record = GelbooruPostRecord(
    id: dto.id!,
    thumbnailImageUrl: dto.previewUrl ?? '',
    sampleImageUrl: dto.sampleUrl ?? dto.fileUrl ?? '',
    originalImageUrl: dto.fileUrl ?? '',
    tags: decodedTags,
    width: dto.width?.toDouble() ?? 0,
    height: dto.height?.toDouble() ?? 0,
    format: originalFormatFromUrl(dto.fileUrl) ?? '',
    source: PostSource.from(dto.source),
    rating: Rating.parseLegacy(dto.rating),
    md5: dto.md5 ?? '',
    hasComment: dto.hasComments ?? false,
    hasParentOrChildren:
        dto.hasChildren ?? (dto.parentId != null && dto.parentId != 0),
    fileSize: 0,
    score: dto.score ?? 0,
    createdAt: dto.createdAt != null ? parseRFC822String(dto.createdAt!) : null,
    parentId: dto.parentId != 0 ? dto.parentId : null,
    uploaderId: dto.creatorId,
    uploaderName: dto.owner,
    metadata: metadata,
    status: StringPostStatus.tryParse(dto.status),
  );
  return gelbooruPostFromRecord(
    record,
    PostOrigin.forBooruType(BooruType.gelbooru),
  ).withDetailFacts(
    PostDetailFacts(
      originalWidth: dto.width?.toDouble(),
      originalHeight: dto.height?.toDouble(),
      originalFormat: dto.fileUrlReported
          ? originalFormatFromUrl(dto.fileUrl)
          : null,
      score: dto.score,
      commentCount: dto.commentCount,
    ),
  );
}
