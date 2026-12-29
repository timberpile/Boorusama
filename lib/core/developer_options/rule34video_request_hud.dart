import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

import 'l10n.dart';
import 'providers.dart';

export 'providers.dart'
    show
        rule34VideoHudAvailable,
        rule34VideoHudAvailableProvider,
        rule34VideoRequestCountProvider;

class Rule34VideoRequestSwitch extends ConsumerWidget {
  const Rule34VideoRequestSwitch({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => KurumiSwitchListTile(
    title: Text(context.t.developerOptions.rule34VideoRequestCounter),
    value: ref.watch(rule34VideoRequestCountProvider.select((n) => n != null)),
    onChanged: ref.read(rule34VideoRequestCountProvider.notifier).setEnabled,
  );
}

class Rule34VideoRequestHud extends ConsumerWidget {
  const Rule34VideoRequestHud({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final count = ref.watch(rule34VideoRequestCountProvider);
    if (count == null) return const SizedBox.shrink();
    final colors = Kurumi.themeOf(context).colorScheme;
    return SafeArea(
      minimum: const EdgeInsets.all(8),
      child: Padding(
        padding: const EdgeInsets.only(top: kToolbarHeight + 8),
        child: Align(
          alignment: Alignment.topCenter,
          child: Semantics(
            button: true,
            hint: context.t.generic.action.reset,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: ref.read(rule34VideoRequestCountProvider.notifier).reset,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: colors.inverseSurface,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  child: Text(
                    'R34V · $count',
                    textDirection: TextDirection.ltr,
                    style: Kurumi.themeOf(context).textTheme.labelMedium
                        ?.copyWith(
                          color: colors.onInverseSurface,
                        ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
