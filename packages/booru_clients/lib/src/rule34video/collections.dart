import 'package:html/dom.dart';
import 'package:html/parser.dart' show parse;

import 'models.dart';
import 'parsers.dart';
import 'urls.dart';

const rule34VideoOwnPlaylistsPath = '/my/playlists/';
const rule34VideoOwnPlaylistsBlock = 'list_playlists_my_created_playlists';
const rule34VideoOwnedPlaylistVideosBlock = 'list_videos_my_favourite_videos';
const _ownedPlaylistFrom = 'from_my_fav_videos';
const rule34VideoMemberPlaylistsBlock = 'list_playlists_created_playlists';
const rule34VideoMemberVideosBlock = 'list_videos_uploaded_videos';
const rule34VideoMemberFavoritesBlock = 'list_videos_favourite_videos';
const rule34VideoPlaylistBlock = 'playlist_view_playlist_view';

final class Rule34VideoMember {
  const Rule34VideoMember({
    required this.id,
    required this.name,
    this.avatar,
    this.cover,
    this.about,
    this.facts = const {},
    this.counts = const {},
    this.uploads,
  });

  final int id;
  final String name;
  final Uri? avatar;
  final Uri? cover;
  final String? about;
  final Map<String, String> facts;
  final Map<String, int> counts;
  final Rule34VideoPage? uploads;
}

final class Rule34VideoPlaylist {
  const Rule34VideoPlaylist({
    required this.id,
    required this.path,
    required this.title,
    this.cover,
    this.videoCount,
  });

  final int id;
  final String path;
  final String title;
  final Uri? cover;
  final int? videoCount;
}

final class Rule34VideoPlaylistsPage {
  const Rule34VideoPlaylistsPage({required this.items, this.nextPageParameter});
  final List<Rule34VideoPlaylist> items;
  final String? nextPageParameter;
  bool get hasMore => nextPageParameter != null;
}

String? _fixedPageParameter(String block) => switch (block) {
  rule34VideoMemberVideosBlock => 'from_videos',
  rule34VideoMemberFavoritesBlock => 'from_fav_videos',
  rule34VideoPlaylistBlock => 'from',
  _ => null,
};

final _playlistListPageParameter = RegExp(r'^from(?:_[a-z][a-z0-9_]{0,40})?$');

Uri rule34VideoCollectionUri(
  String path,
  String block,
  int page, {
  String? from,
}) {
  if (page < 1) throw ArgumentError.value(page, 'page');
  final field = _fixedPageParameter(block) ?? from;
  final target = rule34VideoSite.resolve(path);
  if (page == 1) return target;
  if (block == rule34VideoOwnedPlaylistVideosBlock) {
    return target.replace(queryParameters: {_ownedPlaylistFrom: '$page'});
  }
  if (field == null || !_playlistListPageParameter.hasMatch(field)) {
    throw const FormatException('Rule34Video collection continuation missing');
  }
  return target.replace(
    queryParameters: {
      'mode': 'async',
      'function': 'get_block',
      'block_id': block,
      'sort_by': block == rule34VideoPlaylistBlock ? 'added2fav_date' : '',
      field: '$page',
    },
  );
}

final _memberCollection = RegExp(
  r'^/members/([1-9][0-9]*)/(videos|favourites/videos|playlists)/$',
);

bool rule34VideoAllowsCollection(Uri uri, {bool private = false}) {
  if (!isRule34VideoOrigin(uri)) return false;
  if (private && rule34VideoOwnedPlaylistId(uri.path) != null) {
    if (!uri.hasQuery) return true;
    final params = uri.queryParametersAll;
    return params.length == 1 &&
        (int.tryParse(params[_ownedPlaylistFrom]?.singleOrNull ?? '') ?? 0) > 1;
  }
  final member = _memberCollection.firstMatch(uri.path);
  final block = switch (member?.group(2)) {
    'videos' when !private => rule34VideoMemberVideosBlock,
    'favourites/videos' when !private => rule34VideoMemberFavoritesBlock,
    'playlists' when !private => rule34VideoMemberPlaylistsBlock,
    _ when private && uri.path == rule34VideoOwnPlaylistsPath =>
      rule34VideoOwnPlaylistsBlock,
    _ when rule34VideoPlaylistId(uri.path) != null => rule34VideoPlaylistBlock,
    _ => null,
  };
  if (block == null) return false;
  if (!uri.hasQuery) return true;
  final params = uri.queryParametersAll;
  final field =
      _fixedPageParameter(block) ??
      params.keys.where(_playlistListPageParameter.hasMatch).singleOrNull;
  return field != null &&
      params.length == 5 &&
      params['mode']?.singleOrNull == 'async' &&
      params['function']?.singleOrNull == 'get_block' &&
      params['block_id']?.singleOrNull == block &&
      params['sort_by']?.singleOrNull ==
          (block == rule34VideoPlaylistBlock ? 'added2fav_date' : '') &&
      (int.tryParse(params[field]?.singleOrNull ?? '') ?? 0) > 1;
}

bool rule34VideoAllowsMemberVideoListing(Uri uri) =>
    _memberCollection.firstMatch(uri.path)?.group(2) == 'videos' &&
    rule34VideoAllowsCollection(uri);

Rule34VideoMember parseRule34VideoMember(String markup, int id) {
  final doc = parse(markup);
  final hero = doc.querySelector('.ma-hero[data-rdp-hero][data-user-id="$id"]');
  final name = hero?.querySelector('#rdp-name')?.text.trim();
  if (hero == null || name == null || name.isEmpty) {
    throw const FormatException('Rule34Video member identity missing');
  }
  final facts = <String, String>{};
  for (final term in doc.querySelectorAll('.ma-dl dt')) {
    final label = term.text.trim();
    final value = term.nextElementSibling?.text.trim();
    if (label.isNotEmpty && value != null && value.isNotEmpty) {
      facts[label] = value;
    }
  }
  final counts = <String, int>{};
  for (final stat in doc.querySelectorAll('.ma-stats--pub .ma-stat')) {
    final label = stat.querySelector('span')?.text.trim();
    final count = _count(stat.querySelector('b')?.text);
    if (label != null && label.isNotEmpty && count != null) {
      counts[label] = count;
    }
  }
  final about = doc.querySelector('.ma-about');
  for (final br in about?.querySelectorAll('br') ?? const <Element>[]) {
    br.replaceWith(Text('\n'));
  }
  return Rule34VideoMember(
    id: id,
    name: name,
    avatar: _image(hero.querySelector('.ma-av img'), avatar: true),
    cover: _image(
      hero.querySelector('.ma-hero__cover img, img.ma-hero__cover') ??
          hero.querySelector('.ma-hero__cover'),
      avatar: true,
    ),
    about: about?.text.trim(),
    facts: Map.unmodifiable(facts),
    counts: Map.unmodifiable(counts),
    uploads: doc.getElementById('list_videos_uploaded_videos_items') == null
        ? null
        : parseRule34VideoMemberUploads(markup, 1),
  );
}

Rule34VideoPage parseRule34VideoMemberVideoList(
  String markup,
  String block,
  int page,
) {
  final doc = parse(markup);
  final scope = doc.getElementById(block);
  return Rule34VideoPage(
    items: parseRule34VideoAccountCards(
      doc.getElementById('${block}_items'),
      empty: scope?.querySelector('.ma-empty, .fs-empty') != null,
    ),
    total: _count(scope?.attributes['data-rdm-total']),
    hasMore: rule34VideoListingHasNext(
      doc,
      block,
      page,
      field: _fixedPageParameter(block)!,
    ),
  );
}

Rule34VideoPlaylistsPage parseRule34VideoPlaylists(
  Document doc,
  String block,
  int page,
) {
  final scope = doc.getElementById(block);
  final grid = doc.getElementById('${block}_items');
  final items = <int, Rule34VideoPlaylist>{};
  final cards = grid?.children.where((card) => card.classes.contains('ma-pl'));
  for (final card in cards ?? const <Element>[]) {
    final link = card.querySelector('a.ma-thumb[href]');
    final uri = _siteUri(
      link?.attributes['href'] ?? card.attributes['data-url'],
    );
    final id = uri == null || uri.hasQuery
        ? null
        : block == rule34VideoOwnPlaylistsBlock
        ? rule34VideoOwnedPlaylistId(uri.path)
        : rule34VideoPlaylistId(uri.path);
    final title =
        card.querySelector('.ma-v__t')?.text.trim() ??
        card.attributes['data-title']?.trim();
    if (id == null ||
        id.toString() != card.attributes['data-id'] ||
        title == null ||
        title.isEmpty) {
      continue;
    }
    items.putIfAbsent(
      id,
      () => Rule34VideoPlaylist(
        id: id,
        path: uri!.path,
        title: title,
        cover: _image(link?.querySelector('img.thumb')),
        videoCount: _count(card.attributes['data-count']),
      ),
    );
  }
  if (items.isEmpty &&
      (cards?.isNotEmpty == true ||
          (grid == null &&
              scope?.querySelector('.ma-empty, .fs-empty') == null))) {
    throw const FormatException('Rule34Video playlist listing missing');
  }
  return Rule34VideoPlaylistsPage(
    items: List.unmodifiable(items.values),
    nextPageParameter: rule34VideoListingNextParameter(
      doc,
      block,
      page,
      _playlistListPageParameter.hasMatch,
    ),
  );
}

Rule34VideoPage parseRule34VideoOwnedPlaylistVideos(
  Document doc,
  Uri uri,
  int page,
) {
  const block = rule34VideoOwnedPlaylistVideosBlock;
  final scope = doc.getElementById(block);
  if (scope?.attributes['data-rdm-list'] != 'playlist') {
    throw const FormatException('Rule34Video owned playlist listing missing');
  }
  final total = _count(scope?.attributes['data-rdm-total']);
  final empty =
      total == 0 || scope?.querySelector('.ma-empty, .fs-empty') != null;
  final grid = doc.getElementById('${block}_items');
  final items = parseRule34VideoAccountCards(
    grid,
    empty: empty,
    ownedPlaylist: true,
  );
  final hasNextLink = doc.querySelectorAll('.ma-pager a[rel="next"][href]').any(
    (link) {
      final linkUri = Uri.tryParse(link.attributes['href']!);
      final target = linkUri == null ? null : uri.resolveUri(linkUri);
      return target != null &&
          target.path == uri.path &&
          rule34VideoAllowsCollection(target, private: true) &&
          int.tryParse(target.queryParameters[_ownedPlaylistFrom] ?? '') ==
              page + 1;
    },
  );
  return Rule34VideoPage(
    items: items,
    total: total,
    hasMore:
        hasNextLink ||
        rule34VideoListingHasNext(doc, block, page, field: _ownedPlaylistFrom),
  );
}

Rule34VideoPage parseRule34VideoPlaylistVideos(Document doc, int page) {
  final watch = doc.querySelector('[data-playlist-watch]');
  final scope = doc.getElementById(rule34VideoPlaylistBlock) ?? watch;
  final grid =
      doc.getElementById('${rule34VideoPlaylistBlock}_items') ??
      watch?.querySelector('.playlist_sidebar_items');
  final total = _count((watch ?? scope)?.attributes['data-rd-plp-total']);
  if (grid == null &&
      total != 0 &&
      scope?.querySelector('.ma-empty, .fs-empty') == null) {
    throw const FormatException('Rule34Video playlist videos missing');
  }
  final rows =
      (grid ?? watch)?.querySelectorAll(
        '.rd-plr[data-rd-vid], .item.thumb[data-rd-vid]',
      ) ??
      const <Element>[];
  final items = <int, Rule34VideoItem>{};
  for (final row in rows) {
    final link = row.querySelector('[data-playlist-item], a.rd-plr__a[href]');
    final uri = _siteUri(
      link?.attributes['data-playlist-item'] ?? link?.attributes['href'],
    );
    final id = uri == null ? null : rule34VideoIdFromPath(uri.path);
    if (id == null || id.toString() != row.attributes['data-rd-vid']) continue;
    items.putIfAbsent(
      id,
      () => Rule34VideoItem(
        id: id,
        detailPath: uri!.path,
        title:
            row.querySelector('.rd-plr__t')?.text.trim() ??
            link?.attributes['data-rd-plp-title'] ??
            '',
        thumbnail: _image(link?.querySelector('img.thumb')),
        durationSeconds: double.tryParse(
          row.attributes['data-rd-plp-sec'] ??
              link?.attributes['data-rd-plp-sec'] ??
              '',
        ),
      ),
    );
  }
  if (items.isEmpty && rows.isNotEmpty) {
    throw const FormatException('Rule34Video playlist has no valid video rows');
  }
  final maxPage = _count((watch ?? scope)?.attributes['data-rd-plp-pages']);
  return Rule34VideoPage(
    items: List.unmodifiable(items.values),
    hasMore:
        (maxPage != null && page < maxPage) ||
        rule34VideoListingHasNext(doc, rule34VideoPlaylistBlock, page),
    total: total,
  );
}

int? _count(String? raw) {
  final value = int.tryParse(raw?.replaceAll(',', '').trim() ?? '');
  return value == null || value < 0 ? null : value;
}

Uri? _image(Element? image, {bool avatar = false}) {
  final attributes = image?.attributes;
  for (final key in [
    'data-rd-jpg',
    'data-playlist-lazy-src',
    'data-src',
    'src',
  ]) {
    final uri = _siteUri(attributes?[key]);
    if (uri != null &&
        rule34VideoAllowsPoster(uri) &&
        (!avatar || uri.path.startsWith('/contents/avatars/'))) {
      return uri;
    }
  }
  return null;
}

Uri? _siteUri(String? raw) {
  final uri = raw == null ? null : Uri.tryParse(raw);
  if (uri == null) return null;
  final resolved = rule34VideoSite.resolveUri(uri);
  return isRule34VideoOrigin(resolved) ? resolved : null;
}
