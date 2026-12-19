import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:boorusama/core/boorus/booru/types.dart';
import 'package:boorusama/core/bookmarks/src/data/hive/bookmark_hive_object.dart';
import 'package:boorusama/core/bookmarks/src/data/providers.dart';
import 'package:boorusama/core/bookmarks/src/providers/bookmark_provider.dart';
import 'package:boorusama/core/bookmarks/src/providers/recent_bookmark_groups_provider.dart';
import 'package:boorusama/core/bookmarks/src/types/bookmark_group.dart';
import 'package:boorusama/core/bookmarks/src/types/bookmark_group_repository.dart';
import 'package:boorusama/core/bookmarks/src/types/bookmark_mirror_state.dart';
import 'package:boorusama/core/bookmarks/src/types/content_group_bookmark.dart';
import 'package:boorusama/core/bookmarks/src/types/stored_group_snapshot.dart';
import 'package:boorusama/core/bookmarks/src/widgets/bookmark_group_picker.dart';
import 'package:boorusama/core/bookmarks/src/widgets/scoped_bookmark_button.dart';
import 'package:boorusama/core/cache/hive_misc_data_store.dart';
import 'package:boorusama/core/cache/misc_data_store.dart';
import 'package:boorusama/core/configs/config/types.dart';
import 'package:boorusama/core/configs/manage/providers.dart';
import 'package:boorusama/core/content/content_access_provider.dart';
import 'package:boorusama/core/content/types.dart';
import 'package:boorusama/core/hive/hive_adapters.dart';
import 'package:boorusama/core/posts/details_parts/src/toolbars/bookmark_post_button.dart';
import 'package:boorusama/core/posts/post/types.dart';
import 'package:boorusama/core/settings/providers.dart';
import 'package:boorusama/core/settings/types.dart';
import 'package:boorusama/core/themes/colors/types.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';
import 'package:oktoast/oktoast.dart';

import '../../support/fakes/bookmark_test_storage.dart';
import 'pool_bookmark_test_utils.dart';

const _parent = '11111111-1111-4111-8111-111111111111';
const _nested = '22222222-2222-4222-8222-222222222222';
const _leaf = '33333333-3333-4333-8333-333333333333';
const _other = '44444444-4444-4444-8444-444444444444';
const _received = '55555555-5555-4555-8555-555555555555';
const _publisher = '66666666-6666-4666-8666-666666666666';
const _subscription = '77777777-7777-4777-8777-777777777777';

const _trigger = Key('bookmark-trigger');
const _alternateTrigger = Key('alternate-bookmark-trigger');
const _pathKey = 'bookmarkPickerLastGroupPath';

void main() {
  setUpAll(() async {
    await ensureI18nInitialized('en-US');
    final file = File('.dart_tool/package_config.json');
    final config =
        jsonDecode(await file.readAsString()) as Map<String, dynamic>;
    final flutter = (config['packages'] as List)
        .cast<Map<String, dynamic>>()
        .singleWhere((package) => package['name'] == 'flutter');
    final fonts = file.absolute.uri
        .resolve('${flutter['rootUri']}/')
        .resolve('../../bin/cache/artifacts/material_fonts/');
    for (final (family, name) in [
      ('Roboto', 'Roboto-Regular.ttf'),
      ('MaterialIcons', 'MaterialIcons-Regular.otf'),
    ]) {
      await (FontLoader(family)..addFont(
            File.fromUri(fonts.resolve(name)).readAsBytes().then(
              ByteData.sublistView,
            ),
          ))
          .load();
    }
    await (FontLoader('packages/material_symbols_icons/MaterialSymbolsOutlined')
          ..addFont(
            rootBundle.load(
              'packages/material_symbols_icons/lib/fonts/MaterialSymbolsOutlined.ttf',
            ),
          ))
        .load();
  });

  for (final (name, size, scale, dialog, keepOpen) in [
    ('post-anchor', const Size(390, 700), 1.0, false, false),
    ('group-dialog', const Size(320, 480), 2.0, true, false),
    ('gallery-wide-dialog-keep-open', const Size(1024, 800), 1.0, true, true),
    ('gallery-anchor', const Size(320, 700), 2.0, false, false),
    for (final kind in ['post', 'group', 'gallery', 'saved-group'])
      for (final dialog in [false, true])
        if (kind != 'saved-group' || dialog)
          (
            '$kind-${dialog ? 'dialog' : 'anchor'}-keep-open',
            Size(320, dialog ? 480 : 700),
            2.0,
            dialog,
            true,
          ),
  ]) {
    testWidgets('$name remembers only explicit membership picker navigation', (
      tester,
    ) async {
      final gallery = name.startsWith('gallery');
      final postRequest = name.startsWith('post');
      final savedGroup = name.startsWith('saved-group');
      final rememberLast = keepOpen || name == 'post-anchor';
      final defaults = BooruConfig.defaultConfig(
        booruType: gallery ? BooruType.nhentai : BooruType.danbooru,
        url: gallery ? 'https://nhentai.net' : 'https://danbooru.donmai.us',
        customDownloadFileNameFormat: null,
      );
      final config = BooruConfig.fromJson({
        ...defaults.toJson(),
        'id': poolProfile,
      });
      final access = ContentAccessContext.profile(
        config: config,
        authEpoch: 1,
        policyEpoch: 1,
      );
      final draft = _nativeRecord(
        config,
        gallery ? 'gallery:70' : 'pool:70',
      );
      final (
        container,
        storage,
        request,
        recordId,
        misc,
        createContainer,
        groups,
      ) = (await tester.runAsync(
        () async {
          final directory = await Directory.systemTemp.createTemp(
            'bookmark-picker-navigation-',
          );
          Hive.init(directory.path);
          addTearDown(() async {
            await Hive.close();
            await directory.delete(recursive: true);
          });
          if (!Hive.isAdapterRegistered(4)) {
            Hive.registerAdapter(BookmarkHiveObjectAdapter());
          }
          if (!Hive.isAdapterRegistered(5)) {
            Hive.registerAdapter(BookmarkGroupHiveObjectAdapter());
          }
          final posts = await Hive.openBox<BookmarkHiveObject>('posts');
          final misc = _PickerTestPathStore(
            await Hive.openBox<String>('picker_misc'),
            Zone.current,
          );
          final storage = await BookmarkTestStorage.open(posts);
          final repository = storage.repository(posts);
          final groups = await repository.openOrganization();
          final ids = await repository.reserveIds(3);
          final post = testPoolPost(7).copyWith(id: ids[0]);
          final record = draft.copyWith(id: ids[1]);
          final itemId = postRequest ? post.id : record.id;
          final all = {post.id, if (!savedGroup) record.id};
          await repository.commitOrganization(
            records: [post, record],
            groups: [
              _group(_parent, 'Reference collection', all),
              _group(
                _nested,
                'Studies and sketches',
                {if (savedGroup) record.id},
                parent: _parent,
              ),
              _group(_leaf, 'Ink studies', all, parent: _nested),
              _group(_other, 'Reading list', all),
            ],
          );
          final shared = _group(_received, 'Received folder', {ids[2]});
          await repository.commitMirrorOrganization(
            expected: const BookmarkMirrorState.empty(),
            next: BookmarkMirrorState(
              epoch: 1,
              owners: {
                _received: BookmarkMirrorOwner(
                  publisher: _publisher,
                  source: _subscription,
                  revision: 1,
                  payloadDigest: 'a' * 64,
                  groupDigest: bookmarkMirrorGroupDigest(shared),
                ),
              },
              subscriptions: const {
                _publisher: {_subscription},
              },
            ),
            records: [
              _nativeRecord(
                config,
                'pool:71',
                engine: BooruType.danbooru,
              ).copyWith(id: ids[2]),
            ],
            groups: [shared],
          );
          await groups.rememberManualGroup(_leaf);
          await groups.rememberManualGroup(_other);
          ProviderContainer createContainer(
            _PickerTestPathStore misc, {
            bool? remember,
          }) => ProviderContainer(
            overrides: [
              ...storage.overrides,
              miscDataStoreProvider.overrideWithValue(misc),
              bookmarkRepoProvider.overrideWith((_) => repository),
              bookmarkGroupRepoProvider.overrideWith((_) => groups),
              bookmarkUrlResolverProvider.overrideWith(
                (_, _) => const DefaultImageUrlResolver(),
              ),
              booruConfigProvider.overrideWith(
                () => BooruConfigNotifier(initialConfigs: [config]),
              ),
              contentAccessContextProvider(access.key).overrideWithValue(
                access,
              ),
              settingsNotifierProvider.overrideWith(
                () => SettingsNotifier(
                  Settings.defaultSettings.copyWith(
                    keepBookmarkPickerOpen: keepOpen,
                    rememberLastBookmarkGroup: remember ?? rememberLast,
                  ),
                ),
              ),
              recentBookmarkGroupsProvider.overrideWith((ref) {
                final library = ref.watch(bookmarkProvider).requireValue;
                return Future.value([
                  ?library.groupsById[_other],
                  ?library.groupsById[_received],
                ]);
              }),
            ],
          );
          final container = createContainer(misc);
          addTearDown(container.dispose);
          await container.read(bookmarkProvider.future);
          final request = switch ((postRequest, savedGroup)) {
            (true, _) => PostBookmarkPickerRequest(
              config: config.auth,
              source: config,
              post: post.post,
            ),
            (_, true) => SavedBookmarkPickerRequest(
              config: config.auth,
              record: record,
            ),
            _ => ContentGroupBookmarkPickerRequest(
              draft: draft,
              source: config,
              access: access.key,
            ),
          };
          return (
            container,
            storage,
            request,
            itemId,
            misc,
            createContainer,
            groups,
          );
        },
      ))!;
      final notifier = container.read(bookmarkProvider.notifier);
      final initial = container.read(bookmarkProvider).requireValue;
      final originalGroups = initial.groupsById;

      final alternate = postRequest
          ? PostBookmarkPickerRequest(
              config: config.auth,
              source: config,
              post: testPoolPost(8).post,
            )
          : null;
      final trigger = _pickerTrigger(request, dialog: dialog);
      await _mount(
        tester,
        size: size,
        textScale: scale,
        brightness: dialog ? Brightness.dark : Brightness.light,
        container: container,
        body: name == 'post-anchor'
            ? Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  trigger,
                  SizedBox(
                    width: 180,
                    child: _pickerTrigger(
                      alternate!,
                      dialog: true,
                      key: _alternateTrigger,
                    ),
                  ),
                ],
              )
            : trigger,
      );

      Future<void> show([Key key = _trigger]) async {
        await tester.tap(find.byKey(key));
        await tester.pumpAndSettle();
        expect(find.byType(BookmarkGroupPicker), findsOneWidget);
      }

      Future<void> mutate(Future<void> Function() activate) async {
        await tester.runAsync(() async {
          final release = Completer<void>();
          final locked = Completer<void>();
          final lock = storage.coordinator.runExclusive(() {
            locked.complete();
            return release.future;
          });
          await locked.future;
          try {
            await activate();
          } finally {
            release.complete();
            await lock;
          }
          // Wait for the serialized write and live library publication.
          await notifier.snapshotForExport();
        });
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }

      Future<void> dismissOutside() async {
        await tester.tapAt(const Offset(6, 6));
        await tester.pumpAndSettle();
        expect(find.byType(BookmarkGroupPicker), findsNothing);
      }

      final picker = find.byType(BookmarkGroupPicker);
      final path = find.byKey(const Key('bookmark-picker-path'));
      final recent = await tester.runAsync(groups.getRecentGroupIds);
      expect(recent, [_other, _leaf]);
      await show();
      expect(path, findsNothing);
      expect(find.text('Recent'), findsOneWidget);
      expect(find.text('Received folder'), findsNothing);
      expect(misc.get(_pathKey), isNull);
      await _openGroup(tester, _parent);
      await _openGroup(tester, _nested);
      await tester.runAsync(misc.box.flush);
      const label = 'Reference collection / Studies and sketches';
      expect(tester.widget<Text>(path).data, label);
      final stored = rememberLast ? jsonEncode([_parent, _nested]) : null;
      expect(misc.get(_pathKey), stored);
      expect(misc.writes, rememberLast ? 2 : 0);
      await dismissOutside();
      await show(name == 'post-anchor' ? _alternateTrigger : _trigger);
      expect(
        container.read(bookmarkProvider).requireValue.groupsById,
        originalGroups,
      );
      expect(await tester.runAsync(groups.getRecentGroupIds), recent);
      expect(misc.get(_pathKey), stored);
      expect(misc.writes, rememberLast ? 2 : 0);
      if (!rememberLast) {
        expect(path, findsNothing);
        await dismissOutside();
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        return;
      }

      expect(tester.widget<Text>(path).data, label);
      final leaf = find.byKey(_row(_leaf));
      expect(leaf, findsOneWidget);
      if (savedGroup) {
        // Save through an ordinary child row. Membership changes are not
        // navigation and must not replace the remembered parent.
        final pickerState = tester.state(picker);
        await tester.ensureVisible(leaf);
        await tester.pumpAndSettle();
        await mutate(() => tester.tap(leaf.hitTestable()));
        expect(tester.state(picker), same(pickerState));
        expect(
          container
              .read(bookmarkProvider)
              .requireValue
              .membershipsForId(recordId),
          {_nested, _leaf},
        );
        expect(tester.widget<Text>(path).data, label);
        expect(misc.get(_pathKey), stored);
        expect(misc.writes, 2);
        dismissAllToast();
        await tester.pump(const Duration(seconds: 6));
      }

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(path).data, 'Reference collection');
      expect(misc.get(_pathKey), jsonEncode([_parent]));
      await dismissOutside();

      if (name == 'gallery-dialog-keep-open') {
        await show();
        expect(tester.widget<Text>(path).data, 'Reference collection');
        await _openGroup(tester, _nested);
        await dismissOutside();
        await tester.pumpWidget(const SizedBox.shrink());
        final reopenedBox = (await tester.runAsync(() async {
          await misc.box.close();
          await notifier.renameGroup(_nested, 'Renamed studies');
          await notifier.moveGroups({_nested}, parentGroupId: _other);
          return Hive.openBox<String>('picker_misc');
        }))!;

        Future<ProviderContainer> mountFresh({bool? remember}) async {
          final fresh = createContainer(
            _PickerTestPathStore(reopenedBox, misc.io),
            remember: remember,
          );
          addTearDown(fresh.dispose);
          await tester.runAsync(() => fresh.read(bookmarkProvider.future));
          await _mount(
            tester,
            size: size,
            textScale: scale,
            container: fresh,
            body: trigger,
          );
          await show();
          return fresh;
        }

        await mountFresh(remember: false);
        expect(path, findsNothing);
        await _openGroup(tester, _other);
        expect(reopenedBox.get(_pathKey), jsonEncode([_parent, _nested]));
        await dismissOutside();
        await tester.pumpWidget(const SizedBox.shrink());
        final restarted = await mountFresh();
        final restartedLibrary = restarted.read(bookmarkProvider.notifier);
        expect(find.text('Reading list / Renamed studies'), findsOneWidget);
        // Restoring while reopening must not write preferences.
        expect(reopenedBox.get(_pathKey), jsonEncode([_parent, _nested]));
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(tester.widget<Text>(path).data, 'Reading list');
        expect(reopenedBox.get(_pathKey), jsonEncode([_other]));
        await _openGroup(tester, _nested);
        await dismissOutside();

        // Move and delete while closed. The last explicit navigation still
        // identifies the child, but its previous parent is no longer valid.
        await tester.runAsync(
          () => restartedLibrary.moveGroups({_nested}, parentGroupId: _parent),
        );
        expect(reopenedBox.get(_pathKey), jsonEncode([_parent, _nested]));
        await tester.runAsync(() => restartedLibrary.deleteGroup(_nested));
        await show();
        expect(tester.widget<Text>(path).data, 'Reference collection');
        expect(reopenedBox.get(_pathKey), jsonEncode([_parent, _nested]));
        await dismissOutside();
        await tester.runAsync(() => restartedLibrary.deleteGroup(_parent));
        await show();
        expect(path, findsNothing);
        await dismissOutside();

        await tester.runAsync(() {
          return reopenedBox.put(_pathKey, jsonEncode([_other, _received]));
        });
        await show();
        expect(tester.widget<Text>(path).data, 'Reading list');
        expect(find.text('Received folder'), findsNothing);
        expect(reopenedBox.get(_pathKey), jsonEncode([_other, _received]));
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(path, findsNothing);
        expect(reopenedBox.get(_pathKey), '[]');
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(picker, findsNothing);
        await show();
        expect(path, findsNothing);
        await dismissOutside();
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}

ContentGroupBookmark _nativeRecord(
  BooruConfig config,
  String key, {
  BooruType? engine,
}) {
  final reference = const ContentReferenceCodec().parse(
    engine: engine ?? config.auth.booruType,
    site: Uri.parse(engine == null ? config.url : 'https://danbooru.donmai.us'),
    kind: ContentKind.group,
    sourceKey: key,
  );
  return ContentGroupBookmark(
    id: 0,
    snapshot: StoredGroupSnapshot(
      summary: ContentGroupSummary(reference: reference, title: 'Fixture $key'),
    ),
    createdAt: DateTime.utc(2026),
    observedAt: DateTime.utc(2026),
  );
}

BookmarkGroup _group(
  String id,
  String name,
  Set<int> records, {
  String? parent,
}) => BookmarkGroup(
  id: id,
  name: name,
  parentGroupId: parent,
  bookmarkIds: records,
  addedAt: {for (final id in records) id: DateTime.utc(2025)},
);

Key _row(String id) => ValueKey(('bookmark-picker-group', id));

class _PickerTestPathStore implements MiscDataStore {
  _PickerTestPathStore(this.box, this.io) : _delegate = HiveMiscDataStore(box);

  final Box<String> box;
  final Zone io;
  final HiveMiscDataStore _delegate;
  var writes = 0;

  @override
  String? get(String key) => _delegate.get(key);

  @override
  Future<void> put(String key, String value) {
    if (key == _pathKey) writes++;
    // Let Hive finish real disk I/O while the widget test pumps fake time.
    return io.run(() => _delegate.put(key, value));
  }
}

Widget _pickerTrigger(
  BookmarkPickerRequest request, {
  required bool dialog,
  Key key = _trigger,
}) {
  if (request case PostBookmarkPickerRequest(:final post, :final config)) {
    return BookmarkPostButton(
      key: key,
      post: post,
      config: config,
      menuItem: dialog,
    );
  }
  if (dialog) {
    return Builder(
      builder: (context) => TextButton(
        key: key,
        onPressed: () => showBookmarkPickerDialog(context, request: request),
        child: const Text('Bookmarks'),
      ),
    );
  }
  return ScopedBookmarkButton(
    key: key,
    request: request,
    scope: BookmarkTargetScope.group,
    label: 'Bookmarks',
  );
}

Future<void> _openGroup(WidgetTester tester, String id) async {
  final arrow = find.descendant(
    of: find.byKey(_row(id)),
    matching: find.byIcon(Icons.chevron_right),
  );
  if (arrow.hitTestable().evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      arrow,
      80,
      scrollable: find.descendant(
        of: find.byKey(const Key('bookmark-picker-hierarchy')),
        matching: find.byType(Scrollable),
      ),
    );
    await tester.pumpAndSettle();
  }
  expect(arrow.hitTestable(), findsOneWidget);
  await tester.tap(arrow);
  await tester.pumpAndSettle();
}

Future<void> _mount(
  WidgetTester tester, {
  required Size size,
  required double textScale,
  required Widget body,
  required ProviderContainer container,
  Brightness brightness = Brightness.light,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final app = BooruLocalization(
    child: MaterialApp(
      theme: ThemeData(
        brightness: brightness,
        extensions: const [KurumiExtendedColorScheme()],
      ).withBoorusamaColors(),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(textScale),
        ),
        child: KurumiTheme(
          data: KurumiThemeData.fromMaterial(Theme.of(context)),
          child: OKToast(
            textStyle: const TextStyle(
              fontFamily: 'Roboto',
              fontSize: 15,
              color: Colors.white,
            ),
            child: child!,
          ),
        ),
      ),
      home: Scaffold(
        appBar: AppBar(title: const Text('Bookmarks')),
        body: Align(
          alignment: const Alignment(0, -.55),
          child: body,
        ),
      ),
    ),
  );
  await tester.pumpWidget(
    UncontrolledProviderScope(container: container, child: app),
  );
  await tester.pumpAndSettle();
}
