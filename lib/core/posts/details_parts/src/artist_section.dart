// Package imports:
import 'package:flutter/rendering.dart' show OverflowBoxFit;
import 'package:flutter_html/flutter_html.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';
import 'package:material_symbols_icons/symbols.dart';

// Project imports:
import '../../../../foundation/html.dart';
import '../../../../foundation/url_launcher.dart';
import '../../../artists/types.dart';
import '../../../comments/types.dart';
import '../../details/src/widgets/native_metadata_selection.dart';
import '../../sources/types.dart';
import 'source_link.dart';

enum TranlationState {
  original,
  translated,
}

extension on TranlationState {
  TranlationState get alternate => switch (this) {
    TranlationState.original => TranlationState.translated,
    TranlationState.translated => TranlationState.original,
  };

  String actionLabel(BuildContext context) => switch (this) {
    TranlationState.original => context.t.post.detail.show_original,
    TranlationState.translated => context.t.post.detail.show_translated,
  };
}

class ArtistSection extends ConsumerStatefulWidget {
  const ArtistSection({
    required this.commentary,
    required this.artistTags,
    required this.source,
    this.inlineAction,
    this.onArtistTap,
    this.artistAvatarBuilder,
    this.collapseLongDescription = false,
    super.key,
  });

  final ArtistCommentary commentary;
  final Set<String> artistTags;
  final PostSource source;
  final Widget? inlineAction;
  final ValueChanged<String>? onArtistTap;
  final Widget Function(String name, Widget placeholder)? artistAvatarBuilder;
  final bool collapseLongDescription;

  @override
  ConsumerState<ArtistSection> createState() => _ArtistSectionState();
}

class _ArtistSectionState extends ConsumerState<ArtistSection> {
  late var _showOriginal =
      !widget.collapseLongDescription && !commentary.isTranslated;

  TranlationState get display =>
      _showOriginal ||
          (widget.collapseLongDescription && !commentary.isTranslated)
      ? TranlationState.original
      : TranlationState.translated;

  void onChanged(TranlationState state) {
    setState(() {
      _showOriginal = state == TranlationState.original;
    });
  }

  ArtistCommentary get commentary => widget.commentary;
  Set<String> get artistTags =>
      widget.artistTags.where((tag) => tag.trim().isNotEmpty).toSet();

  @override
  Widget build(BuildContext context) {
    final tags = artistTags;
    final url = widget.source.url;
    final uri = Uri.tryParse(url ?? '');
    final usableUrl =
        uri != null &&
            (uri.scheme == 'https' || uri.scheme == 'http') &&
            uri.host.isNotEmpty
        ? url
        : null;
    return Container(
      padding: const EdgeInsets.only(
        bottom: 8,
      ),
      child: Wrap(
        children: [
          if (tags.isNotEmpty)
            _Link(
              commentary: commentary,
              display: display,
              artistTags: tags,
              url: usableUrl,
              inlineAction: widget.inlineAction,
              onArtistTap: widget.onArtistTap,
              artistAvatarBuilder: widget.artistAvatarBuilder,
              onChanged: onChanged,
            )
          else if (widget.collapseLongDescription && commentary.isTranslated)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: TextButton(
                  onPressed: () => onChanged(display.alternate),
                  child: Text(display.alternate.actionLabel(context)),
                ),
              ),
            ),
          _buildDescription(context),
        ],
      ),
    );
  }

  Widget _buildDescription(BuildContext context) {
    final data = commentary.isEmpty
        ? null
        : getDescriptionText(display, commentary);
    final selectionRegistrar = NativeMetadataSelectionScope.registrarOf(
      context,
    );

    Widget buildHtml(bool? contentFocusEnabled) {
      if (data == null || (widget.collapseLongDescription && data.isEmpty)) {
        return const SizedBox.shrink();
      }

      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: AppHtml(
          selectionRegistrar: selectionRegistrar,
          contentFocusEnabled: contentFocusEnabled,
          style: {
            'body': Style(whiteSpace: WhiteSpace.pre, margin: Margins.zero),
            'h2': Style(
              margin: Margins.zero,
              padding: HtmlPaddings.only(top: 4, bottom: 8),
            ),
          },
          data: data,
          onLinkTap: (url, attributes, element) => url != null
              ? launchExternalUrl(
                  Uri.parse(url),
                  launcher: ref.read(externalUrlLauncherProvider),
                )
              : null,
        ),
      );
    }

    if (widget.collapseLongDescription) {
      return _CollapsibleArtistDescription(buildHtml: buildHtml);
    }

    final description = buildHtml(null);
    // A zero-duration AnimatedSize can mark itself dirty during layout
    // when the viewer's asynchronous commentary changes size.
    if (KurumiTheme.maybeBehaviorOf(context)?.reduceMotion ?? false) {
      return description;
    }

    return KurumiAnimatedCrossFade(
      firstChild: const SizedBox.shrink(),
      secondChild: description,
      crossFadeState: commentary.isEmpty
          ? CrossFadeState.showFirst
          : CrossFadeState.showSecond,
      duration: const Duration(milliseconds: 80),
    );
  }
}

class _CollapsibleArtistDescription extends StatefulWidget {
  const _CollapsibleArtistDescription({required this.buildHtml});

  final Widget Function(bool contentFocusEnabled) buildHtml;

  @override
  State<_CollapsibleArtistDescription> createState() =>
      _CollapsibleArtistDescriptionState();
}

class _CollapsibleArtistDescriptionState
    extends State<_CollapsibleArtistDescription> {
  double? _naturalHeight;
  var _expanded = false;

  @override
  Widget build(BuildContext context) {
    final collapsedHeight = MediaQuery.sizeOf(context).height * 0.25;
    final naturalHeight = _naturalHeight;
    final overflows = naturalHeight != null && naturalHeight > collapsedHeight;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Layout caps the visible height immediately. The full child height is
        // reported after layout to decide whether to offer the toggle.
        Semantics(
          container: true,
          explicitChildNodes: true,
          child: ClipRect(
            clipBehavior: _expanded ? Clip.none : Clip.hardEdge,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: _expanded ? double.infinity : collapsedHeight,
              ),
              child: OverflowBox(
                alignment: AlignmentDirectional.topStart,
                fit: OverflowBoxFit.deferToChild,
                maxHeight: double.infinity,
                child: KurumiMeasureSize(
                  onChange: (size) {
                    if (mounted && _naturalHeight != size.height) {
                      setState(() => _naturalHeight = size.height);
                    }
                  },
                  child: widget.buildHtml(
                    _expanded || (naturalHeight != null && !overflows),
                  ),
                ),
              ),
            ),
          ),
        ),
        if (overflows)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Semantics(
              container: true,
              expanded: _expanded,
              child: TextButton(
                onPressed: () => setState(() => _expanded = !_expanded),
                child: Text(
                  _expanded
                      ? context.t.post.detail.show_less
                      : context.t.post.detail.show_more,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

String getDescriptionText(
  TranlationState currentState,
  ArtistCommentary commentary,
) {
  final titleTranslated = commentary.translatedTitle != ''
      ? '<h2>${commentary.translatedTitle}</h2>'
      : '';
  final titleOriginal = commentary.originalTitle != ''
      ? '<h2>${commentary.originalTitle}</h2>'
      : '';

  return parseTextToHtml(
    currentState == TranlationState.translated
        ? '$titleTranslated${commentary.translatedDescription}'
        : '$titleOriginal${commentary.originalDescription}',
  );
}

class _Link extends StatelessWidget {
  const _Link({
    required this.commentary,
    required this.display,
    required this.artistTags,
    required this.onChanged,
    this.inlineAction,
    this.onArtistTap,
    this.artistAvatarBuilder,
    this.url,
  });

  final ArtistCommentary commentary;
  final TranlationState display;
  final Set<String> artistTags;
  final String? url;
  final void Function(TranlationState state) onChanged;
  final Widget? inlineAction;
  final ValueChanged<String>? onArtistTap;
  final Widget Function(String name, Widget placeholder)? artistAvatarBuilder;

  @override
  Widget build(BuildContext context) {
    return SourceLink(
      name: artistTags.first,
      title: Text(artistTags.join(' ')),
      url: url,
      avatarBuilder: (placeholder) {
        final avatar =
            artistAvatarBuilder?.call(artistTags.first, placeholder) ??
            placeholder;
        if (onArtistTap == null) return avatar;
        final label = context.t.post.action.view_artist;
        if (artistTags.length == 1) {
          final artist = artistTags.single;
          return IconButton(
            tooltip: '$label: $artist',
            padding: const EdgeInsets.all(4),
            iconSize: 40,
            icon: avatar,
            onPressed: () => onArtistTap!(artist),
          );
        }
        final artists = artistTags.toList()..sort();
        return Tooltip(
          message: label,
          child: KurumiPopupMenuButton(
            semanticLabel: label,
            maxWidth: 320,
            items: [
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(context).height * .5,
                ),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final artist in artists)
                        KurumiPopupMenuItem(
                          title: Text(artist),
                          onTap: () => onArtistTap!(artist),
                        ),
                    ],
                  ),
                ),
              ),
            ],
            child: SizedBox.square(
              dimension: 48,
              child: Center(child: avatar),
            ),
          ),
        );
      },
      actionBuilder: () {
        final actions = <Widget>[
          if (commentary.isTranslated)
            KurumiPopupMenuButton(
              icon: const Icon(Symbols.keyboard_arrow_down),
              iconPadding: EdgeInsets.zero,
              items: [
                KurumiPopupMenuItem(
                  title: Text(display.alternate.actionLabel(context)),
                  onTap: () => onChanged(display.alternate),
                ),
              ],
            ),
          ?inlineAction,
        ];

        return switch (actions) {
          [] => const SizedBox.shrink(),
          [final action] => action,
          _ => Wrap(
            alignment: WrapAlignment.end,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 4,
            children: actions,
          ),
        };
      },
    );
  }
}
