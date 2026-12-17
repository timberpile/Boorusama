import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

import '../posts/details/src/widgets/mixed_post_details_page.dart';
import 'local_media_library.dart';
import 'local_media_models.dart';

/// Open the exact saved item on the calling route's stack. This does not
/// require a remote profile or change the current browsing destination.
Future<void> openLocalMediaItem(
  BuildContext context,
  LocalMediaLibrary library,
  LocalMediaItem item, {
  required bool Function() isCurrent,
}) async {
  LocalMediaItem? current;
  try {
    if (await library.resolve(item.reference) != null) {
      current = library.find(item.reference);
    }
  } on Exception {
    // The library or storage may have changed while resolving the file.
  }
  if (!context.mounted || !isCurrent()) return;
  if (current == null ||
      current.id != item.id ||
      current.libraryGeneration != item.libraryGeneration) {
    Kurumi.showErrorToast(context, context.t.local_media.operation_failed);
    return;
  }
  final post = current.toPost();
  await Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => MixedPostDetailsPage(
        posts: [post],
        initialIndex: 0,
        initialThumbnailUrl: null,
        scrollController: null,
        disclaimer: null,
      ),
    ),
  );
}
