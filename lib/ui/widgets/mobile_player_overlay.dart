import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/track.dart';
import '../../core/app_log.dart';
import '../../core/synced_lyrics.dart';
import '../../data/database.dart';
import '../../services/lyrics_service.dart';
import '../../l10n/generated/app_localizations.dart';
import '../../services/artwork_cache_service.dart';
import '../../services/artwork_palette_service.dart';
import '../../services/palette_cache_store.dart';
import '../../services/player_service.dart';
import '../../services/playlist_download_service.dart';
import '../../services/search_service.dart' show SearchService, YtmArtist;
import '../playlist_actions.dart';
import '../theme_controller.dart';
import '../views/lyrics_view.dart';
import 'context_menu_item.dart';
import 'cover_image.dart';
import 'edit_metadata_dialog.dart';
import 'hover_underline_text.dart';
import 'now_playing_cards.dart';
import 'scrup_toasts.dart';

/// Altura de la TARJETA flotante del mini-player: estado intermedio entre la
/// píldora colapsada (oculta en el nav) y el player a pantalla completa.
const double kMiniPlayerCardHeight = 76;

/// Neutral pre-accent surface (player background before an accent is available).
const Color _kIdleSurface = Colors.transparent;

/// Contenido del miniplayer ARRASTRABLE (librería `miniplayer`) en Android:
/// un solo widget que se adapta a la `percentage` actuales.
///
/// La transición recogido↔expandido es un **morph** suave: el MISMO artwork
/// compartido (absoluto en un Stack) escala y se reubica desde la barra
/// compacta hasta el player expandido, mientras el contenido cruza con
/// opacidad. El fondo es el acento plano en ambos estados.
///
/// - **Recogido** (p≈0): barra compacta (artwork 46px, título/artista,
///   play/siguiente/favorito centrados verticalmente y línea de progreso).
/// - **Expandido** (p≈1): pantalla completa con header dentro de [SafeArea]
///   (botón de cierre `[v]`), arte grande 1:1 heredado (el mismo de la barra)
///   y controles centrados debajo (sin rebote).
///
/// ## Rendimiento (por qué el estado vive en notifiers granulares)
///
/// Antes TODO el estado del player (pista, preparando, playing, buffering,
/// posición, duración, favorito, acento…) vivía en campos del State y cada
/// evento hacía `setState` del overlay COMPLETO. Un cambio de canción
/// disparaba una ráfaga de ~8 eventos (preparing → acento → pista → duración
/// → playing → buffering → favorito…) y cada uno reconstruía el árbol entero
/// (arte + barra + expandido + letras) → pérdida de frames (SCPR[JANK]).
///
/// Ahora:
///   * El State del overlay SOLO se reconstruye cuando cambia la geometría
///     (altura/percentage del morph), que es lo único que la necesita.
///   * Cada dato vive en un [ValueNotifier] independiente ([_nTrack],
///     [_nPlaying], [_nPos]…). Un evento escribe SOLO su notifier.
///   * Cada bloque visual (artwork, barra compacta, barra de progreso,
///     controles, letras) se envuelve en un [ListenableBuilder] que escucha
///     únicamente los notifiers que MUESTRA: un evento reconstruye solo el
///     bloque que lo consume, nunca a sus hermanos ni al overlay entero.
///   * Las hojas pesadas con suscripción propia ([LyricsView] dentro del
///     sheet) ya no se reconstruyen por eventos del overlay.
class MobilePlayerOverlay extends StatefulWidget {
  /// Altura actual del panel (desde el builder de `Miniplayer`).
  final double height;

  /// Progreso de expansión 0..1 (desde el builder de `Miniplayer`).
  final double percentage;

  /// Abre la cola.
  final VoidCallback onOpenQueue;

  /// Cierra (colapsa) el player expandido.
  final VoidCallback onClose;

  /// Título de la barra compacta → despliega el player completo.
  final VoidCallback? onExpand;

  /// Notifica a la app cuando se abre/cierra el sheet de letras (para que
  /// bloquee el tap/arrastre del panel expandido mientras está abierto).
  final ValueChanged<bool>? onLyricsOpenChanged;

  /// Abre el detalle del artista (card de artista del now playing).
  final ValueChanged<YtmArtist>? onOpenArtist;

  const MobilePlayerOverlay({
    super.key,
    required this.height,
    required this.percentage,
    required this.onOpenQueue,
    required this.onClose,
    this.onExpand,
    this.onLyricsOpenChanged,
    this.onOpenArtist,
  });

  @override
  State<MobilePlayerOverlay> createState() => _MobilePlayerOverlayState();
}

class _MobilePlayerOverlayState extends State<MobilePlayerOverlay>
    with TickerProviderStateMixin {
  late final PlayerService _player;
  late final ThemeController _theme;

  // ── Estado reactivo GRANULAR del reproductor ────────────────────────────
  // Cada panel del overlay se suscribe SOLO a los notifiers que muestra.
  // Un evento de pista/posición/acento reconstruye únicamente sus hojas, no
  // el overlay completo (ver doc de [MobilePlayerOverlay]).
  final ValueNotifier<Track?> _nTrack = ValueNotifier<Track?>(null);
  final ValueNotifier<Track?> _nPreparing = ValueNotifier<Track?>(null);
  final ValueNotifier<bool> _nPreparingActive = ValueNotifier<bool>(false);
  final ValueNotifier<bool> _nPlaying = ValueNotifier<bool>(false);
  final ValueNotifier<bool> _nBuffering = ValueNotifier<bool>(false);
  final ValueNotifier<Duration> _nPos = ValueNotifier<Duration>(Duration.zero);
  final ValueNotifier<Duration?> _nDur = ValueNotifier<Duration?>(null);
  final ValueNotifier<bool> _nFav = ValueNotifier<bool>(false);

  // Dirección del slide del artwork (ver [_consumeSlide]).
  final ValueNotifier<double> _nSlideDir = ValueNotifier<double>(0.0);

  // Último acento/track logueado (el build corre en cada frame del morph;
  // solo se loguea el CAMBIO para no inundar logcat).
  Color? _lastLoggedAccent;
  String? _lastLoggedTrackId;

  /// Dirección del slide en curso, reservada para la pista [id]: la
  /// transición de la pista entrante recibe UNA sola rafaga de eventos
  /// (currentTrack null → preparing → publish → preparing null). Solo el
  /// PRIMERO que cambia el arte aplica la dirección y la RESERVA para el id:
  /// los eventos posteriores de la MISMA pista no la tocan (si se aplicara
  /// en cada uno, el publish/clear la resetearía a mitad del slide y el
  /// artwork "saltaba" al final).
  String? _slideDirFor;

  /// Aplica la dirección de la pista entrante [id] si es una transición
  /// nueva (id distinto del reservado). Sin intención de usuario
  /// (auto-avance, selección en cola) → 0 = fundido.
  void _applySlideFor(String? id) {
    if (id == null || id == _slideDirFor) return;
    final dir = _player.takeSlideDirection();
    _nSlideDir.value = dir;
    _slideDirFor = dir == 0 ? null : id;
  }

  // ── Artwork ARRASTRABLE (carrusel 1:1 con el dedo) ───────────────────
  // Arrastrar el artwork horizontalmente desliza el arte ACTUAL fuera de
  // pantalla y trae el de la pista SIGUIENTE (izq→der) o ANTERIOR (der→izq);
  // al soltar, si el arrastre supera el umbral se CAMBIA de pista de verdad
  // (next/previous del servicio); si no, vuelve a su sitio. Mientras se
  // arrastra NO se emite ningún cambio: solo se previsualiza el arte vecino
  // (que ya está en el caché de disco por el warm de la cola).
  AnimationController? _artDragCtrl;

  /// Desplazamiento actual del carrusel en UNIDADES de artwork: −1 = el
  /// siguiente ocupa el centro, +1 = el anterior lo ocupa, 0 = actual.
  double _artDrag = 0;

  /// Índice del vecino previsualizado durante el arrastre (para cambiar de
  /// lado en vivo si el dedo cruza el centro).
  int _artDragNeighbor = 0;

  /// Sheet de letras (OCULTO por defecto): la card de letras del now
  /// playing lo abre vía esta key (sin callback al shell).
  final GlobalKey<_LyricsPeekState> _lyricsPeekKey = GlobalKey();

  /// Notifier del carrusel: el arrastre anima a ~60-120Hz y un `setState`
  /// del overlay entero por frame mataría el morph. El builder del artwork
  /// escucha esto (junto a sus notifiers de pista/playing) y solo él se
  /// reconstruye en cada frame del arrastre.
  final ValueNotifier<double> artDragN = ValueNotifier<double>(0);
  final ValueNotifier<int> artDragNeighborN = ValueNotifier<int>(0);

  /// Accent visible (para el contraste adaptativo): los bloques de
  /// título/controles lo escuchan para repintarse blanco↔negro.
  final ValueNotifier<Color?> _nAccent = ValueNotifier<Color?>(null);

  /// Loader del botón play DIFERIDO (~250ms): el montaje normal con caché
  /// caliente tarda 30-80ms — un loader inmediato parpadea 1-2 frames y ese
  /// parpadeo (swap de icono→spinner→icono) es trabajo de UI que aterriza
  /// justo en medio de la animación de cambio de pista. Solo carga larga
  /// (descarga de pista, buffering real) muestra loader.
  final ValueNotifier<bool> _nBlockLoader = ValueNotifier<bool>(false);
  Timer? _blockLoaderTimer;

  void _updateBlockLoader() {
    final pending = _nBuffering.value || _player.preparingTrackId.value != null;
    _blockLoaderTimer?.cancel();
    if (!pending) {
      _nBlockLoader.value = false;
      return;
    }
    _blockLoaderTimer = Timer(const Duration(milliseconds: 250), () {
      if (!mounted) return;
      final still = _nBuffering.value || _player.preparingTrackId.value != null;
      if (still) _nBlockLoader.value = true;
    });
  }

  /// Commit en curso desde el carrusel: la transición ya la hizo el dedo,
  /// así que el switcher del arte cambia SIN animación (Duration.zero) y el
  /// preview del vecino se oculta (el arte nuevo ya es el principal).
  bool _artDragCommit = false;
  bool _artCommitted = false;

  // ── Contraste adaptativo ────────────────────────────────────────────
  // Los controles del player son BLANCOS fijos; sobre acentos claros  // (artworks blancos/plata) pierden contraste → con acento claro, los
  // elementos estáticos pasan a NEGRO. El círculo del play invierte:
  // blanco→negro con icono claro.
  bool get _darkContent =>
      _theme.accentColor != null &&
      ArtworkPaletteService.prefersBlackInk(_theme.accentColor!);

  Color get _staticWhite => _darkContent ? Colors.black : Colors.white;

  Color _staticWhiteA(double a) => _darkContent
      ? Colors.black.withValues(alpha: a)
      : Colors.white.withValues(alpha: a);

  // ── Slide dirigido por BOTONES/teclas/OS (mismo carrusel que el arrastre) ──

  /// Arte SALIENTE durante el slide dirigido: snapshot del visible justo
  /// antes del cambio, con la dirección de salida (−1 sale a la izquierda
  /// en next, +1 sale a la derecha en prev).
  Track? _outgoingTrack;
  String? _outgoingUrl;
  double _outgoingDir = 0;
  double _outgoingT = 0;

  /// Progress del slide dirigido (0..1) como notifier: reconstruye SOLO el
  /// bloque del artwork en cada frame (igual que el arrastre).
  final ValueNotifier<double> _nArtSlide = ValueNotifier<double>(0);

  AnimationController? _slideCtrl;

  StreamSubscription<double>? _slideReqSub;

  /// Lanza el carrusel dirigido: captura el arte VISIBLE (snapshot),
  /// anima la salida 280ms y libera al terminar.
  void _startDirectedSlide(double dir) {
    final showing = _showingNow;
    _outgoingTrack = showing;
    _outgoingUrl = showing?.thumbnailUrl;
    _outgoingDir = -dir; // next (+1): sale a la izquierda; prev: a la derecha.
    _disposeSlideCtrl();
    final ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 280),
    );
    _slideCtrl = ctrl;
    ctrl.addListener(() {
      if (!mounted) return;
      _outgoingT = Curves.easeOutCubic.transform(ctrl.value);
      _nArtSlide.value = _outgoingT;
      if (ctrl.isCompleted) {
        _outgoingTrack = null;
        _outgoingUrl = null;
        _outgoingDir = 0;
        _outgoingT = 0;
        _nArtSlide.value = 0;
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => _disposeSlideCtrl(),
        );
      }
    });
    ctrl.forward();
  }

  void _disposeSlideCtrl() {
    _slideCtrl?.dispose();
    _slideCtrl = null;
  }

  void setStateOnlyArt(VoidCallback fn) {
    fn();
    artDragN.value = _artDrag;
    artDragNeighborN.value = _artDragNeighbor;
  }

  /// Ancho actual del artwork (la unidad del carrusel): lo da el RenderBox
  /// medido; antes del primer layout usa el ancho de pantalla de referencia.
  double get artSideOfContext {
    final box = _artStackKey.currentContext?.findRenderObject();
    if (box is RenderBox && box.hasSize && box.size.width > 0) {
      return box.size.width;
    }
    return MediaQuery.sizeOf(context).width * 0.88;
  }

  void _disposeArtDragCtrl() {
    _artDragCtrl?.dispose();
    _artDragCtrl = null;
  }

  /// Pista vecina en la cola para el preview del carrusel: [dir] +1 =
  /// siguiente, −1 = anterior. Con shuffle activo no hay "vecino" fijo (el
  /// orden es aleatorio) → null = preview vacío.
  Track? _neighborTrack(int dir) {
    final q = _player.queue.value;
    if (q.isEmpty) return null;
    final cur = _showingNow;
    var idx = cur == null ? -1 : q.indexWhere((t) => t.id == cur.id);
    if (idx < 0) idx = _player.queueIndex.value;
    final target = (idx + dir).clamp(0, q.length - 1);
    if (target == idx) return null;
    return q[target];
  }

  /// Preview del arte VECINO durante el arrastre: entra del lado hacia el
  /// que se arrastra. [warmAccent] asegura que el color/bytes ya estén en
  /// caché (el warm de la cola los suele traer de antemano).
  Widget _artNeighborPreview(double p) {
    final dir = _artDragNeighbor; // +1 siguiente, −1 anterior
    final neighbor = dir == 0 ? null : _neighborTrack(dir);
    final url = neighbor?.thumbnailUrl;
    if (url != null && url.isNotEmpty) {
      _theme.warmAccent(url);
    }
    return url == null || url.isEmpty
        ? _artPlaceholder(p)
        : CoverImage(
            source: Track.hiResThumbnail(url) ?? url,
            fit: BoxFit.cover,
            cacheWidth: 900,
            fallback: _artPlaceholder(p),
          );
  }

  void _onArtDragStart(DragStartDetails d) {
    _disposeArtDragCtrl();
    // Un arrastre cancela el slide dirigido en curso (el usuario toma el
    // control: la capa saliente se libera al instante).
    _disposeSlideCtrl();
    _outgoingTrack = null;
    _outgoingUrl = null;
    _outgoingDir = 0;
    _outgoingT = 0;
    _nArtSlide.value = 0;
    _artCommitted = false;
    _artDragCommit = false;
    setStateOnlyArt(() {
      _artDrag = 0;
      _artDragNeighbor = 0;
    });
  }

  /// El carrusel sigue al dedo 1:1: positivo = arrastre hacia la derecha
  /// (muestra la ANTERIOR), negativo = hacia la izquierda (muestra la
  /// SIGUIENTE). El arte que entra viene DEL lado hacia el que se arrastra.
  void _onArtDragUpdate(DragUpdateDetails d) {
    final side = artSideOfContext;
    if (side <= 0) return;
    setStateOnlyArt(
      () => _artDrag = (_artDrag + d.delta.dx / side).clamp(-1.0, 1.0),
    );
    _artDragNeighbor = _artDrag < -0.05
        ? 1
        : _artDrag > 0.05
        ? -1
        : 0;
    artDragNeighborN.value = _artDragNeighbor;
  }

  void _onArtDragEnd(DragEndDetails d) {
    final v = d.primaryVelocity ?? 0;
    final flick = v.abs() > 500;
    final crossed = _artDrag.abs() >= 0.4;
    final dir = _artDrag < 0 ? 1 : -1; // +1 siguiente, −1 anterior
    if (crossed || (flick && _artDrag != 0)) {
      // Cambio REAL: la transición ya la hizo el carrusel con el dedo → el
      // switcher del arte cambia SIN animación y el ARTE NUEVO (ahora
      // principal) arranca EXACTAMENTE donde estaba el preview del vecino
      // y asienta a 0 (continúa el movimiento que inició el dedo, sin
      // saltos ni animación encima).
      final from = _artDrag;
      // El vecino entró del lado de entrada: +1 si venía de la derecha
      // (next, arrastre a la izq.), −1 si de la izquierda (prev). Su offset
      // era (1-|from|); el arte principal lo hereda.
      final entryDir = from < 0 ? 1.0 : -1.0;
      final commitDrag = entryDir * (1 - from.abs());
      _artCommitted = true;
      _artDragCommit = true;
      setStateOnlyArt(() {
        _artDrag = commitDrag;
        _artDragNeighbor = 0;
      });
      _startArtSettle(commitDrag);
      if (dir == 1) {
        _player.next();
      } else {
        _player.previous();
      }
    } else if (_artDrag != 0) {
      // Vuelve a su sitio: el preview del vecino sale con el transform.
      _startArtSettle(_artDrag);
    }
  }

  /// Asienta el transform del carrusel ([from] → 0, ease-out corto). Al
  /// terminar libera las banderas del commit (si el cambio aún no llegó —
  /// p. ej. el debounce tragó el next— el próximo cambio anima normal).
  void _startArtSettle(double from) {
    _disposeArtDragCtrl();
    final ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 180),
    );
    _artDragCtrl = ctrl;
    ctrl.addListener(() {
      if (!mounted) return;
      setStateOnlyArt(
        () => _artDrag = from * (1 - Curves.easeOutCubic.transform(ctrl.value)),
      );
      if (ctrl.isCompleted) {
        setStateOnlyArt(() {
          _artDrag = 0;
          _artDragNeighbor = 0;
        });
        _artCommitted = false;
        _artDragCommit = false;
        // Fuera del callback del controller (dispose en plena notificación
        // es frágil): post-frame.
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => _disposeArtDragCtrl(),
        );
      }
    });
    ctrl.forward();
  }

  // Corazón del doble toque: burst en el punto del toque sobre el artwork.
  // El tween es CONSTANTE: si fuera una instancia nueva por build, el
  // TweenAnimationBuilder la detectaría como cambiada (Tween no implementa
  // ==) y la animación se RE-DISPARARÍA en cada rebuild del bloque (p. ej.
  // cada cambio de canción). Con la instancia constante solo reinicia al
  // cambiar la key (_heartBurst). Al terminar se desmonta (onEnd).
  static final Tween<double> _heartBurstTween = Tween<double>(
    begin: 0.0,
    end: 1.0,
  );
  int _heartBurst = 0;
  Offset _heartBurstPos = Offset.zero;
  final GlobalKey _artStackKey = GlobalKey();

  // Favoritos (misma lógica que desktop/player_bar.dart):
  int _favoritesId = -1;
  StreamSubscription<bool>? _favSub;

  final List<StreamSubscription> _subs = [];
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    _player = context.read<PlayerService>();
    _theme = context.read<ThemeController>();
    _nTrack.value = _player.currentTrackValue;
    _nPos.value = _player.positionValue;
    _nDur.value = _player.durationValue;
    _nPlaying.value = _player.isPlaying;
    _subs.addAll([
      _player.currentTrack.listen(_onTrackChanged),
      _player.playing.listen((p) {
        if (!mounted) return;
        _nPlaying.value = p;
      }),
      _player.buffering.listen((b) {
        if (!mounted) return;
        _nBuffering.value = b;
        _updateBlockLoader();
      }),
      // NOTA: sin listener de posición aquí a propósito. El _ticker de 500ms
      // (`if (pos != _nPos.value)`) ya refresca la posición para la barra y
      // tiempos: un evento en CADA emisión del stream (4Hz, incluso en pausa
      // con el mismo valor) escribiría el notifier sin parar y amplificaría
      // cada transición. Ver SCPR[JANK].
      _player.duration.listen((d) {
        if (!mounted) return;
        _nDur.value = d;
      }),
    ]);
    _player.preparingTrackId.addListener(_onPreparing);
    _onPreparing();
    _updateBlockLoader();
    // Accent → contraste adaptativo de los bloques estáticos.
    _theme.addListener(_onAccentChanged);
    // Slide dirigido (botones/teclas/OS): mismo carrusel que el arrastre.
    // `sync: true` del stream → llega ANTES de que el servicio publique la
    // pista, así el snapshot del arte saliente es el aún visible.
    _slideReqSub = _player.slideRequests.listen(_startDirectedSlide);
    if (_nPlaying.value) _ticker = _startTicker();
    unawaited(_setupFavorites(context.read<AppDatabase>()));
  }

  void _onAccentChanged() {
    final c = _theme.accentColor;
    if (_nAccent.value == c) return;
    _nAccent.value = c;
  }

  void _onTrackChanged(Track? t) {
    if (!mounted) return;
    // Publicación de la pista: si es una transición nueva sin preparación
    // previa, aplica la dirección aquí; si ya está reservada (preparando),
    // no se toca (ver [_applySlideFor]).
    _applySlideFor(t?.id);
    _nTrack.value = t;
    _refreshFavoriteState();
    if (t != null) _ticker ??= _startTicker();
  }

  Future<void> _setupFavorites(AppDatabase db) async {
    final id = await db.ensureFavoritesPlaylist();
    if (!mounted) return;
    _favoritesId = id;
    final track = _nTrack.value;
    if (track == null) return;
    _favSub = db.watchTrackInPlaylist(id, track.id).listen((inside) {
      if (!mounted) return;
      // Sin notifies redundantes: la mayoría de cambios de canción conservan
      // el estado de favorito y repintar el corazón para nada quemaba frames
      // en cada transición.
      if (inside == _nFav.value) return;
      _nFav.value = inside;
    });
  }

  void _refreshFavoriteState() {
    if (_favoritesId < 0) return;
    final track = _nTrack.value;
    final db = context.read<AppDatabase>();
    _favSub?.cancel();
    _nFav.value = false;
    if (track == null) return;
    _favSub = db.watchTrackInPlaylist(_favoritesId, track.id).listen((inside) {
      if (!mounted) return;
      if (inside == _nFav.value) return;
      _nFav.value = inside;
    });
  }

  /// Siguiente / anterior: la dirección de la animación del artwork la
  /// registra el PROPIO `next()`/`previous()` del servicio (ver
  /// [PlayerService.takeSlideDirection]) → siguiente entra desde la derecha
  /// (+1), anterior desde la izquierda (-1), desde CUALQUIER botón.
  void _goNext() {
    _player.next();
  }

  void _goPrev() {
    _player.previous();
  }

  /// Arma el corazón del doble toque en el punto exacto del toque (coords
  /// locales del artwork). El único setState del State padre: un doble toque
  /// es un evento raro y sus hojas están aisladas (las que no cambian no se
  /// reconstruyen).
  void _armHeartBurst(Offset globalPos) {
    final box = _artStackKey.currentContext?.findRenderObject();
    Offset local;
    if (box is RenderBox) {
      local = box.globalToLocal(globalPos);
    } else {
      local = const Offset(0, 0);
    }
    setState(() {
      _heartBurstPos = local;
      _heartBurst++;
    });
  }

  Future<void> _toggleFavorite() async {
    final track = _nTrack.value;
    if (track == null || _favoritesId < 0) return;
    final db = context.read<AppDatabase>();
    final downloads = context.read<PlaylistDownloadService>();
    if (_nFav.value) {
      await db.removeFromPlaylist(_favoritesId, track.id);
    } else {
      await db.addToPlaylist(_favoritesId, track);
      keepPlaylistOffline(db, downloads, _favoritesId, track);
    }
  }

  // ── Context menu del artwork (long-press) ────────────────────────────
  // Misma estructura que el de desktop (player_bar.dart): editar metadatos,
  // añadir a playlist y recalcular el color de acento. Para 'edit' se pasa
  // la pista PUBLICADA (la en preparación aún no está en la DB).

  /// Pista a la que se le aplicarán las acciones del menú: la publicada
  /// (metadatos editables en DB); si solo hay preparación, esta última.
  Track? get _actionableTrack => _nTrack.value ?? _nPreparing.value;

  Future<void> _showArtworkContextMenu(Offset position) async {
    final track = _actionableTrack;
    if (track == null) return;
    final l10n = AppLocalizations.of(context);
    final action = await showMenu<String>(
      context: context,
      position: RelativeRect.fromLTRB(
        position.dx,
        position.dy,
        position.dx,
        position.dy,
      ),
      clipBehavior: Clip.antiAlias,
      items: [
        ContextMenuItem(
          value: 'edit',
          icon: Icons.edit_rounded,
          label: l10n.editMetadata,
        ),
        ContextMenuItem(
          value: 'add',
          icon: Icons.playlist_add_rounded,
          label: l10n.addToPlaylist,
        ),
        ContextMenuItem(
          value: 'recalc',
          icon: Icons.palette_rounded,
          label: l10n.recalcColors,
        ),
      ],
    );
    if (!mounted || action == null) return;
    if (action == 'edit') {
      await _editCurrentMetadata();
    } else if (action == 'add') {
      await showAddToPlaylistDialog(context, track);
    } else if (action == 'recalc') {
      await _recalcCurrentAccent();
    }
  }

  Future<void> _editCurrentMetadata() async {
    final track = _nTrack.value;
    if (track == null) return;
    final saved = await showDialog<Track>(
      context: context,
      builder: (ctx) => EditMetadataDialog(track: track),
    );
    if (saved == null || !mounted) return;
    final player = context.read<PlayerService>();
    final savedMsg = AppLocalizations.of(context).metadataSaved;
    await player.updateCurrentMetadata(saved);
    showScrupToast(savedMsg, kind: ScrupToastKind.success);
  }

  /// Recalcula el acento (color) del artwork actual: invalida el caché de
  /// paleta, reextrae con [force] y aplica el color si sigue siendo la
  /// pista visible (igual que desktop).
  Future<void> _recalcCurrentAccent() async {
    final track = _actionableTrack;
    final url = track?.thumbnailUrl;
    if (url == null || url.isEmpty) return;
    final hiUrl = Track.hiResThumbnail(url) ?? url;
    final store = context.read<PaletteCacheStore>();
    await ArtworkPaletteService.accentFor(
      hiUrl,
      store,
      force: true,
      artworkCache: context.read<ArtworkCacheService>(),
    );
    if (!mounted) return;
    final theme = context.read<ThemeController>();
    theme.invalidateColor(hiUrl);
    theme.invalidateColor(url);
    // Si la pista visible sigue siendo la recalculada, aplica el color ya
    // (si cambió de pista mientras tanto, el cambio la traerá de caché).
    if (_actionableTrack?.thumbnailUrl == url) {
      theme.setAccent(store.get(hiUrl));
    }
    showScrupToast(
      AppLocalizations.of(context).colorsUpdated,
      kind: ScrupToastKind.success,
    );
  }

  void _onPreparing() {
    _updateBlockLoader();
    final id = _player.preparingTrackId.value;
    appLog(
      'PREP',
      'overlay id=${shortId(id)} active=${_nPreparingActive.value}',
    );
    // Aplica la dirección del usuario ANTES de que el artwork cambie al
    // track que se está preparando (así la animación sale con la acción).
    if (id != null) {
      _applySlideFor(id);
    } else if (_nPreparingActive.value) {
      // Fin de la preparación. Si la pista YA se publicó (normal), se
      // libera la reserva sin tocar _nSlideDir (la animación del slide
      // sigue en curso). Si se CANCELÓ sin publicar, se vuelve al arte
      // anterior con fundido (sin slide "fantasma").
      if (_player.currentTrackValue == null) {
        _slideDirFor = null;
        _nSlideDir.value = 0;
      } else {
        _slideDirFor = null;
      }
    }
    if (!mounted) return;
    _nPreparingActive.value = id != null;
    Track? found;
    if (id != null) {
      // `preparingTrack` conoce la pista aunque no esté en la cola
      // (reproducción individual: la cola se limpia antes). Fallback al
      // lookup en la cola por si el objeto aún no se publicó.
      final pt = _player.preparingTrack.value;
      if (pt != null && pt.id == id) {
        found = pt;
      } else {
        for (final t in _player.queue.value) {
          if (t.id == id) {
            found = t;
            break;
          }
        }
      }
    }
    _nPreparing.value = found;
    // La pista entrante ya se conoce: se adelanta su acento como visible
    // (caché o extracción en curso) para que el fondo transicione EN FASE
    // con el artwork durante la preparación — antes esto esperaba al
    // publish y el acento llegaba con ~300-400ms de retraso.
    if (found != null) {
      _theme.setPreparingTrack(found.thumbnailUrl);
    }
  }

  Timer? _startTicker() {
    return Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (!mounted) return;
      final pos = _player.positionValue;
      // Solo escribe al cambiar de SEGUNDO (los labels van a segundos y la
      // barra a 1Hz es indistinguible): la barra de progreso y sus tiempos
      // son los ÚNICOS que escuchan [_nPos]; el resto del overlay no se
      // entera de la posición.
      if (pos.inSeconds != _nPos.value.inSeconds || pos < _nPos.value) {
        _nPos.value = pos;
      }
    });
  }

  @override
  void dispose() {
    _player.preparingTrackId.removeListener(_onPreparing);
    _theme.removeListener(_onAccentChanged);
    _nAccent.dispose();
    _favSub?.cancel();
    _ticker?.cancel();
    _blockLoaderTimer?.cancel();
    _disposeArtDragCtrl();
    _disposeSlideCtrl();
    _slideReqSub?.cancel();
    artDragN.dispose();
    artDragNeighborN.dispose();
    _nArtSlide.dispose();
    for (final s in _subs) {
      s.cancel();
    }
    super.dispose();
  }

  /// Pista mostrada por arte/controles: mientras se PREPARA la siguiente
  /// (next/prev), el artwork ya cambia a la nueva — la animación arranca al
  /// pulsar el botón/gesto y no espera a que la pista termine de cargar (se
  /// sentía lageada). Cuando no hay preparación en curso, la pista actual.
  Track? get _showingNow {
    if (_nPreparingActive.value && _nPreparing.value != null) {
      return _nPreparing.value;
    }
    return _nTrack.value;
  }

  @override
  Widget build(BuildContext context) {
    countBuild('overlay');
    final buildSw = Stopwatch()..start();
    final theme = Theme.of(context);
    final accent = _theme.accentColor ?? _kIdleSurface;
    final showing = _showingNow;
    if (_lastLoggedAccent != accent || _lastLoggedTrackId != showing?.id) {
      appLog(
        'UI',
        'overlay accent=${colorHex(accent)} '
            'showing=${shortId(showing?.id)} themePrimary=${colorHex(theme.colorScheme.primary)}',
      );
      _lastLoggedAccent = accent;
      _lastLoggedTrackId = showing?.id;
    }

    final double p = widget.percentage.clamp(0.0, 1.0);
    // Opacidad de la tarjeta compacta: se mantiene entera durante la tarjeta y
    // los primeros píxeles del arrastre, y desaparece antes de que el bloque
    // expandido empiece a montarse (a p≈0.45) — antes se desvanecía ya al 15%
    // y con la tarjeta abierta (p≈0.07) quedaba medio transparente.
    final double compactFade = ((0.45 - p) / 0.18).clamp(0.0, 1.0);
    final w = MediaQuery.sizeOf(context).width;
    // Referencia de altura FINAL (pantalla completa) para dimensionar el arte.
    final double fullH = MediaQuery.sizeOf(context).height;
    // Progreso de ESCALA del arte derivado de la ALTURA REAL del panel
    // (60 → fullH), no del porcentaje posiblemente curvado. Así el artwork
    // empieza a escalar desde el primer instante y sigue siempre al panel.
    final double hp =
        ((widget.height - kMiniPlayerCardHeight) /
                (fullH - kMiniPlayerCardHeight))
            .clamp(0.0, 1.0);

    // Tamaño del artwork expandido (grande, 1:1), limitado por la altura
    // disponible para dejar espacio a header + bloque de controles.
    // Composición vertical del expandido:
    //   header (status + 52) → artwork → gap → bloque de controles → sheet.
    // El artwork es grande (0.88 × ancho) y la composición completa
    // (arte + bloque) queda CENTRADA entre el header y el sheet de letras
    // cerrado: así no queda un hueco enorme arriba ni el contenido pegado
    // al fondo.
    final double topPad = MediaQuery.paddingOf(context).top;
    final double headerH = topPad + 52.0;
    const double artContentGap = 24.0;
    // Alturas estimadas del bloque bajo el arte (título + barra + tiempos +
    // transporte ≈ 200dp) y del sheet de letras cerrado (≈ 60dp sobre el
    // borde inferior). Se usan solo para repartir el espacio sobrante.
    const double contentEst = 200.0;
    const double lyricsPeekEst = 60.0;
    final double maxSide =
        (fullH - headerH - artContentGap - contentEst - lyricsPeekEst).clamp(
          120.0,
          double.infinity,
        );
    final double artSide = (w * 0.88).clamp(120.0, maxSide);
    final double artLeft = (w - artSide) / 2;
    // Margen superior que reparte el espacio sobrante entre el header y el
    // sheet (acotado para nunca dejar al arte pegado al header). El reparto
    // NO es 50/50: el bloque de controles real mide menos que la estimación
    // y todo el sobrante acababa abajo → arte demasiado hundido. Dando al
    // top ~1/3 del sobrante el conjunto sube y la separación queda más
    // pareja (algo más de aire abajo que arriba).
    final double topSlack =
        ((fullH -
                    headerH -
                    artSide -
                    artContentGap -
                    contentEst -
                    lyricsPeekEst) *
                0.32)
            .clamp(8.0, 160.0);
    final double artTop = headerH + topSlack;

    // Fondo del player (tinte del acento): con la TARJETA compacta el panel
    // es transparente (la tarjeta flota sobre el contenido, sin teñirlo).
    // El fondo entra en los primeros píxeles del arrastre hacia el player
    // expandido y está completo ~96dp por encima de la tarjeta.
    final double bgFade = ((widget.height - kMiniPlayerCardHeight) / 96.0)
        .clamp(0.0, 1.0);

    // El State del overlay SOLO se reconstruye con la geometría del morph.
    // Cada bloque del Stack se suscribe por separado a los notifiers que
    // muestra, de modo que un evento de pista/posición/acento reconstruye
    // únicamente ese bloque (ver doc de clase).
    final Widget page = Stack(
      fit: StackFit.expand,
      children: [
        if (bgFade > 0)
          IgnorePointer(
            child: Opacity(
              opacity: bgFade,
              child: _AccentBackground(
                controller: _theme,
                child: const SizedBox.expand(),
              ),
            ),
          ),
        Material(
          type: MaterialType.transparency,
          child: Stack(
            fit: StackFit.expand,
            children: [
              // ── Fondo de la TARJETA compacta (debajo del artwork) ──
              if (compactFade > 0)
                IgnorePointer(
                  child: Opacity(
                    opacity: compactFade,
                    child: Align(
                      alignment: Alignment.topCenter,
                      child: Container(
                        height: kMiniPlayerCardHeight - 10,
                        margin: const EdgeInsets.fromLTRB(12, 3, 12, 7),
                        decoration: BoxDecoration(
                          // Tinte del acento sobre un fondo cálido oscuro: la
                          // tarjeta toma el color del álbum (como la referencia).
                          // El card flotante usa el MISMO color de fondo que el
                          // player expandido (el acento del álbum), sólido, en vez
                          // del tinte cálido anterior.
                          color: accent,
                          borderRadius: BorderRadius.circular(20),
                          // Sombra suave: la tarjeta flota sobre el contenido
                          // (no hay banda opaca a todo el ancho).
                          boxShadow: const [
                            BoxShadow(
                              color: Colors.black38,
                              blurRadius: 16,
                              offset: Offset(0, 4),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              // ── Artwork COMPARTIDO: el mismo elemento en ambos estados ──
              _sharedArtwork(
                p: hp,
                artSide: artSide,
                artLeft: artLeft,
                artTop: artTop,
              ),

              // ── Contenido de la TARJETA compacta ──
              Positioned.fill(
                child: IgnorePointer(
                  // La tarjeta es interactiva; solo se ignora cuando ya se
                  // desvaneció hacia el player expandido.
                  ignoring: compactFade <= 0,
                  child: Opacity(
                    opacity: compactFade,
                    child: Align(
                      alignment: Alignment.topCenter,
                      child: SizedBox(
                        height: kMiniPlayerCardHeight,
                        width: w,
                        child: _compactPane(theme),
                      ),
                    ),
                  ),
                ),
              ),

              // ── Contenido EXPANDIDO (aparece al expandir) ─────────────
              // Solo se MONTA cuando el panel ha crecido por encima de la
              // tarjeta: con la tarjeta de 76dp su Column no cabe y Flutter
              // pintaba el aviso de overflow ("BOTTOM OVERFLOWED") sobre ella.
              if (widget.height > kMiniPlayerCardHeight + 24)
                Positioned.fill(
                  child: IgnorePointer(
                    ignoring: p < 0.98,
                    child: Opacity(
                      opacity: p,
                      child: _buildExpanded(
                        context,
                        theme: theme,
                        hp: hp,
                        artSide: artSide,
                        artTop: artTop,
                        // Las letras (LyricsView embebido) solo se MONTAN cuando el
                        // player está expandido: colapsado, su fetch/parse/karaoke
                        // corrían ocultos bajo opacidad 0 en cada cambio de pista
                        // (pico de build ~+400ms tras playAt, ver SCPR[JANK]).
                        lyricsActive: hp >= 0.5,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
    final ms = buildSw.elapsedMilliseconds;
    if (ms >= kBuildWatchdogMs) {
      appLog(
        'PERF',
        'overlay build ${ms}ms track=${shortId(_nTrack.value?.id)}',
      );
    }
    return page;
  }

  /// Artwork heredado: escala y se reubica entre la barra (46px, arriba-izq.)
  /// y el expandido (grande, centrado debajo del header).
  ///
  /// La geometría (posición/tamaño/radio) la pasa el morph del padre; el
  /// CONTENIDO (imagen, escala al pausar, slide al cambiar) se suscribe a sus
  /// notifiers para que un cambio de pista/playing reconstruya SOLO este
  /// bloque (y no la barra compacta, los controles ni las letras).
  Widget _sharedArtwork({
    required double p,
    required double artSide,
    required double artLeft,
    required double artTop,
  }) {
    final size = lerp(46, artSide, p);
    final radius = lerp(10, 18, p);
    // 24 = margen de la tarjeta (12) + padding del contenido (12).
    final left = lerp(24, artLeft, p);
    final top = lerp(13, artTop, p);

    return Positioned(
      left: left,
      top: top,
      width: size,
      height: size,
      child: ListenableBuilder(
        listenable: Listenable.merge([
          _nTrack,
          _nPreparing,
          _nPreparingActive,
          _nPlaying,
          _nSlideDir,
          artDragN,
          artDragNeighborN,
          _nArtSlide,
        ]),
        builder: (context, _) {
          final showing = _showingNow;
          final playing = _nPlaying.value;
          // La pausa INTERNA del cambio de canción (play → pause → play al
          // hacer next/prev) NO debe encoger el arte: encogerse y volver a
          // crecer en cada transición era el origen del "3 saltos" en el
          // tramo final del scale-up. Solo una PAUSA REAL (sin pista en
          // preparación) encoge el arte.
          final bool shrink = !playing && !_nPreparingActive.value;
          return AnimatedScale(
            scale: shrink ? 0.93 : 1.0,
            duration: const Duration(milliseconds: 240),
            curve: Curves.easeOutCubic,
            // Doble toque: like / quitar like (+ corazón animado en el punto
            // del toque). Deslizar horizontal: siguiente / anterior. La
            // dirección la piden _goNext/_goPrev (mismos que los botones del
            // transporte): siguiente entra por la DERECHA, anterior por la
            // IZQUIERDA.
            child: GestureDetector(
              onDoubleTapDown: (d) => _armHeartBurst(d.globalPosition),
              onDoubleTap: _toggleFavorite,
              // Long-press: context menu (editar metadatos, añadir a
              // playlist, recalcular color) — igual que el clic derecho en
              // desktop. La posición del menú sale del punto del long-press.
              onLongPressStart: (d) =>
                  _showArtworkContextMenu(d.globalPosition),
              // Artwork ARRASTRABLE: carrusel 1:1 que previsualiza el arte
              // de la pista siguiente/anterior y cambia al soltar (ver
              // [_onArtDragStart/Update/End]).
              onHorizontalDragStart: _onArtDragStart,
              onHorizontalDragUpdate: _onArtDragUpdate,
              onHorizontalDragEnd: _onArtDragEnd,
              child: Stack(
                key: _artStackKey,
                fit: StackFit.expand,
                clipBehavior: Clip.none,
                children: [
                  // Carrusel 1:1 del arrastre (transform del bloque entero;
                  // el AnimatedSwitcher de dentro solo hace el crossfade/slide
                  // cuando la pista cambia por BOTÓN, teclas o fin de pista).
                  // KEY obligatoria: los hijos condicionales del Stack (capa
                  // saliente, preview, corazón) se aparean POR ÍNDICE si no
                  // hay keys — al aparecer la capa saliente, el corazón
                  // heredaba el estado del vecino y su animación se
                  // re-disparaba (bug del like que "se repetía al siguiente").
                  Transform.translate(
                    key: const ValueKey('art-main'),
                    offset: Offset(
                      // Carrusel del arrastre…
                      _artDrag * 120 +
                          // …y entrada del slide dirigido (el nuevo entra
                          // desde el lado del que salió el anterior).
                          (_outgoingT > 0
                              ? -_outgoingDir * (1 - _outgoingT) * 120
                              : 0),
                      0,
                    ),
                    child: Transform.scale(
                      scale:
                          1 -
                          (_artDrag.abs() +
                                  (_outgoingT > 0 ? (1 - _outgoingT) : 0)) *
                              0.18,
                      child: AnimatedSwitcher(
                        // Commit desde el carrusel O slide dirigido en curso O
                        // preparación de pista (el arte ya cambió al entrar a
                        // preparar): SIN animación (la transición la hace el
                        // carrusel; animar encima se sobreponía).
                        duration:
                            _artDragCommit ||
                                _nArtSlide.value > 0 ||
                                _nPreparingActive.value
                            ? Duration.zero
                            : const Duration(milliseconds: 280),
                        switchInCurve: Curves.easeOutCubic,
                        switchOutCurve: Curves.easeInCubic,
                        transitionBuilder: (child, animation) {
                          // El arte que ENTRA viene del lado de _nSlideDir (+1 =
                          // derecha, -1 = izquierda); el que SALE se va por el
                          // lado contrario (su animación va en reverse). Con
                          // dirección 0 no hay desplazamiento: solo fundido.
                          final bool leaving =
                              animation.status == AnimationStatus.reverse;
                          final double dir = leaving
                              ? -_nSlideDir.value
                              : _nSlideDir.value;
                          return SlideTransition(
                            position: Tween<Offset>(
                              begin: Offset(dir, 0),
                              end: Offset.zero,
                            ).animate(animation),
                            child: FadeTransition(
                              opacity: animation,
                              child: child,
                            ),
                          );
                        },
                        child: ClipRRect(
                          key: ValueKey(showing?.id ?? 'placeholder'),
                          borderRadius: BorderRadius.circular(radius),
                          child: showing == null
                              ? _artPlaceholder(p)
                              : CoverImage(
                                  source: showing.thumbnailUrl != null
                                      ? (Track.hiResThumbnail(
                                              showing.thumbnailUrl,
                                            ) ??
                                            showing.thumbnailUrl)
                                      : null,
                                  fit: BoxFit.cover,
                                  // Arte compartido mini (46dp) ↔ expandido
                                  // (~0.88× ancho): 900px crudos bastan y evita
                                  // decodificar y subir a GPU la imagen full-res
                                  // en cada cambio.
                                  cacheWidth: 900,
                                  fallback: _artPlaceholder(p),
                                ),
                        ),
                      ),
                    ),
                  ),
                  // Arte SALIENTE del slide dirigido (botones/teclas/OS):
                  // snapshot del arte visible antes del cambio, saliendo por
                  // el lado contrario del que entra el nuevo — el mismo
                  // movimiento que el carrusel del arrastre.
                  if (_outgoingTrack != null && _outgoingT < 1)
                    Positioned.fill(
                      key: const ValueKey('art-outgoing'),
                      child: IgnorePointer(
                        child: Transform.translate(
                          offset: Offset(_outgoingDir * _outgoingT * 120, 0),
                          child: Opacity(
                            opacity: (1 - _outgoingT).clamp(0.0, 1.0),
                            child: Transform.scale(
                              scale: 1 - _outgoingT * 0.18,
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(radius),
                                child:
                                    (_outgoingUrl == null ||
                                        _outgoingUrl!.isEmpty)
                                    ? _artPlaceholder(p)
                                    : CoverImage(
                                        source:
                                            Track.hiResThumbnail(
                                              _outgoingUrl!,
                                            ) ??
                                            _outgoingUrl,
                                        fit: BoxFit.cover,
                                        cacheWidth: 900,
                                        fallback: _artPlaceholder(p),
                                      ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  // Arte VECINO durante el arrastre: entra del lado hacia el
                  // que se arrastra (preview 1:1, aún sin cambiar de pista).
                  // Oculto tras el commit: el arte nuevo ya es el principal.
                  if (_artDrag.abs() > 0.02 && !_artCommitted)
                    Positioned.fill(
                      key: const ValueKey('art-neighbor'),
                      child: IgnorePointer(
                        child: Transform.translate(
                          offset: Offset(
                            (_artDrag.sign * -1 + _artDrag) * 120,
                            0,
                          ),
                          child: Opacity(
                            opacity: _artDrag.abs().clamp(0.0, 1.0),
                            child: Transform.scale(
                              scale: 1 - ((1 - _artDrag.abs()) * 0.18),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(radius),
                                child: _artNeighborPreview(p),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  // Corazón del doble toque (fuera del ClipRRect: no se
                  // recorta aunque el toque sea cerca de un borde). Se
                  // DESMONTA al terminar (onEnd): quedarse montado era la
                  // otra mitad del bug — cada rebuild re-lanzaba la anim.
                  if (_heartBurst > 0)
                    Positioned(
                      key: const ValueKey('art-heart'),
                      left: _heartBurstPos.dx - 30,
                      top: _heartBurstPos.dy - 30,
                      child: TweenAnimationBuilder<double>(
                        key: ValueKey('burst-$_heartBurst'),
                        tween: _heartBurstTween,
                        duration: const Duration(milliseconds: 900),
                        curve: Curves.easeOutCubic,
                        onEnd: () {
                          if (mounted) setState(() => _heartBurst = 0);
                        },
                        child: const Icon(
                          Icons.favorite_rounded,
                          size: 60,
                          color: Colors.white,
                          shadows: [
                            Shadow(color: Colors.black38, blurRadius: 10),
                          ],
                        ),
                        builder: (context, v, child) {
                          final pop = Curves.elasticOut.transform(
                            (v * 1.25).clamp(0.0, 1.0),
                          );
                          return Opacity(
                            opacity: v > 0.55 ? (1 - v) / 0.45 : 1.0,
                            child: Transform.scale(
                              scale: 0.35 + 0.65 * pop,
                              child: child,
                            ),
                          );
                        },
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  /// Placeholder de arte (sin pista todavía o sin artwork): nota musical
  /// sobre fondo oscuro translúcido.
  Widget _artPlaceholder(double p) {
    return ColoredBox(
      color: Colors.black.withValues(alpha: 0.18),
      child: Center(
        child: Icon(
          Icons.music_note_rounded,
          size: lerp(22, 56, p),
          color: Colors.white.withValues(alpha: 0.8),
        ),
      ),
    );
  }

  double lerp(double a, double b, double t) => a + (b - a) * t.clamp(0.0, 1.0);

  /// Abre el canal del artista desde su nombre en el player. Usa el
  /// `artistChannelId` de la pista si lo tiene; si no, lo resuelve por
  /// InnerTube (misma regla que la card de artista).
  Future<void> _openArtistChannel(Track track) async {
    final onOpen = widget.onOpenArtist;
    if (onOpen == null) return;
    var channelId = track.artistChannelId;
    var name = track.artist;
    if (channelId == null || channelId.isEmpty) {
      try {
        final owner = await context.read<SearchService>().fetchTrackChannel(
          track.id.trim(),
        );
        if (!mounted) return;
        channelId = owner?.$1;
        final resolvedName = owner?.$2;
        if (resolvedName != null && resolvedName.isNotEmpty) {
          name = resolvedName;
        }
      } catch (_) {
        return;
      }
    }
    if (channelId == null || channelId.isEmpty) return;
    onOpen(YtmArtist(browseId: channelId, name: name));
  }

  /// Barra compacta: título/artista + play/siguiente/favorito. Hoja reactiva:
  /// se reconstruye SOLO con los notifiers que muestra (pista, preparando,
  /// playing, buffering, favorito); el tick de posición no la toca.
  Widget _compactPane(ThemeData theme) {
    const cream = Color(0xFFF3E7D3);
    return ListenableBuilder(
      listenable: Listenable.merge([
        _nTrack,
        _nPreparing,
        _nPreparingActive,
        _nPlaying,
        _nBuffering,
        _nAccent,
      ]),
      builder: (context, _) {
        final showing = _showingNow;
        final loading = _nTrack.value == null && _nPreparingActive.value;
        final playing = _nPlaying.value;
        final buffering = _nBuffering.value;
        return Padding(
          // El cover lo pinta el artwork compartido (24,13): el texto arranca
          // a su derecha y los controles quedan con 12 de margen.
          padding: const EdgeInsets.fromLTRB(82, 6, 12, 8),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    HoverUnderlineText(
                      text: showing?.title ?? 'Scrup',
                      maxLines: 1,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: _staticWhite,
                        height: 1.2,
                      ),
                      onTap: showing == null ? null : widget.onExpand,
                    ),
                    if (showing != null && showing.artist.isNotEmpty) ...[
                      const SizedBox(height: 1),
                      HoverUnderlineText(
                        text: loading ? 'Cargando…' : showing.artist,
                        maxLines: 1,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: _staticWhite.withValues(alpha: 0.72),
                          height: 1.2,
                        ),
                        onTap: loading || widget.onOpenArtist == null
                            ? null
                            : () => _openArtistChannel(showing),
                      ),
                    ],
                    const SizedBox(height: 5),
                    _FlatProgress(pos: _nPos, dur: _nDur, color: _staticWhite),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              if (loading)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.2,
                      color: _staticWhite,
                    ),
                  ),
                )
              else ...[
                // Play/pausa: cuadrado redondeado crema (como la referencia).
                Material(
                  color: cream,
                  borderRadius: BorderRadius.circular(12),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => _player.togglePlayPause(),
                    child: SizedBox(
                      width: 46,
                      height: 34,
                      child: Icon(
                        buffering
                            ? Icons.hourglass_top_rounded
                            : (playing
                                  ? Icons.pause_rounded
                                  : Icons.play_arrow_rounded),
                        size: 20,
                        color: const Color(0xFF1B1814),
                      ),
                    ),
                  ),
                ),
                SizedBox(
                  width: 40,
                  height: 40,
                  child: IconButton(
                    padding: EdgeInsets.zero,
                    iconSize: 22,
                    color: _staticWhite,
                    tooltip: 'Siguiente',
                    icon: const Icon(Icons.skip_next_rounded),
                    onPressed: _goNext,
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  // -----------------------------------------------------------------
  // PLAYER EXPANDIDO (pantalla completa)
  // -----------------------------------------------------------------
  Widget _buildExpanded(
    BuildContext context, {
    required ThemeData theme,
    required double hp,
    required double artSide,
    required double artTop,
    required bool lyricsActive,
  }) {
    final safeTop = MediaQuery.paddingOf(context).top;
    // El arte está en coords de pantalla completa; el contenido de la columna
    // vive debajo del header (52) + SafeArea. El espaciador coloca los
    // controles justo debajo del borde inferior del arte, siguiéndolo con la
    // misma escala (`hp`) para que arranquen juntos desde el primer instante.
    final double artBottomP = lerp(7, artTop, hp) + lerp(46, artSide, hp);
    // Separación extra entre el arte heredado y el contenedor de título /
    // controles en el player expandido.
    const double artControlsGap = 24.0;
    final double controlsTop = (artBottomP - 52 - safeTop + artControlsGap)
        .clamp(0.0, double.infinity);

    // Stack a pantalla completa: el CONTENIDO (header + controles) vive en un
    // [SafeArea] propio (nunca bajo los controles del sistema); el sheet de
    // letras va FUERA del SafeArea inferior para que su fondo llegue al borde
    // real de la pantalla (edge-to-edge) y su contenido se ajusta solo con el
    // inset del sistema (ver [_LyricsPeek]).
    return Stack(
      children: [
        SafeArea(
          child: Column(
            children: [
              // ── Header: [v] cierre + cola ───────────────────────────
              // El header NO vive en una hoja reactiva: sin escuchar
              // [_nAccent] se quedaba blanco (o negro) fijo mientras el
              // resto del player cambiaba de polaridad con el acento — esa
              // era la "transición diferente" frente a los controles.
              SizedBox(
                height: 52,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: ListenableBuilder(
                    listenable: _nAccent,
                    builder: (context, _) => Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        IconButton(
                          icon: const Icon(
                            Icons.keyboard_arrow_down_rounded,
                            size: 28,
                          ),
                          color: _staticWhiteA(0.9),
                          tooltip: 'Cerrar',
                          onPressed: widget.onClose,
                        ),
                        IconButton(
                          icon: const Icon(Icons.queue_music_rounded, size: 24),
                          color: _staticWhiteA(0.9),
                          tooltip: 'Cola',
                          onPressed: widget.onOpenQueue,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              // ── Contenido: controles debajo del arte heredado ─────
              // IMPORTANTE: el espaciador que baja el bloque hasta quedar
              // justo debajo del arte va FUERA del scrollable (como un hueco
              // simple). Si viviera dentro del SingleChildScrollView, el
              // viewport del scroll taparía TODO el artwork (área vacía) y
              // los gestos del arte (doble toque / deslizar) nunca llegarían.
              SizedBox(height: controlsTop),
              Expanded(
                child: SingleChildScrollView(
                  physics: const ClampingScrollPhysics(),
                  child: Center(
                    // El bloque usa SIEMPRE el MISMO ancho que el artwork a
                    // escala normal (artSide): solo el arte se encoge al
                    // pausar (0.93). Los controles NO se escalan — se
                    // mantienen alineados con los extremos del arte sin
                    // encogerse al cambiar de canción.
                    child: SizedBox(
                      width: artSide,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _contentColumn(theme),
                          // ── Cards del now playing (letras + créditos) ──
                          // Recicladas del panel de desktop vía
                          // [NowPlayingExtras]: la card de letras ABRE el
                          // contenedor completo (reemplaza al antiguo sheet
                          // sobresalido, eliminado). Se montan solo con el
                          // player expandido (mismo gate que las letras).
                          // El ValueListenableBuilder re-dona la pista actual:
                          // la Column del player NO se reconstruye en cada
                          // cambio de pista (sus hojas escuchan notifiers
                          // propios), sin esto la card mostraría la vieja.
                          // SIN padding extra arriba: _contentColumn ya cierra
                          // con SizedBox(height: 16) — el mismo aire que hay
                          // tras la fila shuffle/repeat/add — y sumar otro
                          // 16 duplicaba la separación respecto del resto.
                          if (lyricsActive)
                            ValueListenableBuilder<Track?>(
                              valueListenable: _nTrack,
                              builder: (context, track, _) => NowPlayingExtras(
                                track: track,
                                theme: theme,
                                l10n: AppLocalizations.of(context),
                                onOpenLyrics: () =>
                                    _lyricsPeekKey.currentState?.open(),
                                // ANDROID: card de artista ENTRE letras y
                                // créditos, clicable al detalle del canal.
                                showArtistCard: true,
                                onOpenArtist: widget.onOpenArtist,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        // ── Letras: sheet OCULTO por defecto (no sobresale). La card de
        //    letras del now playing lo abre vía [_lyricsPeekKey]; su fondo
        //    cubre los controles mientras está abierto.
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: _LyricsPeek(
            key: _lyricsPeekKey,
            enabled: lyricsActive,
            onChanged: widget.onLyricsOpenChanged,
            // Para el MODO COMPARTIR: pista actual (título/artista/artwork)
            // y posición (línea inicial de la selección).
            track: _showingNow,
            position: _nPos,
          ),
        ),
      ],
    );
  }

  /// Columna de contenido expandido. Cada sub-bloque es una hoja reactiva
  /// independiente: fila de título/favorito, barra de progreso con tiempos y
  /// transporte. Un tick de posición reconstruye solo la barra; un cambio de
  /// pista reconstruye el título/transporte pero no pide frames por el
  /// progreso; el acento repinta únicamente el botón de play.
  Widget _contentColumn(ThemeData theme) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Titulo/artista a la IZQUIERDA, favorito al extremo derecho. El
        // [_flushGlyph] compensa la holgura interna del IconButton para que
        // el glifo quede alineado con el borde del artwork.
        ListenableBuilder(
          listenable: Listenable.merge([
            _nTrack,
            _nPreparing,
            _nPreparingActive,
            _nFav,
            _nBlockLoader,
            _nAccent,
          ]),
          builder: (context, _) {
            final track = _showingNow;
            final fav = _nFav.value;
            return Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        track?.title ?? 'Scrup',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w800,
                          color: track == null
                              ? _staticWhiteA(0.8)
                              : _staticWhite,
                        ),
                      ),
                      if (track != null && track.artist.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: HoverUnderlineText(
                            text: track.artist,
                            maxLines: 1,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: _staticWhiteA(0.85),
                            ),
                            onTap: widget.onOpenArtist == null
                                ? null
                                : () => _openArtistChannel(track),
                          ),
                        ),
                    ],
                  ),
                ),
                // Favorito: glifo alineado al extremo derecho del artwork.
                IconButton(
                  icon: _flushGlyph(
                    right: true,
                    icon: Icon(
                      fav
                          ? Icons.favorite_rounded
                          : Icons.favorite_border_rounded,
                    ),
                  ),
                  color: fav ? _staticWhite : _staticWhiteA(0.85),
                  tooltip: fav ? 'Quitar de favoritos' : 'Agregar a favoritos',
                  onPressed: _toggleFavorite,
                ),
              ],
            );
          },
        ),
        const SizedBox(height: 12),
        // Barra de progreso (limpia, sin dot) a TODO el ancho del bloque
        // (= ancho del artwork): sus extremos coinciden con los del arte.
        // Los números de duración van DEBAJO, en los extremos de la barra.
        // El [_SeekBar] se suscribe SOLO a posición/duración: el resto del
        // overlay no se reconstruye por el tick de 1Hz ni por el arrastre.
        _SeekBar(posN: _nPos, durN: _nDur, onSeek: (d) => _player.seek(d)),
        const SizedBox(height: 8),
        // Transporte: prev | play | next. Prev y next van en contenedores
        // cuadrados translúcidos (mockup de referencia); shuffle/repeat y
        // añadir a playlist viven en el contenedor ancho de abajo.
        ListenableBuilder(
          listenable: Listenable.merge([
            _nTrack,
            _nPreparing,
            _nPreparingActive,
            _nPlaying,
            _nBuffering,
            _theme,
          ]),
          builder: (context, _) {
            final track = _showingNow;
            final playing = _nPlaying.value;
            final buffering = _nBuffering.value;
            final preparingActive = _nPreparingActive.value;
            final bool blockLoader =
                (buffering || preparingActive) && _nBlockLoader.value;
            return Row(
              // Los 3 botones llenan el ancho del artwork con gaps de 12px:
              // el mismo gap vertical entre la fila y el contenedor de abajo,
              // así la retícula queda simétrica.
              children: [
                Expanded(
                  child: _SquareButton(
                    icon: Icons.skip_previous_rounded,
                    color: _staticWhite,
                    onPressed: track == null ? null : _goPrev,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _PlayPauseButton(
                    playing: playing,
                    darkContent: _darkContent,
                    // Loader SOLO tras ~250ms de carga real: un loader de 1-2
                    // frames parpadea. El estado `playing` manda sobre el loader.
                    loading: blockLoader,
                    onPressed: track == null ? null : _player.togglePlayPause,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _SquareButton(
                    icon: Icons.skip_next_rounded,
                    color: _staticWhite,
                    onPressed: track == null ? null : _goNext,
                  ),
                ),
              ],
            );
          },
        ),
        const SizedBox(height: 12),
        // Contenedor ancho (mismo ancho que el artwork): shuffle | repeat |
        // añadir a playlist. Activo = opacidad completa; inactivo = tenue.
        ListenableBuilder(
          listenable: Listenable.merge([
            _player.shuffle,
            _player.repeatMode,
            _nTrack,
            _theme,
          ]),
          builder: (context, _) {
            final track = _showingNow;
            return Container(
              height: 64,
              decoration: BoxDecoration(
                color: _tileColor,
                borderRadius: BorderRadius.circular(18),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  IconButton(
                    iconSize: 26,
                    icon: const Icon(Icons.shuffle_rounded),
                    color: _player.shuffle.value
                        ? _staticWhite
                        : _staticWhite.withValues(alpha: 0.55),
                    tooltip: 'Aleatorio',
                    onPressed: _player.toggleShuffle,
                  ),
                  IconButton(
                    iconSize: 26,
                    icon: Icon(_repeatIcon(_player.repeatMode.value)),
                    color: _player.repeatMode.value != LoopMode.off
                        ? _staticWhite
                        : _staticWhite.withValues(alpha: 0.55),
                    tooltip: 'Repetir',
                    onPressed: _player.toggleRepeat,
                  ),
                  IconButton(
                    iconSize: 24,
                    icon: const Icon(Icons.playlist_add_rounded),
                    color: _staticWhite,
                    tooltip: 'Agregar a playlist',
                    onPressed: track == null
                        ? null
                        : () => showAddToPlaylistDialog(context, track),
                  ),
                ],
              ),
            );
          },
        ),
        const SizedBox(height: 16),
      ],
    );
  }

  /// Relleno translúcido de los contenedores cuadrado/ancho del transporte.
  /// Idéntico al de los botones prev/play/next para que se vean uniformes.
  Color get _tileColor => _staticWhite.withValues(alpha: 0.10);

  /// Compensa la holgura interna del [IconButton] (el glifo queda centrado
  /// en el área táctil de 48dp): lo desplaza hacia el borde de la fila para
  /// que quede alineado con el extremo del artwork (y de la barra de
  /// progreso), sin mover el área táctil.
  Widget _flushGlyph({
    required Widget icon,
    required bool right,
    double iconSize = 24,
  }) {
    final shift = (48 - iconSize) / 2;
    return Transform.translate(
      offset: Offset(right ? shift : -shift, 0),
      child: icon,
    );
  }

  IconData _repeatIcon(LoopMode mode) {
    switch (mode) {
      case LoopMode.off:
        return Icons.repeat_rounded;
      case LoopMode.all:
        return Icons.repeat_rounded;
      case LoopMode.one:
        return Icons.repeat_one_rounded;
    }
  }
}

/// Formatea una duración como m:ss (o h:mm:ss si supera la hora).
String _fmtDur(Duration? d) {
  if (d == null) return '--:--';
  final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
  final h = d.inHours;
  final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
  if (h > 0) {
    final mm = d.inHours * 60 + d.inMinutes.remainder(60);
    return '$mm:${s.toString().padLeft(2, '0')}';
  }
  return '$m:$s';
}

/// Botón cuadrado translúcido (prev/next del player expandido): contenedor
/// redondeado con el glifo centrado, como el mockup de referencia.
class _SquareButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onPressed;
  final Color color;

  const _SquareButton({
    required this.icon,
    required this.onPressed,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 64,
      width: double.infinity,
      child: Material(
        color: color.withValues(alpha: 0.10),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          child: Center(child: Icon(icon, size: 30, color: color)),
        ),
      ),
    );
  }
}

class _PlayPauseButton extends StatelessWidget {
  final bool playing;
  final bool loading;

  /// Acento claro → contenido NEGRO sobre el tile claro.
  final bool darkContent;

  final VoidCallback? onPressed;

  const _PlayPauseButton({
    required this.playing,
    required this.loading,
    required this.onPressed,
    this.darkContent = false,
  });

  @override
  Widget build(BuildContext context) {
    // Mismo tile translúcido que los botones cuadrados de prev/next: los
    // tres controles forman una fila uniforme.
    final base = darkContent ? Colors.black : Colors.white;
    return SizedBox(
      width: double.infinity,
      height: 64,
      child: Material(
        color: base.withValues(alpha: 0.10),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          child: Center(
            child: loading
                ? SizedBox(
                    width: 26,
                    height: 26,
                    child: CircularProgressIndicator(
                      strokeWidth: 3,
                      color: base,
                    ),
                  )
                : Icon(
                    playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                    size: 36,
                    color: base,
                  ),
          ),
        ),
      ),
    );
  }
}

/// Barra de progreso del player expandido (slider + tiempos), hoja reactiva
/// aislada: escucha SOLO posición/duración y gestiona su propio estado de
/// arrastre. Un tick de 1Hz o un scrub reconstruye únicamente esta barra.
class _SeekBar extends StatefulWidget {
  final ValueListenable<Duration> posN;
  final ValueListenable<Duration?> durN;
  final ValueChanged<Duration> onSeek;

  const _SeekBar({
    required this.posN,
    required this.durN,
    required this.onSeek,
  });

  @override
  State<_SeekBar> createState() => _SeekBarState();
}

class _SeekBarState extends State<_SeekBar> {
  bool _dragging = false;
  double _dragValue = 0;

  /// Color de la barra/tiempos: blanco estándar, NEGRO sobre acentos
  /// claros (el player entero cambia de polaridad juntos).
  bool get _dark =>
      context.read<ThemeController>().accentColor != null &&
      ArtworkPaletteService.prefersBlackInk(
        context.read<ThemeController>().accentColor!,
      );

  Color get _barColor => _dark ? Colors.black : Colors.white;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([widget.posN, widget.durN]),
      builder: (context, _) {
        final dur = widget.durN.value;
        final total = (dur?.inMilliseconds ?? 0).toDouble();
        final posMs = _dragging
            ? _dragValue
            : widget.posN.value.inMilliseconds.toDouble();
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SliderTheme(
              // Barra LIMPIA, como en desktop: línea fina sin dot ni
              // indicador; se arrastra/toca la propia línea.
              data: SliderTheme.of(context).copyWith(
                trackHeight: 4,
                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 0),
                overlayShape: const RoundSliderOverlayShape(overlayRadius: 0),
                showValueIndicator: ShowValueIndicator.never,
                activeTrackColor: _barColor,
                inactiveTrackColor: _barColor.withValues(alpha: 0.3),
              ),
              child: Slider(
                value: total <= 0 ? 0 : posMs.clamp(0.0, total),
                max: total <= 0 ? 1 : total,
                onChangeStart: (_) => setState(() => _dragging = true),
                onChanged: (v) => setState(() => _dragValue = v),
                onChangeEnd: (v) {
                  widget.onSeek(Duration(milliseconds: v.round()));
                  setState(() {
                    _dragging = false;
                  });
                },
              ),
            ),
            // Separación del tiempo respecto a la barra: no queda pegado.
            const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    _fmtDur(
                      _dragging
                          ? Duration(milliseconds: _dragValue.round())
                          : widget.posN.value,
                    ),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: _barColor.withValues(alpha: 0.85),
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  Text(
                    _fmtDur(dur),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: _barColor.withValues(alpha: 0.85),
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Fondo plano de acento con crossfade RGB al cambiar de pista.
///
/// Se suscribe al [ThemeController] (el acento lo calcula la paleta del
/// artwork) y anima SOLO un [ColoredBox] (capa barata, sin saveLayer): el
/// contenido va como `child` y no se reconstruye en cada frame del fundido.
/// A propósito NO se interpola en HSL (el camino por el círculo de matiz
/// generaba un tercer color vívido intermedio). Antes el overlay entero se
/// reconstruía en cada cambio de acento (era el [context.watch] del build);
/// ahora solo esta capa reacciona al acento.
class _AccentBackground extends StatefulWidget {
  final ThemeController controller;
  final Widget child;

  const _AccentBackground({required this.controller, required this.child});

  @override
  State<_AccentBackground> createState() => _AccentBackgroundState();
}

class _AccentBackgroundState extends State<_AccentBackground>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double> _anim;
  late Color _from;
  late Color _to;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 350),
    );
    // Misma curva que el sheet de letras y el miniplayer: los tres fundidos
    // corren en fase (misma duración y curva, arrancan en el mismo frame).
    _anim = CurvedAnimation(parent: _ctrl, curve: Curves.easeOutCubic);
    final initial = widget.controller.accentColor ?? _kIdleSurface;
    _from = initial;
    _to = initial;
    widget.controller.addListener(_onAccentChanged);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onAccentChanged);
    _ctrl.dispose();
    super.dispose();
  }

  void _onAccentChanged() {
    final target = widget.controller.accentColor ?? _kIdleSurface;
    if (target == _to) return;
    // Si estaba animando, parte del color REAL mostrado (no del objetivo
    // anterior) hacia el nuevo acento.
    final current = _ctrl.isAnimating
        ? Color.lerp(_from, _to, _anim.value)!
        : _to;
    appLog('UI', 'bg-anim ${colorHex(current)} → ${colorHex(target)}');
    setState(() {
      _from = current;
      _to = target;
    });
    _ctrl.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (context, child) {
        final color = (_ctrl.isAnimating || _ctrl.value > 0)
            ? Color.lerp(_from, _to, _anim.value)!
            : _to;
        return ColoredBox(color: color, child: child);
      },
      child: widget.child,
    );
  }
}

/// Panel de letras MONTADO en el player expandido: siempre visible como un
/// handle en la base, que se abre ("despliega") arrastrándolo hacia arriba y
/// se cierra arrastrándolo hacia abajo o pulsando el handle/la «X».
///
/// El sheet se desliza por encima de los controles (como en forawn_mobile),
/// cubriéndolos mientras está abierto, y muestra las letras con
/// [LyricsView] en modo `embedded`.

/// Panel de letras MONTADO en el player expandido: OCULTO por defecto (no
/// sobresale del player). Se abre desde la card de letras del now playing
/// (ver [open]) y se cierra arrastrándolo hacia abajo o pulsando el
/// handle/la «X». Mientras está abierto se desliza por encima de los
/// controles cubriéndolos, y muestra las letras con [LyricsView] embedded.
///
/// El sheet se desliza por encima de los controles (como en forawn_mobile),
/// cubriéndolos mientras está abierto, y muestra las letras con
/// [LyricsView] en modo `embedded`.
///
/// Se suscribe SOLO al acento ([ThemeController]): su geometría la recibe
/// del morph del padre (LayoutBuilder) y las letras ([LyricsView]) ya
/// siguen la pista por su cuenta — así los eventos del overlay no reconstruyen
/// el panel.
class _LyricsPeek extends StatefulWidget {
  /// `true` solo con el player expandido: con el miniplayer colapsado las
  /// letras NO se montan (ni fetch, ni parse, ni karaoke ocultos).
  final bool enabled;

  /// Notifica a la app cuando se abre/cierra (para bloquear el panel).
  final ValueChanged<bool>? onChanged;

  /// Pista actual (para el modo compartir: título/artista/artwork).
  final Track? track;

  /// Posición de reproducción (línea inicial de la selección de share).
  final ValueNotifier<Duration> position;

  const _LyricsPeek({
    super.key,
    required this.enabled,
    this.onChanged,
    this.track,
    required this.position,
  });

  @override
  State<_LyricsPeek> createState() => _LyricsPeekState();
}

class _LyricsPeekState extends State<_LyricsPeek> {
  /// 0 = recogido (solo handle), 1 = abierto. Se anima con [AnimatedContainer].
  double _open = 0.0;
  bool _dragging = false;

  /// Acciones de letras DISPONIBLES, publicadas por el [LyricsView] embebido
  /// a través de su [LyricsView.actionsNotifier]. El header las usa para
  /// habilitar/deshabilitar sus botones; al ser un notifier local (y no el
  /// mapa estático leído durante el build) el refresco es fiable.
  final ValueNotifier<Set<String>> _actionsNotifier = ValueNotifier(
    const <String>{},
  );

  late final ThemeController _theme;

  /// Acento actual del sheet (reservado; el fondo ahora usa el color de los
  /// botones del player).
  Color _accent = _kIdleSurface;

  // Mismo esquema que los botones del player: blanco estático (o negro con  // acento claro) — así el sheet comparte el fondo de los controles.
  bool get _darkContent =>
      _theme.accentColor != null &&
      ArtworkPaletteService.prefersBlackInk(_theme.accentColor!);

  Color get _staticWhite => _darkContent ? Colors.black : Colors.white;

  Color _staticWhiteA(double a) => _darkContent
      ? Colors.black.withValues(alpha: a)
      : Colors.white.withValues(alpha: a);

  // Fondo sólido equivalente a los botones del player: overlay blanco/negro
  // al 10% compuesto sobre el color real del player (acento o surface idle).
  Color _sheetSolidColor(ThemeData theme) {
    final base = _theme.accentColor ?? theme.colorScheme.surfaceContainerHigh;
    return Color.alphaBlend(_staticWhiteA(0.10), base);
  }

  @override
  void initState() {
    super.initState();
    _theme = context.read<ThemeController>();
    _accent = _theme.accentColor ?? _kIdleSurface;
    _theme.addListener(_onAccentChanged);
  }

  @override
  void dispose() {
    _theme.removeListener(_onAccentChanged);
    _actionsNotifier.dispose();
    super.dispose();
  }

  void _onAccentChanged() {
    final accent = _theme.accentColor ?? _kIdleSurface;
    if (accent == _accent) return;
    setState(() => _accent = accent);
  }

  /// Comportamiento: el sheet SIGUE al dedo 1:1 (recorre exactamente lo que
  /// recorre el dedo, nunca más rápido). Al soltar, un recorrido CORTO hacia
  /// arriba lo abre COMPLETO (y uno corto hacia abajo lo cierra del todo):
  /// el umbral es por DISTANCIA recorrida, no por sensibilidad.
  // Recorrido mínimo (fracción de la altura de referencia) para abrir/cerrar
  // COMPLETO al soltar: ~4.5% de la pantalla (~40dp efectivos tras el slop
  // del touch) en vez de ~35-40%.
  static const double _snapTravelFrac = 0.045;

  double _dragDist = 0;
  double _dragStartOpen = 0;
  double _refH = 1;

  /// Color previo del sheet para el fundido (igual que el fondo del player).
  Color? _sheetPrev;

  /// `true` mientras el sheet se está mostrando (abierto o animando). Con
  /// [_open] == 0 y !_shown el sheet NO se monta: no sobresale nada.
  bool _shown = false;

  /// Abre el sheet (desde la card de letras del now playing). Idempotente.
  void open() {
    if (_open >= 0.5 && _shown) return;
    setState(() {
      _shown = true;
      _open = 1.0;
    });
    widget.onChanged?.call(true);
  }

  // ── Acciones de letras en el header del sheet ────────────────────────
  // Claves internas de LyricsView: el botón vive aquí (Android no tiene
  // hover para mostrar los flotantes) pero PRESIONA el botón real del view,
  // así reutiliza sus diálogos y estado sin duplicar lógica.
  // Puente al registro estático de LyricsView (el view ACTIVO rellena el
  // mapa en cada build): los botones reutilizan diálogos/estado reales sin
  // duplicar lógica ni claves globales frágiles. Quedan deshabilitados
  // (null) cuando no procede (sin letras/sin pista).
  static const List<String> _lyricsActions = [
    'karaoke',
    'offset',
    'search',
    'share',
  ];

  IconData _lyricsActionIcon(String action) => switch (action) {
    'karaoke' => Icons.graphic_eq_rounded,
    'offset' => Icons.timer_rounded,
    'search' => Icons.search_rounded,
    _ => Icons.share_rounded,
  };

  String _lyricsActionTooltip(String action) {
    final l10n = AppLocalizations.of(context);
    return switch (action) {
      'karaoke' => l10n.karaokeSweepOn,
      'offset' => l10n.syncLyricsTitle,
      'search' => l10n.searchLyrics,
      _ => l10n.shareLyrics,
    };
  }

  void _runLyricsAction(String action) {
    // SHARE en Android: NO abre el dialog de desktop (no hay espacio) —
    // activa el MODO COMPARTIR de este sheet: el mismo contenedor
    // arrastrable muestra el flujo de 2 pasos (selección → preview) con el
    // dialog inline reutilizado.
    if (action == 'share') {
      if (LyricsView.activeActions['share'] == null) return;
      setState(() => _shareMode = true);
      return;
    }
    LyricsView.activeActions[action]?.call();
  }

  /// `true` mientras el sheet muestra el flujo de compartir (2 pasos) en
  /// lugar de las letras normales.
  bool _shareMode = false;

  /// Letras resueltas para el modo compartir (fetch con el MISMO singleton
  /// LyricsService que usa el view — cacheado, sin request duplicado).
  SyncedLyrics? _shareLyrics;
  Track? _shareTrack;
  bool _shareLoading = false;

  /// Monta el flujo de compartir inline (2 pasos). Resuelve letras+track en
  /// el primer build del modo y renderiza [LyricsShareDialog] con inline:true.
  Widget _buildInlineShare(ThemeData theme) {
    final track = widget.track;
    if (_shareLoading && _shareTrack?.id == track?.id) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_shareTrack?.id != track?.id) {
      // (Re)carga: pista nueva o primera entrada al modo.
      _shareTrack = track;
      _shareLyrics = null;
      _shareLoading = true;
      if (track != null) {
        final title = track.title;
        final artist = track.artist;
        final svc = context.read<LyricsService>();
        final trackId = track.id;
        void applyLyrics(SyncedLyrics? l) {
          if (!mounted || _shareTrack?.id != trackId) return;
          if (l == null && _shareLyrics != null) return;
          setState(() {
            _shareLyrics = l;
            _shareLoading = false;
          });
        }

        unawaited(
          svc
              .fetchLyrics(
                title,
                artist,
                videoId: track.id,
                duration: track.duration,
                album: track.album,
                onUpdate: applyLyrics,
              )
              .then(applyLyrics)
              .catchError((_) {
                if (!mounted || _shareTrack?.id != trackId) return;
                setState(() => _shareLoading = false);
              }),
        );
      } else {
        _shareLoading = false;
      }
    }
    final lyrics = _shareLyrics;
    final t = _shareTrack;
    if (t == null) {
      return Center(
        child: Text(
          AppLocalizations.of(context).lyricsNoTrack,
          style: theme.textTheme.bodyMedium,
        ),
      );
    }
    if (lyrics == null) {
      return Center(
        child: Text(
          AppLocalizations.of(context).lyricsNotFound,
          style: theme.textTheme.bodyMedium,
          textAlign: TextAlign.center,
        ),
      );
    }
    // Línea inicial: la actual del playback (sin offset manual: el share
    // es una foto estática, y el offset del view no es accesible desde aquí).
    final idx = lyrics.getCurrentLineIndex(widget.position.value) ?? 0;
    return LyricsShareDialog(
      lyrics: lyrics,
      initialIndex: idx,
      trackTitle: t.title,
      artist: t.artist,
      artworkUrl: t.thumbnailUrl,
      accentColor: _theme.accentColor,
      inline: true,
      onCloseContainer: () {
        // Cierra el flujo Y el sheet: vuelve al player expandido normal.
        setState(() {
          _shareMode = false;
          _shareLyrics = null;
          _shareTrack = null;
        });
        _toggle();
      },
    );
  }

  /// Datos vivos de la pista con letras (los toma del registro de
  /// LyricsView indirectamente: el dialog inline necesita lyrics/track; el
  /// view activo los expone vía el closure de share — aquí usamos el track
  /// del player y pedimos las letras al servicio con el MISMO cache).

  void _onDragStart(DragStartDetails d) {
    _dragging = true;
    _dragDist = 0;
    _dragStartOpen = _open;
  }

  /// [travel] = recorrido total del sheet (recogido → abierto): el sheet se
  /// mueve 1:1 con el dedo sobre ese recorrido.
  void _onDragUpdate(DragUpdateDetails d, double refH, double travel) {
    _refH = refH;
    _dragDist += d.delta.dy;
    setState(() {
      _open = (_dragStartOpen - _dragDist / travel).clamp(0.0, 1.0);
    });
  }

  void _onDragEnd(DragEndDetails d) {
    _dragging = false;
    final double vel = d.primaryVelocity ?? 0.0;
    final double snapTravel = _refH * _snapTravelFrac;
    final bool target;
    if (vel.abs() > 400) {
      // Flick rápido: abre al arrastrar arriba y cierra al arrastrar abajo,
      // sin depender de la distancia recorrida.
      target = vel < 0;
    } else if (_dragDist <= -snapTravel) {
      // Recorrido corto hacia arriba -> se abre COMPLETO.
      target = true;
    } else if (_dragDist >= snapTravel) {
      // Recorrido corto hacia abajo -> se cierra del todo.
      target = false;
    } else {
      // Movimiento mínimo: mantén el estado actual.
      target = _open >= 0.5;
    }
    final changed = target != (_open >= 0.5);
    setState(() {
      _open = target ? 1.0 : 0.0;
      // Cierre por drag: reset del modo compartir también.
      if (!target) {
        _shareMode = false;
        _shareLyrics = null;
        _shareTrack = null;
        _shareLoading = false;
      }
    });
    if (changed) widget.onChanged?.call(target);
  }

  void _toggle() {
    final target = _open < 0.5;
    final changed = target != (_open >= 0.5);
    setState(() {
      _open = target ? 1.0 : 0.0;
      // Al cerrar el sheet sale del modo compartir (reset de estado).
      if (!target) {
        _shareMode = false;
        _shareLyrics = null;
        _shareTrack = null;
        _shareLoading = false;
      }
    });
    if (changed) widget.onChanged?.call(target);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // Sin Align exterior: el padre lo ancla a la base con [Positioned] y el
    // widget ocupa SOLO el alto del sheet (el LayoutBuilder se ajusta al
    // child). Un [Align] a pantalla completa absorbía todos los gestos por
    // encima del sheet y congelaba el player.
    // Oculto por completo cuando está cerrado y no hay gesto/animación en
    // curso: el player expandido NO muestra ninguna franja de letras.
    if (!_shown && !_dragging && _open == 0) {
      return const SizedBox.shrink();
    }
    return LayoutBuilder(
      builder: (context, c) {
        // Altura de referencia: si el padre no acota la altura (p. ej. un
        // [Positioned] sin top/height), usa la pantalla para que el cálculo
        // del sheet sea finito (con ∞ el resultado es NaN y no se pinta).
        final double maxH = c.maxHeight.isFinite
            ? c.maxHeight
            : MediaQuery.sizeOf(context).height;
        // Inset inferior del sistema (gestos ~24dp, 3 botones ~48-60dp): el
        // sheet se apoya en el borde real de la pantalla (su fondo llega
        // abajo del todo), pero su CONTENIDO (handle + letras) respeta el
        // inset y nunca queda bajo los botones de navegación. Por eso el
        // alto colapsado incluye el inset: handle de 48dp arriba + banda de
        // fondo del sheet por debajo hasta el borde.
        final double bottomInset = MediaQuery.paddingOf(context).bottom;
        // Sin franja permanente: el sheet parte de altura 0 (invisible) y se
        // despliega completo desde la card. El inset inferior solo aplica
        // mientras está abierto (su fondo sigue llegando al borde real).
        final collapsed = 0.0;
        // Abierto: 90% de la pantalla (antes 80%): el karaoke gana espacio
        // vertical; queda una franja del player arriba (header cerrar/cola).
        final openH = maxH * 0.90;
        // Recorrido total del sheet (recogido → abierto): se usa para que
        // el sheet siga al dedo 1:1 durante el arrastre.
        final double travel = openH - collapsed;
        final sheetH = collapsed + (_open * travel);

        // El COLOR del sheet se anima con el mismo tween que el fondo del
        // player (350ms, easeOutCubic): antes cambiaba al instante y se
        // adelantaba al fondo. El AnimatedContainer interior conserva SOLO
        // la animación de altura; el color lo pinta el tween exterior para
        // no encadenar dos animaciones implícitas.
        // SÓLIDO (no translúcido): mismo tono que los botones (overlay
        // 10% blanco/negro) compuesto sobre el fondo real del player
        // (acento, o surfaceContainerHigh en idle).
        final Color target = _sheetSolidColor(Theme.of(context));
        final Color begin = _sheetPrev ?? target;
        if (_sheetPrev != target) {
          appLog('UI', 'sheet ${colorHex(_sheetPrev)} → ${colorHex(target)}');
          _sheetPrev = target;
        }
        return TweenAnimationBuilder<Color?>(
          key: ValueKey(target),
          tween: ColorTween(begin: begin, end: target),
          duration: const Duration(milliseconds: 350),
          curve: Curves.easeOutCubic,
          // El subárbol estático va en `child` (se construye UNA vez): por
          // frame del fundido solo se reconstruye el DecoratedBox del
          // color. Antes el builder reconstruía handle + letras en cada
          // frame (tween a 90Hz = caída de fps en el cambio).
          builder: (context, color, child) {
            return DecoratedBox(
              decoration: BoxDecoration(
                color: color,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(20),
                ),
              ),
              child: child,
            );
          },
          child: AnimatedContainer(
            duration: _dragging
                ? Duration.zero
                : const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            onEnd: () {
              // Cierre terminado: desmonta el sheet (queda oculto).
              if (_open == 0 && !_dragging && mounted) {
                setState(() => _shown = false);
              }
            },
            height: sheetH,
            width: double.infinity,
            // El padding del inset va AQUÍ (dentro de la caja con color de
            // arriba) para que el fondo llegue al borde real de la pantalla
            // (edge-to-edge, bajo la barra de navegación) y solo el
            // contenido (handle + letras) respete el inset.
            padding: EdgeInsets.only(bottom: bottomInset),
            decoration: const BoxDecoration(color: Colors.transparent),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Handle (siempre visible, ~48px). El arrastre está acotado
                // al handle para no chocar con el scroll de las letras.
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onVerticalDragStart: _onDragStart,
                  onVerticalDragUpdate: (d) => _onDragUpdate(d, maxH, travel),
                  onVerticalDragEnd: _onDragEnd,
                  onTap: _toggle,
                  child: SizedBox(
                    height: 48,
                    child: Row(
                      children: [
                        const SizedBox(width: 14),
                        Container(
                          width: 36,
                          height: 4,
                          decoration: BoxDecoration(
                            color: _staticWhiteA(0.6),
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            'Letras',
                            style: theme.textTheme.titleSmall?.copyWith(
                              color: _staticWhite,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        // Acciones de letras (karaoke/offset/buscar/
                        // compartir): SOLO con el sheet abierto, con
                        // transición suave (fade+slide). Viven en ESTE
                        // header (siempre visibles en Android, sin hover,
                        // que no existe en táctil) y apuntan a las claves
                        // internas de LyricsView, igual que los botones
                        // flotantes de desktop.
                        AnimatedSwitcher(
                          duration: const Duration(milliseconds: 220),
                          switchInCurve: Curves.easeOutCubic,
                          switchOutCurve: Curves.easeInCubic,
                          transitionBuilder: (child, anim) {
                            final inMeta =
                                child.key == const ValueKey('lyr-actions');
                            final slide = Tween<Offset>(
                              begin: Offset(inMeta ? 0.4 : -0.4, 0),
                              end: Offset.zero,
                            ).animate(anim);
                            return ClipRect(
                              child: SlideTransition(
                                position: slide,
                                child: FadeTransition(
                                  opacity: anim,
                                  child: child,
                                ),
                              ),
                            );
                          },
                          child: ValueListenableBuilder<Set<String>>(
                            valueListenable: _actionsNotifier,
                            builder: (context, available, _) => _open >= 0.5
                                ? Row(
                                    key: const ValueKey('lyr-actions'),
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      for (final action in _lyricsActions)
                                        IconButton(
                                          visualDensity: VisualDensity.compact,
                                          icon: Icon(
                                            _lyricsActionIcon(action),
                                            size: 20,
                                          ),
                                          color: _staticWhiteA(0.9),
                                          tooltip: _lyricsActionTooltip(action),
                                          onPressed: !available.contains(action)
                                              ? null
                                              : () => _runLyricsAction(action),
                                        ),
                                    ],
                                  )
                                : const SizedBox(width: 0, height: 0),
                          ),
                        ),
                        IconButton(
                          icon: Icon(
                            _open >= 0.5
                                ? Icons.keyboard_arrow_down_rounded
                                : Icons.keyboard_arrow_up_rounded,
                          ),
                          color: _staticWhiteA(0.9),
                          onPressed: _toggle,
                        ),
                        const SizedBox(width: 4),
                      ],
                    ),
                  ),
                ),
                // Letras montadas SOLO con el player expandido (ver
                // [enabled]): colapsado no hacen fetch/parse/karaoke ocultos
                // por cambio de pista. Con el sheet cerrado (solo el handle)
                // sus tickers (suavizado/karaoke) quedan MUTEADOS con
                // [TickerMode] — se reanudan al abrir el sheet.
                // MODO COMPARTIR (_shareMode): en lugar de las letras, el
                // mismo contenedor muestra el flujo de 2 pasos (selección
                // de líneas → preview + controles) del dialog inline.
                if (widget.enabled)
                  TickerMode(
                    enabled: _open >= 0.35,
                    child: Expanded(
                      // Misma validación blanco/negro que los botones del
                      // sheet: con acento claro el contenido interno pasa a
                      // negro (y viceversa) para no perder contraste.
                      child: Theme(
                        data: theme.copyWith(
                          colorScheme: theme.colorScheme.copyWith(
                            primary: _staticWhite,
                            onPrimary: _darkContent
                                ? Colors.white
                                : Colors.black,
                            onSurface: _staticWhite,
                            onSurfaceVariant: _staticWhiteA(0.7),
                            secondaryContainer: _staticWhiteA(0.12),
                            onSecondaryContainer: _staticWhite,
                          ),
                          iconTheme: theme.iconTheme.copyWith(
                            color: _staticWhite,
                          ),
                        ),
                        child: _shareMode
                            ? _buildInlineShare(theme)
                            : LyricsView(
                                embedded: true,
                                actionsNotifier: _actionsNotifier,
                              ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Progreso plano (línea redondeada) de la tarjeta compacta.
class _FlatProgress extends StatelessWidget {
  final ValueListenable<Duration> pos;
  final ValueListenable<Duration?> dur;
  final Color color;

  const _FlatProgress({
    required this.pos,
    required this.dur,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([pos, dur]),
      builder: (context, _) {
        final total = dur.value?.inMilliseconds ?? 0;
        final progress = total <= 0
            ? 0.0
            : (pos.value.inMilliseconds / total).clamp(0.0, 1.0);
        return ClipRRect(
          borderRadius: BorderRadius.circular(2),
          child: SizedBox(
            height: 4,
            width: double.infinity,
            child: Stack(
              fit: StackFit.expand,
              children: [
                ColoredBox(color: color.withValues(alpha: 0.28)),
                FractionallySizedBox(
                  alignment: Alignment.centerLeft,
                  widthFactor: progress,
                  child: ColoredBox(color: color),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
