import 'package:material_ui/material_ui.dart';

import '../theme.dart';

class AdminBadge extends StatelessWidget {
  const AdminBadge({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: AppColors.admin.withValues(alpha: 0.15),
        border: Border.all(color: AppColors.admin),
        borderRadius: BorderRadius.circular(999),
      ),
      child: const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.shield_rounded, size: 16, color: AppColors.admin),
          SizedBox(width: 6),
          Text(
            'ADMIN',
            style: TextStyle(
              color: AppColors.admin,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.5,
            ),
          ),
        ],
      ),
    );
  }
}

/// Small, unobtrusive button that starts the Google admin sign-in.
class AdminLoginButton extends StatelessWidget {
  const AdminLoginButton({super.key, required this.onPressed});

  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return TextButton.icon(
      onPressed: onPressed,
      icon: const Icon(Icons.admin_panel_settings_outlined, size: 16),
      label: const Text('Admin Login', style: TextStyle(fontSize: 12)),
      style: TextButton.styleFrom(foregroundColor: AppColors.muted),
    );
  }
}
