import 'package:material_ui/material_ui.dart';

import '../models.dart';
import '../theme.dart';
import '../widgets/admin_badge.dart';
import '../widgets/remove_player_button.dart';

class LeaderboardScreen extends StatefulWidget {
  const LeaderboardScreen({
    super.key,
    required this.game,
    required this.players,
    required this.myUid,
    required this.isAdmin,
    required this.onNewGame,
    required this.onSignOut,
    this.onRemovePlayer,
  });

  final Game game;
  final List<Player> players;
  final String myUid;
  final bool isAdmin;
  final Future<void> Function() onNewGame;
  final VoidCallback onSignOut;

  /// Admin only: removes a player from the final leaderboard.
  final RemovePlayer? onRemovePlayer;

  @override
  State<LeaderboardScreen> createState() => _LeaderboardScreenState();
}

class _LeaderboardScreenState extends State<LeaderboardScreen> {
  bool _busy = false;

  static const _medals = [Color(0xFFFFD54F), Color(0xFFCFD8DC), Color(0xFFD7965B)];

  Future<void> _newGame() async {
    setState(() => _busy = true);
    try {
      await widget.onNewGame();
    } catch (e) {
      showMessage('Could not start a new game: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final standings = standingsFor(widget.game, widget.players);

    return Scaffold(
      body: SafeArea(
        child: Stack(
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (widget.isAdmin) const Center(child: AdminBadge()),
                      const SizedBox(height: 12),
                      Text('Game Over',
                          textAlign: TextAlign.center,
                          style: text.displayMedium?.copyWith(fontWeight: FontWeight.w900)),
                      const SizedBox(height: 8),
                      Text(
                        'Total rounds played: ${widget.game.roundsPlayed}',
                        textAlign: TextAlign.center,
                        style: text.titleLarge?.copyWith(color: AppColors.muted),
                      ),
                      const SizedBox(height: 24),
                      Expanded(
                        child: Card(
                          child: standings.isEmpty
                              ? const Center(child: Text('No players joined this game.'))
                              : ListView.separated(
                                  padding: const EdgeInsets.symmetric(vertical: 8),
                                  itemCount: standings.length,
                                  separatorBuilder: (_, _) => const Divider(height: 1),
                                  itemBuilder: (context, i) {
                                    final s = standings[i];
                                    final isMe = s.player.uid == widget.myUid;
                                    final medal = s.rank <= 3 ? _medals[s.rank - 1] : null;
                                    return ListTile(
                                      leading: CircleAvatar(
                                        backgroundColor:
                                            medal ?? Colors.white.withValues(alpha: 0.08),
                                        foregroundColor: medal != null ? Colors.black : null,
                                        child: Text('${s.rank}',
                                            style: const TextStyle(fontWeight: FontWeight.bold)),
                                      ),
                                      title: Text(
                                        isMe ? '${s.player.name} (you)' : s.player.name,
                                        style: TextStyle(
                                          fontWeight: isMe ? FontWeight.bold : FontWeight.normal,
                                        ),
                                      ),
                                      trailing: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Text(
                                            '${s.score} / ${widget.game.roundsPlayed}',
                                            style: text.titleMedium
                                                ?.copyWith(fontWeight: FontWeight.bold),
                                          ),
                                          if (widget.onRemovePlayer case final remove?) ...[
                                            const SizedBox(width: 8),
                                            RemovePlayerButton(player: s.player, onRemove: remove),
                                          ],
                                        ],
                                      ),
                                    );
                                  },
                                ),
                        ),
                      ),
                      const SizedBox(height: 20),
                      if (widget.isAdmin)
                        SizedBox(
                          height: 52,
                          child: FilledButton.icon(
                            onPressed: _busy ? null : _newGame,
                            icon: const Icon(Icons.replay_rounded),
                            label: const Text('Start New Game', style: TextStyle(fontSize: 18)),
                          ),
                        )
                      else
                        Text(
                          'Waiting for the admin to start a new game…',
                          textAlign: TextAlign.center,
                          style: text.bodyLarge?.copyWith(color: AppColors.muted),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            Positioned(
              top: 8,
              right: 8,
              child: IconButton(
                tooltip: widget.isAdmin ? 'Sign out' : 'Leave',
                onPressed: widget.onSignOut,
                icon: const Icon(Icons.logout_rounded),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
