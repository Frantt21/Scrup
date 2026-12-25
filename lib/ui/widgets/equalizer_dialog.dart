import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../l10n/generated/app_localizations.dart';
import '../../services/equalizer.dart';
import '../../services/player_service.dart';

Future<void> showEqualizerDialog(BuildContext context) {
  return showDialog<void>(
    context: context,
    builder: (_) => const EqualizerDialog(),
  );
}

class EqualizerDialog extends StatelessWidget {
  const EqualizerDialog({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final player = context.read<PlayerService>();
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final accent = colors.primary;
    final muted = colors.onSurfaceVariant;

    return Dialog(
      backgroundColor: colors.surfaceContainerHigh,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 520,
          maxHeight: MediaQuery.sizeOf(context).height - 80,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Icon(Icons.graphic_eq_rounded, color: accent, size: 22),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      l10n.equalizer,
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded, size: 20),
                    tooltip: l10n.close,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints.tightFor(
                      width: 32,
                      height: 32,
                    ),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              ValueListenableBuilder<EqualizerSettings>(
                valueListenable: player.equalizer,
                builder: (context, state, _) {
                  final enabled = state.enabled;
                  final gains = normalizeEqualizerGains(state.gains);
                  final activePreset = equalizerPresetFor(gains);
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              l10n.equalizerEnable,
                              style: theme.textTheme.bodyMedium,
                            ),
                          ),
                          Switch(
                            value: enabled,
                            onChanged: (v) => player.setEqualizerEnabled(v),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          l10n.equalizerPreset,
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: muted,
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      SizedBox(
                        width: double.infinity,
                        child: Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            for (final preset in EqualizerPreset.values)
                              ChoiceChip(
                                label: Text(_presetLabel(l10n, preset)),
                                selected: activePreset == preset,
                                showCheckmark: false,
                                visualDensity: VisualDensity.compact,
                                labelStyle: theme.textTheme.labelSmall
                                    ?.copyWith(
                                      color: activePreset == preset
                                          ? accent
                                          : muted,
                                    ),
                                selectedColor: accent.withValues(alpha: 0.18),
                                side: BorderSide(
                                  color: activePreset == preset
                                      ? accent.withValues(alpha: 0.7)
                                      : colors.outlineVariant.withValues(
                                          alpha: 0.4,
                                        ),
                                ),
                                onSelected: (_) =>
                                    player.setEqualizerPreset(preset),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                      SizedBox(
                        height: 192,
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (var i = 0; i < kEqualizerBandCount; i++)
                              Expanded(
                                child: Column(
                                  children: [
                                    Text(
                                      _gainLabel(gains[i]),
                                      style: theme.textTheme.labelSmall
                                          ?.copyWith(
                                            color: enabled ? accent : muted,
                                          ),
                                    ),
                                    const SizedBox(height: 4),
                                    Expanded(
                                      child: RotatedBox(
                                        quarterTurns: 3,
                                        child: SliderTheme(
                                          data: SliderTheme.of(context)
                                              .copyWith(
                                                trackHeight: 4,
                                                thumbShape:
                                                    const RoundSliderThumbShape(
                                                      enabledThumbRadius: 6,
                                                      disabledThumbRadius: 5,
                                                    ),
                                                overlayShape:
                                                    const RoundSliderOverlayShape(
                                                      overlayRadius: 14,
                                                    ),
                                                activeTrackColor: accent,
                                                inactiveTrackColor: muted
                                                    .withValues(alpha: 0.25),
                                                thumbColor: accent,
                                                disabledActiveTrackColor: muted
                                                    .withValues(alpha: 0.35),
                                                disabledInactiveTrackColor: muted
                                                    .withValues(alpha: 0.15),
                                                disabledThumbColor: muted
                                                    .withValues(alpha: 0.5),
                                                showValueIndicator:
                                                    ShowValueIndicator.never,
                                              ),
                                          child: Slider(
                                            value: gains[i],
                                            min: kEqualizerMinGain,
                                            max: kEqualizerMaxGain,
                                            divisions: 24,
                                            onChanged: enabled
                                                ? (v) => player
                                                      .setEqualizerBandGain(
                                                        i,
                                                        v,
                                                      )
                                                : null,
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      _formatFrequency(
                                        kEqualizerFrequencies[i],
                                      ),
                                      style: theme.textTheme.labelSmall
                                          ?.copyWith(
                                            color: muted,
                                            fontSize: 10,
                                          ),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        l10n.equalizerHint,
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: muted,
                        ),
                      ),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

String _presetLabel(AppLocalizations l10n, EqualizerPreset preset) =>
    switch (preset) {
      EqualizerPreset.flat => l10n.equalizerPresetFlat,
      EqualizerPreset.rock => l10n.equalizerPresetRock,
      EqualizerPreset.pop => l10n.equalizerPresetPop,
      EqualizerPreset.jazz => l10n.equalizerPresetJazz,
      EqualizerPreset.bass => l10n.equalizerPresetBass,
      EqualizerPreset.treble => l10n.equalizerPresetTreble,
      EqualizerPreset.vocal => l10n.equalizerPresetVocal,
      EqualizerPreset.classical => l10n.equalizerPresetClassical,
    };

String _formatFrequency(double hz) {
  if (hz >= 1000) {
    final k = hz / 1000;
    return k == k.roundToDouble()
        ? '${k.round()}k'
        : '${k.toStringAsFixed(1)}k';
  }
  return hz.round().toString();
}

String _gainLabel(double gain) {
  final rounded = gain.round();
  return rounded > 0 ? '+$rounded' : '$rounded';
}
