import 'package:equatable/equatable.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

import 'caption_composition.dart';
import 'remix_dialog_actions.dart';

/// Compare rendered edits, not camera, selection, text placeholders or redo
/// history. Returning to the saved composition must also clear the warning.
class RemixEdits extends Equatable {
  RemixEdits(
    RemixFrame frame,
    List<ImageCaption> captions,
    List<InkStroke> strokes,
  ) : props = [
        frame.crop,
        frame.mirror,
        for (final c in captions)
          if (!c.isEmpty)
            (
              c.text,
              c.center,
              c.size,
              c.angle,
              c.alignment,
              c.direction,
              c.color,
              c.font,
              c.background,
              c.mirrorBackground,
              c.mirrorBackgroundVertical,
            ),
        List.of(strokes),
      ];

  @override
  final List<Object> props;
}

Future<bool?> confirmRemixDiscard(BuildContext context) => showDialog<bool>(
  context: context,
  builder: (context) {
    final t = context.t.image_text_editor;
    final theme = Theme.of(context);
    return KurumiDialog(
      width: 360,
      screenInset: 16,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            Text(t.discard_changes, style: theme.textTheme.titleLarge),
            RemixDialogActions(
              outlinedLabel: t.discard,
              outlinedColor: theme.colorScheme.error,
              onOutlined: () => Navigator.pop(context, true),
              filledLabel: t.keep_editing,
              onFilled: () => Navigator.pop(context, false),
            ),
          ],
        ),
      ),
    );
  },
);
