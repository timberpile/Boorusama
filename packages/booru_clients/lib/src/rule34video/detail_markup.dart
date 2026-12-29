part of 'parsers.dart';

Uri? _entityImage(Element? anchor, String directory) {
  final wrapper = anchor?.children
      .where((e) => e.classes.contains('wrap_image'))
      .singleOrNull;
  final image = wrapper?.children
      .where((e) => e.localName == 'img')
      .singleOrNull;
  try {
    final uri = _poster(image?.attributes['src']);
    return uri != null && uri.path.startsWith('/contents/$directory/')
        ? uri
        : null;
  } on FormatException {
    // A parseable URI may still contain invalid UTF-8 in a path segment.
    return null;
  }
}

List<Rule34VideoDetailTag> _groupedTags(Document document, int videoId) {
  final tags = <(Rule34VideoTermKind, int), Rule34VideoDetailTag>{};
  for (final group in document.querySelectorAll('.vp-info .vp-group')) {
    final kind = switch (group.attributes['data-cap-noun']) {
      'tags' => Rule34VideoTermKind.tag,
      'characters' => Rule34VideoTermKind.character,
      'categories' => Rule34VideoTermKind.category,
      'artists' => Rule34VideoTermKind.artist,
      _ => null,
    };
    if (kind == null) continue;
    final (type, path) = switch (kind) {
      Rule34VideoTermKind.tag ||
      Rule34VideoTermKind.character => ('tag', '/tags/'),
      Rule34VideoTermKind.category => ('category', '/categories/'),
      Rule34VideoTermKind.artist => ('model', '/models/'),
    };
    for (final item in group.querySelectorAll('[data-item-id]')) {
      if (item.attributes['data-video-id'] != '$videoId' ||
          item.attributes['data-item-type'] != type) {
        continue;
      }
      final id = _positiveId(item.attributes['data-item-id']);
      final link = item.querySelector('a[href]');
      final name = _text(link?.text);
      final uri = _resolve(link?.attributes['href']);
      if (name == null ||
          id == null ||
          uri == null ||
          !isRule34VideoOrigin(uri) ||
          uri.hasQuery ||
          !uri.path.startsWith(path)) {
        continue;
      }
      final key = (kind, id);
      final previous = tags[key];
      final ownLink = item.children
          .where(
            (child) =>
                child.localName == 'a' && child.attributes.containsKey('href'),
          )
          .singleOrNull;
      final image = !identical(link, ownLink)
          ? null
          : switch (kind) {
              Rule34VideoTermKind.artist => _entityImage(link, 'models'),
              Rule34VideoTermKind.category => _entityImage(link, 'categories'),
              _ => null,
            };
      // Keep the first searchable label, but never guess between conflicting images.
      tags[key] = Rule34VideoDetailTag(
        kind: kind,
        name: previous?.name ?? name,
        id: id,
        image:
            previous == null ||
                (previous.image == image && previous.name == name)
            ? image
            : null,
      );
    }
  }
  return List.unmodifiable(tags.values);
}

Rule34VideoMetadata _detailMetadata(
  Document document,
  Map<String, Object?>? metadata,
) {
  final uploaders = document.querySelectorAll(
    '.vp-info .vp-credits a[href*="/members/"]',
  );
  final uploader = uploaders.firstOrNull;
  final uploaderUrl = _resolve(uploader?.attributes['href']);
  final uploaderId = uploaderUrl == null
      ? null
      : rule34VideoMemberId(uploaderUrl);
  int? views;
  final interactions = metadata?['interactionStatistic'];
  if (interactions is List<Object?>) {
    for (final interaction in interactions.whereType<Map<String, Object?>>()) {
      final type = interaction['interactionType'];
      if (type == 'http://schema.org/WatchAction' ||
          type == 'https://schema.org/WatchAction') {
        final count = int.tryParse('${interaction['userInteractionCount']}');
        if (count != null && count >= 0) views = count;
      }
    }
  }
  final percent = RegExp(r'^(\d{1,3})%$').firstMatch(
    _text(document.querySelector('.vp-rating .vp-score')?.text) ?? '',
  );
  final likeRatio = int.tryParse(percent?.group(1) ?? '');
  return Rule34VideoMetadata(
    description:
        _descriptionFromMarkup(document.querySelector('.vp-info .vp-desc')) ??
        _descriptionText(_string(metadata?['description'])),
    uploader: _text(uploader?.text),
    uploaderId: uploaderId,
    uploaderAvatar:
        uploaderId != null &&
            uploaders.length == 1 &&
            _text(uploader?.text) != null
        ? _entityImage(uploader, 'avatars')
        : null,
    uploadedAt: DateTime.tryParse(_string(metadata?['uploadDate']) ?? ''),
    views: views,
    likeRatio: likeRatio != null && likeRatio <= 100 ? likeRatio : null,
    // The site's player_width/player_height describe its embed viewport.
    aspectRatio: _aspectRatio(
      double.tryParse('${metadata?['width']}'),
      double.tryParse('${metadata?['height']}'),
    ),
  );
}

const _descriptionBlockTags = {
  'p',
  'div',
  'li',
  'blockquote',
  'h1',
  'h2',
  'h3',
  'h4',
  'h5',
  'h6',
};

String? _descriptionFromMarkup(Element? description) {
  if (description == null) return null;
  final paragraphs = <String>[];
  final paragraph = StringBuffer();
  var afterExplicitBreak = false;

  void finishParagraph() {
    if (_descriptionText(paragraph.toString()) case final text?) {
      paragraphs.add(text);
    }
    paragraph.clear();
    afterExplicitBreak = false;
  }

  void visit(Node node) {
    switch (node) {
      case Text(:final data):
        if (data.trim().isEmpty) {
          if (!afterExplicitBreak && data.isNotEmpty) paragraph.write(' ');
        } else {
          paragraph.write(afterExplicitBreak ? data.trimLeft() : data);
          afterExplicitBreak = false;
        }
      case Element(localName: 'br'):
        paragraph.writeln();
        afterExplicitBreak = true;
      case Element(localName: 'script' || 'style' || 'template'):
        break;
      case Element(:final localName, :final nodes):
        final block = _descriptionBlockTags.contains(localName);
        if (block) finishParagraph();
        nodes.forEach(visit);
        if (block) finishParagraph();
    }
  }

  description.nodes.forEach(visit);
  finishParagraph();
  return paragraphs.isEmpty ? null : paragraphs.join('\n\n');
}

String? _descriptionText(String? value) {
  if (value == null) return null;
  final text = value
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n')
      .split('\n')
      .map((line) => _text(line) ?? '')
      .join('\n')
      .trim();
  return text.isEmpty ? null : text;
}

Rule34VideoComments parseRule34VideoCommentContinuation(
  String markup,
  Uri uri,
) =>
    _embeddedComments(parse(markup), uri) ??
    (throw const FormatException('Rule34Video comments block missing'));

Rule34VideoComments? _embeddedComments(Document document, Uri uri) {
  final items = document.getElementById('${rule34VideoCommentsBlock}_items');
  if (items == null) return null;
  final comments = <int, Rule34VideoComment>{};
  for (final item in items.querySelectorAll('[data-comment-id]')) {
    final id = _positiveId(item.attributes['data-comment-id']);
    final body = item.querySelector('.coment-text')?.text.trim();
    if (id == null || body == null || body.isEmpty) continue;
    final author = item.querySelector('.comment-info .inner a[href]');
    final location = _resolve(author?.attributes['href']);
    final memberPath = location != null && isRule34VideoOrigin(location)
        ? RegExp(r'^/members/(\d+)/$').firstMatch(location.path)
        : null;
    final date = item.querySelector('.comment-info .date');
    comments.putIfAbsent(
      id,
      () => Rule34VideoComment(
        id: id,
        body: body,
        author: _text(author?.text),
        authorId: _positiveId(memberPath?.group(1)),
        createdAt: DateTime.tryParse(
          date?.querySelector('time')?.attributes['datetime'] ?? '',
        ),
        relativeDate: _text(date?.text),
      ),
    );
  }
  return Rule34VideoComments(
    items: List.unmodifiable(comments.values),
    next: _nextDetailPage(
      document,
      items,
      uri,
      rule34VideoCommentsBlock,
      'from_comments',
    ),
  );
}

Rule34VideoRelated parseRule34VideoRelatedContinuation(
  String markup,
  Uri uri,
  int videoId,
) =>
    _embeddedRelated(parse(markup), uri, videoId) ??
    (throw const FormatException('Rule34Video related block missing'));

Rule34VideoRelated? _embeddedRelated(Document document, Uri uri, int videoId) {
  final items = document.getElementById('${rule34VideoRelatedBlock}_items');
  if (items == null) return null;
  final block = document.getElementById(rule34VideoRelatedBlock);
  final cards = <int, Rule34VideoItem>{};
  for (final card in items.querySelectorAll('[data-video-card-id]')) {
    final video = _card(card);
    if (video != null && video.id != videoId) {
      cards.putIfAbsent(video.id, () => video);
    }
  }
  return Rule34VideoRelated(
    items: List.unmodifiable(cards.values),
    previewLimit: _positiveId(block?.attributes['data-display-limit']),
    next: _nextDetailPage(
      document,
      items,
      uri,
      rule34VideoRelatedBlock,
      'from_videos',
    ),
  );
}

Uri? _nextDetailPage(
  Document document,
  Element items,
  Uri uri,
  String block,
  String pageParameter,
) {
  final scope = document.getElementById(block) ?? items;
  final videoId = rule34VideoIdFromPath(uri.path);
  final page = int.tryParse(uri.queryParameters[pageParameter] ?? '') ?? 1;
  for (final link in scope.querySelectorAll('a[rel="next"][href]')) {
    final target = Uri.tryParse(link.attributes['href']!.trim());
    if (target == null) continue;
    final next = uri.resolveUri(target);
    if (rule34VideoAllowsDetailBlock(next, videoId: videoId, block: block) &&
        (int.tryParse(next.queryParameters[pageParameter] ?? '') ?? 0) > page) {
      return next;
    }
  }
  return null;
}

int? _positiveId(String? value) {
  final id = int.tryParse(value ?? '');
  return id != null && id > 0 && id <= 9007199254740991 ? id : null;
}
