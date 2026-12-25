import 'dart:math' as math;

const int kWordSyncOffsetMs = 150;
const double kSweepRatio = 1.6;
const double kSweepLead = 0.1;
const double kSweepStartFrom = -0.2;
const double kSweepStartTo = 1.4;
const double kSweepEndFrom = -0.1;
const double kSweepEndTo = 1.5;

class WordSweepLook {
  final double progress;
  final double rampStart;
  final double rampEnd;

  const WordSweepLook({
    required this.progress,
    required this.rampStart,
    required this.rampEnd,
  });
}

WordSweepLook wordSweepLook({
  required int currentMs,
  required int startMs,
  required int endMs,
}) {
  final duration = math.max(1, endMs - startMs).toDouble();
  final elapsed = (currentMs + kWordSyncOffsetMs - startMs).toDouble();
  final sweepDuration = duration * kSweepRatio;
  final progress = sweepDuration <= 0
      ? 1.0
      : ((elapsed + duration * kSweepLead) / sweepDuration).clamp(0.0, 1.0);
  return WordSweepLook(
    progress: progress.toDouble(),
    rampStart: kSweepStartFrom + (kSweepStartTo - kSweepStartFrom) * progress,
    rampEnd: kSweepEndFrom + (kSweepEndTo - kSweepEndFrom) * progress,
  );
}
