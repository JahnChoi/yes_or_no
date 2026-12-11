import 'package:material_ui/material_ui.dart';

import '../services/sounds/sounds.dart';
import '../theme.dart';

/// Speaker icon that opens two sliders: one for the round music and one for
/// the sound effects. Sliding one to 0 mutes it; both at 0 is silence.
class VolumeButton extends StatefulWidget {
  const VolumeButton({super.key, required this.sounds});

  final SoundPlayer sounds;

  @override
  State<VolumeButton> createState() => _VolumeButtonState();
}

class _VolumeButtonState extends State<VolumeButton> {
  /// What each mute button turns its sound back up to: the level it had when
  /// it was muted or when a drag down to 0 began.
  double _lastMusic = 0.8;
  double _lastEffects = 0.8;

  static IconData _speaker(double v) => v == 0
      ? Icons.volume_off_rounded
      : v < 0.5
          ? Icons.volume_down_rounded
          : Icons.volume_up_rounded;

  @override
  Widget build(BuildContext context) {
    final s = widget.sounds;
    return ListenableBuilder(
      listenable: Listenable.merge([s.musicVolume, s.effectsVolume]),
      builder: (context, _) {
        final music = s.musicVolume.value;
        final effects = s.effectsVolume.value;
        return MenuAnchor(
          alignmentOffset: const Offset(-240, 4),
          menuChildren: [
            SizedBox(
              width: 280,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 12, 4),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _VolumeRow(
                      label: 'Round music',
                      value: music,
                      icon: music == 0 ? Icons.music_off_rounded : Icons.music_note_rounded,
                      onChangeStart: (v) => _lastMusic = v > 0 ? v : _lastMusic,
                      onChanged: s.setMusicVolume,
                      onToggleMute: () {
                        if (music > 0) _lastMusic = music;
                        s.setMusicVolume(music == 0 ? _lastMusic : 0);
                      },
                    ),
                    const SizedBox(height: 8),
                    _VolumeRow(
                      label: 'Sound effects',
                      value: effects,
                      icon: _speaker(effects),
                      onChangeStart: (v) => _lastEffects = v > 0 ? v : _lastEffects,
                      onChanged: s.setEffectsVolume,
                      onToggleMute: () {
                        if (effects > 0) _lastEffects = effects;
                        s.setEffectsVolume(effects == 0 ? _lastEffects : 0);
                      },
                    ),
                  ],
                ),
              ),
            ),
          ],
          builder: (context, menu, _) => IconButton(
            tooltip: 'Music and sound volume',
            icon: Icon(_speaker(music > effects ? music : effects)),
            onPressed: () => menu.isOpen ? menu.close() : menu.open(),
          ),
        );
      },
    );
  }
}

/// A labeled slider with a mute button and the level in percent.
class _VolumeRow extends StatelessWidget {
  const _VolumeRow({
    required this.label,
    required this.value,
    required this.icon,
    required this.onChangeStart,
    required this.onChanged,
    required this.onToggleMute,
  });

  final String label;
  final double value;
  final IconData icon;
  final ValueChanged<double> onChangeStart;
  final ValueChanged<double> onChanged;
  final VoidCallback onToggleMute;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final percent = '${(value * 100).round()}%';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Text(label, style: text.labelLarge),
            const Spacer(),
            Text(
              value == 0 ? 'Off' : percent,
              style: text.labelMedium?.copyWith(color: AppColors.muted),
            ),
          ],
        ),
        Row(
          children: [
            IconButton(
              tooltip: '${value == 0 ? 'Unmute' : 'Mute'} ${label.toLowerCase()}',
              icon: Icon(icon),
              onPressed: onToggleMute,
            ),
            Expanded(
              child: Slider(
                value: value,
                divisions: 20,
                label: percent,
                semanticFormatterCallback: (v) => '$label ${(v * 100).round()}%',
                onChangeStart: onChangeStart,
                onChanged: onChanged,
              ),
            ),
          ],
        ),
      ],
    );
  }
}
