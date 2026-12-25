// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Chinese (`zh`).
class AppLocalizationsZh extends AppLocalizations {
  AppLocalizationsZh([String locale = 'zh']) : super(locale);

  @override
  String get appTitle => 'Scrup';

  @override
  String get home => '主页';

  @override
  String get library => '资料库';

  @override
  String get settings => '设置';

  @override
  String get backToPlaylists => '返回播放列表';

  @override
  String playbackErrorWithDetails(String details) {
    return '播放错误：$details';
  }

  @override
  String get searchHint => '在 YouTube 上搜索歌曲…';

  @override
  String get recentTitle => '最近播放';

  @override
  String get yourLikes => '你的喜欢';

  @override
  String get recentPlaylistsTitle => 'Playlists recientes';

  @override
  String get addToPlaylist => '添加到播放列表';

  @override
  String get recentEmptyTitle => '还没有播放任何内容';

  @override
  String get recentEmptyHint => '使用上方搜索开始吧';

  @override
  String get backToHome => '返回首页';

  @override
  String get searchTitle => '搜索';

  @override
  String get filterPlaylists => '筛选播放列表…';

  @override
  String get searchStartHint => '搜索歌曲开始播放';

  @override
  String get searchNoResults => '没有结果。请尝试其他搜索。';

  @override
  String get cantCreatePlaylist => '无法创建播放列表';

  @override
  String playlistCreated(String name) {
    return '播放列表“$name”已创建';
  }

  @override
  String get deletePlaylistTitle => '删除播放列表';

  @override
  String confirmDeletePlaylist(String name) {
    return '删除“$name”？';
  }

  @override
  String get confirmRemoveTrackTitle => '从播放列表中移除？';

  @override
  String confirmRemoveTrackBody(String name) {
    return '将从该播放列表中移除“$name”。';
  }

  @override
  String get cancel => '取消';

  @override
  String get delete => '删除';

  @override
  String get playlistDeleted => '播放列表已删除';

  @override
  String get playlistsTitle => '播放列表';

  @override
  String get listViewTooltip => '列表视图';

  @override
  String get gridViewTooltip => '网格视图';

  @override
  String get noPlaylists => '还没有播放列表';

  @override
  String get createOneHere => '在这里创建';

  @override
  String songCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count 首歌曲',
    );
    return '$_temp0';
  }

  @override
  String get newPlaylist => '新建播放列表';

  @override
  String get newPlaylistHint => '创建一个新的';

  @override
  String get playlistName => '名称';

  @override
  String get playlistNameHint => '我的播放列表';

  @override
  String get descriptionOptional => '描述（可选）';

  @override
  String get descriptionHint => '这个播放列表是关于什么的？';

  @override
  String get description => '描述';

  @override
  String get noCover => '无封面';

  @override
  String get chooseImage => '选择图片';

  @override
  String get changeImage => '更改';

  @override
  String get removeImage => '移除图片';

  @override
  String get images => '图片';

  @override
  String get create => '创建';

  @override
  String get play => '播放';

  @override
  String get playShuffled => '随机播放';

  @override
  String get emptyPlaylist => '空播放列表';

  @override
  String get emptyPlaylistHint => '从搜索中添加歌曲';

  @override
  String get removeFromPlaylist => '从播放列表中移除';

  @override
  String get changeCover => '更换封面';

  @override
  String get editPlaylist => '编辑播放列表';

  @override
  String get edit => '编辑';

  @override
  String get playlistUpdated => '播放列表已更新';

  @override
  String get cantSaveChanges => '无法保存更改';

  @override
  String get lessThanOneMinute => '不到 1 分钟';

  @override
  String durationMinutes(int m) {
    return '$m 分钟';
  }

  @override
  String durationHours(int h) {
    return '$h 小时';
  }

  @override
  String durationHoursMinutes(int h, int m) {
    return '$h 小时 $m 分钟';
  }

  @override
  String playlistMeta(String songs, String duration) {
    return '$songs · $duration';
  }

  @override
  String get coverFromTrack => '从歌曲获取封面';

  @override
  String get coverFromTrackLabel => '歌曲封面';

  @override
  String get currentCover => '当前封面';

  @override
  String get removeCover => '移除封面';

  @override
  String get save => '保存';

  @override
  String get nothingPlaying => '没有正在播放';

  @override
  String downloadingPercent(int percent) {
    return '下载中… $percent%';
  }

  @override
  String get preparing => '准备中…';

  @override
  String get shuffleOn => '随机播放：已开启';

  @override
  String get shuffle => '随机播放';

  @override
  String get playlistFilterHint => '筛选歌曲';

  @override
  String get searchPlaylists => 'Buscar playlists';

  @override
  String get noMatchingPlaylists => 'Ninguna playlist coincide';

  @override
  String get playlistNoResults => '没有匹配的歌曲';

  @override
  String get previous => '上一首';

  @override
  String get pause => '暂停';

  @override
  String get next => '下一首';

  @override
  String get repeatOff => '重复：已关闭';

  @override
  String get repeatAll => '重复：全部队列';

  @override
  String get repeatOne => '重复：当前歌曲';

  @override
  String get radioOn => '电台：已开启';

  @override
  String get radioOff => '电台：已关闭';

  @override
  String get removeFromFavorites => '从收藏中移除';

  @override
  String get addToFavorites => '添加到收藏';

  @override
  String get unmute => '取消静音';

  @override
  String get mute => '静音';

  @override
  String get unknownArtist => '未知艺术家';

  @override
  String get queue => '播放队列';

  @override
  String get queueTitle => '播放队列';

  @override
  String get nowPlayingLabel => '正在播放';

  @override
  String get creditsLabel => '制作人员';

  @override
  String get aboutArtist => '关于艺人';

  @override
  String get queueEmpty => '队列为空';

  @override
  String get queueEmptyHint => '播放播放列表或歌曲后会显示在这里';

  @override
  String get minimize => '最小化';

  @override
  String get restore => '还原';

  @override
  String get maximize => '最大化';

  @override
  String get close => '关闭';

  @override
  String get noPlaylistsYet => '还没有播放列表。请创建一个新的。';

  @override
  String get addedToPlaylist => '已添加到播放列表';

  @override
  String get alreadyInPlaylist => '已在此播放列表中';

  @override
  String get playerAnimation => '播放器动画';

  @override
  String get playerAnimationHint => '播放器渐变和播放中指示条的动画';

  @override
  String get playerAnimationEnabled => '使用动画';

  @override
  String get playlistNamePrompt => '播放列表名称';

  @override
  String cantPlay(String error) {
    return '无法播放：$error';
  }

  @override
  String get language => '语言';

  @override
  String get languageHint => '界面语言会在会话之间保存';

  @override
  String get cache => '缓存';

  @override
  String get cacheHint => '已下载的歌曲会保存在本地，以便更快播放';

  @override
  String get paletteCacheTitle => '封面颜色';

  @override
  String get paletteCacheHint => '每张封面存储 3 种颜色用于全屏背景；控件和歌词的强调色由它们派生。';

  @override
  String paletteCacheEntries(int n) {
    return '已缓存封面：$n';
  }

  @override
  String get paletteRecalc => '重新计算';

  @override
  String get recalcColors => '重新计算颜色';

  @override
  String get reloadArtworks => '重新加载封面';

  @override
  String get playlistCoverStyle => 'Estilo de portada';

  @override
  String get playlistCoverStyleFull => 'Portada completa';

  @override
  String get playlistCoverStyleFlat => 'Acento plano';

  @override
  String get createPlaylistFromAlbum => '用此专辑创建播放列表';

  @override
  String get colorsUpdated => '颜色已更新';

  @override
  String get playlistLabel => '播放列表';

  @override
  String cacheUsed(String used, String limit) {
    return '$used / $limit';
  }

  @override
  String cacheFiles(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count 个文件',
    );
    return '$_temp0';
  }

  @override
  String get refresh => '刷新';

  @override
  String get clearCache => '清除缓存';

  @override
  String get confirmClearCacheTitle => '清除缓存';

  @override
  String get confirmClearCacheBody => '所有已下载的歌曲都将被删除。再次播放需要重新下载。';

  @override
  String get cacheCleared => '缓存已清除';

  @override
  String get cantClearCache => '无法清除缓存';

  @override
  String get openFolder => '打开文件夹';

  @override
  String get cacheLimit => '缓存上限';

  @override
  String get cacheLimitHint => '已下载歌曲的最大磁盘使用量';

  @override
  String get downloadsDialogTitle => '下载';

  @override
  String get downloadsByPlaylist => '按播放列表';

  @override
  String get downloadsAll => '全部';

  @override
  String get downloadsEmpty => '没有已下载的歌曲';

  @override
  String deleteDownloadConfirm(String name) {
    return '从缓存中删除“$name”？离线播放需要重新下载。';
  }

  @override
  String get about => '关于';

  @override
  String get version => '版本';

  @override
  String get discordPresence => 'Discord 状态';

  @override
  String get discordPresenceHint => '在您的 Discord 个人资料中显示正在播放的歌曲';

  @override
  String get discordEnabled => '启用状态显示';

  @override
  String get editMetadata => '编辑元数据';

  @override
  String get metadataTitle => '标题';

  @override
  String get metadataArtist => '艺术家';

  @override
  String get metadataAlbum => '专辑';

  @override
  String get metadataCoverUrl => '封面 URL';

  @override
  String get metadataSaved => '元数据已更新';

  @override
  String get metadataSearchDeezer => '在 Deezer 上搜索';

  @override
  String get metadataNotFound => '未在 Deezer 上找到元数据';

  @override
  String get metadataCoverError => '无法复制图片';

  @override
  String get metadataSearchOnline => '在线搜索';

  @override
  String get metadataOnlineHint => '标题和艺术家（或粘贴 Spotify 链接）';

  @override
  String get metadataNoResults => '无结果';

  @override
  String get metadataApply => '应用';

  @override
  String get metadataSearchHint => 'Deezer 将使用此表单中的标题和艺术家进行搜索';

  @override
  String get lyrics => '歌词';

  @override
  String get lyricsTitle => '歌词';

  @override
  String get syncLyrics => '同步';

  @override
  String get refreshLyrics => '搜索歌词';

  @override
  String get lyricsNoTrack => '没有正在播放的歌曲';

  @override
  String get lyricsNotFound => '未找到歌词';

  @override
  String get lyricsNotFoundHint => '尝试在编辑元数据中修正艺术家或标题';

  @override
  String get karaokeSweep => '卡拉OK';

  @override
  String get karaokeSweepHint => '随歌曲逐词高亮歌词';

  @override
  String get done => '完成';

  @override
  String get importSpotify => '导入播放列表';

  @override
  String get spotifyUrlHint => 'Spotify、YouTube 或 Apple Music 播放列表链接';

  @override
  String get importAction => '导入';

  @override
  String get spotifyFetchError => '无法读取播放列表（请检查链接是否正确且公开）';

  @override
  String get importNetworkError => '无法连接到服务（请检查网络连接）';

  @override
  String get spotifyNoMatch => '无匹配';

  @override
  String spotifyTruncated(int limit) {
    return '大播放列表：无 Premium 仅导入前 $limit 首。';
  }

  @override
  String get karaokeSweepOn => '卡拉OK：开启';

  @override
  String get karaokeSweepOff => '卡拉OK：关闭';

  @override
  String get skipSilence => '跳过静音';

  @override
  String get skipSilenceHint => '播放时自动跳过没有音乐的静音片段';

  @override
  String get syncLyricsTitle => '歌词同步';

  @override
  String get syncCurrent => '当前';

  @override
  String get lyricsSearchNoResults => '未找到结果';

  @override
  String get lyricsSearchError => '搜索歌词时出错';

  @override
  String get lyricsSearchHint => '搜索歌词（标题 艺术家）';

  @override
  String get editLyrics => '编辑歌词';

  @override
  String get useLyrics => '使用歌词';

  @override
  String get editLyricsHint => '在此粘贴 LRC：每行 [mm:ss.xx] 文本';

  @override
  String get searchLyrics => '搜索歌词';

  @override
  String get shareLyrics => '分享歌词';

  @override
  String get saveAsImage => '保存为图片';

  @override
  String get copyText => '复制';

  @override
  String get copyLink => '复制 YouTube 链接';

  @override
  String get linkCopied => '链接已复制';

  @override
  String get imageCopied => '图片已复制到剪贴板';

  @override
  String get imageSaved => '图片已保存';

  @override
  String get shareRoundedCorners => '圆角';

  @override
  String get shareSelectLines => '最多选择 3 行';

  @override
  String get shareContinue => '继续';

  @override
  String get shareBackToSelection => '返回选择';

  @override
  String get shareSavedToGallery => '图片已保存到相册';

  @override
  String get shareSaveError => '无法保存图片';

  @override
  String selectedLinesCount(int count, int max) {
    return '已选择 $count / $max 行';
  }

  @override
  String get shareBorder => '带边框';

  @override
  String shareOnSite(String site) {
    return '分享到 $site';
  }

  @override
  String lineOfTotal(int index, int total) {
    return '第 $index/$total 句';
  }

  @override
  String get audioOutput => '音频输出';

  @override
  String get keyboardShortcuts => '键盘快捷键';

  @override
  String get interfaceSection => '界面';

  @override
  String get resetPanelSizes => '重置面板大小';

  @override
  String get resetPanelSizesHint => '将侧边栏和队列的宽度恢复为默认值。';

  @override
  String get shortcutPlayPause => '播放 / 暂停';

  @override
  String get shortcutNext => '下一首';

  @override
  String get shortcutPrevious => '上一首';

  @override
  String get shortcutSeekForward => '快进 10 秒';

  @override
  String get shortcutSeekBackward => '快退 10 秒';

  @override
  String get shortcutVolumeUp => '音量 +5%';

  @override
  String get shortcutVolumeDown => '音量 -5%';

  @override
  String get shortcutMute => '静音 / 取消静音';

  @override
  String get shortcutToggleLyrics => '切换歌词显示';

  @override
  String get shortcutToggleQueue => '切换播放队列';

  @override
  String get shortcutToggleSettings => '切换设置';

  @override
  String get shortcutClosePanel => '关闭当前面板';

  @override
  String get shortcutFullscreen => '全屏';

  @override
  String get shortcutToggleShuffle => '切换随机播放';

  @override
  String get shortcutToggleRepeat => '切换循环模式';

  @override
  String get shortcutToggleRadio => '切换电台模式';

  @override
  String get shortcutToggleFavorite => '添加 / 移除收藏';

  @override
  String get shortcutCategoryPlayback => '播放';

  @override
  String get shortcutCategoryVolume => '音量';

  @override
  String get shortcutCategoryNavigation => '导航';

  @override
  String get shortcutCategoryModes => '模式';

  @override
  String get shortcutMouseBack => '上一首 (鼠标)';

  @override
  String get shortcutMouseForward => '下一首 (鼠标)';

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
  String get searchArtistsSection => '歌手';

  @override
  String get searchFilterAll => '全部';

  @override
  String get searchFilterSongs => '歌曲';

  @override
  String get searchFilterArtists => '歌手';

  @override
  String searchArtistPlaying(String name) {
    return '正在播放 $name';
  }

  @override
  String get artistTopTracks => '热门歌曲';

  @override
  String get artistAlbums => 'Albums';

  @override
  String get artistSingles => '单曲';

  @override
  String get artistSubscribers => '位订阅者';

  @override
  String get artistDetailEmpty => '无法加载此歌手。';

  @override
  String get retry => '重试';

  @override
  String get playAll => '播放全部';

  @override
  String get visitedArtistsTitle => '最近浏览的艺术家';

  @override
  String get recapTitle => '你的年度回顾';

  @override
  String get recapBannerSubtitle => '收听时长、热门歌曲、艺人和播放列表';

  @override
  String get recapRangeAll => '全部';

  @override
  String get recapRangeMonth => '30 天';

  @override
  String get recapRangeWeek => '7 天';

  @override
  String get recapTotalTime => '总收听时长';

  @override
  String recapHoursMinutes(int h, int m) {
    return '$h 小时 $m 分钟';
  }

  @override
  String recapMinutes(int m) {
    return '$m 分钟';
  }

  @override
  String get recapTopTracks => '最常听的歌曲';

  @override
  String get recapTopArtists => '最常听的艺人';

  @override
  String get recapTopPlaylists => '最常听的播放列表';

  @override
  String get recapDeletedPlaylist => '已删除的播放列表';

  @override
  String get recapEmpty => '播放一些音乐来生成你的回顾';

  @override
  String get libraryAlbumsTitle => '包含你资料库中歌曲的专辑';

  @override
  String get trendingTitle => '本周热门';

  @override
  String get crossfade => '淡入淡出';

  @override
  String get crossfadeHint => '歌曲之间的淡入淡出：当前歌曲结束前开始播放下一首';

  @override
  String get back => '返回';

  @override
  String get downloadPlaylist => '下载播放列表';

  @override
  String get downloadPlaylistHint => '下载所有曲目以便离线收听';

  @override
  String get availableOffline => '可离线播放';

  @override
  String get player => '播放器';

  @override
  String searchCacheInfo(int count) {
    return '已缓存 $count 次搜索 · 艺人资料 24 小时';
  }

  @override
  String get savedAlbumsTitle => '已保存的专辑';

  @override
  String get albumSaved => '专辑已保存到资料库';

  @override
  String get albumRemoved => '已从资料库移除专辑';

  @override
  String get saveAlbum => '保存专辑';

  @override
  String get removeAlbum => '从资料库移除';

  @override
  String get libraryTabAlbums => '专辑';

  @override
  String get libraryTabSongs => '歌曲';

  @override
  String get checkForUpdates => '检查更新';

  @override
  String get updateAvailableTitle => '有可用的新版本';

  @override
  String get updateDownloading => '正在下载…';

  @override
  String get updateError => '更新失败，请重试。';

  @override
  String get updateLater => '稍后';

  @override
  String get updateOpenRelease => '打开发布页面';

  @override
  String get updateDownloadAndInstall => '下载并安装';

  @override
  String get updateInstalling => '正在安装更新…';

  @override
  String get updateUpToDate => '已是最新版本';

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
  String get syncNow => '立即同步';

  @override
  String get settingsGeneral => '通用';

  @override
  String get settingsPlayback => '播放';

  @override
  String get settingsStorage => '存储';

  @override
  String get settingsShortcuts => '快捷键';

  @override
  String get settingsAccount => '账户';

  @override
  String get signOutHint => '在此设备上退出登录。';

  @override
  String get accountNotSignedIn => '当前未登录任何账户。';

  @override
  String get playlistAccentBackground => '强调色背景';

  @override
  String get playlistAccentBackgroundHint =>
      '用封面颜色为播放列表详情背景着色。关闭后将使用黑色背景，同时保留按钮的强调色。';

  @override
  String get fullscreenBackdrop => '全屏样式';

  @override
  String get fullscreenBackdropHint => '选择全屏播放器的视觉样式。';

  @override
  String get fullscreenBackdropLiquid => '液体';

  @override
  String get fullscreenBackdropSpectrum => '频谱';

  @override
  String get fullscreenBackdropNowPlaying => 'Now Playing';

  @override
  String get fullscreenSpectrumStyle => '频谱效果';

  @override
  String get fullscreenSpectrumClassic => '经典';

  @override
  String get fullscreenSpectrumBlocks => '8条柱';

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
