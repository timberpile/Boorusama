import 'dart:io';

import 'package:boorusama/core/backups/export_import/models/export_selection.dart';
import 'package:boorusama/core/backups/export_import/package/export_package_reader.dart';
import 'package:boorusama/core/backups/export_import/package/export_package_writer.dart';
import 'package:boorusama/core/backups/export_import/sources/export_import_source.dart';
import 'package:boorusama/core/backups/export_import/sources/legacy_json_source_adapter.dart';
import 'package:boorusama/core/backups/sources/json_source.dart';
import 'package:boorusama/core/backups/sources/providers.dart';
import 'package:boorusama/core/configs/config/src/data/booru_config_repository_hive.dart';
import 'package:boorusama/core/configs/config/types.dart';
import 'package:boorusama/core/settings/providers.dart';
import 'package:boorusama/core/settings/src/data/setting_repository_hive.dart';
import 'package:boorusama/core/settings/src/types/settings.dart';
import 'package:boorusama/core/settings/src/types/viewer_toolbar_layout.dart';
import 'package:boorusama/foundation/filesystem.dart';
import 'package:boorusama/foundation/info/package_info.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

import '../search/following_topics/following_topic_test_utils.dart';

class _Store implements BooruConfigRepository {
  List<BooruConfig> profiles = [];

  @override
  Future<List<BooruConfig>> getAll() async => List.of(profiles);

  @override
  Future<void> clear() async => profiles.clear();

  @override
  Future<List<BooruConfig>> addAll(List<BooruConfig> configs) async {
    profiles.addAll(configs);
    return configs;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const released = String.fromEnvironment('VOTE_RELEASE_FIXTURES');

  if (released.isNotEmpty) {
    test(
      'released Hive layouts and backup survive upgrade and re-export',
      () async {
        final output = await Directory.systemTemp.createTemp(
          'toolbar_release_',
        );
        addTearDown(() => output.delete(recursive: true));
        addTearDown(Hive.close);
        final expected = <String, List<List<String>>?>{
          'Released fixture 1': [
            ['share', 'vote', 'download', 'comments'],
            ['bookmark', 'slideshow'],
          ],
          'Released fixture 2': [
            ['favorite'],
            ['tags', 'vote', 'share', 'browser'],
          ],
          'Released fixture 3': [
            ['original'],
            ['download', 'vote', 'tags'],
          ],
          'Released fixture 4': null,
        };

        void expectLayouts(List<BooruConfig> profiles) {
          expect({
            for (final profile in profiles)
              profile.name: switch (profile.viewerConfigs?.toolbarLayout) {
                final layout? => [
                  layout.toolbar.map((id) => id.name).toList(),
                  layout.more.map((id) => id.name).toList(),
                ],
                null => null,
              },
          }, expected);
        }

        final upgraded = await Directory('${output.path}/upgrade').create();
        for (final name in ['profiles.hive', 'settings.hive']) {
          await File('$released/$name').copy('${upgraded.path}/$name');
        }
        Hive.init(upgraded.path);
        var box = await Hive.openBox<String>('profiles');
        var repository = HiveBooruConfigRepository(box: box);
        final profiles = await repository.getAll();
        expectLayouts(profiles);
        final settingsBox = await Hive.openBox<dynamic>('settings');
        final settings = await SettingsRepositoryHive(Future.value(settingsBox))
            .load()
            .run();
        expect(
          settings
              .getOrElse((error) => throw StateError('$error'))
              .reduceAnimations,
          isTrue,
        );
        await repository.addAll(profiles);
        await Hive.close();
        box = await Hive.openBox<String>('profiles');
        repository = HiveBooruConfigRepository(box: box);
        expectLayouts(await repository.getAll());
        expect(
          (await repository.getAll()).map((profile) => profile.id),
          profiles.map((profile) => profile.id),
        );
        await Hive.close();

        final imported = await Directory('${output.path}/import').create();
        Hive.init(imported.path);
        final importedBox = await Hive.openBox<String>('profiles');
        final importedSettings = await Hive.openBox<dynamic>('settings');
        final importedRepo = HiveBooruConfigRepository(box: importedBox);
        final settingsRepo = SettingsRepositoryHive(
          Future.value(importedSettings),
        );
        final harness = FollowingTopicHarness(
          profileRepository: importedRepo,
          overrides: [
            settingsRepoProvider.overrideWithValue(settingsRepo),
            appVersionProvider.overrideWithValue(null),
            appFileSystemProvider.overrideWithValue(const IoFileSystem()),
          ],
        );
        addTearDown(harness.dispose);
        final source = harness.container.read(booruConfigsBackupSourceProvider);
        final settingsSource = harness.container.read(
          settingsBackupSourceProvider,
        );
        final staged = await const ExportPackageReader(fs: IoFileSystem())
            .stage('$released/released.bsexport');
        addTearDown(staged.dispose);
        await (await source.capabilities.file!.prepareImport(
          staged.pathFor('sources/profiles/data.json'),
          null,
        )).executeImport();
        await (await settingsSource.capabilities.file!.prepareImport(
          staged.pathFor('sources/settings/data.json'),
          null,
        )).executeImport();
        expectLayouts(await importedRepo.getAll());
        expect(
          harness.container.read(settingsNotifierProvider).reduceAnimations,
          isTrue,
        );
        expect(
          (await settingsRepo.load().run())
              .getOrElse((error) => throw StateError('$error'))
              .reduceAnimations,
          isTrue,
        );

        final exporter = FollowingTopicHarness(
          profiles: await importedRepo.getAll(),
          settings: harness.container.read(settingsNotifierProvider),
          overrides: [
            appVersionProvider.overrideWithValue(null),
            appFileSystemProvider.overrideWithValue(const IoFileSystem()),
          ],
        );
        addTearDown(exporter.dispose);
        final snapshots = [
          for (final (id, backupSource)
              in <(String, JsonBackupSource<dynamic>)>[
                (
                  'profiles',
                  exporter.container.read(booruConfigsBackupSourceProvider),
                ),
                (
                  'settings',
                  exporter.container.read(settingsBackupSourceProvider),
                ),
              ])
            await LegacyJsonSourceAdapter(source: backupSource).capture(
              ExportSourceRequest(
                selection: ExportNodeSelection.leaf(id),
                includeCredentials: false,
              ),
            ),
        ];
        final reexported = await const ExportPackageWriter(fs: IoFileSystem())
            .write(
              ExportPackageBuild(
                createdAt: DateTime.utc(2026, 12, 8),
                appVersion: '4.6.3',
                sources: [
                  for (final snapshot in snapshots) snapshot.toPackageBuild(),
                ],
              ),
              '${output.path}/candidate.bsexport',
            );
        final roundTrip = await const ExportPackageReader(fs: IoFileSystem())
            .stage(reexported);
        addTearDown(roundTrip.dispose);
        await (await source.capabilities.file!.prepareImport(
          roundTrip.pathFor('sources/profiles/data.json'),
          null,
        )).executeImport();
        expectLayouts(await importedRepo.getAll());
        await Hive.close();
        final reopened = await Hive.openBox<String>('profiles');
        expectLayouts(await HiveBooruConfigRepository(box: reopened).getAll());
      },
    );
  }

  test(
    'each toolbar layout survives profile bsexport and persisted import',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'toolbar_backup_',
      );
      addTearDown(() => directory.delete(recursive: true));
      final first = ViewerToolbarLayout(
        toolbar: const [
          ViewerToolbarAction.favorite,
          ViewerToolbarAction.bookmark,
        ],
      );
      final second = ViewerToolbarLayout(
        toolbar: const [ViewerToolbarAction.share],
      );
      final firstProfile = testProfile.copyWith(
        name: 'First profile',
        viewerConfigs: () =>
            ViewerConfigs.undefined().copyWith(toolbarLayout: () => first),
      );
      final secondProfile = otherTestProfile.copyWith(
        name: 'Second profile',
        viewerConfigs: () =>
            ViewerConfigs.undefined().copyWith(toolbarLayout: () => second),
      );
      final store = _Store();
      final harness = FollowingTopicHarness(
        profiles: [firstProfile, secondProfile],
        profileRepository: store,
        overrides: [
          appVersionProvider.overrideWithValue(null),
          appFileSystemProvider.overrideWithValue(const IoFileSystem()),
        ],
      );
      addTearDown(harness.dispose);
      final source = harness.container.read(booruConfigsBackupSourceProvider);
      final snapshot = await LegacyJsonSourceAdapter(source: source).capture(
        const ExportSourceRequest(
          selection: ExportNodeSelection.leaf('profiles'),
          includeCredentials: false,
        ),
      );
      final path = await const ExportPackageWriter(fs: IoFileSystem()).write(
        ExportPackageBuild(
          createdAt: DateTime.utc(2026, 10, 29),
          appVersion: '4.8.1',
          sources: [snapshot.toPackageBuild()],
        ),
        '${directory.path}/toolbar.bsexport',
      );
      final staged = await const ExportPackageReader(fs: IoFileSystem())
          .stage(path);
      addTearDown(staged.dispose);
      final preparation = await source.capabilities.file!.prepareImport(
        staged.pathFor('sources/profiles/data.json'),
        null,
      );
      await preparation.executeImport();
      final restored = {
        for (final profile in store.profiles)
          profile.id: profile.viewerConfigs?.toolbarLayout,
      };
      expect(restored, {firstProfile.id: first, secondProfile.id: second});
    },
  );
}
