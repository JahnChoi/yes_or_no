import 'package:material_ui/material_ui.dart';

import '../services/sounds/sounds.dart';
import '../theme.dart';
import '../widgets/admin_badge.dart';
import '../widgets/begin_mode_switch.dart';
import '../widgets/volume_button.dart';

/// Shown when there is no game: players wait for the admin to start one;
/// the admin picks the round mode and starts it.
class WaitingScreen extends StatefulWidget {
  const WaitingScreen({
    super.key,
    required this.isAdmin,
    required this.onStart,
    required this.onAdminLogin,
    required this.onSignOut,
    this.beginEachRound = false,
    this.onBeginEachRoundChanged,
    this.sounds,
  });

  final bool isAdmin;
  final Future<void> Function() onStart;
  final VoidCallback onAdminLogin;
  final VoidCallback onSignOut;
  final bool beginEachRound;
  final ValueChanged<bool>? onBeginEachRoundChanged;

  /// Shows the volume control, so people can set it while they wait.
  final SoundPlayer? sounds;

  @override
  State<WaitingScreen> createState() => _WaitingScreenState();
}

class _WaitingScreenState extends State<WaitingScreen> {
  bool _busy = false;

  Future<void> _start() async {
    setState(() => _busy = true);
    try {
      await widget.onStart();
    } catch (e) {
      showMessage('Could not start the game: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Scaffold(
      body: SafeArea(
        child: Stack(
          children: [
            Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (widget.isAdmin) ...[
                    const AdminBadge(),
                    const SizedBox(height: 24),
                    BeginModeSwitch(
                      value: widget.beginEachRound,
                      onChanged: widget.onBeginEachRoundChanged,
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      height: 56,
                      child: FilledButton.icon(
                        onPressed: _busy ? null : _start,
                        icon: const Icon(Icons.play_arrow_rounded),
                        label: const Text('Start Game', style: TextStyle(fontSize: 20)),
                      ),
                    ),
                  ] else ...[
                    const CircularProgressIndicator(),
                    const SizedBox(height: 24),
                    Text('Waiting for the admin to start a game…', style: text.titleMedium),
                  ],
                ],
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
            if (!widget.isAdmin)
              Positioned(
                right: 8,
                bottom: 8,
                child: AdminLoginButton(onPressed: widget.onAdminLogin),
              ),
          ],
        ),
      ),
    );
  }
}
