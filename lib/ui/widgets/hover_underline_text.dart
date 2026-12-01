import 'package:flutter/material.dart';

/// Texto clicable que se subraya SOLO mientras el puntero está encima (hover
/// de ratón). En táctil no hay hover: el subrayado aparece mientras se pulsa.
///
/// Se usa para enlaces discretos dentro del player (p. ej. el nombre del
/// artista, que abre el canal).
class HoverUnderlineText extends StatefulWidget {
  final String text;
  final TextStyle? style;

  /// `null` → no es un enlace: sin cursor de mano ni subrayado.
  final VoidCallback? onTap;
  final int maxLines;
  final TextOverflow overflow;
  final TextAlign? textAlign;

  const HoverUnderlineText({
    super.key,
    required this.text,
    this.style,
    this.onTap,
    this.maxLines = 1,
    this.overflow = TextOverflow.ellipsis,
    this.textAlign,
  });

  @override
  State<HoverUnderlineText> createState() => _HoverUnderlineTextState();
}

class _HoverUnderlineTextState extends State<HoverUnderlineText> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final tappable = widget.onTap != null;
    final style = widget.style;
    final underlined = style?.copyWith(
      decoration: _hovered && tappable ? TextDecoration.underline : null,
      decorationColor: style.color,
    );

    return MouseRegion(
      cursor: tappable ? SystemMouseCursors.click : MouseCursor.defer,
      onEnter: (_) {
        if (tappable && !_hovered) setState(() => _hovered = true);
      },
      onExit: (_) {
        if (_hovered) setState(() => _hovered = false);
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        onTapDown: (_) {
          if (tappable && !_hovered) setState(() => _hovered = true);
        },
        onTapCancel: () {
          if (_hovered) setState(() => _hovered = false);
        },
        onTapUp: (_) {
          if (_hovered) setState(() => _hovered = false);
        },
        child: Text(
          widget.text,
          maxLines: widget.maxLines,
          overflow: widget.overflow,
          textAlign: widget.textAlign,
          style: underlined,
        ),
      ),
    );
  }
}
