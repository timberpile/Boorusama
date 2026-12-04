import '../../../../../core/configs/config/types.dart';
import '../../../../../core/posts/filter/src/widgets/media_filter_view.dart';
import '../../../../../core/search/options/media_filter_query.dart';

// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:foundation/widgets.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/material.dart';
import 'package:material_symbols_icons/symbols.dart';

// Project imports:
import '../../../../../core/configs/auth/widgets.dart';
import '../../../../../core/configs/config/providers.dart';
import '../../../../../core/navigation/navigation_profile_picker.dart';
import '../../../../../core/posts/listing/widgets.dart';
import '../../../../../core/posts/post/providers.dart';
import '../../../../../core/posts/favorites/widgets.dart';
import '../../../../../core/search/search/routes.dart';
import '../../../../../core/widgets/widgets.dart';
import '../../listing/widgets.dart';
import 'types/favorite.dart';

class DanbooruFavoritesPage extends ConsumerWidget {
  const DanbooruFavoritesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final config = ref.watchConfigAuth;

    return BooruConfigAuthFailsafe(
      unauthorizedBuilder: (_) => const FavoritesUnavailablePage(),
      builder: (_) => DanbooruFavoritesPageInternal(
        username: config.login!,
      ),
    );
  }
}

class DanbooruFavoritesPageInternal extends ConsumerWidget {
  const DanbooruFavoritesPageInternal({
    required this.username,
    super.key,
  });

  final String username;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final config = ref.watchConfig;
    final query = buildFavoriteQuery(username);
    final postRepo = ref.watch(originAwarePostRepoProvider(config));

    return MediaFilterView(
      key: MediaFilterViewKey((config.id, config.auth, username)),
      collectionControls: true,
      resolve: (filter) => resolveMediaFilter(config.search, filter, query),
      child: Builder(
        builder: (context) {
          final terms = MediaFilterScope.maybeOf(context)!.nativeTerms;
          return CustomContextMenuOverlay(
            child: PostScope(
              nativeMediaQuery: terms.join(' '),
              cancelRefreshRequests: true,
              fetcher: (page) => postRepo.getPosts(
                appendMediaFilterTerms(query, terms),
                page,
              ),
              builder: (context, controller) => PostGrid(
                controller: controller,
                compactErrors: true,
                itemBuilder: (context, index, scrollController, useHero) =>
                    DanbooruPostListingContextMenu(
                      index: index,
                      controller: controller,
                      child: DefaultDanbooruImageGridItem(
                        index: index,
                        autoScrollController: scrollController,
                        controller: controller,
                        useHero: useHero,
                      ),
                    ),
                sliverHeaders: [
                  KurumiSliverAppBar(
                    title: Text(context.t.profile.favorites),
                    actions: [
                      IconButton(
                        icon: const Icon(Symbols.search),
                        onPressed: () {
                          goToSearchPage(
                            ref,
                            tag: query,
                          );
                        },
                      ),
                      const NavigationProfilePicker(favorites: true),
                      const FavoritesPageMenu(),
                    ],
                  ),
                  const SliverSizedBox(height: 5),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
