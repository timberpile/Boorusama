import 'package:booru_clients/pixiv.dart';
import 'package:boorusama/boorus/pixiv/posts/types.dart';
import 'package:boorusama/boorus/pixiv/works/work_mapper.dart';
import 'package:boorusama/core/content/types.dart';
import 'package:boorusama/core/posts/filter/src/types/post_media_filter.dart';
import 'package:flutter_test/flutter_test.dart';

import 'work_test_fixtures.dart';

void main() {
  test(
    'omitted tag observations preserve cached tags while explicit empty clears',
    () {
      final access = workAccess();
      final previous = pixivWorkDetails(work(), access);
      for (final dto in [
        work(omitTags: true),
        work(tags: null),
        work(tags: 'invalid'),
        work(
          tags: const [
            null,
            {'name': ''},
          ],
        ),
      ]) {
        expect(pixivWorkSummary(dto, access).previewTags, isNull);
        final incoming = pixivWorkDetails(dto, access);
        expect(incoming.tags, isNull);
        expect(incoming.mergeWithPrevious(previous).tags, previous.tags);
      }
      final empty = pixivWorkDetails(work(tags: const []), access);
      expect(empty.tags!.coverage, MetadataCoverage.complete);
      expect(empty.mergeWithPrevious(previous).tags!.values, isEmpty);
    },
  );

  test('malformed tag entries retain valid facts without claiming complete coverage', () {
    final dto = work(
      tags: [
        {'name': 'known'},
        null,
        {'name': 42},
        {'translated_name': 'missing native name'},
      ],
    );
    final tags = pixivWorkDetails(dto, workAccess()).tags!;
    expect(tags.coverage, MetadataCoverage.partial);
    expect(tags.values.map((tag) => tag.name), ['known']);
  });

  test(
    'native listings retain one entry per Work and genuine animation Posts',
    () {
      final access = workAccess();
      final result = PixivIllustListResult(
        illusts: [
          work(),
          work(id: 121),
          work(id: 122, type: 'ugoira', pageCount: 1),
        ],
        hasMore: true,
      );
      final entries = pixivWorkListingEntries(result, access: access);
      expect(entries.map((entry) => entry.reference.sourceKey), [
        'work:120',
        'work:121',
        'work-page:122:0',
      ]);
      expect(entries.take(2).whereType<GroupContentEntry>(), hasLength(2));
      final animation = entries.last as PostContentEntry;
      expect(animation.post.isUgoira, isTrue);
      expect(animation.post.origin.profileIdHint, access.key.profileId);
      expect((entries.first as GroupContentEntry).summary.memberCount, 3);
      expect(result.hasMore, isTrue);
    },
  );

  test('Work format facts include known originals from partial manifests', () {
    final entries = pixivWorkListingEntries(
      PixivIllustListResult(
        illusts: [
          work(
            pageCount: 2,
            pages: [
              page(120, 0),
              page(120, 1, original: 'https://i.pximg.net/original/120_p1.png'),
            ],
          ),
          work(id: 121, pageCount: 2, pages: [page(121, 0)]),
        ],
      ),
      access: workAccess(),
    ).cast<GroupContentEntry>();
    expect(
      entries.first.loadedOriginalFormats,
      {OriginalMediaFormat.jpg, OriginalMediaFormat.png},
    );
    expect(entries.last.loadedOriginalFormats, {OriginalMediaFormat.jpg});
  });

  test('extra Pixiv page slots cannot conceal a missing original', () {
    final entries = pixivWorkListingEntries(
      PixivIllustListResult(
        illusts: [
          work(
            pageCount: 2,
            pages: [
              page(120, 0),
              null,
              page(120, 2, original: 'https://i.pximg.net/original/120_p2.png'),
            ],
          ),
        ],
      ),
      access: workAccess(),
    );
    expect((entries.single as GroupContentEntry).loadedOriginalFormats, {
      OriginalMediaFormat.jpg,
    });
  });

  test('list Summary needs no original media and preserves unknown count', () {
    final access = workAccess();
    final dto = work(pageCount: null, pages: const []);
    final summary = pixivWorkSummary(dto, access);
    expect(summary.reference.sourceKey, 'work:120');
    expect(summary.memberCount, isNull);
    expect(summary.cover!.thumbnail.toString(), contains('/thumb/120_p0.jpg'));
    expect(summary.cover!.sample.toString(), contains('/large/120_p0.jpg'));
    expect(summary.cover!.representedPost, pixivPageReference(access, 120, 0));
    expect(summary.cover!.width, 1200);
    expect(summary.cover!.height, 1800);
  });

  test(
    'unavailable page does not change later Page key, filename index or media',
    () {
      final access = workAccess();
      final dto = work(pages: [page(120, 0), null, page(120, 2)]);
      final posts = pixivWorkPagePosts(dto, access);
      expect(posts.map((post) => post.pageIndex), [0, 2]);
      expect(posts.map((post) => post.id), [120000, 120002]);
      expect(posts.last.originalImageUrl, endsWith('/120_p2.jpg'));
      expect(posts.last.sampleImageUrl, contains('/large/120_p2.jpg'));
      expect(posts.last.pixivData!.stableBookmarkPostKey, 'work-page:120:2');
      expect(posts.last.detailFacts.description, isNull);
      expect(
        pixivWorkDetails(dto, access).description!.text,
        '<p>Work caption</p>',
      );
    },
  );

  test('hidden, muted and Ugoira envelopes cannot become Work Groups', () {
    final access = workAccess();
    for (final dto in [
      work(visible: false),
      work(muted: true),
      work(type: 'ugoira', pageCount: 1),
    ]) {
      expect(() => pixivWorkSummary(dto, access), throwsFormatException);
    }
    final entries = pixivWorkListingEntries(
      PixivIllustListResult(
        illusts: [
          work(visible: false),
          work(muted: true),
          work(id: 121),
        ],
      ),
      access: access,
    );
    expect(entries.map((entry) => entry.reference.sourceKey), ['work:121']);
  });
}
