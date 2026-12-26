import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/database.dart';
import 'auth_service.dart';
import 'palette_cache_store.dart';
import 'settings_store.dart';
import 'sync_merge.dart';

class UserSyncService extends ChangeNotifier with WidgetsBindingObserver {
  UserSyncService({
    required this.auth,
    required this.db,
    required this.settings,
    this.paletteCache,
  });

  static const Duration syncInterval = Duration(minutes: 5);
  static const Duration manualSyncCooldown = Duration(seconds: 10);
  static const String _stateKeyPrefix = 'sync.state.v2.';

  final AuthService auth;
  final AppDatabase db;
  final SettingsStore settings;
  final PaletteCacheStore? paletteCache;

  Timer? _timer;
  Timer? _startupSyncTimer;
  Timer? _manualCooldownTimer;
  bool _startupDelayElapsed = false;
  bool _started = false;
  bool _running = false;
  bool _disposed = false;
  String? _syncedUid;
  DateTime? _lastSyncedAt;
  DateTime? _lastManualSyncAt;
  bool _lastSyncFailed = false;
  String? _lastSyncError;

  bool get syncing => _running;
  DateTime? get lastSyncedAt => _lastSyncedAt;
  bool get lastSyncFailed => _lastSyncFailed;
  String? get lastSyncError => _lastSyncError;
  bool get canManualSync {
    if (_running || !auth.isSignedIn) return false;
    final last = _lastManualSyncAt;
    return last == null ||
        DateTime.now().difference(last) >= manualSyncCooldown;
  }

  void start() {
    if (_started) return;
    _started = true;
    WidgetsBinding.instance.addObserver(this);
    auth.addListener(_onAuthChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_disposed) return;
      _startupSyncTimer = Timer(const Duration(seconds: 3), () {
        _startupSyncTimer = null;
        _startupDelayElapsed = true;
        if (!_disposed) _onAuthChanged();
      });
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed ||
        !auth.isSignedIn ||
        !_startupDelayElapsed) {
      return;
    }
    final last = _lastSyncedAt;
    if (last == null ||
        DateTime.now().difference(last) >= const Duration(seconds: 10)) {
      unawaited(syncNow());
    }
  }

  void _onAuthChanged() {
    final uid = auth.userId;
    if (uid != null) {
      _timer ??= Timer.periodic(syncInterval, (_) => unawaited(syncNow()));
      // AuthService notifica también al cargar el perfil; solo un sync
      // inmediato cuando cambia el usuario autenticado.
      if (_syncedUid != uid && _startupDelayElapsed) {
        _syncedUid = uid;
        _lastManualSyncAt = null;
        _manualCooldownTimer?.cancel();
        _manualCooldownTimer = null;
        unawaited(syncNow());
      }
    } else {
      _syncedUid = null;
      _timer?.cancel();
      _timer = null;
      _manualCooldownTimer?.cancel();
      _manualCooldownTimer = null;
      _lastSyncedAt = null;
      _lastManualSyncAt = null;
      _lastSyncFailed = false;
      _lastSyncError = null;
      _notify();
    }
  }

  Future<void> syncNow({bool manual = false}) async {
    if (_running || !auth.isSignedIn) return;
    final client = auth.client;
    final uid = auth.userId;
    if (client == null || uid == null) return;
    _syncedUid = uid;
    if (manual) {
      final last = _lastManualSyncAt;
      if (last != null &&
          DateTime.now().difference(last) < manualSyncCooldown) {
        return;
      }
      _lastManualSyncAt = DateTime.now();
      _manualCooldownTimer?.cancel();
      _manualCooldownTimer = Timer(manualSyncCooldown, _notify);
    }
    _running = true;
    _notify();
    try {
      final state = await _loadState(uid);
      debugPrint('[sync] playlists: start');
      final playlistsSnapshot = await _syncPlaylists(client, uid, state);
      debugPrint('[sync] playlists: ok');
      final recapTableReady = await _syncRecapSessions(client, uid);
      debugPrint('[sync] library: start');
      await _syncLibraryTracks(
        client,
        uid,
        dropLegacyRecapSessions: recapTableReady,
      );
      debugPrint('[sync] library: ok');
      debugPrint('[sync] palettes: start');
      await _syncPalettes(client, uid);
      debugPrint('[sync] palettes: ok');
      debugPrint('[sync] recap: start');
      await _pushRecap(client, uid);
      debugPrint('[sync] recap: ok');
      await _saveState(uid, {'playlists': playlistsSnapshot});
      _lastSyncedAt = DateTime.now();
      _lastSyncFailed = false;
      _lastSyncError = null;
      debugPrint('[sync] finished ok');
    } catch (e, st) {
      debugPrint('[sync] FAILED: $e');
      debugPrintStack(stackTrace: st, maxFrames: 12);
      _lastSyncFailed = true;
      _lastSyncError = e.toString();
    } finally {
      _running = false;
      _notify();
    }
  }

  Future<Map<String, dynamic>> _loadState(String uid) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('$_stateKeyPrefix$uid');
      if (raw == null || raw.isEmpty) return {};
      final decoded = jsonDecode(raw);
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (e) {
      debugPrint('[sync] estado local ilegible: $e');
    }
    return {};
  }

  Future<void> _saveState(String uid, Map<String, dynamic> state) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('$_stateKeyPrefix$uid', jsonEncode(state));
  }

  Future<Map<String, dynamic>> _syncPlaylists(
    SupabaseClient client,
    String uid,
    Map<String, dynamic> state,
  ) async {
    final local = await db.exportPlaylistsForSync();
    final remoteRows = await client
        .from('playlists')
        .select('name, description, is_favorites, tracks, created_at')
        .eq('user_id', uid);
    final remote = <SyncPlaylist>[
      for (final raw in remoteRows)
        SyncPlaylist.fromJson(Map<String, dynamic>.from(raw)),
    ];
    final base = decodePlaylistSnapshot(state['playlists']);
    final merged = mergePlaylists(local: local, remote: remote, base: base);
    debugPrint(
      '[sync] playlists: local=${local.length} remote=${remote.length} '
      'merged=${merged.playlists.length} delete=${merged.deleteLocalIds.length}',
    );

    await db.applySyncedPlaylists(
      syncedPlaylists: merged.playlists,
      deleteLocalIds: merged.deleteLocalIds,
    );
    final payload = [for (final p in merged.playlists) p.toPushJson()];
    await client.rpc('sync_user_playlists', params: {'p_playlists': payload});
    return encodePlaylistSnapshot(merged.snapshot);
  }

  Future<void> _syncLibraryTracks(
    SupabaseClient client,
    String uid, {
    required bool dropLegacyRecapSessions,
  }) async {
    final row = await client
        .from('profiles')
        .select('preferences')
        .eq('id', uid)
        .maybeSingle();
    final rawRemote = row?['preferences'];
    final remote = rawRemote is Map
        ? Map<String, dynamic>.from(rawRemote)
        : <String, dynamic>{};

    final localTracks = await db.exportLibraryTracksForSync();
    final remoteTracks = decodeSyncTracks(remote['library_tracks']);
    final mergedTracks = mergeLibraryTracks(
      local: localTracks,
      remote: remoteTracks,
    );
    debugPrint(
      '[sync] library: local=${localTracks.length} '
      'remote=${remoteTracks.length} merged=${mergedTracks.length}',
    );
    await db.applySyncedLibraryTracks(mergedTracks);

    final payload = <String, dynamic>{
      'library_tracks': encodeSyncTracks(mergedTracks),
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    };
    if (!dropLegacyRecapSessions && remote.containsKey('recap_sessions')) {
      payload['recap_sessions'] = remote['recap_sessions'];
    }
    await client
        .from('profiles')
        .update({'preferences': payload})
        .eq('id', uid);
  }

  /// Sincroniza los chunks de escucha contra la tabla dedicada
  /// `public.listen_sessions`. Devuelve true si la tabla está disponible.
  Future<bool> _syncRecapSessions(SupabaseClient client, String uid) async {
    const pageSize = 500;
    const upsertBatch = 200;
    final remoteRows = <Map<String, dynamic>>[];
    try {
      var from = 0;
      while (true) {
        final page = await client
            .from('listen_sessions')
            .select(
              'id, track_id, title, artist, duration_seconds, album, '
              'thumbnail_url, playlist_key, playlist_name, '
              'seconds, listened_at',
            )
            .eq('user_id', uid)
            .order('id', ascending: true)
            .range(from, from + pageSize - 1);
        for (final raw in page) {
          remoteRows.add(Map<String, dynamic>.from(raw as Map));
        }
        if (page.length < pageSize) break;
        from += page.length;
      }
    } on PostgrestException catch (e) {
      final missingTable =
          e.code == '42P01' ||
          e.code == 'PGRST205' ||
          e.message.toLowerCase().contains('could not find the table');
      if (!missingTable) rethrow;
      debugPrint(
        '[sync] recap-sessions: falta la migración '
        '20261223000000_recap_listen_sessions.sql; se omite por ahora',
      );
      return false;
    }

    final remoteSessions = decodeListenSessions(remoteRows);
    final localSessions = await db.exportListenSessionsForSync();
    final mergedSessions = mergeListenSessions(
      local: localSessions,
      remote: remoteSessions,
    );
    final remoteIds = {for (final s in remoteSessions) s.id};
    final toPush = [
      for (final s in localSessions)
        if (!remoteIds.contains(s.id)) s,
    ];
    debugPrint(
      '[sync] recap-sessions: local=${localSessions.length} '
      'remote=${remoteSessions.length} merged=${mergedSessions.length} '
      'push=${toPush.length}',
    );

    for (var i = 0; i < toPush.length; i += upsertBatch) {
      final end = i + upsertBatch < toPush.length
          ? i + upsertBatch
          : toPush.length;
      final rows = [
        for (final session in toPush.sublist(i, end))
          {'user_id': uid, ...session.toSnapshotJson()},
      ];
      await client
          .from('listen_sessions')
          .upsert(rows, onConflict: 'user_id,id');
    }
    await db.applySyncedListenSessions(mergedSessions);
    return true;
  }

  Future<void> _syncPalettes(SupabaseClient client, String uid) async {
    const pageSize = 500;
    final remoteRows = <Map<String, dynamic>>[];
    try {
      var from = 0;
      while (true) {
        final page = await client
            .from('palette_cache')
            .select('artwork_key, c1, c2, c3, used_at')
            .eq('user_id', uid)
            .order('artwork_key', ascending: true)
            .range(from, from + pageSize - 1);
        for (final raw in page) {
          remoteRows.add(Map<String, dynamic>.from(raw as Map));
        }
        if (page.length < pageSize) break;
        from += page.length;
      }
    } on PostgrestException catch (e) {
      final missingTable =
          e.code == '42P01' ||
          e.code == 'PGRST205' ||
          e.message.toLowerCase().contains('could not find the table');
      if (!missingTable) rethrow;
      debugPrint(
        '[sync] palettes: falta la migración '
        '20261224000000_palette_cache.sql; se omite por ahora',
      );
      return;
    }

    await paletteCache?.flush();
    final local = await db.exportPalettesForSync();
    final remote = decodeSyncPalettes(remoteRows);
    final merged = mergePalettes(
      local: local,
      remote: remote,
      limit: PaletteCacheStore.maxEntries,
    );
    debugPrint(
      '[sync] palettes: local=${local.length} remote=${remote.length} '
      'merged=${merged.length}',
    );

    await db.applySyncedPalettes(merged);
    paletteCache?.importSynced(merged);

    final payload = [for (final palette in merged) palette.toSnapshotJson()];
    try {
      await client.rpc('sync_user_palettes', params: {'p_palettes': payload});
    } on PostgrestException catch (e) {
      final missingFunction =
          e.code == 'PGRST202' ||
          e.code == '42883' ||
          e.message.toLowerCase().contains('could not find the function');
      if (!missingFunction) rethrow;
      debugPrint('[sync] palettes: falta sync_user_palettes; se omite el push');
    }
  }

  Future<void> _pushRecap(SupabaseClient client, String uid) async {
    final now = DateTime.now();
    final periods = <String, DateTime?>{
      'all': null,
      'month': now.subtract(const Duration(days: 30)),
      'week': now.subtract(const Duration(days: 7)),
    };
    final rows = <Map<String, dynamic>>[];
    for (final entry in periods.entries) {
      final since = entry.value;
      final total = await db.totalListenSeconds(since: since);
      final topTracks = await db.topListenedTracks(since: since, limit: 10);
      final topArtists = await db.topListenedArtists(since: since, limit: 10);
      final topPlaylists = await db.topListenedPlaylists(
        since: since,
        limit: 10,
      );
      rows.add({
        'user_id': uid,
        'period': entry.key,
        'total_seconds': total,
        'top_tracks': [
          for (final (t, seconds) in topTracks)
            {
              'track_id': t.id,
              'title': t.title,
              'artist': t.artist,
              'album': t.album,
              'thumbnail_url': t.thumbnailUrl,
              'duration_seconds': t.duration?.inSeconds,
              'seconds': seconds,
            },
        ],
        'top_artists': [
          for (final (name, seconds) in topArtists)
            {'name': name, 'seconds': seconds},
        ],
        'top_playlists': [
          for (final p in topPlaylists)
            {'playlist_id': p.playlistId, 'name': p.name, 'seconds': p.seconds},
        ],
        'updated_at': now.toUtc().toIso8601String(),
      });
    }
    await client.from('user_recaps').upsert(rows, onConflict: 'user_id,period');
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _startupSyncTimer?.cancel();
    _manualCooldownTimer?.cancel();
    if (_started) {
      WidgetsBinding.instance.removeObserver(this);
      auth.removeListener(_onAuthChanged);
    }
    super.dispose();
  }
}
