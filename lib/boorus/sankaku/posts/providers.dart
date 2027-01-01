// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Project imports:
import '../../../core/configs/config/types.dart';
import '../../../core/posts/details/types.dart';
import '../../../core/posts/post/providers.dart';
import '../../../core/posts/post/types.dart';
import '../../../core/settings/providers.dart';
import '../client_provider.dart';
import '../favorites/providers.dart';
import '../search/tag_query_composer.dart';
import 'parser.dart';

final sankakuPseudoIdGeneratorProvider = Provider((ref) {
  return PostIdGenerator();
});

final sankakuPostRepoProvider =
    Provider.family<PostRepository<Post>, BooruConfigSearch>(
      (ref, config) {
        final client = ref.watch(sankakuClientProvider(config.auth));
        final idGenerator = ref.watch(sankakuPseudoIdGeneratorProvider);
        final tagComposer = ref.watch(sankakuTagQueryComposerProvider(config));

        return _SankakuPostRepository(
          login: config.auth.login,
          tagComposer: tagComposer,
          getSettings: () async =>
              ref.read(listingSettingsForAuthProvider(config.auth)),
          fetchSingle: (id, {options}) async {
            final stringId = id as StringPostId?;

            if (stringId == null) return Future.value();

            final observe = ref
                .read(sankakuFavoritesProvider(config.auth).notifier)
                .beginRead();
            final post = await client.getPost(id: stringId.value);

            if (post == null) return null;

            final data = postDtoToPost(post, idGenerator, null);

            observe([post]);

            return data;
          },
          fetch: (tags, page, {limit, options}) async {
            final observe = ref
                .read(sankakuFavoritesProvider(config.auth).notifier)
                .beginRead(ownFavorites: options is _OwnFavorites);
            final posts = await client.getPosts(
              tags: tags,
              page: page,
              limit: limit,
            );

            final data = posts
                .map(
                  (e) => postDtoToPost(
                    e,
                    idGenerator,
                    PostMetadata(
                      page: page,
                      search: tags.join(' '),
                      limit: limit,
                    ),
                  ),
                )
                .toList();

            observe(posts);

            return data.toResult();
          },
        );
      },
    );

// Capture the original account query before composition adds and deduplicates
// profile filters. Identical outgoing tags can also come from a general search.
class _SankakuPostRepository extends PostRepositoryBuilder<Post> {
  _SankakuPostRepository({
    required this.login,
    required super.tagComposer,
    required super.getSettings,
    required super.fetchSingle,
    required super.fetch,
  });

  final String? login;

  @override
  PostsOrError<Post> getPosts(
    String tags,
    int page, {
    int? limit,
    PostFetchOptions? options,
  }) => super.getPosts(
    tags,
    page,
    limit: limit,
    options: tags == 'fav:$login'
        ? _OwnFavorites(options ?? PostFetchOptions.defaults)
        : options,
  );
}

class _OwnFavorites extends PostFetchOptions {
  _OwnFavorites(PostFetchOptions options)
    : super(
        cascadeRequest: options.cascadeRequest,
        prepareGroupRows: options.prepareGroupRows,
        useCursor: options.useCursor,
        cursor: options.cursor,
      );
}

final sankakuUploaderQueryProvider = Provider.family<UploaderQuery?, Post>((
  ref,
  post,
) {
  return switch (post.uploaderName) {
    final uploader? => UserColonUploaderQuery(uploader),
    _ => null,
  };
});
