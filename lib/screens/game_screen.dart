import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../models.dart';
import '../services/game_history.dart';
import '../services/sounds/sounds.dart';
import '../theme.dart';
import '../widgets/admin_badge.dart';
import '../widgets/answer_button.dart';
import '../widgets/begin_mode_switch.dart';
import '../widgets/remove_player_button.dart';
import '../widgets/scoreboard.dart';
import '../widgets/volume_button.dart';

/// A player's stopwatch reading and switch count for one answer.
typedef AnswerTiming = ({int elapsedMs, int changes});

class GameScreen extends StatefulWidget {
  const GameScreen({
    super.key,
    required this.game,
    required this.players,
    required this.myUid,
    required this.isAdmin,
    required this.onAnswer,
    required this.onEndGame,
    required this.onAdminLogin,
    required this.onSignOut,
    this.onRemovePlayer,
    this.onBeginRound,
    this.beginEachRound = false,
    this.onBeginEachRoundChanged,
    this.sounds,
  });

  final Game game;
  final List<Player> players;
  final String myUid;
  final bool isAdmin;

  /// Player: submit a pick with its [AnswerTiming]. Admin: reveal the correct
  /// answer (timing is null).
  final Future<void> Function(Answer answer, AnswerTiming? timing) onAnswer;
  final Future<void> Function() onEndGame;
  final VoidCallback onAdminLogin;
  final VoidCallback onSignOut;

  /// Admin only: removes a player from the game.
  final RemovePlayer? onRemovePlayer;

  /// Admin only: opens the current round when rounds are begun manually.
  final Future<void> Function()? onBeginRound;

  /// Admin only: the begin-each-round setting and its toggle.
  final bool beginEachRound;
  final ValueChanged<bool>? onBeginEachRoundChanged;

  /// Round music, answer dings and the volume control; none when null.
  final SoundPlayer? sounds;

  @override
  State<GameScreen> createState() => _GameScreenState();
}

class _GameScreenState extends State<GameScreen> {
  /// The resolved round whose result is currently being shown, if any.
  int? _feedbackRound;
  Timer? _feedbackTimer;
  bool _busy = false;

  /// Time to answer: runs from the moment the current round becomes clickable
  /// on this screen.
  final Stopwatch _clock = Stopwatch();
  int? _clockRound;

  /// This player's last saved pick and switch count for [_savedRound], kept
  /// locally so a quick second tap never uses a stale copy of their doc.
  int? _savedRound;
  Answer? _savedPick;
  int _savedChanges = 0;

  Player? get _me {
    for (final p in widget.players) {
      if (p.uid == widget.myUid) return p;
    }
    return null;
  }

  /// The round is open (begun) and no result overlay is covering the buttons.
  bool get _clickable =>
      widget.game.isActive && widget.game.roundStarted && _feedbackRound == null;

  void _syncClock() {
    if (_clickable && _clockRound != widget.game.round) {
      _clockRound = widget.game.round;
      _clock
        ..reset()
        ..start();
    }
  }

  /// The round whose music is playing, if any. The music runs while the
  /// round is open on this screen ([_clickable]): it starts from the top when
  /// a round begins and stops when the round ends (the result overlay), the
  /// game ends, or this screen goes away.
  int? _musicRound;

  void _syncMusic() {
    final sounds = widget.sounds;
    if (sounds == null) return;
    if (_clickable) {
      if (_musicRound != widget.game.round) {
        _musicRound = widget.game.round;
        sounds.startMusic();
      }
    } else if (_musicRound != null) {
      _musicRound = null;
      sounds.stopMusic();
    }
  }

  /// Everyone hears a ding when any player answers this round, and a
  /// different one when a player switches answers. Only live changes count:
  /// players already answered when this screen opened, or who just joined,
  /// make no sound.
  void _dingForAnswers(GameScreen old) {
    final sounds = widget.sounds;
    final game = widget.game;
    if (sounds == null || !game.isActive || old.game.round != game.round) return;
    final r = game.round;
    final before = {for (final p in old.players) p.uid: p};
    var answered = false, changed = false;
    for (final p in widget.players) {
      final b = before[p.uid];
      if (b == null || identical(b, p)) continue;
      if (!b.answers.containsKey(r) && p.answers.containsKey(r)) {
        answered = true;
      } else if ((p.changes[r] ?? 0) > (b.changes[r] ?? 0)) {
        changed = true;
      }
    }
    if (answered) sounds.play(GameSound.answered);
    if (changed) sounds.play(GameSound.changed);
  }

  @override
  void initState() {
    super.initState();
    _syncClock();
    _syncMusic();
  }

  @override
  void didUpdateWidget(GameScreen old) {
    super.didUpdateWidget(old);
    // The admin resolved a round: everyone shows the result at the same time.
    if (widget.game.round > old.game.round) {
      final resolved = widget.game.round - 1;
      if (widget.game.results.containsKey(resolved)) {
        _showFeedback(resolved);
        // The crowd cheers a right answer and gasps at a wrong one; players
        // who didn't answer (and the admin) hear neither.
        if (!widget.isAdmin) {
          if (_me?.answers[resolved] case final mine?) {
            widget.sounds?.play(
              mine == widget.game.results[resolved]
                  ? GameSound.roundWin
                  : GameSound.roundLoss,
            );
          }
        }
      }
    }
    _syncClock();
    _syncMusic();
    _dingForAnswers(old);
  }

  void _showFeedback(int round) {
    _feedbackTimer?.cancel();
    setState(() => _feedbackRound = round);
    _feedbackTimer = Timer(const Duration(milliseconds: 2500), _hideFeedback);
  }

  void _hideFeedback() {
    _feedbackTimer?.cancel();
    if (!mounted) return;
    setState(() => _feedbackRound = null);
    _syncClock();
    _syncMusic();
  }

  @override
  void dispose() {
    _feedbackTimer?.cancel();
    if (_musicRound != null) widget.sounds?.stopMusic();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action, String Function(Object e) error) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } catch (e) {
      showMessage(error(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _press(Answer answer) {
    if (widget.isAdmin) {
      _run(() => widget.onAnswer(answer, null), (e) => 'Could not set the answer: $e');
      return;
    }
    final round = widget.game.round;
    final me = _me;
    final saved = _savedRound == round;
    final current = saved ? _savedPick : me?.answers[round];
    if (current == answer) return; // same pick again: nothing changes
    final previousChanges = saved ? _savedChanges : (me?.changes[round] ?? 0);
    final timing = (
      elapsedMs: _clock.elapsedMilliseconds,
      changes: current == null ? 0 : previousChanges + 1,
    );
    _run(() async {
      await widget.onAnswer(answer, timing);
      _savedRound = round;
      _savedPick = answer;
      _savedChanges = timing.changes;
    },
        (e) => widget.game.round != round
            ? 'Too late — that round is already over.'
            : 'Could not save your answer: $e');
  }

  Future<void> _confirmEnd() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('End game?'),
        content: Text('This ends the game after ${widget.game.roundsPlayed} rounds and '
            'shows everyone the final leaderboard.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('End Game')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await widget.onEndGame();
    } on ResultsNotSaved catch (e) {
      showMessage('$e');
    } catch (e) {
      showMessage('Could not end the game: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final game = widget.game;
    final me = _me;
    final myPick = widget.isAdmin
        ? null
        : (_savedRound == game.round ? _savedPick : me?.answers[game.round]);
    final enabled = !_busy && (widget.isAdmin ? game.roundStarted : _clickable);

    final buttons = Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: AnswerButton(
            label: 'YES',
            color: AppColors.yes,
            selected: myPick == Answer.yes,
            onPressed: enabled ? () => _press(Answer.yes) : null,
          ),
        ),
        const SizedBox(width: 20),
        Expanded(
          child: AnswerButton(
            label: 'NO',
            color: AppColors.no,
            selected: myPick == Answer.no,
            onPressed: enabled ? () => _press(Answer.no) : null,
          ),
        ),
      ],
    );

    final answerArea = game.roundStarted
        ? buttons
        : Stack(
            fit: StackFit.expand,
            children: [
              buttons,
              Center(
                child: widget.isAdmin
                    ? SizedBox(
                        height: 72,
                        child: FilledButton.icon(
                          onPressed: _busy || widget.onBeginRound == null
                              ? null
                              : () => _run(widget.onBeginRound!,
                                  (e) => 'Could not begin the round: $e'),
                          icon: const Icon(Icons.play_arrow_rounded, size: 36),
                          label: Text('Begin Round ${game.round}',
                              style: const TextStyle(fontSize: 26, fontWeight: FontWeight.bold)),
                          style: FilledButton.styleFrom(
                            backgroundColor: AppColors.admin,
                            foregroundColor: Colors.black,
                            padding: const EdgeInsets.symmetric(horizontal: 32),
                          ),
                        ),
                      )
                    : Card(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 20),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const SizedBox.square(
                                dimension: 22,
                                child: CircularProgressIndicator(strokeWidth: 2.5),
                              ),
                              const SizedBox(width: 16),
                              Flexible(
                                child: Text(
                                  'Waiting for the admin to begin round ${game.round}…',
                                  style: Theme.of(context).textTheme.titleMedium,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
              ),
            ],
          );

    final scoreboard = Scoreboard(
      game: game,
      players: widget.players,
      myUid: widget.myUid,
      showAnswered: widget.isAdmin,
      onRemove: widget.onRemovePlayer,
    );

    return Scaffold(
      body: SafeArea(
        child: Stack(
          children: [
            Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _TopBar(
                    game: game,
                    isAdmin: widget.isAdmin,
                    playerName: me?.name,
                    answeredCount:
                        widget.players.where((p) => p.answers.containsKey(game.round)).length,
                    playerCount: widget.players.length,
                    beginEachRound: widget.beginEachRound,
                    onBeginEachRoundChanged: widget.onBeginEachRoundChanged,
                    onEndGame: _confirmEnd,
                    onAdminLogin: widget.onAdminLogin,
                    onSignOut: widget.onSignOut,
                    sounds: widget.sounds,
                  ),
                  const SizedBox(height: 20),
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, c) => c.maxWidth >= 900
                          ? Row(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Expanded(child: answerArea),
                                const SizedBox(width: 20),
                                SizedBox(width: 320, child: scoreboard),
                              ],
                            )
                          : Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Expanded(flex: 3, child: answerArea),
                                const SizedBox(height: 16),
                                Expanded(flex: 2, child: scoreboard),
                              ],
                            ),
                    ),
                  ),
                ],
              ),
            ),
            if (_feedbackRound case final round?)
              Positioned.fill(
                child: _FeedbackOverlay(
                  round: round,
                  correct: game.results[round]!,
                  myAnswer: widget.isAdmin ? null : me?.answers[round],
                  myMs: me?.times[round],
                  myChanges: me?.changes[round] ?? 0,
                  isAdmin: widget.isAdmin,
                  correctCount: widget.players
                      .where((p) => p.answers[round] == game.results[round])
                      .length,
                  playerCount: widget.players.length,
                  onDismiss: _hideFeedback,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.game,
    required this.isAdmin,
    required this.playerName,
    required this.answeredCount,
    required this.playerCount,
    required this.beginEachRound,
    required this.onBeginEachRoundChanged,
    required this.onEndGame,
    required this.onAdminLogin,
    required this.onSignOut,
    required this.sounds,
  });

  final Game game;
  final bool isAdmin;
  final String? playerName;
  final int answeredCount;
  final int playerCount;
  final bool beginEachRound;
  final ValueChanged<bool>? onBeginEachRoundChanged;
  final VoidCallback onEndGame;
  final VoidCallback onAdminLogin;
  final VoidCallback onSignOut;
  final SoundPlayer? sounds;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      runSpacing: 8,
      spacing: 16,
      children: [
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 16,
          children: [
            Text('Round ${game.round}',
                style: text.displaySmall?.copyWith(fontWeight: FontWeight.w800)),
            if (isAdmin) const AdminBadge(),
            if (isAdmin)
              Text(
                  game.roundStarted
                      ? '$answeredCount / $playerCount answered'
                      : 'Waiting to begin',
                  style: text.bodyLarge?.copyWith(color: AppColors.muted)),
          ],
        ),
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          children: [
            if (isAdmin) ...[
              BeginModeSwitch(value: beginEachRound, onChanged: onBeginEachRoundChanged),
              FilledButton.icon(
                onPressed: onEndGame,
                icon: const Icon(Icons.flag_rounded),
                label: const Text('End Game'),
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.admin,
                  foregroundColor: Colors.black,
                ),
              ),
            ] else ...[
              if (playerName != null)
                Chip(avatar: const Icon(Icons.person, size: 18), label: Text(playerName!)),
              AdminLoginButton(onPressed: onAdminLogin),
            ],
            if (sounds case final s?) VolumeButton(sounds: s),
            IconButton(
              tooltip: isAdmin ? 'Sign out' : 'Leave',
              onPressed: onSignOut,
              icon: const Icon(Icons.logout_rounded),
            ),
          ],
        ),
      ],
    );
  }
}

class _FeedbackOverlay extends StatelessWidget {
  const _FeedbackOverlay({
    required this.round,
    required this.correct,
    required this.myAnswer,
    required this.myMs,
    required this.myChanges,
    required this.isAdmin,
    required this.correctCount,
    required this.playerCount,
    required this.onDismiss,
  });

  final int round;
  final Answer correct;
  final Answer? myAnswer;
  final int? myMs;
  final int myChanges;
  final bool isAdmin;
  final int correctCount;
  final int playerCount;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final (Color color, IconData icon, String title) = switch ((isAdmin, myAnswer)) {
      (true, _) => (
          correct == Answer.yes ? AppColors.yes : AppColors.no,
          Icons.campaign_rounded,
          'Answer: ${correct.label}'
        ),
      (false, null) => (AppColors.muted, Icons.hourglass_empty_rounded, 'No answer'),
      (false, final a?) when a == correct => (AppColors.yes, Icons.check_circle_rounded, 'Correct!'),
      _ => (AppColors.no, Icons.cancel_rounded, 'Wrong'),
    };
    final subtitle = isAdmin
        ? '$correctCount of $playerCount players got it right'
        : 'The answer was ${correct.label}';
    final timing = !isAdmin && myAnswer != null && myMs != null
        ? 'Answered in ${formatSeconds(myMs!)}'
            '${myChanges > 0 ? ' · $myChanges answer change${myChanges == 1 ? '' : 's'}' : ''}'
        : null;

    return GestureDetector(
      onTap: onDismiss,
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: const Duration(milliseconds: 220),
        builder: (context, t, child) => Opacity(
          opacity: t,
          child: Transform.scale(scale: 0.9 + 0.1 * t, child: child),
        ),
        child: Container(
          color: color.withValues(alpha: 0.92),
          alignment: Alignment.center,
          padding: const EdgeInsets.all(24),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Round $round',
                    style: const TextStyle(fontSize: 24, color: Colors.white70)),
                const SizedBox(height: 12),
                Icon(icon, size: 120, color: Colors.white),
                const SizedBox(height: 12),
                Text(title,
                    style: const TextStyle(
                        fontSize: 72, fontWeight: FontWeight.w900, color: Colors.white)),
                const SizedBox(height: 8),
                Text(subtitle, style: const TextStyle(fontSize: 24, color: Colors.white)),
                if (timing != null) ...[
                  const SizedBox(height: 8),
                  Text(timing, style: const TextStyle(fontSize: 20, color: Colors.white70)),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
