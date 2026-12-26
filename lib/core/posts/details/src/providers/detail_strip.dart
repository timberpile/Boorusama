import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../blacklists/providers.dart';
import '../../../../blacklists/session.dart';
import '../../../../configs/config/types.dart';
import '../../../filter/types.dart';
import '../../../post/providers.dart';
import '../../../post/types.dart';

// Hold only the page returned by this source. A visibility change cannot
// request another page or recover posts omitted by the upstream service.
final _stripPage = FutureProvider.autoDispose
    .family<List<Post>, (BooruConfig, String, bool, int?)>((
      ref,
      request,
    ) async {
      final (config, tag, raw, limit) = request;
      final result = await ref
          .watch(originAwarePostRepoProvider(config))
          .getPostsFromTagsOrEmpty(
            tag,
            options: raw ? PostFetchOptions.raw : null,
          );
      return limit == null ? result.posts : result.posts.take(limit).toList();
    });

Future<List<Post>> detailStripPosts(
  Ref ref,
  BooruConfigFilter filter,
  BooruConfig config,
  String? tag, {
  bool raw = false,
  int? softLimit = 30,
}) async {
  if (tag == null) return [];
  final page = ref.watch(_stripPage((config, tag, raw, softLimit)).future);
  final policy = ref.watch(blacklistTagsProvider(filter));
  if (policy.isLoading || policy.asData == null) return [];
  final rules = policy.requireValue;
  final rulesFor = displayRulesFor(ref.watch, config, rules);
  return [
    for (final post in await page)
      if (!post.isFlash &&
          filterTags(
            [post],
            post.origin == postOriginFromConfig(config) &&
                    config.filter == filter
                ? rulesFor(post.id)
                : rules,
          ).isNotEmpty)
        post,
  ];
}
