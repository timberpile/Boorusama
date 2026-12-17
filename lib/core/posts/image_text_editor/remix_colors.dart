import 'package:flutter/services.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

import 'remix_choices.dart';
import 'remix_dialog_actions.dart';

class RemixColorButton extends StatelessWidget {
  const RemixColorButton({
    required this.color,
    required this.onPressed,
    super.key,
  });

  final Color color;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: context.t.image_text_editor.color,
    onPressed: onPressed,
    icon: _Dot(color, icon: Icons.palette_outlined),
  );
}

class RemixColors extends StatelessWidget {
  const RemixColors({
    required this.color,
    required this.onChanged,
    required this.onPreview,
    required this.onBack,
    this.onOpenCustom,
    super.key,
  });

  final Color color;
  final ValueChanged<Color> onChanged;
  final ValueChanged<Color?> onPreview;
  final VoidCallback onBack;
  final VoidCallback? onOpenCustom;

  Future<void> _custom(BuildContext context) async {
    onOpenCustom?.call();
    final result = await showDialog<Color>(
      context: context,
      builder: (dialogContext) => Padding(
        padding: MediaQuery.viewInsetsOf(dialogContext),
        child: KurumiDialog(
          padding: EdgeInsets.zero,
          screenInset: 8,
          borderRadius: BorderRadius.circular(24),
          child: _Picker(color, (value) {
            if (context.mounted &&
                dialogContext.mounted &&
                (ModalRoute.isCurrentOf(dialogContext) ?? false)) {
              onPreview(value);
            }
          }),
        ),
      ),
    );
    if (!context.mounted) return;
    onPreview(null);
    if (result != null) onChanged(result);
  }

  @override
  Widget build(BuildContext context) {
    final t = context.t.image_text_editor;
    final presets = [
      (Colors.white, t.white),
      (Colors.black, t.black),
      (const Color(0xffff809c), t.pink),
      (const Color(0xffffcc70), t.gold),
      (const Color(0xff91dfb6), t.mint),
      (const Color(0xff89caff), t.blue),
    ];
    final rgb = _hex(color);
    final custom = !presets.any((preset) => _hex(preset.$1) == rgb);
    return Row(
      children: [
        BackButton(onPressed: onBack),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) => RemixChoices(
              swatches: true,
              child: ConstrainedBox(
                constraints: BoxConstraints(minWidth: constraints.maxWidth),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    for (final (value, name) in presets)
                      _swatch(value, name, _hex(value) == rgb),
                  ],
                ),
              ),
            ),
          ),
        ),
        MergeSemantics(
          child: Semantics(
            selected: custom,
            value: custom ? '#$rgb' : null,
            child: KurumiActionIconButton(
              tooltip: t.custom_color,
              onPressed: () => _custom(context),
              icon: _Dot(color, icon: Icons.palette_outlined),
            ),
          ),
        ),
      ],
    );
  }

  Widget _swatch(Color value, String name, bool selected) => MergeSemantics(
    child: Semantics(
      selected: selected,
      child: KurumiActionIconButton(
        tooltip: name,
        onPressed: () => onChanged(value.withValues(alpha: color.a)),
        icon: _Dot(value, icon: selected ? Icons.check : null),
      ),
    ),
  );
}

String _hex(Color color) => color
    .toARGB32()
    .toRadixString(16)
    .padLeft(8, '0')
    .substring(2)
    .toUpperCase();

class _Dot extends StatelessWidget {
  const _Dot(this.color, {this.icon, this.size = 28});
  final Color color;
  final IconData? icon;
  final double size;

  @override
  Widget build(BuildContext context) => ClipOval(
    child: CustomPaint(
      painter: color.a < 1 ? const _Checkerboard() : null,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: color,
          border: Border.all(color: Theme.of(context).colorScheme.outline),
        ),
        child: icon == null
            ? null
            : Icon(
                icon,
                size: 18,
                color: color.a < .5 || color.computeLuminance() > .18
                    ? Colors.black
                    : Colors.white,
              ),
      ),
    ),
  );
}

class _Checkerboard extends CustomPainter {
  const _Checkerboard();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = Colors.white;
    canvas.drawRect(Offset.zero & size, paint);
    paint.color = const Color(0xffaaaaaa);
    for (var y = 0.0; y < size.height; y += 4) {
      for (var x = y % 8; x < size.width; x += 8) {
        canvas.drawRect(Rect.fromLTWH(x, y, 4, 4), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_Checkerboard oldDelegate) => false;
}

class _Picker extends StatefulWidget {
  const _Picker(this.initial, this.onChanged);
  final Color initial;
  final ValueChanged<Color> onChanged;

  @override
  State<_Picker> createState() => _PickerState();
}

class _PickerState extends State<_Picker> {
  late var _hsv = HSVColor.fromColor(widget.initial);
  late final _hexField = TextEditingController(text: _hex(widget.initial));
  var _showError = false;
  bool get _valid => RegExp(r'^[A-F0-9]{6}$').hasMatch(_hexField.text);

  void _apply() {
    if (!_valid) {
      setState(() => _showError = true);
      return;
    }
    Navigator.pop(context, _hsv.toColor());
  }

  @override
  void dispose() {
    _hexField.dispose();
    super.dispose();
  }

  void _select(HSVColor value) => setState(() {
    _showError = false;
    _hsv = value;
    _hexField.text = _hex(value.toColor());
    widget.onChanged(value.toColor());
  });

  @override
  Widget build(BuildContext context) {
    final t = context.t.image_text_editor;
    final color = _hsv.toColor();
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          Text(t.custom_color, style: Theme.of(context).textTheme.titleMedium),
          Semantics(
            label: t.saturation_value,
            value: '#${_hex(color)}',
            child: LayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.maxWidth;
                const height = 132.0;
                void sample(Offset point) => _select(
                  _hsv
                      .withSaturation((point.dx / width).clamp(0, 1))
                      .withValue(1 - (point.dy / height).clamp(0, 1)),
                );
                return GestureDetector(
                  key: const ValueKey('remix-sv'),
                  onTapDown: (details) => sample(details.localPosition),
                  onPanUpdate: (details) => sample(details.localPosition),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: Container(
                      height: height,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            Colors.white,
                            HSVColor.fromAHSV(1, _hsv.hue, 1, 1).toColor(),
                          ],
                        ),
                      ),
                      child: DecoratedBox(
                        decoration: const BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [Colors.transparent, Colors.black],
                          ),
                        ),
                        child: Stack(
                          children: [
                            Positioned(
                              left: (_hsv.saturation * width - 9).clamp(
                                0,
                                width - 18,
                              ),
                              top: ((1 - _hsv.value) * height - 9).clamp(
                                0,
                                height - 18,
                              ),
                              child: Container(
                                width: 18,
                                height: 18,
                                decoration: BoxDecoration(
                                  color: color,
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: Colors.white,
                                    width: 2,
                                  ),
                                  boxShadow: const [BoxShadow(blurRadius: 3)],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          Semantics(
            label: t.hue,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Container(
                  height: 14,
                  margin: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    gradient: LinearGradient(
                      begin: AlignmentDirectional.centerStart,
                      end: AlignmentDirectional.centerEnd,
                      colors: [
                        for (var i = 0; i <= 6; i++)
                          HSVColor.fromAHSV(1, i * 60, 1, 1).toColor(),
                      ],
                    ),
                  ),
                ),
                Slider(
                  key: const ValueKey('remix-hue'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  activeColor: Colors.transparent,
                  inactiveColor: Colors.transparent,
                  thumbColor: HSVColor.fromAHSV(1, _hsv.hue, 1, 1).toColor(),
                  value: _hsv.hue,
                  max: 360,
                  onChanged: (hue) => _select(_hsv.withHue(hue)),
                ),
              ],
            ),
          ),
          Row(
            children: [
              Expanded(child: Text(t.opacity)),
              Text('${(_hsv.alpha * 100).round()}%'),
            ],
          ),
          Semantics(
            label: t.opacity,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: CustomPaint(
                      painter: const _Checkerboard(),
                      child: DecoratedBox(
                        key: const ValueKey('remix-alpha-ramp'),
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: AlignmentDirectional.centerStart,
                            end: AlignmentDirectional.centerEnd,
                            colors: [
                              color.withValues(alpha: 0),
                              color.withValues(alpha: 1),
                            ],
                          ),
                        ),
                        child: const SizedBox(
                          height: 14,
                          width: double.infinity,
                        ),
                      ),
                    ),
                  ),
                ),
                SliderTheme(
                  data: SliderTheme.of(context)
                      .copyWith(tickMarkShape: SliderTickMarkShape.noTickMark),
                  child: Slider(
                    key: const ValueKey('remix-opacity'),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    activeColor: Colors.transparent,
                    inactiveColor: Colors.transparent,
                    thumbColor: Theme.of(context).colorScheme.primary,
                    value: _hsv.alpha,
                    divisions: 100,
                    semanticFormatterCallback: (value) =>
                        '${(value * 100).round()}%',
                    onChanged: (value) => setState(() {
                      _hsv = _hsv.withAlpha(value);
                      widget.onChanged(_hsv.toColor());
                    }),
                  ),
                ),
              ],
            ),
          ),

          Row(
            spacing: 10,
            children: [
              _Dot(color, size: 44),
              Expanded(
                child: KurumiTextField(
                  controller: _hexField,
                  autocorrect: false,
                  enableSuggestions: false,
                  textCapitalization: TextCapitalization.characters,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _apply(),
                  inputFormatters: [
                    FilteringTextInputFormatter.deny(RegExp('^#')),
                    TextInputFormatter.withFunction(
                      (_, value) => value.copyWith(
                        text: value.text.replaceAllMapped(
                          RegExp('[a-f]'),
                          (match) => match[0]!.toUpperCase(),
                        ),
                      ),
                    ),
                  ],
                  decoration: InputDecoration(
                    labelText: t.hex,
                    floatingLabelBehavior: FloatingLabelBehavior.always,
                    prefixText: '#',
                    errorText: _showError ? t.invalid_hex : null,
                    errorMaxLines: 5,
                    isDense: true,
                  ),
                  onChanged: (text) => setState(() {
                    _showError = false;
                    if (_valid) {
                      _hsv = HSVColor.fromColor(
                        Color(int.parse('ff$text', radix: 16)),
                      ).withAlpha(_hsv.alpha);
                      widget.onChanged(_hsv.toColor());
                    }
                  }),
                ),
              ),
            ],
          ),
          RemixDialogActions(
            outlinedLabel: context.t.generic.action.cancel,
            onOutlined: () => Navigator.pop(context),
            filledLabel: t.apply,
            onFilled: _apply,
          ),
        ],
      ),
    );
  }
}
