import 'package:boorusama/core/boorus/booru/types.dart';
import 'package:boorusama/core/posts/filter/src/types/post_media_filter.dart';
import 'package:boorusama/core/search/options/media_format_catalog.dart';
import 'package:boorusama/core/posts/post/types.dart';
import 'package:boorusama/core/posts/rating/types.dart';
import 'package:boorusama/core/posts/sources/types.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const filter = PostMediaFilter(minimumSeconds: 2, maximumSeconds: 10);

  test('still images and unknown originals have no matching duration', () {
    expect(
      filter.matches(
        _post(original: 'jpg', tags: const {'video', 'animated_gif'}),
      ),
      isFalse,
    );
    for (final duration in [
      filter,
      const PostMediaFilter(minimumSeconds: 2),
      const PostMediaFilter(maximumSeconds: 10),
    ]) {
      expect(duration.matches(_post()), isFalse);
      expect(duration.matches(_post(original: 'png')), isFalse);
    }
  });

  test('original duration uses inclusive bounds and verified source units', () {
    expect(filter.matches(_post(original: 'webm', duration: 1.99)), isFalse);
    expect(filter.matches(_post(original: 'webm', duration: 2)), isTrue);
    expect(filter.matches(_post(original: 'mp4', duration: 10)), isTrue);
    expect(filter.matches(_post(original: 'mp4', duration: 10.01)), isFalse);
    expect(
      filter.matches(
        _post(engine: BooruType.hydrus, original: 'webm', duration: 2500),
      ),
      isTrue,
    );
  });

  test('Philomena static response duration is not playback evidence', () {
    const maximum = PostMediaFilter(maximumSeconds: 2);
    final still = _post(
      engine: BooruType.philomena,
      original: 'png',
      duration: 0.04,
      animated: false,
    );
    expect(maximum.matches(still), isFalse);
    expect(
      filter.matches(
        _post(
          engine: BooruType.philomena,
          original: 'png',
          duration: 0.04,
        ),
      ),
      isFalse,
      reason: 'an older snapshot without an animation flag proves no timing',
    );
    expect(
      PostDetailFacts.fromJson(still.detailFacts.toJson()).originalAnimated,
      isFalse,
    );
    expect(
      PostDetailFacts.fromJson(const {'originalFormat': 'png'})
          .originalAnimated,
      isNull,
    );
  });

  test('duration requires a finite positive value with verified units', () {
    for (final format in ['gif', 'zip']) {
      expect(filter.matches(_post(original: format, duration: 1)), isFalse);
      expect(filter.matches(_post(original: format, duration: 3)), isTrue);
      expect(filter.matches(_post(original: format)), isFalse);
    }
    for (final duration in [0.0, -1.0, double.nan, double.infinity]) {
      expect(
        filter.matches(_post(original: 'mp4', duration: duration)),
        isFalse,
      );
    }
    expect(
      filter.matches(_post(engine: BooruType.unknown, duration: 30)),
      isFalse,
    );
  });
  test('format OR requires positive original evidence', () {
    const formats = PostMediaFilter(
      formats: {OriginalMediaFormat.jpg, OriginalMediaFormat.png},
    );
    expect(formats.matches(_post(original: '.JPEG')), isTrue);
    expect(formats.matches(_post(original: 'png')), isTrue);
    expect(
      formats.matches(_post(original: 'webm', tags: const {'jpg'})),
      isFalse,
    );
    expect(formats.matches(_post()), isFalse);
    expect(
      const PostMediaFilter(formats: {OriginalMediaFormat.mp4}).matches(
        _post(original: 'jpg', data: const _AnimationCoverData()),
      ),
      isFalse,
      reason: 'a still cover does not establish the animation format',
    );
  });

  test('duration and format must both match when combined', () {
    const filter = PostMediaFilter(
      minimumSeconds: 2,
      maximumSeconds: 5,
      formats: {OriginalMediaFormat.webm, OriginalMediaFormat.mp4},
    );
    expect(filter.matches(_post(original: 'webm', duration: 3)), isTrue);
    expect(filter.matches(_post(original: 'webm', duration: 6)), isFalse);
    expect(filter.matches(_post(original: 'gif', duration: 3)), isFalse);
    expect(filter.matches(_post(original: 'mp4')), isFalse);
    expect(filter.matches(_post(duration: 1)), isFalse);
  });

  test('media types use source evidence independent of tags and previews', () {
    const images = PostMediaFilter(mediaType: MediaType.image);
    const videos = PostMediaFilter(mediaType: MediaType.video);
    const gifs = PostMediaFilter(mediaType: MediaType.gif);
    expect(images.matches(_post(original: 'png')), isTrue);
    expect(images.matches(_post(original: 'gif')), isFalse);
    expect(videos.matches(_post(original: 'mp4')), isTrue);
    expect(gifs.matches(_post(original: 'gif')), isTrue);
    expect(
      gifs.matches(_post(original: 'jpg', tags: {'animated_gif'})),
      isFalse,
    );
    expect(videos.matches(_post(engine: BooruType.rule34video)), isTrue);
    expect(images.matches(_post(engine: BooruType.rule34video)), isFalse);
    expect(videos.matches(_post()), isFalse);
    expect(
      videos.matches(_post(original: 'jpg', data: const _AnimationCoverData())),
      isFalse,
    );

    const shortWebm = PostMediaFilter(
      mediaType: MediaType.video,
      formats: {OriginalMediaFormat.webm},
      maximumSeconds: 10,
    );
    expect(shortWebm.matches(_post(original: 'webm', duration: 7)), isTrue);
    expect(shortWebm.matches(_post(original: 'webm', duration: 11)), isFalse);
    expect(shortWebm.matches(_post(original: 'mp4', duration: 7)), isFalse);
  });

  test('legacy original URLs are evidence and preview URLs are not', () {
    const png = PostMediaFilter(formats: {OriginalMediaFormat.png});
    final legacy = _post(
      originalUrl: 'https://example.test/original.PNG?revision=1',
      data: const LegacyPostData(typeKey: 'legacy_danbooru', custom: {}),
    );
    expect(png.matches(legacy), isTrue);
    expect(
      png.matches(_post(originalUrl: 'https://example.test/original.png')),
      isFalse,
    );
    expect(
      const PostMediaFilter(formats: {OriginalMediaFormat.jpg}).matches(
        _post(
          originalUrl: 'https://example.test/preview.jpg?size=original',
          data: const LegacyPostData(typeKey: 'legacy_danbooru', custom: {}),
        ),
      ),
      isFalse,
    );
  });

  test('Pixiv Ugoira matches GIFs by category only', () {
    final post = _post(
      engine: BooruType.pixiv,
      original: 'jpg',
      data: const _AnimationCoverData(),
    );
    expect(
      const PostMediaFilter(mediaType: MediaType.gif).matches(post),
      isTrue,
    );
    expect(
      const PostMediaFilter(mediaType: MediaType.video).matches(post),
      isFalse,
    );
    expect(
      const PostMediaFilter(mediaType: MediaType.image).matches(post),
      isFalse,
    );
    for (final format in OriginalMediaFormat.values) {
      expect(PostMediaFilter(formats: {format}).matches(post), isFalse);
    }
    expect(
      const PostMediaFilter(mediaType: MediaType.video)
          .matches(_post(original: 'gif')),
      isFalse,
    );
  });

  test('source format menus expose the offered originals', () {
    expect(mediaFormatsFor(BooruType.pixiv), {
      OriginalMediaFormat.jpg,
      OriginalMediaFormat.png,
      OriginalMediaFormat.gif,
    });
    final danbooru = mediaFormatsFor(BooruType.danbooru);
    expect(danbooru, contains(OriginalMediaFormat.swf));
    expect(
      danbooru,
      isNot(
        contains(
          anyOf(
            OriginalMediaFormat.mov,
            OriginalMediaFormat.mkv,
            OriginalMediaFormat.avi,
          ),
        ),
      ),
    );
    expect(
      mediaFormatsFor(BooruType.localMedia),
      isNot(contains(OriginalMediaFormat.avif)),
    );
  });
}

Post _post({
  BooruType engine = BooruType.danbooru,
  String? original,
  String originalUrl = '',
  double duration = kNoduration,
  bool? animated,
  BooruPostData data = const EmptyPostData(typeKey: 'fixture'),
  Set<String> tags = const {},
}) => Post(
  origin: PostOrigin.forBooruType(engine),
  booruData: data,
  core: PostCoreData(
    id: 1,
    tags: tags,
    thumbnailImageUrl: 'https://example.test/preview.jpg',
    sampleImageUrl: 'https://example.test/sample.jpg',
    originalImageUrl: originalUrl,
    videoUrl: '',
    videoThumbnailUrl: '',
    width: 100,
    height: 100,
    format: 'jpg',
    md5: '',
    fileSize: 0,
    duration: duration,
    rating: Rating.general,
    hasComment: false,
    isTranslated: false,
    hasParentOrChildren: false,
    source: const NoSource(),
    score: 0,
    detailFacts: PostDetailFacts(
      originalFormat: original,
      originalAnimated: animated,
    ),
  ),
);

class _AnimationCoverData implements BooruPostData, GifPreviewPostData {
  const _AnimationCoverData();

  @override
  String get typeKey => 'animation_fixture';
  @override
  int get schemaVersion => 1;
  @override
  bool get isGifPreview => true;
}
