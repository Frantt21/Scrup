import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:drift/drift.dart' show OrderingTerm;

import '../../core/version.g.dart';
import '../../core/binaries.dart';
import '../../data/database.dart';
import '../../l10n/generated/app_localizations.dart';
import '../../services/artwork_palette_service.dart';
import '../../services/artwork_cache_service.dart';
import '../../services/audio_cache_service.dart';
import '../../services/auth_service.dart';
import '../../services/discord/discord_presence_service.dart';
import '../../services/palette_cache_store.dart';
import '../../services/search_service.dart';
import '../../services/player_service.dart';
import '../../services/settings_store.dart';
import '../locale_controller.dart';
import '../widgets/downloads_dialog.dart';
import '../widgets/equalizer_dialog.dart';
import '../widgets/player_bar.dart'
    show kPlayerClearance, mobileScrollClearance;
import '../widgets/scrup_toasts.dart';
import '../widgets/segmented_pills.dart';

/// Settings screen: a floating glass container (like the playlist detail) with three sections: language (i18n, persisted between sessions), cache (used size / clear), and about.
enum _SettingsCategory { general, playback, storage, shortcuts, account, about }

class SettingsView extends StatefulWidget {
  /// Resets the desktop panel widths (sidebar + queue) to their defaults.
  /// Wired from AppShell, which owns the live state.
  final Future<void> Function()? onResetPanelSizes;

  /// Busca actualizaciones manualmente al pulsar el botón de la sección
  /// "Acerca de". Lo cablea AppShell (dueño del chequeo y del diálogo).
  final Future<void> Function()? onCheckUpdates;

  const SettingsView({super.key, this.onResetPanelSizes, this.onCheckUpdates});

  @override
  State<SettingsView> createState() => _SettingsViewState();
}

class _SettingsViewState extends State<SettingsView> {
  _SettingsCategory _category = _SettingsCategory.general;
  CacheStats? _stats;
  bool _clearing = false;

  // ── Artwork palette recalculation ──────────────────────────────────────
  List<Playlist>? _playlists;
  Playlist? _selectedPlaylist;
  bool _recalculating = false;
  int _recalcDone = 0;
  int _recalcTotal = 0;

  /// Discord presence state (loaded from the store when opened).
  bool _discordEnabled = false;

  /// Karaoke mode (word-by-word sweep) for lyrics.
  bool _lyricsSweepEnabled = false;

  /// Skip silence (automatically skip silent gaps).
  bool _skipSilenceEnabled = true;

  /// Crossfade activado (segundos > 0).
  double _crossfadeSeconds = 0;

  /// Valor de la barra mientras se arrastra (commit en onChangeEnd).
  double? _crossfadeDrag;

  /// Límite del caché de audio en MiB (null = por defecto, 40 GiB).
  int? _cacheLimitMb;

  /// Opciones predefinidas del límite del caché (en MiB).
  static const List<int> _cacheLimitOptions = [
    512,
    1024,
    2048,
    5120,
    10240,
    20480,
    40960,
  ];

  /// Idiomas soportados: el nombre se muestra en el propio idioma (cada
  /// usuario lo reconoce aunque aún no lea la interfaz).
  ///
  /// IMPORTANTE: mantener en sync con los ARB de `lib/l10n/` — al agregar un
  /// idioma nuevo hay que crear su `app_xx.arb`, regenerar (`flutter
  /// gen-l10n`) y añadirlo aquí para que aparezca en el dropdown.
  static const List<_LocaleOption> _localeOptions = [
    _LocaleOption(Locale('es'), 'Español'),
    _LocaleOption(Locale('en'), 'English'),
    _LocaleOption(Locale('pt', 'BR'), 'Português (Brasil)'),
    _LocaleOption(Locale('ru'), 'Русский'),
    _LocaleOption(Locale('ja'), '日本語'),
    _LocaleOption(Locale('ko'), '한국어'),
    _LocaleOption(Locale('zh'), '中文'),
  ];

  @override
  void initState() {
    super.initState();
    _refreshStats();
    _loadDiscordPrefs();
    _loadPlayerPrefs();
    _loadCacheLimit();
    _loadPlaylists();
  }

  /// Carga las playlists (para el selector de recálculo de paletas).
  Future<void> _loadPlaylists() async {
    try {
      final db = context.read<AppDatabase>();
      final rows = await (db.select(
        db.playlists,
      )..orderBy([(p) => OrderingTerm.asc(p.name)])).get();
      if (!mounted) return;
      setState(() {
        _playlists = [
          for (final r in rows)
            Playlist(
              id: r.id,
              name: r.name,
              createdAt: r.createdAt,
              coverUrl: r.coverUrl,
              description: r.description,
              isFavorites: r.isFavorites,
            ),
        ];
        _selectedPlaylist ??= _playlists!.firstOrNull;
      });
    } catch (_) {}
  }

  /// Recalcula el trío (+ acento derivado) de cada portada distinta de la
  /// playlist seleccionada, con progreso visible.
  Future<void> _recalculatePalettes() async {
    final playlist = _selectedPlaylist;
    if (playlist == null || _recalculating) return;
    final db = context.read<AppDatabase>();
    final store = context.read<PaletteCacheStore>();
    setState(() {
      _recalculating = true;
      _recalcDone = 0;
      _recalcTotal = 0;
    });
    try {
      final urls = await db.distinctPlaylistArtworks(playlist.id);
      if (!mounted) return;
      setState(() => _recalcTotal = urls.length);
      var done = 0;
      for (final url in urls) {
        await ArtworkPaletteService.trioFor(
          url,
          store,
          force: true,
          artworkCache: context.read<ArtworkCacheService>(),
        );
        done++;
        if (mounted) setState(() => _recalcDone = done);
      }
    } catch (_) {
      // Best-effort: los fallos individuales ya se ignoran en el servicio.
    }
    if (mounted) setState(() => _recalculating = false);
  }

  /// Carga las preferencias del reproductor (karaoke + omitir silencios;
  /// best-effort).
  Future<void> _loadPlayerPrefs() async {
    try {
      final settings = context.read<SettingsStore>();
      final sweep = await settings.loadLyricsSweepEnabled();
      final skipSilence = await settings.loadSkipSilenceEnabled();
      final crossfade = await settings.loadCrossfade();
      if (!mounted) return;
      setState(() {
        _lyricsSweepEnabled = sweep;
        _skipSilenceEnabled = skipSilence;
        _crossfadeSeconds = crossfade;
      });
    } catch (_) {
      // La configuración nunca debe romper la vista.
    }
  }

  /// Carga el toggle de Discord guardado (best-effort).
  Future<void> _loadDiscordPrefs() async {
    try {
      final enabled = await context.read<SettingsStore>().loadDiscordEnabled();
      if (!mounted) return;
      setState(() => _discordEnabled = enabled);
    } catch (_) {
      // La configuración nunca debe romper la vista.
    }
  }

  Future<void> _loadCacheLimit() async {
    try {
      final mb = await context.read<SettingsStore>().loadCacheMaxSize();
      if (!mounted) return;
      setState(() => _cacheLimitMb = mb);
      // Aplicar el límite guardado al servicio de caché.
      if (mb != null) {
        context.read<AudioCacheService>().maxSizeBytes = mb * 1024 * 1024;
      }
    } catch (_) {}
  }

  Future<void> _setCacheLimit(int? mb) async {
    setState(() => _cacheLimitMb = mb);
    final settings = context.read<SettingsStore>();
    final cache = context.read<AudioCacheService>();
    await settings.saveCacheMaxSize(mb);
    cache.maxSizeBytes = mb != null
        ? mb * 1024 * 1024
        : AudioCacheService.defaultMaxSize;
    await _refreshStats();
  }

  String get _cacheLimitLabel {
    if (_cacheLimitMb == null) {
      return _fmtBytes(AudioCacheService.defaultMaxSize);
    }
    return _fmtBytes(_cacheLimitMb! * 1024 * 1024);
  }

  Future<void> _openCacheLimitMenu(BuildContext fieldContext) async {
    final box = fieldContext.findRenderObject()! as RenderBox;
    final overlay =
        Overlay.of(fieldContext).context.findRenderObject()! as RenderBox;
    final selected = await showMenu<int?>(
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
      constraints: const BoxConstraints(minWidth: 240, maxHeight: 380),
      clipBehavior: Clip.antiAlias,
      items: [
        for (final mb in _cacheLimitOptions)
          PopupMenuItem<int>(
            value: mb,
            child: Text(_fmtBytes(mb * 1024 * 1024)),
          ),
        const PopupMenuDivider(),
        const PopupMenuItem<int>(value: -1, child: Text('Sin límite')),
      ],
    );
    if (selected == null || !mounted) return;
    await _setCacheLimit(selected == -1 ? null : selected);
  }

  Future<void> _refreshStats() async {
    final stats = await context.read<AudioCacheService>().stats();
    if (!mounted) return;
    setState(() => _stats = stats);
  }

  Future<void> _clearCache() async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.confirmClearCacheTitle),
        content: Text(l10n.confirmClearCacheBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
              foregroundColor: Theme.of(ctx).colorScheme.onError,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(l10n.clearCache),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _clearing = true);
    try {
      await context.read<AudioCacheService>().clear();
      if (!mounted) return;
      showScrupToast(l10n.cacheCleared, kind: ScrupToastKind.success);
    } catch (_) {
      // En Windows, el reproductor puede tener un archivo en uso y el borrado
      // fallar a mitad: se avisa pero no se rompe nada.
      if (!mounted) return;
      showScrupToast(l10n.cantClearCache, kind: ScrupToastKind.error);
    } finally {
      if (mounted) setState(() => _clearing = false);
    }
    // Refrescar siempre: aunque falle, el estado real puede haber cambiado.
    await _refreshStats();
  }

  Future<void> _openCacheFolder() async {
    final cache = context.read<AudioCacheService>();
    final dir = await cache.cacheDir();
    final path = dir.path;
    if (defaultTargetPlatform == TargetPlatform.windows) {
      await Process.run('explorer', [path]);
    } else if (defaultTargetPlatform == TargetPlatform.linux) {
      await Process.run('xdg-open', [path]);
    } else if (defaultTargetPlatform == TargetPlatform.macOS) {
      await Process.run('open', [path]);
    }
  }

  /// Formatea bytes en una unidad legible (B/KB/MB/GB, base 1024).
  static String _fmtBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    const units = ['KB', 'MB', 'GB', 'TB'];
    var value = bytes.toDouble();
    var unit = 'B';
    for (final u in units) {
      value /= 1024;
      unit = u;
      if (value < 1024) break;
    }
    final decimals = value >= 100 ? 0 : 1;
    return '${value.toStringAsFixed(decimals)} $unit';
  }

  List<_SettingsCategory> _visibleCategories(bool mobile) => [
    _SettingsCategory.general,
    _SettingsCategory.playback,
    _SettingsCategory.storage,
    if (!mobile) _SettingsCategory.shortcuts,
    _SettingsCategory.account,
    _SettingsCategory.about,
  ];

  String _categoryLabel(AppLocalizations l10n, _SettingsCategory category) {
    switch (category) {
      case _SettingsCategory.general:
        return l10n.settingsGeneral;
      case _SettingsCategory.playback:
        return l10n.settingsPlayback;
      case _SettingsCategory.storage:
        return l10n.settingsStorage;
      case _SettingsCategory.shortcuts:
        return l10n.settingsShortcuts;
      case _SettingsCategory.account:
        return l10n.settingsAccount;
      case _SettingsCategory.about:
        return l10n.about;
    }
  }

  IconData _categoryIcon(_SettingsCategory category) {
    switch (category) {
      case _SettingsCategory.general:
        return Icons.tune_rounded;
      case _SettingsCategory.playback:
        return Icons.play_circle_outline_rounded;
      case _SettingsCategory.storage:
        return Icons.sd_storage_rounded;
      case _SettingsCategory.shortcuts:
        return Icons.keyboard_rounded;
      case _SettingsCategory.account:
        return Icons.account_circle_outlined;
      case _SettingsCategory.about:
        return Icons.info_outline_rounded;
    }
  }

  Widget _buildSideNav(
    ThemeData theme,
    AppLocalizations l10n,
    List<_SettingsCategory> categories, {
    required bool compact,
  }) {
    return SizedBox(
      width: compact ? 84 : 196,
      child: SingleChildScrollView(
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 6 : 10,
          vertical: compact ? 6 : 16,
        ),
        child: Column(
          children: [
            for (final category in categories)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: _SettingsNavItem(
                  icon: _categoryIcon(category),
                  label: _categoryLabel(l10n, category),
                  selected: _category == category,
                  compact: compact,
                  onTap: () => setState(() => _category = category),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildCategoryScroll(
    ThemeData theme,
    bool mobile, {
    double? bottomPadding,
  }) {
    final l10n = AppLocalizations.of(context);
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        mobile ? 16 : 24,
        mobile ? 8 : 20,
        mobile ? 16 : 24,
        bottomPadding ?? 24,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!mobile)
            Text(
              l10n.settings,
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
          if (!mobile) const SizedBox(height: 20),
          ..._buildCategoryContent(theme, l10n, mobile),
        ],
      ),
    );
  }

  List<Widget> _buildCategoryContent(
    ThemeData theme,
    AppLocalizations l10n,
    bool mobile,
  ) {
    switch (_category) {
      case _SettingsCategory.general:
        return [
          _buildLanguageSection(theme),
          if (!mobile) ...[
            const SizedBox(height: 16),
            _buildDiscordSection(theme),
            const SizedBox(height: 16),
            _buildInterfaceSection(theme),
          ],
        ];
      case _SettingsCategory.playback:
        return [_buildPlayerSection(theme)];
      case _SettingsCategory.storage:
        return [_buildCacheSection(theme)];
      case _SettingsCategory.shortcuts:
        return [_buildShortcutsSection(theme)];
      case _SettingsCategory.account:
        return [_buildAccountSection(theme)];
      case _SettingsCategory.about:
        return [_buildAboutSection(theme)];
    }
  }

  Future<void> _openMobileDrawer(List<_SettingsCategory> categories) async {
    final width = (MediaQuery.sizeOf(context).width * 0.78).clamp(260.0, 320.0);
    final selected = await showGeneralDialog<_SettingsCategory>(
      context: context,
      barrierDismissible: true,
      barrierLabel: MaterialLocalizations.of(context).drawerLabel,
      barrierColor: Colors.black.withValues(alpha: 0.55),
      transitionDuration: const Duration(milliseconds: 240),
      pageBuilder: (dialogContext, _, _) {
        final dTheme = Theme.of(dialogContext);
        final dL10n = AppLocalizations.of(dialogContext);
        final dCs = dTheme.colorScheme;
        return Align(
          alignment: Alignment.centerLeft,
          child: SizedBox(
            width: width,
            height: MediaQuery.sizeOf(dialogContext).height,
            child: Material(
              color: Colors.black,
              clipBehavior: Clip.antiAlias,
              shape: const RoundedRectangleBorder(
                borderRadius: BorderRadius.horizontal(
                  right: Radius.circular(22),
                ),
              ),
              child: SafeArea(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
                      child: Row(
                        children: [
                          Icon(Icons.settings_rounded, color: dCs.primary),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              dL10n.settings,
                              style: dTheme.textTheme.titleLarge?.copyWith(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: ListView(
                        padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
                        children: [
                          for (final category in categories)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 4),
                              child: _SettingsNavItem(
                                icon: _categoryIcon(category),
                                label: _categoryLabel(dL10n, category),
                                selected: _category == category,
                                compact: false,
                                onTap: () =>
                                    Navigator.of(dialogContext).pop(category),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
      transitionBuilder: (context, animation, secondaryAnimation, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        );
        return SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(-1, 0),
            end: Offset.zero,
          ).animate(curved),
          child: child,
        );
      },
    );
    if (!mounted || selected == null || selected == _category) return;
    setState(() => _category = selected);
  }

  Widget _buildMobileSettings(
    ThemeData theme,
    AppLocalizations l10n,
    List<_SettingsCategory> categories,
  ) {
    final cs = theme.colorScheme;
    final topInset = MediaQuery.paddingOf(context).top;
    return Material(
      color: Colors.transparent,
      child: Column(
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(8, topInset + 10, 16, 8),
            child: Row(
              children: [
                IconButton(
                  onPressed: () => unawaited(_openMobileDrawer(categories)),
                  icon: const Icon(Icons.menu_rounded),
                  iconSize: 26,
                  tooltip: MaterialLocalizations.of(context).showMenuTooltip,
                  visualDensity: VisualDensity.compact,
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        l10n.settings,
                        style: theme.textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        _categoryLabel(l10n, _category),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: _buildCategoryScroll(
              theme,
              true,
              bottomPadding: mobileScrollClearance(context) + 8,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);
    final bool mobile = Binaries.isMobile;
    final categories = _visibleCategories(mobile);
    if (!categories.contains(_category)) {
      _category = categories.first;
    }

    if (mobile) return _buildMobileSettings(theme, l10n, categories);

    final Widget body = Material(
      color: Colors.transparent,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildSideNav(theme, l10n, categories, compact: false),
          Expanded(child: _buildCategoryScroll(theme, mobile)),
        ],
      ),
    );

    return SizedBox.expand(
      child: Container(
        // Margen flotante + sombra exterior (fuera del clip). Top 12 =
        // alineado con el sidebar; bottom = kPlayerClearance para que el
        // contenedor termine POR ENCIMA del player con el MISMO hueco (12)
        // que lo separa del sidebar y del borde derecho (espaciado uniforme).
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
              // Plano: la MISMA receta del sidebar (un único tono oscuro),
              // sin tinte del acento — el degradado con acento queda solo para
              // el player.
              color: theme.colorScheme.surfaceContainerHighest.withValues(
                alpha: 0.72,
              ),
            ),
            child: body,
          ),
        ),
      ),
    );
  }

  /// Idioma: selector con todos los idiomas soportados (nombre mostrado en
  /// su propio idioma; persistido entre sesiones).
  Widget _buildLanguageSection(ThemeData theme) {
    final l10n = AppLocalizations.of(context);
    final controller = context.watch<LocaleController>();
    return _SectionCard(
      icon: Icons.language_rounded,
      title: l10n.language,
      // Campo compacto RECTANGULAR (no ocupa todo el ancho de la tarjeta ni
      // es una píldora larga y fina): ancho fijo de 240px y el mismo radio de
      // esquinas redondeadas (14) que usan las tarjetas de sección. Abre un
      // menú propio vía showMenu en vez de un DropdownButton: así el hover
      // de los items queda full-bleed (el DropdownButton mete 8px fijos de
      // padding en su menú) y el campo no conserva el brillo de focus.
      child: Align(
        alignment: Alignment.centerLeft,
        child: Builder(
          // Semantics: el campo sustituye al DropdownButton, así que se le
          // da el rol de botón y el idioma activo como label accesible.
          builder: (fieldContext) => Semantics(
            button: true,
            label: _localeLabel(controller.locale),
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              mouseCursor: SystemMouseCursors.click,
              // Sin brillo de focus persistente tras abrir el menú; el hover
              // es un destello sutil acorde al cristal.
              focusColor: Colors.transparent,
              hoverColor: Colors.white.withValues(alpha: 0.04),
              onTap: () => _openLanguageMenu(fieldContext),
              child: Container(
                width: Binaries.isMobile ? double.infinity : 240,
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  color: theme.colorScheme.surfaceContainerHighest.withValues(
                    alpha: 0.35,
                  ),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.06),
                  ),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        _localeLabel(controller.locale),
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
        ),
      ),
    );
  }

  /// Abre el menú de idiomas ALINEADO con el campo (anclado a su rectángulo,
  /// con el mismo ancho) y con los mismos items full-bleed que los context
  /// menus: menuPadding cero + clip antiAlias para las esquinas redondeadas.
  Future<void> _openLanguageMenu(BuildContext fieldContext) async {
    final controller = context.read<LocaleController>();
    final box = fieldContext.findRenderObject()! as RenderBox;
    final overlay =
        Overlay.of(fieldContext).context.findRenderObject()! as RenderBox;
    final locale = await showMenu<Locale>(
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
      // Mismo ancho que el campo y altura tope para que, si en el futuro
      // hay más idiomas de los que caben, el menú haga scroll (con showMenu
      // sin maxHeight crecería hasta desbordar la ventana).
      constraints: const BoxConstraints(minWidth: 240, maxHeight: 380),
      clipBehavior: Clip.antiAlias,
      items: [
        for (final option in _localeOptions)
          PopupMenuItem<Locale>(
            value: option.locale,
            child: Text(option.label),
          ),
      ],
    );
    if (locale == null || !mounted) return;
    final settings = context.read<SettingsStore>();
    unawaited(controller.setLocale(locale, settings));
  }

  /// Nombre mostrado del idioma activo (para el campo del selector).
  String _localeLabel(Locale locale) {
    for (final option in _localeOptions) {
      if (option.locale == locale) return option.label;
    }
    return locale.toString();
  }

  /// Discord: activa la presencia de Rich Presence. El id de aplicación de
  /// Scrup está embebido en el cliente: funciona de fábrica, solo hay que
  /// tener Discord abierto y darle al interruptor.
  Widget _buildDiscordSection(ThemeData theme) {
    // Discord Rich Presence is desktop-only (local IPC over named pipes /
    // XDG_RUNTIME_DIR sockets); not available on mobile.
    if (!Binaries.isDesktop) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context);
    final service = context.read<DiscordPresenceService>();

    return _SectionCard(
      icon: Icons.headphones_rounded,
      title: l10n.discordPresence,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            tileColor: Colors.transparent,
            title: SizedBox(
              width: Binaries.isMobile ? null : 240,
              child: Text(
                l10n.discordEnabled,
                style: theme.textTheme.bodyLarge?.copyWith(
                  color: theme.colorScheme.onSurface,
                ),
              ),
            ),
            value: _discordEnabled,
            onChanged: (value) async {
              setState(() => _discordEnabled = value);
              await service.setEnabled(value);
            },
          ),
          Padding(
            padding: EdgeInsets.only(top: 8, left: Binaries.isMobile ? 0 : 16),
            child: ValueListenableBuilder<bool>(
              valueListenable: service.connected,
              builder: (context, connected, _) => Row(
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: connected
                          ? theme.colorScheme.tertiary
                          : theme.colorScheme.surfaceContainerHighest,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    connected ? 'Conectado' : 'Desconectado',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: connected
                          ? theme.colorScheme.tertiary
                          : theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Lyrics: modo karaoke (sweep palabra por palabra).
  Widget _buildPlayerSection(ThemeData theme) {
    final l10n = AppLocalizations.of(context);
    final settings = context.read<SettingsStore>();
    final player = context.read<PlayerService>();

    return _SectionCard(
      icon: Icons.music_note_rounded,
      title: l10n.player,
      child: Column(
        children: [
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(
              Icons.graphic_eq_rounded,
              color: theme.colorScheme.primary,
            ),
            title: Text(
              l10n.equalizer,
              style: theme.textTheme.bodyLarge?.copyWith(
                color: theme.colorScheme.onSurface,
              ),
            ),
            subtitle: Text(
              l10n.equalizerHint,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            trailing: Icon(
              Icons.chevron_right_rounded,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            onTap: () => showEqualizerDialog(context),
          ),
          const Divider(height: 1),
          // CROSSFADE: interruptor + barra de segundos (0-12, pasos de 1s;
          // el fundido real es continuo aunque el ajuste vaya a enteros).
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            tileColor: Colors.transparent,
            title: SizedBox(
              width: Binaries.isMobile ? null : 240,
              child: Text(
                l10n.crossfade,
                style: theme.textTheme.bodyLarge?.copyWith(
                  color: theme.colorScheme.onSurface,
                ),
              ),
            ),
            subtitle: Text(
              l10n.crossfadeHint,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            value: _crossfadeSeconds > 0,
            onChanged: (value) async {
              setState(() {
                _crossfadeDrag = null;
                _crossfadeSeconds = value ? 4 : 0;
              });
              await player.setCrossfade(_crossfadeSeconds);
            },
          ),
          if (_crossfadeSeconds > 0)
            Row(
              children: [
                Expanded(
                  child: Slider(
                    // El valor mostrado prioriza el arrastre en vivo.
                    value: (_crossfadeDrag ?? _crossfadeSeconds).clamp(1, 12),
                    min: 1,
                    max: 12,
                    divisions: 11,
                    label:
                        '${(_crossfadeDrag ?? _crossfadeSeconds).toStringAsFixed(0)}s',
                    onChanged: (v) => setState(() => _crossfadeDrag = v),
                    onChangeEnd: (v) async {
                      setState(() {
                        _crossfadeDrag = null;
                        _crossfadeSeconds = v;
                      });
                      await player.setCrossfade(v);
                    },
                  ),
                ),
                SizedBox(
                  width: 40,
                  child: Text(
                    '${(_crossfadeDrag ?? _crossfadeSeconds).toStringAsFixed(0)}s',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                    textAlign: TextAlign.end,
                  ),
                ),
              ],
            ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            tileColor: Colors.transparent,
            title: SizedBox(
              width: Binaries.isMobile ? null : 240,
              child: Text(
                l10n.karaokeSweep,
                style: theme.textTheme.bodyLarge?.copyWith(
                  color: theme.colorScheme.onSurface,
                ),
              ),
            ),
            subtitle: Text(
              l10n.karaokeSweepHint,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            value: _lyricsSweepEnabled,
            onChanged: (value) async {
              setState(() => _lyricsSweepEnabled = value);
              await settings.setLyricsSweepEnabled(value);
            },
          ),
          // Silence-skip analyzes the local file with an ffmpeg subprocess
          // (desktop only; no ffmpeg toolchain on mobile).
          if (Binaries.isDesktop)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              tileColor: Colors.transparent,
              title: SizedBox(
                width: Binaries.isMobile ? null : 240,
                child: Text(
                  l10n.skipSilence,
                  style: theme.textTheme.bodyLarge?.copyWith(
                    color: theme.colorScheme.onSurface,
                  ),
                ),
              ),
              subtitle: Text(
                l10n.skipSilenceHint,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              value: _skipSilenceEnabled,
              onChanged: (value) async {
                setState(() => _skipSilenceEnabled = value);
                await settings.setSkipSilenceEnabled(value);
              },
            ),
        ],
      ),
    );
  }

  /// Caché: tamaño usado (del límite) + nº de archivos + vaciar.
  Widget _buildCacheSection(ThemeData theme) {
    final l10n = AppLocalizations.of(context);
    final cache = context.read<AudioCacheService>();
    final stats = _stats;
    final muted = theme.colorScheme.onSurfaceVariant;

    // Search metadata caches (queries + artist profiles). Both live inside
    // SearchService (not registered as standalone providers), so read them
    // through it. entryCount is an in-memory getter, cheap.
    final searchCache = context.read<SearchService>().cache;

    return _SectionCard(
      icon: Icons.sd_storage_rounded,
      title: l10n.cache,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 4),
          Row(
            children: [
              if (stats == null)
                const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              else ...[
                Text(
                  l10n.cacheUsed(
                    _fmtBytes(stats.bytes),
                    _fmtBytes(cache.maxSizeBytes),
                  ),
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '· ${l10n.cacheFiles(stats.fileCount)}',
                  style: theme.textTheme.bodySmall?.copyWith(color: muted),
                ),
              ],
            ],
          ),
          // Search metadata caches: queries cached by SearchCacheStore and
          // artist profiles (one JSON per channel, 24h TTL).
          const SizedBox(height: 6),
          Text(
            l10n.searchCacheInfo(searchCache?.entryCount ?? 0),
            style: theme.textTheme.bodySmall?.copyWith(color: muted),
          ),
          const SizedBox(height: 14),
          // Límite del caché: selector con presets.
          Text(
            l10n.cacheLimit,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 8),
          Builder(
            builder: (fieldContext) => InkWell(
              borderRadius: BorderRadius.circular(14),
              mouseCursor: SystemMouseCursors.click,
              focusColor: Colors.transparent,
              hoverColor: Colors.white.withValues(alpha: 0.04),
              onTap: () => _openCacheLimitMenu(fieldContext),
              child: Container(
                width: Binaries.isMobile ? double.infinity : 240,
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  color: theme.colorScheme.surfaceContainerHighest.withValues(
                    alpha: 0.35,
                  ),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.06),
                  ),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        _cacheLimitLabel,
                        style: theme.textTheme.bodyLarge?.copyWith(
                          color: theme.colorScheme.onSurface,
                        ),
                      ),
                    ),
                    Icon(
                      Icons.keyboard_arrow_down_rounded,
                      color: theme.colorScheme.primary,
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              FilledButton.icon(
                onPressed: _refreshStats,
                style: FilledButton.styleFrom().copyWith(
                  mouseCursor: WidgetStateProperty.all(
                    SystemMouseCursors.click,
                  ),
                ),
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: Text(l10n.refresh),
              ),
              // Open folder: desktop only (Android cannot browse app dirs).
              if (Binaries.isDesktop)
                FilledButton.icon(
                  onPressed: _openCacheFolder,
                  style: FilledButton.styleFrom().copyWith(
                    mouseCursor: WidgetStateProperty.all(
                      SystemMouseCursors.click,
                    ),
                  ),
                  icon: const Icon(Icons.folder_open_rounded, size: 18),
                  label: Text(l10n.openFolder),
                ),
              // Inspección y limpieza fina: descargas por playlist (tabs).
              FilledButton.icon(
                onPressed: _openDownloadsDialog,
                style: FilledButton.styleFrom().copyWith(
                  mouseCursor: WidgetStateProperty.all(
                    SystemMouseCursors.click,
                  ),
                ),
                icon: const Icon(Icons.library_music_rounded, size: 18),
                label: Text(l10n.downloadsDialogTitle),
              ),
              FilledButton.icon(
                onPressed: _clearing ? null : _clearCache,
                style:
                    FilledButton.styleFrom(
                      backgroundColor: theme.colorScheme.error,
                      foregroundColor: theme.colorScheme.onError,
                    ).copyWith(
                      mouseCursor: WidgetStateProperty.all(
                        SystemMouseCursors.click,
                      ),
                    ),
                icon: _clearing
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.delete_sweep_rounded, size: 18),
                label: Text(l10n.clearCache),
              ),
            ],
          ),
          const SizedBox(height: 28),
          // Colores de portadas (mismo dominio de caché): trío fullscreen
          // + acento derivado, con recálculo manual por playlist.
          ..._buildPaletteControls(theme),
        ],
      ),
    );
  }

  /// Acerca de: nombre y versión de la app.
  /// Controles de PALETAS (embebidos en la card de caché): cuántas
  /// portadas tienen colores calculados (trío fullscreen + acento derivado)
  /// y recálculo manual por playlist con progreso.
  List<Widget> _buildPaletteControls(ThemeData theme) {
    final l10n = AppLocalizations.of(context);
    final db = context.read<AppDatabase>();
    final muted = theme.colorScheme.onSurfaceVariant;

    return [
      Row(
        children: [
          const Icon(Icons.palette_rounded, size: 20),
          const SizedBox(width: 8),
          Text(
            l10n.paletteCacheTitle,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
      const SizedBox(height: 6),
      Text(
        l10n.paletteCacheHint,
        style: theme.textTheme.bodySmall?.copyWith(color: muted),
      ),
      const SizedBox(height: 14),
      FutureBuilder<int>(
        future: db.allPalettes().then((r) => r.length),
        builder: (context, snap) {
          final n = snap.data;
          return Text(
            n == null ? '…' : l10n.paletteCacheEntries(n),
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          );
        },
      ),
      const SizedBox(height: 14),
      // Desktop: mismo campo fijo de 240px que los otros dropdowns (idioma,
      // límite de caché). Móvil: llena el ancho junto al botón de recálculo.
      Row(
        children: [
          if (Binaries.isMobile)
            Expanded(child: _paletteSelectorField(theme))
          else
            _paletteSelectorField(theme),
          const SizedBox(width: 10),
          FilledButton.icon(
            onPressed: (_recalculating || _selectedPlaylist == null)
                ? null
                : _recalculatePalettes,
            style: FilledButton.styleFrom().copyWith(
              mouseCursor: WidgetStateProperty.all(SystemMouseCursors.click),
            ),
            icon: _recalculating
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.refresh_rounded, size: 18),
            label: Text(l10n.paletteRecalc),
          ),
        ],
      ),
      if (_recalculating) ...[
        const SizedBox(height: 12),
        LinearProgressIndicator(
          value: _recalcTotal == 0 ? null : _recalcDone / _recalcTotal,
          minHeight: 6,
          borderRadius: BorderRadius.circular(3),
        ),
        const SizedBox(height: 6),
        Text(
          '$_recalcDone / $_recalcTotal',
          style: theme.textTheme.bodySmall?.copyWith(color: muted),
        ),
      ],
    ];
  }

  /// Interface (desktop): resizable panel widths. The reset button asks the
  /// shell to restore sidebar + queue to their defaults and clears the
  /// persisted values so the next session starts clean too.
  Widget _buildInterfaceSection(ThemeData theme) {
    final l10n = AppLocalizations.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final settings = context.read<SettingsStore>();
    return _SectionCard(
      icon: Icons.space_dashboard_rounded,
      title: l10n.interfaceSection,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.fullscreenBackdrop,
            style: theme.textTheme.bodyLarge?.copyWith(
              color: theme.colorScheme.onSurface,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            l10n.fullscreenBackdropHint,
            style: theme.textTheme.bodySmall?.copyWith(color: muted),
          ),
          const SizedBox(height: 10),
          ValueListenableBuilder<FullscreenBackdropStyle>(
            valueListenable: settings.fullscreenBackdropStyle,
            builder: (context, style, _) => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SegmentedPills<FullscreenBackdropStyle>(
                  selected: style,
                  onChanged: (value) =>
                      unawaited(settings.setFullscreenBackdropStyle(value)),
                  items: [
                    SegmentedPill(
                      value: FullscreenBackdropStyle.liquid,
                      label: l10n.fullscreenBackdropLiquid,
                    ),
                    SegmentedPill(
                      value: FullscreenBackdropStyle.spectrum,
                      label: l10n.fullscreenBackdropSpectrum,
                    ),
                    SegmentedPill(
                      value: FullscreenBackdropStyle.nowPlaying,
                      label: l10n.fullscreenBackdropNowPlaying,
                    ),
                  ],
                ),
                if (style == FullscreenBackdropStyle.spectrum) ...[
                  const SizedBox(height: 14),
                  Text(
                    l10n.fullscreenSpectrumStyle,
                    style: theme.textTheme.bodyLarge?.copyWith(
                      color: theme.colorScheme.onSurface,
                    ),
                  ),
                  const SizedBox(height: 10),
                  ValueListenableBuilder<FullscreenSpectrumStyle>(
                    valueListenable: settings.fullscreenSpectrumStyle,
                    builder: (context, spectrumStyle, _) =>
                        SegmentedPills<FullscreenSpectrumStyle>(
                          selected: spectrumStyle,
                          onChanged: (value) => unawaited(
                            settings.setFullscreenSpectrumStyle(value),
                          ),
                          items: [
                            SegmentedPill(
                              value: FullscreenSpectrumStyle.classic,
                              label: l10n.fullscreenSpectrumClassic,
                            ),
                            SegmentedPill(
                              value: FullscreenSpectrumStyle.blocks,
                              label: l10n.fullscreenSpectrumBlocks,
                            ),
                          ],
                        ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: Text(
                  l10n.resetPanelSizesHint,
                  style: theme.textTheme.bodySmall?.copyWith(color: muted),
                ),
              ),
              const SizedBox(width: 12),
              OutlinedButton.icon(
                onPressed: widget.onResetPanelSizes,
                style: OutlinedButton.styleFrom().copyWith(
                  mouseCursor: WidgetStateProperty.all(
                    SystemMouseCursors.click,
                  ),
                ),
                icon: const Icon(Icons.restart_alt_rounded, size: 18),
                label: Text(l10n.resetPanelSizes),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// Diálogo de descargas: tabs por playlist (pills) con el espacio usado
  /// por las canciones descargadas de cada una, y pestaña "Todas" con el
  /// total. Cada fila se puede eliminar individualmente (confirma antes).
  Future<void> _openDownloadsDialog() async {
    if (!mounted) return;
    final cache = context.read<AudioCacheService>();
    final db = context.read<AppDatabase>();
    await showDialog<void>(
      context: context,
      builder: (_) => DownloadsDialog(db: db, cache: cache),
    );
    if (!mounted) return;
    // Al cerrar: refresca el tamaño total de la sección por si se borró algo.
    unawaited(_refreshStats());
  }

  /// Campo del selector de playlist: mismo estilo y ancho (240px en desktop,
  /// full width en móvil) que los dropdowns de idioma y límite de caché.
  Widget _paletteSelectorField(ThemeData theme) {
    return Builder(
      builder: (fieldContext) => InkWell(
        borderRadius: BorderRadius.circular(14),
        mouseCursor: SystemMouseCursors.click,
        focusColor: Colors.transparent,
        hoverColor: Colors.white.withValues(alpha: 0.04),
        onTap: _recalculating ? null : () => _openPlaylistMenu(fieldContext),
        child: Container(
          width: Binaries.isMobile ? double.infinity : 240,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            color: theme.colorScheme.surfaceContainerHighest.withValues(
              alpha: 0.35,
            ),
            border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  _selectedPlaylist?.name ?? '—',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyLarge?.copyWith(
                    color: theme.colorScheme.onSurface,
                  ),
                ),
              ),
              Icon(
                Icons.keyboard_arrow_down_rounded,
                color: theme.colorScheme.primary,
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Menú del selector de playlist (mismo patrón que el de idioma).
  Future<void> _openPlaylistMenu(BuildContext fieldContext) async {
    final box = fieldContext.findRenderObject()! as RenderBox;
    final overlay =
        Overlay.of(fieldContext).context.findRenderObject()! as RenderBox;
    final playlist = await showMenu<Playlist>(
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
      constraints: const BoxConstraints(minWidth: 240, maxHeight: 380),
      clipBehavior: Clip.antiAlias,
      items: [
        for (final p in _playlists ?? const <Playlist>[])
          PopupMenuItem<Playlist>(
            value: p,
            height: 44,
            child: Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
      ],
    );
    if (playlist == null || !mounted) return;
    setState(() => _selectedPlaylist = playlist);
  }

  Widget _buildShortcutsSection(ThemeData theme) {
    final l10n = AppLocalizations.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;

    final labels = <String, String>{
      '_playPause': l10n.shortcutPlayPause,
      '_next': l10n.shortcutNext,
      '_previous': l10n.shortcutPrevious,
      '_seekForward': l10n.shortcutSeekForward,
      '_seekBackward': l10n.shortcutSeekBackward,
      '_volumeUp': l10n.shortcutVolumeUp,
      '_volumeDown': l10n.shortcutVolumeDown,
      '_mute': l10n.shortcutMute,
      '_toggleLyrics': l10n.shortcutToggleLyrics,
      '_toggleQueue': l10n.shortcutToggleQueue,
      '_toggleSettings': l10n.shortcutToggleSettings,
      '_closePanel': l10n.shortcutClosePanel,
      '_fullscreen': l10n.shortcutFullscreen,
      '_toggleShuffle': l10n.shortcutToggleShuffle,
      '_toggleRepeat': l10n.shortcutToggleRepeat,
      '_toggleRadio': l10n.shortcutToggleRadio,
      '_toggleFavorite': l10n.shortcutToggleFavorite,
      '_mouseBack': l10n.shortcutMouseBack,
      '_mouseForward': l10n.shortcutMouseForward,
    };

    // Categorías con sus atajos.
    final categories = <(String, List<(String, String)>)>[
      (
        l10n.shortcutCategoryPlayback,
        [
          ('Space', '_playPause'),
          ('N', '_next'),
          ('P', '_previous'),
          ('→', '_seekForward'),
          ('←', '_seekBackward'),
          ('🖱️ ⏴', '_mouseBack'),
          ('🖱️ ⏵', '_mouseForward'),
          ('F', '_toggleFavorite'),
        ],
      ),
      (
        l10n.shortcutCategoryVolume,
        [('↑', '_volumeUp'), ('↓', '_volumeDown'), ('M', '_mute')],
      ),
      (
        l10n.shortcutCategoryNavigation,
        [
          ('L', '_toggleLyrics'),
          ('Q', '_toggleQueue'),
          (',', '_toggleSettings'),
          ('Esc', '_closePanel'),
          ('F11', '_fullscreen'),
        ],
      ),
      (
        l10n.shortcutCategoryModes,
        [
          ('S', '_toggleShuffle'),
          ('R', '_toggleRepeat'),
          ('D', '_toggleRadio'),
        ],
      ),
    ];

    return _SectionCard(
      icon: Icons.keyboard_rounded,
      title: l10n.keyboardShortcuts,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final cat in categories) ...[
            // Título de categoría
            Padding(
              padding: const EdgeInsets.only(bottom: 4, top: 2),
              child: Text(
                cat.$1,
                style: theme.textTheme.labelLarge?.copyWith(
                  color: theme.colorScheme.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            // Atajos de esta categoría
            for (final entry in cat.$2)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(6),
                        color: theme.colorScheme.surfaceContainerHighest
                            .withValues(alpha: 0.5),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.06),
                        ),
                      ),
                      child: Text(
                        entry.$1,
                        style: theme.textTheme.labelMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Container(
                        height: 1,
                        decoration: BoxDecoration(
                          border: Border(
                            bottom: BorderSide(
                              color: muted.withValues(alpha: 0.2),
                              width: 1,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Text(
                      labels[entry.$2] ?? '',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurface,
                      ),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 8),
          ],
        ],
      ),
    );
  }

  Widget _buildAccountSection(ThemeData theme) {
    final l10n = AppLocalizations.of(context);
    final auth = context.watch<AuthService>();
    final muted = theme.colorScheme.onSurfaceVariant;
    return _SectionCard(
      icon: Icons.account_circle_rounded,
      title: l10n.settingsAccount,
      child: auth.isSignedIn
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.signOutHint,
                  style: theme.textTheme.bodySmall?.copyWith(color: muted),
                ),
                const SizedBox(height: 14),
                OutlinedButton.icon(
                  onPressed: auth.signOut,
                  icon: const Icon(Icons.logout_rounded, size: 18),
                  label: Text(l10n.signOut),
                ),
              ],
            )
          : Text(
              l10n.accountNotSignedIn,
              style: theme.textTheme.bodySmall?.copyWith(color: muted),
            ),
    );
  }

  Widget _buildAboutSection(ThemeData theme) {
    final l10n = AppLocalizations.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return _SectionCard(
      icon: Icons.info_rounded,
      title: l10n.about,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                l10n.version,
                style: theme.textTheme.bodyMedium?.copyWith(color: muted),
              ),
              const Spacer(),
              Text(
                kAppVersionFull,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          FilledButton.icon(
            onPressed: widget.onCheckUpdates,
            style: FilledButton.styleFrom().copyWith(
              mouseCursor: WidgetStateProperty.all(SystemMouseCursors.click),
            ),
            icon: const Icon(Icons.system_update_alt_rounded, size: 18),
            label: Text(l10n.checkForUpdates),
          ),
        ],
      ),
    );
  }
}

/// Opción de idioma del selector: el [Locale] y su nombre en su propio idioma.
class _LocaleOption {
  final Locale locale;
  final String label;

  const _LocaleOption(this.locale, this.label);
}

class _SettingsNavItem extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool selected;
  final bool compact;
  final VoidCallback onTap;

  const _SettingsNavItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.compact,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final color = selected ? cs.primary : cs.onSurfaceVariant;
    final content = compact
        ? Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 20, color: color),
              const SizedBox(height: 3),
              Text(
                label,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: color,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  fontSize: 10,
                  height: 1.1,
                ),
              ),
            ],
          )
        : Row(
            children: [
              Icon(icon, size: 20, color: color),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: selected ? cs.primary : cs.onSurface,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
              ),
            ],
          );

    return Material(
      color: selected ? cs.primary.withValues(alpha: 0.16) : Colors.transparent,
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        mouseCursor: SystemMouseCursors.click,
        child: Padding(
          padding: compact
              ? const EdgeInsets.symmetric(horizontal: 4, vertical: 8)
              : const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: content,
        ),
      ),
    );
  }
}

/// Tarjeta/sección de ajustes. Mismo layout en desktop y móvil: el título
/// (ícono + texto) vive DENTRO de la tarjeta. Solo cambia el fondo: en desktop
/// es un tono translúcido sobre el cristal del contenedor; en móvil es sólido
/// sobre el fondo negro puro del scaffold (un alpha compondría a casi negro y
/// la tarjeta sería invisible).
class _SectionCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final Widget child;

  const _SectionCard({
    required this.icon,
    required this.title,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: 20, color: theme.colorScheme.primary),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                title,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        child,
      ],
    );

    if (Binaries.isMobile) {
      // Mismo layout que desktop: el título va DENTRO de la tarjeta.
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          // SÓLIDO: sobre el fondo negro puro del scaffold, el alpha 0.5
          // componía a ~#0A0A0A y el card era invisible.
          color: theme.colorScheme.surfaceContainer,
        ),
        child: content,
      );
    }

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        color: theme.colorScheme.surfaceContainer.withValues(alpha: 0.5),
      ),
      child: content,
    );
  }
}
