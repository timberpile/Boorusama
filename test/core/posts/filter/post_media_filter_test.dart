import 'package:boorusama/core/boorus/booru/types.dart';
import 'package:boorusama/core/posts/filter/src/types/post_media_filter.dart';
import 'package:boorusama/core/posts/post/types.dart';
import 'package:boorusama/core/posts/rating/types.dart';
import 'package:boorusama/core/posts/sources/types.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const filter = PostMediaFilter(minimumSeconds: 2, maximumSeconds: 10);

  test('static originals fail, independently of tags and renditions', () {
    expect(
      filter.matches(
        _post(original: 'jpg', tags: const {'video', 'animated_gif'}),
      ),
      isFalse,
    );
    expect(filter.matches(_post()), isTrue);
    expect(filter.matches(_post(original: 'png')), isTrue);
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
      isTrue,
      reason: 'older snapshots have no source animation flag',
    );
    expect(
      PostDetailFacts.fromJson(still.detailFacts.toJson()).originalAnimated,
      isFalse,
    );
    expect(
      PostDetailFacts.fromJson(const {'originalFormat': 'png'}).originalAnimated,
      isNull,
    );
  });

  test('GIF and Ugoira use known timing and preserve unknown timing', () {
    for (final format in ['gif', 'zip']) {
      expect(filter.matches(_post(original: format, duration: 1)), isFalse);
      expect(filter.matches(_post(original: format, duration: 3)), isTrue);
      expect(filter.matches(_post(original: format)), isTrue);
    }
    for (final duration in [0.0, -1.0, double.nan, double.infinity]) {
      expect(
        filter.matches(_post(original: 'mp4', duration: duration)),
        isTrue,
      );
    }
    expect(
      filter.matches(_post(engine: BooruType.unknown, duration: 30)),
      isTrue,
    );
  });
}

Post _post({
  BooruType engine = BooruType.danbooru,
  String? original,
  double duration = kNoduration,
  bool? animated,
  Set<String> tags = const {},
}) => Post(
  origin: PostOrigin.forBooruType(engine),
  booruData: const EmptyPostData(typeKey: 'fixture'),
  core: PostCoreData(
    id: 1,
    tags: tags,
    thumbnailImageUrl: 'https://example.test/preview.jpg',
    sampleImageUrl: 'https://example.test/sample.jpg',
    originalImageUrl: '',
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
