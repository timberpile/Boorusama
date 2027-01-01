import 'dart:async';

import '../../../../../foundation/loggers/providers.dart';
import '../../../../../core/configs/config/types.dart';
import '../../../../../core/posts/favorites/providers.dart';
import '../../../../../core/posts/favorites/src/widgets/favorite_action.dart';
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
import '../../../../../core/posts/listing/providers.dart';
import '../../../../../core/posts/listing/types.dart';
import '../../../../../core/posts/listing/widgets.dart';
import '../../../../../core/posts/post/providers.dart';
import '../../../../../core/posts/post/types.dart';
import '../../../../../core/posts/favorites/widgets.dart';
import '../../../../../core/search/search/routes.dart';
import '../../../../../core/settings/providers.dart';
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
  var _listRevision = 0;
  final _owner = Object();
  PostGridController<Post>? _grid;
  StateController<Map<Object, Map<int, FavoriteVerification>>>? _checks;

  // Only destructive refreshes publish to errors while refreshing. Failed
  // appends and query replacements retaining the previous rows keep their checks.
  void _onGridError() {
    final grid = _grid!;
    if (!grid.refreshing || grid.errors.value == null) return;
    _listRevision++;
    final checks = _checks;
    if (checks != null && checks.mounted && checks.state.containsKey(_owner)) {
      checks.state = {...checks.state}..remove(_owner);
    }
  }

  void _detachChecks() {
    final checks = _checks;
    _checks = null;
    // Riverpod disallows notifications during tree teardown.
    if (checks != null) {
      scheduleMicrotask(() {
        if (checks.mounted && checks.state.containsKey(_owner)) {
          checks.state = {...checks.state}..remove(_owner);
        }
      });
    }
  }

  @override
  void dispose() {
    _grid?.errors.removeListener(_onGridError);
    _detachChecks();
    super.dispose();
  }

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
    final provider = favoriteListChecksProvider(config.auth);
    final checks = ref.watch(provider.notifier);
    if (!identical(checks, _checks)) {
      _detachChecks();
      _checks = checks;
    }
    final unresolved = ref.watch(provider.select((lists) => lists[_owner]));
    final status =
        unresolved?.values.contains(FavoriteVerification.failed) ?? false
        ? FavoriteVerification.failed
        : unresolved?.values.firstOrNull;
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
                final replacesList =
                    page == 1 ||
                    retrySelfProof ||
                    ref.read(imageListingSettingsProvider).pageMode ==
                        PageMode.paginated;
                if (replacesList) _listRevision++;
                final revision = _listRevision;
                var firstNotification = true;
                return postRepo.getPosts(
                  appendMediaFilterTerms(query, terms),
                  page,
                  options: DanbooruOwnFavoritesFetchOptions(
                    owner: username,
                    retrySelfProof: retrySelfProof,
                    onVerification: (ids, check) {
                      if (!context.mounted ||
                          revision != _listRevision ||
                          !identical(checks, _checks) ||
                          ref.readConfig.search != config.search) {
                        return;
                      }
                      if (check == FavoriteVerification.failed &&
                          ids.isNotEmpty) {
                        ref
                            .read(loggerProvider)
                            .warn(
                              'Favorites',
                              'List verification failed. Retry Favorites.',
                            );
                      }
                      final rows = <int, FavoriteVerification>{
                        if (!replacesList || !firstNotification)
                          ...?checks.state[_owner],
                      };
                      firstNotification = false;
                      for (final id in ids) {
                        if (check == null) {
                          rows.remove(id);
                        } else {
                          rows[id] = check;
                        }
                      }
                      final next = {...checks.state}..remove(_owner);
                      if (rows.isNotEmpty) next[_owner] = rows;
                      checks.state = next;
                    },
                    isCurrent: () =>
                        context.mounted &&
                        _selection.active &&
                        revision == _listRevision &&
                        generation == _selectionGeneration &&
                        ref.readConfig.search == config.search &&
                        ref.readConfigAuth == config.auth,
                  ),
                );
              },
              builder: (context, controller) {
                if (!identical(_grid, controller)) {
                  _grid?.errors.removeListener(_onGridError);
                  _grid = controller;
                  controller.errors.addListener(_onGridError);
                }
                return PostGrid(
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
                    if (status != null)
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 4,
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Semantics(
                                  liveRegion: true,
                                  child: Text(
                                    status.label(context),
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodyMedium,
                                  ),
                                ),
                              ),
                              if (status == FavoriteVerification.failed)
                                TextButton(
                                  onPressed: () => controller.refresh(),
                                  child: Text(context.t.generic.action.retry),
                                ),
                            ],
                          ),
                        ),
                      ),
                    const SliverSizedBox(height: 5),
                  ],
                );
              },
            ),
          );
        },
      ),
    );
  }
}
