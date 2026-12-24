import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../core/binaries.dart';
import '../core/track.dart';
import 'ytmusic_service.dart';

class YtDlpException implements Exception {
  final String message;
  YtDlpException(this.message);

  @override
  String toString() => message;
}

// Retries on file sharing violations (e.g. Windows Defender scanning).
Future<T> _retryOnSharingViolation<T>(
  Future<T> Function() fn, {
  int maxRetries = 3,
  Duration delay = const Duration(seconds: 2),
}) async {
  for (var attempt = 0; attempt <= maxRetries; attempt++) {
    try {
      return await fn();
    } catch (e) {
      if (attempt < maxRetries && _isSharingViolation(e)) {
        debugPrint(
          '[yt-dlp] File locked (attempt ${attempt + 1}/$maxRetries), '
          'retrying in ${delay.inSeconds}s...',
        );
        await Future<void>.delayed(delay);
        continue;
      }
      rethrow;
    }
  }
  throw StateError('unreachable');
}

bool _isSharingViolation(Object error) {
  final msg = error.toString().toLowerCase();
  return msg.contains('sharing violation') ||
      msg.contains('being used by another process') ||
      msg.contains('process_win.cc');
}

// Log SIEMPRE visible (debug y release): cada etapa de la búsqueda,
// descarga y streaming de yt-dlp con millis desde el arranque del proceso
// (facilita correlacionar con `adb logcat -d | grep yt-dlp`). Independiente
// de kPaletteLog (ese flag apaga los SCPR de paleta/UI, no estos).
final DateTime _ytdlpBoot = DateTime.now();
void _ytLog(String msg) {
  final ms = DateTime.now().difference(_ytdlpBoot).inMilliseconds;
  debugPrint('[yt-dlp +${ms}ms] $msg');
}

// In-progress streaming download. The .part file grows while downloading.
class StreamingDownload {
  final Future<String> playablePath;
  final Future<String> finalPath;
  final void Function() cancel;

  StreamingDownload({
    required this.playablePath,
    required this.finalPath,
    required this.cancel,
  });
}

/// Encadena dos caminos de descarga: [primary] (InnerTube + HTTP) con
/// [fallbackFactory] (yt-dlp) para cuando el primario no llega a entregar la
/// pista (URL caducada, 403 a mitad de la transferencia, red). El respaldo se
/// arranca UNA sola vez y lo comparten `playablePath` y `finalPath`: si no,
/// un fallo del camino rápido dejaría la pista sin descargar en lugar de
/// reintentarla por el lento.
@visibleForTesting
StreamingDownload streamingWithFallback(
  StreamingDownload primary,
  Future<StreamingDownload> Function() fallbackFactory,
) {
  Future<StreamingDownload>? started;
  Future<StreamingDownload> fallbackOnce() {
    final current = started;
    if (current != null) return current;
    // Future.sync: un throw síncrono del factory queda como futuro fallido.
    final f = Future<StreamingDownload>.sync(fallbackFactory);
    started = f;
    return f;
  }

  Future<String> relay(
    Future<String> target,
    Future<String> Function(StreamingDownload) pick,
  ) async {
    try {
      return await target;
    } catch (_) {
      return await pick(await fallbackOnce());
    }
  }

  return StreamingDownload(
    playablePath: relay(primary.playablePath, (d) => d.playablePath),
    finalPath: relay(primary.finalPath, (d) => d.finalPath),
    cancel: () {
      primary.cancel();
      final s = started;
      if (s != null) {
        unawaited(s.then<void>((d) => d.cancel(), onError: (_) {}));
      }
    },
  );
}

@visibleForTesting
String? pickHlsAudioPlaylist(String master) {
  String? first;
  final uriRe = RegExp(r'URI="([^"]+)"');
  for (final raw in master.split('\n')) {
    final line = raw.trim();
    if (!line.startsWith('#EXT-X-MEDIA:') || !line.contains('TYPE=AUDIO')) {
      continue;
    }
    final uri = uriRe.firstMatch(line)?.group(1);
    if (uri == null || uri.isEmpty) continue;
    if (line.contains('GROUP-ID="234"')) return uri;
    first ??= uri;
  }
  return first;
}

@visibleForTesting
List<({String url, double duration})> parseHlsMediaPlaylist(
  String text,
  Uri base,
) {
  final segments = <({String url, double duration})>[];
  var pending = 0.0;
  for (final raw in text.split('\n')) {
    final line = raw.trim();
    if (line.startsWith('#EXTINF:')) {
      final value = line.substring(8).split(',').first.trim();
      pending = double.tryParse(value) ?? 0;
    } else if (line.isNotEmpty && !line.startsWith('#')) {
      segments.add((url: base.resolve(line).toString(), duration: pending));
      pending = 0;
    }
  }
  return segments;
}

@visibleForTesting
List<int> stripHlsId3(List<int> data) {
  var start = 0;
  while (data.length - start >= 10 &&
      data[start] == 0x49 &&
      data[start + 1] == 0x44 &&
      data[start + 2] == 0x33) {
    final size =
        ((data[start + 6] & 0x7f) << 21) |
        ((data[start + 7] & 0x7f) << 14) |
        ((data[start + 8] & 0x7f) << 7) |
        (data[start + 9] & 0x7f);
    final footer = (data[start + 5] & 0x10) != 0 ? 10 : 0;
    start += 10 + size + footer;
  }
  if (start <= 0) return data;
  if (start >= data.length) return const [];
  return data.sublist(start);
}

/// Orchestrates yt-dlp for search and download (streaming or full).
class YtDlpService {
  static const int _searchCacheMax = 20;

  static const Duration _searchCacheTtl = Duration(minutes: 5);

  // Canal JNI (MainActivity) que ejecuta yt-dlp embebido en el proceso vía
  // libpython (libscrup_python.so, jniLibs -> SELinux apk_data_file). Se usa
  // en Android en lugar de Process.run/start.
  static const MethodChannel _androidChannel =
      MethodChannel('com.scrup.music.toolchain');

  static bool get _isAndroid => !kIsWeb && Platform.isAndroid;

  /// Caché LRU en memoria de búsquedas recientes (clave = `query|limit`).
  final Map<String, _SearchCacheEntry> _searchCache = {};

  // Dedup concurrent searches by key.
  final Map<String, Future<List<Track>>> _searchInflight = {};

  /// Argumentos comunes para descargar el mejor audio de una pista.
  ///
  /// [--progress] NO es opcional: `--print` implica `--quiet` en yt-dlp, y en
  /// modo silencioso yt-dlp usa un multiline printer vacío (`noprogress`),
  /// así que sin este flag la barra de progreso no se imprime en absoluto.
  /// En desktop eso dejaba al loader de las filas sin porcentaje (giraba
  /// indeterminado y saltaba a "descargado"); Android no usa estos argumentos
  /// (descarga por HTTP y reporta `received/total`) y por eso sí lo mostraba.
  @visibleForTesting
  List<String> downloadArgs(String videoId, String outputDir) {
    final args = <String>[
      '--no-playlist',
      '--no-warnings',
      '--newline',
      '--progress',
      '--no-mtime',
      '-f',
      'bestaudio/best',
      '-o',
      p.join(outputDir, '%(id)s.%(ext)s'),
      '--print',
      'after_move:filepath',
      'https://www.youtube.com/watch?v=$videoId',
    ];
    if (_isAndroid) {
      args.add('--no-js-runtimes');
      args.add('--no-check-certificates');
      final cookies = Binaries.cookiesPath;
      if (cookies != null) {
        args.add('--cookies');
        args.add(cookies);
      }
    }
    return args;
  }

  // En Android el "binario" yt-dlp es el python3 de la toolchain y el script
  // yt-dlp viaja como primer argumento (zipapp). En el resto de plataformas
  // se ejecuta el ejecutable directamente.
  List<String> _launcher(String ytdlpExe) {
    final script = Binaries.ytDlpScript;
    if (script != null) return [ytdlpExe, script];
    return [ytdlpExe];
  }

  // Environment with sidecar binary dirs added to PATH.
  Map<String, String> _envWithSidecars() {
    final env = {
      ...Platform.environment,
      // Android: LD_LIBRARY_PATH/PYTHONHOME para el python3 embebido.
      ...Binaries.androidToolchainEnv(),
    };
    final dirs = Binaries.pathDirs;
    if (dirs.isEmpty) return env;
    final sep = Platform.isWindows ? ';' : ':';
    final path = env['PATH'] ?? '';
    env['PATH'] = '${dirs.join(sep)}$sep$path';
    return env;
  }

  // Runs yt-dlp on Android via JNI (embedded libpython).
  // Output goes to a log file; Kotlin reads it back with the exit code.
  Future<ProcessResult> _runJni(
    List<String> args, {
    Duration timeout = const Duration(seconds: 60),
    bool throwOnFail = true,
  }) async {
    final ready = await Binaries.ensureAndroidToolchain();
    if (!ready) {
      throw YtDlpException(
        'yt-dlp toolchain not available. Check that the Android build '
        'includes the correct ABI assets.',
      );
    }
    debugPrint('[yt-dlp] jni ${args.join(' ')}');
    final logPath = await _jniLogPath();
    final t0 = DateTime.now();
    try {
      final res = await _androidChannel
          .invokeMethod<Map<dynamic, dynamic>>(
            'ytDlpRun',
            {'args': args, 'logPath': logPath},
          )
          .timeout(timeout);
      final exitCode = (res?['exitCode'] as num?)?.toInt() ?? 1;
      final output = (res?['output'] as String?) ?? '';
      final elapsedMs = DateTime.now().difference(t0).inMilliseconds;
      if (exitCode != 0 && throwOnFail) {
        final err = output.trim();
        _ytLog('jni exit=$exitCode after ${elapsedMs}ms '
            '${err.substring(0, err.length.clamp(0, 500))}');
        throw YtDlpException(err.isNotEmpty ? err : 'yt-dlp error');
      }
      if (exitCode != 0) {
        _ytLog('jni exit=$exitCode (tolerado) after ${elapsedMs}ms');
      }
      _ytLog('jni ok exit=0 after ${elapsedMs}ms '
          '(out ${output.length} chars)');
      return ProcessResult(0, exitCode, output, '');
    } on TimeoutException {
      _ytLog('jni TIMEOUT after ${timeout.inSeconds}s, cancelando');
      await _jniCancel();
      throw YtDlpException('yt-dlp timed out.');
    } catch (e) {
      _ytLog('jni exception: $e');
      rethrow;
    }
  }

  Future<String> _jniLogPath() async {
    final dir = await getApplicationSupportDirectory();
    return p.join(dir.path, 'scrup_ytdlp_run.log');
  }

  Future<void> _jniCancel() async {
    try {
      await _androidChannel.invokeMethod<void>('ytDlpCancel');
    } catch (_) {}
  }

  Future<File?> _findPartial(String dir, String videoId) async {
    final d = Directory(dir);
    if (!await d.exists()) return null;
    final files = await d.list().where((e) => e is File).cast<File>().toList();
    for (final f in files) {
      final name = p.basename(f.path);
      if (name.startsWith('$videoId.') && name.endsWith('.part')) return f;
    }
    return null;
  }

  Future<String?> _findFinal(String dir, String videoId) async {
    final d = Directory(dir);
    if (!await d.exists()) return null;
    final files = await d.list().where((e) => e is File).cast<File>().toList();
    for (final f in files) {
      final name = p.basename(f.path);
      if (name.startsWith('$videoId.') && !name.endsWith('.part')) {
        return f.path;
      }
    }
    return null;
  }

  // Runs yt-dlp, returns stdout or throws YtDlpException.
  Future<ProcessResult> _run(
    List<String> args, {
    Duration timeout = const Duration(seconds: 60),
    bool throwOnFail = true,
  }) async {
    if (_isAndroid) {
      return _runJni(
        args,
        timeout: timeout,
        throwOnFail: throwOnFail,
      );
    }
    final ytdlp = await Binaries.resolveYtDlp();
    if (ytdlp == null) {
      throw YtDlpException(
        'yt-dlp no encontrado. Ejecuta "bash tool/fetch_binaries.sh" '
        'o define SCRUP_YTDLP_PATH.',
      );
    }

    final launcher = _launcher(ytdlp);
    final executable = launcher.first;
    final script = launcher.length > 1 ? launcher[1] : null;
    final processArgs = script != null ? [script, ...args] : [...launcher.sublist(1), ...args];
    debugPrint('[yt-dlp] $executable ${processArgs.join(' ')}');
    final t0 = DateTime.now();
    final result = await _retryOnSharingViolation(
      () => Process.run(
        executable,
        processArgs,
        stdoutEncoding: utf8,
        stderrEncoding: utf8,
        environment: _envWithSidecars(),
      ).timeout(timeout),
    );
    final elapsedMs = DateTime.now().difference(t0).inMilliseconds;

    if (result.exitCode != 0) {
      final err = (result.stderr as String).trim();
      final out = (result.stdout as String).trim();
      _ytLog('run FAILED exit=${result.exitCode} after ${elapsedMs}ms: '
          '${(err.isNotEmpty ? err : out).substring(0, ((err.isNotEmpty ? err : out).length).clamp(0, 500))}');
      throw YtDlpException(
        err.isNotEmpty ? err : (out.isNotEmpty ? out : 'Error de yt-dlp'),
      );
    }
    _ytLog('run ok exit=0 after ${elapsedMs}ms '
        '(out ${(result.stdout as String).length} chars)');
    return result;
  }

  // Searches YouTube. Results are cached in-memory (LRU + TTL).
  Future<List<Track>> search(String query, {int limit = 10}) async {
    if (query.trim().isEmpty) return const [];

    final key = '$query|$limit';
    final cached = _searchCache[key];
    if (cached != null &&
        DateTime.now().difference(cached.at) < _searchCacheTtl) {
      return cached.tracks;
    }

    final inflight = _searchInflight[key];
    if (inflight != null) return inflight;

    final future = _doSearch(query, limit);
    _searchInflight[key] = future;
    try {
      final tracks = await future;
      if (tracks.isNotEmpty) {
        if (_searchCache.length >= _searchCacheMax) {
          String? oldestKey;
          DateTime? oldestAt;
          for (final e in _searchCache.entries) {
            if (oldestAt == null || e.value.at.isBefore(oldestAt)) {
              oldestAt = e.value.at;
              oldestKey = e.key;
            }
          }
          if (oldestKey != null) _searchCache.remove(oldestKey);
        }
        _searchCache[key] = _SearchCacheEntry(tracks, DateTime.now());
      }
      return tracks;
    } finally {
      _searchInflight.remove(key);
    }
  }

  Future<List<Track>> _doSearch(String query, int limit) async {
    final args = <String>[
      'ytsearch$limit:$query',
      '--flat-playlist',
      '--no-warnings',
      '--skip-download',
      '-J',
    ];
    if (_isAndroid) {
      args.add('--no-js-runtimes');
      args.add('--no-check-certificates');
      final cookies = Binaries.cookiesPath;
      if (cookies != null) {
        args.add('--cookies');
        args.add(cookies);
      }
    }
    final result = await _run(args);

    final Map<String, dynamic> json;
    try {
      // On Android stdout and stderr are merged into one log file.
      // Strip any lines that don't look like JSON before parsing.
      final raw = result.stdout as String;
      final jsonStart = raw.indexOf('{');
      final cleaned = jsonStart >= 0 ? raw.substring(jsonStart) : raw;
      json = jsonDecode(cleaned) as Map<String, dynamic>;
    } catch (e) {
      debugPrint('[yt-dlp] search parse failed: ${result.stdout}');
      throw YtDlpException('No se pudo interpretar la respuesta de yt-dlp.');
    }

    final entries = json['entries'] as List<dynamic>? ?? [];
    final tracks = <Track>[];
    for (final entry in entries) {
      if (entry is! Map<String, dynamic>) continue;
      if (entry['id'] == null) continue;
      tracks.add(Track.fromYtDlp(entry));
    }
    return tracks;
  }

  // Starts streaming download. Resolves once the .part is playable.
  // Kills process after 10min timeout to prevent slot deadlock.
  Future<StreamingDownload> startStreaming(
    String videoId, {
    required String outputDir,
    String? title,
    void Function(double? percent)? onProgress,
  }) async {
    if (_isAndroid) {
      return _startStreamingAndroid(
        videoId,
        outputDir: outputDir,
        title: title,
        onProgress: onProgress,
      );
    }
    final candidate = await _resolveInnertubeAudio(
      videoId,
    ).timeout(const Duration(seconds: 4), onTimeout: () => null);
    if (candidate != null) {
      _ytLog(
        'stream(desktop) id=$videoId InnerTube ${candidate.client} '
        '${candidate.url != null ? 'audio-only' : 'HLS'} ok',
      );
      return _streamFromInnertube(
        candidate,
        videoId,
        outputDir: outputDir,
        title: title,
        onProgress: onProgress,
      );
    }
    _ytLog('stream(desktop) id=$videoId sin InnerTube → yt-dlp');
    return _streamYtDlp(
      videoId,
      outputDir: outputDir,
      title: title,
      onProgress: onProgress,
    );
  }

  /// Camino yt-dlp de desktop (respaldo): proceso nativo, audio-only
  /// (`bestaudio/best`) y `.part` creciente desde el que se reproduce.
  Future<StreamingDownload> _streamYtDlp(
    String videoId, {
    required String outputDir,
    String? title,
    void Function(double? percent)? onProgress,
  }) async {
    final ytdlp = await Binaries.resolveYtDlp();
    if (ytdlp == null) {
      throw YtDlpException(
        'yt-dlp no encontrado. Ejecuta "bash tool/fetch_binaries.sh" '
        'o define SCRUP_YTDLP_PATH.',
      );
    }

    debugPrint('[yt-dlp] stream $videoId');
    final started = DateTime.now();
    _ytLog('stream start id=$videoId title=${title ?? '-'}');
    final launcher = _launcher(ytdlp);
    final executable = launcher.first;
    final script = launcher.length > 1 ? launcher[1] : null;
    final processArgs = script != null ? [script, ...downloadArgs(videoId, outputDir)] : [...launcher.sublist(1), ...downloadArgs(videoId, outputDir)];
    final process = await _retryOnSharingViolation(
      () => Process.start(
        executable,
        processArgs,
        environment: _envWithSidecars(),
      ),
    );
    _ytLog('stream pid=${process.pid} started');

    final progressRe = RegExp(r'\[download\]\s+(\d+(?:\.\d+)?)%');
    final destinationRe = RegExp(r'\[download\]\s+Destination:\s+(.+)$');
    final partialCompleter = Completer<String>();
    final doneCompleter = Completer<String>();
    var stderr = '';
    var printedPath = '';
    var destinationPath = '';
    var processExited = false;
    var lastLoggedPct = -1.0;

    // El progreso (y el `[download] Destination:`) puede salir por stdout o
    // por stderr según los flags: con `--quiet` implícito yt-dlp manda los
    // mensajes de pantalla a stderr y la barra a stdout, así que se parsean
    // los DOS streams. Antes solo se miraba stdout: en desktop el porcentaje
    // nunca llegaba a la UI.
    void parseLine(String line) {
      final m = progressRe.firstMatch(line);
      if (m != null) {
        final pct = double.parse(m.group(1)!) / 100;
        onProgress?.call(pct);
        // Log cada ~10% (sin spam: el texto completo lo imprime yt-dlp).
        if (pct - lastLoggedPct >= 0.099) {
          lastLoggedPct = pct;
          _ytLog('stream id=$videoId ${(pct * 100).round()}%');
        }
      }
      final dm = destinationRe.firstMatch(line);
      if (dm != null) {
        destinationPath = dm.group(1)!.trim();
      }
    }

    process.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((line) {
          parseLine(line);
          // Única línea que `--print` escribe en stdout: la ruta final.
          final trimmed = line.trim();
          if (trimmed.isNotEmpty && !trimmed.contains('[download]')) {
            printedPath = trimmed;
          }
        });
    // stderr: el progreso se parsea, pero NO se acumula en el texto de error
    // (si no, un fallo mostraría al usuario cientos de líneas de barra).
    process.stderr
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((line) {
          if (progressRe.hasMatch(line)) {
            parseLine(line);
            return;
          }
          stderr = stderr.isEmpty ? line : '$stderr\n$line';
        });

    // Polls .part file until playable.
    Future<void> pollPartial() async {
      const minBytes = 1024 * 1024;
      const timeout = Duration(seconds: 20);
      final deadline = started.add(timeout);
      var known = destinationPath;
      while (DateTime.now().isBefore(deadline)) {
        if (processExited) return;
        if (known.isEmpty) known = destinationPath;
        if (known.isNotEmpty) {
          final f = File(known);
          if (await f.exists()) {
            final size = await f.length();
            final elapsedMs = DateTime.now().difference(started).inMilliseconds;
            if (size >= minBytes || (elapsedMs >= 6000 && size >= 64 * 1024)) {
              if (!partialCompleter.isCompleted) {
                _ytLog(
                  'stream id=$videoId PARTIAL reproducible '
                  '+${elapsedMs}ms (${size}B) -> $known',
                );
                partialCompleter.complete(known);
              }
              return;
            }
          } else {
            final finalPath = await _findFinal(outputDir, videoId);
            if (finalPath != null) {
              if (!partialCompleter.isCompleted) {
                _ytLog(
                  'stream id=$videoId PARTIAL via final file '
                  '($finalPath)',
                );
                partialCompleter.complete(finalPath);
              }
              return;
            }
          }
        }
        await Future<void>.delayed(const Duration(milliseconds: 250));
      }
      String? partialPath = known.isNotEmpty && await File(known).exists()
          ? known
          : null;
      if (partialPath == null) {
        final partial = await _findPartial(outputDir, videoId);
        partialPath = partial?.path;
      }
      if (partialPath != null) {
        if (!partialCompleter.isCompleted) {
          partialCompleter.complete(partialPath);
        }
      } else if (!partialCompleter.isCompleted) {
        partialCompleter.completeError(
          YtDlpException(
            'La descarga de "${title ?? videoId}" no generó datos '
            'reproducibles.',
          ),
        );
      }
    }

    unawaited(pollPartial());

    // Wait for process with timeout to avoid deadlock.
    unawaited(() async {
      int code;
      try {
        code = await process.exitCode.timeout(const Duration(minutes: 10));
      } on TimeoutException {
        process.kill();
        _ytLog('stream id=$videoId TIMEOUT 10min, proceso matado');
        final err = 'La descarga de "${title ?? videoId}" tardó demasiado.';
        onProgress?.call(null);
        if (!doneCompleter.isCompleted) {
          doneCompleter.completeError(YtDlpException(err));
        }
        if (!partialCompleter.isCompleted) {
          partialCompleter.completeError(YtDlpException(err));
        }
        return;
      }
      processExited = true;
      if (code == 0) {
        String? finalPath;
        if (printedPath.isNotEmpty && File(printedPath).existsSync()) {
          finalPath = printedPath;
        } else {
          finalPath = await _findFinal(outputDir, videoId);
        }
        _ytLog(
          'stream id=$videoId exit=0 +${DateTime.now().difference(started).inMilliseconds}ms '
          'final=${finalPath ?? 'NULL'}',
        );
        if (finalPath == null) {
          final err =
              'La descarga de "${title ?? videoId}" no produjo '
              'un archivo.';
          if (!doneCompleter.isCompleted) {
            doneCompleter.completeError(YtDlpException(err));
          }
          if (!partialCompleter.isCompleted) {
            partialCompleter.completeError(YtDlpException(err));
          }
        } else {
          if (!doneCompleter.isCompleted) {
            doneCompleter.complete(finalPath);
          }
          if (!partialCompleter.isCompleted) {
            partialCompleter.complete(finalPath);
          }
        }
      } else {
        final err = stderr.trim().isNotEmpty
            ? stderr.trim()
            : 'No se pudo descargar "${title ?? videoId}".';
        _ytLog('stream id=$videoId FAILED exit=$code: '
            '${err.substring(0, err.length.clamp(0, 400))}');
        onProgress?.call(null);
        if (!doneCompleter.isCompleted) {
          doneCompleter.completeError(YtDlpException(err));
        }
        if (!partialCompleter.isCompleted) {
          partialCompleter.completeError(YtDlpException(err));
        }
      }
    }());

    return StreamingDownload(
      playablePath: partialCompleter.future,
      finalPath: doneCompleter.future,
      cancel: process.kill,
    );
  }

  Future<StreamingDownload> _startStreamingAndroid(
    String videoId, {
    required String outputDir,
    String? title,
    void Function(double? percent)? onProgress,
  }) async {
    _ytLog('stream(android) start id=$videoId title=${title ?? '-'}');

    final innertubeF = _resolveInnertubeAudio(videoId);

    InnerTubeAudioStream? candidate;
    try {
      candidate = await innertubeF.timeout(
        const Duration(seconds: 4),
        onTimeout: () => null,
      );
      if (candidate != null) {
        _ytLog(
          'stream(android) id=$videoId InnerTube ${candidate.client} '
          '${candidate.url != null ? 'audio-only' : 'HLS'} ok',
        );
      }
    } catch (_) {}
    if (candidate != null) {
      return _streamFromInnertube(
        candidate,
        videoId,
        outputDir: outputDir,
        title: title,
        onProgress: onProgress,
      );
    }

    final streamUrl = await _androidGetUrl(
      videoId,
    ).timeout(_presolveJoinWait, onTimeout: () => _doAndroidGetUrl(videoId));
    if (streamUrl == null) {
      _ytLog('stream(android) id=$videoId sin URL');
      throw YtDlpException(
        'No se pudo obtener la URL de audio de "${title ?? videoId}".',
      );
    }

    return _streamHttp(
      streamUrl,
      videoId,
      outputDir: outputDir,
      title: title,
      fromInnertube: false,
      onProgress: onProgress,
    );
  }

  static const Duration _presolveJoinWait = Duration(seconds: 4);

  Future<StreamingDownload> _streamFromInnertube(
    InnerTubeAudioStream candidate,
    String videoId, {
    required String outputDir,
    String? title,
    void Function(double? percent)? onProgress,
  }) async {
    Future<StreamingDownload> ytdlpFallback() => _streamYtDlp(
      videoId,
      outputDir: outputDir,
      title: title,
      onProgress: onProgress,
    );

    Future<StreamingDownload> hlsThenYtdlp() async {
      final manifest = candidate.hlsManifestUrl;
      if (manifest == null || manifest.isEmpty) return ytdlpFallback();
      try {
        final hls = await _streamHls(
          manifest,
          videoId,
          outputDir: outputDir,
          title: title,
          userAgent: candidate.hlsUserAgent ?? candidate.userAgent,
          onProgress: onProgress,
        );
        return streamingWithFallback(hls, ytdlpFallback);
      } catch (e) {
        _ytLog('stream id=$videoId HLS no arrancó: $e → yt-dlp');
        return ytdlpFallback();
      }
    }

    final url = candidate.url;
    if (url == null || url.isEmpty) {
      _ytLog('stream id=$videoId usando HLS (${candidate.client})');
      return hlsThenYtdlp();
    }

    final http = await _streamHttp(
      url,
      videoId,
      outputDir: outputDir,
      extension: candidate.extension,
      title: title,
      fromInnertube: true,
      onProgress: onProgress,
    );
    return streamingWithFallback(http, hlsThenYtdlp);
  }

  Future<InnerTubeAudioStream?> _resolveInnertubeAudio(
    String videoId, {
    bool useCache = true,
  }) async {
    if (useCache) {
      await _loadUrlCache();
      final cached = _cachedResolved(videoId);
      if (cached != null) {
        if (await _urlAcceptsRange(cached.$1)) {
          _ytLog('stream(innertube) id=$videoId URL desde caché');
          return InnerTubeAudioStream(
            client: 'cache',
            url: cached.$1,
            extension: cached.$2,
          );
        }
        _resolvedUrls.remove(videoId);
      }
    }

    final yt = YtMusicService();
    String? hlsManifest;
    String? hlsUserAgent;

    Future<InnerTubeAudioStream?> tryCandidate(
      Future<InnerTubeAudioStream?> future,
      String label,
    ) async {
      try {
        final c = await future;
        if (c == null) return null;
        if (c.hlsManifestUrl != null && c.hlsManifestUrl!.isNotEmpty) {
          hlsManifest ??= c.hlsManifestUrl;
          hlsUserAgent ??= c.hlsUserAgent ?? c.userAgent;
        }
        final url = c.url;
        if (url == null || url.isEmpty) return null;
        if (await _urlAcceptsRange(url)) {
          _cacheResolvedUrl(videoId, url, extension: c.extension);
          _ytLog('stream(innertube) id=$videoId $label ok (${c.extension})');
          return InnerTubeAudioStream(
            client: c.client,
            url: url,
            extension: c.extension,
            hlsManifestUrl: c.hlsManifestUrl ?? hlsManifest,
            hlsUserAgent: c.hlsUserAgent ?? hlsUserAgent,
            userAgent: c.userAgent,
          );
        }
        _ytLog('stream(innertube) id=$videoId $label URL rechazada');
      } catch (e) {
        _ytLog('stream(innertube) id=$videoId $label FAILED: $e');
      }
      return null;
    }

    Future<InnerTubeAudioStream?> urlCandidate(
      Future<String?> future,
      String client,
      String extension,
    ) async {
      final url = await future;
      if (url == null || url.isEmpty) return null;
      return InnerTubeAudioStream(
        client: client,
        url: url,
        extension: extension,
      );
    }

    final ios = await tryCandidate(
      yt.resolveIosProducerAudio(videoId),
      'ios-producer',
    );
    if (ios != null) return ios;

    final vision = await tryCandidate(
      yt.resolveVisionOsAudio(videoId),
      'visionos',
    );
    if (vision != null) return vision;

    final android = await tryCandidate(
      urlCandidate(yt.getAndroidMuxedStreamUrl(videoId), 'ANDROID', 'mp4'),
      'android',
    );
    if (android != null) return android;

    final muxed = await tryCandidate(
      urlCandidate(yt.getMuxedStreamUrl(videoId), 'WEB_REMIX', 'mp4'),
      'web-remix',
    );
    if (muxed != null) return muxed;

    if (hlsManifest != null) {
      _ytLog('stream(innertube) id=$videoId solo HLS');
      return InnerTubeAudioStream(
        client: 'HLS',
        hlsManifestUrl: hlsManifest,
        hlsUserAgent: hlsUserAgent,
      );
    }
    return null;
  }

  // Range GET (bytes=0-0) probe: 200/206 means the URL is alive. Costs one
  // tiny request and saves the player from a 403 on throttled/expired URLs.
  static Future<bool> _urlAcceptsRange(String url) async {
    HttpClient? client;
    try {
      client = HttpClient();
      client.connectionTimeout = const Duration(seconds: 6);
      final req = await client.getUrl(Uri.parse(url));
      req.headers.set(HttpHeaders.rangeHeader, 'bytes=0-0');
      final res = await req.close();
      final ok = res.statusCode == 200 || res.statusCode == 206;
      await res.drain<void>();
      return ok;
    } catch (_) {
      return false;
    } finally {
      client?.close(force: true);
    }
  }

  // Downloads an audio URL via HTTP with progressive streaming. The partial
  // file is playable as soon as ~1MB arrives; if the download FAILS before
  // playback started it retries once with a URL from the OTHER resolver
  // (validated before use), since either URL can be throttled or expired.
  Future<StreamingDownload> _streamHttp(
    String url,
    String videoId, {
    required String outputDir,
    required bool fromInnertube,
    String extension = 'webm',
    String? title,
    void Function(double? percent)? onProgress,
  }) async {
    final doneCompleter = Completer<String>();
    final partialCompleter = Completer<String>();
    var cancelled = false;
    final started = DateTime.now();
    final outputPath = p.join(outputDir, '$videoId.$extension');
    final partialPath = '$outputPath.part';

    // Single body for one download attempt. Returns true on success.
    Future<bool> attempt(String dlUrl) async {
      _ytLog('http start id=$videoId (${dlUrl.length} chars url)');
      final req = await HttpClient().getUrl(Uri.parse(dlUrl));
      req.headers.set(HttpHeaders.rangeHeader, 'bytes=0-');
      final res = await req.close();
      if (res.statusCode != 200 && res.statusCode != 206) {
        throw YtDlpException('HTTP ${res.statusCode} streaming audio');
      }
      final totalLen = res.contentLength;
      _ytLog('http id=$videoId status=${res.statusCode} len=$totalLen');
      var received = 0;
      final sink = File(partialPath).openWrite();
      try {
        await for (final chunk in res) {
          if (cancelled) {
            _ytLog('http id=$videoId CANCELADO (${received}B)');
            return true; // handled by cancel(); do NOT retry
          }
          sink.add(chunk);
          received += chunk.length;
          // Complete partial after 1MB or 6s — enough for playback to start.
          final elapsedMs = DateTime.now().difference(started).inMilliseconds;
          if (!partialCompleter.isCompleted &&
              (received >= 1024 * 1024 ||
               (elapsedMs >= 6000 && received >= 64 * 1024))) {
            _ytLog('http id=$videoId PARTIAL +${elapsedMs}ms (${received}B)');
            partialCompleter.complete(partialPath);
          }
          if (totalLen > 0) {
            onProgress?.call(received / totalLen);
          }
        }
      } finally {
        await sink.close();
      }
      File(partialPath).renameSync(outputPath);
      if (!doneCompleter.isCompleted) doneCompleter.complete(outputPath);
      if (!partialCompleter.isCompleted) partialCompleter.complete(outputPath);
      _ytLog('http id=$videoId done ${received}B -> $outputPath');
      return true;
    }

    unawaited(() async {
      try {
        try {
          await attempt(url);
          return;
        } catch (e) {
          if (cancelled || partialCompleter.isCompleted) rethrow;
          _ytLog('http id=$videoId attempt 1 failed: $e');
        }
        if (fromInnertube) {
          throw YtDlpException('streaming InnerTube falló; usando respaldo');
        }
        _ytLog('http id=$videoId retry con URL alternativa');
        _resolvedUrls.remove(videoId);
        final candidate = await _resolveInnertubeAudio(
          videoId,
          useCache: false,
        );
        var alt = candidate?.url;
        if (alt == null || alt == url) {
          alt = await _androidGetUrl(videoId);
        }
        if (alt == null || alt == url) {
          throw YtDlpException('streaming audio sin URL de reintento');
        }
        await attempt(alt);
      } catch (e) {
        _ytLog('http id=$videoId ERROR: $e');
        final msg = e is YtDlpException ? e.message : '$e';
        try {
          if (File(partialPath).existsSync()) File(partialPath).deleteSync();
        } catch (_) {}
        if (!doneCompleter.isCompleted) doneCompleter.completeError(YtDlpException(msg));
        if (!partialCompleter.isCompleted) partialCompleter.completeError(YtDlpException(msg));
      }
    }());

    return StreamingDownload(
      playablePath: partialCompleter.future,
      finalPath: doneCompleter.future,
      cancel: () {
        cancelled = true;
        try {
          File(partialPath).deleteSync();
        } catch (_) {}
      },
    );
  }

  static Future<String> _httpGetText(String url, {String? userAgent}) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 6);
    try {
      final req = await client.getUrl(Uri.parse(url));
      if (userAgent != null && userAgent.isNotEmpty) {
        req.headers.set(HttpHeaders.userAgentHeader, userAgent);
      }
      final res = await req.close();
      if (res.statusCode != 200) {
        await res.drain<void>();
        throw YtDlpException('HTTP ${res.statusCode} HLS');
      }
      return await utf8.decoder.bind(res).join();
    } finally {
      client.close(force: true);
    }
  }

  static Future<List<int>> _httpGetBytes(
    String url, {
    String? userAgent,
  }) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 6);
    try {
      final req = await client.getUrl(Uri.parse(url));
      if (userAgent != null && userAgent.isNotEmpty) {
        req.headers.set(HttpHeaders.userAgentHeader, userAgent);
      }
      final res = await req.close();
      if (res.statusCode != 200) {
        await res.drain<void>();
        throw YtDlpException('HTTP ${res.statusCode} HLS');
      }
      final bytes = <int>[];
      await for (final chunk in res) {
        bytes.addAll(chunk);
      }
      return bytes;
    } finally {
      client.close(force: true);
    }
  }

  Future<StreamingDownload> _streamHls(
    String manifestUrl,
    String videoId, {
    required String outputDir,
    String? title,
    String? userAgent,
    void Function(double? percent)? onProgress,
  }) async {
    _ytLog('hls start id=$videoId');
    final master = await _httpGetText(manifestUrl, userAgent: userAgent);
    String mediaText;
    String mediaUrl;
    if (master.contains('#EXTINF:') && !master.contains('#EXT-X-STREAM-INF')) {
      mediaText = master;
      mediaUrl = manifestUrl;
    } else {
      final audioUri = pickHlsAudioPlaylist(master);
      if (audioUri == null || audioUri.isEmpty) {
        throw YtDlpException('HLS sin playlist de audio');
      }
      mediaUrl = Uri.parse(manifestUrl).resolve(audioUri).toString();
      mediaText = await _httpGetText(mediaUrl, userAgent: userAgent);
    }
    if (mediaText.contains('#EXT-X-MAP:') ||
        mediaText.contains('#EXT-X-BYTERANGE:')) {
      throw YtDlpException('HLS con mapa/byterange no soportado');
    }
    final segments = parseHlsMediaPlaylist(mediaText, Uri.parse(mediaUrl));
    if (segments.isEmpty) throw YtDlpException('HLS sin segmentos');
    final totalDuration = segments.fold<double>(
      0,
      (sum, segment) => sum + segment.duration,
    );
    final outputPath = p.join(outputDir, '$videoId.aac');
    final partialPath = '$outputPath.part';
    final doneCompleter = Completer<String>();
    final partialCompleter = Completer<String>();
    var cancelled = false;
    final started = DateTime.now();

    unawaited(() async {
      IOSink? sink;
      try {
        final out = File(partialPath).openWrite();
        sink = out;
        final inFlight =
            <int, Future<({List<int>? bytes, Object? error})>>{};
        var nextStart = 0;
        var nextWrite = 0;
        var bytesWritten = 0;
        var durationWritten = 0.0;
        const workers = 4;

        Future<({List<int>? bytes, Object? error})> fetch(int index) async {
          try {
            final bytes = await _httpGetBytes(
              segments[index].url,
              userAgent: userAgent,
            );
            return (bytes: bytes, error: null);
          } catch (e) {
            return (bytes: null, error: e);
          }
        }

        while (nextWrite < segments.length) {
          while (nextStart < segments.length && inFlight.length < workers) {
            final index = nextStart++;
            inFlight[index] = fetch(index);
          }
          final result = await inFlight.remove(nextWrite)!;
          if (cancelled) {
            await out.close();
            sink = null;
            return;
          }
          if (result.error != null || result.bytes == null) {
            throw YtDlpException(
              'HLS segmento ${nextWrite + 1}: ${result.error}',
            );
          }
          final payload = stripHlsId3(result.bytes!);
          if (payload.isEmpty) {
            throw YtDlpException('HLS segmento ${nextWrite + 1} vacío');
          }
          out.add(payload);
          await out.flush();
          bytesWritten += payload.length;
          durationWritten += segments[nextWrite].duration;
          nextWrite++;
          final frac = totalDuration > 0
              ? durationWritten / totalDuration
              : nextWrite / segments.length;
          onProgress?.call(frac.clamp(0.0, 1.0));
          if (!partialCompleter.isCompleted && bytesWritten >= 32 * 1024) {
            final elapsedMs = DateTime.now().difference(started).inMilliseconds;
            _ytLog(
              'hls id=$videoId PARTIAL +${elapsedMs}ms (${bytesWritten}B)',
            );
            partialCompleter.complete(partialPath);
          }
        }
        await out.close();
        sink = null;
        File(partialPath).renameSync(outputPath);
        if (!doneCompleter.isCompleted) doneCompleter.complete(outputPath);
        if (!partialCompleter.isCompleted) {
          partialCompleter.complete(outputPath);
        }
        _ytLog('hls id=$videoId done ${bytesWritten}B -> $outputPath');
      } catch (e) {
        _ytLog('hls id=$videoId ERROR: $e');
        try {
          await sink?.close();
        } catch (_) {}
        try {
          if (File(partialPath).existsSync()) File(partialPath).deleteSync();
        } catch (_) {}
        final msg = e is YtDlpException ? e.message : '$e';
        if (!doneCompleter.isCompleted) {
          doneCompleter.completeError(YtDlpException(msg));
        }
        if (!partialCompleter.isCompleted) {
          partialCompleter.completeError(YtDlpException(msg));
        }
      }
    }());

    return StreamingDownload(
      playablePath: partialCompleter.future,
      finalPath: doneCompleter.future,
      cancel: () {
        cancelled = true;
        try {
          File(partialPath).deleteSync();
        } catch (_) {}
      },
    );
  }

  // ── Resolved-URL cache (Android first-play fast path) ──────────────────
  // A googlevideo muxed URL stays valid for ~6h. Caching them turns the
  // FIRST play of an already-searched track into a pure HTTP download
  // (~1-2s) instead of a python boot + extraction (~9s). Persisted to disk:
  // URLs resolved in PREVIOUS sessions still hit (searching yesterday must
  // not pay extraction again today).
  static const Duration _resolvedUrlTtl = Duration(hours: 5);

  // videoId -> (url, resolvedAt, extension). STATIC: SearchService, PlayerService
  // y los presets comparten la misma caché entre instancias.
  static final Map<String, (String, DateTime, String)> _resolvedUrls = {};

  static File? _urlCacheFile;
  static bool _urlCacheLoaded = false;
  static Timer? _urlCacheFlush;
  static bool _urlCacheDirty = false;

  static Future<File?> _urlCachePath() async {
    if (_urlCacheFile != null) return _urlCacheFile;
    try {
      final base = await getApplicationSupportDirectory();
      _urlCacheFile = File(p.join(base.path, 'resolved_urls.json'));
    } catch (_) {}
    return _urlCacheFile;
  }

  static Future<void> _loadUrlCache() async {
    if (_urlCacheLoaded) return;
    _urlCacheLoaded = true;
    try {
      final f = await _urlCachePath();
      if (f == null || !await f.exists()) return;
      final raw = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
      final now = DateTime.now();
      raw.forEach((id, v) {
        if (v is! Map<String, dynamic>) return;
        final at = DateTime.tryParse(v['at'] as String? ?? '');
        final url = v['url'] as String?;
        if (at == null || url == null) return;
        if (now.difference(at) > _resolvedUrlTtl) return;
        final ext = v['ext'] as String?;
        _resolvedUrls[id] = (
          url,
          at,
          ext == null || ext.isEmpty ? 'webm' : ext,
        );
      });
      _ytLog('urlcache loaded: ${_resolvedUrls.length} entradas');
    } catch (_) {}
  }

  // Debounced flush (1s): batches rapid multi-resolve bursts into one write.
  static void _scheduleUrlCacheFlush() {
    _urlCacheDirty = true;
    _urlCacheFlush ??= Timer(const Duration(seconds: 1), () async {
      _urlCacheFlush = null;
      if (!_urlCacheDirty) return;
      _urlCacheDirty = false;
      try {
        final f = await _urlCachePath();
        if (f == null) return;
        final now = DateTime.now();
        final map = {
          for (final e in _resolvedUrls.entries)
            if (now.difference(e.value.$2) <= _resolvedUrlTtl)
              e.key: {
                'url': e.value.$1,
                'at': e.value.$2.toIso8601String(),
                'ext': e.value.$3,
              },
        };
        await f.writeAsString(jsonEncode(map), flush: true);
      } catch (_) {}
    });
  }

  // Dedupes concurrent single extractions of the same video.
  static final Map<String, Future<String?>> _resolveInflight = {};

  // Per-id waiters for an in-flight batch presolve: a first play that lands
  // mid-batch JOINS it instead of booting another python (~9s saved).
  static final Map<String, Completer<String?>> _presolveWaiters = {};

  static (String, String)? _cachedResolved(String videoId) {
    final e = _resolvedUrls[videoId];
    if (e == null) return null;
    if (DateTime.now().difference(e.$2) > _resolvedUrlTtl) {
      _resolvedUrls.remove(videoId);
      return null;
    }
    return (e.$1, e.$3);
  }

  static String? _cachedResolvedUrl(String videoId) =>
      _cachedResolved(videoId)?.$1;

  static void _cacheResolvedUrl(
    String videoId,
    String url, {
    String extension = 'webm',
  }) {
    _resolvedUrls[videoId] = (url, DateTime.now(), extension);
    _scheduleUrlCacheFlush();
  }

  /// Batch-resolves streaming URLs for [videoIds] so later plays start
  /// instantly (pure HTTP download). Two layers, both best-effort and
  /// fire-and-forget:
  ///  1. InnerTube muxed URLs — one POST per video in parallel (~300ms).
  ///  2. yt-dlp batch — ONE python run for all pending ids (~9s total).
  /// Resolved audio URLs are cached for fast subsequent playback.
  Future<void> preResolveUrls(List<String> videoIds) async {
    if (!_isAndroid || videoIds.isEmpty) return;
    await _loadUrlCache();
    final pending = videoIds
        .where(
          (id) =>
              id.isNotEmpty &&
              _cachedResolvedUrl(id) == null &&
              !_presolveWaiters.containsKey(id),
        )
        .take(12)
        .toList();
    if (pending.isEmpty) return;

    final waiters = {for (final id in pending) id: Completer<String?>()};
    _presolveWaiters.addAll(waiters);
    void done(String id, String? url) {
      final w = waiters[id];
      if (w != null && !w.isCompleted) w.complete(url);
    }

    // Layer 1: InnerTube ANDROID-client muxed, parallel (~300ms each).
    unawaited(() async {
      var ok = 0;
      await Future.wait([
        for (final id in pending)
          () async {
            final c = await _resolveInnertubeAudio(id);
            final u = c?.url;
            if (u != null) {
              ok++;
              done(id, u);
            }
          }(),
      ]);
      _ytLog('presolve innertube: $ok/${pending.length} URLs');
    }());      // Layer 2: yt-dlp batch (one python boot for all). yt-dlp exits
      // NONZERO if any single video fails — but stdout still holds the URLs
      // it did resolve. Parse them regardless (throwOnFail: false) so one
      // bad video does not poison the whole batch.
      unawaited(() async {
        var cached = 0;
        try {
          await Binaries.ensureAndroidToolchain();
          final args = <String>[
            '--no-playlist',
            '--no-warnings',
            '--no-js-runtimes',
            '-f', 'bestaudio/best',
            '--get-url',
            '--no-check-certificates',
          ];
          final cookies = Binaries.cookiesPath;
          if (cookies != null) args.addAll(['--cookies', cookies]);
          for (final id in pending) {
            args.add('https://www.youtube.com/watch?v=$id');
          }
          final result = await _run(
            args,
            timeout: const Duration(minutes: 2),
            throwOnFail: false,
          );
          final lines = (result.stdout as String)
              .split('\n')
              .map((l) => l.trim())
              .where((l) => l.startsWith('http'))
              .toList();
          final n = lines.length < pending.length
              ? lines.length
              : pending.length;
          for (var i = 0; i < n; i++) {
            if (_cachedResolvedUrl(pending[i]) != null) continue;
            _cacheResolvedUrl(pending[i], lines[i]);
            cached++;
            done(pending[i], lines[i]);
          }
        } catch (e) {
          _ytLog('presolve batch FAILED: $e');
        } finally {
          _ytLog('presolve batch: $cached/${pending.length} URLs');
          for (final id in pending) {
            done(id, _cachedResolvedUrl(id));
            _presolveWaiters.remove(id);
          }
        }
      }());
  }

  // yt-dlp --get-url with bestaudio/best and no JS runtime. Cookies are
  // passed when bundled (auth-gated videos). Served from the resolved-URL
  // cache when fresh.
  Future<String?> _androidGetUrl(String videoId) async {
    await _loadUrlCache();
    final cached = _cachedResolvedUrl(videoId);
    if (cached != null) {
      _ytLog('stream(android) id=$videoId URL desde caché');
      return cached;
    }
    // A batch presolve for this id is running: join it instead of booting
    // another python runtime.
    final waiter = _presolveWaiters[videoId];
    if (waiter != null) {
      _ytLog('stream(android) id=$videoId esperando presolve en curso');
      final u = await waiter.future.timeout(
        const Duration(seconds: 20),
        onTimeout: () => null,
      );
      if (u != null) {
        _ytLog('stream(android) id=$videoId URL desde presolve');
        return u;
      }
    }
    final inflight = _resolveInflight[videoId];
    if (inflight != null) return inflight;
    final f = _doAndroidGetUrl(videoId);
    _resolveInflight[videoId] = f;
    try {
      return await f;
    } finally {
      _resolveInflight.remove(videoId);
    }
  }

  Future<String?> _doAndroidGetUrl(String videoId) async {
    try {
      await Binaries.ensureAndroidToolchain();
      final args = <String>[
        '--no-playlist',
        '--no-warnings',
        '--no-js-runtimes',
        '-f',
        'bestaudio/best',
        '--get-url',
        'https://www.youtube.com/watch?v=$videoId',
        '--no-check-certificates',
      ];
      final cookies = Binaries.cookiesPath;
      if (cookies != null) {
        args.addAll(['--cookies', cookies]);
      }
      final result = await _run(args, timeout: const Duration(seconds: 30));
      final url = (result.stdout as String).trim().split('\n').last.trim();
      if (url.startsWith('http')) {
        _cacheResolvedUrl(videoId, url);
        return url;
      }
    } catch (_) {}
    return null;
  }

  // Extracts full track metadata. Do not use for downloads.
  Future<Track?> getTrackInfo(String videoId) async {
    final result = await _run([
      '--no-playlist',
      '--no-warnings',
      if (_isAndroid) '--no-js-runtimes',
      '--skip-download',
      '-J',
      'https://www.youtube.com/watch?v=$videoId',
    ]);
    try {
      final json = jsonDecode(result.stdout as String) as Map<String, dynamic>;
      return Track.fromYtDlp(json);
    } catch (_) {
      return null;
    }
  }
}

class _SearchCacheEntry {
  final List<Track> tracks;
  final DateTime at;

  const _SearchCacheEntry(this.tracks, this.at);
}
