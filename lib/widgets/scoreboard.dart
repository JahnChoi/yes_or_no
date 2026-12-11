import 'package:material_ui/material_ui.dart';

import '../models.dart';
import '../theme.dart';

/// Live tally of every player's score in the current game.
class Scoreboard extends StatelessWidget {
  const Scoreboard({
    super.key,
    required this.game,
    required this.players,
    required this.myUid,
    required this.showAnswered,
  });

  final Game game;
  final List<Player> players;
  final String myUid;

  /// When true (admin view), marks which players have answered this round.
  final bool showAnswered;

  @override
  Widget build(BuildContext context) {
    final standings = standingsFor(game, players);
    final text = Theme.of(context).textTheme;

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(Icons.leaderboard_rounded, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text('Scoreboard',
                      overflow: TextOverflow.ellipsis, style: text.titleMedium),
                ),
                Text('${players.length}',
                    style: text.bodySmall?.copyWith(color: AppColors.muted)),
                const SizedBox(width: 4),
                const Icon(Icons.people_alt_outlined, size: 16, color: AppColors.muted),
              ],
            ),
            const Divider(height: 20),
            Expanded(
              child: standings.isEmpty
                  ? Center(
                      child: Text('No players yet',
                          style: text.bodyMedium?.copyWith(color: AppColors.muted)),
                    )
                  : ListView.builder(
                      itemCount: standings.length,
                      itemBuilder: (context, i) {
                        final s = standings[i];
                        final isMe = s.player.uid == myUid;
                        final answered = s.player.answers.containsKey(game.round);
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 5),
                          child: Row(
                            children: [
                              SizedBox(
                                width: 32,
                                child: Text('#${s.rank}',
                                    style: text.bodyMedium?.copyWith(color: AppColors.muted)),
                              ),
                              Expanded(
                                child: Text(
                                  isMe ? '${s.player.name} (you)' : s.player.name,
                                  overflow: TextOverflow.ellipsis,
                                  style: text.bodyLarge?.copyWith(
                                    fontWeight: isMe ? FontWeight.bold : FontWeight.normal,
                                  ),
                                ),
                              ),
                              if (showAnswered)
                                Padding(
                                  padding: const EdgeInsets.only(right: 10),
                                  child: Tooltip(
                                    message: answered ? 'Answered' : 'Waiting',
                                    child: Icon(
                                      answered ? Icons.check_circle : Icons.more_horiz,
                                      size: 18,
                                      color: answered ? AppColors.yes : AppColors.muted,
                                    ),
                                  ),
                                ),
                              Text('${s.score}',
                                  style: text.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
                            ],
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
