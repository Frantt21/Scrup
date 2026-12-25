import 'dart:math' as math;

import 'package:flutter/animation.dart';
import 'package:flutter/rendering.dart';

import '../../core/lyrics/lyrics_timeline.dart';
import '../../core/lyrics/lyrics_timing.dart';
import 'lyrics_line_layout.dart';

const Duration kLyricsLineScaleDuration = Duration(milliseconds: 166);
const Cubic kLyricsLineScaleCurve = Cubic(0.25, 0.1, 0.25, 1.0);
const Duration kLyricsScrollDuration = Duration(milliseconds: 750);
const Cubic kLyricsScrollCurve = Cubic(0.86, 0.0, 0.2, 1.0);
const int kLyricsExitFadeMs = 500;

const double kLyricsGlowRatio = 1.2;
const double kLyricsGlowMinMs = 1200;
const double kLyricsGlowBlurSigma = 6.0;
const double kLyricsGlowAlpha = 0.6;

const double kLyricsLetterWaveCrestFraction = 0.4;
const double kLyricsLetterWaveCrestEm = 0.05;
const double kLyricsLetterWaveSettleEm = 0.02;
const double kLyricsLetterWaveSecs = 0.9;
const double kLyricsLetterWaveEmphasis = 1.11;
const double kLyricsLetterWaveLongSecs = 1.5;
const double kLyricsWobbleSecs = 1.0;
const Cubic kLyricsLetterWaveInOutCurve = Cubic(0.42, 0.0, 0.58, 1.0);
const Cubic kLyricsLetterWaveOutCurve = Cubic(0.0, 0.0, 0.58, 1.0);

(double, double)? lyricsWobbleMotion({
  required int tMs,
  required int startMs,
  required int runeCount,
}) {
  if (runeCount > kLyricsLongTokenRunes) return null;
  final e = (tMs - startMs) / Duration.millisecondsPerSecond;
  if (e < 0.0 || e >= kLyricsWobbleSecs) return null;
  final p = kLyricsLineScaleCurve.transform(e / kLyricsWobbleSecs);
  const peakTx = 0.05;
  const peakSx = 1.025;
  if (p < 0.125) {
    final k = p / 0.125;
    return (peakTx * k, 1.0 + (peakSx - 1.0) * k);
  }
  if (p < 0.75) {
    final k = kLyricsLetterWaveInOutCurve.transform((p - 0.125) / 0.625);
    return (peakTx * (1.0 - k), peakSx + (1.0 - peakSx) * k);
  }
  return (0.0, 1.0);
}

(double, double) lyricsLetterMotion({
  required int tMs,
  required int startMs,
  required int endMs,
  required int index,
  required int count,
}) {
  final d = math.max(0, endMs - startMs) / Duration.millisecondsPerSecond;
  final floatSecs = kLyricsLetterWaveSecs;
  final sd = d * kSweepRatio;
  double delay;
  double duration;
  if (sd <= 0.0) {
    delay = 0.0;
    duration = floatSecs;
  } else {
    final lead = d * kSweepLead;
    final rise = floatSecs * kLyricsLetterWaveCrestFraction;
    final begin =
        (sd * (index / count - kSweepEndFrom) / (kSweepEndTo - kSweepEndFrom))
            .clamp(0.0, sd)
            .toDouble();
    final finish =
        (sd *
                ((index + 1) / count - kSweepStartFrom) /
                (kSweepStartTo - kSweepStartFrom))
            .clamp(0.0, sd)
            .toDouble();
    final swipeDuration = math.max(finish - begin, 0.001);
    final touched = begin - lead;
    final lit = touched + swipeDuration;
    if (lit - rise > touched) {
      delay = touched;
      duration = (lit - touched) / kLyricsLetterWaveCrestFraction;
    } else {
      delay = lit - rise;
      duration = floatSecs;
    }
  }

  final e = (tMs - startMs) / Duration.millisecondsPerSecond;
  final p = (e - delay) / duration;
  if (p < 0.0) return (0.0, 1.0);
  final clamped = p > 1.0 ? 1.0 : p;
  final long = d > kLyricsLetterWaveLongSecs;
  final peak = long ? kLyricsLetterWaveEmphasis : 1.0;
  if (clamped < kLyricsLetterWaveCrestFraction) {
    final k = kLyricsLetterWaveInOutCurve.transform(
      clamped / kLyricsLetterWaveCrestFraction,
    );
    return (kLyricsLetterWaveCrestEm * k, 1.0 + (peak - 1.0) * k);
  }
  final k = kLyricsLetterWaveOutCurve.transform(
    (clamped - kLyricsLetterWaveCrestFraction) /
        (1.0 - kLyricsLetterWaveCrestFraction),
  );
  return (
    kLyricsLetterWaveCrestEm +
        (kLyricsLetterWaveSettleEm - kLyricsLetterWaveCrestEm) * k,
    peak + (1.0 - peak) * k,
  );
}

class LyricsLetterPaint {
  final int index;
  final Rect cell;
  final TextPainter dim;
  final TextPainter active;

  const LyricsLetterPaint({
    required this.index,
    required this.cell,
    required this.dim,
    required this.active,
  });

  void dispose() {
    dim.dispose();
    active.dispose();
  }
}

class LyricsGlyphPaint {
  final LyricsPlacedToken placed;
  final TextPainter dim;
  final TextPainter active;
  final TextPainter glow;
  final Offset paintOffset;
  List<LyricsLetterPaint>? letters;

  LyricsGlyphPaint({
    required this.placed,
    required this.dim,
    required this.active,
    required this.glow,
    required this.paintOffset,
  });

  Rect get rect => placed.rect;
}

class LyricsLineRenderCache {
  final LyricsLineLayout layout;
  final List<LyricsGlyphPaint> glyphs;
  final TextStyle dimStyle;
  final TextStyle activeStyle;
  final TextDirection textDirection;
  final TextScaler textScaler;
  final double fontSize;
  bool _lettersReady = false;

  LyricsLineRenderCache._({
    required this.layout,
    required this.glyphs,
    required this.dimStyle,
    required this.activeStyle,
    required this.textDirection,
    required this.textScaler,
    required this.fontSize,
  });

  factory LyricsLineRenderCache.build({
    required LyricsLineLayout layout,
    required TextStyle baseStyle,
    required TextDirection textDirection,
    required TextScaler textScaler,
    required Color activeColor,
    required Color inactiveColor,
  }) {
    final dimStyle = baseStyle.copyWith(color: inactiveColor);
    final activeStyle = baseStyle.copyWith(color: activeColor);
    final glowStyle = _foregroundStyle(
      baseStyle,
      Paint()
        ..color = activeColor
        ..maskFilter = const MaskFilter.blur(
          BlurStyle.normal,
          kLyricsGlowBlurSigma,
        ),
    );

    TextPainter paint(String text, TextStyle style) {
      return TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: textDirection,
        textScaler: textScaler,
        maxLines: 1,
      )..layout();
    }

    final glyphs = <LyricsGlyphPaint>[];
    for (final placed in layout.tokens) {
      final text = placed.token.text;
      final dim = paint(text, dimStyle);
      final active = paint(text, activeStyle);
      final glow = paint(text, glowStyle);
      glyphs.add(
        LyricsGlyphPaint(
          placed: placed,
          dim: dim,
          active: active,
          glow: glow,
          paintOffset: Offset(
            placed.x,
            placed.y + (placed.height - dim.height) * 0.5,
          ),
        ),
      );
    }
    return LyricsLineRenderCache._(
      layout: layout,
      glyphs: List.unmodifiable(glyphs),
      dimStyle: dimStyle,
      activeStyle: activeStyle,
      textDirection: textDirection,
      textScaler: textScaler,
      fontSize: textScaler.scale(baseStyle.fontSize ?? 14.0),
    );
  }

  TextPainter _paint(String text, TextStyle style) {
    return TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: textDirection,
      textScaler: textScaler,
      maxLines: 1,
    )..layout();
  }

  void ensureLetters() {
    if (_lettersReady) return;
    _lettersReady = true;
    for (final glyph in glyphs) {
      final text = glyph.placed.token.text;
      if (!canLyricsLetterWave(text)) continue;
      final runes = text.runes.toList();
      if (runes.isEmpty) continue;
      final full = glyph.dim;
      final letters = <LyricsLetterPaint>[];
      var startUnit = 0;
      for (var i = 0; i < runes.length; i++) {
        final piece = String.fromCharCode(runes[i]);
        final endUnit = startUnit + piece.length;
        final startX = full
            .getOffsetForCaret(TextPosition(offset: startUnit), Rect.zero)
            .dx;
        final endX = full
            .getOffsetForCaret(TextPosition(offset: endUnit), Rect.zero)
            .dx;
        final width = math.max(endX - startX, 0.001);
        letters.add(
          LyricsLetterPaint(
            index: i,
            cell: Rect.fromLTWH(startX, 0, width, full.height),
            dim: _paint(piece, dimStyle),
            active: _paint(piece, activeStyle),
          ),
        );
        startUnit = endUnit;
      }
      glyph.letters = List.unmodifiable(letters);
    }
  }

  void dispose() {
    for (final glyph in glyphs) {
      glyph.dim.dispose();
      glyph.active.dispose();
      glyph.glow.dispose();
      final letters = glyph.letters;
      if (letters != null) {
        for (final letter in letters) {
          letter.dispose();
        }
      }
    }
  }
}

TextStyle _foregroundStyle(TextStyle base, Paint foreground) {
  return TextStyle(
    inherit: base.inherit,
    fontFamily: base.fontFamily,
    fontFamilyFallback: base.fontFamilyFallback,
    fontSize: base.fontSize,
    fontWeight: base.fontWeight,
    fontStyle: base.fontStyle,
    height: base.height,
    letterSpacing: base.letterSpacing,
    wordSpacing: base.wordSpacing,
    textBaseline: base.textBaseline,
    leadingDistribution: base.leadingDistribution,
    foreground: foreground,
  );
}

class LyricsLinePainter extends CustomPainter {
  final LyricsLineRenderCache cache;
  final LyricsTimedLine line;
  final bool isCurrent;
  final bool isSweepEnabled;
  final int currentMs;

  const LyricsLinePainter({
    required this.cache,
    required this.line,
    required this.isCurrent,
    required this.isSweepEnabled,
    required this.currentMs,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final layout = cache.layout;
    if (layout.tokens.isEmpty) return;

    final karaoke = line.hasTimedWords;
    if (!karaoke || !isSweepEnabled) {
      _paintStatic(canvas, isCurrent);
      return;
    }

    if (isCurrent) {
      _paintSweep(canvas);
      return;
    }

    final endMs = line.end.inMilliseconds;
    if (currentMs < endMs) {
      _paintStatic(canvas, false);
      return;
    }

    final fade = (currentMs - endMs) / kLyricsExitFadeMs;
    if (fade >= 1.0 || fade < 0.0) {
      _paintStatic(canvas, false);
      return;
    }

    final opacity = 1.0 - kLyricsLineScaleCurve.transform(fade);
    _paintStatic(canvas, false);
    if (opacity <= 0.0) return;

    canvas.saveLayer(
      Offset.zero & Size(layout.width, layout.height),
      Paint()..color = Color.fromRGBO(0, 0, 0, opacity),
    );
    for (final glyph in cache.glyphs) {
      if (glyph.placed.token.start.inMilliseconds < endMs) {
        glyph.active.paint(canvas, glyph.paintOffset);
      }
    }
    canvas.restore();
  }

  void _paintStatic(Canvas canvas, bool active) {
    for (final glyph in cache.glyphs) {
      (active ? glyph.active : glyph.dim).paint(canvas, glyph.paintOffset);
    }
  }

  void _paintSweep(Canvas canvas) {
    final tMs = currentMs + kWordSyncOffsetMs;
    final waveActive = tMs >= line.start.inMilliseconds;
    if (waveActive) cache.ensureLetters();
    final em = cache.fontSize;

    for (final glyph in cache.glyphs) {
      final token = glyph.placed.token;
      final wobble = lyricsWobbleMotion(
        tMs: tMs,
        startMs: token.start.inMilliseconds,
        runeCount: token.text.runes.length,
      );
      _withWobble(canvas, glyph.rect.center.dx, wobble, em, () {
        final letters = waveActive ? glyph.letters : null;
        if (letters != null) {
          for (final letter in letters) {
            final motion = lyricsLetterMotion(
              tMs: tMs,
              startMs: token.start.inMilliseconds,
              endMs: token.end.inMilliseconds,
              index: letter.index,
              count: letters.length,
            );
            final center = Offset(
              glyph.paintOffset.dx + letter.cell.left + letter.cell.width * 0.5,
              glyph.paintOffset.dy + letter.cell.height * 0.5,
            );
            _withLetterMotion(canvas, center, motion, em, () {
              letter.dim.paint(
                canvas,
                glyph.paintOffset.translate(letter.cell.left, 0),
              );
            });
          }
        } else {
          glyph.dim.paint(canvas, glyph.paintOffset);
        }
      });
    }

    for (final glyph in cache.glyphs) {
      final token = glyph.placed.token;
      final look = wordSweepLook(
        currentMs: currentMs,
        startMs: token.start.inMilliseconds,
        endMs: token.end.inMilliseconds,
      );
      final wobble = lyricsWobbleMotion(
        tMs: tMs,
        startMs: token.start.inMilliseconds,
        runeCount: token.text.runes.length,
      );
      _withWobble(canvas, glyph.rect.center.dx, wobble, em, () {
        final glowAlpha = _glowOpacity(token);
        if (glowAlpha > 0.01) {
          final bounds = glyph.rect.inflate(kLyricsGlowBlurSigma * 3.0);
          canvas.saveLayer(
            bounds,
            Paint()..color = Color.fromRGBO(0, 0, 0, glowAlpha),
          );
          glyph.glow.paint(canvas, glyph.paintOffset);
          canvas.restore();
        }

        final letters = waveActive ? glyph.letters : null;
        if (letters != null) {
          final n = letters.length;
          for (final letter in letters) {
            final letterStart = look.rampStart * n - letter.index;
            final letterEnd = look.rampEnd * n - letter.index;
            if (letterEnd <= 0.0) continue;
            final motion = lyricsLetterMotion(
              tMs: tMs,
              startMs: token.start.inMilliseconds,
              endMs: token.end.inMilliseconds,
              index: letter.index,
              count: n,
            );
            final center = Offset(
              glyph.paintOffset.dx + letter.cell.left + letter.cell.width * 0.5,
              glyph.paintOffset.dy + letter.cell.height * 0.5,
            );
            final offset = glyph.paintOffset.translate(letter.cell.left, 0);
            final rect = Rect.fromLTWH(
              offset.dx,
              offset.dy,
              letter.cell.width,
              letter.cell.height,
            );
            _withLetterMotion(canvas, center, motion, em, () {
              if (letterStart >= 1.0) {
                letter.active.paint(canvas, offset);
              } else {
                _paintPartial(
                  canvas,
                  letter.active,
                  offset,
                  rect,
                  letterStart,
                  letterEnd,
                );
              }
            });
          }
          return;
        }

        if (look.rampStart >= 1.0) {
          glyph.active.paint(canvas, glyph.paintOffset);
          return;
        }
        if (look.rampEnd <= 0.0) return;
        _paintPartial(
          canvas,
          glyph.active,
          glyph.paintOffset,
          glyph.rect,
          look.rampStart,
          look.rampEnd,
        );
      });
    }
  }

  void _withWobble(
    Canvas canvas,
    double centerX,
    (double, double)? wobble,
    double em,
    VoidCallback draw,
  ) {
    if (wobble == null) {
      draw();
      return;
    }
    final (tx, sx) = wobble;
    if (tx.abs() <= 1e-4 && (sx - 1.0).abs() <= 1e-4) {
      draw();
      return;
    }
    canvas.save();
    canvas.translate(centerX + tx * em, 0);
    canvas.scale(sx, 1.0);
    canvas.translate(-centerX, 0);
    draw();
    canvas.restore();
  }

  void _withLetterMotion(
    Canvas canvas,
    Offset center,
    (double, double) motion,
    double em,
    VoidCallback draw,
  ) {
    final (lift, scale) = motion;
    if (lift.abs() <= 1e-6 && (scale - 1.0).abs() <= 1e-6) {
      draw();
      return;
    }
    canvas.save();
    canvas.translate(center.dx, center.dy - lift * em);
    canvas.scale(scale, scale);
    canvas.translate(-center.dx, -center.dy);
    draw();
    canvas.restore();
  }

  void _paintPartial(
    Canvas canvas,
    TextPainter painter,
    Offset offset,
    Rect rect,
    double rampStart,
    double rampEnd,
  ) {
    final span = rampEnd - rampStart;
    double alphaAt(double x) {
      if (span <= 0) return 1.0;
      return ((rampEnd - x) / span).clamp(0.0, 1.0).toDouble();
    }

    final stops = <double>[0.0];
    final colors = <Color>[Color.fromRGBO(255, 255, 255, alphaAt(0.0))];
    final lo = rampStart.clamp(0.0, 1.0).toDouble();
    final hi = rampEnd.clamp(0.0, 1.0).toDouble();
    if (lo > 0.0 && lo < 1.0 && lo != stops.last) {
      stops.add(lo);
      colors.add(Color.fromRGBO(255, 255, 255, alphaAt(lo)));
    }
    if (hi > 0.0 && hi < 1.0 && hi > stops.last) {
      stops.add(hi);
      colors.add(Color.fromRGBO(255, 255, 255, alphaAt(hi)));
    }
    if (stops.last < 1.0) {
      stops.add(1.0);
      colors.add(Color.fromRGBO(255, 255, 255, alphaAt(1.0)));
    }

    canvas.saveLayer(rect.inflate(1.0), Paint());
    painter.paint(canvas, offset);
    final mask = LinearGradient(
      colors: colors,
      stops: stops,
      begin: Alignment.centerLeft,
      end: Alignment.centerRight,
      tileMode: TileMode.clamp,
    ).createShader(rect);
    canvas.drawRect(
      rect,
      Paint()
        ..shader = mask
        ..blendMode = BlendMode.dstIn,
    );
    canvas.restore();
  }

  double _glowOpacity(LyricsToken token) {
    final startMs = token.start.inMilliseconds;
    final durationMs = math.max(1, token.end.inMilliseconds - startMs);
    final elapsed = currentMs + kWordSyncOffsetMs - startMs;
    final glowDuration = math
        .max(durationMs * kLyricsGlowRatio, kLyricsGlowMinMs)
        .round();
    if (elapsed < 0 || elapsed >= glowDuration) return 0.0;
    final p = (elapsed / glowDuration).clamp(0.0, 1.0);
    final eased = kLyricsLineScaleCurve.transform(p);
    return (1.0 - eased) * kLyricsGlowAlpha;
  }

  @override
  bool shouldRepaint(covariant LyricsLinePainter oldDelegate) {
    return oldDelegate.cache != cache ||
        oldDelegate.line != line ||
        oldDelegate.isCurrent != isCurrent ||
        oldDelegate.isSweepEnabled != isSweepEnabled ||
        oldDelegate.currentMs != currentMs;
  }
}
