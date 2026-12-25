// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Russian (`ru`).
class AppLocalizationsRu extends AppLocalizations {
  AppLocalizationsRu([String locale = 'ru']) : super(locale);

  @override
  String get appTitle => 'Scrup';

  @override
  String get home => 'Главная';

  @override
  String get library => 'Библиотека';

  @override
  String get settings => 'Настройки';

  @override
  String get backToPlaylists => 'Вернуться к плейлистам';

  @override
  String playbackErrorWithDetails(String details) {
    return 'Ошибка воспроизведения: $details';
  }

  @override
  String get searchHint => 'Искать песни на YouTube…';

  @override
  String get recentTitle => 'Недавние';

  @override
  String get yourLikes => 'Твои лайки';

  @override
  String get recentPlaylistsTitle => 'Playlists recientes';

  @override
  String get addToPlaylist => 'Добавить в плейлист';

  @override
  String get recentEmptyTitle => 'Вы ещё ничего не воспроизводили';

  @override
  String get recentEmptyHint => 'Используйте поиск выше, чтобы начать';

  @override
  String get backToHome => 'Вернуться на главную';

  @override
  String get searchTitle => 'Поиск';

  @override
  String get filterPlaylists => 'Фильтровать плейлисты…';

  @override
  String get searchStartHint =>
      'Найдите песню, чтобы начать её воспроизведение';

  @override
  String get searchNoResults => 'Ничего не найдено. Попробуйте другой запрос.';

  @override
  String get cantCreatePlaylist => 'Не удалось создать плейлист';

  @override
  String playlistCreated(String name) {
    return 'Плейлист \"$name\" создан';
  }

  @override
  String get deletePlaylistTitle => 'Удалить плейлист';

  @override
  String confirmDeletePlaylist(String name) {
    return 'Удалить \"$name\"?';
  }

  @override
  String get confirmRemoveTrackTitle => 'Убрать из плейлиста?';

  @override
  String confirmRemoveTrackBody(String name) {
    return '«$name» будет убрана из этого плейлиста.';
  }

  @override
  String get cancel => 'Отмена';

  @override
  String get delete => 'Удалить';

  @override
  String get playlistDeleted => 'Плейлист удалён';

  @override
  String get playlistsTitle => 'Плейлисты';

  @override
  String get listViewTooltip => 'Вид списком';

  @override
  String get gridViewTooltip => 'Вид сеткой';

  @override
  String get noPlaylists => 'Плейлистов пока нет';

  @override
  String get createOneHere => 'Создайте его здесь';

  @override
  String songCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count песни',
      many: '$count песен',
      few: '$count песни',
      one: '$count песня',
    );
    return '$_temp0';
  }

  @override
  String get newPlaylist => 'Новый плейлист';

  @override
  String get newPlaylistHint => 'Создать новый';

  @override
  String get playlistName => 'Название';

  @override
  String get playlistNameHint => 'Мой плейлист';

  @override
  String get descriptionOptional => 'Описание (необязательно)';

  @override
  String get descriptionHint => 'О чём этот плейлист?';

  @override
  String get description => 'Описание';

  @override
  String get noCover => 'Без обложки';

  @override
  String get chooseImage => 'Выбрать изображение';

  @override
  String get changeImage => 'Изменить';

  @override
  String get removeImage => 'Убрать изображение';

  @override
  String get images => 'Изображения';

  @override
  String get create => 'Создать';

  @override
  String get play => 'Воспроизвести';

  @override
  String get playShuffled => 'Воспроизвести вперемешку';

  @override
  String get emptyPlaylist => 'Пустой плейлист';

  @override
  String get emptyPlaylistHint => 'Добавьте песни через поиск';

  @override
  String get removeFromPlaylist => 'Убрать из плейлиста';

  @override
  String get changeCover => 'Изменить обложку';

  @override
  String get editPlaylist => 'Изменить плейлист';

  @override
  String get edit => 'Изменить';

  @override
  String get playlistUpdated => 'Плейлист обновлён';

  @override
  String get cantSaveChanges => 'Не удалось сохранить изменения';

  @override
  String get lessThanOneMinute => 'меньше 1 мин';

  @override
  String durationMinutes(int m) {
    return '$m мин';
  }

  @override
  String durationHours(int h) {
    return '$h ч';
  }

  @override
  String durationHoursMinutes(int h, int m) {
    return '$h ч $m мин';
  }

  @override
  String playlistMeta(String songs, String duration) {
    return '$songs · $duration';
  }

  @override
  String get coverFromTrack => 'Обложка из песни';

  @override
  String get coverFromTrackLabel => 'Обложка из песни';

  @override
  String get currentCover => 'Текущая обложка';

  @override
  String get removeCover => 'Убрать обложку';

  @override
  String get save => 'Сохранить';

  @override
  String get nothingPlaying => 'Ничего не играет';

  @override
  String downloadingPercent(int percent) {
    return 'Загрузка… $percent%';
  }

  @override
  String get preparing => 'Подготовка…';

  @override
  String get shuffleOn => 'Перемешать: вкл';

  @override
  String get shuffle => 'Перемешать';

  @override
  String get playlistFilterHint => 'Фильтр песен';

  @override
  String get searchPlaylists => 'Buscar playlists';

  @override
  String get noMatchingPlaylists => 'Ninguna playlist coincide';

  @override
  String get playlistNoResults => 'Нет подходящих песен';

  @override
  String get previous => 'Предыдущая';

  @override
  String get pause => 'Пауза';

  @override
  String get next => 'Следующая';

  @override
  String get repeatOff => 'Повтор: выкл';

  @override
  String get repeatAll => 'Повтор: вся очередь';

  @override
  String get repeatOne => 'Повтор: текущая песня';

  @override
  String get radioOn => 'Радио: вкл';

  @override
  String get radioOff => 'Радио: выкл';

  @override
  String get removeFromFavorites => 'Убрать из избранного';

  @override
  String get addToFavorites => 'Добавить в избранное';

  @override
  String get unmute => 'Включить звук';

  @override
  String get mute => 'Выключить звук';

  @override
  String get unknownArtist => 'Неизвестный исполнитель';

  @override
  String get queue => 'Очередь';

  @override
  String get queueTitle => 'Очередь воспроизведения';

  @override
  String get nowPlayingLabel => 'Сейчас играет';

  @override
  String get creditsLabel => 'Сведения об участниках';

  @override
  String get aboutArtist => 'Об исполнителе';

  @override
  String get queueEmpty => 'Очередь пуста';

  @override
  String get queueEmptyHint =>
      'Воспроизведите плейлист или песню, чтобы увидеть её здесь';

  @override
  String get minimize => 'Свернуть';

  @override
  String get restore => 'Восстановить';

  @override
  String get maximize => 'Развернуть';

  @override
  String get close => 'Закрыть';

  @override
  String get noPlaylistsYet => 'У вас ещё нет плейлистов. Создайте новый.';

  @override
  String get addedToPlaylist => 'Добавлено в плейлист';

  @override
  String get alreadyInPlaylist => 'Уже в этом плейлисте';

  @override
  String get playerAnimation => 'Анимация плеера';

  @override
  String get playerAnimationHint =>
      'Анимированный градиент в плеере и индикатор воспроизведения';

  @override
  String get playerAnimationEnabled => 'Использовать анимацию';

  @override
  String get playlistNamePrompt => 'Название плейлиста';

  @override
  String cantPlay(String error) {
    return 'Не удалось воспроизвести: $error';
  }

  @override
  String get language => 'Язык';

  @override
  String get languageHint => 'Язык интерфейса сохраняется между сеансами';

  @override
  String get cache => 'Кэш';

  @override
  String get cacheHint =>
      'Скачанные песни хранятся локально для более быстрого воспроизведения';

  @override
  String get paletteCacheTitle => 'Цвета обложек';

  @override
  String get paletteCacheHint =>
      'Каждая обложка хранит 3 цвета для фона на весь экран; акцент элементов и текстов выводится из них.';

  @override
  String paletteCacheEntries(int n) {
    return 'Обложек в кэше: $n';
  }

  @override
  String get paletteRecalc => 'Пересчитать';

  @override
  String get recalcColors => 'Пересчитать цвета';

  @override
  String get reloadArtworks => 'Перезагрузить обложки';

  @override
  String get playlistCoverStyle => 'Estilo de portada';

  @override
  String get playlistCoverStyleFull => 'Portada completa';

  @override
  String get playlistCoverStyleFlat => 'Acento plano';

  @override
  String get createPlaylistFromAlbum => 'Создать плейлист из этого альбома';

  @override
  String get colorsUpdated => 'Цвета обновлены';

  @override
  String get playlistLabel => 'Плейлист';

  @override
  String cacheUsed(String used, String limit) {
    return '$used из $limit';
  }

  @override
  String cacheFiles(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count файлов',
      many: '$count файлов',
      few: '$count файла',
      one: '$count файл',
    );
    return '$_temp0';
  }

  @override
  String get refresh => 'Обновить';

  @override
  String get clearCache => 'Очистить кэш';

  @override
  String get confirmClearCacheTitle => 'Очистить кэш';

  @override
  String get confirmClearCacheBody =>
      'Все скачанные песни будут удалены. Чтобы снова их воспроизвести, потребуется загрузка заново.';

  @override
  String get cacheCleared => 'Кэш очищен';

  @override
  String get cantClearCache => 'Не удалось очистить кэш';

  @override
  String get openFolder => 'Открыть папку';

  @override
  String get cacheLimit => 'Лимит кэша';

  @override
  String get cacheLimitHint =>
      'Максимальное место на диске для скачанных песен';

  @override
  String get downloadsDialogTitle => 'Загрузки';

  @override
  String get downloadsByPlaylist => 'По плейлистам';

  @override
  String get downloadsAll => 'Все';

  @override
  String get downloadsEmpty => 'Нет скачанных песен';

  @override
  String deleteDownloadConfirm(String name) {
    return 'Удалить «$name» из кэша? Чтобы слушать офлайн, придётся скачать снова.';
  }

  @override
  String get about => 'О программе';

  @override
  String get version => 'Версия';

  @override
  String get discordPresence => 'Присутствие в Discord';

  @override
  String get discordPresenceHint =>
      'Показывает в вашем профиле Discord песню, которую вы слушаете';

  @override
  String get discordEnabled => 'Включить присутствие';

  @override
  String get editMetadata => 'Редактировать метаданные';

  @override
  String get metadataTitle => 'Название';

  @override
  String get metadataArtist => 'Исполнитель';

  @override
  String get metadataAlbum => 'Альбом';

  @override
  String get metadataCoverUrl => 'URL обложки';

  @override
  String get metadataSaved => 'Метаданные обновлены';

  @override
  String get metadataSearchDeezer => 'Искать на Deezer';

  @override
  String get metadataNotFound => 'Метаданные на Deezer не найдены';

  @override
  String get metadataCoverError => 'Не удалось скопировать изображение';

  @override
  String get metadataSearchOnline => 'Искать в интернете';

  @override
  String get metadataOnlineHint =>
      'Название и исполнитель (или ссылка Spotify)';

  @override
  String get metadataNoResults => 'Нет результатов';

  @override
  String get metadataApply => 'Применить';

  @override
  String get metadataSearchHint =>
      'Deezer выполнит поиск по названию и исполнителю из этой формы';

  @override
  String get lyrics => 'Текст';

  @override
  String get lyricsTitle => 'Текст песни';

  @override
  String get syncLyrics => 'Синхр.';

  @override
  String get refreshLyrics => 'Найти текст';

  @override
  String get lyricsNoTrack => 'Ничего не играет';

  @override
  String get lyricsNotFound => 'Текст не найден';

  @override
  String get lyricsNotFoundHint =>
      'Попробуйте исправить исполнителя или название в «Редактировать метаданные»';

  @override
  String get karaokeSweep => 'Караоке';

  @override
  String get karaokeSweepHint =>
      'Подсвечивает текст слово за словом в такт песне';

  @override
  String get done => 'Готово';

  @override
  String get importSpotify => 'Импортировать плейлист';

  @override
  String get spotifyUrlHint =>
      'Ссылка на плейлист Spotify, YouTube или Apple Music';

  @override
  String get importAction => 'Импортировать';

  @override
  String get spotifyFetchError =>
      'Не удалось прочитать плейлист (проверьте ссылку и доступность)';

  @override
  String get importNetworkError =>
      'Не удалось связаться с сервисом (проверьте подключение к интернету)';

  @override
  String get spotifyNoMatch => 'Нет совпадения';

  @override
  String spotifyTruncated(int limit) {
    return 'Большой плейлист: без Spotify Premium импортируются только первые $limit треков.';
  }

  @override
  String get karaokeSweepOn => 'Караоке: вкл';

  @override
  String get karaokeSweepOff => 'Караоке: выкл';

  @override
  String get skipSilence => 'Пропускать тишину';

  @override
  String get skipSilenceHint =>
      'Автоматически пропускает паузы без музыки во время воспроизведения';

  @override
  String get syncLyricsTitle => 'Синхронизация текста';

  @override
  String get syncCurrent => 'Текущая';

  @override
  String get lyricsSearchNoResults => 'Результаты не найдены';

  @override
  String get lyricsSearchError => 'Ошибка поиска текста';

  @override
  String get lyricsSearchHint => 'Поиск текста (название исполнитель)';

  @override
  String get editLyrics => 'Редактировать текст';

  @override
  String get useLyrics => 'Использовать текст';

  @override
  String get editLyricsHint => 'Вставьте LRC здесь: [мм:сс.сс] текст на строку';

  @override
  String get searchLyrics => 'Найти текст';

  @override
  String get shareLyrics => 'Поделиться текстом';

  @override
  String get saveAsImage => 'Сохранить изображение';

  @override
  String get copyText => 'Копировать';

  @override
  String get copyLink => 'Скопировать ссылку на YouTube';

  @override
  String get linkCopied => 'Ссылка скопирована';

  @override
  String get imageCopied => 'Изображение скопировано в буфер обмена';

  @override
  String get imageSaved => 'Изображение сохранено';

  @override
  String get shareRoundedCorners => 'Скруглённые углы';

  @override
  String get shareSelectLines => 'Выберите до 3 строк';

  @override
  String get shareContinue => 'Продолжить';

  @override
  String get shareBackToSelection => 'Назад к выбору';

  @override
  String get shareSavedToGallery => 'Изображение сохранено в галерею';

  @override
  String get shareSaveError => 'Не удалось сохранить изображение';

  @override
  String selectedLinesCount(int count, int max) {
    return 'Выбрано строк: $count из $max';
  }

  @override
  String get shareBorder => 'С рамкой';

  @override
  String shareOnSite(String site) {
    return 'Поделиться в $site';
  }

  @override
  String lineOfTotal(int index, int total) {
    return '$index из $total';
  }

  @override
  String get audioOutput => 'Выход аудио';

  @override
  String get keyboardShortcuts => 'Горячие клавиши';

  @override
  String get interfaceSection => 'Интерфейс';

  @override
  String get resetPanelSizes => 'Сбросить размеры панелей';

  @override
  String get resetPanelSizesHint =>
      'Возвращает ширину боковой панели и очереди к значениям по умолчанию.';

  @override
  String get shortcutPlayPause => 'Воспроизведение / Пауза';

  @override
  String get shortcutNext => 'Следующий трек';

  @override
  String get shortcutPrevious => 'Предыдущий трек';

  @override
  String get shortcutSeekForward => 'Перемотка вперёд 10с';

  @override
  String get shortcutSeekBackward => 'Перемотка назад 10с';

  @override
  String get shortcutVolumeUp => 'Громкость +5%';

  @override
  String get shortcutVolumeDown => 'Громкость -5%';

  @override
  String get shortcutMute => 'Отключить / Включить звук';

  @override
  String get shortcutToggleLyrics => 'Показать / скрыть текст';

  @override
  String get shortcutToggleQueue => 'Показать / скрыть очередь';

  @override
  String get shortcutToggleSettings => 'Показать / скрыть настройки';

  @override
  String get shortcutClosePanel => 'Закрыть активную панель';

  @override
  String get shortcutFullscreen => 'Полноэкранный режим';

  @override
  String get shortcutToggleShuffle => 'Случайный порядок';

  @override
  String get shortcutToggleRepeat => 'Повтор';

  @override
  String get shortcutToggleRadio => 'Режим радио';

  @override
  String get shortcutToggleFavorite => 'Добавить / убрать из избранного';

  @override
  String get shortcutCategoryPlayback => 'Воспроизведение';

  @override
  String get shortcutCategoryVolume => 'Громкость';

  @override
  String get shortcutCategoryNavigation => 'Навигация';

  @override
  String get shortcutCategoryModes => 'Режимы';

  @override
  String get shortcutMouseBack => 'Предыдущий трек (мышь)';

  @override
  String get shortcutMouseForward => 'Следующий трек (мышь)';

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
  String get searchArtistsSection => 'Исполнитель';

  @override
  String get searchFilterAll => 'Все';

  @override
  String get searchFilterSongs => 'Треки';

  @override
  String get searchFilterArtists => 'Исполнители';

  @override
  String searchArtistPlaying(String name) {
    return 'Воспроизводится $name';
  }

  @override
  String get artistTopTracks => 'Популярное';

  @override
  String get artistAlbums => 'Albums';

  @override
  String get artistSingles => 'Синглы';

  @override
  String get artistSubscribers => 'подписчиков';

  @override
  String get artistDetailEmpty => 'Не удалось загрузить этого исполнителя.';

  @override
  String get retry => 'Повторить';

  @override
  String get playAll => 'Слушать всё';

  @override
  String get visitedArtistsTitle => 'Недавно просмотренные исполнители';

  @override
  String get recapTitle => 'Ваш рекап';

  @override
  String get recapBannerSubtitle =>
      'Время прослушивания, топ треков, исполнителей и плейлистов';

  @override
  String get recapRangeAll => 'Всё время';

  @override
  String get recapRangeMonth => '30 дней';

  @override
  String get recapRangeWeek => '7 дней';

  @override
  String get recapTotalTime => 'Общее время прослушивания';

  @override
  String recapHoursMinutes(int h, int m) {
    return '$h ч $m мин';
  }

  @override
  String recapMinutes(int m) {
    return '$m мин';
  }

  @override
  String get recapTopTracks => 'Топ треков';

  @override
  String get recapTopArtists => 'Топ исполнителей';

  @override
  String get recapTopPlaylists => 'Топ плейлистов';

  @override
  String get recapDeletedPlaylist => 'Удалённый плейлист';

  @override
  String get recapEmpty => 'Включите музыку, чтобы создать рекап';

  @override
  String get libraryAlbumsTitle => 'Альбомы с песнями из вашей библиотеки';

  @override
  String get trendingTitle => 'В тренде на этой неделе';

  @override
  String get crossfade => 'Кроссфейд';

  @override
  String get crossfadeHint =>
      'Плавный переход между песнями: следующая дорожка начинается до окончания текущей';

  @override
  String get back => 'Назад';

  @override
  String get downloadPlaylist => 'Скачать плейлист';

  @override
  String get downloadPlaylistHint =>
      'Скачивает все треки для прослушивания офлайн';

  @override
  String get availableOffline => 'Доступно офлайн';

  @override
  String get player => 'Плеер';

  @override
  String searchCacheInfo(int count) {
    return '$count поисков в кэше · профили артистов 24 ч';
  }

  @override
  String get savedAlbumsTitle => 'Сохранённые альбомы';

  @override
  String get albumSaved => 'Альбом сохранён в библиотеку';

  @override
  String get albumRemoved => 'Альбом удалён из библиотеки';

  @override
  String get saveAlbum => 'Сохранить альбом';

  @override
  String get removeAlbum => 'Удалить из библиотеки';

  @override
  String get libraryTabAlbums => 'Альбомы';

  @override
  String get libraryTabSongs => 'Песни';

  @override
  String get checkForUpdates => 'Проверить обновления';

  @override
  String get updateAvailableTitle => 'Доступна новая версия';

  @override
  String get updateDownloading => 'Загрузка…';

  @override
  String get updateError => 'Не удалось обновить. Попробуйте снова.';

  @override
  String get updateLater => 'Позже';

  @override
  String get updateOpenRelease => 'Открыть страницу релиза';

  @override
  String get updateDownloadAndInstall => 'Скачать и установить';

  @override
  String get updateInstalling => 'Установка обновления…';

  @override
  String get updateUpToDate => 'У вас последняя версия';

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
  String get syncNow => 'Синхронизировать сейчас';

  @override
  String get settingsGeneral => 'Общие';

  @override
  String get settingsPlayback => 'Воспроизведение';

  @override
  String get settingsStorage => 'Хранилище';

  @override
  String get settingsShortcuts => 'Горячие клавиши';

  @override
  String get settingsAccount => 'Аккаунт';

  @override
  String get signOutHint => 'Выйдите из аккаунта на этом устройстве.';

  @override
  String get accountNotSignedIn => 'Нет активного аккаунта.';

  @override
  String get playlistAccentBackground => 'Акцентный фон';

  @override
  String get playlistAccentBackgroundHint =>
      'Окрашивает фон плейлиста в цвет обложки. Отключите, чтобы фон стал чёрным, а акцентные кнопки сохранились.';

  @override
  String get fullscreenBackdrop => 'Стиль полноэкранного режима';

  @override
  String get fullscreenBackdropHint =>
      'Выберите визуальный стиль полноэкранного плеера.';

  @override
  String get fullscreenBackdropLiquid => 'Жидкий';

  @override
  String get fullscreenBackdropSpectrum => 'Спектр';

  @override
  String get fullscreenBackdropNowPlaying => 'Now Playing';

  @override
  String get fullscreenSpectrumStyle => 'Эффект спектра';

  @override
  String get fullscreenSpectrumClassic => 'Классический';

  @override
  String get fullscreenSpectrumBlocks => '8 полос';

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
