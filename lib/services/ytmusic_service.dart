import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../core/track.dart';

class YtMusicResult {
  const YtMusicResult({
    required this.videoId,
    required this.title,
    required this.artist,
    this.durationSeconds,
    this.thumbnailUrl,
    this.channelId,
    this.channelSubscribers,
    this.playCountText,
  });

  final String videoId;
  final String title;
  final String artist;
  final int? durationSeconds;
  final String? thumbnailUrl;

  /// Canal del artista (`UC…`) extraído de la navegación de la fila: con él
  /// se abre el detalle del artista SIN una request extra por resultado.
  final String? channelId;

  /// Suscriptores si la fila los traía (0 si hubo canal pero sin texto).
  final int? channelSubscribers;

  /// Reproducciones/vistas de la fila tal como llegan ("1.2M plays").
  /// `null` si la fila no las traía (p. ej. resultados de búsqueda).
  final String? playCountText;

  Duration? get duration =>
      durationSeconds == null ? null : Duration(seconds: durationSeconds!);

  // Converts to Track. Marks cleanMetadata to skip Deezer overwrite.
  Track toTrack() => Track(
    id: videoId,
    title: title,
    artist: artist.isEmpty ? 'YouTube Music' : artist,
    duration: duration,
    thumbnailUrl: thumbnailUrl,
    cleanMetadata: true,
    artistChannelId: channelId,
    subscriberCount: channelSubscribers,
    playCountText: playCountText,
  );
}

class YtMusicException implements Exception {
  const YtMusicException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Artista encontrado en la búsqueda de InnerTube: canal (`browseId` UC…),
/// nombre y miniatura. No es reproducible por sí mismo: para sonar se
/// busca el catálogo del artista por nombre (filtro Songs de YT Music).
class YtmArtist {
  const YtmArtist({
    required this.browseId,
    required this.name,
    this.thumbnailUrl,
    this.subscriberCount,
  });

  final String browseId;
  final String name;
  final String? thumbnailUrl;

  /// Suscriptores del canal (si la fila los traía). `null` = desconocido.
  final int? subscriberCount;
}

/// Detalle de un artista leído de su página de canal (`browse` de InnerTube):
/// top canciones y álbumes detectados en la página.
class YtmArtistDetail {
  const YtmArtistDetail({
    required this.browseId,
    required this.name,
    required this.tracks,
    required this.albums,
    this.thumbnailUrl,
    this.subscriberCount,
    this.songsParams,
    this.audienceText,
  });

  final String browseId;
  final String name;
  final String? thumbnailUrl;
  final int? subscriberCount;
  final List<YtMusicResult> tracks;
  final List<YtmAlbum> albums;

  /// `params` del tab de canciones detectado en la home: con él se hace una
  /// segunda lectura que trae las canciones con duración y reproducciones.
  final String? songsParams;

  /// "218M monthly audience" del header (métrica real de YT Music).
  final String? audienceText;
}

/// Créditos OFICIALES de una pista: secciones "Rol: nombres" del diálogo
/// "Song credits" de YT Music y/o del texto auto-generado de la descripción.
/// Solo se acepta la descripción que trae el marcador de auto-generado; las
/// descripciones custom del canal NO son créditos.
class YtmTrackCredits {
  const YtmTrackCredits({
    this.sections = const [],
    this.album,
    this.distributor,
  });

  /// Secciones de crédito, p. ej. "Performed by" → [Bad Bunny, ...].
  final List<YtmCreditSection> sections;
  final String? album;
  final String? distributor;

  bool get isEmpty => sections.isEmpty && album == null && distributor == null;
}

/// Una sección de créditos: rol ("Written by") y personas acreditadas.
class YtmCreditSection {
  const YtmCreditSection({required this.role, required this.names});

  final String role;
  final List<String> names;
}

/// Álbum detectado en la página del artista: playlistId reproducible (se
/// vuelve a leer con `fetchPlaylist`) + miniatura + tipo de lanzamiento
/// (álbum o single, del subtítulo de la card del canal).
class YtmAlbum {
  const YtmAlbum({
    required this.playlistId,
    required this.title,
    this.thumbnailUrl,
    this.year,
    this.isSingle = false,
  });

  final String playlistId;
  final String title;
  final String? thumbnailUrl;

  /// Año (cuando la fila lo trae).
  final String? year;

  /// true = single (subtítulo "Single"/"EP"), false = álbum.
  final bool isSingle;
}

/// Página de álbum leída con `fetchAlbumPage`: filas del tracklist (SIN
/// miniatura — la API no las trae) + portada/título del header de la
/// página, que el llamador propaga a cada fila.
class YtmAlbumPage {
  const YtmAlbumPage({
    required this.rows,
    this.coverUrl,
    this.title = '',
  });

  final List<YtMusicResult> rows;
  final String? coverUrl;
  final String title;
}

/// Public YouTube/YT Music playlist read via InnerTube browse.
class YtmPlaylist {
  const YtmPlaylist({
    required this.id,
    required this.name,
    required this.tracks,
  });

  final String id;
  final String name;

  final List<Track> tracks;
}

class InnerTubeAudioStream {
  const InnerTubeAudioStream({
    required this.client,
    this.url,
    this.extension = 'webm',
    this.hlsManifestUrl,
    this.hlsUserAgent,
    this.userAgent,
  });

  final String client;
  final String? url;
  final String extension;
  final String? hlsManifestUrl;
  final String? hlsUserAgent;
  final String? userAgent;
}

/// YouTube Music search via undocumented InnerTube API.
/// Returns songs with clean metadata. Fallback required on failure.
class YtMusicService {
  YtMusicService({http.Client? client}) : _client = client ?? http.Client();

  static const _endpoint = 'https://music.youtube.com/youtubei/v1/search';
  static const _browseEndpoint = 'https://music.youtube.com/youtubei/v1/browse';
  static const _nextEndpoint = 'https://music.youtube.com/youtubei/v1/next';
  static const _clientName = 'WEB_REMIX';
  // Tracks the current yt-dlp web_music version: stale versions get softer
  // results or outright rejection as the API evolves.
  static const _clientVersion = '1.20260707.12.00';

  static const _songsFilterParam = 'EgWKAQIIAWoKEAkQBRAKEAMQBA==';
  // Albums filter (YT Music search scope "Albums"): rows are albums, the
  // first column run carries the title + its browse navigation (MPREb_...).
  static const _albumsFilterParam = 'EgWKAQIoAWoKEAkQBRAKEAMQBA==';
  static final _clockRe = RegExp(r'^\d{1,2}:\d{2}(?::\d{2})?$');
  static final _ytListParamRe = RegExp(r'[?&]list=([A-Za-z0-9_-]+)');
  static final _ytBareIdRe = RegExp(r'^(PL|UU|OL|FL|RD|LL)[A-Za-z0-9_-]{10,}$');

  final http.Client _client;

  Map<String, Object> _context() => {
    'client': {
      'clientName': _clientName,
      'clientVersion': _clientVersion,
      'hl': 'en',
      'gl': 'US',
    },
  };

  Future<List<YtMusicResult>> search(String query, {int limit = 8}) async {
    if (query.trim().isEmpty) return const [];
    final body = jsonEncode({
      'context': _context(),
      'query': query,
      'params': _songsFilterParam,
    });
    http.Response res;
    try {
      res = await _client
          .post(
            Uri.parse('$_endpoint?prettyPrint=false'),
            headers: const {
              'Content-Type': 'application/json',
              'User-Agent': 'Mozilla/5.0',
              'X-YouTube-Client-Name': '67',
              'X-YouTube-Client-Version': _clientVersion,
            },
            body: body,
          )
  /// Respuesta de InnerTube. Bajado de 12s a 8s: en el pipeline nuevo
  /// InnerTube es el CAMINO PRINCIPAL de la búsqueda y yt-dlp (lento en
  /// Android) es el fallback — si InnerTube está colgado, esperar 12s antes
  /// de degradar convertía cada búsqueda en ~14s garantizados. Con 8s un
  /// fallo degrada rápido y la búsqueda sigue siendo usable.
          .timeout(const Duration(seconds: 8));
    } on TimeoutException {
      rethrow;
    } catch (e) {
      throw YtMusicException(e.toString());
    }
    if (res.statusCode != 200) {
      throw YtMusicException('http-${res.statusCode}');
    }
    Object? data;
    try {
      data = jsonDecode(utf8.decode(res.bodyBytes));
    } catch (_) {
      throw const YtMusicException('bad-json');
    }
    var results = parseResponse(data, limit);
    // Paginación: la primera página trae ~20 items y un token de
    // continuación (~0.7s por página). Sin esto, cualquier búsqueda de más
    // de 20 resultados caía SIEMPRE al fallback de yt-dlp (+8-10s de python
    // en Android) aunque InnerTube podía servir el resto.
    while (results.length < limit) {
      final token = _findSearchContinuation(data);
      if (token == null) break;
      http.Response pageRes;
      try {
        pageRes = await _client
            .post(
              Uri.parse('$_endpoint?prettyPrint=false'),
              headers: const {
                'Content-Type': 'application/json',
                'User-Agent': 'Mozilla/5.0',
                'X-YouTube-Client-Name': '67',
                'X-YouTube-Client-Version': _clientVersion,
              },
              body: jsonEncode({
                'context': _context(),
                'continuation': token,
              }),
            )
            .timeout(const Duration(seconds: 8));
      } catch (_) {
        break;
      }
      if (pageRes.statusCode != 200) break;
      Object? pageData;
      try {
        pageData = jsonDecode(utf8.decode(pageRes.bodyBytes));
      } catch (_) {
        break;
      }
      final before = results.length;
      results = [
        ...results,
        ...parseResponse(pageData, limit - results.length),
      ];
      // Página sin items nuevos: evita un bucle infinito con el mismo token.
      if (results.length == before) break;
      data = pageData;
    }
    return results;
  }

  /// Token de continuación del shelf de canciones (primera pag. y páginas
  /// siguientes: misma estructura `musicShelfRenderer.contuations`).
  static String? _findSearchContinuation(Object? node) {
    String? found;
    void walk(Object? n) {
      if (found != null || n == null) return;
      if (n is Map) {
        final shelf = n['musicShelfRenderer'];
        if (shelf is Map) {
          final conts = shelf['continuations'];
          if (conts is List && conts.isNotEmpty) {
            final data = conts.first;
            final token =
                (data is Map ? data['nextContinuationData'] as Map? : null)?['continuation'];
            if (token is String && token.isNotEmpty) {
              found = token;
              return;
            }
          }
        }
        n.values.forEach(walk);
      } else if (n is List) {
        for (final v in n) {
          walk(v);
        }
      }
    }

    walk(node);
    return found;
  }

  /// Búsqueda de ARTISTAS en InnerTube: misma query, SIN el filtro de
  /// canciones (`params`) — la respuesta general incluye las secciones
  /// "Top result" y "Artists" cuyos items navegan a canales (browseId
  /// `UC…`). Filtramos por eso: los items con videoId son canciones y se
  /// descartan.
  /// Errores → lista vacía (la búsqueda de canciones sigue funcionando).
  Future<List<YtmArtist>> searchArtists(String query, {int limit = 8}) async {
    if (query.trim().isEmpty) return const [];
    try {
      final body = jsonEncode({
        'context': _context(),
        'query': query,
        // sin 'params': búsqueda general (incluye artistas).
      });
      final res = await _client
          .post(
            Uri.parse('$_endpoint?prettyPrint=false'),
            headers: const {
              'Content-Type': 'application/json',
              'User-Agent': 'Mozilla/5.0',
              'X-YouTube-Client-Name': '67',
              'X-YouTube-Client-Version': _clientVersion,
            },
            body: body,
          )
          .timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) return const [];
      final data = jsonDecode(utf8.decode(res.bodyBytes));
      return parseArtists(data, limit);
    } catch (_) {
      return const [];
    }
  }

  /// Extrae artistas (browseId UC…) del árbol de respuesta general.
  static List<YtmArtist> parseArtists(Object? node, int limit) {
    final results = <YtmArtist>[];
    final seen = <String>{};

    void walk(Object? n) {
      if (results.length >= limit) return;
      if (n is Map) {
        final renderer = n['musicResponsiveListItemRenderer'];
        if (renderer is Map) {
          final a = artistFromListItem(renderer);
          if (a != null && seen.add(a.browseId)) results.add(a);
        }
        n.values.forEach(walk);
      } else if (n is List) {
        for (final v in n) {
          walk(v);
        }
      }
    }

    walk(node);
    if (results.length > limit) return results.sublist(0, limit);
    return results;
  }

  /// Página de canal de un artista (`browseId` UC…) vía InnerTube browse:
  /// nombre, avatar, suscriptores (del header o de una fila), top canciones
  /// y álbumes detectados en la página. El `params` opcional acota el tab
  /// (p. ej. canciones del artista); sin él, la home del canal.
  Future<YtmArtistDetail> fetchArtist(
    String browseId, {
    String? params,
  }) async {
    final body = jsonEncode({
      'context': _context(),
      'browseId': browseId,
      if (params != null) 'params': params,
    });
    http.Response res;
    try {
      res = await _client
          .post(
            Uri.parse('$_browseEndpoint?prettyPrint=false'),
            headers: const {
              'Content-Type': 'application/json',
              'User-Agent': 'Mozilla/5.0',
              'X-YouTube-Client-Name': '67',
              'X-YouTube-Client-Version': _clientVersion,
            },
            body: body,
          )
          .timeout(const Duration(seconds: 10));
    } on TimeoutException {
      rethrow;
    } catch (e) {
      throw YtMusicException(e.toString());
    }
    if (res.statusCode != 200) {
      throw YtMusicException('http-${res.statusCode}');
    }
    Object? data;
    try {
      data = jsonDecode(utf8.decode(res.bodyBytes));
    } catch (_) {
      throw const YtMusicException('bad-json');
    }
    return parseArtistPage(data, browseId);
  }

  /// Parsea la página de canal: nombre/avatar/suscriptores del header,
  /// filas de canciones y filas que navegan a playlists (álbumes/singles).
  static YtmArtistDetail parseArtistPage(Object? node, String browseId) {
    String? name;
    String? thumbUrl;
    String? audience;
    final tracks = <YtMusicResult>[];
    final seenTracks = <String>{};
    final albums = <YtmAlbum>[];
    final seenAlbums = <String>{};

    void walk(Object? n) {
      if (n is Map) {
        // Header del canal: nombre, avatar y suscriptores.
        final header = n['musicImmersiveHeaderRenderer'] as Map? ??
            n['musicVisualHeaderRenderer'] as Map?;
        if (header != null) {
          final title = header['title'];
          if (title is Map && title['runs'] is List) {
            final runs = (title['runs'] as List).whereType<Map>().toList();
            if (runs.isNotEmpty) {
              final t = runs.first['text'];
              if (t is String && t.trim().isNotEmpty && name == null) {
                name = t.trim();
              }
            }
          }
          // Avatar: el thumbnail del header es el BANNER (540×225); el
          // cuadrado 544×544 es el último de la lista. _bestSquareThumb lo
          // elige y _hiRes lo pide a 1200.
          thumbUrl ??= _bestSquareThumb(
            _thumbThumbs(header['thumbnail'] as Map?),
          );
          thumbUrl ??= _bestSquareThumb(
            _thumbThumbs(header['foregroundThumbnail'] as Map?),
          );
          // "218M monthly audience" / "audiencia mensual": la métrica que
          // YT Music muestra en el header (los "subscribers" ya no van ahí).
          final mlc = header['monthlyListenerCount'];
          if (mlc is Map && mlc['runs'] is List) {
            final runs = (mlc['runs'] as List).whereType<Map>().toList();
            if (runs.isNotEmpty) {
              final t = runs.first['text'];
              if (t is String && t.trim().isNotEmpty) {
                audience ??= t.trim();
              }
            }
          }
        }
        // Filas de lista: el shelf "Top songs" de la home del artista trae
        // las canciones populares CON REPRODUCCIONES ("2.2B plays") y
        // portada limpia de álbum.
        final renderer = n['musicResponsiveListItemRenderer'];
        if (renderer is Map) {
          final item = renderer;
          final r = resultFromListItem(item);
          // Las filas del shelf NO traen duración (el player la resuelve al
          // montar); el plays-text presente distingue una fila de canción
          // real de una fila de menú/otra cosa.
          if (r != null &&
              (r.durationSeconds != null || r.playCountText != null) &&
              seenTracks.add(r.videoId)) {
            tracks.add(
              YtMusicResult(
                videoId: r.videoId,
                title: r.title,
                artist: r.artist,
                durationSeconds: r.durationSeconds,
                // Portada a resolución alta (w1200) como el resto.
                thumbnailUrl: _hiRes(r.thumbnailUrl),
                channelId: r.channelId,
                channelSubscribers: r.channelSubscribers,
                playCountText: r.playCountText,
              ),
            );
          }
        }
        // Fila de álbum: navega a playlist VL… (o MPRE…), con año.
        final item = renderer is Map ? renderer : null;
        if (item != null) {
          final nav = item['navigationEndpoint'] as Map?;
          final bid = (nav?['browseEndpoint'] as Map?)?['browseId'] as String?;
          if (bid != null && (bid.startsWith('VL') || bid.startsWith('MPRE'))) {
            final plId = bid.startsWith('VL') ? bid.substring(2) : bid;
            final cols = (item['flexColumns'] as List?) ?? const [];
            String? title;
            String? year;
            if (cols.isNotEmpty) {
              final runs = _runsOf(cols.first as Map);
              if (runs.isNotEmpty && runs.first['text'] is String) {
                title = (runs.first['text'] as String).trim();
              }
            }
            if (cols.length > 1) {
              for (final r2 in _runsOf(cols[1] as Map)) {
                final t = (r2['text'] as String?)?.trim() ?? '';
                if (RegExp(r'^(19|20)\d{2}$').hasMatch(t)) year = t;
              }
            }
            if (title != null &&
                title.isNotEmpty &&
                seenAlbums.add(plId) &&
                albums.length < 24) {
              albums.add(
                YtmAlbum(
                  playlistId: plId,
                  title: title,
                  year: year,
                  thumbnailUrl: _hiRes(
                    _bestThumb(_thumbThumbs(item['thumbnail'] as Map?)),
                  ),
                ),
              );
            }
          }
        }
        // Tarjetas de los carruseles del home del artista ("Songs",
        // "Albums", "Singles"): WEB_REMIX usa musicTwoRowItemRenderer, no
        // filas de lista. Sin esto, el detalle sale vacío (solo nombre).
        // NOTA: aquí SOLO se recogen álbumes/singles. Las canciones vienen
        // del tab de canciones (fetchArtistSongs): los carruseles incluyen
        // la sección "Videos", cuyas miniaturas son de YouTube (con banner
        // de canal) — no sirven como portada de canción.
        final twoRow = n['musicTwoRowItemRenderer'];
        if (twoRow is Map) {
          final nav = twoRow['navigationEndpoint'] as Map?;
          final bid = (nav?['browseEndpoint'] as Map?)?['browseId'] as String?;
          final titleText = _firstRunText(twoRow['title'] as Map?);
          // SOLO MPREb_… son álbumes/singles reales. Los VL… que aparecen
          // en la home son mixes (RD…), playlists de usuarios (PL…) o
          // "Featured on" — no álbumes.
          if (bid is String && bid.startsWith('MPREb_') &&
              titleText != null) {
            final plId = bid;
            String? year;
            bool isSingle = false;
            final subtitle = twoRow['subtitle'];
            if (subtitle is Map && subtitle['runs'] is List) {
              for (final r in (subtitle['runs'] as List).whereType<Map>()) {
                final t = (r['text'] as String?)?.trim() ?? '';
                if (RegExp(r'^(19|20)\d{2}$').hasMatch(t)) {
                  year = t;
                } else if (t == 'Single' || t == 'EP') {
                  isSingle = true;
                }
              }
            }
            if (titleText.isNotEmpty &&
                seenAlbums.add(plId) &&
                albums.length < 24) {
              albums.add(
                YtmAlbum(
                  playlistId: plId,
                  title: titleText,
                  year: year,
                  isSingle: isSingle,
                  thumbnailUrl: _hiRes(
                    _bestThumb(_thumbThumbs(twoRow['thumbnailRenderer'] as Map?)),
                  ),
                ),
              );
            }
          }
        }
        n.values.forEach(walk);
      } else if (n is List) {
        for (final v in n) {
          walk(v);
        }
      }
    }

    walk(node);
    return YtmArtistDetail(
      browseId: browseId,
      name: name ?? '',
      thumbnailUrl: _hiRes(thumbUrl),
      audienceText: audience,
      tracks: tracks.take(6).toList(),
      albums: albums,
    );
  }

  /// Miniatura preferente para AVATARES: la última de la lista suele ser la
  /// cuadrada más grande (la primera es el banner ancho del header).
  static String? _bestSquareThumb(List? thumbs) {
    if (thumbs == null || thumbs.isEmpty) return null;
    return (thumbs.last['url'] as String?)?.toString();
  }

  /// Primer `text` de `holder.runs[0]` (títulos/subtítulos de tarjetas).
  static String? _firstRunText(Map? holder) {
    final runs = holder?['runs'];
    if (runs is! List || runs.isEmpty) return null;
    final t = (runs.first as Map)['text'];
    return t is String ? t.trim() : null;
  }

  /// Tab de CANCIONES del artista: `params` del musicCarouselShelfRenderer
  /// "Songs" → browse con filtro de canciones. Devuelve filas con duración
  /// Y REPRODUCCIONES ("1.2M plays") — portadas de álbum limpias y el
  /// número de vistas real por canción.
  /// AUTHORITATIVE channel for a track: the ANDROID player page for the
  /// videoId — the same source the app's OWN streaming uses — carries
  /// `videoDetails` with the uploader (`channelId` UC… + `author`). Exact:
  /// the track's owner is never guessed. The `next` page is kept only as a
  /// legacy fallback (current WEB_REMIX versions answer with an empty
  /// "Up next/Your Queue" and no channel). Returns (browseId, channelName)
  /// or null when the page has no channel.
  Future<(String, String)?> fetchTrackChannel(String videoId) async {
    if (videoId.trim().isEmpty) return null;
    Object? player;
    try {
      player = await _androidPlayerPage(videoId);
    } catch (_) {}
    final fromPlayer = parsePlayerChannel(player);
    if (fromPlayer != null) return fromPlayer;
    return _fetchNextChannel(videoId);
  }

  /// Single POST to the www.youtube.com player endpoint with the ANDROID
  /// client (same request as [getAndroidMuxedStreamUrl]): serves ANY video,
  /// not just the music catalog. Returns the decoded JSON or null.
  Future<Object?> _androidPlayerPage(String videoId) async {
    final body = jsonEncode({
      'videoId': videoId,
      'context': {
        'client': {
          'clientName': 'ANDROID',
          'clientVersion': _androidClientVersion,
          'androidSdkVersion': 30,
          'osName': 'Android',
          'osVersion': '11',
          'hl': 'en',
          'gl': 'US',
        },
      },
      'contentCheckOk': true,
      'racyCheckOk': true,
    });
    try {
      final res = await _client
          .post(
            Uri.parse(
              '$_wwwPlayerEndpoint?key=$_wwwPlayerApiKey&prettyPrint=false',
            ),
            headers: {
              'Content-Type': 'application/json',
              'User-Agent':
                  'com.google.android.youtube/$_androidClientVersion '
                      '(Linux; U; Android 11) gzip',
              'X-YouTube-Client-Name': '3',
              'X-YouTube-Client-Version': _androidClientVersion,
            },
            body: body,
          )
          .timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) return null;
      return jsonDecode(utf8.decode(res.bodyBytes));
    } catch (_) {
      return null;
    }
  }

  /// Uploader of a track extracted from a player response:
  /// `videoDetails.channelId` (UC…) + `videoDetails.author`. Auto-generated
  /// topic channels append " - Topic": stripped so the panel shows the real
  /// artist name.
  static (String, String)? parsePlayerChannel(Object? node) {
    if (node is! Map) return null;
    final vd = node['videoDetails'];
    if (vd is! Map) return null;
    final id = vd['channelId'];
    if (id is! String || !id.startsWith('UC')) return null;
    String? name = vd['author'];
    if (name != null) {
      const suffix = ' - Topic';
      if (name.endsWith(suffix)) {
        name = name.substring(0, name.length - suffix.length).trim();
      }
    }
    return (id, name ?? '');
  }

  /// Legacy fallback for the `next` page. Current WEB_REMIX versions return
  /// an empty "Up next/Your Queue" WITHOUT any channel; kept for the older
  /// responses that included `videoOwnerRenderer`.
  Future<(String, String)?> _fetchNextChannel(String videoId) async {
    if (videoId.trim().isEmpty) return null;
    final body = jsonEncode({
      'context': _context(),
      'videoId': videoId.trim(),
    });
    http.Response res;
    try {
      res = await _client
          .post(
            Uri.parse('$_nextEndpoint?prettyPrint=false'),
            headers: const {
              'Content-Type': 'application/json',
              'User-Agent': 'Mozilla/5.0',
              'X-YouTube-Client-Name': '67',
              'X-YouTube-Client-Version': _clientVersion,
            },
            body: body,
          )
          .timeout(const Duration(seconds: 8));
    } catch (_) {
      return null;
    }
    if (res.statusCode != 200) return null;
    Object? data;
    try {
      data = jsonDecode(utf8.decode(res.bodyBytes));
    } catch (_) {
      return null;
    }
    return parseNextChannel(data);
  }

  /// Legacy `next`-page channel extraction: `videoOwnerRenderer` (WEB
  /// client) or a `musicResponsiveHeaderRenderer` second subtitle entry
  /// navigating to a UC… channel. Not present in current WEB_REMIX `next`
  /// responses; kept for older ones.
  static (String, String)? parseNextChannel(Object? node) {
    String? channelId;
    String? channelName;

    void walk(Object? n) {
      if (channelId != null) return;
      if (n is Map) {
        // playerOverlayRenderer.videoDetails (older watch pages): exact
        // uploader without navigation lookups.
        final vd = n['videoDetails'];
        if (vd is Map) {
          final vdId = vd['channelId'];
          if (vdId is String && vdId.startsWith('UC')) {
            final auth = vd['author'];
            channelId = vdId;
            channelName = auth is String && auth.trim().isNotEmpty
                ? auth.replaceFirst(' - Topic', '').trim()
                : null;
            return;
          }
        }
        // The watch-next primary row: its owner navigation is exact.
        final owner = n['videoOwnerRenderer'] as Map?;
        if (owner != null) {
          final nav = owner['navigationEndpoint'] as Map?;
          final browse = nav?['browseEndpoint'] as Map?;
          final id = browse?['browseId'];
          if (id is String && id.startsWith('UC')) {
            final title = owner['title'] as Map?;
            final runs = title?['runs'];
            channelId = id;
            if (runs is List && runs.isNotEmpty && runs.first is Map) {
              channelName = (runs.first as Map)['text'] as String?;
            }
            return;
          }
        }
        // Fallback inside queue rows: menu "go to artist/channel".
        final flex = n['musicResponsiveHeaderRenderer'] as Map?;
        if (flex != null) {
          final sub = flex['secondSubtitle'] as Map?;
          final runs = sub?['runs'];
          if (runs is List) {
            for (final r in runs.whereType<Map>()) {
              final nav = r['navigationEndpoint'] as Map?;
              final browse = nav?['browseEndpoint'] as Map?;
              final id = browse?['browseId'];
              if (id is String && id.startsWith('UC')) {
                final text = r['text'];
                channelId = id;
                channelName = text is String ? text : null;
                return;
              }
            }
          }
        }
        n.values.forEach(walk);
      } else if (n is List) {
        for (final item in n) {
          walk(item);
          if (channelId != null) return;
        }
      }
    }

    walk(node);
    final id = channelId;
    if (id == null) return null;
    return (id, channelName ?? '');
  }

  /// Official credits for a track, two sources in order:
  /// 1. `browse MPTC<videoId>` — YT Music's own "Song credits" dialog
  ///    (structured role sections, present even on custom uploads).
  /// 2. `next` description panel — only when it carries the "Auto-generated
  ///    by YouTube" marker; custom channel descriptions are NOT credits.
  Future<YtmTrackCredits?> fetchTrackCredits(String videoId) async {
    final id = videoId.trim();
    if (id.isEmpty) return null;
    return await fetchTrackCreditsDialog(id) ??
        await fetchTrackCreditsDescription(id);
  }

  /// Source 1: the dedicated credits dialog (`browse MPTC<id>`, WEB_REMIX).
  Future<YtmTrackCredits?> fetchTrackCreditsDialog(String videoId) async {
    final body = jsonEncode({
      'context': _context(),
      'browseId': 'MPTC${videoId.trim()}',
    });
    http.Response res;
    try {
      res = await _client
          .post(
            Uri.parse('$_browseEndpoint?prettyPrint=false'),
            headers: const {
              'Content-Type': 'application/json',
              'User-Agent': 'Mozilla/5.0',
              'X-YouTube-Client-Name': '67',
              'X-YouTube-Client-Version': _clientVersion,
            },
            body: body,
          )
          .timeout(const Duration(seconds: 8));
    } catch (_) {
      return null;
    }
    if (res.statusCode != 200) return null;
    Object? data;
    try {
      data = jsonDecode(utf8.decode(res.bodyBytes));
    } catch (_) {
      return null;
    }
    return parseTrackCreditsDialog(data);
  }

  /// Source 2: auto-generated credits from the `next` (WEB) description.
  Future<YtmTrackCredits?> fetchTrackCreditsDescription(String videoId) async {
    final body = jsonEncode({
      'context': {
        'client': {
          'clientName': 'WEB',
          'clientVersion': '2.20250912.01.00',
          'hl': 'en',
          'gl': 'US',
        },
      },
      'videoId': videoId.trim(),
    });
    http.Response res;
    try {
      res = await _client
          .post(
            Uri.parse('$_nextEndpoint?prettyPrint=false'),
            headers: const {
              'Content-Type': 'application/json',
              'User-Agent': 'Mozilla/5.0 (X11; Linux x86_64)',
              'X-YouTube-Client-Name': '1',
              'X-YouTube-Client-Version': '2.20250912.01.00',
            },
            body: body,
          )
          .timeout(const Duration(seconds: 8));
    } catch (_) {
      return null;
    }
    if (res.statusCode != 200) return null;
    Object? data;
    try {
      data = jsonDecode(utf8.decode(res.bodyBytes));
    } catch (_) {
      return null;
    }
    return parseTrackCreditsDescription(data);
  }

  /// Source 1 parser: `browse MPTC<id>` returns the "Song credits" dialog
  /// with structured sections ("Performed by", "Written by"…) — every name
  /// run is one credit. Album/distributor are not part of this dialog.
  static YtmTrackCredits? parseTrackCreditsDialog(Object? node) {
    final sections = <String, List<String>>{};
    void walk(Object? n) {
      if (n is Map) {
        final dialog = n['dismissableDialogRenderer'] as Map?;
        final dialogSections = dialog?['sections'] as List?;
        if (dialogSections != null) {
          for (final s in dialogSections) {
            if (s is! Map) continue;
            final sec = s['dismissableDialogContentSectionRenderer'] as Map?;
            final role = ((sec?['title'] as Map?)?['runs'] as List?)
                ?.map((r) => (r as Map)['text'])
                .whereType<String>()
                .join()
                .trim();
            final names = ((sec?['subtitle'] as Map?)?['runs'] as List?)
                ?.map((r) => ((r as Map)['text'] as String?) ?? '')
                .map((t) => t.trim())
                .where((t) => t.isNotEmpty)
                .toList();
            if (role == null || role.isEmpty || names == null) continue;
            sections.putIfAbsent(role, () => []).addAll(names);
          }
          return;
        }
        n.values.forEach(walk);
      } else if (n is List) {
        for (final item in n) {
          walk(item);
        }
      }
    }

    walk(node);
    final credits = YtmTrackCredits(
      sections: [
        for (final e in sections.entries)
          YtmCreditSection(role: e.key, names: e.value.toSet().toList()),
      ],
    );
    return credits.isEmpty ? null : credits;
  }

  /// Source 2 parser: the `next` description panel, ACCEPTED ONLY when the
  /// text carries the "Auto-generated by YouTube" marker — custom channel
  /// descriptions (tour links, track listings, socials) are not credits.
  static YtmTrackCredits? parseTrackCreditsDescription(Object? node) {
    String? text;
    void walk(Object? n) {
      if (text != null) return;
      if (n is Map) {
        final body = n['expandableVideoDescriptionBodyRenderer'] as Map?;
        final attributed = body?['attributedDescriptionBodyText'] as Map?;
        final content = attributed?['content'];
        if (content is String && content.trim().isNotEmpty) {
          text = content;
          return;
        }
        n.values.forEach(walk);
      } else if (n is List) {
        for (final item in n) {
          walk(item);
          if (text != null) return;
        }
      }
    }

    walk(node);
    final raw = text;
    if (raw == null) return null;
    if (!RegExp('auto-generated by', caseSensitive: false).hasMatch(raw)) {
      return null;
    }

    String? distributor;
    String? album;
    final sections = <String, List<String>>{};
    void addNames(String role, List<String> names) {
      if (names.isNotEmpty) sections.putIfAbsent(role, () => []).addAll(names);
    }

    const distributorPrefix = 'provided to youtube by ';
    final roleLabelRe = RegExp("^[A-Za-z\u00C0-\u00FF0-9 .\u2019'-]+\$");

    for (final line in raw.split('\n')) {
      final l = line.trim();
      if (l.isEmpty) continue;
      final lower = l.toLowerCase();
      if (lower.startsWith(distributorPrefix)) {
        distributor = l.substring(distributorPrefix.length).trim();
        continue;
      }
      if (lower.startsWith('auto-generated by') ||
          lower.startsWith('released on:')) {
        continue;
      }
      if (l.startsWith('\u2117') || l.startsWith('\u00A9')) {
        continue; // ℗/© line: legal noise
      }
      if (l.contains(' \u00B7 ')) {
        final parts = l
            .split('\u00B7')
            .map((s) => s.trim())
            .where((s) => s.isNotEmpty)
            .toList();
        if (parts.length > 1) {
          // First slot is the track title — drop it, keep the people.
          addNames('Performed by', parts.sublist(1));
        }
        continue;
      }
      final idx = l.indexOf(':');
      if (idx > 0 && idx <= 32) {
        final role = l.substring(0, idx).trim();
        final value = l.substring(idx + 1).trim();
        if (role.isNotEmpty &&
            value.isNotEmpty &&
            roleLabelRe.hasMatch(role)) {
          final names = value
              .split(RegExp(r'\s*,\s*|\s+/\s+'))
              .where((s) => s.trim().isNotEmpty)
              .map((s) => s.trim())
              .toList();
          addNames(role, names);
          continue;
        }
      }
      album ??= l;
    }

    final credits = YtmTrackCredits(
      sections: [
        for (final e in sections.entries)
          YtmCreditSection(role: e.key, names: e.value.toSet().toList()),
      ],
      album: album,
      distributor: (distributor?.isNotEmpty ?? false) ? distributor : null,
    );
    return credits.isEmpty ? null : credits;
  }

  Future<List<YtMusicResult>> fetchArtistSongs(
    String browseId,
    String songsParams, {
    int limit = 6,
  }) async {
    final body = jsonEncode({
      'context': _context(),
      'browseId': browseId,
      'params': songsParams,
    });
    http.Response res;
    try {
      res = await _client
          .post(
            Uri.parse('$_browseEndpoint?prettyPrint=false'),
            headers: const {
              'Content-Type': 'application/json',
              'User-Agent': 'Mozilla/5.0',
              'X-YouTube-Client-Name': '67',
              'X-YouTube-Client-Version': _clientVersion,
            },
            body: body,
          )
          .timeout(const Duration(seconds: 10));
    } on TimeoutException {
      rethrow;
    } catch (e) {
      throw YtMusicException(e.toString());
    }
    if (res.statusCode != 200) {
      throw YtMusicException('http-${res.statusCode}');
    }
    Object? data;
    try {
      data = jsonDecode(utf8.decode(res.bodyBytes));
    } catch (_) {
      throw const YtMusicException('bad-json');
    }
    final results = <YtMusicResult>[];
    final seen = <String>{};
    void walk(Object? n) {
      if (results.length >= limit && n is! Map) return;
      if (n is Map) {
        final renderer = n['musicResponsiveListItemRenderer'];
        if (renderer is Map) {
          final r = resultFromListItem(renderer);
          if (r != null && r.durationSeconds != null && seen.add(r.videoId)) {
            results.add(r);
          }
        }
        n.values.forEach(walk);
      } else if (n is List) {
        for (final v in n) {
          walk(v);
        }
      }
    }

    walk(data);
    if (results.length > limit) return results.sublist(0, limit);
    return results;
  }

  /// Extrae el `params` del carrusel "Songs" de la home del artista: cada
  /// carrusel con botón "ver todo" navega al tab correspondiente del canal
  /// con su `params`. El de canciones es el ÚLTIMO carrusel cuyo
  /// navigationBrowseId apunta al PROPIO canal (UC…) en la home WEB_REMIX.
  static String? extractSongsParams(Object? node) {
    String? found;
    void walk(Object? n) {
      if (n is Map) {
        final shelf = n['musicCarouselShelfRenderer'];
        if (shelf is Map) {
          final header = shelf['header'];
          if (header is Map) {
            final basic =
                header['musicCarouselShelfBasicHeaderRenderer'] as Map? ??
                header;
            final nav = basic['navigationEndpoint'] as Map?;
            final bid = (nav?['browseEndpoint'] as Map?)?['browseId'];
            final params = (nav?['browseEndpoint'] as Map?)?['params'];
            if (bid is String &&
                bid.startsWith('UC') &&
                params is String &&
                params.isNotEmpty) {
              found = params; // el último de la home es el de canciones
            }
          }
        }
        n.values.forEach(walk);
      } else if (n is List) {
        for (final v in n) {
          walk(v);
        }
      }
    }

    walk(node);
    return found;
  }

  /// Sube la resolución de una miniatura de Google/YT (la mayor disponible
  /// en la página suele ser ~544px; a 1200 se ve nítida en cualquier tamaño).
  static String? _hiRes(String? url) {
    if (url == null || url.isEmpty) return null;
    return Track.hiResThumbnail(url) ?? url;
  }

  /// Miniatura más grande de una fila/lista de thumbnails.
  static String? _bestThumb(List? thumbs) {
    if (thumbs == null || thumbs.isEmpty) return null;
    Map best = thumbs.first;
    var bestW = (best['width'] as num?) ?? 0;
    for (final t in thumbs) {
      if (((t['width'] as num?) ?? 0) > bestW) {
        best = t;
        bestW = (t['width'] as num?) ?? 0;
      }
    }
    return best['url'] is String ? best['url'] as String : null;
  }

  /// `holder.musicThumbnailRenderer.thumbnail.thumbnails` con casts seguros
  /// por paso (sin cadenas de paren imposibles de mantener).
  static List? _thumbThumbs(Map? holder) {
    if (holder == null) return null;
    final renderer = holder['musicThumbnailRenderer'];
    if (renderer is! Map) return null;
    final thumb = renderer['thumbnail'];
    if (thumb is! Map) return null;
    final thumbs = thumb['thumbnails'];
    return thumbs is List ? thumbs : null;
  }

  /// "1.2M subscribers" → 1200000; null si no hay texto de suscriptores.
  static int? parseSubscribers(String text) {
    final m = RegExp(
      r'([\d.,]+)\s*([KMB])?\s*(?:subscribers|suscriptores|abonados|suscripciones)',
      caseSensitive: false,
    ).firstMatch(text);
    if (m == null) return null;
    final raw = m.group(1)!.replaceAll(',', '.');
    final num = double.tryParse(raw);
    if (num == null) return null;
    final scale = switch (m.group(2)?.toUpperCase()) {
      'K' => 1e3,
      'M' => 1e6,
      'B' => 1e9,
      _ => 1.0,
    };
    return (num * scale).round();
  }

  /// Runs de una columna flex del renderer (lista de Map con `text`).
  static List<Map> _runsOf(Map column) {
    final runs = (((column['musicResponsiveListItemFlexColumnRenderer'] as Map?)?['text']
                as Map?)?['runs']
            as List?)
        ?.whereType<Map>()
        .toList();
    return runs ?? const [];
  }

  /// Artist from a musicResponsiveListItemRenderer: channel navigation (`browseId` UC...) + name in the first column.
  static YtmArtist? artistFromListItem(Map item) {
    final nav = item['navigationEndpoint'] as Map?;
    final browse = nav?['browseEndpoint'] as Map?;
    final browseId = browse?['browseId'] as String?;
    if (browseId == null || !browseId.startsWith('UC')) return null;
    final columns = (item['flexColumns'] as List?) ?? const [];
    String? name;
    if (columns.isNotEmpty) {
      final runs =
          ((((columns[0] as Map?)?['musicResponsiveListItemFlexColumnRenderer']
                          as Map?)?['text']
                      as Map?)?['runs']
                  as List?)
              ?.whereType<Map>()
              .toList();
      if (runs != null && runs.isNotEmpty && runs.first['text'] is String) {
        name = (runs.first['text'] as String).trim();
      }
    }
    if (name == null || name.isEmpty) return null;
    final thumbUrl = _bestThumb(
      _thumbThumbs(item['thumbnail'] as Map?),
    );
    // Subscribers: text like "12.3M subscribers" in any column.
    int? subs;
    for (final col in (item['flexColumns'] as List?) ?? const []) {
      for (final r in _runsOf(col as Map)) {
        final t = (r['text'] as String?)?.trim() ?? '';
        subs ??= parseSubscribers(t);
      }
    }
    return YtmArtist(
      browseId: browseId,
      name: name,
      thumbnailUrl: thumbUrl,
      subscriberCount: subs,
    );
  }

  // Parse the InnerTube response by walking the tree for list item renderers.
  static List<YtMusicResult> parseResponse(Object? node, int limit) {
    final results = <YtMusicResult>[];
    final seen = <String>{};

    void walk(Object? n) {
      if (results.length >= limit && n is! Map) return;
      if (n is Map) {
        final renderer = n['musicResponsiveListItemRenderer'];
        if (renderer is Map) {
          final r = resultFromListItem(renderer);
          if (r != null && seen.add(r.videoId)) results.add(r);
        }
        n.values.forEach(walk);
      } else if (n is List) {
        for (final v in n) {
          walk(v);
        }
      }
    }

    walk(node);
    if (results.length > limit) {
      return results.sublist(0, limit);
    }
    return results;
  }

  // Extract result from a musicResponsiveListItemRenderer.
  static YtMusicResult? resultFromListItem(Map item) {
    final videoId =
        (item['playlistItemData'] as Map?)?['videoId'] as String? ??
        (((item['navigationEndpoint'] as Map?)?['watchEndpoint']
                as Map?)?['videoId']
            as String?);
    if (videoId == null || videoId.isEmpty) return null;
    final columns = (item['flexColumns'] as List?) ?? const [];
    String? title;
    var artist = '';
    int? seconds;
    int? subscribers;
    String? channelId;
    String? playCountText;
    // Thumbnail: pick the highest resolution available.
    final thumbUrl = _bestThumb(
      (((item['thumbnail'] as Map?)?['musicThumbnailRenderer'] as Map?)?['thumbnail']
              as Map?)?['thumbnails'] as List?,
    );
    for (var i = 0; i < columns.length; i++) {
      final runs = _runsOf(columns[i] as Map);
      if (runs.isEmpty) continue;
      final texts = [
        for (final r in runs)
          if (r['text'] is String) r['text'] as String,
      ];
      if (i == 0) {
        title = texts.isNotEmpty ? texts.first : null;
        continue;
      }
        for (final t in texts) {
        final trimmed = t.trim();
        if (_clockRe.hasMatch(trimmed)) {
          seconds ??= _parseClock(trimmed);
        } else if (trimmed.isNotEmpty && artist.isEmpty) {
          artist = trimmed.replaceAll(RegExp(r'\s*[•|]\s*$'), '').trim();
        }
        // The artist column may carry "Artist • 1.2M subscribers".
        subscribers ??= parseSubscribers(trimmed);
        // Play count of the row (artist songs tab): "1.2M plays" / "345K reproducciones".
        playCountText ??= _parsePlayCount(trimmed);
      }
    }
    // Artist channel: navigation of the FIRST run of the artist column
    // (in YT Music the name comes with a link to browseId UC...). Views/subs
    // ("1.2M views") do NOT carry a channel: only channels are accepted.
    for (var i = 1; i < columns.length && channelId == null; i++) {
      for (final r in _runsOf(columns[i] as Map)) {
        final nav = r['navigationEndpoint'] as Map?;
        final bid = (nav?['browseEndpoint'] as Map?)?['browseId'] as String?;
        if (bid != null && bid.startsWith('UC')) {
          channelId = bid;
          break;
        }
      }
    }
    if (subscribers == null && channelId != null) {
      subscribers = 0;
    }
    if (seconds == null) {
      final fixed = (item['fixedColumns'] as List?)?.whereType<Map>();
      for (final col in fixed ?? const <Map>[]) {
        final runs =
            ((((col['musicResponsiveListItemFixedColumnRenderer']
                            as Map?)?['text']
                        as Map?)?['runs']
                    as List?)
                ?.whereType<Map>()
                .toList());
        if (runs == null) continue;
        for (final r in runs) {
          final t = (r['text'] as String?)?.trim();
          if (t != null && _clockRe.hasMatch(t)) {
            seconds = _parseClock(t);
            break;
          }
        }
        if (seconds != null) break;
      }
    }
    if (title == null || title.trim().isEmpty) return null;
    return YtMusicResult(
      videoId: videoId,
      title: title.trim(),
      artist: artist,
      durationSeconds: seconds,
      thumbnailUrl: thumbUrl,
      channelId: channelId,
      channelSubscribers: subscribers,
      playCountText: playCountText,
    );
  }

  /// "1.2M plays" / "345K reproducciones" -> normalized text; null if not
  /// a play counter (duration, year, etc.).
  static String? _parsePlayCount(String text) {
    final m = RegExp(
      r'^([\d.,]+[KMB]?)\s+(?:plays|reproducciones|views|visualizaciones)$',
      caseSensitive: false,
    ).firstMatch(text.trim());
    return m == null ? null : text.trim();
  }

  // ── Álbumes ─────────────────────────────────────────────────────────

  /// Tracklist of an album by its browseId (`MPREb_...` album page or `VL...`/id playlist): browse + parseBrowsePage with continuation.
  /// NOTE: the id `MPREb_X` does NOT map to any `PL...` playlist: the only correct path is to browse the album page directly.
  ///
  /// IMPORTANTE (verified against the real API): the tracklist rows do NOT carry a thumbnail (only index/title/artist/duration/plays). The album cover lives ONLY in the page header (`musicResponsiveHeaderRenderer.thumbnail`) — it is returned separately in [YtmAlbumPage] so the caller can propagate it to each row.
  Future<YtmAlbumPage> fetchAlbumPage(String browseIdOrPlaylist) async {
    var id = browseIdOrPlaylist.trim();
    if (id.startsWith('VL')) id = id.substring(2);
    final tracks = <YtMusicResult>[];
    final seen = <String>{};
    String? continuation;
    String? coverUrl;
    String? title;
    for (var page = 0; page < 10 && tracks.length < 100; page++) {
      final body = jsonEncode({
        'context': _context(),
        if (continuation == null) 'browseId': id else 'continuation': continuation,
      });
      http.Response res;
      try {
        res = await _client
            .post(
              Uri.parse('$_browseEndpoint?prettyPrint=false'),
              headers: const {
                'Content-Type': 'application/json',
                'User-Agent': 'Mozilla/5.0',
                'X-YouTube-Client-Name': '67',
                'X-YouTube-Client-Version': _clientVersion,
              },
              body: body,
            )
            .timeout(const Duration(seconds: 12));
      } catch (e) {
        throw YtMusicException(e.toString());
      }
      if (res.statusCode != 200) {
        throw YtMusicException('http-${res.statusCode}');
      }
      Object? data;
      try {
        data = jsonDecode(utf8.decode(res.bodyBytes));
      } catch (_) {
        throw const YtMusicException('bad-json');
      }
      // Portada y título del header (solo la 1ª página los trae).
      coverUrl ??= _pageCoverUrl(data);
      title ??= _pageTitle(data);
      final parsed = parseBrowsePage(data);
      for (final r in parsed.$1) {
        if (seen.add(r.videoId)) tracks.add(r);
      }
      if (parsed.$2 == null || parsed.$1.isEmpty) break;
      continuation = parsed.$2;
    }
    return YtmAlbumPage(
      rows: tracks,
      coverUrl: coverUrl,
      title: title ?? '',
    );
  }

  /// Cover of an album page header (`musicResponsiveHeaderRenderer.thumbnail.musicThumbnailRenderer`).
  static String? _pageCoverUrl(Object? node) {
    String? found;
    void walk(Object? n) {
      if (found != null) return;
      if (n is Map) {
        final header = n['musicResponsiveHeaderRenderer'] as Map?;
        if (header != null) {
          final url = _bestThumb(_thumbThumbs(header['thumbnail'] as Map?));
          if (url != null) {
            found = url;
            return;
          }
        }
        for (final v in n.values) {
          walk(v);
        }
      } else if (n is List) {
        for (final v in n) {
          walk(v);
        }
      }
    }

    walk(node);
    return found;
  }

  /// Title of an album page header.
  static String? _pageTitle(Object? node) {
    String? found;
    void walk(Object? n) {
      if (found != null) return;
      if (n is Map) {
        final header = n['musicResponsiveHeaderRenderer'] as Map?;
        if (header != null) {
          final title = header['title'];
          if (title is Map) {
            final simple = title['simpleText'];
            if (simple is String && simple.trim().isNotEmpty) {
              found = simple.trim();
              return;
            }
            if (title['runs'] is List) {
              final runs = (title['runs'] as List).whereType<Map>().toList();
              if (runs.isNotEmpty && runs.first['text'] is String) {
                found = (runs.first['text'] as String).trim();
                return;
              }
            }
          }
        }
        for (final v in n.values) {
          walk(v);
        }
      } else if (n is List) {
        for (final v in n) {
          walk(v);
        }
      }
    }

    walk(node);
    return found;
  }

  // ── Playlists ───────────────────────────────────────────────────────

  static String? extractYoutubePlaylistId(String input) {
    final s = input.trim();
    if (s.isEmpty) return null;
    final param = _ytListParamRe.firstMatch(s);
    if (param != null) return param.group(1);
    if (_ytBareIdRe.hasMatch(s)) return s;
    return null;
  }

  // Reads a public YTM playlist via InnerTube browse (paginated).
  Future<YtmPlaylist> fetchPlaylist(
    String urlOrId, {
    int maxTracks = 2000,
  }) async {
    final id = extractYoutubePlaylistId(urlOrId);
    if (id == null) throw const YtMusicException('invalid-id');
    final tracks = <Track>[];
    final seen = <String>{};
    String? continuation;
    var name = '';
    for (var page = 0; page < 50 && tracks.length < maxTracks; page++) {
      final body = jsonEncode({
        'context': _context(),
        if (continuation == null)
          'browseId': 'VL$id'
        else
          'continuation': continuation,
      });
      http.Response res;
      try {
        res = await _client
            .post(
              Uri.parse('$_browseEndpoint?prettyPrint=false'),
              headers: const {
                'Content-Type': 'application/json',
                'User-Agent': 'Mozilla/5.0',
                'X-YouTube-Client-Name': '67',
                'X-YouTube-Client-Version': _clientVersion,
              },
              body: body,
            )
            .timeout(const Duration(seconds: 20));
      } on TimeoutException {
        rethrow;
      } catch (e) {
        throw YtMusicException(e.toString());
      }
      if (res.statusCode != 200) {
        throw YtMusicException('http-${res.statusCode}');
      }
      Object? data;
      try {
        data = jsonDecode(utf8.decode(res.bodyBytes));
      } catch (_) {
        throw const YtMusicException('bad-json');
      }
      final parsed = parseBrowsePage(data);
      name = name.isEmpty ? parsed.$3 : name;
      var added = 0;
      for (final r in parsed.$1) {
        if (seen.add(r.videoId)) {
          tracks.add(r.toTrack());
          added++;
        }
      }
      if (parsed.$2 == null || added == 0) break;
      continuation = parsed.$2;
    }
    if (tracks.isEmpty) throw const YtMusicException('empty');
    return YtmPlaylist(id: id, name: name, tracks: tracks);
  }

  // Parse a browse page: items + continuation token + header name.
  static (List<YtMusicResult>, String?, String) parseBrowsePage(Object? node) {
    final items = <YtMusicResult>[];
    final seen = <String>{};
    String? continuation;
    var name = '';

    void walk(Object? n) {
      if (n is Map) {
        final renderer = n['musicResponsiveListItemRenderer'];
        if (renderer is Map) {
          final r = resultFromListItem(renderer);
          if (r != null && seen.add(r.videoId)) items.add(r);
        }
        if (continuation == null) {
          final cont =
              (n['continuationItemRenderer'] as Map?)?['continuationEndpoint']
                  as Map?;
          final token =
              ((cont?['continuationCommand'] as Map?)?['token']) as String?;
          if (token != null && token.isNotEmpty) continuation = token;
        }
        for (final headerKey in const [
          'musicResponsiveHeaderRenderer',
          'playlistHeaderRenderer',
        ]) {
          if (name.isEmpty && n[headerKey] is Map) {
            final header = n[headerKey] as Map;
            final title = header['title'];
            if (title is Map) {
              final simple = title['simpleText'];
              if (simple is String && simple.trim().isNotEmpty) {
                name = simple.trim();
              } else if (title['runs'] is List) {
                final runs = (title['runs'] as List).whereType<Map>().toList();
                if (runs.isNotEmpty && runs.first['text'] is String) {
                  final text = runs.first['text'] as String;
                  if (text.trim().isNotEmpty) name = text.trim();
                }
              }
            }
          }
        }
        n.values.forEach(walk);
      } else if (n is List) {
        for (final v in n) {
          walk(v);
        }
      }
    }

    walk(node);
    return (items, continuation, name);
  }

  /// Weekly trending songs (YT Music "Charts" page, browseId `FEmusic_charts`):
  /// reads the "Trending 20 <country>" chart playlist and returns its tracks.
  /// Two InnerTube requests (charts → VL playlist). Fault-tolerant: any error
  /// or empty chart -> empty list (the home section just hides).
  Future<List<Track>> fetchWeeklyTrending({int limit = 14}) async {
    try {
      final res = await _client
          .post(
            Uri.parse('$_browseEndpoint?prettyPrint=false'),
            headers: const {
              'Content-Type': 'application/json',
              'User-Agent': 'Mozilla/5.0',
              'X-YouTube-Client-Name': '67',
              'X-YouTube-Client-Version': _clientVersion,
            },
            body: jsonEncode({
              'context': _context(),
              'browseId': 'FEmusic_charts',
            }),
          )
          .timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) return const [];
      final Object? data;
      try {
        data = jsonDecode(utf8.decode(res.bodyBytes));
      } catch (_) {
        return const [];
      }
      // Trending playlist id: navigation of the "Video charts" carousel rows
      // (browseId VLOLAK5uy_…, pageType MUSIC_PAGE_TYPE_PLAYLIST).
      String? playlistId;
      void findTrendingPlaylist(Object? n) {
        if (playlistId != null) return;
        if (n is Map) {
          final renderer = n['musicTwoRowItemRenderer'];
          if (renderer is Map) {
            final title = _runsOf({
              'musicResponsiveListItemFlexColumnRenderer': {
                'text': renderer['title'],
              },
            }).fold('', (acc, r) => '$acc${r['text'] ?? ''}');
            final nav =
                (renderer['navigationEndpoint'] as Map?)?['browseEndpoint']
                    as Map?;
            final id = nav?['browseId'] as String?;
            if (id != null &&
                id.startsWith('VL') &&
                title.toLowerCase().contains('trending')) {
              playlistId = id.substring(2);
            }
          }
          n.values.forEach(findTrendingPlaylist);
        } else if (n is List) {
          for (final v in n) {
            findTrendingPlaylist(v);
          }
        }
      }

      findTrendingPlaylist(data);
      if (playlistId == null) return const [];
      final pl = await fetchPlaylist(playlistId!, maxTracks: limit);
      return pl.tracks.take(limit).toList();
    } catch (_) {
      return const [];
    }
  }

  /// Album search (YT Music "Albums" scope): returns the first [limit]
  /// albums matching [query]. The row's thumbnail IS the album cover and its
  /// artist-column navigation carries the MPREb_ browse id. Fault-tolerant:
  /// any error -> empty list (the home section just hides).
  Future<List<YtmAlbum>> searchAlbums(String query, {int limit = 8}) async {
    if (query.trim().isEmpty) return const [];
    final body = jsonEncode({
      'context': _context(),
      'query': query.trim(),
      'params': _albumsFilterParam,
    });
    http.Response res;
    try {
      res = await _client
          .post(
            Uri.parse('$_endpoint?prettyPrint=false'),
            headers: const {
              'Content-Type': 'application/json',
              'User-Agent': 'Mozilla/5.0',
              'X-YouTube-Client-Name': '67',
              'X-YouTube-Client-Version': _clientVersion,
            },
            body: body,
          )
          .timeout(const Duration(seconds: 8));
    } catch (_) {
      return const [];
    }
    if (res.statusCode != 200) return const [];
    Object? data;
    try {
      data = jsonDecode(utf8.decode(res.bodyBytes));
    } catch (_) {
      return const [];
    }
    final albums = <YtmAlbum>[];
    final seen = <String>{};
    void walk(Object? n) {
      if (albums.length >= limit) return;
      if (n is Map) {
        final renderer = n['musicResponsiveListItemRenderer'];
        if (renderer is Map) {
          final album = _albumFromListItem(renderer);
          if (album != null && seen.add(album.playlistId)) albums.add(album);
        }
        n.values.forEach(walk);
      } else if (n is List) {
        for (final v in n) {
          walk(v);
        }
      }
    }

    walk(data);
    if (albums.length > limit) return albums.sublist(0, limit);
    return albums;
  }

  /// Album row from an albums-scope search item: the title navigation points
  /// to the album page (MPREb_...), the thumbnail is the cover and the
  /// second column is "Artist • Year" (or "Single • Year").
  static YtmAlbum? _albumFromListItem(Map item) {
    final columns = (item['flexColumns'] as List?) ?? const [];
    String? title;
    var subtitle = '';
    String? browseId;
    final thumbUrl = _bestThumb(
      (((item['thumbnail'] as Map?)?['musicThumbnailRenderer'] as Map?)?['thumbnail']
              as Map?)?['thumbnails'] as List?,
    );
    for (var i = 0; i < columns.length; i++) {
      final runs = _runsOf(columns[i] as Map);
      if (runs.isEmpty) continue;
      if (i == 0) {
        final nav =
            (runs.first['navigationEndpoint'] as Map?)?['browseEndpoint']
                as Map?;
        browseId = nav?['browseId'] as String?;
        final texts = [
          for (final r in runs)
            if (r['text'] is String) r['text'] as String,
        ];
        title = texts.isNotEmpty ? texts.first : null;
        continue;
      }
      if (subtitle.isEmpty) {
        final texts = [
          for (final r in runs)
            if (r['text'] is String) r['text'] as String,
        ];
        subtitle = texts.join(' ').trim();
      }
    }
    if (browseId == null ||
        !browseId.startsWith('MPREb_') ||
        title == null ||
        title.trim().isEmpty) {
      return null;
    }
    final lower = subtitle.toLowerCase();
    return YtmAlbum(
      playlistId: browseId,
      title: title.trim(),
      thumbnailUrl: thumbUrl,
      year: subtitle.isEmpty ? null : subtitle,
      isSingle: lower.contains('single') || lower.contains('ep'),
    );
  }

  static int _parseClock(String s) {
    final parts = s.split(':').map((p) => int.tryParse(p) ?? 0).toList();
    var seconds = 0;
    for (final p in parts) {
      seconds = seconds * 60 + p;
    }
    return seconds;
  }

  /// Fetches audio stream URLs from InnerTube player endpoint.
  /// Returns the URL of the best available adaptive audio format.
  /// Used on Android where yt-dlp may not work.
  static const _playerEndpoint = 'https://music.youtube.com/youtubei/v1/player';
  static const _playerApiKey = 'AIzaSyA8eiZmM1FaDVjRy-df2KTyQ_vz_yYM39w';

  // www.youtube.com player (ANDROID client): serves ANY video (music
  // endpoint rejects non-catalog ones) and muxed formats. WITHOUT the API
  // key the endpoint answers 400 "Precondition check failed".
  static const _wwwPlayerEndpoint =
      'https://www.youtube.com/youtubei/v1/player';
  static const _wwwPlayerApiKey = 'AIzaSyAO_FJ2SlqU8Q4STEHLGCilw_Y9_11qcW8';

  Future<String?> getAudioStreamUrl(String videoId) async {
    final body = jsonEncode({
      'videoId': videoId,
      'context': _context(),
      'params': 'CgIQBg==',
    });
    http.Response res;
    try {
      res = await _client
          .post(
            Uri.parse(
              '$_playerEndpoint?key=$_playerApiKey&prettyPrint=false',
            ),
            headers: const {
              'Content-Type': 'application/json',
              'User-Agent': 'Mozilla/5.0',
              'X-YouTube-Client-Name': '67',
              'X-YouTube-Client-Version': '1.20260707.12.00',
            },
            body: body,
          )
          .timeout(const Duration(seconds: 10));
    } catch (_) {
      return null;
    }
    if (res.statusCode != 200) {
      debugPrint('[innertube] player HTTP ${res.statusCode}');
      return null;
    }
    final Map<String, dynamic> data;
    try {
      data = jsonDecode(utf8.decode(res.bodyBytes));
    } catch (_) {
      return null;
    }
    final status = data['playabilityStatus']?['status'];
    final reason = data['playabilityStatus']?['reason'] ?? '';
    debugPrint('[innertube] player status=$status reason=$reason');
    if (status != 'OK') return null;
    final streamingData = data['streamingData'];
    if (streamingData == null) return null;
    // Prefer adaptive audio-only formats (lower bitrate first for smaller files).
    final adaptive = streamingData['adaptiveFormats'] as List<dynamic>? ?? [];
    for (final fmt in adaptive) {
      if (fmt is! Map<String, dynamic>) continue;
      final mimeType = fmt['mimeType'] as String? ?? '';
      if (!mimeType.startsWith('audio/')) continue;
      final url = fmt['url'] as String?;
      if (url != null && url.isNotEmpty) return url;
    }
    // Fallback: combined formats
    final formats = streamingData['formats'] as List<dynamic>? ?? [];
    for (final fmt in formats) {
      if (fmt is! Map<String, dynamic>) continue;
      final url = fmt['url'] as String?;
      if (url != null && url.isNotEmpty) return url;
    }
    return null;
  }

  /// Like [getAudioStreamUrl] but returns the MUXED (combined video+audio)
  /// format URL when available. Audio-only formats are PO-token gated
  /// (googlevideo answers 403); muxed formats have historically not been.
  /// Returns null if the track has no muxed format or the URL is absent.
  Future<String?> getMuxedStreamUrl(String videoId) async {
    final body = jsonEncode({
      'videoId': videoId,
      'context': _context(),
      'params': 'CgIQBg==',
    });
    http.Response res;
    try {
      res = await _client
          .post(
            Uri.parse(
              '$_playerEndpoint?key=$_playerApiKey&prettyPrint=false',
            ),
            headers: const {
              'Content-Type': 'application/json',
              'User-Agent': 'Mozilla/5.0',
              'X-YouTube-Client-Name': '67',
              'X-YouTube-Client-Version': '1.20260707.12.00',
            },
            body: body,
          )
          .timeout(const Duration(seconds: 10));
    } catch (_) {
      return null;
    }
    if (res.statusCode != 200) return null;
    final Map<String, dynamic> data;
    try {
      data = jsonDecode(utf8.decode(res.bodyBytes));
    } catch (_) {
      return null;
    }
    if (data['playabilityStatus']?['status'] != 'OK') return null;
    final streamingData = data['streamingData'];
    if (streamingData == null) return null;
    // Muxed formats live in `formats` (itag 18 = 360p mp4, itag 22 = 720p).
    final formats = streamingData['formats'] as List<dynamic>? ?? [];
    for (final fmt in formats) {
      if (fmt is! Map<String, dynamic>) continue;
      final url = fmt['url'] as String?;
      if (url != null && url.isNotEmpty) return url;
    }
    return null;
  }

  /// MUXED stream URL from the ANDROID player client on
  /// www.youtube.com (NOT music.youtube). Unlike WEB_REMIX/music — which
  /// rejects non-catalog videos with "This video is unavailable" — the
  /// ANDROID client serves ANY YouTube video, returns muxed formats (itag
  /// 18/22) with plain URLs and is not PO-token gated. One HTTPS POST,
  /// ~300ms: this is the first-play fast path (vs ~9s yt-dlp python boot).
  ///
  /// The clientVersion MUST track the current YouTube app: stale versions
  /// answer 400 "Precondition check failed" on EVERY call (verified live —
  /// 19.09.37 was rejected, 21.26.364 works). If this path starts failing
  /// with 400 again, bump the version strings below.
  static const _androidClientVersion = '21.26.364';
  Future<String?> getAndroidMuxedStreamUrl(String videoId) async {
    final body = jsonEncode({
      'videoId': videoId,
      'context': {
        'client': {
          'clientName': 'ANDROID',
          'clientVersion': _androidClientVersion,
          'androidSdkVersion': 30,
          'osName': 'Android',
          'osVersion': '11',
          'hl': 'en',
          'gl': 'US',
        },
      },
      'contentCheckOk': true,
      'racyCheckOk': true,
    });
    http.Response res;
    try {
      res = await _client
          .post(
            Uri.parse(
              '$_wwwPlayerEndpoint?key=$_wwwPlayerApiKey&prettyPrint=false',
            ),
            headers: const {
              'Content-Type': 'application/json',
              'User-Agent':
                  'com.google.android.youtube/$_androidClientVersion (Linux; U; Android 11) gzip',
              'X-YouTube-Client-Name': '3',
              'X-YouTube-Client-Version': _androidClientVersion,
            },
            body: body,
          )
          .timeout(const Duration(seconds: 8));
    } catch (_) {
      return null;
    }
    if (res.statusCode != 200) {
      debugPrint('[innertube-android] HTTP ${res.statusCode}');
      return null;
    }
    final Map<String, dynamic> data;
    try {
      data = jsonDecode(utf8.decode(res.bodyBytes));
    } catch (_) {
      return null;
    }
    final status = data['playabilityStatus']?['status'];
    if (status != 'OK') {
      debugPrint(
        '[innertube-android] status=$status '
        'reason=${data['playabilityStatus']?['reason']}',
      );
      return null;
    }
    final streamingData = data['streamingData'];
    if (streamingData == null) {
      debugPrint('[innertube-android] sin streamingData');
      return null;
    }
    // Muxed formats: prefer itag 18 (mp4 360p, aac ~128k), then 22.
    final formats = streamingData['formats'] as List<dynamic>? ?? [];
    String? any;
    for (final fmt in formats) {
      if (fmt is! Map<String, dynamic>) continue;
      final url = fmt['url'] as String?;
      if (url == null || url.isEmpty) {
        debugPrint('[innertube-android] itag ${fmt['itag']} CIPHER');
        continue;
      }
      if (fmt['itag'] == 18) return url;
      any ??= url;
    }
    return any;
  }

  static const _iosProducerClientVersion = '0.147.945';
  static const _iosProducerUserAgent =
      'com.google.ios.youtubeproducer/0.147.945 '
      '(iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)';

  Future<String?> getIosProducerAudioStreamUrl(String videoId) async =>
      (await resolveIosProducerAudio(videoId))?.url;

  Future<InnerTubeAudioStream?> resolveIosProducerAudio(String videoId) async {
    final body = jsonEncode({
      'videoId': videoId,
      'context': {
        'client': {
          'clientName': 'IOS_PRODUCER',
          'clientVersion': _iosProducerClientVersion,
          'deviceMake': 'Apple',
          'deviceModel': 'iPhone16,2',
          'userAgent': _iosProducerUserAgent,
          'osName': 'iPhone',
          'osVersion': '18.3.2.22D82',
          'hl': 'en',
          'gl': 'US',
        },
      },
      'contentCheckOk': true,
      'racyCheckOk': true,
    });
    http.Response res;
    try {
      res = await _client
          .post(
            Uri.parse('$_wwwPlayerEndpoint?prettyPrint=false'),
            headers: const {
              'Content-Type': 'application/json',
              'User-Agent': _iosProducerUserAgent,
              'X-YouTube-Client-Name': '92',
              'X-YouTube-Client-Version': _iosProducerClientVersion,
              'Origin': 'https://www.youtube.com',
            },
            body: body,
          )
          .timeout(const Duration(seconds: 8));
    } catch (_) {
      return null;
    }
    if (res.statusCode != 200) {
      debugPrint('[innertube-ios] HTTP ${res.statusCode}');
      return null;
    }
    final Map<String, dynamic> data;
    try {
      data = jsonDecode(utf8.decode(res.bodyBytes));
    } catch (_) {
      return null;
    }
    final status = data['playabilityStatus']?['status'];
    if (status != 'OK') {
      debugPrint(
        '[innertube-ios] status=$status '
        'reason=${data['playabilityStatus']?['reason']}',
      );
      return null;
    }
    final streamingData = data['streamingData'];
    if (streamingData is! Map<String, dynamic>) return null;
    final audio = _bestAdaptiveAudio(streamingData, const [140, 139]);
    final hls = streamingData['hlsManifestUrl'] as String?;
    if (audio == null && (hls == null || hls.isEmpty)) return null;
    return InnerTubeAudioStream(
      client: 'IOS_PRODUCER',
      url: audio?.url,
      extension: audio?.extension ?? 'm4a',
      hlsManifestUrl: hls,
      hlsUserAgent: _iosProducerUserAgent,
      userAgent: _iosProducerUserAgent,
    );
  }

  static const _visionOsClientVersion = '1.02';
  static const _visionOsUserAgent =
      'Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) '
      'AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15';
  static String? _visionVisitorData;
  static DateTime? _visionVisitorAt;
  static Future<String?>? _visionVisitorInflight;

  Future<InnerTubeAudioStream?> resolveVisionOsAudio(String videoId) async {
    final visitor = await _visionOsVisitorData();
    final client = <String, String>{
      'clientName': 'VISIONOS',
      'clientVersion': _visionOsClientVersion,
      'deviceMake': 'Apple',
      'deviceModel': 'RealityDevice17,1',
      'userAgent': _visionOsUserAgent,
      'osName': 'visionOS',
      'osVersion': '26.5.23O471',
      'hl': 'en',
      'gl': 'US',
    };
    if (visitor != null) client['visitorData'] = visitor;
    final body = jsonEncode({
      'videoId': videoId,
      'context': {'client': client},
      'contentCheckOk': true,
      'racyCheckOk': true,
    });
    final headers = <String, String>{
      'Content-Type': 'application/json',
      'User-Agent': _visionOsUserAgent,
      'X-YouTube-Client-Name': '101',
      'X-YouTube-Client-Version': _visionOsClientVersion,
      'Origin': 'https://www.youtube.com',
    };
    if (visitor != null) headers['X-Goog-Visitor-Id'] = visitor;
    http.Response res;
    try {
      res = await _client
          .post(
            Uri.parse('$_wwwPlayerEndpoint?prettyPrint=false'),
            headers: headers,
            body: body,
          )
          .timeout(const Duration(seconds: 8));
    } catch (_) {
      return null;
    }
    if (res.statusCode != 200) {
      debugPrint('[innertube-visionos] HTTP ${res.statusCode}');
      return null;
    }
    final Map<String, dynamic> data;
    try {
      data = jsonDecode(utf8.decode(res.bodyBytes));
    } catch (_) {
      return null;
    }
    final status = data['playabilityStatus']?['status'];
    if (status != 'OK') {
      debugPrint(
        '[innertube-visionos] status=$status '
        'reason=${data['playabilityStatus']?['reason']}',
      );
      return null;
    }
    final streamingData = data['streamingData'];
    if (streamingData is! Map<String, dynamic>) return null;
    final audio = _bestAdaptiveAudio(streamingData, const [251, 140, 139]);
    final hls = streamingData['hlsManifestUrl'] as String?;
    if (audio == null && (hls == null || hls.isEmpty)) return null;
    return InnerTubeAudioStream(
      client: 'VISIONOS',
      url: audio?.url,
      extension: audio?.extension ?? 'webm',
      hlsManifestUrl: hls,
      hlsUserAgent: _visionOsUserAgent,
      userAgent: _visionOsUserAgent,
    );
  }

  Future<String?> _visionOsVisitorData() async {
    final cached = _visionVisitorData;
    final at = _visionVisitorAt;
    if (cached != null &&
        at != null &&
        DateTime.now().difference(at) < const Duration(minutes: 10)) {
      return cached;
    }
    final inflight = _visionVisitorInflight;
    if (inflight != null) return inflight;
    final f = _fetchVisionOsVisitorData();
    _visionVisitorInflight = f;
    try {
      return await f;
    } finally {
      if (identical(_visionVisitorInflight, f)) {
        _visionVisitorInflight = null;
      }
    }
  }

  Future<String?> _fetchVisionOsVisitorData() async {
    try {
      final res = await _client
          .get(
            Uri.parse('https://music.youtube.com/'),
            headers: const {'User-Agent': _visionOsUserAgent},
          )
          .timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) return null;
      final match = RegExp(
        r'"VISITOR_DATA":"([^"]+)"',
      ).firstMatch(utf8.decode(res.bodyBytes));
      final value = match?.group(1);
      if (value == null || value.isEmpty) return null;
      _visionVisitorData = value;
      _visionVisitorAt = DateTime.now();
      return value;
    } catch (_) {
      return null;
    }
  }

  static ({String url, String extension})? _bestAdaptiveAudio(
    Map<String, dynamic> streamingData,
    List<int> preferredItags,
  ) {
    final adaptive = streamingData['adaptiveFormats'] as List<dynamic>? ?? [];
    for (final itag in preferredItags) {
      for (final raw in adaptive) {
        if (raw is! Map<String, dynamic>) continue;
        if (raw['itag'] != itag) continue;
        final mime = raw['mimeType'] as String? ?? '';
        final url = raw['url'] as String?;
        if (!mime.startsWith('audio/') || url == null || url.isEmpty) continue;
        return (url: url, extension: _audioExtension(mime));
      }
    }
    for (final raw in adaptive) {
      if (raw is! Map<String, dynamic>) continue;
      final mime = raw['mimeType'] as String? ?? '';
      final url = raw['url'] as String?;
      if (!mime.startsWith('audio/') || url == null || url.isEmpty) continue;
      return (url: url, extension: _audioExtension(mime));
    }
    return null;
  }

  static String _audioExtension(String mime) =>
      mime.contains('webm') ? 'webm' : 'm4a';

  void close() => _client.close();
}
