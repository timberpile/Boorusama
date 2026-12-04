// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';
import 'package:material_symbols_icons/symbols.dart';

// Project imports:
import '../../../../configs/config/types.dart';
import '../../../../posts/filter/src/types/post_media_filter.dart';
import '../../../../posts/filter/src/widgets/media_filter_view.dart';
import '../../../../tags/favorites/providers.dart';
import '../../../../tags/tag/widgets.dart';
import '../../../options/labels.dart';
import '../../../options/media_search_controls.dart';
import '../../../options/media_search_option.dart';
import '../../../selected_tags/tag_search_item.dart';
import 'selected_tag_chip.dart';

class SelectedTagList extends StatelessWidget {
  const SelectedTagList({
    required this.tags,
    required this.onClear,
    required this.onDelete,
    required this.onUpdate,
    this.onBulkDownload,
    super.key,
    this.auth,
    this.extraTagsCount,
    this.profileMenu,
    this.onOtherTagsCountTap,
  });

  final BooruConfigAuth? auth;
  final List<TagSearchItem> tags;
  final VoidCallback onClear;
  final void Function(TagSearchItem tag) onDelete;
  final void Function(TagSearchItem oldTag, String newTag)? onUpdate;
  final void Function(List<TagSearchItem> tags)? onBulkDownload;
  final int? extraTagsCount;
  final Widget? profileMenu;
  final void Function()? onOtherTagsCountTap;

  @override
  Widget build(BuildContext context) {
    final media = MediaFilterScope.maybeOf(context);
    final tagItems = [
      ...tags,
      if (media != null)
        ...mediaSearchOptions.where(
          (option) => option.valueOf(media.filter) != 'all',
        ),
      if (extraTagsCount != null && extraTagsCount! > 0)
        context.t.tags.other_counter(
          n: extraTagsCount!,
        ),
    ];

    return KurumiAnimatedCrossFade(
      firstChild: Row(
        children: [
          KurumiPopupMenuButton(
            maxWidth: 250,
            items: [
              ?profileMenu,
              KurumiPopupMenuItem(
                title: Text(context.t.search.clear_tags),
                icon: const Icon(Symbols.clear_all),
                onTap: () {
                  onClear();
                  media?.change((_) => const PostMediaFilter());
                },
              ),
              if (onBulkDownload case final download? when tags.isNotEmpty)
                KurumiPopupMenuItem(
                  title: Text(context.t.sideMenu.bulk_download),
                  icon: const Icon(Symbols.download),
                  onTap: () => download(tags),
                ),
            ],
          ),
          Expanded(
            child: SizedBox(
              height: 35,
              child: ListView.builder(
                padding: EdgeInsets.zero,
                shrinkWrap: true,
                scrollDirection: Axis.horizontal,
                itemCount: tagItems.length,
                itemBuilder: (context, index) {
                  final it = tagItems[index];

                  return switch (it) {
                    final TagSearchItem item => Builder(
                      builder: (context) {
                        final chip = auth == null
                            ? SelectedTagChip(
                                tagSearchItem: item,
                                onDeleted: () => onDelete(item),
                                onUpdated: (tag) => onUpdate?.call(item, tag),
                              )
                            : CategoryAwareSelectedTagChip(
                                auth: auth!,
                                tagSearchItem: item,
                                onDeleted: () => onDelete(item),
                                onUpdated: (tag) => onUpdate?.call(item, tag),
                              );

                        return Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: item.isRaw
                              ? SelectedTagContextMenu(
                                  tag: item.toString(),
                                  child: chip,
                                )
                              : GeneralTagContextMenu(
                                  tag: item.rawTag,
                                  child: chip,
                                ),
                        );
                      },
                    ),
                    final MediaSearchOption option => Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: SelectedSearchChip(
                        key: ValueKey('selected-media-${option.key}'),
                        onTap: () =>
                            editMediaSearchOption(context, media, option),
                        onDeleted: () =>
                            applyMediaSearchOption(media, option, 'all'),
                        label: ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: MediaQuery.sizeOf(context).width * 0.65,
                          ),
                          child: Text(
                            '${searchOptionTitle(context, option)}: ${option.displayValue(context, option.valueOf(media!.filter))}',
                            style: const TextStyle(fontWeight: FontWeight.w600),
                            textScaler: TextScaler.noScaling,
                            overflow: TextOverflow.ellipsis,
                            maxLines: 1,
                          ),
                        ),
                      ),
                    ),
                    final String otherTagsCount => Center(
                      child: Material(
                        color: Colors.transparent,
                        child: InkWell(
                          customBorder: const RoundedRectangleBorder(
                            borderRadius: BorderRadius.all(Radius.circular(12)),
                          ),
                          onTap: onOtherTagsCountTap,
                          child: Container(
                            margin: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  Symbols.add,
                                  size: 14,
                                  color: Kurumi.themeOf(
                                    context,
                                  ).colorScheme.outline.withValues(alpha: 0.75),
                                ),
                                Text(
                                  otherTagsCount,
                                  style: Kurumi.themeOf(context)
                                      .textTheme
                                      .bodySmall
                                      ?.copyWith(
                                        letterSpacing: 0,
                                        color: Kurumi.themeOf(context)
                                            .colorScheme
                                            .outline
                                            .withValues(alpha: 0.5),
                                      ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    _ => Text('Unknown type: ${it.runtimeType}'),
                  };
                },
              ),
            ),
          ),
        ],
      ),
      secondChild: const SizedBox.shrink(),
      crossFadeState: tags.isNotEmpty || (media?.filter.isActive ?? false)
          ? CrossFadeState.showFirst
          : CrossFadeState.showSecond,
      duration: const Duration(
        milliseconds: 100,
      ),
    );
  }
}

class SelectedTagContextMenu extends ConsumerWidget
    with TagContextMenuItemsMixin {
  const SelectedTagContextMenu({
    required this.tag,
    required this.child,
    super.key,
  });

  final String tag;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return KurumiContextMenu(
      menuItemsBuilder: (_) => [
        copyButton(context, tag),
        KurumiContextMenuTile(
          title: context.t.post.detail.add_to_favorites,
          onTap: () {
            ref.read(favoriteTagsProvider.notifier).add(tag, isRaw: true);
          },
        ),
      ],
      child: child,
    );
  }
}
