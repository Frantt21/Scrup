import 'dart:async';
import 'dart:io';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';

import '../../core/binaries.dart';
import '../../core/track.dart';
import '../../data/database.dart';
import '../../l10n/generated/app_localizations.dart';
import '../../services/artwork_cache_service.dart';
import '../../services/artwork_palette_service.dart';
import '../../services/audio_cache_service.dart';
import '../../services/palette_cache_store.dart';
import '../../services/playlist_cover_store.dart';
import '../../services/player_service.dart';
import '../../services/playlist_download_service.dart';
import '../../services/settings_store.dart';
import '../playback.dart';
import '../scroll_physics.dart';
import '../theme_controller.dart';
import '../playlist_actions.dart';
import '../widgets/context_menu_item.dart';
import '../widgets/cover_image.dart';
import '../widgets/edit_metadata_dialog.dart';
import '../widgets/now_playing_bars.dart';
import '../widgets/player_bar.dart' show kPlayerClearance;
import '../widgets/scrup_toasts.dart';
import '../widgets/track_tile.dart';

/// Readable text over a background of the given color. Same rule as the
/// theme's `onPrimary` (estimateBrightnessForColor) so ALL hero buttons
/// (play/shuffle/download) flip black/white together — a stricter threshold
/// left shuffle/download white while play turned black.
Color _onAccent(Color bg) =>
    ThemeData.estimateBrightnessForColor(bg) == Brightness.dark
    ? Colors.white
    : Colors.black;

/// Floating glass container showing playlist detail with hero, tracks, drag reorder, context menus and ambient color from cover art.
class PlaylistDetailView extends StatefulWidget {
  final Playlist playlist;
  final VoidCallback onBack;
  final ValueChanged<Playlist>? onUpdated;

  const PlaylistDetailView({
    super.key,
    required this.playlist,
    required this.onBack,
    this.onUpdated,
  });

  @override
  State<PlaylistDetailView> createState() => _PlaylistDetailViewState();
}

class _PlaylistDetailViewState extends State<PlaylistDetailView>
    with SingleTickerProviderStateMixin {
  static const double _heroControlHeight = 44.0;
  late final Stream<List<Track>> _tracksStream;
  late final Stream<Playlist?> _playlistStream;
  StreamSubscription<List<Track>>? _tracksSub;
  StreamSubscription<Playlist?>? _playlistSub;
  StreamSubscription<Track?>? _trackSub;
  StreamSubscription<bool>? _playingSub;
  Timer? _nullTrackTimer;
  List<Track> _tracks = const [];
  bool _tracksLoaded = false;

  Track? _currentTrack;
  bool _playing = false;

  int? _activePlaylistId;
  late final PlayerService _player;

  Playlist? _playlist;

  // App-lifetime batch downloader: read once, listened per-row.
  late final PlaylistDownloadService _downloads;

  late final PaletteCacheStore _store;

  Color? _ambientColor;
  String? _ambientFor;
  int _ambientToken = 0;
  int _coverVersion = 0;

  static final Map<String, Color?> _paletteCache = {};

  static final Map<String, Color?> _trackPaletteCache = {};

  static final Set<String> _pendingTrackColors = {};

  bool _coverHovered = false;

  // Offline-download state: cached ids come from disk; batch progress lives
  // in the app-wide PlaylistDownloadService (survives leaving this screen).
  Set<String> _cachedIds = {};

  bool _filterOpen = false;
  final TextEditingController _filterCtrl = TextEditingController();
  final FocusNode _filterFocus = FocusNode();

  /// Estilo del header del detalle: false = portada full-bleed con degradado
  /// (por defecto), true = acento plano + portada 1:1.
  bool _flatHeader = false;

  /// true cuando el scroll pasó el header expandido: el nombre aparece
  /// centrado entre los botones del header flotante.
  bool _showScrollTitle = false;

  late final AnimationController _searchAnimController;

  @override
  void initState() {
    super.initState();
    // Carga síncrona del estilo de header (evita el parpadeo de ~50ms que
    // causaba la lectura async). Si el cache aún no está disponible, mantiene
    // el valor por defecto (false = full-bleed) y lo ajusta al cargar.
    _flatHeader =
        context.read<SettingsStore>().flatPlaylistHeaderCache ?? false;
    final db = context.read<AppDatabase>();
    _playlist = widget.playlist;
    _playlistStream = db.watchPlaylist(widget.playlist.id);
    _playlistSub = _playlistStream.listen((p) {
      if (!mounted) return;
      setState(() {
        if (p != null) _playlist = p;
      });
      if (p != null) _maybeExtractAmbient(p.coverUrl);
    });
    _tracksStream = db.watchPlaylistTracks(widget.playlist.id);
    _tracksSub = _tracksStream.listen((tracks) {
      if (!mounted) return;
      setState(() {
        _tracks = tracks;
        _tracksLoaded = true;
      });
    });
    _store = context.read<PaletteCacheStore>();
    _downloads = context.read<PlaylistDownloadService>();
    _player = context.read<PlayerService>();
    _currentTrack = _player.currentTrackValue;
    _playing = _player.isPlaying;
    _activePlaylistId = _player.activePlaylistId.value;
    _player.activePlaylistId.addListener(_onActivePlaylistChanged);
    _downloads.addListener(_onDownloadsChanged);
    _trackSub = _player.currentTrack.listen((t) {
      if (!mounted) return;
      if (t == null) {
        _nullTrackTimer?.cancel();
        _nullTrackTimer = Timer(const Duration(milliseconds: 80), () {
          if (mounted) setState(() => _currentTrack = null);
        });
        return;
      }
      _nullTrackTimer?.cancel();
      setState(() => _currentTrack = t);
    });
    _playingSub = _player.playing.listen((p) {
      if (!mounted) return;
      setState(() => _playing = p);
    });
    _searchAnimController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 250),
    );
    _maybeExtractAmbient(widget.playlist.coverUrl);
    _refreshCachedIds();
    context.read<SettingsStore>().loadFlatPlaylistHeader().then((flat) {
      if (!mounted || flat == null) return;
      setState(() => _flatHeader = flat);
    });
  }

  @override
  void dispose() {
    _tracksSub?.cancel();
    _playlistSub?.cancel();
    _trackSub?.cancel();
    _playingSub?.cancel();
    _nullTrackTimer?.cancel();
    _player.activePlaylistId.removeListener(_onActivePlaylistChanged);
    _downloads.removeListener(_onDownloadsChanged);
    _searchAnimController.dispose();
    _filterCtrl.dispose();
    _filterFocus.dispose();
    super.dispose();
  }

  void _onActivePlaylistChanged() {
    if (!mounted) return;
    setState(() => _activePlaylistId = _player.activePlaylistId.value);
  }

  // Batch progress tick: rebuild rows with the current loader; when the
  // batch ends, re-scan disk so finished tracks flip to the offline badge.
  void _onDownloadsChanged() {
    if (!mounted) return;
    setState(() {});
    if (!_downloads.isRunning) _refreshCachedIds();
  }

  Color? _trackColorFor(Track track) {
    final url = track.thumbnailUrl;
    if (url == null) return null;
    if (_trackPaletteCache.containsKey(url)) return _trackPaletteCache[url];
    final stored = _store.get(url);
    if (stored != null) {
      _trackPaletteCache[url] = stored;
      return stored;
    }
    if (_store.isFailed(url)) {
      _trackPaletteCache[url] = null;
      return null;
    }
    if (_pendingTrackColors.add(url)) {
      unawaited(_loadTrackColor(url));
    }
    return null;
  }

  Future<void> _loadTrackColor(String url) async {
    Color? color;
    try {
      final artworkCache = context.read<ArtworkCacheService>();
      final trio = await ArtworkPaletteService.trioFor(
        url,
        _store,
        artworkCache: artworkCache,
      );
      if (trio.isNotEmpty) {
        color = ArtworkPaletteService.accentFromTrio(trio) ?? trio.first;
      } else {
        color = _store.get(url);
      }
    } catch (_) {
      color = null;
    }
    _pendingTrackColors.remove(url);
    _trackPaletteCache[url] = color;
    if (mounted) setState(() {});
  }

  void _maybeExtractAmbient(String? coverUrl) {
    if (coverUrl == null || coverUrl == _ambientFor) return;
    _ambientFor = coverUrl;
    if (_paletteCache.containsKey(coverUrl)) {
      setState(() => _ambientColor = _paletteCache[coverUrl]);
      return;
    }
    final stored = _store.get(coverUrl);
    if (stored != null) {
      _paletteCache[coverUrl] = stored;
      setState(() => _ambientColor = stored);
      return;
    }
    if (_store.isFailed(coverUrl)) {
      _paletteCache[coverUrl] = null;
      setState(() => _ambientColor = null);
      return;
    }
    if (_ambientColor != null) {
      setState(() => _ambientColor = null);
    }
    final token = ++_ambientToken;
    unawaited(_extractAmbient(coverUrl, token));
  }

  Future<void> _extractAmbient(String source, int token) async {
    Color? color;
    try {
      final artworkCache = context.read<ArtworkCacheService>();
      final trio = await ArtworkPaletteService.trioFor(
        source,
        _store,
        artworkCache: artworkCache,
      );
      if (trio.isNotEmpty) {
        color = ArtworkPaletteService.accentFromTrio(trio) ?? trio.first;
      } else {
        color = _store.get(source);
      }
    } catch (_) {
      color = null;
    }
    _paletteCache[source] = color;
    if (!mounted || token != _ambientToken) return;
    setState(() => _ambientColor = color);
  }

  Future<void> _playAll() async {
    if (_tracks.isEmpty) return;
    context.read<AppDatabase>().markPlaylistPlayed(widget.playlist.id);
    await playQueue(context, _tracks, playlistId: widget.playlist.id);
  }

  bool get _isPlayingThisPlaylist =>
      _activePlaylistId != null && _activePlaylistId == widget.playlist.id;

  Future<void> _playShuffled() async {
    if (_tracks.isEmpty) return;
    context.read<AppDatabase>().markPlaylistPlayed(widget.playlist.id);
    final player = context.read<PlayerService>();
    if (!player.shuffle.value) player.toggleShuffle();
    await playQueue(context, _tracks, playlistId: widget.playlist.id);
  }

  // Refresh which track videoIds are already on disk (drives the offline
  // badge next to the drag handle).
  Future<void> _refreshCachedIds() async {
    try {
      final ids = await context.read<AudioCacheService>().cachedIds();
      if (!mounted) return;
      setState(() => _cachedIds = ids);
    } catch (_) {}
  }

  /// True si TODAS las pistas de la playlist están en disco: el botón de
  /// descarga muestra entonces el estado "disponible sin conexión" en vez
  /// del icono de descarga.
  bool get _allTracksCached =>
      _tracks.isNotEmpty && _tracks.every((t) => _cachedIds.contains(t.id));

  // Download every playlist track offline via the app-wide background
  // service (already-cached tracks are skipped inside the service).
  Future<void> _downloadAllTracks() async {
    if (_tracks.isEmpty) return;
    final svc = context.read<PlaylistDownloadService>();
    final queued = await svc.downloadPlaylist(_tracks);
    if (!mounted) return;
    if (queued == 0) {
      showScrupToast(
        AppLocalizations.of(context).downloadPlaylistHint,
        kind: ScrupToastKind.success,
      );
    }
  }

  bool get _filterActive => _filterCtrl.text.trim().isNotEmpty;

  static String _normQuery(String s) {
    var out = s.toLowerCase();
    const accents = {
      'á': 'a',
      'à': 'a',
      'é': 'e',
      'è': 'e',
      'í': 'i',
      'ó': 'o',
      'ú': 'u',
      'ü': 'u',
      'ñ': 'n',
    };
    accents.forEach((k, v) => out = out.replaceAll(k, v));
    return out;
  }

  List<Track> get _visibleTracks {
    final q = _normQuery(_filterCtrl.text.trim());
    if (q.isEmpty) return _tracks;
    return [
      for (final t in _tracks)
        if (_normQuery(t.title).contains(q) || _normQuery(t.artist).contains(q))
          t,
    ];
  }

  void _openFilter() {
    setState(() => _filterOpen = true);
    _searchAnimController.forward();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _filterFocus.requestFocus();
    });
  }

  void _closeFilter() {
    _filterFocus.unfocus();
    _filterCtrl.clear();
    _searchAnimController.reverse().then((_) {
      if (mounted) setState(() => _filterOpen = false);
    });
  }

  /// Alterna el estilo del header del detalle (portada full-bleed vs acento
  /// plano + portada 1:1) y lo persiste.
  void _toggleFlatHeader() {
    setState(() => _flatHeader = !_flatHeader);
    unawaited(
      context.read<SettingsStore>().saveFlatPlaylistHeader(_flatHeader),
    );
  }

  Future<void> _removeTrack(Track track) async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.confirmRemoveTrackTitle),
        content: Text(l10n.confirmRemoveTrackBody(track.title)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(l10n.removeFromPlaylist),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await context.read<AppDatabase>().removeFromPlaylist(
      widget.playlist.id,
      track.id,
    );
  }

  Future<void> _onReorderItem(int oldIndex, int newIndex) async {
    final updated = [..._tracks];
    final moved = updated.removeAt(oldIndex);
    updated.insert(newIndex, moved);
    setState(() => _tracks = updated);
    try {
      await context.read<AppDatabase>().reorderPlaylistTracks(
        widget.playlist.id,
        [for (final t in updated) t.id],
      );
  } catch (_) {}
  }

  Future<void> _showTrackMenu(Track track, Offset position) async {
    final l10n = AppLocalizations.of(context);
    final action = await showMenu<String>(
      context: context,
      // Anclaje en la posición del cursor.
      position: RelativeRect.fromLTRB(
        position.dx,
        position.dy,
        position.dx,
        position.dy,
      ),
      clipBehavior: Clip.antiAlias,
      items: [
        ContextMenuItem(
          value: 'play',
          icon: Icons.play_arrow_rounded,
          label: l10n.play,
          color: _menuTrackColor(track) ?? _ambientColor,
        ),
        ContextMenuItem(
          value: 'add',
          icon: Icons.playlist_add_rounded,
          label: l10n.addToPlaylist,
          color: _menuTrackColor(track) ?? _ambientColor,
        ),
        ContextMenuItem(
          value: 'edit',
          icon: Icons.edit_rounded,
          label: l10n.editMetadata,
          color: _menuTrackColor(track) ?? _ambientColor,
        ),
        ContextMenuItem(
          value: 'remove',
          icon: Icons.remove_circle_rounded,
          label: l10n.removeFromPlaylist,
          color: _menuTrackColor(track) ?? _ambientColor,
        ),
        ContextMenuItem(
          value: 'recalc',
          icon: Icons.palette_rounded,
          label: l10n.recalcColors,
          color: _menuTrackColor(track) ?? _ambientColor,
        ),
      ],
    );
    if (!mounted) return;
    switch (action) {
      case 'play':
        final start = _tracks.indexWhere((t) => t.id == track.id);
        await playQueue(
          context,
          _tracks,
          startIndex: start < 0 ? 0 : start,
          playlistId: widget.playlist.id,
        );
      case 'add':
        await showAddToPlaylistDialog(context, track);
      case 'edit':
        await _editTrackMetadata(track);
      case 'remove':
        await _removeTrack(track);
      case 'recalc':
        await _recalcTrackColors(track);
    }
  }

  Future<void> _editTrackMetadata(Track track) async {
    final saved = await showDialog<Track>(
      context: context,
      builder: (ctx) => EditMetadataDialog(track: track),
    );
    if (saved == null || !mounted) return;
    final player = context.read<PlayerService>();
    if (player.currentTrackValue?.id == track.id) {
      await player.updateCurrentMetadata(saved);
    } else {
      await context.read<AppDatabase>().updateTrackMetadata(saved);
    }
    if (!mounted) return;
    showScrupToast(
      AppLocalizations.of(context).metadataSaved,
      kind: ScrupToastKind.success,
    );
  }

  Color? _menuTrackColor(Track track) {
    final url = track.thumbnailUrl;
    if (url == null) return null;
    final cached = _trackPaletteCache[url];
    if (cached != null) return cached;
    final stored = _store.get(url);
    if (stored != null) _trackPaletteCache[url] = stored;
    return stored;
  }

  // ------------------------------------------------------------ edición

  Future<void> _editPlaylist() async {
    final l10n = AppLocalizations.of(context);
    final db = context.read<AppDatabase>();
    final playlist = _playlist ?? widget.playlist;
    final result =
        await showDialog<
          ({
            String name,
            String? description,
            String? coverToCopy,
            String? coverUrl,
            bool removeCover,
          })
        >(
          context: context,
          builder: (_) =>
              _EditPlaylistDialog(playlist: playlist, tracks: _tracks),
        );
    if (result == null || !mounted) return;

    try {
      final name = result.name.trim();
      if (name.isNotEmpty && name != playlist.name) {
        await db.renamePlaylist(playlist.id, name);
      }
      await db.setPlaylistDescription(playlist.id, result.description);

      final currentCover = (await db.getPlaylist(playlist.id))?.coverUrl;
      String? newCover = currentCover;
      if (result.removeCover) {
        newCover = null;
      } else if (result.coverToCopy != null) {
        newCover = await copyPlaylistCoverToAppDir(
          playlist.id,
          result.coverToCopy!,
        );
      } else if (result.coverUrl != null) {
        newCover = result.coverUrl;
      }
      final coverChanged =
          result.removeCover ||
          result.coverToCopy != null ||
          result.coverUrl != null;
      if (coverChanged && newCover != currentCover) {
        await db.setPlaylistCover(playlist.id, newCover);
        // Limpiar la portada local anterior (no deja huérfanos).
        if (currentCover != null &&
            CoverImage.isLocalPath(currentCover) &&
            newCover != currentCover) {
          final old = File(currentCover);
          if (await old.exists()) await old.delete();
        }
      }

      if (!mounted) return;
      showScrupToast(l10n.playlistUpdated, kind: ScrupToastKind.success);
      final updated = await db.getPlaylist(playlist.id);
      if (mounted && updated != null) {
        widget.onUpdated?.call(updated);
      }
    } catch (_) {
      if (!mounted) return;
      showScrupToast(l10n.cantSaveChanges, kind: ScrupToastKind.error);
    }
  }

  String _fmtDuration(Duration d, AppLocalizations l10n) {
    final m = d.inMinutes;
    if (m < 1) return l10n.lessThanOneMinute;
    if (m < 60) return l10n.durationMinutes(m);
    final h = m ~/ 60;
    final rem = m % 60;
    return rem == 0 ? l10n.durationHours(h) : l10n.durationHoursMinutes(h, rem);
  }

  String get _countAndDuration {
    final l10n = AppLocalizations.of(context);
    final count = _tracks.length;
    final total = _tracks.fold(
      Duration.zero,
      (acc, t) => acc + (t.duration ?? Duration.zero),
    );
    return l10n.playlistMeta(l10n.songCount(count), _fmtDuration(total, l10n));
  }

  Widget _coverArt(ThemeData theme, String? url) {
    return CoverImage(
      source: url,
      cacheWidth: 500,
      fallback: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              theme.colorScheme.surfaceContainerHigh,
              theme.colorScheme.surfaceContainer,
            ],
          ),
        ),
        child: Icon(
          Icons.queue_music_rounded,
          size: 72,
          color: theme.colorScheme.primary.withValues(alpha: 0.5),
        ),
      ),
    );
  }

  // Mobile playlist detail: full-bleed cover header with dominant color bg.
  Widget _buildMobilePlaylistDetail(
    BuildContext context,
    ThemeData theme,
    AppLocalizations l10n,
    Playlist playlist,
    int count,
    String? currentId,
  ) {
    // Fondo del mismo color que el panel de desktop: lerp del ambiente con
    // surface (0.30), no el acento crudo — así las vistas se ven iguales.
    final Color bgColor;
    if (_ambientColor != null) {
      bgColor =
          Color.lerp(
            theme.colorScheme.surfaceContainerHighest,
            _ambientColor!,
            0.30,
          ) ??
          theme.colorScheme.surface;
    } else {
      bgColor = theme.colorScheme.surface;
    }
    final coverUrl = playlist.coverUrl;

    final playlistColor = _ambientColor;

    // Estilo "acento plano": el fondo de TODO el detalle (header, título,
    // botones y lista) comparte un único color derivado del acento, para que
    // NO haya costura entre el contenedor del artwork y el contenido.
    final bool flat = _flatHeader;
    final Color flatColor = playlistColor == null
        ? bgColor
        : (Color.lerp(
                theme.colorScheme.surface,
                playlistColor,
                0.55,
              ) ??
            bgColor);

    // Alto del header expandido (compartido por la appbar y el umbral del
    // título de scroll).
    final double expandedH = flat
        ? MediaQuery.sizeOf(context).width * 0.95
        : MediaQuery.sizeOf(context).width;

    /// Umbral (offset de scroll) a partir del cual el header flotante
    /// muestra el nombre: justo antes de que el hero salga de pantalla.
    double titleThreshold() => (expandedH - 90).clamp(0.0, double.infinity);

    Widget mobileRowFor(BuildContext context, int i) {
      final list = _filterActive ? _visibleTracks : _tracks;
      final track = list[i];
      return _SortableTrackRow(
        key: ValueKey(track.id),
        index: i,
        accentColor: _trackColorFor(track) ?? playlistColor,
        isCached: _cachedIds.contains(track.id),
        downloadProgress: _downloads.progressFor(track.id),
        child: GestureDetector(
          onLongPress: () => _showMobileTrackMenu(track),
          onSecondaryTapUp: (details) =>
              _showTrackMenu(track, details.globalPosition),
          child: TrackTile(
            track: track,
            onPlay: () {
              final start = _tracks.indexWhere((t) => t.id == track.id);
              playQueue(
                context,
                _tracks,
                startIndex: start < 0 ? 0 : start,
                playlistId: widget.playlist.id,
              );
            },
            isCurrent: track.id == currentId,
            isPlaying: _playing,
            accentColor: _trackColorFor(track) ?? playlistColor,
          ),
        ),
      );
    }

    return PopScope(
      canPop: !_filterOpen,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _filterOpen) {
          _closeFilter();
        }
      },
      child: Scaffold(
        backgroundColor: flat ? flatColor : bgColor,
        body: Stack(
          children: [
            NotificationListener<ScrollNotification>(
              onNotification: (n) {
                final visible = n.metrics.pixels > titleThreshold();
                if (visible != _showScrollTitle) {
                  setState(() => _showScrollTitle = visible);
                }
                return false;
              },
              child: CustomScrollView(
              physics: const CappedBouncingScrollPhysics(
                parent: AlwaysScrollableScrollPhysics(),
              ),
              slivers: [
                // Full-width cover image header with gradient overlay
                SliverAppBar(
                  // En flat (acento plano) el header es más compacto: solo el
                  // alto necesario para la portada 1:1, evitando el enorme
                  // hueco vacío antes del título.
                  expandedHeight: expandedH,
                  pinned: false,
                  floating: false,
                  snap: false,
                  stretch: true,
                  stretchTriggerOffset: 60,
                  backgroundColor: Colors.transparent,
                  elevation: 0,
                  automaticallyImplyLeading: false,
                  flexibleSpace: FlexibleSpaceBar(
                    collapseMode: CollapseMode.pin,
                    stretchModes: const [
                      StretchMode.zoomBackground,
                      StretchMode.blurBackground,
                    ],
                    background: Stack(
                      fit: StackFit.expand,
                      children: _flatHeader
                          ? [
                              // Estilo 2 (acento plano + portada 1:1)
                              ColoredBox(
                                color: flatColor,
                              ),
                              if (coverUrl != null && coverUrl.isNotEmpty)
                                Padding(
                                  // Más margen superior: el toolbar flotante y
                                  // la barra de estado dejan la portada muy
                                  // pegada al tope en modo flat.
                                  padding: const EdgeInsets.only(top: 110),
                                  child: Center(
                                    child: FractionallySizedBox(
                                      widthFactor: 0.6,
                                      alignment: Alignment.topCenter,
                                      child: AspectRatio(
                                        aspectRatio: 1,
                                        child: ClipRRect(
                                          borderRadius:
                                              BorderRadius.circular(18),
                                          child: CoverImage(
                                            key: ValueKey(
                                              'cover_${coverUrl}_$_coverVersion',
                                            ),
                                            source: coverUrl,
                                            fit: BoxFit.cover,
                                            fallback: Container(
                                              color: Colors.black26,
                                              child: const Center(
                                                child: Icon(
                                                  Icons.queue_music_rounded,
                                                  size: 80,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                )
                              else
                                const Center(
                                  child: Icon(
                                    Icons.queue_music_rounded,
                                    size: 120,
                                  ),
                                ),
                            ]
                          : [
                              // Estilo 1 (portada full-bleed + degradado)
                              if (coverUrl != null && coverUrl.isNotEmpty)
                                CoverImage(
                                  key: ValueKey(
                                    'cover_${coverUrl}_$_coverVersion',
                                  ),
                                  source: coverUrl,
                                  fit: BoxFit.cover,
                                  fallback: Container(
                                    color: bgColor,
                                    child: const Center(
                                      child: Icon(
                                        Icons.queue_music_rounded,
                                        size: 120,
                                      ),
                                    ),
                                  ),
                                )
                              else
                                Container(
                                  color: bgColor,
                                  child: const Center(
                                    child: Icon(
                                      Icons.queue_music_rounded,
                                      size: 120,
                                    ),
                                  ),
                                ),
                              DecoratedBox(
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                    colors: [
                                      Colors.black.withValues(alpha: 0.2),
                                      Colors.transparent,
                                      bgColor.withValues(alpha: 0.75),
                                      bgColor,
                                    ],
                                    stops: const [0.0, 0.38, 0.78, 1.0],
                                  ),
                                ),
                              ),
                            ],
                    ),
                  ),
                ),
                // Playlist info + action buttons
                SliverToBoxAdapter(
                  child: Container(
                    color: flat ? flatColor : bgColor,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
                      child: Column(
                        children: [
                          Text(
                            playlist.name,
                            style: theme.textTheme.headlineSmall?.copyWith(
                              fontWeight: FontWeight.w800,
                            ),
                            textAlign: TextAlign.center,
                          ),
                          if (playlist.description != null &&
                              playlist.description!.isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Text(
                              playlist.description!,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                              textAlign: TextAlign.center,
                            ),
                          ],
                          const SizedBox(height: 4),
                          // Placeholder con el MISMO estilo mientras llegan las
                          // pistas: evita el flash 0 canciones → real.
                          Text(
                            _tracksLoaded
                                ? _countAndDuration
                                : '—',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 16),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              FilledButton.icon(
                                onPressed: !_tracksLoaded || count == 0
                                    ? null
                                    : _playAll,
                                // Colores FIJOS también en disabled: sin
                                // esto el botón nace con el estilo M3 de
                                // deshabilitado (gris pálido) y el frame
                                // siguiente pasa al real (flash desactivado
                                // → activo al entrar al screen).
                                style: FilledButton.styleFrom(
                                  disabledBackgroundColor:
                                      _ambientColor ?? kDefaultAccent,
                                  disabledForegroundColor: _onAccent(
                                    _ambientColor ?? kDefaultAccent,
                                  ).withValues(alpha: 0.6),
                                  backgroundColor:
                                      _ambientColor ?? kDefaultAccent,
                                  foregroundColor: _onAccent(
                                    _ambientColor ?? kDefaultAccent,
                                  ),
                                  minimumSize: const Size(0, 44),
                                ),
                                icon: const Icon(Icons.play_arrow_rounded),
                                label: Text(l10n.play),
                              ),
                              const SizedBox(width: 12),
                              IconButton.filledTonal(
                                onPressed: !_tracksLoaded || count == 0
                                    ? null
                                    : _playShuffled,
                                style: IconButton.styleFrom(
                                  disabledBackgroundColor:
                                      _ambientColor ?? kDefaultAccent,
                                  disabledForegroundColor: _onAccent(
                                    _ambientColor ?? kDefaultAccent,
                                  ).withValues(alpha: 0.6),
                                  backgroundColor:
                                      _ambientColor ?? kDefaultAccent,
                                  foregroundColor: _onAccent(
                                    _ambientColor ?? kDefaultAccent,
                                  ),
                                  minimumSize: const Size(44, 44),
                                ),
                                icon: const Icon(Icons.shuffle_rounded),
                                tooltip: l10n.shuffle,
                              ),
                              const SizedBox(width: 12),
                              IconButton.filledTonal(
                                onPressed: !_tracksLoaded || count == 0
                                    ? null
                                    : _downloadAllTracks,
                                style: IconButton.styleFrom(
                                  backgroundColor: _ambientColor ?? kDefaultAccent,
                                  foregroundColor: _onAccent(
                                    _ambientColor ?? kDefaultAccent,
                                  ),
                                  minimumSize: const Size(44, 44),
                                ),
                                icon: ListenableBuilder(
                                  listenable: context
                                      .watch<PlaylistDownloadService>(),
                                  builder: (context, _) {
                                    final svc = context
                                        .read<PlaylistDownloadService>();
                                    return AnimatedSwitcher(
                                      duration: const Duration(
                                        milliseconds: 250,
                                      ),
                                      child: svc.isRunning
                                          ? SizedBox(
                                              key: const ValueKey('spinner'),
                                              width: 18,
                                              height: 18,
                                              child: CircularProgressIndicator(
                                                strokeWidth: 2,
                                                color: _onAccent(
                                                  _ambientColor ??
                                                      Colors.white,
                                                ),
                                              ),
                                            )
                                          : Icon(
                                              _allTracksCached
                                                  ? Icons.download_done_rounded
                                                  : Icons.download_rounded,
                                              key: ValueKey(
                                                _allTracksCached
                                                    ? 'done'
                                                    : 'icon',
                                              ),
                                            ),
                                    );
                                  },
                                ),
                                tooltip: _allTracksCached
                                    ? l10n.availableOffline
                                    : l10n.downloadPlaylist,
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                // Track list: sin spinner (el flash de 1 frame se notaba);
                // espacio en blanco hasta que lleguen las pistas.
                if (!_tracksLoaded)
                  const SliverFillRemaining(
                    child: SizedBox.shrink(),
                  )
                else if (_tracks.isEmpty)
                  SliverFillRemaining(
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.music_off_rounded,
                            size: 64,
                            color: (playlistColor ??
                                    theme.colorScheme.onSurfaceVariant)
                                .withValues(alpha: 0.5),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            l10n.emptyPlaylist,
                            style: theme.textTheme.bodyLarge?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            l10n.emptyPlaylistHint,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant
                                  .withValues(alpha: 0.7),
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                else if (_visibleTracks.isEmpty)
                  SliverFillRemaining(
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.search_off_rounded,
                            size: 56,
                            color: theme.colorScheme.onSurfaceVariant
                                .withValues(alpha: 0.5),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            l10n.playlistNoResults,
                            style: theme.textTheme.bodyLarge?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                else if (_filterActive)
                  SliverPadding(
                    padding: const EdgeInsets.only(bottom: 100),
                    sliver: SliverList.builder(
                      itemCount: _visibleTracks.length,
                      itemBuilder: (context, i) => mobileRowFor(context, i),
                    ),
                  )
                else
                  SliverPadding(
                    padding: const EdgeInsets.only(bottom: 100),
                    sliver: SliverReorderableList(
                      itemCount: _tracks.length,
                      onReorderItem: _onReorderItem,
                      itemBuilder: (context, i) => mobileRowFor(context, i),
                    ),
                  ),
              ],
              ),
            ),
            // Floating header: (back) ... (search)(more) OR animated search bar
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: SafeArea(
                // Padding ALINEADO con los demás screens: los headers de
                // Library/Home/Settings usan fromLTRB(16,16,16,8).
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 250),
                    switchInCurve: Curves.easeOutCubic,
                    switchOutCurve: Curves.easeInCubic,
                    transitionBuilder: (child, anim) => FadeTransition(
                      opacity: anim,
                      child: SlideTransition(
                        position: Tween<Offset>(
                          begin: const Offset(0, -0.15),
                          end: Offset.zero,
                        ).animate(anim),
                        child: child,
                      ),
                    ),
                    child: _filterOpen
                        ? Row(
                            key: const ValueKey('search_bar_open'),
                            children: [
                              _floatingCircleBtn(
                                Icons.arrow_back_rounded,
                                theme,
                                _closeFilter,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Container(
                                  height: 40,
                                  decoration: BoxDecoration(
                                    color: theme.colorScheme.surfaceContainerHigh
                                        .withValues(alpha: 0.95),
                                    borderRadius: BorderRadius.circular(20),
                                    boxShadow: [
                                      BoxShadow(
                                        color: Colors.black
                                            .withValues(alpha: 0.25),
                                        blurRadius: 8,
                                        offset: const Offset(0, 2),
                                      ),
                                    ],
                                  ),
                                  child: TextField(
                                    controller: _filterCtrl,
                                    focusNode: _filterFocus,
                                    onChanged: (_) => setState(() {}),
                                    style: theme.textTheme.bodyMedium,
                                    textAlignVertical:
                                        TextAlignVertical.center,
                                    decoration: InputDecoration(
                                      hintText: l10n.playlistFilterHint,
                                      prefixIcon: const Icon(
                                        Icons.search_rounded,
                                        size: 18,
                                      ),
                                      prefixIconConstraints:
                                          const BoxConstraints(
                                        minWidth: 36,
                                        minHeight: 40,
                                      ),
                                      suffixIcon: _filterCtrl.text.isNotEmpty
                                          ? IconButton(
                                              icon: const Icon(
                                                Icons.close_rounded,
                                                size: 18,
                                              ),
                                              onPressed: () {
                                                _filterCtrl.clear();
                                                setState(() {});
                                              },
                                              visualDensity:
                                                  VisualDensity.compact,
                                            )
                                          : null,
                                      isDense: true,
                                      filled: false,
                                      contentPadding:
                                          const EdgeInsets.symmetric(
                                            horizontal: 12,
                                            vertical: 8,
                                          ),
                                      border: InputBorder.none,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          )
                        : Row(
                            key: const ValueKey('header_normal'),
                            children: [
                              _floatingCircleBtn(
                                Icons.arrow_back_rounded,
                                theme,
                                widget.onBack,
                              ),
                              // Nombre de la playlist SOLO cuando el hero
                              // salió de pantalla (scroll superado).
                              Expanded(
                                child: AnimatedOpacity(
                                  opacity: _showScrollTitle ? 1 : 0,
                                  duration: const Duration(milliseconds: 180),
                                  child: Text(
                                    playlist.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    textAlign: TextAlign.center,
                                    style: theme.textTheme.titleMedium
                                        ?.copyWith(
                                          fontWeight: FontWeight.w700,
                                        ),
                                  ),
                                ),
                              ),
                              _floatingCircleBtn(
                                Icons.search_rounded,
                                theme,
                                count == 0 ? () {} : _openFilter,
                              ),
                              const SizedBox(width: 4),
                              _floatingCircleBtn(
                                Icons.more_vert_rounded,
                                theme,
                                () => _showMobilePlaylistOptions(context),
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
    );
  }

  // Floating circle button for the mobile header overlay (acento como Play).
  Widget _floatingCircleBtn(IconData icon, ThemeData theme, VoidCallback onTap) {
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: theme.colorScheme.primary.withValues(alpha: 0.85),
        shape: BoxShape.circle,
      ),
      child: IconButton(
        icon: Icon(icon, size: 20, color: theme.colorScheme.onPrimary),
        onPressed: onTap,
        padding: EdgeInsets.zero,
      ),
    );
  }

  // Options bottom sheet for mobile playlist detail.
  Future<void> _showMobilePlaylistOptions(BuildContext context) async {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final playlist = _playlist ?? widget.playlist;
    final action = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: theme.colorScheme.surfaceContainerHigh,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 8),
            Container(
              width: 32, height: 4,
              decoration: BoxDecoration(
                color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.3),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Text(
                playlist.name,
                style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            ListTile(
              leading: const Icon(Icons.palette_rounded),
              title: Text(l10n.recalcColors),
              onTap: () => Navigator.pop(ctx, 'recalc'),
            ),
            ListTile(
              leading: Icon(
                _flatHeader ? Icons.grid_view_rounded : Icons.photo_rounded,
              ),
              title: Text(l10n.playlistCoverStyle),
              subtitle: Text(
                _flatHeader
                    ? l10n.playlistCoverStyleFlat
                    : l10n.playlistCoverStyleFull,
              ),
              trailing: Icon(
                _flatHeader ? Icons.check_rounded : Icons.chevron_right_rounded,
              ),
              onTap: () => Navigator.pop(ctx, 'style'),
            ),
            ListTile(
              leading: const Icon(Icons.image_rounded),
              title: Text(l10n.changeCover),
              onTap: () => Navigator.pop(ctx, 'cover'),
            ),
            ListTile(
              leading: const Icon(Icons.edit_rounded),
              title: Text(l10n.editPlaylist),
              onTap: () => Navigator.pop(ctx, 'edit'),
            ),
            ListTile(
              leading: Icon(Icons.delete_rounded, color: theme.colorScheme.error),
              title: Text(l10n.deletePlaylistTitle, style: TextStyle(color: theme.colorScheme.error)),
              onTap: () => Navigator.pop(ctx, 'delete'),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (!mounted || action == null) return;
    switch (action) {
      case 'recalc':
        await _recalculateAmbientColor();
      case 'style':
        _toggleFlatHeader();
      case 'cover':
        await _mobilePickCover();
      case 'edit':
        await _editPlaylist();
      case 'delete':
        await _confirmDeletePlaylist();
    }
  }

  // Options bottom sheet for mobile track long-press.
  Future<void> _showMobileTrackMenu(Track track) async {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final accent = _trackColorFor(track) ?? _ambientColor ?? theme.colorScheme.primary;

    final action = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: theme.colorScheme.surfaceContainerHigh,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 8),
            Container(
              width: 32,
              height: 4,
              decoration: BoxDecoration(
                color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.3),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: SizedBox(
                      width: 46,
                      height: 46,
                      child: CoverImage(
                        source: track.thumbnailUrl,
                        fit: BoxFit.cover,
                        fallback: Container(
                          color: theme.colorScheme.surfaceContainerHighest,
                          child: Icon(
                            Icons.music_note_rounded,
                            size: 24,
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          track.title,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          track.artist.isEmpty ? l10n.unknownArtist : track.artist,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            ListTile(
              leading: Icon(Icons.play_arrow_rounded, color: accent),
              title: Text(l10n.play),
              onTap: () => Navigator.pop(ctx, 'play'),
            ),
            ListTile(
              leading: Icon(Icons.playlist_add_rounded, color: accent),
              title: Text(l10n.addToPlaylist),
              onTap: () => Navigator.pop(ctx, 'add'),
            ),
            ListTile(
              leading: Icon(Icons.edit_rounded, color: accent),
              title: Text(l10n.editMetadata),
              onTap: () => Navigator.pop(ctx, 'edit'),
            ),
            ListTile(
              leading: Icon(Icons.remove_circle_rounded, color: theme.colorScheme.error),
              title: Text(
                l10n.removeFromPlaylist,
                style: TextStyle(color: theme.colorScheme.error),
              ),
              onTap: () => Navigator.pop(ctx, 'remove'),
            ),
            ListTile(
              leading: Icon(Icons.palette_rounded, color: accent),
              title: Text(l10n.recalcColors),
              onTap: () => Navigator.pop(ctx, 'recalc'),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );

    if (!mounted || action == null) return;
    switch (action) {
      case 'play':
        final start = _tracks.indexWhere((t) => t.id == track.id);
        await playQueue(
          context,
          _tracks,
          startIndex: start < 0 ? 0 : start,
          playlistId: widget.playlist.id,
        );
      case 'add':
        await showAddToPlaylistDialog(context, track);
      case 'edit':
        await _editTrackMetadata(track);
      case 'remove':
        await _removeTrack(track);
      case 'recalc':
        await _recalcTrackColors(track);
    }
  }

  // Clear palette cache and re-extract ambient color from current cover.
  Future<void> _recalculateAmbientColor() async {
    final playlist = _playlist ?? widget.playlist;
    final url = playlist.coverUrl;
    if (url == null) return;
    _paletteCache.remove(url);
    _store.invalidate(url);
    _ambientFor = null;
    _maybeExtractAmbient(url);
    if (mounted) {
      showScrupToast(
        AppLocalizations.of(context).colorsUpdated,
        kind: ScrupToastKind.success,
      );
    }
  }

  // Pick a new cover image for the playlist.
  Future<void> _mobilePickCover() async {
    final playlist = _playlist ?? widget.playlist;
    final images = XTypeGroup(
      label: AppLocalizations.of(context).images,
      extensions: ['jpg', 'jpeg', 'png', 'webp', 'bmp', 'gif'],
    );
    final file = await openFile(acceptedTypeGroups: [images]);
    if (file == null || !mounted) return;
    final newCover = await copyPlaylistCoverToAppDir(
      playlist.id,
      file.path,
    );
    if (!mounted) return;
    // Clear old palette cache entries.
    final oldUrl = playlist.coverUrl;
    if (oldUrl != null) {
      _paletteCache.remove(oldUrl);
      _store.invalidate(oldUrl);
    }
    _ambientFor = null;
    _coverVersion++;
    await context.read<AppDatabase>().setPlaylistCover(playlist.id, newCover);
    // Limpiar la portada local anterior (no deja huérfanos en disco).
    if (oldUrl != null &&
        CoverImage.isLocalPath(oldUrl) &&
        oldUrl != newCover) {
      final old = File(oldUrl);
      if (await old.exists()) await old.delete();
    }
  }

  // Confirm and delete the playlist.
  Future<void> _confirmDeletePlaylist() async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.deletePlaylistTitle),
        content: Text(l10n.confirmDeletePlaylist((_playlist ?? widget.playlist).name)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
            ),
            child: Text(l10n.delete),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await context.read<AppDatabase>().deletePlaylist(widget.playlist.id);
    if (mounted) widget.onBack();
  }

  ThemeData _themeWithPlaylistColor(ThemeData base, Color color) {
    final onPrimary =
        ThemeData.estimateBrightnessForColor(color) == Brightness.dark
        ? Colors.white
        : Colors.black;
    return base.copyWith(
      colorScheme: base.colorScheme.copyWith(
        primary: color,
        onPrimary: onPrimary,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final baseTheme = Theme.of(context);
    final l10n = AppLocalizations.of(context);
    final playlistColor = _ambientColor;
    final theme = playlistColor != null
        ? _themeWithPlaylistColor(baseTheme, playlistColor)
        : baseTheme;
    final playlist = _playlist ?? widget.playlist;
    final count = _tracks.length;
    final currentId = _currentTrack?.id;

    Widget rowFor(BuildContext context, int i) {
      final track = _visibleTracks[i];
      return _SortableTrackRow(
        key: ValueKey(track.id),
        index: i,
        accentColor: _trackColorFor(track) ?? playlistColor,
        isCached: _cachedIds.contains(track.id),
        downloadProgress: _downloads.progressFor(track.id),
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            onSecondaryTapUp: (details) =>
                _showTrackMenu(track, details.globalPosition),
          child: TrackTile(
            track: track,
            onPlay: () {
              final start = _tracks.indexWhere((t) => t.id == track.id);
              playQueue(
                context,
                _tracks,
                startIndex: start < 0 ? 0 : start,
                playlistId: widget.playlist.id,
              );
            },
            isCurrent: track.id == currentId,
            isPlaying: _playing,
            accentColor: _trackColorFor(track) ?? playlistColor,
          ),
          ),
        ),
      );
    }

    // Mobile: full-bleed layout inspired by forawn_mobile.
    // Igual que en desktop, el theme de la playlist (acento ambiente) se
    // aplica a TODA la vista: sin este wrapper, los botones e iconos caían al
    // theme global (acento de la CANCIÓN en reproducción), no al de la
    // playlist.
    if (Binaries.isMobile) {
      return Theme(
        data: theme,
        child: _buildMobilePlaylistDetail(
          context,
          theme,
          l10n,
          playlist,
          count,
          currentId,
        ),
      );
    }

    return Theme(
      data: theme,
      child: Container(
        constraints: const BoxConstraints.expand(),
        margin: const EdgeInsets.fromLTRB(12, 12, 12, kPlayerClearance),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.45),
              blurRadius: 28,
              offset: const Offset(0, 12),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(18),
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              color:
                  (playlistColor != null
                          ? Color.lerp(
                              theme.colorScheme.surfaceContainerHighest,
                              playlistColor,
                              0.30,
                            )!
                          : theme.colorScheme.surfaceContainerHighest)
                      .withValues(alpha: 0.72),
            ),                child: Material(
              color: Colors.transparent,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 20, 24, 20),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        _heroCover(theme, playlist.coverUrl),
                        const SizedBox(width: 24),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                playlist.name,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.displaySmall?.copyWith(
                                  fontWeight: FontWeight.w800,
                                  height: 1.05,
                                ),
                              ),
                              if (playlist.description != null) ...[
                                const SizedBox(height: 8),
                                Text(
                                  playlist.description!,
                                  maxLines: 4,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    color: theme.colorScheme.onSurfaceVariant
                                        .withValues(alpha: 0.9),
                                  ),
                                ),
                              ],
                              const SizedBox(height: 16),
                          Wrap(
                                spacing: 10,
                                runSpacing: 8,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  FilledButton.icon(
                                    onPressed: !_tracksLoaded || count == 0
                                        ? null
                                        : _playAll,
                                    style: FilledButton.styleFrom(
                                      // Densidad estándar explícita: el tema
                                      // usa la adaptativa (compact en
                                      // desktop, −8px) y encogía SOLO este
                                      // botón frente a los cuadrados.
                                      visualDensity: VisualDensity.standard,
                                      tapTargetSize:
                                          MaterialTapTargetSize.shrinkWrap,
                                      minimumSize: const Size(
                                        0,
                                        _heroControlHeight,
                                      ),
                                      // Acento de la PLAYLIST (no el
                                      // `primary` del tema, que sigue al de
                                      // la canción en reproducción).
                                      backgroundColor:
                                          _ambientColor ?? kDefaultAccent,
                                      foregroundColor: _onAccent(
                                        _ambientColor ?? kDefaultAccent,
                                      ),
                                    ),
                                    icon: const Icon(Icons.play_arrow_rounded),
                                    label: Text(l10n.play),
                                  ),
                                  IconButton.filledTonal(
                                    onPressed: !_tracksLoaded || count == 0
                                        ? null
                                        : _playShuffled,
                                    style: IconButton.styleFrom(
                                      backgroundColor:
                                          _ambientColor ?? kDefaultAccent,
                                      foregroundColor: _onAccent(
                                        _ambientColor ?? kDefaultAccent,
                                      ),
                                      fixedSize: const Size(
                                        _heroControlHeight,
                                        _heroControlHeight,
                                      ),
                                      visualDensity: VisualDensity.standard,
                                      tapTargetSize:
                                          MaterialTapTargetSize.shrinkWrap,
                                      iconSize: 20,
                                      padding: EdgeInsets.zero,
                                    ),
                                    icon: const Icon(Icons.shuffle_rounded),
                                    tooltip: l10n.shuffle,
                                  ),
                                  IconButton.filledTonal(
                                    onPressed: !_tracksLoaded || count == 0
                                        ? null
                                        : _downloadAllTracks,
                                    style: IconButton.styleFrom(
                                      backgroundColor:
                                          _ambientColor ?? kDefaultAccent,
                                      foregroundColor: _onAccent(
                                        _ambientColor ?? kDefaultAccent,
                                      ),
                                      fixedSize: const Size(
                                        _heroControlHeight,
                                        _heroControlHeight,
                                      ),
                                      visualDensity: VisualDensity.standard,
                                      iconSize: 20,
                                      padding: EdgeInsets.zero,
                                      tapTargetSize:
                                          MaterialTapTargetSize.shrinkWrap,
                                    ),
                                    icon: ListenableBuilder(
                                      listenable: context
                                          .watch<PlaylistDownloadService>(),
                                      builder: (context, _) {
                                        final running = context
                                            .read<PlaylistDownloadService>()
                                            .isRunning;
                                        return AnimatedSwitcher(
                                          duration: const Duration(
                                            milliseconds: 250,
                                          ),
                                          child: running
                                              ? SizedBox(
                                                  key: const ValueKey('spinner'),
                                                  width: 20,
                                                  height: 20,
                                                  child:
                                                      CircularProgressIndicator(
                                                    strokeWidth: 2,
                                                    color: _onAccent(
                                                      _ambientColor ??
                                                          Colors.white,
                                                    ),
                                                  ),
                                                )
                                              : Icon(
                                                  _allTracksCached
                                                      ? Icons.download_done_rounded
                                                      : Icons.download_rounded,
                                                  key: ValueKey(
                                                    _allTracksCached
                                                        ? 'done'
                                                        : 'icon',
                                                  ),
                                                ),
                                        );
                                      },
                                    ),
                                    tooltip: _allTracksCached
                                        ? l10n.availableOffline
                                        : l10n.downloadPlaylist,
                                  ),
                                  AnimatedContainer(
                                    duration: const Duration(milliseconds: 250),
                                    curve: Curves.easeOutCubic,
                                    width: _filterOpen
                                        ? 260
                                        : _heroControlHeight,
                                    height: _heroControlHeight,
                                    child: ClipRect(
                                      child: AnimatedSwitcher(
                                        duration: const Duration(
                                          milliseconds: 180,
                                        ),
                                        child: _filterOpen
                                            ? TextField(
                                                key: const ValueKey('field'),
                                                controller: _filterCtrl,
                                                focusNode: _filterFocus,
                                                onChanged: (_) =>
                                                    setState(() {}),
                                                style:
                                                    theme.textTheme.bodyMedium,
                                                  decoration: InputDecoration(
                                                    hintText:
                                                        l10n.playlistFilterHint,
                                                    prefixIcon: const Icon(
                                                      Icons.search_rounded,
                                                      size: 18,
                                                    ),
                                                    prefixIconConstraints:
                                                        const BoxConstraints(
                                                          minWidth: 36,
                                                        ),
                                                    suffixIcon: IconButton(
                                                      onPressed: _closeFilter,
                                                      icon: const Icon(
                                                        Icons.close_rounded,
                                                        size: 18,
                                                      ),
                                                      visualDensity:
                                                          VisualDensity.compact,
                                                    ),
                                                    isDense: true,
                                                    filled: true,
                                                    contentPadding:
                                                        EdgeInsets.zero,
                                                    border: OutlineInputBorder(
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                            20,
                                                          ),
                                                      borderSide:
                                                          BorderSide.none,
                                                    ),
                                                  ),
                                              )
                                            : IconButton(
                                                key: const ValueKey('icon'),
                                                onPressed: count == 0
                                                    ? null
                                                    : _openFilter,
                                                tooltip:
                                                    l10n.playlistFilterHint,
                                                icon: const Icon(
                                                  Icons.search_rounded,
                                                ),
                                              ),
                                      ),
                                    ),
                                  ),
                                  Text(
                                    _tracksLoaded
                                        ? _countAndDuration
                                        : '—',
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: theme.colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                  if (_isPlayingThisPlaylist)
                                    Padding(
                                      padding: const EdgeInsets.only(left: 4),
                                      child: NowPlayingBars(
                                        active: _playing,
                                        size: 14,
                                      ),
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: !_tracksLoaded
                        ? const Center(child: CircularProgressIndicator())
                        : _tracks.isEmpty
                        ? Center(                              child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                Icon(
                                  Icons.music_off_rounded,
                                  size: 64,
                                  color:
                                      (playlistColor ??
                                              theme
                                                  .colorScheme
                                                  .onSurfaceVariant)
                                          .withValues(alpha: 0.5),
                                ),
                                const SizedBox(height: 12),
                                Text(
                                  l10n.emptyPlaylist,
                                  style: theme.textTheme.bodyLarge?.copyWith(
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  l10n.emptyPlaylistHint,
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    color: theme.colorScheme.onSurfaceVariant
                                        .withValues(alpha: 0.7),
                                  ),
                                ),
                              ],
                            ),
                          )
                        : _visibleTracks.isEmpty
                        ? Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.search_off_rounded,
                                  size: 56,
                                  color: theme.colorScheme.onSurfaceVariant
                                      .withValues(alpha: 0.5),
                                ),
                                const SizedBox(height: 12),
                                Text(
                                  l10n.playlistNoResults,
                                  style: theme.textTheme.bodyLarge?.copyWith(
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          )
                        : _filterActive
                        ? ListView.builder(
                            padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                            itemCount: _visibleTracks.length,
                            itemBuilder: rowFor,
                          )
                        : ReorderableListView.builder(
                            padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                            buildDefaultDragHandles: false,
                            proxyDecorator: (child, index, animation) =>
                                AnimatedBuilder(
                                  animation: animation,
                                  builder: (_, child) => Transform.scale(
                                    scale: 1 + animation.value * 0.02,
                                    child: child,
                                  ),
                                  child: child,
                                ),
                            itemCount: _tracks.length,
                            onReorderItem: _onReorderItem,
                            itemBuilder: rowFor,
                          ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _recalcTrackColors(Track track) async {
    final url = track.thumbnailUrl;
    if (url == null || url.isEmpty) return;
    final store = context.read<PaletteCacheStore>();
    await ArtworkPaletteService.trioFor(
      url,
      store,
      force: true,
      artworkCache: context.read<ArtworkCacheService>(),
    );
    if (mounted) {
      _trackPaletteCache.remove(url);
      context.read<ThemeController>().invalidateColor(url);
      // Re-aplicar el acento si es la pista actual.
      if (_currentTrack?.thumbnailUrl == url) {
        final newAccent = store.get(url);
        context.read<ThemeController>().setAccent(newAccent);
      }
      setState(() {});
      showScrupToast(
        AppLocalizations.of(context).colorsUpdated,
        kind: ScrupToastKind.success,
      );
    }
  }

  Widget _heroCover(ThemeData theme, String? coverUrl) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _coverHovered = true),
      onExit: (_) => setState(() => _coverHovered = false),
      child: GestureDetector(
        onTap: _editPlaylist,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: Stack(
            children: [
              SizedBox(
                width: kHeroCoverSize,
                height: kHeroCoverSize,
                child: _coverArt(theme, coverUrl),
              ),
              // Overlay de edición (solo en hover)
              if (_coverHovered)
                Positioned.fill(
                  child: Container(
                    color: Colors.black.withValues(alpha: 0.55),
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            icon: const Icon(Icons.edit_rounded, size: 26),
                            color: Colors.white,
                            tooltip: AppLocalizations.of(context).editPlaylist,
                            onPressed: _editPlaylist,
                          ),
                          Text(
                            AppLocalizations.of(context).edit,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: Colors.white,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Fila reordenable de la lista: envuelve la [TrackTile] (ya construida) y
/// añade a la derecha un grip de arrastre que se intensifica con el hover de
/// la fila. Solo el grip inicia el arrastre: el resto de la fila conserva el
/// clic para reproducir y el clic derecho para el menú, sin pelearse con el
/// scroll vertical.
class _SortableTrackRow extends StatefulWidget {
  final int index;

  /// Fila ya construida (GestureDetector + TrackTile).
  final Widget child;

  /// Color de acento (artwork/playlist) para el grip; null usa el primario.
  final Color? accentColor;

  /// Track is on the audio cache: shows the offline-available badge next to
  /// the drag grip.
  final bool isCached;

  /// Live batch-download progress (0..1) from PlaylistDownloadService; null
  /// when this row isn't part of a running batch.
  final double? downloadProgress;

  const _SortableTrackRow({
    super.key,
    required this.index,
    required this.child,
    required this.accentColor,
    this.isCached = false,
    this.downloadProgress,
  });

  @override
  State<_SortableTrackRow> createState() => _SortableTrackRowState();
}

class _SortableTrackRowState extends State<_SortableTrackRow> {
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isMobile = Binaries.isMobile;
    return MouseRegion(
      cursor: SystemMouseCursors.basic,
      child: Padding(
        // Sustituye al separatorBuilder del ListView anterior.
        padding: const EdgeInsets.only(bottom: 4),
        child: Row(
          children: [
            Expanded(child: widget.child),
            // Download slot next to the grip: live progress loader while the
            // batch runs, offline badge once the file is on disk.
            if (widget.downloadProgress != null)
              Padding(
                padding: const EdgeInsets.only(right: 4),
                child: SizedBox(
                  width: isMobile ? 18 : 16,
                  height: isMobile ? 18 : 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    value: widget.downloadProgress == 0
                        ? null
                        : widget.downloadProgress,
                    color: (widget.accentColor ?? theme.colorScheme.primary)
                        .withValues(alpha: 0.9),
                  ),
                ),
              )
            else if (widget.isCached)
              Padding(
                padding: const EdgeInsets.only(right: 4),
                child: Tooltip(
                  message: AppLocalizations.of(context).availableOffline,
                  child: Icon(
                    Icons.download_done_rounded,
                    size: isMobile ? 18 : 16,
                    color: (widget.accentColor ?? theme.colorScheme.primary)
                        .withValues(alpha: 0.8),
                  ),
                ),
              ),
            ReorderableDragStartListener(
              index: widget.index,
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: isMobile ? 8 : 4,
                  vertical: isMobile ? 6 : 0,
                ),
                child: Icon(
                  Icons.drag_indicator_rounded,
                  size: isMobile ? 20 : 18,
                  color: (widget.accentColor ?? theme.colorScheme.primary)
                      .withValues(alpha: 0.75),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Modal para editar una playlist: nombre, descripción y portada (desde
/// archivo, desde una canción de la playlist, o quitarla).
class _EditPlaylistDialog extends StatefulWidget {
  final Playlist playlist;
  final List<Track> tracks;

  const _EditPlaylistDialog({required this.playlist, required this.tracks});

  @override
  State<_EditPlaylistDialog> createState() => _EditPlaylistDialogState();
}

class _EditPlaylistDialogState extends State<_EditPlaylistDialog> {
  late final TextEditingController _nameController;
  late final TextEditingController _descController;
  String? _imagePath;
  String? _trackCoverUrl;
  bool _removeCover = false;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.playlist.name);
    _descController = TextEditingController(
      text: widget.playlist.description ?? '',
    );
  }

  @override
  void dispose() {
    _nameController.dispose();
    _descController.dispose();
    super.dispose();
  }

  Future<void> _pickImage() async {
    final images = XTypeGroup(
      label: AppLocalizations.of(context).images,
      extensions: ['jpg', 'jpeg', 'png', 'webp', 'bmp', 'gif'],
    );
    final file = await openFile(acceptedTypeGroups: [images]);
    if (file == null || !mounted) return;
    setState(() {
      _imagePath = file.path;
      _trackCoverUrl = null;
      _removeCover = false;
    });
  }

  Future<void> _pickTrackCover() async {
    if (widget.tracks.isEmpty) return;
    final url = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                AppLocalizations.of(ctx).coverFromTrack,
                style: Theme.of(ctx).textTheme.titleMedium,
              ),
            ),
            for (final track in widget.tracks.take(12))
              ListTile(
                dense: true,
                leading: ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: SizedBox(
                    width: 40,
                    height: 40,
                    child: CoverImage(
                      source: track.thumbnailUrl,
                      fallback: _thumbnailFallback(ctx),
                    ),
                  ),
                ),
                title: Text(
                  track.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  track.artist,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                onTap: () => Navigator.pop(ctx, track.thumbnailUrl),
              ),
          ],
        ),
      ),
    );
    if (url == null || !mounted) return;
    setState(() {
      _trackCoverUrl = url;
      _imagePath = null;
      _removeCover = false;
    });
  }

  Widget _thumbnailFallback(BuildContext ctx) {
    final theme = Theme.of(ctx);
    return Container(
      color: theme.colorScheme.surfaceContainerHigh,
      child: Icon(
        Icons.music_note_rounded,
        size: 20,
        color: theme.colorScheme.onSurfaceVariant,
      ),
    );
  }

  /// Fuente que se mostrará en la vista previa (lo que quedará como portada).
  String? get _previewSource {
    if (_imagePath != null) return _imagePath;
    if (_trackCoverUrl != null) return _trackCoverUrl;
    if (_removeCover) return null;
    return widget.playlist.coverUrl;
  }

  String get _previewLabel {
    final l10n = AppLocalizations.of(context);
    if (_imagePath != null) return p.basename(_imagePath!);
    if (_trackCoverUrl != null) return l10n.coverFromTrackLabel;
    if (_removeCover) return l10n.noCover;
    return widget.playlist.coverUrl != null ? l10n.currentCover : l10n.noCover;
  }

  void _submit() {
    final name = _nameController.text.trim();
    if (name.isEmpty) return;
    final desc = _descController.text.trim();
    Navigator.pop(context, (
      name: name,
      description: desc.isEmpty ? null : desc,
      coverToCopy: _imagePath,
      coverUrl: _trackCoverUrl,
      removeCover: _removeCover,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);
    // Mismo shell glass que el resto de diálogos de la app (editar
    // metadatos, sync de letra, búsqueda LRCLIB): Container sólido con
    // radio 18 + sombra profunda, cabecera con X y cuerpo en padding 24.
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      child: Container(
        width: 420,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          // Fondo sólido (sin borde ni gradiente translúcido).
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
              padding: const EdgeInsets.fromLTRB(24, 18, 8, 0),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      l10n.editPlaylist,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded, size: 18),
                    visualDensity: VisualDensity.compact,
                    tooltip: l10n.close,
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 20, 24, 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _field(
                    l10n.playlistName,
                    _nameController,
                    Icons.queue_music_rounded,
                    submit: true,
                  ),
                  const SizedBox(height: 16),
                  _field(
                    l10n.description,
                    _descController,
                    Icons.notes_rounded,
                    maxLines: 3,
                    maxLength: 300,
                  ),
                  const SizedBox(height: 20),
                  // Portada: vista previa + origen (archivo / canción de la
                  // playlist) + quitar.
                  Row(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: SizedBox(
                          width: 56,
                          height: 56,
                          child: CoverImage(
                            source: _previewSource,
                            cacheWidth: 120,
                            fallback: Container(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                  colors: [
                                    theme.colorScheme.surfaceContainerHigh,
                                    theme.colorScheme.surfaceContainer,
                                  ],
                                ),
                              ),
                              child: Icon(
                                Icons.queue_music_rounded,
                                size: 22,
                                color: theme.colorScheme.primary.withValues(
                                  alpha: 0.5,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          _previewLabel,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.image_rounded, size: 20),
                        visualDensity: VisualDensity.compact,
                        tooltip: l10n.chooseImage,
                        onPressed: _pickImage,
                      ),
                      IconButton(
                        icon: const Icon(Icons.library_music_rounded, size: 20),
                        visualDensity: VisualDensity.compact,
                        tooltip: l10n.coverFromTrackLabel,
                        onPressed: _pickTrackCover,
                      ),
                      if (_previewSource != null)
                        IconButton(
                          icon: const Icon(Icons.delete_rounded, size: 20),
                          visualDensity: VisualDensity.compact,
                          tooltip: l10n.removeCover,
                          onPressed: () => setState(() {
                            _imagePath = null;
                            _trackCoverUrl = null;
                            _removeCover = true;
                          }),
                        ),
                    ],
                  ),
                  const SizedBox(height: 24),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: Text(l10n.cancel),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(onPressed: _submit, child: Text(l10n.save)),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Campo con su label como título ENCIMA del input (mismo patrón que el
  /// editor de metadatos). [submit] habilita Enter para guardar; en campos
  /// multilínea se omite el prefixIcon (queda mal centrado en 3 líneas).
  Widget _field(
    String label,
    TextEditingController controller,
    IconData icon, {
    int maxLines = 1,
    int? maxLength,
    bool submit = false,
  }) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: theme.textTheme.labelMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 6),
        TextField(
          controller: controller,
          autofocus: controller == _nameController,
          maxLines: maxLines,
          maxLength: maxLength,
          decoration: InputDecoration(
            hintText: label,
            prefixIcon: maxLines == 1 ? Icon(icon, size: 18) : null,
            filled: true,
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 14,
            ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide.none,
            ),
            counterText: '',
          ),
          style: theme.textTheme.bodyMedium,
          onSubmitted: submit ? (_) => _submit() : null,
        ),
      ],
    );
  }
}
