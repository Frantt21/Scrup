import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/synced_lyrics.dart';
import '../../core/app_log.dart';
import '../../l10n/generated/app_localizations.dart';
import '../../services/artwork_palette_service.dart';

const String kGapMarker = '•••';
const int _kWordSyncOffsetMs = 150;
const double _kSweepRatio = 1.6;
const double _kSweepLead = 0.1;
const double _kSweepStartFrom = -0.2;
const double _kSweepStartTo = 1.4;
const double _kSweepEndFrom = -0.1;
const double _kSweepEndTo = 1.5;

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
  final Map<int, GlobalKey> _itemKeys = {};
  bool _showSyncButton = false;
  int _lastAutoScrolledIndex = -1;
  bool _userHasScrolled = false;

  bool _pendingSnap = false;

  bool _snapFromAttach = false;
  List<LyricLine> _processedLines = [];
  SyncedLyrics? _lastLyrics;
  bool _isSweepEnabled = false;

  /// Display → original line index (null for inserted gap lines).
  List<int?> _displayToOriginal = const [];

  final ValueNotifier<int> _activeIndex = ValueNotifier<int>(-1);

  @override
  bool get wantKeepAlive => true;

  List<LyricLine> get _lines {
    if (_lastLyrics != widget.lyrics) {
      _lastLyrics = widget.lyrics;
      _processedLines = _computeLinesWithGaps(widget.lyrics.lines);
    }
    return _processedLines;
  }

  Duration get _totalDuration =>
      widget.durationNotifier?.value ?? const Duration(seconds: 5);

  List<LyricLine> _computeLinesWithGaps(List<LyricLine> original) {
    if (original.isEmpty) {
      _displayToOriginal = const [];
      return [];
    }
    final result = <LyricLine>[];
    final mapping = <int?>[];
    if (original.first.timestamp.inSeconds > 10) {
      result.add(LyricLine(timestamp: Duration.zero, text: kGapMarker));
      mapping.add(null);
    }
    for (var i = 0; i < original.length; i++) {
      result.add(original[i]);
      mapping.add(i);
      if (i < original.length - 1) {
        final next = original[i + 1];
        final chars = original[i].text.length;
        var est = ((chars / 12.0) * 1000).toInt() + 1500;
        final dur = (next.timestamp - original[i].timestamp).inMilliseconds;
        if (est > dur - 1000) est = dur - 1000;
        final approx = original[i].timestamp + Duration(milliseconds: est);
        if (next.timestamp - approx > const Duration(seconds: 8)) {
          result.add(LyricLine(timestamp: approx, text: kGapMarker));
          mapping.add(null);
        }
      }
    }
    _displayToOriginal = mapping;
    return result;
  }

  // Active display index (gaps included), same semantics as
  // SyncedLyrics.getCurrentLineIndex.
  int _computeActiveDisplayIndex(Duration position) {
    final posMs = (position - widget.lyricsOffset).inMilliseconds;
    var exact = -1;
    for (var i = 0; i < _lines.length; i++) {
      if (_lines[i].timestamp.inMilliseconds <= posMs) {
        exact = i;
      } else {
        break;
      }
    }
    if (exact >= 0 && _lines[exact].hasWords) return exact;

    final adjustedPosMs = posMs + kCurrentLineAdvance.inMilliseconds;
    for (var i = _lines.length - 1; i >= 0; i--) {
      if (_lines[i].timestamp.inMilliseconds <= adjustedPosMs) return i;
    }
    return -1;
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
    for (var i = 0; i < _lines.length; i++) _itemKeys[i] = GlobalKey();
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
        _lastViewport = -1;
      }
      if (lyricsChanged) {
        _itemKeys.clear();
        for (var i = 0; i < _lines.length; i++) _itemKeys[i] = GlobalKey();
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
        _revealLineWhenReady(di, duration: const Duration(milliseconds: 250));
      });
    } else if (oldWidget.audioPath != widget.audioPath ||
        oldWidget.lyricsOffset != widget.lyricsOffset) {
      _onPositionChanged();
    }
  }

  @override
  void dispose() {
    _openSnapTimer?.cancel();
    widget.positionNotifier.removeListener(_onPositionChanged);
    _controller.removeListener(_checkButtonVisibility);
    _controller.dispose();
    super.dispose();
  }

  void _checkButtonVisibility() {
    final di = _activeIndex.value;
    if (di < 0 || !_controller.hasClients) {
      if (_showSyncButton) setState(() => _showSyncButton = false);
      return;
    }
    final key = _itemKeys[di];
    if (key?.currentContext == null) {
      if (!_showSyncButton) setState(() => _showSyncButton = true);
      return;
    }
    final ro = key!.currentContext!.findRenderObject();
    if (ro == null) return;
    final vp = RenderAbstractViewport.of(ro);
    final t = vp.getOffsetToReveal(ro, 0.5).offset;
    final isFar =
        (_controller.offset - t).abs() >
        _controller.position.viewportDimension / 3;
    if (_showSyncButton != isFar) setState(() => _showSyncButton = isFar);
  }

  /// Estima el offset que centra la línea [di] usando las líneas ya
  /// construidas como referencia. `di * 74` es solo el TOPE de una línea de
  /// una fila, no su centro: usarlo directo dejaba la línea activa pegada
  /// al borde superior al abrir/restaurar a mitad de canción.
  double _estimateLineOffset(int di) {
    if (!_controller.hasClients) return 0;
    final position = _controller.position;
    final viewport = position.viewportDimension;
    var avgHeight = 74.0;
    var count = 0;
    var sum = 0.0;
    int? nearestIndex;
    var nearestTop = 0.0;
    var nearestHeight = 74.0;
    for (final entry in _itemKeys.entries) {
      final ctx = entry.value.currentContext;
      if (ctx == null) continue;
      final ro = ctx.findRenderObject();
      if (ro == null || !ro.attached) continue;
      final h = ro.paintBounds.height;
      if (h <= 0) continue;
      count++;
      sum += h;
      if (nearestIndex == null ||
          (entry.key - di).abs() < (nearestIndex - di).abs()) {
        nearestIndex = entry.key;
        nearestHeight = h;
        nearestTop = RenderAbstractViewport.of(
          ro,
        ).getOffsetToReveal(ro, 0.0).offset;
      }
    }
    if (count > 0) avgHeight = sum / count;
    final top = nearestIndex == null
        ? di * avgHeight
        : nearestTop + (di - nearestIndex) * avgHeight;
    final target = top - (viewport - nearestHeight) * 0.5;
    return target
        .clamp(position.minScrollExtent, position.maxScrollExtent)
        .toDouble();
  }

  /// Si la línea aún no está construida (p. ej. tras un salto lejano), mueve
  /// la lista hacia su estimación y reintenta en el siguiente frame. Antes
  /// se hacía `jumpTo(est)` + `_revealLine` en el mismo frame: el layout
  /// todavía no había construido el destino, `_revealLine` fallaba y la
  /// línea activa quedaba arriba/descentrada hasta el siguiente cambio.
  void _revealLineWhenReady(
    int di, {
    required Duration duration,
    int attempt = 0,
  }) {
    if (_revealLine(di, duration: duration)) return;
    if (attempt >= 4 || !_controller.hasClients) return;
    final target = _estimateLineOffset(di);
    if ((_controller.offset - target).abs() > 0.5) {
      _controller.jumpTo(target);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_controller.hasClients) return;
      _revealLineWhenReady(di, duration: duration, attempt: attempt + 1);
    });
  }

  /// Anima SOLO la lista interna hasta centrar la línea [di]. A diferencia
  /// de `Scrollable.ensureVisible`, no recorre Scrollables ancestros (p. ej.
  /// el sheet del player) ni provoca saltos en contenedores externos.
  bool _revealLine(int di, {required Duration duration}) {
    if (di < 0 || di >= _itemKeys.length || !_controller.hasClients) {
      return false;
    }
    final ctx = _itemKeys[di]?.currentContext;
    if (ctx == null) return false;
    final ro = ctx.findRenderObject();
    if (ro == null || !ro.attached) return false;
    final vp = RenderAbstractViewport.of(ro);
    final target = vp
        .getOffsetToReveal(ro, 0.5)
        .offset
        .clamp(
          _controller.position.minScrollExtent,
          _controller.position.maxScrollExtent,
        )
        .toDouble();
    if (duration == Duration.zero) {
      _controller.jumpTo(target);
    } else {
      _controller.animateTo(
        target,
        duration: duration,
        curve: Curves.easeInOutCubic,
      );
    }
    return true;
  }

  void _syncToCurrentLine() {
    final di = _activeIndex.value;
    if (di < 0 || !_controller.hasClients) return;
    const duration = Duration(milliseconds: 600);
    if (!_revealLine(di, duration: duration)) {
      final target = _estimateLineOffset(di);
      if ((_controller.offset - target).abs() > 0.5) {
        _controller.jumpTo(target);
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _revealLineWhenReady(di, duration: duration);
      });
    }
    _lastAutoScrolledIndex = di;
    _userHasScrolled = false;
    setState(() => _showSyncButton = false);
  }

  void _onViewportAttached(ScrollPosition position) {
    if (_pendingSnap) return;
    _pendingSnap = true;
    _snapFromAttach = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _snapToCurrentLine();
    });
  }

  // Instantly snaps scroll to current line. Runs on viewport attach
  // and initial mount to ensure lyrics always start centered.
  void _snapToCurrentLine() {
    _pendingSnap = false;
    final di = _computeActiveDisplayIndex(widget.positionNotifier.value);
    _activeIndex.value = di;
    _lastAutoScrolledIndex = di;
    _userHasScrolled = false;
    if (!_controller.hasClients) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_controller.hasClients || di < 0) return;
      final target = _estimateLineOffset(di);
      if (_snapFromAttach || (_controller.offset - target).abs() > 400) {
        _controller.jumpTo(target);
      }
      _snapFromAttach = false;
      // El layout del nuevo offset ocurre en el siguiente frame; recién ahí
      // se puede centrar con la geometría real de la línea.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_controller.hasClients) return;
        _revealLineWhenReady(di, duration: Duration.zero);
      });
    });
    setState(() => _showSyncButton = false);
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
    // de nuevo al completar la animación de altura (~220ms) cuando los
    // renglones ya tienen su altura real (las líneas largas envuelven).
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
      const duration = Duration(milliseconds: 600);
      if (!_revealLine(di, duration: duration)) {
        final target = _estimateLineOffset(di);
        if ((_controller.offset - target).abs() > 0.5) {
          _controller.jumpTo(target);
        }
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _revealLineWhenReady(di, duration: duration);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    countBuild('lyricsD');
    final l10n = AppLocalizations.of(context);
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
              if (n.direction != ScrollDirection.idle) _userHasScrolled = true;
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
                        final isGap = line.text == kGapMarker;
                        final orig = index < _displayToOriginal.length
                            ? _displayToOriginal[index]
                            : null;
                        final isSelected =
                            orig != null && widget.selectedLines.contains(orig);
                        final dimmed =
                            widget.unselectedOpacity < 1.0 && !isSelected;
                        final Duration endTime;
                        if (isGap || !isCurrent) {
                          endTime = index < _lines.length - 1
                              ? _lines[index + 1].timestamp
                              : _totalDuration;
                        } else {
                          var j = index + 1;
                          while (j < _lines.length &&
                              _lines[j].text == kGapMarker) {
                            j++;
                          }
                          endTime = j < _lines.length
                              ? _lines[j].timestamp
                              : _totalDuration;
                        }
                        int? sweepUntilMs;
                        if (!isGap &&
                            line.words != null &&
                            line.words!.isNotEmpty) {
                          final lastStart =
                              line.words!.last.timestamp.inMilliseconds;
                          final lastEnd = math.max(
                            endTime.inMilliseconds,
                            lastStart + 600,
                          );
                          final lastDur = math.max(1, lastEnd - lastStart);
                          final finishedAt =
                              lastStart +
                              (lastDur * (_kSweepRatio - _kSweepLead)).round() -
                              _kWordSyncOffsetMs;
                          sweepUntilMs = math.max(
                            endTime.inMilliseconds,
                            finishedAt,
                          );
                        }
                        Widget lineWidget = _KaraokeLine(
                          line: line,
                          isCurrent: isCurrent,
                          isGap: isGap,
                          startTime: line.timestamp,
                          endTime: endTime,
                          positionNotifier: widget.positionNotifier,
                          offset: widget.lyricsOffset,
                          // Selected lines always paint their text WHITE
                          // (share mode), regardless of the accent.
                          accentColor: isSelected
                              ? Colors.white
                              : widget.accentColor,
                          isSweepEnabled: _isSweepEnabled,
                          sweepUntilMs: sweepUntilMs,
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
                              key: _itemKeys[index],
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
                            key: _itemKeys[index],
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
                              Icon(Icons.sync_rounded, color: ink, size: 20),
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
  }
}

// ─── _ResyncScrollController ──────────────────────────────────────────

// ─── _KaraokeLine ─────────────────────────────────────────────────────
class _KaraokeLine extends StatefulWidget {
  final LyricLine line;
  final bool isCurrent;
  final bool isGap;
  final Duration startTime;
  final Duration endTime;
  final ValueNotifier<Duration> positionNotifier;
  final Duration offset;
  final Color? accentColor;
  final bool isSweepEnabled;

  final int? sweepUntilMs;

  const _KaraokeLine({
    required this.line,
    required this.isCurrent,
    this.isGap = false,
    required this.startTime,
    required this.endTime,
    required this.positionNotifier,
    required this.offset,
    this.accentColor,
    this.isSweepEnabled = true,
    this.sweepUntilMs,
  });

  @override
  State<_KaraokeLine> createState() => _KaraokeLineState();
}

class _KaraokeLineState extends State<_KaraokeLine> {
  // Tokens cacheados UNA vez por (línea, ventana): antes se recalculaban en
  // CADA build (regex split + listas por cada línea visible a ~30Hz del
  // ticker de posición) — trabajo puro desperdiciado que se notaba en el
  // cambio de pista (todas las líneas visibles se reconstruyen a la vez).
  _LineTokens? _tokens;

  @override
  void initState() {
    super.initState();
    _computeTokens();
  }

  @override
  void didUpdateWidget(_KaraokeLine old) {
    super.didUpdateWidget(old);
    if (old.line != widget.line ||
        old.startTime != widget.startTime ||
        old.endTime != widget.endTime) {
      _tokens = null;
      _computeTokens();
    }
  }

  void _computeTokens() {
    final line = widget.line;
    final lineStartMs = widget.startTime.inMilliseconds;
    final lineEndMs = widget.endTime.inMilliseconds;
    final words = line.words;

    if (words != null && words.isNotEmpty && lineEndMs > lineStartMs) {
      final n = words.length;

      // Normalize timestamps: enforce non-decreasing order.
      final starts = List<int>.filled(n, lineStartMs);
      var prev = lineStartMs;
      for (var i = 0; i < n; i++) {
        var ws = words[i].timestamp.inMilliseconds;
        if (ws < prev) ws = prev;
        starts[i] = ws;
        prev = ws;
      }

      // End times: next word's start, or 600ms grace for last word.
      final toks = <_LineToken>[];
      for (var i = 0; i < n; i++) {
        final rawEnd = i < n - 1
            ? starts[i + 1]
            : math.max(lineEndMs, starts[i] + 600);
        final we = math.max(rawEnd, starts[i] + 1);
        toks.addAll(_splitTimedWord(words[i].text, starts[i], we));
      }
      if (toks.isNotEmpty) {
        _tokens = _LineTokens(toks, true);
        return;
      }
    }
    // No words: plain text tokens with zero time windows.
    _tokens = _LineTokens([
      for (final t in line.text.split(' '))
        if (t.isNotEmpty) _LineToken(t, 0, 0),
    ], false);
  }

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

  Duration get startTime => widget.startTime;

  Duration get endTime => widget.endTime;

  bool get isCurrent => widget.isCurrent;

  bool get isGap => widget.isGap;

  bool get isSweepEnabled => widget.isSweepEnabled;

  @override
  Widget build(BuildContext context) {
    countBuild('karaokeLine');
    const baseStyle = TextStyle(
      fontSize: 38,
      fontWeight: FontWeight.bold,
      height: 1.3,
      fontFamily: 'Roboto',
    );
    final startTime = widget.startTime;
    final isCurrent = widget.isCurrent;
    final isGap = widget.isGap;
    final isSweepEnabled = widget.isSweepEnabled;
    final sweepUntilMs = widget.sweepUntilMs;
    final offset = widget.offset;
    final positionNotifier = widget.positionNotifier;
    final tokens = _tokens ?? computeTokens();

    final currentMs = (positionNotifier.value - offset).inMilliseconds;
    final sweepingNow =
        isCurrent ||
        (sweepUntilMs != null &&
            currentMs >= startTime.inMilliseconds &&
            currentMs < sweepUntilMs);
    final needsTicks = isGap
        ? (isCurrent && isSweepEnabled)
        : (isSweepEnabled && tokens.karaoke && sweepingNow);

    Widget buildContent(int ms) {
      if (isGap) return _buildDots(baseStyle, ms);
      final sweeping =
          isCurrent ||
          (sweepUntilMs != null &&
              ms >= startTime.inMilliseconds &&
              ms < sweepUntilMs);
      if (sweeping && isSweepEnabled && tokens.karaoke) {
        return _buildSweep(baseStyle, tokens.list, ms);
      }
      return _buildStatic(
        baseStyle,
        tokens.list,
        isCurrent ? _activeColor : _inactiveColor,
      );
    }

    // Highlight (isCurrent) is independent of sweep (this line finishes
    // even after losing focus).
    return AnimatedScale(
      scale: isCurrent ? 1.05 : 1.0,
      duration: const Duration(milliseconds: 500),
      curve: Curves.easeOutQuad,
      alignment: Alignment.centerLeft,
      child: SizedBox(
        width: double.infinity,
        child: needsTicks
            ? ValueListenableBuilder<Duration>(
                valueListenable: positionNotifier,
                builder: (context, position, _) =>
                    buildContent((position - offset).inMilliseconds),
              )
            : buildContent(currentMs),
      ),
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
          _KaraokeWord(
            word: dot,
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

  // Fallback: solo debería usarse si initState aún no corrió (no en la
  // práctica); mantiene el cálculo disponible por seguridad.
  // Splits provider words on internal spaces to normalize layout.
  _LineTokens computeTokens() {
    final line = widget.line;
    final words = line.words;
    final lineStartMs = startTime.inMilliseconds;
    final lineEndMs = endTime.inMilliseconds;

    if (words != null && words.isNotEmpty && lineEndMs > lineStartMs) {
      final n = words.length;

      // Normalize timestamps: enforce non-decreasing order.
      final starts = List<int>.filled(n, lineStartMs);
      var prev = lineStartMs;
      for (var i = 0; i < n; i++) {
        var ws = words[i].timestamp.inMilliseconds;
        if (ws < prev) ws = prev;
        starts[i] = ws;
        prev = ws;
      }

      // End times: next word's start, or 600ms grace for last word.
      final toks = <_LineToken>[];
      for (var i = 0; i < n; i++) {
        final rawEnd = i < n - 1
            ? starts[i + 1]
            : math.max(lineEndMs, starts[i] + 600);
        final we = math.max(rawEnd, starts[i] + 1);
        toks.addAll(_splitTimedWord(words[i].text, starts[i], we));
      }
      if (toks.isNotEmpty) return _LineTokens(toks, true);
    }
    // No words: plain text tokens with zero time windows.
    return _LineTokens([
      for (final t in line.text.split(' '))
        if (t.isNotEmpty) _LineToken(t, 0, 0),
    ], false);
  }

  // Smooth sweep driven by real timestamps (no animation builders).
  Widget _buildSweep(
    TextStyle baseStyle,
    List<_LineToken> tokens,
    int currentMs,
  ) {
    {
      final List<Widget> wordWidgets = [];
      for (var i = 0; i < tokens.length; i++) {
        final label = tokens[i].text + (i < tokens.length - 1 ? ' ' : '');
        final wStartMs = tokens[i].startMs;
        final wEndMs = tokens[i].endMs;
        final wordDuration = math.max(1, wEndMs - wStartMs).toDouble();
        final e = (currentMs + _kWordSyncOffsetMs - wStartMs).toDouble();
        final sweepDuration = wordDuration * _kSweepRatio;
        final p = sweepDuration <= 0
            ? 1.0
            : ((e + wordDuration * _kSweepLead) / sweepDuration).clamp(
                0.0,
                1.0,
              );
        final rampStart =
            _kSweepStartFrom + (_kSweepStartTo - _kSweepStartFrom) * p;
        final rampEnd = _kSweepEndFrom + (_kSweepEndTo - _kSweepEndFrom) * p;

        wordWidgets.add(
          _KaraokeWord(
            word: label,
            rampStart: rampStart,
            rampEnd: rampEnd,
            style: baseStyle,
            activeColor: _activeColor,
            inactiveColor: _inactiveColor,
          ),
        );
      }

      return Wrap(
        alignment: WrapAlignment.start,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 0.0,
        runSpacing: 4.0,
        children: wordWidgets,
      );
    }
  }

  Widget _buildStatic(
    TextStyle baseStyle,
    List<_LineToken> tokens,
    Color color,
  ) {
    return Wrap(
      alignment: WrapAlignment.start,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 0.0,
      runSpacing: 4.0,
      children: [
        for (int i = 0; i < tokens.length; i++)
          Text(
            tokens[i].text + (i < tokens.length - 1 ? ' ' : ''),
            style: baseStyle.copyWith(color: color),
          ),
      ],
    );
  }
}

/// Line tokens with word-by-word timing.
class _LineTokens {
  final List<_LineToken> list;
  final bool karaoke;
  const _LineTokens(this.list, this.karaoke);
}

/// Single token with time window.
class _LineToken {
  final String text;
  final int startMs;
  final int endMs;
  const _LineToken(this.text, this.startMs, this.endMs);
}

List<_LineToken> _splitTimedWord(String text, int startMs, int endMs) {
  final pieces = RegExp(r'\S+').allMatches(text).map((m) => m.group(0)!).toList();
  if (pieces.isEmpty) return const [];
  final total = pieces.fold<int>(0, (sum, piece) => sum + piece.runes.length);
  if (total <= 0) return const [];
  final duration = math.max(1, endMs - startMs);
  final tokens = <_LineToken>[];
  var cursor = 0;
  for (final piece in pieces) {
    final n = piece.runes.length;
    final start = startMs + (duration * cursor / total).round();
    final end = startMs + (duration * (cursor + n) / total).round();
    tokens.add(_LineToken(piece, start, math.max(start + 1, end)));
    cursor += n;
  }
  return tokens;
}

// ─── _KaraokeWord ─────────────────────────────────────────────────────

class _KaraokeWord extends StatelessWidget {
  final String word;
  final double progress;
  final double? rampStart;
  final double? rampEnd;
  final TextStyle style;
  final Color activeColor;
  final Color inactiveColor;

  const _KaraokeWord({
    required this.word,
    this.progress = 0.0,
    this.rampStart,
    this.rampEnd,
    required this.style,
    required this.activeColor,
    required this.inactiveColor,
  }) : assert((rampStart == null) == (rampEnd == null));

  @override
  Widget build(BuildContext context) {
    countBuild('karaokeWord');
    final rs = rampStart;
    final re = rampEnd;
    if (rs != null && re != null) {
      if (rs >= 1.0) {
        return Text(word, style: style.copyWith(color: activeColor));
      }
      if (re <= 0.0) {
        return Text(word, style: style.copyWith(color: inactiveColor));
      }
      final span = re - rs;
      Color sample(double x) {
        final lit = span <= 0
            ? 1.0
            : ((re - x) / span).clamp(0.0, 1.0).toDouble();
        return Color.lerp(inactiveColor, activeColor, lit)!;
      }

      final stops = <double>[0.0];
      final colors = <Color>[sample(0.0)];
      final lo = rs.clamp(0.0, 1.0).toDouble();
      final hi = re.clamp(0.0, 1.0).toDouble();
      if (lo > 0.0 && lo < 1.0 && lo != stops.last) {
        stops.add(lo);
        colors.add(sample(lo));
      }
      if (hi > 0.0 && hi < 1.0 && hi > stops.last) {
        stops.add(hi);
        colors.add(sample(hi));
      }
      if (stops.last < 1.0) {
        stops.add(1.0);
        colors.add(sample(1.0));
      }

      return ShaderMask(
        shaderCallback: (rect) {
          return LinearGradient(
            colors: colors,
            stops: stops,
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
            tileMode: TileMode.clamp,
          ).createShader(rect);
        },
        blendMode: BlendMode.srcIn,
        child: Text(word, style: style.copyWith(color: Colors.white)),
      );
    }

    final p = progress.clamp(0.0, 1.0);
    if (p >= 1.0) {
      return Text(word, style: style.copyWith(color: activeColor));
    }
    if (p <= 0.0) {
      return Text(word, style: style.copyWith(color: inactiveColor));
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
          stops: [
            0.0,
            math.max(0.0, p - 0.15),
            p,
            math.min(1.0, p + 0.15),
          ],
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          tileMode: TileMode.clamp,
        ).createShader(rect);
      },
      blendMode: BlendMode.srcIn,
      child: Text(word, style: style.copyWith(color: Colors.white)),
    );
  }
}
