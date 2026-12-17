import 'dart:typed_data';

import 'package:i18n/i18n.dart';
import 'package:kurumi/material.dart';

import '../../local_media/local_media_models.dart';
import 'caption_source.dart';
import 'remix_feedback.dart';

class RemixResult extends StatelessWidget {
  const RemixResult({
    required this.source,
    required this.format,
    required this.probe,
    required this.saved,
    required this.busy,
    required this.progress,
    required this.onSave,
    required this.onOpen,
    required this.onCancel,
    required this.encoded,
    required this.onShare,
    required this.onEdit,
    super.key,
  });

  final CaptionSource source;
  final LocalMediaFormat format;
  final LocalMediaProbe probe;
  final bool saved;
  final bool busy;
  final double? progress;
  final VoidCallback onSave;
  final VoidCallback onOpen;
  final VoidCallback onCancel;
  final Uint8List encoded;
  final ValueChanged<BuildContext> onShare;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) =>
      RemixFeedback(busy: busy, builder: _build);

  Widget _build(BuildContext context, bool showProgress) {
    final t = context.t.image_text_editor;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final origin = switch (source) {
      ConvertedGifSource() => 'GIF',
      LocalCaptionSource(:final item) =>
        '${context.t.local_media.title} · #${item.id}',
      RemoteCaptionSource(:final post) =>
        '${post.origin.sourceHost} · #${post.id}',
    };
    return PopScope(
      canPop: saved && !busy,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (busy) {
          onCancel();
        } else if (!saved) {
          onEdit();
        }
      },
      child: Scaffold(
        appBar: KurumiAppBar(
          title: Text(context.t.post.action.remix),
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(4),
            child: SizedBox(
              height: 4,
              child: showProgress
                  ? LinearProgressIndicator(value: progress)
                  : null,
            ),
          ),
        ),
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final compact =
                  constraints.maxWidth <
                  MediaQuery.textScalerOf(context).scale(296);
              final density = MediaQuery.devicePixelRatioOf(context);
              final previewHeight =
                  constraints.maxHeight * (compact ? .22 : .42);
              final actions = [
                OutlinedButton.icon(
                  onPressed: busy ? null : () => onShare(context),
                  icon: const Icon(Icons.share_outlined),
                  label: Text(context.t.post.action.share),
                ),
                OutlinedButton.icon(
                  onPressed: busy ? null : onEdit,
                  icon: const Icon(Icons.edit_outlined),
                  label: Text(context.t.generic.action.edit),
                ),
              ];
              return SingleChildScrollView(
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: constraints.maxHeight),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          ColoredBox(
                            color: colors.surfaceContainerLowest,
                            child: Image(
                              image: ResizeImage(
                                MemoryImage(encoded),
                                policy: ResizeImagePolicy.fit,
                                width: (constraints.maxWidth * density).ceil(),
                                height: (previewHeight * density).ceil(),
                              ),
                              height: previewHeight,
                              fit: BoxFit.contain,
                              semanticLabel: t.preview,
                            ),
                          ),
                          Material(
                            color: colors.surfaceContainer,
                            child: Column(
                              children: [
                                ListTile(
                                  leading: Icon(
                                    saved ? Icons.check : Icons.auto_fix_high,
                                    color: colors.primary,
                                  ),
                                  title: Text(
                                    saved ? t.saved : t.result_ready,
                                    style: theme.textTheme.titleMedium,
                                  ),
                                  subtitle: Text(
                                    '${format == LocalMediaFormat.gif ? 'GIF' : 'JPG'} · ${probe.width} × ${probe.height}',
                                  ),
                                ),
                                const Divider(
                                  indent: 16,
                                  endIndent: 16,
                                  height: 1,
                                ),
                                ListTile(
                                  title: Text(
                                    source is! RemoteCaptionSource
                                        ? t.original_image
                                        : t.original_post,
                                    style: theme.textTheme.bodySmall,
                                  ),
                                  subtitle: Text(
                                    origin,
                                    style: theme.textTheme.titleSmall,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          spacing: 8,
                          children: [
                            Stack(
                              fit: StackFit.passthrough,
                              children: [
                                Visibility(
                                  visible: !showProgress,
                                  maintainState: true,
                                  maintainAnimation: true,
                                  maintainSize: true,
                                  child: FilledButton(
                                    onPressed: busy
                                        ? null
                                        : (saved ? onOpen : onSave),
                                    child: Text(
                                      saved ? t.open_local : t.save_local,
                                      textAlign: TextAlign.center,
                                    ),
                                  ),
                                ),
                                if (showProgress)
                                  Positioned.fill(
                                    child: OutlinedButton(
                                      onPressed: onCancel,
                                      child: Text(
                                        context.t.generic.action.cancel,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            if (compact)
                              ...actions
                            else
                              Row(
                                spacing: 8,
                                children: [
                                  for (final action in actions)
                                    Expanded(child: action),
                                ],
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
