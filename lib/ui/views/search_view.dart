import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/binaries.dart';
import '../../core/track.dart';
import '../../l10n/generated/app_localizations.dart';
import '../../services/player_service.dart';
import '../../services/search_history_store.dart';
import '../../services/search_service.dart';
import 'artist_detail_view.dart';
import '../playback.dart';
import '../playlist_actions.dart';
import '../widgets/artist_avatar.dart';
import '../widgets/player_bar.dart'
    show kPlayerClearance, kPlayerOverlayInset, mobileScrollClearance;
import '../widgets/segmented_pills.dart';
import '../widgets/track_tile.dart';

/// Filtro de resultados de búsqueda.
enum _SearchFilter { all, songs, artists }

/// Search view: searches songs on YouTube and lets you play them or add them to a playlist.
class SearchView extends StatefulWidget {
  /// External search query (launched from home). When it changes, the view runs the search and shows it. It is a [ValueNotifier] because the view consumes it (resets to null) to allow repeating an identical query.
  final ValueNotifier<String?>? searchRequest;

  /// Focus signal: when notified, the view focuses the search field (used when arriving at search from the header button).
  final ValueNotifier<int>? focusRequest;

  /// Return to home (no sidebar anymore).
  final VoidCallback? onBack;

  /// Open an artist detail. On mobile it is provided by AppShell: the screen is mounted INSIDE the shell (nav + miniplayer stay visible). If null (desktop), it is pushed as a full-screen route.
  final ValueChanged<YtmArtist>? onOpenArtist;

  const SearchView({
    super.key,
    this.searchRequest,
    this.focusRequest,
    this.onBack,
    this.onOpenArtist,
  });

  @override
  State<SearchView> createState() => _SearchViewState();
}

class _SearchViewState extends State<SearchView> {
  final _searchController = TextEditingController();
  final _scrollController = ScrollController();
  final _searchFocus = FocusNode();

  List<Track> _results = const [];

  /// Layout final de resultados: el artista buscado (o el mejor match) va
  /// PRIMERO, seguido de las canciones con el resto de artistas intercalados
  /// cada 3 filas. Elementos: YtmArtist | Track.
  List<Object> _items = const [];

  /// Avatares reales de canal (UC… → URL), resueltos en background por [_resolveArtistAvatars] tras pintar la lista. Mientras no llega, la fila muestra el placeholder genérico (nunca la portada de una canción, que era el "avatar random" de antes).
  final Map<String, String?> _artistAvatars = {};
  bool _searching = false;
  String? _error;
  bool _hasSearched = false;

  /// Historial persistente de búsquedas: chips bajo el campo; un toque repite la consulta. Cada búsqueda exitosa sube al frente.
  List<String> _history = const [];

  /// Filtro activo de resultados: Todos / Canciones / Artistas.
  _SearchFilter _filter = _SearchFilter.all;

  /// Pista en reproducción (para el indicador de "en reproducción").
  Track? _currentTrack;
  bool _playing = false;
  StreamSubscription<Track?>? _trackSub;
  StreamSubscription<bool>? _playingSub;
  Timer? _nullTrackTimer;

  /// Contador para descartar respuestas de búsquedas obsoletas.
  int _searchToken = 0;

  @override
  void initState() {
    super.initState();
    widget.searchRequest?.addListener(_onExternalSearch);
    widget.focusRequest?.addListener(_onFocusRequest);
    // En desktop el SearchView vive en el IndexedStack del shell: si llega
    // una señal de focus ANTES de montarse, el listener no estaba. Con un
    // valor > 0 pendiente (señal ya disparada), pide el foco en el primer
    // frame.
    if ((widget.focusRequest?.value ?? 0) > 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _searchFocus.requestFocus();
      });
    }
    if ((widget.searchRequest?.value ?? '').trim().isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _onExternalSearch();
      });
    }
    // Indicador de "en reproducción" en las filas de resultados
    final player = context.read<PlayerService>();
    _currentTrack = player.currentTrackValue;
    _playing = player.isPlaying;
    _trackSub = player.currentTrack.listen((t) {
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
    _playingSub = player.playing.listen((p) {
      if (!mounted) return;
      setState(() => _playing = p);
    });
    // Historial persistente: se muestra como chips en ambas plataformas.
    unawaited(
      context.read<SearchHistoryStore>().load().then((h) {
        if (mounted) setState(() => _history = h);
      }),
    );
  }

  void _onExternalSearch() {
    final q = widget.searchRequest?.value;
    if (q == null || q.trim().isEmpty) return;
    // Consumir la consulta (reset a null) para que una búsqueda idéntica
    // repetida desde el inicio vuelva a notificar.
    widget.searchRequest?.value = null;
    _searchController.text = q;
    _search(q);
  }

  /// Enfoca el campo de búsqueda (al llegar desde el botón del header).
  void _onFocusRequest() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _searchFocus.requestFocus();
    });
  }

  Future<void> _search(String query) async {
    final q = query.trim();
    if (q.isEmpty) return;
    FocusScope.of(context).unfocus();
    final token = ++_searchToken;
    setState(() {
      _searching = true;
      _error = null;
      _hasSearched = true;
    });
    try {
      // Una sola request: InnerTube (filtro de canciones). Los artistas se
      // DERIVAN de los resultados (cada fila trae el canal de su artista):
      // sin la request extra de la búsqueda general, la búsqueda vuelve a
      // su velocidad anterior (~0.3-1s en frío, instantánea con caché).
      final tracks = await context.read<SearchService>().search(q);
      if (!mounted || token != _searchToken) return; // búsqueda obsoleta
      final artistList = SearchService.deriveArtists(tracks, limit: 8);
      setState(() {
        _results = tracks;
        _items = _buildLayout(tracks, artistList, q);
        _searching = false;
      });
      // Historial: consulta exitosa al frente (persistente, dedupe).
      unawaited(
        context.read<SearchHistoryStore>().add(q).then((h) {
          if (mounted) setState(() => _history = h);
        }),
      );
      // Avatares en segundo plano: las canciones ya están en pantalla, la
      // cara del canal aparece cuando su request termina (UI no bloqueada).
      unawaited(_resolveArtistAvatars(artistList, token));
    } catch (e) {
      if (!mounted || token != _searchToken) return;
      setState(() {
        _results = const [];
        _items = const [];
        _error = e.toString();
      });
    } finally {
      if (mounted && token == _searchToken) {
        setState(() => _searching = false);
      }
    }
  }

  /// Avatares (disco, instantáneo) + revalidación en background: cuando un canal cambia su avatar, [onUpdated] repinta esa fila.
  Future<void> _resolveArtistAvatars(List<YtmArtist> artists, int token) async {
    final map = await context.read<SearchService>().resolveArtistAvatars(
      artists,
      onUpdated: (browseId, url) {
        if (!mounted || token != _searchToken) return;
        setState(() => _artistAvatars[browseId] = url);
      },
    );
    if (!mounted || token != _searchToken) return;
    setState(() => _artistAvatars.addAll(map));
  }

  @override
  void dispose() {
    widget.searchRequest?.removeListener(_onExternalSearch);
    widget.focusRequest?.removeListener(_onFocusRequest);
    _trackSub?.cancel();
    _playingSub?.cancel();
    _nullTrackTimer?.cancel();
    _searchController.dispose();
    _scrollController.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);

    final bool mobile = Binaries.isMobile;

    // Móvil: todo el espacio (sin cristal flotante ni clearance del player); desktop: cristal flotante con clearance.
    final Widget body = mobile
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header idéntico al de home: solo el título (sin botón —
              // el campo de búsqueda vive justo debajo). Misma caja de 40dp
              // que el delegate del resto de screens para alinear el texto.
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                child: SizedBox(
                  height: 40,
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          l10n.searchTitle,
                          style: theme.textTheme.headlineSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              // Historial como DROPDOWN: overlay anclado al campo.
              // Se despliega al enfocar el input y se cierra al
              // buscar o perder el foco (sin pills fijas).
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
                child: _HistoryDropdown(
                  controller: _searchController,
                  focusNode: _searchFocus,
                  history: _history,
                  searching: _searching,
                  onPick: (q) {
                    _searchController.text = q;
                    _search(q);
                  },
                ),
              ),
              Expanded(child: _buildBody(theme)),
            ],
          )
        : Container(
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
                  color: theme.colorScheme.surfaceContainerHighest.withValues(
                    alpha: 0.72,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 12, 24, 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // Sin botón atrás: home/back viven en la titlebar
                          // del shell (misma zona que playlist/recap). El
                          // título queda alineado con las demás screens.
                          Row(
                            children: [
                              Text(
                                l10n.searchTitle,
                                style: theme.textTheme.headlineSmall?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          // Historial como DROPDOWN (mismo widget que
                          // móvil): el campo vive DENTRO del dropdown (un
                          // solo input; antes había un TextField duplicado
                          // sobre el mismo controller/focus).
                          _HistoryDropdown(
                            controller: _searchController,
                            focusNode: _searchFocus,
                            history: _history,
                            searching: _searching,
                            onPick: (q) {
                              _searchController.text = q;
                              _search(q);
                            },
                          ),
                        ],
                      ),
                    ),

                    Expanded(child: _buildBody(theme)),
                  ],
                ),
              ),
            ),
          );

    return body;
  }

  Widget _buildBody(ThemeData theme) {
    final l10n = AppLocalizations.of(context);
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.error_rounded,
                size: 48,
                color: theme.colorScheme.error,
              ),
              const SizedBox(height: 12),
              Text(_error!, textAlign: TextAlign.center),
            ],
          ),
        ),
      );
    }

    if (!_hasSearched) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.music_note_rounded,
              size: 72,
              color: theme.colorScheme.primary.withValues(alpha: 0.4),
            ),
            const SizedBox(height: 16),
            Text(
              l10n.searchStartHint,
              style: theme.textTheme.bodyLarge?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      );
    }

    if (_results.isEmpty && !_searching) {
      return Center(
        child: Text(
          l10n.searchNoResults,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      );
    }

    // Pills de filtro (Todos/Canciones/Artistas) sobre la lista.
    return Column(
      children: [
        _buildFilterRow(theme, l10n),
        Expanded(child: _buildResultsList(theme)),
      ],
    );
  }

  /// Resultados según el filtro activo.
  List<Object> get _filteredItems => switch (_filter) {
    _SearchFilter.all => _items,
    _SearchFilter.songs => _items.whereType<Track>().toList(),
    _SearchFilter.artists => _items.whereType<YtmArtist>().toList(),
  };

  Widget _buildFilterRow(ThemeData theme, AppLocalizations l10n) {
    final songCount = _results.length;
    final artistCount = _items.whereType<YtmArtist>().length;
    final topPad = Binaries.isMobile ? 12.0 : 2.0;

    void select(_SearchFilter f) {
      if (_filter == f) return;
      setState(() => _filter = f);
      // Reset del scroll al cambiar de pestaña.
      if (_scrollController.hasClients) _scrollController.jumpTo(0);
    }

    // Desktop: MISMO grupo segmentado que los tabs de la biblioteca.
    if (Binaries.isDesktop) {
      return Padding(
        padding: EdgeInsets.fromLTRB(16, topPad, 16, 8),
        child: Align(
          alignment: Alignment.centerLeft,
          child: SegmentedPills<_SearchFilter>(
            selected: _filter,
            onChanged: select,
            items: [
              SegmentedPill(
                value: _SearchFilter.all,
                label: l10n.searchFilterAll,
              ),
              SegmentedPill(
                value: _SearchFilter.songs,
                label: l10n.searchFilterSongs,
                badge: '$songCount',
              ),
              SegmentedPill(
                value: _SearchFilter.artists,
                label: l10n.searchFilterArtists,
                badge: '$artistCount',
              ),
            ],
          ),
        ),
      );
    }

    Widget pill(_SearchFilter f, String label, int? count) {
      final selected = _filter == f;
      final fg = selected
          ? theme.colorScheme.onPrimary
          : theme.colorScheme.onSurfaceVariant;
      return Padding(
        padding: const EdgeInsets.only(right: 8),
        child: InkWell(
          onTap: () {
            if (_filter == f) return;
            setState(() => _filter = f);
            // Reset del scroll al cambiar de pestaña.
            if (_scrollController.hasClients) _scrollController.jumpTo(0);
          },
          borderRadius: BorderRadius.circular(20),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
            decoration: BoxDecoration(
              color: selected
                  ? theme.colorScheme.primary
                  : theme.colorScheme.onSurface.withValues(alpha: 0.07),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: fg,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (count != null) ...[
                  const SizedBox(width: 6),
                  Text(
                    '$count',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: fg.withValues(alpha: 0.75),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      );
    }

    // 16dp: alinea las pills con el borde del artwork de las filas
    // (8 del ListView + 8 interno del tile). Arriba: en desktop la caja de
    // vidrio ya da aire (2dp); en móvil el body va directo bajo el campo
    // de búsqueda → 12dp para que no queden pegadas.
    return Padding(
      padding: EdgeInsets.fromLTRB(16, topPad, 16, 8),
      child: Row(
        children: [
          pill(_SearchFilter.all, l10n.searchFilterAll, null),
          pill(_SearchFilter.songs, l10n.searchFilterSongs, songCount),
          pill(_SearchFilter.artists, l10n.searchFilterArtists, artistCount),
        ],
      ),
    );
  }

  Widget _buildResultsList(ThemeData theme) {
    return ListView.separated(
      controller: _scrollController,
      // MISMO ancho útil que las demás listas (playlist/top tracks): esas
      // listas no llevan padding horizontal propio — el inset 8 lo pone el
      // TrackTile interno — así los bordes de todas las filas quedan
      // alineados entre screens.
      padding: EdgeInsets.fromLTRB(
        8,
        8,
        8,
        Binaries.isMobile
            ? mobileScrollClearance(context)
            : kPlayerOverlayInset,
      ),
      itemCount: _filteredItems.length,
      separatorBuilder: (_, _) => const SizedBox(height: 4),
      itemBuilder: (context, i) {
        final item = _filteredItems[i];
        if (item is YtmArtist) {
          final artist = item;
          return _ArtistTile(
            artist: artist,
            avatarUrl: _artistAvatars[artist.browseId],
            onTap: () => _openArtist(artist),
          );
        }
        final track = item as Track;
        return TrackTile(
          track: track,
          onPlay: () => playTrack(context, track),
          onAddToPlaylist: () => showAddToPlaylistDialog(context, track),
          isCurrent: track.id == _currentTrack?.id,
          isPlaying: _playing,
        );
      },
    );
  }

  /// Orden de resultados: [artista buscado] → [3 canciones, otro artista,
  /// …] → [canciones restantes]. El destacado es el primero de
  /// deriveArtists SOLO si coincide exactamente con la query normalizada
  /// (búsqueda por nombre de canal); en texto libre no se reordena.
  List<Object> _buildLayout(
    List<Track> tracks,
    List<YtmArtist> artists,
    String query,
  ) {
    if (artists.isEmpty) return List<Object>.from(tracks);
    String norm(String s) => s
        .toLowerCase()
        .replaceAll(RegExp(r'[\p{M}]'), '')
        .replaceAll(RegExp(r'[^a-z0-9 ]'), '')
        .trim();
    final nq = norm(query);
    final first = artists.first;
    final isExact = nq.isNotEmpty && norm(first.name) == nq;
    final top = isExact ? first : null;
    final rest = isExact ? artists.skip(1).toList() : artists.toList();

    final items = <Object>[?top];
    var trackIdx = 0;
    var artistIdx = 0;
    while (trackIdx < tracks.length || artistIdx < rest.length) {
      for (var k = 0; k < 3 && trackIdx < tracks.length; k++) {
        items.add(tracks[trackIdx++]);
      }
      if (artistIdx < rest.length) items.add(rest[artistIdx++]);
    }
    return items;
  }

  /// Toca un artista → screen de detalle. En móvil el AppShell lo monta
  /// DENTRO del shell (nav + miniplayer presentes); en desktop, push de
  /// ruta a pantalla completa.
  void _openArtist(YtmArtist artist) {
    final cb = widget.onOpenArtist;
    if (cb != null) {
      cb(artist);
      return;
    }
    Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(builder: (_) => ArtistDetailView(artist: artist)),
    );
  }
}

/// Artist row: rounded square (SAME look as the covers) with the channel's REAL avatar when it arrives, person placeholder while it is missing.
class _ArtistTile extends StatelessWidget {
  const _ArtistTile({
    required this.artist,
    required this.onTap,
    this.avatarUrl,
  });

  final YtmArtist artist;
  final VoidCallback onTap;

  /// Avatar resuelto en background (o null mientras/no disponible).
  final String? avatarUrl;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);
    final thumb = avatarUrl;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        // MISMA geometría que TrackTile (h8/v6, thumb 56, gap 12): los
        // extremos de la fila quedan alineados con las canciones y el gap
        // artwork↔texto es el mismo.
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: SizedBox(
                width: 56,
                height: 56,
                child: ArtistAvatarImage(url: thumb, side: 56),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    artist.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    l10n.searchArtistsSection,
                    maxLines: 1,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            Icon(
              Icons.play_arrow_rounded,
              size: 24,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ],
        ),
      ),
    );
  }
}

/// Dropdown del historial de búsqueda: overlay anclado al campo que se
/// despliega al ENFOCAR el input y se cierra al buscar o perder el foco.
/// Sustituye a las pills fijas bajo el campo.
class _HistoryDropdown extends StatefulWidget {
  const _HistoryDropdown({
    required this.controller,
    required this.focusNode,
    required this.history,
    required this.searching,
    required this.onPick,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final List<String> history;
  final bool searching;
  final ValueChanged<String> onPick;

  @override
  State<_HistoryDropdown> createState() => _HistoryDropdownState();
}

class _HistoryDropdownState extends State<_HistoryDropdown> {
  final LayerLink _link = LayerLink();
  OverlayEntry? _entry;

  @override
  void initState() {
    super.initState();
    widget.focusNode.addListener(_onFocusChanged);
  }

  @override
  void didUpdateWidget(_HistoryDropdown old) {
    super.didUpdateWidget(old);
    // Historial nuevo (o búsqueda en curso): repinta el overlay abierto.
    if (_entry != null && mounted) setState(() {});
  }

  @override
  void dispose() {
    _removeOverlay();
    widget.focusNode.removeListener(_onFocusChanged);
    super.dispose();
  }

  void _onFocusChanged() {
    if (widget.focusNode.hasFocus) {
      _showOverlay();
    } else {
      _removeOverlay();
    }
  }

  void _showOverlay() {
    if (_entry != null) return;
    _entry = OverlayEntry(builder: (_) => _buildPanel());
    Overlay.of(context, rootOverlay: true).insert(_entry!);
  }

  void _removeOverlay() {
    _entry?.remove();
    _entry = null;
  }

  void _pick(String q) {
    widget.focusNode.unfocus();
    _removeOverlay();
    widget.onPick(q);
  }

  Widget _buildPanel() {
    final theme = Theme.of(context);
    final items = widget.history
        .where(
          (q) => q.toLowerCase().contains(
            widget.controller.text.trim().toLowerCase(),
          ),
        )
        .toList();
    if (items.isEmpty) return const SizedBox.shrink();
    return Stack(
      children: [
        // Scrim invisible: un toque fuera cierra el dropdown.
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              widget.focusNode.unfocus();
              _removeOverlay();
            },
          ),
        ),
        CompositedTransformFollower(
          link: _link,
          showWhenUnlinked: false,
          offset: const Offset(0, 8),
          targetAnchor: Alignment.bottomLeft,
          followerAnchor: Alignment.topLeft,
          child: LayoutBuilder(
            builder: (context, c) {
              // Ancho del panel = ancho del CAMPO (leaderSize): el panel
              // queda alineado al input, sin desbordar por el borde derecho.
              // Fallback al ancho disponible MENOS el padding derecho del
              // header (antes sumaba el izquierdo y se desbordaba).
              final double fieldWidth = _link.leaderSize?.width ?? 0;
              final double maxWidth = fieldWidth > 0
                  ? fieldWidth
                  : (c.biggest.width - 36).clamp(0.0, double.infinity);
              return ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: maxWidth.isFinite && maxWidth > 0
                      ? maxWidth
                      : double.infinity,
                  maxHeight: 280,
                ),
                child: Material(
                  elevation: 6,
                  borderRadius: BorderRadius.circular(14),
                  color: theme.colorScheme.surfaceContainerHigh,
                  child: ListView.builder(
                    shrinkWrap: true,
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    itemCount: items.length,
                    itemBuilder: (context, i) {
                      final q = items[i];
                      return ListTile(
                        dense: true,
                        leading: Icon(
                          Icons.history_rounded,
                          size: 20,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                        title: Text(
                          q,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        onTap: () => _pick(q),
                      );
                    },
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return CompositedTransformTarget(
      link: _link,
      child: TextField(
        controller: widget.controller,
        focusNode: widget.focusNode,
        onSubmitted: (q) {
          _removeOverlay();
          widget.onPick(q);
        },
        textInputAction: TextInputAction.search,
        decoration: InputDecoration(
          hintText: AppLocalizations.of(context).searchHint,
          prefixIcon: const Icon(Icons.search_rounded),
          suffixIcon: widget.searching
              ? const Padding(
                  padding: EdgeInsets.all(12),
                  child: SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                )
              : null,
          filled: true,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(28),
            borderSide: BorderSide.none,
          ),
          contentPadding: const EdgeInsets.symmetric(vertical: 12),
        ),
      ),
    );
  }
}
