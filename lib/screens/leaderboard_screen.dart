import 'package:material_ui/material_ui.dart';

import '../models.dart';
import '../services/sounds/sounds.dart';
import '../theme.dart';
import '../widgets/admin_badge.dart';
import '../widgets/begin_mode_switch.dart';
import '../widgets/confetti_rain.dart';
import '../widgets/remove_player_button.dart';
import '../widgets/volume_button.dart';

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
    this.sounds,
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

  /// Plays the victory sound for the winning player and the defeat sound for
  /// the other players (never the admin), once, when their result is known;
  /// also backs the volume control. None when null.
  final SoundPlayer? sounds;

  @override
  State<LeaderboardScreen> createState() => _LeaderboardScreenState();
}

class _LeaderboardScreenState extends State<LeaderboardScreen> {
  bool _busy = false;

  /// Set once this player is found to have won; the confetti plays once per
  /// leaderboard (players can arrive a moment after the game ends, so this
  /// is checked again on every update).
  bool _celebrate = false;
  bool _soundPlayed = false;

  @override
  void initState() {
    super.initState();
    _react();
  }

  @override
  void didUpdateWidget(LeaderboardScreen old) {
    super.didUpdateWidget(old);
    _react();
  }

  /// Starts the confetti and plays the result sound, each once, as soon as
  /// this player's place on the leaderboard is known.
  void _react() {
    final standings = standingsFor(widget.game, widget.players);
    if (_myWin(standings) != null) _celebrate = true;
    final sounds = widget.sounds;
    if (_soundPlayed || sounds == null || widget.isAdmin) return;
    if (widget.game.roundsPlayed == 0) return;
    if (!standings.any((s) => s.player.uid == widget.myUid)) return;
    _soundPlayed = true;
    sounds.play(_celebrate ? GameSound.victory : GameSound.defeat);
  }

  /// This player's standing if they finished first with at least one correct
  /// answer (the admin never wins).
  Standing? _myWin(List<Standing> standings) {
    if (widget.isAdmin) return null;
    for (final s in standings) {
      if (s.player.uid == widget.myUid && s.rank == 1 && s.score > 0) return s;
    }
    return null;
  }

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
    final win = _myWin(standings);
    final tied = win != null && standings.where((s) => s.rank == 1).length > 1;
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;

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
                      if (win != null) ...[
                        const SizedBox(height: 16),
                        _WinnerBanner(
                          name: win.player.name,
                          score: win.score,
                          rounds: widget.game.roundsPlayed,
                          tied: tied,
                          animate: !reduceMotion,
                        ),
                      ],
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
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (widget.sounds case final s?) VolumeButton(sounds: s),
                  IconButton(
                    tooltip: widget.isAdmin ? 'Sign out' : 'Leave',
                    onPressed: widget.onSignOut,
                    icon: const Icon(Icons.logout_rounded),
                  ),
                ],
              ),
            ),
            if (_celebrate && !reduceMotion)
              const Positioned.fill(child: ConfettiRain()),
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

/// "You won" card shown to the winner above the leaderboard.
class _WinnerBanner extends StatelessWidget {
  const _WinnerBanner({
    required this.name,
    required this.score,
    required this.rounds,
    required this.tied,
    required this.animate,
  });

  final String name;
  final int score;
  final int rounds;
  final bool tied;
  final bool animate;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final card = Card(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: AppColors.admin, width: 2),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
        child: Row(
          children: [
            const Icon(Icons.emoji_events_rounded, color: AppColors.admin, size: 44),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Congratulations, $name!',
                      style: text.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
                  const SizedBox(height: 2),
                  Text(
                    tied
                        ? 'You tied for first with $score of $rounds correct.'
                        : 'You won the game with $score of $rounds correct.',
                    style: text.bodyLarge?.copyWith(color: AppColors.muted),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
    if (!animate) return card;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 700),
      curve: Curves.elasticOut,
      builder: (context, t, child) => Opacity(
        opacity: t.clamp(0.0, 1.0),
        child: Transform.scale(scale: 0.6 + 0.4 * t, child: child),
      ),
      child: card,
    );
  }
}

