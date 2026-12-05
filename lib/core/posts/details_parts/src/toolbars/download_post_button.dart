// Dart imports:
import 'dart:math';

// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';
import 'package:material_symbols_icons/symbols.dart';

// Project imports:
import '../../../../configs/config/providers.dart';
import '../../../../configs/config/types.dart';
import '../../../../content/content_access_provider.dart';
import '../../../../content/content_media_access.dart';
import '../../../../downloads/downloader/providers.dart';
import '../../../../downloads/urls/providers.dart';
import '../../../../downloads/urls/types.dart';
import '../../../post/types.dart';

class DownloadPostButton extends ConsumerStatefulWidget {
  const DownloadPostButton({
    required this.post,
    super.key,
    this.small = false,
    this.download,
    this.menuItem = false,
    this.onMenuAction,
  });

  final Post post;
  final bool small;
  final bool menuItem;
  final VoidCallback? onMenuAction;
  final void Function({DownloadSource? source})? download;

  static void Function({DownloadSource? source})? action(
    BuildContext context,
    WidgetRef ref,
    Post post,
  ) {
    final auth = ref.watchConfigAuth;
    if (auth.anonymousReadScope != null) return null;
    final access = watchContentMediaAccess(ref, auth, post: post);
    if (!access.allowed) return null;
    final sources = ref.watch(downloadSourceProvider(auth));
    if (sources is ReactiveDownloadSourceProvider &&
        (sources.watchDownloadSources(ref, post)?.isEmpty ?? false)) {
      return null;
    }
    final key = access.key;
    bool current() =>
        context.mounted &&
        (key == null ||
            (ref.read(currentContentAccessKeyProvider) == key &&
                ref.read(contentAccessContextProvider(key))?.config?.auth ==
                    auth &&
                (ref
                        .read(
                          contentPostVisibilityProvider((
                            access: key,
                            post: post,
                          )),
                        )
                        .asData
                        ?.value ??
                    false)));
    final config = ref.watchConfigDownload;
    return ({source}) {
      if (!current()) return;
      ref
          .read(
            downloadNotifierProvider(
              ref.read(downloadNotifierParamsProvider((auth, config))),
            ).notifier,
          )
          .download(
            post,
            quality: source?.quality,
            overrideUrl: source?.url,
            isCurrent: current,
          );
    };
  }

  @override
  ConsumerState<DownloadPostButton> createState() => _DownloadPostButtonState();
}

class _DownloadPostButtonState extends ConsumerState<DownloadPostButton> {
  final _controller = AnchorController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final download =
        widget.download ?? DownloadPostButton.action(context, ref, widget.post);
    if (download == null) return const SizedBox.shrink();
    final downloadSources = ref.watch(
      downloadSourceProvider(ref.watchConfigAuth),
    );
    final reactive = downloadSources is ReactiveDownloadSourceProvider;
    final sources = switch (downloadSources) {
      final ReactiveDownloadSourceProvider source =>
        source.watchDownloadSources(ref, widget.post),
      _ => downloadSources?.getDownloadSources(context, widget.post),
    };
    if (reactive && (sources?.isEmpty ?? false)) return const SizedBox.shrink();
    final hasAlternatives = (sources?.length ?? 0) > (reactive ? 1 : 0);
    final qualityTitle = reactive
        ? context.t.video_player.video_quality
        : context.t.settings.download.quality;

    return _PopupMenuButton(
      enable: hasAlternatives,
      controller: _controller,
      qualityTitle: qualityTitle,
      items: [
        ...?sources?.map(
          (e) => KurumiPopupMenuItem(
            title: Text(e.name),
            onTap: () {
              download(source: e);
              widget.onMenuAction?.call();
            },
          ),
        ),
      ],
      child: widget.menuItem
          ? GestureDetector(
              onLongPress: hasAlternatives ? _controller.show : null,
              child: KurumiPopupMenuItem(
                hideOnTap: false,
                title: Text(context.t.download.download),
                icon: const Icon(Symbols.download),
                onTap: () {
                  download();
                  widget.onMenuAction?.call();
                },
                trailing: hasAlternatives
                    ? IconButton(
                        tooltip: qualityTitle,
                        onPressed: _controller.show,
                        icon: const Icon(Icons.chevron_right),
                      )
                    : null,
              ),
            )
          : KurumiActionIconButton(
              tooltip: context.t.download.download,
              iconSize: widget.small ? 20 : 24,
              showDropdown: hasAlternatives,
              onPressed: download,
              onLongPress: hasAlternatives ? _controller.show : null,
              icon: const Icon(Symbols.download),
            ),
    );
  }
}

class _PopupMenuButton extends ConsumerWidget {
  const _PopupMenuButton({
    required this.items,
    required this.controller,
    required this.enable,
    required this.child,
    required this.qualityTitle,
  });

  final List<Widget> items;
  final Widget child;
  final AnchorController controller;
  final bool enable;
  final String qualityTitle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!enable) return child;

    return KurumiAnchor(
      controller: controller,
      overlayBuilder: (context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.all(8),
              child: Text(qualityTitle),
            ),
            const SizedBox(width: 200, child: Divider()),
            Container(
              constraints: BoxConstraints(
                maxWidth: min(MediaQuery.widthOf(context), 200),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: items,
              ),
            ),
          ],
        ),
      ),
      child: child,
    );
  }
}
