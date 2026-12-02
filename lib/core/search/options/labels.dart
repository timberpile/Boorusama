import 'package:i18n/i18n.dart';
import 'package:kurumi/material.dart';

import '../../../boorus/rule34video/search/options.dart';
import 'search_option.dart';
import '../../../foundation/utils/duration_utils.dart';

/// Native field punctuation must not become punctuation in generated i18n keys.
String searchOptionLocalizationKey(String key) =>
    key.replaceAll(RegExp('[^a-zA-Z0-9_]'), '_');

String? _translation(BuildContext context, String key) {
  final value = context.t[key];
  return value is String && value.isNotEmpty ? value : null;
}

String _label(BuildContext context, String key, String fallback) =>
    _translation(context, key) ?? fallback;

String searchOptionTitle(BuildContext context, SearchOption option) {
  if (option.labelKey != null || option.kind == SearchOptionKind.metadata) {
    final key = searchOptionLocalizationKey(option.labelKey ?? option.key);
    return _label(context, 'search_options.ext.labels.$key', option.key);
  }
  return _label(
    context,
    'search_options.labels.${option.kind.name}',
    option.key,
  );
}

String searchOptionChoiceLabel(
  BuildContext context,
  SearchOptionChoice choice,
) {
  if (choice.literal) return choice.label;
  final key = searchOptionLocalizationKey(choice.label);
  final label =
      _translation(context, 'search_options.values.${choice.label}') ??
      _translation(context, 'search_options.ext.values.$key');
  if (label != null) return label;
  final order = RegExp(r'^(.*)(?:[:,_])(asc|desc)$').firstMatch(choice.label);
  if (order != null) {
    final field = searchOptionLocalizationKey(order[1]!);
    final fieldLabel = _label(
      context,
      'search_options.ext.labels.$field',
      order[1]!,
    );
    final direction = _label(
      context,
      'search_options.ext.values.${order[2]}',
      order[2]!,
    );
    return '$fieldLabel · $direction';
  }
  return _label(context, 'search_options.ext.labels.$key', choice.value);
}

/// Resolves the selected query without changing what is stored or submitted.
({String title, String value})? selectedSearchOptionLabel(
  BuildContext context,
  SearchCapabilities capabilities,
  String unsignedQuery,
) {
  final selection = capabilities.contextFor(unsignedQuery);
  if (selection == null) return null;
  final option = selection.option;
  if (option.kind == SearchOptionKind.native ||
      !option.accepts(selection.value)) {
    return null;
  }

  final values = option is Rule34VideoTypesOption
      ? selection.value.split(',')
      : [selection.value];
  final labels = values.map((value) {
    for (final choice in option.choices) {
      if (choice.value == value) {
        return searchOptionChoiceLabel(context, choice);
      }
    }
    if (option.input == SearchOptionInput.text) {
      return value.replaceAll('_', ' ');
    }
    if (option is Rule34VideoDurationOption) {
      final match = RegExp(r'^(>=|<=)?(.*)$').firstMatch(value)!;
      final values = match[2]!.split('..');
      final formatted = [
        for (final part in values)
          if (int.tryParse(part) case final seconds?)
            formatReadableDuration(context, Duration(seconds: seconds)),
      ];
      final operator = switch (match[1]) {
        '>=' => '≥ ',
        '<=' => '≤ ',
        _ when values.length == 2 && values.first.isEmpty => '≤ ',
        _ when values.length == 2 && values.last.isEmpty => '≥ ',
        _ => '',
      };
      if (formatted.isNotEmpty) return operator + formatted.join('–');
    }
    return value
        .replaceFirst(RegExp('^>='), '≥ ')
        .replaceFirst(RegExp('^<='), '≤ ')
        .replaceFirst('..', '–');
  });
  return (
    title: searchOptionTitle(context, option),
    value: labels.join(', '),
  );
}
