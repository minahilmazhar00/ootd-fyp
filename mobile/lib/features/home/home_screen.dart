import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/tokens.dart';
import '../../core/widgets/buttons.dart';
import '../../core/widgets/layout.dart';
import '../../core/widgets/states.dart';
import '../../core/widgets/wardrobe_widgets.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';
import '../../state/wardrobe_state.dart';
import '../closet/add_item_screen.dart';
import '../mannequin/mannequin_screen.dart';
import '../planner/planner_screen.dart';
import '../profile/profile_screen.dart';
import '../profile/settings_screens.dart';
import '../rediscover/rediscover_screen.dart';
import '../saved/look_detail_screen.dart';
import '../shell/home_shell.dart';

const _weekdays = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];

/// Screen 05: "Hello, lovely!"
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final today = DateTime.now();
    final planned = ref.watch(plannerProvider)[PlannerNotifier.keyOf(today)];
    final saved = ref.watch(savedLooksProvider).value ?? [];
    final closet = ref.watch(closetProvider);
    final underworn = ref.watch(underwornProvider).value ?? [];
    void push(Widget page) => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => page));

    return Scaffold(
      body: ScreenBody(
        onRefresh: () => ref.read(closetProvider.notifier).refresh(),
        children: [
          PageHeader(
            eyebrow: '${_weekdays[today.weekday - 1]} · Your style space',
            title: 'Hello, ${settings.firstName}!',
            subtitle: 'What are we wearing today?',
            trailing: Pressable(
              onTap: () => push(const ProfileScreen()),
              semanticLabel: 'Open profile',
              child: CircleAvatar(
                radius: 20,
                backgroundColor: AppColors.mint,
                child: Text(settings.initial, style: AppText.script(24)),
              ),
            ),
          ),
          const SizedBox(height: AppSpace.xl),
          if (settings.demoMode) DemoBanner(onTap: () => push(const PrivacySettingsScreen())),
          _HeroCard(planned: planned, latest: saved.isEmpty ? null : saved.first, closet: closet),
          const SizedBox(height: AppSpace.xl),
          const SectionTitle('Your quick picks'),
          Wrap(spacing: AppSpace.sm, runSpacing: AppSpace.sm, children: [
            PillChip('Style me', color: AppColors.mint, onTap: () => ref.read(tabProvider.notifier).go(Tabs.stylist)),
            PillChip('Add item', color: AppColors.lilac, onTap: () => push(const AddItemScreen())),
            PillChip('Plan look', color: AppColors.peach, onTap: () => push(const PlannerScreen())),
            PillChip('Try it on', color: AppColors.sky, onTap: () => push(const MannequinScreen())),
          ]),
          if (underworn.isNotEmpty) ...[
            const SizedBox(height: AppSpace.xl),
            _RediscoverCard(items: underworn, onTap: () => push(const RediscoverScreen())),
          ],
          const ScriptNote('Little moments, big style.'),
        ],
      ),
    );
  }
}

class _HeroCard extends ConsumerWidget {
  final SavedLook? planned;
  final SavedLook? latest;
  final AsyncValue<List<Item>> closet;

  const _HeroCard({required this.planned, required this.latest, required this.closet});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final look = planned ?? latest;
    final List<Item> items;
    final String title;
    final String meta;
    final VoidCallback? onTap;
    final offline = look == null && closet.hasError && !closet.isLoading;
    if (offline) {
      items = [];
      title = "Can't reach your closet";
      meta = 'Your OOTD server is offline. Try again, or explore with the demo wardrobe.';
      onTap = null;
    } else if (look != null) {
      items = look.items;
      title = planned != null ? "Today's plan: ${look.name}" : 'Wear it again: ${look.name}';
      meta = look.items.map((i) => i.displayName.toLowerCase()).take(3).join(' + ');
      onTap = () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => LookDetailScreen(look: look)));
    } else {
      items = closet.value?.take(3).toList() ?? [];
      title = items.isEmpty ? 'Start your digital closet' : 'A soft start to the week';
      meta = items.isEmpty
          ? 'Add a few pieces and your stylist takes it from there'
          : 'Tap to let your stylist put a look together';
      onTap = () => items.isEmpty
          ? Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const AddItemScreen()))
          : ref.read(tabProvider.notifier).go(Tabs.stylist);
    }
    return SoftCard(
      color: AppColors.lilac,
      radius: 28,
      onTap: onTap,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        items.isEmpty
            ? Container(
                height: 150,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: AppColors.imageWell, borderRadius: BorderRadius.circular(AppRadii.lg)),
                child: closet.isLoading
                    ? null
                    : Icon(offline ? Icons.cloud_off_rounded : Icons.add_a_photo_outlined,
                        size: 40, color: offline ? AppColors.error : AppColors.cocoa),
              )
            : OutfitStrip(items: items, height: 150),
        Padding(
          padding: const EdgeInsets.fromLTRB(AppSpace.sm, AppSpace.lg, AppSpace.sm, AppSpace.sm),
          child: Text(title, style: AppText.title.copyWith(color: AppColors.cocoa)),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(AppSpace.sm, 0, AppSpace.sm, AppSpace.sm),
          child: Text(meta, style: AppText.body.copyWith(fontSize: 15)),
        ),
        if (offline)
          Padding(
            padding: const EdgeInsets.fromLTRB(AppSpace.sm, AppSpace.sm, AppSpace.sm, AppSpace.sm),
            child: Wrap(spacing: AppSpace.sm, runSpacing: AppSpace.sm, children: [
              SmallPillButton(
                label: 'Try again',
                icon: Icons.refresh_rounded,
                onTap: () => ref.read(closetProvider.notifier).refresh(),
              ),
              SmallPillButton(
                label: 'Use demo wardrobe',
                onTap: () => ref.read(settingsProvider.notifier).update((s) => s.copyWith(demoMode: true)),
              ),
            ]),
          ),
      ]),
    );
  }
}

class _RediscoverCard extends StatelessWidget {
  final List<Item> items;
  final VoidCallback onTap;
  const _RediscoverCard({required this.items, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return SoftCard(
      onTap: onTap,
      padding: const EdgeInsets.all(AppSpace.lg),
      child: Row(children: [
        SizedBox(
          width: 64,
          height: 64,
          child: ItemImage(item: items.first, radius: AppRadii.md),
        ),
        const SizedBox(width: AppSpace.lg),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Rediscover your closet', style: AppText.cardTitle),
            const SizedBox(height: 2),
            Text(
              '${items.length} ${items.length == 1 ? 'piece hasn\'t' : 'pieces haven\'t'} been worn in 21+ days',
              style: AppText.meta,
            ),
          ]),
        ),
        Text('›', style: AppText.title.copyWith(color: AppColors.muted)),
      ]),
    );
  }
}
