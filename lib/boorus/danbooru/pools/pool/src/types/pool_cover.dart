// Package imports:
import 'package:equatable/equatable.dart';

// Project imports:
import '../../../../../../core/posts/filter/types.dart';
import '../../../../posts/post/types.dart';
import 'danbooru_pool.dart';

class PoolCover extends Equatable {
  const PoolCover({
    required this.id,
    required this.url,
    required this.aspectRatio,
    this.filterData,
  });

  factory PoolCover.fromPost(Post post) {
    return PoolCover(
      id: post.id,
      filterData: post.extractTagFilterData(),
      url: switch ((post.id, post.isAnimated)) {
        (0, _) => null,
        (_, true) => post.url360x360,
        (_, false) => post.url720x720,
      },
      aspectRatio: post.aspectRatio,
    );
  }

  factory PoolCover.empty(PoolId id) => PoolCover(
    id: id,
    url: null,
    aspectRatio: 1,
  );

  final TagFilterData? filterData;
  final PoolId id;
  final String? url;
  final double? aspectRatio;

  @override
  List<Object?> get props => [id, url, aspectRatio, filterData];
}
