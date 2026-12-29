// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:foundation/foundation.dart';

// Project imports:
import '../../../../core/configs/config/types.dart';
import '../../../../core/posts/rating/types.dart';
import '../../../../foundation/loggers.dart';
import '../../client_provider.dart';
import '../../posts/post/providers.dart';
import '../../posts/post/types.dart';

final danbooruTagListProvider =
    NotifierProviderFamily<
      DanbooruTagListNotifier,
      IMap<int, Post>,
      BooruConfigAuth
    >(DanbooruTagListNotifier.new);

class DanbooruTagListNotifier
    extends FamilyNotifier<IMap<int, Post>, BooruConfigAuth> {
  @override
  IMap<int, Post> build(BooruConfigAuth arg) {
    return <int, Post>{}.lock;
  }

  Future<void> setTags(
    int postId, {
    List<String>? addedTags,
    List<String>? removedTags,
    Rating? rating,
  }) async {
    if (addedTags == null && removedTags == null && rating == null) {
      return;
    }
    final tags = [
      ...addedTags ?? <String>[],
      ...removedTags?.map((e) => '-$e') ?? <String>[],
      if (rating != null) 'rating:${rating.name}',
    ];

    final client = ref.read(danbooruClientProvider(arg));

    final post = await client
        .putTags(postId: postId, tags: tags)
        .then(postDtoToPostNoMetadata);

    ref
        .read(loggerProvider)
        .info(
          'Tag Edit',
          [
            if (addedTags != null && addedTags.isNotEmpty) 'Added: $addedTags',
            if (removedTags != null && removedTags.isNotEmpty)
              'Removed: $removedTags',
            if (rating != null) 'Rating changed: ${rating.name}',
          ].join(', '),
        );

    state = state.add(postId, post);
  }

  void removeTags(List<int> postIds, {IMap<int, Post>? unchangedSince}) {
    state = state.removeWhere(
      (key, value) =>
          postIds.contains(key) &&
          (unchangedSince == null || identical(unchangedSince[key], value)),
    );
  }
}
