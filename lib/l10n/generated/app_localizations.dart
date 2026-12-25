import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';
import 'app_localizations_es.dart';
import 'app_localizations_ja.dart';
import 'app_localizations_ko.dart';
import 'app_localizations_pt.dart';
import 'app_localizations_ru.dart';
import 'app_localizations_zh.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'generated/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('es'),
    Locale('ja'),
    Locale('ko'),
    Locale('pt'),
    Locale('pt', 'BR'),
    Locale('ru'),
    Locale('zh'),
  ];

  /// No description provided for @appTitle.
  ///
  /// In es, this message translates to:
  /// **'Scrup'**
  String get appTitle;

  /// No description provided for @home.
  ///
  /// In es, this message translates to:
  /// **'Inicio'**
  String get home;

  /// No description provided for @library.
  ///
  /// In es, this message translates to:
  /// **'Biblioteca'**
  String get library;

  /// No description provided for @settings.
  ///
  /// In es, this message translates to:
  /// **'Configuración'**
  String get settings;

  /// No description provided for @backToPlaylists.
  ///
  /// In es, this message translates to:
  /// **'Volver a playlists'**
  String get backToPlaylists;

  /// No description provided for @playbackErrorWithDetails.
  ///
  /// In es, this message translates to:
  /// **'Error de reproducción: {details}'**
  String playbackErrorWithDetails(String details);

  /// No description provided for @searchHint.
  ///
  /// In es, this message translates to:
  /// **'Buscar canciones en YouTube…'**
  String get searchHint;

  /// No description provided for @recentTitle.
  ///
  /// In es, this message translates to:
  /// **'Recientes'**
  String get recentTitle;

  /// No description provided for @yourLikes.
  ///
  /// In es, this message translates to:
  /// **'Tus me gusta'**
  String get yourLikes;

  /// No description provided for @recentPlaylistsTitle.
  ///
  /// In es, this message translates to:
  /// **'Playlists recientes'**
  String get recentPlaylistsTitle;

  /// No description provided for @addToPlaylist.
  ///
  /// In es, this message translates to:
  /// **'Añadir a playlist'**
  String get addToPlaylist;

  /// No description provided for @recentEmptyTitle.
  ///
  /// In es, this message translates to:
  /// **'Aún no has reproducido nada'**
  String get recentEmptyTitle;

  /// No description provided for @recentEmptyHint.
  ///
  /// In es, this message translates to:
  /// **'Usa la búsqueda de arriba para empezar'**
  String get recentEmptyHint;

  /// No description provided for @backToHome.
  ///
  /// In es, this message translates to:
  /// **'Volver al inicio'**
  String get backToHome;

  /// No description provided for @searchTitle.
  ///
  /// In es, this message translates to:
  /// **'Buscar'**
  String get searchTitle;

  /// Hint del campo para filtrar playlists en el modal de añadir a playlist
  ///
  /// In es, this message translates to:
  /// **'Filtrar playlists…'**
  String get filterPlaylists;

  /// No description provided for @searchStartHint.
  ///
  /// In es, this message translates to:
  /// **'Busca una canción para empezar a reproducirla'**
  String get searchStartHint;

  /// No description provided for @searchNoResults.
  ///
  /// In es, this message translates to:
  /// **'Sin resultados. Prueba otra búsqueda.'**
  String get searchNoResults;

  /// No description provided for @cantCreatePlaylist.
  ///
  /// In es, this message translates to:
  /// **'No se pudo crear la playlist'**
  String get cantCreatePlaylist;

  /// No description provided for @playlistCreated.
  ///
  /// In es, this message translates to:
  /// **'Playlist \"{name}\" creada'**
  String playlistCreated(String name);

  /// No description provided for @deletePlaylistTitle.
  ///
  /// In es, this message translates to:
  /// **'Eliminar playlist'**
  String get deletePlaylistTitle;

  /// No description provided for @confirmDeletePlaylist.
  ///
  /// In es, this message translates to:
  /// **'¿Eliminar \"{name}\"?'**
  String confirmDeletePlaylist(String name);

  /// Título del diálogo de confirmación al quitar una canción de una playlist
  ///
  /// In es, this message translates to:
  /// **'¿Quitar de la playlist?'**
  String get confirmRemoveTrackTitle;

  /// Cuerpo del diálogo de confirmación; {name} es el título de la canción
  ///
  /// In es, this message translates to:
  /// **'\"{name}\" se quitará de esta playlist.'**
  String confirmRemoveTrackBody(String name);

  /// No description provided for @cancel.
  ///
  /// In es, this message translates to:
  /// **'Cancelar'**
  String get cancel;

  /// No description provided for @delete.
  ///
  /// In es, this message translates to:
  /// **'Eliminar'**
  String get delete;

  /// No description provided for @playlistDeleted.
  ///
  /// In es, this message translates to:
  /// **'Playlist eliminada'**
  String get playlistDeleted;

  /// No description provided for @playlistsTitle.
  ///
  /// In es, this message translates to:
  /// **'Playlists'**
  String get playlistsTitle;

  /// No description provided for @listViewTooltip.
  ///
  /// In es, this message translates to:
  /// **'Vista de lista'**
  String get listViewTooltip;

  /// No description provided for @gridViewTooltip.
  ///
  /// In es, this message translates to:
  /// **'Vista de cuadrícula'**
  String get gridViewTooltip;

  /// No description provided for @noPlaylists.
  ///
  /// In es, this message translates to:
  /// **'Aún no tienes playlists'**
  String get noPlaylists;

  /// No description provided for @createOneHere.
  ///
  /// In es, this message translates to:
  /// **'Crea una desde aquí'**
  String get createOneHere;

  /// No description provided for @songCount.
  ///
  /// In es, this message translates to:
  /// **'{count, plural, =1{1 canción} other{{count} canciones}}'**
  String songCount(int count);

  /// No description provided for @newPlaylist.
  ///
  /// In es, this message translates to:
  /// **'Nueva playlist'**
  String get newPlaylist;

  /// No description provided for @newPlaylistHint.
  ///
  /// In es, this message translates to:
  /// **'Crea una nueva'**
  String get newPlaylistHint;

  /// No description provided for @playlistName.
  ///
  /// In es, this message translates to:
  /// **'Nombre'**
  String get playlistName;

  /// No description provided for @playlistNameHint.
  ///
  /// In es, this message translates to:
  /// **'Mi playlist'**
  String get playlistNameHint;

  /// No description provided for @descriptionOptional.
  ///
  /// In es, this message translates to:
  /// **'Descripción (opcional)'**
  String get descriptionOptional;

  /// No description provided for @descriptionHint.
  ///
  /// In es, this message translates to:
  /// **'¿De qué trata esta playlist?'**
  String get descriptionHint;

  /// No description provided for @description.
  ///
  /// In es, this message translates to:
  /// **'Descripción'**
  String get description;

  /// No description provided for @noCover.
  ///
  /// In es, this message translates to:
  /// **'Sin portada'**
  String get noCover;

  /// No description provided for @chooseImage.
  ///
  /// In es, this message translates to:
  /// **'Elegir imagen'**
  String get chooseImage;

  /// No description provided for @changeImage.
  ///
  /// In es, this message translates to:
  /// **'Cambiar'**
  String get changeImage;

  /// No description provided for @removeImage.
  ///
  /// In es, this message translates to:
  /// **'Quitar imagen'**
  String get removeImage;

  /// No description provided for @images.
  ///
  /// In es, this message translates to:
  /// **'Imágenes'**
  String get images;

  /// No description provided for @create.
  ///
  /// In es, this message translates to:
  /// **'Crear'**
  String get create;

  /// No description provided for @play.
  ///
  /// In es, this message translates to:
  /// **'Reproducir'**
  String get play;

  /// No description provided for @playShuffled.
  ///
  /// In es, this message translates to:
  /// **'Reproducir en aleatorio'**
  String get playShuffled;

  /// No description provided for @emptyPlaylist.
  ///
  /// In es, this message translates to:
  /// **'Playlist vacía'**
  String get emptyPlaylist;

  /// No description provided for @emptyPlaylistHint.
  ///
  /// In es, this message translates to:
  /// **'Añade canciones desde la búsqueda'**
  String get emptyPlaylistHint;

  /// No description provided for @removeFromPlaylist.
  ///
  /// In es, this message translates to:
  /// **'Quitar de la playlist'**
  String get removeFromPlaylist;

  /// No description provided for @changeCover.
  ///
  /// In es, this message translates to:
  /// **'Cambiar portada'**
  String get changeCover;

  /// No description provided for @editPlaylist.
  ///
  /// In es, this message translates to:
  /// **'Editar playlist'**
  String get editPlaylist;

  /// No description provided for @edit.
  ///
  /// In es, this message translates to:
  /// **'Editar'**
  String get edit;

  /// No description provided for @playlistUpdated.
  ///
  /// In es, this message translates to:
  /// **'Playlist actualizada'**
  String get playlistUpdated;

  /// No description provided for @cantSaveChanges.
  ///
  /// In es, this message translates to:
  /// **'No se pudo guardar los cambios'**
  String get cantSaveChanges;

  /// No description provided for @lessThanOneMinute.
  ///
  /// In es, this message translates to:
  /// **'menos de 1 min'**
  String get lessThanOneMinute;

  /// No description provided for @durationMinutes.
  ///
  /// In es, this message translates to:
  /// **'{m} min'**
  String durationMinutes(int m);

  /// No description provided for @durationHours.
  ///
  /// In es, this message translates to:
  /// **'{h} h'**
  String durationHours(int h);

  /// No description provided for @durationHoursMinutes.
  ///
  /// In es, this message translates to:
  /// **'{h} h {m} min'**
  String durationHoursMinutes(int h, int m);

  /// No description provided for @playlistMeta.
  ///
  /// In es, this message translates to:
  /// **'{songs} · {duration}'**
  String playlistMeta(String songs, String duration);

  /// No description provided for @coverFromTrack.
  ///
  /// In es, this message translates to:
  /// **'Portada desde una canción'**
  String get coverFromTrack;

  /// No description provided for @coverFromTrackLabel.
  ///
  /// In es, this message translates to:
  /// **'Portada de una canción'**
  String get coverFromTrackLabel;

  /// No description provided for @currentCover.
  ///
  /// In es, this message translates to:
  /// **'Portada actual'**
  String get currentCover;

  /// No description provided for @removeCover.
  ///
  /// In es, this message translates to:
  /// **'Quitar portada'**
  String get removeCover;

  /// No description provided for @save.
  ///
  /// In es, this message translates to:
  /// **'Guardar'**
  String get save;

  /// No description provided for @nothingPlaying.
  ///
  /// In es, this message translates to:
  /// **'Sin reproducción'**
  String get nothingPlaying;

  /// No description provided for @downloadingPercent.
  ///
  /// In es, this message translates to:
  /// **'Descargando… {percent}%'**
  String downloadingPercent(int percent);

  /// No description provided for @preparing.
  ///
  /// In es, this message translates to:
  /// **'Preparando…'**
  String get preparing;

  /// No description provided for @shuffleOn.
  ///
  /// In es, this message translates to:
  /// **'Aleatorio: activo'**
  String get shuffleOn;

  /// No description provided for @shuffle.
  ///
  /// In es, this message translates to:
  /// **'Aleatorio'**
  String get shuffle;

  /// No description provided for @playlistFilterHint.
  ///
  /// In es, this message translates to:
  /// **'Filtrar canciones'**
  String get playlistFilterHint;

  /// No description provided for @searchPlaylists.
  ///
  /// In es, this message translates to:
  /// **'Buscar playlists'**
  String get searchPlaylists;

  /// No description provided for @noMatchingPlaylists.
  ///
  /// In es, this message translates to:
  /// **'Ninguna playlist coincide'**
  String get noMatchingPlaylists;

  /// No description provided for @playlistNoResults.
  ///
  /// In es, this message translates to:
  /// **'Ninguna canción coincide'**
  String get playlistNoResults;

  /// No description provided for @previous.
  ///
  /// In es, this message translates to:
  /// **'Anterior'**
  String get previous;

  /// No description provided for @pause.
  ///
  /// In es, this message translates to:
  /// **'Pausar'**
  String get pause;

  /// No description provided for @next.
  ///
  /// In es, this message translates to:
  /// **'Siguiente'**
  String get next;

  /// No description provided for @repeatOff.
  ///
  /// In es, this message translates to:
  /// **'Repetir: desactivado'**
  String get repeatOff;

  /// No description provided for @repeatAll.
  ///
  /// In es, this message translates to:
  /// **'Repetir: toda la cola'**
  String get repeatAll;

  /// No description provided for @repeatOne.
  ///
  /// In es, this message translates to:
  /// **'Repetir: canción actual'**
  String get repeatOne;

  /// No description provided for @radioOn.
  ///
  /// In es, this message translates to:
  /// **'Radio: activa'**
  String get radioOn;

  /// No description provided for @radioOff.
  ///
  /// In es, this message translates to:
  /// **'Radio: inactiva'**
  String get radioOff;

  /// No description provided for @removeFromFavorites.
  ///
  /// In es, this message translates to:
  /// **'Quitar de favoritos'**
  String get removeFromFavorites;

  /// No description provided for @addToFavorites.
  ///
  /// In es, this message translates to:
  /// **'Añadir a favoritos'**
  String get addToFavorites;

  /// No description provided for @unmute.
  ///
  /// In es, this message translates to:
  /// **'Activar sonido'**
  String get unmute;

  /// No description provided for @mute.
  ///
  /// In es, this message translates to:
  /// **'Silenciar'**
  String get mute;

  /// No description provided for @unknownArtist.
  ///
  /// In es, this message translates to:
  /// **'Artista desconocido'**
  String get unknownArtist;

  /// No description provided for @queue.
  ///
  /// In es, this message translates to:
  /// **'Cola'**
  String get queue;

  /// No description provided for @queueTitle.
  ///
  /// In es, this message translates to:
  /// **'Cola de reproducción'**
  String get queueTitle;

  /// No description provided for @nowPlayingLabel.
  ///
  /// In es, this message translates to:
  /// **'Reproduciendo ahora'**
  String get nowPlayingLabel;

  /// No description provided for @creditsLabel.
  ///
  /// In es, this message translates to:
  /// **'Créditos'**
  String get creditsLabel;

  /// No description provided for @aboutArtist.
  ///
  /// In es, this message translates to:
  /// **'Sobre el artista'**
  String get aboutArtist;

  /// No description provided for @queueEmpty.
  ///
  /// In es, this message translates to:
  /// **'La cola está vacía'**
  String get queueEmpty;

  /// No description provided for @queueEmptyHint.
  ///
  /// In es, this message translates to:
  /// **'Reproduce una playlist o una canción para verla aquí'**
  String get queueEmptyHint;

  /// No description provided for @minimize.
  ///
  /// In es, this message translates to:
  /// **'Minimizar'**
  String get minimize;

  /// No description provided for @restore.
  ///
  /// In es, this message translates to:
  /// **'Restaurar'**
  String get restore;

  /// No description provided for @maximize.
  ///
  /// In es, this message translates to:
  /// **'Maximizar'**
  String get maximize;

  /// No description provided for @close.
  ///
  /// In es, this message translates to:
  /// **'Cerrar'**
  String get close;

  /// No description provided for @noPlaylistsYet.
  ///
  /// In es, this message translates to:
  /// **'No tienes playlists todavía. Crea una nueva.'**
  String get noPlaylistsYet;

  /// No description provided for @addedToPlaylist.
  ///
  /// In es, this message translates to:
  /// **'Añadida a la playlist'**
  String get addedToPlaylist;

  /// No description provided for @alreadyInPlaylist.
  ///
  /// In es, this message translates to:
  /// **'Ya está en esta playlist'**
  String get alreadyInPlaylist;

  /// No description provided for @playerAnimation.
  ///
  /// In es, this message translates to:
  /// **'Animación del reproductor'**
  String get playerAnimation;

  /// No description provided for @playerAnimationHint.
  ///
  /// In es, this message translates to:
  /// **'Degradado animado en el player y las barras en reproducción'**
  String get playerAnimationHint;

  /// No description provided for @playerAnimationEnabled.
  ///
  /// In es, this message translates to:
  /// **'Usar animación'**
  String get playerAnimationEnabled;

  /// No description provided for @playlistNamePrompt.
  ///
  /// In es, this message translates to:
  /// **'Nombre de la playlist'**
  String get playlistNamePrompt;

  /// No description provided for @cantPlay.
  ///
  /// In es, this message translates to:
  /// **'No se pudo reproducir: {error}'**
  String cantPlay(String error);

  /// No description provided for @language.
  ///
  /// In es, this message translates to:
  /// **'Idioma'**
  String get language;

  /// No description provided for @languageHint.
  ///
  /// In es, this message translates to:
  /// **'El idioma de la interfaz se guarda entre sesiones'**
  String get languageHint;

  /// No description provided for @cache.
  ///
  /// In es, this message translates to:
  /// **'Caché'**
  String get cache;

  /// No description provided for @cacheHint.
  ///
  /// In es, this message translates to:
  /// **'Las canciones descargadas se guardan localmente para reproducir más rápido y sin conexión'**
  String get cacheHint;

  /// No description provided for @paletteCacheTitle.
  ///
  /// In es, this message translates to:
  /// **'Colores de portadas'**
  String get paletteCacheTitle;

  /// No description provided for @paletteCacheHint.
  ///
  /// In es, this message translates to:
  /// **'Cada portada guarda 3 colores para el fondo fullscreen; el acento de controles y lyrics se deriva de ellos.'**
  String get paletteCacheHint;

  /// No description provided for @paletteCacheEntries.
  ///
  /// In es, this message translates to:
  /// **'Portadas en caché: {n}'**
  String paletteCacheEntries(int n);

  /// No description provided for @paletteRecalc.
  ///
  /// In es, this message translates to:
  /// **'Recalcular'**
  String get paletteRecalc;

  /// No description provided for @recalcColors.
  ///
  /// In es, this message translates to:
  /// **'Recalcular colores'**
  String get recalcColors;

  /// No description provided for @reloadArtworks.
  ///
  /// In es, this message translates to:
  /// **'Recargar artworks'**
  String get reloadArtworks;

  /// No description provided for @playlistCoverStyle.
  ///
  /// In es, this message translates to:
  /// **'Estilo de portada'**
  String get playlistCoverStyle;

  /// No description provided for @playlistCoverStyleFull.
  ///
  /// In es, this message translates to:
  /// **'Portada completa'**
  String get playlistCoverStyleFull;

  /// No description provided for @playlistCoverStyleFlat.
  ///
  /// In es, this message translates to:
  /// **'Acento plano'**
  String get playlistCoverStyleFlat;

  /// No description provided for @createPlaylistFromAlbum.
  ///
  /// In es, this message translates to:
  /// **'Crear playlist con este álbum'**
  String get createPlaylistFromAlbum;

  /// No description provided for @colorsUpdated.
  ///
  /// In es, this message translates to:
  /// **'Colores actualizados'**
  String get colorsUpdated;

  /// No description provided for @playlistLabel.
  ///
  /// In es, this message translates to:
  /// **'Playlist'**
  String get playlistLabel;

  /// No description provided for @cacheUsed.
  ///
  /// In es, this message translates to:
  /// **'{used} de {limit}'**
  String cacheUsed(String used, String limit);

  /// No description provided for @cacheFiles.
  ///
  /// In es, this message translates to:
  /// **'{count, plural, =1{1 archivo} other{{count} archivos}}'**
  String cacheFiles(int count);

  /// No description provided for @refresh.
  ///
  /// In es, this message translates to:
  /// **'Actualizar'**
  String get refresh;

  /// No description provided for @clearCache.
  ///
  /// In es, this message translates to:
  /// **'Vaciar caché'**
  String get clearCache;

  /// No description provided for @confirmClearCacheTitle.
  ///
  /// In es, this message translates to:
  /// **'Vaciar caché'**
  String get confirmClearCacheTitle;

  /// No description provided for @confirmClearCacheBody.
  ///
  /// In es, this message translates to:
  /// **'Se eliminarán todas las canciones descargadas. Deberás volver a descargarlas para reproducirlas.'**
  String get confirmClearCacheBody;

  /// No description provided for @cacheCleared.
  ///
  /// In es, this message translates to:
  /// **'Caché vaciada'**
  String get cacheCleared;

  /// No description provided for @cantClearCache.
  ///
  /// In es, this message translates to:
  /// **'No se pudo vaciar el caché'**
  String get cantClearCache;

  /// No description provided for @openFolder.
  ///
  /// In es, this message translates to:
  /// **'Abrir carpeta'**
  String get openFolder;

  /// No description provided for @cacheLimit.
  ///
  /// In es, this message translates to:
  /// **'Límite del caché'**
  String get cacheLimit;

  /// No description provided for @cacheLimitHint.
  ///
  /// In es, this message translates to:
  /// **'Espacio máximo en disco para las canciones descargadas'**
  String get cacheLimitHint;

  /// No description provided for @downloadsDialogTitle.
  ///
  /// In es, this message translates to:
  /// **'Descargas'**
  String get downloadsDialogTitle;

  /// No description provided for @downloadsByPlaylist.
  ///
  /// In es, this message translates to:
  /// **'Por playlist'**
  String get downloadsByPlaylist;

  /// No description provided for @downloadsAll.
  ///
  /// In es, this message translates to:
  /// **'Todas'**
  String get downloadsAll;

  /// No description provided for @downloadsEmpty.
  ///
  /// In es, this message translates to:
  /// **'No hay canciones descargadas'**
  String get downloadsEmpty;

  /// No description provided for @deleteDownloadConfirm.
  ///
  /// In es, this message translates to:
  /// **'¿Eliminar \"{name}\" de la caché? Tendrás que volver a descargarla para reproducirla sin conexión.'**
  String deleteDownloadConfirm(String name);

  /// No description provided for @about.
  ///
  /// In es, this message translates to:
  /// **'Acerca de'**
  String get about;

  /// No description provided for @version.
  ///
  /// In es, this message translates to:
  /// **'Versión'**
  String get version;

  /// No description provided for @discordPresence.
  ///
  /// In es, this message translates to:
  /// **'Presencia de Discord'**
  String get discordPresence;

  /// No description provided for @discordPresenceHint.
  ///
  /// In es, this message translates to:
  /// **'Muestra en tu perfil de Discord la canción que estás escuchando'**
  String get discordPresenceHint;

  /// No description provided for @discordEnabled.
  ///
  /// In es, this message translates to:
  /// **'Activar presencia'**
  String get discordEnabled;

  /// No description provided for @editMetadata.
  ///
  /// In es, this message translates to:
  /// **'Editar metadatos'**
  String get editMetadata;

  /// No description provided for @metadataTitle.
  ///
  /// In es, this message translates to:
  /// **'Título'**
  String get metadataTitle;

  /// No description provided for @metadataArtist.
  ///
  /// In es, this message translates to:
  /// **'Artista'**
  String get metadataArtist;

  /// No description provided for @metadataAlbum.
  ///
  /// In es, this message translates to:
  /// **'Álbum'**
  String get metadataAlbum;

  /// No description provided for @metadataCoverUrl.
  ///
  /// In es, this message translates to:
  /// **'URL de la portada'**
  String get metadataCoverUrl;

  /// No description provided for @metadataSaved.
  ///
  /// In es, this message translates to:
  /// **'Metadatos actualizados'**
  String get metadataSaved;

  /// No description provided for @metadataSearchDeezer.
  ///
  /// In es, this message translates to:
  /// **'Buscar en Deezer'**
  String get metadataSearchDeezer;

  /// No description provided for @metadataNotFound.
  ///
  /// In es, this message translates to:
  /// **'No se encontró metadata en Deezer'**
  String get metadataNotFound;

  /// No description provided for @metadataCoverError.
  ///
  /// In es, this message translates to:
  /// **'No se pudo copiar la imagen'**
  String get metadataCoverError;

  /// No description provided for @metadataSearchOnline.
  ///
  /// In es, this message translates to:
  /// **'Buscar en línea'**
  String get metadataSearchOnline;

  /// No description provided for @metadataOnlineHint.
  ///
  /// In es, this message translates to:
  /// **'Título y artista (o pega una URL de Spotify)'**
  String get metadataOnlineHint;

  /// No description provided for @metadataNoResults.
  ///
  /// In es, this message translates to:
  /// **'Sin resultados'**
  String get metadataNoResults;

  /// No description provided for @metadataApply.
  ///
  /// In es, this message translates to:
  /// **'Aplicar'**
  String get metadataApply;

  /// No description provided for @metadataSearchHint.
  ///
  /// In es, this message translates to:
  /// **'Deezer buscará con el título y artista de este formulario'**
  String get metadataSearchHint;

  /// No description provided for @lyrics.
  ///
  /// In es, this message translates to:
  /// **'Letras'**
  String get lyrics;

  /// No description provided for @lyricsTitle.
  ///
  /// In es, this message translates to:
  /// **'Letras'**
  String get lyricsTitle;

  /// No description provided for @syncLyrics.
  ///
  /// In es, this message translates to:
  /// **'Sincronizar'**
  String get syncLyrics;

  /// No description provided for @refreshLyrics.
  ///
  /// In es, this message translates to:
  /// **'Buscar letras'**
  String get refreshLyrics;

  /// No description provided for @lyricsNoTrack.
  ///
  /// In es, this message translates to:
  /// **'Sin reproducción'**
  String get lyricsNoTrack;

  /// No description provided for @lyricsNotFound.
  ///
  /// In es, this message translates to:
  /// **'No se encontraron letras'**
  String get lyricsNotFound;

  /// No description provided for @lyricsNotFoundHint.
  ///
  /// In es, this message translates to:
  /// **'Prueba a corregir el artista o el título desde Editar metadatos'**
  String get lyricsNotFoundHint;

  /// No description provided for @karaokeSweep.
  ///
  /// In es, this message translates to:
  /// **'Karaoke'**
  String get karaokeSweep;

  /// No description provided for @karaokeSweepHint.
  ///
  /// In es, this message translates to:
  /// **'Ilumina la letra palabra por palabra al ritmo de la canción'**
  String get karaokeSweepHint;

  /// No description provided for @done.
  ///
  /// In es, this message translates to:
  /// **'Listo'**
  String get done;

  /// No description provided for @importSpotify.
  ///
  /// In es, this message translates to:
  /// **'Importar playlist'**
  String get importSpotify;

  /// No description provided for @spotifyUrlHint.
  ///
  /// In es, this message translates to:
  /// **'Enlace de playlist de Spotify, YouTube o Apple Music'**
  String get spotifyUrlHint;

  /// No description provided for @importAction.
  ///
  /// In es, this message translates to:
  /// **'Importar'**
  String get importAction;

  /// No description provided for @spotifyFetchError.
  ///
  /// In es, this message translates to:
  /// **'No se pudo leer la playlist (¿enlace correcto y pública?)'**
  String get spotifyFetchError;

  /// No description provided for @importNetworkError.
  ///
  /// In es, this message translates to:
  /// **'No se pudo conectar con el servicio (revisa tu conexión a internet)'**
  String get importNetworkError;

  /// No description provided for @spotifyNoMatch.
  ///
  /// In es, this message translates to:
  /// **'Sin coincidencia'**
  String get spotifyNoMatch;

  /// No description provided for @spotifyTruncated.
  ///
  /// In es, this message translates to:
  /// **'Playlist grande: sin Spotify Premium solo se importan las primeras {limit} pistas.'**
  String spotifyTruncated(int limit);

  /// No description provided for @karaokeSweepOn.
  ///
  /// In es, this message translates to:
  /// **'Karaoke: activo'**
  String get karaokeSweepOn;

  /// No description provided for @karaokeSweepOff.
  ///
  /// In es, this message translates to:
  /// **'Karaoke: inactivo'**
  String get karaokeSweepOff;

  /// No description provided for @skipSilence.
  ///
  /// In es, this message translates to:
  /// **'Omitir silencios'**
  String get skipSilence;

  /// No description provided for @skipSilenceHint.
  ///
  /// In es, this message translates to:
  /// **'Salta automáticamente los huecos sin música durante la reproducción'**
  String get skipSilenceHint;

  /// No description provided for @syncLyricsTitle.
  ///
  /// In es, this message translates to:
  /// **'Sincronización de letras'**
  String get syncLyricsTitle;

  /// No description provided for @syncCurrent.
  ///
  /// In es, this message translates to:
  /// **'Actual'**
  String get syncCurrent;

  /// No description provided for @lyricsSearchNoResults.
  ///
  /// In es, this message translates to:
  /// **'No se encontraron resultados'**
  String get lyricsSearchNoResults;

  /// No description provided for @lyricsSearchError.
  ///
  /// In es, this message translates to:
  /// **'Error al buscar letras'**
  String get lyricsSearchError;

  /// No description provided for @lyricsSearchHint.
  ///
  /// In es, this message translates to:
  /// **'Buscar letras (título artista)'**
  String get lyricsSearchHint;

  /// No description provided for @editLyrics.
  ///
  /// In es, this message translates to:
  /// **'Editar letra'**
  String get editLyrics;

  /// No description provided for @useLyrics.
  ///
  /// In es, this message translates to:
  /// **'Usar letra'**
  String get useLyrics;

  /// No description provided for @editLyricsHint.
  ///
  /// In es, this message translates to:
  /// **'Pega el LRC aquí: [mm:ss.xx] texto por línea'**
  String get editLyricsHint;

  /// No description provided for @searchLyrics.
  ///
  /// In es, this message translates to:
  /// **'Buscar letras'**
  String get searchLyrics;

  /// No description provided for @shareLyrics.
  ///
  /// In es, this message translates to:
  /// **'Compartir letra'**
  String get shareLyrics;

  /// No description provided for @saveAsImage.
  ///
  /// In es, this message translates to:
  /// **'Guardar imagen'**
  String get saveAsImage;

  /// No description provided for @copyText.
  ///
  /// In es, this message translates to:
  /// **'Copiar'**
  String get copyText;

  /// No description provided for @copyLink.
  ///
  /// In es, this message translates to:
  /// **'Copiar enlace de YouTube'**
  String get copyLink;

  /// No description provided for @linkCopied.
  ///
  /// In es, this message translates to:
  /// **'Enlace copiado'**
  String get linkCopied;

  /// No description provided for @imageCopied.
  ///
  /// In es, this message translates to:
  /// **'Imagen copiada al portapapeles'**
  String get imageCopied;

  /// No description provided for @imageSaved.
  ///
  /// In es, this message translates to:
  /// **'Imagen guardada'**
  String get imageSaved;

  /// No description provided for @shareRoundedCorners.
  ///
  /// In es, this message translates to:
  /// **'Esquinas redondeadas'**
  String get shareRoundedCorners;

  /// No description provided for @shareSelectLines.
  ///
  /// In es, this message translates to:
  /// **'Selecciona hasta 3 líneas'**
  String get shareSelectLines;

  /// No description provided for @shareContinue.
  ///
  /// In es, this message translates to:
  /// **'Continuar'**
  String get shareContinue;

  /// No description provided for @shareBackToSelection.
  ///
  /// In es, this message translates to:
  /// **'Volver a la selección'**
  String get shareBackToSelection;

  /// No description provided for @shareSavedToGallery.
  ///
  /// In es, this message translates to:
  /// **'Imagen guardada en tus imágenes'**
  String get shareSavedToGallery;

  /// No description provided for @shareSaveError.
  ///
  /// In es, this message translates to:
  /// **'No se pudo guardar la imagen'**
  String get shareSaveError;

  /// No description provided for @selectedLinesCount.
  ///
  /// In es, this message translates to:
  /// **'{count} de {max} lineas seleccionadas'**
  String selectedLinesCount(int count, int max);

  /// No description provided for @shareBorder.
  ///
  /// In es, this message translates to:
  /// **'Con borde'**
  String get shareBorder;

  /// No description provided for @shareOnSite.
  ///
  /// In es, this message translates to:
  /// **'Compartir en {site}'**
  String shareOnSite(String site);

  /// No description provided for @lineOfTotal.
  ///
  /// In es, this message translates to:
  /// **'{index} de {total}'**
  String lineOfTotal(int index, int total);

  /// Tooltip for the audio output device selector
  ///
  /// In es, this message translates to:
  /// **'Salida de audio'**
  String get audioOutput;

  /// No description provided for @keyboardShortcuts.
  ///
  /// In es, this message translates to:
  /// **'Atajos de teclado'**
  String get keyboardShortcuts;

  /// No description provided for @interfaceSection.
  ///
  /// In es, this message translates to:
  /// **'Interfaz'**
  String get interfaceSection;

  /// No description provided for @resetPanelSizes.
  ///
  /// In es, this message translates to:
  /// **'Restablecer tamaño de los paneles'**
  String get resetPanelSizes;

  /// No description provided for @resetPanelSizesHint.
  ///
  /// In es, this message translates to:
  /// **'Devuelve el ancho de la barra lateral y de la cola a sus valores predeterminados.'**
  String get resetPanelSizesHint;

  /// No description provided for @shortcutPlayPause.
  ///
  /// In es, this message translates to:
  /// **'Reproducir / Pausar'**
  String get shortcutPlayPause;

  /// No description provided for @shortcutNext.
  ///
  /// In es, this message translates to:
  /// **'Siguiente canción'**
  String get shortcutNext;

  /// No description provided for @shortcutPrevious.
  ///
  /// In es, this message translates to:
  /// **'Canción anterior'**
  String get shortcutPrevious;

  /// No description provided for @shortcutSeekForward.
  ///
  /// In es, this message translates to:
  /// **'Adelantar 10s'**
  String get shortcutSeekForward;

  /// No description provided for @shortcutSeekBackward.
  ///
  /// In es, this message translates to:
  /// **'Retroceder 10s'**
  String get shortcutSeekBackward;

  /// No description provided for @shortcutVolumeUp.
  ///
  /// In es, this message translates to:
  /// **'Subir volumen 5%'**
  String get shortcutVolumeUp;

  /// No description provided for @shortcutVolumeDown.
  ///
  /// In es, this message translates to:
  /// **'Bajar volumen 5%'**
  String get shortcutVolumeDown;

  /// No description provided for @shortcutMute.
  ///
  /// In es, this message translates to:
  /// **'Silenciar / Restaurar sonido'**
  String get shortcutMute;

  /// No description provided for @shortcutToggleLyrics.
  ///
  /// In es, this message translates to:
  /// **'Mostrar / ocultar letras'**
  String get shortcutToggleLyrics;

  /// No description provided for @shortcutToggleQueue.
  ///
  /// In es, this message translates to:
  /// **'Mostrar / ocultar cola'**
  String get shortcutToggleQueue;

  /// No description provided for @shortcutToggleSettings.
  ///
  /// In es, this message translates to:
  /// **'Mostrar / ocultar configuración'**
  String get shortcutToggleSettings;

  /// No description provided for @shortcutClosePanel.
  ///
  /// In es, this message translates to:
  /// **'Cerrar panel abierto'**
  String get shortcutClosePanel;

  /// No description provided for @shortcutFullscreen.
  ///
  /// In es, this message translates to:
  /// **'Pantalla completa'**
  String get shortcutFullscreen;

  /// No description provided for @shortcutToggleShuffle.
  ///
  /// In es, this message translates to:
  /// **'Alternar modo aleatorio'**
  String get shortcutToggleShuffle;

  /// No description provided for @shortcutToggleRepeat.
  ///
  /// In es, this message translates to:
  /// **'Alternar repetición'**
  String get shortcutToggleRepeat;

  /// No description provided for @shortcutToggleRadio.
  ///
  /// In es, this message translates to:
  /// **'Alternar modo radio'**
  String get shortcutToggleRadio;

  /// No description provided for @shortcutToggleFavorite.
  ///
  /// In es, this message translates to:
  /// **'Agregar / quitar de favoritos'**
  String get shortcutToggleFavorite;

  /// No description provided for @shortcutCategoryPlayback.
  ///
  /// In es, this message translates to:
  /// **'Reproducción'**
  String get shortcutCategoryPlayback;

  /// No description provided for @shortcutCategoryVolume.
  ///
  /// In es, this message translates to:
  /// **'Volumen'**
  String get shortcutCategoryVolume;

  /// No description provided for @shortcutCategoryNavigation.
  ///
  /// In es, this message translates to:
  /// **'Navegación'**
  String get shortcutCategoryNavigation;

  /// No description provided for @shortcutCategoryModes.
  ///
  /// In es, this message translates to:
  /// **'Modos'**
  String get shortcutCategoryModes;

  /// No description provided for @shortcutMouseBack.
  ///
  /// In es, this message translates to:
  /// **'Canción anterior (ratón)'**
  String get shortcutMouseBack;

  /// No description provided for @shortcutMouseForward.
  ///
  /// In es, this message translates to:
  /// **'Siguiente canción (ratón)'**
  String get shortcutMouseForward;

  /// No description provided for @provider.
  ///
  /// In es, this message translates to:
  /// **'Proveedor:'**
  String get provider;

  /// No description provided for @providerAll.
  ///
  /// In es, this message translates to:
  /// **'Todos los proveedores'**
  String get providerAll;

  /// No description provided for @providerBetterLyrics.
  ///
  /// In es, this message translates to:
  /// **'Better Lyrics'**
  String get providerBetterLyrics;

  /// No description provided for @providerBiniLyrics.
  ///
  /// In es, this message translates to:
  /// **'BiniLyrics'**
  String get providerBiniLyrics;

  /// No description provided for @providerQq.
  ///
  /// In es, this message translates to:
  /// **'QQ Music · palabra a palabra'**
  String get providerQq;

  /// No description provided for @providerKpoe.
  ///
  /// In es, this message translates to:
  /// **'KPoe · palabra a palabra'**
  String get providerKpoe;

  /// No description provided for @providerLrclib.
  ///
  /// In es, this message translates to:
  /// **'LRCLIB · línea'**
  String get providerLrclib;

  /// No description provided for @searchArtistsSection.
  ///
  /// In es, this message translates to:
  /// **'Artista'**
  String get searchArtistsSection;

  /// No description provided for @searchFilterAll.
  ///
  /// In es, this message translates to:
  /// **'Todos'**
  String get searchFilterAll;

  /// No description provided for @searchFilterSongs.
  ///
  /// In es, this message translates to:
  /// **'Canciones'**
  String get searchFilterSongs;

  /// No description provided for @searchFilterArtists.
  ///
  /// In es, this message translates to:
  /// **'Artistas'**
  String get searchFilterArtists;

  /// Snackbar al reproducir el catálogo de un artista desde la búsqueda
  ///
  /// In es, this message translates to:
  /// **'Reproduciendo {name}'**
  String searchArtistPlaying(String name);

  /// No description provided for @artistTopTracks.
  ///
  /// In es, this message translates to:
  /// **'Populares'**
  String get artistTopTracks;

  /// No description provided for @artistAlbums.
  ///
  /// In es, this message translates to:
  /// **'Albums'**
  String get artistAlbums;

  /// No description provided for @artistSingles.
  ///
  /// In es, this message translates to:
  /// **'Singles'**
  String get artistSingles;

  /// No description provided for @artistSubscribers.
  ///
  /// In es, this message translates to:
  /// **'suscriptores'**
  String get artistSubscribers;

  /// No description provided for @artistDetailEmpty.
  ///
  /// In es, this message translates to:
  /// **'No se pudo cargar este artista.'**
  String get artistDetailEmpty;

  /// No description provided for @retry.
  ///
  /// In es, this message translates to:
  /// **'Reintentar'**
  String get retry;

  /// No description provided for @playAll.
  ///
  /// In es, this message translates to:
  /// **'Reproducir todo'**
  String get playAll;

  /// No description provided for @visitedArtistsTitle.
  ///
  /// In es, this message translates to:
  /// **'Artistas visitados'**
  String get visitedArtistsTitle;

  /// No description provided for @recapTitle.
  ///
  /// In es, this message translates to:
  /// **'Tu Recap'**
  String get recapTitle;

  /// No description provided for @recapBannerSubtitle.
  ///
  /// In es, this message translates to:
  /// **'Tiempo de escucha, canciones, artistas y playlists top'**
  String get recapBannerSubtitle;

  /// No description provided for @recapRangeAll.
  ///
  /// In es, this message translates to:
  /// **'Todo'**
  String get recapRangeAll;

  /// No description provided for @recapRangeMonth.
  ///
  /// In es, this message translates to:
  /// **'30 días'**
  String get recapRangeMonth;

  /// No description provided for @recapRangeWeek.
  ///
  /// In es, this message translates to:
  /// **'7 días'**
  String get recapRangeWeek;

  /// No description provided for @recapTotalTime.
  ///
  /// In es, this message translates to:
  /// **'Tiempo total de escucha'**
  String get recapTotalTime;

  /// No description provided for @recapHoursMinutes.
  ///
  /// In es, this message translates to:
  /// **'{h} h {m} min'**
  String recapHoursMinutes(int h, int m);

  /// No description provided for @recapMinutes.
  ///
  /// In es, this message translates to:
  /// **'{m} min'**
  String recapMinutes(int m);

  /// No description provided for @recapTopTracks.
  ///
  /// In es, this message translates to:
  /// **'Canciones más escuchadas'**
  String get recapTopTracks;

  /// No description provided for @recapTopArtists.
  ///
  /// In es, this message translates to:
  /// **'Artistas más escuchados'**
  String get recapTopArtists;

  /// No description provided for @recapTopPlaylists.
  ///
  /// In es, this message translates to:
  /// **'Playlists más escuchadas'**
  String get recapTopPlaylists;

  /// No description provided for @recapDeletedPlaylist.
  ///
  /// In es, this message translates to:
  /// **'Playlist eliminada'**
  String get recapDeletedPlaylist;

  /// No description provided for @recapEmpty.
  ///
  /// In es, this message translates to:
  /// **'Reproduce música para construir tu recap'**
  String get recapEmpty;

  /// No description provided for @libraryAlbumsTitle.
  ///
  /// In es, this message translates to:
  /// **'Álbumes con canciones de tu biblioteca'**
  String get libraryAlbumsTitle;

  /// No description provided for @trendingTitle.
  ///
  /// In es, this message translates to:
  /// **'Tendencias de la semana'**
  String get trendingTitle;

  /// No description provided for @crossfade.
  ///
  /// In es, this message translates to:
  /// **'Crossfade'**
  String get crossfade;

  /// No description provided for @crossfadeHint.
  ///
  /// In es, this message translates to:
  /// **'Fundido entre canciones: la siguiente pista empieza antes de que termine la actual'**
  String get crossfadeHint;

  /// No description provided for @back.
  ///
  /// In es, this message translates to:
  /// **'Atrás'**
  String get back;

  /// No description provided for @downloadPlaylist.
  ///
  /// In es, this message translates to:
  /// **'Descargar playlist'**
  String get downloadPlaylist;

  /// No description provided for @downloadPlaylistHint.
  ///
  /// In es, this message translates to:
  /// **'Descarga todas las pistas para escuchar sin conexión'**
  String get downloadPlaylistHint;

  /// No description provided for @availableOffline.
  ///
  /// In es, this message translates to:
  /// **'Disponible sin conexión'**
  String get availableOffline;

  /// No description provided for @player.
  ///
  /// In es, this message translates to:
  /// **'Reproductor'**
  String get player;

  /// No description provided for @searchCacheInfo.
  ///
  /// In es, this message translates to:
  /// **'{count} búsquedas en caché · perfiles de artista por 24 h'**
  String searchCacheInfo(int count);

  /// No description provided for @savedAlbumsTitle.
  ///
  /// In es, this message translates to:
  /// **'Albums guardados'**
  String get savedAlbumsTitle;

  /// No description provided for @albumSaved.
  ///
  /// In es, this message translates to:
  /// **'Album guardado en tu biblioteca'**
  String get albumSaved;

  /// No description provided for @albumRemoved.
  ///
  /// In es, this message translates to:
  /// **'Album quitado de tu biblioteca'**
  String get albumRemoved;

  /// No description provided for @saveAlbum.
  ///
  /// In es, this message translates to:
  /// **'Guardar album'**
  String get saveAlbum;

  /// No description provided for @removeAlbum.
  ///
  /// In es, this message translates to:
  /// **'Quitar de biblioteca'**
  String get removeAlbum;

  /// No description provided for @libraryTabAlbums.
  ///
  /// In es, this message translates to:
  /// **'Álbumes'**
  String get libraryTabAlbums;

  /// No description provided for @libraryTabSongs.
  ///
  /// In es, this message translates to:
  /// **'Canciones'**
  String get libraryTabSongs;

  /// No description provided for @checkForUpdates.
  ///
  /// In es, this message translates to:
  /// **'Buscar actualizaciones'**
  String get checkForUpdates;

  /// No description provided for @updateAvailableTitle.
  ///
  /// In es, this message translates to:
  /// **'Nueva versión disponible'**
  String get updateAvailableTitle;

  /// No description provided for @updateDownloading.
  ///
  /// In es, this message translates to:
  /// **'Descargando…'**
  String get updateDownloading;

  /// No description provided for @updateError.
  ///
  /// In es, this message translates to:
  /// **'No se pudo actualizar. Inténtalo de nuevo.'**
  String get updateError;

  /// No description provided for @updateLater.
  ///
  /// In es, this message translates to:
  /// **'Más tarde'**
  String get updateLater;

  /// No description provided for @updateOpenRelease.
  ///
  /// In es, this message translates to:
  /// **'Abrir página del release'**
  String get updateOpenRelease;

  /// No description provided for @updateDownloadAndInstall.
  ///
  /// In es, this message translates to:
  /// **'Descargar e instalar'**
  String get updateDownloadAndInstall;

  /// No description provided for @updateInstalling.
  ///
  /// In es, this message translates to:
  /// **'Instalando la actualización…'**
  String get updateInstalling;

  /// No description provided for @updateUpToDate.
  ///
  /// In es, this message translates to:
  /// **'Ya tienes la última versión'**
  String get updateUpToDate;

  /// No description provided for @profile.
  ///
  /// In es, this message translates to:
  /// **'Perfil'**
  String get profile;

  /// No description provided for @login.
  ///
  /// In es, this message translates to:
  /// **'Iniciar sesión'**
  String get login;

  /// No description provided for @register.
  ///
  /// In es, this message translates to:
  /// **'Crear cuenta'**
  String get register;

  /// No description provided for @loginTitle.
  ///
  /// In es, this message translates to:
  /// **'Bienvenido de nuevo'**
  String get loginTitle;

  /// No description provided for @registerTitle.
  ///
  /// In es, this message translates to:
  /// **'Crea tu cuenta'**
  String get registerTitle;

  /// No description provided for @loginSubtitle.
  ///
  /// In es, this message translates to:
  /// **'Inicia sesión con tu usuario o correo'**
  String get loginSubtitle;

  /// No description provided for @registerSubtitle.
  ///
  /// In es, this message translates to:
  /// **'Regístrate para sincronizar tu biblioteca y recap'**
  String get registerSubtitle;

  /// No description provided for @email.
  ///
  /// In es, this message translates to:
  /// **'Correo electrónico'**
  String get email;

  /// No description provided for @username.
  ///
  /// In es, this message translates to:
  /// **'Usuario'**
  String get username;

  /// No description provided for @nickname.
  ///
  /// In es, this message translates to:
  /// **'Nickname'**
  String get nickname;

  /// No description provided for @password.
  ///
  /// In es, this message translates to:
  /// **'Contraseña'**
  String get password;

  /// No description provided for @confirmPassword.
  ///
  /// In es, this message translates to:
  /// **'Confirmar contraseña'**
  String get confirmPassword;

  /// No description provided for @identifier.
  ///
  /// In es, this message translates to:
  /// **'Usuario o correo'**
  String get identifier;

  /// No description provided for @loginAction.
  ///
  /// In es, this message translates to:
  /// **'Entrar'**
  String get loginAction;

  /// No description provided for @registerAction.
  ///
  /// In es, this message translates to:
  /// **'Crear cuenta'**
  String get registerAction;

  /// No description provided for @dontHaveAccount.
  ///
  /// In es, this message translates to:
  /// **'¿No tienes cuenta? Regístrate'**
  String get dontHaveAccount;

  /// No description provided for @alreadyHaveAccount.
  ///
  /// In es, this message translates to:
  /// **'¿Ya tienes cuenta? Inicia sesión'**
  String get alreadyHaveAccount;

  /// No description provided for @loggingIn.
  ///
  /// In es, this message translates to:
  /// **'Iniciando sesión…'**
  String get loggingIn;

  /// No description provided for @registering.
  ///
  /// In es, this message translates to:
  /// **'Creando cuenta…'**
  String get registering;

  /// No description provided for @signOut.
  ///
  /// In es, this message translates to:
  /// **'Cerrar sesión'**
  String get signOut;

  /// No description provided for @checkEmailToVerify.
  ///
  /// In es, this message translates to:
  /// **'Te enviamos un correo para verificar tu cuenta. Abre el enlace en este dispositivo; al volver se iniciará sesión automáticamente.'**
  String get checkEmailToVerify;

  /// No description provided for @emailRequired.
  ///
  /// In es, this message translates to:
  /// **'Escribe tu correo'**
  String get emailRequired;

  /// No description provided for @invalidEmail.
  ///
  /// In es, this message translates to:
  /// **'Correo no válido'**
  String get invalidEmail;

  /// No description provided for @identifierRequired.
  ///
  /// In es, this message translates to:
  /// **'Escribe tu usuario o correo'**
  String get identifierRequired;

  /// No description provided for @usernameRequired.
  ///
  /// In es, this message translates to:
  /// **'Escribe un usuario'**
  String get usernameRequired;

  /// No description provided for @usernameInvalid.
  ///
  /// In es, this message translates to:
  /// **'Usuario: 3-20 caracteres, letras, números o _'**
  String get usernameInvalid;

  /// No description provided for @nicknameRequired.
  ///
  /// In es, this message translates to:
  /// **'Escribe un nickname'**
  String get nicknameRequired;

  /// No description provided for @passwordRequired.
  ///
  /// In es, this message translates to:
  /// **'Escribe una contraseña'**
  String get passwordRequired;

  /// No description provided for @passwordTooShort.
  ///
  /// In es, this message translates to:
  /// **'La contraseña debe tener al menos 8 caracteres'**
  String get passwordTooShort;

  /// No description provided for @passwordNeedsLetterAndDigit.
  ///
  /// In es, this message translates to:
  /// **'La contraseña debe incluir letras y números'**
  String get passwordNeedsLetterAndDigit;

  /// No description provided for @passwordsDontMatch.
  ///
  /// In es, this message translates to:
  /// **'Las contraseñas no coinciden'**
  String get passwordsDontMatch;

  /// No description provided for @confirmPasswordRequired.
  ///
  /// In es, this message translates to:
  /// **'Confirma tu contraseña'**
  String get confirmPasswordRequired;

  /// No description provided for @invalidCredentials.
  ///
  /// In es, this message translates to:
  /// **'Usuario/correo o contraseña incorrectos'**
  String get invalidCredentials;

  /// No description provided for @emailNotConfirmed.
  ///
  /// In es, this message translates to:
  /// **'Debes verificar tu correo antes de iniciar sesión'**
  String get emailNotConfirmed;

  /// No description provided for @resendVerificationEmail.
  ///
  /// In es, this message translates to:
  /// **'Reenviar correo de verificación'**
  String get resendVerificationEmail;

  /// No description provided for @verificationEmailResent.
  ///
  /// In es, this message translates to:
  /// **'Te reenviamos el correo de verificación. Abre el enlace en este dispositivo; al volver se iniciará sesión automáticamente.'**
  String get verificationEmailResent;

  /// No description provided for @emailLinkExpired.
  ///
  /// In es, this message translates to:
  /// **'El enlace de verificación no es válido o ha caducado. Solicita uno nuevo.'**
  String get emailLinkExpired;

  /// No description provided for @emailLinkInvalid.
  ///
  /// In es, this message translates to:
  /// **'No se pudo verificar el correo. Solicita un enlace nuevo.'**
  String get emailLinkInvalid;

  /// No description provided for @usernameTaken.
  ///
  /// In es, this message translates to:
  /// **'Ese usuario ya está en uso'**
  String get usernameTaken;

  /// No description provided for @emailTaken.
  ///
  /// In es, this message translates to:
  /// **'Ese correo ya está registrado'**
  String get emailTaken;

  /// No description provided for @weakPassword.
  ///
  /// In es, this message translates to:
  /// **'La contraseña no cumple los requisitos de seguridad'**
  String get weakPassword;

  /// No description provided for @rateLimited.
  ///
  /// In es, this message translates to:
  /// **'Demasiados intentos. Espera unos minutos.'**
  String get rateLimited;

  /// No description provided for @authNotConfigured.
  ///
  /// In es, this message translates to:
  /// **'Supabase no está configurado'**
  String get authNotConfigured;

  /// No description provided for @authConfigMissingUrl.
  ///
  /// In es, this message translates to:
  /// **'Añade SUPABASE_URL en lib/.env para activar las cuentas.'**
  String get authConfigMissingUrl;

  /// No description provided for @authConfigMissingKey.
  ///
  /// In es, this message translates to:
  /// **'Añade PUBLISHABLE_KEY en lib/.env.'**
  String get authConfigMissingKey;

  /// No description provided for @authConfigMissingEnv.
  ///
  /// In es, this message translates to:
  /// **'No se encontró lib/.env.'**
  String get authConfigMissingEnv;

  /// No description provided for @authNetworkError.
  ///
  /// In es, this message translates to:
  /// **'Sin conexión con el servidor. Inténtalo de nuevo.'**
  String get authNetworkError;

  /// No description provided for @authUnknownError.
  ///
  /// In es, this message translates to:
  /// **'No se pudo completar la operación'**
  String get authUnknownError;

  /// No description provided for @profilePlaylists.
  ///
  /// In es, this message translates to:
  /// **'Playlists del usuario'**
  String get profilePlaylists;

  /// No description provided for @profileNoPlaylists.
  ///
  /// In es, this message translates to:
  /// **'Este usuario aún no tiene playlists'**
  String get profileNoPlaylists;

  /// No description provided for @profileSyncing.
  ///
  /// In es, this message translates to:
  /// **'Sincronizando…'**
  String get profileSyncing;

  /// No description provided for @profileSyncFailed.
  ///
  /// In es, this message translates to:
  /// **'Se sincronizará cuando haya conexión'**
  String get profileSyncFailed;

  /// No description provided for @showPassword.
  ///
  /// In es, this message translates to:
  /// **'Mostrar contraseña'**
  String get showPassword;

  /// No description provided for @hidePassword.
  ///
  /// In es, this message translates to:
  /// **'Ocultar contraseña'**
  String get hidePassword;

  /// No description provided for @accountCreated.
  ///
  /// In es, this message translates to:
  /// **'Cuenta creada'**
  String get accountCreated;

  /// No description provided for @welcomeBack.
  ///
  /// In es, this message translates to:
  /// **'Sesión iniciada'**
  String get welcomeBack;

  /// No description provided for @profileLastSync.
  ///
  /// In es, this message translates to:
  /// **'Sincronizado: {time}'**
  String profileLastSync(String time);

  /// No description provided for @syncNow.
  ///
  /// In es, this message translates to:
  /// **'Sincronizar ahora'**
  String get syncNow;

  /// No description provided for @settingsGeneral.
  ///
  /// In es, this message translates to:
  /// **'General'**
  String get settingsGeneral;

  /// No description provided for @settingsPlayback.
  ///
  /// In es, this message translates to:
  /// **'Reproducción'**
  String get settingsPlayback;

  /// No description provided for @settingsStorage.
  ///
  /// In es, this message translates to:
  /// **'Almacenamiento'**
  String get settingsStorage;

  /// No description provided for @settingsShortcuts.
  ///
  /// In es, this message translates to:
  /// **'Atajos'**
  String get settingsShortcuts;

  /// No description provided for @settingsAccount.
  ///
  /// In es, this message translates to:
  /// **'Cuenta'**
  String get settingsAccount;

  /// No description provided for @signOutHint.
  ///
  /// In es, this message translates to:
  /// **'Cierra tu sesión en este dispositivo.'**
  String get signOutHint;

  /// No description provided for @accountNotSignedIn.
  ///
  /// In es, this message translates to:
  /// **'No hay ninguna sesión iniciada.'**
  String get accountNotSignedIn;

  /// No description provided for @playlistAccentBackground.
  ///
  /// In es, this message translates to:
  /// **'Fondo con acento'**
  String get playlistAccentBackground;

  /// No description provided for @playlistAccentBackgroundHint.
  ///
  /// In es, this message translates to:
  /// **'Tiñe el fondo del detalle con el color de la portada. Desactívalo para dejar el fondo negro y mantener los botones con acento.'**
  String get playlistAccentBackgroundHint;

  /// No description provided for @fullscreenBackdrop.
  ///
  /// In es, this message translates to:
  /// **'Estilo en pantalla completa'**
  String get fullscreenBackdrop;

  /// No description provided for @fullscreenBackdropHint.
  ///
  /// In es, this message translates to:
  /// **'Elige el estilo visual del reproductor en pantalla completa.'**
  String get fullscreenBackdropHint;

  /// No description provided for @fullscreenBackdropLiquid.
  ///
  /// In es, this message translates to:
  /// **'Líquido'**
  String get fullscreenBackdropLiquid;

  /// No description provided for @fullscreenBackdropSpectrum.
  ///
  /// In es, this message translates to:
  /// **'Espectro'**
  String get fullscreenBackdropSpectrum;

  /// No description provided for @fullscreenBackdropNowPlaying.
  ///
  /// In es, this message translates to:
  /// **'Now Playing'**
  String get fullscreenBackdropNowPlaying;

  /// No description provided for @fullscreenSpectrumStyle.
  ///
  /// In es, this message translates to:
  /// **'Efecto del espectro'**
  String get fullscreenSpectrumStyle;

  /// No description provided for @fullscreenSpectrumClassic.
  ///
  /// In es, this message translates to:
  /// **'Clásico'**
  String get fullscreenSpectrumClassic;

  /// No description provided for @fullscreenSpectrumBlocks.
  ///
  /// In es, this message translates to:
  /// **'8 barras'**
  String get fullscreenSpectrumBlocks;

  /// No description provided for @equalizer.
  ///
  /// In es, this message translates to:
  /// **'Ecualizador'**
  String get equalizer;

  /// No description provided for @equalizerEnable.
  ///
  /// In es, this message translates to:
  /// **'Activar ecualizador'**
  String get equalizerEnable;

  /// No description provided for @equalizerPreset.
  ///
  /// In es, this message translates to:
  /// **'Presets'**
  String get equalizerPreset;

  /// No description provided for @equalizerPresetFlat.
  ///
  /// In es, this message translates to:
  /// **'Plano'**
  String get equalizerPresetFlat;

  /// No description provided for @equalizerPresetRock.
  ///
  /// In es, this message translates to:
  /// **'Rock'**
  String get equalizerPresetRock;

  /// No description provided for @equalizerPresetPop.
  ///
  /// In es, this message translates to:
  /// **'Pop'**
  String get equalizerPresetPop;

  /// No description provided for @equalizerPresetJazz.
  ///
  /// In es, this message translates to:
  /// **'Jazz'**
  String get equalizerPresetJazz;

  /// No description provided for @equalizerPresetBass.
  ///
  /// In es, this message translates to:
  /// **'Graves'**
  String get equalizerPresetBass;

  /// No description provided for @equalizerPresetTreble.
  ///
  /// In es, this message translates to:
  /// **'Agudos'**
  String get equalizerPresetTreble;

  /// No description provided for @equalizerPresetVocal.
  ///
  /// In es, this message translates to:
  /// **'Voz'**
  String get equalizerPresetVocal;

  /// No description provided for @equalizerPresetClassical.
  ///
  /// In es, this message translates to:
  /// **'Clásica'**
  String get equalizerPresetClassical;

  /// No description provided for @equalizerHint.
  ///
  /// In es, this message translates to:
  /// **'Ajusta las 10 bandas entre -12 y +12 dB. El ajuste se guarda automáticamente.'**
  String get equalizerHint;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) => <String>[
    'en',
    'es',
    'ja',
    'ko',
    'pt',
    'ru',
    'zh',
  ].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when language+country codes are specified.
  switch (locale.languageCode) {
    case 'pt':
      {
        switch (locale.countryCode) {
          case 'BR':
            return AppLocalizationsPtBr();
        }
        break;
      }
  }

  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
    case 'es':
      return AppLocalizationsEs();
    case 'ja':
      return AppLocalizationsJa();
    case 'ko':
      return AppLocalizationsKo();
    case 'pt':
      return AppLocalizationsPt();
    case 'ru':
      return AppLocalizationsRu();
    case 'zh':
      return AppLocalizationsZh();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
