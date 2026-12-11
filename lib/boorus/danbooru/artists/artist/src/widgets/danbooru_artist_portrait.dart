import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kurumi/material.dart';

import '../../../../../../core/configs/config/providers.dart';
import '../../../../../../core/posts/post/types.dart';
import '../../../../posts/details/src/artist_avatar.dart';

class DanbooruArtistPortrait extends ConsumerWidget {
  const DanbooruArtistPortrait({
    required this.artist,
    required this.source,
    required this.placeholder,
    required this.dimension,
    super.key,
  });

  final String artist;
  final String? source;
  final Widget placeholder;
  final double dimension;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final site = normalizePostSourceHost(ref.watchConfigAuth.url);
    final bytes = ref
        .watch(
          danbooruArtistAvatarProvider((
            site: site,
            artist: artist,
            source: source,
          )),
        )
        .asData
        ?.value;
    if (bytes == null) return placeholder;

    return SizedBox.square(
      dimension: dimension,
      child: ClipOval(
        child: Image.memory(
          bytes,
          fit: BoxFit.cover,
          excludeFromSemantics: true,
          frameBuilder: (context, child, frame, synchronous) =>
              frame == null && !synchronous ? placeholder : child,
          errorBuilder: (context, error, stackTrace) => placeholder,
        ),
      ),
    );
  }
}
