import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';
import 'package:selection_mode/selection_mode.dart';

import '../../../../../../boorus/registry.dart';
import '../../../../../foundation/loggers.dart';
import '../../../../boorus/engine/types.dart';
import '../../../../configs/config/types.dart';
import '../../../../navigation/destination_activity.dart';
import '../../../../selection/ordered_selection_controller.dart';
import '../../../../widgets/multi_select_button.dart';
import '../types/native_favorite_selection.dart';

/// Only an authenticated own-list route can assert membership from a row.
class NativeFavoriteOwnList extends InheritedWidget {
  const NativeFavoriteOwnList({
    required this.profileId,
    required super.child,
    super.key,
  });

  final String profileId;

  static String? profileIdOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<NativeFavoriteOwnList>()
      ?.profileId;

  @override
  bool updateShouldNotify(NativeFavoriteOwnList oldWidget) =>
      profileId != oldWidget.profileId;
}

// Replacing an own-list grid after the first write would invalidate the rest
// of the selection. Publish membership immediately but refresh once at the end.
typedef _Batch = ({
  Set<String> profiles,
  ({String label, IconData icon, bool textOnly})? pending,
});
final _batches =
    StateProvider.autoDispose<Map<SelectionModeController, _Batch>>(
      (_) => const {},
    );

bool nativeFavoriteBatchActive(WidgetRef ref, String profileId) => ref.watch(
  _batches.select(
    (jobs) => jobs.values.any((job) => job.profiles.contains(profileId)),
  ),
);

Future<NativeFavoriteResult> _apply(
  ProviderContainer owner,
  NativeFavoriteSelectionTarget target,
  NativeFavoriteIntent intent,
  bool Function() current,
  CancelToken attempt,
) async {
  final logger = owner.read(loggerProvider);
  final deadline = Timer(
    const Duration(seconds: 45),
    () => attempt.cancel(TimeoutException('Favorite action timed out')),
  );
  NativeFavoriteResult result = NativeFavoriteOutcome.failed;
  try {
    result = await target.apply(
      intent,
      () => !attempt.isCancelled && current(),
      attempt,
    );
  } catch (_) {
    // Transport errors may contain private URLs or account data.
  } finally {
    deadline.cancel();
  }
  if (result == NativeFavoriteOutcome.failed ||
      result is NativeFavoriteVisibilityWarning) {
    logger.warn(
      'Favorites',
      'Selection ${target.unit.name} action unconfirmed',
    );
  }
  return result;
}

String _units(
  BuildContext context,
  List<NativeFavoriteSelectionTarget> targets, {
  bool keepTogether = false,
}) {
  final t = context.t;
  final strings = t.post.action;
  int count(NativeFavoriteUnit unit) =>
      targets.where((target) => target.unit == unit).length;
  final works = count(NativeFavoriteUnit.work);
  final galleries = count(NativeFavoriteUnit.gallery);
  final videos = count(NativeFavoriteUnit.video);
  return [
        if (works > 0) t.content_viewer.work_counter(n: works),
        if (galleries > 0) strings.selection_favorites_galleries(n: galleries),
        if (videos > 0) strings.selection_favorites_videos(n: videos),
      ]
      .map((unit) => keepTogether ? unit.replaceAll(' ', '\u00a0') : unit)
      .join(' · ');
}

MultiSelectButton? buildNativeFavoriteSelectionAction(
  BuildContext context,
  WidgetRef ref, {
  required List<NativeFavoriteSelectionSource?> sources,
  required SelectionModeController selection,
  required bool Function() sourceIsCurrent,
  int separatePostCount = 0,
}) {
  // Resolve every occurrence before collapsing Pages into Works or Galleries.
  // Only Posts with their own explicitly labelled repository action are separate.
  if (sources.isEmpty ||
      sources.length + separatePostCount != selection.selection.length) {
    return null;
  }
  final registry = ref.watch(booruRegistryProvider);
  final targets = <Object, NativeFavoriteSelectionTarget>{};
  final previews = <Object, VoidCallback>{};
  final bindings = <bool Function()>[];

  for (final source in sources) {
    if (source == null) return null;
    final auth = source.config.auth;
    final adapter = registry.getFavoriteSelection(auth.booruType);
    if (adapter == null ||
        ref.watch(booruFavoritesCapabilityProvider(auth)).actions.adapter !=
            FavoritesActionAdapter.engine) {
      return null;
    }
    final target = adapter(ref, source);
    if (target == null) return null;
    final previous = targets[target.identity];
    if (previous != null &&
        (previous.unit != target.unit ||
            previous.id != target.id ||
            previous.favorited != target.favorited ||
            previous.alreadyFavorite != target.alreadyFavorite ||
            previous.warning?.requested != target.warning?.requested ||
            previous.warning?.actual != target.warning?.actual)) {
      return null;
    }
    targets[target.identity] = target;
    // A saved Work and its Pages share one target. Prefer opening the Work.
    if (source.group != null || !previews.containsKey(target.identity)) {
      previews[target.identity] = source.onPreview;
    }
    if (source.isBindingCurrent case final check?) bindings.add(check);
    if (previous != null) bindings.add(previous.isCurrent);
  }

  Set<Object> selectionKeys() => switch (selection) {
    final OrderedSelectionController<Object> ordered => ordered.selectedKeys,
    _ => selection.selection.toSet(),
  };
  final selectedKeys = selectionKeys();
  bool current() =>
      context.mounted &&
      NavigationActivity.selectionChromeOf(context) &&
      selection.isActive &&
      setEquals(selectedKeys, selectionKeys()) &&
      sourceIsCurrent() &&
      bindings.every((check) => check());

  final selected = targets.values.toList(growable: false);
  final strings = context.t.post.action;
  final remove = selected.every((t) => t.favorited ?? false);
  final title = remove ? strings.unfavorite : strings.favorite;
  final icon = remove ? Icons.favorite : Icons.favorite_border;
  final direct = selected.every(
    (t) => t.warning == null && (!t.canAdd || !t.choosePrivacy),
  );
  // A modal decision already blocks input. Keep its trigger focusable for Back.
  final pending = ref.watch(
    _batches.select((jobs) => jobs[selection]?.pending),
  );
  final scoped = separatePostCount > 0;
  final batch = remove ? selected : selected.where((t) => t.canAdd).toList();
  final units = batch.map((target) => target.unit).toSet();
  final textOnly = scoped && direct && units.length > 1;
  final menu = batch.isEmpty
      ? strings.selection_favorites_visibility
      : !scoped
      ? title
      : units.length > 1
      ? strings.selection_favorites_scoped(
          action: title,
          // Without a choice dialog, disclose the scope before the first write.
          targets: direct
              ? _units(context, batch, keepTogether: true)
              : batch.length,
        )
      : switch (units.single) {
          NativeFavoriteUnit.work => strings.selection_favorites_works(
            action: title,
            n: batch.length,
          ),
          NativeFavoriteUnit.gallery =>
            strings.selection_favorites_gallery_action(
              action: title,
              n: batch.length,
            ),
          NativeFavoriteUnit.video => strings.selection_favorites_video_action(
            action: title,
            n: batch.length,
          ),
        };
  final workVisibility = {
    if (remove)
      for (final target in selected)
        if (target.choosePrivacy) target.alreadyFavorite,
  };
  final visibility = context.t.pixiv.explore.follow_restrict;
  final both = '${visibility.public}/${visibility.private}';
  final qualifier =
      workVisibility.contains(NativeFavoriteOutcome.alreadyUnknownVisibility)
      ? '$both?'
      : workVisibility.contains(NativeFavoriteOutcome.alreadyPrivate)
      ? workVisibility.length == 1
            ? visibility.private
            : both
      : null;
  final label = qualifier == null
      ? menu
      : context.t.pixiv.favorites.with_visibility(
          action: menu,
          visibility: qualifier,
        );

  Future<void> execute() async {
    if (!current()) return;
    final foreground = NavigationActivity.captureForeground(context);
    if (!foreground()) return;
    final owner = ProviderScope.containerOf(context, listen: false);
    if (owner.read(_batches).containsKey(selection)) return;
    final lease = owner.listen(_batches, (_, _) {});
    final lock = owner.read(_batches.notifier);
    lock.state = {
      ...lock.state,
      selection: (
        profiles: {for (final source in sources) ?source?.config.id},
        pending: direct ? (label: label, icon: icon, textOnly: textOnly) : null,
      ),
    };
    var selectionChanged = false;
    CancelToken? attempt;
    void observeSelection() {
      if (!setEquals(selectedKeys, selectionKeys()) || !selection.isActive) {
        selectionChanged = true;
        attempt?.cancel();
      }
    }

    selection.addListener(observeSelection);
    try {
      bool valid() =>
          !selectionChanged &&
          foreground() &&
          current() &&
          selected.every((t) => t.isCurrent());
      if (!valid()) return;
      NativeFavoriteIntent? intent;
      final results = <NativeFavoriteSelectionTarget, NativeFavoriteResult>{};
      if (direct) {
        intent = remove
            ? NativeFavoriteIntent.remove
            : NativeFavoriteIntent.add;
        for (final target in selected) {
          if (!valid()) return;
          if (!remove && !target.canAdd) {
            results[target] = target.alreadyFavorite;
            continue;
          }
          attempt = CancelToken();
          results[target] = await _apply(
            owner,
            target,
            intent,
            valid,
            attempt,
          );
        }
        if (!context.mounted ||
            !valid() ||
            results.values.every(
              (r) =>
                  r is NativeFavoriteOutcome &&
                  r != NativeFavoriteOutcome.failed,
            )) {
          return;
        }
      }
      final inspect = await showDialog<NativeFavoriteSelectionTarget>(
        context: context,
        barrierDismissible: false,
        builder: (_) => KurumiDismissible.route(
          child: FocusScope(
            autofocus: true,
            child: _SelectionFavoriteDialog(
              owner: owner,
              intent: intent,
              results: results,
              targets: selected,
              itemCount: sources.length,
              isCurrent: () => !selectionChanged && current(),
            ),
          ),
        ),
      );
      if (inspect != null) {
        await WidgetsBinding.instance.endOfFrame;
        if (!selectionChanged && current() && inspect.isCurrent()) {
          previews[inspect.identity]?.call();
        }
      }
    } finally {
      selection.removeListener(observeSelection);
      if (lock.mounted) lock.state = {...lock.state}..remove(selection);
      lease.close();
    }
  }

  return MultiSelectButton(
    key: const Key('native-favorite-selection'),
    primary: true,
    textOnly: pending?.textOnly ?? textOnly,
    name: pending?.label ?? label,
    wrapLabel: true,
    icon: Icon(pending?.icon ?? icon),
    onPressed: pending == null ? execute : null,
  );
}

class _SelectionStatus {
  _SelectionStatus(List<NativeFavoriteSelectionTarget> targets)
    : added = targets.where((target) => target.favorited ?? false).length,
      removed = targets.where((target) => target.favorited == false).length,
      count = targets.length;

  final int added;
  final int removed;
  final int count;
  int get unknown => count - added - removed;
}

class _SelectionFavoriteDialog extends StatefulWidget {
  const _SelectionFavoriteDialog({
    required this.owner,
    required this.intent,
    required this.results,
    required this.targets,
    required this.itemCount,
    required this.isCurrent,
  });

  final ProviderContainer owner;
  final NativeFavoriteIntent? intent;
  final Map<NativeFavoriteSelectionTarget, NativeFavoriteResult> results;
  final List<NativeFavoriteSelectionTarget> targets;
  final int itemCount;
  final bool Function() isCurrent;

  @override
  State<_SelectionFavoriteDialog> createState() =>
      _SelectionFavoriteDialogState();
}

class _SelectionFavoriteDialogState extends State<_SelectionFavoriteDialog> {
  // Privacy and mutation progress are independent: a warned Work can still
  // need removal, even after a successful read of its visibility.
  late final _warnings =
      <NativeFavoriteSelectionTarget, NativeFavoriteVisibilityWarning>{
        for (final target in widget.targets) target: ?target.warning,
      };
  final _results = <NativeFavoriteSelectionTarget, NativeFavoriteOutcome>{};
  late final _status = _SelectionStatus(widget.targets);
  late final _addable = widget.targets
      .where((target) => target.canAdd)
      .toList(growable: false);
  late final _privacy = _addable.any((target) => target.choosePrivacy);
  late final _mixed =
      widget.targets.map((target) => target.unit).toSet().length > 1;
  late final _ordinary = _addable.any((target) => !target.choosePrivacy);
  NativeFavoriteIntent? _intent;
  CancelToken? _attempt;
  var _running = false;
  var _cancelled = false;
  var _stale = false;
  final _subscriptions = <ProviderSubscription<Object?>>[];

  bool get _current =>
      !_stale &&
      widget.isCurrent() &&
      widget.targets.every((target) => target.isCurrent());

  @override
  void initState() {
    super.initState();
    _intent = widget.intent;
    for (final entry in widget.results.entries) {
      _record(entry.key, _intent!, entry.value);
    }
    final dependencies = {
      for (final target in widget.targets) ...target.actorDependencies,
    };
    for (final dependency in dependencies) {
      _subscriptions.add(
        widget.owner.listen(dependency, (_, _) {
          if (_stale ||
              !mounted ||
              widget.targets.every((t) => t.isCurrent())) {
            return;
          }
          _stale = true;
          _attempt?.cancel();
          // A provider can be recomputed while the source grid is building.
          scheduleMicrotask(() {
            if (mounted) setState(() {});
          });
        }),
      );
    }
  }

  @override
  void dispose() {
    for (final subscription in _subscriptions) {
      subscription.close();
    }
    _attempt?.cancel();
    super.dispose();
  }

  Future<void> _run(
    NativeFavoriteIntent intent,
    List<NativeFavoriteSelectionTarget> batch,
  ) async {
    if (_running || _stale || batch.isEmpty) return;
    final foreground = NavigationActivity.captureForeground(context);
    if (!foreground()) return;
    setState(() {
      _intent ??= intent;
      _running = true;
      _cancelled = false;
    });

    for (final target in batch) {
      if (_cancelled || !mounted) break;
      if (!foreground() || !_current) {
        _stale = true;
        break;
      }
      final attempt = _attempt = CancelToken();
      final result = await _apply(
        widget.owner,
        target,
        intent,
        () => mounted && !_cancelled && foreground() && _current,
        attempt,
      );
      _attempt = null;
      if (!mounted) return;
      if (!foreground() || !_current) {
        _stale = true;
        break;
      }
      _record(target, intent, result);
    }
    if (mounted) setState(() => _running = false);
    if (mounted &&
        intent != NativeFavoriteIntent.checkVisibility &&
        widget.targets.every((t) => t.warning == null) &&
        _current &&
        _warnings.isEmpty &&
        _results.length == widget.targets.length &&
        !_results.containsValue(NativeFavoriteOutcome.failed)) {
      Navigator.pop(context);
    }
  }

  void _record(
    NativeFavoriteSelectionTarget target,
    NativeFavoriteIntent intent,
    NativeFavoriteResult result,
  ) {
    final checking = intent == NativeFavoriteIntent.checkVisibility;
    switch (result) {
      case NativeFavoriteVisibilityWarning():
        _warnings[target] = result;
        if (checking) return;
        if (intent != NativeFavoriteIntent.remove) {
          // A confirmed add with mismatched privacy needs a read, not a retry.
          _results.remove(target);
          return;
        }
      case NativeFavoriteOutcome.failed:
        if (_warnings[target] case final previous?) {
          _warnings[target] = NativeFavoriteVisibilityWarning(
            previous.requested,
            null,
          );
        }
        if (checking) return;
      case NativeFavoriteOutcome():
        _warnings.remove(target);
        // Only confirmed absence completes an outstanding removal.
        if (checking &&
            _intent == NativeFavoriteIntent.remove &&
            result != NativeFavoriteOutcome.verifiedAbsent) {
          return;
        }
        _results[target] = result;
        return;
    }
    if (!_cancelled) _results[target] = NativeFavoriteOutcome.failed;
  }

  String _counts(BuildContext context) {
    final t = context.t;
    if (_intent == NativeFavoriteIntent.checkVisibility) {
      return t.content_viewer.work_counter(
        n: _results.length + _warnings.length,
      );
    }
    return [
      if (widget.itemCount != widget.targets.length)
        t.post.action.selection_favorites_items(n: widget.itemCount),
      _units(context, widget.targets),
    ].join(' · ');
  }

  String _name(BuildContext context, NativeFavoriteSelectionTarget target) =>
      switch (target.unit) {
        NativeFavoriteUnit.work => context.t.content_viewer.work_number(
          id: target.id,
        ),
        NativeFavoriteUnit.gallery => context.t.content_viewer.gallery_number(
          id: target.id,
        ),
        NativeFavoriteUnit.video =>
          context.t.post.action.selection_favorites_video(id: target.id),
      };

  String _warning(BuildContext context, NativeFavoriteSelectionTarget target) {
    final strings = context.t.post.action;
    final work = _name(context, target);
    final warning = _warnings[target]!;
    final visibility = context.t.pixiv.explore.follow_restrict;
    return switch (warning.actual) {
      NativeFavoriteVisibility.public =>
        strings.selection_favorites_public_warning(work: work),
      NativeFavoriteVisibility.private =>
        strings.selection_favorites_private_warning(work: work),
      null => strings.selection_favorites_unknown_warning(
        work: work,
        visibility: warning.requested == NativeFavoriteVisibility.private
            ? visibility.private
            : visibility.public,
      ),
    };
  }

  String _unfinished(
    BuildContext context,
    String count,
    List<NativeFavoriteSelectionTarget> targets,
  ) {
    // When multiple actions are available, associate each count with its own
    // targets. Identifiers remain available on the individual preview controls.
    return [
      count,
      ...targets
          .take(3)
          .map((target) => _name(context, target).replaceAll(' ', '\u00a0')),
      if (targets.length > 3) '…',
    ].join(' · ');
  }

  Iterable<String> _outcomes(
    BuildContext context,
    List<NativeFavoriteSelectionTarget> failed,
  ) sync* {
    final strings = context.t.post.action;
    final counts = <NativeFavoriteOutcome, int>{};
    for (final outcome in _results.values) {
      counts[outcome] = (counts[outcome] ?? 0) + 1;
    }
    for (final MapEntry(key: outcome, value: n) in counts.entries) {
      yield switch (outcome) {
        NativeFavoriteOutcome.added => strings.selection_favorites_added(n: n),
        NativeFavoriteOutcome.removed => strings.selection_favorites_removed(
          n: n,
        ),
        NativeFavoriteOutcome.nowFavorite =>
          strings.selection_favorites_now_favorited(n: n),
        NativeFavoriteOutcome.nowAbsent =>
          strings.selection_favorites_now_absent(n: n),
        NativeFavoriteOutcome.alreadyFavorite =>
          strings.selection_favorites_already(n: n),
        NativeFavoriteOutcome.alreadyAbsent =>
          strings.selection_favorites_already_absent(n: n),
        NativeFavoriteOutcome.addedPrivate =>
          strings.selection_favorites_added_private(n: n),
        NativeFavoriteOutcome.addedPublic =>
          strings.selection_favorites_added_public(n: n),
        NativeFavoriteOutcome.alreadyPrivate =>
          strings.selection_favorites_already_private(n: n),
        NativeFavoriteOutcome.alreadyPublic =>
          strings.selection_favorites_already_public(n: n),
        NativeFavoriteOutcome.alreadyUnknownVisibility =>
          strings.selection_favorites_already_unknown(n: n),
        NativeFavoriteOutcome.verifiedPrivate =>
          strings.selection_favorites_verified_private(n: n),
        NativeFavoriteOutcome.verifiedPublic =>
          strings.selection_favorites_verified_public(n: n),
        NativeFavoriteOutcome.verifiedAbsent =>
          strings.selection_favorites_verified_absent(n: n),
        NativeFavoriteOutcome.failed => _unfinished(
          context,
          strings.selection_favorites_failed(n: n),
          failed,
        ),
      };
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.t.post.action;
    if (!_current) {
      _stale = true;
      return AlertDialog(
        title: Text(context.t.profile.favorites),
        scrollable: true,
        content: Semantics(
          liveRegion: true,
          container: true,
          child: Text(strings.selection_favorites_stale),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(MaterialLocalizations.of(context).closeButtonLabel),
          ),
        ],
      );
    }
    final status = _status;
    final targets = widget.targets;
    final warnings = targets.where(_warnings.containsKey).toList();
    final failed = targets
        .where((t) => _results[t] == NativeFavoriteOutcome.failed)
        .toList();
    final skipped =
        _intent == null || _intent == NativeFavoriteIntent.checkVisibility
        ? <NativeFavoriteSelectionTarget>[]
        : targets
              .where(
                (t) =>
                    !_results.containsKey(t) &&
                    (_intent == NativeFavoriteIntent.remove ||
                        !_warnings.containsKey(t)),
              )
              .toList();
    String scoped(String action, List<NativeFavoriteSelectionTarget> batch) =>
        strings.selection_favorites_scoped(
          action: action,
          targets: _units(context, batch),
        );
    String mutation(String action, List<NativeFavoriteSelectionTarget> batch) {
      final n = batch.length;
      if (n == 0 || !_mixed && n == targets.length) return action;
      if (_mixed && n == targets.length && n == 2) {
        return strings.selection_favorites_both(action: action);
      }
      if (batch.any((target) => target.unit != batch.first.unit)) {
        return scoped(action, batch);
      }
      return switch (batch.first.unit) {
        NativeFavoriteUnit.work => strings.selection_favorites_works(
          action: action,
          n: n,
        ),
        NativeFavoriteUnit.gallery =>
          strings.selection_favorites_gallery_action(action: action, n: n),
        NativeFavoriteUnit.video => strings.selection_favorites_video_action(
          action: action,
          n: n,
        ),
      };
    }

    final check = _mixed || warnings.length > 1
        ? strings.selection_favorites_check_work(n: warnings.length)
        : strings.selection_favorites_check;
    final removing = _intent == NativeFavoriteIntent.remove;
    final retry = removing
        ? strings.selection_favorites_retry_removal(
            n: _mixed ? _units(context, failed) : failed.length,
          )
        : _mixed
        ? scoped(strings.retry, failed)
        : strings.selection_favorites_retry(n: failed.length);
    final remaining = _mixed ? _units(context, skipped) : skipped.length;
    final resume = removing
        ? strings.selection_favorites_resume_removal(n: remaining)
        : strings.selection_favorites_resume(n: remaining);
    final warningText = [
      for (final target in warnings) _warning(context, target),
    ].join('\n');
    final summary = [
      if (_cancelled)
        _running
            ? strings.selection_favorites_stopping
            : strings.selection_favorites_cancelled,
      _counts(context),
      if (_intent == null) ...[
        if (status.added > 0)
          strings.selection_favorites_present(n: status.added),
        if (status.removed > 0)
          strings.selection_favorites_absent(n: status.removed),
        if (status.unknown > 0)
          strings.selection_favorites_unknown(n: status.unknown),
      ] else ...[
        ..._outcomes(context, failed),
        if (skipped.isNotEmpty && !_running)
          _unfinished(
            context,
            strings.selection_favorites_skipped(n: skipped.length),
            skipped,
          ),
      ],
    ].join('\n');
    String privacy(String label) => _mixed || _addable.length < targets.length
        ? scoped(label, _addable)
        : label;
    final public = privacy(
      _ordinary
          ? strings.selection_favorites_add_public
          : context.t.pixiv.favorites.add_public,
    );
    final private = privacy(
      _ordinary
          ? strings.selection_favorites_add_private
          : context.t.pixiv.favorites.add_private,
    );
    final remove = mutation(strings.unfavorite, targets);
    final favorite = mutation(strings.favorite, _addable);
    final title = warnings.isNotEmpty
        ? strings.selection_favorites_visibility
        : switch (_intent) {
            NativeFavoriteIntent.remove => remove,
            NativeFavoriteIntent.add => favorite,
            NativeFavoriteIntent.addPrivate => private,
            NativeFavoriteIntent.addPublic => public,
            _ => context.t.profile.favorites,
          };
    final announce = [
      title,
      if (warningText.isNotEmpty) warningText,
      summary,
      if (!_running) ...[
        if (warnings.isNotEmpty) check,
        if (failed.isNotEmpty) retry,
        if (skipped.isNotEmpty) resume,
      ],
    ].join('\n');
    final colors = Theme.of(context).colorScheme;
    final actionStyle =
        TextButton.styleFrom(
          minimumSize: const Size(48, 48),
          foregroundColor: colors.onSurface,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        ).copyWith(
          side: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.focused)
                ? BorderSide(color: colors.onSurface, width: 2)
                : null,
          ),
        );
    Widget action(
      String label,
      VoidCallback? onPressed, {
      bool secondary = false,
    }) => TextButton(
      style: actionStyle,
      onPressed: onPressed,
      child: Text(
        label,
        textAlign: TextAlign.center,
        style: secondary
            ? const TextStyle(fontWeight: FontWeight.normal)
            : null,
      ),
    );
    void add(NativeFavoriteIntent intent) {
      // Preserve the known counts without queuing a write or choosing privacy
      // for an existing Favorite. A warning keeps its own Check again action.
      for (final target in targets) {
        if ((target.favorited ?? false) && target.warning == null) {
          _results[target] = target.alreadyFavorite;
        }
      }
      unawaited(_run(intent, _addable));
    }

    return PopScope(
      canPop: !_running,
      child: AlertDialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        actionsPadding: MediaQuery.sizeOf(context).width < 400
            ? const EdgeInsets.fromLTRB(8, 0, 8, 8)
            : null,
        title: Text(title),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              container: true,
              label: announce,
              excludeSemantics: true,
              liveRegion:
                  _cancelled ||
                  !_running && (_intent != null || warnings.isNotEmpty),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (warningText.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Text(
                        warningText,
                        style: TextStyle(
                          color: colors.onSurface,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  Text(summary),
                ],
              ),
            ),
            if (!_running)
              for (final target in {...warnings, ...failed, ...skipped})
                action(
                  strings.selection_favorites_view(
                    item: _name(context, target),
                  ),
                  () {
                    if (!_current) {
                      setState(() => _stale = true);
                      return;
                    }
                    Navigator.pop(context, target);
                  },
                ),
          ],
        ),
        actions: [
          if (_running)
            action(
              strings.cancel,
              _cancelled ? null : () => setState(() => _cancelled = true),
            )
          else ...[
            action(
              MaterialLocalizations.of(context).closeButtonLabel,
              () => Navigator.pop(context),
              secondary: true,
            ),
            if (_intent == null) ...[
              // Only an individual warned Work can recover via an explicit
              // removal without confirmed membership. Its writer checks first.
              if (warnings.isNotEmpty &&
                  (targets.length == 1 ||
                      targets.every((t) => t.favorited ?? false)))
                action(
                  remove,
                  () => _run(NativeFavoriteIntent.remove, targets),
                ),
              if (_addable.isNotEmpty)
                if (_privacy) ...[
                  action(public, () => add(NativeFavoriteIntent.addPublic)),
                  action(private, () => add(NativeFavoriteIntent.addPrivate)),
                ] else
                  action(favorite, () => add(NativeFavoriteIntent.add)),
            ],
            if (warnings.isNotEmpty)
              action(
                check,
                () => _run(NativeFavoriteIntent.checkVisibility, warnings),
              ),
            if (failed.isNotEmpty) action(retry, () => _run(_intent!, failed)),
            if (skipped.isNotEmpty)
              action(resume, () => _run(_intent!, skipped)),
          ],
        ],
      ),
    );
  }
}
