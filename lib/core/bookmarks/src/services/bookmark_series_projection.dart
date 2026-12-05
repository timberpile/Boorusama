import '../../../boorus/booru/types.dart';
import '../../../posts/filter/src/types/post_media_filter.dart';
import '../../../posts/post/types.dart';
import '../types/bookmark_grid_entry.dart';

({List<BookmarkGridEntry> entries, Map<Object, int> postIndices})
visibleBookmarkGridEntries(
  List<BookmarkGridEntry> fetched,
  List<Post> visiblePosts, {
  PostMediaFilter mediaFilter = const PostMediaFilter(),
}) {
  final byObject = Map<Post, int>.identity();
  for (final (index, post) in visiblePosts.indexed) {
    byObject[post] = index;
  }
  final entries = <BookmarkGridEntry>[];
  final indices = <Object, int>{};
  for (final entry in fetched) {
    if (entry is! BookmarkPostEntry) {
      final type = switch (entry) {
        BookmarkNativeGroupEntry(:final bookmark)
            when bookmark.reference.engine == BooruType.pixiv &&
                bookmark.reference.sourceKey.startsWith('work:') =>
          MediaType.image,
        _ => null,
      };
      if (mediaFilter.matchesGroup(type: type)) entries.add(entry);
      continue;
    }
    final post = entry.listingPost;
    final index = byObject[post];
    if (index == null) continue;
    entries.add(entry);
    indices[entry.key] = index;
  }
  return (entries: entries, postIndices: indices);
}
