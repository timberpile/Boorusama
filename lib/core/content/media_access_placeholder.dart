import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';
import 'package:material_symbols_icons/symbols.dart';

/// A denied image is independent of the developer loading preference.
class MediaAccessPlaceholder extends StatelessWidget {
  const MediaAccessPlaceholder({super.key, this.blacklisted = false})
    : cover = false;

  const MediaAccessPlaceholder.blacklistedCover({super.key})
    : cover = true,
      blacklisted = true;

  final bool blacklisted;
  final bool cover;

  @override
  Widget build(BuildContext context) {
    final colors = Kurumi.themeOf(context).colorScheme;
    final label = blacklisted
        ? context.t.blacklisted_tags.media_hidden
        : context.t.content_viewer.page_unavailable;
    final icon = Icon(
      blacklisted ? Symbols.visibility_off : Symbols.broken_image,
      semanticLabel: cover ? label : null,
      color: colors.onSurfaceVariant,
    );
    return ColoredBox(
      color: colors.surfaceContainerLow,
      child: Center(
        child: cover
            ? icon
            : Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    icon,
                    const SizedBox(height: 8),
                    Flexible(
                      child: Text(
                        label,
                        textAlign: TextAlign.center,
                        style: TextStyle(color: colors.onSurfaceVariant),
                      ),
                    ),
                  ],
                ),
              ),
      ),
    );
  }
}
