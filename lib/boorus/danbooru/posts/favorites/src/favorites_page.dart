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
import '../../../../../core/navigation/destination_id.dart';
import '../../../../../core/navigation/destination_profile_scope.dart';
import '../../../../../core/navigation/navigation_profile_picker.dart';
import '../../../../../core/posts/listing/widgets.dart';
import '../../../../../core/posts/post/providers.dart';
import '../../../../../core/posts/favorites/widgets.dart';
import '../../../../../core/search/search/routes.dart';
import '../../../../../core/widgets/widgets.dart';
import '../../listing/widgets.dart';
import '../../post/providers.dart';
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

class DanbooruFavoritesPageInternal extends ConsumerStatefulWidget {
  const DanbooruFavoritesPageInternal({
    required this.username,
    super.key,
  });

  final String username;

  @override
  ConsumerState<DanbooruFavoritesPageInternal> createState() =>
      _DanbooruFavoritesPageInternalState();
}

class _DanbooruFavoritesPageInternalState
    extends ConsumerState<DanbooruFavoritesPageInternal> {
  ({DestinationId? id, bool active}) _selection = (id: null, active: true);
  var _selectionGeneration = 0;
  var _retrySelfProof = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final destination = DestinationScope.maybeOf(context);
    final selection = (
      id: destination?.id,
      active: destination?.active ?? true,
    );
    if (selection == _selection) return;
    _selection = selection;
    // A retained Favorites branch can be selected again before a read returns.
    _selectionGeneration++;
  }

  @override
  Widget build(BuildContext context) {
    final username = widget.username;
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
              onRefresh: () => _retrySelfProof = true,
              fetcher: (page) {
                final generation = _selectionGeneration;
                final retrySelfProof = _retrySelfProof;
                _retrySelfProof = false;
                return postRepo.getPosts(
                  appendMediaFilterTerms(query, terms),
                  page,
                  options: DanbooruOwnFavoritesFetchOptions(
                    owner: username,
                    retrySelfProof: retrySelfProof,
                    isCurrent: () =>
                        context.mounted &&
                        _selection.active &&
                        generation == _selectionGeneration &&
                        ref.readConfig.search == config.search &&
                        ref.readConfigAuth == config.auth,
                  ),
                );
              },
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
