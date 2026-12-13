import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/tokens.dart';
import '../../core/widgets/layout.dart';
import '../../core/widgets/states.dart';
import '../../core/widgets/wardrobe_widgets.dart';
import '../../data/models.dart';
import '../../data/taxonomy.dart';
import '../../state/wardrobe_state.dart';
import '../shell/home_shell.dart';

/// "Your style signature": what the pattern-learning loop has picked up, plus closet make-up.
class StyleSignatureScreen extends ConsumerWidget {
  const StyleSignatureScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final taste = ref.watch(tasteProvider);
    final items = ref.watch(closetProvider).value ?? [];
    final topMoods = taste.top(taste.moods);
    final topColours = taste.top(taste.colours, 5);
    final topCats = taste.top(taste.categories);

    final bySlot = <String, int>{};
    for (final i in items) {
      if (i.slot != null) bySlot[i.slot!] = (bySlot[i.slot!] ?? 0) + 1;
    }

    return Scaffold(
      body: ScreenBody(children: [
        const PageHeader(
          eyebrow: 'Profile / Learning',
          title: 'Your style signature',
          subtitle: 'Built from every look you love, pass on and save.',
          showBack: true,
        ),
        const SizedBox(height: AppSpace.xl),
        if (taste.interactions == 0)
          EmptyState(
            icon: Icons.auto_awesome_rounded,
            color: AppColors.lilac,
            title: 'Still getting to know you',
            message: 'React to a few looks from your stylist and your signature will appear here.',
            actionLabel: 'Style me a look',
            onAction: () {
              Navigator.of(context).popUntil((r) => r.isFirst);
              ref.read(tabProvider.notifier).go(Tabs.stylist);
            },
          )
        else ...[
          SoftCard(
            color: AppColors.lilac,
            padding: const EdgeInsets.all(AppSpace.lg),
            child: Text(
              topMoods.isEmpty
                  ? 'Your taste is still taking shape.'
                  : 'You lean ${moodByKey(topMoods.first.key).label.toLowerCase()}'
                      '${topColours.isNotEmpty ? ', in ${topColours.take(2).map((e) => e.key).join(' and ')}' : ''}.',
              style: AppText.script(30),
            ),
          ),
          const SizedBox(height: AppSpace.xl),
          if (topMoods.isNotEmpty) ...[
            const SectionTitle('Moods you love'),
            for (final e in topMoods) _Bar(label: moodByKey(e.key).label, value: e.value, colour: moodByKey(e.key).color),
            const SizedBox(height: AppSpace.lg),
          ],
          if (topColours.isNotEmpty) ...[
            const SectionTitle('Colours you reach for'),
            Wrap(spacing: AppSpace.md, runSpacing: AppSpace.md, children: [
              for (final e in topColours)
                Column(children: [
                  ColourDot(e.key, size: 40),
                  const SizedBox(height: 4),
                  Text(capitalise(e.key), style: AppText.meta.copyWith(fontSize: 12)),
                ]),
            ]),
            const SizedBox(height: AppSpace.xl),
          ],
          if (topCats.isNotEmpty) ...[
            const SectionTitle('Favourite pieces'),
            for (final e in topCats) _Bar(label: capitalise(e.key), value: e.value, colour: AppColors.mint),
            const SizedBox(height: AppSpace.lg),
          ],
        ],
        const SectionTitle('Your closet at a glance'),
        SoftCard(
          padding: const EdgeInsets.all(AppSpace.lg),
          child: Column(children: [
            Row(children: [
              Text('${items.length}', style: AppText.display.copyWith(fontSize: 44)),
              const SizedBox(width: AppSpace.md),
              Text('pieces in your\ndigital vault', style: AppText.meta),
            ]),
            const SizedBox(height: AppSpace.md),
            for (final slot in slotOrder)
              if (bySlot[slot] != null)
                _Bar(
                  label: slotLabel(slot),
                  value: bySlot[slot]! / items.length,
                  colour: AppColors.accents[slotOrder.indexOf(slot) % 4],
                  trailing: '${bySlot[slot]}',
                ),
          ]),
        ),
      ]),
    );
  }
}

class _Bar extends StatelessWidget {
  final String label;
  final double value;
  final Color colour;
  final String? trailing;
  const _Bar({required this.label, required this.value, required this.colour, this.trailing});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.sm),
      child: Row(children: [
        SizedBox(width: 96, child: Text(label, style: AppText.meta)),
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(AppRadii.pill),
            child: LinearProgressIndicator(
              value: value.clamp(0.04, 1.0),
              minHeight: 10,
              backgroundColor: AppColors.imageWell,
              valueColor: AlwaysStoppedAnimation(Color.lerp(colour, AppColors.cocoa, 0.3)!),
            ),
          ),
        ),
        if (trailing != null) SizedBox(width: 32, child: Text(trailing!, style: AppText.meta, textAlign: TextAlign.right)),
      ]),
    );
  }
}
