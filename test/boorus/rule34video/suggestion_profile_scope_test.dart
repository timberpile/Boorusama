import 'dart:async';
import 'dart:typed_data';

import 'package:booru_clients/rule34video.dart';
import 'package:boorusama/boorus/rule34video/client_provider.dart';
import 'package:boorusama/boorus/rule34video/rule34video_repository.dart';
import 'package:boorusama/core/boorus/booru/types.dart';
import 'package:boorusama/core/configs/config/providers.dart';
import 'package:boorusama/core/configs/config/types.dart';
import 'package:boorusama/core/configs/manage/providers.dart';
import 'package:boorusama/core/search/suggestions/providers.dart';
import 'package:boorusama/core/tags/autocompletes/providers.dart';
import 'package:boorusama/core/tags/autocompletes/types.dart';
import 'package:boorusama/core/tags/configs/providers.dart';
import 'package:boorusama/core/tags/configs/src/tag_info.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('same-auth profiles isolate live suggestions and rating policy', (
    tester,
  ) async {
    final first = _profile();
    final second = BooruConfig.fromJson({
      ...first.toJson(),
      'id': 'f94ced45-935b-4cab-9afe-2b9ab39ee3ef',
    });
    final hidden = BooruConfig.fromJson({
      ...second.toJson(),
      'ratingFilter': 'hideExplicit',
    });
    expect(first.auth, second.auth);
    expect(first.auth, hidden.auth);
    expect(first.search.profileId, isNot(second.search.profileId));

    final adapter = _SuggestionAdapter();
    final root = _container(adapter);
    final allowed = ProviderContainer(
      parent: root,
      overrides: _overrides(first),
    );
    final restricted = ProviderContainer(
      parent: root,
      overrides: _overrides(hidden),
    );
    addTearDown(allowed.dispose);
    addTearDown(restricted.dispose);
    final repo = root.read(autocompleteRepoProvider(first.auth));
    expect(
      await repo.getAutocomplete(const AutocompleteQuery.text('tag:workshop')),
      isEmpty,
    );
    expect(
      await repo.getAutocomplete(
        AutocompleteQuery(text: 'tag:workshop', searchProfile: hidden.search),
      ),
      isEmpty,
    );
    expect(adapter.requests, isEmpty);

    const draft = 'tag:workshop';
    final provider = suggestionsForAuthProvider(first.auth);
    final results = suggestionProvider((first.auth, draft));
    final allowedNotifier = allowed.read(provider.notifier);
    expect(allowedNotifier, isNot(same(restricted.read(provider.notifier))));
    allowedNotifier.getSuggestions(draft);
    await tester.pump(const Duration(milliseconds: 200));
    adapter.requests.single.response.complete(_response('Workshop'));
    await tester.idle();
    final state = allowed.read(provider);
    expect(state.failure, isNull);
    expect(state.getSuggestionsFor(draft), isNotEmpty);
    expect(allowed.read(results).single.label, 'Workshop');
    expect(restricted.read(results), isEmpty);

    restricted.read(provider.notifier).getSuggestions(draft);
    await tester.pump(const Duration(milliseconds: 200));
    expect(adapter.requests, hasLength(1));

    restricted.updateOverrides(_overrides(second));
    final secondScope = restricted.read(provider.notifier);
    expect(restricted.read(results), isEmpty);
    secondScope.getSuggestions(draft);
    await tester.pump(const Duration(milliseconds: 200));
    expect(adapter.requests, hasLength(2));

    restricted.updateOverrides(_overrides(hidden));
    restricted.read(provider);
    await tester.pump();
    expect(adapter.requests.last.cancelled.isCompleted, isTrue);
    adapter.requests.last.response.complete(_response('Late workshop'));
    await tester.pump();
    expect(restricted.read(results), isEmpty);
    expect(allowed.read(results).single.label, 'Workshop');
    await tester.idle();
  });

  testWidgets(
    'changing suggestion kind clears cached tags and typed kinds take precedence',
    (
      tester,
    ) async {
      final profile = _profile();
      final adapter = _SuggestionAdapter();
      final container = _container(adapter, profile: profile);
      final provider = suggestionsForAuthProvider(profile.auth);
      final notifier = container.read(provider.notifier);
      const draft = 'workshop';
      final results = suggestionProvider((profile.auth, draft));

      const paths = {
        Rule34VideoTermKind.tag: '/tags_json.php',
        Rule34VideoTermKind.character: '/tag_wiki.php',
        Rule34VideoTermKind.category: '/categories_json.php',
        Rule34VideoTermKind.artist: '/models_json.php',
      };
      for (final MapEntry(key: kind, value: path) in paths.entries) {
        notifier
          ..setCategory(kind.name)
          ..getSuggestions(draft);
        expect(container.read(results), isEmpty);
        await tester.pump(const Duration(milliseconds: 200));
        final outbound = adapter.requests.last;
        expect(outbound.uri.path, path);
        expect(outbound.uri.queryParameters['q'], draft);
        outbound.response.complete(_response('Workshop', kind: kind));
        await tester.idle();
        expect(
          container.read(results).single.value,
          startsWith('${kind.name}:'),
        );
      }

      notifier.getSuggestions('character:workshop');
      await tester.pump(const Duration(milliseconds: 200));
      expect(
        adapter.requests.last.uri.path,
        paths[Rule34VideoTermKind.character],
      );
      adapter.requests.last.response.complete(
        _response('Workshop', kind: Rule34VideoTermKind.character),
      );
      await tester.idle();
      expect(
        container
            .read(suggestionProvider((profile.auth, 'character:workshop')))
            .single
            .value,
        startsWith('character:'),
      );
      await tester.idle();
    },
  );

  testWidgets('live suggestions distinguish empty, denied and rate limited', (
    tester,
  ) async {
    final profile = _profile();
    final adapter = _SuggestionAdapter();
    final container = _container(adapter, profile: profile);
    final provider = suggestionsForAuthProvider(profile.auth);
    final notifier = container.read(provider.notifier);
    const draft = 'tag:workshop';
    const current = 'tag:current';
    final draftFailure = liveSuggestionFailureProvider((profile.auth, draft));
    final currentFailure = liveSuggestionFailureProvider((
      profile.auth,
      current,
    ));

    for (final (status, failure) in [
      (403, LiveSuggestionFailure.accessDenied),
      (429, LiveSuggestionFailure.rateLimited),
    ]) {
      notifier.getSuggestions(draft);
      await tester.pump(const Duration(milliseconds: 200));
      adapter.requests.last.response.complete(
        ResponseBody.fromString(
          '',
          status,
          headers: {
            if (status == 429) 'retry-after': ['20'],
          },
        ),
      );
      await tester.idle();
      expect(container.read(draftFailure), failure);
      expect(container.read(currentFailure), isNull);
      expect(container.read(provider).getSuggestionsFor(draft), isNull);
    }
    expect(adapter.requests, hasLength(2));

    notifier.getSuggestions(draft);
    await tester.pump(const Duration(milliseconds: 200));
    final stale = adapter.requests.last;
    notifier.getSuggestions(current);
    await tester.pump(const Duration(milliseconds: 200));
    expect(adapter.requests, hasLength(4));
    expect(stale.cancelled.isCompleted, isTrue);

    adapter.requests.last.response.complete(
      ResponseBody.fromString(
        '{"total_count":0,"items":"","pagination":""}',
        200,
        headers: {
          Headers.contentTypeHeader: ['application/json'],
        },
      ),
    );
    await tester.idle();
    expect(container.read(provider).getSuggestionsFor(current), isEmpty);
    expect(container.read(currentFailure), isNull);

    stale.response.complete(ResponseBody.fromString('', 403));
    await tester.idle();
    expect(container.read(draftFailure), isNull);
    expect(container.read(provider).getSuggestionsFor(draft), isNull);
    expect(container.read(provider).getSuggestionsFor(current), isEmpty);

    notifier.getSuggestions(current);
    await tester.pump(const Duration(milliseconds: 200));
    expect(adapter.requests, hasLength(4));
  });
}

BooruConfig _profile() => BooruConfig.defaultConfig(
  booruType: BooruType.rule34video,
  url: 'https://rule34video.com/',
  customDownloadFileNameFormat: null,
);

List<Override> _overrides(BooruConfig profile) => [
  currentReadOnlyBooruConfigSearchProvider.overrideWithValue(profile.search),
];

ProviderContainer _container(
  _SuggestionAdapter adapter, {
  BooruConfig? profile,
}) {
  final dio = Dio()..httpClientAdapter = adapter;
  addTearDown(() => dio.close(force: true));
  final container = ProviderContainer(
    overrides: [
      if (profile != null) ..._overrides(profile),
      autocompleteRepoProvider.overrideWith(
        (ref, auth) => Rule34VideoRepository(ref: ref).autocomplete(auth),
      ),
      rule34VideoClientProvider.overrideWith(
        (_, _) => Rule34VideoClient(dio),
      ),
      booruLoginDetailsProvider.overrideWith(
        (_, auth) => DefaultBooruLoginDetails(
          login: null,
          apiKey: null,
          url: auth.url,
        ),
      ),
      tagInfoProvider.overrideWithValue(
        const TagInfo(metatags: {}, defaultBlacklistedTags: {}, r18Tags: {}),
      ),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

ResponseBody _response(
  String title, {
  Rule34VideoTermKind kind = Rule34VideoTermKind.tag,
}) => ResponseBody.fromString(
  kind == Rule34VideoTermKind.character
      ? '{"status":"ok","names":{"items":[{"g":"character","oid":43,"n":"$title"}]}}'
      : '{"items":[{"id":43,"title":"$title"}]}',
  200,
  headers: {
    Headers.contentTypeHeader: ['application/json'],
  },
);

class _SuggestionAdapter implements HttpClientAdapter {
  final requests =
      <
        ({Uri uri, Completer<ResponseBody> response, Completer<void> cancelled})
      >[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    final response = Completer<ResponseBody>();
    final cancelled = Completer<void>();
    unawaited(cancelFuture?.then((_) => cancelled.complete()));
    requests.add((uri: options.uri, response: response, cancelled: cancelled));
    return response.future;
  }

  @override
  void close({bool force = false}) {}
}
