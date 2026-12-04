import 'package:boorusama/boorus/philomena/posts/search_request.dart';
import 'package:boorusama/core/boorus/booru/types.dart';
import 'package:boorusama/core/configs/config/types.dart';
import 'package:boorusama/core/posts/filter/src/types/post_media_filter.dart';
import 'package:boorusama/core/search/options/media_filter_query.dart';
import 'package:boorusama/core/search/selected_tags/types.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final danbooru = _config(BooruType.danbooru, 'https://danbooru.donmai.us');
  const range = PostMediaFilter(minimumSeconds: 2.5, maximumSeconds: 15);

  test(
    'native duration and format keep the media type as a local condition',
    () {
      final plan = resolveMediaFilter(
        danbooru,
        const PostMediaFilter(
          minimumSeconds: 2,
          formats: {OriginalMediaFormat.gif},
          mediaType: MediaType.gif,
        ),
        '',
      );
      expect(plan.nativeTerms, ['duration:>=2', 'filetype:gif']);
      expect(plan.localFilter, const PostMediaFilter(mediaType: MediaType.gif));
    },
  );

  test('native bounds produce only the requested duration predicate', () {
    expect(_nativeTerms(danbooru, range, 'cat'), [
      'duration:2.5..15',
    ]);
    expect(
      _nativeTerms(
        danbooru,
        const PostMediaFilter(minimumSeconds: 2),
        'cat',
      ),
      ['duration:>=2'],
    );
    expect(
      _nativeTerms(
        danbooru,
        const PostMediaFilter(maximumSeconds: 15),
        '',
      ),
      ['duration:<=15'],
    );
  });

  test(
    'unverified hosts and ambiguous query composition use local filtering',
    () {
      expect(
        _nativeTerms(
          _config(BooruType.danbooru, 'https://clone.example'),
          range,
          'cat',
        ),
        isEmpty,
      );
      for (final query in ['(cat or bird)', 'duration:>2', '-duration:1']) {
        expect(_nativeTerms(danbooru, range, query), isEmpty);
      }
      expect(
        _nativeTerms(
          _config(BooruType.gelbooru, 'https://gelbooru.com'),
          range,
          'cat',
        ),
        isEmpty,
      );
    },
  );

  test('Philomena applies positive lower bounds and keeps max-only local', () {
    final auth = _config(BooruType.philomena, 'https://derpibooru.org');
    final terms = _nativeTerms(auth, range, 'safe');
    expect(
      PhilomenaSearchRequest.fromTags(['safe', ...terms]).query,
      'safe,(duration.gte:2.5,duration.lte:15)',
    );
    expect(
      _nativeTerms(
        auth,
        const PostMediaFilter(maximumSeconds: 15),
        'safe',
      ),
      isEmpty,
    );
  });

  test('e621 and e926 duration leaves the server tag budget intact', () {
    for (final host in ['e621.net', 'e926.net']) {
      expect(
        _nativeTerms(
          _config(BooruType.e621, 'https://$host'),
          range,
          'cat',
        ),
        isEmpty,
      );
    }
  });

  test('unverified Danbooru deployments use loaded-post duration', () {
    for (final host in [
      'donmai.moe',
      'safebooru.donmai.us',
      'testbooru.donmai.us',
    ]) {
      expect(
        _nativeTerms(
          _config(BooruType.danbooru, 'https://$host'),
          range,
          'cat',
        ),
        isEmpty,
      );
    }
  });

  test('profile conditions participate in duration negotiation', () {
    final profile = _config(
      BooruType.philomena,
      'https://derpibooru.org',
      alwaysInclude: ['safe,duration.gte:5'],
    );
    expect(_nativeTerms(profile, range, 'pony'), isEmpty);

    final member = _config(
      BooruType.rule34video,
      'https://rule34video.com',
      alwaysInclude: ['uploader:#12'],
    );
    const wholeSeconds = PostMediaFilter(minimumSeconds: 2, maximumSeconds: 15);
    expect(_nativeTerms(member, wholeSeconds, ''), isEmpty);
    final video = _config(BooruType.rule34video, 'https://rule34video.com');
    expect(_nativeTerms(video, wholeSeconds, 'cat'), [
      'duration:2..15',
    ]);
  });

  test('native predicates live on the request snapshot only', () {
    final tagSet = SearchTagSet.fromString('cat rating:g');
    final request = withMediaFilterTerms(
      tagSet,
      _nativeTerms(danbooru, range, tagSet.rawTagsString),
    );

    expect(tagSet.rawTagsString, 'cat rating:g');
    expect(request.rawTagsString, 'cat rating:g duration:2.5..15');
  });
  test('native format OR uses the original-field grammar of each site', () {
    const filter = PostMediaFilter(
      formats: {OriginalMediaFormat.png, OriginalMediaFormat.jpg},
    );
    expect(_nativeTerms(danbooru, filter, 'cat'), ['filetype:jpg,png']);
    expect(
      _nativeTerms(_config(BooruType.e621, 'https://e926.net'), filter, 'cat'),
      ['( ~filetype:jpg ~filetype:png )'],
    );
    final derpibooru = _config(BooruType.philomena, 'https://derpibooru.org');
    final native = _nativeTerms(derpibooru, filter, 'safe');
    expect(
      PhilomenaSearchRequest.fromTags(['safe', ...native]).query,
      'safe,(original_format:jpg OR original_format:png)',
    );
  });

  test('native and local conditions are negotiated independently', () {
    const filter = PostMediaFilter(
      minimumSeconds: 2,
      formats: {OriginalMediaFormat.mp4, OriginalMediaFormat.mkv},
    );
    final formatLocal = resolveMediaFilter(danbooru, filter, 'cat');
    expect(formatLocal.nativeTerms, ['duration:>=2']);
    expect(
      formatLocal.localFilter,
      const PostMediaFilter(
        formats: {OriginalMediaFormat.mp4, OriginalMediaFormat.mkv},
      ),
    );

    const upperBound = PostMediaFilter(
      maximumSeconds: 5,
      formats: {OriginalMediaFormat.mp4, OriginalMediaFormat.webm},
    );
    final durationLocal = resolveMediaFilter(
      _config(BooruType.philomena, 'https://derpibooru.org'),
      upperBound,
      'safe',
    );
    expect(durationLocal.nativeTerms, [
      '(original_format:mp4 OR original_format:webm)',
    ]);
    expect(durationLocal.localFilter, const PostMediaFilter(maximumSeconds: 5));

    final profile = _config(
      BooruType.danbooru,
      'https://danbooru.donmai.us',
      alwaysInclude: const ['duration:15'],
    );
    final fallback = resolveMediaFilter(profile, filter, 'cat');
    expect(fallback.nativeTerms, isEmpty);
    expect(fallback.localFilter, filter);
  });

  test(
    'e621 format OR falls back as a whole when it exceeds the tag budget',
    () {
      final config = _config(
        BooruType.e621,
        'https://e926.net',
        alwaysInclude: ['profile_tag'],
      );
      const filter = PostMediaFilter(
        formats: {OriginalMediaFormat.jpg, OriginalMediaFormat.png},
      );
      final tags = List.generate(38, (i) => 'tag_$i');
      final tooMany = resolveMediaFilter(config, filter, tags.join(' '));
      expect(tooMany.nativeTerms, isEmpty);
      expect(tooMany.localFilter, filter);

      final fits = resolveMediaFilter(config, filter, tags.take(37).join(' '));
      expect(fits.nativeTerms, ['( ~filetype:jpg ~filetype:png )']);
      expect(fits.localFilter.isActive, isFalse);
    },
  );
}

List<String> _nativeTerms(
  BooruConfigSearch config,
  PostMediaFilter filter,
  String query,
) => resolveMediaFilter(config, filter, query).nativeTerms;

BooruConfigSearch _config(
  BooruType engine,
  String url, {
  List<String>? alwaysInclude,
}) => BooruConfig.fromJson({
  ...BooruConfig.empty.toJson(),
  'id': '00000000-0000-4000-8000-00000000000f',
  'booruId': engine.id,
  'booruIdHint': engine.id,
  'url': url,
  'alwaysIncludeTags': alwaysInclude == null
      ? null
      : AlwaysIncludedTags.fromList(alwaysInclude).toJsonString(),
}).search;
