import 'package:material_ui/material_ui.dart';

import '../models.dart';
import '../theme.dart';

typedef RemovePlayer = Future<void> Function(Player player);

/// Admin-only control that removes a player (e.g. one who closed their tab)
/// after a confirmation.
class RemovePlayerButton extends StatelessWidget {
  const RemovePlayerButton({super.key, required this.player, required this.onRemove});

  final Player player;
  final RemovePlayer onRemove;

  Future<void> _confirm(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Remove ${player.name}?'),
        content: const Text('They will be taken off the scoreboard and leaderboard, '
            'and their score will be lost.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            style: FilledButton.styleFrom(backgroundColor: AppColors.no),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await onRemove(player);
    } catch (e) {
      showMessage('Could not remove ${player.name}: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: 'Remove ${player.name}',
      onPressed: () => _confirm(context),
      icon: const Icon(Icons.person_remove_outlined, size: 18),
      color: AppColors.muted,
      visualDensity: VisualDensity.compact,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints.tightFor(width: 32, height: 32),
    );
  }
}
