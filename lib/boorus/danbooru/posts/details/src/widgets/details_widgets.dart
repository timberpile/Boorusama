// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:foundation/widgets.dart';
import 'package:kurumi/material.dart';
import 'package:sliver_tools/sliver_tools.dart';

// Project imports:
import '../../../../../../core/artists/types.dart';
import '../../../../../../core/configs/config/providers.dart';
import '../../../../../../core/posts/details/types.dart';
import '../../../../../../core/posts/details_parts/widgets.dart';
import '../../../../../../core/posts/post/types.dart' show postViewerIdentity;
import '../../../../../../core/posts/sources/types.dart';
import '../../../../../../core/search/following_topics/src/widgets/topic_follow_control.dart';
import '../../../../../../core/routers/utils.dart';
import '../../../../../../core/widgets/booru_visibility_detector.dart';
import '../../../../artists/commentaries/providers.dart';
import '../../../../comments/comment/providers.dart';
import '../../../../pools/pool/widgets.dart';
import '../../../post/types.dart';
import '../../../../artists/artist/src/widgets/danbooru_artist_portrait.dart';
import '../providers.dart';
import 'danbooru_file_details.dart';
import 'danbooru_post_stats_tile.dart';
import 'danbooru_related_posts_section.dart';
import 'danbooru_tags_tile.dart';

class DanbooruPoolTiles extends ConsumerStatefulWidget {
  const DanbooruPoolTiles({super.key});

  @override
  ConsumerState<DanbooruPoolTiles> createState() => _DanbooruPoolTilesState();
}

class _DanbooruPoolTilesState extends ConsumerState<DanbooruPoolTiles> {
  late final VisibilityController _visController;

  @override
  void initState() {
    super.initState();
    _visController = VisibilityController();
  }

  @override
  void dispose() {
    _visController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final post = InheritedPost.of<Post>(context);
    final params = (ref.watchConfigAuth, post.id);

    return MultiSliver(
      children: [
        SliverToBoxAdapter(
          child: BooruVisibilityDetector(
            childKey: Key('pool-tiles-${post.id}'),
            controller: _visController,
          ),
        ),
        SliverToBoxAdapter(
          child: ListenableBuilder(
            listenable: _visController,
            builder: (context, child) => _visController.isVisible
                ? ref
                      .watch(danbooruPostDetailsPoolsProvider(params))
                      .maybeWhen(
                        data: (pools) => PoolTiles(pools: pools),
                        orElse: () => const SizedBox.shrink(),
                      )
                : const SizedBox.shrink(),
          ),
        ),
      ],
    );
  }
}

class DanbooruInformationSection extends ConsumerWidget {
  const DanbooruInformationSection({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final post = InheritedPost.of<Post>(context);

    return SliverToBoxAdapter(
      child: SimpleInformationSection(
        post: post,
        showSource: true,
      ),
    );
  }
}

class DanbooruArtistInfoSection extends ConsumerWidget {
  const DanbooruArtistInfoSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final post = InheritedPost.of<Post>(context);
    final params = (ref.watchConfigAuth, post.id);
    final artistTags = post.artistTags ?? const <String>{};

    return SliverToBoxAdapter(
      child: DanbooruArtistInfo(
        key: ValueKey(postViewerIdentity(post)),
        commentary: ref
            .watch(danbooruArtistCommentaryProvider(params))
            .maybeWhen(
              data: (commentary) => commentary,
              orElse: () => const ArtistCommentary.empty(),
            ),
        artistTags: artistTags,
        source: post.source,
      ),
    );
  }
}

class DanbooruArtistInfo extends ConsumerWidget {
  const DanbooruArtistInfo({
    required this.commentary,
    required this.artistTags,
    required this.source,
    super.key,
  });

  final ArtistCommentary commentary;
  final Set<String> artistTags;
  final PostSource source;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tags = artistTags.where((tag) => tag.trim().isNotEmpty).toSet();
    return ArtistSection(
      commentary: commentary,
      collapseLongDescription: true,
      artistTags: tags,
      source: source,
      artistAvatarBuilder: (artist, placeholder) => DanbooruArtistPortrait(
        artist: artist,
        source: source.url,
        placeholder: placeholder,
        dimension: 40,
      ),
      onArtistTap: (tag) => goToArtistPage(ref, tag),
      inlineAction: tags.length == 1
          ? FollowTopicButton(query: tags.single, compact: true)
          : null,
    );
  }
}

class DanbooruTagsSection extends ConsumerWidget {
  const DanbooruTagsSection({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final post = InheritedPost.of<Post>(context);

    return SliverToBoxAdapter(
      child: DanbooruTagsTile(post: post),
    );
  }
}

class DanbooruStatsSection extends ConsumerWidget {
  const DanbooruStatsSection({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final post = InheritedPost.of<Post>(context);
    final data = InheritedPost.presentationOf(context).data<DanbooruPostData>();
    final params = (ref.watchConfigAuth, post.id);

    return SliverToBoxAdapter(
      child: DanbooruPostStatsTile(
        post: post,
        data: data,
        commentCount: ref
            .watch(danbooruCommentCountProvider(params))
            .valueOrNull,
      ),
    );
  }
}

class DanbooruFileDetailsSection extends ConsumerWidget {
  const DanbooruFileDetailsSection({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final post = InheritedPost.of<Post>(context);
    final data = InheritedPost.presentationOf(context).data<DanbooruPostData>();

    return SliverToBoxAdapter(
      child: DanbooruFileDetails(post: post, data: data),
    );
  }
}

class DanbooruRelatedPostsSection2 extends ConsumerWidget {
  const DanbooruRelatedPostsSection2({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final post = InheritedPost.of<Post>(context);

    return ref
        .watch(
          danbooruPostDetailsChildrenProvider(
            (ref.watchConfigFilter, ref.watchConfig, post),
          ),
        )
        .maybeWhen(
          data: (posts) => DanbooruRelatedPostsSection(
            posts: posts,
            currentPost: post,
          ),
          orElse: () => const SliverSizedBox.shrink(),
        );
  }
}

class DanbooruCharacterListSection extends ConsumerWidget {
  const DanbooruCharacterListSection({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final post = InheritedPost.of<Post>(context);

    return SliverCharacterPostList(tags: post.characterTags ?? const {});
  }
}
