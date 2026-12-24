import 'dart:convert';

/// Clave de sincronización de la playlist Favoritos (única por usuario).
const String favoritesSyncKey = 'favorites';

/// Claves de preferencias que se sincronizan entre dispositivos. Los valores
/// son los defaults de la app; `null` significa "sin preferencia guardada".
const Map<String, dynamic> syncedPreferenceDefaults = {
  'locale': null,
  'shuffle_enabled': null,
  'repeat_mode': null,
  'radio_enabled': null,
  'crossfade_seconds': 0.0,
  'skip_silence': true,
  'lyrics_sweep': false,
  'player_animation': true,
  'volume': null,
  'cache_max_size_mb': null,
  'sidebar_grid_mode': null,
  'flat_playlist_header': null,
  'queue_open': null,
};

String? _optionalText(String? value) =>
    value == null || value.isEmpty ? null : value;

int _utcSeconds(DateTime dateTime) =>
    dateTime.toUtc().millisecondsSinceEpoch ~/ 1000;

/// Identidad estable entre dispositivos. Favoritos es especial; el resto se
/// identifica por el segundo UTC de creación (el RPC preserva `created_at`).
String playlistSyncKey({
  required bool isFavorites,
  required DateTime createdAt,
}) {
  if (isFavorites) return favoritesSyncKey;
  return 'created:${_utcSeconds(createdAt)}';
}

bool syncValueEquals(dynamic a, dynamic b) {
  if (a is num && b is num) return a == b;
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!syncValueEquals(a[i], b[i])) return false;
    }
    return true;
  }
  if (a is Map && b is Map) {
    if (a.length != b.length) return false;
    for (final key in a.keys) {
      if (!b.containsKey(key) || !syncValueEquals(a[key], b[key])) {
        return false;
      }
    }
    return true;
  }
  return a == b;
}

class SyncTrack {
  SyncTrack({
    required this.id,
    required this.title,
    String? artist,
    this.durationSeconds,
    String? album,
    String? thumbnailUrl,
  }) : artist = artist ?? '',
       album = _optionalText(album),
       thumbnailUrl = _optionalText(thumbnailUrl);

  factory SyncTrack.fromJson(Map<String, dynamic> json) {
    final rawDuration = json['duration_seconds'] ?? json['duration'];
    return SyncTrack(
      id: (json['track_id'] ?? json['id'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      artist: json['artist']?.toString(),
      durationSeconds: rawDuration is num
          ? rawDuration.toInt()
          : int.tryParse(rawDuration?.toString() ?? ''),
      album: json['album']?.toString(),
      thumbnailUrl: json['thumbnail_url']?.toString(),
    );
  }

  final String id;
  final String title;
  final String artist;
  final int? durationSeconds;
  final String? album;
  final String? thumbnailUrl;

  Map<String, dynamic> toSnapshotJson() => {
    'track_id': id,
    'title': title,
    'artist': artist,
    'album': album,
    'thumbnail_url': thumbnailUrl,
    'duration_seconds': durationSeconds,
  };

  Map<String, dynamic> toPushJson(int position) => {
    ...toSnapshotJson(),
    'position': position,
  };
}

class SyncPlaylist {
  SyncPlaylist({
    this.localId,
    required this.name,
    String? description,
    String? coverUrl,
    required this.createdAt,
    required this.isFavorites,
    required List<SyncTrack> tracks,
  }) : description = _optionalText(description),
       coverUrl = _optionalText(coverUrl),
       tracks = List.unmodifiable(tracks);

  factory SyncPlaylist.fromJson(Map<String, dynamic> json) {
    final rawTracks = json['tracks'];
    final tracks = <SyncTrack>[];
    if (rawTracks is List) {
      final parsed = <(int, int, SyncTrack)>[];
      for (var i = 0; i < rawTracks.length; i++) {
        final raw = rawTracks[i];
        if (raw is! Map) continue;
        final map = Map<String, dynamic>.from(raw);
        final track = SyncTrack.fromJson(map);
        if (track.id.isEmpty) continue;
        final rawPos = map['position'];
        final pos = rawPos is num
            ? rawPos.toInt()
            : int.tryParse(rawPos?.toString() ?? '') ?? i;
        parsed.add((pos, i, track));
      }
      parsed.sort((a, b) {
        final byPos = a.$1.compareTo(b.$1);
        return byPos != 0 ? byPos : a.$2.compareTo(b.$2);
      });
      tracks.addAll(parsed.map((e) => e.$3));
    }
    final createdRaw = json['created_at']?.toString();
    final createdAt =
        DateTime.tryParse(createdRaw ?? '')?.toUtc() ??
        DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
    final rawId = json['local_id'];
    return SyncPlaylist(
      localId: rawId is num
          ? rawId.toInt()
          : int.tryParse(rawId?.toString() ?? ''),
      name: (json['name'] ?? '').toString(),
      description: json['description']?.toString(),
      coverUrl: json['cover_url']?.toString(),
      createdAt: createdAt,
      isFavorites:
          json['is_favorites'] == true ||
          json['is_favorites']?.toString() == 'true',
      tracks: tracks,
    );
  }

  final int? localId;
  final String name;
  final String? description;
  final String? coverUrl;
  final DateTime createdAt;
  final bool isFavorites;
  final List<SyncTrack> tracks;

  String get syncKey =>
      playlistSyncKey(isFavorites: isFavorites, createdAt: createdAt);

  SyncPlaylist copyWith({int? localId}) => SyncPlaylist(
    localId: localId ?? this.localId,
    name: name,
    description: description,
    coverUrl: coverUrl,
    createdAt: createdAt,
    isFavorites: isFavorites,
    tracks: tracks,
  );

  Map<String, dynamic> toSnapshotJson() => {
    'name': name,
    'description': description,
    'cover_url': coverUrl,
    'is_favorites': isFavorites,
    'created_at': createdAt.toUtc().toIso8601String(),
    'tracks': [for (final track in tracks) track.toSnapshotJson()],
  };

  Map<String, dynamic> toPushJson() => {
    'name': name,
    'description': description,
    'cover_url': coverUrl,
    'is_favorites': isFavorites,
    'created_at': createdAt.toUtc().toIso8601String(),
    'tracks': [
      for (var i = 0; i < tracks.length; i++) tracks[i].toPushJson(i + 1),
    ],
  };
}

class PlaylistMergeResult {
  const PlaylistMergeResult({
    required this.playlists,
    required this.deleteLocalIds,
    required this.snapshot,
  });

  /// Playlists que deben existir tras el merge. Las importadas de remoto
  /// llevan `localId == null`; las existentes conservan su id local.
  final List<SyncPlaylist> playlists;

  /// Playlists locales que deben borrarse (el borrado local se propagó).
  final Set<int> deleteLocalIds;

  /// Base para el próximo merge, indexada por [SyncPlaylist.syncKey].
  final Map<String, SyncPlaylist> snapshot;
}

Map<String, List<SyncPlaylist>> _groupByKey(List<SyncPlaylist> playlists) {
  final grouped = <String, List<SyncPlaylist>>{};
  for (final playlist in playlists) {
    grouped.putIfAbsent(playlist.syncKey, () => []).add(playlist);
  }
  return grouped;
}

List<String> _uniqueTrackIds(List<SyncTrack> tracks) {
  final seen = <String>{};
  return [
    for (final track in tracks)
      if (seen.add(track.id)) track.id,
  ];
}

bool _trackContentEquals(SyncTrack a, SyncTrack b) =>
    a.id == b.id &&
    a.title == b.title &&
    a.artist == b.artist &&
    a.durationSeconds == b.durationSeconds &&
    a.album == b.album &&
    a.thumbnailUrl == b.thumbnailUrl;

bool _trackListEquals(List<SyncTrack> a, List<SyncTrack> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (!_trackContentEquals(a[i], b[i])) return false;
  }
  return true;
}

bool _playlistContentEquals(SyncPlaylist a, SyncPlaylist b) =>
    a.name == b.name &&
    a.description == b.description &&
    a.coverUrl == b.coverUrl &&
    a.isFavorites == b.isFavorites &&
    _utcSeconds(a.createdAt) == _utcSeconds(b.createdAt) &&
    _trackListEquals(a.tracks, b.tracks);

T _pickField<T>(
  T local,
  T remote,
  T? base, {
  required bool Function(T) isBlank,
}) {
  if (base != null) {
    final localChanged = !syncValueEquals(local, base);
    final remoteChanged = !syncValueEquals(remote, base);
    if (localChanged) return local;
    if (remoteChanged) return remote;
    return local;
  }
  if (isBlank(local) && !isBlank(remote)) return remote;
  return local;
}

SyncTrack _mergeTrack(SyncTrack local, SyncTrack remote) {
  return SyncTrack(
    id: local.id,
    title: local.title.isNotEmpty ? local.title : remote.title,
    artist: local.artist.isNotEmpty ? local.artist : remote.artist,
    durationSeconds: local.durationSeconds ?? remote.durationSeconds,
    album: local.album ?? remote.album,
    thumbnailUrl: local.thumbnailUrl ?? remote.thumbnailUrl,
  );
}

SyncPlaylist _mergeMatched(
  SyncPlaylist local,
  SyncPlaylist remote,
  SyncPlaylist? base,
) {
  final baseTracks = base?.tracks ?? const <SyncTrack>[];
  final localIds = _uniqueTrackIds(local.tracks);
  final remoteIds = _uniqueTrackIds(remote.tracks);

  final Set<String> included;
  if (base != null) {
    final baseIds = baseTracks.map((t) => t.id).toSet();
    final removedLocally = baseIds.difference(localIds.toSet());
    final removedRemotely = baseIds.difference(remoteIds.toSet());
    included = {...localIds, ...remoteIds}
      ..removeAll(removedLocally)
      ..removeAll(removedRemotely);
  } else {
    included = {...localIds, ...remoteIds};
  }

  final List<String> orderedIds;
  final baseIds = baseTracks.map((t) => t.id).toList();
  if (base != null &&
      syncValueEquals(localIds, baseIds) &&
      !syncValueEquals(remoteIds, baseIds)) {
    final order = remoteIds.where(included.contains).toList();
    for (final id in localIds) {
      if (included.contains(id) && !order.contains(id)) order.add(id);
    }
    orderedIds = order;
  } else {
    final order = localIds.where(included.contains).toList();
    for (final id in remoteIds) {
      if (included.contains(id) && !order.contains(id)) order.add(id);
    }
    orderedIds = order;
  }

  final localById = {for (final track in local.tracks) track.id: track};
  final remoteById = {for (final track in remote.tracks) track.id: track};
  final tracks = <SyncTrack>[];
  for (final id in orderedIds) {
    final localTrack = localById[id];
    final remoteTrack = remoteById[id];
    if (localTrack != null && remoteTrack != null) {
      tracks.add(_mergeTrack(localTrack, remoteTrack));
    } else if (localTrack != null) {
      tracks.add(localTrack);
    } else if (remoteTrack != null) {
      tracks.add(remoteTrack);
    }
  }

  final isFavorites = local.isFavorites || remote.isFavorites;
  return SyncPlaylist(
    localId: local.localId,
    name: _pickField(
      local.name,
      remote.name,
      base?.name,
      isBlank: (value) => value.isEmpty,
    ),
    description: _pickField(
      local.description,
      remote.description,
      base?.description,
      isBlank: (value) => value == null,
    ),
    coverUrl: _pickField(
      local.coverUrl,
      remote.coverUrl,
      base?.coverUrl,
      isBlank: (value) => value == null,
    ),
    createdAt: isFavorites ? remote.createdAt : local.createdAt,
    isFavorites: isFavorites,
    tracks: tracks,
  );
}

/// Merge a tres bandas de playlists locales y remotas.
///
/// Sin base (primer sync), une ambas y gana lo local en conflictos. Con base,
/// los borrados locales/remotos se propagan: si un lado borró una playlist y
/// el otro no la modificó, desaparece; si el otro la modificó, se restaura.
PlaylistMergeResult mergePlaylists({
  required List<SyncPlaylist> local,
  required List<SyncPlaylist> remote,
  Map<String, SyncPlaylist> base = const {},
}) {
  final localByKey = _groupByKey(local);
  final remoteByKey = _groupByKey(remote);

  final orderedKeys = <String>[];
  for (final playlist in local) {
    if (!orderedKeys.contains(playlist.syncKey)) {
      orderedKeys.add(playlist.syncKey);
    }
  }
  for (final playlist in remote) {
    if (!orderedKeys.contains(playlist.syncKey)) {
      orderedKeys.add(playlist.syncKey);
    }
  }
  for (final key in base.keys) {
    if (!orderedKeys.contains(key)) orderedKeys.add(key);
  }

  final merged = <SyncPlaylist>[];
  final deleteLocalIds = <int>{};
  final snapshot = <String, SyncPlaylist>{};

  for (final key in orderedKeys) {
    final locals = localByKey[key] ?? const <SyncPlaylist>[];
    final remotes = remoteByKey[key] ?? const <SyncPlaylist>[];
    final basePlaylist = base[key];
    final count = locals.length > remotes.length
        ? locals.length
        : remotes.length;

    for (var i = 0; i < count; i++) {
      final localPlaylist = i < locals.length ? locals[i] : null;
      final remotePlaylist = i < remotes.length ? remotes[i] : null;

      if (localPlaylist != null && remotePlaylist != null) {
        final result = _mergeMatched(
          localPlaylist,
          remotePlaylist,
          basePlaylist,
        );
        merged.add(result);
        snapshot[result.syncKey] = result;
        continue;
      }

      if (localPlaylist != null) {
        if (basePlaylist != null &&
            _playlistContentEquals(localPlaylist, basePlaylist)) {
          final id = localPlaylist.localId;
          if (id != null) deleteLocalIds.add(id);
        } else {
          merged.add(localPlaylist);
          snapshot[localPlaylist.syncKey] = localPlaylist;
        }
        continue;
      }

      if (remotePlaylist == null) continue;
      if (basePlaylist == null ||
          !_playlistContentEquals(remotePlaylist, basePlaylist)) {
        final result = remotePlaylist.copyWith(localId: null);
        merged.add(result);
        snapshot[result.syncKey] = result;
      }
    }
  }

  return PlaylistMergeResult(
    playlists: merged,
    deleteLocalIds: deleteLocalIds,
    snapshot: snapshot,
  );
}

/// Merge a tres bandas de preferencias. Solo considera claves conocidas.
Map<String, dynamic> mergePreferences({
  required Map<String, dynamic> local,
  required Map<String, dynamic> remote,
  Map<String, dynamic>? base,
}) {
  final merged = <String, dynamic>{};
  for (final entry in syncedPreferenceDefaults.entries) {
    final key = entry.key;
    final defaultValue = entry.value;
    final localValue = local.containsKey(key) ? local[key] : defaultValue;
    final remoteValue = remote.containsKey(key) ? remote[key] : defaultValue;
    final hasBase = base != null && base.containsKey(key);
    if (hasBase) {
      final baseValue = base[key];
      final localChanged = !syncValueEquals(localValue, baseValue);
      final remoteChanged = !syncValueEquals(remoteValue, baseValue);
      if (localChanged) {
        merged[key] = localValue;
      } else if (remoteChanged) {
        merged[key] = remoteValue;
      } else {
        merged[key] = localValue;
      }
      continue;
    }
    final localIsDefault = syncValueEquals(localValue, defaultValue);
    final remoteIsDefault = syncValueEquals(remoteValue, defaultValue);
    if (localIsDefault && !remoteIsDefault) {
      merged[key] = remoteValue;
    } else if (!localIsDefault) {
      merged[key] = localValue;
    } else {
      merged[key] = localValue;
    }
  }
  return merged;
}

/// Une las pistas de la biblioteca local y remota. La biblioteca no borra
/// canciones automáticamente: las pistas se conservan por id y se completan
/// los metadatos que falten en cualquiera de los dos lados.
List<SyncTrack> mergeLibraryTracks({
  required List<SyncTrack> local,
  required List<SyncTrack> remote,
}) {
  final localById = {for (final track in local) track.id: track};
  final remoteById = {for (final track in remote) track.id: track};
  final merged = <SyncTrack>[];
  for (final track in local) {
    final other = remoteById[track.id];
    merged.add(other == null ? track : _mergeTrack(track, other));
  }
  for (final track in remote) {
    if (!localById.containsKey(track.id)) merged.add(track);
  }
  merged.sort((a, b) {
    final byTitle = a.title.toLowerCase().compareTo(b.title.toLowerCase());
    return byTitle != 0 ? byTitle : a.id.compareTo(b.id);
  });
  return merged;
}

/// Decodifica la lista de pistas guardada dentro de `profiles.preferences`.
List<SyncTrack> decodeSyncTracks(dynamic raw) {
  if (raw is! List) return const [];
  final tracks = <SyncTrack>[];
  final seen = <String>{};
  for (final item in raw) {
    if (item is! Map) continue;
    final track = SyncTrack.fromJson(Map<String, dynamic>.from(item));
    if (track.id.isEmpty || !seen.add(track.id)) continue;
    tracks.add(track);
  }
  return tracks;
}

List<Map<String, dynamic>> encodeSyncTracks(List<SyncTrack> tracks) => [
  for (final track in tracks) track.toSnapshotJson(),
];

String? encodePaletteSyncKey(String localKey) {
  if (localKey.startsWith('\x02')) return null;
  if (localKey.startsWith('\x01accent:')) {
    return 'accent:${localKey.substring('\x01accent:'.length)}';
  }
  if (localKey.startsWith('\x00trio:')) {
    return 'trio:${localKey.substring('\x00trio:'.length)}';
  }
  if (localKey.contains('\x00')) return null;
  return 'raw:$localKey';
}

String decodePaletteSyncKey(String syncKey) {
  if (syncKey.startsWith('accent:')) {
    return '\x01accent:${syncKey.substring('accent:'.length)}';
  }
  if (syncKey.startsWith('trio:')) {
    return '\x00trio:${syncKey.substring('trio:'.length)}';
  }
  if (syncKey.startsWith('raw:')) return syncKey.substring('raw:'.length);
  return syncKey;
}

class SyncPalette {
  SyncPalette({
    required this.key,
    required int c1,
    int? c2,
    int? c3,
    required DateTime usedAt,
  }) : c1 = c1 & 0xFFFFFFFF,
       c2 = (c2 == null || c3 == null) ? null : c2 & 0xFFFFFFFF,
       c3 = (c2 == null || c3 == null) ? null : c3 & 0xFFFFFFFF,
       usedAt = usedAt.toUtc();

  factory SyncPalette.fromJson(Map<String, dynamic> json) {
    int? parseColor(dynamic raw) {
      if (raw is num) return raw.toInt();
      return int.tryParse(raw?.toString() ?? '');
    }

    final rawKey = (json['artwork_key'] ?? json['key'] ?? '').toString();
    return SyncPalette(
      key: decodePaletteSyncKey(rawKey),
      c1: parseColor(json['c1']) ?? 0,
      c2: parseColor(json['c2']),
      c3: parseColor(json['c3']),
      usedAt:
          DateTime.tryParse(json['used_at']?.toString() ?? '')?.toUtc() ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
    );
  }

  final String key;
  final int c1;
  final int? c2;
  final int? c3;
  final DateTime usedAt;

  bool get isMetadata => key.startsWith('\x02');

  List<int> get colors => [c1, ?c2, ?c3];

  Map<String, dynamic> toSnapshotJson() => {
    'artwork_key': encodePaletteSyncKey(key) ?? '',
    'c1': c1,
    'c2': c2,
    'c3': c3,
    'used_at': usedAt.toUtc().toIso8601String(),
  };
}

List<SyncPalette> mergePalettes({
  required List<SyncPalette> local,
  required List<SyncPalette> remote,
  int? limit,
}) {
  final byKey = <String, SyncPalette>{};
  for (final palette in local) {
    if (palette.key.isEmpty || palette.isMetadata) continue;
    byKey[palette.key] = palette;
  }
  for (final palette in remote) {
    if (palette.key.isEmpty || palette.isMetadata) continue;
    final existing = byKey[palette.key];
    if (existing == null || palette.usedAt.isAfter(existing.usedAt)) {
      byKey[palette.key] = palette;
    }
  }
  final merged = byKey.values.toList()
    ..sort((a, b) {
      final byUsed = b.usedAt.compareTo(a.usedAt);
      return byUsed != 0 ? byUsed : a.key.compareTo(b.key);
    });
  if (limit != null && limit >= 0 && merged.length > limit) {
    return merged.sublist(0, limit);
  }
  return merged;
}

List<SyncPalette> decodeSyncPalettes(dynamic raw) {
  if (raw is! List) return const [];
  final result = <SyncPalette>[];
  final seen = <String>{};
  for (final item in raw) {
    if (item is! Map) continue;
    final palette = SyncPalette.fromJson(Map<String, dynamic>.from(item));
    if (palette.key.isEmpty || palette.isMetadata || !seen.add(palette.key)) {
      continue;
    }
    result.add(palette);
  }
  return result;
}

/// Serializa el snapshot de preferencias (solo claves sincronizadas).
Map<String, dynamic> preferenceSnapshot(Map<String, dynamic> merged) => {
  for (final key in syncedPreferenceDefaults.keys)
    key: merged.containsKey(key) ? merged[key] : syncedPreferenceDefaults[key],
};

/// Lee un snapshot de playlists guardado en SharedPreferences/json.
Map<String, SyncPlaylist> decodePlaylistSnapshot(dynamic raw) {
  final result = <String, SyncPlaylist>{};
  dynamic decoded = raw;
  if (raw is String) {
    try {
      decoded = jsonDecode(raw);
    } catch (_) {
      return result;
    }
  }
  if (decoded is! Map) return result;
  for (final value in decoded.values) {
    if (value is! Map) continue;
    final playlist = SyncPlaylist.fromJson(Map<String, dynamic>.from(value));
    if (playlist.name.isEmpty) continue;
    result[playlist.syncKey] = playlist;
  }
  return result;
}

Map<String, dynamic> encodePlaylistSnapshot(
  Map<String, SyncPlaylist> snapshot,
) => {
  for (final entry in snapshot.entries) entry.key: entry.value.toSnapshotJson(),
};

/// Chunk de escucha del recap con identidad global para fusionar entre
/// dispositivos sin duplicar tiempo escuchado.
class SyncListenSession {
  SyncListenSession({
    required this.id,
    required this.trackId,
    required this.title,
    String? artist,
    this.durationSeconds,
    String? album,
    String? thumbnailUrl,
    String? playlistKey,
    String? playlistName,
    String? playlistCoverUrl,
    required this.seconds,
    required this.listenedAt,
  }) : artist = artist ?? '',
       album = _optionalText(album),
       thumbnailUrl = _optionalText(thumbnailUrl),
       playlistKey = _optionalText(playlistKey),
       playlistName = _optionalText(playlistName),
       playlistCoverUrl = _optionalText(playlistCoverUrl);

  factory SyncListenSession.fromJson(Map<String, dynamic> json) {
    final rawSeconds = json['seconds'];
    final seconds = rawSeconds is num
        ? rawSeconds.toInt()
        : int.tryParse(rawSeconds?.toString() ?? '') ?? 0;
    final rawDuration = json['duration_seconds'];
    final listenedRaw = json['listened_at']?.toString();
    return SyncListenSession(
      id: (json['id'] ?? json['sync_id'] ?? '').toString(),
      trackId: (json['track_id'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      artist: json['artist']?.toString(),
      durationSeconds: rawDuration is num
          ? rawDuration.toInt()
          : int.tryParse(rawDuration?.toString() ?? ''),
      album: json['album']?.toString(),
      thumbnailUrl: json['thumbnail_url']?.toString(),
      playlistKey: json['playlist_key']?.toString(),
      playlistName: json['playlist_name']?.toString(),
      playlistCoverUrl: json['playlist_cover_url']?.toString(),
      seconds: seconds,
      listenedAt:
          DateTime.tryParse(listenedRaw ?? '')?.toUtc() ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
    );
  }

  final String id;
  final String trackId;
  final String title;
  final String artist;
  final int? durationSeconds;
  final String? album;
  final String? thumbnailUrl;
  final String? playlistKey;
  final String? playlistName;
  final String? playlistCoverUrl;
  final int seconds;
  final DateTime listenedAt;

  SyncListenSession copyWith({
    String? playlistKey,
    String? playlistName,
    String? playlistCoverUrl,
  }) => SyncListenSession(
    id: id,
    trackId: trackId,
    title: title,
    artist: artist,
    durationSeconds: durationSeconds,
    album: album,
    thumbnailUrl: thumbnailUrl,
    playlistKey: playlistKey ?? this.playlistKey,
    playlistName: playlistName ?? this.playlistName,
    playlistCoverUrl: playlistCoverUrl ?? this.playlistCoverUrl,
    seconds: seconds,
    listenedAt: listenedAt,
  );

  Map<String, dynamic> toSnapshotJson() => {
    'id': id,
    'track_id': trackId,
    'title': title,
    'artist': artist,
    'duration_seconds': durationSeconds,
    'album': album,
    'thumbnail_url': thumbnailUrl,
    'playlist_key': playlistKey,
    'playlist_name': playlistName,
    'playlist_cover_url': playlistCoverUrl,
    'seconds': seconds,
    'listened_at': listenedAt.toUtc().toIso8601String(),
  };
}

SyncListenSession _mergeListenSession(
  SyncListenSession local,
  SyncListenSession remote,
) {
  return SyncListenSession(
    id: local.id,
    trackId: local.trackId.isEmpty ? remote.trackId : local.trackId,
    title: local.title.isEmpty ? remote.title : local.title,
    artist: local.artist.isEmpty ? remote.artist : local.artist,
    durationSeconds: local.durationSeconds ?? remote.durationSeconds,
    album: local.album ?? remote.album,
    thumbnailUrl: local.thumbnailUrl ?? remote.thumbnailUrl,
    playlistKey: local.playlistKey ?? remote.playlistKey,
    playlistName: local.playlistName ?? remote.playlistName,
    playlistCoverUrl: local.playlistCoverUrl ?? remote.playlistCoverUrl,
    seconds: local.seconds,
    listenedAt: local.listenedAt,
  );
}

/// Unión de chunks de escucha por identidad global; no resta tiempo. Si un
/// chunk existe a ambos lados conserva el local y completa metadatos.
List<SyncListenSession> mergeListenSessions({
  required List<SyncListenSession> local,
  required List<SyncListenSession> remote,
}) {
  final byId = <String, SyncListenSession>{};
  for (final session in local) {
    if (session.id.isEmpty || session.trackId.isEmpty) continue;
    byId[session.id] = session;
  }
  for (final session in remote) {
    if (session.id.isEmpty || session.trackId.isEmpty) continue;
    final existing = byId[session.id];
    if (existing == null) {
      byId[session.id] = session;
    } else {
      byId[session.id] = _mergeListenSession(existing, session);
    }
  }
  final merged = byId.values.toList()
    ..sort((a, b) {
      final byTime = a.listenedAt.compareTo(b.listenedAt);
      return byTime != 0 ? byTime : a.id.compareTo(b.id);
    });
  return merged;
}

List<SyncListenSession> decodeListenSessions(dynamic raw) {
  dynamic decoded = raw;
  if (raw is String) {
    try {
      decoded = jsonDecode(raw);
    } catch (_) {
      return const [];
    }
  }
  if (decoded is! List) return const [];
  final result = <SyncListenSession>[];
  final seen = <String>{};
  for (final item in decoded) {
    if (item is! Map) continue;
    final session = SyncListenSession.fromJson(Map<String, dynamic>.from(item));
    if (session.id.isEmpty ||
        session.trackId.isEmpty ||
        session.seconds <= 0 ||
        !seen.add(session.id)) {
      continue;
    }
    result.add(session);
  }
  return result;
}

List<Map<String, dynamic>> encodeListenSessions(
  List<SyncListenSession> sessions,
) => [for (final session in sessions) session.toSnapshotJson()];
