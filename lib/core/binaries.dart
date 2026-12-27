import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

class BinaryDownloadStatus {
  const BinaryDownloadStatus({
    required this.name,
    required this.percent,
    required this.speed,
  });

  final String name;
  final double percent;
  final String speed;

  String get label => '$name ${percent.toStringAsFixed(0)}% • $speed';
}

class Binaries {
  Binaries._();

  static final ValueNotifier<BinaryDownloadStatus?> downloadStatus =
      ValueNotifier<BinaryDownloadStatus?>(null);

  /// Mobile targets (Android/iOS) have no desktop sidecar toolchain; the
  /// UI must not try to download/run OS binaries there.
  static bool get isMobile => Platform.isAndroid || Platform.isIOS;
  static bool get isDesktop => !isMobile;

  static String get _platformDir {
    if (Platform.isWindows) return 'windows';
    if (Platform.isLinux) return 'linux';
    if (Platform.isMacOS) return 'macos';
    return 'windows';
  }

  static String get _exeExt => Platform.isWindows ? '.exe' : '';

  /// Directorio de herramientas ESCRIBIBLE del usuario
  /// (`<application support>/tools`), separado del bundle empaquetado, que
  /// en AppImage/Flatpak es de solo lectura. Ahí viven las actualizaciones
  /// descargadas (sobre todo yt-dlp) y SIEMPRE tienen prioridad sobre el
  /// binario empaquetado.
  static String? _toolsDir;

  /// Resuelve (una vez) el directorio escribible de herramientas. No-op en
  /// móvil, donde los sidecars los gestiona youtubedl-android.
  static Future<void> init() async {
    if (isMobile || _toolsDir != null) return;
    try {
      final base = await getApplicationSupportDirectory();
      final dir = Directory(p.join(base.path, 'tools'));
      await dir.create(recursive: true);
      _toolsDir = dir.path;
    } catch (e) {
      debugPrint('[Scrup] no se pudo preparar el dir de herramientas: $e');
    }
  }

  /// Directorio escribible de herramientas (solo si [init] ya corrió).
  static String? get writableToolsDir => _toolsDir;

  // ── Toolchain Android (CPython + yt-dlp) ────────────────────────────────
  // Generada por tool/fetch_android_toolchain.sh y empaquetada como ASSETS
  // NATIVOS (android/app/src/main/assets/toolchain/) — no pubspec — porque
  // Flutter no permite assets por plataforma. Se materializa una sola vez a
  // la carpeta de archivos de la app y ahí se ejecuta `python3 <root>/yt-dlp`.
  // El ABI se resuelve en runtime según el dispositivo (aarch64 en arm64
  // reales, x86_64 en emulador) porque los módulos binarios de CPython
  // (lib-dynload: zlib, _ssl, ...) son específicos de ABI.
  static const String _androidToolchainChannel = 'com.scrup.music.toolchain';

  // On Android, youtubedl-android handles Python/yt-dlp/FFmpeg extraction.
  // No custom toolchain needed — the library bundles everything.
  static bool _androidToolchainReady = false;

  // ytDlpScript is no longer used on Android with youtubedl-android.
  static String? get ytDlpScript => null;

  /// Initializes youtubedl-android (once). The library extracts Python 3.8,
  // yt-dlp, FFmpeg, and QuickJS from native libs bundled in the APK.
  static Future<bool> ensureAndroidToolchain() async {
    if (!Platform.isAndroid) return false;
    if (_androidToolchainReady) return true;
    try {
      const ch = MethodChannel(_androidToolchainChannel);
      await ch.invokeMethod<void>('ytdlpInit');
      _androidToolchainReady = true;
      debugPrint('[Scrup] youtubedl-android ready');
      return true;
    } catch (e) {
      debugPrint('[Scrup] youtubedl-android init failed: $e');
      return false;
    }
  }

  // Android env vars are managed by youtubedl-android internally.
  static Map<String, String> androidToolchainEnv() => const {};

  /// Cookies path — youtubedl-android handles its own SSL/cookies internally.
  static String? get cookiesPath => null;

  static String? get projectRoot {
    final candidates = <String>{
      Directory.current.path,
      p.dirname(Platform.resolvedExecutable),
    };
    for (final candidate in candidates) {
      final script = p.join(candidate, 'tool', 'fetch_binaries.sh');
      if (File(script).existsSync()) return candidate;
    }
    final parent = p.dirname(Directory.current.path);
    final fallback = p.join(parent, 'Scrup');
    final script = p.join(fallback, 'tool', 'fetch_binaries.sh');
    if (File(script).existsSync()) return fallback;
    return null;
  }

  static String _linuxMachine() {
    try {
      return Process.runSync(
        'uname',
        ['-m'],
        environment: Platform.environment,
      ).stdout.toString().trim().toLowerCase();
    } catch (_) {
      return '';
    }
  }

  static String? _platformUrlYtDlp() {
    const base = 'https://github.com/yt-dlp/yt-dlp/releases/latest/download';
    if (Platform.isWindows) return '$base/yt-dlp.exe';
    if (Platform.isMacOS) return '$base/yt-dlp_macos';
    if (Platform.isLinux) {
      // El asset genérico "yt-dlp" es un zipapp que exige Python >= 3.11 en
      // el sistema; los builds standalone funcionan sin Python.
      final arch = _linuxMachine();
      if (arch.contains('aarch64') || arch.contains('arm64')) {
        return '$base/yt-dlp_linux_aarch64';
      }
      if (arch.startsWith('armv')) return '$base/yt-dlp';
      return '$base/yt-dlp_linux';
    }
    return null;
  }

  static String? _platformUrlFfmpeg() {
    if (Platform.isWindows) {
      return 'https://www.gyan.dev/ffmpeg/builds/ffmpeg-release-essentials.zip';
    }
    if (Platform.isLinux) {
      // johnvansickle.com suele dar timeouts; BtbN publica en GitHub releases.
      const base = 'https://github.com/BtbN/FFmpeg-Builds/releases/download/latest';
      final arch = _linuxMachine();
      if (arch.contains('aarch64') || arch.contains('arm64')) {
        return '$base/ffmpeg-master-latest-linuxarm64-gpl.tar.xz';
      }
      return '$base/ffmpeg-master-latest-linux64-gpl.tar.xz';
    }
    if (Platform.isMacOS) {
      final version = '7.1';
      return 'https://evermeet.cx/ffmpeg/getrelease/ffmpeg/$version';
    }
    return null;
  }

  // Returns (executable, args) for downloading a URL.
  static (String, List<String>)? _downloadCommand(
    String url,
    String outputPath,
  ) {
    final curl = _which('curl');
    if (curl != null) {
      return (curl, ['-L', '--fail', '--output', outputPath, url]);
    }
    if (Platform.isWindows) {
      final powershell = _which('powershell');
      if (powershell != null) {
        final escaped = outputPath
            .replaceAll('\\', '\\\\')
            .replaceAll('"', '\\"');
        final escapedUrl = url.replaceAll('"', '\\"');
        final script =
            'Invoke-WebRequest -Uri \\"$escapedUrl\\" '
            '-OutFile \\"$escaped\\"';
        return (
          powershell,
          ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-Command', script],
        );
      }
    }
    return null;
  }

  static void _ensureExecutable(String path) {
    if (Platform.isWindows) return;
    try {
      final r = Process.runSync('chmod', ['+x', path], environment: Platform.environment);
      if (r.exitCode != 0) debugPrint('[Scrup] chmod $path falló: ${r.stderr}');
    } catch (e) {
      debugPrint('[Scrup] chmod $path error: $e');
    }
    try {
      final r = Process.runSync('chcon', ['u:object_r:shell_data_file:s0', path], environment: Platform.environment);
      if (r.exitCode != 0) debugPrint('[Scrup] chcon $path falló: ${r.stderr}');
    } catch (e) {
      debugPrint('[Scrup] chcon $path error: $e');
    }
  }

  static BinaryDownloadStatus? _parseDownloadStatus(String line, String name) {
    final percentMatch = RegExp(r'(\d{1,3})\s*%').firstMatch(line);
    final speedMatch = RegExp(
      r'(\d+(?:\.\d+)?\s*(?:[KMG]i?B|B)/s)',
    ).firstMatch(line);
    if (percentMatch == null && speedMatch == null) return null;
    final double percent = percentMatch != null
        ? (double.tryParse(percentMatch.group(1)!) ?? 0.0)
        : 0.0;
    final String speed = speedMatch != null
        ? speedMatch.group(1)!.trim()
        : '0 KB/s';
    return BinaryDownloadStatus(name: name, percent: percent, speed: speed);
  }

  static Future<ProcessResult> _runDownloadWithProgress(
    String executable,
    List<String> arguments, {
    required String label,
  }) async {
    final process = await Process.start(
      executable,
      arguments,
      environment: Platform.environment,
    );
    final content = StringBuffer();
    final progressLines = process.stderr
        .transform(utf8.decoder)
        .transform(const LineSplitter());

    await for (final line in progressLines) {
      content.writeln(line);
      final status = _parseDownloadStatus(line, label);
      if (status != null) {
        downloadStatus.value = status;
      }
    }

    final stdout = await process.stdout.transform(utf8.decoder).join();
    final stderr = content.toString();
    final exitCode = await process.exitCode;
    return ProcessResult(0, exitCode, stdout, stderr);
  }

  static Future<bool> _downloadYtDlp(String dir) async {
    final target = p.join(dir, 'yt-dlp$_exeExt');
    final url = _platformUrlYtDlp();
    if (url == null) return false;
    final cmd = _downloadCommand(url, target);
    if (cmd == null) return false;

    final (exe, args) = cmd;
    final res = await _runDownloadWithProgress(exe, args, label: 'yt-dlp');
    if (res.exitCode != 0) {
      debugPrint('[Scrup] yt-dlp download failed: ${res.stderr}');
      return false;
    }
    _ensureExecutable(target);
    return File(target).existsSync();
  }

  static Future<bool> _downloadFfmpeg(String dir) async {
    final url = _platformUrlFfmpeg();
    if (url == null) return false;
    final ffmpegDir = p.join(dir, 'ffmpeg');
    await Directory(ffmpegDir).create(recursive: true);

    if (Platform.isWindows) {
      final zip = p.join(dir, 'ffmpeg-release-essentials.zip');
      final cmd = _downloadCommand(url, zip);
      if (cmd == null) return false;
      final (exe, args) = cmd;
      final res = await Process.run(
        exe,
        args,
        environment: Platform.environment,
      );
      if (res.exitCode != 0) {
        debugPrint('[Scrup] ffmpeg download failed: ${res.stderr}');
        return false;
      }
      final unzip = _which('powershell') ?? _which('tar');
      if (unzip == null) return false;
      final extractArgs = [
        '-NoProfile',
        '-ExecutionPolicy',
        'Bypass',
        '-Command',
        'Expand-Archive -LiteralPath '
            '"${zip.replaceAll('/', '\\')}" '
            '-DestinationPath '
            '"${ffmpegDir.replaceAll('/', '\\')}" -Force',
      ];
      final extract = await _runDownloadWithProgress(
        unzip,
        extractArgs,
        label: 'ffmpeg',
      );
      if (extract.exitCode != 0) {
        debugPrint('[Scrup] ffmpeg unzip failed: ${extract.stderr}');
        return false;
      }
      // Limpiar el zip después de extraer
      try {
        final zipFile = File(zip);
        if (zipFile.existsSync()) await zipFile.delete();
      } catch (_) {}
      // Verificar que ffmpeg.exe existe (directo o anidado)
      return _findFfmpegInDir(ffmpegDir) != null;
    }

    if (Platform.isLinux || Platform.isMacOS) {
      final tarPath = p.join(dir, 'ffmpeg-static.tar');
      final cmd = _downloadCommand(url, tarPath);
      if (cmd == null) return false;
      final (exe, args) = cmd;
      final res = await Process.run(
        exe,
        args,
        environment: Platform.environment,
      );
      if (res.exitCode != 0) {
        debugPrint('[Scrup] ffmpeg download failed: ${res.stderr}');
        return false;
      }
      final tar = _which('tar');
      if (tar == null) return false;
      final extractArgs = Platform.isLinux
          ? [
              '-xJf',
              tarPath,
              '-C',
              ffmpegDir,
              '--strip-components=2',
              '--wildcards',
              '*/bin/ffmpeg',
              '*/bin/ffprobe',
            ]
          : [
              '-xJf',
              tarPath,
              '-C',
              ffmpegDir,
              '--strip-components=1',
              '--wildcards',
              '*/ffmpeg',
              '*/ffprobe',
            ];
      final extract = await _runDownloadWithProgress(
        tar,
        extractArgs,
        label: 'ffmpeg',
      );
      if (extract.exitCode != 0) {
        debugPrint('[Scrup] ffmpeg tar extract failed: ${extract.stderr}');
        return false;
      }
      try {
        final tarFile = File(tarPath);
        if (tarFile.existsSync()) await tarFile.delete();
      } catch (_) {}
      final ffmpeg = p.join(ffmpegDir, 'ffmpeg');
      final ffprobe = p.join(ffmpegDir, 'ffprobe');
      if (File(ffmpeg).existsSync() && File(ffprobe).existsSync()) return true;
      return false;
    }

    return false;
  }

  // Recursively finds ffmpeg in dir (handles nested zip extraction).
  static String? _findFfmpegInDir(String dir) {
    try {
      final ffmpegDir = Directory(dir);
      if (!ffmpegDir.existsSync()) return null;
      for (final entry in ffmpegDir.listSync(recursive: true)) {
        if (entry is File && p.basename(entry.path) == 'ffmpeg$_exeExt') {
          return entry.path;
        }
      }
    } catch (_) {}
    return null;
  }

  // Searches for ffmpeg in multiple known locations.
  static String? _findFfmpeg() {
    final dir = _searchDir();
    final exeDir = p.dirname(Platform.resolvedExecutable);

    // Search tools dir first, then legacy location next to exe.
    if (dir != null) {
      final candidate = p.join(dir, 'ffmpeg', 'ffmpeg$_exeExt');
      if (File(candidate).existsSync()) return candidate;
      final flat = p.join(dir, 'ffmpeg$_exeExt');
      if (File(flat).existsSync()) return flat;
      final nested = _findFfmpegInDir(p.join(dir, 'ffmpeg'));
      if (nested != null) return nested;
    }

    if (dir != exeDir) {
      final legacyCandidate = p.join(exeDir, 'ffmpeg', 'ffmpeg$_exeExt');
      if (File(legacyCandidate).existsSync()) return legacyCandidate;
      final legacyFlat = p.join(exeDir, 'ffmpeg$_exeExt');
      if (File(legacyFlat).existsSync()) return legacyFlat;
      final legacyNested = _findFfmpegInDir(p.join(exeDir, 'ffmpeg'));
      if (legacyNested != null) return legacyNested;
    }

    return null;
  }

  static Future<bool> ensureSidecarsPresent() async {
    await init();
    if (_ytdlpPath != null && _ffmpegPath != null) return true;

    // Quick check: search known locations before downloading.
    ytdlpPath;
    ffmpegPath;
    if (_ytdlpPath != null && _ffmpegPath != null) return true;

    String downloadDir;
    final root = projectRoot;
    if (root != null) {
      downloadDir = p.join(root, 'bin', _platformDir);
    } else if (_toolsDir != null) {
      // Paquete instalado (AppImage/Flatpak): el bundle es de solo lectura,
      // así que lo que falte se descarga al dir escribible del usuario.
      downloadDir = _toolsDir!;
    } else {
      try {
        final exeDir = p.dirname(Platform.resolvedExecutable);
        downloadDir = p.join(exeDir, 'tools');
      } catch (_) {
        downloadDir = Directory.current.path;
      }
    }
    await Directory(downloadDir).create(recursive: true);

    final downloadedYtDlp = await _downloadYtDlp(downloadDir);
    final downloadedFfmpeg = await _downloadFfmpeg(downloadDir);
    if (!downloadedYtDlp && !downloadedFfmpeg) {
      debugPrint(
        '[Scrup] Auto-fetch sidecars skipped: '
        'no native download path available.',
      );
      return false;
    }

    // Re-resolve paths after download.
    _ytdlpPath = null;
    _ffmpegPath = null;
    _denoPath = null;
    ytdlpPath;
    ffmpegPath;
    return true;
  }

  // ── Actualización de yt-dlp (dir escribible) ────────────────────────────

  /// Comprueba si hay una versión más nueva de yt-dlp y la descarga al dir
  /// escribible del usuario (throttle de 24 h). Best-effort: nunca lanza y no
  /// debe esperarse (se invoca con `unawaited`). Necesario en AppImage/Flatpak:
  /// el yt-dlp empaquetado no puede autoactualizarse (bundle read-only) y
  /// YouTube acaba rompiendo versiones antiguas.
  static Future<void> maybeUpdateYtDlp({bool force = false}) async {
    if (isMobile) return;
    await init();
    final dir = _toolsDir;
    if (dir == null) return;

    final stamp = File(p.join(dir, '.ytdlp-checked'));
    if (!force) {
      try {
        if (stamp.existsSync()) {
          final age = DateTime.now().difference(stamp.statSync().modified);
          if (age < const Duration(hours: 24)) return;
        }
      } catch (_) {}
    }

    final tmpDir = Directory(p.join(dir, '.update'));
    try {
      final current = await _ytDlpVersion(ytdlpPath);
      // Sin yt-dlp local no es una actualización: de la primera instalación se
      // encarga `ensureSidecarsPresent` (evita dos descargas en paralelo).
      if (current == null) return;
      final remote = await _fetchLatestYtDlpVersion();
      if (remote == null) return;
      if (_compareDatedVersions(remote, current) <= 0) {
        await _writeStamp(stamp);
        return;
      }

      debugPrint('[Scrup] yt-dlp: $current -> $remote (descargando)');
      await tmpDir.create(recursive: true);
      final ok = await _downloadYtDlp(tmpDir.path);
      if (!ok) return;
      final src = File(p.join(tmpDir.path, 'yt-dlp$_exeExt'));
      if (!src.existsSync()) return;

      final dst = File(p.join(dir, 'yt-dlp$_exeExt'));
      try {
        // Windows no permite renombrar sobre un fichero en uso: si falla se
        // deja la versión anterior y se reintenta en el siguiente arranque.
        if (dst.existsSync()) await dst.delete();
      } catch (_) {
        return;
      }
      await src.rename(dst.path);
      _ensureExecutable(dst.path);
      _ytdlpPath = null; // re-resolver: ahora gana el del dir escribible
      ytdlpPath;
      await _writeStamp(stamp);
      debugPrint('[Scrup] yt-dlp actualizado -> ${_ytdlpPath ?? "?"}');
    } catch (e) {
      debugPrint('[Scrup] yt-dlp update check falló: $e');
    } finally {
      try {
        if (tmpDir.existsSync()) await tmpDir.delete(recursive: true);
      } catch (_) {}
    }
  }

  static Future<void> _writeStamp(File stamp) async {
    try {
      await stamp.writeAsString('${DateTime.now().toIso8601String()}\n');
    } catch (_) {}
  }

  static Future<String?> _ytDlpVersion(String? exe) async {
    if (exe == null) return null;
    try {
      final res = await Process.run(
        exe,
        ['--version'],
      ).timeout(const Duration(seconds: 15));
      final out = (res.stdout as String).trim().split('\n').first.trim();
      return out.isEmpty ? null : out;
    } catch (_) {
      return null;
    }
  }

  static Future<String?> _fetchLatestYtDlpVersion() async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    try {
      final req = await client.getUrl(
        Uri.parse('https://api.github.com/repos/yt-dlp/yt-dlp/releases/latest'),
      );
      req.headers.set(HttpHeaders.userAgentHeader, 'scrup-updater');
      req.headers.set(HttpHeaders.acceptHeader, 'application/vnd.github+json');
      final res = await req.close().timeout(const Duration(seconds: 20));
      if (res.statusCode != 200) return null;
      final body = await res.transform(utf8.decoder).join();
      final json = jsonDecode(body);
      if (json is Map && json['tag_name'] is String) {
        return (json['tag_name'] as String).trim();
      }
      return null;
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  /// Compara versiones tipo fecha (`2025.01.15`, `2025.01.15.1200`).
  /// Devuelve <0 si [a] es anterior a [b].
  static int _compareDatedVersions(String a, String b) {
    List<int> parts(String v) => [
      for (final s in v.split(RegExp(r'[^0-9]+')))
        if (s.isNotEmpty) int.tryParse(s) ?? 0,
    ];
    final pa = parts(a);
    final pb = parts(b);
    final n = pa.length > pb.length ? pa.length : pb.length;
    for (var i = 0; i < n; i++) {
      final x = i < pa.length ? pa[i] : 0;
      final y = i < pb.length ? pb[i] : 0;
      if (x != y) return x.compareTo(y);
    }
    return 0;
  }

  static String? _searchDir() {
    final env = Platform.environment;
    if (env['SCRUP_YTDLP_PATH'] != null &&
        env['SCRUP_YTDLP_PATH']!.isNotEmpty) {
      return p.dirname(env['SCRUP_YTDLP_PATH']!);
    }
    // Packaged: <exeDir>/tools/ first, then legacy <exeDir>/.
    try {
      final exeDir = p.dirname(Platform.resolvedExecutable);
      final toolsDir = p.join(exeDir, 'tools');
      if (File(p.join(toolsDir, 'yt-dlp$_exeExt')).existsSync()) {
        return toolsDir;
      }
      if (File(p.join(exeDir, 'yt-dlp$_exeExt')).existsSync()) {
        return exeDir;
      }
    } catch (_) {}
    // Development: projectRoot/bin/<platform>, then CWD fallback.
    final root = projectRoot;
    if (root != null) {
      final dev = p.join(root, 'bin', _platformDir);
      if (File(p.join(dev, 'yt-dlp$_exeExt')).existsSync()) {
        return dev;
      }
    }
    final cwdDev = p.join(Directory.current.path, 'bin', _platformDir);
    if (File(p.join(cwdDev, 'yt-dlp$_exeExt')).existsSync()) {
      return cwdDev;
    }
    return null;
  }

  static String? _ytdlpPath;
  static String? _ffmpegPath;
  static String? _denoPath;

  static String? get ytdlpPath {
    if (_ytdlpPath != null) return _ytdlpPath;
    // On Android, yt-dlp is handled by youtubedl-android (not a local binary).
    if (Platform.isAndroid) return null;
    // Dir escribible primero: si aquí hay una versión actualizada, gana al
    // binario empaquetado (read-only) del AppImage/Flatpak.
    final own = _toolsDir;
    if (own != null) {
      final candidate = p.join(own, 'yt-dlp$_exeExt');
      if (File(candidate).existsSync()) {
        _ytdlpPath = candidate;
        return _ytdlpPath;
      }
    }
    final env = Platform.environment['SCRUP_YTDLP_PATH'];
    if (env != null && env.isNotEmpty) {
      _ytdlpPath = env;
      return _ytdlpPath;
    }
    final dir = _searchDir();
    if (dir != null) {
      final candidate = p.join(dir, 'yt-dlp$_exeExt');
      if (File(candidate).existsSync()) {
        _ytdlpPath = candidate;
        return _ytdlpPath;
      }
    }
    final inPath = _which('yt-dlp');
    if (inPath != null) {
      _ytdlpPath = inPath;
      return _ytdlpPath;
    }
    return null;
  }

  /// Resuelve el binario yt-dlp esperando, en Android, a que la toolchain
  /// termine de extraerse de los assets. Así las primeras búsquedas no fallan
  /// con "yt-dlp no encontrado" durante la ventana de extracción (~segundos).
  /// Compatible con el patrón sincrónico del resto: devuelve el camino o null.
  static Future<String?> resolveYtDlp() async {
    if (Platform.isAndroid) {
      await ensureAndroidToolchain();
    }
    return ytdlpPath;
  }

  static String? get ffmpegPath {
    if (_ffmpegPath != null) return _ffmpegPath;
    if (Platform.isAndroid) return null;
    try {
      final env = Platform.environment['SCRUP_FFMPEG_PATH'];
      if (env != null && env.isNotEmpty) {
        _ffmpegPath = env;
        return _ffmpegPath;
      }
      final found = _findFfmpeg();
      if (found != null) {
        _ffmpegPath = found;
        return _ffmpegPath;
      }
      final inPath = _which('ffmpeg');
      if (inPath != null) {
        _ffmpegPath = inPath;
        return _ffmpegPath;
      }
    } catch (_) {
      // Best-effort: en Android este getter se consulta aunque no haya
      // ffmpeg (el análisis acústico del skip-silence es no-op allí). Un
      // fallo de resolución no debe tumbar al llamador: `null` = sin ffmpeg.
    }
    return null;
  }

  // Deno runtime for yt-dlp's JS-based extraction.
  static String? get denoPath {
    if (_denoPath != null) return _denoPath;
    if (Platform.isAndroid) return null;
    final env = Platform.environment['SCRUP_DENO_PATH'];
    if (env != null && env.isNotEmpty) {
      _denoPath = env;
      return _denoPath;
    }
    final dir = _searchDir();
    if (dir != null) {
      final candidate = p.join(dir, 'deno$_exeExt');
      if (File(candidate).existsSync()) {
        _denoPath = candidate;
        return _denoPath;
      }
    }
    final inPath = _which('deno');
    if (inPath != null) {
      _denoPath = inPath;
      return _denoPath;
    }
    return null;
  }

  // Dirs to add to subprocess PATH (for ffmpeg and deno).
  static List<String> get pathDirs {
    final dirs = <String>[];
    final binDir = _searchDir();
    if (binDir != null) dirs.add(binDir);
    final ffmpeg = ffmpegPath;
    if (ffmpeg != null) {
      final ffDir = p.dirname(ffmpeg);
      if (!dirs.contains(ffDir)) dirs.add(ffDir);
    }
    return dirs;
  }

  /// Resuelve un ejecutable del PATH. Best-effort y NUNCA lanza: en Android
  /// el binario `which` puede no existir y `Process.runSync` lanzaría
  /// `ProcessException`, lo que reventaría `ffmpegPath` (y con él el servicio
  /// de skip-silence / los offsets de letras, que lo consultan también en
  /// móvil). Si no se puede resolver, devuelve `null`.
  static String? _which(String name) {
    try {
      if (Platform.isWindows) {
        final cmd = Process.runSync('where', [name]);
        if (cmd.exitCode == 0) {
          final lines = (cmd.stdout as String)
              .trim()
              .split('\n')
              .where((l) => l.isNotEmpty)
              .toList();
          return lines.isEmpty ? null : lines.first.trim();
        }
        return null;
      }
      final cmd = Process.runSync('which', [name]);
      if (cmd.exitCode == 0) {
        final out = (cmd.stdout as String).trim();
        return out.isEmpty ? null : out.split('\n').first;
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  static String get statusSummary {
    final yt = ytdlpPath;
    final ff = ffmpegPath;
    final missing = <String>[
      if (yt == null) 'yt-dlp',
      if (ff == null) 'ffmpeg',
    ];
    if (missing.isEmpty) {
      return 'yt-dlp y ffmpeg listos';
    }
    return 'Faltan: ${missing.join(', ')} — ejecuta tool/fetch_binaries.sh';
  }

  static void logBinaries() {
    debugPrint('[Scrup] yt-dlp  -> ${ytdlpPath ?? "NO ENCONTRADO"}');
    debugPrint('[Scrup] ffmpeg  -> ${ffmpegPath ?? "NO ENCONTRADO"}');
  }
}
