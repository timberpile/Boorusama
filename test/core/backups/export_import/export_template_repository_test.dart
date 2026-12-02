// Dart imports:
import 'dart:io';

// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

// Project imports:
import 'package:boorusama/core/backups/export_import/export/export_flow_notifier.dart';
import 'package:boorusama/core/backups/export_import/models/export_selection.dart';
import 'package:boorusama/core/backups/export_import/models/export_template.dart';
import 'package:boorusama/core/backups/export_import/template_repository.dart';

void main() {
  late Directory directory;
  late Box<dynamic> box;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('export_templates_');
    Hive.init(directory.path);
    box = await Hive.openBox<dynamic>('settings');
  });

  tearDown(() async {
    await Hive.close();
    await directory.delete(recursive: true);
  });

  test(
    'saves replaces and deletes templates without changing their order',
    () async {
      final repository = ExportTemplateRepository(box);
      final first = _template('first', 'First');
      final second = _template('second', 'Second');
      await repository.save(first);
      await repository.save(second);

      await repository.replace(_template('first', 'Renamed'));
      expect(repository.load().map((template) => template.name), [
        'Renamed',
        'Second',
      ]);

      await repository.delete('first');
      expect(repository.load(), [second]);
    },
  );

  test('loads templates after the database is reopened', () async {
    final template = _template('saved', 'Saved template');
    await ExportTemplateRepository(box).save(template);

    await box.close();
    box = await Hive.openBox<dynamic>('settings');

    expect(ExportTemplateRepository(box).load(), [template]);
  });

  test(
    'template writes are ordered and continue after a missing target',
    () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final notifier = container.read(exportTemplatesProvider.notifier);
      final first = _template('first', 'Same name');
      final second = _template('second', 'Same name');
      final updated = _template('second', 'Updated');

      final saveFirst = notifier.save(first);
      final saveSecond = notifier.save(second);
      final deleteFirst = notifier.delete(first.id);
      final rejected = expectLater(notifier.replace(first), throwsStateError);
      final replaceSecond = notifier.replace(updated);
      await Future.wait([
        saveFirst,
        saveSecond,
        deleteFirst,
        rejected,
        replaceSecond,
      ]);
      expect(container.read(exportTemplatesProvider).requireValue, [updated]);

      await Hive.box<dynamic>('export_import_v1').close();
      final reopened = await Hive.openBox<dynamic>('export_import_v1');
      expect(ExportTemplateRepository(reopened).load(), [updated]);
    },
  );
}

ExportTemplate _template(String id, String name) => ExportTemplate(
  id: id,
  name: name,
  selection: ExportSelection.custom(const {
    'bookmarks': ExportNodeSelection.all('bookmarks'),
  }),
);
