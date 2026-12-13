import 'package:material_ui/material_ui.dart';

import '../theme/tokens.dart';

/// Shrinks slightly while pressed: the app's single pressed-state treatment.
class Pressable extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final String? semanticLabel;

  const Pressable({super.key, required this.child, this.onTap, this.onLongPress, this.semanticLabel});

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _down = false;

  void _set(bool v) {
    if (widget.onTap != null || widget.onLongPress != null) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: widget.onTap != null,
      label: widget.semanticLabel,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => _set(true),
        onTapUp: (_) => _set(false),
        onTapCancel: () => _set(false),
        onTap: widget.onTap,
        onLongPress: widget.onLongPress,
        child: AnimatedScale(
          scale: _down ? 0.97 : 1,
          duration: AppMotion.fast,
          curve: AppMotion.curve,
          child: widget.child,
        ),
      ),
    );
  }
}

enum _ButtonKind { primary, secondary, ghost }

/// Full-width pill button. Primary = cocoa ("Save item"), secondary = lilac ("Sign out").
class OotdButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final bool loading;
  final IconData? icon;
  final _ButtonKind _kind;

  const OotdButton.primary(this.label, {super.key, this.onPressed, this.loading = false, this.icon})
      : _kind = _ButtonKind.primary;
  const OotdButton.secondary(this.label, {super.key, this.onPressed, this.loading = false, this.icon})
      : _kind = _ButtonKind.secondary;
  const OotdButton.ghost(this.label, {super.key, this.onPressed, this.loading = false, this.icon})
      : _kind = _ButtonKind.ghost;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null && !loading;
    final (bg, fg) = switch (_kind) {
      _ButtonKind.primary => (AppColors.cocoa, AppColors.white),
      _ButtonKind.secondary => (AppColors.lilac, AppColors.cocoa),
      _ButtonKind.ghost => (Colors.transparent, AppColors.muted),
    };
    final height = _kind == _ButtonKind.ghost ? 40.0 : 54.0;
    return Pressable(
      onTap: enabled ? onPressed : null,
      semanticLabel: label,
      child: AnimatedOpacity(
        duration: AppMotion.fast,
        opacity: onPressed == null ? 0.45 : 1,
        child: Container(
          height: height,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(AppRadii.pill)),
          child: loading
              ? SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2.4, color: fg),
                )
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (icon != null) ...[Icon(icon, size: 20, color: fg), const SizedBox(width: 8)],
                    Text(
                      label,
                      style: _kind == _ButtonKind.ghost
                          ? AppText.meta.copyWith(fontSize: 14)
                          : AppText.button.copyWith(color: fg),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}

/// Small white pill used for "Skip" and header actions.
class SmallPillButton extends StatelessWidget {
  final String? label;
  final IconData? icon;
  final VoidCallback? onTap;
  final Color color;

  const SmallPillButton({super.key, this.label, this.icon, this.onTap, this.color = AppColors.white});

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: onTap,
      semanticLabel: label,
      child: Container(
        height: 40,
        padding: EdgeInsets.symmetric(horizontal: label == null ? 10 : 18),
        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(AppRadii.pill)),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) Icon(icon, size: 20, color: AppColors.cocoa),
            if (icon != null && label != null) const SizedBox(width: 6),
            if (label != null) Text(label!, style: AppText.chip.copyWith(fontSize: 14, color: AppColors.cocoa)),
          ],
        ),
      ),
    );
  }
}

/// Soft rounded chip ("Style me", "Tops", "Campus"). Selected chips turn cocoa.
class PillChip extends StatelessWidget {
  final String label;
  final Color color;
  final bool selected;
  final VoidCallback? onTap;
  final IconData? icon;
  final bool dense;

  const PillChip(
    this.label, {
    super.key,
    this.color = AppColors.lilac,
    this.selected = false,
    this.onTap,
    this.icon,
    this.dense = false,
  });

  @override
  Widget build(BuildContext context) {
    final fg = selected ? AppColors.white : AppColors.ink;
    return Pressable(
      onTap: onTap,
      semanticLabel: label,
      child: AnimatedContainer(
        duration: AppMotion.medium,
        curve: AppMotion.curve,
        height: dense ? 30 : 40,
        padding: EdgeInsets.symmetric(horizontal: dense ? 12 : 22),
        decoration: BoxDecoration(
          color: selected ? AppColors.cocoa : color,
          borderRadius: BorderRadius.circular(AppRadii.pill),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[Icon(icon, size: dense ? 14 : 17, color: fg), const SizedBox(width: 6)],
            Text(label, style: AppText.chip.copyWith(color: fg, fontSize: dense ? 12.5 : 15)),
          ],
        ),
      ),
    );
  }
}
