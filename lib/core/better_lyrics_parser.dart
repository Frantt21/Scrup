import 'dart:convert';

import 'synced_lyrics.dart';

class BetterLyricsSource {
  final String provider;
  final SyncedLyrics lyrics;
  final bool wordSynced;
  final int priority;

  const BetterLyricsSource({
    required this.provider,
    required this.lyrics,
    required this.wordSynced,
    required this.priority,
  });
}

class BetterLyricsStream {
  final List<BetterLyricsSource> sources;
  final bool clean;
  final String? song;
  final String? artist;

  const BetterLyricsStream({
    required this.sources,
    required this.clean,
    this.song,
    this.artist,
  });

  BetterLyricsSource? get best {
    if (sources.isEmpty) return null;
    return sources.first;
  }
}

/// Acumulador incremental del SSE de Better Lyrics: permite emitir cada
/// proveedor en cuanto llega (line-sync primero, luego reemplazar por
/// word-sync sin esperar a que cierre el stream completo).
class BetterLyricsStreamAccumulator {
  BetterLyricsStreamAccumulator({required this.title, required this.artist});

  final String title;
  final String artist;

  final Map<String, BetterLyricsSource> _byProvider = {};
  var _answered = false;
  var _hadError = false;
  String? _song;
  String? _artistName;

  bool get clean => _answered && !_hadError;

  BetterLyricsSource? addBlock(String block) {
    var event = '';
    final data = StringBuffer();
    for (final line in block.split(RegExp(r'\r?\n'))) {
      if (line.startsWith('event:')) {
        event = line.substring(6).trim();
      } else if (line.startsWith('data:')) {
        data.write(line.substring(5).trim());
      }
    }
    return addEvent(event, data.toString());
  }

  BetterLyricsSource? addEvent(String event, String raw) {
    if (raw.isEmpty || raw == '[DONE]') return null;
    dynamic decoded;
    try {
      decoded = jsonDecode(raw);
    } catch (_) {
      return null;
    }
    if (decoded is! Map) return null;
    final v = Map<String, dynamic>.from(decoded);

    if (event == 'metadata') {
      _answered = true;
      if (v['song'] is String && (v['song'] as String).trim().isNotEmpty) {
        _song = v['song'] as String;
      }
      if (v['artist'] is String && (v['artist'] as String).trim().isNotEmpty) {
        _artistName = v['artist'] as String;
      }
      return null;
    }
    if (event == 'done') {
      _answered = true;
      return null;
    }
    if (event == 'error') {
      _hadError = true;
      return null;
    }

    final provider = v['provider'] as String? ?? '';
    final resultsRaw = v['results'];
    if (resultsRaw is! Map) return null;
    final results = Map<String, dynamic>.from(resultsRaw);

    final source = _sourceForProvider(provider, results);
    if (source != null) {
      _byProvider[source.provider] = source;
    }
    return source;
  }

  BetterLyricsSource? _sourceForProvider(
    String provider,
    Map<String, dynamic> results,
  ) {
    switch (provider) {
      case 'golyrics':
        final ttml = _extractLyrics(results['lyrics'], const [
          'ttml',
          'lyrics',
        ]);
        if (ttml == null) return null;
        final lyrics = SyncedLyrics.fromTtml(
          songTitle: title,
          artist: artist,
          ttmlContent: ttml,
        );
        if (lyrics.lines.isEmpty) return null;
        final word = lyrics.lines.any((l) => l.hasWords);
        return BetterLyricsSource(
          provider: 'Better Lyrics',
          lyrics: lyrics,
          wordSynced: word,
          priority: word ? 0 : 3,
        );
      case 'binimum':
        final ttml = _extractLyrics(results['lyrics'], const [
          'ttml',
          'lyrics',
        ]);
        if (ttml == null) return null;
        final lyrics = SyncedLyrics.fromTtml(
          songTitle: title,
          artist: artist,
          ttmlContent: ttml,
        );
        if (lyrics.lines.isEmpty) return null;
        final word = lyrics.lines.any((l) => l.hasWords);
        return BetterLyricsSource(
          provider: 'BiniLyrics',
          lyrics: lyrics,
          wordSynced: word,
          priority: word ? 1 : 4,
        );
      case 'qq':
        final rawQrc = _extractLyrics(results['lyrics'], const ['lyrics']);
        if (rawQrc == null) return null;
        final lyrics = SyncedLyrics.fromQrc(
          songTitle: title,
          artist: artist,
          qrcContent: rawQrc,
        );
        if (lyrics.lines.isEmpty) return null;
        return BetterLyricsSource(
          provider: 'QQ Music',
          lyrics: lyrics,
          wordSynced: lyrics.lines.any((l) => l.hasWords),
          priority: 2,
        );
      case 'lrclib':
        final synced = results['synced'];
        if (synced is! String || synced.trim().isEmpty) return null;
        final lyrics = SyncedLyrics.fromLRC(
          songTitle: title,
          artist: artist,
          lrcContent: synced,
        );
        if (lyrics.lines.isEmpty) return null;
        return BetterLyricsSource(
          provider: 'LRCLIB',
          lyrics: lyrics,
          wordSynced: lyrics.lines.any((l) => l.hasWords),
          priority: 5,
        );
      case 'kugou':
        final rawLyrics = _extractLyrics(results['lyrics'], const [
          'lyrics',
          'lrc',
        ]);
        if (rawLyrics == null || !rawLyrics.contains('[')) return null;
        final lyrics = SyncedLyrics.fromLRC(
          songTitle: title,
          artist: artist,
          lrcContent: rawLyrics,
        );
        if (lyrics.lines.isEmpty) return null;
        return BetterLyricsSource(
          provider: 'KuGou',
          lyrics: lyrics,
          wordSynced: lyrics.lines.any((l) => l.hasWords),
          priority: 6,
        );
      case 'spicy':
        // The Better Lyrics stream marks spicy lyrics with a 30-day retention
        // window; Scrup does not persist them until that expiry is modeled.
        return null;
      default:
        return null;
    }
  }

  BetterLyricsSource? get best {
    final stream = toStream();
    return stream.best;
  }

  BetterLyricsStream toStream() {
    final sources = _byProvider.values.toList()
      ..sort((a, b) => a.priority.compareTo(b.priority));
    return BetterLyricsStream(
      sources: sources,
      clean: clean,
      song: _song,
      artist: _artistName,
    );
  }
}

BetterLyricsStream parseBetterLyricsStream(
  String body, {
  required String title,
  required String artist,
}) {
  final accumulator = BetterLyricsStreamAccumulator(
    title: title,
    artist: artist,
  );
  for (final block in body.split(RegExp(r'\r?\n\r?\n'))) {
    accumulator.addBlock(block);
  }
  return accumulator.toStream();
}

String? _extractLyrics(dynamic raw, List<String> nestedKeys) {
  if (raw is! String) return null;
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return null;
  if (trimmed.startsWith('{')) {
    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is Map) {
        for (final key in nestedKeys) {
          final value = decoded[key];
          if (value is String && value.trim().isNotEmpty) {
            return value;
          }
        }
      }
    } catch (_) {}
  }
  return trimmed;
}
