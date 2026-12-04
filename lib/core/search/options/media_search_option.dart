import '../../posts/filter/src/types/post_media_filter.dart';
import 'search_option.dart';

const mediaSearchOptions = [MediaSearchOption.duration];

Map<String, MediaSearchOption> mediaSearchReplacements(bool available) => {
  if (available)
    for (final option in mediaSearchOptions)
      for (final key in option.equivalentKeys) key: option,
};

Map<String, SearchOption> mediaSearchCatalog(
  Iterable<SearchOption> native,
  Map<String, MediaSearchOption> replacements,
) => {
  for (final option in native)
    (replacements[option.key] ?? option).key:
        replacements[option.key] ?? option,
  for (final option in replacements.values) option.key: option,
};

/// Displayed in Search Options. Values are applied to the listing's media
/// filter instead of becoming editable or persisted search expressions.
class MediaSearchOption extends SearchOption {
  const MediaSearchOption._duration()
    : super(
        kind: SearchOptionKind.metadata,
        key: 'duration',
        input: SearchOptionInput.decimal,
        descriptionKey: 'seconds',
        allowRange: true,
        allowNegative: false,
        choices: const [
          SearchOptionChoice('≤ 30 s', '<=30', literal: true),
          SearchOptionChoice('≥ 60 s', '>=60', literal: true),
        ],
      );

  static const duration = MediaSearchOption._duration();

  @override
  List<String> get comparisons => const ['>=', '<='];

  List<String> get probes => const ['>=1', '<=30', '1..30'];

  List<String> get equivalentKeys => const ['duration', 'system:duration'];

  String get initialDraft => '>=';

  String valueOf(PostMediaFilter filter) {
    final min = filter.minimumSeconds;
    final max = filter.maximumSeconds;
    return switch ((min, max)) {
      (final min?, final max?) => '${_seconds(min)}..${_seconds(max)}',
      (final min?, null) => '>=${_seconds(min)}',
      (null, final max?) => '<=${_seconds(max)}',
      _ => 'all',
    };
  }

  String displayValue(String value) => value
      .replaceFirst('>=', '≥ ')
      .replaceFirst('<=', '≤ ')
      .replaceFirst('..', '–');

  bool isLocalFor(
    PostMediaFilter current,
    PostMediaFilter Function(PostMediaFilter) localPart, {
    String? draft,
  }) {
    final value = draft ?? valueOf(current);
    final values = value == 'all' ? probes : [value];
    return values.every(
      (value) => valueOf(localPart(applyTo(current, value))) != 'all',
    );
  }

  @override
  bool accepts(String value) {
    final bounds = _parseDuration(value);
    return value == 'all' || bounds != null;
  }

  @override
  String? compose(String value, {bool exclude = false}) {
    final normalized = value.trim().replaceAll(',', '.');
    return !exclude && accepts(normalized) ? normalized : null;
  }

  PostMediaFilter applyTo(PostMediaFilter filter, String value) =>
      _parseDuration(value) ?? const PostMediaFilter();
}

PostMediaFilter? _parseDuration(String value) {
  double? parse(String text) {
    if (!RegExp(r'^\d*(?:\.\d+)?$').hasMatch(text)) return null;
    final number = double.tryParse(text);
    return number != null && number.isFinite ? number : null;
  }

  if (value.startsWith('>=') || value.startsWith('<=')) {
    final seconds = parse(value.substring(2));
    if (seconds == null) return null;
    return value.startsWith('>=')
        ? PostMediaFilter(minimumSeconds: seconds)
        : PostMediaFilter(maximumSeconds: seconds);
  }
  final parts = value.split('..');
  if (parts.length != 2) return null;
  final min = parse(parts.first);
  final max = parse(parts.last);
  if (min == null || max == null || min > max) return null;
  return PostMediaFilter(minimumSeconds: min, maximumSeconds: max);
}

String _seconds(double value) =>
    value.toString().replaceFirst(RegExp(r'\.0$'), '');
