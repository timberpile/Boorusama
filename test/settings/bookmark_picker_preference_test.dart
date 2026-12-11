import 'dart:convert';
import 'dart:io';

import 'package:boorusama/core/settings/src/data/setting_repository_hive.dart';
import 'package:boorusama/core/settings/types.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

void main() {
  test('absent and malformed keep-open preferences default to off', () {
    expect(Settings.defaultSettings.keepBookmarkPickerOpen, isFalse);
    final oldSettings = Settings.defaultSettings.toJson()
      ..remove('keepBookmarkPickerOpen');
    expect(Settings.fromJson(oldSettings).keepBookmarkPickerOpen, isFalse);
    for (final value in [null, false, 'true', 1]) {
      expect(
        Settings.fromJson({...oldSettings, 'keepBookmarkPickerOpen': value})
            .keepBookmarkPickerOpen,
        isFalse,
      );
    }
  });

  test('keep-open survives settings updates and reopening Hive', () async {
    final directory = await Directory.systemTemp.createTemp('picker-settings-');
    Hive.init(directory.path);
    var box = await Hive.openBox('picker_settings');
    try {
      final oldSettings =
          Settings.defaultSettings.copyWith(showBookmarkCount: true).toJson()
            ..remove('keepBookmarkPickerOpen');
      await box.put('settings', jsonEncode(oldSettings));
      var repository = SettingsRepositoryHive(Future.value(box));
      final initial = (await repository.load().run()).fold(
        (error) => throw StateError('$error'),
        (settings) => settings,
      );
      final enabled = initial.copyWith(keepBookmarkPickerOpen: true);
      expect(enabled, isNot(initial));
      expect(
        await repository.save(enabled.copyWith(reduceAnimations: true)),
        isTrue,
      );
      await box.close();
      box = await Hive.openBox('picker_settings');
      repository = SettingsRepositoryHive(Future.value(box));
      final restored = (await repository.load().run()).fold(
        (error) => throw StateError('$error'),
        (settings) => settings,
      );
      expect(restored.keepBookmarkPickerOpen, isTrue);
      expect(restored.showBookmarkCount, isTrue);
      expect(restored.reduceAnimations, isTrue);
      expect(
        Settings.fromJson(
          restored.copyWith(keepBookmarkPickerOpen: false).toJson(),
        ).keepBookmarkPickerOpen,
        isFalse,
      );
    } finally {
      await box.close();
      await directory.delete(recursive: true);
    }
  });
}
