import 'package:flutter/material.dart';

/// Slider fino (sin pulgar visible) con una zona interactiva más alta que la
/// línea pintada. El `padding: EdgeInsets.zero` mantiene la pista a todo el
/// ancho: el alto extra solo amplía el hit-test, sin cambiar el aspecto.
class ThinSeekSlider extends StatelessWidget {
  final double value;
  final double min;
  final double max;
  final double trackHeight;
  final double hitHeight;
  final Color? activeColor;
  final Color? inactiveColor;
  final Color? thumbColor;
  final ValueChanged<double>? onChanged;
  final ValueChanged<double>? onChangeStart;
  final ValueChanged<double>? onChangeEnd;

  const ThinSeekSlider({
    super.key,
    required this.value,
    required this.hitHeight,
    required this.trackHeight,
    required this.activeColor,
    this.inactiveColor,
    this.min = 0,
    this.max = 1,
    this.thumbColor,
    this.onChanged,
    this.onChangeStart,
    this.onChangeEnd,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: hitHeight,
      child: SliderTheme(
        data: SliderTheme.of(context).copyWith(
          trackHeight: trackHeight,
          thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 0),
          overlayShape: const RoundSliderOverlayShape(overlayRadius: 0),
          showValueIndicator: ShowValueIndicator.never,
          activeTrackColor: activeColor,
          inactiveTrackColor: inactiveColor,
          thumbColor: thumbColor,
        ),
        child: Slider(
          padding: EdgeInsets.zero,
          value: value.clamp(min, max).toDouble(),
          min: min,
          max: max,
          onChanged: onChanged,
          onChangeStart: onChangeStart,
          onChangeEnd: onChangeEnd,
        ),
      ),
    );
  }
}
