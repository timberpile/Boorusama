import 'package:kurumi/material.dart';

class RemixDialogActions extends StatelessWidget {
  const RemixDialogActions({
    required this.outlinedLabel,
    required this.onOutlined,
    required this.filledLabel,
    required this.onFilled,
    this.outlinedColor,
    super.key,
  });

  final String outlinedLabel;
  final VoidCallback onOutlined;
  final String filledLabel;
  final VoidCallback onFilled;
  final Color? outlinedColor;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final color = outlinedColor;
      final style = Theme.of(context).textTheme.labelLarge!;
      const padding = EdgeInsets.symmetric(horizontal: 20);
      final half = (constraints.maxWidth - 8) / 2;
      final fits = [outlinedLabel, filledLabel].every(
        (label) =>
            TextPainter.computeWidth(
                  text: TextSpan(text: label, style: style),
                  textDirection: Directionality.of(context),
                  textScaler: MediaQuery.textScalerOf(context),
                ) +
                padding.horizontal <=
            half,
      );
      final width = fits ? half : constraints.maxWidth;
      return Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          SizedBox(
            width: width,
            child: OutlinedButton(
              style: OutlinedButton.styleFrom(
                padding: padding,
                foregroundColor: color,
                side: color == null ? null : BorderSide(color: color),
              ),
              onPressed: onOutlined,
              child: Text(outlinedLabel, textAlign: TextAlign.center),
            ),
          ),
          SizedBox(
            width: width,
            child: FilledButton(
              style: FilledButton.styleFrom(padding: padding),
              onPressed: onFilled,
              child: Text(filledLabel, textAlign: TextAlign.center),
            ),
          ),
        ],
      );
    },
  );
}
