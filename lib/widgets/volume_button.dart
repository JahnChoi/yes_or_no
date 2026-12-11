import 'package:material_ui/material_ui.dart';

import '../services/sounds/sounds.dart';

/// Speaker icon that opens a slider for the music and sound-effects volume.
/// Sliding to 0 mutes everything.
class VolumeButton extends StatelessWidget {
  const VolumeButton({super.key, required this.sounds});

  final SoundPlayer sounds;

  static IconData _icon(double v) => v == 0
      ? Icons.volume_off_rounded
      : v < 0.5
          ? Icons.volume_down_rounded
          : Icons.volume_up_rounded;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<double>(
      valueListenable: sounds.volume,
      builder: (context, v, _) => MenuAnchor(
        alignmentOffset: const Offset(-200, 4),
        menuChildren: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
            child: SizedBox(
              width: 240,
              child: ValueListenableBuilder<double>(
                valueListenable: sounds.volume,
                builder: (context, v, _) => Row(
                  children: [
                    IconButton(
                      tooltip: v == 0 ? 'Unmute' : 'Mute',
                      icon: Icon(_icon(v)),
                      onPressed: () => sounds.setVolume(v == 0 ? 0.8 : 0),
                    ),
                    Expanded(
                      child: Slider(
                        value: v,
                        divisions: 20,
                        label: '${(v * 100).round()}%',
                        semanticFormatterCallback: (v) => 'Volume ${(v * 100).round()}%',
                        onChanged: sounds.setVolume,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
        builder: (context, menu, _) => IconButton(
          tooltip: 'Music and sound volume',
          icon: Icon(_icon(v)),
          onPressed: () => menu.isOpen ? menu.close() : menu.open(),
        ),
      ),
    );
  }
}
