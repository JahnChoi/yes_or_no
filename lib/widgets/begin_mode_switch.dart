import 'package:material_ui/material_ui.dart';

import '../theme.dart';

/// Admin setting: make every round wait for a "Begin Round" click.
/// Changes apply from the next round.
class BeginModeSwitch extends StatelessWidget {
  const BeginModeSwitch({super.key, required this.value, required this.onChanged});

  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'When on, each round starts only after you click Begin Round. '
          'Changes take effect next round.',
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Switch(
            value: value,
            onChanged: onChanged == null
                ? null
                : (v) {
                    onChanged!(v);
                    showMessage(v
                        ? 'Begin each round: ON — takes effect next round.'
                        : 'Begin each round: OFF — takes effect next round.');
                  },
            activeTrackColor: AppColors.admin,
          ),
          const SizedBox(width: 6),
          const Text('Begin each round'),
        ],
      ),
    );
  }
}
