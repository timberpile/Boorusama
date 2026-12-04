import '../../boorus/booru/types.dart';
import '../../local_media/local_media_models.dart';
import '../../posts/filter/src/types/post_media_filter.dart';

const commonMediaFormats = {
  OriginalMediaFormat.jpg,
  OriginalMediaFormat.png,
  OriginalMediaFormat.gif,
  OriginalMediaFormat.webp,
  OriginalMediaFormat.avif,
  OriginalMediaFormat.mp4,
  OriginalMediaFormat.webm,
};

Set<OriginalMediaFormat> mediaFormatsFor(BooruType source) => switch (source) {
  BooruType.pixiv => const {
    OriginalMediaFormat.jpg,
    OriginalMediaFormat.png,
    OriginalMediaFormat.gif,
  },
  BooruType.danbooru => const {
    ...commonMediaFormats,
    OriginalMediaFormat.swf,
    OriginalMediaFormat.zip,
  },
  BooruType.e621 => const {
    OriginalMediaFormat.jpg,
    OriginalMediaFormat.png,
    OriginalMediaFormat.gif,
    OriginalMediaFormat.webp,
    OriginalMediaFormat.mp4,
    OriginalMediaFormat.webm,
    OriginalMediaFormat.swf,
  },
  BooruType.philomena => const {
    OriginalMediaFormat.jpg,
    OriginalMediaFormat.png,
    OriginalMediaFormat.gif,
    OriginalMediaFormat.webp,
    OriginalMediaFormat.svg,
    OriginalMediaFormat.mp4,
    OriginalMediaFormat.webm,
  },
  BooruType.rule34video => const {OriginalMediaFormat.mp4},
  BooruType.localMedia => {
    for (final format in LocalMediaFormat.values)
      OriginalMediaFormat.fromExtension(format.extension)!,
  },
  _ => commonMediaFormats,
};
