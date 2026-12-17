part of 'local_media_library.dart';

const localMediaBackupSourceId = 'local_media';
const localMediaBackupSourceVersion = 2;
const localMediaBackupPrefix = 'sources/local_media/';
const localMediaBackupDatabasePath = '${localMediaBackupPrefix}library.db';
const localMediaBackupMaxItems = 100000;
const localMediaBackupMaxDatabase = 512 * 1024 * 1024;

final class LocalMediaBackupEntry {
  const LocalMediaBackupEntry(
    this.id,
    this.reference,
    this.format,
    this.md5,
    this.size,
  );

  final int id;
  final LocalMediaReference reference;
  final LocalMediaFormat format;
  final String md5;
  final int size;

  String get relativePath => LocalMediaLibrary._relativePath(reference, format);
  String get archivePath => '$localMediaBackupPrefix$relativePath';
}

/// An incoming database is only used as data. Live databases use the
/// application's schema and parameterized inserts, including on Replace.
final class LocalMediaBackupInventory {
  LocalMediaBackupInventory._(this.entries, this.bytes);

  factory LocalMediaBackupInventory.read(
    File file, {
    int sourceVersion = localMediaBackupSourceVersion,
  }) {
    if (file.lengthSync() > localMediaBackupMaxDatabase) {
      throw const FormatException('Local Media snapshot is too large');
    }
    final db = _open(file);
    try {
      if (db.userVersion != LocalMediaLibrary.schemaVersion) {
        throw const FormatException('Unsupported Local Media snapshot version');
      }
      if ((sourceVersion != 1 &&
              sourceVersion != localMediaBackupSourceVersion) ||
          _hasLinks(db) != (sourceVersion == localMediaBackupSourceVersion)) {
        throw const FormatException('Unexpected Local Media source schema');
      }
      _validateDatabase(db);
      final count =
          db.select('SELECT COUNT(*) AS n FROM media').single['n'] as int;
      if (count > localMediaBackupMaxItems) {
        throw const FormatException('Too many Local Media items');
      }
      _validateTextBounds(db);
      final entries = <LocalMediaBackupEntry>[];
      var bytes = 0;
      final md5Pattern = RegExp(r'^[0-9a-f]{32}$');
      final ratings = Rating.values.map((rating) => rating.name).toSet();
      final paths = <String>{};
      final hashes = <LocalMediaReference>{};
      final statement = db.prepare('SELECT * FROM media ORDER BY id');
      try {
        final cursor = statement.selectCursor();
        while (cursor.moveNext()) {
          final row = cursor.current;
          final id = row['id'] as int;
          final reference = LocalMediaReference.parse(row['sha256'] as String);
          final format = LocalMediaFormat.values.byName(
            row['format'] as String,
          );
          final digest = row['md5'] as String;
          final size = row['byte_size'] as int;
          final entry = LocalMediaBackupEntry(
            id,
            reference,
            format,
            digest,
            size,
          );
          final max = format.isVideo
              ? LocalMediaImportBudget.videoBytes
              : LocalMediaImportBudget.imageBytes;
          final damaged = row['damaged'] as int;
          if (id < 1 ||
              !hashes.add(reference) ||
              !paths.add(entry.relativePath) ||
              !md5Pattern.hasMatch(digest) ||
              size <= 0 ||
              size > max ||
              damaged != 0 ||
              row['relative_path'] != entry.relativePath ||
              row['mime'] != format.mime ||
              !ratings.contains(row['rating']) ||
              (row['width'] as int) <= 0 ||
              (row['height'] as int) <= 0 ||
              (row['duration_ms'] as int? ?? 0) < 0 ||
              (row['metadata_revision'] as int) < 0 ||
              !const {0, 1}.contains(row['editor_made']) ||
              !_validDate(row['imported_at'] as int) ||
              !_validDate(row['created_at'] as int? ?? 0) ||
              !_validOptionalString(row['source']) ||
              !_validOptionalString(row['source_md5'])) {
            throw const FormatException('Invalid Local Media inventory');
          }
          entries.add(entry);
          bytes += size;
        }
      } finally {
        statement.close();
      }
      _validateMetadata(db, entries.isEmpty ? 0 : entries.last.id);
      return LocalMediaBackupInventory._(List.unmodifiable(entries), bytes);
    } finally {
      db.close();
    }
  }

  final List<LocalMediaBackupEntry> entries;
  final int bytes;

  static Database _open(File file) {
    final db = sqlite3.open(file.path, mode: OpenMode.readOnly);
    try {
      db.execute('PRAGMA trusted_schema = OFF');
      db.execute('PRAGMA query_only = ON');
      return db;
    } catch (_) {
      db.close();
      rethrow;
    }
  }

  static bool _validDate(int value) =>
      value >= -8640000000000000 && value <= 8640000000000000;
  static bool _validOptionalString(Object? value) =>
      value == null || value is String;

  // Published v1 snapshots predate Remix provenance.
  static bool _hasLinks(Database db) => db
      .select(
        "SELECT 1 FROM sqlite_schema WHERE type = 'table' AND name = 'media_original_link'",
      )
      .isNotEmpty;

  static List<String> _relations(Database db) => [
    if (_hasLinks(db)) 'media_original_link',
    'media_tag',
    'media_exact_match',
    'media_similar_match',
  ];

  static void _validateDatabase(Database db) {
    final expected = {
      'media',
      ..._relations(db),
      'pending',
    };
    final tables = db.select(
      "SELECT name, type, wr, strict FROM pragma_table_list WHERE schema = 'main' AND name NOT GLOB 'sqlite_*'",
    );
    if (tables.length != expected.length ||
        tables.any(
          (table) =>
              !expected.contains(table['name']) ||
              table['type'] != 'table' ||
              table['wr'] != 0 ||
              table['strict'] != 0,
        ) ||
        db
            .select(
              "SELECT name FROM sqlite_schema WHERE type IN ('trigger', 'view')",
            )
            .isNotEmpty) {
      throw const FormatException('Unexpected Local Media database objects');
    }
    final model = sqlite3.openInMemory();
    try {
      model.execute(LocalMediaLibrary._schema);
      model.execute(LocalMediaLibrary._matchSchema);
      for (final table in expected) {
        const sql =
            'SELECT name, type, "notnull", pk, hidden FROM pragma_table_xinfo(?) ORDER BY name';
        final actual = db.select(sql, [table]);
        final trusted = model.select(sql, [table]);
        if (actual.length != trusted.length ||
            actual.indexed.any((pair) {
              final (index, row) = pair;
              return actual.columnNames.any(
                (column) => row[column] != trusted[index][column],
              );
            })) {
          throw const FormatException('Unexpected Local Media columns');
        }
      }
    } finally {
      model.close();
    }
    if (db.select('PRAGMA quick_check(1)').single.values.single != 'ok' ||
        db.select('SELECT 1 FROM pending LIMIT 1').isNotEmpty) {
      throw const FormatException('Invalid Local Media snapshot');
    }
  }

  static void _validateTextBounds(Database db) {
    final limits = {
      'media': {
        'sha256': 64,
        'md5': 32,
        'format': 16,
        'mime': 128,
        'relative_path': 128,
        'rating': 32,
        'source': 65536,
        'source_md5': 128,
      },
      'media_tag': {'name': 640, 'category': 640},
      if (_hasLinks(db))
        'media_original_link': {'uri': BoorusamaPostLink.maxLength},
      for (final table in ['media_exact_match', 'media_similar_match'])
        table: {
          'host': 8192,
          'profile_id': 2048,
          'post_id': 8192,
        },
    };
    for (final table in limits.entries) {
      final invalidValue = table.value.entries
          .map(
            (field) =>
                "typeof(${field.key}) NOT IN ('text', 'null') OR length(CAST(${field.key} AS BLOB)) > ${field.value}",
          )
          .join(' OR ');
      if (db
          .select('SELECT 1 FROM ${table.key} WHERE $invalidValue LIMIT 1')
          .isNotEmpty) {
        throw const FormatException('Invalid Local Media metadata text');
      }
    }
  }

  static void _validateMetadata(Database db, int lastId) {
    final sequence = db.select('SELECT name, seq FROM sqlite_sequence');
    if (sequence.length > 1 ||
        (lastId != 0 && sequence.isEmpty) ||
        sequence.any(
          (row) =>
              row['name'] != 'media' ||
              row['seq'] is! int ||
              (row['seq'] as int) < lastId ||
              (row['seq'] as int) >= 0x7fffffffffffffff,
        )) {
      throw const FormatException('Invalid Local Media ID sequence');
    }
    for (final table in _relations(db)) {
      if (db.select('''
        SELECT 1 FROM $table AS t LEFT JOIN media AS m ON m.id = t.media_id
        WHERE m.id IS NULL ${table == 'media_original_link' ? 'OR m.editor_made != 1' : ''} LIMIT 1
      ''').isNotEmpty) {
        throw const FormatException(
          'Local Media metadata has a missing parent',
        );
      }
      final statement = db.prepare('SELECT * FROM $table');
      try {
        final cursor = statement.selectCursor();
        while (cursor.moveNext()) {
          final row = cursor.current;
          if (table == 'media_original_link') {
            if (LocalMediaLibrary._canonicalLink(row['uri']) == null) {
              throw const FormatException('Invalid original post link');
            }
          } else if (table == 'media_tag') {
            final name = row['name'] as String;
            final category = row['category'] as String;
            if (normalizeLocalMediaTag((name: name, category: category)).name !=
                    name ||
                category.length > 160) {
              throw const FormatException('Invalid Local Media tag');
            }
          } else {
            final host = row['host'] as String;
            final profile = row['profile_id'] as String;
            final post = row['post_id'] as String;
            final type = row['type_id'] as int;
            final booru = row['booru_id'] as int;
            if (type < 0 ||
                booru < 0 ||
                host.isEmpty ||
                profile.isEmpty ||
                post.isEmpty ||
                host.length > 2048 ||
                profile.length > 512 ||
                post.length > 2048) {
              throw const FormatException('Invalid Local Media match');
            }
            if (table == 'media_similar_match') {
              final score = row['score'] as num;
              if (!score.isFinite || score < 0 || score > 100) {
                throw const FormatException('Invalid Local Media match score');
              }
            }
          }
        }
      } finally {
        statement.close();
      }
    }
  }
}

extension LocalMediaBackup on LocalMediaLibrary {
  String get backupRevision => '$_generation/$_revision';
  int get backupDatabaseBytes {
    final pages = _db.select('PRAGMA page_count').single.values.single! as int;
    final pageSize =
        _db.select('PRAGMA page_size').single.values.single! as int;
    return pages * pageSize;
  }

  ({int entryCount, int mediaBytes, int mediaNameBytes, int databaseBytes})?
  get backupSizeMetadata {
    final row = _db.select('''
      SELECT COUNT(*) AS entries, COALESCE(SUM(byte_size), 0) AS bytes,
             COALESCE(SUM(length(CAST(relative_path AS BLOB))), 0) AS name_bytes,
             SUM(CASE WHEN damaged != 0 OR byte_size <= 0 THEN 1 ELSE 0 END) AS invalid
      FROM media
      ''').single;
    final count = row['entries'] as int;
    final databaseBytes = backupDatabaseBytes;
    if (count > localMediaBackupMaxItems ||
        databaseBytes > localMediaBackupMaxDatabase ||
        (row['invalid'] as int? ?? 0) != 0) {
      return null;
    }
    return (
      entryCount: count,
      mediaBytes: row['bytes'] as int,
      mediaNameBytes:
          (row['name_bytes'] as int) + count * localMediaBackupPrefix.length,
      databaseBytes: databaseBytes,
    );
  }

  Future<T> withBackupLock<T>(Future<T> Function() operation) =>
      _mutate(() async {
        await _recover();
        return operation();
      });

  Future<void> snapshotForBackup(
    File destination, {
    bool forRollback = false,
  }) => Isolate.run(
    _BackupSnapshotJob(
      p.join(_root.path, 'library.db'),
      destination.path,
      forRollback,
    ).run,
  );

  File backupMediaFile(LocalMediaBackupEntry entry) =>
      _file(entry.reference, entry.format);

  void notifyBackupRestore({required bool replaced}) {
    if (replaced) _generation++;
    _changes.add(null);
  }
}

// Never migrate unpublished profile-bound records or omit them silently.
bool _hasDevelopmentTable(Database db) {
  if (db
      .select(
        "SELECT 1 FROM sqlite_schema WHERE type = 'table' AND name = 'media_original_post'",
      )
      .isEmpty) {
    return false;
  }
  if (db.select('SELECT 1 FROM media_original_post LIMIT 1').isNotEmpty) {
    throw const FormatException(
      'Unpublished Local Media provenance requires manual review',
    );
  }
  return true;
}

final class _BackupSnapshotJob {
  const _BackupSnapshotJob(this.database, this.destination, this.forRollback);

  final String database;
  final String destination;
  final bool forRollback;

  Future<void> run() async {
    final source = LocalMediaBackupInventory._open(File(database));
    try {
      final target = sqlite3.open(destination);
      try {
        await source.backup(target, nPage: -1).drain<void>();
        target.execute('PRAGMA journal_mode = DELETE');
        // Only the disposable export copy may omit an empty review table.
        if (!forRollback && _hasDevelopmentTable(target)) {
          target.execute('DROP TABLE media_original_post');
        }
      } finally {
        target.close();
      }
    } finally {
      source.close();
    }
  }
}
