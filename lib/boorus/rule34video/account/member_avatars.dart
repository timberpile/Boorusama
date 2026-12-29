import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/content/content_access_provider.dart';

import 'session.dart';

// Only explicit member visits populate this URL index. Image bytes stay in
// the shared public media cache and are read only through the image widget.
final rule34VideoAvatarIndexProvider =
    StateProvider.family<Map<int, Uri>, String>(
      (ref, profileId) {
        ref.watch(rule34VideoReaderRevisionProvider(profileId));
        ref.watch(
          contentProfileAccessProvider(profileId)
              .select((access) => access?.key),
        );
        return const {};
      },
      dependencies: [contentProfileAccessProvider],
    );
