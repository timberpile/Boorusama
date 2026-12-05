import 'package:booru_clients/rule34video.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../boorus/nhentai/search/query.dart';
import '../../../boorus/rule34video/rule34video_repository.dart';
import '../../../boorus/rule34video/search/query.dart';
import '../../boorus/booru/types.dart';
import '../../boorus/engine/providers.dart';
import '../../configs/config/providers.dart';
import '../../configs/config/types.dart';
import '../../posts/filter/src/widgets/media_filter_view.dart';
import '../../tags/autocompletes/types.dart';
import '../search/src/widgets/search_controller.dart';
import '../suggestions/providers.dart';
import '../suggestions/suggestions_notifier.dart';
import '../suggestions/selected_tag_suggestions.dart';
import '../suggestions/tag_suggestion_item.dart';
import 'labels.dart';
import 'media_search_controls.dart';
import 'media_search_option.dart';
import 'catalog/aliases.dart';
import 'providers.dart';
import 'search_option.dart';
import 'search_option_editor.dart';
import 'search_option_choices.dart';
import 'search_option_matching.dart';
import 'search_options_section.dart';

class SearchSuggestionPanel extends ConsumerWidget {
  const SearchSuggestionPanel({
    required this.config,
    required this.controller,
    this.reverse = false,
    this.tagSuggestionConfig,
    this.tagSuggestions,
    this.allowRawQuery = true,
    this.siteLocal = false,
    super.key,
  });

  final BooruConfigAuth config;
  final SearchPageController controller;
  final bool reverse;
  final BooruConfigAuth? tagSuggestionConfig;
  final List<AutocompleteData> Function(String draft)? tagSuggestions;
  final bool allowRawQuery;
  final bool siteLocal;

  @override
  Widget build(BuildContext context, WidgetRef ref) => ListenableBuilder(
    listenable: Listenable.merge([
      controller.textController,
      controller.inputIsRaw,
      controller.tagsController,
    ]),
    builder: (context, _) {
      final query = controller.textController.text;
      final capabilities = ref.watch(searchCapabilitiesProvider(config));
      final isRule34Video = config.booruType == BooruType.rule34video;
      final allowLiveSuggestions =
          !isRule34Video ||
          rule34VideoCanSuggest(config, ref.watchConfigSearch);
      final nativeTerm = config.booruType == BooruType.nhentai
          ? NhentaiSearchTerm.trailing(query)
          : null;
      final rule34VideoTerm = isRule34Video
          ? rule34VideoTrailingTerm(query)
          : null;
      final current =
          siteLocal ||
              config.booruType == BooruType.nhentai &&
                  !NhentaiSearchTerm.isSingle(query)
          ? null
          : capabilities.contextFor(query);
      final rows = <({Widget child, VoidCallback pick, bool isOption})>[];

      void addRow({
        required String label,
        String? syntax,
        Widget? leading,
        Widget? trailing,
        required VoidCallback pick,
      }) {
        rows.add((
          pick: pick,
          isOption: true,
          child: InkWell(
            onTap: pick,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 40),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 4,
                ),
                child: Row(
                  children: [
                    if (leading != null) ...[
                      leading,
                      const SizedBox(width: 6),
                    ],
                    Expanded(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (trailing != null) ...[
                      const SizedBox(width: 8),
                      trailing,
                    ],
                    if (syntax != null) ...[
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          syntax,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Kurumi.themeOf(context).textTheme.bodySmall,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ));
      }

      if (current != null &&
          current.option.kind != SearchOptionKind.native &&
          (!current.exclude || current.option.supportsExclusion)) {
        final option = current.option;
        for (final choice in option.choices) {
          if (current.value.isNotEmpty &&
              !choice.value.startsWith(current.value)) {
            continue;
          }
          final expression = option.compose(
            choice.value,
            exclude: current.exclude,
          );
          if (expression == null) continue;
          addRow(
            label: searchOptionChoiceLabel(context, choice),
            syntax: expression,
            pick: () {
              controller.applyOption(option.key, expression);
            },
          );
        }
        if (option.input == SearchOptionInput.text) {
          final suggestions = ref.watch(suggestionProvider((config, query)));
          for (final suggestion in suggestions.where(
            (tag) => tag.type == AutocompleteData.user,
          )) {
            final value = suggestion.value.startsWith('${option.key}:')
                ? suggestion.value.substring(option.key.length + 1)
                : suggestion.value;
            final expression = option.compose(value);
            if (expression == null) continue;
            addRow(
              label: suggestion.label,
              pick: () {
                controller.applyOption(option.key, expression);
              },
            );
          }
        }
        addRow(
          label: context.t.search_options.choose_visually,
          leading: const Icon(Symbols.tune, size: 18),
          pick: () => editSearchOption(
            context,
            controller: controller,
            option: option,
            initial: current,
          ),
        );
      } else {
        final clean = query.trim().replaceFirst(RegExp('^-'), '').toLowerCase();
        final media = MediaFilterScope.maybeOf(context);
        if (clean.isNotEmpty && !clean.contains(':')) {
          final exclude = query.trim().startsWith('-');
          final replacements = mediaSearchReplacements(media != null);
          final catalog = mediaSearchCatalog(
            siteLocal
                ? const []
                : ref.watch(searchOptionCatalogProvider(config)),
            replacements,
          );
          final matches = matchSearchOptions(
            options: catalog.values.where(
              (option) => !exclude || option.supportsExclusion,
            ),
            query: clean,
            title: (option) => searchOptionTitle(context, option),
            aliases: {
              ...searchOptionAliasesFor(config.booruType),
              for (final entry in replacements.entries)
                entry.key: entry.value.key,
            },
          );
          for (final option in matches.take(3)) {
            if (option is MediaSearchOption && media != null) {
              addRow(
                label: searchOptionTitle(context, option),
                leading: option.isLocalFor(media.filter, media.localPart)
                    ? const SearchOptionLocalBadge()
                    : null,
                pick: () async {
                  if (await editMediaSearchOption(context, media, option)) {
                    controller.consumeMediaSuggestion(query);
                  } else if (context.mounted) {
                    controller.focus.requestFocus();
                  }
                },
              );
            } else {
              addRow(
                label: searchOptionTitle(context, option),
                syntax: '${option.key}:',
                leading: option.isFree ? const SearchOptionFreeBadge() : null,
                pick: () {
                  final prefix = exclude ? '-' : '';
                  controller.updateQuery('$prefix${option.key}:');
                  controller.focus.requestFocus();
                },
              );
            }
          }
        }
        final tagConfig = tagSuggestionConfig ?? config;
        final tags = withoutSelectedTagSuggestions(
          suggestions: allowLiveSuggestions
              ? tagSuggestions?.call(query) ??
                    ref.watch(suggestionProvider((tagConfig, query)))
              : const [],
          selectedTags: tagSuggestions == null
              ? controller.tagsController.tags
              : controller.tagsController.tags.where(
                  (tag) => tag != controller.editingTag.value,
                ),
          extractor: controller.metatagExtractor,
          optionKeys: controller.optionKeys,
        );
        final builder = ref
            .watch(booruBuilderProvider(tagConfig))
            ?.tagSuggestionItemBuilder;
        for (final tag in tags) {
          void pick() {
            final leading = nativeTerm?.before ?? rule34VideoTerm?.before;
            if (leading != null) {
              controller.tapNativeSuggestion(
                '${nativeTerm?.operator ?? rule34VideoTerm!.operator}${tag.value}',
                before: leading,
                category: tag.category,
              );
            } else {
              controller.tapTag(tag.value, category: tag.category);
            }
          }

          rows.add((
            pick: pick,
            isOption: false,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 40),
              child:
                  builder?.call(tagConfig, tag, true, query, (_) => pick()) ??
                  DefaultTagSuggestionItem(
                    config: tagConfig,
                    tag: tag,
                    onItemTap: (_) => pick(),
                    currentQuery: query,
                    dense: true,
                  ),
            ),
          ));
        }
      }

      if (nativeTerm case final term?
          when term.type == null && term.prefix.isNotEmpty) {
        for (final key in const ['title', 'jtitle']) {
          final option = capabilities.byKey(key)!;
          final expression = option.compose(
            term.prefix,
            exclude: term.operator == '-',
          );
          if (expression == null) continue;
          addRow(
            label: searchOptionTitle(context, option),
            syntax: expression,
            pick: () =>
                controller.tapNativeSuggestion(expression, before: term.before),
          );
        }
      }
      if (isRule34Video && allowLiveSuggestions) {
        final failure = ref.watch(
          liveSuggestionFailureProvider((config, query)),
        );
        if (failure != null) {
          addRow(
            label: switch (failure) {
              LiveSuggestionFailure.accessDenied =>
                context.t.search.errors.access_denied,
              LiveSuggestionFailure.rateLimited =>
                context.t.search.errors.rate_limited,
              LiveSuggestionFailure.unavailable =>
                context.t.generic.errors.unknown,
            },
            pick: () => ref
                .read(suggestionsForAuthProvider(config).notifier)
                .getSuggestions(query),
          );
        } else if (isEligibleRule34VideoSuggestion(rule34VideoTerm) &&
            current == null &&
            (ref
                    .watch(suggestionsForAuthProvider(config))
                    .getSuggestionsFor(query.trimLeft())
                    ?.isEmpty ??
                false)) {
          rows.add((
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Text(context.t.search_options.rule34video_no_tag_matches),
            ),
            pick: () {},
            isOption: false,
          ));
        }
      }
      if (allowRawQuery && query.trim().isNotEmpty) {
        addRow(
          label: query,
          trailing: Semantics(
            label: context.t.search.raw_query,
            child: ExcludeSemantics(
              child: DecoratedBox(
                decoration: ShapeDecoration(
                  shape: StadiumBorder(
                    side: BorderSide(
                      color: Kurumi.themeOf(context).colorScheme.outlineVariant,
                    ),
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 3,
                  ),
                  child: Text(
                    context.t.favorite_tags.raw_badge,
                    style: Kurumi.themeOf(context).textTheme.labelSmall,
                  ),
                ),
              ),
            ),
          ),
          pick: controller.submitRaw,
        );
      }
      final picker =
          allowLiveSuggestions && isRule34Video && rule34VideoTerm != null
          ? _Rule34VideoSuggestionPicker(
              config: config,
              query: query,
              explicitKind: rule34VideoTerm.kind,
            )
          : null;
      if (rows.isEmpty && picker == null) return const SizedBox.shrink();
      final listbox = controller.suggestionsListbox;
      return KurumiListbox(
        controller: listbox,
        count: rows.length,
        reversed: reverse,
        onPick: (index) {
          if (controller.textController.value.composing.isCollapsed) {
            rows[index].pick();
          }
        },
        child: ListView.builder(
          reverse: reverse,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          itemCount: rows.length + (picker == null ? 0 : 1),
          itemBuilder: (context, row) {
            if (picker != null && row == 0) return picker;
            final index = row - (picker == null ? 0 : 1);
            return ListenableBuilder(
              listenable: listbox,
              builder: (context, child) {
                final item = KurumiListboxItem(
                  active: listbox.active == index,
                  child: child!,
                );
                if (!rows[index].isOption) return item;
                final colors = Kurumi.themeOf(context).colorScheme;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Material(
                    color: colors.surfaceContainerLow,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                      side: BorderSide(color: colors.outlineVariant),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: item,
                  ),
                );
              },
              child: rows[index].child,
            );
          },
        ),
      );
    },
  );
}

class _Rule34VideoSuggestionPicker extends ConsumerWidget {
  const _Rule34VideoSuggestionPicker({
    required this.config,
    required this.query,
    required this.explicitKind,
  });

  final BooruConfigAuth config;
  final String query;
  final Rule34VideoTermKind? explicitKind;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = suggestionsForAuthProvider(config);
    final chosen =
        explicitKind ??
        Rule34VideoTermKind.values.asNameMap()[ref.watch(
          provider.select((state) => state.category),
        )] ??
        Rule34VideoTermKind.tag;
    final text = context.t.search_options;
    return SearchOptionChoices(
      children: [
        for (final kind in Rule34VideoTermKind.values)
          ChoiceChip(
            label: Text(switch (kind) {
              Rule34VideoTermKind.tag => text.rule34video_picker_tag,
              Rule34VideoTermKind.character =>
                text.rule34video_picker_character,
              Rule34VideoTermKind.category => text.rule34video_picker_category,
              Rule34VideoTermKind.artist => text.rule34video_picker_artist,
            }),
            selected: chosen == kind,
            onSelected: explicitKind != null
                ? null
                : (_) {
                    ref.read(provider.notifier)
                      ..setCategory(kind.name)
                      ..getSuggestions(query);
                  },
          ),
      ],
    );
  }
}
