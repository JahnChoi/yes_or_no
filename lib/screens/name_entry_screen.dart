import 'package:material_ui/material_ui.dart';

import '../theme.dart';
import '../widgets/admin_badge.dart';

class NameEntryScreen extends StatefulWidget {
  const NameEntryScreen({super.key, required this.onJoin, required this.onAdminLogin});

  final Future<void> Function(String name) onJoin;
  final VoidCallback onAdminLogin;

  @override
  State<NameEntryScreen> createState() => _NameEntryScreenState();
}

class _NameEntryScreenState extends State<NameEntryScreen> {
  final _controller = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _join() async {
    final name = _controller.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Please enter your name');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onJoin(name);
    } catch (e) {
      if (mounted) setState(() => _error = 'Could not join: $e');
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
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text.rich(
                        const TextSpan(children: [
                          TextSpan(text: 'YES', style: TextStyle(color: AppColors.yes)),
                          TextSpan(text: ' or '),
                          TextSpan(text: 'NO', style: TextStyle(color: AppColors.no)),
                        ]),
                        textAlign: TextAlign.center,
                        style: text.displayMedium?.copyWith(fontWeight: FontWeight.w900),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        "Welcome to Jahn's wingmen/wingwomen training.\nHelp pipe.",
                        textAlign: TextAlign.center,
                        style: text.bodyLarge?.copyWith(color: AppColors.muted),
                      ),
                      const SizedBox(height: 40),
                      TextField(
                        controller: _controller,
                        autofocus: true,
                        maxLength: 24,
                        enabled: !_busy,
                        textInputAction: TextInputAction.go,
                        onSubmitted: (_) => _join(),
                        decoration: InputDecoration(
                          labelText: 'Your name',
                          errorText: _error,
                          prefixIcon: const Icon(Icons.person_outline),
                        ),
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        height: 52,
                        child: FilledButton(
                          onPressed: _busy ? null : _join,
                          child: _busy
                              ? const SizedBox.square(
                                  dimension: 22,
                                  child: CircularProgressIndicator(strokeWidth: 2.5),
                                )
                              : const Text('Join Game', style: TextStyle(fontSize: 18)),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            Positioned(
              right: 8,
              bottom: 8,
              child: AdminLoginButton(onPressed: _busy ? null : widget.onAdminLogin),
            ),
          ],
        ),
      ),
    );
  }
}
