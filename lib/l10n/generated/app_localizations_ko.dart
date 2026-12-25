// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Korean (`ko`).
class AppLocalizationsKo extends AppLocalizations {
  AppLocalizationsKo([String locale = 'ko']) : super(locale);

  @override
  String get appTitle => 'Scrup';

  @override
  String get home => '홈';

  @override
  String get library => '라이브러리';

  @override
  String get settings => '설정';

  @override
  String get backToPlaylists => '플레이리스트로 돌아가기';

  @override
  String playbackErrorWithDetails(String details) {
    return '재생 오류: $details';
  }

  @override
  String get searchHint => 'YouTube에서 노래 검색…';

  @override
  String get recentTitle => '최근 재생';

  @override
  String get yourLikes => '좋아요한 곡';

  @override
  String get recentPlaylistsTitle => 'Playlists recientes';

  @override
  String get addToPlaylist => '플레이리스트에 추가';

  @override
  String get recentEmptyTitle => '아직 재생한 곡이 없습니다';

  @override
  String get recentEmptyHint => '위의 검색을 사용해 시작하세요';

  @override
  String get backToHome => '홈으로 돌아가기';

  @override
  String get searchTitle => '검색';

  @override
  String get filterPlaylists => '플레이리스트 필터…';

  @override
  String get searchStartHint => '재생할 노래를 검색하세요';

  @override
  String get searchNoResults => '결과가 없습니다. 다른 검색을 시도하세요.';

  @override
  String get cantCreatePlaylist => '플레이리스트를 만들 수 없습니다';

  @override
  String playlistCreated(String name) {
    return '플레이리스트 \"$name\" 생성됨';
  }

  @override
  String get deletePlaylistTitle => '플레이리스트 삭제';

  @override
  String confirmDeletePlaylist(String name) {
    return '\"$name\"을(를) 삭제할까요?';
  }

  @override
  String get confirmRemoveTrackTitle => '플레이리스트에서 제거할까요?';

  @override
  String confirmRemoveTrackBody(String name) {
    return '\"$name\"을(를) 이 플레이리스트에서 제거합니다.';
  }

  @override
  String get cancel => '취소';

  @override
  String get delete => '삭제';

  @override
  String get playlistDeleted => '플레이리스트 삭제됨';

  @override
  String get playlistsTitle => '플레이리스트';

  @override
  String get listViewTooltip => '목록 보기';

  @override
  String get gridViewTooltip => '그리드 보기';

  @override
  String get noPlaylists => '아직 플레이리스트가 없습니다';

  @override
  String get createOneHere => '여기에서 만들기';

  @override
  String songCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '노래 $count곡',
    );
    return '$_temp0';
  }

  @override
  String get newPlaylist => '새 플레이리스트';

  @override
  String get newPlaylistHint => '새로 만들기';

  @override
  String get playlistName => '이름';

  @override
  String get playlistNameHint => '내 플레이리스트';

  @override
  String get descriptionOptional => '설명 (선택 사항)';

  @override
  String get descriptionHint => '이 플레이리스트는 어떤 내용인가요?';

  @override
  String get description => '설명';

  @override
  String get noCover => '커버 없음';

  @override
  String get chooseImage => '이미지 선택';

  @override
  String get changeImage => '변경';

  @override
  String get removeImage => '이미지 제거';

  @override
  String get images => '이미지';

  @override
  String get create => '만들기';

  @override
  String get play => '재생';

  @override
  String get playShuffled => '셔플 재생';

  @override
  String get emptyPlaylist => '빈 플레이리스트';

  @override
  String get emptyPlaylistHint => '검색에서 노래를 추가하세요';

  @override
  String get removeFromPlaylist => '플레이리스트에서 제거';

  @override
  String get changeCover => '커버 변경';

  @override
  String get editPlaylist => '플레이리스트 편집';

  @override
  String get edit => '편집';

  @override
  String get playlistUpdated => '플레이리스트 업데이트됨';

  @override
  String get cantSaveChanges => '변경 사항을 저장할 수 없습니다';

  @override
  String get lessThanOneMinute => '1분 미만';

  @override
  String durationMinutes(int m) {
    return '$m분';
  }

  @override
  String durationHours(int h) {
    return '$h시간';
  }

  @override
  String durationHoursMinutes(int h, int m) {
    return '$h시간 $m분';
  }

  @override
  String playlistMeta(String songs, String duration) {
    return '$songs · $duration';
  }

  @override
  String get coverFromTrack => '노래에서 커버 가져오기';

  @override
  String get coverFromTrackLabel => '노래 커버';

  @override
  String get currentCover => '현재 커버';

  @override
  String get removeCover => '커버 제거';

  @override
  String get save => '저장';

  @override
  String get nothingPlaying => '재생 중인 곡 없음';

  @override
  String downloadingPercent(int percent) {
    return '다운로드 중… $percent%';
  }

  @override
  String get preparing => '준비 중…';

  @override
  String get shuffleOn => '셔플: 켜짐';

  @override
  String get shuffle => '셔플';

  @override
  String get playlistFilterHint => '곡 필터링';

  @override
  String get searchPlaylists => 'Buscar playlists';

  @override
  String get noMatchingPlaylists => 'Ninguna playlist coincide';

  @override
  String get playlistNoResults => '일치하는 곡이 없습니다';

  @override
  String get previous => '이전';

  @override
  String get pause => '일시 정지';

  @override
  String get next => '다음';

  @override
  String get repeatOff => '반복: 꺼짐';

  @override
  String get repeatAll => '반복: 전체 재생목록';

  @override
  String get repeatOne => '반복: 현재 곡';

  @override
  String get radioOn => '라디오: 켜짐';

  @override
  String get radioOff => '라디오: 꺼짐';

  @override
  String get removeFromFavorites => '즐겨찾기에서 제거';

  @override
  String get addToFavorites => '즐겨찾기에 추가';

  @override
  String get unmute => '음소거 해제';

  @override
  String get mute => '음소거';

  @override
  String get unknownArtist => '알 수 없는 아티스트';

  @override
  String get queue => '대기열';

  @override
  String get queueTitle => '재생 대기열';

  @override
  String get nowPlayingLabel => '재생 중';

  @override
  String get creditsLabel => '제작 정보';

  @override
  String get aboutArtist => '아티스트 정보';

  @override
  String get queueEmpty => '대기열이 비어 있습니다';

  @override
  String get queueEmptyHint => '플레이리스트나 노래를 재생하면 여기에 표시됩니다';

  @override
  String get minimize => '최소화';

  @override
  String get restore => '복원';

  @override
  String get maximize => '최대화';

  @override
  String get close => '닫기';

  @override
  String get noPlaylistsYet => '아직 플레이리스트가 없습니다. 새로 만드세요.';

  @override
  String get addedToPlaylist => '플레이리스트에 추가됨';

  @override
  String get alreadyInPlaylist => '이미 이 플레이리스트에 있습니다';

  @override
  String get playerAnimation => '플레이어 애니메이션';

  @override
  String get playerAnimationHint => '플레이어의 그라데이션과 재생 중 막대 애니메이션';

  @override
  String get playerAnimationEnabled => '애니메이션 사용';

  @override
  String get playlistNamePrompt => '플레이리스트 이름';

  @override
  String cantPlay(String error) {
    return '재생할 수 없습니다: $error';
  }

  @override
  String get language => '언어';

  @override
  String get languageHint => '인터페이스 언어는 세션 간에 저장됩니다';

  @override
  String get cache => '캐시';

  @override
  String get cacheHint => '다운로드한 노래는 더 빠른 재생을 위해 로컬에 저장됩니다';

  @override
  String get paletteCacheTitle => '아트워크 색상';

  @override
  String get paletteCacheHint =>
      '각 커버는 전체 화면 배경에 3색을 저장하며, 컨트롤과 가사의 강조색은 여기서 파생됩니다.';

  @override
  String paletteCacheEntries(int n) {
    return '캐시된 커버: $n';
  }

  @override
  String get paletteRecalc => '재계산';

  @override
  String get recalcColors => '색상 재계산';

  @override
  String get reloadArtworks => '아트워크 다시 불러오기';

  @override
  String get playlistCoverStyle => 'Estilo de portada';

  @override
  String get playlistCoverStyleFull => 'Portada completa';

  @override
  String get playlistCoverStyleFlat => 'Acento plano';

  @override
  String get createPlaylistFromAlbum => '이 앨범으로 플레이리스트 만들기';

  @override
  String get colorsUpdated => '색상이 업데이트되었습니다';

  @override
  String get playlistLabel => '재생목록';

  @override
  String cacheUsed(String used, String limit) {
    return '$used / $limit';
  }

  @override
  String cacheFiles(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '파일 $count개',
    );
    return '$_temp0';
  }

  @override
  String get refresh => '새로 고침';

  @override
  String get clearCache => '캐시 지우기';

  @override
  String get confirmClearCacheTitle => '캐시 지우기';

  @override
  String get confirmClearCacheBody =>
      '다운로드한 모든 노래가 삭제됩니다. 재생하려면 다시 다운로드해야 합니다.';

  @override
  String get cacheCleared => '캐시 지워짐';

  @override
  String get cantClearCache => '캐시를 지울 수 없습니다';

  @override
  String get openFolder => '폴더 열기';

  @override
  String get cacheLimit => '캐시 한도';

  @override
  String get cacheLimitHint => '다운로드한 곡의 최대 디스크 사용량';

  @override
  String get downloadsDialogTitle => '다운로드';

  @override
  String get downloadsByPlaylist => '재생목록별';

  @override
  String get downloadsAll => '전체';

  @override
  String get downloadsEmpty => '다운로드한 곡이 없습니다';

  @override
  String deleteDownloadConfirm(String name) {
    return '캐시에서 \"$name\"을(를) 삭제할까요? 오프라인 재생을 위해서는 다시 다운로드해야 합니다.';
  }

  @override
  String get about => '정보';

  @override
  String get version => '버전';

  @override
  String get discordPresence => 'Discord 상태 표시';

  @override
  String get discordPresenceHint => 'Discord 프로필에 재생 중인 곡을 표시합니다';

  @override
  String get discordEnabled => '상태 표시 활성화';

  @override
  String get editMetadata => '메타데이터 편집';

  @override
  String get metadataTitle => '제목';

  @override
  String get metadataArtist => '아티스트';

  @override
  String get metadataAlbum => '앨범';

  @override
  String get metadataCoverUrl => '커버 URL';

  @override
  String get metadataSaved => '메타데이터가 업데이트되었습니다';

  @override
  String get metadataSearchDeezer => 'Deezer에서 검색';

  @override
  String get metadataNotFound => 'Deezer에서 메타데이터를 찾을 수 없습니다';

  @override
  String get metadataCoverError => '이미지를 복사할 수 없습니다';

  @override
  String get metadataSearchOnline => '온라인 검색';

  @override
  String get metadataOnlineHint => '제목과 아티스트(또는 Spotify URL 붙여넣기)';

  @override
  String get metadataNoResults => '결과 없음';

  @override
  String get metadataApply => '적용';

  @override
  String get metadataSearchHint => 'Deezer는 이 양식의 제목과 아티스트로 검색합니다';

  @override
  String get lyrics => '가사';

  @override
  String get lyricsTitle => '가사';

  @override
  String get syncLyrics => '동기화';

  @override
  String get refreshLyrics => '가사 검색';

  @override
  String get lyricsNoTrack => '재생 중인 곡 없음';

  @override
  String get lyricsNotFound => '가사를 찾을 수 없습니다';

  @override
  String get lyricsNotFoundHint => '메타데이터 편집에서 아티스트 또는 제목을 수정해 보세요';

  @override
  String get karaokeSweep => '노래방';

  @override
  String get karaokeSweepHint => '노래에 맞춰 가사를 단어별로 강조합니다';

  @override
  String get done => '완료';

  @override
  String get importSpotify => '플레이리스트 가져오기';

  @override
  String get spotifyUrlHint => 'Spotify, YouTube 또는 Apple Music 재생목록 링크';

  @override
  String get importAction => '가져오기';

  @override
  String get spotifyFetchError => '플레이리스트를 읽을 수 없습니다(링크와 공개 여부를 확인하세요)';

  @override
  String get importNetworkError => '서비스에 연결할 수 없습니다(인터넷 연결을 확인하세요)';

  @override
  String get spotifyNoMatch => '일치 없음';

  @override
  String spotifyTruncated(int limit) {
    return '큰 플레이리스트: Premium 없이는 처음 $limit곡만 가져옵니다.';
  }

  @override
  String get karaokeSweepOn => '노래방: 켜짐';

  @override
  String get karaokeSweepOff => '노래방: 꺼짐';

  @override
  String get skipSilence => '무음 건너뛰기';

  @override
  String get skipSilenceHint => '재생 중 음악이 없는 무음 구간을 자동으로 건너뜁니다';

  @override
  String get syncLyricsTitle => '가사 동기화';

  @override
  String get syncCurrent => '현재';

  @override
  String get lyricsSearchNoResults => '결과를 찾을 수 없습니다';

  @override
  String get lyricsSearchError => '가사 검색 중 오류';

  @override
  String get lyricsSearchHint => '가사 검색 (제목 아티스트)';

  @override
  String get editLyrics => '가사 편집';

  @override
  String get useLyrics => '가사 사용';

  @override
  String get editLyricsHint => '여기에 LRC 붙여넣기: 줄마다 [mm:ss.xx] 텍스트';

  @override
  String get searchLyrics => '가사 검색';

  @override
  String get shareLyrics => '가사 공유';

  @override
  String get saveAsImage => '이미지로 저장';

  @override
  String get copyText => '복사';

  @override
  String get copyLink => 'YouTube 링크 복사';

  @override
  String get linkCopied => '링크가 복사되었습니다';

  @override
  String get imageCopied => '이미지가 클립보드에 복사되었습니다';

  @override
  String get imageSaved => '이미지가 저장되었습니다';

  @override
  String get shareRoundedCorners => '모서릴 모서릴';

  @override
  String get shareSelectLines => '최대 3줄을 선택하세요';

  @override
  String get shareContinue => '계속';

  @override
  String get shareBackToSelection => '선택으로 돌아가기';

  @override
  String get shareSavedToGallery => '이미지가 갤러리에 저장되었습니다';

  @override
  String get shareSaveError => '이미지를 저장하지 못했습니다';

  @override
  String selectedLinesCount(int count, int max) {
    return '$count / $max개 라인 선택됨';
  }

  @override
  String get shareBorder => '테두리 있음';

  @override
  String shareOnSite(String site) {
    return '$site에서 공유';
  }

  @override
  String lineOfTotal(int index, int total) {
    return '총 $total줄 중 $index';
  }

  @override
  String get audioOutput => '오디오 출력';

  @override
  String get keyboardShortcuts => '키보드 단축키';

  @override
  String get interfaceSection => '인터페이스';

  @override
  String get resetPanelSizes => '패널 크기 초기화';

  @override
  String get resetPanelSizesHint => '사이드바와 대기열 너비를 기본값으로 되돌립니다.';

  @override
  String get shortcutPlayPause => '재생 / 일시정지';

  @override
  String get shortcutNext => '다음 곡';

  @override
  String get shortcutPrevious => '이전 곡';

  @override
  String get shortcutSeekForward => '10초 앞으로';

  @override
  String get shortcutSeekBackward => '10초 뒤로';

  @override
  String get shortcutVolumeUp => '볼륨 +5%';

  @override
  String get shortcutVolumeDown => '볼륨 -5%';

  @override
  String get shortcutMute => '음소거 / 음소거 해제';

  @override
  String get shortcutToggleLyrics => '가사 표시 전환';

  @override
  String get shortcutToggleQueue => '대기열 표시 전환';

  @override
  String get shortcutToggleSettings => '설정 표시 전환';

  @override
  String get shortcutClosePanel => '활성 패널 닫기';

  @override
  String get shortcutFullscreen => '전체 화면';

  @override
  String get shortcutToggleShuffle => '셔플 전환';

  @override
  String get shortcutToggleRepeat => '반복 전환';

  @override
  String get shortcutToggleRadio => '라디오 모드 전환';

  @override
  String get shortcutToggleFavorite => '즐겨찾기 추가 / 제거';

  @override
  String get shortcutCategoryPlayback => '재생';

  @override
  String get shortcutCategoryVolume => '볼륨';

  @override
  String get shortcutCategoryNavigation => '탐색';

  @override
  String get shortcutCategoryModes => '모드';

  @override
  String get shortcutMouseBack => '이전 곡 (마우스)';

  @override
  String get shortcutMouseForward => '다음 곡 (마우스)';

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
  String get searchArtistsSection => '아티스트';

  @override
  String get searchFilterAll => '전체';

  @override
  String get searchFilterSongs => '곡';

  @override
  String get searchFilterArtists => '아티스트';

  @override
  String searchArtistPlaying(String name) {
    return '$name 재생 중';
  }

  @override
  String get artistTopTracks => '인기 곡';

  @override
  String get artistAlbums => 'Albums';

  @override
  String get artistSingles => '싱글';

  @override
  String get artistSubscribers => '구독자';

  @override
  String get artistDetailEmpty => '이 아티스트를 불러올 수 없습니다.';

  @override
  String get retry => '다시 시도';

  @override
  String get playAll => '전체 재생';

  @override
  String get visitedArtistsTitle => '최근 방문한 아티스트';

  @override
  String get recapTitle => '나의 리캡';

  @override
  String get recapBannerSubtitle => '청취 시간, 상위 곡, 아티스트, 재생목록';

  @override
  String get recapRangeAll => '전체';

  @override
  String get recapRangeMonth => '30일';

  @override
  String get recapRangeWeek => '7일';

  @override
  String get recapTotalTime => '총 청취 시간';

  @override
  String recapHoursMinutes(int h, int m) {
    return '$h시간 $m분';
  }

  @override
  String recapMinutes(int m) {
    return '$m분';
  }

  @override
  String get recapTopTracks => '가장 많이 들은 곡';

  @override
  String get recapTopArtists => '가장 많이 들은 아티스트';

  @override
  String get recapTopPlaylists => '가장 많이 들은 재생목록';

  @override
  String get recapDeletedPlaylist => '삭제된 재생목록';

  @override
  String get recapEmpty => '음악을 재생하면 리캡이 만들어집니다';

  @override
  String get libraryAlbumsTitle => '라이브러리의 곡이 있는 앨범';

  @override
  String get trendingTitle => '이번 주 인기';

  @override
  String get crossfade => '크로스페이드';

  @override
  String get crossfadeHint => '노래 간 페이드: 현재 곡이 끝나기 전에 다음 곡이 재생됩니다';

  @override
  String get back => '뒤로';

  @override
  String get downloadPlaylist => '플레이리스트 다운로드';

  @override
  String get downloadPlaylistHint => '모든 곡을 오프라인 청취용으로 다운로드';

  @override
  String get availableOffline => '오프라인 재생 가능';

  @override
  String get player => '플레이어';

  @override
  String searchCacheInfo(int count) {
    return '검색 캐시 $count개 · 아티스트 프로필 24시간';
  }

  @override
  String get savedAlbumsTitle => '저장한 앨범';

  @override
  String get albumSaved => '앨범을 라이브러리에 저장했습니다';

  @override
  String get albumRemoved => '라이브러리에서 앨범을 삭제했습니다';

  @override
  String get saveAlbum => '앨범 저장';

  @override
  String get removeAlbum => '라이브러리에서 삭제';

  @override
  String get libraryTabAlbums => '앨범';

  @override
  String get libraryTabSongs => '곡';

  @override
  String get checkForUpdates => '업데이트 확인';

  @override
  String get updateAvailableTitle => '새 버전 사용 가능';

  @override
  String get updateDownloading => '다운로드 중…';

  @override
  String get updateError => '업데이트에 실패했습니다. 다시 시도하세요.';

  @override
  String get updateLater => '나중에';

  @override
  String get updateOpenRelease => '릴리스 페이지 열기';

  @override
  String get updateDownloadAndInstall => '다운로드 및 설치';

  @override
  String get updateInstalling => '업데이트 설치 중…';

  @override
  String get updateUpToDate => '최신 버전입니다';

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
  String get syncNow => '지금 동기화';

  @override
  String get settingsGeneral => '일반';

  @override
  String get settingsPlayback => '재생';

  @override
  String get settingsStorage => '저장소';

  @override
  String get settingsShortcuts => '단축키';

  @override
  String get settingsAccount => '계정';

  @override
  String get signOutHint => '이 기기에서 로그아웃합니다.';

  @override
  String get accountNotSignedIn => '로그인된 계정이 없습니다.';

  @override
  String get playlistAccentBackground => '강조색 배경';

  @override
  String get playlistAccentBackgroundHint =>
      '재생목록 상세 배경을 커버 색상으로 물들입니다. 끄면 배경은 검게 유지되고 버튼 강조색은 그대로 유지됩니다.';

  @override
  String get fullscreenBackdrop => '전체 화면 스타일';

  @override
  String get fullscreenBackdropHint => '전체 화면 플레이어의 시각적 스타일을 선택합니다.';

  @override
  String get fullscreenBackdropLiquid => '리퀴드';

  @override
  String get fullscreenBackdropSpectrum => '스펙트럼';

  @override
  String get fullscreenBackdropNowPlaying => 'Now Playing';

  @override
  String get fullscreenSpectrumStyle => '스펙트럼 효과';

  @override
  String get fullscreenSpectrumClassic => '클래식';

  @override
  String get fullscreenSpectrumBlocks => '8개 막대';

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
