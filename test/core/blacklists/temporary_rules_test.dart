import 'package:boorusama/core/blacklists/providers.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('exceptions retain mandatory overlap and unknown rules', () {
    const tags = {'one', 'two', 'three four', 'unknown'};
    const entries = [
      BlacklistedTagEntry(tag: 'one', source: BlacklistSource.global),
      BlacklistedTagEntry(tag: 'two', source: BlacklistSource.config),
      BlacklistedTagEntry(
        tag: 'three four',
        source: BlacklistSource.booruSpecific,
      ),
      BlacklistedTagEntry(
        tag: 'three  four',
        source: BlacklistSource.mandatory,
      ),
    ];
    expect(effectiveBlacklistTags(tags, entries, tags), {
      'three four',
      'unknown',
    });
    expect(effectiveBlacklistTags(tags, entries, {'two'}), {
      'one',
      'three four',
      'unknown',
    });
    expect(effectiveBlacklistTags(tags, entries, {}), tags);
  });
}
