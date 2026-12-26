// Package imports:
import 'package:foundation/widgets.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

// Project imports:
import '../../../../../foundation/display.dart';

import '../../../../../foundation/utils/int_utils.dart';
import 'post_grid_controller.dart';

const _tagThreshold = 30;

class BlacklistControls extends StatelessWidget {
  const BlacklistControls({
    required this.hiddenTags,
    required this.onChanged,
    required this.onEnableAll,
    required this.onDisableAll,
    required this.axis,
    this.labelFor,
    this.canReset = false,
    this.lockedTags = const {},
    super.key,
  });

  final bool canReset;
  final List<HiddenData>? hiddenTags;
  final Set<String> lockedTags;
  final void Function(String tag, bool value) onChanged;
  final VoidCallback onEnableAll;
  final VoidCallback onDisableAll;
  final Axis axis;
  final String Function(String name)? labelFor;

  @override
  Widget build(BuildContext context) {
    if (hiddenTags == null) {
      return const SizedBox(
        height: 36,
        width: 36,
      );
    }

    final spellings = <String, Set<String>>{};
    for (final tag in hiddenTags!) {
      (spellings[tag.name.replaceAll('_', ' ')] ??= {}).add(tag.name);
    }
    String label(String rule) {
      final text = rule.replaceAll('_', ' ');
      return spellings[text]!.length > 1 ? rule : text;
    }

    final tags = [
      for (final tag in hiddenTags!)
        _BadgedChip(
          label: labelFor?.call(tag.name) ?? label(tag.name),
          count: tag.count,
          active: tag.active,
          onChanged: lockedTags.contains(tag.name)
              ? null
              : (value) => onChanged(tag.name, value),
        ),
    ];

    final personal = hiddenTags!.where((tag) => !lockedTags.contains(tag.name));
    Widget action(String label, String hint, VoidCallback onPressed) => Tooltip(
      message: hint,
      excludeFromSemantics: true,
      child: KurumiMaterialActionChip(
        shape: const StadiumBorder(),
        side: BorderSide(color: Theme.of(context).colorScheme.outline),
        label: Semantics(hint: hint, child: Text(label)),
        onPressed: onPressed,
      ),
    );
    final labels = context.t.blacklisted_tags;
    final actions = [
      if (personal.any((tag) => tag.active))
        action(labels.disable_all, labels.pause_all_hint, onDisableAll),
      if (canReset || personal.any((tag) => !tag.active))
        action(labels.reenable_all, labels.reset_hint, onEnableAll),
    ];
    final tagsNonPaginated = [...tags, ...actions];

    return Padding(
      padding: EdgeInsets.only(
        left: 8,
        right: 8,
        top: kPreferredLayout.isMobile ? 4 : 0,
        bottom: 2,
      ),
      child: axis == Axis.horizontal
          ? Builder(
              builder: (context) {
                // if more than threshold tags, paginate
                if (tags.length > _tagThreshold) {
                  return _TagPages(
                    allTags: tags,
                    threshold: _tagThreshold,
                    actions: actions,
                  );
                } else {
                  if (tags.length > 1) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Wrap(spacing: 8, runSpacing: 4, children: tags),
                        if (actions.isNotEmpty)
                          Wrap(spacing: 8, children: actions),
                      ],
                    );
                  }
                  return Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 4,
                    runSpacing: 4,
                    children: tagsNonPaginated,
                  );
                }
              },
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final tag in tagsNonPaginated)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: 4,
                    ),
                    child: tag,
                  ),
              ],
            ),
    );
  }
}

class _TagPages extends StatefulWidget {
  const _TagPages({
    required this.allTags,
    required this.threshold,
    required this.actions,
  });

  final List<Widget> allTags;
  final int threshold;
  final List<Widget> actions;

  @override
  State<_TagPages> createState() => _TagPagesState();
}

class _TagPagesState extends State<_TagPages> {
  var _currentPage = 1;

  @override
  void didUpdateWidget(covariant _TagPages oldWidget) {
    super.didUpdateWidget(oldWidget);
    _currentPage = _currentPage.clamp(
      1,
      calculateTotalPage(widget.allTags.length, widget.threshold) ?? 1,
    );
  }

  @override
  Widget build(BuildContext context) {
    final currentPage = _currentPage;

    final tags = widget.allTags
        .skip((currentPage - 1) * widget.threshold)
        .take(widget.threshold)
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 4,
          runSpacing: 4,
          children: tags,
        ),
        const SizedBox(height: 8),
        Wrap(spacing: 4, children: widget.actions),
        PageSelector(
          pageInput: false,
          currentPage: currentPage,
          totalResults: widget.allTags.length,
          itemPerPage: widget.threshold,
          onPrevious: () {
            final page = currentPage - 1;
            _setPage(page);
          },
          onNext: () {
            final page = currentPage + 1;
            _setPage(page);
          },
          onPageSelect: (page) {
            _setPage(page);
          },
        ),
      ],
    );
  }

  void _setPage(int page) {
    // make sure page is within bounds
    final effectivePage = page.clamp(
      1,
      calculateTotalPage(widget.allTags.length, widget.threshold) ?? 1,
    );

    setState(() => _currentPage = effectivePage);
  }
}

class _BadgedChip extends StatelessWidget {
  const _BadgedChip({
    required this.label,
    required this.count,
    required this.active,
    required this.onChanged,
  });

  final int count;
  final bool active;
  final String label;
  final void Function(bool value)? onChanged;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Kurumi.themeOf(context).colorScheme;

    return Badge(
      isLabelVisible: count > 0,
      offset: switch (count.digitCount()) {
        < 2 => const Offset(0, -4),
        2 => const Offset(-4, -4),
        3 => const Offset(-8, -4),
        _ => const Offset(-12, -4),
      },
      backgroundColor: colorScheme.primary,
      label: Text(
        count.toString(),
        style: TextStyle(
          color: colorScheme.onPrimary,
          fontWeight: FontWeight.bold,
        ),
      ),
      child: KurumiMaterialChoiceChip(
        showCheckmark: false,
        avatar: active
            ? null
            : Icon(
                Icons.pause,
                size: 18,
                semanticLabel: context.t.blacklisted_tags.paused,
                color: colorScheme.onSurface,
              ),
        labelStyle: TextStyle(color: colorScheme.onSurface),

        selected: active,
        side: BorderSide(
          color: active ? colorScheme.hintColor : colorScheme.outline,
          width: 0.7,
        ),
        backgroundColor: colorScheme.surface,
        label: label.contains('\n')
            ? Text(label, softWrap: true, maxLines: 5)
            : Text(label),
        onSelected: onChanged,
      ),
    );
  }
}
