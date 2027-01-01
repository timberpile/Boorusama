import 'dart:async';

import 'package:booru_clients/sankaku.dart';
import 'package:boorusama/boorus/sankaku/client_provider.dart';
import 'package:boorusama/boorus/sankaku/favorites/providers.dart';
import 'package:boorusama/boorus/sankaku/posts/parser.dart';
import 'package:boorusama/boorus/sankaku/posts/providers.dart';
import 'package:boorusama/boorus/registry.dart';
import 'package:boorusama/core/boorus/booru/src/loaders.dart';
import 'package:boorusama/core/configs/listing/providers.dart';
import 'package:boorusama/core/configs/listing/types.dart';
import 'package:boorusama/core/posts/listing/src/widgets/default_image_quick_actions.dart';
import 'package:boorusama/core/boorus/booru/types.dart';
import 'package:boorusama/core/configs/config/types.dart';
import 'package:boorusama/core/configs/manage/providers.dart';
import 'package:boorusama/core/bookmarks/src/providers/bookmark_button_state_provider.dart';
import 'package:boorusama/core/posts/details/src/widgets/post_details_scope.dart';
import 'package:boorusama/core/posts/details/types.dart';
import 'package:boorusama/core/posts/details_parts/types.dart';
import 'package:boorusama/core/themes/colors/types.dart';
import 'package:boorusama/core/posts/favorites/types.dart';
import 'package:boorusama/core/posts/favorites/widgets.dart';
import 'package:boorusama/core/posts/post/types.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kurumi/material.dart';
import 'package:boorusama/foundation/loggers.dart';

import '../core/search/following_topics/following_topic_test_utils.dart';

const _id = StringId('native-id');

final _profile = BooruConfig.fromJson({
  ...BooruConfig.defaultConfig(
    booruType: BooruType.sankaku,
    url: 'https://chan.sankakucomplex.com/',
    customDownloadFileNameFormat: null,
  ).toJson(),
  'id': '00000000-0000-4000-8000-000000000217',
  'login': 'reader',
  'apiKey': 'fixture',
});

void main() {
  late _Client client;
  late ProviderContainer container;
  late _Log log;

  setUp(() {
    client = _Client();
    log = _Log();
    container = ProviderContainer(
      overrides: [
        sankakuClientProvider.overrideWith((_, _) => client),
        loggerProvider.overrideWithValue(log),
      ],
    );
    addTearDown(container.dispose);
  });

  final favorites = sankakuFavoritesProvider(_profile.auth);
  final repository = sankakuPostRepoProvider(_profile.search);

  Future<void> readPost(bool? favorite) async {
    client.single = PostDto(id: _id, isFavorited: favorite);
    final response = await container
        .read(repository)
        .getPost(
          const StringPostId('native-id'),
        )
        .run();
    response.fold(
      (_) => fail('Single post failed'),
      (post) => expect(post, isNotNull),
    );
  }

  for (final beforeAck in [true, false]) {
    test('listing cannot undo a new favorite (pending: $beforeAck)', () async {
      final result = container
          .read(repository)
          .getPosts('', 1, limit: 20)
          .run();
      await client.started.future;
      final add = container.read(favorites.notifier).add(_id);
      if (!beforeAck) {
        client.ack.complete(true);
        await add;
      }
      client.page.complete([
        PostDto(id: _id, isFavorited: false),
        PostDto(id: const IntId(1), isFavorited: true),
      ]);
      (await result).fold(
        (_) => fail('Listing failed'),
        (page) => expect(page.posts, hasLength(2)),
      );
      if (beforeAck) {
        client.ack.complete(true);
        await add;
      }
      expect(container.read(favorites)[_id], isTrue);
      expect(container.read(favorites)[const IntId(1)], isTrue);
      await readPost(false);
      expect(container.read(favorites)[_id], isFalse);
    });
  }

  test(
    'an older listing cannot overwrite a newer single-post response',
    () async {
      final listing = container
          .read(repository)
          .getPosts('', 1, limit: 20)
          .run();
      await client.started.future;
      await readPost(true);
      client.page.complete([PostDto(id: _id, isFavorited: false)]);
      (await listing).fold(
        (_) => fail('Listing failed'),
        (page) => expect(page.posts, hasLength(1)),
      );
      expect(container.read(favorites)[_id], isTrue);
    },
  );

  test(
    'unsupported, lookalike and signed-out profiles cannot dispatch',
    () async {
      client.ack.complete(true);
      for (final config in [
        _profile.copyWith(apiKey: ''),
        _profile.copyWith(apiKey: '  '),
        BooruConfig.fromJson({
          ..._profile.toJson(),
          'url': 'https://idol.sankakucomplex.com/',
        }),
        BooruConfig.fromJson({
          ..._profile.toJson(),
          'url': 'https://chan.sankakucomplex.com.invalid/',
        }),
      ]) {
        final state = sankakuFavoritesProvider(config.auth);
        final notifier = container.read(state.notifier);
        await expectLater(
          notifier.add(_id),
          throwsA(FavoriteActionFailure.unconfirmed),
        );
        await expectLater(
          notifier.remove(_id),
          throwsA(FavoriteActionFailure.unconfirmed),
        );
        expect(container.read(state), isEmpty);
      }
      expect(client.adds, isEmpty);
      expect(client.removes, isEmpty);
    },
  );

  test(
    'a second control cannot overtake the pending request for the same ID',
    () async {
      final notifier = container.read(favorites.notifier);
      final first = notifier.add(_id);
      try {
        await expectLater(
          notifier.add(_id),
          throwsA(FavoriteActionFailure.unconfirmed),
        );
        await expectLater(
          notifier.remove(_id),
          throwsA(FavoriteActionFailure.unconfirmed),
        );
        expect(client.adds, [_id]);
      } finally {
        client.ack.complete(true);
        await first;
      }
      expect(container.read(favorites)[_id], isTrue);
    },
  );

  test('failed authentication rolls back an unknown status without exposing the server error', () async {
    final attempt = container.read(favorites.notifier).add(_id);
    client.ack.completeError(
      const SankakuAuthenticationException('synthetic rejection'),
    );
    await expectLater(attempt, throwsA(FavoriteActionFailure.unconfirmed));
    expect(log.events, [
      (
        'Sankaku',
        '[favorite.add] error=SankakuAuthenticationException; outcome=unconfirmed',
        null,
      ),
    ]);
    expect(container.read(favorites).containsKey(_id), isFalse);
  });

  test(
    'rejected removal restores the known status and reports failure',
    () async {
      await readPost(true);
      client.ack.complete(false);
      await expectLater(
        container.read(favorites.notifier).remove(_id),
        throwsA(FavoriteActionFailure.unconfirmed),
      );
      expect(container.read(favorites)[_id], isTrue);
      expect(log.events, [
        (
          'Sankaku',
          '[favorite.remove] error=FavoriteActionFailure; outcome=unconfirmed',
          null,
        ),
      ]);
    },
  );

  test(
    'missing flags do not overwrite fresh account-specific observations',
    () async {
      await readPost(null);
      expect(container.read(favorites).containsKey(_id), isFalse);
      await readPost(true);
      await readPost(null);
      expect(container.read(favorites)[_id], isTrue);
    },
  );

  for (final (query, expected) in [
    ('fav:reader', true),
    ('landscape fav:reader', null),
    ('fav:someone', null),
    ('fav:reader fav:someone', null),
  ]) {
    test('filtered membership respects the original query: $query', () async {
      final profile = BooruConfig.fromJson({
        ..._profile.toJson(),
        'alwaysIncludeTags': '["landscape"]',
      });
      client.page.complete([PostDto(id: _id)]);
      final result = await container
          .read(sankakuPostRepoProvider(profile.search))
          .getPosts(query, 1, limit: 20)
          .run();
      expect(result.isRight(), isTrue);
      expect(client.tags, [
        'landscape',
        ...query.split(' ').where((tag) => tag != 'landscape'),
      ]);
      expect(container.read(favorites)[_id], expected);
      if (expected ?? false) {
        client.ack.complete(true);
        await container.read(favorites.notifier).remove(_id);
        expect(client.removes, [_id]);
        await readPost(null);
        expect(container.read(favorites)[_id], isFalse);
      }
    });
  }

  test('a different account listing cannot establish a missing flag', () async {
    client.page.complete([PostDto(id: _id)]);
    final listing = await container
        .read(repository)
        .getPosts('fav:someone', 1, limit: 20)
        .run();
    listing.fold(
      (_) => fail('Listing failed'),
      (page) => expect(page.posts, hasLength(1)),
    );
    expect(container.read(favorites).containsKey(_id), isFalse);
  });

  test(
    'only own-list membership is positive evidence without a flag',
    () async {
      await readPost(true);
      client.page.complete([PostDto(id: const IntId(12))]);
      final result = await container
          .read(repository)
          .getPosts('fav:reader', 1, limit: 20)
          .run();
      result.fold(
        (_) => fail('Listing failed'),
        (page) => expect(page.posts, hasLength(1)),
      );
      expect(container.read(favorites)[const IntId(12)], isTrue);
      expect(container.read(favorites)[_id], isTrue);
    },
  );

  testWidgets(
    'thumbnail and Viewer share native status',
    (
      tester,
    ) async {
      final registry = createBooruRegistry();
      final db = loadBoorus(registry);
      final engine = container
          .read(booruInitEngineProvider((db: db, registry: registry)))
          .getEngine(BooruType.sankaku)!;
      final harness = FollowingTopicHarness(
        booruBuilder: (_) => engine.builder,
        overrides: [
          currentReadOnlyBooruConfigAuthProvider.overrideWith(
            (ref) => ref.watch(selectedTestProfileProvider).auth,
          ),
          bookmarkButtonStateProvider.overrideWith(
            (_, _) => const BookmarkButtonState(isLoading: false),
          ),
          thumbnailActionsProvider.overrideWithValue(
            const ThumbnailActions.defaultActions(),
          ),
          sankakuClientProvider.overrideWith((_, _) => client),
          loggerProvider.overrideWithValue(log),
        ],
      );
      addTearDown(harness.dispose);
      final post = postDtoToPost(PostDto(id: _id), PostIdGenerator(), null);
      final active = harness.container.read(
        selectedTestProfileProvider.notifier,
      );
      active.select(_profile);
      final ui = engine.builder.postDetailsUIBuilder;
      await harness.pump(
        tester,
        Builder(
          builder: (context) => Theme(
            data: Theme.of(context).withBoorusamaColors(),
            child: Scaffold(
              body: PostDetailsScope<Post>(
                initialIndex: 0,
                initialThumbnailUrl: null,
                posts: [post],
                dislclaimer: null,
                scrollController: null,
                child: InheritedPost(
                  presentationContext: PostPresentationContext.resolve(
                    post: post,
                    presentation: engine.builder.postPresentation,
                    resolvedConfig: _profile,
                  ),
                  child: Column(
                    children: [
                      Consumer(
                        builder: (_, ref, _) => DefaultImagePreviewQuickActions(
                          post: post,
                          config: ref.watch(selectedTestProfileProvider).auth,
                        ),
                      ),
                      for (final parts in [ui.preview, ui.full])
                        Expanded(
                          child: CustomScrollView(
                            slivers: [
                              Builder(builder: parts[DetailsPart.toolbar]!),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      final viewer = find.byType(FavoritePostButton).hitTestable();
      final button = find.byType(QuickFavoriteButton);
      for (final entry
          in registry.getFavorites(BooruType.sankaku)!.sites.entries) {
        active.select(
          BooruConfig.fromJson({
            ..._profile.toJson(),
            'url': 'https://${entry.key}/',
          }),
        );
        await tester.pumpAndSettle();
        expect(
          viewer,
          entry.value.actions.adapter == null ? findsNothing : findsNWidgets(2),
          reason: entry.key,
        );
        expect(
          button,
          entry.value.actions.adapter == null ? findsNothing : findsOneWidget,
          reason: entry.key,
        );
      }
      active.select(BooruConfig.fromJson({..._profile.toJson(), 'apiKey': ''}));
      await tester.pumpAndSettle();
      expect(button, findsNothing);
      expect(viewer, findsNothing);
      active.select(_profile);
      await tester.pumpAndSettle();
      expect(button.hitTestable(), findsOneWidget);
      // Create the acknowledgement in the widget clock, not the outer setUp zone.
      client.ack = Completer<bool>()..complete(false);
      await tester.tap(button);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(client.adds, [_id]);
      expect(find.textContaining('Failed to update favorites'), findsOneWidget);
      expect(tester.widget<QuickFavoriteButton>(button).isFaved, isFalse);
      client.ack = Completer<bool>()..complete(true);
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(tester.widget<QuickFavoriteButton>(button).isFaved, isTrue);
      expect(client.adds, [_id, _id]);
      expect(log.events, [
        (
          'Sankaku',
          '[favorite.add] error=FavoriteActionFailure; outcome=unconfirmed',
          null,
        ),
      ]);
      final other = BooruConfig.fromJson({
        ..._profile.toJson(),
        'login': 'other',
      });
      active.select(other);
      await tester.pumpAndSettle();
      expect(tester.widget<QuickFavoriteButton>(button).isFaved, isFalse);
      expect(
        harness.container.read(sankakuFavoritesProvider(other.auth)),
        isEmpty,
      );
      active.select(_profile);
      await tester.pumpAndSettle();
      expect(tester.widget<QuickFavoriteButton>(button).isFaved, isTrue);
      expect(client.adds, [_id, _id]);
      expect(client.removes, isEmpty);
      expect(
        tester.widgetList<FavoritePostButton>(viewer).map((w) => w.isFaved),
        [true, true],
      );
      await tester.tap(viewer.last);
      await tester.pumpAndSettle();
      expect(client.removes, [_id]);
      expect(tester.widget<QuickFavoriteButton>(button).isFaved, isFalse);
      expect(
        tester.widgetList<FavoritePostButton>(viewer).map((w) => w.isFaved),
        [false, false],
      );
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
    },
  );
}

class _Log extends Fake implements Logger {
  final events = <(String, String, String?)>[];

  @override
  void error(String serviceName, String message, {String? sensitiveMessage}) =>
      events.add((serviceName, message, sensitiveMessage));
}

class _Client extends Fake implements SankakuClient {
  final started = Completer<void>();
  final page = Completer<List<PostDto>>();
  var ack = Completer<bool>();
  final adds = <SankakuId>[];
  final removes = <SankakuId>[];
  PostDto? single;
  List<String>? tags;

  @override
  Future<PostDto?> getPost({required String id}) async => single;

  @override
  Future<List<PostDto>> getPosts({
    List<String>? tags,
    int? page = 1,
    int? limit = 60,
  }) {
    this.tags = tags;
    started.complete();
    return this.page.future;
  }

  @override
  Future<bool> removeFromFavorites({required SankakuId postId}) {
    expect(postId, _id);
    removes.add(postId);
    return ack.future;
  }

  @override
  Future<bool> addToFavorites({required SankakuId postId}) {
    adds.add(postId);
    return ack.future;
  }
}
