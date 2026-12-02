import 'package:html/dom.dart';
import 'package:html/parser.dart' show parse;

import 'account_protocol.dart';
import 'account_types.dart';
import 'models.dart';
import 'parsers.dart';
import 'subscriptions.dart';
import 'urls.dart';

final _memberPath = RegExp(r'^/members/([1-9][0-9]*)/$');

Rule34VideoAccountIdentity parseRule34VideoAccountIdentity(
  String markup, {
  String? expectedAccountId,
}) => _requireIdentity(parse(markup), expectedAccountId);

Rule34VideoAccountIdentity _requireIdentity(
  Document document,
  String? expectedAccountId,
) {
  final ids = {
    for (final link in document.querySelectorAll(
      '.hd-acct a.hd-acct__who[href]',
    ))
      ?_memberId(link),
  };
  if (ids.singleOrNull case final id?) {
    if (expectedAccountId != null && id != expectedAccountId) {
      throw const Rule34VideoSessionExpiredException();
    }
    return Rule34VideoAccountIdentity(accountId: id);
  }
  if (ids.isEmpty && _signedOut(document)) {
    throw const Rule34VideoSessionExpiredException();
  }
  throw const Rule34VideoAccountIdentityUnavailable();
}

String? _memberId(Element link) {
  final uri = _sameSite(link.attributes['href']);
  if (uri == null || uri.hasQuery) return null;
  return _memberPath.firstMatch(uri.path)?.group(1);
}

bool _signedOut(Document document) =>
    document.querySelector('.hd-acct a.hd-acct__who[href]') == null &&
    document.querySelectorAll('header a[href], .hd a[href]').any((link) {
      final uri = _sameSite(link.attributes['href']);
      return uri != null && !uri.hasQuery && uri.path == '/login/';
    });

Rule34VideoPage parseRule34VideoFavorites(
  String markup,
  int page, {
  String? expectedAccountId,
}) {
  final document = parse(markup);
  _requireIdentity(document, expectedAccountId);
  final block = document.getElementById(
    'list_videos_my_favourite_videos_items',
  );
  if (block == null) {
    throw const FormatException('Rule34Video Favorites listing missing');
  }
  final cards = block.children.where(
    (child) => child.classes.containsAll(const ['item', 'ma-v']),
  );
  final items = <int, Rule34VideoItem>{};
  for (final card in cards) {
    if (parseRule34VideoMemberCard(card) case final item?) {
      items.putIfAbsent(item.id, () => item);
    }
  }
  if (items.isEmpty &&
      (cards.isNotEmpty ||
          (block.children.isNotEmpty &&
              block.querySelector('.fs-empty, .ma-empty') == null))) {
    throw const FormatException(
      'Rule34Video Favorites contains no valid cards',
    );
  }
  final base = rule34VideoSite.resolve(rule34VideoFavoritePath);
  final hasMore = document
      .querySelectorAll('.ma-pager a[rel="next"][href]')
      .any(
        (anchor) {
          final href = anchor.attributes['href'];
          final target = href == null ? null : base.resolve(href);
          return target != null &&
              rule34VideoAccountRequest(uri: target, method: 'GET') ==
                  Rule34VideoAccountRequest.favorites &&
              int.tryParse(
                    target.queryParameters['from_my_fav_videos'] ?? '',
                  ) ==
                  page + 1;
        },
      );
  return Rule34VideoPage(
    items: List.unmodifiable(items.values),
    hasMore: hasMore,
  );
}

Rule34VideoAccountVideoState parseRule34VideoAccountVideoState(
  String markup,
  int id, {
  String? expectedAccountId,
}) {
  final document = parse(markup);
  _requireIdentity(document, expectedAccountId);
  final canonical = _sameSite(
    document.querySelector('link[rel="canonical"]')?.attributes['href'],
  );
  if (canonical == null ||
      canonical.hasQuery ||
      rule34VideoIdFromPath(canonical.path) != id) {
    throw const FormatException('Rule34Video account video identity mismatch');
  }
  final add = document.querySelector(
    '.vp-actions a.button_fav[data-video-id="$id"][data-fav-type="0"][href="#add_to_fav"]',
  );
  final remove = document.querySelector(
    '.vp-actions a.delete.button_fav[data-video-id="$id"][data-fav-type="0"][href="#delete"]',
  );
  final addVisible = add != null && _visibleAction(add);
  final removeVisible = remove != null && _visibleAction(remove);
  final favorite = add == null || remove == null || addVisible == removeVisible
      ? null
      : removeVisible;

  final like = document.querySelector(
    'a.button_rate.rate-like[data-video-id="$id"][data-vote="5"]',
  );
  final dislike = document.querySelector(
    'a.button_rate.rate-dislike[data-video-id="$id"][data-vote="0"]',
  );
  final vote = _videoVote(like, dislike);
  return Rule34VideoAccountVideoState(
    detailPath: canonical.path,
    favorite: favorite,
    vote: vote,
  );
}

bool _visibleAction(Element element) {
  for (Element? node = element; node != null; node = node.parent) {
    if (node.classes.contains('hidden') ||
        node.attributes.containsKey('hidden')) {
      return false;
    }
    if (node.classes.contains('vp-actions')) return true;
  }
  return false;
}

Rule34VideoVote? _videoVote(Element? like, Element? dislike) {
  if (like == null || dislike == null) return null;
  final up = like.classes.contains('voted');
  final down = dislike.classes.contains('voted');
  if (up != down) return up ? Rule34VideoVote.up : Rule34VideoVote.down;
  if (up ||
      [like, dislike].any(
        (control) =>
            control.classes.contains('disabled') ||
            control.attributes['data-fancybox'] == 'ajax',
      )) {
    return null;
  }
  return Rule34VideoVote.none;
}

Uri? _sameSite(String? raw) {
  final uri = raw == null ? null : Uri.tryParse(raw);
  if (uri == null) return null;
  final resolved = rule34VideoSite.resolveUri(uri);
  return isRule34VideoOrigin(resolved) ? resolved : null;
}

Rule34VideoPage parseRule34VideoSubscriptions(
  String markup,
  int page, {
  String? expectedAccountId,
}) {
  final document = parse(markup);
  // The continuation response is just the authenticated block. An unexpected
  // full page must still prove the same identity as the first page.
  if (page == 1 || document.querySelector('.hd, header, .hd-acct') != null) {
    _requireIdentity(document, expectedAccountId);
  }
  final block = document.getElementById(rule34VideoSubscriptionsBlock);
  final grid = document.getElementById(
    '${rule34VideoSubscriptionsBlock}_items',
  );
  if (block?.attributes['data-rdm-list'] != 'public-subscriptions' &&
      (page == 1 || grid == null)) {
    throw const FormatException('Rule34Video subscriptions listing missing');
  }
  final total = int.tryParse(block?.attributes['data-rdm-total'] ?? '');
  return Rule34VideoPage(
    items: parseRule34VideoAccountCards(
      grid,
      empty: block?.querySelector('.ma-empty, .fs-empty') != null,
    ),
    hasMore: rule34VideoListingHasNext(
      document,
      rule34VideoSubscriptionsBlock,
      page,
    ),
    total: total != null && total >= 0 ? total : null,
    videoTypes: parseRule34VideoTypes(
      block?.querySelector('form[data-rdx]')?.attributes['data-groups'],
    ),
  );
}

bool? parseRule34VideoSubscriptionState(
  String markup,
  int id, {
  String? expectedAccountId,
}) {
  final document = parse(markup);
  final identity = _requireIdentity(document, expectedAccountId);
  final hero = document.querySelector(
    '.ma-hero[data-rdp-hero][data-user-id="$id"]',
  );
  if (hero == null) {
    throw const FormatException('Rule34Video member identity missing');
  }
  if (identity.accountId == '$id') return null;
  final subscribe = hero.querySelector(
    '.subscribe_holder [data-subscribe-to="user"][data-id="$id"]',
  );
  final unsubscribe = hero.querySelector(
    '.subscribe_holder [data-unsubscribe-to="user"][data-id="$id"]',
  );
  if (subscribe == null || unsubscribe == null) return null;
  bool visible(Element control) =>
      !control.classes.contains('hidden') &&
      !control.attributes.containsKey('hidden');
  return visible(subscribe) == visible(unsubscribe)
      ? null
      : visible(unsubscribe);
}
