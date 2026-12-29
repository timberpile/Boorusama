import 'package:boorusama/boorus/rule34video/search/options.dart';
import 'package:booru_clients/rule34video.dart';
import 'package:boorusama/boorus/rule34video/search/query.dart';
import 'package:boorusama/core/search/following_topics/src/types/following_topic.dart';
import 'package:boorusama/core/search/search/src/routes/params.dart';
import 'package:boorusama/core/search/selected_tags/types.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<List<Rule34VideoSuggestion>> noLookup(
    Rule34VideoTermKind kind,
    String name,
  ) => throw StateError('Unexpected suggestion request');

  test('repeat names resolve once per kind for tracking and listing', () async {
    const terms = 'artist:"Studio A" -artist:"Studio A" tag:"Studio A"';
    final seen = <Rule34VideoTermKind>[];
    Future<List<Rule34VideoSuggestion>> lookup(
      Rule34VideoTermKind kind,
      String name,
    ) async {
      seen.add(kind);
      return [Rule34VideoSuggestion(kind: kind, id: 42, name: name)];
    }

    final compiled = await Rule34VideoQuery.compile([terms], lookup: lookup);
    expect(compiled.filters.excludeArtists, {42});
    expect(compiled.filters.includeArtists, isEmpty);
    expect(compiled.filters.includeTags, {42});
    expect(seen, [Rule34VideoTermKind.artist, Rule34VideoTermKind.tag]);
    seen.clear();
    await Rule34VideoQuery.resolveNames(terms, lookup);
    expect(seen, [Rule34VideoTermKind.artist, Rule34VideoTermKind.tag]);
  });

  test(
    'tracking preserves literal whitespace and resolves named entities once',
    () async {
      const text = 'two  words sort:longest plus  phrase';
      final direct = await Rule34VideoQuery.compile([text], lookup: noLookup);
      final tracked = await Rule34VideoQuery.compile([
        rule34VideoTrackingQuery(text),
      ], lookup: noLookup);
      expect(tracked.text, direct.text);
      expect(sameRule34VideoFollowQuery('two  words', 'two words'), isFalse);
      const named = 'two  words artist:"Fixture Artist"';
      final resolved = await Rule34VideoQuery.resolveNames(
        named,
        (kind, name) async => [
          Rule34VideoSuggestion(kind: kind, id: 10, name: name),
        ],
      );
      expect(rule34VideoRequiresNameLookup(resolved), isFalse);
      expect(sameRule34VideoFollowQuery(named, resolved), isTrue);
      expect(
        (await Rule34VideoQuery.compile([
          resolved,
        ], lookup: noLookup)).filters.includeArtists,
        {10},
      );
    },
  );

  test('guided date and duration use the same validation as the compiler', () {
    const duration = Rule34VideoDurationOption();
    for (final value in ['0s', '1000000s', '60s..60s']) {
      expect(duration.compose(value), isNull);
    }
    expect(duration.compose('1min..2min'), 'duration:60..120');
    const date = Rule34VideoDateOption();
    expect(date.compose('1969-12-31'), isNull);
    expect(date.compose('2101-01-01'), isNull);
    expect(date.compose('1970-01-01..2100-12-31'), isNotNull);
  });

  test(
    'sends plain text verbatim and reconstructs typed IDs without lookup',
    () async {
      final character = rule34VideoEntityToken(
        Rule34VideoTermKind.character,
        41,
        name: r'Name with "quotes" and \ slashes',
      );
      final query = await Rule34VideoQuery.compile([
        'maid  service / literal_underscore',
        '$character -tag:#42 category:#41 artist:#41',
        'type:2109,4747 type:192 tag-match:any date:pastMonth',
        'duration:60..300 quality:fullHd uploaders:verified sort:random',
      ], lookup: noLookup);

      expect(query.text, 'maid  service / literal_underscore');
      expect(query.filters.includeTags, {41});
      expect(query.filters.excludeTags, {42});
      expect(query.filters.includeCategories, {41});
      expect(query.filters.includeArtists, {41});
      expect(query.filters.typeIds, {2109, 4747, 192});
      expect(query.filters.tagMatch, Rule34VideoMatchMode.any);
      expect(query.filters.categoryMatch, Rule34VideoMatchMode.all);
      expect(query.filters.artistMatch, Rule34VideoMatchMode.any);
      expect(query.filters.date, Rule34VideoDatePreset.pastMonth);
      expect((query.filters.durationFrom, query.filters.durationTo), (60, 300));
      expect(query.filters.quality, Rule34VideoQuality.fullHd);
      expect(query.filters.uploaders, Rule34VideoUploaderFilter.verified);
      expect(query.filters.sort, Rule34VideoSort.random);
      expect(
        Rule34VideoSearchTerm.parse(character)?.displayName,
        r'Name with "quotes" and \ slashes',
      );
    },
  );

  test('a guessed name must resolve uniquely in the selected kind', () async {
    final seen = <(Rule34VideoTermKind, String)>[];
    final result = await Rule34VideoQuery.compile(
      ['words', '-category:"Name with spaces"'],
      lookup: (kind, name) async {
        seen.add((kind, name));
        return [
          Rule34VideoSuggestion(kind: kind, id: 12, name: name),
          Rule34VideoSuggestion(
            kind: Rule34VideoTermKind.tag,
            id: 99,
            name: name,
          ),
          Rule34VideoSuggestion(kind: kind, id: 43, name: '$name extra'),
        ];
      },
    );
    expect(seen, [(Rule34VideoTermKind.category, 'Name with spaces')]);
    expect(result.text, 'words');
    expect(result.filters.excludeCategories, {12});
  });

  test('ambiguity and invalid exclusions reject the full query', () async {
    await expectLater(
      Rule34VideoQuery.compile(
        ['-tag:name'],
        lookup: (kind, name) async => [
          Rule34VideoSuggestion(kind: kind, id: 1, name: name),
          Rule34VideoSuggestion(kind: kind, id: 2, name: name),
        ],
      ),
      throwsA(
        isA<Rule34VideoQueryException>().having(
          (error) => error.problem,
          'problem',
          Rule34VideoQueryProblem.ambiguous,
        ),
      ),
    );
    for (final fragment in ['-tag:"unterminated', '-artist:', '-tag:#0']) {
      await expectLater(
        Rule34VideoQuery.compile(['phrase $fragment'], lookup: noLookup),
        throwsA(
          isA<Rule34VideoQueryException>().having(
            (error) => error.problem,
            'problem',
            Rule34VideoQueryProblem.unresolved,
          ),
        ),
      );
    }
  });

  test(
    'validates shared character and tag inclusion budget and calendar bounds',
    () async {
      final includes = [
        for (var id = 1; id <= 20; id++) 'tag:#$id',
        'character:#21',
      ];
      await expectLater(
        Rule34VideoQuery.compile(includes, lookup: noLookup),
        throwsA(
          isA<Rule34VideoQueryException>().having(
            (error) => error.problem,
            'problem',
            Rule34VideoQueryProblem.tooMany,
          ),
        ),
      );
      for (final fragment in [
        'date:2026-02-29..',
        'date:2026-03-01..2026-02-01',
        'duration:90..60',
      ]) {
        await expectLater(
          Rule34VideoQuery.compile([fragment], lookup: noLookup),
          throwsA(isA<Rule34VideoQueryException>()),
        );
      }
    },
  );

  test('suggesting a last quoted term keeps the preceding literal query', () {
    final term = rule34VideoTrailingTerm('maid service -character:"full na');
    expect(term?.before, 'maid service ');
    expect(term?.operator, '-');
    expect(term?.prefix, 'full na');
    expect(term?.kind, Rule34VideoTermKind.character);
  });

  test('app links and reopened topics preserve the original complete query', () async {
    final items = [
      'literal_underscore  plain phrase',
      '-${rule34VideoEntityToken(Rule34VideoTermKind.artist, 95, name: 'Two Words')}',
      'sort:longest',
    ];
    final params = SearchParams(tags: SearchTagSet.fromList(items));
    final uri = Uri(path: '/search', queryParameters: params.toQueryParams());
    final shared = SearchParams.fromUri(uri).tags!.list;
    final topic = FollowingTopic.create(
      id: 'topic',
      profileId: 'profile',
      query: items.join(' '),
      name: null,
      position: 0,
      createdAt: DateTime(2026),
      queryStructure: SearchQueryStructure.typedTags(items),
    );
    final reopened = topic.queryStructure?.typedTags ?? [topic.query];
    for (final source in [shared, reopened]) {
      final query = await Rule34VideoQuery.compile(source, lookup: noLookup);
      expect(query.text, 'literal_underscore  plain phrase');
      expect(query.filters.excludeArtists, {95});
      expect(query.filters.sort, Rule34VideoSort.longest);
    }
  });

  test(
    'custom date and duration comparisons preserve their boundary',
    () async {
      final query = await Rule34VideoQuery.compile(
        ['date:>2024-02-28 duration:<=120 type:4 type:all'],
        lookup: noLookup,
      );
      expect(query.filters.dateFrom, DateTime(2024, 2, 29));
      expect(query.filters.dateTo, isNull);
      expect(query.filters.durationFrom, isNull);
      expect(query.filters.durationTo, 120);
      expect(query.filters.typeIds, isEmpty);
    },
  );
}
