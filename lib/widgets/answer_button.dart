import 'package:material_ui/material_ui.dart';

/// A large YES/NO button that lifts and brightens slightly on hover.
class AnswerButton extends StatefulWidget {
  const AnswerButton({
    super.key,
    required this.label,
    required this.color,
    required this.onPressed,
    this.selected = false,
  });

  final String label;
  final Color color;
  final VoidCallback? onPressed;
  final bool selected;

  @override
  State<AnswerButton> createState() => _AnswerButtonState();
}

class _AnswerButtonState extends State<AnswerButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onPressed != null;
    final lit = enabled && (_hovered || widget.selected);
    final base = enabled ? widget.color : widget.color.withValues(alpha: 0.35);
    final fill = lit ? Color.lerp(base, Colors.white, 0.12)! : base;
    const radius = BorderRadius.all(Radius.circular(28));

    return AnimatedScale(
      scale: enabled && _hovered ? 1.03 : 1.0,
      duration: const Duration(milliseconds: 150),
      curve: Curves.easeOut,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        decoration: BoxDecoration(
          borderRadius: radius,
          border: Border.all(
            color: widget.selected ? Colors.white : Colors.transparent,
            width: 5,
          ),
          boxShadow: [
            if (lit)
              BoxShadow(
                color: widget.color.withValues(alpha: 0.45),
                blurRadius: 28,
                spreadRadius: 2,
              ),
          ],
        ),
        child: Material(
          color: fill,
          borderRadius: radius,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: widget.onPressed,
            onHover: (h) => setState(() => _hovered = h),
            mouseCursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
            child: Stack(
              children: [
                Center(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: FittedBox(
                      child: Text(
                        widget.label,
                        style: const TextStyle(
                          fontSize: 120,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 4,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ),
                if (widget.selected)
                  const Positioned(
                    top: 16,
                    right: 16,
                    child: Icon(Icons.check_circle, color: Colors.white, size: 36),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
