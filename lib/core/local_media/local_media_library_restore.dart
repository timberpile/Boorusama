part of 'local_media_library.dart';

enum LocalMediaRestoreMode { merge, replace }

typedef LocalMediaRestorePreview = ({
  int existing,
  int added,
  int repaired,
  int removed,
  int mergeDiskBytes,
});

extension LocalMediaRestore on LocalMediaLibrary {
  Future<LocalMediaRestorePreview> previewBackupRestore(
    LocalMediaBackupInventory inventory,
  ) async {
    var existing = 0;
    var added = 0;
    var repaired = 0;
    var bytes = 0;
    for (final entry in inventory.entries) {
      final row = _row(entry.reference);
      if (row == null) {
        added++;
        bytes += entry.size;
      } else {
        existing++;
        if (row['damaged'] == 1 ||
            await _completeFile(entry.reference, row) == null) {
          repaired++;
          bytes += entry.size;
        }
      }
    }
    final count =
        _db.select('SELECT COUNT(*) AS n FROM media').single['n'] as int;
    return (
      existing: existing,
      added: added,
      repaired: repaired,
      removed: count - existing,
      mergeDiskBytes: bytes,
    );
  }

  /// Prepare the media checkpoint under the package transaction so retirement
  /// removes the staged data and any previous library only after commit.
  Future<LocalMediaRestoreCheckpoint> prepareBackupRestore({
    required String journalPath,
    required LocalMediaRestoreMode mode,
    required File database,
    required LocalMediaBackupInventory inventory,
    required Future<void> Function(LocalMediaBackupEntry, File) extract,
    required void Function() checkCancelled,
    void Function(int completed, int total)? onProgress,
  }) async {
    if (mode == LocalMediaRestoreMode.replace) _hasDevelopmentTable(_db);
    final work = _restoreWork(journalPath);
    final stage = Directory(p.join(work.path, 'candidate'));
    await stage.create(recursive: true);

    final source = LocalMediaBackupInventory._open(database);
    try {
      final added = <LocalMediaBackupEntry>[];
      final repaired = <LocalMediaBackupEntry>[];
      final files = <String>[];
      var processed = 0;
      for (final entry in inventory.entries) {
        checkCancelled();
        if (mode == LocalMediaRestoreMode.replace) {
          added.add(entry);
          files.add(entry.relativePath);
        } else {
          final row = _row(entry.reference);
          if (row != null &&
              (row['md5'] != entry.md5 ||
                  row['byte_size'] != entry.size ||
                  row['format'] != entry.format.name)) {
            throw const FormatException('Conflicting Local Media metadata');
          }
          if (row == null ||
              row['damaged'] == 1 ||
              await _completeFile(entry.reference, row) == null) {
            final target = backupMediaFile(entry);
            final type = FileSystemEntity.typeSync(
              target.path,
              followLinks: false,
            );
            if (type == FileSystemEntityType.notFound) {
              files.add(entry.relativePath);
            } else if (type != FileSystemEntityType.file ||
                await target.length() != entry.size ||
                !await _matchesHash(target, entry.reference)) {
              throw const FormatException(
                'A Local Media path has conflicting bytes',
              );
            }
            (row == null ? added : repaired).add(entry);
          }
        }
        onProgress?.call(++processed, inventory.entries.length);
      }

      final toExtract = files.toSet();
      final checked = [...added, ...repaired];
      var extracted = 0;
      for (final entry in checked) {
        checkCancelled();
        // Verify all incoming additions and repairs, including a match with
        // an existing orphan at the canonical path.
        final staged = File(p.join(stage.path, entry.relativePath));
        await staged.parent.create(recursive: true);
        await extract(entry, staged);
        if (!toExtract.contains(entry.relativePath)) await staged.delete();
        onProgress?.call(++extracted, checked.length);
      }

      String? digest;
      if (mode == LocalMediaRestoreMode.replace) {
        await Directory(p.join(stage.path, 'staging')).create();
        final candidate = sqlite3.open(p.join(stage.path, 'library.db'));
        try {
          candidate.execute('PRAGMA foreign_keys = ON');
          candidate.execute('PRAGMA synchronous = FULL');
          candidate.execute('BEGIN IMMEDIATE');
          candidate.execute(LocalMediaLibrary._schema);
          candidate.execute(LocalMediaLibrary._matchSchema);
          candidate.userVersion = LocalMediaLibrary.schemaVersion;
          _copyBackupMetadata(source, candidate, added, preserveIds: true);
          final sequence = source
              .select("SELECT seq FROM sqlite_sequence WHERE name = 'media'")
              .firstOrNull;
          if (sequence != null) {
            candidate.execute(
              "DELETE FROM sqlite_sequence WHERE name = 'media'",
            );
            candidate.execute(
              "INSERT INTO sqlite_sequence VALUES ('media', ?)",
              [sequence['seq']],
            );
          }
          candidate.execute('COMMIT');
        } finally {
          candidate.close();
        }
        await syncPosixPathAsync(
          p.join(stage.path, 'library.db'),
          readWrite: true,
        );
        await _syncMediaDirectories(stage, files);
        await LocalMediaLibrary._fs.syncDirectory(
          p.join(stage.path, 'staging'),
        );
        await LocalMediaLibrary._fs.syncDirectory(stage.path);
      } else if (added.isNotEmpty || repaired.isNotEmpty) {
        // Recovery uses the staged file's presence to distinguish a planned
        // move from one that reached the live library.
        await _syncMediaDirectories(stage, files);
        final before = File(p.join(work.path, 'previous.db'));
        await snapshotForBackup(before, forRollback: true);
        await syncPosixPathAsync(before.path, readWrite: true);
        digest = (await sha256.bind(before.openRead()).first).toString();
      }
      checkCancelled();
      await LocalMediaLibrary._fs.syncDirectory(work.path);
      final checkpoint = LocalMediaRestoreCheckpoint._(
        mode: mode,
        work: work,
        files: files,
        digest: digest,
        added: added,
        repaired: repaired,
        source: database,
      );
      await File(journalPath).writeAsString(checkpoint._encode(), flush: true);
      return checkpoint;
    } finally {
      source.close();
    }
  }

  Future<void> applyBackupRestore(
    LocalMediaRestoreCheckpoint checkpoint,
  ) async {
    final stage = Directory(p.join(checkpoint.work.path, 'candidate'));
    if (checkpoint.mode == LocalMediaRestoreMode.replace) {
      final previous = Directory(p.join(checkpoint.work.path, 'previous'));
      _swapBackupRoot(stage, previous);
      return;
    }
    if (checkpoint.digest == null) return;

    for (final path in checkpoint.files) {
      final destination = File(p.join(_root.path, path));
      if (FileSystemEntity.typeSync(destination.path, followLinks: false) !=
          FileSystemEntityType.notFound) {
        throw const FormatException('Local Media changed during restore');
      }
      await destination.parent.create(recursive: true);
      await File(p.join(stage.path, path)).rename(destination.path);
    }
    await _syncMediaDirectories(_root, checkpoint.files);
    await _syncMediaDirectories(stage, checkpoint.files);
    final source = LocalMediaBackupInventory._open(checkpoint.source!);
    try {
      _transaction(() {
        _copyBackupMetadata(source, _db, checkpoint.added, preserveIds: false);
        for (final entry in checkpoint.repaired) {
          _db.execute('UPDATE media SET damaged = 0 WHERE sha256 = ?', [
            entry.reference.sha256,
          ]);
        }
      });
    } finally {
      source.close();
    }
  }

  void _swapBackupRoot(Directory stage, Directory previous) {
    // All candidate IO and validation precedes this section. Synchronous
    // renames and reopen keep other Dart readers away from the closed handle.
    _closeForBackupSwap();
    try {
      _renameBackupDirectory(_root, previous);
      _renameBackupDirectory(stage, _root);
      _reopenAfterBackupSwap();
    } catch (_) {
      if (previous.existsSync()) {
        if (_root.existsSync()) {
          _renameBackupDirectory(
            _root,
            Directory(p.join(previous.parent.path, 'rejected')),
          );
        }
        _renameBackupDirectory(previous, _root);
      }
      _reopenAfterBackupSwap();
      rethrow;
    }
  }

  void _closeForBackupSwap() {
    if (_closedForBackupSwap) return;
    _db.close();
    _closedForBackupSwap = true;
  }

  void _reopenAfterBackupSwap() {
    _db = _openBackupRoot(_root);
    _closedForBackupSwap = false;
  }

  Future<void> recoverBackupRestore(String journalPath) =>
      _mutate(() => rollbackBackupRestore(journalPath));

  Future<void> rollbackBackupRestore(String journalPath) =>
      rollbackLocalMediaBackup(journalPath, _root, library: this);
}

final class LocalMediaRestoreCheckpoint {
  const LocalMediaRestoreCheckpoint._({
    required this.mode,
    required this.work,
    required this.files,
    required this.digest,
    this.added = const [],
    this.repaired = const [],
    this.source,
  });

  final LocalMediaRestoreMode mode;
  final Directory work;
  final List<String> files;
  final String? digest;
  final List<LocalMediaBackupEntry> added;
  final List<LocalMediaBackupEntry> repaired;
  final File? source;

  String _encode() => jsonEncode({
    'version': 1,
    'mode': mode.name,
    if (mode == LocalMediaRestoreMode.merge) 'files': files,
    'previousDatabaseSha256': digest,
  });

  static Future<LocalMediaRestoreCheckpoint> _read(String path) async {
    final data =
        jsonDecode(await File(path).readAsString()) as Map<String, dynamic>;
    final mode = LocalMediaRestoreMode.values.byName(data['mode'] as String);
    final files = (data['files'] as List<dynamic>? ?? const []).cast<String>();
    final digest = data['previousDatabaseSha256'] as String?;
    final filePattern = RegExp(
      r'^media/([a-f0-9]{2})/([a-f0-9]{64})\.(jpg|png|webp|gif|mp4|webm)$',
    );
    if (data['version'] != 1 ||
        files.length > localMediaBackupMaxItems ||
        files.toSet().length != files.length ||
        files.any((path) {
          final match = filePattern.firstMatch(path);
          return match == null || !match[2]!.startsWith(match[1]!);
        }) ||
        (mode == LocalMediaRestoreMode.replace &&
            (files.isNotEmpty || digest != null)) ||
        (digest == null && files.isNotEmpty) ||
        (digest != null && !RegExp(r'^[a-f0-9]{64}$').hasMatch(digest))) {
      throw const FormatException('Invalid Local Media rollback checkpoint');
    }
    return LocalMediaRestoreCheckpoint._(
      mode: mode,
      work: _restoreWork(path),
      files: files,
      digest: digest,
    );
  }
}

/// Can recover an interrupted swap before the library provider opens.
Future<void> rollbackLocalMediaBackup(
  String journalPath,
  Directory root, {
  LocalMediaLibrary? library,
}) async {
  final checkpoint = await LocalMediaRestoreCheckpoint._read(journalPath);
  if (checkpoint.mode == LocalMediaRestoreMode.replace) {
    final previous = Directory(p.join(checkpoint.work.path, 'previous'));
    if (!previous.existsSync()) {
      if (library != null && library._closedForBackupSwap) {
        library._reopenAfterBackupSwap();
      }
      return;
    }
    library?._closeForBackupSwap();
    try {
      if (root.existsSync()) {
        _renameBackupDirectory(
          root,
          Directory(p.join(checkpoint.work.path, 'rejected')),
        );
      }
      _renameBackupDirectory(previous, root);
    } finally {
      library?._reopenAfterBackupSwap();
    }
    return;
  }
  if (checkpoint.digest == null) return;

  final snapshot = File(p.join(checkpoint.work.path, 'previous.db'));
  if ((await sha256.bind(snapshot.openRead()).first).toString() !=
      checkpoint.digest) {
    throw const FormatException(
      'Local Media rollback snapshot failed verification',
    );
  }
  final from = LocalMediaBackupInventory._open(snapshot);
  final to = library?._db ?? _openBackupRoot(root);
  try {
    await from.backup(to, nPage: -1).drain<void>();
  } finally {
    from.close();
    if (library == null) to.close();
  }
  final stage = p.join(checkpoint.work.path, 'candidate');
  for (final path in checkpoint.files) {
    if (File(p.join(stage, path)).existsSync()) continue;
    final file = File(p.join(root.path, path));
    if (file.existsSync()) await file.delete();
  }
  await _syncMediaDirectories(root, checkpoint.files);
}

Directory _restoreWork(String journalPath) =>
    Directory(p.join(p.dirname(journalPath), 'local-media-work'));

void _renameBackupDirectory(Directory from, Directory to) {
  // Both locations are in the app's private data volume. A failed rename
  // aborts publication rather than copying and exposing a partial directory.
  from.renameSync(to.path);
  syncPosixPath(from.parent.path);
  if (from.parent.path != to.parent.path) syncPosixPath(to.parent.path);
}

Database _openBackupRoot(Directory root) {
  final path = p.join(root.path, 'library.db');
  final database = sqlite3.open(path, mode: OpenMode.readWrite);
  try {
    database.execute('PRAGMA foreign_keys = ON');
    database.execute('PRAGMA synchronous = FULL');
    if (database.userVersion != LocalMediaLibrary.schemaVersion) {
      throw const FormatException('Invalid Local Media library after restore');
    }
    return database;
  } catch (_) {
    database.close();
    rethrow;
  }
}

Future<void> _syncMediaDirectories(
  Directory root,
  Iterable<String> files,
) async {
  final parents = files
      .map((path) => p.dirname(p.join(root.path, path)))
      .toSet();
  for (final parent in parents) {
    if (Directory(parent).existsSync()) {
      await LocalMediaLibrary._fs.syncDirectory(parent);
    }
  }
  final media = p.join(root.path, 'media');
  if (Directory(media).existsSync()) {
    await LocalMediaLibrary._fs.syncDirectory(media);
  }
  await LocalMediaLibrary._fs.syncDirectory(root.path);
}

void _copyBackupMetadata(
  Database from,
  Database to,
  List<LocalMediaBackupEntry> entries, {
  required bool preserveIds,
}) {
  const columns = [
    'sha256',
    'md5',
    'format',
    'mime',
    'relative_path',
    'byte_size',
    'width',
    'height',
    'duration_ms',
    'imported_at',
    'created_at',
    'rating',
    'source',
    'source_md5',
    'editor_made',
    'damaged',
    'metadata_revision',
  ];
  final mediaColumns = [if (preserveIds) 'id', ...columns];
  final item = from.prepare(
    'SELECT ${mediaColumns.join(', ')} FROM media WHERE id = ?',
  );
  final insert = to.prepare(
    'INSERT INTO media (${mediaColumns.join(', ')}) VALUES (${List.filled(mediaColumns.length, '?').join(', ')})',
  );
  final relationColumns = {
    'media_tag': ['name', 'category'],
    if (LocalMediaBackupInventory._hasLinks(from))
      'media_original_link': ['uri'],
    'media_exact_match': [
      'type_id',
      'booru_id',
      'host',
      'profile_id',
      'post_id',
    ],
    'media_similar_match': [
      'type_id',
      'booru_id',
      'host',
      'profile_id',
      'post_id',
      'score',
    ],
  };
  final relations = [
    for (final entry in relationColumns.entries)
      (
        entry.value,
        from.prepare(
          'SELECT ${entry.value.join(', ')} FROM ${entry.key} WHERE media_id = ?',
        ),
        to.prepare(
          'INSERT INTO ${entry.key} (media_id, ${entry.value.join(', ')}) '
          'VALUES (${List.filled(entry.value.length + 1, '?').join(', ')})',
        ),
      ),
  ];
  try {
    for (final entry in entries) {
      final row = item.select([entry.id]).single;
      insert.execute([for (final column in mediaColumns) row[column]]);
      final id = preserveIds ? entry.id : to.lastInsertRowId;
      for (final (columns, read, write) in relations) {
        final cursor = read.selectCursor([entry.id]);
        while (cursor.moveNext()) {
          write.execute([
            id,
            for (final column in columns) cursor.current[column],
          ]);
        }
      }
    }
  } finally {
    item.close();
    insert.close();
    for (final (_, read, write) in relations) {
      read.close();
      write.close();
    }
  }
}
