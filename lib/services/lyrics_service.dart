import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../core/better_lyrics_parser.dart';
import '../core/lyrics_search_result.dart';
import '../core/synced_lyrics.dart';
import '../data/database.dart';

class LyricsService {
  LyricsService(this._db, {http.Client? client})
    : _client = client ?? http.Client();

  final AppDatabase _db;
  final http.Client _client;

  static const _betterLyricsProxy = 'https://lyrics.aerimusic.app/v2/lyrics';
  static const _betterLyricsTimeout = Duration(seconds: 12);
  static const _kpoeTimeout = Duration(seconds: 6);
  static const _lrclibTimeout = Duration(seconds: 8);
  static const _foundTtl = Duration(days: 28);
  static const _notFoundTtl = Duration(days: 3);
  static const _userAgent = 'Scrup/1.0.3';
  static const _storedVersion = 2;

  final _cache = <String, SyncedLyrics>{};
  final _notFound = <String>{};
  final Map<String, Future<SyncedLyrics?>> _inFlight = {};
  final Map<String, SyncedLyrics> _inFlightLatest = {};
  final Map<String, Set<void Function(SyncedLyrics)>> _progressListeners = {};

  Future<List<LyricsSearchResult>> searchLyrics(
    String query, {
    String provider = 'all',
    String? titleHint,
    String? artistHint,
    String? videoId,
    Duration? duration,
    String? album,
  }) async {
    final results = <LyricsSearchResult>[];
    final wantBetter = provider == 'all' || provider == 'betterlyrics';
    final wantBini = provider == 'all' || provider == 'binilyrics';
    final wantQq =
        provider == 'all' || provider == 'qq' || provider == 'qqmusic';
    final wantKpoe = provider == 'all' || provider == 'kpoe';
    final wantLrclib = provider == 'all' || provider == 'lrclib';
    final canQueryStream =
        (wantBetter || wantBini || wantQq) &&
        videoId != null &&
        videoId.trim().isNotEmpty;

    final streamFuture = canQueryStream
        ? _searchBetterLyricsResults(
            query,
            titleHint: titleHint,
            artistHint: artistHint,
            videoId: videoId,
            duration: duration,
            album: album,
            wantBetter: wantBetter,
            wantBini: wantBini,
            wantQq: wantQq,
          )
        : Future<List<LyricsSearchResult>>.value(const []);
    final kpoeFuture = wantKpoe
        ? _searchKpoeResult(query, titleHint, artistHint)
        : Future<LyricsSearchResult?>.value(null);
    final lrclibFuture = wantLrclib
        ? _searchLrclibResults(query)
        : Future<List<LyricsSearchResult>>.value(const []);

    results.addAll(await streamFuture);
    final kpoeResult = await kpoeFuture;
    if (kpoeResult != null) results.add(kpoeResult);
    results.addAll(await lrclibFuture);
    return results;
  }

  Future<List<LyricsSearchResult>> _searchBetterLyricsResults(
    String query, {
    String? titleHint,
    String? artistHint,
    required String videoId,
    Duration? duration,
    String? album,
    required bool wantBetter,
    required bool wantBini,
    required bool wantQq,
  }) async {
    final id = videoId.trim();
    if (id.isEmpty) return const [];

    var blTitle = titleHint != null && titleHint.trim().isNotEmpty
        ? _cleanTitle(titleHint)
        : _cleanTitle(query);
    var blArtist = artistHint != null && artistHint.trim().isNotEmpty
        ? _cleanArtist(artistHint)
        : '';
    if (blArtist.isEmpty) {
      final candidates = _searchCandidates(query, titleHint, artistHint);
      if (candidates.isNotEmpty) {
        blTitle = _cleanTitle(candidates.first.$1);
        blArtist = _cleanArtist(candidates.first.$2);
      }
    }
    final fetched = await _fetchBetterLyricsStream(
      videoId: id,
      title: blTitle,
      artist: blArtist,
      duration: duration,
      album: album,
    );
    final stream = fetched.stream;
    if (stream == null) return const [];

    final results = <LyricsSearchResult>[];
    for (final source in stream.sources) {
      final selected =
          (source.provider == 'Better Lyrics' && wantBetter) ||
          (source.provider == 'BiniLyrics' && wantBini) ||
          (source.provider == 'QQ Music' && wantQq);
      if (!selected) continue;
      results.add(
        LyricsSearchResult(
          id: 0,
          trackName: titleHint?.trim().isNotEmpty == true ? titleHint! : query,
          artistName: artistHint?.trim().isNotEmpty == true
              ? artistHint!
              : blArtist,
          albumName: album ?? '',
          duration: duration?.inSeconds.toDouble() ?? 0.0,
          synced: true,
          syncedLyrics: source.lyrics.toKaraokeLrc(),
          plainLyrics: source.lyrics.lines.map((l) => l.text).join('\n'),
          provider: source.provider,
        ),
      );
    }
    return results;
  }

  Future<LyricsSearchResult?> _searchKpoeResult(
    String query,
    String? titleHint,
    String? artistHint,
  ) async {
    final candidates = _searchCandidates(query, titleHint, artistHint);
    final attempts = <Future<LyricsSearchResult?>>[
      for (final cand in candidates)
        for (final server in _kpoeServers)
          _kpoeSearchOne(server, cand.$1, cand.$2),
    ];
    return _firstNonNull(attempts);
  }

  Future<List<LyricsSearchResult>> _searchLrclibResults(String query) async {
    final results = <LyricsSearchResult>[];
    try {
      final encodedQuery = Uri.encodeComponent(query);
      final uri = Uri.parse('https://lrclib.net/api/search?q=$encodedQuery');
      final response = await _client
          .get(uri, headers: {'User-Agent': _userAgent})
          .timeout(
            const Duration(seconds: 8),
            onTimeout: () => throw Exception('Timeout searching lyrics'),
          );
      if (response.statusCode == 200) {
        final List lrclibResults = json.decode(_responseText(response));
        for (final e in lrclibResults) {
          results.add(
            LyricsSearchResult.fromJson(
              e as Map<String, dynamic>,
              provider: 'LRCLIB',
            ),
          );
        }
      }
    } catch (_) {}
    return results;
  }

  Future<LyricsSearchResult?> _kpoeSearchOne(
    String server,
    String title,
    String artist,
  ) async {
    try {
      final uri = Uri.parse(
        '$server/v2/lyrics/get',
      ).replace(queryParameters: {'title': title, 'artist': artist});
      final response = await _client.get(uri).timeout(_kpoeTimeout);
      if (response.statusCode != 200) return null;
      final data = json.decode(_responseText(response)) as Map<String, dynamic>;
      final lyricsList = data['lyrics'] as List?;
      if (lyricsList == null || lyricsList.isEmpty) return null;
      final metaTitle = (data['metadata']?['title'] as String?) ?? '';
      final metaArtist = (data['metadata']?['artist'] as String?) ?? '';
      final lrcLines = <String>[];
      final plainLines = <String>[];
      for (final item in lyricsList) {
        final ld = item as Map<String, dynamic>;
        final t = (ld['time'] as num?)?.toInt() ?? 0;
        final text = ((ld['text'] as String?) ?? '').trim();
        final syllabus = ld['syllabus'] as List?;
        var line = '[${_lrcTs(t)}]';
        var hasWords = false;
        if (syllabus != null && syllabus.isNotEmpty) {
          final words = <String>[];
          for (final syl in syllabus) {
            final sd = syl as Map<String, dynamic>;
            final st = (sd['time'] as num?)?.toInt() ?? 0;
            final stext = (sd['text'] as String?) ?? '';
            if (stext.isEmpty) continue;
            words.add('<${_lrcTs(st)}>$stext');
          }
          if (words.isNotEmpty) {
            line += ' ${words.join(' ')}';
            hasWords = true;
          }
        }
        if (!hasWords) line += ' $text';
        lrcLines.add(line);
        plainLines.add(text);
      }
      return LyricsSearchResult(
        id: 0,
        trackName: metaTitle.isNotEmpty ? metaTitle : title,
        artistName: metaArtist.isNotEmpty ? metaArtist : artist,
        albumName: '',
        duration: 0.0,
        synced: true,
        syncedLyrics: lrcLines.join('\n'),
        plainLyrics: plainLines.join('\n'),
        provider: 'KPoe',
      );
    } catch (_) {
      return null;
    }
  }

  static List<(String, String)> _searchCandidates(
    String query,
    String? titleHint,
    String? artistHint,
  ) {
    final candidates = <(String, String)>[];
    void add(String t, String a) {
      t = t.trim();
      a = a.trim();
      if (t.isEmpty || a.isEmpty) return;
      final pair = (t.toLowerCase(), a.toLowerCase());
      for (final c in candidates) {
        if (c.$1.toLowerCase() == pair.$1 && c.$2.toLowerCase() == pair.$2) {
          return;
        }
      }
      candidates.add((t, a));
    }

    if (titleHint != null && titleHint.trim().isNotEmpty) {
      add(titleHint, artistHint ?? '');
    }
    final q = query.trim();
    final dashParts = q.split(RegExp(r'\s+[-–—]\s+'));
    if (dashParts.length == 2) {
      add(dashParts[0], dashParts[1]);
      add(dashParts[1], dashParts[0]);
    }
    final byMatch = RegExp(
      r'^(.*?)\s+by\s+(.+)$',
      caseSensitive: false,
    ).firstMatch(q);
    if (byMatch != null) {
      add(byMatch.group(1)!, byMatch.group(2)!);
    }
    return candidates;
  }

  static String _lrcTs(int ms) {
    final mins = ms ~/ 60000;
    final secs = (ms % 60000) ~/ 1000;
    final cs = (ms % 1000) ~/ 10;
    return '${mins.toString().padLeft(2, '0')}:'
        '${secs.toString().padLeft(2, '0')}.${cs.toString().padLeft(2, '0')}';
  }

  Future<void> saveManualLyrics(
    String songTitle,
    String artist,
    String lrcContent, {
    String? videoId,
  }) async {
    try {
      final lyrics = SyncedLyrics.fromLRC(
        songTitle: songTitle,
        artist: artist,
        lrcContent: lrcContent,
      );
      final key = _cacheKey(songTitle, artist, videoId);
      await _db.storeLyricsByKey(key, _storedContent(lyrics), notFound: false);
      _cache[key] = lyrics;
      _notFound.remove(key);
    } catch (_) {}
  }

  /// Devuelve la mejor letra disponible. Si se pasa [onUpdate], recibe
  /// primero la letra rápida (p. ej. line-only) y después cada mejora en
  /// background (word-by-word de Better/Bini/QQ/KPoe) sin esperar al final.
  Future<SyncedLyrics?> fetchLyrics(
    String title,
    String artist, {
    String? videoId,
    Duration? duration,
    String? album,
    void Function(SyncedLyrics lyrics)? onUpdate,
  }) {
    final cacheKey = _cacheKey(title, artist, videoId);
    if (_cache.containsKey(cacheKey)) return Future.value(_cache[cacheKey]);
    if (_notFound.contains(cacheKey)) return Future.value(null);

    final existing = _inFlight[cacheKey];
    if (existing != null) {
      if (onUpdate != null) {
        final latest = _inFlightLatest[cacheKey];
        if (latest != null) {
          try {
            onUpdate(latest);
          } catch (_) {}
        }
        _progressListeners
            .putIfAbsent(cacheKey, () => <void Function(SyncedLyrics)>{})
            .add(onUpdate);
      }
      return existing;
    }

    final listeners = <void Function(SyncedLyrics)>{};
    if (onUpdate != null) listeners.add(onUpdate);
    _progressListeners[cacheKey] = listeners;

    void emit(SyncedLyrics lyrics) {
      _inFlightLatest[cacheKey] = lyrics;
      final current = _progressListeners[cacheKey];
      if (current == null) return;
      for (final listener in List.of(current)) {
        try {
          listener(lyrics);
        } catch (_) {}
      }
    }

    final future = _fetchUncached(
      title,
      artist,
      cacheKey,
      videoId: videoId,
      duration: duration,
      album: album,
      onProgress: emit,
    ).whenComplete(() {
      _inFlight.remove(cacheKey);
      _inFlightLatest.remove(cacheKey);
      _progressListeners.remove(cacheKey);
    });
    _inFlight[cacheKey] = future;
    return future;
  }

  Future<SyncedLyrics?> _fetchUncached(
    String title,
    String artist,
    String cacheKey, {
    String? videoId,
    Duration? duration,
    String? album,
    void Function(SyncedLyrics lyrics)? onProgress,
  }) async {
    SyncedLyrics? emitted;
    try {
      final stored = await _lookupStored(cacheKey, title, artist, videoId);
      if (stored.negative) {
        _notFound.add(cacheKey);
        return null;
      }
      if (stored.lyrics != null) {
        _cache[cacheKey] = stored.lyrics!;
        return stored.lyrics;
      }
      final legacy = stored.legacy;

      final cleanTrack = _cleanTitle(title);
      final cleanArtist = _cleanArtist(artist);
      var definitive = false;
      var hadFailure = false;
      _LyricsCandidate? best;

      void consider(_LyricsCandidate candidate) {
        if (best == null || candidate.rank < best!.rank) {
          best = candidate;
          emitted = candidate.lyrics;
          onProgress?.call(candidate.lyrics);
        }
      }

      // El SSE emite fuentes conforme responde el servidor. La primera
      // (aunque sea line-only) se muestra de inmediato; las siguientes
      // reemplazan solo si mejoran (primero word-by-word, luego prioridad).
      final streamAccumulator = await _consumeBetterLyricsStream(
        videoId: videoId,
        title: cleanTrack,
        artist: cleanArtist,
        duration: duration,
        album: album,
        onSource: (source) {
          consider(
            _LyricsCandidate(
              lyrics: source.lyrics,
              wordSynced: source.wordSynced,
              priority: source.priority,
              fromStream: true,
            ),
          );
        },
      );
      final streamClean = streamAccumulator?.clean ?? false;
      if (streamClean) {
        definitive = true;
      } else if (videoId != null && videoId.trim().isNotEmpty) {
        hadFailure = true;
      }

      final streamHasWords = best?.wordSynced ?? false;
      if (!streamHasWords) {
        final kp = await _fetchKpoe(cleanTrack, cleanArtist, title, artist);
        if (kp.answered) {
          definitive = true;
        } else {
          hadFailure = true;
        }
        if (kp.lyrics != null) {
          final kpWords = kp.lyrics!.lines.any((l) => l.hasWords);
          consider(
            _LyricsCandidate(
              lyrics: kp.lyrics!,
              wordSynced: kpWords,
              // KPoe word-sync beats cualquier line-only, pero no a BL/
              // Bini/QQ word-sync; KPoe line-only nunca pisa otra línea.
              priority: kpWords ? 3 : 7,
              fromKpoe: true,
            ),
          );
        }
      }

      if (best == null) {
        final lr = await _fetchLrclib(
          cleanTrack,
          cleanArtist,
          title,
          artist,
          duration: duration,
        );
        if (lr.answered) {
          definitive = true;
        } else {
          hadFailure = true;
        }
        if (lr.lyrics != null) {
          consider(
            _LyricsCandidate(
              lyrics: lr.lyrics!,
              wordSynced: lr.lyrics!.lines.any((l) => l.hasWords),
              priority: 5,
              fromLrclib: true,
            ),
          );
        }
      }

      if (best != null) {
        final persistable =
            best!.fromKpoe || best!.fromLrclib || streamClean;
        if (persistable) {
          try {
            await _persistLyrics(cacheKey, best!.lyrics);
          } catch (_) {}
        }
        _cache[cacheKey] = best!.lyrics;
        return best!.lyrics;
      }

      if (definitive && !hadFailure && legacy == null) {
        _notFound.add(cacheKey);
        await _db.storeLyricsByKey(cacheKey, '', notFound: true);
      }
      return legacy;
    } catch (_) {
      // Si ya se mostró una fuente progresiva, no la tirar por un fallo
      // posterior (p. ej. de persistencia o de una fuente de upgrade).
      return emitted;
    }
  }

  Future<({SyncedLyrics? lyrics, SyncedLyrics? legacy, bool negative})>
  _lookupStored(
    String cacheKey,
    String title,
    String artist,
    String? videoId,
  ) async {
    final keys = <String>[cacheKey];
    final titleKey = _key(title, artist);
    if (!keys.contains(titleKey)) keys.add(titleKey);
    SyncedLyrics? legacy;
    for (final key in keys) {
      final entry = await _db.getStoredLyricsByKey(key);
      if (entry == null) continue;
      final age = DateTime.now().difference(entry.fetchedAt);
      if (entry.notFound) {
        if (age < _notFoundTtl) {
          return (lyrics: null, legacy: null, negative: true);
        }
        continue;
      }
      if (age >= _foundTtl) continue;
      final lyrics = _parseStoredLyrics(entry.content, title, artist);
      if (lyrics == null) continue;
      if (_isCurrentStored(entry.content)) {
        return (lyrics: lyrics, legacy: null, negative: false);
      }
      legacy ??= lyrics;
    }
    return (lyrics: null, legacy: legacy, negative: false);
  }

  bool _isCurrentStored(String stored) {
    if (!stored.startsWith('{')) return false;
    try {
      final data = json.decode(stored);
      return data is Map &&
          data['format'] == 'karaoke' &&
          (data['version'] as num?)?.toInt() == _storedVersion;
    } catch (_) {
      return false;
    }
  }

  Future<void> _persistLyrics(String key, SyncedLyrics lyrics) {
    return _db.storeLyricsByKey(key, _storedContent(lyrics), notFound: false);
  }

  String _storedContent(SyncedLyrics lyrics) {
    return _syncedLyricsToJson(lyrics);
  }

  Future<({BetterLyricsStream? stream, bool clean})> _fetchBetterLyricsStream({
    required String? videoId,
    required String title,
    required String artist,
    Duration? duration,
    String? album,
  }) async {
    final accumulator = await _consumeBetterLyricsStream(
      videoId: videoId,
      title: title,
      artist: artist,
      duration: duration,
      album: album,
    );
    if (accumulator == null) {
      return (stream: null, clean: false);
    }
    return (stream: accumulator.toStream(), clean: accumulator.clean);
  }

  Future<BetterLyricsStreamAccumulator?> _consumeBetterLyricsStream({
    required String? videoId,
    required String title,
    required String artist,
    Duration? duration,
    String? album,
    void Function(BetterLyricsSource source)? onSource,
  }) async {
    final id = videoId?.trim() ?? '';
    if (id.isEmpty) return null;
    final body = <String, String>{
      'videoId': id,
      if (title.trim().isNotEmpty) 'song': title.trim(),
      if (artist.trim().isNotEmpty) 'artist': artist.trim(),
      if (duration != null && duration.inSeconds > 0)
        'duration': duration.inSeconds.toString(),
      if (album != null && album.trim().isNotEmpty) 'album': album.trim(),
      'alwaysFetchMetadata': 'false',
    };
    try {
      final request = http.Request('POST', Uri.parse(_betterLyricsProxy))
        ..headers['Accept'] = 'text/event-stream'
        ..headers['User-Agent'] = _userAgent
        ..bodyFields = body;
      final response = await _client.send(request).timeout(_betterLyricsTimeout);
      if (response.statusCode != 200) {
        try {
          await response.stream.drain<void>().timeout(
            const Duration(seconds: 2),
          );
        } catch (_) {}
        return null;
      }
      final accumulator = BetterLyricsStreamAccumulator(
        title: title,
        artist: artist,
      );
      final eventLines = <String>[];
      void flush() {
        if (eventLines.isEmpty) return;
        final source = accumulator.addBlock(eventLines.join('\n'));
        eventLines.clear();
        if (source != null) onSource?.call(source);
      }

      try {
        final lines = response.stream
            .transform(utf8.decoder)
            .transform(const LineSplitter())
            .timeout(_betterLyricsTimeout);
        await for (final line in lines) {
          if (line.isEmpty) {
            flush();
          } else {
            eventLines.add(line);
          }
        }
      } catch (_) {
        // Timeout/corte tras recibir eventos: conservar lo ya acumulado.
      }
      flush();
      return accumulator;
    } catch (_) {
      return null;
    }
  }

  static const _kpoeServers = [
    'https://lyricsplus.prjktla.my.id',
    'https://lyricsplus.binimum.org',
    'https://lyricsplus.prjktla.workers.dev',
  ];

  Future<({SyncedLyrics? lyrics, bool answered})> _fetchKpoe(
    String cleanTrack,
    String cleanArtist,
    String originalTitle,
    String originalArtist,
  ) async {
    final completer = Completer<({SyncedLyrics? lyrics, bool answered})>();
    var remaining = _kpoeServers.length;
    var anyAnswered = false;
    if (remaining == 0) {
      return (lyrics: null, answered: false);
    }
    void finish({SyncedLyrics? lyrics}) {
      if (completer.isCompleted) return;
      if (lyrics != null) {
        completer.complete((lyrics: lyrics, answered: true));
        return;
      }
      remaining--;
      if (remaining <= 0) {
        completer.complete((lyrics: null, answered: anyAnswered));
      }
    }

    for (final server in _kpoeServers) {
      _tryKpoeServer(
            server,
            cleanTrack,
            cleanArtist,
            originalTitle,
            originalArtist,
          )
          .then((result) {
            if (result.answered) anyAnswered = true;
            finish(lyrics: result.lyrics);
          })
          .catchError((_) {
            finish();
          });
    }
    return completer.future;
  }

  Future<({SyncedLyrics? lyrics, bool answered})> _tryKpoeServer(
    String server,
    String cleanTrack,
    String cleanArtist,
    String originalTitle,
    String originalArtist,
  ) async {
    try {
      final uri = Uri.parse(
        '$server/v2/lyrics/get',
      ).replace(queryParameters: {'title': cleanTrack, 'artist': cleanArtist});
      final response = await _client.get(uri).timeout(_kpoeTimeout);
      if (response.statusCode != 200) {
        return (lyrics: null, answered: false);
      }
      final data = json.decode(_responseText(response)) as Map<String, dynamic>;
      final result = _parseKpoeResponse(data, originalTitle, originalArtist);
      if (result != null && result.lines.isNotEmpty) {
        return (lyrics: result, answered: true);
      }
      return (lyrics: null, answered: true);
    } catch (_) {
      return (lyrics: null, answered: false);
    }
  }

  SyncedLyrics? _parseKpoeResponse(
    Map<String, dynamic> data,
    String title,
    String artist,
  ) {
    try {
      final lyricsList = data['lyrics'] as List;
      final lines = <LyricLine>[];
      for (final item in lyricsList) {
        final lineData = item as Map<String, dynamic>;
        final lineTimeMs = (lineData['time'] as num?)?.toInt() ?? 0;
        final lineText = (lineData['text'] as String?) ?? '';
        final syllabus = lineData['syllabus'] as List?;
        List<KaraokeWord>? words;
        if (syllabus != null && syllabus.isNotEmpty) {
          words = [];
          for (final syl in syllabus) {
            final sylData = syl as Map<String, dynamic>;
            final sylText = (sylData['text'] as String?) ?? '';
            final sylTimeMs = (sylData['time'] as num?)?.toInt() ?? 0;
            if (sylText.isNotEmpty) {
              words.add(
                KaraokeWord(
                  timestamp: Duration(milliseconds: sylTimeMs),
                  text: sylText,
                ),
              );
            }
          }
        }
        if (lineText.trim().isNotEmpty) {
          lines.add(
            LyricLine(
              timestamp: Duration(milliseconds: lineTimeMs),
              text: lineText.trim(),
              words: words,
            ),
          );
        }
      }
      lines.sort((a, b) => a.timestamp.compareTo(b.timestamp));
      return SyncedLyrics(songTitle: title, artist: artist, lines: lines);
    } catch (_) {
      return null;
    }
  }

  Future<({SyncedLyrics? lyrics, bool answered})> _fetchLrclib(
    String cleanTrack,
    String cleanArtist,
    String originalTitle,
    String originalArtist, {
    Duration? duration,
  }) async {
    try {
      final uri = Uri.https('lrclib.net', '/api/search', {
        'track_name': cleanTrack,
        if (cleanArtist.isNotEmpty) 'artist_name': cleanArtist,
      });
      final response = await _client
          .get(uri, headers: {'User-Agent': _userAgent})
          .timeout(
            _lrclibTimeout,
            onTimeout: () => throw Exception('Timeout al descargar lyrics'),
          );
      if (response.statusCode != 200) {
        return (lyrics: null, answered: false);
      }
      final decoded = json.decode(_responseText(response));
      if (decoded is! List) return (lyrics: null, answered: true);

      final loweredTrack = cleanTrack.toLowerCase();
      final loweredArtist = cleanArtist.toLowerCase();
      final candidates = <({Map<String, dynamic> data, double score})>[];
      for (final item in decoded) {
        if (item is! Map) continue;
        final data = Map<String, dynamic>.from(item);
        final raw = data['syncedLyrics'] as String?;
        if (raw == null || raw.trim().isEmpty) continue;
        final resultTrack = (data['trackName'] as String? ?? '').toLowerCase();
        final resultArtist = (data['artistName'] as String? ?? '')
            .toLowerCase();
        final trackMatches =
            resultTrack == loweredTrack ||
            _calculateSimilarity(resultTrack, loweredTrack) > 0.5;
        final artistMatches =
            loweredArtist.isEmpty ||
            resultArtist == loweredArtist ||
            _calculateSimilarity(resultArtist, loweredArtist) > 0.5;
        if (!trackMatches || !artistMatches) continue;
        final resultDuration = (data['duration'] as num?)?.toDouble();
        double? durationDiff;
        if (duration != null &&
            duration.inSeconds > 0 &&
            resultDuration != null &&
            resultDuration > 0) {
          durationDiff = (resultDuration - duration.inSeconds).abs();
          if (durationDiff > 3.0) continue;
        }
        final trackSim = _calculateSimilarity(resultTrack, loweredTrack);
        final artistSim = loweredArtist.isEmpty
            ? 1.0
            : _calculateSimilarity(resultArtist, loweredArtist);
        final similarity = (trackSim + artistSim) / 2;
        final score = (durationDiff ?? 0.0) * 10 + (1.0 - similarity);
        candidates.add((data: data, score: score));
      }
      candidates.sort((a, b) => a.score.compareTo(b.score));
      for (final c in candidates) {
        final raw = c.data['syncedLyrics'] as String;
        final lyrics = SyncedLyrics.fromLRC(
          songTitle: originalTitle,
          artist: originalArtist,
          lrcContent: raw,
        );
        if (lyrics.lines.isNotEmpty) {
          return (lyrics: lyrics, answered: true);
        }
      }
      return (lyrics: null, answered: true);
    } catch (_) {
      return (lyrics: null, answered: false);
    }
  }

  Future<void> deleteLyrics(
    String title,
    String artist, {
    String? videoId,
  }) async {
    try {
      final key = _cacheKey(title, artist, videoId);
      _cache.remove(key);
      _notFound.remove(key);
      await _db.deleteLyricsByKey(key);
    } catch (_) {}
  }

  String _key(String title, String artist) =>
      '${title.toLowerCase().trim()}_${artist.toLowerCase().trim()}';

  String _cacheKey(String title, String artist, String? videoId) {
    final id = videoId?.trim() ?? '';
    if (id.isNotEmpty) return 'video:${id.toLowerCase()}';
    return _key(title, artist);
  }

  String _cleanTitle(String title) {
    String clean = title;
    clean = clean.replaceAll(
      RegExp(r'\s*-\s*Remaster(ed)?\s*\d*', caseSensitive: false),
      '',
    );
    clean = clean.replaceAll(
      RegExp(r'\s*\(Remaster(ed)?\s*\d*\)', caseSensitive: false),
      '',
    );
    clean = clean.replaceAll(
      RegExp(r'\s*\[Remaster(ed)?\s*\d*\]', caseSensitive: false),
      '',
    );
    clean = clean.replaceAll(
      RegExp(r'\s*\(.*?(?:Remix|Version|Edit|Mix).*?\)', caseSensitive: false),
      '',
    );
    clean = clean.replaceAll(
      RegExp(r'\s*\[.*?(?:Remix|Version|Edit|Mix).*?\]', caseSensitive: false),
      '',
    );
    clean = clean.replaceAll(
      RegExp(
        r'\s+(?:ft\.?|feat\.?|featuring|con|with)\s+.*',
        caseSensitive: false,
      ),
      '',
    );
    return clean.trim();
  }

  String _cleanArtist(String artist) {
    return artist
        .replaceAll(RegExp(r'\s*-\s*Topic\s*$', caseSensitive: false), '')
        .trim();
  }

  String _syncedLyricsToJson(SyncedLyrics lyrics) {
    final linesJson = lyrics.lines.map((line) {
      final lineMap = <String, dynamic>{
        'time': line.timestamp.inMilliseconds,
        'text': line.text,
      };
      if (line.words != null && line.words!.isNotEmpty) {
        lineMap['words'] = line.words!
            .map((w) => {'time': w.timestamp.inMilliseconds, 'text': w.text})
            .toList();
      }
      return lineMap;
    }).toList();
    return json.encode({
      'format': 'karaoke',
      'version': _storedVersion,
      'lines': linesJson,
    });
  }

  SyncedLyrics? _parseStoredLyrics(String stored, String title, String artist) {
    if (stored.startsWith('{')) {
      try {
        final data = json.decode(stored) as Map<String, dynamic>;
        if (data['format'] == 'karaoke' && data['lines'] != null) {
          final linesList = data['lines'] as List;
          final lines = linesList.map((l) {
            final lineData = l as Map<String, dynamic>;
            final timeMs = (lineData['time'] as num?)?.toInt() ?? 0;
            final text = (lineData['text'] as String?) ?? '';
            final wordsData = lineData['words'] as List?;
            List<KaraokeWord>? words;
            if (wordsData != null && wordsData.isNotEmpty) {
              words = wordsData.map((w) {
                final wd = w as Map<String, dynamic>;
                return KaraokeWord(
                  timestamp: Duration(
                    milliseconds: (wd['time'] as num?)?.toInt() ?? 0,
                  ),
                  text: (wd['text'] as String?) ?? '',
                );
              }).toList();
            }
            return LyricLine(
              timestamp: Duration(milliseconds: timeMs),
              text: text,
              words: words,
            );
          }).toList();
          lines.sort((a, b) => a.timestamp.compareTo(b.timestamp));
          return SyncedLyrics(songTitle: title, artist: artist, lines: lines);
        }
      } catch (_) {}
    }
    if (stored.isNotEmpty) {
      return SyncedLyrics.fromLRC(
        songTitle: title,
        artist: artist,
        lrcContent: stored,
      );
    }
    return null;
  }

  double _calculateSimilarity(String s1, String s2) {
    if (s1 == s2) return 1.0;
    if (s1.isEmpty || s2.isEmpty) return 0.0;
    final len1 = s1.length;
    final len2 = s2.length;
    final maxLen = len1 > len2 ? len1 : len2;
    final matrix = List.generate(len1 + 1, (i) => List.filled(len2 + 1, 0));
    for (var i = 0; i <= len1; i++) {
      matrix[i][0] = i;
    }
    for (var j = 0; j <= len2; j++) {
      matrix[0][j] = j;
    }
    for (var i = 1; i <= len1; i++) {
      for (var j = 1; j <= len2; j++) {
        final cost = s1[i - 1] == s2[j - 1] ? 0 : 1;
        matrix[i][j] = [
          matrix[i - 1][j] + 1,
          matrix[i][j - 1] + 1,
          matrix[i - 1][j - 1] + cost,
        ].reduce((a, b) => a < b ? a : b);
      }
    }
    return 1.0 - (matrix[len1][len2] / maxLen);
  }

  String _responseText(http.Response response) {
    try {
      return utf8.decode(response.bodyBytes, allowMalformed: true);
    } catch (_) {
      return response.body;
    }
  }

  Future<T?> _firstNonNull<T>(List<Future<T?>> futures) {
    if (futures.isEmpty) return Future.value(null);
    final completer = Completer<T?>();
    var remaining = futures.length;
    void finish(T? value) {
      if (completer.isCompleted) return;
      if (value != null) {
        completer.complete(value);
        return;
      }
      remaining--;
      if (remaining <= 0) completer.complete(null);
    }

    for (final future in futures) {
      future.then((value) => finish(value)).catchError((_) => finish(null));
    }
    return completer.future;
  }
}


class _LyricsCandidate {
  final SyncedLyrics lyrics;
  final bool wordSynced;
  final int priority;
  final bool fromStream;
  final bool fromKpoe;
  final bool fromLrclib;

  const _LyricsCandidate({
    required this.lyrics,
    required this.wordSynced,
    required this.priority,
    this.fromStream = false,
    this.fromKpoe = false,
    this.fromLrclib = false,
  });

  /// Cualquier word-sync gana a cualquier line-only; dentro de cada grupo
  /// manda la prioridad histórica del proveedor.
  int get rank => wordSynced ? priority : 100 + priority;
}
