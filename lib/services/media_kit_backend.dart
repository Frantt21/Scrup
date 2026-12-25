import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart';

import 'audio_backend.dart';
import 'audio_spectrum.dart';
import 'equalizer.dart';

/// Audio backend on media_kit (libmpv): used on desktop/flatpak. It is the original implementation extracted from [PlayerService]; the queue/accent/UI logic does not change.
class MediaKitBackend implements AudioBackend, AudioSpectrumSource {
  final Player _player = Player();

  final ValueNotifier<AudioDevice> _audioDevice = ValueNotifier(
    AudioDevice.auto(),
  );

  final ValueNotifier<List<AudioDevice>> _audioDevices = ValueNotifier(
    const <AudioDevice>[],
  );

  final List<StreamSubscription> _subs = [];

  String? _currentUri;
  Duration _position = Duration.zero;
  bool _playingState = false;
  bool _spectrumWanted = false;
  bool _equalizerEnabled = false;
  List<double> _equalizerGains = List<double>.of(kEqualizerFlatGains);
  late final FfmpegSpectrumDecoder _decoder = FfmpegSpectrumDecoder(
    onBands: (bands) {
      if (!_spectrumCtrl.isClosed && _spectrumWanted) {
        _spectrumCtrl.add(bands);
      }
    },
    onStopped: _emitSilence,
  );
  late final StreamController<List<double>> _spectrumCtrl =
      StreamController<List<double>>.broadcast(
        onListen: _onSpectrumListen,
        onCancel: _onSpectrumCancel,
      );

  MediaKitBackend() {
    // Low-latency network demuxer: start playback as soon as ~1s of media is
    // buffered instead of mpv's default fill-ahead (local files are instant
    // anyway; this only affects remote streams).
    unawaited(() async {
      try {
        final native = _player.platform as dynamic;
        await native.setProperty('cache-pause', 'no');
        await native.setProperty('demuxer-readahead-secs', '1');
        await native.setProperty('demuxer-max-bytes', '1048576');
      } catch (_) {}
    }());
    _subs.addAll([
      _player.stream.audioDevice.listen((d) => _audioDevice.value = d),
      _player.stream.audioDevices.listen((d) => _audioDevices.value = d),
      _player.stream.position.listen((p) {
        _position = p;
      }),
      _player.stream.playing.listen((p) {
        _playingState = p;
        _syncSpectrum();
      }),
    ]);
    _audioDevice.value = _player.state.audioDevice;
    _audioDevices.value = _player.state.audioDevices;
  }

  @override
  Stream<Duration> get positionStream => _player.stream.position;

  @override
  Stream<Duration?> get durationStream => _player.stream.duration;

  @override
  Stream<bool> get playingStream => _player.stream.playing;

  @override
  Stream<bool> get bufferingStream => _player.stream.buffering;

  @override
  Stream<String> get errorStream => _player.stream.error;

  @override
  Stream<bool> get completedStream => _player.stream.completed;

  @override
  bool get isPlaying => _player.state.playing;

  @override
  Stream<double> get volumeStream =>
      _player.stream.volume.map((v) => (v / 100.0).clamp(0.0, 1.0));

  @override
  ValueListenable<AudioDevice> get audioDevice => _audioDevice;

  @override
  ValueListenable<List<AudioDevice>> get audioDevices => _audioDevices;

  @override
  Stream<List<double>> get spectrumStream => _spectrumCtrl.stream;

  void _onSpectrumListen() {
    _spectrumWanted = true;
    _playingState = _player.state.playing;
    _syncSpectrum(restart: true);
  }

  void _onSpectrumCancel() {
    _spectrumWanted = false;
    unawaited(_decoder.stop());
  }

  void _emitSilence() {
    if (_spectrumWanted && !_spectrumCtrl.isClosed) {
      _spectrumCtrl.add(List<double>.filled(kSpectrumBands, 0));
    }
  }

  void _syncSpectrum({bool restart = false}) {
    if (!_spectrumWanted) {
      unawaited(_decoder.stop());
      return;
    }
    final uri = _currentUri;
    if (_playingState && uri != null) {
      if (restart || !_decoder.isRunning) {
        unawaited(_decoder.start(uri, _position));
      }
    } else {
      if (restart || _decoder.isRunning) {
        unawaited(_decoder.stop());
      }
      _emitSilence();
    }
  }

  @override
  Future<void> open(String uri, {bool play = true}) async {
    _currentUri = uri;
    _position = Duration.zero;
    await _decoder.stop();
    await _player.open(Media(uri), play: play);
    _playingState = _player.state.playing;
    _position = _player.state.position;
    _syncSpectrum(restart: true);
  }

  @override
  Future<void> pause() async {
    await _player.pause();
    _playingState = false;
    _syncSpectrum();
  }

  @override
  Future<void> play() async {
    await _player.play();
    _playingState = _player.state.playing;
    _syncSpectrum();
  }

  @override
  Future<void> seek(Duration position) async {
    _position = position;
    await _player.seek(position);
    if (_spectrumWanted && _playingState) {
      _syncSpectrum(restart: true);
    }
  }

  @override
  Future<void> stop() async {
    await _player.stop();
    _playingState = false;
    _syncSpectrum();
  }

  @override
  Future<void> setVolume(double volume) {
    return _player.setVolume((volume.clamp(0.0, 1.0) * 100).toDouble());
  }

  @override
  Future<void> setAudioDevice(AudioDevice device) {
    return _player.setAudioDevice(device);
  }

  @override
  Future<void> setEqualizer({
    required bool enabled,
    required List<double> gains,
  }) async {
    _equalizerEnabled = enabled;
    _equalizerGains = List<double>.of(gains);
    await _applyEqualizer();
  }

  Future<void> _applyEqualizer() async {
    final filter = _equalizerEnabled
        ? buildMpvEqualizerFilter(_equalizerGains)
        : '';
    try {
      final native = _player.platform as dynamic;
      await native.setProperty('af', filter);
    } catch (_) {}
  }

  @override
  Future<void> dispose() async {
    _spectrumWanted = false;
    await _decoder.dispose();
    await _spectrumCtrl.close();
    for (final s in _subs) {
      await s.cancel();
    }
    _audioDevice.dispose();
    _audioDevices.dispose();
    await _player.dispose();
  }
}
