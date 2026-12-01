import 'package:flutter/material.dart';

import '../../data/database.dart';
import '../../l10n/generated/app_localizations.dart';
import '../../services/audio_cache_service.dart';
import 'cover_image.dart';
import 'scrup_toasts.dart';

/// Diálogo de descargas de settings: tabs (pills) por playlist con el
/// espacio usado por las canciones descargadas de cada una, más la pestaña
/// "Todas". Cada fila se puede eliminar individualmente (con confirmación).
///
/// Abre AL INSTANTE (el constructor solo recibe servicios) y carga sus
/// datos dentro con spinner: la lista de archivos + backfill de metadata
/// nunca bloquea la apertura. La agrupación es por MEMBRESÍA (la canción
/// aparece en cada playlist que la contenga) y el borrado es del ARCHIVO
/// de caché — la pista sigue en la playlist y vuelve a descargarse al
/// reproducirla.
class DownloadsDialog extends StatefulWidget {
  const DownloadsDialog({super.key, required this.db, required this.cache});

  final AppDatabase db;
  final AudioCacheService cache;

  @override
  State<DownloadsDialog> createState() => _DownloadsDialogState();
}

class _DownloadsDialogState extends State<DownloadsDialog> {
  static const int _allTab = -1;
  int _selectedTabId = _allTab;


  Future<_TabsData>? _tabsFuture;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Arranca la carga la primera vez que hay Localizations/Theme disponibles
    // (en initState todavía no se puede leer AppLocalizations desde context).
    // Sin esto _tabsFuture queda null y el diálogo mostraba SIEMPRE vacío.
    if (_started) return;
    _started = true;
    _tabsFuture = _buildTabs();
  }

  void _reload() {
    // El trabajo async va FUERA del setState: si el callback devuelve un
    // Future, el assert del framework lanza antes de markNeedsBuild() y el
    // FutureBuilder nunca recibe el nuevo future (diálogo vacío eterno).
    final future = _buildTabs();
    setState(() {
      _tabsFuture = future;
    });
  }

  Future<void> _confirmAndDelete(CachedTrackFile file, String name) async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.delete),
        content: Text(l10n.deleteDownloadConfirm(name)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(l10n.delete),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await widget.cache.deleteCachedTrack(file.videoId);
    if (!mounted) return;
    showScrupToast(l10n.delete, kind: ScrupToastKind.success);
    _reload();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return AlertDialog(
      title: Text(l10n.downloadsDialogTitle),
      content: SizedBox(
        width: 520,
        height: 480,
        child: FutureBuilder<_TabsData>(
          future: _tabsFuture,
          builder: (context, snap) {
            // Un fallo de datos se muestra como lista vacía, nunca como
            // spinner eterno.
            final tabs = snap.data;
            if (tabs == null) {
              if (snap.hasError ||
                  snap.connectionState != ConnectionState.waiting) {
                return Center(
                  child: Text(
                    l10n.downloadsEmpty,
                    style: theme.textTheme.bodyMedium,
                  ),
                );
              }
              return const Center(
                child: SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              );
            }
            final active = tabs.byId[_selectedTabId] ?? tabs.all;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Selector de playlist con el MISMO estilo de campo y menú
                // que los dropdowns de Ajustes (idioma / playlist): radio
                // 14, superficie al 0.35, borde sutil y flecha en el acento.
                Builder(
                  builder: (fieldContext) => InkWell(
                    borderRadius: BorderRadius.circular(14),
                    mouseCursor: SystemMouseCursors.click,
                    focusColor: Colors.transparent,
                    hoverColor: Colors.white.withValues(alpha: 0.04),
                    onTap: () => _openTabMenu(fieldContext, tabs),
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(14),
                        color: theme.colorScheme.surfaceContainerHighest
                            .withValues(alpha: 0.35),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.06),
                        ),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${active.label} · ${_fmtBytes(active.totalBytes)}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodyLarge?.copyWith(
                                color: theme.colorScheme.onSurface,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Icon(
                            Icons.keyboard_arrow_down_rounded,
                            color: theme.colorScheme.primary,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                if (active.files.isEmpty)
                  Expanded(
                    child: Center(
                      child: Text(
                        l10n.downloadsEmpty,
                        style: theme.textTheme.bodyMedium,
                      ),
                    ),
                  )
                else
                  Expanded(
                    child: ListView.builder(
                      itemCount: active.files.length,
                      itemBuilder: (context, i) {
                        final file = active.files[i];
                        final meta = tabs.meta[file.videoId];
                        final title = (meta?.title.isNotEmpty ?? false)
                            ? meta!.title
                            : file.videoId;
                        return ListTile(
                          // ListTile sobre un DecoratedBox con color lanza
                          // el assert "ink splashes may be invisible" y el
                          // framework tumba el build: los datos cargados no
                          // se llegan a pintar ("se perdieron las
                          // descargas").
                          tileColor: Colors.transparent,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 4,
                          ),
                          leading: ClipRRect(
                            borderRadius: BorderRadius.circular(6),
                            child: SizedBox(
                              width: 44,
                              height: 44,
                              // `thumbnailUrl` es una URL remota
                              // (https://yt3…), no una ruta local: CoverImage
                              // la descarga y sirve desde el caché en disco
                              // (y su memo evita I/O por remount de fila).
                              child: CoverImage(
                                source: meta?.thumbnailUrl,
                                cacheWidth: 96,
                                fit: BoxFit.cover,
                                fallback: ColoredBox(
                                  color: theme
                                      .colorScheme
                                      .surfaceContainerHigh,
                                  child: Icon(
                                    Icons.music_note_rounded,
                                    size: 20,
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          title: Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: (meta?.artist.isEmpty ?? true)
                              ? null
                              : Text(
                                  meta!.artist,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                _fmtBytes(file.sizeBytes),
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                              IconButton(
                                icon: const Icon(
                                  Icons.delete_outline_rounded,
                                  size: 20,
                                ),
                                tooltip: l10n.delete,
                                onPressed: () => _confirmAndDelete(file, title),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                // Footer: nº de canciones y total de la pestaña activa.
                const SizedBox(height: 8),
                Text(
                  '${active.files.length} · ${_fmtBytes(active.totalBytes)}',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            );
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.close),
        ),
      ],
    );
  }

  /// Menú del selector de pestañas: mismo patrón que los dropdowns de
  /// Ajustes (showMenu anclado al campo, ancho y esquinas del propio campo).
  Future<void> _openTabMenu(BuildContext fieldContext, _TabsData tabs) async {
    final box = fieldContext.findRenderObject()! as RenderBox;
    final overlay =
        Overlay.of(fieldContext).context.findRenderObject()! as RenderBox;
    final width = box.size.width;
    final id = await showMenu<int>(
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
      constraints: BoxConstraints(
        minWidth: width,
        maxWidth: width,
        maxHeight: 380,
      ),
      clipBehavior: Clip.antiAlias,
      items: [
        for (final tab in tabs.list)
          PopupMenuItem<int>(
            value: tab.id,
            height: 44,
            child: Text(
              '${tab.label} · ${_fmtBytes(tab.totalBytes)}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
    );
    if (id == null || !mounted) return;
    setState(() => _selectedTabId = id);
  }

  Future<_TabsData> _buildTabs() async {
    final l10n = AppLocalizations.of(context);
    // Cada capa degrada por separado: si la DB falla, el diálogo igual
    // lista los archivos pelados (videoId + tamaño) en "Todas". Jamás
    // queda vacío con archivos en disco.
    List<CachedTrackFile>? files;
    Map<String, CachedTrackRow> meta = const {};
    List<Playlist> playlists = const [];
    final membership = <String, Set<int>>{};
    // Si la consulta de membresías falla no podemos distinguir caché de
    // descarga: en ese caso se muestra TODO el caché (degradación previa).
    var membershipKnown = false;
    try {
      files = await widget.cache.cachedTracks();
    } catch (e) {
      debugPrint('[downloads] cachedTracks falló: $e');
    }
    try {
      playlists = await widget.db.watchPlaylists().first;
      final allCached = await widget.db.allCachedTracks();
      meta = {for (final r in allCached) r.id: r};
      for (final pl in playlists) {
        final ids = await widget.db.playlistTrackIds(pl.id);
        for (final t in ids) {
          membership.putIfAbsent(t, () => {}).add(pl.id);
        }
      }
      membershipKnown = true;
    } catch (e) {
      debugPrint('[downloads] DB falló: $e');
    }
    // Descarga REAL = archivo en caché que además pertenece a alguna
    // playlist. El caché también guarda pistas sueltas reproducidas fuera de
    // playlists (prefetch/crossfade); esas NO son descargas y no se listan.
    final list = [
      for (final f in files ?? const <CachedTrackFile>[])
        if (!membershipKnown || membership.containsKey(f.videoId)) f,
    ];

    final all = _TabData(
      id: _allTab,
      label: l10n.downloadsAll,
      files: List.of(list),
    );

    // Una pestaña por playlist con al menos una canción descargada.
    final tabs = <_TabData>[all];
    final byId = {for (final t in list) t.videoId: t};
    for (final pl in playlists) {
      final plFiles = <CachedTrackFile>[];
      final seen = <String>{};
      for (final entry in membership.entries) {
        if (!entry.value.contains(pl.id)) continue;
        final f = byId[entry.key];
        if (f == null || !seen.add(f.videoId)) continue;
        plFiles.add(f);
      }
      if (plFiles.isEmpty) continue;
      tabs.add(_TabData(id: pl.id, label: pl.name, files: plFiles));
    }

    return _TabsData(list: tabs, all: all, meta: meta);
  }
}

class _TabsData {
  const _TabsData({
    required this.list,
    required this.all,
    required this.meta,
  });
  final List<_TabData> list;
  final _TabData all;
  final Map<String, CachedTrackRow> meta;

  Map<int, _TabData> get byId => {for (final t in list) t.id: t};
}

class _TabData {
  const _TabData({required this.id, required this.label, required this.files});
  final int id;
  final String label;
  final List<CachedTrackFile> files;
  int get totalBytes => files.fold(0, (sum, f) => sum + f.sizeBytes);
}

String _fmtBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
  if (bytes < 1024 * 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
  return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
}
