import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/binaries.dart';
import '../../data/database.dart';
import '../../l10n/generated/app_localizations.dart';
import '../../services/auth_service.dart';
import '../../services/user_sync_service.dart';
import '../widgets/cover_image.dart';
import '../widgets/player_bar.dart'
    show kPlayerClearance, mobileScrollClearance;
import '../widgets/screen_header.dart';
import '../widgets/scrup_toasts.dart';

class UserView extends StatefulWidget {
  final ValueChanged<Playlist>? onOpenPlaylist;

  const UserView({super.key, this.onOpenPlaylist});

  @override
  State<UserView> createState() => _UserViewState();
}

enum _AuthMode { login, register }

class _UserViewState extends State<UserView> {
  late final Stream<List<Playlist>> _playlistsStream;
  late final Stream<Map<int, int>> _countsStream;
  StreamSubscription<List<Playlist>>? _playlistsSub;
  StreamSubscription<Map<int, int>>? _countsSub;
  List<Playlist> _playlists = const [];
  Map<int, int> _counts = const {};

  _AuthMode _mode = _AuthMode.login;
  final _identifierCtrl = TextEditingController();
  final _loginPasswordCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _usernameCtrl = TextEditingController();
  final _nicknameCtrl = TextEditingController();
  final _registerPasswordCtrl = TextEditingController();
  final _confirmPasswordCtrl = TextEditingController();

  bool _obscureLogin = true;
  bool _obscureRegister = true;
  bool _obscureConfirm = true;
  bool _busy = false;
  bool _resending = false;
  bool _showResend = false;
  String? _errorText;
  String? _infoText;

  @override
  void initState() {
    super.initState();
    final db = context.read<AppDatabase>();
    _playlistsStream = db.watchPlaylists();
    _playlistsSub = _playlistsStream.listen((playlists) {
      if (!mounted) return;
      setState(() => _playlists = playlists);
    });
    _countsStream = db.watchPlaylistTrackCounts();
    _countsSub = _countsStream.listen((counts) {
      if (!mounted) return;
      setState(() => _counts = counts);
    });
  }

  @override
  void dispose() {
    _playlistsSub?.cancel();
    _countsSub?.cancel();
    _identifierCtrl.dispose();
    _loginPasswordCtrl.dispose();
    _emailCtrl.dispose();
    _usernameCtrl.dispose();
    _nicknameCtrl.dispose();
    _registerPasswordCtrl.dispose();
    _confirmPasswordCtrl.dispose();
    super.dispose();
  }

  void _switchMode(_AuthMode next) {
    context.read<AuthService>().clearDeepLinkError();
    setState(() {
      _mode = next;
      _errorText = null;
      _infoText = null;
      _showResend = false;
    });
  }

  String? _validateLogin(AppLocalizations l10n) {
    if (_identifierCtrl.text.trim().isEmpty) return l10n.identifierRequired;
    if (_loginPasswordCtrl.text.isEmpty) return l10n.passwordRequired;
    return null;
  }

  String? _validateRegister(AppLocalizations l10n) {
    final email = _emailCtrl.text.trim();
    if (email.isEmpty) return l10n.emailRequired;
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
      return l10n.invalidEmail;
    }
    final username = _usernameCtrl.text.trim();
    if (username.isEmpty) return l10n.usernameRequired;
    if (!RegExp(r'^[A-Za-z0-9_]{3,20}$').hasMatch(username)) {
      return l10n.usernameInvalid;
    }
    if (_nicknameCtrl.text.trim().isEmpty) return l10n.nicknameRequired;
    final password = _registerPasswordCtrl.text;
    if (password.isEmpty) return l10n.passwordRequired;
    if (password.length < 8) return l10n.passwordTooShort;
    if (!RegExp(r'[A-Za-z]').hasMatch(password) ||
        !RegExp(r'\d').hasMatch(password)) {
      return l10n.passwordNeedsLetterAndDigit;
    }
    if (_confirmPasswordCtrl.text.isEmpty) {
      return l10n.confirmPasswordRequired;
    }
    if (password != _confirmPasswordCtrl.text) {
      return l10n.passwordsDontMatch;
    }
    return null;
  }

  String _messageForStatus(AuthResult result, AppLocalizations l10n) {
    switch (result.status) {
      case AuthResultStatus.invalidCredentials:
        return l10n.invalidCredentials;
      case AuthResultStatus.emailNotConfirmed:
        return l10n.emailNotConfirmed;
      case AuthResultStatus.usernameTaken:
        return l10n.usernameTaken;
      case AuthResultStatus.emailTaken:
        return l10n.emailTaken;
      case AuthResultStatus.weakPassword:
        return l10n.weakPassword;
      case AuthResultStatus.rateLimited:
        return l10n.rateLimited;
      case AuthResultStatus.notConfigured:
        return l10n.authNotConfigured;
      case AuthResultStatus.networkError:
        return l10n.authNetworkError;
      case AuthResultStatus.unknown:
      case AuthResultStatus.success:
      case AuthResultStatus.needsEmailConfirmation:
        return l10n.authUnknownError;
    }
  }

  Future<void> _submitLogin() async {
    final l10n = AppLocalizations.of(context);
    final validation = _validateLogin(l10n);
    if (validation != null) {
      setState(() {
        _errorText = validation;
        _infoText = null;
      });
      return;
    }
    setState(() {
      _busy = true;
      _errorText = null;
      _infoText = null;
      _showResend = false;
    });
    final auth = context.read<AuthService>();
    final result = await auth.signIn(
      identifier: _identifierCtrl.text,
      password: _loginPasswordCtrl.text,
    );
    if (!mounted) return;
    setState(() {
      _busy = false;
      _showResend = result.status == AuthResultStatus.emailNotConfirmed;
    });
    if (result.status == AuthResultStatus.success) {
      _loginPasswordCtrl.clear();
      showScrupToast(l10n.welcomeBack, kind: ScrupToastKind.success);
      return;
    }
    setState(() => _errorText = _messageForStatus(result, l10n));
  }

  Future<void> _resendVerification() async {
    final l10n = AppLocalizations.of(context);
    final identifier = _identifierCtrl.text.trim();
    if (identifier.isEmpty) {
      setState(() {
        _errorText = l10n.identifierRequired;
        _infoText = null;
      });
      return;
    }
    setState(() {
      _resending = true;
      _errorText = null;
      _infoText = null;
    });
    final auth = context.read<AuthService>();
    final result = await auth.resendConfirmation(identifier: identifier);
    if (!mounted) return;
    setState(() {
      _resending = false;
      if (result.status == AuthResultStatus.success) {
        _showResend = false;
        _infoText = l10n.verificationEmailResent;
      } else {
        _errorText = _messageForStatus(result, l10n);
      }
    });
  }

  Future<void> _submitRegister() async {
    final l10n = AppLocalizations.of(context);
    final validation = _validateRegister(l10n);
    if (validation != null) {
      setState(() {
        _errorText = validation;
        _infoText = null;
      });
      return;
    }
    setState(() {
      _busy = true;
      _errorText = null;
      _infoText = null;
      _showResend = false;
    });
    final auth = context.read<AuthService>();
    final email = _emailCtrl.text.trim();
    final result = await auth.signUp(
      email: email,
      username: _usernameCtrl.text,
      nickname: _nicknameCtrl.text,
      password: _registerPasswordCtrl.text,
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (result.status == AuthResultStatus.needsEmailConfirmation) {
      setState(() {
        _mode = _AuthMode.login;
        _identifierCtrl.text = email;
        _loginPasswordCtrl.clear();
        _registerPasswordCtrl.clear();
        _confirmPasswordCtrl.clear();
        _errorText = null;
        _infoText = l10n.checkEmailToVerify;
        _showResend = true;
      });
      return;
    }
    if (result.status == AuthResultStatus.success) {
      _registerPasswordCtrl.clear();
      _confirmPasswordCtrl.clear();
      showScrupToast(l10n.accountCreated, kind: ScrupToastKind.success);
      return;
    }
    setState(() => _errorText = _messageForStatus(result, l10n));
  }

  Widget _mobileHeader(ThemeData theme, AppLocalizations l10n) {
    return SliverPersistentHeader(
      pinned: true,
      floating: false,
      delegate: ScreenHeaderDelegate(
        topInset: MediaQuery.paddingOf(context).top,
        child: Row(
          children: [
            Expanded(
              child: Text(
                l10n.profile,
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _desktopTitle(ThemeData theme, AppLocalizations l10n) {
    return Text(
      l10n.profile,
      style: theme.textTheme.headlineSmall?.copyWith(
        fontWeight: FontWeight.w800,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);
    final auth = context.watch<AuthService>();
    final mobile = Binaries.isMobile;

    final Widget body;
    if (!auth.configured) {
      body = _buildConfigBody(theme, l10n, mobile, auth);
    } else if (auth.isSignedIn) {
      body = _buildProfileBody(theme, l10n, mobile, auth);
    } else {
      body = _buildAuthBody(theme, l10n, mobile, auth);
    }

    if (mobile) return body;

    return Container(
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
            color: theme.colorScheme.surfaceContainerHighest.withValues(
              alpha: 0.72,
            ),
          ),
          child: body,
        ),
      ),
    );
  }

  Widget _buildConfigBody(
    ThemeData theme,
    AppLocalizations l10n,
    bool mobile,
    AuthService auth,
  ) {
    final detail = switch (auth.configError) {
      'missing_url' => l10n.authConfigMissingUrl,
      'missing_key' => l10n.authConfigMissingKey,
      'missing_env' => l10n.authConfigMissingEnv,
      _ => l10n.authUnknownError,
    };
    final cs = theme.colorScheme;
    return Material(
      color: Colors.transparent,
      child: CustomScrollView(
        slivers: [
          if (mobile) _mobileHeader(theme, l10n),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(20, mobile ? 8 : 20, 20, 12),
            sliver: SliverList.list(
              children: [
                if (!mobile) _desktopTitle(theme, l10n),
                const SizedBox(height: 20),
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 520),
                    child: Container(
                      padding: const EdgeInsets.all(24),
                      decoration: BoxDecoration(
                        color: cs.surfaceContainerHigh.withValues(alpha: 0.55),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: cs.outlineVariant.withValues(alpha: 0.2),
                        ),
                      ),
                      child: Column(
                        children: [
                          Icon(
                            Icons.cloud_off_rounded,
                            size: 56,
                            color: cs.onSurfaceVariant,
                          ),
                          const SizedBox(height: 14),
                          Text(
                            l10n.authNotConfigured,
                            textAlign: TextAlign.center,
                            style: theme.textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            detail,
                            textAlign: TextAlign.center,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (mobile)
            SliverToBoxAdapter(
              child: SizedBox(height: mobileScrollClearance(context)),
            ),
        ],
      ),
    );
  }

  Widget _buildProfileBody(
    ThemeData theme,
    AppLocalizations l10n,
    bool mobile,
    AuthService auth,
  ) {
    final sync = context.watch<UserSyncService>();
    final cs = theme.colorScheme;
    final username = auth.displayUsername;
    final nickname = auth.displayNickname;

    final slivers = <Widget>[
      if (mobile) _mobileHeader(theme, l10n),
      SliverPadding(
        padding: EdgeInsets.fromLTRB(
          mobile ? 16 : 20,
          mobile ? 8 : 20,
          mobile ? 16 : 20,
          0,
        ),
        sliver: SliverList.list(
          children: [
            if (!mobile) _desktopTitle(theme, l10n),
            const SizedBox(height: 16),
            _ProfileHeader(
              nickname: nickname,
              username: username,
              avatarUrl: auth.avatarUrl,
              syncing: sync.syncing,
              lastSyncFailed: sync.lastSyncFailed,
              lastSyncedAt: sync.lastSyncedAt,
              canManualSync: sync.canManualSync,
              onSyncNow: () => sync.syncNow(manual: true),
              loadingProfile: auth.loadingProfile && auth.profile == null,
            ),
            const SizedBox(height: 24),
            Row(
              children: [
                Expanded(
                  child: Text(
                    l10n.profilePlaylists,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (_playlists.isNotEmpty)
                  Text(
                    '${_playlists.length}',
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
          ],
        ),
      ),
      if (_playlists.isEmpty)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
            child: Center(
              child: Column(
                children: [
                  Icon(
                    Icons.queue_music_rounded,
                    size: 56,
                    color: cs.onSurfaceVariant.withValues(alpha: 0.35),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    l10n.profileNoPlaylists,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
        )
      else
        SliverPadding(
          padding: EdgeInsets.fromLTRB(
            mobile ? 16 : 20,
            0,
            mobile ? 16 : 20,
            12,
          ),
          sliver: SliverGrid(
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 210,
              mainAxisSpacing: 12,
              crossAxisSpacing: 12,
              mainAxisExtent: 230,
            ),
            delegate: SliverChildBuilderDelegate((context, i) {
              final playlist = _playlists[i];
              return _ProfilePlaylistCard(
                playlist: playlist,
                count: _counts[playlist.id] ?? 0,
                onTap: widget.onOpenPlaylist == null
                    ? null
                    : () => widget.onOpenPlaylist!(playlist),
              );
            }, childCount: _playlists.length),
          ),
        ),
      SliverToBoxAdapter(
        child: SizedBox(
          height: mobile ? mobileScrollClearance(context) : kPlayerClearance,
        ),
      ),
    ];

    return Material(
      color: Colors.transparent,
      child: CustomScrollView(slivers: slivers),
    );
  }

  Widget _buildAuthBody(
    ThemeData theme,
    AppLocalizations l10n,
    bool mobile,
    AuthService auth,
  ) {
    final cs = theme.colorScheme;
    final isLogin = _mode == _AuthMode.login;

    return Material(
      color: Colors.transparent,
      child: CustomScrollView(
        slivers: [
          if (mobile) _mobileHeader(theme, l10n),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(
              mobile ? 16 : 20,
              mobile ? 8 : 20,
              mobile ? 16 : 20,
              24,
            ),
            sliver: SliverList.list(
              children: [
                if (!mobile) _desktopTitle(theme, l10n),
                const SizedBox(height: 20),
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 520),
                    child: Container(
                      padding: EdgeInsets.all(mobile ? 20 : 28),
                      decoration: BoxDecoration(
                        color: cs.surfaceContainerHigh.withValues(alpha: 0.55),
                        borderRadius: BorderRadius.circular(22),
                        border: Border.all(
                          color: cs.outlineVariant.withValues(alpha: 0.2),
                        ),
                      ),
                      child: AutofillGroup(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Icon(
                              isLogin
                                  ? Icons.login_rounded
                                  : Icons.person_add_alt_1_rounded,
                              size: 40,
                              color: cs.primary,
                            ),
                            const SizedBox(height: 12),
                            Text(
                              isLogin ? l10n.loginTitle : l10n.registerTitle,
                              textAlign: TextAlign.center,
                              style: theme.textTheme.headlineSmall?.copyWith(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              isLogin
                                  ? l10n.loginSubtitle
                                  : l10n.registerSubtitle,
                              textAlign: TextAlign.center,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(height: 18),
                            if (auth.deepLinkErrorCode != null) ...[
                              _BannerMessage(
                                text: auth.deepLinkErrorCode == 'otp_expired'
                                    ? l10n.emailLinkExpired
                                    : l10n.emailLinkInvalid,
                                color: cs.error,
                                icon: Icons.link_off_rounded,
                              ),
                              const SizedBox(height: 12),
                            ],
                            if (_infoText != null) ...[
                              _BannerMessage(
                                text: _infoText!,
                                color: cs.primary,
                                icon: Icons.mark_email_read_rounded,
                              ),
                              const SizedBox(height: 12),
                            ],
                            if (_errorText != null) ...[
                              _BannerMessage(
                                text: _errorText!,
                                color: cs.error,
                                icon: Icons.error_outline_rounded,
                              ),
                              const SizedBox(height: 12),
                            ],
                            if (isLogin)
                              ..._loginFields(theme, l10n)
                            else
                              ..._registerFields(theme, l10n),
                            const SizedBox(height: 18),
                            SizedBox(
                              height: 46,
                              child: FilledButton(
                                onPressed: (_busy || _resending)
                                    ? null
                                    : (isLogin
                                          ? _submitLogin
                                          : _submitRegister),
                                child: _busy
                                    ? Row(
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        children: [
                                          const SizedBox(
                                            width: 18,
                                            height: 18,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                            ),
                                          ),
                                          const SizedBox(width: 10),
                                          Text(
                                            isLogin
                                                ? l10n.loggingIn
                                                : l10n.registering,
                                          ),
                                        ],
                                      )
                                    : Text(
                                        isLogin
                                            ? l10n.loginAction
                                            : l10n.registerAction,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                              ),
                            ),
                            const SizedBox(height: 8),
                            TextButton(
                              onPressed: (_busy || _resending)
                                  ? null
                                  : () => _switchMode(
                                      isLogin
                                          ? _AuthMode.register
                                          : _AuthMode.login,
                                    ),
                              child: Text(
                                isLogin
                                    ? l10n.dontHaveAccount
                                    : l10n.alreadyHaveAccount,
                              ),
                            ),
                            if (isLogin &&
                                (_showResend ||
                                    auth.deepLinkErrorCode != null)) ...[
                              TextButton.icon(
                                onPressed: (_busy || _resending)
                                    ? null
                                    : _resendVerification,
                                icon: _resending
                                    ? const SizedBox(
                                        width: 15,
                                        height: 15,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                        ),
                                      )
                                    : const Icon(
                                        Icons.mark_email_unread_rounded,
                                        size: 18,
                                      ),
                                label: Text(l10n.resendVerificationEmail),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (mobile)
            SliverToBoxAdapter(
              child: SizedBox(height: mobileScrollClearance(context)),
            ),
        ],
      ),
    );
  }

  List<Widget> _loginFields(ThemeData theme, AppLocalizations l10n) {
    return [
      TextField(
        controller: _identifierCtrl,
        enabled: !_busy,
        textInputAction: TextInputAction.next,
        autofillHints: const [AutofillHints.username, AutofillHints.email],
        decoration: _inputDecoration(
          l10n.identifier,
          Icons.person_outline_rounded,
        ),
      ),
      const SizedBox(height: 12),
      TextField(
        controller: _loginPasswordCtrl,
        enabled: !_busy,
        obscureText: _obscureLogin,
        textInputAction: TextInputAction.done,
        onSubmitted: (_) => _busy ? null : _submitLogin(),
        autofillHints: const [AutofillHints.password],
        decoration: _inputDecoration(
          l10n.password,
          Icons.lock_outline_rounded,
          suffix: IconButton(
            tooltip: _obscureLogin ? l10n.showPassword : l10n.hidePassword,
            icon: Icon(
              _obscureLogin
                  ? Icons.visibility_rounded
                  : Icons.visibility_off_rounded,
              size: 20,
            ),
            onPressed: () => setState(() => _obscureLogin = !_obscureLogin),
          ),
        ),
      ),
    ];
  }

  List<Widget> _registerFields(ThemeData theme, AppLocalizations l10n) {
    return [
      TextField(
        controller: _emailCtrl,
        enabled: !_busy,
        keyboardType: TextInputType.emailAddress,
        textInputAction: TextInputAction.next,
        autofillHints: const [AutofillHints.email],
        decoration: _inputDecoration(l10n.email, Icons.mail_outline_rounded),
      ),
      const SizedBox(height: 12),
      TextField(
        controller: _usernameCtrl,
        enabled: !_busy,
        textInputAction: TextInputAction.next,
        maxLength: 20,
        decoration: _inputDecoration(
          l10n.username,
          Icons.alternate_email_rounded,
        ).copyWith(counterText: ''),
      ),
      const SizedBox(height: 12),
      TextField(
        controller: _nicknameCtrl,
        enabled: !_busy,
        textInputAction: TextInputAction.next,
        maxLength: 60,
        decoration: _inputDecoration(
          l10n.nickname,
          Icons.badge_outlined,
        ).copyWith(counterText: ''),
      ),
      const SizedBox(height: 12),
      TextField(
        controller: _registerPasswordCtrl,
        enabled: !_busy,
        obscureText: _obscureRegister,
        textInputAction: TextInputAction.next,
        autofillHints: const [AutofillHints.newPassword],
        decoration: _inputDecoration(
          l10n.password,
          Icons.lock_outline_rounded,
          suffix: IconButton(
            tooltip: _obscureRegister ? l10n.showPassword : l10n.hidePassword,
            icon: Icon(
              _obscureRegister
                  ? Icons.visibility_rounded
                  : Icons.visibility_off_rounded,
              size: 20,
            ),
            onPressed: () =>
                setState(() => _obscureRegister = !_obscureRegister),
          ),
        ),
      ),
      const SizedBox(height: 12),
      TextField(
        controller: _confirmPasswordCtrl,
        enabled: !_busy,
        obscureText: _obscureConfirm,
        textInputAction: TextInputAction.done,
        onSubmitted: (_) => _busy ? null : _submitRegister(),
        autofillHints: const [AutofillHints.newPassword],
        decoration: _inputDecoration(
          l10n.confirmPassword,
          Icons.lock_reset_rounded,
          suffix: IconButton(
            tooltip: _obscureConfirm ? l10n.showPassword : l10n.hidePassword,
            icon: Icon(
              _obscureConfirm
                  ? Icons.visibility_rounded
                  : Icons.visibility_off_rounded,
              size: 20,
            ),
            onPressed: () => setState(() => _obscureConfirm = !_obscureConfirm),
          ),
        ),
      ),
    ];
  }

  InputDecoration _inputDecoration(
    String label,
    IconData icon, {
    Widget? suffix,
  }) {
    final cs = Theme.of(context).colorScheme;
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.28)),
    );
    return InputDecoration(
      labelText: label,
      prefixIcon: Icon(icon, size: 20),
      suffixIcon: suffix,
      filled: true,
      fillColor: cs.surfaceContainerHighest.withValues(alpha: 0.45),
      border: border,
      enabledBorder: border,
      focusedBorder: border.copyWith(
        borderSide: BorderSide(color: cs.primary, width: 1.6),
      ),
    );
  }
}

class _BannerMessage extends StatelessWidget {
  final String text;
  final Color color;
  final IconData icon;

  const _BannerMessage({
    required this.text,
    required this.color,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: color,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ProfileHeader extends StatelessWidget {
  final String nickname;
  final String username;
  final String? avatarUrl;
  final bool syncing;
  final bool lastSyncFailed;
  final DateTime? lastSyncedAt;
  final bool canManualSync;
  final VoidCallback onSyncNow;
  final bool loadingProfile;

  const _ProfileHeader({
    required this.nickname,
    required this.username,
    required this.avatarUrl,
    required this.syncing,
    required this.lastSyncFailed,
    required this.lastSyncedAt,
    required this.canManualSync,
    required this.onSyncNow,
    required this.loadingProfile,
  });

  String _formatTime(DateTime dt) {
    final local = dt.toLocal();
    final h = local.hour.toString().padLeft(2, '0');
    final m = local.minute.toString().padLeft(2, '0');
    return '$h:$m';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);
    final cs = theme.colorScheme;
    final onAccent = cs.onPrimary;
    final avatarSource = avatarUrl;

    Widget syncStatus;
    if (syncing) {
      syncStatus = Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.start,
        children: [
          SizedBox(
            width: 13,
            height: 13,
            child: CircularProgressIndicator(strokeWidth: 2, color: onAccent),
          ),
          const SizedBox(width: 7),
          Flexible(
            child: Text(
              l10n.profileSyncing,
              style: theme.textTheme.bodySmall?.copyWith(
                color: onAccent.withValues(alpha: 0.85),
              ),
            ),
          ),
        ],
      );
    } else if (lastSyncFailed) {
      syncStatus = Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.start,
        children: [
          Icon(Icons.cloud_off_rounded, size: 16, color: onAccent),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              l10n.profileSyncFailed,
              style: theme.textTheme.bodySmall?.copyWith(
                color: onAccent.withValues(alpha: 0.85),
              ),
            ),
          ),
        ],
      );
    } else if (lastSyncedAt != null) {
      syncStatus = Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.start,
        children: [
          Icon(Icons.cloud_done_rounded, size: 16, color: onAccent),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              l10n.profileLastSync(_formatTime(lastSyncedAt!)),
              style: theme.textTheme.bodySmall?.copyWith(
                color: onAccent.withValues(alpha: 0.85),
              ),
            ),
          ),
        ],
      );
    } else {
      syncStatus = const SizedBox.shrink();
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        color: cs.primary,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 84,
                height: 84,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: onAccent.withValues(alpha: 0.18),
                  border: Border.all(
                    color: onAccent.withValues(alpha: 0.28),
                    width: 2,
                  ),
                ),
                child: ClipOval(
                  child: CoverImage(
                    source: avatarSource,
                    width: 84,
                    height: 84,
                    fallback: Icon(
                      Icons.person_rounded,
                      size: 48,
                      color: onAccent,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      nickname,
                      textAlign: TextAlign.start,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.headlineSmall?.copyWith(
                        color: onAccent,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '@$username',
                      textAlign: TextAlign.start,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: onAccent.withValues(alpha: 0.82),
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    if (loadingProfile) ...[
                      const SizedBox(height: 8),
                      SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: onAccent,
                        ),
                      ),
                    ] else if (syncStatus is! SizedBox) ...[
                      const SizedBox(height: 8),
                      syncStatus,
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Align(
            alignment: Alignment.bottomRight,
            child: FilledButton.icon(
              onPressed: canManualSync ? onSyncNow : null,
              style: FilledButton.styleFrom(
                backgroundColor: onAccent,
                foregroundColor: cs.primary,
                disabledBackgroundColor: onAccent.withValues(alpha: 0.22),
                disabledForegroundColor: onAccent.withValues(alpha: 0.65),
              ),
              icon: syncing
                  ? SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: cs.primary,
                      ),
                    )
                  : const Icon(Icons.sync_rounded, size: 18),
              label: Text(l10n.syncNow),
            ),
          ),
        ],
      ),
    );
  }
}

class _ProfilePlaylistCard extends StatelessWidget {
  final Playlist playlist;
  final int count;
  final VoidCallback? onTap;

  const _ProfilePlaylistCard({
    required this.playlist,
    required this.count,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);
    final cs = theme.colorScheme;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: CoverImage(
                  source: playlist.coverUrl,
                  cacheWidth: 220,
                  fallback: Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(10),
                      color: playlist.isFavorites
                          ? cs.primary.withValues(alpha: 0.18)
                          : cs.surfaceContainerHigh,
                    ),
                    child: Icon(
                      playlist.isFavorites
                          ? Icons.favorite_rounded
                          : Icons.queue_music_rounded,
                      size: 30,
                      color: cs.primary.withValues(alpha: 0.7),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              playlist.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              l10n.songCount(count),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                color: cs.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
