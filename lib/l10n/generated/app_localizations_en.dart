// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appTitle => 'Scrup';

  @override
  String get home => 'Home';

  @override
  String get library => 'Library';

  @override
  String get settings => 'Settings';

  @override
  String get backToPlaylists => 'Back to playlists';

  @override
  String playbackErrorWithDetails(String details) {
    return 'Playback error: $details';
  }

  @override
  String get searchHint => 'Search songs on YouTube…';

  @override
  String get recentTitle => 'Recent';

  @override
  String get yourLikes => 'Your Likes';

  @override
  String get recentPlaylistsTitle => 'Recently played playlists';

  @override
  String get addToPlaylist => 'Add to playlist';

  @override
  String get recentEmptyTitle => 'Nothing played yet';

  @override
  String get recentEmptyHint => 'Use the search above to get started';

  @override
  String get backToHome => 'Back to home';

  @override
  String get searchTitle => 'Search';

  @override
  String get filterPlaylists => 'Filter playlists…';

  @override
  String get searchStartHint => 'Search for a song to start playing it';

  @override
  String get searchNoResults => 'No results. Try another search.';

  @override
  String get cantCreatePlaylist => 'Could not create the playlist';

  @override
  String playlistCreated(String name) {
    return 'Playlist \"$name\" created';
  }

  @override
  String get deletePlaylistTitle => 'Delete playlist';

  @override
  String confirmDeletePlaylist(String name) {
    return 'Delete \"$name\"?';
  }

  @override
  String get confirmRemoveTrackTitle => 'Remove from this playlist?';

  @override
  String confirmRemoveTrackBody(String name) {
    return '\"$name\" will be removed from this playlist.';
  }

  @override
  String get cancel => 'Cancel';

  @override
  String get delete => 'Delete';

  @override
  String get playlistDeleted => 'Playlist deleted';

  @override
  String get playlistsTitle => 'Playlists';

  @override
  String get listViewTooltip => 'List view';

  @override
  String get gridViewTooltip => 'Grid view';

  @override
  String get noPlaylists => 'No playlists yet';

  @override
  String get createOneHere => 'Create one from here';

  @override
  String songCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count songs',
      one: '1 song',
    );
    return '$_temp0';
  }

  @override
  String get newPlaylist => 'New playlist';

  @override
  String get newPlaylistHint => 'Create a new one';

  @override
  String get playlistName => 'Name';

  @override
  String get playlistNameHint => 'My playlist';

  @override
  String get descriptionOptional => 'Description (optional)';

  @override
  String get descriptionHint => 'What is this playlist about?';

  @override
  String get description => 'Description';

  @override
  String get noCover => 'No cover';

  @override
  String get chooseImage => 'Choose image';

  @override
  String get changeImage => 'Change';

  @override
  String get removeImage => 'Remove image';

  @override
  String get images => 'Images';

  @override
  String get create => 'Create';

  @override
  String get play => 'Play';

  @override
  String get playShuffled => 'Play shuffled';

  @override
  String get emptyPlaylist => 'Empty playlist';

  @override
  String get emptyPlaylistHint => 'Add songs from the search';

  @override
  String get removeFromPlaylist => 'Remove from playlist';

  @override
  String get changeCover => 'Change cover';

  @override
  String get editPlaylist => 'Edit playlist';

  @override
  String get edit => 'Edit';

  @override
  String get playlistUpdated => 'Playlist updated';

  @override
  String get cantSaveChanges => 'Could not save the changes';

  @override
  String get lessThanOneMinute => 'less than 1 min';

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
  String get coverFromTrack => 'Cover from a song';

  @override
  String get coverFromTrackLabel => 'Cover from a song';

  @override
  String get currentCover => 'Current cover';

  @override
  String get removeCover => 'Remove cover';

  @override
  String get save => 'Save';

  @override
  String get nothingPlaying => 'Nothing playing';

  @override
  String downloadingPercent(int percent) {
    return 'Downloading… $percent%';
  }

  @override
  String get preparing => 'Preparing…';

  @override
  String get shuffleOn => 'Shuffle: on';

  @override
  String get shuffle => 'Shuffle';

  @override
  String get playlistFilterHint => 'Filter songs';

  @override
  String get searchPlaylists => 'Search playlists';

  @override
  String get noMatchingPlaylists => 'No matching playlists';

  @override
  String get playlistNoResults => 'No matching songs';

  @override
  String get previous => 'Previous';

  @override
  String get pause => 'Pause';

  @override
  String get next => 'Next';

  @override
  String get repeatOff => 'Repeat: off';

  @override
  String get repeatAll => 'Repeat: all';

  @override
  String get repeatOne => 'Repeat: one';

  @override
  String get radioOn => 'Radio: on';

  @override
  String get radioOff => 'Radio: off';

  @override
  String get removeFromFavorites => 'Remove from favorites';

  @override
  String get addToFavorites => 'Add to favorites';

  @override
  String get unmute => 'Unmute';

  @override
  String get mute => 'Mute';

  @override
  String get unknownArtist => 'Unknown artist';

  @override
  String get queue => 'Queue';

  @override
  String get queueTitle => 'Play queue';

  @override
  String get nowPlayingLabel => 'Now playing';

  @override
  String get creditsLabel => 'Credits';

  @override
  String get aboutArtist => 'About the artist';

  @override
  String get queueEmpty => 'The queue is empty';

  @override
  String get queueEmptyHint => 'Play a playlist or a song to see it here';

  @override
  String get minimize => 'Minimize';

  @override
  String get restore => 'Restore';

  @override
  String get maximize => 'Maximize';

  @override
  String get close => 'Close';

  @override
  String get noPlaylistsYet =>
      'You don\'t have any playlists yet. Create a new one.';

  @override
  String get addedToPlaylist => 'Added to playlist';

  @override
  String get alreadyInPlaylist => 'Already in this playlist';

  @override
  String get playerAnimation => 'Player animation';

  @override
  String get playerAnimationHint =>
      'Animated gradient in the player and the now-playing bars';

  @override
  String get playerAnimationEnabled => 'Use animation';

  @override
  String get playlistNamePrompt => 'Playlist name';

  @override
  String cantPlay(String error) {
    return 'Could not play: $error';
  }

  @override
  String get language => 'Language';

  @override
  String get languageHint => 'The interface language is saved between sessions';

  @override
  String get cache => 'Cache';

  @override
  String get cacheHint =>
      'Downloaded songs are stored locally for faster playback';

  @override
  String get paletteCacheTitle => 'Artwork colors';

  @override
  String get paletteCacheHint =>
      'Each cover stores 3 colors for the fullscreen background; controls and lyrics accent is derived from them.';

  @override
  String paletteCacheEntries(int n) {
    return 'Cached covers: $n';
  }

  @override
  String get paletteRecalc => 'Recalculate';

  @override
  String get recalcColors => 'Recalculate colors';

  @override
  String get reloadArtworks => 'Reload artworks';

  @override
  String get playlistCoverStyle => 'Cover style';

  @override
  String get playlistCoverStyleFull => 'Full cover';

  @override
  String get playlistCoverStyleFlat => 'Flat accent';

  @override
  String get createPlaylistFromAlbum => 'Create playlist with this album';

  @override
  String get colorsUpdated => 'Colors updated';

  @override
  String get playlistLabel => 'Playlist';

  @override
  String cacheUsed(String used, String limit) {
    return '$used of $limit';
  }

  @override
  String cacheFiles(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count files',
      one: '1 file',
    );
    return '$_temp0';
  }

  @override
  String get refresh => 'Refresh';

  @override
  String get clearCache => 'Clear cache';

  @override
  String get confirmClearCacheTitle => 'Clear cache';

  @override
  String get confirmClearCacheBody =>
      'All downloaded songs will be deleted. You\'ll need to download them again to play them.';

  @override
  String get cacheCleared => 'Cache cleared';

  @override
  String get cantClearCache => 'Could not clear the cache';

  @override
  String get openFolder => 'Open folder';

  @override
  String get cacheLimit => 'Cache limit';

  @override
  String get cacheLimitHint => 'Maximum disk space for downloaded songs';

  @override
  String get downloadsDialogTitle => 'Downloads';

  @override
  String get downloadsByPlaylist => 'By playlist';

  @override
  String get downloadsAll => 'All';

  @override
  String get downloadsEmpty => 'No downloaded songs';

  @override
  String deleteDownloadConfirm(String name) {
    return 'Delete \"$name\" from the cache? You\'ll need to download it again to play it offline.';
  }

  @override
  String get about => 'About';

  @override
  String get version => 'Version';

  @override
  String get discordPresence => 'Discord Presence';

  @override
  String get discordPresenceHint =>
      'Show what you\'re listening to on your Discord profile';

  @override
  String get discordEnabled => 'Enable presence';

  @override
  String get editMetadata => 'Edit metadata';

  @override
  String get metadataTitle => 'Title';

  @override
  String get metadataArtist => 'Artist';

  @override
  String get metadataAlbum => 'Album';

  @override
  String get metadataCoverUrl => 'Cover URL';

  @override
  String get metadataSaved => 'Metadata updated';

  @override
  String get metadataSearchDeezer => 'Search on Deezer';

  @override
  String get metadataNotFound => 'No metadata found on Deezer';

  @override
  String get metadataCoverError => 'Could not copy the image';

  @override
  String get metadataSearchOnline => 'Search online';

  @override
  String get metadataOnlineHint => 'Title and artist (or paste a Spotify URL)';

  @override
  String get metadataNoResults => 'No results';

  @override
  String get metadataApply => 'Apply';

  @override
  String get metadataSearchHint =>
      'Deezer will search using the title and artist from this form';

  @override
  String get lyrics => 'Lyrics';

  @override
  String get lyricsTitle => 'Lyrics';

  @override
  String get syncLyrics => 'Sync';

  @override
  String get refreshLyrics => 'Search lyrics';

  @override
  String get lyricsNoTrack => 'Nothing playing';

  @override
  String get lyricsNotFound => 'No lyrics found';

  @override
  String get lyricsNotFoundHint =>
      'Try fixing the artist or title from Edit metadata';

  @override
  String get karaokeSweep => 'Karaoke';

  @override
  String get karaokeSweepHint =>
      'Highlights the lyrics word by word along the song';

  @override
  String get done => 'Done';

  @override
  String get importSpotify => 'Import playlist';

  @override
  String get spotifyUrlHint => 'Spotify, YouTube or Apple Music playlist link';

  @override
  String get importAction => 'Import';

  @override
  String get spotifyFetchError =>
      'Could not read the playlist (is the link correct and public?)';

  @override
  String get importNetworkError =>
      'Could not reach the service (check your internet connection)';

  @override
  String get spotifyNoMatch => 'No match found';

  @override
  String spotifyTruncated(int limit) {
    return 'Large playlist: without Spotify Premium only the first $limit tracks are imported.';
  }

  @override
  String get karaokeSweepOn => 'Karaoke: on';

  @override
  String get karaokeSweepOff => 'Karaoke: off';

  @override
  String get skipSilence => 'Skip silence';

  @override
  String get skipSilenceHint =>
      'Automatically jumps over silent gaps during playback';

  @override
  String get syncLyricsTitle => 'Lyrics sync';

  @override
  String get syncCurrent => 'Current';

  @override
  String get lyricsSearchNoResults => 'No results found';

  @override
  String get lyricsSearchError => 'Error searching lyrics';

  @override
  String get lyricsSearchHint => 'Search lyrics (title artist)';

  @override
  String get editLyrics => 'Edit lyrics';

  @override
  String get useLyrics => 'Use lyrics';

  @override
  String get editLyricsHint => 'Paste LRC here: [mm:ss.xx] text per line';

  @override
  String get searchLyrics => 'Search lyrics';

  @override
  String get shareLyrics => 'Share lyrics';

  @override
  String get saveAsImage => 'Save image';

  @override
  String get copyText => 'Copy';

  @override
  String get copyLink => 'Copy YouTube link';

  @override
  String get linkCopied => 'Link copied';

  @override
  String get imageCopied => 'Image copied to clipboard';

  @override
  String get imageSaved => 'Image saved';

  @override
  String get shareRoundedCorners => 'Rounded corners';

  @override
  String get shareSelectLines => 'Select up to 3 lines';

  @override
  String get shareContinue => 'Continue';

  @override
  String get shareBackToSelection => 'Back to selection';

  @override
  String get shareSavedToGallery => 'Image saved to your pictures';

  @override
  String get shareSaveError => 'Could not save the image';

  @override
  String selectedLinesCount(int count, int max) {
    return '$count of $max lines selected';
  }

  @override
  String get shareBorder => 'With border';

  @override
  String shareOnSite(String site) {
    return 'Share on $site';
  }

  @override
  String lineOfTotal(int index, int total) {
    return '$index of $total';
  }

  @override
  String get audioOutput => 'Audio output';

  @override
  String get keyboardShortcuts => 'Keyboard Shortcuts';

  @override
  String get interfaceSection => 'Interface';

  @override
  String get resetPanelSizes => 'Reset panel sizes';

  @override
  String get resetPanelSizesHint =>
      'Restore sidebar and queue widths to their default values.';

  @override
  String get shortcutPlayPause => 'Play / Pause';

  @override
  String get shortcutNext => 'Next track';

  @override
  String get shortcutPrevious => 'Previous track';

  @override
  String get shortcutSeekForward => 'Seek forward 10s';

  @override
  String get shortcutSeekBackward => 'Seek backward 10s';

  @override
  String get shortcutVolumeUp => 'Volume up 5%';

  @override
  String get shortcutVolumeDown => 'Volume down 5%';

  @override
  String get shortcutMute => 'Mute / Unmute';

  @override
  String get shortcutToggleLyrics => 'Toggle lyrics';

  @override
  String get shortcutToggleQueue => 'Toggle queue';

  @override
  String get shortcutToggleSettings => 'Toggle settings';

  @override
  String get shortcutClosePanel => 'Close active panel';

  @override
  String get shortcutFullscreen => 'Fullscreen';

  @override
  String get shortcutToggleShuffle => 'Toggle shuffle';

  @override
  String get shortcutToggleRepeat => 'Toggle repeat';

  @override
  String get shortcutToggleRadio => 'Toggle radio';

  @override
  String get shortcutToggleFavorite => 'Add / remove from favorites';

  @override
  String get shortcutCategoryPlayback => 'Playback';

  @override
  String get shortcutCategoryVolume => 'Volume';

  @override
  String get shortcutCategoryNavigation => 'Navigation';

  @override
  String get shortcutCategoryModes => 'Modes';

  @override
  String get shortcutMouseBack => 'Previous track (mouse)';

  @override
  String get shortcutMouseForward => 'Next track (mouse)';

  @override
  String get provider => 'Provider:';

  @override
  String get providerAll => 'All providers';

  @override
  String get providerBetterLyrics => 'Better Lyrics';

  @override
  String get providerBiniLyrics => 'BiniLyrics';

  @override
  String get providerQq => 'QQ Music · word by word';

  @override
  String get providerKpoe => 'KPoe · word by word';

  @override
  String get providerLrclib => 'LRCLIB · line';

  @override
  String get searchArtistsSection => 'Artist';

  @override
  String get searchFilterAll => 'All';

  @override
  String get searchFilterSongs => 'Songs';

  @override
  String get searchFilterArtists => 'Artists';

  @override
  String searchArtistPlaying(String name) {
    return 'Playing $name';
  }

  @override
  String get artistTopTracks => 'Popular';

  @override
  String get artistAlbums => 'Albums';

  @override
  String get artistSingles => 'Singles';

  @override
  String get artistSubscribers => 'subscribers';

  @override
  String get artistDetailEmpty => 'Could not load this artist.';

  @override
  String get retry => 'Retry';

  @override
  String get playAll => 'Play all';

  @override
  String get visitedArtistsTitle => 'Recently visited artists';

  @override
  String get recapTitle => 'Your Recap';

  @override
  String get recapBannerSubtitle =>
      'Listening time, top songs, artists and playlists';

  @override
  String get recapRangeAll => 'All time';

  @override
  String get recapRangeMonth => '30 days';

  @override
  String get recapRangeWeek => '7 days';

  @override
  String get recapTotalTime => 'Total listening time';

  @override
  String recapHoursMinutes(int h, int m) {
    return '$h h $m min';
  }

  @override
  String recapMinutes(int m) {
    return '$m min';
  }

  @override
  String get recapTopTracks => 'Top songs';

  @override
  String get recapTopArtists => 'Top artists';

  @override
  String get recapTopPlaylists => 'Top playlists';

  @override
  String get recapDeletedPlaylist => 'Deleted playlist';

  @override
  String get recapEmpty => 'Play some music to build your recap';

  @override
  String get libraryAlbumsTitle => 'Albums with songs from your library';

  @override
  String get trendingTitle => 'Trending this week';

  @override
  String get crossfade => 'Crossfade';

  @override
  String get crossfadeHint =>
      'Fade between songs: the next track starts before the current one ends';

  @override
  String get back => 'Back';

  @override
  String get downloadPlaylist => 'Download playlist';

  @override
  String get downloadPlaylistHint =>
      'Download all tracks for offline listening';

  @override
  String get availableOffline => 'Available offline';

  @override
  String get player => 'Player';

  @override
  String searchCacheInfo(int count) {
    return '$count cached searches · artist profiles cached for 24 h';
  }

  @override
  String get savedAlbumsTitle => 'Saved albums';

  @override
  String get albumSaved => 'Album saved to library';

  @override
  String get albumRemoved => 'Album removed from library';

  @override
  String get saveAlbum => 'Save album';

  @override
  String get removeAlbum => 'Remove album';

  @override
  String get libraryTabAlbums => 'Albums';

  @override
  String get libraryTabSongs => 'Songs';

  @override
  String get checkForUpdates => 'Check for updates';

  @override
  String get updateAvailableTitle => 'New version available';

  @override
  String get updateDownloading => 'Downloading…';

  @override
  String get updateError => 'Update failed. Please try again.';

  @override
  String get updateLater => 'Later';

  @override
  String get updateOpenRelease => 'Open release page';

  @override
  String get updateDownloadAndInstall => 'Download and install';

  @override
  String get updateInstalling => 'Installing the update…';

  @override
  String get updateUpToDate => 'You are on the latest version';

  @override
  String get profile => 'Profile';

  @override
  String get login => 'Log in';

  @override
  String get register => 'Create account';

  @override
  String get loginTitle => 'Welcome back';

  @override
  String get registerTitle => 'Create your account';

  @override
  String get loginSubtitle => 'Sign in with your username or email';

  @override
  String get registerSubtitle => 'Sign up to sync your library and recap';

  @override
  String get email => 'Email';

  @override
  String get username => 'Username';

  @override
  String get nickname => 'Nickname';

  @override
  String get password => 'Password';

  @override
  String get confirmPassword => 'Confirm password';

  @override
  String get identifier => 'Username or email';

  @override
  String get loginAction => 'Sign in';

  @override
  String get registerAction => 'Create account';

  @override
  String get dontHaveAccount => 'Don\'t have an account? Sign up';

  @override
  String get alreadyHaveAccount => 'Already have an account? Sign in';

  @override
  String get loggingIn => 'Signing in…';

  @override
  String get registering => 'Creating account…';

  @override
  String get signOut => 'Sign out';

  @override
  String get checkEmailToVerify =>
      'We sent you an email to verify your account. Open the link on this device; you will be signed in automatically when you return.';

  @override
  String get emailRequired => 'Enter your email';

  @override
  String get invalidEmail => 'Invalid email';

  @override
  String get identifierRequired => 'Enter your username or email';

  @override
  String get usernameRequired => 'Enter a username';

  @override
  String get usernameInvalid =>
      'Username: 3-20 characters, letters, numbers or _';

  @override
  String get nicknameRequired => 'Enter a nickname';

  @override
  String get passwordRequired => 'Enter a password';

  @override
  String get passwordTooShort => 'Password must be at least 8 characters';

  @override
  String get passwordNeedsLetterAndDigit =>
      'Password must include letters and numbers';

  @override
  String get passwordsDontMatch => 'Passwords don\'t match';

  @override
  String get confirmPasswordRequired => 'Confirm your password';

  @override
  String get invalidCredentials => 'Incorrect username/email or password';

  @override
  String get emailNotConfirmed =>
      'You must verify your email before signing in';

  @override
  String get resendVerificationEmail => 'Resend verification email';

  @override
  String get verificationEmailResent =>
      'We resent the verification email. Open the link on this device; you will be signed in automatically when you return.';

  @override
  String get emailLinkExpired =>
      'The verification link is invalid or has expired. Request a new one.';

  @override
  String get emailLinkInvalid =>
      'Could not verify your email. Request a new link.';

  @override
  String get usernameTaken => 'That username is already taken';

  @override
  String get emailTaken => 'That email is already registered';

  @override
  String get weakPassword =>
      'The password does not meet the security requirements';

  @override
  String get rateLimited => 'Too many attempts. Wait a few minutes.';

  @override
  String get authNotConfigured => 'Supabase is not configured';

  @override
  String get authConfigMissingUrl =>
      'Add SUPABASE_URL to lib/.env to enable accounts.';

  @override
  String get authConfigMissingKey => 'Add PUBLISHABLE_KEY to lib/.env.';

  @override
  String get authConfigMissingEnv => 'lib/.env was not found.';

  @override
  String get authNetworkError => 'No connection to the server. Try again.';

  @override
  String get authUnknownError => 'Could not complete the operation';

  @override
  String get profilePlaylists => 'User playlists';

  @override
  String get profileNoPlaylists => 'This user doesn\'t have any playlists yet';

  @override
  String get profileSyncing => 'Syncing…';

  @override
  String get profileSyncFailed => 'Will sync when connected';

  @override
  String get showPassword => 'Show password';

  @override
  String get hidePassword => 'Hide password';

  @override
  String get accountCreated => 'Account created';

  @override
  String get welcomeBack => 'Signed in';

  @override
  String profileLastSync(String time) {
    return 'Synced: $time';
  }

  @override
  String get syncNow => 'Sync now';

  @override
  String get settingsGeneral => 'General';

  @override
  String get settingsPlayback => 'Playback';

  @override
  String get settingsStorage => 'Storage';

  @override
  String get settingsShortcuts => 'Shortcuts';

  @override
  String get settingsAccount => 'Account';

  @override
  String get signOutHint => 'Sign out on this device.';

  @override
  String get accountNotSignedIn => 'No account is signed in.';

  @override
  String get playlistAccentBackground => 'Accent background';

  @override
  String get playlistAccentBackgroundHint =>
      'Tints the playlist detail background with the cover color. Turn off for a black background while keeping accent buttons.';

  @override
  String get fullscreenBackdrop => 'Fullscreen style';

  @override
  String get fullscreenBackdropHint =>
      'Choose the visual style for the fullscreen player.';

  @override
  String get fullscreenBackdropLiquid => 'Liquid';

  @override
  String get fullscreenBackdropSpectrum => 'Spectrum';

  @override
  String get fullscreenBackdropNowPlaying => 'Now Playing';

  @override
  String get fullscreenSpectrumStyle => 'Spectrum effect';

  @override
  String get fullscreenSpectrumClassic => 'Classic';

  @override
  String get fullscreenSpectrumBlocks => '8 bars';

  @override
  String get equalizer => 'Equalizer';

  @override
  String get equalizerEnable => 'Enable equalizer';

  @override
  String get equalizerPreset => 'Presets';

  @override
  String get equalizerPresetFlat => 'Flat';

  @override
  String get equalizerPresetRock => 'Rock';

  @override
  String get equalizerPresetPop => 'Pop';

  @override
  String get equalizerPresetJazz => 'Jazz';

  @override
  String get equalizerPresetBass => 'Bass';

  @override
  String get equalizerPresetTreble => 'Treble';

  @override
  String get equalizerPresetVocal => 'Vocal';

  @override
  String get equalizerPresetClassical => 'Classical';

  @override
  String get equalizerHint =>
      'Adjust the 10 bands between -12 and +12 dB. Your settings are saved automatically.';
}
