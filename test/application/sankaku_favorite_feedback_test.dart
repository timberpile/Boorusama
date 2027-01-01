import 'dart:async';

import 'package:booru_clients/sankaku.dart' as sk;
import 'package:boorusama/boorus/sankaku/client_provider.dart';
import 'package:boorusama/boorus/sankaku/favorites/providers.dart';
import 'package:boorusama/boorus/sankaku/sankaku.dart';
import 'package:boorusama/core/app.dart';
import 'package:boorusama/core/boorus/booru/types.dart';
import 'package:boorusama/core/configs/config/types.dart';
import 'package:boorusama/core/configs/listing/providers.dart';
import 'package:boorusama/core/configs/listing/types.dart';
import 'package:boorusama/core/configs/manage/providers.dart';
import 'package:boorusama/core/navigation/app_navigation_shell.dart';
import 'package:boorusama/core/navigation/navigation_controller.dart';
import 'package:boorusama/core/navigation/profile_context_menu.dart';
import 'package:boorusama/core/posts/favorites/widgets.dart';
import 'package:boorusama/core/posts/listing/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/boorusama_test_runtime.dart';
import 'support/fake_booru_backend.dart';
import 'support/fake_image_dio.dart';
import 'support/headless_app_harness.dart';

const _id = sk.StringId('native-post');

enum _Cover { none, picker, local, root, dismissedPopup }

void main() {
  for (final cover in _Cover.values) {
    testWidgets(
      'a rejected removal rolls back and reports only on the visible profile (${cover.name})',
      (tester) async {
        final components = createSankaku();
        final backend = FakeBooruBackend(
          additionalBoorus: {BooruType.sankaku: components.parser.parse()},
        )..registry.register(BooruType.sankaku, components);
        final a = BooruConfig.fromJson({
          ...BooruConfig.defaultConfig(
            booruType: BooruType.sankaku,
            url: 'https://chan.sankakucomplex.com/',
            customDownloadFileNameFormat: null,
          ).toJson(),
          'id': '00000000-0000-4000-8000-00000000002c',
          'name': 'Profile A',
          'login': 'reader',
          'apiKey': 'fixture-a',
        });
        final b = BooruConfig.fromJson({
          ...a.toJson(),
          'id': '00000000-0000-4000-8000-00000000002d',
          'name': 'Profile B',
          'login': 'second',
          'apiKey': 'fixture-b',
        });
        final configs = [backend.config, a, b];
        final first = _Client(true);
        final second = _Client(false);
        final app = await HeadlessAppHarness.mount(
          tester,
          booruBackend: backend,
          viewportSize: kMobileViewport,
          runtime: backend.createRuntime(
            configs: configs,
            booruConfigRepository: MemoryBooruConfigRepository(
              configs: configs,
            ),
          ),
          additionalOverrides: [
            deterministicFaviconDioOverride(),
            deterministicImageDioOverride(),
            sankakuClientProvider.overrideWith(
              (_, auth) => auth == a.auth
                  ? first
                  : auth == b.auth
                  ? second
                  : throw StateError('Unexpected profile'),
            ),
            thumbnailActionsProvider.overrideWithValue(
              const ThumbnailActions.defaultActions(),
            ),
          ],
          appWrapper: (app) => ProviderScope(
            overrides: [toastDurationProvider.overrideWithValue(null)],
            child: app,
          ),
        );
        await app.pumpUntilFound(tester, find.byType(PostGrid));
        await app.settle(tester);
        final ref =
            tester.element(find.byType(AppNavigationShell)) as WidgetRef;
        expect(
          await ref
              .read(navigationControllerProvider.notifier)
              .selectFavoritesProfile(a.id, [a.id, b.id]),
          isTrue,
        );
        await app.settle(tester);
        final heart = find.byType(QuickFavoriteButton).hitTestable();
        final owner = tester.element(heart);
        final route = ModalRoute.of(owner)!;
        final local = Navigator.of(owner);
        final root = Navigator.of(owner, rootNavigator: true);
        final favorites = sankakuFavoritesProvider(a.auth);
        final other = sankakuFavoritesProvider(b.auth);
        final failure = find.textContaining('Failed to update favorites');
        Future<void> pick(BooruConfig profile) async {
          await tester.tap(find.byType(ProfileContextMenuButton).hitTestable());
          await app.settle(tester);
          await tester.tap(find.text(profile.name).hitTestable());
          await app.settle(tester);
          expect(
            ProviderScope.containerOf(
              tester.element(heart),
              listen: false,
            ).read(currentReadOnlyBooruConfigAuthProvider),
            profile.auth,
          );
        }

        expect(ref.read(favorites)[_id], isTrue);
        await tester.tap(heart);
        await tester.pump();
        expect(first.removed, [_id]);
        expect(ref.read(favorites)[_id], isFalse);
        switch (cover) {
          case _Cover.none:
            break;
          case _Cover.picker:
            await pick(b);
            expect(ref.read(other)[_id], isFalse);
            expect(tester.widget<QuickFavoriteButton>(heart).isFaved, isFalse);
          case _Cover.local:
            local.push(
              MaterialPageRoute<void>(
                builder: (_) => const Scaffold(body: Text('Local task')),
              ),
            );
            await app.settle(tester);
            expect(find.text('Local task'), findsOneWidget);
          case _Cover.root:
            root.push(
              MaterialPageRoute<void>(
                builder: (_) => const Scaffold(body: Text('Root task')),
              ),
            );
          case _Cover.dismissedPopup:
            root.push(
              DialogRoute<void>(
                context: owner,
                builder: (_) => const AlertDialog(),
              ),
            );
            await app.settle(tester);
            root.pop();
        }
        // A retained branch can still own its local route while hidden.
        expect(owner.mounted, isTrue);
        expect(route.isCurrent, cover != _Cover.local);
        final before = ref.read(other);
        first.result.complete(false);
        await tester.pump();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        await tester.pump(const Duration(milliseconds: 300));
        expect(ref.read(favorites)[_id], isTrue);
        expect(
          failure,
          cover == _Cover.none || cover == _Cover.dismissedPopup
              ? findsOneWidget
              : findsNothing,
        );
        await tester.pump(const Duration(seconds: 5));
        switch (cover) {
          case _Cover.picker:
            await pick(a);
          case _Cover.local:
            local.pop();
          case _Cover.root:
            root.pop();
          case _Cover.none || _Cover.dismissedPopup:
            break;
        }
        await app.settle(tester);
        expect(failure, findsNothing);
        expect(tester.widget<QuickFavoriteButton>(heart).isFaved, isTrue);
        expect(first.removed, [_id]);
        await tester.tap(heart);
        await app.settle(tester);
        expect(first.removed, [_id, _id]);
        expect(ref.read(favorites)[_id], isFalse);
        expect(second.removed, isEmpty);
        expect(second.added, isEmpty);
        expect(first.added, isEmpty);
        expect(ref.read(other), before);
        final events = app.runtime.dependencies.appLogger.logs.where(
          (e) => e.serviceName == 'Sankaku' && e.eventId == 'favorite.remove',
        );
        expect(events, hasLength(1));
        expect(events.single.sensitiveMessage, isNull);
        expect(events.single.safeMessage, contains('outcome=unconfirmed'));
      },
    );
  }
}

class _Client extends Fake implements sk.SankakuClient {
  _Client(this.favorite);
  final bool favorite;
  final result = Completer<bool>();
  final removed = <sk.SankakuId>[];
  final added = <sk.SankakuId>[];

  @override
  Future<bool> addToFavorites({required sk.SankakuId postId}) async {
    added.add(postId);
    return false;
  }

  @override
  Future<List<sk.PostDto>> getPosts({
    List<String>? tags,
    int? page = 1,
    int? limit = 60,
  }) async => [
    if (page == 1)
      sk.PostDto(
        id: _id,
        isFavorited: favorite,
        previewUrl: 'https://example.invalid/a.png',
        fileUrl: 'https://example.invalid/a.png',
      ),
  ];

  @override
  Future<bool> removeFromFavorites({required sk.SankakuId postId}) async {
    removed.add(postId);
    return removed.length == 1 ? result.future : true;
  }
}
