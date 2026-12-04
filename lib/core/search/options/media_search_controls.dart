import 'package:i18n/i18n.dart';
import 'package:kurumi/material.dart';

import '../../posts/filter/src/widgets/media_filter_view.dart';
import '../../posts/listing/src/widgets/timeline_option_selector.dart';
import 'labels.dart';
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

class MediaTimelineControls extends StatelessWidget {
  const MediaTimelineControls({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = MediaFilterScope.maybeOf(context);
    if (scope == null) return const SizedBox.shrink();
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final option in mediaSearchOptions)
          _MediaTimelineSelector(scope: scope, option: option),
      ],
    );
  }
}

class _MediaTimelineSelector extends StatelessWidget {
  const _MediaTimelineSelector({required this.scope, required this.option});

  final MediaFilterScope scope;
  final MediaSearchOption option;

  @override
  Widget build(BuildContext context) {
    final title = searchOptionTitle(context, option);
    final current = option.valueOf(scope.filter);
    final choices = {
      for (final choice in option.choices)
        choice.value: searchOptionChoiceLabel(context, choice),
    };
    return TimelineOptionSelector<String?>(
      key: ValueKey('timeline-media-${option.key}'),
      label: current == 'all' ? title : option.displayValue(current),
      prefixLabel: current == 'all' ? null : title,
      value: current,
      options: [null, ...choices.keys, if (current != 'all') 'all'],
      optionLabel: (value) => switch (value) {
        null => context.t.search_options.custom,
        'all' => context.t.generic.action.clear,
        _ => choices[value]!,
      },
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
