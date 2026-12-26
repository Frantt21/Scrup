import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:drift/drift.dart' hide Column;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:miniplayer/miniplayer.dart';
import 'package:provider/provider.dart';
import 'package:window_manager/window_manager.dart';

import '../core/binaries.dart';
import '../core/track.dart';
import '../data/database.dart';
import '../l10n/generated/app_localizations.dart';
import '../services/player_service.dart';
import '../services/playlist_download_service.dart';
import '../services/search_service.dart' show YtmAlbum, YtmArtist;
import '../services/settings_store.dart';
import '../services/update_service.dart';
import 'playlist_actions.dart';
import 'views/artist_detail_view.dart';
import 'views/home_view.dart';
import 'views/library_view.dart';
import 'views/lyrics_view.dart';
import 'views/playlist_detail_view.dart';
import 'views/recap_view.dart';
import 'views/search_view.dart';
import 'views/settings_view.dart';
import 'views/user_view.dart';
import 'widgets/cover_image.dart';
import 'widgets/custom_title_bar.dart';
import 'widgets/fullscreen_player_view.dart';
import 'widgets/mobile_player_overlay.dart';
import 'widgets/player_bar.dart';
import 'widgets/playlists_sidebar.dart';
import 'widgets/queue_panel.dart';
import 'widgets/scrup_toasts.dart';
import 'widgets/update_dialog.dart';

/// Main app shell: title bar, sidebar, views and player bar.
class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int _selectedIndex = 0;
  StreamSubscription<String>? _errorSub;

  Playlist? _openPlaylist;

  /// Artista abierto desde la búsqueda (móvil): se monta DENTRO del shell
  /// (IndexedStack) como los demás screens — nav + miniplayer siguen ahí.
  YtmArtist? _openArtist;

  /// Álbum pedido externamente (fila "albums de tu librería" de home): se
  /// monta el screen del artista con este álbum embebido. Non-null abre;
  /// null (limpiado por back) cierra — el didUpdateWidget del detalle
  /// reacciona al cambio.
  YtmAlbum? _pendingAlbum;

  bool _showSettings = false;

  /// Recap de escucha (screen del shell, desplaza como settings).
  bool _showRecap = false;

  /// Perfil / cuenta del usuario (screen del shell).
  bool _showUser = false;
  int _settingsOpenCount = 0;
  final ValueNotifier<String?> _searchRequest = ValueNotifier<String?>(null);
  final ValueNotifier<int> _searchFocusRequest = ValueNotifier<int>(0);
  // Progreso de expansión (0..1) del miniplayer; mueve la NavigationBar.
  final ValueNotifier<double> _playerExpansion = ValueNotifier<double>(0);
  // Control del miniplayer (permite colapsarlo programáticamente).
  final MiniplayerController _miniController = MiniplayerController();
  // Bloquea el tap/arrastre del panel expandido mientras el sheet de letras
  // está abierto (para no cerrar el player al intentar cerrar las letras).
  final ValueNotifier<bool> _lyricsPanelLock = ValueNotifier<bool>(false);
  bool _queueOpen = false;
  bool _queueUserToggled = false;
  // Desktop panel widths (resizable via drag handles, persisted).
  double? _sidebarWidth;
  double? _queueWidth;
  bool _showLyrics = false;

  // Navigation history (browser-like back): every transition that DISPLACES
  // a screen (opening a playlist over the artist/settings, opening settings
  // over a playlist...) records a closure that restores what was closed.
  // `_navigateBack` pops one entry per press; explicit jumps (home/search
  // buttons, mobile nav) clear the stack. Hard resets never leave stale
  // entries behind.
  final List<VoidCallback> _history = [];

  /// True while a history restore is running: restores must not push new
  /// entries (otherwise back could loop A→B→A).
  bool _restoring = false;

  void _pushHistory(VoidCallback restore) {
    if (_restoring) return;
    if (_history.length >= 50) _history.removeAt(0);
    _history.add(restore);
  }

  bool _fullscreen = false;
  bool _showFsOverlay = false;
  final GlobalKey _fsLyricsKey = GlobalKey();
  final GlobalKey _fsOverlayLyricsKey = GlobalKey();

  void _onBinaryDownloadStatus() {
    final status = Binaries.downloadStatus.value;
    if (status == null || !mounted) return;
    showScrupToast(
      status.label,
      kind: ScrupToastKind.info,
      duration: const Duration(seconds: 2),
    );
  }

  @override
  void initState() {
    super.initState();
    // Global playback errors (expired URL, 403, etc.)
    _errorSub = context.read<PlayerService>().errors.listen((message) {
      if (!mounted) return;
      final l10n = AppLocalizations.of(context);
      showScrupToast(
        l10n.playbackErrorWithDetails(message),
        kind: ScrupToastKind.error,
      );
    });
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      // Sidecars (yt-dlp/ffmpeg) are downloaded on desktop; on mobile the toolchain
      // lives in the app bundle (asset copy) and is handled elsewhere.
      if (!Binaries.isDesktop) return;
      final yt = Binaries.ytdlpPath;
      final ff = Binaries.ffmpegPath;
      if (yt == null || ff == null) {
        if (!mounted) return;
        final initial =
            'Descargando binarios de audio� Esto puede tardar unos segundos.';
        showScrupToast(
          initial,
          kind: ScrupToastKind.info,
          duration: const Duration(seconds: 6),
        );

        Binaries.downloadStatus.addListener(_onBinaryDownloadStatus);

        final ok = await Binaries.ensureSidecarsPresent();
        if (mounted) {
          Binaries.downloadStatus.removeListener(_onBinaryDownloadStatus);
          Binaries.downloadStatus.value = null;
        }

        if (!mounted) return;
        if (!ok) {
          final ytAfter = Binaries.ytdlpPath;
          final ffAfter = Binaries.ffmpegPath;
          if (ytAfter == null || ffAfter == null) {
            showScrupToast(
              'Faltan binarios de audio: ${[if (ytAfter == null) 'yt-dlp', if (ffAfter == null) 'ffmpeg'].join(', ')}. Ejecuta la descarga o instala curl/PowerShell.',
              kind: ScrupToastKind.error,
              duration: const Duration(seconds: 8),
            );
          }
        }
      }
    });
    unawaited(_loadQueuePref());
    unawaited(_loadPanelWidths());
    // Comprobación de actualizaciones al iniciar: silenciosa y con un pequeño
    // retraso para no competir con el arranque (binarios/tema). Solo avisa si
    // hay versión nueva; como no se persiste "omitir", reaparece en cada
    // arranque.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      Future<void>.delayed(const Duration(seconds: 4), () {
        if (mounted) unawaited(_checkForUpdates());
      });
    });
    HardwareKeyboard.instance.addHandler(_handleKey);
  }

  // Global keyboard shortcuts. Returns true when consumed.
  bool _handleKey(KeyEvent event) {
    if (event is! KeyDownEvent) return false;

    final focus = FocusManager.instance.primaryFocus;
    if (focus != null) {
      final ctx = focus.context;
      if (ctx != null &&
          (ctx.findAncestorWidgetOfExactType<EditableText>() != null)) {
        return false;
      }
    }

    final key = event.logicalKey;
    final player = context.read<PlayerService>();

    if (key == LogicalKeyboardKey.f11) {
      _setFullscreen(!_fullscreen);
      return true;
    }
    if (key == LogicalKeyboardKey.escape) {
      if (_fullscreen) {
        _setFullscreen(false);
        return true;
      }
      if (_showSettings) {
        _closeSettings();
        return true;
      }
      if (_showRecap) {
        setState(() => _showRecap = false);
        return true;
      }
      if (_showUser) {
        setState(() => _showUser = false);
        return true;
      }
      if (_showLyrics) {
        _closeLyrics();
        return true;
      }
      if (_queueOpen) {
        setState(() => _queueOpen = false);
        return true;
      }
      if (_openPlaylist != null) {
        _selectPlaylist(null);
        return true;
      }
      if (_openArtist != null) {
        setState(() => _openArtist = null);
        return true;
      }
    }

    // -- Playback -------------------------------------------------
    if (key == LogicalKeyboardKey.space) {
      player.togglePlayPause();
      return true;
    }
    if (key == LogicalKeyboardKey.keyN) {
      player.next();
      return true;
    }
    if (key == LogicalKeyboardKey.keyP) {
      player.previous();
      return true;
    }
    if (key == LogicalKeyboardKey.arrowRight) {
      final pos = player.positionValue;
      final dur = player.durationValue;
      final target = pos + const Duration(seconds: 10);
      player.seek(dur != null && target > dur ? dur : target);
      return true;
    }
    if (key == LogicalKeyboardKey.arrowLeft) {
      final pos = player.positionValue;
      final target = pos - const Duration(seconds: 10);
      player.seek(target.isNegative ? Duration.zero : target);
      return true;
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      player.setVolume((player.volume.value + 0.05).clamp(0.0, 1.0));
      return true;
    }
    if (key == LogicalKeyboardKey.arrowDown) {
      player.setVolume((player.volume.value - 0.05).clamp(0.0, 1.0));
      return true;
    }
    if (key == LogicalKeyboardKey.keyM) {
      player.toggleMute();
      return true;
    }

    // -- Navigation ------------------------------------------------
    if (key == LogicalKeyboardKey.keyL) {
      setState(() => _showLyrics = !_showLyrics);
      return true;
    }
    if (key == LogicalKeyboardKey.keyQ) {
      setState(() => _queueOpen = !_queueOpen);
      return true;
    }
    if (key == LogicalKeyboardKey.comma) {
      if (_showSettings) {
        _closeSettings();
      } else {
        _openSettings();
      }
      return true;
    }

    // -- Modes -----------------------------------------------------
    if (key == LogicalKeyboardKey.keyS) {
      player.toggleShuffle();
      return true;
    }
    if (key == LogicalKeyboardKey.keyR) {
      player.toggleRepeat();
      return true;
    }
    if (key == LogicalKeyboardKey.keyD) {
      player.toggleRadio();
      return true;
    }

    // -- Favorites -------------------------------------------------
    if (key == LogicalKeyboardKey.keyF) {
      _toggleFavorite();
      return true;
    }

    return false;
  }

  Future<void> _toggleFavorite() async {
    final player = context.read<PlayerService>();
    final track = player.currentTrackValue;
    if (track == null) return;
    final db = context.read<AppDatabase>();
    final downloads = context.read<PlaylistDownloadService>();
    final id = await db.ensureFavoritesPlaylist();
    final query = db.select(db.playlistTracks)
      ..where((pt) => pt.playlistId.equals(id) & pt.trackId.equals(track.id));
    final rows = await query.get();
    if (rows.isNotEmpty) {
      await db.removeFromPlaylist(id, track.id);
    } else {
      await db.addToPlaylist(id, track);
      keepPlaylistOffline(db, downloads, id, track);
    }
  }

  /// Side mouse buttons: button 4 (back) = previous track, button 5 (forward) = next track.
  void _handlePointerDown(PointerDownEvent event) {
    final player = context.read<PlayerService>();
    // event.buttons es un bitmask: bit 3 = button 4, bit 4 = button 5.
    if (event.buttons & 0x10 != 0) {
      // Button 5 (forward): siguiente canci�n.
      player.next();
    } else if (event.buttons & 0x08 != 0) {
      // Button 4 (back): canci�n anterior.
      player.previous();
    }
  }

  /// Enter/exit fullscreen: hides the title bar, mounts the dedicated player, and asks the WM for native mode. The animated exit is handled by the overlay (reverse ? onExited ? dismount).
  Future<void> _setFullscreen(bool on) async {
    if (_fullscreen == on) return;
    setState(() {
      _fullscreen = on;
      if (on) _showFsOverlay = true;
    });
    try {
      await windowManager.setFullScreen(on);
    } catch (_) {
      // Sin WM cooperativo el overlay sigue siendo usable.
    }
  }

  /// Restaura el panel de la cola al estado en que qued� la �ltima sesi�n
  /// (best-effort: si falla, arranca cerrado).
  /// Restores the persisted sidebar/queue widths (best-effort: defaults on
  /// failure). Values are clamped to the same limits as the drag handles.
  Future<void> _loadPanelWidths() async {
    if (Binaries.isMobile) return;
    try {
      final settings = context.read<SettingsStore>();
      final sw = await settings.loadSidebarWidth();
      final qw = await settings.loadQueueWidth();
      if (!mounted) return;
      setState(() {
        _sidebarWidth = sw?.clamp(kSidebarMinWidth, kSidebarMaxWidth);
        _queueWidth = qw?.clamp(kQueueMinWidth, kQueueMaxWidth);
      });
    } catch (_) {
      // Preferences must never block startup.
    }
  }

  /// Settings → "Reset panel sizes": clears the persisted widths and
  /// restores the defaults live (null = the widgets fall back to their
  /// default constants).
  Future<void> _resetPanelSizes() async {
    if (Binaries.isMobile) return;
    try {
      final settings = context.read<SettingsStore>();
      await settings.saveSidebarWidth(kSidebarWidth);
      await settings.saveQueueWidth(kQueuePanelWidth);
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _sidebarWidth = null;
      _queueWidth = null;
    });
  }

  Future<void> _loadQueuePref() async {
    try {
      final saved = await context.read<SettingsStore>().loadQueueOpen();
      if (!mounted || saved == null || _queueUserToggled) return;
      // M�vil: la cola ya no es un panel persistente (se abre/cierra como
      // bottom sheet), as� que siempre arranca cerrada.
      setState(() => _queueOpen = Binaries.isMobile ? false : saved);
    } catch (_) {
      // La preferencia nunca debe impedir el arranque.
    }
  }

  /// Comprueba si hay una versión nueva en GitHub y, si la hay, muestra el
  /// diálogo de actualización. [manual] (desde Ajustes) avisa cuando ya estás
  /// en la última versión o si la comprobación falla.
  bool _updateCheckRunning = false;
  Future<void> _checkForUpdates({bool manual = false}) async {
    if (_updateCheckRunning) return;
    _updateCheckRunning = true;
    try {
      final info = await context.read<UpdateService>().checkForUpdate();
      if (!mounted) return;
      if (info == null) {
        if (manual) {
          showScrupToast(
            AppLocalizations.of(context).updateUpToDate,
            kind: ScrupToastKind.success,
          );
        }
        return;
      }
      await showUpdateDialog(context, info);
    } catch (_) {
      if (manual && mounted) {
        showScrupToast(
          AppLocalizations.of(context).updateError,
          kind: ScrupToastKind.error,
        );
      }
    } finally {
      _updateCheckRunning = false;
    }
  }

  @override
  void dispose() {
    _errorSub?.cancel();
    HardwareKeyboard.instance.removeHandler(_handleKey);
    Binaries.downloadStatus.removeListener(_onBinaryDownloadStatus);
    _searchRequest.dispose();
    _searchFocusRequest.dispose();
    _playerExpansion.dispose();
    _miniController.dispose();
    _lyricsPanelLock.dispose();
    super.dispose();
  }

  void _submitSearch(String query) {
    _searchRequest.value = query;
    setState(() => _selectedIndex = 1);
  }

  /// Navega a la vista Buscar sin consulta previa (desde el bot�n del header
  /// de Inicio).
  void _openSearch() {
    setState(() => _selectedIndex = 1);
    _searchFocusRequest.value++;
  }

  void _backToHome() {
    setState(() => _selectedIndex = 0);
  }

  void _openLyrics() {
    if (!_showLyrics) _pushHistory(_closeLyrics);
    setState(() => _showLyrics = true);
  }

  void _closeLyrics() {
    setState(() => _showLyrics = false);
  }

  void _selectPlaylist(Playlist? playlist) {
    // Opening a playlist DISPLACES whatever was visible: snapshot the FULL
    // previous navigation state so history back restores it atomically. (A
    // lazy closure reading _openPlaylist would capture null by call time.)
    final displaced =
        playlist != null &&
        (playlist.id != _openPlaylist?.id ||
            _showSettings ||
            _showLyrics ||
            _showRecap ||
            _showUser ||
            _openArtist != null);
    if (displaced) {
      final prevPlaylist = _openPlaylist;
      final prevArtist = _openArtist;
      final prevAlbum = _artistAlbumOpenFlag;
      final prevLyrics = _showLyrics;
      final prevSettings = _showSettings;
      final prevRecap = _showRecap;
      final prevUser = _showUser;
      _pushHistory(
        () => setState(() {
          _openPlaylist = prevPlaylist;
          _openArtist = prevArtist;
          _artistAlbumOpenFlag = prevAlbum;
          _showLyrics = prevLyrics;
          _showSettings = prevSettings;
          _showRecap = prevRecap;
          _showUser = prevUser;
        }),
      );
    }
    setState(() {
      _openPlaylist = playlist;
      _showSettings = false;
      _showLyrics = false;
      _showRecap = false;
      _showUser = false;
      _openArtist = null;
      _artistAlbumOpenFlag = false;
    });
  }

  /// Abre el detalle de artista (AMBAS plataformas): screen dentro del shell.
  /// La visita queda registrada (home: fila "Artistas visitados").
  void _openArtistDetail(YtmArtist artist) {
    // Displaces playlist / settings: snapshot the full previous state.
    final displaced =
        artist.browseId != _openArtist?.browseId ||
        _openPlaylist != null ||
        _showSettings ||
        _showLyrics ||
        _showRecap ||
        _showUser;
    if (displaced) {
      final prevPlaylist = _openPlaylist;
      final prevArtist = _openArtist;
      final prevAlbum = _artistAlbumOpenFlag;
      final prevLyrics = _showLyrics;
      final prevSettings = _showSettings;
      final prevRecap = _showRecap;
      final prevUser = _showUser;
      _pushHistory(
        () => setState(() {
          _openPlaylist = prevPlaylist;
          _openArtist = prevArtist;
          _artistAlbumOpenFlag = prevAlbum;
          _showLyrics = prevLyrics;
          _showSettings = prevSettings;
          _showRecap = prevRecap;
          _showUser = prevUser;
        }),
      );
    }
    _artistAlbumOpenFlag = false;
    // El canal pasa a ser el screen VISIBLE: cierra lo que desplaza (letras,
    // playlist, ajustes). El snapshot de arriba ya los conserva para el back.
    setState(() {
      _openArtist = artist;
      _openPlaylist = null;
      _showLyrics = false;
      _showSettings = false;
      _showRecap = false;
      _showUser = false;
    });
    unawaited(
      context.read<AppDatabase>().recordArtistVisit(
        id: artist.browseId,
        name: artist.name,
        thumbnailUrl: artist.thumbnailUrl,
      ),
    );
  }

  /// True mientras el detalle de artista tiene un álbum/single abierto:
  /// el back de Android debe volver al CANAL, no a la búsqueda.
  bool _artistAlbumOpenFlag = false;

  /// Abre un álbum desde la fila "albums de tu librería" de home: monta
  /// el screen del artista con el álbum embebido (mismo estilo que abrirlo
  /// desde el canal). Registra la visita del artista en background para la
  /// fila de "artistas visitados" (best-effort, sin esperar).
  void _openExternalAlbum(YtmAlbum album) {
    // Mismo criterio de desplazamiento que los demás openers: snapshot del
    // estado previo COMPLETO (letras/playlist/ajustes) para que el back lo
    // restaure atómicamente, y cierre de lo desplazado.
    final prevPlaylist = _openPlaylist;
    final prevArtist = _openArtist;
    final prevAlbum = _artistAlbumOpenFlag;
    final prevLyrics = _showLyrics;
    final prevSettings = _showSettings;
    final prevRecap = _showRecap;
    final prevUser = _showUser;
    _pushHistory(
      () => setState(() {
        _pendingAlbum = null;
        _openPlaylist = prevPlaylist;
        _openArtist = prevArtist;
        _artistAlbumOpenFlag = prevAlbum;
        _showLyrics = prevLyrics;
        _showSettings = prevSettings;
        _showRecap = prevRecap;
        _showUser = prevUser;
      }),
    );
    _artistAlbumOpenFlag = false;
    setState(() {
      _pendingAlbum = album;
      _showLyrics = false;
      _showSettings = false;
      _showRecap = false;
      _showUser = false;
      _openPlaylist = null;
    });
    // NOTA: la visita del artista NO se registra aquí (no conocemos su
    // canal); el detalle del canal la registra si el usuario navega a él.
  }

  /// Cierra el screen de artista/álbum desde su propio botón atrás interno.
  /// Si se abrió por un álbum externo (biblioteca/home) hay una entrada de
  /// historial que deshacer → se navega atrás con la lógica normal; para un
  /// canal real, simplemente se limpia el artista.
  void _closeArtistScreen() {
    if (_pendingAlbum != null && _history.isNotEmpty) {
      _navigateBack();
      return;
    }
    setState(() {
      _openArtist = null;
      _artistAlbumOpenFlag = false;
      _pendingAlbum = null;
    });
  }

  /// YtmArtist mínimo para montar el screen cuando SOLO hay álbum pendiente
  /// (apertura desde home): el detalle del canal no se carga (el álbum es
  /// self-contained) — el nombre se usa solo como fallback.
  YtmArtist get _pendingAlbumArtist =>
      _openArtist ??
      YtmArtist(
        browseId: 'album-${_pendingAlbum?.playlistId ?? ''}',
        name: _pendingAlbum?.title ?? '',
      );

  void _openSettings() {
    if (_showSettings) {
      setState(() => _settingsOpenCount++);
      return;
    }
    // Settings displaces playlist / artist / lyrics: snapshot the full
    // previous state (restore reopens what was closed AND closes settings).
    final prevPlaylist = _openPlaylist;
    final prevArtist = _openArtist;
    final prevAlbum = _artistAlbumOpenFlag;
    final prevLyrics = _showLyrics;
    final prevUser = _showUser;
    _pushHistory(
      () => setState(() {
        _showSettings = false;
        _openPlaylist = prevPlaylist;
        _openArtist = prevArtist;
        _artistAlbumOpenFlag = prevAlbum;
        _showLyrics = prevLyrics;
        _showUser = prevUser;
      }),
    );
    setState(() {
      _showSettings = true;
      _openPlaylist = null;
      _showLyrics = false;
      _openArtist = null;
      _artistAlbumOpenFlag = false;
      _showUser = false;
      _settingsOpenCount++;
    });
  }

  void _closeSettings() {
    setState(() => _showSettings = false);
  }

  /// Abre el recap de escucha (mismo patrón de desplazamiento que settings:
  /// snapshot completo del estado previo para el back atómico).
  void _openRecap() {
    if (_showRecap) return;
    final prevPlaylist = _openPlaylist;
    final prevArtist = _openArtist;
    final prevAlbum = _artistAlbumOpenFlag;
    final prevLyrics = _showLyrics;
    final prevSettings = _showSettings;
    final prevUser = _showUser;
    _pushHistory(
      () => setState(() {
        _showRecap = false;
        _openPlaylist = prevPlaylist;
        _openArtist = prevArtist;
        _artistAlbumOpenFlag = prevAlbum;
        _showLyrics = prevLyrics;
        _showSettings = prevSettings;
        _showUser = prevUser;
      }),
    );
    setState(() {
      _showRecap = true;
      _openPlaylist = null;
      _showLyrics = false;
      _showSettings = false;
      _openArtist = null;
      _artistAlbumOpenFlag = false;
      _showUser = false;
    });
  }

  /// Abre el perfil / cuenta del usuario con el mismo patrón de historial.
  void _openUser() {
    if (_showUser) return;
    final prevPlaylist = _openPlaylist;
    final prevArtist = _openArtist;
    final prevAlbum = _artistAlbumOpenFlag;
    final prevLyrics = _showLyrics;
    final prevSettings = _showSettings;
    final prevRecap = _showRecap;
    final prevPendingAlbum = _pendingAlbum;
    _pushHistory(
      () => setState(() {
        _showUser = false;
        _openPlaylist = prevPlaylist;
        _openArtist = prevArtist;
        _artistAlbumOpenFlag = prevAlbum;
        _showLyrics = prevLyrics;
        _showSettings = prevSettings;
        _showRecap = prevRecap;
        _pendingAlbum = prevPendingAlbum;
      }),
    );
    setState(() {
      _showUser = true;
      _openPlaylist = null;
      _showLyrics = false;
      _showSettings = false;
      _showRecap = false;
      _openArtist = null;
      _artistAlbumOpenFlag = false;
      _pendingAlbum = null;
    });
  }

  void _closeUser() {
    setState(() => _showUser = false);
  }

  void _onPlaylistUpdated(Playlist playlist) {
    if (_openPlaylist?.id != playlist.id) return;
    setState(() => _openPlaylist = playlist);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final openPlaylist = _openPlaylist;
    // "Zona" con botones home/back/search en la titlebar: playlist,
    // ajustes, canal del artista, recap y BÚSQUEDA (ahí home/back navegan,
    // sin botón de búsqueda: ya estás en ese screen).
    final inZone =
        _showSettings ||
        _showUser ||
        openPlaylist != null ||
        _openArtist != null ||
        _pendingAlbum != null ||
        _showRecap ||
        _selectedIndex == 1;
    final barTitle = _showSettings
        ? l10n.settings
        : (_showUser
              ? l10n.profile
              : (_showRecap
                    ? l10n.recapTitle
                    : (openPlaylist?.name ??
                          (_openArtist?.name ??
                              _pendingAlbum?.title ??
                              (_selectedIndex == 1
                                  ? l10n.searchTitle
                                  : 'Scrup')))));
    final List<Widget> barActions = [
      if (inZone) ...[
        IconButton(
          icon: const Icon(Icons.home_rounded),
          visualDensity: VisualDensity.compact,
          constraints: const BoxConstraints.tightFor(width: 40, height: 40),
          padding: EdgeInsets.zero,
          tooltip: l10n.backToHome,
          onPressed: () => setState(() {
            _history.clear();
            _showSettings = false;
            _openPlaylist = null;
            _showLyrics = false;
            _openArtist = null;
            _pendingAlbum = null;
            _artistAlbumOpenFlag = false;
            _showRecap = false;
            _showUser = false;
            _selectedIndex = 0;
          }),
        ),
        // BOTÓN ATRÁS (desktop): DESPUÉS de home. Retrocede UNA pantalla
        // con la misma lógica que el back de Android (álbum → canal del
        // artista; playlist abierta desde el canal → vuelve al canal), NO
        // salta a home (para eso está el botón de arriba).
        IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          visualDensity: VisualDensity.compact,
          constraints: const BoxConstraints.tightFor(width: 40, height: 40),
          padding: EdgeInsets.zero,
          tooltip: l10n.back,
          onPressed: _navigateBack,
        ),
        // Botón de búsqueda: solo cuando NO estás ya en search.
        if (_selectedIndex != 1)
          IconButton(
            icon: const Icon(Icons.search_rounded),
            visualDensity: VisualDensity.compact,
            constraints: const BoxConstraints.tightFor(width: 40, height: 40),
            padding: EdgeInsets.zero,
            tooltip: l10n.searchTitle,
            onPressed: () => setState(() {
              _history.clear();
              _showSettings = false;
              _openPlaylist = null;
              _showLyrics = false;
              _openArtist = null;
              _pendingAlbum = null;
              _artistAlbumOpenFlag = false;
              _showRecap = false;
              _showUser = false;
              _selectedIndex = 1;
            }),
          ),
      ],
    ];
    final Widget barTrailing = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          icon: Icon(
            Icons.person_rounded,
            color: _showUser ? Theme.of(context).colorScheme.primary : null,
          ),
          visualDensity: VisualDensity.compact,
          constraints: const BoxConstraints.tightFor(width: 40, height: 40),
          padding: EdgeInsets.zero,
          tooltip: l10n.profile,
          onPressed: _showUser ? _closeUser : _openUser,
        ),
        IconButton(
          icon: Icon(
            Icons.settings_rounded,
            color: _showSettings ? Theme.of(context).colorScheme.primary : null,
          ),
          visualDensity: VisualDensity.compact,
          constraints: const BoxConstraints.tightFor(width: 40, height: 40),
          padding: EdgeInsets.zero,
          tooltip: l10n.settings,
          onPressed: _showSettings ? _closeSettings : _openSettings,
        ),
      ],
    );

    final bool mobile = Binaries.isMobile;
    // Altura de la NavigationBar inferior + inset del sistema (edge-to-edge):
    // con gestos el inset es pequeño, con 3 botones es más alto. La barra
    // crece con el inset para que sus iconos queden SIEMPRE por encima de los
    // controles de navegación del sistema (nunca debajo de ellos).
    // Altura REAL de la fila flotante (píldora de 56 + márgenes + inset):
    // anclaje del mini-player para quedar pegado justo encima del nav.
    final double navRowH = mobileNavBarHeight(context);

    // `PrimaryScrollController.none` rompe la herencia del controller primario
    // que `ModalRoute` inyecta para TODA la ruta: sin esto, todas las listas
    // verticales del shell (home, biblioteca, playlist/álbum/artista, ajustes,
    // recap, letras) comparten el MISMO ScrollController con varias posiciones
    // y el `Scrollbar` descarta las métricas (necesita una sola posición) →
    // no dibujaba el thumb en Android. Con el scope anulado, cada ScrollView
    // usa su propio controller interno y el scrollbar vuelve a pintarse.
    return PrimaryScrollController.none(
      child: Listener(
        onPointerDown: _handlePointerDown,
        // Sin SafeArea global (edge-to-edge): cada vista m�vil maneja su propio
        // inset superior, y la playlist detail dibuja el artwork DEBAJO de la
        // barra de estado (igual que forawn_mobile). La NavigationBar lleva su
        // propio SafeArea inferior para no pisar la barra de gestos de Android.
        child: PopScope(
          // El árbol vive en un solo Scaffold (sin Navigator para las screens):
          // el botón ATRÁS de Android retrocede screens apilados (letras →
          // playlist → artista → ajustes → tabs) y SOLO en el inicio (sin nada
          // abierto) sale del app. Con un sheet/dialog abierto el back los
          // cierra primero (viven en rutas del Navigator por encima del shell).
          canPop: false,
          onPopInvokedWithResult: (didPop, _) {
            if (didPop) return;
            _handleBackNavigation();
          },
          // Stack raíz a nivel de ruta: el nav y el panel del mini-player cuelgan
          // de aquí (pantalla completa de la ruta), NO del área interna del
          // Scaffold, para que su anclaje al borde inferior no dependa del layout
          // del body. El Scaffold queda debajo con el contenido.
          child: Stack(
            children: [
              Scaffold(
                // El teclado queda POR ENCIMA del app: no empuja nav bar ni mini-player
                // (combina con adjustPan del manifest para centrar el campo en foco).
                resizeToAvoidBottomInset: false,
                body: Column(
                  children: [
                    if (!_fullscreen && !mobile)
                      CustomTitleBar(
                        title: barTitle,
                        actions: barActions,
                        trailing: barTrailing,
                      ),
                    Expanded(
                      child: mobile
                          // -- M�vil: sin title bar ni sidebars; todo el espacio --
                          ? _buildMobileContent()
                          // -- Desktop: sidebar + contenido + cola --------------
                          : Row(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                PlaylistsSidebar(
                                  openPlaylistId: openPlaylist?.id,
                                  onSelectPlaylist: _selectPlaylist,
                                  onOpenAlbum: _openExternalAlbum,
                                  width: _sidebarWidth,
                                  onWidthDrag: (w) =>
                                      setState(() => _sidebarWidth = w),
                                  onWidthDragEnd: () => unawaited(
                                    context
                                        .read<SettingsStore>()
                                        .saveSidebarWidth(
                                          _sidebarWidth ?? kSidebarWidth,
                                        ),
                                  ),
                                ),
                                Expanded(child: _buildMainStack(barTitle)),
                                QueuePanel(
                                  open: _queueOpen,
                                  width: _queueWidth,
                                  onWidthDrag: (w) =>
                                      setState(() => _queueWidth = w),
                                  onWidthDragEnd: () => unawaited(
                                    context
                                        .read<SettingsStore>()
                                        .saveQueueWidth(
                                          _queueWidth ?? kQueuePanelWidth,
                                        ),
                                  ),
                                  onOpenArtist: _openArtistDetail,
                                  onOpenLyrics: _openLyrics,
                                ),
                              ],
                            ),
                    ),
                  ],
                ),
              ),
              // ── Nav FLOTANTE ── Fijo abajo, siempre visible: va ANTES del
              // panel del mini-player para que, al expandirse el player, el panel
              // lo cubra (no hace falta deslizarlo fuera de pantalla).
              if (mobile && !_fullscreen)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  // Altura EXPLÍCITA: con solo `bottom`, el hijo recibe altura
                  // ilimitada y el hueco del círculo (SizedBox sin alto) se
                  // estiraba a Infinity → offset NaN y el nav dejaba de pintarse.
                  child: SizedBox(height: navRowH, child: _buildMobileNavBar()),
                ),
              if (mobile && !_fullscreen)
                ValueListenableBuilder<double>(
                  valueListenable: _playerExpansion,
                  builder: (context, p, _) {
                    // Nunca confiar en un porcentaje no finito: un NaN dejaba el
                    // panel (y el nav) sin geometría y desaparecían los dos.
                    final double pp = p.isFinite ? p.clamp(0.0, 1.0) : 0.0;
                    return Positioned(
                      // El borde inferior baja con la expansión (navRowH -> 0) para
                      // que el player use toda la pantalla, cubriendo la barra.
                      left: 0,
                      right: 0,
                      bottom: navRowH * (1 - pp),
                      child: Miniplayer(
                        // MIN = 0: colapsado, el panel desaparece y la píldora del
                        // mini-player vive en la fila del nav. Al tocar la píldora
                        // se abre la tarjeta ([kMiniPlayerCardHeight]).
                        minHeight: 0,
                        maxHeight: MediaQuery.sizeOf(context).height,
                        // El fondo lo pinta la tarjeta redondeada del overlay.
                        panelColor: Colors.transparent,
                        // Tarjeta flotante, no modal: sin velo sobre la app.
                        backgroundColor: Colors.transparent,
                        elevation: 8,
                        curve: Curves.easeOutCubic,
                        duration: const Duration(milliseconds: 320),
                        controller: _miniController,
                        lockPanel: _lyricsPanelLock,
                        builder: (height, percentage) {
                          // Comparte el progreso con la NavigationBar (post-frame
                          // para no disparar rebuilds durante el build).
                          WidgetsBinding.instance.addPostFrameCallback((_) {
                            _playerExpansion.value = percentage;
                          });
                          return MobilePlayerOverlay(
                            height: height,
                            percentage: percentage,
                            onOpenQueue: _openQueueMobile,
                            onClose: () => _miniController.animateToHeight(
                              state: PanelState.MIN,
                            ),
                            // Título del miniplayer → abre el player completo
                            // (mismo gesto que arrastrar el panel hacia arriba).
                            onExpand: () => _miniController.animateToHeight(
                              state: PanelState.MAX,
                            ),
                            // Al abrir/cerrar el sheet de letras se bloquea/
                            // desbloquea el panel para que el player no se cierre
                            // por arrastre. La card de letras del now playing abre
                            // el sheet (dentro del overlay); el contenedor completo
                            // sigue disponible por su camino propio.
                            onLyricsOpenChanged: (open) =>
                                _lyricsPanelLock.value = open,
                            // Card de artista del now playing → detalle del canal
                            // (montado dentro del shell, nav+miniplayer visibles).
                            // El player se COLAPSA primero: el screen vive en el
                            // IndexedStack del shell, por debajo del overlay — sin
                            // colapsar el artista quedaría tapado por el player.
                            onOpenArtist: (artist) {
                              _miniController.animateToHeight(
                                state: PanelState.MIN,
                              );
                              _openArtistDetail(artist);
                            },
                          );
                        },
                      ),
                    );
                  },
                ),
              if (_showFsOverlay)
                Positioned.fill(
                  // El fullscreen player usa su propio layout: mantiene SafeArea
                  // completo para no quedar bajo barras (no es edge-to-edge).
                  child: SafeArea(
                    child: FullscreenPlayerView(
                      active: _fullscreen,
                      lyricsPanel:
                          ValueListenableBuilder<FullscreenBackdropStyle>(
                            valueListenable: context
                                .read<SettingsStore>()
                                .fullscreenBackdropStyle,
                            builder: (context, style, _) => TickerMode(
                              enabled: true,
                              // Embebido: sin margen/sombra/fondo — las letras
                              // flotan sobre el fondo fullscreen. En espectro el
                              // fondo es negro puro y las letras van en blanco.
                              child: LyricsView(
                                key: _fsOverlayLyricsKey,
                                embedded: true,
                                forceWhiteLyrics:
                                    style == FullscreenBackdropStyle.spectrum ||
                                    style == FullscreenBackdropStyle.nowPlaying,
                              ),
                            ),
                          ),
                      onRequestClose: () => unawaited(_setFullscreen(false)),
                      onExited: () => setState(() => _showFsOverlay = false),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  // Contenido principal compartido: pila de vistas (+ player flotante desktop).
  Widget _buildMainStack(String barTitle) {
    final openPlaylist = _openPlaylist;
    final openArtist = _openArtist;
    return Stack(
      children: [
        _LazyIndexedStack(
          // Slots: 0 home, 1 búsqueda, 2 playlist, 3 ajustes, 4 letras,
          // 5 ARTISTA, 6 RECAP, 7 USUARIO. El canal del artista se monta
          // DENTRO del shell en ambas plataformas.
          index: _showLyrics
              ? 4
              : (openPlaylist != null
                    ? 2
                    : (_showSettings
                          ? 3
                          : (_showRecap
                                ? 6
                                : (_showUser
                                      ? 7
                                      : ((openArtist != null ||
                                                _pendingAlbum != null)
                                            ? 5
                                            : _selectedIndex))))),

          children: [
            HomeView(
              // Cards de "Recientes" del mismo ancho que las de la biblioteca
              // (sidebar), que es redimensionable.
              libraryCardWidth: libraryGridCardWidth(
                _sidebarWidth ?? kSidebarWidth,
              ),
              onSearch: _submitSearch,
              onOpenSearch: _openSearch,
              onOpenPlaylist: _selectPlaylist,
              onOpenArtist: _openArtistDetail,
              onOpenAlbum: _openExternalAlbum,
              onOpenRecap: _openRecap,
            ),
            SearchView(
              searchRequest: _searchRequest,
              focusRequest: _searchFocusRequest,
              onBack: _backToHome,
              // En desktop TAMBIÉN va por el shell: sin esto el toque en un
              // artista hacía Navigator.push a pantalla completa (fuera del
              // contenedor central, sin nav/miniplayer).
              onOpenArtist: _openArtistDetail,
            ),
            if (openPlaylist != null)
              PlaylistDetailView(
                key: ValueKey(openPlaylist.id),
                playlist: openPlaylist,
                onBack: () => _selectPlaylist(null),
                onUpdated: _onPlaylistUpdated,
              )
            else
              const SizedBox.shrink(),
            SettingsView(
              key: ValueKey(_settingsOpenCount),
              onResetPanelSizes: _resetPanelSizes,
              onCheckUpdates: () => _checkForUpdates(manual: true),
            ),
            _showFsOverlay
                ? const SizedBox.shrink()
                : TickerMode(
                    enabled: _showLyrics,
                    child: LyricsView(key: _fsLyricsKey),
                  ),
            if (openArtist != null || _pendingAlbum != null)
              ArtistDetailView(
                key: ValueKey(
                  'desktop-${(openArtist ?? _pendingAlbumArtist).browseId}',
                ),
                artist: openArtist ?? _pendingAlbumArtist,
                albumOpen: _artistAlbumOpenFlag,
                pendingAlbum: _pendingAlbum,
                onBack: _closeArtistScreen,
                onAlbumOpenChanged: (open) =>
                    setState(() => _artistAlbumOpenFlag = open),
              )
            else
              const SizedBox.shrink(),
            RecapView(onBack: () => setState(() => _showRecap = false)),
            if (_showUser)
              UserView(onOpenPlaylist: _selectPlaylist)
            else
              const SizedBox.shrink(),
          ],
        ),
        Align(
          alignment: Alignment.bottomCenter,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
            child: PlayerBar(
              queueOpen: _queueOpen,
              lyricsOpen: _showLyrics,
              onToggleLyrics: () =>
                  _showLyrics ? _closeLyrics() : _openLyrics(),
              onToggleQueue: () => _setQueueOpen(!_queueOpen),
              // Nombre del artista en la barra inferior → detalle del canal.
              onOpenArtist: _openArtistDetail,
            ),
          ),
        ),
      ],
    );
  }

  // Contenido m�vil: la pila de vistas sin player flotante (el mini-player
  // vive abajo) y la cola como overlay a pantalla completa.
  Widget _buildMobileContent() {
    final openPlaylist = _openPlaylist;
    final openArtist = _openArtist;
    final content = Stack(
      children: [
        _LazyIndexedStack(
          // Orden de slots: 0 home, 1 búsqueda, 2 librería, 3 playlist,
          // 4 ajustes, 5 letras, 6 ARTISTA, 7 recap, 8 usuario.
          index: _showUser
              ? 8
              : _showRecap
              ? 7
              : _showLyrics
              ? 5
              : (openPlaylist != null
                    ? 3
                    : (_showSettings
                          ? 4
                          : ((openArtist != null || _pendingAlbum != null)
                                ? 6
                                : _selectedIndex))),
          children: [
            // Home sin SafeArea superior (edge-to-edge): el degradado de
            // acento del inicio se extiende detr�s de la barra de estado.
            // El propio HomeView aplica el inset superior a su contenido.
            HomeView(
              onSearch: _submitSearch,
              onOpenSearch: _openSearch,
              onOpenPlaylist: _selectPlaylist,
              onOpenArtist: _openArtistDetail,
              onOpenAlbum: _openExternalAlbum,
              onOpenRecap: _openRecap,
            ),
            // bottom: FALSE: el inset inferior del sistema ya lo absorbe la
            // NavigationBar del shell (64+inset). Con el SafeArea completo
            // el inset se aplicaba DOS veces y dejaba una banda vacía oscura
            // entre el contenido y el miniplayer ("contenedor negro" en
            // búsqueda/librería/ajustes; home y playlist no lo llevan).
            SafeArea(
              top: true,
              bottom: false,
              child: SearchView(
                searchRequest: _searchRequest,
                focusRequest: _searchFocusRequest,
                onBack: _backToHome,
                onOpenArtist: _openArtistDetail,
              ),
            ),
            SafeArea(
              top: true,
              bottom: false,
              child: LibraryView(
                onSelectPlaylist: _selectPlaylist,
                onOpenAlbum: _openExternalAlbum,
              ),
            ),
            // Sin SafeArea superior: el artwork del detail va detr�s de la
            // barra de estado (edge-to-edge), como en forawn_mobile.
            if (openPlaylist != null)
              PlaylistDetailView(
                key: ValueKey(openPlaylist.id),
                playlist: openPlaylist,
                onBack: () => _selectPlaylist(null),
                onUpdated: _onPlaylistUpdated,
              )
            else
              const SizedBox.shrink(),
            SettingsView(
              key: ValueKey(_settingsOpenCount),
              onResetPanelSizes: _resetPanelSizes,
              onCheckUpdates: () => _checkForUpdates(manual: true),
            ),
            // La página de letras del IndexedStack SOLO se monta cuando se
            // muestra: en móvil, colapsado/reposo, este LyricsView vivía
            // SIEMPRE montado (invisible) y en CADA cambio de pista hacía su
            // propio fetch + parse + build (duplicando al del player) → pico
            // de build ~+400ms tras playAt (SCPR[JANK]). El TickerMode no
            // bastaba: mutea tickers, no las suscripciones ni los builds.
            // (En desktop se conserva montado para no refetchear al alternar
            // el panel de letras.)
            _showFsOverlay || (Binaries.isMobile && !_showLyrics)
                ? const SizedBox.shrink()
                : SafeArea(
                    top: true,
                    child: TickerMode(
                      enabled: _showLyrics,
                      child: LyricsView(key: _fsLyricsKey),
                    ),
                  ),
            // Detalle de artista (móvil): screen del shell, SIN push de
            // ruta — nav + miniplayer siguen visibles debajo. También se
            // monta con SOLO el álbum pendiente (apertura desde home).
            if (openArtist != null || _pendingAlbum != null)
              ArtistDetailView(
                key: ValueKey(
                  'mobile-${(openArtist ?? _pendingAlbumArtist).browseId}',
                ),
                artist: openArtist ?? _pendingAlbumArtist,
                albumOpen: _artistAlbumOpenFlag,
                pendingAlbum: _pendingAlbum,
                onBack: _closeArtistScreen,
                onAlbumOpenChanged: (open) =>
                    setState(() => _artistAlbumOpenFlag = open),
              )
            else
              const SizedBox.shrink(),
            // Recap (móvil): screen del shell con nav + miniplayer visibles.
            SafeArea(
              top: true,
              bottom: false,
              child: RecapView(
                onBack: () => setState(() => _showRecap = false),
              ),
            ),
            // Usuario (móvil): screen del shell con nav + miniplayer.
            if (_showUser)
              SafeArea(
                top: true,
                bottom: false,
                child: UserView(onOpenPlaylist: _selectPlaylist),
              )
            else
              const SizedBox.shrink(),
          ],
        ),
        // NOTE: la cola m�vil ya NO se dibuja como overlay a pantalla
        // completa: `_setQueueOpen(true)` abre un bottom sheet arrastrable
        // (`QueueSheet`).
      ],
    );
    return content;
  }

  /// Abre/cierra la cola. En m�vil (Android) NO es un screen: se abre un
  /// contenedor arrastrable (bottom sheet) y se cierra al deslizarlo abajo,
  /// con el scrim o con back.
  Future<void> _setQueueOpen(bool next) async {
    _queueUserToggled = true;
    if (Binaries.isMobile && next) {
      setState(() => _queueOpen = true);
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: false,
        backgroundColor: Colors.transparent,
        barrierColor: Colors.black54,
        builder: (_) => const QueueSheet(),
      );
      if (mounted) {
        setState(() => _queueOpen = false);
        unawaited(context.read<SettingsStore>().saveQueueOpen(false));
      }
      return;
    }
    setState(() => _queueOpen = next);
    unawaited(context.read<SettingsStore>().saveQueueOpen(next));
  }

  void _openQueueMobile() => _setQueueOpen(!_queueOpen);

  // Barra de navegaci�n inferior de Android (Inicio / Buscar / Librer�a / Ajustes).
  // Barra propia compacta de 64dp: el NavigationBar M3 a�ade internamente un
  // SafeArea (inset inferior) que lo hac�a M�S ALTO en edge-to-edge. Solo
  // iconos (sin etiquetas) y sin efecto de pulso al presionar.
  Widget _buildMobileNavBar() {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);
    final defs = <(IconData, String, int)>[
      (Icons.home_rounded, l10n.home, 0),
      (Icons.search_rounded, l10n.searchTitle, 1),
      (Icons.library_music_rounded, l10n.library, 2),
      (Icons.person_rounded, l10n.profile, 4),
      (Icons.settings_rounded, l10n.settings, 3),
    ];
    // Inset inferior del sistema: en edge-to-edge la píldora flota por encima
    // de los controles de navegación (gestos / 3 botones).
    // Acotado: un inset gigante (algunos OEM lo reportan mal con el teclado)
    // empujaba la píldora al centro de la pantalla.
    final double bottomInset = MediaQuery.paddingOf(
      context,
    ).bottom.clamp(0.0, 48.0);
    final player = context.read<PlayerService>();
    return StreamBuilder<Track?>(
      stream: player.currentTrack,
      initialData: player.currentTrackValue,
      builder: (context, trackSnap) {
        final hasTrack = trackSnap.data != null;
        return ValueListenableBuilder<double>(
          valueListenable: _playerExpansion,
          builder: (context, rawP, _) {
            final p = rawP.isFinite ? rawP.clamp(0.0, 1.0) : 0.0;
            // Con el player cerrado el círculo del mini-player reserva su hueco
            // (56 + 8) y la píldora llega justo hasta él. Al abrir la tarjeta el
            // círculo desaparece y la píldora se EXPANDE hasta el margen derecho;
            // al volver el círculo, se encoge otra vez.
            // Sin pista de reproducción: ocultar el círculo y dejar que el
            // nav se expanda hasta el margen derecho.
            final circleSpace = hasTrack
                ? (1 - ((p - 0.004) / 0.05).clamp(0.0, 1.0))
                : 0.0;
            final collapsed = p < 0.01;
            // Con el círculo presente la píldora no tiene ancho para la etiqueta
            // ("Ho..."): la mostramos solo cuando se expande al abrir la tarjeta.
            final showLabel = circleSpace < 0.01;
            final animatePill = circleSpace <= 0.01 || circleSpace >= 0.99;
            return Padding(
              padding: EdgeInsets.fromLTRB(12, 6, 12, 8 + bottomInset),
              child: Row(
                // Ancho explícito: la píldora debe llegar hasta el hueco del
                // círculo aunque el padre dé restricciones sueltas.
                mainAxisSize: MainAxisSize.max,
                children: [
                  Expanded(
                    child: _buildMobileNavPill(
                      theme,
                      defs,
                      showLabel: showLabel,
                      animate: animatePill,
                    ),
                  ),
                  SizedBox(width: 8 * circleSpace),
                  // Hueco animado del círculo: se recorta (no se comprime) para
                  // que la píldora ocupe todo el ancho al abrir la tarjeta.
                  SizedBox(
                    width: 56 * circleSpace,
                    // Alto fijo: el hueco nunca debe crecer con el eje vertical
                    // del Row (Ilimitado dentro del Positioned).
                    height: 56,
                    child: ClipRect(
                      child: OverflowBox(
                        maxWidth: 56,
                        alignment: Alignment.centerRight,
                        child: AnimatedOpacity(
                          opacity: collapsed ? 1 : 0,
                          duration: const Duration(milliseconds: 160),
                          child: IgnorePointer(
                            ignoring: !collapsed,
                            child: _CollapsedMiniPlayerButton(
                              onTap: () => _miniController.animateToHeight(
                                height: kMiniPlayerCardHeight,
                                duration: const Duration(milliseconds: 260),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildMobileNavPill(
    ThemeData theme,
    List<(IconData, String, int)> defs, {
    required bool showLabel,
    required bool animate,
  }) {
    final cs = theme.colorScheme;
    const double inset = 6;
    const Duration duration = Duration(milliseconds: 280);
    const Curve curve = Curves.easeOutCubic;
    final effectiveDuration = animate ? duration : Duration.zero;
    return ClipRRect(
      borderRadius: BorderRadius.circular(28),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
        child: Container(
          height: 56,
          decoration: BoxDecoration(
            color: cs.surfaceContainerHigh.withValues(alpha: 0.72),
            borderRadius: BorderRadius.circular(28),
          ),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final innerWidth = constraints.maxWidth - inset * 2;
              final innerHeight = constraints.maxHeight - inset * 2;
              final flexes = [
                for (final d in defs)
                  showLabel && d.$3 == _mobileNavIndex ? 2 : 1,
              ];
              final totalFlex = flexes.fold<int>(0, (a, b) => a + b);
              final rects = <Rect>[];
              var x = inset;
              for (var i = 0; i < defs.length; i++) {
                final width = innerWidth * flexes[i] / totalFlex;
                rects.add(Rect.fromLTWH(x, inset, width, innerHeight));
                x += width;
              }
              var activeIndex = defs.indexWhere((d) => d.$3 == _mobileNavIndex);
              if (activeIndex < 0) activeIndex = 0;
              final activeRect = rects[activeIndex];
              return Stack(
                children: [
                  AnimatedPositioned(
                    duration: effectiveDuration,
                    curve: curve,
                    left: activeRect.left,
                    top: activeRect.top,
                    width: activeRect.width,
                    height: activeRect.height,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: cs.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(innerHeight / 2),
                      ),
                    ),
                  ),
                  for (var i = 0; i < defs.length; i++)
                    AnimatedPositioned(
                      duration: effectiveDuration,
                      curve: curve,
                      left: rects[i].left,
                      top: rects[i].top,
                      width: rects[i].width,
                      height: rects[i].height,
                      child: _navItem(theme, defs[i], showLabel: showLabel),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  /// Ítem del nav flotante: el activo se estira con su etiqueta en un chip
  /// (como la referencia); el resto queda solo con icono.
  Widget _navItem(
    ThemeData theme,
    (IconData, String, int) def, {
    required bool showLabel,
  }) {
    final cs = theme.colorScheme;
    final active = _mobileNavIndex == def.$3;
    final labelled = active && showLabel;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _selectMobileNav(def.$3),
      child: ClipRect(
        child: Center(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                def.$1,
                size: 23,
                color: active ? cs.onSurface : cs.onSurfaceVariant,
              ),
              if (labelled) ...[
                const SizedBox(width: 7),
                Flexible(
                  child: Text(
                    def.$2,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: cs.onSurface,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  /// Back de Android: cierra en orden inverso lo que esté abierto. SOLO si
  /// no hay nada abierto y estamos en el tab inicial sale del app.
  void _handleBackNavigation() {
    if (Binaries.isDesktop) {
      // Desktop: el shell no interfiere con el back de rutas.
      return;
    }
    _navigateBack();
  }

  /// Retrocede UNA pantalla según el HISTORIAL de navegación (no por
  /// prioridad fija): canal → playlist → ajustes se deshacen en el orden
  /// en que se abrieron. Sin historial, cierra lo superficial en orden
  /// inverso (fallback para estados sin transición registrada).
  void _navigateBack() {
    if (_history.isNotEmpty) {
      final restore = _history.removeLast();
      _restoring = true;
      try {
        restore();
      } finally {
        _restoring = false;
      }
      return;
    }
    // Fallback (no history entries): close overlays in reverse-depth order.
    if (_showLyrics) {
      setState(() => _showLyrics = false);
      return;
    }
    if (_openArtist != null && _artistAlbumOpenFlag) {
      // Dentro de un álbum/single del artista: back → vuelve al canal.
      // El setState en el shell re-renderiza ArtistDetailView con
      // albumOpen=false y su didUpdateWidget cierra el álbum interno.
      setState(() => _artistAlbumOpenFlag = false);
      return;
    }
    if (_openPlaylist != null) {
      _selectPlaylist(null);
      return;
    }
    if (_openArtist != null) {
      setState(() {
        _openArtist = null;
        _artistAlbumOpenFlag = false;
      });
      return;
    }
    // Álbum abierto desde la biblioteca/home (sin canal de artista): el back
    // cierra el screen del álbum.
    if (_pendingAlbum != null) {
      setState(() => _pendingAlbum = null);
      return;
    }
    if (_showSettings) {
      _closeSettings();
      return;
    }
    if (_showRecap) {
      setState(() => _showRecap = false);
      return;
    }
    if (_showUser) {
      setState(() => _showUser = false);
      return;
    }
    if (_selectedIndex != 0) {
      // El back desde una pestaña (search/library/recap en nav) vuelve a
      // HOME: search no es un hub de navegación.
      setState(() => _selectedIndex = 0);
      return;
    }
    // Nada abierto y en el inicio: salir del app SOLO en móvil (comportamiento
    // estándar de Android); en desktop no hay nada que cerrar.
    if (!Binaries.isDesktop) SystemNavigator.pop();
  }

  void _selectMobileNav(int i) {
    setState(() {
      _history.clear();
      _openPlaylist = null;
      _showLyrics = false;
      _openArtist = null;
      _showRecap = false;
      _showUser = false;
      _showSettings = false;
      _artistAlbumOpenFlag = false;
      _pendingAlbum = null;
      if (i == 3) {
        _showSettings = true;
      } else if (i == 4) {
        _showUser = true;
        _selectedIndex = 0;
      } else {
        _selectedIndex = i;
      }
    });
  }

  // �ndice activo de la NavigationBar m�vil: mapea el estado real de la app.
  int get _mobileNavIndex {
    if (_showUser) return 4;
    if (_showSettings) return 3;
    return _selectedIndex;
  }
}

/// Píldora circular del mini-player colapsado: se muestra a la derecha del
/// nav flotante. Al tocarla se abre la tarjeta del reproductor.
class _CollapsedMiniPlayerButton extends StatelessWidget {
  final VoidCallback onTap;

  const _CollapsedMiniPlayerButton({required this.onTap});

  @override
  Widget build(BuildContext context) {
    final player = context.read<PlayerService>();
    return StreamBuilder<Track?>(
      stream: player.currentTrack,
      initialData: player.currentTrackValue,
      builder: (context, trackSnap) {
        final track = trackSnap.data;
        if (track == null) return const SizedBox.shrink();
        final cs = Theme.of(context).colorScheme;
        return StreamBuilder<Duration>(
          stream: player.position,
          initialData: player.positionValue,
          builder: (context, posSnap) {
            return StreamBuilder<Duration?>(
              stream: player.duration,
              initialData: player.durationValue,
              builder: (context, durSnap) {
                final pos = posSnap.data ?? Duration.zero;
                final dur = durSnap.data;
                final progress = (dur != null && dur.inMilliseconds > 0)
                    ? (pos.inMilliseconds / dur.inMilliseconds).clamp(0.0, 1.0)
                    : 0.0;
                return GestureDetector(
                  onTap: onTap,
                  child: SizedBox(
                    width: 56,
                    height: 56,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        // Borde (anillo) que muestra el progreso: el arco
                        // relleno avanza con la posición de reproducción.
                        // Tamaño 52 para que el anillo (strokeWidth 3) no se
                        // corte en los bordes del hueco de 56.
                        SizedBox(
                          width: 52,
                          height: 52,
                          child: CircularProgressIndicator(
                            value: progress,
                            strokeWidth: 3,
                            backgroundColor: cs.outlineVariant.withValues(
                              alpha: 0.25,
                            ),
                            valueColor: AlwaysStoppedAnimation<Color>(
                              cs.primary,
                            ),
                          ),
                        ),
                        // Carátula circular.
                        SizedBox(
                          width: 48,
                          height: 48,
                          child: ClipOval(
                            child: CoverImage(
                              source: track.thumbnailUrl,
                              fit: BoxFit.cover,
                              fallback: ColoredBox(
                                color: cs.surfaceContainerHighest,
                                child: Icon(
                                  Icons.music_note_rounded,
                                  color: cs.onSurfaceVariant,
                                ),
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
          },
        );
      },
    );
  }
}

class _LazyIndexedStack extends StatefulWidget {
  final int index;
  final List<Widget> children;

  const _LazyIndexedStack({required this.index, required this.children});

  @override
  State<_LazyIndexedStack> createState() => _LazyIndexedStackState();
}

class _LazyIndexedStackState extends State<_LazyIndexedStack> {
  final Set<int> _activated = {};

  @override
  void initState() {
    super.initState();
    _activate(widget.index);
  }

  @override
  void didUpdateWidget(covariant _LazyIndexedStack oldWidget) {
    super.didUpdateWidget(oldWidget);
    _activate(widget.index);
  }

  void _activate(int index) {
    if (index >= 0 && index < widget.children.length) {
      _activated.add(index);
    }
  }

  @override
  Widget build(BuildContext context) {
    return IndexedStack(
      index: widget.index,
      children: [
        for (var i = 0; i < widget.children.length; i++)
          _activated.contains(i) ? widget.children[i] : const SizedBox.shrink(),
      ],
    );
  }
}
