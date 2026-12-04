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

  test('native bounds produce only the requested duration predicate', () {
    expect(nativeMediaFilterTerms(danbooru, range, 'cat'), [
      'duration:2.5..15',
    ]);
    expect(
      nativeMediaFilterTerms(
        danbooru,
        const PostMediaFilter(minimumSeconds: 2),
        'cat',
      ),
      ['duration:>=2'],
    );
    expect(
      nativeMediaFilterTerms(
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
        nativeMediaFilterTerms(
          _config(BooruType.danbooru, 'https://clone.example'),
          range,
          'cat',
        ),
        isEmpty,
      );
      for (final query in ['(cat or bird)', 'duration:>2', '-duration:1']) {
        expect(nativeMediaFilterTerms(danbooru, range, query), isEmpty);
      }
      expect(
        nativeMediaFilterTerms(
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
    final terms = nativeMediaFilterTerms(auth, range, 'safe');
    expect(
      PhilomenaSearchRequest.fromTags(['safe', ...terms]).query,
      'safe,(duration.gte:2.5,duration.lte:15)',
    );
    expect(
      nativeMediaFilterTerms(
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
        nativeMediaFilterTerms(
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
        nativeMediaFilterTerms(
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
    expect(nativeMediaFilterTerms(profile, range, 'pony'), isEmpty);

    final member = _config(
      BooruType.rule34video,
      'https://rule34video.com',
      alwaysInclude: ['uploader:#12'],
    );
    const wholeSeconds = PostMediaFilter(minimumSeconds: 2, maximumSeconds: 15);
    expect(nativeMediaFilterTerms(member, wholeSeconds, ''), isEmpty);
    final video = _config(BooruType.rule34video, 'https://rule34video.com');
    expect(nativeMediaFilterTerms(video, wholeSeconds, 'cat'), [
      'duration:2..15',
    ]);
  });

  test('native predicates live on the request snapshot only', () {
    final tagSet = SearchTagSet.fromString('cat rating:g');
    final request = withMediaFilterTerms(
      tagSet,
      nativeMediaFilterTerms(danbooru, range, tagSet.rawTagsString),
    );

    expect(tagSet.rawTagsString, 'cat rating:g');
    expect(request.rawTagsString, 'cat rating:g duration:2.5..15');
  });
}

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
