import 'package:material_ui/material_ui.dart';

import '../theme/tokens.dart';
import 'buttons.dart';

/// Empty state: soft icon bubble, script line, explanation, optional action.
class EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;
  final Color color;

  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.actionLabel,
    this.onAction,
    this.color = AppColors.mint,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpace.xxl),
      child: Column(
        children: [
          Container(
            width: 84,
            height: 84,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            child: Icon(icon, size: 36, color: AppColors.cocoa),
          ),
          const SizedBox(height: AppSpace.lg),
          Text(title, style: AppText.script(30), textAlign: TextAlign.center),
          const SizedBox(height: AppSpace.sm),
          Text(message, style: AppText.body, textAlign: TextAlign.center),
          if (actionLabel != null) ...[
            const SizedBox(height: AppSpace.xl),
            OotdButton.secondary(actionLabel!, onPressed: onAction),
          ],
        ],
      ),
    );
  }
}

/// Error state with retry (and an optional second way out).
class ErrorState extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;
  final String? altLabel;
  final VoidCallback? onAlt;

  const ErrorState({
    super.key,
    required this.message,
    required this.onRetry,
    this.altLabel,
    this.onAlt,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpace.xxl),
      child: Column(
        children: [
          Container(
            width: 84,
            height: 84,
            decoration: const BoxDecoration(
              color: AppColors.errorSoft,
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.cloud_off_rounded,
              size: 34,
              color: AppColors.error,
            ),
          ),
          const SizedBox(height: AppSpace.lg),
          Text(
            'Oops, a little hiccup',
            style: AppText.script(30),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: AppSpace.sm),
          Text(message, style: AppText.body, textAlign: TextAlign.center),
          const SizedBox(height: AppSpace.xl),
          OotdButton.primary('Try again', onPressed: onRetry),
          if (altLabel != null) ...[
            const SizedBox(height: AppSpace.sm),
            OotdButton.secondary(altLabel!, onPressed: onAlt),
          ],
        ],
      ),
    );
  }
}

/// Loading: three softly pulsing dots in the brand colours, with an optional script caption.
class SoftLoader extends StatefulWidget {
  final String? caption;
  const SoftLoader({super.key, this.caption});

  @override
  State<SoftLoader> createState() => _SoftLoaderState();
}

class _SoftLoaderState extends State<SoftLoader>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  )..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const colours = [AppColors.lilac, AppColors.mint, AppColors.sky];
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpace.xxl),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AnimatedBuilder(
            animation: _c,
            builder: (context, _) => Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 0; i < 3; i++)
                  Builder(
                    builder: (context) {
                      final t = ((_c.value - i * 0.18) % 1.0);
                      final s = 0.7 + 0.5 * (t < 0.5 ? t * 2 : (1 - t) * 2);
                      return Container(
                        margin: const EdgeInsets.symmetric(horizontal: 5),
                        width: 16 * s,
                        height: 16 * s,
                        decoration: BoxDecoration(
                          color: Color.lerp(colours[i], AppColors.cocoa, 0.25),
                          shape: BoxShape.circle,
                        ),
                      );
                    },
                  ),
              ],
            ),
          ),
          if (widget.caption != null) ...[
            const SizedBox(height: AppSpace.lg),
            Text(
              widget.caption!,
              style: AppText.script(26),
              textAlign: TextAlign.center,
            ),
          ],
        ],
      ),
    );
  }
}
