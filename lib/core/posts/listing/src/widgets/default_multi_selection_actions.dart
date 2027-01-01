import '../../../../../../boorus/registry.dart';
import '../../../../boorus/engine/providers.dart';
import '../../../../configs/manage/widgets.dart';
import 'post_grid_item.dart';
import '../../../../configs/config/types.dart';
import '../../../../bookmarks/src/data/bookmark_convert.dart';
import '../../../../bookmarks/src/providers/bookmark_button_state_provider.dart';
import '../types/post_action_snapshot.dart';
import '../routes/route_utils.dart';
import 'post_actions.dart';
import '../types/post_search_actions.dart';

// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/material.dart';
import 'package:kurumi/kurumi.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:selection_mode/selection_mode.dart';

// Project imports:
import '../../../../../../core/widgets/widgets.dart';
import '../../../../bookmarks/widgets.dart';
import '../../../../configs/config/providers.dart';
import '../../../../local_media/local_media_reference.dart';
import '../../../post/types.dart';
import '../../../favorites/src/types/native_favorite_selection.dart';
import '../../../favorites/src/widgets/native_favorite_selection.dart';
import '../../../cross_profile_lookup/bulk_lookup_widgets.dart';
import 'post_grid_controller.dart';

class DefaultMultiSelectionActions<T extends Post> extends ConsumerWidget {
  const DefaultMultiSelectionActions({
    required this.postController,
    super.key,
    this.extraActions,
    this.onBulkDownload,
    this.bookmark = true,
    this.selectedPostsBuilder,
    this.selectedFavoriteGroups,
    this.favoriteSourceIsCurrent,
  });

  final PostGridController<T> postController;
  final bool bookmark;
  final List<T> Function(SelectionModeController)? selectedPostsBuilder;
  final List<NativeFavoriteSelectionSource?> Function(WidgetRef ref)?
  selectedFavoriteGroups;
  final bool Function()? favoriteSourceIsCurrent;
  final Future<void> Function(List<T> selectedPosts)? onBulkDownload;
  final List<Widget> Function(List<T> selectedPosts)? extraActions;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = SelectionMode.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([controller, postController]),
      builder: (context, _) {
        final selected = postController.refreshing
            ? <T>[]
            : selectedPostsBuilder?.call(controller) ??
                  controller
                      .selectedFrom(postController.itemsNotifier.value)
                      .toList();
        if (controller.selection.isEmpty ||
            postController.refreshing ||
            (selected.isEmpty && selectedPostsBuilder == null)) {
          return const SizedBox.shrink();
        }
        final snapshot = PostActionSnapshot.watch(ref, selected);
        final ownFavorites = NativeFavoriteOwnList.profileIdOf(context);
        final container = ProviderScope.containerOf(context, listen: false);
        final groups = selectedFavoriteGroups?.call(ref) ?? const [];
        // A saved Page or Video is a Post for download and local actions,
        // but only its engine knows the remote Favorites identity.
        final registry = ref.watch(booruRegistryProvider);
        bool native(Post post) =>
            registry.getFavoriteSelection(post.origin.booruType) != null;
        final hasNativePosts = selected.any(native);
        final favoritePosts = hasNativePosts
            ? PostActionSnapshot.watch(
                ref,
                selected.where((post) => !native(post)),
              )
            : snapshot;
        final separatePosts =
            (groups.isNotEmpty || hasNativePosts) &&
            canFavoritePosts(ref, favoritePosts);
        final nativeFavorite = buildNativeFavoriteSelectionAction(
          context,
          ref,
          separatePostCount: separatePosts
              ? selected.where((post) => !native(post)).length
              : 0,
          selection: controller,
          sourceIsCurrent: () =>
              !postController.refreshing &&
              !postController.replacingQuery &&
              (favoriteSourceIsCurrent?.call() ?? true) &&
              snapshot.isCurrent(container),
          sources: [
            for (final post in selected)
              if (!separatePosts || native(post))
                if (snapshot.configFor(post) case final config?)
                  NativeFavoriteSelectionSource.post(
                    config,
                    post,
                    onPreview: () =>
                        goToImagePreviewPage(context, post, config.auth),
                    access: snapshot.access,
                    ownFavorites: ownFavorites == config.id,
                  )
                else
                  null,
            ...groups,
          ],
        );
        if (selected.isEmpty) {
          final extras = [?nativeFavorite, ...?extraActions?.call(selected)];
          return extras.isEmpty
              ? const SizedBox.shrink()
              : MultiSelectionActionBar(children: extras);
        }
        final selectedPosts = snapshot.posts.cast<T>();
        final actions = _PostActionsBar(
          snapshot: snapshot,
          favoritePosts: favoritePosts,
          separatePosts: separatePosts,
          bookmark: bookmark,
          onBulkDownload: onBulkDownload == null
              ? null
              : () => onBulkDownload!(selectedPosts),
          extraActions: extraActions?.call(selectedPosts) ?? const [],
          nativeFavorite: nativeFavorite,
        );
        final config = snapshot.commonConfig;
        return config == null
            ? actions
            : CurrentBooruConfigScope(config: config, child: actions);
      },
    );
  }
}

class _PostActionsBar extends ConsumerWidget {
  const _PostActionsBar({
    required this.snapshot,
    required this.favoritePosts,
    required this.separatePosts,
    required this.bookmark,
    required this.extraActions,
    this.onBulkDownload,
    this.nativeFavorite,
  });
  final PostActionSnapshot snapshot;
  final PostActionSnapshot favoritePosts;
  final bool separatePosts;
  final bool bookmark;
  final List<Widget> extraActions;
  final MultiSelectButton? nativeFavorite;
  final Future<void> Function()? onBulkDownload;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final container = ProviderScope.containerOf(context, listen: false);
    final actions = postActionDefinitions(
      context,
      ref,
      snapshot,
      favoritePosts: favoritePosts,
      separatePosts: separatePosts,
      downloadOverride: snapshot.isSingle ? null : onBulkDownload,
    );
    final singlePost = snapshot.isSingle ? snapshot.posts.single : null;
    final localSelection = snapshot.posts.every(
      (post) => post.booruData is LocalMediaPostData,
    );
    // An unresolved stored post may still be bookmarked locally, but must not
    // inherit credentials from whichever unrelated Browse account is active.
    final bookmarkAuth = snapshot.commonConfig?.auth ?? BooruConfig.empty.auth;
    final bookmarkState =
        singlePost == null || !bookmark || !snapshot.canBookmark
        ? null
        : ref.watch(
            bookmarkButtonStateProvider(
              bookmarkIdentityForPost(singlePost, bookmarkAuth.booruIdHint),
            ),
          );
    final bookmarkPresentation = bookmarkState?.presentation;
    final membershipCount = bookmarkPresentation?.namedGroupCount ?? 0;
    VoidCallback? showBookmarkPicker;
    final searchActions = PostSearchActionsScope.maybeOf(context);
    final presentation = singlePost == null
        ? null
        : ref.watch(
            booruPostPresentationProvider(
              PostPresentationRequest(
                origin: singlePost.origin,
                data: singlePost.booruData,
              ),
            ),
          );
    // Give the three primary actions room before fitting a fourth caption.
    final largeFavoriteLabels =
        MediaQuery.textScalerOf(context).scale(10) >= 16 &&
        MediaQuery.sizeOf(context).width < 440 &&
        actions.any(
          (action) =>
              action.id == PostActionId.favorite ||
              action.id == PostActionId.unfavorite,
        );
    return MultiSelectionActionBar(
      maxVisibleButtons: largeFavoriteLabels ? 4 : 5,
      children: [
        ?nativeFavorite,
        for (final action in actions.where(
          (a) =>
              a.id == PostActionId.download ||
              a.id == PostActionId.favorite ||
              a.id == PostActionId.unfavorite,
        ))
          MultiSelectButton(
            primary:
                action.id != PostActionId.download ||
                !largeFavoriteLabels ||
                !(nativeFavorite?.textOnly ?? false),
            decorate: action.pendingLabel == null
                ? null
                : (_, child) => Semantics(
                    label: action.pendingLabel,
                    button: true,
                    enabled: false,
                    excludeSemantics: true,
                    child: child,
                  ),
            wrapLabel:
                separatePosts ||
                largeFavoriteLabels ||
                action.id != PostActionId.download,
            name: action.label,
            icon: Icon(action.icon),
            onPressed: action.enabled ? () => action.execute() : null,
          ),
        if (canStartBulkLookup(snapshot))
          MultiSelectButton(
            key: const Key('selection-bulk-lookup'),
            menuOnly: !localSelection,
            primary: localSelection,
            wrapLabel: localSelection,
            name: context.t.post.cross_profile.action,
            icon: const Icon(Icons.travel_explore),
            onPressed: () async {
              final selection = SelectionMode.of(context);
              await startBulkLookup(
                ref,
                snapshot,
                onStarted: selection.disable,
              );
            },
          ),
        if (bookmark && snapshot.canBookmark)
          if (singlePost != null)
            MultiSelectButton(
              key: const Key('selection-single-bookmark'),
              decorate: (context, child) => BookmarkGroupPickerAnchor(
                key: ValueKey((singlePost.origin, singlePost.id, bookmarkAuth)),
                request: PostBookmarkPickerRequest(
                  config: bookmarkAuth,
                  post: singlePost,
                ),
                builder: (context, showPicker) {
                  showBookmarkPicker = showPicker;
                  return child;
                },
              ),
              primary: true,
              wrapLabel: largeFavoriteLabels || nativeFavorite != null,
              name: context.t.post.action.bookmark,
              icon: Badge(
                isLabelVisible: membershipCount > 1,
                label: Text('$membershipCount'),
                child: Icon(
                  Symbols.bookmark,
                  fill: (bookmarkPresentation?.isBookmarked ?? false) ? 1 : 0,
                ),
              ),
              onPressed: (bookmarkState?.isLoading ?? false)
                  ? null
                  : () {
                      if (!snapshot.isCurrent(container)) {
                        Kurumi.showErrorToast(
                          context,
                          context.t.post.action.operation_failed,
                        );
                        return;
                      }
                      showBookmarkPicker?.call();
                    },
            )
          else
            MultiSelectPopupButton(
              key: const Key('selection-batch-bookmarks'),
              wrapLabel: largeFavoriteLabels || nativeFavorite != null,
              name: context.t.post.action.bookmark,
              enabled: true,
              icon: const Icon(Symbols.bookmark_add),
              items: [
                BookmarkMultiSelectionMenu(
                  posts: snapshot.posts,
                  config: ref.watchConfigAuth,
                  onCompleted: () async {},
                ),
              ],
            ),
        for (final action in actions.where(
          (a) =>
              a.id != PostActionId.download &&
              a.id != PostActionId.favorite &&
              a.id != PostActionId.unfavorite,
        ))
          MultiSelectButton(
            menuOnly: !(snapshot.isSingle && action.id == PostActionId.share),
            name: action.label,
            icon: Icon(action.icon),
            onPressed: action.enabled ? () => action.execute() : null,
          ),
        if (singlePost != null &&
            searchActions != null &&
            searchActions.availableFor(singlePost, snapshot.commonConfig?.id))
          MultiSelectPopupButton(
            name: context.t.post.action.modify_search,
            wrapLabel: true,
            enabled: true,
            icon: const Icon(Icons.manage_search),
            items: [
              for (final direction in PostIdSearchDirection.values)
                KurumiPopupMenuItem(
                  title: Text(switch (direction) {
                    PostIdSearchDirection.fromHere =>
                      context.t.post.action.posts_from_here,
                    PostIdSearchDirection.untilHere =>
                      context.t.post.action.posts_until_here,
                  }),
                  onTap: () {
                    final selection = SelectionMode.of(context);
                    final feedback = Navigator.of(
                      context,
                      rootNavigator: true,
                    ).context;
                    if (searchActions.apply(singlePost, direction)) {
                      selection.disable();
                    } else if (feedback.mounted) {
                      Kurumi.showErrorToast(
                        feedback,
                        context.t.post.action.operation_failed,
                      );
                    }
                  },
                ),
            ],
          ),
        ...extraActions,
        if (singlePost != null &&
            presentation is BooruPostSingleActionsPresentation &&
            presentation!.supports(singlePost.booruData))
          ...(presentation as BooruPostSingleActionsPresentation)
              .buildSingleSelectionActions(context, ref: ref, post: singlePost),
      ],
    );
  }
}
