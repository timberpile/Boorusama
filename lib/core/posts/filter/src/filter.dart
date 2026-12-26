// Project imports:
import '../../../../boorus/rule34video/search/query.dart';
import '../../../boorus/booru/types.dart';
import '../../post/types.dart';
import '../../sources/types.dart';
import 'check_tag.dart';
import 'tag_expression.dart';
import 'tag_filter_data.dart';

List<T> filterTags<T extends Post>(List<T> posts, Set<String> tags) =>
    filter(posts, tags, precomputedFilter: {}).data;

({List<T> data, List<T> filtered}) filter<T extends Post>(
  Iterable<T> posts,
  Set<String> blacklistedTags, {
  required Map<int, bool> precomputedFilter,
}) {
  final filtered = <T>[];
  final nonFiltered = <T>[];
  final preprocessedBlacklist = blacklistedTags
      .map((tag) => tag.split(' ').map(TagExpression.parse).toList())
      .toList();

  for (final post in posts) {
    final patterns = post.origin.booruType == BooruType.rule34video
        ? blacklistedTags.map((tag) => rule34VideoPattern(tag, post.tags))
        : preprocessedBlacklist;
    // Check precomputed filter if there is a post Id, it means it has been checked before, so we can use the result instead of rechecking
    if (precomputedFilter.containsKey(post.id)) {
      if (precomputedFilter[post.id]!) {
        filtered.add(post);
      } else {
        nonFiltered.add(post);
      }
      continue;
    }

    var found = false;
    for (final tag in patterns) {
      if (post.containsTagPattern(tag)) {
        found = true;
        break;
      }
    }
    if (found) {
      filtered.add(post);
      precomputedFilter[post.id] = true;
    } else {
      nonFiltered.add(post);
      precomputedFilter[post.id] = false;
    }
  }

  return (data: nonFiltered, filtered: filtered);
}

extension PostFilterX on Post {
  TagFilterData extractTagFilterData() => TagFilterData(
    tags: tags
        .map(
          origin.booruType == BooruType.rule34video
              ? normalizeRule34VideoTag
              : (tag) => tag.toLowerCase(),
        )
        .toSet(),
    rating: rating,
    score: score,
    downvotes: downvotes,
    uploaderId: uploaderId,
    uploaderName: uploaderName,
    source: switch (source) {
      final WebSource w => w.url,
      final NonWebSource nw => nw.value,
      _ => null,
    }?.toLowerCase(),
    id: id,
    status: status,
  );

  bool containsTagPattern(List<TagExpression> pattern) =>
      checkIfTagsContainsTagExpression(
        extractTagFilterData(),
        pattern,
      );
}

List<TagExpression> rule34VideoPattern(String value, Set<String> tags) {
  final operation = value.startsWith('-') || value.startsWith('~')
      ? value[0]
      : '';
  final raw = value.substring(operation.length);
  final legacy = Rule34VideoSearchTerm.parse(raw);
  if (legacy?.displayName case final name?) {
    return [TagExpression.parse(operation + normalizeRule34VideoTag(name))];
  }
  final name = normalizeRule34VideoTag(raw);
  if (tags.any((tag) => normalizeRule34VideoTag(tag) == name)) {
    return [TagExpression.parse(operation + name)];
  }
  return value.split(' ').map(TagExpression.parse).toList();
}
