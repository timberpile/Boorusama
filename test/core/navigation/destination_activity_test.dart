import 'dart:async';

import 'package:boorusama/core/navigation/destination_activity.dart';
import 'package:boorusama/core/navigation/destination_id.dart';
import 'package:boorusama/core/navigation/destination_router.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

void main() {
  group('captured foreground', () {
    late NavigatorState root;
    late NavigatorState local;
    late ValueNotifier<bool> blocked;
    late bool Function() owner;
    late bool Function() nested;
    late bool Function() passive;

    Future<void> mount(WidgetTester tester) async {
      final coverage = NavigationCoverageObserver();
      final observer = DestinationRouteObserver();
      blocked = ValueNotifier(false);
      addTearDown(coverage.dispose);
      addTearDown(observer.dispose);
      addTearDown(blocked.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentDestinationRouteObserverProvider.overrideWithValue(observer),
          ],
          child: MaterialApp(
            initialRoute: 'navigation-shell',
            navigatorObservers: [coverage],
            onGenerateRoute: (settings) => MaterialPageRoute<void>(
              settings: settings,
              builder: (_) => DestinationActivityHost(
                selected: true,
                coverage: coverage,
                child: NavigationIntentScope(
                  blocked: blocked,
                  child: Navigator(
                    observers: [observer],
                    onGenerateRoute: (_) => MaterialPageRoute<void>(
                      builder: (_) => const DestinationPageActivity(
                        child: Column(
                          children: [
                            Text('owner'),
                            NavigationActivity(
                              active: true,
                              child: Text('nested'),
                            ),
                            NavigationActivity(
                              active: false,
                              child: Text('passive'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final context = tester.element(find.text('owner'));
      local = Navigator.of(context);
      root = Navigator.of(context, rootNavigator: true);
      owner = NavigationActivity.captureForeground(context);
      nested = NavigationActivity.captureForeground(
        tester.element(find.text('nested')),
      );
      passive = NavigationActivity.captureForeground(
        tester.element(find.text('passive')),
      );
      expect(owner(), isTrue);
      expect(nested(), isTrue);
      expect(passive(), isFalse);
    }

    MaterialPageRoute<void> cover() =>
        MaterialPageRoute<void>(builder: (_) => const Text('cover'));

    testWidgets(
      'a root push blocks the page and active overrides before a frame',
      (tester) async {
        await mount(tester);
        root.push(cover());
        expect(nested(), isFalse);
        expect(owner(), isFalse);
        root.pop();
        expect(owner(), isTrue);
        expect(passive(), isFalse);
      },
    );

    for (final covered in [false, true]) {
      testWidgets(
        'popup dismissal checks the route underneath before a frame (covered: $covered)',
        (tester) async {
          await mount(tester);
          if (covered) root.push(cover());
          root.push(
            DialogRoute<void>(
              context: root.context,
              builder: (_) => const AlertDialog(),
            ),
          );
          await tester.pumpAndSettle();
          expect(owner(), isFalse);
          root.pop();
          expect(owner(), !covered);
          expect(nested(), !covered);
          expect(passive(), isFalse);
        },
      );
    }

    testWidgets(
      'replacement and non-top removal keep the final cover until removed',
      (tester) async {
        await mount(tester);
        final lower = cover();
        root.push(lower);
        root.push(cover());
        await tester.pumpAndSettle();
        final replacement = MaterialPageRoute<void>(
          settings: const RouteSettings(name: 'navigation-shell'),
          builder: (_) => const Text('replacement'),
        );
        root.pushReplacement<void, void>(replacement);
        expect(owner(), isFalse);
        root.removeRoute(lower);
        expect(owner(), isFalse);
        root.removeRoute(replacement);
        expect(owner(), isTrue);
      },
    );

    testWidgets('a root Viewer owns feedback only while current', (
      tester,
    ) async {
      await mount(tester);
      root.push(
        MaterialPageRoute<void>(
          settings: const RouteSettings(name: '/details'),
          builder: (_) => const Text('Viewer'),
        ),
      );
      await tester.pumpAndSettle();
      final viewer = NavigationActivity.captureForeground(
        tester.element(find.text('Viewer')),
      );
      expect(viewer(), isTrue);
      expect(owner(), isFalse);
      root.push(cover());
      expect(viewer(), isFalse);
      root.pop();
      expect(viewer(), isTrue);
      root.pop();
      expect(viewer(), isFalse);
      expect(owner(), isTrue);
    });

    testWidgets(
      'local routes, intent, lifecycle and disposal restrict the owner',
      (tester) async {
        await mount(tester);
        local.push(cover());
        expect(owner(), isFalse);
        await tester.pumpAndSettle();
        local.pop();
        expect(owner(), isTrue);
        blocked.value = true;
        expect(owner(), isFalse);
        blocked.value = false;
        expect(owner(), isTrue);
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        final inactive = owner();
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        expect(inactive, isFalse);
        expect(owner(), isTrue);
        await tester.pumpWidget(const SizedBox());
        expect(owner(), isFalse);
        expect(nested(), isFalse);
      },
    );
  });
  testWidgets(
    'activity follows branch, local cover, root cover and app lifecycle',
    (tester) async {
      const a = DestinationId.browse('a');
      const b = DestinationId.browse('b');
      final activity = <String, bool>{};
      Widget page(String key) => DestinationPageActivity(
        child: Builder(
          builder: (context) {
            activity[key] = NavigationActivity.of(context);
            return Scaffold(body: Text(key));
          },
        ),
      );
      final coverage = NavigationCoverageObserver();
      late final DestinationRouterBinding binding;
      binding = DestinationRouterBinding(
        definitions: [
          for (final id in [a, b])
            DestinationRouteDefinition(
              id: id,
              builder: (_, _) => page(id.profileId!),
              children: [
                GoRoute(
                  path: 'child',
                  builder: (_, _) => page('${id.profileId}-child'),
                ),
              ],
            ),
        ],
        shellBuilder: (_, _, shell) => shell,
        navigatorWrapper: (_, id, selected, child) => DestinationActivityHost(
          selected: selected,
          coverage: coverage,
          child: ProviderScope(
            overrides: [
              currentDestinationRouteObserverProvider.overrideWithValue(
                binding.observerFor(id)!,
              ),
            ],
            child: child,
          ),
        ),
        ingressRoutes: [
          GoRoute(
            path: '/root-task',
            builder: (_, _) => const Scaffold(body: Text('Root task')),
          ),
        ],
      );
      final router = GoRouter.routingConfig(
        routingConfig: binding.routingConfig,
        initialLocation: a.location,
        observers: [coverage],
      );
      binding.attach(router);
      addTearDown(router.dispose);
      addTearDown(binding.dispose);
      addTearDown(coverage.dispose);
      await tester.pumpWidget(
        ProviderScope(child: MaterialApp.router(routerConfig: router)),
      );
      await tester.pumpAndSettle();
      expect(activity['a'], isTrue);
      final first = NavigationActivity.captureForeground(
        tester.element(find.text('a')),
      );
      expect(first(), isTrue);
      binding.select(b);
      await tester.pumpAndSettle();
      expect(find.text('a', skipOffstage: false), findsOneWidget);
      expect(first(), isFalse);
      expect(activity, {'a': false, 'b': true});
      unawaited(router.push('${b.location}/child'));
      await tester.pumpAndSettle();
      expect(activity['b'], isFalse);
      expect(activity['b-child'], isTrue);
      unawaited(router.push('/root-task'));
      await tester.pumpAndSettle();
      expect(activity.values, everyElement(false));
      router.pop();
      await tester.pumpAndSettle();
      expect(activity['b-child'], isTrue);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      expect(activity.values, everyElement(false));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(activity['b-child'], isTrue);
      router.pop();
      await tester.pumpAndSettle();
      expect(activity['b'], isTrue);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
