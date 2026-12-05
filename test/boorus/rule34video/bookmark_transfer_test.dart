import 'dart:convert';
import 'dart:io';

import 'package:booru_clients/rule34video.dart';
import 'package:boorusama/boorus/rule34video/posts.dart';
import 'package:boorusama/boorus/rule34video/rule34video.dart';
import 'package:boorusama/core/backups/export_import/export/export_flow_notifier.dart';
import 'package:boorusama/core/backups/export_import/export/export_service.dart';
import 'package:boorusama/core/backups/export_import/import/import_flow_notifier.dart';
import 'package:boorusama/core/backups/export_import/models/export_selection.dart';
import 'package:boorusama/core/backups/export_import/package/bookmark_transfer_format.dart';
import 'package:boorusama/core/backups/export_import/package/export_package_reader.dart';
import 'package:boorusama/core/backups/sources/bookmark_backup_data.dart';
import 'package:boorusama/core/backups/sources/providers.dart';
import 'package:boorusama/core/backups/types/backup_registry.dart';
import 'package:boorusama/core/bookmarks/providers.dart';
import 'package:boorusama/core/bookmarks/src/data/hive/bookmark_group_repository_factory_hive.dart';
import 'package:boorusama/core/bookmarks/src/data/hive/factory.dart';
import 'package:boorusama/core/bookmarks/types.dart';
import 'package:boorusama/core/boorus/booru/types.dart';
import 'package:boorusama/core/boorus/engine/providers.dart';
import 'package:boorusama/core/boorus/engine/types.dart';
import 'package:boorusama/core/configs/config/src/data/booru_config_repository_hive.dart';
import 'package:boorusama/core/configs/config/types.dart';
import 'package:boorusama/core/configs/manage/providers.dart';
import 'package:boorusama/core/debug/src/logging/app_logger.dart';
import 'package:boorusama/core/hive/hive_adapters.dart';
import 'package:boorusama/core/posts/post/types.dart';
import 'package:boorusama/core/settings/providers.dart';
import 'package:boorusama/core/settings/types.dart';
import 'package:boorusama/foundation/data_mutation_coordinator.dart';
import 'package:boorusama/foundation/filesystem.dart';
import 'package:boorusama/foundation/info/package_info.dart';
import 'package:boorusama/foundation/loggers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

const _videoId = 41;
const _detailPath = '/video/41/still-life/';
const _title = 'Still life study';
final _profile = BooruConfig.fromJson({
  ...BooruConfig.defaultConfig(
    booruType: BooruType.rule34video,
    url: rule34VideoSite.toString(),
    customDownloadFileNameFormat: null,
  ).toJson(),
  'id': '550e8400-e29b-41d4-a716-446655440167',
});
final _poster = rule34VideoSite.resolve('/contents/41/still-life.jpg');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'a listing bookmark survives a slug change, cold opens, and normal transfer',
    () async {
      final work = await Directory.systemTemp.createTemp(
        'rule34video-bookmark-',
      );
      addTearDown(() => work.delete(recursive: true));
      final original = await Directory('${work.path}/original').create();
      final restored = await Directory('${work.path}/restored').create();

      final savedId = await _withLibrary(original, (container) async {
        await _save(container, _listingPost(_detailPath));
        return (await _saved(container)).id;
      });

      final archive = await _withLibrary(original, (container) async {
        expect((await _saved(container)).id, savedId);
        return container
            .read(exportServiceProvider)
            .createPackage(
              ExportRequest(
                selection: ExportSelection.custom(const {
                  'bookmarks': ExportNodeSelection.all('bookmarks'),
                }),
                outputPath: '${work.path}/one-video',
              ),
            );
      });
      final package = await ExportPackageReader(fs: _FileSystem(work.path))
          .stage(archive);
      try {
        final manifest = package.manifest.sources.single;
        final paths = bookmarkTransferParts(manifest)!;
        final exported = await File(
          package.pathFor(paths[BookmarkTransferTable.bookmarks]!.single.path),
        ).readAsLines();
        expect(exported, hasLength(1));
        final record = jsonDecode(exported.single) as Map<String, dynamic>;
        final snapshot = StoredPostSnapshot.fromJson(
          record['snapshot'] as Map<String, dynamic>,
        );
        expect(snapshot.custom, {'title': _title, 'detailPath': _detailPath});
        expect(snapshot.common['videoUrl'], '');
        expect(snapshot.common['originalImageUrl'], '');
        expect(exported.single, isNot(contains('/get_file/')));
      } finally {
        await package.dispose();
      }

      final restoredId = await _withLibrary(restored, (container) async {
        final subscription = container.listen(importFlowProvider, (_, _) {});
        try {
          final flow = container.read(importFlowProvider.notifier);
          await flow.load(archive);
          final review = container.read(importFlowProvider);
          expect(
            review.status,
            ImportFlowStatus.review,
            reason: '${review.error}',
          );
          expect(
            review.preflight?.isValid,
            isTrue,
            reason: '${review.preflight?.errors}',
          );
          await flow.apply(null);
          final applied = container.read(importFlowProvider);
          expect(
            applied.status,
            ImportFlowStatus.complete,
            reason: '${applied.error}',
          );
          return (await _saved(container)).id;
        } finally {
          subscription.close();
        }
      });
      await _withLibrary(restored, (container) async {
        expect((await _saved(container)).id, restoredId);
        await _save(container, _listingPost('/video/41/renamed-still-life/'));
        final library = await container.read(bookmarkProvider.future);
        expect(library.items.single.id, restoredId);
      });
    },
  );

  test(
    'the published v6 archive still decodes a common v2 Post snapshot',
    () async {
      final work = await Directory.systemTemp.createTemp(
        'rule34video-release-',
      );
      addTearDown(() => work.delete(recursive: true));
      // Original synthetic bytes from the v4.6.1-timberpile.4 fixture writer at
      // 45f3df6c3b2e2c977480b5ac3f3aef415765d218. Its BookmarkBackupCodec and
      // StoredPostCodec match the published source.
      final package = await ExportPackageReader(fs: _FileSystem(work.path))
          .stage('test/boorus/rule34video/fixtures/released-v6.bsexport');
      try {
        expect(package.manifest.sources.single.schemaVersion, 6);
        final payload = jsonDecode(
          await File(package.pathFor('sources/bookmarks/data.json'))
              .readAsString(),
        ) as Map<String, dynamic>;
        final record = (payload['data'] as List)
            .whereType<Map<String, dynamic>>()
            .singleWhere((record) => record['postId'] == 7);
        final snapshot = StoredPostSnapshot.fromJson(
          record['snapshot'] as Map<String, dynamic>,
        );
        expect(snapshot.common['schemaVersion'], 2);
        final decoded = const StoredPostCodec().decode(snapshot);
        expect(decoded, isA<StoredPostDecodeSuccess>());
        final post = (decoded as StoredPostDecodeSuccess).post;
        expect(post.id, 7);
        expect(post.origin.sourceHost, 'source.example.test');
      } finally {
        await package.dispose();
      }
    },
  );
}

Post _listingPost(String detailPath) => rule34VideoPostFromItem(
  Rule34VideoItem(
    id: _videoId,
    detailPath: detailPath,
    title: _title,
    thumbnail: _poster,
    durationSeconds: 65,
    thumbnailAspectRatio: 16 / 9,
  ),
  profileId: _profile.id,
);

Future<void> _save(ProviderContainer container, Post post) => container
    .read(bookmarkProvider.notifier)
    .addBookmark(
      _profile.auth,
      post,
      onError: () => fail('Could not save Rule34Video bookmark'),
    );

Future<PostBookmark> _saved(ProviderContainer container) async {
  final library = await container.read(bookmarkProvider.future);
  final saved = library.items.single;
  expect(
    saved.uniqueId,
    BookmarkIdentity(site: 'rule34video.com', postKey: 'id:41'),
  );
  expect(saved.snapshot.common['schemaVersion'], 2);
  expect(saved.snapshot.codecVersion, Rule34VideoPostData.version);
  expect(
    saved.post.booruData,
    const Rule34VideoPostData(title: _title, detailPath: _detailPath),
  );
  expect(saved.post.isVideo, isTrue);
  expect(saved.post.duration, 65);
  expect(saved.post.thumbnailImageUrl, _poster.toString());
  expect(saved.post.videoUrl, isEmpty);
  expect(library.membershipsForId(saved.id), {defaultBookmarkGroupId});
  return saved;
}

Future<T> _withLibrary<T>(
  Directory directory,
  Future<T> Function(ProviderContainer) operation,
) async {
  Hive.init(directory.path);
  if (!Hive.isAdapterRegistered(4)) {
    Hive.registerAdapter(BookmarkHiveObjectAdapter());
  }
  if (!Hive.isAdapterRegistered(5)) {
    Hive.registerAdapter(BookmarkGroupHiveObjectAdapter());
  }
  final profiles = HiveBooruConfigRepository(
    box: await Hive.openBox<String>('booru_configs'),
  );
  final container = ProviderContainer(
    overrides: [
      loggerProvider.overrideWithValue(AppLogger()),
      dataMutationCoordinatorProvider.overrideWithValue(
        DataMutationCoordinator(),
      ),
      booruEngineRegistryProvider.overrideWith((ref) {
        final components = createRule34video();
        return BooruEngineRegistry()..register(
          BooruType.rule34video,
          BooruEngine(
            booru: components.parser.parse(),
            builder: components.createBuilder(),
            repository: components.createRepository(ref),
          ),
        );
      }),
      bookmarkRepositoryFactoryProvider.overrideWithValue(
        const HiveBookmarkRepositoryFactory(),
      ),
      bookmarkGroupRepositoryFactoryProvider.overrideWithValue(
        const HiveBookmarkGroupRepositoryFactory(),
      ),
      bookmarkUrlResolverProvider.overrideWith(
        (_, _) => const DefaultImageUrlResolver(),
      ),
      booruConfigRepoProvider.overrideWithValue(profiles),
      booruConfigProvider.overrideWith(
        () => BooruConfigNotifier(initialConfigs: [_profile]),
      ),
      appFileSystemProvider.overrideWithValue(_FileSystem(directory.path)),
      appVersionProvider.overrideWithValue(null),
      settingsNotifierProvider.overrideWith(
        () => _SettingsNotifier(Settings.defaultSettings),
      ),
      backupRegistryProvider.overrideWith(
        (ref) => BackupRegistry()
          ..register(ref.read(bookmarksBackupSourceProvider))
          ..register(ref.read(booruConfigsBackupSourceProvider)),
      ),
      exportImportSourcesProvider.overrideWith(
        (ref) => [
          BookmarkPackageSource(
            source: ref.read(bookmarksBackupSourceProvider),
            descriptor: const ExportSelectionDescriptor.collection(
              id: 'bookmarks',
            ),
            scopeBuilder: (_) => const BookmarkExportScope.all(),
          ),
        ],
      ),
    ],
  );
  try {
    return await operation(container);
  } finally {
    container.dispose();
    await Hive.close();
  }
}

final class _FileSystem extends IoFileSystem {
  const _FileSystem(this.root);

  final String root;

  @override
  Future<String> getAppStoragePath() async => root;

  @override
  Future<String?> getTemporaryPath() async => null;

  @override
  Future<String> createTempDirectory(String prefix) async =>
      (await Directory(root).createTemp(prefix)).path;
}

final class _SettingsNotifier extends SettingsNotifier {
  _SettingsNotifier(super.initialSettings);
}
