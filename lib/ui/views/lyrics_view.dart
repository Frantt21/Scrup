import 'dart:async';
import 'dart:io' show File, Platform;
import 'dart:typed_data' show Uint8List;
import 'dart:ui' as ui;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/scheduler.dart' show Ticker;
import 'package:flutter/services.dart'
    show FilteringTextInputFormatter, MethodChannel, PlatformException;
import 'package:provider/provider.dart';

import '../../core/binaries.dart';
import '../../core/lyrics_search_result.dart';
import '../../core/track.dart';
import '../../core/app_log.dart';
import '../../core/synced_lyrics.dart';
import '../../l10n/generated/app_localizations.dart';
import '../../services/audio_cache_service.dart';
import '../../services/artwork_palette_service.dart';
import '../widgets/scrup_toasts.dart';
import '../../services/lyrics_service.dart';
import '../../services/player_service.dart';
import '../../services/settings_store.dart';
import '../../services/silence_skip_service.dart';
import '../theme_controller.dart';
import '../widgets/cover_image.dart';
import '../widgets/lyrics_display.dart';
import '../widgets/player_bar.dart'
    show kPlayerClearance, mobileScrollClearance;

/// Synced lyrics view with auto-scroll, karaoke sweep, tap-to-seek and manual search/sync.
class LyricsView extends StatefulWidget {
  final bool embedded;

  /// Fuerza tinta blanca en las letras (fondo negro del fullscreen con
  /// espectro), independientemente de la luminancia del acento.
  final bool forceWhiteLyrics;

  /// Notifier opcional donde el view publica QUÉ acciones están disponibles
  /// (subconjunto de las claves de [activeActions], sin las nulas). Lo usa el
  /// header del sheet de Android para habilitar sus botones: publicar por
  /// notifier (fuera del build) es fiable, a diferencia de leer el mapa
  /// estático durante el build de un hermano.
  final ValueNotifier<Set<String>>? actionsNotifier;

  const LyricsView({
    super.key,
    this.embedded = false,
    this.actionsNotifier,
    this.forceWhiteLyrics = false,
  });

  /// Static bridge for the lyrics sheet header (Android): the sheet calls these actions WITHOUT duplicating dialogs/state. The ACTIVE view fills the map on each build (callbacks with live state) and clears it on dispose. No GlobalObjectKey: 2 instances can coexist mounted (lyrics page + sheet) and the duplicate key breaks.
  static final Map<String, VoidCallback?> activeActions = {};

  /// Notified whenever [activeActions] changes (view builds / disposes).
  /// The sheet header listens so its buttons re-enable even though the view
  /// registers AFTER the header builds in the same frame (map reads stale
  /// during the header's own build otherwise).
  static final ValueNotifier<int> actionsVersion = ValueNotifier(0);

  @override
  State<LyricsView> createState() => _LyricsViewState();
}

class _LyricsViewState extends State<LyricsView>
    with SingleTickerProviderStateMixin {
  Track? _track;
  SyncedLyrics? _lyrics;
  bool _loading = false;

  final ValueNotifier<Duration> _position = ValueNotifier(Duration.zero);
  final ValueNotifier<Duration> _duration = ValueNotifier(Duration.zero);

  // Position interpolation for smooth sweep (player stream is throttled).
  late final Ticker _smoothingTick;
  Duration _smoothBasePosition = Duration.zero;
  DateTime _smoothBaseAt = DateTime.now();
  Duration _pendingDrift = Duration.zero;
  DateTime? _lastSmoothTickAt;
  bool _playing = false;

  // Single sync offset root (manual + SponsorBlock intro absorbed).
  Duration _lyricsOffset = Duration.zero;
  late final SilenceSkipService _silenceSkip;

  bool _sweepEnabled = false;

  bool _actionsHovered = false;

  /// nº de diálogos de letras abiertos (buscar/sync/share): mientras haya,
  /// los botones de acciones se OCULTAN aunque el puntero siga sobre ellos
  /// (en Android el MouseRegion queda "pegado" tras abrir un diálogo y los
  /// botones flotaban sobre él). El hover real se encarga de lo demás.
  int _openDialogs = 0;

  StreamSubscription<Track?>? _trackSub;
  StreamSubscription<Duration>? _positionSub;
  StreamSubscription<Duration?>? _durationSub;
  StreamSubscription<bool>? _playingSub;

  late final PlayerService _player;

  int _fetchToken = 0;

  /// Clave título/artista de las letras en curso (evita refetch en
  /// republicaciones del mismo tema).
  String? _fetchKey;

  /// Adopta [t] como pista de letras vigente: la muestra y lanza su fetch
  /// si su título/artista cambió. Los metadatos (título/artista) se conocen
  /// en cuanto la pista entra en PREPARACIÓN, así que las letras no esperan
  /// a que el archivo de audio termine de descargar/montar.
  void _adopt(Track? t) {
    if (!mounted) return;
    // Republicaciones del MISMO tema (enriquecido) no recargan letras:
    // mismo título/artista = mismas letras; evita tormentas de setState.
    final newKey = t == null ? null : '${t.title}\n${t.artist}';
    if (newKey == _fetchKey) {
      if (_track?.id != t?.id) setState(() => _track = t);
      return;
    }
    _fetchKey = newKey;
    setState(() {
      _track = t;
      _lyrics = null;
      _lyricsOffset = Duration.zero;
    });
    // EXPERIMENTO kNoLyrics: sin lógica de letras (ni fetch, ni offset).
    if (!kNoLyrics) {
      unawaited(_loadTrackOffset(t).then((_) => _absorbAutoIntro(t)));
      _fetchLyrics(t);
    }
  }

  /// La pista en PREPARACIÓN cambió: su metadata ya es conocida durante la
  /// descarga/montaje del audio. Si es una pista distinta de la publicada,
  /// se adopta de inmediato (letras/fetch no esperan a que monte la pista).
  void _onPreparingTrack() {
    if (!mounted) return;
    final preparing = _player.preparingTrack.value;
    final current = _player.currentTrackValue;
    if (preparing == null) {
      // Preparación terminó SIN publicar (fallo/cancelación): sin pista
      // publicada, se revierte al estado vacío. Si ya hay pista publicada
      // (éxito), no hay nada que hacer (ya está adoptada por su key).
      if (current == null) _adopt(null);
      return;
    }
    if (current?.id == preparing.id) return; // ya publicada y adoptada
    if (_track?.id == preparing.id) return; // ya adoptada durante el prepare
    _adopt(preparing);
  }

  @override
  void initState() {
    super.initState();
    // Register available actions NOW (before first build): the sheet header
    // builds BEFORE this view in the same frame and would otherwise see an
    // empty map for the whole sheet session (it only rebuilds via the
    // actionsVersion notifier).
    LyricsView.activeActions['karaoke'] = () async {
      final next = !_sweepEnabled;
      setState(() => _sweepEnabled = next);
      await context.read<SettingsStore>().setLyricsSweepEnabled(next);
    };
    LyricsView.activeActions['offset'] = null;
    LyricsView.activeActions['search'] = null;
    LyricsView.activeActions['share'] = null;
    LyricsView.actionsVersion.value++;

    _player = context.read<PlayerService>();
    final player = _player;
    _track = player.currentTrackValue;
    _position.value = player.positionValue;
    final dur = player.durationValue;
    if (dur != null) _duration.value = dur;

    _silenceSkip = context.read<SilenceSkipService>();
    _silenceSkip.addListener(_onSilenceInfoChanged);

    _trackSub = player.currentTrack.listen(_adopt);
    player.preparingTrack.addListener(_onPreparingTrack);
    _positionSub = player.position.listen((p) {
      if (!mounted) return;
      final now = DateTime.now();
      if (!_playing) {
        _smoothBasePosition = p;
        _smoothBaseAt = now;
        _pendingDrift = Duration.zero;
        _lastSmoothTickAt = null;
        _position.value = p;
        return;
      }
      final estimated = _smoothBasePosition + now.difference(_smoothBaseAt);
      final drift = p - estimated;
      if (drift.abs() > const Duration(milliseconds: 500)) {
        _smoothBasePosition = p;
        _smoothBaseAt = now;
        _pendingDrift = Duration.zero;
        _lastSmoothTickAt = null;
        _position.value = p;
      } else {
        _pendingDrift = drift;
        if (estimated > _position.value) _position.value = estimated;
      }
    });
    _playing = player.isPlaying;
    _playingSub = player.playing.listen((playing) {
      if (!mounted) return;
      _playing = playing;
      final service = player;
      if (playing) {
        _position.value = service.positionValue;
        _smoothBasePosition = service.positionValue;
        _smoothBaseAt = DateTime.now();
        _pendingDrift = Duration.zero;
        _lastSmoothTickAt = null;
        if (!_smoothingTick.isActive && !kNoLyrics) _smoothingTick.start();
      } else {
        _smoothingTick.stop();
        final p = service.positionValue;
        _smoothBasePosition = p;
        _smoothBaseAt = DateTime.now();
        _pendingDrift = Duration.zero;
        _lastSmoothTickAt = null;
        _position.value = p;
      }
    });
    _smoothingTick = createTicker((_) {
      if (!mounted || !_playing) return;
      final now = DateTime.now();
      final last = _lastSmoothTickAt;
      _lastSmoothTickAt = now;
      if (_pendingDrift != Duration.zero) {
        final dtMs = last == null ? 16 : now.difference(last).inMilliseconds;
        final fraction = (dtMs / 250.0).clamp(0.0, 1.0);
        final step = _pendingDrift * fraction;
        _smoothBasePosition += step;
        _pendingDrift -= step;
        if (_pendingDrift.abs() < const Duration(milliseconds: 1)) {
          _pendingDrift = Duration.zero;
        }
      }
      final estimated =
          _smoothBasePosition + now.difference(_smoothBaseAt);
      if (estimated != _position.value) {
        _position.value = estimated;
      }
    });
    if (_playing) {
      _smoothBasePosition = player.positionValue;
      _smoothBaseAt = DateTime.now();
      _pendingDrift = Duration.zero;
      _lastSmoothTickAt = null;
      if (!kNoLyrics) _smoothingTick.start();
    }
    _durationSub = player.duration.listen((d) {
      if (!mounted) return;
      if (d != null) _duration.value = d;
    });

    unawaited(_loadSweepPref());
    unawaited(_loadTrackOffset(_track));

    // Estado inicial: si hay una pista en preparación con metadata conocida
    // (p. ej. restaurando sesión / canción descargándose), se adopta YA en
    // lugar de esperar al publish. La pista publicada gana si existe.
    if (!kNoLyrics) {
      final published = player.currentTrackValue;
      final preparing = player.preparingTrack.value;
      if (published != null && preparing?.id != published.id) {
        _adopt(published);
      } else if (preparing != null) {
        _onPreparingTrack();
      } else if (published != null) {
        _adopt(published);
      }
    }
  }

  Future<void> _loadSweepPref() async {
    try {
      final enabled = await context
          .read<SettingsStore>()
          .loadLyricsSweepEnabled();
      if (!mounted) return;
      setState(() => _sweepEnabled = enabled);
    } catch (_) {
      // Best-effort: sin preferencia se queda el default.
    }
  }

  void _onSilenceInfoChanged() {
    if (!mounted) return;
    unawaited(_absorbAutoIntro(_track));
  }

  Future<void> _loadTrackOffset(Track? track) async {
    if (track == null) return;
    try {
      final offset = await context.read<SettingsStore>().loadLyricsOffsetFor(
        track.id,
      );
      if (!mounted || _track?.id != track.id) return;
      setState(() => _lyricsOffset = offset);
    } catch (_) {}
  }

  // Absorbs SponsorBlock intro into the persistent offset root.
  Future<void> _absorbAutoIntro(Track? track) async {
    if (track == null) return;
    final intro = _silenceSkip.introEndFor(track.id);
    if (intro == null || intro <= Duration.zero) return;
    final store = context.read<SettingsStore>();
    try {
      if (await store.hasLyricsOffsetFor(track.id)) return;
      await store.saveLyricsOffsetFor(track.id, intro);
    } catch (_) {
      return;
    }
    if (!mounted || _track?.id != track.id) return;
    setState(() => _lyricsOffset = intro);
  }

  @override
  void dispose() {
    LyricsView.activeActions.clear();
    LyricsView.actionsVersion.value++;
    _trackSub?.cancel();
    _positionSub?.cancel();
    _durationSub?.cancel();
    _playingSub?.cancel();
    _player.preparingTrack.removeListener(_onPreparingTrack);
    _silenceSkip.removeListener(_onSilenceInfoChanged);
    _smoothingTick.dispose();
    _position.dispose();
    _duration.dispose();
    super.dispose();
  }

  Future<void> _fetchLyrics(Track? track) async {
    if (track == null) return;
    final token = ++_fetchToken;
    // El spinner solo si tarda: en hits de caché (ms) evita dos rebuilds
    // inútiles por transición (loading + ready).
    Timer? loadingTimer;
    var loadingShown = false;
    void applyLyrics(SyncedLyrics? lyrics) {
      if (!mounted || token != _fetchToken) return;
      loadingTimer?.cancel();
      if (lyrics == null && _lyrics != null) {
        setState(() => _loading = false);
        return;
      }
      setState(() {
        _lyrics = lyrics;
        _loading = false;
      });
    }

    loadingTimer = Timer(const Duration(milliseconds: 150), () {
      if (!mounted || token != _fetchToken) return;
      loadingShown = true;
      setState(() => _loading = true);
    });
    try {
      final lyrics = await context.read<LyricsService>().fetchLyrics(
        track.title,
        track.artist,
        videoId: track.id,
        duration: track.duration,
        album: track.album,
        onUpdate: applyLyrics,
      );
      applyLyrics(lyrics);
    } catch (_) {
      if (!mounted || token != _fetchToken) return;
      loadingTimer.cancel();
      if (loadingShown) setState(() => _loading = false);
    }
  }

  Future<void> _applyLyrics(SyncedLyrics lyrics, {String? sourceLrc}) async {
    final track = _track;
    if (track == null) return;
    await context.read<LyricsService>().saveManualLyrics(
      track.title,
      track.artist,
      sourceLrc ?? lyrics.toLRC(),
      videoId: track.id,
    );
    if (!mounted) return;
    setState(() {
      _lyrics = lyrics;
    });
  }

  void _onLineTap(Duration timestamp) {
    final player = context.read<PlayerService>();
    final target = timestamp + _lyricsOffset;
    player.seek(target);
  }

  Future<String?> _audioPathOf(Track track) async {
    try {
      return await context.read<AudioCacheService>().cachedPath(track.id);
    } catch (_) {
      return null;
    }
  }

  Track? _audioPathTrack;
  Future<String?>? _audioPathFuture;

  Future<String?> _audioPathFutureFor(Track track) {
    if (!identical(_audioPathTrack, track)) {
      _audioPathTrack = track;
      _audioPathFuture = _audioPathOf(track);
    }
    return _audioPathFuture!;
  }

  /// Contexto para abrir los modales de letras SIN heredar el Theme local que
  /// envuelve al view embebido. El sheet de Android sobrescribe primary/
  /// onSurface/onSurfaceVariant a B/N para contrastar con su acento; sin esto,
  /// `showDialog` captura ese override (InheritedTheme.capture) y los textos
  /// internos del modal se pintan B/N aunque el modal tenga su propio fondo.
  /// El contexto del Navigator raíz está POR ENCIMA del override: el modal
  /// usa el theme real de la app.
  BuildContext _dialogContext() =>
      Navigator.of(context, rootNavigator: true).context;

  Future<void> _showSearchDialog() async {
    final track = _track;
    if (track == null) return;
    setState(() => _openDialogs++);
    try {
      final result = await showDialog<LyricsSearchResult>(
        context: _dialogContext(),
        builder: (ctx) => _LyricsSearchDialog(
          initialQuery: '${track.title} ${track.artist}',
          titleHint: track.title,
          artistHint: track.artist,
          videoId: track.id,
          duration: track.duration,
          album: track.album,
          accentColor: context.read<ThemeController>().accentColor,
        ),
      );
      if (result == null || !mounted) return;
      if (result.syncedLyrics.trim().isNotEmpty) {
        await _applyLyrics(
          SyncedLyrics.fromLRC(
            songTitle: track.title,
            artist: track.artist,
            lrcContent: result.syncedLyrics,
          ),
          sourceLrc: result.syncedLyrics,
        );
      } else if (result.plainLyrics.trim().isNotEmpty) {
        await _applyLyrics(
          SyncedLyrics(
            songTitle: track.title,
            artist: track.artist,
            lines: [
              for (final l in result.plainLyrics.split('\n'))
                if (l.trim().isNotEmpty)
                  LyricLine(timestamp: Duration.zero, text: l.trim()),
            ],
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _openDialogs--);
    }
  }

  Future<void> _showSyncDialog() async {
    final lyrics = _lyrics;
    if (lyrics == null) return;
    setState(() => _openDialogs++);
    try {
      await showDialog<void>(
        context: _dialogContext(),
        builder: (ctx) => _LyricsSyncDialog(
          lyrics: lyrics,
          positionNotifier: _position,
          offset: _lyricsOffset,
          accentColor: context.read<ThemeController>().accentColor,
          onOffsetChanged: (offset) {
            setState(() => _lyricsOffset = offset);
            final track = _track;
            if (track != null) {
              context.read<SettingsStore>().saveLyricsOffsetFor(
                track.id,
                offset,
              );
            }
          },
        ),
      );
    } finally {
      if (mounted) setState(() => _openDialogs--);
    }
  }

  // Share dialog: selection lives INSIDE the dialog (up to 3 contiguous
  // original lines); the export card (what gets saved) renders above the
  // selectable lyrics list.
  void _showShareDialog() {
    final lyrics = _lyrics;
    final track = _track;
    if (lyrics == null || track == null) return;
    final idx =
        lyrics.getCurrentLineIndex(_position.value - _lyricsOffset) ?? 0;
    setState(() => _openDialogs++);
    showDialog<void>(
      context: _dialogContext(),
      builder: (ctx) => LyricsShareDialog(
        lyrics: lyrics,
        initialIndex: idx,
        trackTitle: track.title,
        artist: track.artist,
        artworkUrl: track.thumbnailUrl,
        accentColor: context.read<ThemeController>().accentColor,
      ),
    ).whenComplete(() {
      if (mounted) setState(() => _openDialogs--);
    });
  }

  @override
  Widget build(BuildContext context) {
    countBuild('lyrics');
    final buildSw = Stopwatch()..start();
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);
    final accent = context.watch<ThemeController>().accentColor;

    // Registro de acciones para el header del sheet (Android): cada build
    // refresca los callbacks con el estado VIVO de esta instancia (si hay
    // dos montadas, la última en construir manda — solo una es visible).
    LyricsView.activeActions['karaoke'] = () async {
      final next = !_sweepEnabled;
      setState(() => _sweepEnabled = next);
      await context.read<SettingsStore>().setLyricsSweepEnabled(next);
    };
    LyricsView.activeActions['offset'] = _lyrics == null
        ? null
        : _showSyncDialog;
    LyricsView.activeActions['search'] = _track == null
        ? null
        : _showSearchDialog;
    LyricsView.activeActions['share'] = _lyrics == null
        ? null
        : _showShareDialog;
    // Refresh signal for the sheet header (Android): it reads the map during
    // ITS OWN build (earlier in the frame), so it must rebuild to pick up
    // availability changes (lyrics fetched, track changed, etc.).
    LyricsView.actionsVersion.value++;

    // Publica la disponibilidad al notifier externo (si lo hay) FUERA del
    // build: mutar un ValueNotifier durante el build marcaría su listener
    // (el header del sheet) como dirty en plena fase de build. Se difiere a
    // post-frame, así el header se actualiza en cuanto cambia la
    // disponibilidad (letras cargadas, pista nueva, etc.).
    final actionsNotifier = widget.actionsNotifier;
    if (actionsNotifier != null) {
      final available = <String>{
        for (final e in LyricsView.activeActions.entries)
          if (e.value != null) e.key,
      };
      final current = actionsNotifier.value;
      if (available.length != current.length ||
          !available.containsAll(current)) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) actionsNotifier.value = available;
        });
      }
    }

    final embedded = widget.embedded;
    // Desktop: fondo PLANO de acento (mismo lenguaje que el player) con
    // crossfade al cambiar de pista. Embebido (Android) conserva su fondo:
    // el overlay del player ya pinta el suyo.
    final bgColor = accent ?? theme.colorScheme.surfaceContainer;
    final Widget page = Container(
      margin: embedded
          ? EdgeInsets.zero
          : EdgeInsets.fromLTRB(
              12,
              12,
              12,
              Binaries.isMobile
                  ? mobileScrollClearance(context)
                  : kPlayerClearance,
            ),
      decoration: embedded
          ? null
          : BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.45),
                  blurRadius: 28,
                  offset: const Offset(0, 12),
                ),
              ],
            ),
      child: embedded
          ? _body(
              theme,
              l10n,
              accent,
              embedded,
              widget.forceWhiteLyrics ? Colors.white : null,
              widget.forceWhiteLyrics
                  ? Colors.white.withValues(alpha: 0.65)
                  : null,
            )
          : ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: TweenAnimationBuilder<Color?>(
                tween: ColorTween(end: bgColor),
                duration: const Duration(milliseconds: 350),
                curve: Curves.easeOutCubic,
                builder: (context, color, child) => DecoratedBox(
                  decoration: BoxDecoration(color: color ?? bgColor),
                  child: child,
                ),
                child: _body(
                  theme,
                  l10n,
                  accent,
                  embedded,
                  accent != null
                      ? (ArtworkPaletteService.prefersBlackInk(accent)
                            ? Colors.black
                            : Colors.white)
                      : null,
                  accent != null
                      ? (ArtworkPaletteService.prefersBlackInk(accent)
                                ? Colors.black
                                : Colors.white)
                            .withValues(alpha: 0.65)
                      : null,
                ),
              ),
            ),
    );
    final ms = buildSw.elapsedMilliseconds;
    if (ms >= kBuildWatchdogMs) {
      appLog('PERF', 'lyrics build ${ms}ms emb=$embedded');
    }
    return page;
  }

  Widget _body(
    ThemeData theme,
    AppLocalizations l10n,
    Color? accent,
    bool embedded,
    Color? onAccent,
    Color? mutedAccent,
  ) {
    // Contraste sobre el fondo de acento (solo desktop; embedded conserva
    // el esquema del tema). Misma validación que el player.
    final Color contentColor = onAccent ?? theme.colorScheme.onSurface;
    final Color softColor = mutedAccent ?? theme.colorScheme.onSurfaceVariant;
    final header = Padding(
      padding: embedded
          ? const EdgeInsets.fromLTRB(4, 6, 4, 0)
          : const EdgeInsets.fromLTRB(16, 12, 16, 8),
      child: Row(
        children: [
          if (!embedded && _track != null) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: SizedBox(
                width: 46,
                height: 46,
                child: CoverImage(
                  source: _track!.thumbnailUrl,
                  fit: BoxFit.cover,
                  fallback: Icon(
                    Icons.music_note_rounded,
                    size: 22,
                    color: softColor,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
          ],
          if (!embedded)
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _track?.title ?? l10n.lyricsTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: contentColor,
                    ),
                  ),
                  if (_track != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        _track!.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: softColor,
                        ),
                      ),
                    ),
                ],
              ),
            )
          else
            const Spacer(),
          MouseRegion(
            onEnter: (_) {
              if (embedded) setState(() => _actionsHovered = true);
            },
            onExit: (_) {
              if (embedded) setState(() => _actionsHovered = false);
            },
            child: IgnorePointer(
              ignoring: embedded && (!_actionsHovered || _openDialogs > 0),
              child: AnimatedOpacity(
                opacity: !embedded || (_actionsHovered && _openDialogs == 0)
                    ? 1
                    : 0,
                duration: const Duration(milliseconds: 200),
                curve: Curves.easeOut,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      icon: Icon(
                        Icons.graphic_eq_rounded,
                        color: _sweepEnabled ? contentColor : softColor,
                      ),
                      tooltip: _sweepEnabled
                          ? l10n.karaokeSweepOn
                          : l10n.karaokeSweepOff,
                      onPressed: () async {
                        final next = !_sweepEnabled;
                        setState(() => _sweepEnabled = next);
                        await context
                            .read<SettingsStore>()
                            .setLyricsSweepEnabled(next);
                      },
                    ),
                    IconButton(
                      icon: Icon(Icons.timer_rounded, color: contentColor),
                      tooltip: l10n.syncLyricsTitle,
                      onPressed: _lyrics == null ? null : _showSyncDialog,
                    ),
                    IconButton(
                      icon: Icon(Icons.search_rounded, color: contentColor),
                      tooltip: l10n.searchLyrics,
                      onPressed: _track == null ? null : _showSearchDialog,
                    ),
                    IconButton(
                      icon: Icon(Icons.share_rounded, color: contentColor),
                      tooltip: l10n.shareLyrics,
                      onPressed: _lyrics == null ? null : _showShareDialog,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );

    // En embebido el header NO ocupa layout: flota sobre la esquina
    // superior derecha (hover) y las letras empiezan en el MISMO top que
    // el artwork.
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!embedded) header,
        Expanded(
          child: _buildBody(theme, l10n, accent, embedded, onAccent: onAccent),
        ),
      ],
    );
    if (!embedded) return content;
    return Stack(
      children: [
        content,
        Positioned(top: 0, right: 0, child: header),
      ],
    );
  }

  Widget _buildBody(
    ThemeData theme,
    AppLocalizations l10n,
    Color? accent,
    bool embedded, {
    Color? onAccent,
  }) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }

    final track = _track;
    if (track == null) {
      return Center(
        child: Text(
          l10n.lyricsNoTrack,
          style: theme.textTheme.bodyMedium?.copyWith(
            color:
                onAccent?.withValues(alpha: 0.65) ??
                theme.colorScheme.onSurfaceVariant,
          ),
        ),
      );
    }

    final lyrics = _lyrics;
    if (lyrics == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.lyrics_rounded,
                size: 56,
                color: theme.colorScheme.primary.withValues(alpha: 0.4),
              ),
              const SizedBox(height: 12),
              Text(
                l10n.lyricsNotFound,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium,
              ),
              const SizedBox(height: 4),
              Text(
                l10n.lyricsNotFoundHint,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 16),
              FilledButton.tonalIcon(
                onPressed: _showSearchDialog,
                icon: const Icon(Icons.search_rounded, size: 18),
                label: Text(l10n.searchLyrics),
              ),
            ],
          ),
        ),
      );
    }

    return FutureBuilder<String?>(
      future: _audioPathFutureFor(track),
      builder: (context, snapshot) {
        // B/N ink on BOTH platforms: desktop derives it from the flat accent
        // background; embedded (Android) derives it from the player overlay's
        // accent (the lyrics sit on that same accent surface). Same
        // validation everywhere — letters are never painted accent-colored.
        final bwnAccent = widget.forceWhiteLyrics
            ? Colors.white
            : onAccent ??
                  (accent == null
                      ? null
                      : ArtworkPaletteService.prefersBlackInk(accent)
                      ? Colors.black
                      : Colors.white);
        final lyricsDisplay = LyricsDisplay(
          lyrics: lyrics,
          positionNotifier: _position,
          durationNotifier: _duration,
          audioPath: snapshot.data,
          lyricsOffset: _lyricsOffset,
          onTap: _onLineTap,
          accentColor: bwnAccent ?? accent,
          sweepEnabled: _sweepEnabled,
          embedded: embedded,
          // Share selection is inside the dialog; the view stays normal.
          selectedLines: const <int>{},
          onLineSelected: null,
          unselectedOpacity: 1.0,
        );
        return lyricsDisplay;
      },
    );
  }
}

/// Diálogo de sincronización manual: preview de la línea actual/siguiente y
/// botones para desplazar el offset ±100/±500 ms (port de forawn_mobile).
/// El campo muestra y edita EL offset que de verdad se aplica: la raíz única
/// persistida por pista (el intro automático de SponsorBlock ya vive dentro).
class _LyricsSyncDialog extends StatefulWidget {
  final SyncedLyrics lyrics;
  final ValueListenable<Duration> positionNotifier;

  /// Offset vigente de la pista (editable aquí).
  final Duration offset;
  final Color? accentColor;
  final ValueChanged<Duration> onOffsetChanged;

  const _LyricsSyncDialog({
    required this.lyrics,
    required this.positionNotifier,
    required this.offset,
    required this.accentColor,
    required this.onOffsetChanged,
  });

  @override
  State<_LyricsSyncDialog> createState() => _LyricsSyncDialogState();
}

class _LyricsSyncDialogState extends State<_LyricsSyncDialog> {
  late Duration _offset;
  late final TextEditingController _offsetCtrl;
  final FocusNode _offsetFocus = FocusNode();

  @override
  void initState() {
    super.initState();
    _offset = widget.offset;
    _offsetCtrl = TextEditingController(text: '${_offset.inMilliseconds}');
    // Al salir del campo: normalizar/clamp el valor tecleado.
    _offsetFocus.addListener(() {
      if (!_offsetFocus.hasFocus) _applyTyped(_offsetCtrl.text);
    });
  }

  @override
  void dispose() {
    _offsetCtrl.dispose();
    _offsetFocus.dispose();
    super.dispose();
  }

  void _adjust(int ms) {
    setState(() => _offset += Duration(milliseconds: ms));
    _offsetCtrl.text = '${_offset.inMilliseconds}';
    widget.onOffsetChanged(_offset);
  }

  /// Aplica el valor tecleado en el campo numérico (clamp ±30s). Si no es
  /// un número válido, restaura el texto al offset vigente.
  void _applyTyped(String value) {
    final parsed = int.tryParse(value.trim());
    if (parsed == null) {
      _offsetCtrl.text = '${_offset.inMilliseconds}';
      return;
    }
    final clamped = parsed.clamp(-30000, 30000);
    setState(() => _offset = Duration(milliseconds: clamped));
    _offsetCtrl.text = '$clamped';
    widget.onOffsetChanged(_offset);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);
    final accent = widget.accentColor ?? theme.colorScheme.primary;
    final lines = widget.lyrics.lines;

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      child: Container(
        width: 420,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          color: theme.colorScheme.surfaceContainerHigh,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.45),
              blurRadius: 32,
              offset: const Offset(0, 14),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 8, 0),
              child: Row(
                children: [
                  Icon(Icons.timer_rounded, color: accent, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      l10n.syncLyricsTitle,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded, size: 18),
                    visualDensity: VisualDensity.compact,
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Preview de la línea actual + siguiente (en vivo).
                  ValueListenableBuilder<Duration>(
                    valueListenable: widget.positionNotifier,
                    builder: (context, position, _) {
                      final idx = widget.lyrics.getCurrentLineIndex(
                        position - _offset,
                      );
                      final current = (idx != null && idx < lines.length)
                          ? lines[idx].text
                          : '';
                      final next = (idx != null && idx + 1 < lines.length)
                          ? lines[idx + 1].text
                          : '';
                      return Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.surfaceContainerLow,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Column(
                          children: [
                            Text(
                              current.isEmpty ? '...' : current,
                              textAlign: TextAlign.center,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            if (next.isNotEmpty) ...[
                              const SizedBox(height: 6),
                              Text(
                                next,
                                textAlign: TextAlign.center,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ],
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 16),
                  // Offset actual: campo EDITABLE (se puede teclear el
                  // valor exacto en ms, además de los botones ±).
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        '${l10n.syncCurrent}: ',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      SizedBox(
                        width: 104,
                        child: TextField(
                          controller: _offsetCtrl,
                          focusNode: _offsetFocus,
                          textAlign: TextAlign.center,
                          keyboardType: TextInputType.number,
                          inputFormatters: [
                            FilteringTextInputFormatter.allow(
                              RegExp(r'-?\d{0,6}'),
                            ),
                          ],
                          style: theme.textTheme.titleMedium?.copyWith(
                            color: accent,
                            fontWeight: FontWeight.bold,
                          ),
                          decoration: InputDecoration(
                            isDense: true,
                            suffixText: 'ms',
                            suffixStyle: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 8,
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8),
                              borderSide: BorderSide(
                                color: theme.colorScheme.outline.withValues(
                                  alpha: 0.35,
                                ),
                              ),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8),
                              borderSide: BorderSide(color: accent),
                            ),
                          ),
                          onSubmitted: _applyTyped,
                          onChanged: (v) {
                            // Aplicar en vivo solo si lo tecleado es un
                            // número completo (evita saltos al borrar).
                            final parsed = int.tryParse(v.trim());
                            if (parsed != null && v.trim().isNotEmpty) {
                              final clamped = parsed.clamp(-30000, 30000);
                              _offset = Duration(milliseconds: clamped);
                              widget.onOffsetChanged(_offset);
                            }
                          },
                          onEditingComplete: () =>
                              FocusScope.of(context).unfocus(),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  // Botones ±100/±500 ms.
                  Row(
                    children: [
                      _syncButton(theme, '-500', -500, accent),
                      _syncButton(theme, '-100', -100, accent),
                      _syncButton(theme, '+100', 100, accent),
                      _syncButton(theme, '+500', 500, accent),
                    ],
                  ),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: () => Navigator.pop(context),
                    child: Text(l10n.done),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _syncButton(ThemeData theme, String label, int ms, Color accent) {
    final isNegative = ms < 0;
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: FilledButton.tonal(
          style: FilledButton.styleFrom(
            backgroundColor: (isNegative ? Colors.red : Colors.green)
                .withValues(alpha: 0.15),
            foregroundColor: isNegative ? Colors.redAccent : Colors.greenAccent,
            padding: const EdgeInsets.symmetric(vertical: 12),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
          onPressed: () => _adjust(ms),
          child: Text(
            label,
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
          ),
        ),
      ),
    );
  }
}

/// Diálogo de búsqueda manual: campo de búsqueda, resultados y acciones por
/// resultado (usar / editar la letra con sus timestamps).
class _LyricsSearchDialog extends StatefulWidget {
  final String initialQuery;

  /// Título/artista reales de la pista en reproducción: KPoe exige campos
  /// separados y con la query libre no encuentra nada.
  final String? titleHint;
  final String? artistHint;
  final String? videoId;
  final Duration? duration;
  final String? album;
  final Color? accentColor;

  const _LyricsSearchDialog({
    required this.initialQuery,
    this.titleHint,
    this.artistHint,
    this.videoId,
    this.duration,
    this.album,
    this.accentColor,
  });

  @override
  State<_LyricsSearchDialog> createState() => _LyricsSearchDialogState();
}

class _LyricsSearchDialogState extends State<_LyricsSearchDialog> {
  late final TextEditingController _controller;
  bool _searching = false;
  List<LyricsSearchResult> _results = const [];
  String? _error;
  String _selectedProvider = 'all';

  static const _providerValues = [
    'all',
    'betterlyrics',
    'binilyrics',
    'qq',
    'kpoe',
    'lrclib',
  ];

  String _providerLabel(String value, AppLocalizations l10n) {
    return switch (value) {
      'all' => l10n.providerAll,
      'betterlyrics' => l10n.providerBetterLyrics,
      'binilyrics' => l10n.providerBiniLyrics,
      'qq' => l10n.providerQq,
      'kpoe' => l10n.providerKpoe,
      'lrclib' => l10n.providerLrclib,
      _ => value,
    };
  }

  /// Selector de proveedor con el mismo estilo que los demás dropdowns de
  /// la app (campo rectangular + showMenu anclado, items full-bleed).
  Widget _buildProviderSelector(ThemeData theme) {
    return Builder(
      builder: (fieldContext) => InkWell(
        borderRadius: BorderRadius.circular(14),
        mouseCursor: SystemMouseCursors.click,
        focusColor: Colors.transparent,
        hoverColor: Colors.white.withValues(alpha: 0.04),
        onTap: () => _openProviderMenu(fieldContext),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            color: theme.colorScheme.surfaceContainerHighest.withValues(
              alpha: 0.35,
            ),
            border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  _providerLabel(
                    _selectedProvider,
                    AppLocalizations.of(context),
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurface,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Icon(
                Icons.keyboard_arrow_down_rounded,
                color: theme.colorScheme.primary,
                size: 20,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openProviderMenu(BuildContext fieldContext) async {
    final box = fieldContext.findRenderObject()! as RenderBox;
    final overlay =
        Overlay.of(fieldContext).context.findRenderObject()! as RenderBox;
    final selected = await showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(
        Rect.fromPoints(
          box.localToGlobal(Offset.zero, ancestor: overlay),
          box.localToGlobal(
            box.size.bottomRight(Offset.zero),
            ancestor: overlay,
          ),
        ),
        Offset.zero & overlay.size,
      ),
      constraints: const BoxConstraints(minWidth: 260, maxHeight: 380),
      clipBehavior: Clip.antiAlias,
      items: [
        for (final v in _providerValues)
          PopupMenuItem<String>(
            value: v,
            child: MouseRegion(
              cursor: SystemMouseCursors.click,
              child: Text(_providerLabel(v, AppLocalizations.of(context))),
            ),
          ),
      ],
    );
    if (selected == null || !mounted || selected == _selectedProvider) return;
    setState(() => _selectedProvider = selected);
    // Re-buscar con el proveedor recién elegido si ya había consulta.
    if (_controller.text.trim().isNotEmpty) {
      _performSearch(_controller.text);
    }
  }

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialQuery);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _performSearch(String query) async {
    final q = query.trim();
    if (q.isEmpty) return;
    setState(() {
      _searching = true;
      _error = null;
      _results = const [];
    });
    try {
      final res = await context.read<LyricsService>().searchLyrics(
        q,
        provider: _selectedProvider,
        titleHint: widget.titleHint,
        artistHint: widget.artistHint,
        videoId: widget.videoId,
        duration: widget.duration,
        album: widget.album,
      );
      if (!mounted) return;
      setState(() {
        _results = res;
        _searching = false;
        _error = res.isEmpty
            ? AppLocalizations.of(context).lyricsSearchNoResults
            : null;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _searching = false;
        _error = AppLocalizations.of(context).lyricsSearchError;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      child: Container(
        width: 520,
        constraints: const BoxConstraints(maxHeight: 560),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          color: theme.colorScheme.surfaceContainerHigh,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.45),
              blurRadius: 32,
              offset: const Offset(0, 14),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 8, 0),
              child: Row(
                children: [
                  Icon(
                    Icons.lyrics_rounded,
                    color: theme.colorScheme.primary,
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      l10n.searchLyrics,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded, size: 18),
                    visualDensity: VisualDensity.compact,
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
              child: TextField(
                controller: _controller,
                onSubmitted: _performSearch,
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  hintText: l10n.lyricsSearchHint,
                  prefixIcon: const Icon(Icons.search_rounded, size: 18),
                  suffixIcon: _searching
                      ? const Padding(
                          padding: EdgeInsets.all(12),
                          child: SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        )
                      : IconButton(
                          icon: const Icon(Icons.search_rounded, size: 18),
                          onPressed: () => _performSearch(_controller.text),
                        ),
                  filled: true,
                  isDense: true,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Row(
                children: [
                  Icon(
                    Icons.source_rounded,
                    size: 16,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    l10n.provider,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: _buildProviderSelector(theme),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 4),
            Flexible(child: _buildResults(theme, l10n)),
          ],
        ),
      ),
    );
  }

  Widget _buildResults(ThemeData theme, AppLocalizations l10n) {
    if (_error != null) {
      return Padding(
        padding: const EdgeInsets.all(24),
        child: Center(
          child: Text(
            _error!,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      );
    }
    if (_results.isEmpty) {
      return const SizedBox(height: 120, child: Center(child: Text('')));
    }
    return ListView.separated(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      itemCount: _results.length,
      separatorBuilder: (_, _) => const SizedBox(height: 6),
      itemBuilder: (context, i) {
        final r = _results[i];
        return Container(
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(12),
          ),
          child: ListTile(
            dense: true,
            leading: Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(
                Icons.lyrics_rounded,
                size: 20,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            title: Row(
              children: [
                Expanded(
                  child: Text(
                    r.trackName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (r.provider.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surfaceContainerHighest
                          .withValues(alpha: 0.6),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      r.provider,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ],
            ),
            subtitle: Text(
              r.artistName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Editar la letra (texto con sus timestamps) antes de usar.
                IconButton(
                  icon: const Icon(Icons.edit_rounded, size: 18),
                  tooltip: l10n.editLyrics,
                  onPressed: () => _openEditor(r),
                ),
                IconButton(
                  icon: const Icon(Icons.check_rounded, size: 18),
                  tooltip: l10n.useLyrics,
                  onPressed: () => Navigator.pop(context, r),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// Abre el editor de la letra: un campo multilínea con el LRC (texto +
  /// timestamps) editable. Al guardar, se devuelve el resultado modificado.
  void _openEditor(LyricsSearchResult result) {
    final controller = TextEditingController(
      text: result.syncedLyrics.trim().isNotEmpty
          ? result.syncedLyrics
          : _plainToLrc(result.plainLyrics),
    );
    showDialog<LyricsSearchResult>(
      context: context,
      builder: (ctx) {
        final theme = Theme.of(ctx);
        final l10n = AppLocalizations.of(ctx);
        return AlertDialog(
          backgroundColor: theme.colorScheme.surfaceContainerHigh,
          title: Text(l10n.editLyrics),
          content: SizedBox(
            width: 480,
            height: 320,
            child: TextField(
              controller: controller,
              maxLines: null,
              expands: true,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontFamily: 'monospace',
                fontSize: 13,
              ),
              decoration: InputDecoration(
                hintText: l10n.editLyricsHint,
                filled: true,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(l10n.cancel),
            ),
            FilledButton(
              onPressed: () {
                final raw = controller.text.trim();
                if (raw.isEmpty) return;
                Navigator.pop(
                  ctx,
                  LyricsSearchResult(
                    id: result.id,
                    trackName: result.trackName,
                    artistName: result.artistName,
                    albumName: result.albumName,
                    duration: result.duration,
                    synced: true,
                    plainLyrics: '',
                    syncedLyrics: raw,
                  ),
                );
              },
              child: Text(l10n.save),
            ),
          ],
        );
      },
    ).then((edited) {
      if (edited != null && mounted) {
        Navigator.pop(context, edited);
      }
    });
  }

  /// Convierte texto plano a LRC básico (cada línea con timestamp 0).
  String _plainToLrc(String plain) {
    return plain
        .split('\n')
        .where((l) => l.trim().isNotEmpty)
        .map((l) => '[00:00.00] ${l.trim()}')
        .join('\n');
  }
}

// Font presets for the share export card.
const double _kShareFontS = 28;
const double _kShareFontM = 38;
const double _kShareFontL = 48;

/// Share dialog: export card (what gets saved) above; selectable lyrics
/// (original lines, max 3 contiguous) below; S/M/L font pills + radius
/// toggle (rounded vs sharp corners) for the exported image.
class LyricsShareDialog extends StatefulWidget {
  final SyncedLyrics lyrics;
  final int initialIndex;
  final String trackTitle;
  final String artist;
  final String? artworkUrl;
  final Color? accentColor;

  /// MODO EMERGENTE (Android, dentro del sheet de letras): el dialog vive
  /// dentro de un contenedor arrastrable a pantalla parcial y maneja DOS
  /// pasos — 1) selección de líneas, 2) preview + controles. Cambia el
  /// guardado (MediaStore/galería en vez de file_selector) y la cabecera.
  final bool inline;

  /// Solo en modo inline: cierra el contenedor completo (el sheet), no solo
  /// este widget.
  final VoidCallback? onCloseContainer;

  const LyricsShareDialog({
    super.key,
    required this.lyrics,
    required this.initialIndex,
    required this.trackTitle,
    required this.artist,
    this.artworkUrl,
    this.accentColor,
    this.inline = false,
    this.onCloseContainer,
  });

  @override
  State<LyricsShareDialog> createState() => LyricsShareDialogState();
}

class LyricsShareDialogState extends State<LyricsShareDialog> {
  int _selStart = 0;
  int _selEnd = 0;
  double _fontSize = _kShareFontM;
  bool _rounded = true;

  /// Paso actual del flujo inline (Android): selección → preview.
  bool _previewing = false;

  final GlobalKey _captureKey = GlobalKey();
  // Static position parked at the initial line: the selection list does
  // not follow playback, but the auto-scroll centers the selection.
  late final ValueNotifier<Duration> _pos;

  @override
  void initState() {
    super.initState();
    final idx = widget.initialIndex.clamp(0, widget.lyrics.lines.length - 1);
    _selStart = _selEnd = idx;
    _pos = ValueNotifier(
      widget.lyrics.lines[idx].timestamp + const Duration(milliseconds: 50),
    );
    // Precache the artwork (postFrame: reads inherited MediaQuery).
    final src = widget.artworkUrl;
    if (src != null && src.isNotEmpty) {
      final ImageProvider provider = CoverImage.isLocalPath(src)
          ? FileImage(File(src))
          : NetworkImage(src);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        precacheImage(provider, context).then((_) {
          if (mounted) setState(() {});
        });
      });
    }
  }

  @override
  void dispose() {
    _pos.dispose();
    super.dispose();
  }

  // Tap: shrink from the tapped end, expand when adjacent (max 3), or
  // restart the selection on a far line.
  void _onLineTap(int i) {
    if (i >= _selStart && i <= _selEnd) {
      if (_selStart == _selEnd) return;
      setState(() {
        if (i == _selStart) {
          _selStart++;
        } else if (i == _selEnd) {
          _selEnd--;
        }
      });
      return;
    }
    // Hard cap of 3 contiguous lines: expand only while under the cap.
    final canGrow = _selEnd - _selStart < 2;
    if (i == _selStart - 1 && canGrow) {
      setState(() => _selStart = i);
    } else if (i == _selEnd + 1 && canGrow) {
      setState(() => _selEnd = i);
    } else {
      setState(() => _selStart = _selEnd = i);
    }
  }

  Future<Uint8List?> _captureBytes() async {
    final boundary = _captureKey.currentContext?.findRenderObject();
    if (boundary is! RenderRepaintBoundary) return null;
    final image = await boundary.toImage(pixelRatio: 3);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    if (data == null) return null;
    return Uint8List.view(data.buffer, data.offsetInBytes, data.lengthInBytes);
  }

  Future<void> _saveImage() async {
    final l10n = AppLocalizations.of(context);
    try {
      final bytes = await _captureBytes();
      if (bytes == null) return;

      // ANDROID (inline): no hay file picker — la imagen se guarda en la
      // galería del dispositivo vía MediaStore (API 29+: RELATIVE_PATH
      // Pictures/Scrup; legacy: Pictures pública). Sin permisos en 29+.
      if (widget.inline && Platform.isAndroid) {
        final saved = await _saveToAndroidGallery(bytes);
        if (!mounted) return;
        showScrupToast(
          saved ? l10n.shareSavedToGallery : l10n.shareSaveError,
          kind: saved ? ScrupToastKind.success : ScrupToastKind.error,
        );
        return;
      }

      // DESKTOP: file_selector con nombre sugerido.
      final safe = widget.trackTitle.replaceAll(RegExp(r'[^\w\s-]'), '').trim();
      final suggested = '${safe.isEmpty ? 'lyrics' : safe} - scrup.png';
      final location = await getSaveLocation(
        suggestedName: suggested,
        acceptedTypeGroups: const [
          XTypeGroup(label: 'PNG', extensions: ['png']),
        ],
      );
      if (location == null) return;
      await XFile.fromData(
        bytes,
        mimeType: 'image/png',
        name: 'lyrics.png',
      ).saveTo(location.path);
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(l10n.imageSaved)));
    } catch (e) {
      debugPrint('[Scrup] Share: error saving image: $e');
      if (mounted && widget.inline) {
        showScrupToast(
          AppLocalizations.of(context).shareSaveError,
          kind: ScrupToastKind.error,
        );
      }
    }
  }

  /// Guarda el PNG en la galería de Android vía MediaStore (canal nativo de
  /// MainActivity). Devuelve true si la inserción fue exitosa.
  static const _saveChannel = MethodChannel('com.scrup.scrup/save_image');

  Future<bool> _saveToAndroidGallery(Uint8List bytes) async {
    try {
      final safe = widget.trackTitle.replaceAll(RegExp(r'[^\w\s-]'), '').trim();
      final result = await _saveChannel.invokeMethod<bool>('savePng', {
        'bytes': bytes,
        'displayName':
            '${safe.isEmpty ? 'lyrics' : safe} - scrup-${DateTime.now().millisecondsSinceEpoch}.png',
      });
      return result == true;
    } on PlatformException {
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);
    final accent = widget.accentColor ?? theme.colorScheme.primary;
    // Wide layout: selectable lyrics LEFT, export card RIGHT — uses the
    // space better with large fonts. Narrow (mobile): stacked fallback.
    final wide = MediaQuery.sizeOf(context).width >= 900;
    final controls = Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 8,
      runSpacing: 4,
      children: [
        for (final (label, size) in [
          ('S', _kShareFontS),
          ('M', _kShareFontM),
          ('L', _kShareFontL),
        ])
          ChoiceChip(
            label: Text(label),
            selected: _fontSize == size,
            showCheckmark: false,
            visualDensity: VisualDensity.compact,
            labelStyle: theme.textTheme.labelSmall,
            onSelected: (_) => setState(() => _fontSize = size),
          ),
        ChoiceChip(
          label: Text(l10n.shareRoundedCorners),
          selected: _rounded,
          showCheckmark: false,
          visualDensity: VisualDensity.compact,
          labelStyle: theme.textTheme.labelSmall,
          onSelected: (_) => setState(() => _rounded = !_rounded),
        ),
        IconButton(
          icon: const Icon(Icons.save_alt_rounded, size: 20),
          tooltip: l10n.saveAsImage,
          onPressed: _saveImage,
        ),
      ],
    );
    final counter = Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Text(
        l10n.selectedLinesCount(_selEnd - _selStart + 1, 3),
        textAlign: TextAlign.center,
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
    final selector = ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: Container(
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerHigh.withValues(alpha: 0.4),
          borderRadius: BorderRadius.circular(14),
        ),
        child: LyricsDisplay(
          lyrics: widget.lyrics,
          positionNotifier: _pos,
          selectedLines: {for (var i = _selStart; i <= _selEnd; i++) i},
          onLineSelected: _onLineTap,
          // White base: selected lines pure WHITE, unselected render as
          // GRAY (white at 30% on the dark surface). No accent tint here.
          accentColor: Colors.white,
          unselectedOpacity: 1.0,
          embedded: true,
          // No sync pill: the dialog has no live playback position.
          showSyncButton: false,
        ),
      ),
    );
    // ANDROID (inline): flujo de 2 pasos SIN Dialog — el widget vive
    // dentro del sheet arrastrable de letras. Paso 1: selección + botón
    // continuar (idéntico al de sync). Paso 2: preview + controles.
    if (widget.inline) {
      return Column(
        children: [
          // Header compacto: título + volver al paso 1 (en preview).
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 8, 6),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    _previewing ? l10n.shareLyrics : l10n.shareSelectLines,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (_previewing)
                  IconButton(
                    icon: const Icon(Icons.arrow_back_rounded, size: 20),
                    tooltip: l10n.shareBackToSelection,
                    onPressed: () => setState(() => _previewing = false),
                  ),
                IconButton(
                  icon: const Icon(Icons.close_rounded, size: 20),
                  tooltip: l10n.close,
                  onPressed:
                      widget.onCloseContainer ??
                      () => Navigator.of(context).pop(),
                ),
              ],
            ),
          ),
          Expanded(
            child: _previewing
                ? SingleChildScrollView(
                    child: Center(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: _buildCard(theme, accent),
                      ),
                    ),
                  )
                : selector,
          ),
          if (_previewing) ...[const SizedBox(height: 6), controls],
          const SizedBox(height: 8),
          // Botón CONTINUAR (paso 1) — mismo estilo que el botón de
          // sincronización (FilledButton del dialog de sync).
          if (!_previewing)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () => setState(() => _previewing = true),
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  child: Text(
                    l10n.shareContinue,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
        ],
      );
    }

    return Dialog(
      backgroundColor: theme.colorScheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: ConstrainedBox(
        // Taller + wider: the export card fits even at L (48px text).
        constraints: const BoxConstraints(maxWidth: 1060, maxHeight: 860),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                l10n.shareLyrics,
                textAlign: TextAlign.center,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 14),
              Expanded(
                child: wide
                    ? Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(child: selector),
                          const SizedBox(width: 14),
                          // Right: export card, scrollable if oversized.
                          Expanded(
                            child: SingleChildScrollView(
                              child: Center(
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: _buildCard(theme, accent),
                                ),
                              ),
                            ),
                          ),
                        ],
                      )
                    : Column(
                        children: [
                          Flexible(child: selector),
                          const SizedBox(height: 10),
                          Flexible(
                            child: SingleChildScrollView(
                              child: Center(child: _buildCard(theme, accent)),
                            ),
                          ),
                        ],
                      ),
              ),
              const SizedBox(height: 10),
              controls,
              counter,
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCard(ThemeData theme, Color accent) {
    // FLAT accent background (same color as the miniplayer), no readable
    // lightening; text/ink in pure black or white by perceptual contrast.
    final onAccent = ArtworkPaletteService.prefersBlackInk(accent)
        ? Colors.black
        : Colors.white;
    TextStyle lyricStyle(Color color) => TextStyle(
      fontSize: _fontSize,
      fontWeight: FontWeight.bold,
      height: 1.3,
      fontFamily: 'Roboto',
    ).copyWith(color: onAccent);
    return RepaintBoundary(
      key: _captureKey,
      child: Container(
        width: 520,
        padding: const EdgeInsets.all(32),
        decoration: BoxDecoration(
          color: accent,
          // Radius toggle: rounded (20) vs sharp (0) corners.
          borderRadius: BorderRadius.circular(_rounded ? 20 : 0),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var i = _selStart; i <= _selEnd; i++) ...[
              if (i > _selStart) const SizedBox(height: 16),
              Text(widget.lyrics.lines[i].text, style: lyricStyle(onAccent)),
            ],
            const SizedBox(height: 26),
            Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: SizedBox(
                    width: 40,
                    height: 40,
                    child: CoverImage(
                      source: widget.artworkUrl,
                      fit: BoxFit.cover,
                      fallback: ColoredBox(
                        color: Colors.white.withValues(alpha: .08),
                        child: const Icon(
                          Icons.music_note_rounded,
                          size: 20,
                          color: Colors.white38,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.trackTitle.toUpperCase(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: onAccent,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 1,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        widget.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: onAccent.withValues(alpha: .7),
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 14),
                Opacity(
                  opacity: 0.55,
                  child: Image.asset(
                    'assets/app-logo.png',
                    width: 24,
                    height: 24,
                    errorBuilder: (_, _, _) => const Text('Scrup'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
