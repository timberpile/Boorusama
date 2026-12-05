import 'package:booru_clients/rule34video.dart';
import 'package:equatable/equatable.dart';

import '../../core/boorus/booru/types.dart';
import '../../core/posts/post/types.dart';
import '../../core/posts/rating/types.dart';
import '../../core/posts/sources/types.dart';

final class Rule34VideoPostData extends Equatable implements BooruPostData {
  const Rule34VideoPostData({
    required this.title,
    required this.detailPath,
  });

  static const key = 'rule34video';
  static const version = 1;

  final String title;
  final String detailPath;

  @override
  String get typeKey => key;
  @override
  int get schemaVersion => version;

  @override
  List<Object?> get props => [title, detailPath];
}

final class Rule34VideoPostCodec
    implements BooruPostDataCodec<Rule34VideoPostData> {
  const Rule34VideoPostCodec();

  @override
  String get typeKey => Rule34VideoPostData.key;
  @override
  int get currentVersion => Rule34VideoPostData.version;
  @override
  bool supports(BooruPostData data) => data is Rule34VideoPostData;

  @override
  Map<String, Object?> encode(Rule34VideoPostData data) => {
    'title': data.title,
    'detailPath': _validatedPath(data.detailPath),
  };

  @override
  Rule34VideoPostData decode(
    Map<String, Object?> json, {
    required int version,
  }) {
    final title = json['title'];
    final path = json['detailPath'];
    if (version != currentVersion || title is! String || path is! String) {
      throw const FormatException('Invalid Rule34Video Post payload');
    }
    return Rule34VideoPostData(
      title: title,
      detailPath: _validatedPath(path),
    );
  }

  String _validatedPath(String path) {
    if (rule34VideoIdFromPath(path) == null) {
      throw const FormatException('Invalid Rule34Video detail path');
    }
    return path;
  }
}

Post rule34VideoPostFromItem(
  Rule34VideoItem item, {
  String? profileId,
  Set<String> tags = const {},
}) {
  final thumbnail = item.thumbnail?.toString() ?? '';
  return Post(
    origin: PostOrigin.fromSource(
      booruType: BooruType.rule34video,
      booruId: BooruType.rule34video.id,
      source: rule34VideoSite.toString(),
      profileIdHint: profileId,
    ),
    core: PostCoreData(
      id: item.id,
      thumbnailImageUrl: thumbnail,
      sampleImageUrl: thumbnail,
      originalImageUrl: '',
      videoUrl: '',
      videoThumbnailUrl: thumbnail,
      width: 0,
      height: 0,
      format: 'mp4',
      md5: '',
      fileSize: 0,
      duration: item.durationSeconds ?? kNoduration,
      tags: Set.unmodifiable(tags),
      rating: Rating.explicit,
      hasComment: false,
      isTranslated: false,
      hasParentOrChildren: false,
      source: const NoSource(),
      score: 0,
      thumbnailAspectRatio: item.thumbnailAspectRatio,
      sampleAspectRatio: item.thumbnailAspectRatio,
      videoThumbnailAspectRatio: item.thumbnailAspectRatio,
    ),
    booruData: Rule34VideoPostData(
      title: item.title,
      detailPath: item.detailPath,
    ),
  );
}

final class Rule34VideoPostLinkGenerator implements PostLinkGenerator<Post> {
  const Rule34VideoPostLinkGenerator();

  @override
  String getLink(Post post) {
    if (post.origin.booruType != BooruType.rule34video ||
        post.origin.sourceHost != rule34VideoSite.host ||
        post.id <= 0) {
      return '';
    }
    final data = post.booruData;
    if (data is Rule34VideoPostData &&
        rule34VideoIdFromPath(data.detailPath) == post.id) {
      return rule34VideoSite.resolve(data.detailPath).toString();
    }
    return rule34VideoSite.resolve('/video/${post.id}/video/').toString();
  }
}
