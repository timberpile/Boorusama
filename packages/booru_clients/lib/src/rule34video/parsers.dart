import 'dart:convert';

import 'package:html/dom.dart';
import 'package:html/parser.dart' show parse;

import 'detail_models.dart';
import 'filters.dart';
import 'models.dart';
import 'urls.dart';

part 'detail_markup.dart';

const rule34VideoSearchBlock = 'custom_list_videos_videos_list_search';
const _browseBlock = 'custom_list_videos_latest_videos_list';
final _space = RegExp(r'\s+');
final _playerObject = RegExp(r'\bflashvars\s*=\s*\{([\s\S]*?)\}\s*;');
final _playerField = RegExp(
  r'''(?:^|,)\s*(video_url|video_alt_url[0-9]*|video_url_text|video_alt_url[0-9]*_text|preview_url)\s*:\s*(["'])([^'"\r\n]*)\2''',
);
final _playbackKey = RegExp(r'^video_(?:url|alt_url[0-9]*)$');
final _qualityLabel = RegExp(
  r'\b([1-9][0-9]{2,3})p(?![a-z])',
  caseSensitive: false,
);
final _fileQuality = RegExp(
  r'_([1-9][0-9]{2,3})p?\.mp4/?$',
  caseSensitive: false,
);
final _clockDuration = RegExp(r'^(?:(\d+):)?(\d+):([0-5]\d)$');
final _isoDuration = RegExp(r'^PT(?:(\d+)H)?(?:(\d+)M)?(?:(\d+(?:\.\d+)?)S)?$');

Rule34VideoPage parseRule34VideoPage(
  String markup, {
  required int page,
  required bool searching,
}) {
  final document = parse(markup);
  final block = searching ? rule34VideoSearchBlock : _browseBlock;
  final items = document.getElementById('${block}_items');
  if (items == null) {
    throw const FormatException('Rule34Video listing block missing');
  }
  // Search continuation fragments can start directly with the list; the
  // full-page response wraps the list and its pager in the named block.
  final scope = document.getElementById(block) ?? items.parent ?? items;
  final typeOptions =
      scope.attributes['data-groups'] ??
      scope.querySelector('.fs-list[data-groups]')?.attributes['data-groups'] ??
      document
          .querySelector('.fs-list[data-groups]')
          ?.attributes['data-groups'];
  final videoTypes = parseRule34VideoTypes(typeOptions);
  final total = int.tryParse(
    (scope.classes.contains('fs-list') &&
                    scope.attributes.containsKey('data-total')
                ? scope
                : scope.querySelector('.fs-list[data-total]'))
            ?.attributes['data-total'] ??
        '',
  );
  final cards = items.querySelectorAll('[data-video-card-id]');
  final videos = <int, Rule34VideoItem>{};
  for (final card in cards) {
    final video = _card(card);
    if (video != null) videos.putIfAbsent(video.id, () => video);
  }
  if (videos.isEmpty) {
    if (searching &&
        cards.isEmpty &&
        items.querySelector('.fs-empty') != null) {
      return Rule34VideoPage(
        items: const [],
        hasMore: false,
        total: 0,
        videoTypes: videoTypes,
      );
    }
    throw const FormatException('Rule34Video listing contains no valid cards');
  }

  final hasMore = scope
      .querySelectorAll('.fs-pager a[rel="next"]')
      .any(
        (link) => int.tryParse(link.attributes['data-page'] ?? '') == page + 1,
      );
  return Rule34VideoPage(
    items: List.unmodifiable(videos.values),
    hasMore: hasMore,
    total: total != null && total >= videos.length && total <= 9007199254740991
        ? total
        : null,
    videoTypes: videoTypes,
  );
}

List<Rule34VideoType> parseRule34VideoTypes(String? values) {
  if (values == null) return const [];
  final types = <int, Rule34VideoType>{};
  for (final value in values.split(',')) {
    final parts = value.split(':');
    if (parts.length < 3) continue;
    final id = int.tryParse(parts.first);
    final label = _text(parts.skip(2).join(':'));
    if (id == null || id <= 0 || id > 9007199254740991 || label == null) {
      continue;
    }
    types.putIfAbsent(id, () => Rule34VideoType(id: id, label: label));
  }
  return List.unmodifiable(types.values);
}

Rule34VideoItem? _card(Element card) {
  final link = card.querySelector('a.th[href]');
  final detail = _resolve(link?.attributes['href']);
  if (detail == null || !isRule34VideoOrigin(detail) || detail.hasQuery) {
    return null;
  }
  final id = rule34VideoIdFromPath(detail.path);
  if (id == null || id.toString() != card.attributes['data-video-card-id']) {
    return null;
  }

  final image = link?.querySelector('img.thumb');
  final imageAttributes = image?.attributes;
  final thumbnail =
      _poster(imageAttributes?['data-rd-jpg']) ??
      _poster(imageAttributes?['src']);
  final width = double.tryParse(imageAttributes?['width'] ?? '');
  final height = double.tryParse(imageAttributes?['height'] ?? '');
  return Rule34VideoItem(
    id: id,
    detailPath: detail.path,
    title:
        _text(card.querySelector('.thumb_title')?.text) ??
        _text(link?.attributes['title']) ??
        _text(imageAttributes?['alt']) ??
        '',
    thumbnail: thumbnail,
    durationSeconds: _duration(
      card.querySelector('.time')?.text,
      _clockDuration,
    ),
    thumbnailAspectRatio: _aspectRatio(width, height),
  );
}

Rule34VideoDetail parseRule34VideoDetail(String markup, int requestedId) =>
    parseRule34VideoDetailDocument(parse(markup), requestedId);

Rule34VideoDetail parseRule34VideoDetailDocument(
  Document document,
  int requestedId,
) {
  final canonical = _resolve(
    document.querySelector('link[rel="canonical"]')?.attributes['href'],
  );
  if (canonical == null ||
      !isRule34VideoOrigin(canonical) ||
      canonical.hasQuery ||
      rule34VideoIdFromPath(canonical.path) != requestedId) {
    throw const FormatException('Rule34Video detail identity mismatch');
  }

  final metadata = _videoMetadata(document);
  final fields = _playerFields(document);
  final title =
      _text(document.querySelector('h1')?.text) ??
      _text(_string(metadata?['name'])) ??
      '';
  if (title.isEmpty && metadata == null && fields.isEmpty) {
    throw const FormatException('Rule34Video detail markup missing');
  }

  final playback = <Uri, Rule34VideoVariant>{};
  Rule34VideoVariant? defaultPlayback;
  for (final key in fields.keys.where(_playbackKey.hasMatch)) {
    final variant = _variant(fields[key], fields['${key}_text']);
    if (variant == null) continue;
    final active = playback.putIfAbsent(variant.url, () => variant);
    if (key == 'video_url') defaultPlayback = active;
  }

  final downloads = <Uri, Rule34VideoVariant>{};
  for (final link in document.querySelectorAll('a.tag_item_download[href]')) {
    final variant = _variant(link.attributes['href'], link.text);
    if (variant != null) downloads.putIfAbsent(variant.url, () => variant);
  }
  final groupedTags = _groupedTags(document, requestedId);
  return Rule34VideoDetail(
    item: Rule34VideoItem(
      id: requestedId,
      detailPath: canonical.path,
      title: title,
      thumbnail:
          _poster(fields['preview_url']) ??
          _poster(_string(metadata?['thumbnailUrl'])),
      durationSeconds: _duration(_string(metadata?['duration']), _isoDuration),
    ),
    tags: Set.unmodifiable({
      for (final tag in groupedTags) tag.name,
      ...document
          .querySelectorAll('a.tag_item[href]')
          .map(_tag)
          .whereType<String>(),
    }),
    playback: List.unmodifiable(playback.values),
    defaultPlayback: defaultPlayback,
    downloads: List.unmodifiable(downloads.values),
    groupedTags: groupedTags,
    metadata: _detailMetadata(document, metadata),
    comments: _embeddedComments(document, canonical),
    related: _embeddedRelated(document, canonical, requestedId),
  );
}

Map<String, Object?>? _videoMetadata(Document document) {
  for (final script in document.querySelectorAll(
    'script[type="application/ld+json"]',
  )) {
    try {
      final value = jsonDecode(script.text);
      if (value is Map<String, Object?> && value['@type'] == 'VideoObject') {
        return value;
      }
    } on FormatException {
      // JSON-LD contributes optional facts; playback has its own contract.
    }
  }
  return null;
}

Map<String, String> _playerFields(Document document) {
  for (final script in document.querySelectorAll('script:not([src])')) {
    final block = _playerObject.firstMatch(script.text)?.group(1);
    if (block == null) continue;
    final fields = {
      for (final match in _playerField.allMatches(block))
        match.group(1)!: match.group(3)!,
    };
    if (fields.keys.any(_playbackKey.hasMatch)) return fields;
  }
  return const {};
}

String? _tag(Element link) {
  final url = _resolve(link.attributes['href']);
  return url != null &&
          isRule34VideoOrigin(url) &&
          url.path.startsWith('/tags/')
      ? _text(link.text)
      : null;
}

Rule34VideoVariant? _variant(String? rawUrl, String? rawLabel) {
  final url = _resolve(rawUrl);
  if (url == null ||
      !isRule34VideoOrigin(url) ||
      !rule34VideoAllowsMedia(url)) {
    return null;
  }
  final declared = _text(rawLabel);
  final resolution =
      _qualityLabel.firstMatch(declared ?? '')?.group(1) ??
      _fileQuality.firstMatch(url.path)?.group(1);
  return Rule34VideoVariant(
    label: resolution == null ? declared ?? 'MP4' : '${resolution}p',
    url: url,
    height: resolution == null ? null : int.parse(resolution),
  );
}

Uri? _resolve(String? raw) {
  final reference = raw == null ? null : Uri.tryParse(raw.trim());
  return reference == null ? null : rule34VideoSite.resolveUri(reference);
}

Uri? _poster(String? raw) {
  final uri = _resolve(raw);
  return uri != null && rule34VideoAllowsPoster(uri) ? uri : null;
}

String? _string(Object? value) => value is String ? value : null;

String? _text(String? source) {
  final text = source?.trim().replaceAll(_space, ' ');
  return text != null && text.isNotEmpty ? text : null;
}

double? _aspectRatio(double? width, double? height) =>
    width != null &&
        height != null &&
        width.isFinite &&
        height.isFinite &&
        width > 0 &&
        height > 0
    ? width / height
    : null;

double? _duration(String? raw, RegExp pattern) {
  final match = pattern.firstMatch(raw?.trim() ?? '');
  if (match == null) return null;
  if (match.groups([1, 2, 3]).nonNulls.any((part) => part.length > 12)) {
    return null;
  }
  final hours = double.tryParse(match.group(1) ?? '') ?? 0;
  final minutes = double.tryParse(match.group(2) ?? '') ?? 0;
  final seconds = double.tryParse(match.group(3) ?? '') ?? 0;
  final total = hours * 3600 + minutes * 60 + seconds;
  return total.isFinite && total > 0 ? total : null;
}

Rule34VideoItem? parseRule34VideoMemberCard(
  Element card, {
  bool ownedPlaylist = false,
}) {
  final link = card.querySelector('a.ma-thumb[href]');
  final uri = _resolve(
    ownedPlaylist ? card.attributes['data-url'] : link?.attributes['href'],
  );
  if (uri == null || !isRule34VideoOrigin(uri) || uri.hasQuery) return null;
  final id = rule34VideoIdFromPath(uri.path);
  if (id == null ||
      (ownedPlaylist &&
          id.toString() != card.attributes['data-video-card-id'])) {
    return null;
  }
  final title = card.querySelector('a.ma-v__t[href]');
  final image =
      (ownedPlaylist
              ? card.querySelector('img.thumb, img')
              : link?.querySelector('img.thumb'))
          ?.attributes;
  final width = double.tryParse(image?['width'] ?? '');
  final height = double.tryParse(image?['height'] ?? '');
  return Rule34VideoItem(
    id: id,
    detailPath: uri.path,
    title:
        _text(title?.text) ??
        _text(title?.attributes['title']) ??
        (ownedPlaylist ? _text(card.attributes['data-title']) : null) ??
        '',
    thumbnail:
        _poster(image?['data-rd-jpg']) ??
        (ownedPlaylist ? _poster(image?['data-src']) : null) ??
        _poster(image?['src']),
    durationSeconds:
        _duration(
          card.querySelector('span.ma-dur')?.text,
          _clockDuration,
        ) ??
        (ownedPlaylist ? _cardNumber(card, 'data-dur') : null),
    listingDurationSeconds: _cardNumber(card, 'data-dur'),
    views: _cardNumber(card, 'data-views'),
    rating: _cardNumber(card, 'data-rating'),
    listingIndex: int.tryParse(card.attributes['data-idx'] ?? ''),
    listingTitle: card.attributes['data-title'],
    thumbnailAspectRatio:
        width != null &&
            width.isFinite &&
            width > 0 &&
            height != null &&
            height.isFinite &&
            height > 0
        ? width / height
        : null,
  );
}

Rule34VideoPage parseRule34VideoMemberUploads(String markup, int page) {
  final document = parse(markup);
  final items = document.getElementById('list_videos_uploaded_videos_items');
  if (items == null) {
    throw const FormatException('Rule34Video member uploads missing');
  }
  final cards = <int, Rule34VideoItem>{};
  for (final child in items.children.where(
    (child) => child.classes.containsAll(const ['item', 'ma-v']),
  )) {
    if (parseRule34VideoMemberCard(child) case final item?) {
      cards.putIfAbsent(item.id, () => item);
    }
  }
  final pager = document.getElementById(
    'list_videos_uploaded_videos_pagination',
  );
  final hasMore =
      pager
          ?.querySelectorAll(
            'a[data-block-id="list_videos_uploaded_videos"][data-parameters]',
          )
          .any((link) {
            final parameters = link.attributes['data-parameters']!.split(';');
            return parameters.any(
              (parameter) =>
                  parameter.startsWith('from_videos:') &&
                  int.tryParse(parameter.substring('from_videos:'.length)) ==
                      page + 1,
            );
          }) ??
      false;
  return Rule34VideoPage(
    items: List.unmodifiable(cards.values),
    hasMore: hasMore,
    total: int.tryParse(
      document
              .getElementById('list_videos_uploaded_videos')
              ?.attributes['data-rdm-total'] ??
          '',
    ),
  );
}

double? _cardNumber(Element card, String key) {
  final value = double.tryParse(card.attributes[key] ?? '');
  return value != null && value.isFinite && value >= 0 ? value : null;
}

List<Rule34VideoItem> parseRule34VideoAccountCards(
  Element? grid, {
  required bool empty,
  bool ownedPlaylist = false,
}) {
  if (grid == null) {
    if (empty) return const [];
    throw const FormatException('Rule34Video video listing missing');
  }
  final cards = <int, Rule34VideoItem>{};
  for (final child in grid.children.where(
    (child) =>
        child.classes.containsAll(['item', ownedPlaylist ? 'ma-prow' : 'ma-v']),
  )) {
    if (parseRule34VideoMemberCard(child, ownedPlaylist: ownedPlaylist)
        case final item?) {
      cards.putIfAbsent(item.id, () => item);
    }
  }
  if (cards.isEmpty &&
      grid.children.isNotEmpty &&
      !empty &&
      grid.querySelector('.ma-empty, .fs-empty') == null) {
    throw const FormatException(
      'Rule34Video video listing contains no valid cards',
    );
  }
  return List.unmodifiable(cards.values);
}

bool rule34VideoListingHasNext(
  Document doc,
  String block,
  int page, {
  String field = 'from',
}) =>
    rule34VideoListingNextParameter(doc, block, page, (key) => key == field) !=
    null;

String? rule34VideoListingNextParameter(
  Document doc,
  String block,
  int page,
  bool Function(String) accepts,
) {
  final pager = doc.getElementById('${block}_pagination');
  final links = pager?.querySelectorAll(
    'a[data-block-id="$block"][data-parameters]',
  );
  for (final link in links ?? const <Element>[]) {
    for (final parameter in link.attributes['data-parameters']!.split(';')) {
      final separator = parameter.indexOf(':');
      if (separator <= 0) continue;
      final key = parameter.substring(0, separator);
      if (accepts(key) &&
          int.tryParse(parameter.substring(separator + 1)) == page + 1) {
        return key;
      }
    }
  }
  return null;
}
