import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/app_log.dart';
import '../../core/lyrics/lyrics_timeline.dart';
import '../../core/synced_lyrics.dart';
import '../../l10n/generated/app_localizations.dart';
import '../../services/artwork_palette_service.dart';
import 'lyrics_line_layout.dart';
import 'lyrics_line_painter.dart';

export '../../core/lyrics/lyrics_timeline.dart' show kGapMarker;

class LyricsDisplay extends StatefulWidget {
  final SyncedLyrics lyrics;
  final ValueNotifier<Duration> positionNotifier;
  final ValueListenable<Duration>? durationNotifier;
  final String? audioPath;
  final Duration lyricsOffset;
  final void Function(Duration)? onTap;

  /// Share mode: indices of SELECTED ORIGINAL lines (from
  /// `lyrics.lines`; inserted gap lines are never selected).
  final Set<int> selectedLines;

  /// Share mode: tap on a visible line reports its ORIGINAL index (null
  /// for inserted gap lines, which are not selectable).
  final ValueChanged<int>? onLineSelected;

  /// Extra opacity for non-selected lines while share mode is active.
  final double unselectedOpacity;
  final Color? accentColor;
  final bool? sweepEnabled;

  /// Floating "sync to current line" pill after manual scrolling.
  final bool showSyncButton;

  final bool embedded;

  const LyricsDisplay({
    super.key,
    required this.lyrics,
    required this.positionNotifier,
    this.durationNotifier,
    this.audioPath,
    this.lyricsOffset = Duration.zero,
    this.onTap,
    this.selectedLines = const <int>{},
    this.onLineSelected,
    this.unselectedOpacity = 1.0,
    this.accentColor,
    this.sweepEnabled,
    this.showSyncButton = true,
    this.embedded = false,
  });

  @override
  State<LyricsDisplay> createState() => _LyricsDisplayState();
}

class _LyricsDisplayState extends State<LyricsDisplay>
    with AutomaticKeepAliveClientMixin {
  late ScrollController _controller;
  bool _showSyncButton = false;
  int _lastAutoScrolledIndex = -1;
  bool _userHasScrolled = false;
  Timer? _userScrollTimer;
  double? _layoutWidth;
  List<double?>? _lineHeights;
  LyricsTimeline? _heightTimeline;
  double? _heightLayoutWidth;
  TextScaler? _heightTextScaler;
  TextDirection? _heightTextDirection;

  bool _pendingSnap = false;

  LyricsTimeline? _timeline;
  SyncedLyrics? _lastLyrics;
  Duration? _timelineTotalDuration;
  bool _isSweepEnabled = false;

  final ValueNotifier<int> _activeIndex = ValueNotifier<int>(-1);

  @override
  bool get wantKeepAlive => true;

  Duration get _totalDuration =>
      widget.durationNotifier?.value ?? const Duration(seconds: 5);

  LyricsTimeline get _lyricsTimeline {
    final total = _totalDuration;
    if (_lastLyrics != widget.lyrics || _timelineTotalDuration != total) {
      _lastLyrics = widget.lyrics;
      _timelineTotalDuration = total;
      _timeline = LyricsTimeline.fromSynced(
        widget.lyrics,
        totalDuration: total,
      );
    }
    return _timeline!;
  }

  List<LyricsTimedLine> get _lines => _lyricsTimeline.lines;

  // Active display index (gaps included), same semantics as
  // SyncedLyrics.getCurrentLineIndex.
  int _computeActiveDisplayIndex(Duration position) {
    return _lyricsTimeline.activeIndex(position - widget.lyricsOffset);
  }

  void _onPositionChanged() {
    final di = _computeActiveDisplayIndex(widget.positionNotifier.value);
    if (di == _activeIndex.value) return;
    _activeIndex.value = di;
    _onActiveIndexChanged(di);
  }

  @override
  void initState() {
    super.initState();
    _controller = ScrollController(onAttach: _onViewportAttached);
    _controller.addListener(_checkButtonVisibility);
    widget.positionNotifier.addListener(_onPositionChanged);
    _onPositionChanged();
    _loadSweepSetting();
  }

  Future<void> _loadSweepSetting() async {
    if (widget.sweepEnabled != null) {
      if (mounted && widget.sweepEnabled != _isSweepEnabled) {
        setState(() => _isSweepEnabled = widget.sweepEnabled!);
      }
      return;
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      final enabled = prefs.getBool('lyrics_sweep_enabled') ?? false;
      if (mounted && enabled != _isSweepEnabled) {
        setState(() => _isSweepEnabled = enabled);
      }
    } catch (_) {}
  }

  @override
  void didUpdateWidget(LyricsDisplay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.sweepEnabled != widget.sweepEnabled) _loadSweepSetting();
    final embeddedChanged = oldWidget.embedded != widget.embedded;
    final lyricsChanged = oldWidget.lyrics != widget.lyrics;
    if (embeddedChanged || lyricsChanged) {
      if (embeddedChanged) {
        // Cambia el padding del ListView (4/72 embebido vs 200/200 normal):
        // el offset previo queda fuera de rango y la línea activa salta.
        _userHasScrolled = false;
        _userScrollTimer?.cancel();
        _userScrollTimer = null;
        _lastViewport = -1;
      }
      if (lyricsChanged) {
        _invalidateLineHeights();
        if (!_userHasScrolled) _showSyncButton = false;
        _loadSweepSetting();
      }
      _lastAutoScrolledIndex = -1;
      _onPositionChanged();
      // Al cambiar de letras (upgrade progresivo line→word, búsqueda manual,
      // restore con posición avanzada) se recentra la línea activa con una
      // animación corta, sin resetear el scroll manual del usuario. Antes
      // se hacía un snap instantáneo que se veía como un salto al llegar la
      // versión word-by-word.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (embeddedChanged) {
          _snapToCurrentLine();
          return;
        }
        if (_userHasScrolled || !_controller.hasClients) return;
        final di = _activeIndex.value;
        if (di < 0) return;
        _lastAutoScrolledIndex = di;
        _animateToLine(di, duration: const Duration(milliseconds: 250));
      });
    } else if (oldWidget.audioPath != widget.audioPath ||
        oldWidget.lyricsOffset != widget.lyricsOffset) {
      _onPositionChanged();
    }
  }

  @override
  void dispose() {
    _openSnapTimer?.cancel();
    _userScrollTimer?.cancel();
    widget.positionNotifier.removeListener(_onPositionChanged);
    _controller.removeListener(_checkButtonVisibility);
    _controller.dispose();
    super.dispose();
  }

  void _invalidateLineHeights() {
    _lineHeights = null;
    _heightTimeline = null;
    _heightLayoutWidth = null;
    _heightTextScaler = null;
    _heightTextDirection = null;
  }

  List<double?> _ensureLineHeights() {
    final timeline = _lyricsTimeline;
    final width = _layoutWidth;
    final scaler = _heightTextScaler;
    final direction = _heightTextDirection;
    if (_lineHeights == null ||
        _heightTimeline != timeline ||
        _heightLayoutWidth != width ||
        _heightTextScaler != scaler ||
        _heightTextDirection != direction) {
      _heightTimeline = timeline;
      _heightLayoutWidth = width;
      _heightTextScaler = scaler;
      _heightTextDirection = direction;
      _lineHeights = List<double?>.filled(timeline.lines.length, null);
    }
    return _lineHeights!;
  }

  double _lineHeightFor(int index, List<double?> heights) {
    final cached = heights[index];
    if (cached != null) return cached;
    final line = _lines[index];
    final width = _layoutWidth ?? 0.0;
    final height = measureLyricsLineHeight(
      line: line,
      maxWidth: math.max(0.0, width - 48.0),
      style: kLyricsBaseStyle,
      textDirection: _heightTextDirection ?? TextDirection.ltr,
      textScaler: _heightTextScaler ?? TextScaler.noScaling,
    );
    heights[index] = height;
    return height;
  }

  double? _centerOffsetFor(int di) {
    if (!_controller.hasClients) return null;
    final width = _layoutWidth;
    if (width == null || width <= 0.0) return null;
    final lineCount = _lines.length;
    if (di < 0 || di >= lineCount) return null;

    final heights = _ensureLineHeights();
    final padTop = widget.embedded ? 4.0 : 200.0;
    var top = padTop;
    for (var i = 0; i < di; i++) {
      top += _lineHeightFor(i, heights) + 24.0;
    }
    final itemHeight = _lineHeightFor(di, heights) + 24.0;
    final viewport = _controller.position.viewportDimension;
    final target = top + (itemHeight - viewport) * 0.5;
    return target
        .clamp(
          _controller.position.minScrollExtent,
          _controller.position.maxScrollExtent,
        )
        .toDouble();
  }

  void _checkButtonVisibility() {
    final di = _activeIndex.value;
    if (di < 0 || !_controller.hasClients) {
      if (_showSyncButton) setState(() => _showSyncButton = false);
      return;
    }
    final target = _centerOffsetFor(di);
    if (target == null) return;
    final isFar =
        (_controller.offset - target).abs() >
        _controller.position.viewportDimension / 3;
    if (_showSyncButton != isFar) setState(() => _showSyncButton = isFar);
  }

  /// Anima SOLO la lista interna hasta centrar la línea [di]. La altura de
  /// cada línea sale del layout cacheado (no de los widgets construidos),
  /// así el destino es exacto aunque la línea todavía no exista en pantalla.
  bool _revealLine(int di, {required Duration duration}) {
    if (!_controller.hasClients) return false;
    final target = _centerOffsetFor(di);
    if (target == null) return false;
    if (duration == Duration.zero) {
      _controller.jumpTo(target);
    } else {
      _controller.animateTo(
        target,
        duration: duration,
        curve: kLyricsScrollCurve,
      );
    }
    return true;
  }

  void _animateToLine(int di, {required Duration duration}) {
    if (_revealLine(di, duration: duration)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _revealLine(di, duration: duration);
    });
  }

  void _cancelUserScrollTimer() {
    _userScrollTimer?.cancel();
    _userScrollTimer = null;
  }

  void _onUserScroll(ScrollDirection direction) {
    if (direction == ScrollDirection.idle) return;
    _userHasScrolled = true;
    _cancelUserScrollTimer();
    _userScrollTimer = Timer(const Duration(seconds: 25), () {
      _userScrollTimer = null;
      if (mounted && _userHasScrolled) _syncToCurrentLine();
    });
  }

  void _syncToCurrentLine() {
    final di = _activeIndex.value;
    _cancelUserScrollTimer();
    if (di < 0 || !_controller.hasClients) return;
    _animateToLine(di, duration: kLyricsScrollDuration);
    _lastAutoScrolledIndex = di;
    _userHasScrolled = false;
    setState(() => _showSyncButton = false);
  }

  void _onViewportAttached(ScrollPosition position) {
    if (_pendingSnap) return;
    _pendingSnap = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _snapToCurrentLine();
    });
  }

  // Instantly snaps scroll to current line. Runs on viewport attach
  // and initial mount to ensure lyrics always start centered.
  void _snapToCurrentLine() {
    _pendingSnap = false;
    _cancelUserScrollTimer();
    final di = _computeActiveDisplayIndex(widget.positionNotifier.value);
    _activeIndex.value = di;
    _lastAutoScrolledIndex = di;
    _userHasScrolled = false;
    if (mounted) setState(() => _showSyncButton = false);
    if (!_controller.hasClients || di < 0) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_controller.hasClients || di < 0) return;
      _revealLine(di, duration: Duration.zero);
    });
  }

  // ── Centrar al ABRIR ────────────────────────────────────────────────
  // El sheet de letras se monta COLAPSADO (solo el handle) y luego crece:
  // el snap de "viewport attach" corre en el mount (colapsado, sin renglones
  // medibles) y NO vuelve a correr al abrir. Aquí se detecta el CRECIMIENTO
  // del viewport (colapsado → abierto) vía ScrollMetricsNotification y se
  // recentra la línea activa al abrir y otra vez al terminar la animación de
  // altura del contenedor.
  double _lastViewport = -1;
  Timer? _openSnapTimer;

  bool _onViewportMetrics(ScrollMetricsNotification n) {
    final vp = n.metrics.viewportDimension;
    final wasCompact = _lastViewport >= 0 && _lastViewport < 150;
    _lastViewport = vp;
    if (!wasCompact || vp < 150) return false;
    // Cruzó de colapsado a abierto: centrar la línea focus (post-frame) y
    // de nuevo al completar la animación de altura (~220ms).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _snapToCurrentLine();
    });
    _openSnapTimer?.cancel();
    _openSnapTimer = Timer(const Duration(milliseconds: 350), () {
      if (mounted) _snapToCurrentLine();
    });
    return false;
  }

  void _onActiveIndexChanged(int di) {
    if (di < 0 || !_controller.hasClients) return;
    if (_userHasScrolled) {
      _checkButtonVisibility();
      return;
    }
    if (di != _lastAutoScrolledIndex) {
      _lastAutoScrolledIndex = di;
      _animateToLine(di, duration: kLyricsScrollDuration);
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    countBuild('lyricsD');
    final l10n = AppLocalizations.of(context);
    _heightTextScaler = MediaQuery.textScalerOf(context);
    _heightTextDirection = Directionality.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        _layoutWidth = constraints.hasBoundedWidth
            ? constraints.maxWidth
            : MediaQuery.sizeOf(context).width;
        return Stack(
          children: [
            ShaderMask(
              shaderCallback: (rect) => const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Colors.transparent,
                  Colors.black,
                  Colors.black,
                  Colors.transparent,
                ],
                stops: [0.0, 0.1, 0.9, 1.0],
              ).createShader(rect),
              blendMode: BlendMode.dstIn,
              child: NotificationListener<UserScrollNotification>(
                onNotification: (n) {
                  _onUserScroll(n.direction);
                  return false;
                },
                child: NotificationListener<ScrollMetricsNotification>(
                  onNotification: _onViewportMetrics,
                  child: ScrollConfiguration(
                    behavior: ScrollConfiguration.of(
                      context,
                    ).copyWith(scrollbars: false),
                    child: ListView.builder(
                      controller: _controller,
                      // Sin RepaintBoundary por línea: con Impeller (Android) el
                      // texto rasterizado en caché y trasladado bajo el fade del
                      // ShaderMask tiembla (los glifos saltan al desplazarse).
                      // Al pintar las líneas directamente en la capa del ListView
                      // se rasterizan en su posición real cada frame, igual que
                      // cuando el karaoke está activo y repinta las líneas.
                      addRepaintBoundaries: false,
                      // Embebido: primer renglón a la altura del top del artwork
                      // (aire inferior solo para el anclaje de auto-scroll);
                      // normal: 200px arriba y abajo para centrar la línea activa.
                      padding: widget.embedded
                          ? const EdgeInsets.only(top: 4, bottom: 72)
                          : const EdgeInsets.symmetric(vertical: 200),
                      itemCount: _lines.length,
                      itemBuilder: (context, index) {
                        return ValueListenableBuilder<int>(
                          valueListenable: _activeIndex,
                          builder: (context, activeIndex, _) {
                            final isCurrent = index == activeIndex;
                            final line = _lines[index];
                            final orig = line.originalIndex;
                            final isSelected =
                                orig != null &&
                                widget.selectedLines.contains(orig);
                            final dimmed =
                                widget.unselectedOpacity < 1.0 && !isSelected;
                            Widget lineWidget = _KaraokeLine(
                              line: line,
                              isCurrent: isCurrent,
                              positionNotifier: widget.positionNotifier,
                              offset: widget.lyricsOffset,
                              // Selected lines always paint their text WHITE
                              // (share mode), regardless of the accent.
                              accentColor: isSelected
                                  ? Colors.white
                                  : widget.accentColor,
                              isSweepEnabled: _isSweepEnabled,
                            );
                            if (dimmed) {
                              lineWidget = Opacity(
                                opacity: widget.unselectedOpacity,
                                child: lineWidget,
                              );
                            }
                            // Share mode: a line tap SELECTS (original index)
                            // instead of seeking; gap lines are not selectable.
                            if (widget.onLineSelected != null) {
                              return GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: orig == null
                                    ? null
                                    : () => widget.onLineSelected!(orig),
                                child: Container(
                                  margin: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 2,
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                    vertical: 10,
                                  ),
                                  decoration: BoxDecoration(
                                    // Translucent white highlight (share mode):
                                    // keeps selection readable on any accent.
                                    color: isSelected
                                        ? Colors.white.withValues(alpha: 0.14)
                                        : Colors.transparent,
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                      color: isSelected
                                          ? Colors.white.withValues(alpha: 0.45)
                                          : Colors.transparent,
                                    ),
                                  ),
                                  child: lineWidget,
                                ),
                              );
                            }
                            return GestureDetector(
                              onTap: widget.onTap != null
                                  ? () => widget.onTap!(line.timestamp)
                                  : null,
                              behavior: HitTestBehavior.opaque,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 24,
                                  vertical: 12,
                                ),
                                child: lineWidget,
                              ),
                            );
                          },
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
            if (_showSyncButton && widget.showSyncButton)
              Positioned(
                bottom: 40,
                left: 0,
                right: 0,
                child: Center(
                  child: Material(
                    color: Colors.transparent,
                    child: MouseRegion(
                      cursor: SystemMouseCursors.click,
                      child: InkWell(
                        onTap: _syncToCurrentLine,
                        mouseCursor: SystemMouseCursors.click,
                        borderRadius: BorderRadius.circular(30),
                        child: Builder(
                          builder: (context) {
                            // La píldora se basta sola: fondo y tinta derivan del
                            // MISMO acento efectivo y la tinta es SIEMPRE el B/N
                            // opuesto al fondo de la píldora (nunca color acento:
                            // un acento cercano al umbral de luminancia quedaba
                            // casi invisible sobre su propio B/N invertido).
                            final effectiveAccent =
                                widget.accentColor ??
                                Theme.of(context).colorScheme.primary;
                            final pillBg = widget.embedded
                                ? effectiveAccent
                                : ArtworkPaletteService.prefersBlackInk(
                                    effectiveAccent,
                                  )
                                ? Colors.white
                                : Colors.black;
                            final ink =
                                ArtworkPaletteService.prefersBlackInk(pillBg)
                                ? Colors.black
                                : Colors.white;
                            return Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 24,
                                vertical: 12,
                              ),
                              decoration: BoxDecoration(
                                color: pillBg,
                                borderRadius: BorderRadius.circular(30),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.sync_rounded,
                                    color: ink,
                                    size: 20,
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    l10n.syncLyrics,
                                    style: TextStyle(
                                      color: ink,
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

// ─── _ResyncScrollController ──────────────────────────────────────────

// ─── _KaraokeLine ─────────────────────────────────────────────────────
class _KaraokeLine extends StatefulWidget {
  final LyricsTimedLine line;
  final bool isCurrent;
  final ValueNotifier<Duration> positionNotifier;
  final Duration offset;
  final Color? accentColor;
  final bool isSweepEnabled;

  const _KaraokeLine({
    required this.line,
    required this.isCurrent,
    required this.positionNotifier,
    required this.offset,
    this.accentColor,
    this.isSweepEnabled = true,
  });

  @override
  State<_KaraokeLine> createState() => _KaraokeLineState();
}

class _KaraokeLineState extends State<_KaraokeLine> {
  // El acento pasa CRUDO (sin aclarados): los lyrics deben usar EXACTAMENTE
  // el mismo color que el miniplayer. La legibilidad ya la resuelve el
  // contraste del fondo en cada plataforma.
  static Color _readableAccent(Color c) => c;

  Color get _activeColor =>
      accentColor == null ? Colors.white : _readableAccent(accentColor!);

  Color get _inactiveColor => accentColor == null
      ? Colors.white.withValues(alpha: 0.3)
      : _readableAccent(accentColor!).withValues(alpha: 0.3);

  Color? get accentColor => widget.accentColor;

  Duration get startTime => widget.line.start;

  Duration get endTime => widget.line.end;

  bool get isCurrent => widget.isCurrent;

  bool get isSweepEnabled => widget.isSweepEnabled;

  LyricsLineLayout? _layout;
  List<LyricsToken>? _layoutTokens;
  double? _layoutWidth;
  TextDirection? _layoutDirection;
  TextScaler? _layoutScaler;
  LyricsLineRenderCache? _render;
  LyricsLineLayout? _renderLayout;
  Color? _renderActiveColor;
  Color? _renderInactiveColor;

  @override
  void dispose() {
    _render?.dispose();
    super.dispose();
  }

  LyricsLineLayout _geometryFor({
    required List<LyricsToken> tokens,
    required double maxWidth,
    required TextDirection direction,
    required TextScaler scaler,
  }) {
    final cached = _layout;
    if (cached != null &&
        identical(_layoutTokens, tokens) &&
        _layoutWidth == maxWidth &&
        _layoutDirection == direction &&
        _layoutScaler == scaler) {
      return cached;
    }
    final layout = LyricsLineLayout.build(
      tokens: tokens,
      maxWidth: maxWidth,
      style: kLyricsBaseStyle,
      textDirection: direction,
      textScaler: scaler,
    );
    _layout = layout;
    _layoutTokens = tokens;
    _layoutWidth = maxWidth;
    _layoutDirection = direction;
    _layoutScaler = scaler;
    return layout;
  }

  LyricsLineRenderCache _renderFor(
    LyricsLineLayout layout,
    TextDirection direction,
    TextScaler scaler,
  ) {
    final active = _activeColor;
    final inactive = _inactiveColor;
    final cached = _render;
    if (cached != null &&
        _renderLayout == layout &&
        _renderActiveColor == active &&
        _renderInactiveColor == inactive) {
      return cached;
    }
    final render = LyricsLineRenderCache.build(
      layout: layout,
      baseStyle: kLyricsBaseStyle,
      textDirection: direction,
      textScaler: scaler,
      activeColor: active,
      inactiveColor: inactive,
    );
    cached?.dispose();
    _render = render;
    _renderLayout = layout;
    _renderActiveColor = active;
    _renderInactiveColor = inactive;
    return render;
  }

  int _glowUntilMs(List<LyricsToken> tokens) {
    var until = 0;
    for (final token in tokens) {
      final start = token.start.inMilliseconds;
      final duration = math.max(1, token.end.inMilliseconds - start);
      final glowDuration = math
          .max(duration * kLyricsGlowRatio, kLyricsGlowMinMs)
          .round();
      final tokenUntil = start + glowDuration;
      if (tokenUntil > until) until = tokenUntil;
    }
    return until;
  }

  @override
  Widget build(BuildContext context) {
    countBuild('karaokeLine');
    final line = widget.line;
    final endMs = line.end.inMilliseconds;
    final isCurrent = widget.isCurrent;
    final isGap = line.isGap;
    final isSweepEnabled = widget.isSweepEnabled;
    final offset = widget.offset;
    final positionNotifier = widget.positionNotifier;
    final tokens = line.tokens;
    final karaoke = line.hasTimedWords;

    final currentMs = (positionNotifier.value - offset).inMilliseconds;
    final sweepUntilMs = line.sweepUntil?.inMilliseconds;
    final glowUntilMs = karaoke ? _glowUntilMs(tokens) : 0;
    final activeUntilMs = math.max(
      math.max(sweepUntilMs ?? 0, glowUntilMs),
      endMs + kLyricsExitFadeMs,
    );
    final hasStarted =
        karaoke && tokens.any((token) => token.start.inMilliseconds < endMs);
    final exitFadingNow =
        !isCurrent &&
        karaoke &&
        hasStarted &&
        currentMs >= endMs &&
        currentMs < endMs + kLyricsExitFadeMs;
    final currentSweeping = isCurrent && karaoke && currentMs < activeUntilMs;
    final needsTicks = isGap
        ? (isCurrent && isSweepEnabled)
        : (isSweepEnabled && (currentSweeping || exitFadingNow));

    Widget content;
    if (isGap) {
      content = needsTicks
          ? ValueListenableBuilder<Duration>(
              valueListenable: positionNotifier,
              builder: (context, position, _) => _buildDots(
                kLyricsBaseStyle,
                (position - offset).inMilliseconds,
              ),
            )
          : _buildDots(kLyricsBaseStyle, currentMs);
    } else {
      content = LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.hasBoundedWidth
              ? constraints.maxWidth
              : MediaQuery.sizeOf(context).width;
          final direction = Directionality.of(context);
          final scaler = MediaQuery.textScalerOf(context);
          final geometry = _geometryFor(
            tokens: tokens,
            maxWidth: width,
            direction: direction,
            scaler: scaler,
          );
          final render = _renderFor(geometry, direction, scaler);

          Widget buildForMs(int ms) {
            return Semantics(
              label: line.text,
              child: SizedBox(
                width: double.infinity,
                height: geometry.height,
                child: CustomPaint(
                  painter: LyricsLinePainter(
                    cache: render,
                    line: line,
                    isCurrent: isCurrent,
                    isSweepEnabled: isSweepEnabled,
                    currentMs: ms,
                  ),
                ),
              ),
            );
          }

          return needsTicks
              ? ValueListenableBuilder<Duration>(
                  valueListenable: positionNotifier,
                  builder: (context, position, _) =>
                      buildForMs((position - offset).inMilliseconds),
                )
              : buildForMs(currentMs);
        },
      );
    }

    return AnimatedScale(
      scale: isCurrent ? 1.0 : 0.95,
      duration: kLyricsLineScaleDuration,
      curve: kLyricsLineScaleCurve,
      alignment: Alignment.centerLeft,
      child: SizedBox(width: double.infinity, child: content),
    );
  }

  // Gap dots ('•••'): inactive=faint, active=sweep if karaoke on.
  Widget _buildDots(TextStyle baseStyle, int currentMs) {
    const dots = ['•', '•', '•'];
    final startMs = startTime.inMilliseconds;
    final endMs = math.max(startMs + 1, endTime.inMilliseconds);
    final window = math.max(1, (endMs - startMs) ~/ dots.length);

    {
      final children = <Widget>[];
      for (var i = 0; i < dots.length; i++) {
        final dot = dots[i];
        if (!isCurrent) {
          children.add(
            Text(dot, style: baseStyle.copyWith(color: _inactiveColor)),
          );
          continue;
        }
        if (!isSweepEnabled) {
          children.add(
            Text(dot, style: baseStyle.copyWith(color: _activeColor)),
          );
          continue;
        }
        final wStart = startMs + i * window;
        final wEnd = math.min(endMs, wStart + window);
        double progress;
        if (currentMs >= wEnd) {
          progress = 1.0;
        } else if (currentMs <= wStart) {
          progress = 0.0;
        } else {
          progress = (currentMs - wStart) / math.max(1, wEnd - wStart);
        }
        children.add(
          _SweepDot(
            text: dot,
            progress: progress.clamp(0.0, 1.0),
            style: baseStyle,
            activeColor: _activeColor,
            inactiveColor: _inactiveColor,
          ),
        );
      }
      return Wrap(
        alignment: WrapAlignment.start,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 6.0,
        runSpacing: 4.0,
        children: children,
      );
    }
  }
}

// ─── _SweepDot ───────────────────────────────────────────────────────

class _SweepDot extends StatelessWidget {
  final String text;
  final double progress;
  final TextStyle style;
  final Color activeColor;
  final Color inactiveColor;

  const _SweepDot({
    required this.text,
    required this.progress,
    required this.style,
    required this.activeColor,
    required this.inactiveColor,
  });

  @override
  Widget build(BuildContext context) {
    countBuild('karaokeWord');
    final p = progress.clamp(0.0, 1.0);
    if (p >= 1.0) {
      return Text(text, style: style.copyWith(color: activeColor));
    }
    if (p <= 0.0) {
      return Text(text, style: style.copyWith(color: inactiveColor));
    }
    return ShaderMask(
      shaderCallback: (rect) {
        return LinearGradient(
          colors: [
            activeColor,
            activeColor,
            activeColor.withValues(alpha: 0.6),
            inactiveColor,
          ],
          stops: [0.0, math.max(0.0, p - 0.15), p, math.min(1.0, p + 0.15)],
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          tileMode: TileMode.clamp,
        ).createShader(rect);
      },
      blendMode: BlendMode.srcIn,
      child: Text(text, style: style.copyWith(color: Colors.white)),
    );
  }
}
