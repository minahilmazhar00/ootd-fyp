import 'package:material_ui/material_ui.dart';

import '../theme/tokens.dart';
import 'buttons.dart';

/// The header every screen in the design starts with:
///   EYEBROW (small caps) / Script title / muted subtitle.
class PageHeader extends StatelessWidget {
  final String eyebrow;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final bool showBack;

  const PageHeader({
    super.key,
    required this.eyebrow,
    required this.title,
    this.subtitle,
    this.trailing,
    this.showBack = false,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            if (showBack) ...[
              Pressable(
                onTap: () => Navigator.maybePop(context),
                semanticLabel: 'Back',
                child: const Padding(
                  padding: EdgeInsets.only(right: 8, top: 4, bottom: 4),
                  child: Icon(Icons.arrow_back_ios_new_rounded, size: 16, color: AppColors.muted),
                ),
              ),
            ],
            Expanded(child: Text(eyebrow.toUpperCase(), style: AppText.eyebrow)),
            ?trailing,
          ],
        ),
        const SizedBox(height: 6),
        Text(title, style: AppText.display),
        if (subtitle != null) ...[
          const SizedBox(height: 10),
          Text(subtitle!, style: AppText.body),
        ],
      ],
    );
  }
}

/// Standard screen body: background colour, safe area, 24 px side padding, scrolls.
class ScreenBody extends StatelessWidget {
  final List<Widget> children;
  final Widget? bottom; // pinned bottom area (main action button)
  final Future<void> Function()? onRefresh;

  const ScreenBody({super.key, required this.children, this.bottom, this.onRefresh});

  @override
  Widget build(BuildContext context) {
    Widget list = ListView(
      physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
      padding: const EdgeInsets.fromLTRB(AppSpace.xl, AppSpace.lg, AppSpace.xl, AppSpace.xl),
      children: children,
    );
    if (onRefresh != null) {
      list = RefreshIndicator(onRefresh: onRefresh!, color: AppColors.cocoa, child: list);
    }
    return SafeArea(
      bottom: false,
      child: Column(
        children: [
          Expanded(child: list),
          if (bottom != null)
            Padding(padding: const EdgeInsets.fromLTRB(AppSpace.xl, AppSpace.sm, AppSpace.xl, AppSpace.lg), child: bottom),
        ],
      ),
    );
  }
}

/// Section title, e.g. "Your quick picks", with an optional action on the right.
class SectionTitle extends StatelessWidget {
  final String text;
  final String? action;
  final VoidCallback? onAction;

  const SectionTitle(this.text, {super.key, this.action, this.onAction});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.md),
      child: Row(
        children: [
          Expanded(child: Text(text, style: AppText.title)),
          if (action != null)
            Pressable(
              onTap: onAction,
              child: Text(action!, style: AppText.meta.copyWith(color: AppColors.cocoa, fontWeight: FontWeight.w700)),
            ),
        ],
      ),
    );
  }
}

/// Handwritten closing line, e.g. "Little moments, big style."
class ScriptNote extends StatelessWidget {
  final String text;
  const ScriptNote(this.text, {super.key});

  @override
  Widget build(BuildContext context) =>
      Padding(padding: const EdgeInsets.symmetric(vertical: AppSpace.xl), child: Text(text, style: AppText.script(30)));
}

/// White rounded list row with a chevron, as in "Style preferences  ›".
class SettingsTile extends StatelessWidget {
  final String title;
  final String? subtitle;
  final VoidCallback? onTap;
  final Widget? trailing;

  const SettingsTile({super.key, required this.title, this.subtitle, this.onTap, this.trailing});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.md),
      child: Pressable(
        onTap: onTap,
        semanticLabel: title,
        child: Container(
          constraints: const BoxConstraints(minHeight: 58),
          padding: const EdgeInsets.symmetric(horizontal: AppSpace.lg, vertical: AppSpace.md),
          decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(AppRadii.md)),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: AppText.bodyInk.copyWith(fontWeight: FontWeight.w600)),
                    if (subtitle != null) ...[
                      const SizedBox(height: 2),
                      Text(subtitle!, style: AppText.meta),
                    ],
                  ],
                ),
              ),
              trailing ?? Text('›', style: AppText.title.copyWith(color: AppColors.muted, fontSize: 20)),
            ],
          ),
        ),
      ),
    );
  }
}

/// White rounded card container.
class SoftCard extends StatelessWidget {
  final Widget child;
  final Color color;
  final EdgeInsets padding;
  final double radius;
  final VoidCallback? onTap;

  const SoftCard({
    super.key,
    required this.child,
    this.color = AppColors.surface,
    this.padding = const EdgeInsets.all(AppSpace.md),
    this.radius = AppRadii.xl,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final box = Container(
      padding: padding,
      decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(radius)),
      child: child,
    );
    return onTap == null ? box : Pressable(onTap: onTap, child: box);
  }
}

/// [aboveBottomAction]: raise the toast over a screen's pinned bottom button so it never blocks it.
void showToast(
  BuildContext context,
  String message, {
  IconData icon = Icons.check_circle_outline_rounded,
  bool aboveBottomAction = false,
}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Row(children: [
        Icon(icon, color: AppColors.white, size: 20),
        const SizedBox(width: 10),
        Expanded(child: Text(message)),
      ]),
      duration: const Duration(seconds: 2),
      margin: aboveBottomAction ? const EdgeInsets.fromLTRB(16, 0, 16, 96) : null,
    ));
}

/// Confirmation dialog in the OOTD style. Returns true when confirmed.
Future<bool> confirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (context) => Dialog(
      child: Padding(
        padding: const EdgeInsets.all(AppSpace.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title, style: AppText.title),
            const SizedBox(height: AppSpace.sm),
            Text(message, style: AppText.body),
            const SizedBox(height: AppSpace.xl),
            OotdButton.primary(confirmLabel, onPressed: () => Navigator.pop(context, true)),
            const SizedBox(height: AppSpace.sm),
            OotdButton.secondary('Cancel', onPressed: () => Navigator.pop(context, false)),
          ],
        ),
      ),
    ),
  );
  return result ?? false;
}
