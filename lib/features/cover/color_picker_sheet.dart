import 'package:flutter/material.dart';
import '../../core/theme/wood_tokens.dart';
import '../../core/utils/color_utils.dart';

/// Shows a modern full-spectrum HSV + Morandi preset + Hex color picker sheet.
Future<Color?> showCozyColorPicker(
  BuildContext context, {
  required Color initialColor,
  String title = '自定义颜色',
}) {
  return showModalBottomSheet<Color>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => _CozyColorPickerSheet(
      initialColor: initialColor,
      title: title,
    ),
  );
}

class _CozyColorPickerSheet extends StatefulWidget {
  const _CozyColorPickerSheet({
    required this.initialColor,
    required this.title,
  });

  final Color initialColor;
  final String title;

  @override
  State<_CozyColorPickerSheet> createState() => _CozyColorPickerSheetState();
}

class _CozyColorPickerSheetState extends State<_CozyColorPickerSheet> {
  late HSVColor _hsv;
  late TextEditingController _hexController;

  @override
  void initState() {
    super.initState();
    _hsv = HSVColor.fromColor(widget.initialColor);
    _hexController = TextEditingController(text: ColorUtils.toHex(widget.initialColor));
  }

  @override
  void dispose() {
    _hexController.dispose();
    super.dispose();
  }

  Color get _currentColor => _hsv.toColor();

  void _setColor(Color c) {
    setState(() {
      _hsv = HSVColor.fromColor(c);
      _hexController.text = ColorUtils.toHex(c);
    });
  }

  void _updateHsv(HSVColor next) {
    setState(() {
      _hsv = next;
      _hexController.text = ColorUtils.toHex(next.toColor());
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 16, 20, 20 + bottomInset),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  color: theme.dividerColor,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Text(widget.title, style: theme.textTheme.titleLarge),
                const Spacer(),
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: _currentColor,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: theme.dividerColor, width: 1.5),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Text('精选莫兰迪推荐色', style: theme.textTheme.bodySmall),
            const SizedBox(height: 8),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                ...WoodTokens.coverSwatches,
                const Color(0xFFFAF6F0),
                const Color(0xFF2F2A26),
              ].map((swatch) {
                final selected =
                    ColorUtils.toHex(swatch) == ColorUtils.toHex(_currentColor);
                return GestureDetector(
                  onTap: () => _setColor(swatch),
                  child: Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: swatch,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: selected
                            ? WoodTokens.accentTerracotta
                            : theme.dividerColor,
                        width: selected ? 2.5 : 1,
                      ),
                    ),
                    child: selected
                        ? Icon(
                            Icons.check,
                            size: 16,
                            color: ColorUtils.autoReadableTextColor(swatch),
                          )
                        : null,
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 18),
            Text('自由调色（色相 / 饱和度 / 明度）', style: theme.textTheme.bodySmall),
            const SizedBox(height: 6),
            _LabeledSlider(
              label: '色相',
              value: _hsv.hue,
              max: 360,
              activeColor: HSVColor.fromAHSV(1, _hsv.hue, 0.75, 0.85).toColor(),
              onChanged: (v) => _updateHsv(_hsv.withHue(v)),
            ),
            _LabeledSlider(
              label: '饱和',
              value: _hsv.saturation,
              max: 1.0,
              activeColor: _currentColor,
              onChanged: (v) => _updateHsv(_hsv.withSaturation(v)),
            ),
            _LabeledSlider(
              label: '明度',
              value: _hsv.value,
              max: 1.0,
              activeColor: _currentColor,
              onChanged: (v) => _updateHsv(_hsv.withValue(v)),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _hexController,
                    decoration: const InputDecoration(
                      labelText: '色号 (Hex)',
                      hintText: '#94A8BA',
                      isDense: true,
                    ),
                    onSubmitted: (val) {
                      final parsed = ColorUtils.fromHex(val, fallback: _currentColor);
                      _setColor(parsed);
                    },
                  ),
                ),
                const SizedBox(width: 12),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: WoodTokens.accentTerracotta,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  onPressed: () {
                    final parsed = ColorUtils.fromHex(
                      _hexController.text,
                      fallback: _currentColor,
                    );
                    Navigator.pop(context, parsed);
                  },
                  child: const Text('应用颜色'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _LabeledSlider extends StatelessWidget {
  const _LabeledSlider({
    required this.label,
    required this.value,
    required this.max,
    required this.activeColor,
    required this.onChanged,
  });

  final String label;
  final double value;
  final double max;
  final Color activeColor;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(
          width: 38,
          child: Text(label, style: Theme.of(context).textTheme.bodySmall),
        ),
        Expanded(
          child: Slider(
            value: value.clamp(0.0, max),
            min: 0.0,
            max: max,
            activeColor: activeColor,
            onChanged: onChanged,
          ),
        ),
      ],
    );
  }
}
