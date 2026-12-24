import 'package:xml/xml.dart';

// Line becomes active 500ms before its timestamp (highlight anticipation).
const Duration kCurrentLineAdvance = Duration(milliseconds: 500);

class KaraokeWord {
  final Duration timestamp;
  final String text;

  KaraokeWord({required this.timestamp, required this.text});
}

class _TtmlWord {
  final Duration timestamp;
  String text;

  _TtmlWord(this.timestamp, this.text);
}

class LyricLine {
  final Duration timestamp;
  final String text;
  final List<KaraokeWord>? words;
  final bool conventionEvidence;

  LyricLine({
    required this.timestamp,
    required this.text,
    this.words,
    this.conventionEvidence = false,
  });
  bool get hasWords => words != null && words!.isNotEmpty;

  // Parses a [mm:ss.xx] text line, optionally merging syllable tokens.
  factory LyricLine.fromLRC(String line, {bool forceWordGlue = false}) {
    final regex = RegExp(r'\[(\d{2}):(\d{2})\.(\d{2})\]\s*(.*)');
    final match = regex.firstMatch(line);

    if (match == null) {
      throw FormatException('Formato LRC inválido: $line');
    }

    final minutes = int.parse(match.group(1)!);
    final seconds = int.parse(match.group(2)!);
    final centiseconds = int.parse(match.group(3)!);
    final fullText = match.group(4)!;

    final timestamp = Duration(
      minutes: minutes,
      seconds: seconds,
      milliseconds: centiseconds * 10,
    );
    List<KaraokeWord>? words;
    var evidence = false;
    final wordRegex = RegExp(r'(?:<(\d{2}):(\d{2})\.(\d{2,3})>)?([^<]+)');
    if (fullText.contains('<')) {
      final tokens = <({Duration ts, String text, int sepAfter})>[];
      for (final wMatch in wordRegex.allMatches(fullText)) {
        final raw = wMatch.group(4)!;
        final text = raw.trimRight();
        final sepAfter = raw.length - text.length;
        final ts = wMatch.group(1) != null
            ? Duration(
                minutes: int.parse(wMatch.group(1)!),
                seconds: int.parse(wMatch.group(2)!),
                milliseconds:
                    int.parse(wMatch.group(3)!) *
                    (wMatch.group(3)!.length == 3 ? 1 : 10),
              )
            : timestamp;
        if (text.isEmpty) {
          if (tokens.isNotEmpty) {
            final p = tokens.removeLast();
            tokens.add((
              ts: p.ts,
              text: p.text,
              sepAfter: p.sepAfter + sepAfter,
            ));
          }
          continue;
        }
        tokens.add((ts: ts, text: text, sepAfter: sepAfter));
      }
      evidence =
          tokens.length >= 2 &&
          tokens
              .take(tokens.length - 1)
              .any((t) => t.sepAfter >= 2 || t.sepAfter == 0);
      final conventional = evidence || forceWordGlue;
      final merged = <KaraokeWord>[];
      for (var i = 0; i < tokens.length; i++) {
        final t = tokens[i];
        if (conventional && i > 0 && tokens[i - 1].sepAfter <= 1) {
          final p = merged.removeLast();
          merged.add(
            KaraokeWord(timestamp: p.timestamp, text: p.text + t.text),
          );
        } else {
          merged.add(KaraokeWord(timestamp: t.ts, text: t.text));
        }
      }
      words = merged;
    } // Clean internal <mm:ss.xx> tags from visible text.
    String text;
    if (words != null && words.isNotEmpty && (evidence || forceWordGlue)) {
      text = words.map((w) => w.text).join(' ');
    } else {
      text = fullText.replaceAll(RegExp(r'<\d{2}:\d{2}\.\d{2,3}>'), '');
      text = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    }

    return LyricLine(
      timestamp: timestamp,
      text: text,
      words: words,
      conventionEvidence: evidence,
    );
  }

  String toLRC({bool includeWordTags = false}) {
    final minutes = timestamp.inMinutes.toString().padLeft(2, '0');
    final seconds = (timestamp.inSeconds % 60).toString().padLeft(2, '0');
    final centiseconds = ((timestamp.inMilliseconds % 1000) ~/ 10)
        .toString()
        .padLeft(2, '0');
    final prefix = '[$minutes:$seconds.$centiseconds]';
    if (includeWordTags && hasWords) {
      final parts = <String>[];
      for (final w in words!) {
        final wmins = w.timestamp.inMinutes.toString().padLeft(2, '0');
        final wsecs = (w.timestamp.inSeconds % 60).toString().padLeft(2, '0');
        final wcs = ((w.timestamp.inMilliseconds % 1000) ~/ 10)
            .toString()
            .padLeft(2, '0');
        parts.add('<$wmins:$wsecs.$wcs>${w.text}');
      }
      return '$prefix ${parts.join(' ')}';
    }
    return '$prefix $text';
  }

  @override
  String toString() => toLRC();
}

class SyncedLyrics {
  final String songTitle;
  final String artist;
  final List<LyricLine> lines;

  SyncedLyrics({
    required this.songTitle,
    required this.artist,
    required this.lines,
  });

  factory SyncedLyrics.fromTtml({
    required String songTitle,
    required String artist,
    required String ttmlContent,
  }) {
    final doc = _parseTtmlDocument(ttmlContent);
    if (doc == null) {
      return SyncedLyrics(
        songTitle: songTitle,
        artist: artist,
        lines: const [],
      );
    }
    final root = doc.rootElement;
    if (root.name.local != 'tt') {
      return SyncedLyrics(
        songTitle: songTitle,
        artist: artist,
        lines: const [],
      );
    }
    final body = _firstByLocal(root, 'body');
    if (body == null) {
      return SyncedLyrics(
        songTitle: songTitle,
        artist: artist,
        lines: const [],
      );
    }

    final lines = <LyricLine>[];
    for (final p in _allByLocal(body, 'p')) {
      final begin = _parseTtmlClock(_attr(p, 'begin') ?? '');
      final textBuf = StringBuffer();
      final words = <_TtmlWord>[];
      var pendingSpace = false;
      var sawSpan = false;
      var sawTimedSpan = false;

      void addRawText(String raw) {
        if (raw.isEmpty) return;
        textBuf.write(raw);
        if (RegExp(r'\s$').hasMatch(raw)) pendingSpace = true;
      }

      void boundarySpace() {
        final current = textBuf.toString();
        if (current.isNotEmpty && !RegExp(r'\s$').hasMatch(current)) {
          textBuf.write(' ');
        }
        pendingSpace = true;
      }

      void walk(XmlElement parent, {bool inBackground = false}) {
        for (final child in parent.children) {
          if (child is XmlText || child is XmlCDATA) {
            addRawText(child.value ?? '');
          } else if (child is XmlElement && child.name.local == 'span') {
            sawSpan = true;
            final isBg = inBackground || _attr(child, 'role') == 'x-bg';
            final hasNestedSpans = child.children.whereType<XmlElement>().any(
              (e) => e.name.local == 'span',
            );
            if (isBg && !inBackground) {
              boundarySpace();
              walk(child, inBackground: true);
              boundarySpace();
            } else if (hasNestedSpans) {
              walk(child, inBackground: isBg);
            } else {
              final raw = _spanText(child).replaceAll('\u200b', '');
              if (raw.isEmpty) continue;
              addRawText(raw);
              final trimmed = raw.trim();
              if (trimmed.isNotEmpty) {
                final tsRaw = _attr(child, 'begin');
                final ts = tsRaw != null ? _parseTtmlClock(tsRaw) : begin;
                final hasLeadingSpace = RegExp(r'^\s').hasMatch(raw);
                final hasTrailingSpace = RegExp(r'\s$').hasMatch(raw);
                final separate =
                    pendingSpace || hasLeadingSpace || isBg || words.isEmpty;
                if (separate) {
                  words.add(_TtmlWord(ts, trimmed));
                } else {
                  words.last.text += trimmed;
                }
                sawTimedSpan = true;
                pendingSpace = hasTrailingSpace || isBg;
              }
            }
          }
        }
      }

      walk(p);
      var lineText = textBuf
          .toString()
          .replaceAll('\u200b', '')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      if (lineText.isEmpty && words.isNotEmpty) {
        lineText = words.map((w) => w.text).join(' ');
      }
      if (lineText.isEmpty) continue;

      List<KaraokeWord>? karaoke;
      if (sawSpan && sawTimedSpan) {
        words.sort((a, b) => a.timestamp.compareTo(b.timestamp));
        karaoke = [
          for (final w in words)
            KaraokeWord(timestamp: w.timestamp, text: w.text),
        ];
      }
      lines.add(LyricLine(timestamp: begin, text: lineText, words: karaoke));
    }

    lines.sort((a, b) => a.timestamp.compareTo(b.timestamp));
    return SyncedLyrics(songTitle: songTitle, artist: artist, lines: lines);
  }

  factory SyncedLyrics.fromQrc({
    required String songTitle,
    required String artist,
    required String qrcContent,
  }) {
    final content = _extractQrcContent(qrcContent);
    final lines = <LyricLine>[];
    var seenEarly = 0;

    for (final rawLine in content.split(RegExp(r'\r?\n'))) {
      final line = rawLine.trim();
      if (line.isEmpty) continue;
      final header = RegExp(r'^\[(\d+),(\d+)\](.*)$').firstMatch(line);
      if (header == null) continue;

      final startMs = int.tryParse(header.group(1)!) ?? 0;
      final tokens = _parseQrcTokens(header.group(3)!);
      final text = tokens
          .map((t) => t.text)
          .join()
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      if (text.isEmpty) continue;

      final early = seenEarly < 5;
      if (early) {
        seenEarly++;
        if (_isQrcCreditLine(
          text,
          tokens,
          songTitle: songTitle,
          artist: artist,
        )) {
          continue;
        }
      }

      final words = <KaraokeWord>[];
      var pendingSpace = true;
      for (final token in tokens) {
        final raw = token.text.replaceAll('\u200b', '');
        if (raw.trim().isEmpty) {
          if (raw.isNotEmpty) pendingSpace = true;
          continue;
        }
        final hasLeadingSpace = RegExp(r'^\s').hasMatch(raw);
        final hasTrailingSpace = RegExp(r'\s$').hasMatch(raw);
        final ts = Duration(milliseconds: token.startMs);
        final pieces = raw.trim().split(RegExp(r'\s+'));
        for (var i = 0; i < pieces.length; i++) {
          final piece = pieces[i];
          if (piece.isEmpty) continue;
          final separate =
              words.isEmpty || (i == 0 && (pendingSpace || hasLeadingSpace));
          if (separate || words.isEmpty) {
            words.add(KaraokeWord(timestamp: ts, text: piece));
          } else {
            final prev = words.removeLast();
            words.add(
              KaraokeWord(timestamp: prev.timestamp, text: prev.text + piece),
            );
          }
        }
        pendingSpace = hasTrailingSpace;
      }

      lines.add(
        LyricLine(
          timestamp: Duration(milliseconds: startMs),
          text: text,
          words: words.isEmpty ? null : words,
        ),
      );
    }

    lines.sort((a, b) => a.timestamp.compareTo(b.timestamp));
    return SyncedLyrics(songTitle: songTitle, artist: artist, lines: lines);
  }

  static String _extractQrcContent(String raw) {
    final marker = 'LyricContent="';
    final markerIndex = raw.indexOf(marker);
    if (markerIndex < 0) return raw.trim();
    final rest = raw.substring(markerIndex + marker.length);
    final end = rest.indexOf('"');
    if (end < 0) return raw.trim();
    var content = rest.substring(0, end);
    content = content
        .replaceAllMapped(RegExp(r'&#x([0-9a-fA-F]+);'), (m) {
          final code = int.tryParse(m.group(1)!, radix: 16);
          return code == null ? m.group(0)! : String.fromCharCode(code);
        })
        .replaceAllMapped(RegExp(r'&#(\d+);'), (m) {
          final code = int.tryParse(m.group(1)!);
          return code == null ? m.group(0)! : String.fromCharCode(code);
        })
        .replaceAll('&quot;', '"')
        .replaceAll('&apos;', "'")
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&amp;', '&');
    return content;
  }

  static List<({String text, int startMs, int durMs})> _parseQrcTokens(
    String input,
  ) {
    final tokens = <({String text, int startMs, int durMs})>[];
    var segmentStart = 0;
    var i = 0;
    while (i < input.length) {
      final open = input.indexOf('(', i);
      if (open < 0) break;
      final close = input.indexOf(')', open + 1);
      if (close < 0) break;
      final inner = input.substring(open + 1, close);
      final comma = inner.indexOf(',');
      if (comma < 0) {
        i = open + 1;
        continue;
      }
      final start = int.tryParse(inner.substring(0, comma));
      final dur = int.tryParse(inner.substring(comma + 1));
      if (start == null || dur == null) {
        i = open + 1;
        continue;
      }
      final text = input.substring(segmentStart, open);
      if (text.isNotEmpty) {
        tokens.add((text: text, startMs: start, durMs: dur));
      }
      segmentStart = close + 1;
      i = segmentStart;
    }
    return tokens;
  }

  static bool _isQrcCreditLine(
    String text,
    List<({String text, int startMs, int durMs})> tokens, {
    required String songTitle,
    required String artist,
  }) {
    String norm(String s) => s.toLowerCase().replaceAll(
      RegExp(r'[^\p{L}\p{N}]+', unicode: true),
      '',
    );
    final h = norm(text);
    final t = norm(songTitle);
    final a = norm(artist);
    if (t.isNotEmpty && a.isNotEmpty && h.contains(t) && h.contains(a)) {
      return true;
    }
    if (t.isNotEmpty &&
        a.isEmpty &&
        h.contains(t) &&
        h.length < t.length + 15) {
      return true;
    }
    if (a.isNotEmpty && h == a) return true;
    final lower = text.toLowerCase();
    if (RegExp(
      r'^(lyrics|lyric|composed|composer|written|writer|produced|producer|arranged|music|words)\b.*\bby\b',
    ).hasMatch(lower)) {
      return true;
    }
    if (RegExp(r'(作词|作曲|编曲|词：|曲：|lyrics by|composed by)').hasMatch(lower)) {
      return true;
    }
    if (tokens.length > 2) {
      final firstDur = tokens.first.durMs;
      if (tokens.every((s) => (s.durMs - firstDur).abs() < 10)) return true;
    }
    return false;
  }

  static XmlDocument? _parseTtmlDocument(String input) {
    final normalized = input.replaceAll('\\"', '"');
    for (final candidate in [normalized, _bindTtmlPrefixes(normalized)]) {
      try {
        final doc = XmlDocument.parse(candidate);
        if (doc.rootElement.name.local == 'tt') return doc;
      } catch (_) {}
    }
    return null;
  }

  static String _bindTtmlPrefixes(String src) {
    final open = RegExp(r'<tt(?:\s|>)', caseSensitive: false).firstMatch(src);
    if (open == null) return src;
    final tagEnd = src.indexOf('>', open.start);
    if (tagEnd < 0) return src;
    final tag = src.substring(open.start, tagEnd + 1);
    final declared = <String>{'xml', 'xmlns'};
    for (final m in RegExp(r'xmlns:([A-Za-z_][\w.-]*)').allMatches(tag)) {
      declared.add(m.group(1)!);
    }
    final used = <String>{};
    for (final tagMatch in RegExp(r'<[^>]+>').allMatches(src)) {
      final t = tagMatch.group(0)!;
      for (final m in RegExp(r'(?:<\/?|\s)([A-Za-z_][\w.-]*):').allMatches(t)) {
        final prefix = m.group(1)!;
        if (!declared.contains(prefix)) used.add(prefix);
      }
    }
    if (used.isEmpty) return src;
    final extra = used.map((p) => ' xmlns:$p="urn:scrup:unbound:$p"').join();
    final newTag = tag.replaceFirst(RegExp(r'>$'), '$extra>');
    return src.replaceRange(open.start, tagEnd + 1, newTag);
  }

  static XmlElement? _firstByLocal(XmlElement root, String local) {
    for (final e in root.descendants.whereType<XmlElement>()) {
      if (e.name.local == local) return e;
    }
    return null;
  }

  static Iterable<XmlElement> _allByLocal(XmlElement root, String local) {
    return root.descendants.whereType<XmlElement>().where(
      (e) => e.name.local == local,
    );
  }

  static String? _attr(XmlElement e, String local) {
    for (final a in e.attributes) {
      if (a.name.local == local) return a.value;
    }
    return null;
  }

  static String _spanText(XmlNode node) {
    final b = StringBuffer();
    void walk(XmlNode n) {
      for (final c in n.children) {
        if (c is XmlText || c is XmlCDATA) {
          b.write(c.value ?? '');
        } else if (c is XmlElement) {
          walk(c);
        }
      }
    }

    walk(node);
    return b.toString();
  }

  static Duration _parseTtmlClock(String value) {
    final v = value.trim().replaceFirst(',', '.');
    if (v.isEmpty) return Duration.zero;
    final lower = v.toLowerCase();
    for (final (suffix, factor) in [
      ('ms', 1.0),
      ('h', 3600000.0),
      ('m', 60000.0),
      ('s', 1000.0),
    ]) {
      if (lower.endsWith(suffix)) {
        final numPart = lower.substring(0, lower.length - suffix.length);
        final parsed = double.tryParse(numPart);
        if (parsed != null) {
          return Duration(milliseconds: (parsed * factor).round());
        }
      }
    }
    final parts = v.split(':');
    try {
      double seconds;
      if (parts.length >= 3) {
        seconds =
            int.parse(parts[0].trim()) * 3600 +
            int.parse(parts[1].trim()) * 60 +
            double.parse(parts[2].trim());
      } else if (parts.length == 2) {
        seconds =
            int.parse(parts[0].trim()) * 60 + double.parse(parts[1].trim());
      } else {
        seconds = double.parse(v);
      }
      return Duration(milliseconds: (seconds * 1000).round());
    } catch (_) {
      return Duration.zero;
    }
  }

  // Parses complete LRC. Re-parses with forceWordGlue if syllable
  // convention is detected in some lines but not others.
  factory SyncedLyrics.fromLRC({
    required String songTitle,
    required String artist,
    required String lrcContent,
  }) {
    final lines = _parseLrc(lrcContent);

    if (lines.any((l) => l.conventionEvidence) &&
        lines.any((l) => !l.conventionEvidence && l.hasWords)) {
      final glued = _parseLrc(lrcContent, forceWordGlue: true);
      return SyncedLyrics(songTitle: songTitle, artist: artist, lines: glued);
    }

    return SyncedLyrics(songTitle: songTitle, artist: artist, lines: lines);
  }

  static List<LyricLine> _parseLrc(
    String lrcContent, {
    bool forceWordGlue = false,
  }) {
    final lines = <LyricLine>[];

    for (final line in lrcContent.split('\n')) {
      final trimmed = line.trim();
      if (trimmed.isEmpty) continue;
      try {
        lines.add(LyricLine.fromLRC(trimmed, forceWordGlue: forceWordGlue));
      } catch (_) {
        continue;
      }
    }
    lines.sort((a, b) => a.timestamp.compareTo(b.timestamp));
    return lines;
  }

  LyricLine? getCurrentLine(Duration position) {
    if (lines.isEmpty) return null;

    LyricLine? current;
    for (final line in lines) {
      if (line.timestamp <= position) {
        current = line;
      } else {
        break;
      }
    }
    return current;
  }

  // Returns current line index. Karaoke lines use exact matching
  // (no advance) to avoid cutting the last word short.
  int? getCurrentLineIndex(Duration position) {
    if (lines.isEmpty) return null;

    var exact = -1;
    for (var i = 0; i < lines.length; i++) {
      if (lines[i].timestamp <= position) {
        exact = i;
      } else {
        break;
      }
    }
    if (exact >= 0 && lines[exact].hasWords) return exact;

    final adjustedPosition = position + kCurrentLineAdvance;
    for (int i = lines.length - 1; i >= 0; i--) {
      if (lines[i].timestamp <= adjustedPosition) {
        return i;
      }
    }
    return null;
  }

  String toLRC() {
    return lines.map((line) => line.toLRC()).join('\n');
  }

  // LRC with word-level timestamps preserved.
  String toKaraokeLrc() {
    return lines.map((line) => line.toLRC(includeWordTags: true)).join('\n');
  }

  bool get hasLyrics => lines.isNotEmpty;
  int get lineCount => lines.length;
}
