import 'dart:async';

import 'package:booru_clients/rule34video.dart';
import 'package:boorusama/boorus/rule34video/account/account_page.dart';
import 'package:boorusama/boorus/rule34video/account/subscriptions_page.dart';
import 'package:boorusama/boorus/rule34video/search/query.dart';
import 'package:boorusama/core/boorus/booru/types.dart';
import 'package:boorusama/core/configs/config/types.dart';
import 'package:boorusama/core/errors/types.dart';
import 'package:boorusama/core/search/search/widgets.dart';
import 'package:boorusama/core/search/selected_tags/types.dart';
import 'package:boorusama/core/search/selected_tags/selected_tag_controller.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'inline signs and qualified filters preserve plain title search',
    () async {
      const input = 'plain  words +loop -"still image" artist:#13="Artist"';
      final terms = splitRule34VideoSubscriptionInput(input).toList();
      expect(terms.map((term) => term.$1), [
        'plain  words',
        'tag:loop',
        '-tag:"still image"',
        'artist:#13="Artist"',
      ]);
      final result = await Rule34VideoQuery.compile(
        [input],
        subscriptions: true,
        lookup: (kind, name) async => [
          Rule34VideoSuggestion(
            kind: kind,
            id: name == 'loop' ? 7 : 8,
            name: name,
          ),
        ],
      );
      expect(result.text, 'plain  words');
      expect(result.filters.includeTags, {7});
      expect(result.filters.excludeTags, {8});
      expect(result.filters.includeArtists, {13});
    },
  );

  test('keyboard entry uses the subscription chip parser', () {
    final selected = SelectedTagController(metatagExtractor: null);
    final search = SearchPageController(
      metatagExtractor: null,
      textMatchers: const [],
      tagsController: selected,
      parseRawInput: (input) => [
        for (final (source, kind) in splitRule34VideoSubscriptionInput(input))
          if (kind == null)
            TagSearchItem.raw(tag: source)
          else
            TagSearchItem.fromString(source),
      ],
    );
    addTearDown(selected.dispose);
    addTearDown(search.dispose);
    search.updateQuery('plain title +loop -category:#42="Example"');
    search.submit(search.textController.text);
    expect(selected.tags.map((tag) => (tag.originalTag, tag.isRaw)), [
      ('plain title', true),
      ('tag:loop', false),
      ('-category:#42="Example"', false),
    ]);
  });

  test(
    'sort is stable within a batch and duration thresholds match the site',
    () {
      final items = [
        _item(1, 'Gamma', 59, views: 100, rating: 25),
        _item(2, 'beta', 60, views: 400, rating: 75),
        _item(3, 'Alpha', 300, views: 300, rating: 75),
        _item(4, 'delta', 1200, views: 200, rating: 50),
      ];
      List<int> sorted(
        Rule34VideoSubscriptionSort sort, [
        Rule34VideoSubscriptionDuration duration =
            Rule34VideoSubscriptionDuration.any,
      ]) => rule34VideoProjectSubscriptionPage(
        items,
        sort,
        duration,
      ).map((item) => item.id).toList();
      expect(sorted(Rule34VideoSubscriptionSort.newest), [1, 2, 3, 4]);
      expect(sorted(Rule34VideoSubscriptionSort.oldest), [4, 3, 2, 1]);
      expect(sorted(Rule34VideoSubscriptionSort.mostViewed), [2, 3, 4, 1]);
      expect(sorted(Rule34VideoSubscriptionSort.topRated), [2, 3, 4, 1]);
      expect(sorted(Rule34VideoSubscriptionSort.longest), [4, 3, 2, 1]);
      expect(sorted(Rule34VideoSubscriptionSort.title), [3, 2, 4, 1]);
      for (final (index, range)
          in Rule34VideoSubscriptionDuration.values.skip(1).indexed) {
        expect(sorted(Rule34VideoSubscriptionSort.newest, range), [index + 1]);
      }
    },
  );

  test(
    'an expired safe account read retries once with a renewed session',
    () async {
      final dio = Dio();
      addTearDown(dio.close);
      var renewals = 0;
      var reads = 0;
      final access = _access(
        dio,
        recover: (_) async {
          renewals++;
          return true;
        },
      );
      final data = await access.read((_, _) async {
        if (++reads == 1) throw const Rule34VideoSessionExpiredException();
        return 42;
      });
      expect(data, 42);
      expect(renewals, 1);
      expect(reads, 2);
    },
  );

  test('switching away discards a late private response', () async {
    final dio = Dio();
    addTearDown(dio.close);
    final response = Completer<int>();
    var current = true;
    final access = _access(dio, current: () => current);
    final pending = access.read((_, _) => response.future);
    current = false;
    response.complete(42);
    await expectLater(pending, throwsA(isA<RequestCancelledError>()));
  });
}

Rule34VideoAccountAccess _access(
  Dio dio, {
  bool Function()? current,
  Future<bool> Function(CancelToken)? recover,
}) => Rule34VideoAccountAccess(
  profile: BooruConfig.defaultConfig(
    booruType: BooruType.rule34video,
    url: 'https://rule34video.com/',
    customDownloadFileNameFormat: null,
  ),
  accountId: '7',
  client: Rule34VideoAccountClient(dio),
  isCurrent: ({allowPopup = false}) => current?.call() ?? true,
  onExpired: recover ?? (_) async => false,
);

Rule34VideoItem _item(
  int id,
  String title,
  double seconds, {
  required double views,
  required double rating,
}) => Rule34VideoItem(
  id: id,
  detailPath: '/video/$id/example/',
  title: title,
  listingIndex: id - 1,
  listingDurationSeconds: seconds,
  views: views,
  rating: rating,
);
