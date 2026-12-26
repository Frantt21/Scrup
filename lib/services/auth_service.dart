import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/app_config.dart';

enum AuthResultStatus {
  success,
  needsEmailConfirmation,
  invalidCredentials,
  emailNotConfirmed,
  usernameTaken,
  emailTaken,
  weakPassword,
  rateLimited,
  notConfigured,
  networkError,
  unknown,
}

class AuthResult {
  final AuthResultStatus status;
  final String? message;

  const AuthResult(this.status, {this.message});

  bool get isSuccess =>
      status == AuthResultStatus.success ||
      status == AuthResultStatus.needsEmailConfirmation;
}

class UserProfile {
  final String id;
  final String username;
  final String nickname;
  final String? avatarUrl;
  final Map<String, dynamic> preferences;

  const UserProfile({
    required this.id,
    required this.username,
    required this.nickname,
    this.avatarUrl,
    this.preferences = const {},
  });

  factory UserProfile.fromMap(Map<String, dynamic> map) {
    final rawPrefs = map['preferences'];
    return UserProfile(
      id: map['id'] as String,
      username: (map['username'] as String? ?? '').toLowerCase(),
      nickname: map['nickname'] as String? ?? '',
      avatarUrl: map['avatar_url'] as String?,
      preferences: rawPrefs is Map
          ? Map<String, dynamic>.from(rawPrefs)
          : const {},
    );
  }

  Map<String, dynamic> toMap() => {
    'id': id,
    'username': username,
    'nickname': nickname,
    'avatar_url': avatarUrl,
    'preferences': preferences,
  };
}

class AuthService extends ChangeNotifier {
  AuthService._({
    required this.configured,
    this.configError,
    SupabaseClient? client,
  }) : _client = client;

  final bool configured;
  final String? configError;
  final SupabaseClient? _client;

  User? _user;
  UserProfile? _profile;
  bool _loadingProfile = false;
  bool _disposed = false;
  String? _profileLoadUserId;
  Future<void>? _profileLoadFuture;
  String? _deepLinkErrorCode;
  StreamSubscription<AuthState>? _authSub;

  SupabaseClient? get client => _client;
  User? get currentUser => _user;
  UserProfile? get profile => _profile;
  bool get isSignedIn => _user != null;
  bool get loadingProfile => _loadingProfile;
  String? get deepLinkErrorCode => _deepLinkErrorCode;
  String? get userId => _user?.id;

  String get displayUsername {
    final p = _profile;
    if (p != null && p.username.isNotEmpty) return p.username;
    final meta = _user?.userMetadata;
    final fromMeta = meta?['username'];
    if (fromMeta is String && fromMeta.isNotEmpty) return fromMeta;
    return 'usuario';
  }

  String get displayNickname {
    final p = _profile;
    if (p != null && p.nickname.isNotEmpty) return p.nickname;
    final meta = _user?.userMetadata;
    final fromMeta = meta?['nickname'];
    if (fromMeta is String && fromMeta.isNotEmpty) return fromMeta;
    return displayUsername;
  }

  String? get avatarUrl => _profile?.avatarUrl;

  static Future<AuthService> create() async {
    final config = await AppConfig.load();
    if (!config.hasSupabase) {
      return AuthService._(
        configured: false,
        configError: config.configError ?? 'missing_url',
      );
    }
    try {
      await Supabase.initialize(
        url: config.supabaseUrl!,
        publishableKey: config.supabaseKey!,
      );
      final service = AuthService._(
        configured: true,
        client: Supabase.instance.client,
      );
      await service._init();
      return service;
    } catch (_) {
      return AuthService._(configured: false, configError: 'init_failed');
    }
  }

  Future<void> _init() async {
    final c = _client;
    if (c == null) return;
    _authSub = c.auth.onAuthStateChange.listen(
      (state) {
        if (state.event == AuthChangeEvent.signedOut) {
          unawaited(_handleUser(null));
        } else {
          final user = state.session?.user ?? c.auth.currentUser;
          if (user != null) unawaited(_handleUser(user));
        }
      },
      onError: (Object error, StackTrace _) {
        if (error is AuthException) {
          final code = error.statusCode ?? error.code;
          if (code == 'otp_expired') {
            _deepLinkErrorCode = 'otp_expired';
            _notify();
          } else if (error.code == 'access_denied' ||
              error.code == 'invalid_request') {
            _deepLinkErrorCode = 'link_invalid';
            _notify();
          }
        }
      },
    );
    await _handleUser(c.auth.currentUser, waitForProfile: false);
  }

  Future<void> _handleUser(User? user, {bool waitForProfile = true}) async {
    if (_disposed) return;
    final sameUser = user != null && user.id == _user?.id;
    if (sameUser && _profile != null) {
      _user = user;
      return;
    }
    _user = user;
    if (user == null) {
      _profile = null;
      _loadingProfile = false;
      _notify();
      return;
    }
    if (!sameUser) {
      _profile = null;
      _loadingProfile = false;
    }
    if (_profile == null) {
      final cached = await _readCachedProfile(user.id);
      if (_disposed || _user?.id != user.id) return;
      _profile = cached;
    }
    _loadingProfile = true;
    _notify();
    if (waitForProfile) {
      await _loadProfile(user);
    } else {
      unawaited(_loadProfile(user));
    }
  }

  Future<void> _loadProfile(User user) {
    final existing = _profileLoadFuture;
    if (existing != null && _profileLoadUserId == user.id) return existing;
    final future = _loadProfileNow(user);
    _profileLoadUserId = user.id;
    _profileLoadFuture = future;
    future.whenComplete(() {
      if (identical(_profileLoadFuture, future)) {
        _profileLoadFuture = null;
        _profileLoadUserId = null;
      }
    });
    return future;
  }

  Future<void> _loadProfileNow(User user) async {
    final c = _client;
    if (c == null) return;
    try {
      var data = await c
          .from('profiles')
          .select('id, username, nickname, avatar_url, preferences')
          .eq('id', user.id)
          .maybeSingle()
          .timeout(const Duration(seconds: 8));
      if (data == null) {
        final meta = user.userMetadata ?? const <String, dynamic>{};
        final username = (meta['username'] as String? ?? '')
            .trim()
            .toLowerCase();
        final nickname = (meta['nickname'] as String? ?? '').trim();
        if (username.isNotEmpty && nickname.isNotEmpty) {
          data = await c
              .from('profiles')
              .insert({
                'id': user.id,
                'username': username,
                'nickname': nickname,
              })
              .select('id, username, nickname, avatar_url, preferences')
              .maybeSingle()
              .timeout(const Duration(seconds: 8));
        }
      }
      if (data != null) {
        final loaded = UserProfile.fromMap(Map<String, dynamic>.from(data));
        if (_disposed || _user?.id != user.id) return;
        _profile = loaded;
        await _writeCachedProfile(loaded);
      }
    } catch (_) {
    } finally {
      if (!_disposed && _user?.id == user.id) {
        _loadingProfile = false;
        _notify();
      }
    }
  }

  Future<UserProfile?> _readCachedProfile(String id) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('auth.profile.$id');
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        return UserProfile.fromMap(Map<String, dynamic>.from(decoded));
      }
    } catch (_) {}
    return null;
  }

  Future<void> _writeCachedProfile(UserProfile profile) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        'auth.profile.${profile.id}',
        jsonEncode(profile.toMap()),
      );
    } catch (_) {}
  }

  void clearDeepLinkError() {
    if (_deepLinkErrorCode == null) return;
    _deepLinkErrorCode = null;
    _notify();
  }

  Future<void> refreshProfile() async {
    final user = _user;
    if (user == null) return;
    await _loadProfile(user);
  }

  Future<AuthResult> signUp({
    required String email,
    required String username,
    required String nickname,
    required String password,
  }) async {
    final c = _client;
    if (c == null) return const AuthResult(AuthResultStatus.notConfigured);
    final cleanUsername = username.trim().toLowerCase();
    final cleanNickname = nickname.trim();
    final cleanEmail = email.trim().toLowerCase();
    _deepLinkErrorCode = null;
    try {
      final existing = await c
          .from('profiles')
          .select('id')
          .eq('username', cleanUsername)
          .limit(1)
          .maybeSingle();
      if (existing != null) {
        return const AuthResult(AuthResultStatus.usernameTaken);
      }
      final response = await c.auth.signUp(
        email: cleanEmail,
        password: password,
        emailRedirectTo: AppConfig.authRedirectUrl,
        data: {'username': cleanUsername, 'nickname': cleanNickname},
      );
      if (response.session == null) {
        return const AuthResult(AuthResultStatus.needsEmailConfirmation);
      }
      await _handleUser(response.user);
      return const AuthResult(AuthResultStatus.success);
    } on AuthException catch (e) {
      return _mapAuthException(e);
    } on PostgrestException catch (e) {
      if (e.message.contains('username') ||
          e.message.contains('duplicate') ||
          e.message.contains('profiles_username_key')) {
        return const AuthResult(AuthResultStatus.usernameTaken);
      }
      return AuthResult(AuthResultStatus.unknown, message: e.message);
    } catch (_) {
      return const AuthResult(AuthResultStatus.networkError);
    }
  }

  Future<AuthResult> signIn({
    required String identifier,
    required String password,
  }) async {
    final c = _client;
    if (c == null) return const AuthResult(AuthResultStatus.notConfigured);
    final cleanIdentifier = identifier.trim();
    _deepLinkErrorCode = null;
    try {
      var email = cleanIdentifier;
      if (!email.contains('@')) {
        final resolved = await c.rpc(
          'login_email_for_username',
          params: {'p_username': cleanIdentifier.toLowerCase()},
        );
        if (resolved is String && resolved.isNotEmpty) {
          email = resolved;
        } else {
          return const AuthResult(AuthResultStatus.invalidCredentials);
        }
      }
      final response = await c.auth.signInWithPassword(
        email: email,
        password: password,
      );
      await _handleUser(response.user);
      return const AuthResult(AuthResultStatus.success);
    } on AuthException catch (e) {
      return _mapAuthException(e);
    } on PostgrestException catch (e) {
      return AuthResult(AuthResultStatus.unknown, message: e.message);
    } catch (_) {
      return const AuthResult(AuthResultStatus.networkError);
    }
  }

  Future<AuthResult> resendConfirmation({required String identifier}) async {
    final c = _client;
    if (c == null) return const AuthResult(AuthResultStatus.notConfigured);
    final cleanIdentifier = identifier.trim();
    if (cleanIdentifier.isEmpty) {
      return const AuthResult(AuthResultStatus.invalidCredentials);
    }
    _deepLinkErrorCode = null;
    try {
      var email = cleanIdentifier;
      if (!email.contains('@')) {
        final resolved = await c.rpc(
          'login_email_for_username',
          params: {'p_username': cleanIdentifier.toLowerCase()},
        );
        if (resolved is String && resolved.isNotEmpty) {
          email = resolved;
        } else {
          return const AuthResult(AuthResultStatus.invalidCredentials);
        }
      }
      await c.auth.resend(
        type: OtpType.signup,
        email: email,
        emailRedirectTo: AppConfig.authRedirectUrl,
      );
      return const AuthResult(AuthResultStatus.success);
    } on AuthException catch (e) {
      return _mapAuthException(e);
    } on PostgrestException catch (e) {
      return AuthResult(AuthResultStatus.unknown, message: e.message);
    } catch (_) {
      return const AuthResult(AuthResultStatus.networkError);
    }
  }

  Future<void> signOut() async {
    final c = _client;
    try {
      await c?.auth.signOut();
    } catch (_) {}
    await _handleUser(null);
  }

  AuthResult _mapAuthException(AuthException e) {
    final code = e.code ?? '';
    if (code == 'invalid_credentials' ||
        code == 'invalid_grant' ||
        e.statusCode == '400' && e.message.toLowerCase().contains('invalid')) {
      return const AuthResult(AuthResultStatus.invalidCredentials);
    }
    if (code == 'email_not_confirmed') {
      return const AuthResult(AuthResultStatus.emailNotConfirmed);
    }
    if (code == 'user_already_exists' || code == 'email_exists') {
      return const AuthResult(AuthResultStatus.emailTaken);
    }
    if (code == 'weak_password') {
      return const AuthResult(AuthResultStatus.weakPassword);
    }
    if (code == 'over_email_send_rate_limit' ||
        code == 'over_request_rate_limit') {
      return const AuthResult(AuthResultStatus.rateLimited);
    }
    final msg = e.message.toLowerCase();
    if (msg.contains('invalid_username') ||
        msg.contains('profiles_username_key')) {
      return const AuthResult(AuthResultStatus.usernameTaken);
    }
    if (msg.contains('already registered') ||
        msg.contains('already been registered')) {
      return const AuthResult(AuthResultStatus.emailTaken);
    }
    return AuthResult(AuthResultStatus.unknown, message: e.message);
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _authSub?.cancel();
    super.dispose();
  }
}
