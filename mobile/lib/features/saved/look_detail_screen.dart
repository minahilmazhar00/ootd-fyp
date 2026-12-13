import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/tokens.dart';
import '../../core/widgets/buttons.dart';
import '../../core/widgets/layout.dart';
import '../../core/widgets/wardrobe_widgets.dart';
import '../../data/models.dart';
import '../../data/taxonomy.dart';
import '../../state/wardrobe_state.dart';
import '../closet/item_detail_screen.dart';
import '../mannequin/mannequin_screen.dart';
import '../planner/planner_screen.dart';
import 'saved_screen.dart';

/// A saved look: collage, why it works, plan / try on / wear / delete.
class LookDetailScreen extends ConsumerWidget {
  final SavedLook look;
  const LookDetailScreen({super.key, required this.look});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final closetIds = ref.watch(closetProvider).value?.map((i) => i.id).toSet();
    final missing = closetIds == null ? 0 : look.items.where((i) => !closetIds.contains(i.id)).length;

    return Scaffold(
      body: ScreenBody(
        bottom: OotdButton.primary('Plan this look', icon: Icons.event_outlined, onPressed: () async {
          final day = await pickPlanDay(context);
          if (day == null) return;
          try {
            await ref.read(plannerProvider.notifier).plan(day, look);
            if (context.mounted) showToast(context, 'Planned for ${weekdayName(day)}', aboveBottomAction: true);
          } catch (e) {
            if (context.mounted) showToast(context, '$e', icon: Icons.error_outline_rounded, aboveBottomAction: true);
          }
        }),
        children: [
          PageHeader(
            eyebrow: 'Lookbook · ${moodByKey(look.moodKey).label}',
            title: look.name,
            subtitle: savedWhen(look.savedAt),
            showBack: true,
          ),
          const SizedBox(height: AppSpace.xl),
          OutfitCollage(
            items: look.items,
            onItemTap: closetIds == null
                ? null
                : (item) {
                    if (closetIds.contains(item.id)) {
                      Navigator.push(context, MaterialPageRoute<void>(builder: (_) => ItemDetailScreen(itemId: item.id)));
                    }
                  },
          ),
          if (missing > 0) ...[
            const SizedBox(height: AppSpace.md),
            SoftCard(
              color: AppColors.peach,
              child: Text(
                '$missing ${missing == 1 ? 'piece has' : 'pieces have'} since left your closet.',
                style: AppText.meta.copyWith(color: AppColors.cocoa),
              ),
            ),
          ],
          if (look.reason != null) ...[
            const SizedBox(height: AppSpace.xl),
            Text('Why it works', style: AppText.title),
            const SizedBox(height: AppSpace.sm),
            Text(look.reason!, style: AppText.body),
          ],
          const SizedBox(height: AppSpace.xl),
          Row(children: [
            Expanded(
              child: PillChip('Try it on', icon: Icons.accessibility_new_rounded, color: AppColors.sky, onTap: () {
                Navigator.push(context, MaterialPageRoute<void>(builder: (_) => MannequinScreen(initial: look.items)));
              }),
            ),
            const SizedBox(width: AppSpace.sm),
            Expanded(
              child: PillChip('Wore it today', icon: Icons.check_rounded, color: AppColors.mint, onTap: () async {
                try {
                  await ref.read(wearLogProvider.notifier).wore(look.items);
                  if (context.mounted) showToast(context, 'Logged for today', aboveBottomAction: true);
                } catch (e) {
                  if (context.mounted) showToast(context, '$e', icon: Icons.error_outline_rounded, aboveBottomAction: true);
                }
              }),
            ),
          ]),
          const SizedBox(height: AppSpace.lg),
          Center(
            child: OotdButton.ghost('Remove from lookbook', onPressed: () async {
              final ok = await confirmDialog(
                context,
                title: 'Remove "${look.name}"?',
                message: 'The pieces stay in your closet; only this saved look is removed.',
                confirmLabel: 'Remove look',
              );
              if (!ok) return;
              try {
                await ref.read(savedLooksProvider.notifier).remove(look);
                if (context.mounted) Navigator.pop(context);
              } catch (e) {
                if (context.mounted) showToast(context, '$e', icon: Icons.error_outline_rounded, aboveBottomAction: true);
              }
            }),
          ),
        ],
      ),
    );
  }
}
