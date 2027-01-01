import 'dart:async';
import 'dart:io';

import 'package:boorusama/boorus/pixiv/posts/post_codec.dart';
import 'package:boorusama/boorus/pixiv/works/work_mapper.dart';
import 'package:boorusama/boorus/pixiv/works/work_presentation.dart';
import 'package:boorusama/core/bookmarks/providers.dart';
import 'package:boorusama/core/bookmarks/src/widgets/bookmark_group_picker.dart';
import 'package:boorusama/core/bookmarks/src/widgets/bookmark_group_name_dialog.dart';
import 'package:boorusama/core/bookmarks/src/data/hive/bookmark_group_hive_object.dart';
import 'package:boorusama/core/bookmarks/src/data/hive/bookmark_hive_object.dart';
import 'package:boorusama/core/bookmarks/src/data/hive/unified_bookmark_group_repository.dart';
import 'package:boorusama/core/bookmarks/src/data/hive/unified_bookmark_repository.dart';
import 'package:boorusama/core/bookmarks/src/providers/recent_bookmark_groups_provider.dart';
import 'package:boorusama/core/bookmarks/src/services/bookmark_storage_migration.dart';
import 'package:boorusama/core/boorus/booru/types.dart';
import 'package:boorusama/core/boorus/engine/providers.dart';
import 'package:boorusama/core/boorus/engine/types.dart';
import 'package:boorusama/core/configs/manage/providers.dart';
import 'package:boorusama/core/content/content_access_provider.dart';
import 'package:boorusama/core/content/groups/group_capability.dart';
import 'package:boorusama/core/content/groups/group_source_provider.dart';
import 'package:boorusama/core/content/types.dart';
import 'package:boorusama/core/hive/hive_adapters.dart';
import 'package:boorusama/core/navigation/destination_activity.dart';
import 'package:boorusama/core/navigation/destination_router.dart';
import 'package:boorusama/core/posts/details/src/providers/media_group_provider.dart';
import 'package:boorusama/core/posts/details/src/providers/viewer_source_access_provider.dart';
import 'package:boorusama/core/posts/details/src/types/inherited_post.dart';
import 'package:boorusama/core/posts/details/src/types/post_presentation_context.dart';
import 'package:boorusama/core/posts/details/src/types/viewer_entry.dart';
import 'package:boorusama/core/posts/details/src/widgets/media_group_actions.dart';
import 'package:boorusama/core/posts/details_parts/src/toolbars/simple_post_action_toolbar.dart';
import 'package:boorusama/core/posts/post/providers.dart';
import 'package:boorusama/core/posts/post/types.dart';
import 'package:boorusama/core/settings/providers.dart';
import 'package:boorusama/core/settings/src/types/settings.dart';
import 'package:boorusama/core/themes/colors/src/colors.dart';
import 'package:boorusama/foundation/loggers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';
import 'package:oktoast/oktoast.dart';

import '../../../support/fakes/bookmark_test_storage.dart';
import 'work_test_fixtures.dart';

GroupBookmarkPresentationData bookmarkData(
  ContentAccessContext access, {
  int id = 120,
  int? pageCount = 3,
  int? page = 2,
}) {
  final dto = work(id: id, pageCount: pageCount);
  return GroupBookmarkPresentationData(
    access: access,
    summary: pixivWorkSummary(dto, access),
    details: pixivWorkDetails(dto, access),
    page: page == null ? null : pixivWorkPagePosts(dto, access)[page],
  );
}

Future<void> saveBookmark(
  WidgetTester tester,
  WorkBookmarkWidgetFixture fixture, {
  bool keepUndo = false,
}) => commitBookmarkInteraction(
  tester,
  fixture,
  () => tester.tap(
    find.byKey(ValueKey(('bookmark-picker-group', fixture.destinationId))),
  ),
  keepUndo: keepUndo,
);

Future<void> commitBookmarkInteraction(
  WidgetTester tester,
  WorkBookmarkWidgetFixture fixture,
  Future<void> Function() action, {
  bool keepUndo = false,
}) async {
  final revision = fixture.container
      .read(bookmarkProvider)
      .requireValue
      .revision;
  final completed = Completer<void>();
  final listener = fixture.container.listen(bookmarkProvider, (_, next) {
    if (!completed.isCompleted &&
        next.valueOrNull != null &&
        next.requireValue.revision != revision) {
      completed.complete();
    }
  });
  try {
    // Hive needs real I/O turns and Riverpod needs the widget binding's
    // microtasks/frames. A runAsync-only revision wait starves that binding.
    // The stopwatch is a hang guard, never a performance assertion.
    await tester.runAsync(action);
    final guard = Stopwatch()..start();
    while (!completed.isCompleted ||
        find.byType(BookmarkGroupPicker).evaluate().isNotEmpty ||
        find.byType(BookmarkGroupNameDialog).evaluate().isNotEmpty) {
      if (guard.elapsed > const Duration(seconds: 30)) {
        throw TimeoutException('Bookmark commit did not publish');
      }
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await completed.future;
  } finally {
    listener.close();
  }
  await tester.pumpAndSettle();
  if (keepUndo) return;
  dismissAllToast();
  // Advance the controlled toast clock, including a toast mounted this frame.
  await tester.pump(const Duration(seconds: 6));
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
}

class WorkBookmarkWidgetFixture {
  WorkBookmarkWidgetFixture({
    required this.container,
    required this.repository,
    required this.groups,
    required this.destinationId,
    required this.access,
    required this.current,
    required this.data,
    required this.active,
  });
  final ProviderContainer container;
  final BookmarkHiveRepository repository;
  final UnifiedBookmarkGroupRepository groups;
  final String destinationId;
  final ContentAccessContext access;
  final StateProvider<ContentAccessContext?> current;
  final ValueNotifier<GroupBookmarkPresentationData?> data;
  final ValueNotifier<bool> active;
}

/// Hive can wait on a notifier mutation admitted in the widget clock. Let both
/// that clock and real filesystem completions progress, including rejections.
Future<T> workBookmarkIO<T>(
  WidgetTester tester,
  Future<T> Function() operation,
) async {
  var completed = false;
  final pending = operation();
  unawaited(
    pending.then<void>(
      (_) => completed = true,
      onError: (Object _, StackTrace _) => completed = true,
    ),
  );
  final guard = Stopwatch()..start();
  while (!completed) {
    if (guard.elapsed > const Duration(seconds: 30)) {
      throw TimeoutException('Bookmark fixture I/O did not complete');
    }
    await tester.runAsync(() => Future<void>(() {}));
    await tester.pump();
  }
  return pending;
}

Future<WorkBookmarkWidgetFixture> mountWorkBookmarks(
  WidgetTester tester, {
  bool narrow = false,
  bool directTargets = false,
  String site = 'https://www.pixiv.net',
  ContentAccessContext? sourceAccess,
  List<Override> overrides = const [],
  Widget Function(WorkBookmarkWidgetFixture)? homeBuilder,
}) async {
  final directory = (await tester.runAsync(
    () => Directory.systemTemp.createTemp('pixiv-bookmark-ui-'),
  ))!;
  Hive.init(directory.path);
  if (!Hive.isAdapterRegistered(4)) {
    Hive.registerAdapter(BookmarkHiveObjectAdapter());
  }
  if (!Hive.isAdapterRegistered(5)) {
    Hive.registerAdapter(BookmarkGroupHiveObjectAdapter());
  }
  final access = sourceAccess ?? workAccess(site: site);
  final current = StateProvider<ContentAccessContext?>((ref) => access);
  final data = ValueNotifier<GroupBookmarkPresentationData?>(
    bookmarkData(access),
  );
  final active = ValueNotifier(true);
  final observer = DestinationRouteObserver();
  final fixture = (await tester.runAsync(() async {
    final posts = await Hive.openBox<BookmarkHiveObject>('posts');
    final legacyGroups = await Hive.openBox<BookmarkGroupHiveObject>('groups');
    final organization = await Hive.openBox<dynamic>('organization');
    final storage = await BookmarkTestStorage.open(posts);
    final repository = storage.repository(
      posts,
      postDataCodec: (_) => const PixivPostCodec(),
    );
    final reader = await BookmarkStorageMigration(
      bookmarks: repository,
      legacyGroups: legacyGroups,
      legacyOrganization: organization,
      metadata: storage.metadataBox,
    ).open();
    final groups = UnifiedBookmarkGroupRepository(
      bookmarks: repository,
      reader: reader,
    );
    final destination = await groups.createGroup('Destination');
    final container = ProviderContainer(
      overrides: [
        ...storage.overrides,
        booruEngineRegistryProvider.overrideWithValue(_CodecRegistry()),
        loggerProvider.overrideWithValue(
          ConsoleLogger(options: const ConsoleLoggerOptions.defaults()),
        ),
        postLinkGeneratorProvider.overrideWith(
          (ref, config) => const NoLinkPostLinkGenerator(),
        ),
        bookmarkRepoProvider.overrideWith((ref) => Future.value(repository)),
        bookmarkGroupRepoProvider.overrideWith((ref) => Future.value(groups)),
        bookmarkUrlResolverProvider.overrideWith(
          (ref, id) => const DefaultImageUrlResolver(),
        ),
        booruConfigProvider.overrideWith(
          () => BooruConfigNotifier(initialConfigs: [access.config!]),
        ),
        settingsNotifierProvider.overrideWith(
          () => SettingsNotifier(Settings.defaultSettings),
        ),
        contentAccessContextProvider.overrideWith((ref, key) {
          final config = ref
              .watch(booruConfigProvider)
              .where((c) => c.id == key.profileId)
              .firstOrNull;
          final value = ref.watch(current);
          return config != null && value?.key == key ? value : null;
        }),
        recentBookmarkGroupsProvider.overrideWith((ref) => Future.value([])),
        currentDestinationRouteObserverProvider.overrideWithValue(observer),
        booruGroupCapabilityProvider.overrideWith(
          (ref, engine) => createPixivGroupCapability(ref),
        ),
        viewerSourceAccessProvider.overrideWith((ref, binding) {
          final value = ref.watch(current);
          return binding.resolve(ref.watch(booruConfigProvider)) == null
              ? null
              : value;
        }),
        mediaGroupProvider.overrideWith(
          (ref, entry) => MediaGroupState(
            access: ref.watch(contentAccessContextProvider(access.key)),
            details: entry.storedDetails,
          ),
        ),
        ...overrides,
      ],
    );
    await container.read(bookmarkProvider.future);
    return WorkBookmarkWidgetFixture(
      container: container,
      repository: repository,
      groups: groups,
      destinationId: destination.id,
      access: access,
      current: current,
      data: data,
      active: active,
    );
  }))!;
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(narrow ? 320 : 400, 800);
  addTearDown(() async {
    dismissAllToast();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    fixture.container.dispose();
    data.dispose();
    active.dispose();
    // Native timeline consumers can leave Hive continuations in the widget
    // clock. Drain that clock and real I/O together before ending the test.
    await workBookmarkIO(tester, Hive.close);
    await tester.runAsync(() => directory.delete(recursive: true));
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
    tester.view.resetViewInsets();
  });
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: fixture.container,
      child: BooruLocalization(
        child: MaterialApp(
          navigatorObservers: [observer],
          theme: ThemeData(
            extensions: const [KurumiExtendedColorScheme()],
          ).withBoorusamaColors(),
          builder: (context, child) => KurumiTheme(
            data: KurumiThemeData.fromMaterial(Theme.of(context)),
            child: OKToast(
              child: MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  textScaler: TextScaler.linear(narrow ? 2 : 1),
                ),
                child: child!,
              ),
            ),
          ),
          home:
              homeBuilder?.call(fixture) ??
              Scaffold(
                body: DestinationPageActivity(
                  child: ListenableBuilder(
                    listenable: Listenable.merge([data, active]),
                    builder: (context, _) {
                      final value = data.value;
                      if (value == null) return const SizedBox.shrink();
                      final entry = GroupViewerEntry(
                        summary: value.summary,
                        storedDetails: value.details,
                        occurrenceId: value.summary.reference.identity,
                        source: ViewerSourceBinding(access.config!),
                      );
                      return NavigationActivity(
                        active: active.value && NavigationActivity.of(context),
                        child: InheritedPost(
                          presentationContext: value.page == null
                              ? null
                              : PostPresentationContext.generic(value.page!),
                          child: MediaGroupActions(
                            entry: entry,
                            child: Center(
                              child: Builder(
                                builder: (context) {
                                  if (!directTargets) {
                                    return const PixivWorkPresentation()
                                        .buildBookmarkButton(context, value);
                                  }
                                  final actions =
                                      PostActionToolbarScope.maybeOf(context);
                                  return Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      ?actions?.bookmarkButton,
                                      ?actions?.groupBookmarkButton,
                                    ],
                                  );
                                },
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return fixture;
}

class _CodecRegistry extends BooruEngineRegistry {
  @override
  BooruPostCapability<BooruPostData>? getPostCapability(BooruType type) =>
      type == BooruType.pixiv
      ? const BooruPostCapability(
          booruType: BooruType.pixiv,
          codec: PixivPostCodec(),
          presentation: GenericPostPresentation(),
        )
      : null;
}
