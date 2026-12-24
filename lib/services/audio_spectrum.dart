import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:fftea/fftea.dart';

import '../core/binaries.dart';

/// Número de bandas del espectro del reproductor fullscreen de desktop.
const int kSpectrumBands = 84;

/// Análisis FFT real (fftea) de audio PCM 16-bit mono para el fondo de
/// espectro del reproductor fullscreen de desktop. Se alimenta exclusivamente
/// de muestras del audio en reproducción (no hay animación simulada).
class SpectrumAnalyzer {
  static const int sampleRate = 44100;
  static const int fftSize = 1024;
  static const double minHz = 40;
  static const double maxHz = 16000;

  static final FFT _fft = FFT(fftSize);
  static final Float64List _window = Window.hanning(fftSize);

  static final List<double> _edges = List<double>.unmodifiable(
    List<double>.generate(kSpectrumBands + 1, (i) {
      return minHz * math.pow(maxHz / minHz, i / kSpectrumBands);
    }),
  );

  /// Bandas normalizadas 0..1 a partir de un frame PCM s16le mono de
  /// [fftSize] muestras (little-endian).
  static List<double> bandsFromPcm16(Uint8List pcm) {
    final samples = Float64List(fftSize);
    var mean = 0.0;
    for (var i = 0; i < fftSize; i++) {
      final lo = pcm[i * 2];
      final hi = pcm[i * 2 + 1];
      var s = lo | (hi << 8);
      if (s >= 0x8000) s -= 0x10000;
      final v = s / 32768.0;
      samples[i] = v;
      mean += v;
    }
    mean /= fftSize;
    for (var i = 0; i < fftSize; i++) {
      samples[i] = (samples[i] - mean) * _window[i];
    }

    final mags = _fft.realFft(samples).discardConjugates().magnitudes();
    final bands = List<double>.filled(kSpectrumBands, 0);
    const binHz = sampleRate / fftSize;
    for (var b = 0; b < kSpectrumBands; b++) {
      var b0 = (_edges[b] / binHz).floor();
      var b1 = (_edges[b + 1] / binHz).ceil();
      if (b0 < 1) b0 = 1;
      if (b1 <= b0) b1 = b0 + 1;
      if (b1 >= mags.length) b1 = mags.length - 1;
      if (b0 >= mags.length) b0 = mags.length - 1;
      var peak = 0.0;
      for (var k = b0; k <= b1; k++) {
        if (mags[k] > peak) peak = mags[k];
      }
      final norm = peak / (fftSize / 4);
      final compressed = math.log(1 + 9 * norm.clamp(0.0, 1.0)) / math.log(10);
      bands[b] = compressed.clamp(0.0, 1.0);
    }
    return bands;
  }
}

/// Decodifica el archivo/URI actual con ffmpeg a velocidad real (seguimiento
/// real de la pista en reproducción) y emite bandas FFT a ~20 fps. Pensado
/// para desktop, donde las pistas se sirven desde el caché local.
class FfmpegSpectrumDecoder {
  FfmpegSpectrumDecoder({required this.onBands, this.onStopped});

  final void Function(List<double> bands) onBands;
  final void Function()? onStopped;

  Process? _proc;
  int _generation = 0;
  bool _running = false;

  bool get isRunning => _running;

  Future<void> start(String uri, Duration position) async {
    final gen = ++_generation;
    await _kill();
    _running = false;
    final ffmpeg = Binaries.ffmpegPath;
    if (ffmpeg == null) return;
    final input = uri.startsWith('file://') ? Uri.parse(uri).toFilePath() : uri;
    final ss = (position.inMilliseconds / 1000).clamp(0.0, 86400.0);
    try {
      final proc = await Process.start(ffmpeg, [
        '-hide_banner',
        '-loglevel',
        'error',
        // Sin -re ffmpeg decodifica todo el archivo a máxima velocidad y el
        // espectro termina antes que la canción; -re lo lee a velocidad real.
        '-re',
        '-ss',
        ss.toStringAsFixed(2),
        '-i',
        input,
        '-vn',
        '-ac',
        '1',
        '-ar',
        '${SpectrumAnalyzer.sampleRate}',
        '-f',
        's16le',
        '-',
      ], runInShell: false);
      if (gen != _generation) {
        proc.kill(ProcessSignal.sigkill);
        return;
      }
      _proc = proc;
      _running = true;
      try {
        await proc.stdin.close();
      } catch (_) {}
      proc.stderr.drain<void>().catchError((_) {});
      final frameBytes = SpectrumAnalyzer.fftSize * 2;
      var pending = Uint8List(0);
      var frameSkip = 0;
      proc.stdout.listen(
        (chunk) {
          if (gen != _generation) return;
          final merged = Uint8List(pending.length + chunk.length);
          merged.setAll(0, pending);
          merged.setAll(pending.length, chunk);
          var offset = 0;
          while (merged.length - offset >= frameBytes) {
            if (frameSkip++ % 2 == 0) {
              final frame = Uint8List.sublistView(
                merged,
                offset,
                offset + frameBytes,
              );
              onBands(SpectrumAnalyzer.bandsFromPcm16(frame));
            }
            offset += frameBytes;
          }
          if (offset == 0) {
            pending = merged;
          } else if (offset < merged.length) {
            pending = merged.sublist(offset);
          } else {
            pending = Uint8List(0);
          }
        },
        onError: (_) {},
        cancelOnError: false,
      );
      unawaited(
        proc.exitCode
            .then((_) {
              if (gen != _generation) return;
              _running = false;
              _proc = null;
              onStopped?.call();
            })
            .catchError((_) {}),
      );
    } catch (_) {
      _running = false;
    }
  }

  Future<void> stop() async {
    _generation++;
    final wasRunning = _running;
    await _kill();
    _running = false;
    if (wasRunning) onStopped?.call();
  }

  Future<void> _kill() async {
    final p = _proc;
    _proc = null;
    if (p != null) {
      try {
        p.kill(ProcessSignal.sigkill);
      } catch (_) {}
    }
  }

  Future<void> dispose() => stop();
}
