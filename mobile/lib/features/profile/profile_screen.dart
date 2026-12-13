import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/tokens.dart';
import '../../core/widgets/buttons.dart';
import '../../core/widgets/layout.dart';
import '../../data/taxonomy.dart';
import '../../state/app_state.dart';
import '../../state/session.dart';
import '../../state/wardrobe_state.dart';
import 'settings_screens.dart';
import 'style_signature_screen.dart';

/// Screen 12: "Your style space" - profile and preferences.
class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final user = ref.watch(sessionProvider)?.user;
    final taste = ref.watch(tasteProvider);
    final topMood = taste.top(taste.moods, 1).firstOrNull?.key ??
        (settings.favouriteMoods.isEmpty ? null : settings.favouriteMoods.first);
    final descriptor = topMood == null ? 'Everyday style lover' : '${moodByKey(topMood).label} at heart';
    void push(Widget page) => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => page));

    return Scaffold(
      body: ScreenBody(
        bottom: OotdButton.secondary('Sign out', onPressed: () async {
          final ok = await confirmDialog(
            context,
            title: 'Sign out?',
            message: 'Your closet and lookbook stay saved for next time.',
            confirmLabel: 'Sign out',
          );
          if (!ok) return;
          await ref.read(sessionProvider.notifier).signOut();
          if (context.mounted) Navigator.of(context).popUntil((r) => r.isFirst);
        }),
        children: [
          const PageHeader(eyebrow: 'Make it personal', title: 'Your style space', showBack: true),
          const SizedBox(height: AppSpace.xl),
          SoftCard(
            color: AppColors.lilac,
            padding: const EdgeInsets.all(AppSpace.lg),
            child: Row(children: [
              CircleAvatar(
                radius: 36,
                backgroundColor: AppColors.mint,
                child: Text(user?.initial ?? 'O', style: AppText.script(38)),
              ),
              const SizedBox(width: AppSpace.lg),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(user?.name ?? 'My profile',
                      style: AppText.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                  const SizedBox(height: 4),
                  Text(descriptor, style: AppText.meta.copyWith(fontSize: 14)),
                ]),
              ),
            ]),
          ),
          const SizedBox(height: AppSpace.xl),
          SettingsTile(title: 'Style preferences', onTap: () => push(const StylePreferencesScreen())),
          SettingsTile(title: 'Colour palette', onTap: () => push(const ColourPaletteScreen())),
          SettingsTile(
            title: 'Your style signature',
            subtitle: taste.interactions == 0 ? 'Learns from your likes and saves' : 'Learnt from ${taste.interactions} reactions',
            onTap: () => push(const StyleSignatureScreen()),
          ),
          SettingsTile(title: 'Notifications', onTap: () => push(const NotificationsScreen())),
          SettingsTile(title: 'Privacy & settings', onTap: () => push(const PrivacySettingsScreen())),
        ],
      ),
    );
  }
}
