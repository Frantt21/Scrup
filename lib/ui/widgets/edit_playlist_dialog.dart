import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../../core/track.dart';
import '../../data/database.dart';
import '../../l10n/generated/app_localizations.dart';
import '../../services/playlist_cover_store.dart';
import 'cover_image.dart';
import 'scrup_toasts.dart';

/// Resultado del diálogo (nombre, descripción y cambio de portada).
typedef EditPlaylistResult = ({
  String name,
  String? description,
  String? coverToCopy,
  String? coverUrl,
  bool removeCover,
});

/// Abre el diálogo de edición de playlist y aplica los cambios en la BD.
/// Devuelve la playlist actualizada, o `null` si se canceló o falló el guardado.
Future<Playlist?> showEditPlaylistDialog(
  BuildContext context, {
  required AppDatabase db,
  required Playlist playlist,
  required List<Track> tracks,
}) async {
  final l10n = AppLocalizations.of(context);
  final result = await showDialog<EditPlaylistResult>(
    context: context,
    builder: (_) => EditPlaylistDialog(playlist: playlist, tracks: tracks),
  );
  if (result == null) return null;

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

    if (context.mounted) {
      showScrupToast(l10n.playlistUpdated, kind: ScrupToastKind.success);
    }
    return await db.getPlaylist(playlist.id);
  } catch (_) {
    if (context.mounted) {
      showScrupToast(l10n.cantSaveChanges, kind: ScrupToastKind.error);
    }
    return null;
  }
}

/// Modal para editar una playlist: nombre, descripción y portada (desde
/// archivo, desde una canción de la playlist, o quitarla).
class EditPlaylistDialog extends StatefulWidget {
  final Playlist playlist;
  final List<Track> tracks;

  const EditPlaylistDialog({
    super.key,
    required this.playlist,
    required this.tracks,
  });

  @override
  State<EditPlaylistDialog> createState() => EditPlaylistDialogState();
}

class EditPlaylistDialogState extends State<EditPlaylistDialog> {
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
