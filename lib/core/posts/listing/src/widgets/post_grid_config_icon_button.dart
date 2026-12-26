// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/cupertino.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:selection_mode/selection_mode.dart';

// Project imports:
import '../../../../../boorus/danbooru/blacklist/routes.dart';
import '../../../../blacklists/providers.dart';
import '../../../../blacklists/routes.dart';
import '../../../../boorus/booru/types.dart';
import '../../../../boorus/engine/providers.dart';
import '../../../../config_widgets/website_logo.dart';
import '../../../../configs/config/providers.dart';
import '../../../../configs/create/routes.dart';
import '../../../../images/types.dart';
import '../../../../settings/providers.dart';
import '../../../../settings/routes.dart';
import '../../../../settings/widgets.dart';
import '../../../../settings/src/widgets/related_posts_grouping_setting.dart';
import '../../../post/types.dart';
import '../types/grid_size.dart';
import '../types/image_list_type.dart';
import '../types/page_mode.dart';
import 'post_grid_controller.dart';
import 'timeline_header_sliver.dart';
import 'timeline_toolbar_host.dart';

class PostGridConfigIconButton<T> extends ConsumerWidget {
  const PostGridConfigIconButton({
    required this.postController,
    super.key,
    this.showBlacklist = true,
    this.selectionModeController,
    this.itemCount,
    this.showWhenEmpty = false,
    this.extraItems = const [],
    this.menuLabel,
    this.viewOptionsLabel,
    this.icon,
  });

  final PostGridController<Post> postController;
  final bool showBlacklist;
  final bool showWhenEmpty;
  final List<Widget> extraItems;
  final String? menuLabel;
  final String? viewOptionsLabel;
  final Widget? icon;
  final SelectionModeController? selectionModeController;

  /// Mixed timelines can contain selectable native Groups without any Posts.
  /// Post-only operations still use the Post controller's actual contents.
  final int? itemCount;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selectionModeController =
        this.selectionModeController ?? SelectionMode.of(context);

    return ListenableBuilder(
      listenable: selectionModeController,
      builder: (context, _) {
        return !selectionModeController.isActive
            ? _buildMenuButton(context, ref)
            : const SizedBox.shrink();
      },
    );
  }

  Widget _buildMenuButton(BuildContext context, WidgetRef ref) {
    return Consumer(
      builder: (_, ref, _) {
        final config = ref.watchConfigFilter;
        final colors =
            Theme.of(context).extension<KurumiExtendedColorScheme>() ??
            const KurumiExtendedColorScheme();

        final settingsNotifier = ref.watch(settingsNotifierProvider.notifier);
        final postStatsPageBuilder = ref
            .watch(booruBuilderProvider(config.auth))
            ?.postStatisticsPageBuilder;

        final blacklistEntries = ref
            .watch(blacklistTagEntriesProvider(config))
            .valueOrNull;
        final selectionModeController =
            this.selectionModeController ?? SelectionMode.of(context);

        return ValueListenableBuilder(
          valueListenable: postController.itemsNotifier,
          builder: (_, posts, _) {
            final hasItems = (itemCount ?? posts.length) > 0;
            return hasItems || showWhenEmpty
                ? KurumiPopupMenuButton(
                    icon: icon,
                    iconPadding: menuLabel == null
                        ? const EdgeInsets.all(6)
                        : const EdgeInsets.all(12),
                    semanticLabel: menuLabel,
                    tooltip: menuLabel,
                    iconBackgroundColor:
                        context
                                    .findAncestorWidgetOfExactType<
                                      TimelineHeaderSliver
                                    >() !=
                                null ||
                            TimelineToolbarHostScope.maybeOf(context) != null
                        ? Colors.transparent
                        : colors.surfaceContainerOverlay,
                    iconColor: colors.onSurfaceContainerOverlay,
                    items: [
                      ...extraItems,
                      if (hasItems)
                        KurumiPopupMenuItem(
                          title: Text(context.t.generic.action.select),
                          icon: const Icon(
                            Symbols.select_all,
                            size: 18,
                          ),
                          onTap: () => selectionModeController.enable(),
                        ),
                      if (postStatsPageBuilder != null && posts.isNotEmpty)
                        KurumiPopupMenuItem(
                          onTap: () {
                            Navigator.of(context).push(
                              CupertinoPageRoute(
                                settings: const RouteSettings(
                                  name: 'post_statistics',
                                ),
                                builder: (_) => postStatsPageBuilder(
                                  context,
                                  postController.items,
                                ),
                              ),
                            );
                          },
                          title: Text(context.t.posts.actions.stats),
                          icon: const Icon(
                            Symbols.bar_chart,
                            size: 18,
                          ),
                        ),
                      if (showBlacklist &&
                          blacklistEntries != null &&
                          blacklistEntries.isNotEmpty)
                        KurumiPopupMenuItem(
                          onTap: () {
                            // check if all entries are global then just open the global blacklist page
                            final isGlobal = blacklistEntries.every(
                              (element) =>
                                  element.source == BlacklistSource.global,
                            );

                            if (isGlobal) {
                              goToGlobalBlacklistedTagsPage(ref);
                            } else {
                              Kurumi.showAppModalBottomSheet(
                                context: context,
                                routeSettings: const RouteSettings(
                                  name: 'edit_blacklist_select',
                                ),
                                builder: (_) =>
                                    const EditBlacklistActionSheet(),
                              );
                            }
                          },
                          title: Text(
                            context.t.posts.actions.edit_blacklist,
                          ),
                          icon: const Icon(
                            Symbols.block,
                            size: 18,
                          ),
                        ),
                      KurumiPopupMenuItem(
                        onTap: () =>
                            _showViewOptions(context, settingsNotifier),
                        title: Text(
                          viewOptionsLabel ??
                              context.t.posts.actions.view_options,
                        ),
                        icon: const Icon(
                          Symbols.settings,
                          size: 18,
                        ),
                      ),
                    ],
                  )
                : const SizedBox.shrink();
          },
        );
      },
    );
  }

  Future<void> _showViewOptions(
    BuildContext context,
    SettingsNotifier settingsNotifier,
  ) {
    return Kurumi.showAppModalBottomSheet(
      context: context,
      routeSettings: const RouteSettings(name: 'grid_config'),
      builder: (_) => PostGridActionSheet(
        postController: postController,
        onModeChanged: (mode) => settingsNotifier.updateWith(
          (s) => s.copyWith(
            listing: s.listing.copyWith(pageMode: mode),
          ),
        ),
        onGridChanged: (grid) => settingsNotifier.updateWith(
          (s) => s.copyWith(
            listing: s.listing.copyWith(gridSize: grid),
          ),
        ),
        onImageListChanged: (imageListType) => settingsNotifier.updateWith(
          (s) => s.copyWith(
            listing: s.listing.copyWith(imageListType: imageListType),
          ),
        ),
        onImageQualityChanged: (imageQuality) => settingsNotifier.updateWith(
          (s) => s.copyWith(
            listing: s.listing.copyWith(imageQuality: imageQuality),
          ),
        ),
      ),
    );
  }
}

class EditBlacklistActionSheet extends ConsumerWidget {
  const EditBlacklistActionSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final config = ref.watchConfigFilter;
    final colorScheme = Kurumi.themeOf(context).colorScheme;

    return ref
        .watch(blacklistTagEntriesProvider(config))
        .when(
          data: (entries) {
            final sources = entries.map((e) => e.source).toSet()
              ..remove(BlacklistSource.mandatory);

            return sources.isNotEmpty
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ...sources.map(
                        (e) => ListTile(
                          leading: Container(
                            margin: const EdgeInsets.symmetric(
                              horizontal: 16,
                            ),
                            child: switch (e) {
                              BlacklistSource.global => Image.asset(
                                'assets/images/logo.png',
                                width: 24,
                                height: 24,
                                isAntiAlias: true,
                                filterQuality: FilterQuality.none,
                              ),
                              BlacklistSource.mandatory ||
                              BlacklistSource.booruSpecific =>
                                ConfigAwareWebsiteLogo(
                                  url: config.auth.url,
                                  width: 24,
                                  height: 24,
                                ),
                              BlacklistSource.config => Icon(
                                Icons.settings,
                                color: colorScheme.onSurfaceVariant,
                              ),
                            },
                          ),
                          onTap: () {
                            if (e == BlacklistSource.global) {
                              goToGlobalBlacklistedTagsPage(ref);
                            } else if (e == BlacklistSource.config) {
                              goToUpdateBooruConfigPage(
                                ref,
                                config: ref.readConfig,
                                initialTab: 'search',
                              );
                            } else {
                              //FIXME: if more booru specific blacklist pages are added, we should move this to the builder
                              if (config.auth.booruType == BooruType.danbooru) {
                                goToBlacklistedTagPage(ref);
                              }
                            }
                            Navigator.of(context).pop();
                          },
                          title: switch (e) {
                            BlacklistSource.global => Text(
                              context.t.posts.actions.edit_global_blacklist,
                            ),
                            BlacklistSource.mandatory ||
                            BlacklistSource.booruSpecific => Text(
                              context
                                  .t
                                  .posts
                                  .actions
                                  .edit_booru_specific_blacklist,
                            ),
                            BlacklistSource.config => Text(
                              context.t.posts.actions.edit_profile_blacklist,
                            ),
                          },
                        ),
                      ),
                    ],
                  )
                : Center(
                    child: Text(
                      context.t.blacklist.manage.empty_blacklist,
                    ),
                  );
          },
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, _) => Center(
            child: Text(error.toString()),
          ),
        );
  }
}

class PostGridActionSheet extends ConsumerWidget {
  const PostGridActionSheet({
    required this.onModeChanged,
    required this.onGridChanged,
    required this.onImageListChanged,
    required this.onImageQualityChanged,
    this.postController,
    this.showPageMode = true,
    super.key,
  });

  final void Function(PageMode mode) onModeChanged;
  final void Function(GridSize grid) onGridChanged;
  final void Function(ImageListType imageListType) onImageListChanged;
  final void Function(ImageQuality imageQuality) onImageQualityChanged;

  final PostGridController<Post>? postController;
  final bool showPageMode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final gridSize = ref.watch(
      imageListingSettingsProvider.select((value) => value.gridSize),
    );
    final imageListType = ref.watch(
      imageListingSettingsProvider.select((value) => value.imageListType),
    );
    final pageMode = ref.watch(
      imageListingSettingsProvider.select((value) => value.pageMode),
    );
    final imageQuality = ref.watch(
      imageListingSettingsProvider.select((value) => value.imageQuality),
    );

    final theme = Kurumi.themeOf(context);

    return LayoutBuilder(
      builder: (context, constraints) {
        // Bound only the displayed value so the ordinary inline settings row
        // leaves room for its label even with enlarged text.
        Widget selectedOption(String label) => ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: ((constraints.maxWidth - 24) / 2 - 48).clamp(
              0.0,
              double.infinity,
            ),
          ),
          child: Text(label),
        );

        return Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: 8,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (postController case final controller?)
                ListenableBuilder(
                  listenable: controller.grouping,
                  builder: (_, _) => controller.grouping.supported
                      ? const RelatedPostsGroupingSetting(
                          contentPadding: EdgeInsets.zero,
                          visualDensity: VisualDensity.compact,
                        )
                      : const SizedBox.shrink(),
                ),
              ListingSettingsInteractionBlocker(
                padding: const EdgeInsets.symmetric(
                  horizontal: 4,
                  vertical: 4,
                ),
                child: Theme(
                  data: theme.copyWith(
                    listTileTheme: ListTileTheme.of(context).copyWith(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 4,
                      ),
                      visualDensity: VisualDensity.comfortable,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (showPageMode)
                        KurumiSettingsTile<PageMode>(
                          title: Text(
                            context.t.settings.result_layout.result_layout,
                          ),
                          selectedOption: pageMode,
                          items: const [...PageMode.values],
                          onChanged: (value) => onModeChanged(value),
                          optionBuilder: (value) =>
                              Text(value.localize(context)),
                          selectedOptionBuilder: (value) =>
                              selectedOption(value.localize(context)),
                          visualDensity: VisualDensity.compact,
                        ),
                      KurumiSettingsTile(
                        title: Text(
                          context.t.settings.image_grid.grid_size.grid_size,
                        ),
                        selectedOption: gridSize,
                        items: GridSize.sortedValues,
                        onChanged: (value) => onGridChanged(value),
                        optionBuilder: (value) => Text(value.localize(context)),
                        selectedOptionBuilder: (value) =>
                            selectedOption(value.localize(context)),
                        visualDensity: VisualDensity.compact,
                      ),
                      KurumiSettingsTile<ImageListType>(
                        title: Text(context.t.settings.image_list.image_list),
                        selectedOption: imageListType,
                        items: ImageListType.values,
                        onChanged: (value) => onImageListChanged(value),
                        optionBuilder: (value) => Text(value.localize(context)),
                        selectedOptionBuilder: (value) =>
                            selectedOption(value.localize(context)),
                        visualDensity: VisualDensity.compact,
                      ),
                      KurumiSettingsTile<ImageQuality>(
                        title: Text(
                          context.t.settings.image_grid.thumbnail_quality,
                        ),
                        selectedOption: imageQuality,
                        items: ImageQuality.nonOriginalValues,
                        onChanged: (value) => onImageQualityChanged(value),
                        optionBuilder: (value) =>
                            Text(value.localizeThumbnail(context)),
                        selectedOptionBuilder: (value) =>
                            selectedOption(value.localizeThumbnail(context)),
                        visualDensity: VisualDensity.compact,
                      ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(
                  vertical: 8,
                  horizontal: 4,
                ),
                child: FilledButton(
                  onPressed: () {
                    Navigator.of(context).pop();
                    openAppearancePage(ref);
                  },
                  child: Text(context.t.generic.action.more),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
