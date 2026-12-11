// Dart imports:
import 'dart:async';

// Flutter imports:
import 'package:flutter/widgets.dart';

// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';

// Project imports:
import '../../../../../core/configs/config/types.dart';
import '../../../../../core/downloads/urls/types.dart';
import '../../../../../core/posts/favorites/providers.dart';
import '../../../../../core/posts/favorites/src/types/favorite_interruption.dart';
import '../../../../../core/http/client/coordination.dart';
import '../../../../../core/posts/post/providers.dart';
import '../../../../../core/posts/post/types.dart';
import '../../../../../core/settings/providers.dart';
import '../../../../../core/settings/src/types/utils.dart';
import '../../../client_provider.dart';
import '../../../constants.dart';
import '../../../tags/_shared/tag_list_notifier.dart';
import '../../../tags/tag/providers.dart';
import '../../../users/user/providers.dart';
import '../../votes/providers.dart';
import 'converter.dart';
import 'danbooru_post_data.dart';

final danbooruPostRepoProvider =
    Provider.family<PostRepository<Post>, BooruConfigSearch>((
      ref,
      config,
    ) {
      final client = ref.watch(danbooruClientProvider(config.auth));
      final tagComposer = ref.watch(danbooruTagQueryComposerProvider(config));

      return PostRepositoryBuilder(
        onConsumePreparedPosts: (posts) async {
          await transformPosts(
            ref,
            PostResult(posts: posts, total: null),
            config,
          );
        },
        tagComposer: tagComposer,
        fetchSingle: (id, {options}) async {
          final numericId = id as NumericPostId?;

          if (numericId == null) return Future.value();

          final post = await client.getPost(numericId.value);

          return post != null ? postDtoToPost(post, null) : null;
        },
        fetch: (tags, page, {limit, options}) async {
          final pageSize = limit == null
              ? null
              : effectivePostsPerPage(config.auth.booruType, limit);
          final posts = await client
              .getPosts(
                page: page,
                tags: tags,
                limit: pageSize,
              )
              .then(
                (value) => value
                    .map(
                      (e) => postDtoToPost(
                        e,
                        PostMetadata(
                          page: page,
                          search: tags.join(' '),
                          limit: pageSize,
                        ),
                      ),
                    )
                    .toList(),
              );

          int? total;
          bool? hasMore;
          final rawUniquePostCount = posts
              .map((post) => post.id)
              .toSet()
              .length;
          if (!(options?.prepareGroupRows ?? false) &&
              tags.any(danbooruParentSearchTerm.hasMatch)) {
            // Preserve the existing exact-completeness contract for ordinary
            // Search. Groups additionally need raw progress before filtering.
            final count = await client.countPosts(
              tags: [
                ...tags,
                if (Uri.tryParse(config.auth.url)?.host.toLowerCase() ==
                    Uri.parse(kDanbooruSafeUrl).host)
                  'rating:g',
              ],
              estimateCount: false,
              skipCache: true,
            );
            if (count != null && count >= rawUniquePostCount && count >= 0) {
              total = count;
              if (page == 1 && rawUniquePostCount == count) hasMore = false;
            }
          }
          final result = posts.toResult(
            total: total,
            pageSize: pageSize,
            hasMore: hasMore,
            rawPostCount: posts.length,
            rawUniquePostCount: rawUniquePostCount,
            exactResultCount:
                page == 1 &&
                    rawUniquePostCount == posts.length &&
                    (total == posts.length || (total == null && posts.isEmpty))
                ? posts.length
                : null,
          );
          return (options?.cascadeRequest ?? true)
              ? transformPosts(ref, result, config)
              : result;
        },
        getSettings: () async =>
            ref.read(listingSettingsForAuthProvider(config.auth)),
      );
    });

typedef PostFetchTransformer = Future<PostResult<Post>> Function(
  PostResult<Post> posts,
);

Future<PostResult<Post>> transformPosts(
  Ref ref,
  PostResult<Post> r,
  BooruConfigSearch config,
) async {
  final posts = filterDanbooruPosts(
    r.posts,
    config.filter.bannedPostVisibility.isHidden,
  );

  final user = await ref.read(danbooruCurrentUserProvider(config.auth).future);

  if (user != null) {
    final ids = posts.map((e) => e.id).toList();

    final inherited = ApiRequestContext.current();
    final preloadContext = ApiRequestContext(
      requestClass: ApiRequestClass.preload,
      admissionBehavior: ApiAdmissionBehavior.dropIfUnavailable,
      cancelToken: inherited.cancelToken,
      canStart: inherited.canStart,
      allowCooldownRetry: false,
    );
    unawaited(
      runWithApiRequestContext(preloadContext, () async {
        try {
          await ref
              .read(favoritesProvider(config.auth).notifier)
              .checkFavorites(ids);
        } catch (error) {
          if (!isFavoriteRequestInterruption(error)) rethrow;
        }
      }),
    );
    unawaited(
      runWithApiRequestContext(preloadContext, () async {
        try {
          await ref
              .read(danbooruPostVotesProvider(config.auth).notifier)
              .getVotes(posts);
        } catch (error) {
          if (!isFavoriteRequestInterruption(error)) rethrow;
        }
      }),
    );
    ref.read(danbooruTagListProvider(config.auth).notifier).removeTags(ids);
  }

  return r.copyWith(
    posts: posts,
    exactResultCount: () => r.exactResultCount == null ? null : posts.length,
  );
}

List<Post> filterDanbooruPosts(List<Post> source, bool hideBannedPosts) {
  final posts = List<Post>.of(source);
  posts.removeWhere(
    (e) =>
        (hideBannedPosts && e.isBanned) ||
        (e.format == 'swf' || e.format == '.swf') ||
        e.metaTags.contains('flash'),
  );

  return posts;
}

final class DanbooruDownloadSource implements DownloadSourceProvider {
  const DanbooruDownloadSource();

  @override
  List<DownloadSource> getDownloadSources(BuildContext context, Post post) {
    return [
      if (post.thumbnailImageUrl.isNotEmpty)
        DownloadSource(
          url: post.thumbnailImageUrl,
          quality: 'preview',
          name: context.t.settings.download.qualities.preview,
        ),
      if (post case final Post danPost when danPost.url180x180.isNotEmpty)
        DownloadSource(
          url: danPost.url180x180,
          quality: '180x180',
          name: '180x180',
        ),
      if (post case final Post danPost when danPost.url360x360.isNotEmpty)
        DownloadSource(
          url: danPost.url360x360,
          quality: '360x360',
          name: '360x360',
        ),
      if (post case final Post danPost when danPost.url720x720.isNotEmpty)
        DownloadSource(
          url: danPost.url720x720,
          quality: '720x720',
          name: '720x720',
        ),
      if (post.sampleImageUrl.isNotEmpty)
        DownloadSource(
          url: post.sampleImageUrl,
          quality: 'sample',
          name: context.t.settings.download.qualities.sample,
        ),
      if (post.originalImageUrl.isNotEmpty)
        DownloadSource(
          url: post.originalImageUrl,
          quality: 'original',
          name: context.t.settings.download.qualities.original,
        ),
    ];
  }
}
