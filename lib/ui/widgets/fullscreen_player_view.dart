import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart'
    show ValueListenable, listEquals, Uint8List;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart' show Ticker;
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';

import '../../core/track.dart';
import '../../l10n/generated/app_localizations.dart';
import '../../services/artwork_cache_service.dart';
import '../../services/artwork_palette_service.dart';
import '../../services/audio_spectrum.dart';
import '../../services/palette_cache_store.dart';
import '../../services/player_service.dart';
import '../../services/settings_store.dart';
import '../theme_controller.dart';

/// Fullscreen mode: the player IS the app. Entrada/salida animada con tres zonas: arte + controles, letras, cabecera.
class FullscreenPlayerView extends StatefulWidget {
  final bool active;
  final Widget lyricsPanel;
  final VoidCallback onRequestClose;
  final VoidCallback onExited;

  const FullscreenPlayerView({
    super.key,
    required this.active,
    required this.lyricsPanel,
    required this.onRequestClose,
    required this.onExited,
  });

  @override
  State<FullscreenPlayerView> createState() => _FullscreenPlayerViewState();
}

class _FullscreenPlayerViewState extends State<FullscreenPlayerView>
    with SingleTickerProviderStateMixin {
  late final AnimationController _transition;
  Track? _track;
  late final PlayerService _player;
  List<Color> _palette = const [];
  String? _artPath;
  bool _showNowPlayingLyrics = false;

  StreamSubscription<Track?>? _trackSub;
  int _visualToken = 0;

  @override
  void initState() {
    super.initState();
    _player = context.read<PlayerService>();
    _track = _player.currentTrackValue;
    _transition = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 550),
    )..addStatusListener(_onTransitionStatus);
    if (widget.active) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _transition.forward();
      });
    }
    _trackSub = _player.currentTrack.listen((t) {
      if (!mounted || t?.id == _track?.id) return;
      _loadTrackVisuals(t);
    });
    _player.queueIndex.addListener(_prefetchNextListener);
    _player.queue.addListener(_prefetchNextListener);
    _loadTrackVisuals(_track);
  }

  void _prefetchNextListener() => unawaited(_prefetchNext());

  void _onTransitionStatus(AnimationStatus status) {
    if (status == AnimationStatus.dismissed && !widget.active && mounted) {
      widget.onExited();
    }
  }

  @override
  void didUpdateWidget(FullscreenPlayerView old) {
    super.didUpdateWidget(old);
    if (widget.active != old.active) {
      widget.active ? _transition.forward() : _transition.reverse();
    }
  }

  @override
  void dispose() {
    _trackSub?.cancel();
    _prefetchTimer?.cancel();
    _player.queueIndex.removeListener(_prefetchNextListener);
    _player.queue.removeListener(_prefetchNextListener);
    _transition.dispose();
    super.dispose();
  }

  // Arte hi-res + paleta en dos fases: 1) mostrar artwork desde disco/red; 2) extraer el trio de colores en background sin bloquear la pantalla.
  static final Set<String> _ensuredUrls = {};
  static final Map<String, List<Color>> _trioCache = {};
  Timer? _prefetchTimer;

  Future<void> _loadTrackVisuals(Track? track) async {
    final token = ++_visualToken;
    final rawUrl = track?.thumbnailUrl;
    if (rawUrl == null || rawUrl.isEmpty) {
      if (mounted) {
        setState(() {
          _track = track;
          _artPath = null;
          _palette = const [];
        });
      }
      return;
    }

    final artworkCache = context.read<ArtworkCacheService>();
    String? path;
    final lower = rawUrl.toLowerCase();
    if (!lower.startsWith('http://') && !lower.startsWith('https://')) {
      try {
        final f = File(rawUrl);
        if (await f.exists()) {
          path = rawUrl;
          _ensuredUrls.add(rawUrl);
        }
      } catch (_) {}
    }
    path ??= await artworkCache.filePathFor(rawUrl);

    if (path == null) {
      Uint8List? bytes;
      for (final url in [Track.hiResThumbnail(rawUrl) ?? rawUrl, rawUrl]) {
        try {
          final resp = await http
              .get(
                Uri.parse(url),
                headers: const {'User-Agent': 'Scrup/0.1 (music player)'},
              )
              .timeout(const Duration(seconds: 10));
          if (resp.statusCode == 200 && resp.bodyBytes.length > 1024) {
            bytes = resp.bodyBytes;
            break;
          }
        } catch (_) {}
      }
      if (bytes != null) {
        await artworkCache.save(rawUrl, bytes);
        path = await artworkCache.filePathFor(rawUrl);
      }
    }
    if (!mounted || token != _visualToken) return;

    if (path != null) _ensuredUrls.add(rawUrl);
    setState(() {
      _track = track;
      _artPath = path;
    });

    _loadPalettePhase2(rawUrl, token);
  }

  /// Fase 2: extrae el trio de colores en background sin bloquear la pantalla.
  Future<void> _loadPalettePhase2(String rawUrl, int token) async {
    final paletteStore = context.read<PaletteCacheStore>();
    final artworkCache = context.read<ArtworkCacheService>();

    var trio = _trioCache[rawUrl];
    if (trio == null) {
      final saved = paletteStore.getTrio(rawUrl);
      if (saved != null) {
        trio = saved;
        _trioCache[rawUrl] = trio;
      }
    }

    if (trio == null) {
      final bytes = await artworkCache.load(rawUrl);
      if (bytes != null) {
        trio = await ArtworkPaletteService.trioFromBytes(
          rawUrl,
          bytes,
          paletteStore,
        );
        if (trio.isNotEmpty) _trioCache[rawUrl] = trio;
      }
    }

    if (!mounted || token != _visualToken) return;
    if (trio != null && trio.isNotEmpty) {
      setState(() => _palette = trio!);
    } else if (_palette.isNotEmpty) {
      setState(() => _palette = const []);
    }
    _prefetchTimer?.cancel();
    _prefetchTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) unawaited(_prefetchNext());
    });
  }

  /// Prefetch de artwork + paleta para las 3 pistas siguientes de la cola (background, best-effort).
  Future<void> _prefetchNext() async {
    if (!mounted) return;
    final player = context.read<PlayerService>();
    final q = player.queue.value;
    final start = player.queueIndex.value + 1;
    if (start < 0 || start >= q.length) return;

    for (var offset = 0; offset < 3 && start + offset < q.length; offset++) {
      final url = q[start + offset].thumbnailUrl;
      if (url == null || url.isEmpty) continue;
      if (_ensuredUrls.contains(url) && _trioCache.containsKey(url)) continue;

      if (!mounted) return;
      final artworkCache = context.read<ArtworkCacheService>();
      var path = await artworkCache.filePathFor(url);
      if (path == null) {
        for (final dlUrl in [Track.hiResThumbnail(url) ?? url, url]) {
          try {
            final resp = await http
                .get(
                  Uri.parse(dlUrl),
                  headers: const {'User-Agent': 'Scrup/0.1 (music player)'},
                )
                .timeout(const Duration(seconds: 10));
            if (resp.statusCode == 200 && resp.bodyBytes.length > 1024) {
              await artworkCache.save(url, resp.bodyBytes);
              path = await artworkCache.filePathFor(url);
              break;
            }
          } catch (_) {}
        }
      }

      if (mounted && path != null) {
        _ensuredUrls.add(url);
        try {
          await precacheImage(FileImage(File(path)), context);
        } catch (_) {}
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // Paleta del shader DERIVADA DEL ACENTO (el mismo color fiel del artwork
    // que usan miniplayer/lyrics), no del trío multi-hue de la paleta: con
    // variantes de luminancia del acento el fondo nunca desentona con tonos
    // ajenos (verdes/morados) que no están en la portada.
    final accent = context.watch<ThemeController>().accentColor;
    final palette = accent != null
        ? <Color>[
            accent,
            Color.lerp(accent, Colors.black, 0.42)!,
            Color.lerp(accent, Colors.black, 0.68)!,
          ]
        : _palette;
    final settings = context.read<SettingsStore>();
    final resolvedAccent = accent ?? theme.colorScheme.primary;

    return AnimatedBuilder(
      animation: _transition,
      builder: (context, _) {
        final t = Curves.easeInOutCubic.transform(_transition.value);
        return Material(
          color: Colors.black,
          child: ValueListenableBuilder<FullscreenBackdropStyle>(
            valueListenable: settings.fullscreenBackdropStyle,
            builder: (context, style, _) {
              return Stack(
                fit: StackFit.expand,
                children: [
                  if (style == FullscreenBackdropStyle.nowPlaying)
                    Opacity(
                      opacity: t,
                      child: RepaintBoundary(
                        child: _NowPlayingStage(
                          track: _track,
                          artPath: _artPath,
                          palette: _palette.isNotEmpty ? _palette : palette,
                          accent: resolvedAccent,
                          lyricsPanel: widget.lyricsPanel,
                          showLyrics: _showNowPlayingLyrics,
                        ),
                      ),
                    )
                  else ...[
                    Opacity(
                      opacity: t,
                      child: RepaintBoundary(
                        child: style == FullscreenBackdropStyle.spectrum
                            ? ValueListenableBuilder<bool>(
                                valueListenable:
                                    settings.playerAnimationEnabled,
                                builder: (context, animate, _) =>
                                    ValueListenableBuilder<
                                      FullscreenSpectrumStyle
                                    >(
                                      valueListenable:
                                          settings.fullscreenSpectrumStyle,
                                      builder: (context, spectrumStyle, _) =>
                                          _SpectrumBackdrop(
                                            accent: resolvedAccent,
                                            animate: animate,
                                            style: spectrumStyle,
                                          ),
                                    ),
                              )
                            : _AnimatedBackdrop(colors: palette),
                      ),
                    ),
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final size = Size(
                          constraints.maxWidth,
                          constraints.maxHeight,
                        );
                        final artSide = math
                            .min(size.height - 250, 620.0)
                            .clamp(240.0, 720.0);
                        const gap = 56.0;
                        var lyricsW = (size.width * 0.36).clamp(340.0, 660.0);
                        if (artSide + gap + lyricsW > size.width - 96) {
                          lyricsW = math.max(
                            280.0,
                            size.width - 96 - artSide - gap,
                          );
                        }
                        final contentW = artSide + gap + lyricsW;
                        final leftX = (size.width - contentW) / 2;
                        final artBottom = size.height / 2 + artSide / 2;

                        return Stack(
                          fit: StackFit.expand,
                          children: [
                            Center(
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.center,
                                children: [
                                  FractionalTranslation(
                                    translation: Offset(-(1 - t), 0),
                                    child: Opacity(
                                      opacity: t,
                                      child: _LeftColumn(
                                        artSide: artSide,
                                        track: _track,
                                        artPath: _artPath,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: gap),
                                  FractionalTranslation(
                                    translation: Offset(1 - t, 0),
                                    child: Opacity(
                                      opacity: t,
                                      child: SizedBox(
                                        width: lyricsW,
                                        height: math.min(
                                          artSide,
                                          size.height - 140,
                                        ),
                                        child: widget.lyricsPanel,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Positioned(
                              top: artBottom + 18,
                              left: leftX,
                              width: artSide,
                              child: Opacity(
                                opacity: t,
                                child: const _FloatingControls(),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                    Align(
                      alignment: Alignment.topCenter,
                      child: FractionalTranslation(
                        translation: Offset(0, -(1 - t) * 0.6),
                        child: Opacity(
                          opacity: t,
                          child: _CenterHeader(track: _track),
                        ),
                      ),
                    ),
                  ],
                  Positioned(
                    top: 18,
                    right: 18,
                    child: Opacity(
                      opacity: t,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (style == FullscreenBackdropStyle.nowPlaying) ...[
                            _LyricsToggleButton(
                              active: _showNowPlayingLyrics,
                              accent: resolvedAccent,
                              onTap: () => setState(
                                () => _showNowPlayingLyrics =
                                    !_showNowPlayingLyrics,
                              ),
                            ),
                            const SizedBox(width: 8),
                          ],
                          IconButton(
                            icon: const Icon(Icons.close_rounded, size: 24),
                            color: theme.colorScheme.onSurfaceVariant,
                            tooltip: AppLocalizations.of(context).close,
                            onPressed: widget.onRequestClose,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        );
      },
    );
  }
}

/// Animated liquid backdrop with three colors from artwork palette; colors interpolate smoothly on track changes.
class _AnimatedBackdrop extends StatefulWidget {
  final List<Color> colors;

  const _AnimatedBackdrop({required this.colors});

  @override
  State<_AnimatedBackdrop> createState() => _AnimatedBackdropState();
}

class _AnimatedBackdropState extends State<_AnimatedBackdrop>
    with TickerProviderStateMixin {
  late final AnimationController _fade;

  final ValueNotifier<double> _clock = ValueNotifier(0);
  late final Ticker _ticker;

  ui.FragmentProgram? _program;

  List<Color> _from = const [];
  List<Color> _target = const [];

  @override
  void initState() {
    super.initState();
    _fade = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 700),
      value: 1,
    );
    _target = _padded(widget.colors);
    _from = _target;
    _ticker = createTicker((elapsed) {
      _clock.value = elapsed.inMicroseconds / 1e6;
    });
    _ticker.start();
    _loadShader();
  }

  Future<void> _loadShader() async {
    try {
      final program = await ui.FragmentProgram.fromAsset(
        'shaders/liquid_bg.frag',
      );
      if (!mounted) return;
      setState(() => _program = program);
    } catch (_) {}
  }

  @override
  void didUpdateWidget(_AnimatedBackdrop old) {
    super.didUpdateWidget(old);
    final next = _padded(widget.colors);
    if (!listEquals(next, _target)) {
      _from = _shown();
      _target = next;
      _fade.forward(from: 0);
    }
  }

  static const _fallbackPalette = [
    Color(0xFF111111),
    Color(0xFF1A1A1A),
    Color(0xFF252525),
  ];

  List<Color> _padded(List<Color> src) => [
    for (var i = 0; i < 3; i++) i < src.length ? src[i] : _fallbackPalette[i],
  ];

  List<Color> _shown() {
    final t = Curves.easeOutCubic.transform(_fade.value);
    return [for (var i = 0; i < 3; i++) Color.lerp(_from[i], _target[i], t)!];
  }

  @override
  Widget build(BuildContext context) {
    final program = _program;
    return ColoredBox(
      color: const Color(0xFF050505),
      child: RepaintBoundary(
        child: AnimatedBuilder(
          animation: Listenable.merge([_clock, _fade]),
          builder: (context, _) {
            final colors = _shown();
            if (program != null) {
              return CustomPaint(
                size: Size.infinite,
                painter: _LiquidPainter(program, _clock.value, colors),
              );
            }
            return CustomPaint(
              size: Size.infinite,
              painter: _WatercolorPainter(t: _clock.value, colors: colors),
            );
          },
        ),
      ),
    );
  }

  @override
  void dispose() {
    _ticker.dispose();
    _clock.dispose();
    _fade.dispose();
    super.dispose();
  }
}

/// Estilo "Now Playing": vinilo girando recortado a la izquierda, portada y
/// metadatos a la derecha, degradado del artwork y dos líneas de texto
/// translúcidas en carrusel infinito.
class _NowPlayingStage extends StatelessWidget {
  final Track? track;
  final String? artPath;
  final List<Color> palette;
  final Color accent;
  final Widget lyricsPanel;
  final bool showLyrics;

  const _NowPlayingStage({
    required this.track,
    required this.artPath,
    required this.palette,
    required this.accent,
    required this.lyricsPanel,
    required this.showLyrics,
  });

  @override
  Widget build(BuildContext context) {
    final settings = context.read<SettingsStore>();
    final base = palette.length >= 3
        ? palette
        : [
            accent,
            Color.lerp(accent, Colors.black, 0.45)!,
            Color.lerp(accent, Colors.black, 0.75)!,
          ];
    final background = [
      Color.lerp(base[0], Colors.black, 0.62)!,
      Color.lerp(base[2], Colors.black, 0.18)!,
    ];
    final title = (track?.title ?? '').trim();
    final artist = (track?.artist ?? '').trim();
    final album = (track?.album ?? '').trim();
    final subtitle = [artist, album].where((s) => s.isNotEmpty).join('  •  ');

    return ValueListenableBuilder<bool>(
      valueListenable: settings.playerAnimationEnabled,
      builder: (context, animate, _) => LayoutBuilder(
        builder: (context, constraints) {
          final size = Size(constraints.maxWidth, constraints.maxHeight);
          final discDiameter = size.height;
          const discCenterX = 0.0;
          final discCenterY = size.height / 2;
          final contentLeft = math.max(
            size.width * 0.43,
            discCenterX + discDiameter / 2 + size.width * 0.02,
          );
          final contentWidth = math.max(
            240.0,
            size.width - contentLeft - size.width * 0.06,
          );
          final artSize = math
              .min(contentWidth * 0.30, size.height * 0.23)
              .clamp(96.0, 240.0);
          final headingSize = (size.height * 0.13).clamp(48.0, 180.0);
          final titleSize = (size.height * 0.030).clamp(18.0, 32.0);
          final metaSize = (size.height * 0.022).clamp(13.0, 22.0);
          final marqueeSize = (size.height * 0.27).clamp(80.0, 360.0);

          return Stack(
            fit: StackFit.expand,
            clipBehavior: Clip.hardEdge,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 650),
                curve: Curves.easeOutCubic,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: background,
                  ),
                ),
              ),
              IgnorePointer(
                child: _NowPlayingMarquee(
                  title: title.isEmpty ? 'now playing.' : title,
                  subtitle: subtitle,
                  fontSize: marqueeSize,
                  colors: base,
                  animate: animate,
                ),
              ),
              Positioned(
                left: discCenterX - discDiameter / 2,
                top: discCenterY - discDiameter / 2,
                width: discDiameter,
                height: discDiameter,
                child: _NowPlayingDisc(
                  artPath: artPath,
                  size: discDiameter,
                  accent: accent,
                  animate: animate,
                ),
              ),
              Positioned(
                left: contentLeft,
                top: showLyrics ? 72 : 0,
                bottom: 0,
                width: contentWidth,
                child: showLyrics
                    ? Column(
                        children: [
                          Expanded(child: lyricsPanel),
                          const SizedBox(height: 8),
                          const _FloatingControls(),
                        ],
                      )
                    : Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: Text(
                                'now playing.',
                                maxLines: 1,
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: headingSize,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -headingSize * 0.035,
                                  height: 0.95,
                                ),
                              ),
                            ),
                            const SizedBox(height: 26),
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                _Artwork(
                                  artSide: artSize,
                                  artPath: artPath,
                                  fallback: Container(
                                    color: Color.lerp(
                                      accent,
                                      Colors.black,
                                      0.72,
                                    ),
                                    child: Icon(
                                      Icons.music_note_rounded,
                                      size: artSize * 0.38,
                                      color: Colors.white.withValues(
                                        alpha: 0.35,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 24),
                                Expanded(
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        title.isEmpty ? '—' : title,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: Colors.white,
                                          fontSize: titleSize,
                                          fontWeight: FontWeight.w700,
                                          height: 1.15,
                                          letterSpacing: -0.4,
                                        ),
                                      ),
                                      if (artist.isNotEmpty) ...[
                                        const SizedBox(height: 8),
                                        Text(
                                          artist,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: Colors.white.withValues(
                                              alpha: 0.72,
                                            ),
                                            fontSize: metaSize,
                                            fontWeight: FontWeight.w500,
                                          ),
                                        ),
                                      ],
                                      if (album.isNotEmpty) ...[
                                        const SizedBox(height: 3),
                                        Text(
                                          album,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: Colors.white.withValues(
                                              alpha: 0.52,
                                            ),
                                            fontSize: metaSize,
                                            fontWeight: FontWeight.w400,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 28),
                            const _FloatingControls(),
                          ],
                        ),
                      ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _WaveFrame extends ChangeNotifier {
  double phase = 0;
  List<double> bands = List<double>.filled(kSpectrumBands, 0);

  void bump() => notifyListeners();
}

/// Espectro tipo forma de onda (barras verticales simétricas y densas),
/// colocado en segundo plano entre las dos filas del carrusel.
class _NowPlayingWaveSpectrum extends StatefulWidget {
  final List<Color> colors;
  final bool animate;

  const _NowPlayingWaveSpectrum({required this.colors, required this.animate});

  @override
  State<_NowPlayingWaveSpectrum> createState() =>
      _NowPlayingWaveSpectrumState();
}

class _NowPlayingWaveSpectrumState extends State<_NowPlayingWaveSpectrum>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  final _WaveFrame _frame = _WaveFrame();
  StreamSubscription<List<double>>? _sub;
  late List<double> _target;
  Duration? _lastTick;

  @override
  void initState() {
    super.initState();
    _target = List<double>.filled(kSpectrumBands, 0);
    _sub = context.read<PlayerService>().spectrumStream.listen(
      _onBands,
      onError: (_) {},
    );
    _ticker = createTicker(_onTick);
    if (widget.animate) _ticker.start();
  }

  void _onBands(List<double> bands) {
    final next = List<double>.filled(kSpectrumBands, 0);
    for (var i = 0; i < kSpectrumBands && i < bands.length; i++) {
      next[i] = bands[i].clamp(0.0, 1.0).toDouble();
    }
    _target = next;
    if (!widget.animate) {
      _frame.bands = List<double>.of(next);
      _frame.bump();
    }
  }

  void _onTick(Duration elapsed) {
    final prev = _lastTick;
    _lastTick = elapsed;
    final dt = prev == null
        ? 1 / 60
        : ((elapsed - prev).inMicroseconds / 1e6).clamp(0.001, 0.1);
    final alpha = (1 - math.exp(-dt * 18)).clamp(0.0, 1.0);
    for (var i = 0; i < kSpectrumBands; i++) {
      final cur = _frame.bands[i];
      _frame.bands[i] = cur + (_target[i] - cur) * alpha;
    }
    _frame.phase = (_frame.phase + dt * 1.1) % (math.pi * 2);
    _frame.bump();
  }

  @override
  void didUpdateWidget(covariant _NowPlayingWaveSpectrum old) {
    super.didUpdateWidget(old);
    if (old.animate == widget.animate) return;
    _lastTick = null;
    if (widget.animate) {
      _ticker.start();
    } else {
      _ticker.stop();
      _frame.bands = List<double>.of(_target);
      _frame.bump();
    }
  }

  @override
  void dispose() {
    _sub?.cancel();
    _ticker.dispose();
    _frame.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size.infinite,
      painter: _WaveSpectrumPainter(frame: _frame, colors: widget.colors),
    );
  }
}

class _WaveSpectrumPainter extends CustomPainter {
  final _WaveFrame frame;
  final List<Color> colors;

  _WaveSpectrumPainter({required this.frame, required this.colors})
    : super(repaint: frame);

  double _energyAt(double t) {
    final n = frame.bands.length;
    if (n == 0) return 0;
    final pos = t.clamp(0.0, 1.0) * (n - 1);
    final i = pos.floor();
    final j = math.min(i + 1, n - 1);
    final frac = pos - i;
    return frame.bands[i] * (1 - frac) + frame.bands[j] * frac;
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final palette = colors.length >= 3
        ? colors
        : const [Colors.white, Colors.white, Colors.white];
    final shader = LinearGradient(
      begin: Alignment.centerLeft,
      end: Alignment.centerRight,
      colors: [
        for (var i = 0; i < 3; i++)
          Color.lerp(palette[i], Colors.white, 0.24)!.withValues(alpha: 0.32),
      ],
    ).createShader(Offset.zero & size);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1.4, size.height * 0.011)
      ..strokeCap = StrokeCap.butt
      ..shader = shader;

    final center = size.height / 2;
    final maxAmp = size.height * 0.48;
    final count = (size.width / 2.4).round().clamp(110, 260);
    final path = Path();
    for (var i = 0; i < count; i++) {
      final t = count == 1 ? 0.0 : i / (count - 1);
      final energy = _energyAt(t);
      final noise =
          0.42 +
          0.58 * (0.5 + 0.5 * math.sin(i * 12.9898 + math.sin(i * 2.3) * 1.7));
      final wobble = 0.72 + 0.28 * math.sin(frame.phase * 1.4 + i * 0.37);
      final envelope = (0.24 + 0.76 * math.max(energy, 0.20)) * noise * wobble;
      final amp = (maxAmp * envelope).clamp(0.5, maxAmp);
      final x = t * size.width;
      path
        ..moveTo(x, center - amp)
        ..lineTo(x, center + amp);
    }
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(_WaveSpectrumPainter old) =>
      old.frame != frame || !listEquals(old.colors, colors);
}

/// Dos filas de texto gigante y translúcido que se desplazan en sentidos
/// opuestos sin cortes, repitiendo título y artista/álbum.
class _NowPlayingMarquee extends StatelessWidget {
  final String title;
  final String subtitle;
  final double fontSize;
  final List<Color> colors;
  final bool animate;

  const _NowPlayingMarquee({
    required this.title,
    required this.subtitle,
    required this.fontSize,
    required this.colors,
    required this.animate,
  });

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
      color: Colors.white.withValues(alpha: 0.055),
      fontSize: fontSize,
      fontWeight: FontWeight.w900,
      letterSpacing: -fontSize * 0.045,
      height: 1.0,
    );
    final subtitleStyle = style.copyWith(
      color: Colors.white.withValues(alpha: 0.04),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final height = constraints.maxHeight;
        final lineTop = -fontSize * 0.22;
        final lineHeight = fontSize * 1.35;
        final line1Bottom = lineTop + lineHeight;
        final line2Top = height * 0.52;
        final gap = math.max(0.0, line2Top - line1Bottom);
        final waveHeight = (gap * 0.88).clamp(24.0, height * 0.22);
        final waveTop = line1Bottom + (gap - waveHeight) / 2;
        return Stack(
          fit: StackFit.expand,
          children: [
            Positioned(
              left: 0,
              right: 0,
              top: lineTop,
              height: lineHeight,
              child: _InfiniteMarqueeLine(
                text: '$title   •   ',
                style: style,
                speed: constraints.maxWidth * 0.022,
                animate: animate,
              ),
            ),
            if (waveHeight > 0)
              Positioned(
                left: 0,
                right: 0,
                top: waveTop,
                height: waveHeight,
                child: IgnorePointer(
                  child: _NowPlayingWaveSpectrum(
                    colors: colors,
                    animate: animate,
                  ),
                ),
              ),
            if (subtitle.isNotEmpty)
              Positioned(
                left: 0,
                right: 0,
                top: line2Top,
                height: lineHeight,
                child: _InfiniteMarqueeLine(
                  text: '$subtitle   •   ',
                  style: subtitleStyle,
                  speed: constraints.maxWidth * 0.017,
                  animate: animate,
                  reverse: true,
                ),
              ),
          ],
        );
      },
    );
  }
}

class _InfiniteMarqueeLine extends StatefulWidget {
  final String text;
  final TextStyle style;
  final double speed;
  final bool animate;
  final bool reverse;

  const _InfiniteMarqueeLine({
    required this.text,
    required this.style,
    required this.speed,
    required this.animate,
    this.reverse = false,
  });

  @override
  State<_InfiniteMarqueeLine> createState() => _InfiniteMarqueeLineState();
}

class _InfiniteMarqueeLineState extends State<_InfiniteMarqueeLine>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  final ValueNotifier<double> _phase = ValueNotifier(0);
  TextPainter? _painter;
  Duration? _lastTick;
  double _unitWidth = 0;

  @override
  void initState() {
    super.initState();
    _buildPainter();
    _ticker = createTicker(_onTick);
    if (widget.animate) _ticker.start();
  }

  void _buildPainter() {
    _painter?.dispose();
    final painter = TextPainter(
      text: TextSpan(text: widget.text, style: widget.style),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    _painter = painter;
    final gap = (widget.style.fontSize ?? 12) * 0.22;
    _unitWidth = painter.width + gap;
  }

  void _onTick(Duration elapsed) {
    final prev = _lastTick;
    _lastTick = elapsed;
    final dt = prev == null
        ? 1 / 60
        : ((elapsed - prev).inMicroseconds / 1e6).clamp(0.0, 0.1);
    if (_unitWidth <= 0) return;
    _phase.value = (_phase.value + dt * widget.speed) % _unitWidth;
  }

  @override
  void didUpdateWidget(covariant _InfiniteMarqueeLine old) {
    super.didUpdateWidget(old);
    if (old.text != widget.text || old.style != widget.style) {
      _buildPainter();
      _phase.value = 0;
    }
    if (old.animate != widget.animate) {
      _lastTick = null;
      if (widget.animate) {
        _ticker.start();
      } else {
        _ticker.stop();
      }
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _phase.dispose();
    _painter?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final painter = _painter;
    if (painter == null) return const SizedBox.shrink();
    return CustomPaint(
      size: Size.infinite,
      painter: _MarqueePainter(
        painter: painter,
        phase: _phase,
        unitWidth: _unitWidth,
        reverse: widget.reverse,
      ),
    );
  }
}

class _MarqueePainter extends CustomPainter {
  final TextPainter painter;
  final ValueListenable<double> phase;
  final double unitWidth;
  final bool reverse;

  _MarqueePainter({
    required this.painter,
    required this.phase,
    required this.unitWidth,
    required this.reverse,
  }) : super(repaint: phase);

  @override
  void paint(Canvas canvas, Size size) {
    if (unitWidth <= 0) return;
    final y = (size.height - painter.height) / 2;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    final start = reverse ? phase.value - unitWidth : -phase.value;
    for (var x = start; x < size.width; x += unitWidth) {
      painter.paint(canvas, Offset(x, y));
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_MarqueePainter old) =>
      old.painter != painter ||
      old.unitWidth != unitWidth ||
      old.reverse != reverse;
}

/// Disco de vinilo con el artwork girando; pausa con la reproducción.
class _NowPlayingDisc extends StatefulWidget {
  final String? artPath;
  final double size;
  final Color accent;
  final bool animate;

  const _NowPlayingDisc({
    required this.artPath,
    required this.size,
    required this.accent,
    required this.animate,
  });

  @override
  State<_NowPlayingDisc> createState() => _NowPlayingDiscState();
}

class _NowPlayingDiscState extends State<_NowPlayingDisc>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  final ValueNotifier<double> _angle = ValueNotifier(0);
  StreamSubscription<bool>? _playingSub;
  bool _playing = false;
  Duration? _lastTick;

  @override
  void initState() {
    super.initState();
    final player = context.read<PlayerService>();
    _playing = player.isPlaying;
    _playingSub = player.playing.listen((playing) {
      if (mounted && playing != _playing) {
        _playing = playing;
        _syncTicker();
      }
    });
    _ticker = createTicker(_onTick);
    _syncTicker();
  }

  void _syncTicker() {
    if (widget.animate && _playing) {
      _lastTick = null;
      _ticker.start();
    } else {
      _ticker.stop();
      _lastTick = null;
    }
  }

  void _onTick(Duration elapsed) {
    final prev = _lastTick;
    _lastTick = elapsed;
    final dt = prev == null
        ? 1 / 60
        : ((elapsed - prev).inMicroseconds / 1e6).clamp(0.0, 0.1);
    _angle.value = (_angle.value + dt * 2 * math.pi / 24) % (2 * math.pi);
  }

  @override
  void didUpdateWidget(covariant _NowPlayingDisc old) {
    super.didUpdateWidget(old);
    if (old.animate != widget.animate) _syncTicker();
  }

  @override
  void dispose() {
    _playingSub?.cancel();
    _ticker.dispose();
    _angle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final fallback = Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.lerp(widget.accent, Colors.black, 0.35)!,
            Color.lerp(widget.accent, Colors.black, 0.82)!,
          ],
        ),
      ),
      child: Icon(
        Icons.album_rounded,
        size: widget.size * 0.34,
        color: Colors.white.withValues(alpha: 0.22),
      ),
    );

    final disc = Stack(
      fit: StackFit.expand,
      children: [
        if (widget.artPath != null)
          Image.file(
            File(widget.artPath!),
            fit: BoxFit.cover,
            gaplessPlayback: true,
            filterQuality: FilterQuality.high,
            cacheWidth: widget.size.round(),
          )
        else
          fallback,
        Positioned.fill(
          child: CustomPaint(painter: _VinylPainter(accent: widget.accent)),
        ),
      ],
    );

    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.55),
              blurRadius: widget.size * 0.09,
              offset: Offset(widget.size * 0.015, widget.size * 0.03),
            ),
            BoxShadow(
              color: widget.accent.withValues(alpha: 0.18),
              blurRadius: widget.size * 0.12,
              spreadRadius: widget.size * 0.01,
            ),
          ],
        ),
        child: ClipPath(
          clipper: const _VinylDiscClipper(),
          child: ValueListenableBuilder<double>(
            valueListenable: _angle,
            builder: (context, angle, child) =>
                Transform.rotate(angle: angle, child: child),
            child: disc,
          ),
        ),
      ),
    );
  }
}

class _VinylDiscClipper extends CustomClipper<Path> {
  const _VinylDiscClipper();

  @override
  Path getClip(Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.shortestSide / 2;
    return Path()
      ..fillType = PathFillType.evenOdd
      ..addOval(Rect.fromCircle(center: center, radius: radius))
      ..addOval(Rect.fromCircle(center: center, radius: radius * 0.05));
  }

  @override
  bool shouldReclip(_VinylDiscClipper oldClipper) => false;
}

class _VinylPainter extends CustomPainter {
  final Color accent;

  const _VinylPainter({required this.accent});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.shortestSide / 2;

    final vignetteRect = Rect.fromCircle(center: center, radius: radius);
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..shader = RadialGradient(
          colors: [
            Colors.transparent,
            Colors.black.withValues(alpha: 0.10),
            Colors.black.withValues(alpha: 0.38),
          ],
          stops: const [0.45, 0.78, 1.0],
        ).createShader(vignetteRect),
    );

    final groovePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1.0, radius * 0.002);
    for (var i = 0; i < 22; i++) {
      final rr = radius * (0.43 + i / 22 * 0.54);
      groovePaint.color = Colors.white.withValues(
        alpha: i.isEven ? 0.06 : 0.032,
      );
      canvas.drawCircle(center, rr, groovePaint);
    }

    final labelRadius = radius * 0.34;
    canvas.drawCircle(
      center,
      labelRadius,
      Paint()..color = const Color(0xFF08080B).withValues(alpha: 0.90),
    );
    final ringPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1.2, radius * 0.012);
    ringPaint.color = accent.withValues(alpha: 0.65);
    canvas.drawCircle(center, labelRadius * 0.90, ringPaint);
    ringPaint
      ..color = Colors.white.withValues(alpha: 0.20)
      ..strokeWidth = math.max(1.0, radius * 0.008);
    canvas.drawCircle(center, labelRadius * 0.64, ringPaint);
    canvas.drawCircle(center, labelRadius * 0.40, ringPaint);

    canvas.drawCircle(center, radius * 0.045, Paint()..color = Colors.black);
    canvas.drawCircle(
      center,
      radius * 0.09,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.0, radius * 0.012)
        ..color = Colors.white.withValues(alpha: 0.28),
    );

    canvas.drawCircle(
      center,
      radius - radius * 0.006,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = radius * 0.012
        ..color = Colors.white.withValues(alpha: 0.16),
    );
  }

  @override
  bool shouldRepaint(_VinylPainter old) => old.accent != accent;
}

/// Fondo alternativo del fullscreen: negro puro con barras del espectro REAL
/// del audio en reproducción (FFT de las muestras que están sonando). Solo se
/// suscribe al análisis mientras está montado; no hay animación simulada.
class _SpectrumBackdrop extends StatefulWidget {
  final Color accent;
  final bool animate;
  final FullscreenSpectrumStyle style;

  const _SpectrumBackdrop({
    required this.accent,
    required this.animate,
    required this.style,
  });

  @override
  State<_SpectrumBackdrop> createState() => _SpectrumBackdropState();
}

class _SpectrumBackdropState extends State<_SpectrumBackdrop>
    with SingleTickerProviderStateMixin {
  late final PlayerService _player;
  StreamSubscription<List<double>>? _sub;
  late final Ticker _ticker;
  late List<double> _target;
  late List<double> _display;
  late final ValueNotifier<List<double>> _bands;
  Duration? _lastTick;

  @override
  void initState() {
    super.initState();
    _player = context.read<PlayerService>();
    _target = List<double>.filled(kSpectrumBands, 0);
    _display = List<double>.filled(kSpectrumBands, 0);
    _bands = ValueNotifier<List<double>>(List.unmodifiable(_display));
    _ticker = createTicker(_onTick);
    _sub = _player.spectrumStream.listen(_onBands, onError: (_) {});
    if (widget.animate) _ticker.start();
  }

  void _onBands(List<double> bands) {
    final next = List<double>.filled(kSpectrumBands, 0);
    for (var i = 0; i < kSpectrumBands && i < bands.length; i++) {
      next[i] = bands[i].clamp(0.0, 1.0).toDouble();
    }
    _target = next;
    if (!widget.animate) {
      _display = List<double>.of(next);
      _bands.value = List.unmodifiable(_display);
    }
  }

  void _onTick(Duration elapsed) {
    final prev = _lastTick;
    _lastTick = elapsed;
    final dt = prev == null
        ? 1 / 60
        : ((elapsed - prev).inMicroseconds / 1e6).clamp(0.001, 0.1);
    final speed = widget.style == FullscreenSpectrumStyle.blocks ? 26.0 : 18.0;
    final alpha = (1 - math.exp(-dt * speed)).clamp(0.0, 1.0);
    for (var i = 0; i < kSpectrumBands; i++) {
      final cur = _display[i];
      final tgt = _target[i];
      _display[i] = cur + (tgt - cur) * alpha;
    }
    _bands.value = List.unmodifiable(_display);
  }

  @override
  void didUpdateWidget(_SpectrumBackdrop old) {
    super.didUpdateWidget(old);
    if (widget.animate != old.animate) {
      if (widget.animate) {
        _lastTick = null;
        _ticker.start();
      } else {
        _ticker.stop();
        _lastTick = null;
        _display = List<double>.of(_target);
        _bands.value = List.unmodifiable(_display);
      }
    }
  }

  @override
  void dispose() {
    _sub?.cancel();
    _ticker.dispose();
    _bands.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: const Color(0xFF050505),
      child: RepaintBoundary(
        child: ValueListenableBuilder<List<double>>(
          valueListenable: _bands,
          builder: (context, bands, _) => CustomPaint(
            size: Size.infinite,
            painter: _SpectrumPainter(
              bands: bands,
              accent: widget.accent,
              style: widget.style,
            ),
          ),
        ),
      ),
    );
  }
}

/// Reduce las 84 bandas logarítmicas a 8 niveles pensados para el estilo de
/// barras: promedio + pico por tramo y curva de compresión con más ganancia,
/// para que las barras reaccionen a pasajes suaves.
List<double> spectrumBlockLevels(List<double> bands) {
  const barCount = 8;
  final count = bands.length;
  final result = List<double>.filled(barCount, 0);
  if (count == 0) return result;

  for (var i = 0; i < barCount; i++) {
    final start = i * count ~/ barCount;
    final end = (i + 1) * count ~/ barCount;
    var sum = 0.0;
    var peak = 0.0;
    for (var j = start; j < end; j++) {
      final v = bands[j].clamp(0.0, 1.0).toDouble();
      sum += v;
      if (v > peak) peak = v;
    }
    final average = sum / (end - start);
    final mixed = average * 0.65 + peak * 0.35;
    result[i] = (math.sqrt(mixed) * 1.35).clamp(0.0, 1.0).toDouble();
  }
  return result;
}

class _SpectrumPainter extends CustomPainter {
  final List<double> bands;
  final Color accent;
  final FullscreenSpectrumStyle style;

  const _SpectrumPainter({
    required this.bands,
    required this.accent,
    required this.style,
  });

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = const Color(0xFF050505),
    );

    if (style == FullscreenSpectrumStyle.blocks) {
      _paintBlocks(canvas, size);
      return;
    }

    final glowRect = Rect.fromLTWH(
      0,
      size.height * 0.42,
      size.width,
      size.height * 0.58,
    );
    canvas.drawRect(
      glowRect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.transparent, accent.withValues(alpha: 0.12)],
        ).createShader(glowRect),
    );

    final barCount = kSpectrumBands;
    final barW = size.width / barCount;
    final maxH = size.height * 0.38;
    final baseline = size.height;

    for (var i = 0; i < barCount; i++) {
      final energy = i < bands.length ? bands[i] : 0.0;
      final height = math.max(barW * 1.4, maxH * (0.04 + 0.96 * energy));
      final rect = Rect.fromLTWH(
        (i + 0.5) * barW - barW * 0.28,
        baseline - height,
        barW * 0.56,
        height,
      );
      final paint = Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            accent.withValues(alpha: 0.88),
            accent.withValues(alpha: 0.10),
          ],
        ).createShader(rect);
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, Radius.circular(barW * 0.28)),
        paint,
      );
    }
  }

  void _paintBlocks(Canvas canvas, Size size) {
    const barCount = 8;
    final levels = spectrumBlockLevels(bands);
    final gap = size.width * 0.008;
    final barW = (size.width - gap * (barCount - 1)) / barCount;
    final maxH = size.height * 0.44;
    final minH = math.max(maxH * 0.035, barW * 0.10);
    final baseline = size.height;

    for (var i = 0; i < barCount; i++) {
      final height = minH + (maxH - minH) * levels[i];
      final rect = Rect.fromLTWH(
        i * (barW + gap),
        baseline - height,
        barW,
        height,
      );
      final paint = Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            accent.withValues(alpha: 0.56),
            accent.withValues(alpha: 0.26),
          ],
        ).createShader(rect);
      canvas.drawRect(rect, paint);
    }
  }

  @override
  bool shouldRepaint(_SpectrumPainter old) =>
      old.accent != accent ||
      old.style != style ||
      !listEquals(old.bands, bands);
}

/// Fondo líquido vía fragment shader (shaders/liquid_bg.frag): fbm con doble domain warping, flujo continuo borde a borde, sin viñeta. Los colores llegan ya interpolados desde [_AnimatedBackdropState._shown].
class _LiquidPainter extends CustomPainter {
  final ui.FragmentProgram program;
  final double time;
  final List<Color> colors;

  _LiquidPainter(this.program, this.time, this.colors);

  @override
  void paint(Canvas canvas, Size size) {
    // Orden de uniforms = orden de declaración en el .frag (sin sampler). r/g/b ya vienen normalizados 0..1 (colores double en Flutter).
    final shader = program.fragmentShader()
      ..setFloat(0, size.width)
      ..setFloat(1, size.height)
      ..setFloat(2, time)
      ..setFloat(3, colors[0].r)
      ..setFloat(4, colors[0].g)
      ..setFloat(5, colors[0].b)
      ..setFloat(6, colors[1].r)
      ..setFloat(7, colors[1].g)
      ..setFloat(8, colors[1].b)
      ..setFloat(9, colors[2].r)
      ..setFloat(10, colors[2].g)
      ..setFloat(11, colors[2].b);
    canvas.drawRect(Offset.zero & size, Paint()..shader = shader);
  }

  @override
  bool shouldRepaint(_LiquidPainter old) =>
      old.time != time || !listEquals(old.colors, colors);
}

/// FALLBACK sin shader: manchas de acuarela sobre negro.
class _WatercolorPainter extends CustomPainter {
  final double t;
  final List<Color> colors;

  _WatercolorPainter({required this.t, required this.colors});

  static const _anchors = <(double, double)>[
    (0.14, 0.24),
    (0.86, 0.18),
    (0.80, 0.84),
    (0.16, 0.86),
    (0.52, 0.06),
    (0.48, 0.96),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    // Base negra pura: el contraste de las letras manda.
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = const Color(0xFF050505),
    );

    final r = size.shortestSide;
    var k = 0;
    for (var i = 0; i < colors.length; i++) {
      final c = Color.lerp(colors[i], Colors.black, 0.30)!;
      final speed = i.isEven ? 1.0 : 2.0;
      for (var j = 0; j < 2; j++, k++) {
        final (ax, ay) = _anchors[k % _anchors.length];
        final ph = k * 2.39996; // ángulo áureo: derivas desincronizadas
        final cx = size.width * ax + r * 0.10 * math.sin(t * speed + ph);
        final cy = size.height * ay + r * 0.07 * math.cos(t * speed * 2 - ph);
        _wash(
          canvas,
          Offset(cx, cy),
          r * (j == 0 ? 0.46 : 0.60),
          c.withValues(alpha: j == 0 ? 0.20 : 0.11),
        );
      }
    }

    // Sin viñeta: el fluido cubre todo el lienzo borde a borde.
  }

  void _wash(Canvas canvas, Offset center, double r, Color color) {
    void circle(Offset off, double radius, Color col) {
      final c = center + off;
      canvas.drawCircle(
        c,
        radius,
        Paint()
          ..shader = RadialGradient(
            colors: [
              col,
              col.withValues(alpha: col.a * 0.45),
              col.withValues(alpha: 0),
            ],
            stops: const [0.0, 0.55, 1.0],
          ).createShader(Rect.fromCircle(center: c, radius: radius)),
      );
    }

    circle(Offset.zero, r, color);
    circle(
      Offset(r * 0.55, -r * 0.34),
      r * 0.72,
      color.withValues(alpha: color.a * 0.7),
    );
    circle(
      Offset(-r * 0.48, r * 0.42),
      r * 0.66,
      color.withValues(alpha: color.a * 0.6),
    );
  }

  @override
  bool shouldRepaint(_WatercolorPainter old) =>
      old.t != t || !listEquals(old.colors, colors);
}

class _LyricsToggleButton extends StatelessWidget {
  final bool active;
  final Color accent;
  final VoidCallback onTap;

  const _LyricsToggleButton({
    required this.active,
    required this.accent,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Tooltip(
      message: l10n.lyrics,
      child: Material(
        color: active
            ? accent.withValues(alpha: 0.42)
            : Colors.white.withValues(alpha: 0.10),
        shape: StadiumBorder(
          side: BorderSide(
            color: active
                ? accent.withValues(alpha: 0.80)
                : Colors.white.withValues(alpha: 0.16),
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(24),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  active ? Icons.album_rounded : Icons.lyrics_rounded,
                  size: 18,
                  color: Colors.white,
                ),
                const SizedBox(width: 8),
                Text(
                  l10n.lyrics,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ── Contenedor flotante de controles ──────────────────────────────────────

/// Píldora glass con el transporte, bajo el artwork en el stack raíz (hit-test garantizado). Hover propio: aparece al entrar el cursor y se oculta con retardo al salir.
class _FloatingControls extends StatefulWidget {
  const _FloatingControls();

  @override
  State<_FloatingControls> createState() => _FloatingControlsState();
}

class _FloatingControlsState extends State<_FloatingControls> {
  bool _hovered = false;
  Timer? _hideTimer;

  void _show() {
    _hideTimer?.cancel();
    if (!_hovered) setState(() => _hovered = true);
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(milliseconds: 300), () {
      if (mounted) setState(() => _hovered = false);
    });
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => _show(),
      onExit: (_) => _scheduleHide(),
      child: AnimatedOpacity(
        opacity: _hovered ? 1 : 0,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
        // SIN contenedor: botones sueltos sobre el fondo.
        child: const _TransportControls(),
      ),
    );
  }
}

// ── Columna izquierda: artwork ────────────────────────────────────────────

class _LeftColumn extends StatelessWidget {
  final double artSide;
  final Track? track;

  /// Ruta del archivo de artwork en disco (null mientras carga).
  final String? artPath;

  const _LeftColumn({
    required this.artSide,
    required this.track,
    required this.artPath,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return _Artwork(
      artSide: artSide,
      artPath: artPath,
      fallback: Container(
        color: theme.colorScheme.surfaceContainerHigh,
        child: Icon(
          Icons.music_note_rounded,
          size: artSide / 4,
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

/// Portada con detalle de PAUSA: al pausar hace un scale-down sutil
/// (0.955) con animación suave; al reproducir vuelve a 1.0.
class _Artwork extends StatefulWidget {
  final double artSide;
  final String? artPath;
  final Widget fallback;

  const _Artwork({
    required this.artSide,
    required this.artPath,
    required this.fallback,
  });

  @override
  State<_Artwork> createState() => _ArtworkState();
}

class _ArtworkState extends State<_Artwork> {
  late bool _playing = context.read<PlayerService>().isPlaying;
  StreamSubscription<bool>? _playingSub;

  @override
  void initState() {
    super.initState();
    _playingSub = context.read<PlayerService>().playing.listen((p) {
      if (mounted && p != _playing) setState(() => _playing = p);
    });
  }

  @override
  void dispose() {
    _playingSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Sin AnimatedSwitcher: el crossfade forzaba decodificar 2 imágenes en GPU a la vez. Swap directo + scale de pausa.
    return SizedBox(
      width: widget.artSide,
      height: widget.artSide,
      child: AnimatedScale(
        scale: _playing ? 1.0 : 0.955,
        duration: const Duration(milliseconds: 450),
        curve: Curves.easeOutCubic,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: SizedBox(
            width: widget.artSide,
            height: widget.artSide,
            child: widget.artPath != null
                ? Image.file(
                    File(widget.artPath!),
                    fit: BoxFit.cover,
                    gaplessPlayback: true,
                    filterQuality: FilterQuality.high,
                    cacheWidth: widget.artSide.round(),
                  )
                : widget.fallback,
          ),
        ),
      ),
    );
  }
}

/// Controles de transporte + progreso bajo el artwork grande. Modos (shuffle/repeat/preparando) son ValueNotifiers del player; posición/duración/playing llegan por stream con throttle propio.
class _TransportControls extends StatefulWidget {
  const _TransportControls();

  @override
  State<_TransportControls> createState() => _TransportControlsState();
}

class _TransportControlsState extends State<_TransportControls> {
  double? _dragValue;
  Duration _position = Duration.zero;
  Duration _total = Duration.zero;
  bool _playing = false;

  StreamSubscription<Duration>? _posSub;
  StreamSubscription<Duration?>? _durSub;
  StreamSubscription<bool>? _playingSub;
  DateTime _lastPosFrame = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  void initState() {
    super.initState();
    final player = context.read<PlayerService>();
    _position = player.positionValue;
    _total = player.durationValue ?? Duration.zero;
    _playing = player.isPlaying;
    _posSub = player.position.listen((p) {
      // Throttle ~250ms: mismo criterio que el player bar.
      final now = DateTime.now();
      if (!mounted ||
          (p != Duration.zero &&
              now.difference(_lastPosFrame) <
                  const Duration(milliseconds: 250))) {
        return;
      }
      _lastPosFrame = now;
      setState(() => _position = p);
    });
    _durSub = player.duration.listen((d) {
      if (mounted) setState(() => _total = d ?? Duration.zero);
    });
    _playingSub = player.playing.listen((p) {
      if (mounted) setState(() => _playing = p);
    });
  }

  @override
  void dispose() {
    _posSub?.cancel();
    _durSub?.cancel();
    _playingSub?.cancel();
    super.dispose();
  }

  static String _fmt(Duration d) {
    final m = d.inMinutes.remainder(60).toString().padLeft(2, ' ');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final player = context.read<PlayerService>();
    final l10n = AppLocalizations.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    // MISMO acento que el miniplayer y el panel de lyrics: el color extraído
    // del artwork (accentColor), no el derivado del tema.
    final accent =
        context.watch<ThemeController>().accentColor ??
        theme.colorScheme.primary;
    final progress = _total.inMilliseconds > 0
        ? (_position.inMilliseconds / _total.inMilliseconds).clamp(0.0, 1.0)
        : 0.0;
    final shown = _dragValue ?? progress;

    return Column(
      children: [
        // Transporte idéntico al player bar: fila compacta centrada (shuffle | prev | play | next | repeat), no repartida a los bordes. Escalado ~1.4× por la distancia del fullscreen.
        ValueListenableBuilder<String?>(
          valueListenable: player.preparingTrackId,
          builder: (context, preparingId, _) {
            final preparing = preparingId != null;

            // Transporte con el estilo "tile" del player de Android:
            // contenedores translúcidos redondeados (white @ 10%, radio 14)
            // con el glifo centrado; el activo toma el acento.
            return Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                ValueListenableBuilder<bool>(
                  valueListenable: player.shuffle,
                  builder: (context, on, _) => _TileControl(
                    width: 56,
                    height: 52,
                    icon: Icons.shuffle_rounded,
                    iconSize: 24,
                    color: on ? accent : accent.withValues(alpha: 0.45),
                    tooltip: on ? l10n.shuffleOn : l10n.shuffle,
                    onTap: player.toggleShuffle,
                  ),
                ),
                const SizedBox(width: 10),
                _TileControl(
                  // Mismo tamaño que tenía el botón de play (72×52).
                  width: 72,
                  height: 52,
                  icon: Icons.skip_previous_rounded,
                  iconSize: 28,
                  color: accent,
                  tooltip: l10n.previous,
                  onTap: player.previous,
                ),
                const SizedBox(width: 10),
                _TileControl(
                  width: 72,
                  height: 52,
                  icon: _playing
                      ? Icons.pause_rounded
                      : Icons.play_arrow_rounded,
                  iconSize: 32,
                  color: accent,
                  tooltip: _playing ? l10n.pause : l10n.play,
                  loading: preparing,
                  onTap: player.togglePlayPause,
                ),
                const SizedBox(width: 10),
                _TileControl(
                  width: 72,
                  height: 52,
                  icon: Icons.skip_next_rounded,
                  iconSize: 28,
                  color: accent,
                  tooltip: l10n.next,
                  onTap: player.next,
                ),
                const SizedBox(width: 10),
                ValueListenableBuilder<LoopMode>(
                  valueListenable: player.repeatMode,
                  builder: (context, mode, _) => _TileControl(
                    width: 56,
                    height: 52,
                    icon: mode == LoopMode.one
                        ? Icons.repeat_one_rounded
                        : Icons.repeat_rounded,
                    iconSize: 24,
                    color: mode != LoopMode.off
                        ? accent
                        : accent.withValues(alpha: 0.45),
                    tooltip: switch (mode) {
                      LoopMode.off => l10n.repeatOff,
                      LoopMode.all => l10n.repeatAll,
                      LoopMode.one => l10n.repeatOne,
                    },
                    onTap: player.toggleRepeat,
                  ),
                ),
              ],
            );
          },
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Text(
              _fmt(_total * shown),
              style: theme.textTheme.labelSmall?.copyWith(
                color: muted,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: SliderTheme(
                // MISMA barra que el player bar: línea fina sin pulgar.
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 3,
                  thumbShape: const RoundSliderThumbShape(
                    enabledThumbRadius: 0,
                  ),
                  overlayShape: const RoundSliderOverlayShape(overlayRadius: 0),
                  showValueIndicator: ShowValueIndicator.never,
                  activeTrackColor: accent,
                ),
                child: Slider(
                  value: shown,
                  onChanged: _total.inMilliseconds > 0
                      ? (v) => setState(() => _dragValue = v)
                      : null,
                  onChangeEnd: _total.inMilliseconds > 0
                      ? (v) {
                          player.seek(_total * v);
                          setState(() => _dragValue = null);
                        }
                      : null,
                ),
              ),
            ),
            const SizedBox(width: 14),
            Text(
              _fmt(_total),
              style: theme.textTheme.labelSmall?.copyWith(
                color: muted,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ],
    );
  }
}

// ── Cabecera central ──────────────────────────────────────────────────────

class _CenterHeader extends StatelessWidget {
  final Track? track;

  const _CenterHeader({required this.track});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final midWidth = MediaQuery.sizeOf(context).width * 0.32;
    return Padding(
      padding: const EdgeInsets.only(top: 44),
      child: SizedBox(
        width: midWidth,
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 400),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeIn,
          transitionBuilder: (child, anim) => FadeTransition(
            opacity: anim,
            child: SlideTransition(
              position: Tween(
                begin: const Offset(0, 0.15),
                end: Offset.zero,
              ).animate(anim),
              child: child,
            ),
          ),
          child: KeyedSubtree(
            key: ValueKey(track?.id),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  track?.title ?? '',
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  track?.artist ?? '',
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyLarge?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Control "tile" del transporte fullscreen: contenedor translúcido
/// redondeado con el glifo centrado, mismo lenguaje visual que el player
/// expandido de Android (white @ 10%, radio 14).
class _TileControl extends StatelessWidget {
  final IconData icon;
  final double iconSize;
  final double width;
  final double height;
  final Color color;
  final String? tooltip;
  final VoidCallback? onTap;
  final bool loading;

  const _TileControl({
    required this.icon,
    required this.iconSize,
    required this.width,
    required this.height,
    required this.color,
    this.tooltip,
    this.onTap,
    this.loading = false,
  });

  @override
  Widget build(BuildContext context) {
    final Widget button = Opacity(
      opacity: onTap == null ? 0.45 : 1.0,
      child: Material(
        color: color.withValues(alpha: onTap == null ? 0.06 : 0.10),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            width: width,
            height: height,
            child: Center(
              child: loading
                  ? SizedBox(
                      width: iconSize - 4,
                      height: iconSize - 4,
                      child: CircularProgressIndicator(strokeWidth: 2.5),
                    )
                  : Icon(icon, size: iconSize, color: color),
            ),
          ),
        ),
      ),
    );
    if (tooltip == null) return button;
    return Tooltip(message: tooltip!, child: button);
  }
}
