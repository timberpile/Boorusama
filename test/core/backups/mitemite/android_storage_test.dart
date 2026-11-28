import 'package:boorusama/core/backups/mitemite/android_storage.dart';
import 'package:boorusama/core/backups/mitemite/storage.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('boorusama/mitemite');
  const tree = 'content://example.documents/tree/shared%3ASync';
  const owner = '11111111-1111-4111-8111-111111111111';
  final calls = <MethodCall>[];
  Object? response;
  PlatformException? failure;
  final storage = AndroidMiteMiteStorage(tree);
  setUp(() {
    calls.clear();
    failure = null;
    response = true;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          if (failure != null) throw failure!;
          return response;
        });
  });
  tearDown(
    () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null),
  );

  test('private authority location requires no shared-tree selection or transport operation', () async {
    response = '/data/user/0/app/no_backup/mitemite_private';
    expect(await AndroidMiteMiteStorage.privateDataDirectory(), response);
    expect(calls.single.method, 'privateDataDirectory');
    expect(calls.single.arguments, isNull);
  });
  test(
    'invalid private location never falls back to cache or a content URI',
    () async {
      for (final value in [
        null,
        true,
        '',
        'relative/path',
        'content://documents/tree/private',
        '/bad\u0000path',
      ]) {
        response = value;
        await expectLater(
          AndroidMiteMiteStorage.privateDataDirectory(),
          throwsFormatException,
        );
      }
    },
  );

  test('requires a selected document tree and preserves opaque IDs', () async {
    for (final location in [
      '/storage/shared',
      'file:///shared',
      'content://x/document/id',
    ]) {
      expect(() => AndroidMiteMiteStorage(location), throwsFormatException);
    }
    response = <String>[];
    expect(await storage.list('devices'), isEmpty);
    expect((calls.single.arguments as Map)['location'], tree);
  });
  test('path and retention validation happens before channel access', () async {
    for (final path in [
      '../other',
      '/devices',
      'devices/../../other',
      r'devices\other',
    ]) {
      await expectLater(storage.list(path), throwsFormatException);
    }
    await expectLater(
      storage.deleteOwnedRevision('devices/$owner/identity.json', owner: owner),
      throwsFormatException,
    );
    await expectLater(
      storage.deleteOwnedRevision(
        'devices/$owner/catalog/1.json',
        owner: '22222222-1111-4111-8111-111111111111',
      ),
      throwsFormatException,
    );
    expect(calls, isEmpty);
  });
  test(
    'bounded reads, ambiguous listings and revoked grants fail closed',
    () async {
      response = Uint8List.fromList([1, 2, 3]);
      await expectLater(
        storage.read('devices/$owner/identity.json', maxBytes: 2),
        throwsFormatException,
      );
      response = ['../other'];
      await expectLater(storage.list('devices'), throwsFormatException);
      response = ['nested/path'];
      await expectLater(storage.list('devices'), throwsFormatException);
      failure = PlatformException(code: 'sync_invalid_payload');
      await expectLater(
        storage.read('devices/$owner/catalog/1.json', maxBytes: 2),
        throwsFormatException,
      );
      failure = PlatformException(code: 'sync_folder_access_required');
      await expectLater(
        storage.read('devices/$owner/identity.json'),
        throwsA(isA<PlatformException>()),
      );
      expect(
        calls.map((call) => call.method),
        isNot(contains('deleteOwnedRevision')),
      );
    },
  );
  test(
    'large Bookmark transfers send file paths and verification data',
    () async {
      const collection = '22222222-1111-4111-8111-111111111111';
      const path =
          'devices/$owner/collections/bookmarks/$collection/1.bsexport';
      const source = '/data/user/0/app/cache/staged';
      const digest =
          '0000000000000000000000000000000000000000000000000000000000000000';
      const length = miteMiteMaxBytes + 1;
      await storage.writePayload(
        path,
        sourcePath: source,
        length: length,
        sha256: digest,
      );
      expect(calls.single.method, 'writePayload');
      expect(calls.single.arguments, {
        'location': tree,
        'path': path,
        'sourcePath': source,
        'length': length,
        'sha256': digest,
      });
      response = false;
      expect(
        await storage.copyPayload(path, length: length, sha256: digest),
        isFalse,
      );
      expect(calls.last.method, 'copyPayload');
      failure = PlatformException(code: 'sync_invalid_payload');
      await expectLater(
        storage.copyPayload(
          path,
          destination: source,
          length: length,
          sha256: digest,
        ),
        throwsFormatException,
      );
    },
  );

  test(
    'daily reads use the background queue and writes keep normal routing',
    () async {
      final background = storage.forBackgroundReads();
      response = <String>[];
      await background.list('devices');
      response = Uint8List(1);
      await background.read('devices/$owner/catalog/1.json');
      response = true;
      await background.copyPayload(
        'devices/$owner/collections/bookmarks/22222222-1111-4111-8111-111111111111/1.bsexport',
        length: 1,
        sha256: '0' * 64,
      );
      await background.writeImmutable(
        'devices/$owner/catalog/1.json',
        Uint8List(1),
      );
      expect(
        calls.map((call) => (call.arguments as Map)['backgroundRead']),
        [true, true, true, null],
      );
    },
  );

  test('immutable-write failures and owned retention are explicit', () async {
    response = false;
    await expectLater(
      storage.writeImmutable('devices/$owner/catalog/1.json', Uint8List(1)),
      throwsStateError,
    );
    response = true;
    await storage.deleteOwnedRevision(
      'devices/$owner/catalog/1.json',
      owner: owner,
    );
    expect(calls.last.method, 'deleteOwnedRevision');
    await expectLater(
      storage.read(
        'devices/$owner/catalog/1.json',
        maxBytes: miteMiteMaxBytes + 1,
      ),
      throwsArgumentError,
    );
  });
}
