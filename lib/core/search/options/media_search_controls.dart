import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/material.dart';

import '../../posts/filter/src/widgets/media_filter_view.dart';
import '../../posts/listing/src/widgets/timeline_option_selector.dart';
import '../../configs/config/providers.dart';
import '../../posts/filter/src/types/post_media_filter.dart';
import 'labels.dart';
import 'media_format_catalog.dart';
import 'media_search_option.dart';
import 'search_option_editor.dart';

Future<bool> editMediaSearchOption(
  BuildContext context,
  MediaFilterScope scope,
  MediaSearchOption option,
) async {
  final current = option.valueOf(scope.filter);
  final selection = await showSearchOptionEditor(
    context,
    option: option,
    initialValue: current == 'all' ? null : current,
    media: scope,
  );
  if (!context.mounted || selection == null) return false;
  applyMediaSearchOption(scope, option, selection);
  return true;
}

void applyMediaSearchOption(
  MediaFilterScope scope,
  MediaSearchOption option,
  String value,
) {
  final selection = option.compose(value);
  if (selection != null) {
    scope.change((filter) => option.applyTo(filter, selection));
  }
}

class MediaTimelineControls extends ConsumerWidget {
  const MediaTimelineControls({super.key, this.availableFormats});

  final Set<OriginalMediaFormat>? availableFormats;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scope = MediaFilterScope.maybeOf(context);
    if (scope == null) return const SizedBox.shrink();
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final option in mediaSearchOptions)
          _MediaTimelineSelector(
            scope: scope,
            option: option,
            formats:
                availableFormats ??
                scope.availableFormats ??
                mediaFormatsFor(ref.watchConfigAuth.booruType),
          ),
      ],
    );
  }
}

class _MediaTimelineSelector extends StatelessWidget {
  const _MediaTimelineSelector({
    required this.scope,
    required this.option,
    required this.formats,
  });

  final MediaFilterScope scope;
  final MediaSearchOption option;
  final Set<OriginalMediaFormat> formats;

  @override
  Widget build(BuildContext context) {
    final title = searchOptionTitle(context, option);
    final current = option.valueOf(scope.filter);
    final choices = {
      for (final choice in option.choicesFor({
        ...formats,
        ...scope.filter.formats,
      }))
        choice.value: searchOptionChoiceLabel(context, choice),
    };
    if (option.isMultiSelect) {
      final selected = current == 'all' ? const <String>[] : current.split(',');
      final first = selected.firstOrNull;
      final summary = switch (selected.length) {
        0 => title,
        1 => choices[first]!,
        _ => '${choices[first]} +${selected.length - 1}',
      };
      return TimelineOptionSelector<String>(
        key: ValueKey('timeline-media-${option.key}'),
        label: summary,
        prefixLabel: selected.isEmpty ? null : title,
        triggerSemanticLabel: selected.isEmpty
            ? title
            : '$title: ${option.displayValue(context, current)}',
        value: current,
        options: choices.keys.toList(),
        optionLabel: (value) => choices[value]!,
        isSelected: (value) =>
            value == 'all' ? selected.isEmpty : selected.contains(value),
        keepOpenOnSelection: (_) => true,
        onSelected: (value) {
          scope.change((filter) {
            if (value == 'all') return option.applyTo(filter, 'all');
            final formats = option.valueOf(filter).split(',').toSet()
              ..remove('all');
            if (!formats.remove(value)) formats.add(value);
            return option.applyTo(
              filter,
              formats.isEmpty ? 'all' : formats.join(','),
            );
          });
        },
      );
    }
    return TimelineOptionSelector<String?>(
      key: ValueKey('timeline-media-${option.key}'),
      label: current == 'all' ? title : option.displayValue(context, current),
      prefixLabel: current == 'all' ? null : title,
      value: current,
      options: [
        if (option.needsTimelineEditor) null,
        ...choices.keys,
        if (current != 'all' && option.needsTimelineEditor) 'all',
      ],
      optionLabel: (value) => switch (value) {
        null => context.t.search_options.custom,
        'all' =>
          option.needsTimelineEditor
              ? context.t.generic.action.clear
              : choices['all']!,
        _ => choices[value]!,
      },
      keepOpenOnSelection: option.needsTimelineEditor ? null : (_) => true,
      onSelected: (value) {
        if (value == null) {
          editMediaSearchOption(context, scope, option);
        } else {
          applyMediaSearchOption(scope, option, value);
        }
      },
    );
  }
}
