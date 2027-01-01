import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:booru_clients/moebooru.dart' show MoebooruClient;
import 'package:boorusama/boorus/moebooru/client_provider.dart';
import 'package:boorusama/boorus/moebooru/favorites/providers.dart';
import 'package:boorusama/boorus/moebooru/moebooru.dart';
import 'package:boorusama/boorus/registry.dart';
import 'package:boorusama/core/boorus/booru/types.dart';
import 'package:boorusama/core/bookmarks/src/providers/bookmark_button_state_provider.dart';
import 'package:boorusama/core/configs/config/types.dart';
import 'package:boorusama/core/configs/manage/providers.dart';
import 'package:boorusama/core/posts/details/src/widgets/post_details_scope.dart';
import 'package:boorusama/core/posts/details/types.dart';
import 'package:boorusama/core/posts/details_parts/types.dart';
import 'package:boorusama/core/posts/favorites/widgets.dart';
import 'package:boorusama/core/posts/post/types.dart';
import 'package:boorusama/core/themes/colors/types.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kurumi/material.dart';

import '../core/search/following_topics/following_topic_test_utils.dart';
import '../support/fakes/test_post.dart';

void main() {
  final reader = BooruConfig.fromJson({
    ...BooruConfig.defaultConfig(
      booruType: BooruType.moebooru,
      url: 'https://yande.re/',
      customDownloadFileNameFormat: null,
    ).toJson(),
    'id': '00000000-0000-4000-8000-000000000218',
    'login': 'reader',
    'apiKey': 'fixture',
  });
  for (final failLate in [false, true]) {
    test(
      'late favorite users cannot replace another profile (error $failLate)',
      () async {
        final active = StateProvider((_) => reader.auth);
        final client = _DeferredVotes();
        final container = ProviderContainer(
          overrides: [
            currentReadOnlyBooruConfigAuthProvider.overrideWith(
              (ref) => ref.watch(active),
            ),
            moebooruClientProvider.overrideWith((_, _) => client),
          ],
        );
        addTearDown(container.dispose);
        final provider = moebooruFavoritesProvider(74);
        final first = container.read(provider.notifier).loadFavoriteUsers();
        container.read(active.notifier).state = BooruConfig.fromJson({
          ...reader.toJson(),
          'id': '00000000-0000-4000-8000-000000000219',
          'login': 'other',
        }).auth;
        await container.read(provider.notifier).loadFavoriteUsers();
        expect(container.read(provider), {'other'});
        if (failLate) {
          client.first.completeError(StateError('cancelled'));
        } else {
          client.first.complete({'reader'});
        }
        await first;
        expect(container.read(provider), {'other'});
      },
    );
  }

  test('concurrent loaders share one favorite users read', () async {
    final client = _DeferredVotes();
    final container = ProviderContainer(
      overrides: [
        currentReadOnlyBooruConfigAuthProvider.overrideWithValue(
          reader.auth,
        ),
        moebooruClientProvider.overrideWith((_, _) => client),
      ],
    );
    addTearDown(container.dispose);
    final notifier = container.read(moebooruFavoritesProvider(74).notifier);
    final reads = [notifier.loadFavoriteUsers(), notifier.loadFavoriteUsers()];
    client.first.complete({'reader'});
    await Future.wait(reads);
    expect(client.starts, 1);
  });

  test('a failed users read leaves status unknown and retryable', () async {
    final client = _DeferredVotes()..failFirst = true;
    final container = ProviderContainer(
      overrides: [
        currentReadOnlyBooruConfigAuthProvider.overrideWithValue(reader.auth),
        moebooruClientProvider.overrideWith((_, _) => client),
      ],
    );
    addTearDown(container.dispose);
    final users = moebooruFavoritesProvider(74);
    final notifier = container.read(users.notifier);
    await notifier.loadFavoriteUsers();
    expect(container.read(users), isNull);
    await notifier.loadFavoriteUsers();
    expect(client.starts, 2);
    expect(container.read(users), {'other'});
  });

  test('signed-out and lookalike profiles cannot dispatch a vote', () async {
    final client = _Votes();
    final container = ProviderContainer(
      overrides: [
        moebooruClientProvider.overrideWith((_, _) => client),
      ],
    );
    addTearDown(container.dispose);
    for (final (host, signed) in [
      ('yande.re', false),
      ('yande.re.invalid', true),
    ]) {
      final profile = BooruConfig.fromJson({
        ...BooruConfig.defaultConfig(
          booruType: BooruType.moebooru,
          url: 'https://$host/',
          customDownloadFileNameFormat: null,
        ).toJson(),
        'id': '00000000-0000-4000-8000-000000000218',
        if (signed) 'login': 'reader',
        if (signed) 'apiKey': 'fixture',
      });
      final repo = container.read(
        moebooruConfirmedFavoriteRepoProvider(profile),
      );
      await repo.addToFavorites(74);
      await repo.removeFromFavorites(74);
      expect(client.writes, isEmpty);
      expect(repo.canFavorite(), isFalse);
    }
  });

  final registry = createBooruRegistry();
  final registration = registry.getFavorites(BooruType.moebooru)!;
  final components = createMoebooru();
  final builder = components.createBuilder();
  final ui = builder.postDetailsUIBuilder;
  for (final MapEntry(key: host, value: capability)
      in registration.sites.entries) {
    if (capability.actions.adapter == null) continue;
    testWidgets('registered $host toolbars share confirmed votes', (
      tester,
    ) async {
      final profile = BooruConfig.fromJson({
        ...BooruConfig.defaultConfig(
          booruType: BooruType.moebooru,
          url: 'https://$host/',
          customDownloadFileNameFormat: null,
        ).toJson(),
        'id': '00000000-0000-4000-8000-000000000218',
        'login': 'reader',
        'apiKey': 'fixture',
      });
      final client = _Votes();
      final harness = FollowingTopicHarness(
        profiles: [profile],
        booruBuilder: (_) => builder,
        overrides: [
          currentReadOnlyBooruConfigAuthProvider.overrideWithValue(
            profile.auth,
          ),
          moebooruProvider.overrideWithValue(
            components.parser.parse() as Moebooru,
          ),
          bookmarkButtonStateProvider.overrideWith(
            (_, _) => const BookmarkButtonState(isLoading: false),
          ),
          moebooruClientProvider.overrideWith((_, auth) {
            expect(auth, profile.auth);
            return client;
          }),
        ],
      );
      addTearDown(harness.dispose);
      final post = TestPost(id: 74);
      final c = harness.container;
      c.read(selectedTestProfileProvider.notifier).select(profile);
      await c
          .read(moebooruFavoritesProvider(post.id).notifier)
          .loadFavoriteUsers();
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
                  presentationContext: PostPresentationContext.generic(post),
                  child: Column(
                    children: [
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
      final buttons = find.byType(FavoritePostButton).hitTestable();
      void expectVote(bool value) {
        expect(buttons, findsNWidgets(2));
        expect(
          tester
              .widgetList<FavoritePostButton>(buttons)
              .map((button) => button.isFaved),
          [value, value],
        );
      }

      expectVote(false);
      client.pending = Completer<void>();
      await tester.tap(buttons.first);
      await tester.pump();
      await tester.tap(buttons.last);
      await tester.pump();
      client.pending!.complete();
      await tester.pumpAndSettle();
      expectVote(true);
      await tester.tap(buttons.last);
      await tester.pumpAndSettle();
      expectVote(false);
      expect(client.writes, [(74, true), (74, false)]);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}

class _Votes extends Fake implements MoebooruClient {
  Completer<void>? pending;
  final writes = <(int, bool)>[];

  @override
  Future<Set<String>?> getFavoriteUsers({
    required int postId,
    CancelToken? cancelToken,
  }) async {
    expect(postId, 74);
    return {if (writes.isNotEmpty && writes.last.$2) 'reader'};
  }

  @override
  Future<void> favoritePost({required int postId}) async {
    writes.add((postId, true));
    await pending?.future;
  }

  @override
  Future<void> unfavoritePost({required int postId}) async =>
      writes.add((postId, false));
}

class _DeferredVotes extends _Votes {
  final first = Completer<Set<String>?>();
  var starts = 0;
  var failFirst = false;

  @override
  Future<Set<String>?> getFavoriteUsers({
    required int postId,
    CancelToken? cancelToken,
  }) {
    if (++starts > 1) return Future.value({'other'});
    if (failFirst) throw StateError('unavailable');
    return first.future;
  }
}
