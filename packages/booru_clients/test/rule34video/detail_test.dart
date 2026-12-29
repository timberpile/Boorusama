import 'dart:io';
import 'dart:typed_data';

import 'package:booru_clients/rule34video.dart';
import 'package:booru_clients/src/rule34video/parsers.dart';
import 'package:dio/dio.dart';
import 'package:test/test.dart';

void main() {
  final fixture = File('test/rule34video/fixtures/detail-enhanced.html');

  test('identity images belong only to their typed, verified anchors', () async {
    final base = await fixture.readAsString();
    String image(String path) =>
        '<div class="wrap_image"><img src="$path"></div>';
    const avatar = '/contents/avatars/a.png';
    const model = '/contents/models/m.jpg';
    const category = '/contents/categories/c.jpg';
    const decoy = '/contents/avatars/nav.png';
    final unrelated = '<a href="/members/17/">${image(decoy)}Other</a>';
    String artist(String child) =>
        '<span data-item-type="model" data-video-id="42" data-item-id="17"><a href="/models/studio/">${child}Studio</a></span>';
    final markup =
        base
            .replaceFirst(
              '<div id="tab_video_info"',
              '$unrelated<div id="tab_video_info"',
            )
            .replaceFirst(
              '/members/58/">Fixture author',
              '/members/17/">${image(avatar)}Studio',
            )
            .replaceFirst(
              '/categories/studio/">Studio',
              '/categories/studio/">${image(category)}Studio',
            )
            .replaceFirst(
              'data-cap-noun="artists">',
              'data-cap-noun="artists">${image(model)}${artist(image(model))}',
            ) +
        unrelated;
    final detail = parseRule34VideoDetail(markup, 42);
    expect(detail.metadata.uploaderId, 17);
    expect(detail.metadata.uploaderAvatar?.path, avatar);
    expect(detail.groupedTags.map((tag) => tag.image?.path), [
      null,
      category,
      model,
      null,
      null,
    ]);
    for (final token in ['%C3%A9', '%E2%82', '%FF']) {
      final result = parseRule34VideoDetail(
        markup.replaceAllMapped(
          RegExp(r'/contents/(avatars|models|categories)/[amc]\.'),
          (match) => '/contents/${match[1]}/icon$token.',
        ),
        42,
      );
      expect(result.metadata.uploaderId, 17);
      expect(result.groupedTags[2].name, 'Studio');
      expect(result.playback.single.height, 360);
      expect([
        result.metadata.uploaderAvatar,
        result.groupedTags[1].image,
        result.groupedTags[2].image,
      ], everyElement(token == '%C3%A9' ? isNotNull : isNull));
    }
    for (final invalid in [
      '',
      image(category),
      image('https://invalid.example$model'),
      image('$model?query=1'),
      image('/contents/models/m.html'),
      image('/contents/models/m%2fx.jpg'),
      '<img src="$model">',
      '<span>${image(model)}</span>',
      image(model) + image(model),
    ]) {
      final broken = parseRule34VideoDetail(
        markup.replaceFirst(artist(image(model)), artist(invalid)),
        42,
      );
      final tag = broken.groupedTags[2];
      expect(tag.image, isNull);
      expect(tag.name, 'Studio');
      expect(tag.id, 17);
    }
    final nested = parseRule34VideoDetail(
      markup.replaceFirst(
        artist(image(model)),
        artist(
          image(model),
        ).replaceFirst('<a ', '<div><a ').replaceFirst('</a>', '</a></div>'),
      ),
      42,
    );
    expect(nested.groupedTags[2].image, isNull);
    final duplicate = parseRule34VideoDetail(
      markup.replaceFirst(
        artist(image(model)),
        artist(image(model)) + artist(image('/contents/models/other.png')),
      ),
      42,
    );
    expect(duplicate.groupedTags[2].image, isNull);
    for (final invalid in ['', image(model), image(decoy) + image(avatar)]) {
      final broken = parseRule34VideoDetail(
        markup.replaceFirst(image(avatar), invalid),
        42,
      );
      expect(broken.metadata.uploaderAvatar, isNull);
      expect(broken.metadata.uploaderId, 17);
    }
  });

  test(
    'detail reads verified groups, optional metadata and embedded blocks',
    () async {
      final detail = parseRule34VideoDetail(await fixture.readAsString(), 42);
      expect(detail.groupedTags.map((tag) => (tag.kind, tag.id, tag.name)), [
        (Rule34VideoTermKind.character, 17, 'Alex'),
        (Rule34VideoTermKind.category, 17, 'Studio'),
        (Rule34VideoTermKind.artist, 19, 'Example artist'),
        (Rule34VideoTermKind.tag, 23, 'Grass'),
      ]);
      expect(detail.metadata.description, 'A fixture description.');
      expect(detail.metadata.uploader, 'Fixture author');
      expect(detail.metadata.uploadedAt, DateTime(2026, 6, 23));
      expect(detail.metadata.views, 530);
      expect(detail.metadata.likeRatio, 96);
      expect(detail.metadata.aspectRatio, closeTo(2 / 3, 0.001));
      expect(detail.playback.single.height, 360);
      expect(detail.comments!.items.single.id, 300);
      expect(detail.comments!.items.single.authorId, 58);
      expect(detail.comments!.items.single.relativeDate, '2 days ago');
      expect(detail.comments!.next!.queryParameters['from_comments'], '02');
      expect(detail.related!.previewLimit, 8);
      expect(detail.related!.items.map((item) => item.id), [44, 43]);
      expect(detail.related!.items.map((item) => item.title), [
        'First',
        'Second',
      ]);
      expect(detail.related!.items.map((item) => item.durationSeconds), [
        154,
        null,
      ]);
      expect(detail.related!.next!.queryParameters['video_id'], '42');
    },
  );

  test('missing or broken optional fields leave playback usable', () async {
    final markup = await fixture.readAsString();
    final detail = parseRule34VideoDetail(
      markup
          .replaceFirst('"width": 480', '"width": "bad"')
          .replaceFirst(
            '"userInteractionCount": "530"',
            '"userInteractionCount": "bad"',
          )
          .replaceFirst('96%', '?')
          .replaceFirst(
            'id="video_comments_video_comments_items"',
            'id="unrecognized"',
          ),
      42,
    );
    expect(detail.metadata.aspectRatio, isNull);
    expect(detail.metadata.views, isNull);
    expect(detail.metadata.likeRatio, isNull);
    expect(detail.comments, isNull);
    expect(detail.defaultPlayback!.height, 360);
  });

  test('About preserves HTML and literal line breaks as plain text', () async {
    final markup = (await fixture.readAsString()).replaceFirst(
      '<em>A fixture description.</em>',
      '''
      <p>First &amp; <em>second</em><br>
        Next line<br><br>After the blank line.</p>
      <p>Another paragraph.
      A literal line break. <style>unused</style></p>
      ''',
    );
    final detail = parseRule34VideoDetail(markup, 42);
    expect(
      detail.metadata.description,
      'First & second\nNext line\n\nAfter the blank line.\n\n'
      'Another paragraph.\nA literal line break.',
    );
  });

  test('About preserves newlines in the structured text fallback', () async {
    final markup = (await fixture.readAsString())
        .replaceFirst('<em>A fixture description.</em>', ' <br> ')
        .replaceFirst(
          'A synthetic practice clip.',
          r'First line\r\n\nSecond line & < 10.',
        );
    expect(
      parseRule34VideoDetail(markup, 42).metadata.description,
      'First line\n\nSecond line & < 10.',
    );
  });

  test('related continuation preserves visible card metadata', () async {
    final detail = parseRule34VideoDetail(await fixture.readAsString(), 42);
    final related = parseRule34VideoRelatedContinuation(
      '''
      <div id="${rule34VideoRelatedBlock}_items">
        <div data-video-card-id="45">
          <a class="th" href="/video/45/continued/" title="Continued video">
            <span class="time">3:42</span>
          </a>
        </div>
      </div>
      ''',
      detail.related!.next!,
      42,
    );
    expect(related.items.single.title, 'Continued video');
    expect(related.items.single.durationSeconds, 222);
  });

  test(
    'a detail continuation is bound to the originating video and block',
    () async {
      final detail = parseRule34VideoDetail(await fixture.readAsString(), 42);
      final adapter = _Adapter();
      final dio = Dio()..httpClientAdapter = adapter;
      addTearDown(dio.close);
      final client = Rule34VideoClient(dio);
      final url = detail.comments!.next!;
      await expectLater(
        client.continueComments(43, url),
        throwsFormatException,
      );
      await expectLater(client.continueRelated(42, url), throwsFormatException);
      await expectLater(
        client.continueComments(42, url.replace(host: 'example.test')),
        throwsFormatException,
      );
      await expectLater(
        client.continueComments(42, url.replace(query: '${url.query}&q=x')),
        throwsFormatException,
      );
      expect(adapter.requests, isEmpty);

      final comments = await client.continueComments(42, url);
      expect(comments.items.single.id, 301);
      expect(comments.next, isNull);
      expect(adapter.requests, [url]);
    },
  );
}

class _Adapter implements HttpClientAdapter {
  final requests = <Uri>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions request,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(request.uri);
    return ResponseBody.fromString(
      '''
<div id="video_comments_video_comments_items">
  <div data-comment-id="301"><div class="coment-text">Second page.</div></div>
</div>
''',
      200,
      headers: {
        Headers.contentTypeHeader: ['text/html'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
