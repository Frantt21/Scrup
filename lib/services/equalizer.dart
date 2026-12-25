import 'dart:math' as math;

import 'package:flutter/foundation.dart';

/// Frecuencias centrales (Hz) del ecualizador gráfico de 10 bandas.
const List<double> kEqualizerFrequencies = <double>[
  31,
  62,
  125,
  250,
  500,
  1000,
  2000,
  4000,
  8000,
  16000,
];

const int kEqualizerBandCount = 10;
const double kEqualizerMinGain = -12.0;
const double kEqualizerMaxGain = 12.0;

const List<double> kEqualizerFlatGains = <double>[
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
];

enum EqualizerPreset { flat, rock, pop, jazz, bass, treble, vocal, classical }

extension EqualizerPresetGains on EqualizerPreset {
  List<double> get gains => switch (this) {
    EqualizerPreset.flat => kEqualizerFlatGains,
    EqualizerPreset.rock => const <double>[4, 3, 2, 0, -1, 0, 2, 4, 5, 5],
    EqualizerPreset.pop => const <double>[-1, 0, 2, 4, 4, 2, 0, -1, -1, -1],
    EqualizerPreset.jazz => const <double>[4, 3, 1, 2, -1, -1, 0, 2, 3, 4],
    EqualizerPreset.bass => const <double>[8, 7, 5, 3, 1, 0, 0, 0, 0, 0],
    EqualizerPreset.treble => const <double>[0, 0, 0, 0, 0, 1, 2, 4, 6, 8],
    EqualizerPreset.vocal => const <double>[-2, -1, 0, 2, 4, 4, 3, 1, 0, -1],
    EqualizerPreset.classical => const <double>[
      5,
      4,
      3,
      2,
      -1,
      -1,
      0,
      1,
      2,
      3,
    ],
  };
}

List<double> normalizeEqualizerGains(Iterable<num> values) {
  final result = List<double>.of(kEqualizerFlatGains);
  var i = 0;
  for (final value in values) {
    if (i >= kEqualizerBandCount) break;
    result[i] = value.toDouble().clamp(kEqualizerMinGain, kEqualizerMaxGain);
    i++;
  }
  return result;
}

@immutable
class EqualizerSettings {
  final bool enabled;
  final List<double> gains;

  const EqualizerSettings({required this.enabled, required this.gains});

  static const EqualizerSettings flat = EqualizerSettings(
    enabled: false,
    gains: kEqualizerFlatGains,
  );

  EqualizerSettings copyWith({bool? enabled, List<double>? gains}) =>
      EqualizerSettings(
        enabled: enabled ?? this.enabled,
        gains: gains ?? this.gains,
      );

  @override
  bool operator ==(Object other) =>
      other is EqualizerSettings &&
      other.enabled == enabled &&
      listEquals(other.gains, gains);

  @override
  int get hashCode => Object.hash(enabled, Object.hashAll(gains));
}

EqualizerPreset? equalizerPresetFor(List<double> gains) {
  for (final preset in EqualizerPreset.values) {
    final presetGains = preset.gains;
    if (presetGains.length != gains.length) continue;
    var matches = true;
    for (var i = 0; i < gains.length; i++) {
      if ((gains[i] - presetGains[i]).abs() > 0.05) {
        matches = false;
        break;
      }
    }
    if (matches) return preset;
  }
  return null;
}

/// Interpola la curva objetivo (10 bandas) en [frequencyHz], en escala
/// logarítmica. Así el ecualizador de Android (cuyo número de bandas depende
/// del dispositivo) recibe una curva equivalente a la del escritorio.
double equalizerGainAtFrequency(List<double> gains, double frequencyHz) {
  if (gains.isEmpty) return 0;
  final normalized = normalizeEqualizerGains(gains);
  final f = frequencyHz.clamp(
    kEqualizerFrequencies.first,
    kEqualizerFrequencies.last,
  );
  for (var i = 0; i < kEqualizerFrequencies.length - 1; i++) {
    final f0 = kEqualizerFrequencies[i];
    final f1 = kEqualizerFrequencies[i + 1];
    if (f <= f1) {
      final t =
          (math.log(f / f0) / math.log(f1 / f0)).clamp(0.0, 1.0);
      return normalized[i] + (normalized[i + 1] - normalized[i]) * t;
    }
  }
  return normalized.last;
}

/// Cadena de filtros para el `af` de libmpv (mpv acepta los filtros de
/// libavfilter directamente). Las bandas planas se omiten.
String buildMpvEqualizerFilter(List<double> gains) {
  final normalized = normalizeEqualizerGains(gains);
  final filters = <String>[];
  for (var i = 0; i < kEqualizerFrequencies.length; i++) {
    final gain = normalized[i];
    if (gain.abs() < 0.05) continue;
    final freq = kEqualizerFrequencies[i].round();
    filters.add(
      'equalizer=f=$freq:t=q:w=1:g=${gain.toStringAsFixed(2)}',
    );
  }
  return filters.join(',');
}
