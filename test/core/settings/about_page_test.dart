import 'package:boorusama/core/settings/src/pages/about_page.dart';
import 'package:boorusama/foundation/info/app_info.dart';
import 'package:boorusama/foundation/info/package_info.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/material.dart';
import 'package:package_info_plus/package_info_plus.dart';

void main() {
  testWidgets('About shows the localized version label', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appInfoProvider.overrideWithValue(AppInfo.empty),
          packageInfoProvider.overrideWithValue(
            PackageInfo(
              appName: 'Boorusama Dev',
              packageName: 'com.timberpile.boorusama.dev',
              version: '9.8.7',
              buildNumber: '1',
            ),
          ),
        ],
        child: const BooruLocalization(
          child: MaterialApp(home: AboutPage()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Version 9.8.7'), findsOneWidget);
    expect(find.text('9.8.7'), findsNothing);
  });
}
