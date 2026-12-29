// Package imports:
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

// Project imports:

class RawTagChip extends StatelessWidget {
  const RawTagChip({
    required this.text,
    this.leading,
    super.key,
    this.subtitle,
    this.onTap,
    this.maxWidth,
    this.backgroundColor,
    this.foregroundColor,
    this.borderColor,
    this.padding = const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
    this.maxTextLength = 30,
  });

  final String text;
  final Widget? leading;
  final int maxTextLength;
  final String? subtitle;
  final VoidCallback? onTap;
  final double? maxWidth;
  final Color? backgroundColor;
  final Color? foregroundColor;
  final Color? borderColor;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.widthOf(context);
    final baseStyle =
        Kurumi.themeOf(context).textTheme.bodyMedium ??
        DefaultTextStyle.of(context).style;
    final labelStyle = baseStyle.copyWith(
      color: foregroundColor,
      fontWeight: FontWeight.w600,
      height: 1,
    );
    final labelFontSize = labelStyle.fontSize ?? 14;

    final label = ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: maxWidth ?? screenWidth * 0.7,
      ),
      child: RichText(
        overflow: TextOverflow.ellipsis,
        maxLines: 1,
        strutStyle: StrutStyle(
          fontSize: labelFontSize,
          height: 1,
          forceStrutHeight: true,
        ),
        textHeightBehavior: const TextHeightBehavior(
          applyHeightToFirstAscent: false,
          applyHeightToLastDescent: false,
        ),
        text: TextSpan(
          text: _truncateText(text, maxTextLength),
          style: labelStyle,
          children: [
            if (subtitle != null)
              TextSpan(
                text: '  $subtitle',
                style: Kurumi.themeOf(context).textTheme.bodySmall?.copyWith(
                  fontSize: 11,
                  color: Kurumi.themeOf(context).brightness.isLight
                      ? Colors.white.withValues(alpha: 0.85)
                      : Colors.grey.withValues(alpha: 0.85),
                ),
              ),
          ],
        ),
      ),
    );
    return KurumiRawCompactChip(
      onTap: onTap,
      padding: padding,
      foregroundColor: foregroundColor,
      backgroundColor: backgroundColor,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: borderColor != null
            ? BorderSide(color: borderColor!)
            : BorderSide.none,
      ),
      label: leading == null
          ? label
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ExcludeSemantics(child: leading),
                const SizedBox(width: 4),
                Flexible(child: label),
              ],
            ),
    );
  }

  String _truncateText(String text, int maxLength) =>
      text.length > maxLength ? '${text.substring(0, maxLength)}...' : text;
}
