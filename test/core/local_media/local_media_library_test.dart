import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:boorusama/core/local_media/local_media_library.dart';
import 'package:boorusama/core/local_media/local_media_models.dart';
import 'package:boorusama/core/local_media/local_media_reference.dart';
import 'package:boorusama/core/posts/filter/src/types/post_media_filter.dart';
import 'package:boorusama/core/posts/rating/types.dart';
import 'package:boorusama/core/posts/post/types.dart';
import 'package:boorusama/core/boorus/booru/types.dart';
import 'package:boorusama/core/posts/image_text_editor/caption_composition.dart';
import 'package:boorusama/core/posts/image_text_editor/caption_source.dart';
import 'package:boorusama/core/posts/links/boorusama_post_link.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory root;
  late LocalMediaLibrary library;
  void Function(LocalMediaFaultPoint)? onFault;
  LocalMediaFaultPoint? fault;
  final png = Uint8List.fromList([
    137,
    80,
    78,
    71,
    13,
    10,
    26,
    10,
    1,
    2,
    3,
    4,
    5,
    6,
    7,
    8,
  ]);
  final reference = LocalMediaReference.parse(sha256.convert(png).toString());

  Future<LocalMediaLibrary> open() => LocalMediaLibrary.open(
    root,
    onFault: (point) {
      onFault?.call(point);
      if (fault == point) throw StateError(point.name);
    },
  );

  Future<LocalMediaProbe> inspect(File staged, LocalMediaFormat format) async {
    expect(format, LocalMediaFormat.png);
    expect(await staged.readAsBytes(), png);
    return (width: 1, height: 2, durationMs: null);
  }

  Future<LocalMediaImportResult> import({
    Iterable<LocalMediaTag> tags = const [],
    LocalMediaImportBudget? budget,
    LocalMediaCancellation? cancellation,
    Stream<Uint8List>? stream,
    LocalMediaInspector? inspector,
  }) => library.import(
    stream ?? Stream.fromIterable([png.sublist(0, 4), png.sublist(4)]),
    inspect: inspector ?? inspect,
    cancellation: cancellation ?? LocalMediaCancellation(),
    budget: budget ?? LocalMediaImportBudget(),
    tags: tags,
    clock: () => DateTime.utc(2026),
  );

  File managed() => File(
    p.join(
      root.path,
      'media',
      reference.shard,
      '${reference.sha256}.png',
    ),
  );

  Future<void> reopen() async {
    await library.close();
    fault = null;
    onFault = null;
    library = await open();
  }

  setUp(() async {
    root = await Directory.systemTemp.createTemp('boorusama_local_media_test');
    fault = null;
    onFault = null;
    library = await open();
  });

  tearDown(() async {
    await library.close();
    await root.delete(recursive: true);
  });

  test(
    'Remix does not guess provenance from MD5 or enrichment matches',
    () async {
      await import();
      final parent = library.find(reference)!;
      final origin = PostOrigin.fromSource(
        booruType: BooruType.danbooru,
        booruId: BooruType.danbooru.id,
        source: 'https://example.test',
        profileIdHint: '00000000-0000-4000-8000-000000000001',
      );
      final first = (origin: origin, postId: '123');
      final second = (origin: origin, postId: '987');
      Future<void> match(LocalMediaExactMatch link) async {
        await library.applyEnrichment(
          parent,
          () => (
            tags: const [],
            rating: Rating.general,
            source: 'https://artist.example',
            matches: {link},
          ),
        );
      }

      await library.import(
        Stream.value(Uint8List.fromList([...png, 1])),
        inspect: (_, _) async => parent.probe,
        cancellation: LocalMediaCancellation(),
        budget: LocalMediaImportBudget(),
        sourceMd5: parent.md5,
        editorMade: true,
      );
      final legacy = library.list().singleWhere((item) => item.editorMade);
      expect(library.originalPost(legacy), isNull);
      await match(first);
      expect(library.originalPost(parent), isNull);
      expect(library.originalPost(legacy), isNull);
      final child = await saveCaptionCopy(
        library: library,
        source: LocalCaptionSource(legacy).capture(library),
        sourceMd5: legacy.md5,
        encoded: Uint8List.fromList([...png, 2]),
        outputFormat: LocalMediaFormat.png,
        probe: legacy.probe,
        cancellation: LocalMediaCancellation(),
      );
      await match(second);
      expect(library.originalPost(legacy), isNull);
      await library.delete(reference);
      await reopen();
      expect(library.originalPost(library.find(legacy.reference)!), isNull);
      final saved = library.find(child.reference)!;
      expect(library.originalPost(saved), isNull);
      expect(library.exactMatches(saved.id), isEmpty);
    },
  );

  test('duplicate edits keep first portable link through deletion and reopen', () async {
    BoorusamaPostLink link(String id) => BoorusamaPostLink.parse(
      'boorusama://post/open?v=1&engine=sankaku&site=https%3A%2F%2Fchan.sankakucomplex.com&key=id%3A$id',
    );
    for (final id in ['aB9_Z-x', '12345']) {
      await library.import(
        Stream.value(png),
        inspect: inspect,
        cancellation: LocalMediaCancellation(),
        budget: LocalMediaImportBudget(),
        editorMade: true,
        originalPost: link(id),
      );
    }
    await reopen();
    final parent = library.find(reference)!;
    final snapshot = LocalCaptionSource(parent).capture(library);
    await library.delete(reference);
    final child = await saveCaptionCopy(
      library: library,
      source: snapshot,
      sourceMd5: parent.md5,
      encoded: Uint8List.fromList([...png, 2]),
      outputFormat: LocalMediaFormat.png,
      probe: parent.probe,
      cancellation: LocalMediaCancellation(),
    );
    await reopen();
    final saved = library.find(child.reference)!;
    expect(library.originalPost(saved), link('aB9_Z-x'));
    expect(library.exactMatches(saved.id), isEmpty);
  });

  test(
    'timeline counts use the complete text query and media predicates',
    () async {
      final budget = LocalMediaImportBudget();
      for (var index = 0; index < 68; index++) {
        final bytes = switch (index) {
          0 => [0, 0, 0, 0, ...'ftyp'.codeUnits, index],
          1 => [...'GIF89a'.codeUnits, index],
          _ => [...png, index],
        };
        await library.import(
          Stream.value(Uint8List.fromList(bytes)),
          inspect: (_, format) async => (
            width: 1,
            height: 2,
            durationMs: format.isVideo ? 1251 : null,
          ),
          cancellation: LocalMediaCancellation(),
          budget: budget,
          tags: [
            (name: 'tagged', category: 'general'),
            if (index.isEven) (name: 'even', category: 'general'),
          ],
        );
      }

      expect(library.list(query: 'tagged', limit: 61), hasLength(61));
      expect(library.countMatching(query: 'tagged'), 68);
      expect(library.list(query: 'tagged', offset: 60), hasLength(8));
      expect(library.countMatching(query: 'tagged -even tagcount:1'), 34);
      expect(library.countMatching(query: 'order:oldest rating:unknown'), 68);
      expect(library.countMatching(query: 'filetype:invalid'), 0);
      expect(library.countMatching(query: 'missing'), 0);
      expect(library.countMatching(query: '-filetype:png'), 2);

      final filters = [
        const PostMediaFilter(mediaType: MediaType.image),
        const PostMediaFilter(mediaType: MediaType.gif),
        const PostMediaFilter(
          formats: {OriginalMediaFormat.png, OriginalMediaFormat.mp4},
          mediaType: MediaType.video,
        ),
        const PostMediaFilter(
          mediaType: MediaType.video,
          minimumSeconds: 1.251,
          maximumSeconds: 1.251,
        ),
        const PostMediaFilter(mediaType: MediaType.video, maximumSeconds: 1.25),
        const PostMediaFilter(mediaType: MediaType.image, minimumSeconds: 0),
      ];
      for (final filter in filters) {
        for (final query in ['', '-even', 'filetype:png', 'rating:unknown']) {
          final expected = library
              .list(query: query, limit: 100)
              .where((item) => filter.matches(item.toPost()))
              .length;
          expect(
            library.countMatching(query: query, mediaFilter: filter),
            expected,
          );
        }
      }
      const duration = PostMediaFilter(minimumSeconds: 1);
      expect(library.countMatching(mediaFilter: duration), isNull);
      expect(library.countMatching(query: 'even', mediaFilter: duration), 1);

      final first = library.list(limit: 1).single.reference;
      await library.delete(first);
      expect(library.countMatching(query: 'tagged'), 67);
    },
  );

  test('hashes the original, indexes searchable tags and deduplicates concurrent imports', () async {
    final results = await Future.wait([
      import(
        tags: [(name: 'Example Character', category: 'character')],
      ),
      import(tags: [(name: 'duplicate', category: 'general')]),
    ]);
    expect(results, [
      LocalMediaImportResult.imported,
      LocalMediaImportResult.duplicate,
    ]);
    final file = await library.resolve(reference);
    expect(file?.path, managed().path);
    expect(await file!.readAsBytes(), png);
    final item = library.find(reference)!;
    expect(item.md5, md5.convert(png).toString());
    expect(item.tags.single, (
      name: 'example_character',
      category: 'character',
    ));
    expect(library.list(query: 'example_character -duplicate'), hasLength(1));
    expect(library.list(query: '-example_character'), isEmpty);
    await library.edit(
      reference,
      tags: [(name: 'new', category: 'artist')],
      rating: Rating.general,
    );
    await reopen();
    expect(library.list(query: 'new').single.rating, Rating.general);
    expect(library.list(query: 'example_character'), isEmpty);
    expect(library.find(reference)!.id, item.id);
    expect(managed().readAsBytesSync(), png);
  });

  test(
    'filters by rating and format before pagination and sorts local media',
    () async {
      await import(tags: [(name: 'character', category: 'character')]);
      await library.edit(
        reference,
        tags: [(name: 'character', category: 'character')],
        rating: Rating.general,
      );
      final gif = Uint8List.fromList('GIF89a123'.codeUnits);
      final gifReference = LocalMediaReference.parse(
        sha256.convert(gif).toString(),
      );
      await import(
        stream: Stream.value(gif),
        inspector: (_, _) async => (width: 1, height: 1, durationMs: null),
        tags: [(name: 'character', category: 'character')],
      );
      expect(
        library
            .list(query: 'character rating:g filetype:png', limit: 1)
            .single
            .reference,
        reference,
      );
      expect(
        library.list(query: 'rating:unknown -filetype:png').single.reference,
        gifReference,
      );
      expect(library.list(query: 'filetype:unknown'), isEmpty);
      expect(
        library.list(query: 'order:newest', limit: 1).single.reference,
        gifReference,
      );
      expect(
        library.list(query: 'order:oldest', limit: 1).single.reference,
        reference,
      );
      expect(
        library.list(query: 'order:largest', limit: 1).single.reference,
        reference,
      );
      expect(
        library.list(query: 'order:smallest', limit: 1).single.reference,
        gifReference,
      );
    },
  );

  test('tag count composes with other filters before pagination', () async {
    await import(
      tags: [
        (name: 'character', category: 'character'),
        (name: 'artist', category: 'artist'),
      ],
    );
    final gif = Uint8List.fromList('GIF89a123'.codeUnits);
    final gifReference = LocalMediaReference.parse(
      sha256.convert(gif).toString(),
    );
    await import(
      stream: Stream.value(gif),
      inspector: (_, _) async => (width: 1, height: 1, durationMs: null),
    );

    expect(library.list(query: 'tagcount:0').single.reference, gifReference);
    expect(
      library.list(query: 'tagcount:>0', limit: 1).single.reference,
      reference,
    );
    expect(
      library
          .list(query: 'character tagcount:>=2 filetype:png')
          .single
          .reference,
      reference,
    );
    expect(library.list(query: '-tagcount:>0').single.reference, gifReference);
    expect(library.list(query: 'tagcount:>1 filetype:gif'), isEmpty);
    expect(library.list(query: 'tagcount:-1'), isEmpty);
    expect(library.list(query: 'tagcount:>abc'), isEmpty);
    expect(library.suggestTags('char', query: 'tagcount:0'), isEmpty);
  });

  test(
    'suggests stored tags and counts eligible files within the query',
    () async {
      const character = (name: 'example_character', category: 'character');
      const prefix = (name: 'example', category: 'general');
      const solo = (name: 'solo', category: 'general');
      await import(tags: [character, prefix, solo]);
      await library.edit(
        reference,
        tags: [character, prefix, solo],
        rating: Rating.general,
      );
      await import(
        stream: Stream.value(Uint8List.fromList('GIF89a123'.codeUnits)),
        inspector: (_, _) async => (width: 1, height: 1, durationMs: null),
        tags: [character],
      );
      expect(library.suggestTags('Example Cha').single, (
        name: 'example_character',
        category: 'character',
        count: 2,
      ));
      expect(
        library.suggestTags('example').map((tag) => tag.name),
        ['example', 'example_character'],
      );
      expect(
        library
            .suggestTags('-example_character', query: 'rating:g')
            .single
            .count,
        1,
      );
      expect(
        library.suggestTags('exam', query: '-solo filetype:gif').single.count,
        1,
      );
      expect(library.suggestTags('nonexistent'), isEmpty);
      await library.delete(reference);
      expect(library.suggestTags('example').single.count, 1);
      expect(library.suggestTags('solo'), isEmpty);
    },
  );

  test(
    'storage usage drops after clearing managed files and metadata',
    () async {
      await import(tags: [(name: 'kept', category: 'artist')]);
      final usage = await library.storageUsage();
      expect(usage.items, 1);
      expect(usage.bytes, greaterThan(png.length));
      await library.clear();
      await reopen();
      final cleared = await library.storageUsage();
      expect(cleared.items, 0);
      expect(cleared.bytes, lessThan(usage.bytes));
      expect(library.list(query: 'kept'), isEmpty);
      expect(managed().existsSync(), isFalse);
    },
  );

  test(
    'removes names from a review library while preserving media and tags',
    () async {
      await import(tags: [(name: 'kept', category: 'artist')]);
      final id = library.find(reference)!.id;
      await library.close();
      final database = sqlite3.open(p.join(root.path, 'library.db'));
      database.execute('ALTER TABLE media ADD COLUMN original_name TEXT');
      database.execute("UPDATE media SET original_name = 'discarded-name.png'");
      database.userVersion = 1;
      database.close();

      library = await open();
      final check = sqlite3.open(p.join(root.path, 'library.db'));
      try {
        expect(check.userVersion, LocalMediaLibrary.schemaVersion);
        expect(
          check.select('PRAGMA table_info(media)').map((row) => row['name']),
          isNot(contains('original_name')),
        );
      } finally {
        check.close();
      }
      expect(library.find(reference)!.id, id);
      expect(library.list(query: 'kept').single.tags.single.category, 'artist');
      expect(await managed().readAsBytes(), png);
    },
  );

  test(
    'rejects unsupported bytes, decoder failures and exhausted batch budgets',
    () async {
      await expectLater(
        import(stream: Stream.value(Uint8List(20))),
        throwsA(isA<LocalMediaUnsupported>()),
      );
      await expectLater(
        import(inspector: (_, _) async => throw const LocalMediaUnsupported()),
        throwsA(isA<LocalMediaUnsupported>()),
      );
      await expectLater(
        import(budget: LocalMediaImportBudget(maxBytes: 4)),
        throwsA(isA<LocalMediaLimit>()),
      );
      expect(library.list(), isEmpty);
      expect(managed().existsSync(), isFalse);
      expect(
        await Directory(p.join(root.path, 'staging')).list().isEmpty,
        isTrue,
      );
    },
  );

  test(
    'cancellation discards the current stage while retaining completed files',
    () async {
      await import();
      final cancellation = LocalMediaCancellation();
      final probeEntered = Completer<void>();
      final releaseProbe = Completer<void>();
      final other = Uint8List.fromList([...png, 9]);
      final importing = import(
        stream: Stream.value(other),
        cancellation: cancellation,
        inspector: (_, _) async {
          probeEntered.complete();
          await releaseProbe.future;
          return (width: 1, height: 2, durationMs: null);
        },
      );
      final check = expectLater(importing, throwsA(isA<LocalMediaCancelled>()));
      await probeEntered.future;
      cancellation.cancel();
      releaseProbe.complete();
      await check;
      expect(library.list().single.reference, reference);
      expect(
        await Directory(p.join(root.path, 'staging')).list().isEmpty,
        isTrue,
      );
    },
  );

  test(
    'failed install before database commit is recovered on reopen',
    () async {
      fault = LocalMediaFaultPoint.importPublished;
      await expectLater(import(), throwsStateError);
      expect(managed().existsSync(), isTrue);
      await reopen();
      expect(library.list(), isEmpty);
      expect(managed().existsSync(), isFalse);
      expect(await import(), LocalMediaImportResult.imported);
    },
  );

  test('revocation after rename removes the uncommitted import', () async {
    var allowed = true;
    onFault = (point) {
      if (point == LocalMediaFaultPoint.importPublished) allowed = false;
    };
    await expectLater(
      import(cancellation: LocalMediaCancellation(canContinue: () => allowed)),
      throwsA(isA<LocalMediaCancelled>()),
    );
    expect(managed().existsSync(), isFalse);
    expect(library.list(), isEmpty);
    expect(
      await Directory(p.join(root.path, 'staging')).list().isEmpty,
      isTrue,
    );
    onFault = null;
    expect(await import(), LocalMediaImportResult.imported);
  });

  test(
    'revoked caption repair keeps the existing output row unresolved',
    () async {
      final original = await File(
        'test/fixtures/post_quality/original.png',
      ).readAsBytes();
      final image = await decodeCaptionImage(original);
      addTearDown(image.dispose);
      final probe = (
        width: image.width,
        height: image.height,
        durationMs: null,
      );
      await import(
        stream: Stream.value(original),
        inspector: (_, _) async => probe,
        tags: const [(name: 'keep', category: 'artist')],
      );
      final source = library.list().single;
      final caption = await renderCaptionJpeg(
        image,
        const [ImageCaption(text: 'Repair')],
      );
      var allowed = true;
      Future<LocalMediaItem> save() => saveCaptionCopy(
        library: library,
        source: LocalCaptionSource(source),
        sourceMd5: source.md5,
        encoded: caption,
        probe: probe,
        cancellation: LocalMediaCancellation(canContinue: () => allowed),
      );

      final saved = await save();
      expect(saved.format, LocalMediaFormat.jpeg);
      final file = (await library.resolve(saved.reference))!;
      expect(await file.readAsBytes(), caption);
      await file.delete(); // Keep the accepted, undamaged SQLite row.
      expect(await library.resolve(saved.reference), isNull);
      onFault = (point) {
        if (point == LocalMediaFaultPoint.importPublished) allowed = false;
      };
      await expectLater(save(), throwsA(isA<LocalMediaCancelled>()));
      expect(allowed, isFalse);
      final immediate = await library.resolve(saved.reference);
      expect(library.find(saved.reference)?.id, saved.id);
      await reopen();
      final reopened = await library.resolve(saved.reference);
      expect((immediate?.path, reopened?.path), (null, null));
      expect(library.find(saved.reference)?.id, saved.id);
      expect(
        await (await library.resolve(source.reference))!.readAsBytes(),
        original,
      );

      allowed = true;
      final repaired = await save();
      expect(repaired.id, saved.id);
      expect(repaired.tags, saved.tags);
      expect(
        await (await library.resolve(saved.reference))!.readAsBytes(),
        caption,
      );
      expect(library.list(), hasLength(2));
    },
  );

  test('restart preserves bytes after the import commit', () async {
    fault = LocalMediaFaultPoint.committed;
    await expectLater(import(), throwsStateError);
    await reopen();
    expect(library.find(reference), isNotNull);
    expect(managed().readAsBytesSync(), png);
  });

  test('restart preserves a repair for a previously accepted row', () async {
    await import(tags: const [(name: 'keep', category: 'general')]);
    final id = library.find(reference)!.id;
    await managed().delete();
    fault = LocalMediaFaultPoint.importPublished;
    await expectLater(import(), throwsStateError);

    await reopen();
    expect(await (await library.resolve(reference))!.readAsBytes(), png);
    expect(library.find(reference)!.id, id);
    expect(library.find(reference)!.tags.single.name, 'keep');
    expect(await import(), LocalMediaImportResult.duplicate);
  });

  test(
    'revoking a byte-identical duplicate keeps the pre-existing file',
    () async {
      await import();
      var allowed = true;
      onFault = (point) {
        if (point == LocalMediaFaultPoint.staged) allowed = false;
      };
      await expectLater(
        import(
          cancellation: LocalMediaCancellation(canContinue: () => allowed),
        ),
        throwsA(isA<LocalMediaCancelled>()),
      );
      expect(await (await library.resolve(reference))!.readAsBytes(), png);
      await reopen();
      expect(await import(), LocalMediaImportResult.duplicate);
    },
  );

  test(
    'revoked repair retains valid pre-existing bytes on a damaged row',
    () async {
      await import();
      await library.close();
      final db = sqlite3.open(p.join(root.path, 'library.db'));
      try {
        db.execute('UPDATE media SET damaged = 1 WHERE sha256 = ?', [
          reference.sha256,
        ]);
      } finally {
        db.close();
        library = await open();
      }

      var allowed = true;
      await expectLater(
        import(
          cancellation: LocalMediaCancellation(canContinue: () => allowed),
          inspector: (staged, format) async {
            final probe = await inspect(staged, format);
            allowed = false;
            return probe;
          },
        ),
        throwsA(isA<LocalMediaCancelled>()),
      );
      await reopen();
      expect(await library.resolve(reference), isNull);
      expect(await managed().readAsBytes(), png);
      expect(await import(), LocalMediaImportResult.repaired);
      expect(await (await library.resolve(reference))!.readAsBytes(), png);
    },
  );

  test(
    'restart rolls back uncommitted deletion and completes committed deletion',
    () async {
      await import();
      fault = LocalMediaFaultPoint.deletionStaged;
      await expectLater(library.delete(reference), throwsStateError);
      expect(managed().existsSync(), isFalse);
      await reopen();
      expect(library.find(reference), isNotNull);
      expect(managed().existsSync(), isTrue);
      fault = LocalMediaFaultPoint.committed;
      await expectLater(library.delete(reference), throwsStateError);
      await reopen();
      expect(library.find(reference), isNull);
      expect(managed().existsSync(), isFalse);
      expect(
        await Directory(p.join(root.path, 'staging')).list().isEmpty,
        isTrue,
      );
    },
  );

  test(
    'editor changes only submitted differences after queued enrichment',
    () async {
      const old = (name: 'remove', category: 'general');
      const extra = (name: 'keep', category: 'artist');
      const discovered = (name: 'both', category: 'character');
      await import(tags: [old]);
      final opened = library.find(reference)!;
      final lookup = library.applyEnrichment(
        opened,
        () => (
          tags: [extra, discovered],
          rating: Rating.sensitive,
          source: 'source',
          matches: {},
        ),
      );
      final save = library.edit(
        reference,
        original: opened,
        tags: [(name: 'Both', category: 'general')],
        rating: Rating.general,
      );
      expect(await lookup, LocalMediaEnrichmentResult.updated);
      await save;
      await reopen();
      final updated = library.find(reference)!;
      expect(updated.tags, [discovered, extra]);
      expect(updated.rating, Rating.general);
      expect(updated.source, 'source');
      expect(updated.metadataRevision, 1);
      expect(managed().readAsBytesSync(), png);
    },
  );

  test('stale editor cannot overwrite reimported or replaced media', () async {
    await import();
    final opened = library.find(reference)!;
    await library.delete(reference);
    const personal = (name: 'personal', category: 'meta');
    await import(tags: [personal]);
    final reimported = library.find(reference)!;
    expect(reimported.id, isNot(opened.id));
    for (final stale in [opened, reimported]) {
      if (stale == reimported) library.notifyBackupRestore(replaced: true);
      await expectLater(
        library.edit(
          reference,
          original: stale,
          tags: const [],
          rating: Rating.general,
        ),
        throwsA(isA<LocalMediaUnsupported>()),
      );
    }
    await reopen();
    final updated = library.find(reference)!;
    expect(updated.tags, [personal]);
    expect(updated.rating, Rating.unknown);
    expect(updated.metadataRevision, 0);
    expect(managed().readAsBytesSync(), png);
  });

  test('reimport repairs same-size damage without metadata loss', () async {
    await import(tags: [(name: 'keep', category: 'general')]);
    final changed = Uint8List.fromList(png)..[15] = 99;
    await managed().writeAsBytes(changed);
    expect(await import(), LocalMediaImportResult.repaired);
    expect(managed().readAsBytesSync(), png);
    expect(library.find(reference)!.tags.single.name, 'keep');
  });

  test('a corrupt database does not reset the managed file', () async {
    await import();
    await library.close();
    final database = File(p.join(root.path, 'library.db'));
    final original = database.readAsBytesSync();
    try {
      database.writeAsBytesSync([1, 2, 3], flush: true);
      await expectLater(open(), throwsA(isA<Exception>()));
      expect(managed().readAsBytesSync(), png);
      expect(database.readAsBytesSync(), [1, 2, 3]);
    } finally {
      database.writeAsBytesSync(original, flush: true);
      library = await open();
    }
  });
}
