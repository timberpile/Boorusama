import 'package:kurumi/material.dart';

import '../../posts/filter/src/types/post_media_filter.dart';
import 'labels.dart';
import 'search_option.dart';

final mediaSearchOptions = [
  MediaSearchOption.duration,
  MediaSearchOption.format,
  MediaSearchOption.mediaType,
];

enum _MediaOptionKind { duration, format, mediaType }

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
    : _kind = _MediaOptionKind.duration,
      super(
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

  MediaSearchOption._format()
    : _kind = _MediaOptionKind.format,
      super(
        kind: SearchOptionKind.metadata,
        key: 'filetype',
        input: SearchOptionInput.choice,
        choices: [
          const SearchOptionChoice('all', 'all'),
          for (final format in OriginalMediaFormat.values)
            SearchOptionChoice(format.label, format.name, literal: true),
        ],
      );

  const MediaSearchOption._mediaType()
    : _kind = _MediaOptionKind.mediaType,
      super(
        kind: SearchOptionKind.metadata,
        key: 'media_type',
        input: SearchOptionInput.choice,
        choices: const [
          SearchOptionChoice('all', 'all'),
          SearchOptionChoice('images', 'image'),
          SearchOptionChoice('videos', 'video'),
          SearchOptionChoice('gifs', 'gif'),
        ],
      );

  static const duration = MediaSearchOption._duration();
  static final format = MediaSearchOption._format();
  static const mediaType = MediaSearchOption._mediaType();

  final _MediaOptionKind _kind;

  bool get isMultiSelect => _kind == _MediaOptionKind.format;
  bool get needsTimelineEditor => _kind == _MediaOptionKind.duration;

  Iterable<SearchOptionChoice> choicesFor(Set<OriginalMediaFormat> formats) =>
      isMultiSelect
      ? choices.where(
          (choice) =>
              choice.value == 'all' ||
              formats.contains(OriginalMediaFormat.fromExtension(choice.value)),
        )
      : choices;

  @override
  List<String> get comparisons =>
      _kind == _MediaOptionKind.duration ? const ['>=', '<='] : const [];

  List<String> get _probes => switch (_kind) {
    _MediaOptionKind.duration => const ['>=1', '<=30', '1..30'],
    _MediaOptionKind.format => const ['jpg', 'png', 'jpg,png'],
    _MediaOptionKind.mediaType => const ['image'],
  };

  List<String> get equivalentKeys => switch (_kind) {
    _MediaOptionKind.duration => const ['duration', 'system:duration'],
    _MediaOptionKind.format => const ['filetype', 'original_format', 'ext'],
    _MediaOptionKind.mediaType => const ['media_type'],
  };

  String get initialDraft => _kind == _MediaOptionKind.duration ? '>=' : 'all';

  String valueOf(PostMediaFilter filter) => switch (_kind) {
    _MediaOptionKind.duration => switch ((
      filter.minimumSeconds,
      filter.maximumSeconds,
    )) {
      (final min?, final max?) => '${_seconds(min)}..${_seconds(max)}',
      (final min?, null) => '>=${_seconds(min)}',
      (null, final max?) => '<=${_seconds(max)}',
      _ => 'all',
    },
    _MediaOptionKind.format =>
      filter.formats.isEmpty
          ? 'all'
          : OriginalMediaFormat.values
                .where(filter.formats.contains)
                .map((format) => format.name)
                .join(','),
    _MediaOptionKind.mediaType => filter.mediaType?.name ?? 'all',
  };

  String displayValue(BuildContext context, String value) {
    if (_kind == _MediaOptionKind.duration) {
      return value
          .replaceFirst('>=', '≥ ')
          .replaceFirst('<=', '≤ ')
          .replaceFirst('..', '–');
    }
    final selected = value.split(',').toSet();
    return choices
        .where((choice) => selected.contains(choice.value))
        .map((choice) => searchOptionChoiceLabel(context, choice))
        .join(', ');
  }

  bool isLocalFor(
    PostMediaFilter current,
    PostMediaFilter Function(PostMediaFilter) localPart, {
    String? draft,
  }) {
    final value = draft ?? valueOf(current);
    final values = value == 'all' ? _probes : [value];
    return values.every(
      (value) => valueOf(localPart(applyTo(current, value))) != 'all',
    );
  }

  @override
  bool accepts(String value) =>
      value == 'all' ||
      switch (_kind) {
        _MediaOptionKind.duration => _parseDuration(value) != null,
        _MediaOptionKind.format =>
          value
              .split(',')
              .every(
                (name) => OriginalMediaFormat.fromExtension(name) != null,
              ),
        _MediaOptionKind.mediaType => MediaType.values.any(
          (type) => type.name == value,
        ),
      };

  @override
  String? compose(String value, {bool exclude = false}) {
    final trimmed = value.trim();
    final normalized = _kind == _MediaOptionKind.duration
        ? trimmed.replaceAll(',', '.')
        : trimmed;
    return !exclude && accepts(normalized) ? normalized : null;
  }

  PostMediaFilter applyTo(PostMediaFilter filter, String value) {
    final duration = _kind == _MediaOptionKind.duration
        ? _parseDuration(value) ?? const PostMediaFilter()
        : filter;
    return PostMediaFilter(
      minimumSeconds: duration.minimumSeconds,
      maximumSeconds: duration.maximumSeconds,
      formats: _kind == _MediaOptionKind.format
          ? Set.unmodifiable(
              value.split(',').map(OriginalMediaFormat.fromExtension).nonNulls,
            )
          : filter.formats,
      mediaType: _kind == _MediaOptionKind.mediaType
          ? MediaType.values.where((type) => type.name == value).firstOrNull
          : filter.mediaType,
    );
  }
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
