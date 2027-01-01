// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kurumi/material.dart';

// Project imports:
import '../../../../../core/configs/config/providers.dart';
import '../../../../../core/configs/config/types.dart';
import '../../../../../core/posts/details_parts/src/toolbars/viewer_toolbar_profile_actions.dart';
import '../../../../../core/posts/details/types.dart';
import '../../../../../core/posts/details_parts/widgets.dart';
import '../../../../../core/posts/favorites/widgets.dart';
import '../../../../../core/posts/post/types.dart';
import '../../../favorites/providers.dart';
import '../../../moebooru.dart';

ViewerToolbarProfileActions moebooruViewerToolbarActions(
  Ref ref,
  BooruConfig profile,
) {
  final auth = profile.auth;
  return ref.watch(moebooruProvider).supportsFavorite(auth.url)
      ? standardViewerToolbarActions(
          ref,
          auth,
          favorite: ref.watch(moebooruCanFavoriteProvider(auth)),
          visibleCount: 4,
        )
      : standardViewerToolbarActions(ref, auth);
}

class MoebooruPostDetailsActionToolbar extends ConsumerWidget {
  const MoebooruPostDetailsActionToolbar({
    super.key,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final config = ref.watchConfigAuth;
    final post = InheritedPost.of<Post>(context);
    final booru = ref.watch(moebooruProvider);

    return SliverToBoxAdapter(
      child: booru.supportsFavorite(config.url)
          ? _Toolbar<Post>(post: post)
          : DefaultPostActionToolbar<Post>(post: post),
    );
  }
}

class _Toolbar<T extends Post> extends ConsumerWidget {
  const _Toolbar({
    required this.post,
  });

  final T post;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final config = ref.watchConfigAuth;
    final notifier = ref.watch(moebooruFavoritesProvider(post.id).notifier);
    final isFaved = ref
        .watch(moebooruFavoritesProvider(post.id))
        ?.contains(config.login);
    final profile = ref.watchConfig;
    final isAuthorized =
        profile.auth == config &&
        ref.watch(moebooruCanFavoriteProvider(config));
    final repository = ref.watch(
      moebooruConfirmedFavoriteRepoProvider(profile),
    );
    bool isCurrent() =>
        context.mounted &&
        ref.readConfig.id == profile.id &&
        ref.readConfigAuth == config;

    return SimplePostActionToolbar(
      post: post,
      maxVisibleButtons: 4,
      onStartSlideshow: PostDetailsPageViewScope.of(context).startSlideshow,
      favoriteButton: isAuthorized
          ? FavoritePostButton(
              isFaved: isFaved,
              isAuthorized: isAuthorized,
              isCurrent: isCurrent,
              addFavorite: () => notifier.setFavorite(repository, true),
              removeFavorite: () => notifier.setFavorite(repository, false),
            )
          : null,
    );
  }
}
