import 'dart:async';

import 'package:audio_session/audio_session.dart'
    show AudioSession, AudioSessionConfiguration;
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:media_kit/media_kit.dart' show AudioDevice;

import 'audio_backend.dart';
import 'equalizer.dart';

/// Audio backend on just_audio (ExoPlayer/Media3) for Android.
///
/// Unlike media_kit/libmpv, ExoPlayer REUSES the audio pipeline (AudioTrack + decoders) between tracks: `setAudioSource` is cheap and a track change does not tear down or rebuild the demuxer or the output. That is what forawn_mobile does, and that is why its transitions run at 80-90Hz.
class JustAudioBackend implements AudioBackend {
  final AndroidEqualizer _equalizer = AndroidEqualizer();
  late final AudioPlayer _player = AudioPlayer(
    audioPipeline: AudioPipeline(androidAudioEffects: [_equalizer]),
  );

  bool _equalizerEnabled = false;
  List<double> _equalizerGains = List<double>.of(kEqualizerFlatGains);
  bool _equalizerReady = false;
  int _equalizerGeneration = 0;

  // ExoPlayer enruta la salida automáticamente (sin selector manual): se
  // exponen los notifiers vacíos para mantener la API de [AudioBackend]; el
  // menú de dispositivos de desktop no se muestra con devices vacíos.
  final ValueNotifier<AudioDevice> _audioDevice = ValueNotifier(
    AudioDevice.auto(),
  );

  final ValueNotifier<List<AudioDevice>> _audioDevices = ValueNotifier(
    const <AudioDevice>[],
  );

  final _bufferingController = StreamController<bool>.broadcast();
  final _completedController = StreamController<bool>.broadcast();

  // El stream de errores se mantiene vacío: just_audio lanza excepciones
  // desde setAudioSource/play (capturadas por PlayerService).
  final _errorController = StreamController<String>.broadcast();

  final List<StreamSubscription> _subs = [];

  JustAudioBackend() {
    unawaited(_configureSession());
    _subs.addAll([
      // buffering derivado del estado: preparando la fuente o rebufando.
      _player.playerStateStream.listen((state) {
        final loading =
            state.processingState == ProcessingState.loading ||
            state.processingState == ProcessingState.buffering;
        _bufferingController.add(loading);
      }),
      // Errores: just_audio los lanza como excepciones desde setAudioSource/
      // play → los captura PlayerService (fallback a la siguiente pista). El
      // stream queda vacío para mantener la API del backend.
      _player.processingStateStream.listen((state) {
        if (state == ProcessingState.completed) {
          _completedController.add(true);
        }
      }),
    ]);
  }

  Future<void> _configureSession() async {
    try {
      final session = await AudioSession.instance;
      await session.configure(const AudioSessionConfiguration.music());
    } catch (_) {
      // Best-effort: sin sesión de audio la app sigue reproduciendo.
    }
  }

  @override
  Stream<Duration> get positionStream => _player.positionStream;

  @override
  Stream<Duration?> get durationStream => _player.durationStream;

  @override
  Stream<bool> get playingStream => _player.playingStream;

  @override
  Stream<bool> get bufferingStream => _bufferingController.stream;

  @override
  Stream<String> get errorStream => _errorController.stream;

  @override
  Stream<bool> get completedStream => _completedController.stream;

  @override
  bool get isPlaying => _player.playing;

  @override
  Stream<double> get volumeStream => _player.volumeStream;

  @override
  ValueListenable<AudioDevice> get audioDevice => _audioDevice;

  @override
  ValueListenable<List<AudioDevice>> get audioDevices => _audioDevices;

  @override
  Future<void> open(String uri, {bool play = true}) async {
    // setAudioSource NO reproduce por sí solo: el arranque lo hace play().
    await _player.setAudioSource(AudioSource.uri(Uri.parse(uri)));
    _equalizerReady = true;
    unawaited(_applyEqualizer());
    if (play) {
      // CRÍTICO: NO esperar `play()`. just_audio publica `playing=true`
      // SÍNCRONAMENTE (antes de sus awaits internos), pero su Future puede
      // NO completar nunca: en ciertos estados de activación de la sesión el
      // playCompleter interno queda sin resolver. Si `open()` lo esperara,
      // el `_publishTrack` de PlayerService nunca correría → la UI quedaba
      // en loading con la pista sonando y el acento caía a negro (bug
      // reportado: botón de play congelado + background del color anterior
      // o negro al cambiar de canción). Se dispara sin esperar: el estado
      // llega por playingStream y la pista se publica ya.
      unawaited(
        _player.play().catchError((Object e) {
          // Error de arranque: lo reporta el stream de errores del backend.
          _errorController.add('No se pudo iniciar la reproducción: $e');
        }),
      );
    }
  }

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> play() {
    // Misma razón que en `open()`: el Future de just_audio puede NO completar
    // nunca (activación de sesión / playCompleter sin resolver). El toggle y
    // el handler no deben quedarse colgados esperándolo; playing=true ya se
    // emite SÍNCRONAMENTE antes de cualquier await interno de play().
    unawaited(
      _player.play().catchError((Object e) {
        _errorController.add('No se pudo iniciar la reproducción: $e');
      }),
    );
    return Future.value();
  }

  @override
  Future<void> seek(Duration position) => _player.seek(position);

  @override
  Future<void> stop() => _player.stop();

  @override
  Future<void> setVolume(double volume) {
    return _player.setVolume(volume.clamp(0.0, 1.0));
  }

  @override
  Future<void> setAudioDevice(AudioDevice device) async {
    // El enrutado de salida en Android es automático (ExoPlayer).
  }

  @override
  Future<void> setEqualizer({
    required bool enabled,
    required List<double> gains,
  }) async {
    _equalizerEnabled = enabled;
    _equalizerGains = List<double>.of(gains);
    if (!_equalizerReady) return;
    await _applyEqualizer();
  }

  Future<void> _applyEqualizer() async {
    final generation = ++_equalizerGeneration;
    final enabled = _equalizerEnabled;
    final gains = List<double>.of(_equalizerGains);
    try {
      final parameters = await _equalizer.parameters;
      if (generation != _equalizerGeneration) return;
      await _equalizer.setEnabled(enabled);
      for (final band in parameters.bands) {
        final target = equalizerGainAtFrequency(gains, band.centerFrequency)
            .clamp(parameters.minDecibels, parameters.maxDecibels)
            .toDouble();
        await band.setGain(target);
      }
    } catch (_) {
      // Best-effort: el ecualizador nativo puede no estar disponible.
    }
  }

  @override
  Future<void> dispose() async {
    for (final s in _subs) {
      await s.cancel();
    }
    await _bufferingController.close();
    await _errorController.close();
    await _completedController.close();
    _audioDevice.dispose();
    _audioDevices.dispose();
    await _player.dispose();
  }
}
