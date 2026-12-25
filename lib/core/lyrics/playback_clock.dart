import 'dart:math' as math;

import 'package:flutter/foundation.dart';

class PlaybackClock extends ChangeNotifier {
  static const Duration driftTimeConstant = Duration(milliseconds: 250);
  static const Duration jumpThreshold = Duration(milliseconds: 500);

  PlaybackClock({DateTime Function()? now}) : _now = now ?? DateTime.now {
    _anchorAt = _now();
  }

  final DateTime Function() _now;
  late DateTime _anchorAt;
  Duration _anchorPosition = Duration.zero;
  Duration _error = Duration.zero;
  bool _playing = false;

  bool get isPlaying => _playing;

  Duration get value => valueAt(_now());

  Duration valueAt(DateTime now) {
    if (!_playing) return _anchorPosition;
    final elapsed = now.difference(_anchorAt);
    if (elapsed <= Duration.zero) return _anchorPosition;
    final elapsedMs = elapsed.inMicroseconds / 1000.0;
    final tauMs = driftTimeConstant.inMicroseconds / 1000.0;
    final factor = 1.0 - math.exp(-elapsedMs / tauMs);
    final correctionUs = (_error.inMicroseconds * factor).round();
    return _anchorPosition + elapsed + Duration(microseconds: correctionUs);
  }

  void onPosition(Duration position) {
    final now = _now();
    if (!_playing) {
      _anchorPosition = position;
      _anchorAt = now;
      _error = Duration.zero;
      notifyListeners();
      return;
    }
    final current = valueAt(now);
    final drift = position - current;
    if (drift.abs() > jumpThreshold) {
      _anchorPosition = position;
      _anchorAt = now;
      _error = Duration.zero;
      notifyListeners();
      return;
    }
    _anchorPosition = current;
    _anchorAt = now;
    _error = drift;
    // Mientras suena, las vistas visibles muestrean el reloj con su ticker;
    // no hace falta despertar a las ocultas por cada muestra pequeña.
  }

  void setPlaying(bool playing, {Duration? position}) {
    final now = _now();
    if (playing) {
      if (_playing) return;
      final pos = position ?? valueAt(now);
      _anchorPosition = pos;
      _anchorAt = now;
      _error = Duration.zero;
      _playing = true;
      notifyListeners();
      return;
    }
    if (!_playing && position == null) return;
    final pos = position ?? (_playing ? valueAt(now) : _anchorPosition);
    _playing = false;
    _anchorPosition = pos;
    _anchorAt = now;
    _error = Duration.zero;
    notifyListeners();
  }
}
