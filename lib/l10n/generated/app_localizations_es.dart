// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Spanish Castilian (`es`).
class AppLocalizationsEs extends AppLocalizations {
  AppLocalizationsEs([String locale = 'es']) : super(locale);

  @override
  String get appTitle => 'Scrup';

  @override
  String get home => 'Inicio';

  @override
  String get library => 'Biblioteca';

  @override
  String get settings => 'Configuración';

  @override
  String get backToPlaylists => 'Volver a playlists';

  @override
  String playbackErrorWithDetails(String details) {
    return 'Error de reproducción: $details';
  }

  @override
  String get searchHint => 'Buscar canciones en YouTube…';

  @override
  String get recentTitle => 'Recientes';

  @override
  String get yourLikes => 'Tus me gusta';

  @override
  String get recentPlaylistsTitle => 'Playlists recientes';

  @override
  String get addToPlaylist => 'Añadir a playlist';

  @override
  String get recentEmptyTitle => 'Aún no has reproducido nada';

  @override
  String get recentEmptyHint => 'Usa la búsqueda de arriba para empezar';

  @override
  String get backToHome => 'Volver al inicio';

  @override
  String get searchTitle => 'Buscar';

  @override
  String get filterPlaylists => 'Filtrar playlists…';

  @override
  String get searchStartHint => 'Busca una canción para empezar a reproducirla';

  @override
  String get searchNoResults => 'Sin resultados. Prueba otra búsqueda.';

  @override
  String get cantCreatePlaylist => 'No se pudo crear la playlist';

  @override
  String playlistCreated(String name) {
    return 'Playlist \"$name\" creada';
  }

  @override
  String get deletePlaylistTitle => 'Eliminar playlist';

  @override
  String confirmDeletePlaylist(String name) {
    return '¿Eliminar \"$name\"?';
  }

  @override
  String get confirmRemoveTrackTitle => '¿Quitar de la playlist?';

  @override
  String confirmRemoveTrackBody(String name) {
    return '\"$name\" se quitará de esta playlist.';
  }

  @override
  String get cancel => 'Cancelar';

  @override
  String get delete => 'Eliminar';

  @override
  String get playlistDeleted => 'Playlist eliminada';

  @override
  String get playlistsTitle => 'Playlists';

  @override
  String get listViewTooltip => 'Vista de lista';

  @override
  String get gridViewTooltip => 'Vista de cuadrícula';

  @override
  String get noPlaylists => 'Aún no tienes playlists';

  @override
  String get createOneHere => 'Crea una desde aquí';

  @override
  String songCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count canciones',
      one: '1 canción',
    );
    return '$_temp0';
  }

  @override
  String get newPlaylist => 'Nueva playlist';

  @override
  String get newPlaylistHint => 'Crea una nueva';

  @override
  String get playlistName => 'Nombre';

  @override
  String get playlistNameHint => 'Mi playlist';

  @override
  String get descriptionOptional => 'Descripción (opcional)';

  @override
  String get descriptionHint => '¿De qué trata esta playlist?';

  @override
  String get description => 'Descripción';

  @override
  String get noCover => 'Sin portada';

  @override
  String get chooseImage => 'Elegir imagen';

  @override
  String get changeImage => 'Cambiar';

  @override
  String get removeImage => 'Quitar imagen';

  @override
  String get images => 'Imágenes';

  @override
  String get create => 'Crear';

  @override
  String get play => 'Reproducir';

  @override
  String get playShuffled => 'Reproducir en aleatorio';

  @override
  String get emptyPlaylist => 'Playlist vacía';

  @override
  String get emptyPlaylistHint => 'Añade canciones desde la búsqueda';

  @override
  String get removeFromPlaylist => 'Quitar de la playlist';

  @override
  String get changeCover => 'Cambiar portada';

  @override
  String get editPlaylist => 'Editar playlist';

  @override
  String get edit => 'Editar';

  @override
  String get playlistUpdated => 'Playlist actualizada';

  @override
  String get cantSaveChanges => 'No se pudo guardar los cambios';

  @override
  String get lessThanOneMinute => 'menos de 1 min';

  @override
  String durationMinutes(int m) {
    return '$m min';
  }

  @override
  String durationHours(int h) {
    return '$h h';
  }

  @override
  String durationHoursMinutes(int h, int m) {
    return '$h h $m min';
  }

  @override
  String playlistMeta(String songs, String duration) {
    return '$songs · $duration';
  }

  @override
  String get coverFromTrack => 'Portada desde una canción';

  @override
  String get coverFromTrackLabel => 'Portada de una canción';

  @override
  String get currentCover => 'Portada actual';

  @override
  String get removeCover => 'Quitar portada';

  @override
  String get save => 'Guardar';

  @override
  String get nothingPlaying => 'Sin reproducción';

  @override
  String downloadingPercent(int percent) {
    return 'Descargando… $percent%';
  }

  @override
  String get preparing => 'Preparando…';

  @override
  String get shuffleOn => 'Aleatorio: activo';

  @override
  String get shuffle => 'Aleatorio';

  @override
  String get playlistFilterHint => 'Filtrar canciones';

  @override
  String get searchPlaylists => 'Buscar playlists';

  @override
  String get noMatchingPlaylists => 'Ninguna playlist coincide';

  @override
  String get playlistNoResults => 'Ninguna canción coincide';

  @override
  String get previous => 'Anterior';

  @override
  String get pause => 'Pausar';

  @override
  String get next => 'Siguiente';

  @override
  String get repeatOff => 'Repetir: desactivado';

  @override
  String get repeatAll => 'Repetir: toda la cola';

  @override
  String get repeatOne => 'Repetir: canción actual';

  @override
  String get radioOn => 'Radio: activa';

  @override
  String get radioOff => 'Radio: inactiva';

  @override
  String get removeFromFavorites => 'Quitar de favoritos';

  @override
  String get addToFavorites => 'Añadir a favoritos';

  @override
  String get unmute => 'Activar sonido';

  @override
  String get mute => 'Silenciar';

  @override
  String get unknownArtist => 'Artista desconocido';

  @override
  String get queue => 'Cola';

  @override
  String get queueTitle => 'Cola de reproducción';

  @override
  String get nowPlayingLabel => 'Reproduciendo ahora';

  @override
  String get creditsLabel => 'Créditos';

  @override
  String get aboutArtist => 'Sobre el artista';

  @override
  String get queueEmpty => 'La cola está vacía';

  @override
  String get queueEmptyHint =>
      'Reproduce una playlist o una canción para verla aquí';

  @override
  String get minimize => 'Minimizar';

  @override
  String get restore => 'Restaurar';

  @override
  String get maximize => 'Maximizar';

  @override
  String get close => 'Cerrar';

  @override
  String get noPlaylistsYet => 'No tienes playlists todavía. Crea una nueva.';

  @override
  String get addedToPlaylist => 'Añadida a la playlist';

  @override
  String get alreadyInPlaylist => 'Ya está en esta playlist';

  @override
  String get playerAnimation => 'Animación del reproductor';

  @override
  String get playerAnimationHint =>
      'Degradado animado en el player y las barras en reproducción';

  @override
  String get playerAnimationEnabled => 'Usar animación';

  @override
  String get playlistNamePrompt => 'Nombre de la playlist';

  @override
  String cantPlay(String error) {
    return 'No se pudo reproducir: $error';
  }

  @override
  String get language => 'Idioma';

  @override
  String get languageHint =>
      'El idioma de la interfaz se guarda entre sesiones';

  @override
  String get cache => 'Caché';

  @override
  String get cacheHint =>
      'Las canciones descargadas se guardan localmente para reproducir más rápido y sin conexión';

  @override
  String get paletteCacheTitle => 'Colores de portadas';

  @override
  String get paletteCacheHint =>
      'Cada portada guarda 3 colores para el fondo fullscreen; el acento de controles y lyrics se deriva de ellos.';

  @override
  String paletteCacheEntries(int n) {
    return 'Portadas en caché: $n';
  }

  @override
  String get paletteRecalc => 'Recalcular';

  @override
  String get recalcColors => 'Recalcular colores';

  @override
  String get reloadArtworks => 'Recargar artworks';

  @override
  String get playlistCoverStyle => 'Estilo de portada';

  @override
  String get playlistCoverStyleFull => 'Portada completa';

  @override
  String get playlistCoverStyleFlat => 'Acento plano';

  @override
  String get createPlaylistFromAlbum => 'Crear playlist con este álbum';

  @override
  String get colorsUpdated => 'Colores actualizados';

  @override
  String get playlistLabel => 'Playlist';

  @override
  String cacheUsed(String used, String limit) {
    return '$used de $limit';
  }

  @override
  String cacheFiles(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count archivos',
      one: '1 archivo',
    );
    return '$_temp0';
  }

  @override
  String get refresh => 'Actualizar';

  @override
  String get clearCache => 'Vaciar caché';

  @override
  String get confirmClearCacheTitle => 'Vaciar caché';

  @override
  String get confirmClearCacheBody =>
      'Se eliminarán todas las canciones descargadas. Deberás volver a descargarlas para reproducirlas.';

  @override
  String get cacheCleared => 'Caché vaciada';

  @override
  String get cantClearCache => 'No se pudo vaciar el caché';

  @override
  String get openFolder => 'Abrir carpeta';

  @override
  String get cacheLimit => 'Límite del caché';

  @override
  String get cacheLimitHint =>
      'Espacio máximo en disco para las canciones descargadas';

  @override
  String get downloadsDialogTitle => 'Descargas';

  @override
  String get downloadsByPlaylist => 'Por playlist';

  @override
  String get downloadsAll => 'Todas';

  @override
  String get downloadsEmpty => 'No hay canciones descargadas';

  @override
  String deleteDownloadConfirm(String name) {
    return '¿Eliminar \"$name\" de la caché? Tendrás que volver a descargarla para reproducirla sin conexión.';
  }

  @override
  String get about => 'Acerca de';

  @override
  String get version => 'Versión';

  @override
  String get discordPresence => 'Presencia de Discord';

  @override
  String get discordPresenceHint =>
      'Muestra en tu perfil de Discord la canción que estás escuchando';

  @override
  String get discordEnabled => 'Activar presencia';

  @override
  String get editMetadata => 'Editar metadatos';

  @override
  String get metadataTitle => 'Título';

  @override
  String get metadataArtist => 'Artista';

  @override
  String get metadataAlbum => 'Álbum';

  @override
  String get metadataCoverUrl => 'URL de la portada';

  @override
  String get metadataSaved => 'Metadatos actualizados';

  @override
  String get metadataSearchDeezer => 'Buscar en Deezer';

  @override
  String get metadataNotFound => 'No se encontró metadata en Deezer';

  @override
  String get metadataCoverError => 'No se pudo copiar la imagen';

  @override
  String get metadataSearchOnline => 'Buscar en línea';

  @override
  String get metadataOnlineHint =>
      'Título y artista (o pega una URL de Spotify)';

  @override
  String get metadataNoResults => 'Sin resultados';

  @override
  String get metadataApply => 'Aplicar';

  @override
  String get metadataSearchHint =>
      'Deezer buscará con el título y artista de este formulario';

  @override
  String get lyrics => 'Letras';

  @override
  String get lyricsTitle => 'Letras';

  @override
  String get syncLyrics => 'Sincronizar';

  @override
  String get refreshLyrics => 'Buscar letras';

  @override
  String get lyricsNoTrack => 'Sin reproducción';

  @override
  String get lyricsNotFound => 'No se encontraron letras';

  @override
  String get lyricsNotFoundHint =>
      'Prueba a corregir el artista o el título desde Editar metadatos';

  @override
  String get karaokeSweep => 'Karaoke';

  @override
  String get karaokeSweepHint =>
      'Ilumina la letra palabra por palabra al ritmo de la canción';

  @override
  String get done => 'Listo';

  @override
  String get importSpotify => 'Importar playlist';

  @override
  String get spotifyUrlHint =>
      'Enlace de playlist de Spotify, YouTube o Apple Music';

  @override
  String get importAction => 'Importar';

  @override
  String get spotifyFetchError =>
      'No se pudo leer la playlist (¿enlace correcto y pública?)';

  @override
  String get importNetworkError =>
      'No se pudo conectar con el servicio (revisa tu conexión a internet)';

  @override
  String get spotifyNoMatch => 'Sin coincidencia';

  @override
  String spotifyTruncated(int limit) {
    return 'Playlist grande: sin Spotify Premium solo se importan las primeras $limit pistas.';
  }

  @override
  String get karaokeSweepOn => 'Karaoke: activo';

  @override
  String get karaokeSweepOff => 'Karaoke: inactivo';

  @override
  String get skipSilence => 'Omitir silencios';

  @override
  String get skipSilenceHint =>
      'Salta automáticamente los huecos sin música durante la reproducción';

  @override
  String get syncLyricsTitle => 'Sincronización de letras';

  @override
  String get syncCurrent => 'Actual';

  @override
  String get lyricsSearchNoResults => 'No se encontraron resultados';

  @override
  String get lyricsSearchError => 'Error al buscar letras';

  @override
  String get lyricsSearchHint => 'Buscar letras (título artista)';

  @override
  String get editLyrics => 'Editar letra';

  @override
  String get useLyrics => 'Usar letra';

  @override
  String get editLyricsHint => 'Pega el LRC aquí: [mm:ss.xx] texto por línea';

  @override
  String get searchLyrics => 'Buscar letras';

  @override
  String get shareLyrics => 'Compartir letra';

  @override
  String get saveAsImage => 'Guardar imagen';

  @override
  String get copyText => 'Copiar';

  @override
  String get copyLink => 'Copiar enlace de YouTube';

  @override
  String get linkCopied => 'Enlace copiado';

  @override
  String get imageCopied => 'Imagen copiada al portapapeles';

  @override
  String get imageSaved => 'Imagen guardada';

  @override
  String get shareRoundedCorners => 'Esquinas redondeadas';

  @override
  String get shareSelectLines => 'Selecciona hasta 3 líneas';

  @override
  String get shareContinue => 'Continuar';

  @override
  String get shareBackToSelection => 'Volver a la selección';

  @override
  String get shareSavedToGallery => 'Imagen guardada en tus imágenes';

  @override
  String get shareSaveError => 'No se pudo guardar la imagen';

  @override
  String selectedLinesCount(int count, int max) {
    return '$count de $max lineas seleccionadas';
  }

  @override
  String get shareBorder => 'Con borde';

  @override
  String shareOnSite(String site) {
    return 'Compartir en $site';
  }

  @override
  String lineOfTotal(int index, int total) {
    return '$index de $total';
  }

  @override
  String get audioOutput => 'Salida de audio';

  @override
  String get keyboardShortcuts => 'Atajos de teclado';

  @override
  String get interfaceSection => 'Interfaz';

  @override
  String get resetPanelSizes => 'Restablecer tamaño de los paneles';

  @override
  String get resetPanelSizesHint =>
      'Devuelve el ancho de la barra lateral y de la cola a sus valores predeterminados.';

  @override
  String get shortcutPlayPause => 'Reproducir / Pausar';

  @override
  String get shortcutNext => 'Siguiente canción';

  @override
  String get shortcutPrevious => 'Canción anterior';

  @override
  String get shortcutSeekForward => 'Adelantar 10s';

  @override
  String get shortcutSeekBackward => 'Retroceder 10s';

  @override
  String get shortcutVolumeUp => 'Subir volumen 5%';

  @override
  String get shortcutVolumeDown => 'Bajar volumen 5%';

  @override
  String get shortcutMute => 'Silenciar / Restaurar sonido';

  @override
  String get shortcutToggleLyrics => 'Mostrar / ocultar letras';

  @override
  String get shortcutToggleQueue => 'Mostrar / ocultar cola';

  @override
  String get shortcutToggleSettings => 'Mostrar / ocultar configuración';

  @override
  String get shortcutClosePanel => 'Cerrar panel abierto';

  @override
  String get shortcutFullscreen => 'Pantalla completa';

  @override
  String get shortcutToggleShuffle => 'Alternar modo aleatorio';

  @override
  String get shortcutToggleRepeat => 'Alternar repetición';

  @override
  String get shortcutToggleRadio => 'Alternar modo radio';

  @override
  String get shortcutToggleFavorite => 'Agregar / quitar de favoritos';

  @override
  String get shortcutCategoryPlayback => 'Reproducción';

  @override
  String get shortcutCategoryVolume => 'Volumen';

  @override
  String get shortcutCategoryNavigation => 'Navegación';

  @override
  String get shortcutCategoryModes => 'Modos';

  @override
  String get shortcutMouseBack => 'Canción anterior (ratón)';

  @override
  String get shortcutMouseForward => 'Siguiente canción (ratón)';

  @override
  String get provider => 'Proveedor:';

  @override
  String get providerAll => 'Todos los proveedores';

  @override
  String get providerBetterLyrics => 'Better Lyrics';

  @override
  String get providerBiniLyrics => 'BiniLyrics';

  @override
  String get providerQq => 'QQ Music · palabra a palabra';

  @override
  String get providerKpoe => 'KPoe · palabra a palabra';

  @override
  String get providerLrclib => 'LRCLIB · línea';

  @override
  String get searchArtistsSection => 'Artista';

  @override
  String get searchFilterAll => 'Todos';

  @override
  String get searchFilterSongs => 'Canciones';

  @override
  String get searchFilterArtists => 'Artistas';

  @override
  String searchArtistPlaying(String name) {
    return 'Reproduciendo $name';
  }

  @override
  String get artistTopTracks => 'Populares';

  @override
  String get artistAlbums => 'Albums';

  @override
  String get artistSingles => 'Singles';

  @override
  String get artistSubscribers => 'suscriptores';

  @override
  String get artistDetailEmpty => 'No se pudo cargar este artista.';

  @override
  String get retry => 'Reintentar';

  @override
  String get playAll => 'Reproducir todo';

  @override
  String get visitedArtistsTitle => 'Artistas visitados';

  @override
  String get recapTitle => 'Tu Recap';

  @override
  String get recapBannerSubtitle =>
      'Tiempo de escucha, canciones, artistas y playlists top';

  @override
  String get recapRangeAll => 'Todo';

  @override
  String get recapRangeMonth => '30 días';

  @override
  String get recapRangeWeek => '7 días';

  @override
  String get recapTotalTime => 'Tiempo total de escucha';

  @override
  String recapHoursMinutes(int h, int m) {
    return '$h h $m min';
  }

  @override
  String recapMinutes(int m) {
    return '$m min';
  }

  @override
  String get recapTopTracks => 'Canciones más escuchadas';

  @override
  String get recapTopArtists => 'Artistas más escuchados';

  @override
  String get recapTopPlaylists => 'Playlists más escuchadas';

  @override
  String get recapDeletedPlaylist => 'Playlist eliminada';

  @override
  String get recapEmpty => 'Reproduce música para construir tu recap';

  @override
  String get libraryAlbumsTitle => 'Álbumes con canciones de tu biblioteca';

  @override
  String get trendingTitle => 'Tendencias de la semana';

  @override
  String get crossfade => 'Crossfade';

  @override
  String get crossfadeHint =>
      'Fundido entre canciones: la siguiente pista empieza antes de que termine la actual';

  @override
  String get back => 'Atrás';

  @override
  String get downloadPlaylist => 'Descargar playlist';

  @override
  String get downloadPlaylistHint =>
      'Descarga todas las pistas para escuchar sin conexión';

  @override
  String get availableOffline => 'Disponible sin conexión';

  @override
  String get player => 'Reproductor';

  @override
  String searchCacheInfo(int count) {
    return '$count búsquedas en caché · perfiles de artista por 24 h';
  }

  @override
  String get savedAlbumsTitle => 'Albums guardados';

  @override
  String get albumSaved => 'Album guardado en tu biblioteca';

  @override
  String get albumRemoved => 'Album quitado de tu biblioteca';

  @override
  String get saveAlbum => 'Guardar album';

  @override
  String get removeAlbum => 'Quitar de biblioteca';

  @override
  String get libraryTabAlbums => 'Álbumes';

  @override
  String get libraryTabSongs => 'Canciones';

  @override
  String get checkForUpdates => 'Buscar actualizaciones';

  @override
  String get updateAvailableTitle => 'Nueva versión disponible';

  @override
  String get updateDownloading => 'Descargando…';

  @override
  String get updateError => 'No se pudo actualizar. Inténtalo de nuevo.';

  @override
  String get updateLater => 'Más tarde';

  @override
  String get updateOpenRelease => 'Abrir página del release';

  @override
  String get updateDownloadAndInstall => 'Descargar e instalar';

  @override
  String get updateInstalling => 'Instalando la actualización…';

  @override
  String get updateUpToDate => 'Ya tienes la última versión';

  @override
  String get profile => 'Perfil';

  @override
  String get login => 'Iniciar sesión';

  @override
  String get register => 'Crear cuenta';

  @override
  String get loginTitle => 'Bienvenido de nuevo';

  @override
  String get registerTitle => 'Crea tu cuenta';

  @override
  String get loginSubtitle => 'Inicia sesión con tu usuario o correo';

  @override
  String get registerSubtitle =>
      'Regístrate para sincronizar tu biblioteca y recap';

  @override
  String get email => 'Correo electrónico';

  @override
  String get username => 'Usuario';

  @override
  String get nickname => 'Nickname';

  @override
  String get password => 'Contraseña';

  @override
  String get confirmPassword => 'Confirmar contraseña';

  @override
  String get identifier => 'Usuario o correo';

  @override
  String get loginAction => 'Entrar';

  @override
  String get registerAction => 'Crear cuenta';

  @override
  String get dontHaveAccount => '¿No tienes cuenta? Regístrate';

  @override
  String get alreadyHaveAccount => '¿Ya tienes cuenta? Inicia sesión';

  @override
  String get loggingIn => 'Iniciando sesión…';

  @override
  String get registering => 'Creando cuenta…';

  @override
  String get signOut => 'Cerrar sesión';

  @override
  String get checkEmailToVerify =>
      'Te enviamos un correo para verificar tu cuenta. Abre el enlace en este dispositivo; al volver se iniciará sesión automáticamente.';

  @override
  String get emailRequired => 'Escribe tu correo';

  @override
  String get invalidEmail => 'Correo no válido';

  @override
  String get identifierRequired => 'Escribe tu usuario o correo';

  @override
  String get usernameRequired => 'Escribe un usuario';

  @override
  String get usernameInvalid => 'Usuario: 3-20 caracteres, letras, números o _';

  @override
  String get nicknameRequired => 'Escribe un nickname';

  @override
  String get passwordRequired => 'Escribe una contraseña';

  @override
  String get passwordTooShort =>
      'La contraseña debe tener al menos 8 caracteres';

  @override
  String get passwordNeedsLetterAndDigit =>
      'La contraseña debe incluir letras y números';

  @override
  String get passwordsDontMatch => 'Las contraseñas no coinciden';

  @override
  String get confirmPasswordRequired => 'Confirma tu contraseña';

  @override
  String get invalidCredentials => 'Usuario/correo o contraseña incorrectos';

  @override
  String get emailNotConfirmed =>
      'Debes verificar tu correo antes de iniciar sesión';

  @override
  String get resendVerificationEmail => 'Reenviar correo de verificación';

  @override
  String get verificationEmailResent =>
      'Te reenviamos el correo de verificación. Abre el enlace en este dispositivo; al volver se iniciará sesión automáticamente.';

  @override
  String get emailLinkExpired =>
      'El enlace de verificación no es válido o ha caducado. Solicita uno nuevo.';

  @override
  String get emailLinkInvalid =>
      'No se pudo verificar el correo. Solicita un enlace nuevo.';

  @override
  String get usernameTaken => 'Ese usuario ya está en uso';

  @override
  String get emailTaken => 'Ese correo ya está registrado';

  @override
  String get weakPassword =>
      'La contraseña no cumple los requisitos de seguridad';

  @override
  String get rateLimited => 'Demasiados intentos. Espera unos minutos.';

  @override
  String get authNotConfigured => 'Supabase no está configurado';

  @override
  String get authConfigMissingUrl =>
      'Añade SUPABASE_URL en lib/.env para activar las cuentas.';

  @override
  String get authConfigMissingKey => 'Añade PUBLISHABLE_KEY en lib/.env.';

  @override
  String get authConfigMissingEnv => 'No se encontró lib/.env.';

  @override
  String get authNetworkError =>
      'Sin conexión con el servidor. Inténtalo de nuevo.';

  @override
  String get authUnknownError => 'No se pudo completar la operación';

  @override
  String get profilePlaylists => 'Playlists del usuario';

  @override
  String get profileNoPlaylists => 'Este usuario aún no tiene playlists';

  @override
  String get profileSyncing => 'Sincronizando…';

  @override
  String get profileSyncFailed => 'Se sincronizará cuando haya conexión';

  @override
  String get showPassword => 'Mostrar contraseña';

  @override
  String get hidePassword => 'Ocultar contraseña';

  @override
  String get accountCreated => 'Cuenta creada';

  @override
  String get welcomeBack => 'Sesión iniciada';

  @override
  String profileLastSync(String time) {
    return 'Sincronizado: $time';
  }

  @override
  String get syncNow => 'Sincronizar ahora';

  @override
  String get settingsGeneral => 'General';

  @override
  String get settingsPlayback => 'Reproducción';

  @override
  String get settingsStorage => 'Almacenamiento';

  @override
  String get settingsShortcuts => 'Atajos';

  @override
  String get settingsAccount => 'Cuenta';

  @override
  String get signOutHint => 'Cierra tu sesión en este dispositivo.';

  @override
  String get accountNotSignedIn => 'No hay ninguna sesión iniciada.';

  @override
  String get playlistAccentBackground => 'Fondo con acento';

  @override
  String get playlistAccentBackgroundHint =>
      'Tiñe el fondo del detalle con el color de la portada. Desactívalo para dejar el fondo negro y mantener los botones con acento.';

  @override
  String get fullscreenBackdrop => 'Estilo en pantalla completa';

  @override
  String get fullscreenBackdropHint =>
      'Elige el estilo visual del reproductor en pantalla completa.';

  @override
  String get fullscreenBackdropLiquid => 'Líquido';

  @override
  String get fullscreenBackdropSpectrum => 'Espectro';

  @override
  String get fullscreenBackdropNowPlaying => 'Now Playing';

  @override
  String get fullscreenSpectrumStyle => 'Efecto del espectro';

  @override
  String get fullscreenSpectrumClassic => 'Clásico';

  @override
  String get fullscreenSpectrumBlocks => '8 barras';

  @override
  String get equalizer => 'Ecualizador';

  @override
  String get equalizerEnable => 'Activar ecualizador';

  @override
  String get equalizerPreset => 'Presets';

  @override
  String get equalizerPresetFlat => 'Plano';

  @override
  String get equalizerPresetRock => 'Rock';

  @override
  String get equalizerPresetPop => 'Pop';

  @override
  String get equalizerPresetJazz => 'Jazz';

  @override
  String get equalizerPresetBass => 'Graves';

  @override
  String get equalizerPresetTreble => 'Agudos';

  @override
  String get equalizerPresetVocal => 'Voz';

  @override
  String get equalizerPresetClassical => 'Clásica';

  @override
  String get equalizerHint =>
      'Ajusta las 10 bandas entre -12 y +12 dB. El ajuste se guarda automáticamente.';
}
