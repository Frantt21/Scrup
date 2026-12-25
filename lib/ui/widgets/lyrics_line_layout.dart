import 'dart:math' as math;

import 'package:flutter/painting.dart';

import '../../core/lyrics/lyrics_timeline.dart';

const double kLyricsFontSize = 38.0;
const double kLyricsLineHeightFactor = 1.3;
const int kLyricsLongTokenRunes = 20;

const TextStyle kLyricsBaseStyle = TextStyle(
  fontSize: kLyricsFontSize,
  fontWeight: FontWeight.bold,
  height: kLyricsLineHeightFactor,
  fontFamily: 'Roboto',
);

class LyricsPlacedToken {
  final LyricsToken token;
  final double x;
  final double y;
  final double width;
  final double height;

  const LyricsPlacedToken({
    required this.token,
    required this.x,
    required this.y,
    required this.width,
    required this.height,
  });

  Rect get rect => Rect.fromLTWH(x, y, width, height);
}

class LyricsLineLayout {
  final List<LyricsPlacedToken> tokens;
  final double width;
  final double height;
  final double lineHeight;

  const LyricsLineLayout({
    required this.tokens,
    required this.width,
    required this.height,
    required this.lineHeight,
  });

  bool get isEmpty => tokens.isEmpty;

  static double lineHeightFor(TextStyle style, TextScaler textScaler) {
    final fontSize = style.fontSize ?? 14.0;
    final factor = style.height ?? 1.0;
    return textScaler.scale(fontSize) * factor;
  }

  static LyricsLineLayout build({
    required List<LyricsToken> tokens,
    required double maxWidth,
    required TextStyle style,
    required TextDirection textDirection,
    required TextScaler textScaler,
  }) {
    final lineHeight = lineHeightFor(style, textScaler);
    if (tokens.isEmpty) {
      return LyricsLineLayout(
        tokens: const [],
        width: 0,
        height: 0,
        lineHeight: lineHeight,
      );
    }

    final limit = maxWidth.isFinite && maxWidth > 0
        ? maxWidth
        : double.infinity;
    final measuredSpace = _measureText(' ', style, textDirection, textScaler);
    final spaceWidth = math.max(
      measuredSpace.width,
      textScaler.scale(style.fontSize ?? 14.0) * 0.25,
    );

    final expanded = <LyricsToken>[];
    final sizes = <Size>[];
    for (final token in tokens) {
      final size = _measureToken(token, style, textDirection, textScaler);
      if (size.width > limit && _canSplitToken(token.text)) {
        final runes = token.text.runes.toList();
        final total = runes.length;
        final durationMs = math.max(
          1,
          token.end.inMilliseconds - token.start.inMilliseconds,
        );
        final startMs = token.start.inMilliseconds;
        for (var i = 0; i < total; i++) {
          final piece = String.fromCharCode(runes[i]);
          final pieceStart = startMs + (durationMs * i / total).round();
          final pieceEnd = startMs + (durationMs * (i + 1) / total).round();
          final pieceToken = LyricsToken(
            text: piece,
            start: Duration(milliseconds: pieceStart),
            end: Duration(milliseconds: math.max(pieceStart + 1, pieceEnd)),
          );
          expanded.add(pieceToken);
          sizes.add(
            _measureToken(pieceToken, style, textDirection, textScaler),
          );
        }
        continue;
      }
      expanded.add(token);
      sizes.add(size);
    }

    final placed = <LyricsPlacedToken>[];
    var row = 0;
    var x = 0.0;
    var widest = 0.0;
    for (var i = 0; i < expanded.length; i++) {
      final size = sizes[i];
      if (x > 0 && x + spaceWidth + size.width > limit) {
        row++;
        x = 0;
      } else if (x > 0) {
        x += spaceWidth;
      }
      final y = row * lineHeight + (lineHeight - size.height) * 0.5;
      placed.add(
        LyricsPlacedToken(
          token: expanded[i],
          x: x,
          y: y,
          width: size.width,
          height: size.height,
        ),
      );
      x += size.width;
      if (x > widest) widest = x;
    }

    final rows = placed.isEmpty ? 0 : row + 1;
    return LyricsLineLayout(
      tokens: List.unmodifiable(placed),
      width: widest,
      height: rows * lineHeight,
      lineHeight: lineHeight,
    );
  }
}

double measureLyricsLineHeight({
  required LyricsTimedLine line,
  required double maxWidth,
  required TextStyle style,
  required TextDirection textDirection,
  required TextScaler textScaler,
}) {
  if (line.isGap) {
    return LyricsLineLayout.lineHeightFor(style, textScaler);
  }
  return LyricsLineLayout.build(
    tokens: line.tokens,
    maxWidth: maxWidth,
    style: style,
    textDirection: textDirection,
    textScaler: textScaler,
  ).height;
}

Size _measureToken(
  LyricsToken token,
  TextStyle style,
  TextDirection textDirection,
  TextScaler textScaler,
) {
  return _measureText(token.text, style, textDirection, textScaler);
}

Size _measureText(
  String text,
  TextStyle style,
  TextDirection textDirection,
  TextScaler textScaler,
) {
  final painter = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: textDirection,
    textScaler: textScaler,
    maxLines: 1,
  )..layout();
  final size = Size(painter.width, painter.height);
  painter.dispose();
  return size;
}

bool _canSplitToken(String text) {
  final runes = text.runes;
  if (runes.length < 2) return false;
  for (final rune in runes) {
    if (_isJoiningOrRtlRune(rune)) return false;
  }
  return true;
}

bool canLyricsLetterWave(String text) {
  if (text.isEmpty) return false;
  for (final rune in text.runes) {
    if (_isJoiningOrRtlRune(rune) || _isCombiningRune(rune)) return false;
  }
  return true;
}

bool _isCombiningRune(int rune) {
  return (rune >= 0x0300 && rune <= 0x036F) ||
      (rune >= 0x1AB0 && rune <= 0x1AFF) ||
      (rune >= 0x1DC0 && rune <= 0x1DFF) ||
      (rune >= 0x20D0 && rune <= 0x20FF) ||
      (rune >= 0xFE00 && rune <= 0xFE0F) ||
      (rune >= 0xFE20 && rune <= 0xFE2F) ||
      rune == 0x200D;
}

bool _isJoiningOrRtlRune(int rune) {
  return (rune >= 0x0590 && rune <= 0x05FF) ||
      (rune >= 0x0600 && rune <= 0x06FF) ||
      (rune >= 0x0700 && rune <= 0x074F) ||
      (rune >= 0x0750 && rune <= 0x077F) ||
      (rune >= 0x0780 && rune <= 0x07BF) ||
      (rune >= 0x07C0 && rune <= 0x07FF) ||
      (rune >= 0x0840 && rune <= 0x085F) ||
      (rune >= 0x08A0 && rune <= 0x08FF) ||
      (rune >= 0x1800 && rune <= 0x18AF) ||
      (rune >= 0xFB50 && rune <= 0xFDFF) ||
      (rune >= 0xFE70 && rune <= 0xFEFF) ||
      rune == 0x200F ||
      rune == 0x202B ||
      rune == 0x202E;
}
