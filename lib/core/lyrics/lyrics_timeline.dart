import 'dart:math' as math;

import '../synced_lyrics.dart';
import 'lyrics_timing.dart';

const String kGapMarker = '•••';

class LyricsToken {
  final String text;
  final Duration start;
  final Duration end;

  const LyricsToken({
    required this.text,
    required this.start,
    required this.end,
  });
}

class LyricsTimedLine {
  final Duration start;
  final Duration end;
  final String text;
  final bool isGap;
  final int? originalIndex;
  final bool hasWords;
  final bool hasTimedWords;
  final List<LyricsToken> tokens;
  final Duration? sweepUntil;

  const LyricsTimedLine({
    required this.start,
    required this.end,
    required this.text,
    this.isGap = false,
    this.originalIndex,
    this.hasWords = false,
    this.hasTimedWords = false,
    this.tokens = const [],
    this.sweepUntil,
  });

  Duration get timestamp => start;
}

class LyricsTimeline {
  final List<LyricsTimedLine> lines;
  final List<int?> displayToOriginal;

  const LyricsTimeline._(this.lines, this.displayToOriginal);

  factory LyricsTimeline.fromSynced(
    SyncedLyrics lyrics, {
    Duration totalDuration = const Duration(seconds: 5),
  }) {
    final original = lyrics.lines;
    if (original.isEmpty) {
      return const LyricsTimeline._([], []);
    }

    final built = <LyricsTimedLine>[];
    for (var i = 0; i < original.length; i++) {
      final line = original[i];
      final end = i < original.length - 1
          ? original[i + 1].timestamp
          : totalDuration;
      final startMs = line.timestamp.inMilliseconds;
      final endMs = end.inMilliseconds;
      final sourceHasWords = line.hasWords;

      List<LyricsToken> tokens = const [];
      var hasTimedWords = false;
      if (sourceHasWords && endMs > startMs) {
        final words = line.words!;
        final n = words.length;
        final starts = List<int>.filled(n, startMs);
        var prev = startMs;
        for (var w = 0; w < n; w++) {
          var ws = words[w].timestamp.inMilliseconds;
          if (ws < prev) ws = prev;
          starts[w] = ws;
          prev = ws;
        }
        final toks = <LyricsToken>[];
        for (var w = 0; w < n; w++) {
          final rawEnd = w < n - 1
              ? starts[w + 1]
              : math.max(endMs, starts[w] + 600);
          final we = math.max(rawEnd, starts[w] + 1);
          toks.addAll(_splitTimedWord(words[w].text, starts[w], we));
        }
        if (toks.isNotEmpty) {
          tokens = toks;
          hasTimedWords = true;
        }
      }
      if (!hasTimedWords) {
        tokens = [
          for (final t in line.text.split(' '))
            if (t.isNotEmpty)
              LyricsToken(text: t, start: Duration.zero, end: Duration.zero),
        ];
      }

      Duration? sweepUntil;
      if (sourceHasWords) {
        final lastStart = line.words!.last.timestamp.inMilliseconds;
        final lastEnd = math.max(endMs, lastStart + 600);
        final lastDur = math.max(1, lastEnd - lastStart);
        final finishedAt =
            lastStart +
            (lastDur * (kSweepRatio - kSweepLead)).round() -
            kWordSyncOffsetMs;
        sweepUntil = Duration(milliseconds: math.max(endMs, finishedAt));
      }

      built.add(
        LyricsTimedLine(
          start: line.timestamp,
          end: end,
          text: line.text,
          originalIndex: i,
          hasWords: sourceHasWords,
          hasTimedWords: hasTimedWords,
          tokens: tokens,
          sweepUntil: sweepUntil,
        ),
      );
    }

    final result = <LyricsTimedLine>[];
    final mapping = <int?>[];
    if (original.first.timestamp.inSeconds > 10) {
      result.add(
        LyricsTimedLine(
          start: Duration.zero,
          end: original.first.timestamp,
          text: kGapMarker,
          isGap: true,
        ),
      );
      mapping.add(null);
    }
    for (var i = 0; i < original.length; i++) {
      result.add(built[i]);
      mapping.add(i);
      if (i < original.length - 1) {
        final next = original[i + 1];
        final chars = original[i].text.length;
        var est = ((chars / 12.0) * 1000).toInt() + 1500;
        final dur = (next.timestamp - original[i].timestamp).inMilliseconds;
        if (est > dur - 1000) est = dur - 1000;
        final approx = original[i].timestamp + Duration(milliseconds: est);
        if (next.timestamp - approx > const Duration(seconds: 8)) {
          result.add(
            LyricsTimedLine(
              start: approx,
              end: next.timestamp,
              text: kGapMarker,
              isGap: true,
            ),
          );
          mapping.add(null);
        }
      }
    }
    return LyricsTimeline._(
      List.unmodifiable(result),
      List.unmodifiable(mapping),
    );
  }

  int activeIndex(Duration position) {
    final posMs = position.inMilliseconds;
    var exact = -1;
    for (var i = 0; i < lines.length; i++) {
      if (lines[i].timestamp.inMilliseconds <= posMs) {
        exact = i;
      } else {
        break;
      }
    }
    if (exact >= 0 && lines[exact].hasWords) return exact;

    final adjustedPosMs = posMs + kCurrentLineAdvance.inMilliseconds;
    for (var i = lines.length - 1; i >= 0; i--) {
      if (lines[i].timestamp.inMilliseconds <= adjustedPosMs) return i;
    }
    return -1;
  }
}

List<LyricsToken> _splitTimedWord(String text, int startMs, int endMs) {
  final pieces = RegExp(
    r'\S+',
  ).allMatches(text).map((m) => m.group(0)!).toList();
  if (pieces.isEmpty) return const [];
  final total = pieces.fold<int>(0, (sum, piece) => sum + piece.runes.length);
  if (total <= 0) return const [];
  final duration = math.max(1, endMs - startMs);
  final tokens = <LyricsToken>[];
  var cursor = 0;
  for (final piece in pieces) {
    final n = piece.runes.length;
    final start = startMs + (duration * cursor / total).round();
    final end = startMs + (duration * (cursor + n) / total).round();
    tokens.add(
      LyricsToken(
        text: piece,
        start: Duration(milliseconds: start),
        end: Duration(milliseconds: math.max(start + 1, end)),
      ),
    );
    cursor += n;
  }
  return tokens;
}
