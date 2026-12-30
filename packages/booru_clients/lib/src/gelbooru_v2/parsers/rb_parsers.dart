import 'package:coreutils/coreutils.dart' show tryPathSegments;
import 'package:dio/dio.dart';
import 'package:html/dom.dart';
import 'package:html/parser.dart' show parse;

import '../../gelbooru/types/types.dart';
import '../types.dart';
import 'rb_image_metadata.dart';

List<TagDto> parseRbTagsHtml(Response response, Map<String, dynamic> context) {
  final html = response.data as String;
  final document = parse(html);
  final tagLink = document.getElementById('tagLink');

  if (tagLink == null) return [];

  final tags = <TagDto>[];

  // Extract different tag types
  final metaTags = tagLink.querySelectorAll('a.metadata');
  final generalTags = tagLink.querySelectorAll('a.tag-type-general');
  final modelTags = tagLink.querySelectorAll('a.model');
  final artistTags = tagLink.querySelectorAll('a.tag-type-artist');
  final copyrightTags = tagLink.querySelectorAll('a.tag-type-copyright');
  final characterTags = tagLink.querySelectorAll('a.tag-type-character');

  // Parse each tag type
  tags.addAll(_parseRbTagElements(artistTags, 1));
  tags.addAll(_parseRbTagElements(copyrightTags, 3));
  tags.addAll(_parseRbTagElements(characterTags, 4));
  tags.addAll(_parseRbTagElements(generalTags, 0));
  tags.addAll(_parseRbTagElements(metaTags, 5));
  tags.addAll(_parseRbTagElements(modelTags, 1)); // Treat models as artists

  return tags;
}

List<TagDto> _parseRbTagElements(List<Element> elements, int type) {
  return elements.map((element) {
    final name = element.text.trim().replaceAll(' ', '_');
    final href = element.attributes['href'] ?? '';

    // Try to extract count from URL if available (usually not present in post view)
    final countMatch = RegExp(r'count=(\d+)').firstMatch(href);
    final count = countMatch != null
        ? int.tryParse(countMatch.group(1) ?? '')
        : null;

    return TagDto(
      id: null, // Not available in HTML
      name: name,
      count: count,
      type: type,
      ambiguous: null, // Not available
    );
  }).toList();
}

PostV2Dto? parseRbPostHtml(
  Response response,
  Map<String, dynamic> context,
) {
  final data = response.data;
  if (data is! String) return null;
  final html = data;
  final baseUrl = switch (context['baseUrl']) {
    final String value => value.trim(),
    _ => '',
  };
  final document = parse(html);

  final postId = _extractPostId(document);
  if (postId == null) return null;

  final videoSource = document.querySelector('#gelcomVideoPlayer source');
  final displayedUrl = _resolveRbMediaUrl(
    videoSource != null
        ? videoSource.attributes['src']
        : document.querySelector('#image')?.attributes['src'],
    baseUrl,
  );
  if (displayedUrl == null) return null;
  final imageMetadata = videoSource == null
      ? parseRbImageMetadata(
          document,
          displayedUrl: displayedUrl,
          resolveUrl: (value) => _resolveRbMediaUrl(value, baseUrl),
        )
      : null;
  final fileUrl = videoSource != null
      ? displayedUrl
      : imageMetadata?.originalUrl ?? '';

  final fileUri = Uri.tryParse(fileUrl.isEmpty ? displayedUrl : fileUrl);
  final filePath = fileUri?.path ?? '';

  // Extract hash and directory
  final hashMatch = RegExp(r'/([a-f0-9]{32})\.').firstMatch(filePath);
  final hash = hashMatch?.group(1);

  final directoryMatch = RegExp(
    r'/images/([a-f0-9]{2})/([a-f0-9]{2})/',
  ).firstMatch(filePath);
  final directory = directoryMatch != null
      ? '${directoryMatch.group(1)}/${directoryMatch.group(2)}'
      : null;

  // Extract filename for image field
  final image = fileUri == null ? null : tryPathSegments(fileUri)?.lastOrNull;

  // Extract other data
  final scoreElement = document.querySelector('#psc$postId');
  final score = int.tryParse(scoreElement?.text ?? '');

  final sourceInput = document.querySelector('input[name="source"]');
  final source = sourceInput?.attributes['value'] ?? '';

  // Extract owner/uploader information
  final owner = _extractOwner(document);

  // Extract change/upload timestamp
  final postedDay = _extractPostedDay(document);

  final tags = _extractTags(document);

  // Build preview URL
  final previewUrl = hash != null && directory != null
      ? _resolveRbMediaUrl(
              '/thumbnails/$directory/thumbnail_$hash.jpg',
              baseUrl,
            ) ??
            ''
      : '';

  return PostV2Dto(
    id: postId,
    fileUrl: fileUrl,
    sampleUrl: displayedUrl,
    previewUrl: previewUrl,
    width: imageMetadata?.width,
    height: imageMetadata?.height,
    fileSize: imageMetadata?.fileSize,
    directory: directory,
    hash: hash,
    image: image,
    tags: tags,
    score: score,
    source: source,
    owner: owner,
    // This label establishes a calendar upload day, not an exact timestamp.
    createdAt: postedDay?.toIso8601String(),
    change: postedDay == null ? null : postedDay.millisecondsSinceEpoch ~/ 1000,
  );
}

int? _extractPostId(Document document) {
  // Try multiple methods to extract post ID
  final hiddenInput = document.querySelector('input[name="id"]');
  if (hiddenInput != null) {
    return int.tryParse(hiddenInput.attributes['value'] ?? '');
  }

  // Fallback: extract from script or other elements
  final scriptText = document.querySelector('script')?.text ?? '';
  final match = RegExp(r"post_vote\('(\d+)'").firstMatch(scriptText);
  return match != null ? int.tryParse(match.group(1) ?? '') : null;
}

String _extractTags(Document document) {
  // Get tags from textarea if available (more complete)
  final tagsTextarea = document.querySelector('textarea[name="tags"]');
  if (tagsTextarea != null && tagsTextarea.text.isNotEmpty) {
    return tagsTextarea.text.trim();
  }

  // Fallback to extracting from links
  final tagElements = document.querySelectorAll(
    'a[class*="tag-"], a.metadata, a.copyright, a.model',
  );
  final tags = tagElements
      .map((e) => e.text.trim().replaceAll(' ', '_'))
      .where((tag) => tag.isNotEmpty)
      .toSet() // Remove duplicates
      .join(' ');

  return tags;
}

String? _extractOwner(Document document) {
  // Look for uploader in the post info section
  final uploaderLink = document.querySelector(
    '#tagLink a[href*="profile&id="]',
  );
  return uploaderLink?.text.trim();
}

DateTime? _extractPostedDay(Document document) {
  final text = document.querySelector('#tagLink')?.text ?? '';
  final match = RegExp(
    r'Posted at\s+([A-Za-z]{3}),?\s+(\d{1,2})\s+(\d{4})\s+by\b',
    caseSensitive: false,
  ).firstMatch(text);
  if (match == null) return null;
  final monthText = match.group(1)!;
  final month = _monthNameToNumber(
    monthText[0].toUpperCase() + monthText.substring(1).toLowerCase(),
  );
  final day = int.tryParse(match.group(2)!);
  final year = int.tryParse(match.group(3)!);
  if (month == null || day == null || year == null) return null;
  final date = DateTime.utc(year, month, day);
  return date.year == year && date.month == month && date.day == day
      ? date
      : null;
}

const _months = {
  'Jan': 1,
  'Feb': 2,
  'Mar': 3,
  'Apr': 4,
  'May': 5,
  'Jun': 6,
  'Jul': 7,
  'Aug': 8,
  'Sep': 9,
  'Oct': 10,
  'Nov': 11,
  'Dec': 12,
};

int? _monthNameToNumber(String monthName) {
  return _months[monthName];
}

GelbooruV2Posts parseRbPostsHtml(
  Response response,
  Map<String, dynamic> context,
) {
  final responseData = response.data;
  if (responseData is! String) return const GelbooruV2Posts.empty();
  final html = responseData;
  final baseUrl = switch (context['baseUrl']) {
    final String value => value.trim(),
    _ => '',
  };
  final document = parse(html);
  final data = document.getElementsByClassName('thumb');

  final posts = data
      .map((element) {
        final linkElement = element.querySelector('a[id]');
        final imageElement = linkElement?.querySelector('img');
        if (linkElement == null || imageElement == null) return null;

        final idMatch = RegExp(r'^p(\d+)$').firstMatch(
          linkElement.attributes['id'] ?? '',
        );
        final id = int.tryParse(idMatch?.group(1) ?? '');
        final thumbUrl = _resolveRbMediaUrl(
          imageElement.attributes['src'],
          baseUrl,
        );
        if (id == null || thumbUrl == null) return null;

        final posterUrl = thumbUrl
            .replaceFirst('thumbs', 'img')
            .replaceFirst('thumbnails', 'images')
            .replaceFirst('thumbnail_', '');

        final tags = imageElement.attributes['title'];
        // Comma-separated titles can contain display tags with spaces. Do not
        // mistake a phrase such as "video with sound" for the exact video tag.
        final previewTags = tags == null
            ? const <String>[]
            : tags.contains(',')
            ? tags.split(',')
            : tags.split(RegExp(r'\s+'));
        // Realbooru marks video thumbnails with a blue border, including posts
        // whose title does not contain the optional video tag.
        final isVideoPreview =
            _hasRbVideoBorder(imageElement) ||
            previewTags.any((tag) => tag.trim().toLowerCase() == 'video');
        // GIFs retain their original extension even though the listing serves
        // a static JPEG thumbnail. A video marker wins on posts tagged both.
        final isGif =
            !isVideoPreview &&
            previewTags.any((tag) => tag.trim().toLowerCase() == 'gif');
        final posterUri = Uri.parse(posterUrl);
        final gifUrl = isGif
            ? posterUri
                  .replace(
                    path: posterUri.path.replaceFirst(
                      RegExp(r'\.[^/.]+$'),
                      '.gif',
                    ),
                  )
                  .toString()
            : null;
        final md5 = RegExp(
          r'thumbnail_([a-f0-9]{32})\.',
        ).firstMatch(Uri.parse(thumbUrl).path)?.group(1);

        // Parse tags for score and rating
        final tagList = tags?.split(' ') ?? <String>[];
        int? score;
        String? rating;

        for (final tag in tagList) {
          if (tag.startsWith('score:')) {
            score = int.tryParse(tag.replaceAll('score:', ''));
          } else if (tag.startsWith('rating:')) {
            rating = tag.replaceAll('rating:', '');
          }
        }

        final cleanTags = tagList
            .where((e) => e.isNotEmpty)
            .where((e) => !e.startsWith('rating:'))
            .where((e) => !e.startsWith('score:'))
            .join(' ');

        return PostV2Dto(
          id: id,
          fileUrl: isVideoPreview ? posterUrl : gifUrl ?? thumbUrl,
          sampleUrl: isVideoPreview ? posterUrl : thumbUrl,
          previewUrl: thumbUrl,
          tags: cleanTags,
          hash: md5,
          rating: rating,
          score: score,
          isVideoPreview: isVideoPreview,
        );
      })
      .nonNulls
      .toList();

  final lastPagePidStr = _parseLastPagePid(document);
  final lastPageOffset = lastPagePidStr != null
      ? int.tryParse(lastPagePidStr)
      : null;

  final estimatedCount = lastPageOffset != null
      ? estimateTotalPagesFromOffset(
          lastPageOffset: lastPageOffset,
          fixedLimit: 42,
        )
      : null;

  return GelbooruV2Posts(
    posts: posts,
    count: estimatedCount ?? posts.length,
  );
}

bool _hasRbVideoBorder(Element image) {
  String? border;
  for (final declaration in (image.attributes['style'] ?? '').split(';')) {
    final colon = declaration.indexOf(':');
    if (colon < 0) continue;
    if (declaration.substring(0, colon).trim().toLowerCase() == 'border') {
      border = declaration.substring(colon + 1).trim().toLowerCase();
    }
  }
  if (border == null) return false;

  final parts = border
      .replaceAll(RegExp(r'rgb\(\s*0\s*,\s*0\s*,\s*255\s*\)'), '#0000ff')
      .replaceAll(RegExp(r'\s*!important\s*$'), '')
      .split(RegExp(r'\s+'));
  return parts.contains('solid') &&
      parts.any(const {'#0000ff', '#00f', 'blue'}.contains) &&
      !parts.any(RegExp(r'^0(?:\.0+)?(?:[a-z%]+)?$').hasMatch);
}

String? _resolveRbMediaUrl(String? value, String baseUrl) {
  final raw = value?.trim();
  if (raw == null || raw.isEmpty) return null;

  final uri = Uri.tryParse(raw);
  if (uri == null) return null;

  final resolved = switch (uri) {
    Uri(scheme: 'http' || 'https', host: final host) when host.isNotEmpty =>
      uri,
    Uri(scheme: '') => switch (Uri.tryParse(baseUrl)) {
      final Uri base
          when (base.scheme == 'http' || base.scheme == 'https') &&
              base.host.isNotEmpty =>
        base.resolveUri(uri),
      _ => null,
    },
    _ => null,
  };

  if (resolved == null) return null;
  final base = Uri.tryParse(baseUrl);
  // Current detail HTML adds a slash to the source's rooted media paths.
  // Match listing/cache keys; do not rewrite an external host's URL semantics.
  if (base != null &&
      (base.scheme == 'http' || base.scheme == 'https') &&
      base.host.isNotEmpty &&
      resolved.origin == base.origin &&
      (resolved.path.startsWith('//images/') ||
          resolved.path.startsWith('//thumbnails/'))) {
    return resolved
        .replace(path: resolved.path.replaceFirst(RegExp('^/+'), '/'))
        .toString();
  }
  return resolved.toString();
}

String? _parseLastPagePid(Document document) {
  final lastPageLink = document.querySelector('a[alt="last page"]');

  if (lastPageLink != null) {
    final href = lastPageLink.attributes['href'];
    if (href != null) {
      final pidRegex = RegExp(r'pid=(\d+)');
      final match = pidRegex.firstMatch(href);
      return match?.group(1);
    }
  }

  return null;
}
