import 'package:material_ui/material_ui.dart';

import '../models.dart';
import '../theme.dart';
import '../widgets/admin_badge.dart';
import '../widgets/begin_mode_switch.dart';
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
    this.beginEachRound = false,
    this.onBeginEachRoundChanged,
  });

  final Game game;
  final List<Player> players;
  final String myUid;
  final bool isAdmin;
  final Future<void> Function() onNewGame;
  final VoidCallback onSignOut;

  /// Admin only: removes a player from the final leaderboard.
  final RemovePlayer? onRemovePlayer;

  /// Admin only: the begin-each-round setting for the next game.
  final bool beginEachRound;
  final ValueChanged<bool>? onBeginEachRoundChanged;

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
                constraints: const BoxConstraints(maxWidth: 680),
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
                                    return ExpansionTile(
                                      key: PageStorageKey(s.player.uid),
                                      shape: const Border(),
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
                                      subtitle: Text(
                                        'Avg ${s.avgMs == null ? '—' : formatSeconds(s.avgMs!)}'
                                        '  ·  ${s.unanswered} unanswered'
                                        '  ·  ${s.totalChanges} answer change'
                                        '${s.totalChanges == 1 ? '' : 's'}',
                                        style: text.bodySmall?.copyWith(color: AppColors.muted),
                                      ),
                                      trailing: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Column(
                                            mainAxisAlignment: MainAxisAlignment.center,
                                            crossAxisAlignment: CrossAxisAlignment.end,
                                            children: [
                                              Text(
                                                '${s.score} / ${widget.game.roundsPlayed}',
                                                style: text.titleMedium
                                                    ?.copyWith(fontWeight: FontWeight.bold),
                                              ),
                                              Text('correct',
                                                  style: text.bodySmall
                                                      ?.copyWith(color: AppColors.muted)),
                                            ],
                                          ),
                                          if (widget.onRemovePlayer case final remove?) ...[
                                            const SizedBox(width: 8),
                                            RemovePlayerButton(player: s.player, onRemove: remove),
                                          ],
                                          const SizedBox(width: 4),
                                          const Icon(Icons.expand_more_rounded),
                                        ],
                                      ),
                                      childrenPadding: const EdgeInsets.fromLTRB(72, 0, 16, 12),
                                      children: [
                                        if (s.rounds.isEmpty)
                                          Text('No rounds played yet.',
                                              style: text.bodySmall
                                                  ?.copyWith(color: AppColors.muted)),
                                        for (final r in s.rounds) _RoundRow(result: r),
                                      ],
                                    );
                                  },
                                ),
                        ),
                      ),
                      const SizedBox(height: 20),
                      if (widget.isAdmin) ...[
                        Center(
                          child: BeginModeSwitch(
                            value: widget.beginEachRound,
                            onChanged: widget.onBeginEachRoundChanged,
                          ),
                        ),
                        const SizedBox(height: 8),
                        SizedBox(
                          height: 52,
                          child: FilledButton.icon(
                            onPressed: _busy ? null : _newGame,
                            icon: const Icon(Icons.replay_rounded),
                            label: const Text('Start New Game', style: TextStyle(fontSize: 18)),
                          ),
                        ),
                      ] else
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

/// One round of a player's results: pick, right/wrong, time and changes.
class _RoundRow extends StatelessWidget {
  const _RoundRow({required this.result});

  final RoundResult result;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final r = result;
    final muted = text.bodyMedium?.copyWith(color: AppColors.muted);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          SizedBox(width: 44, child: Text('R${r.round}', style: muted)),
          if (!r.answered)
            Expanded(child: Text('— unanswered', style: muted))
          else ...[
            SizedBox(
              width: 72,
              child: Row(
                children: [
                  Text(r.answer!.label,
                      style: text.bodyMedium?.copyWith(fontWeight: FontWeight.bold)),
                  const SizedBox(width: 4),
                  Icon(
                    r.isCorrect ? Icons.check_rounded : Icons.close_rounded,
                    size: 18,
                    color: r.isCorrect ? AppColors.yes : AppColors.no,
                  ),
                ],
              ),
            ),
            SizedBox(
              width: 92,
              child: Text(r.ms == null ? '—' : formatSeconds(r.ms!), style: text.bodyMedium),
            ),
            Expanded(
              child: Text(
                '${r.changes} answer change${r.changes == 1 ? '' : 's'}',
                style: muted,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

