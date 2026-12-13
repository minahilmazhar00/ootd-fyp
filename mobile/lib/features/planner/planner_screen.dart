import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/tokens.dart';
import '../../core/widgets/buttons.dart';
import '../../core/widgets/layout.dart';
import '../../core/widgets/states.dart';
import '../../data/models.dart';
import '../../state/wardrobe_state.dart';
import '../saved/look_detail_screen.dart';
import '../saved/saved_screen.dart';
import '../shell/home_shell.dart';

const _short = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _long = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];

String weekdayName(DateTime d) => _long[d.weekday - 1];

/// Monday..Sunday of the current week.
List<DateTime> currentWeek() {
  final now = DateTime.now();
  final monday = DateTime(
    now.year,
    now.month,
    now.day,
  ).subtract(Duration(days: now.weekday - 1));
  return [for (var i = 0; i < 7; i++) monday.add(Duration(days: i))];
}

/// Asks which day of this week to plan for.
Future<DateTime?> pickPlanDay(BuildContext context) =>
    showModalBottomSheet<DateTime>(
      context: context,
      builder: (context) => Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpace.xl,
          0,
          AppSpace.xl,
          AppSpace.xl,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Which day?', style: AppText.title),
            const SizedBox(height: AppSpace.lg),
            Wrap(
              spacing: AppSpace.sm,
              runSpacing: AppSpace.sm,
              children: [
                for (final d in currentWeek())
                  PillChip(
                    _short[d.weekday - 1],
                    onTap: () => Navigator.pop(context, d),
                  ),
              ],
            ),
          ],
        ),
      ),
    );

/// Screen 11: "This week" - outfit planner.
class PlannerScreen extends ConsumerStatefulWidget {
  const PlannerScreen({super.key});

  @override
  ConsumerState<PlannerScreen> createState() => _PlannerScreenState();
}

class _PlannerScreenState extends ConsumerState<PlannerScreen> {
  late DateTime _day = DateTime(
    DateTime.now().year,
    DateTime.now().month,
    DateTime.now().day,
  );

  Future<void> _planAnother() async {
    final looks = ref.read(savedLooksProvider).value ?? [];
    final chosen = await showModalBottomSheet<SavedLook>(
      context: context,
      isScrollControlled: true,
      builder: (context) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.7,
        maxChildSize: 0.92,
        builder: (context, controller) => ListView(
          controller: controller,
          padding: const EdgeInsets.fromLTRB(
            AppSpace.xl,
            0,
            AppSpace.xl,
            AppSpace.xl,
          ),
          children: [
            Text('Plan ${weekdayName(_day)}', style: AppText.title),
            const SizedBox(height: AppSpace.lg),
            if (looks.isEmpty)
              EmptyState(
                icon: Icons.bookmark_border_rounded,
                color: AppColors.lilac,
                title: 'Save a look first',
                message: 'Planned outfits come from your lookbook.',
                actionLabel: 'Style a new look',
                onAction: () {
                  Navigator.pop(context);
                  Navigator.of(this.context).popUntil((r) => r.isFirst);
                  ref.read(tabProvider.notifier).go(Tabs.stylist);
                },
              ),
            for (final look in looks) ...[
              SavedLookCard(
                look: look,
                onTap: () => Navigator.pop(context, look),
              ),
              const SizedBox(height: AppSpace.md),
            ],
          ],
        ),
      ),
    );
    if (chosen == null) return;
    try {
      await ref.read(plannerProvider.notifier).plan(_day, chosen);
      if (mounted) {
        showToast(context, '${chosen.name} planned for ${weekdayName(_day)}');
      }
    } catch (e) {
      if (mounted) showToast(context, '$e', icon: Icons.error_outline_rounded);
    }
  }

  @override
  Widget build(BuildContext context) {
    final planState = ref.watch(plannerProvider);
    final plan = planState.value ?? const <String, SavedLook>{};
    final week = currentWeek();
    final look = plan[PlannerNotifier.keyOf(_day)];
    return Scaffold(
      body: ScreenBody(
        bottom: OotdButton.primary(
          look == null ? 'Plan an outfit' : 'Plan another outfit',
          onPressed: _planAnother,
        ),
        children: [
          const PageHeader(
            eyebrow: 'Plan ahead',
            title: 'This week',
            subtitle: 'A little planning, a lot less stress.',
            showBack: true,
          ),
          const SizedBox(height: AppSpace.lg),
          Row(
            children: [
              for (final d in week)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    child: Pressable(
                      onTap: () => setState(() => _day = d),
                      semanticLabel: weekdayName(d),
                      child: AnimatedContainer(
                        duration: AppMotion.medium,
                        height: 46,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: d == _day ? AppColors.cocoa : AppColors.lilac,
                          borderRadius: BorderRadius.circular(AppRadii.pill),
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              _short[d.weekday - 1],
                              style: AppText.chip.copyWith(
                                fontSize: 14,
                                color: d == _day
                                    ? AppColors.white
                                    : AppColors.ink,
                              ),
                            ),
                            if (plan.containsKey(PlannerNotifier.keyOf(d)))
                              Container(
                                margin: const EdgeInsets.only(top: 2),
                                width: 4,
                                height: 4,
                                decoration: BoxDecoration(
                                  color: d == _day
                                      ? AppColors.white
                                      : AppColors.cocoa,
                                  shape: BoxShape.circle,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: AppSpace.xl),
          if (planState.hasError && !planState.isLoading)
            ErrorState(
              message: '${planState.error}',
              onRetry: () => ref.invalidate(plannerProvider),
            )
          else if (planState.isLoading && !planState.hasValue)
            const SoftLoader(caption: 'Opening your planner…')
          else
            AnimatedSwitcher(
              duration: AppMotion.medium,
              child: look == null
                  ? SoftCard(
                      key: ValueKey('empty-$_day'),
                      padding: const EdgeInsets.all(AppSpace.xl),
                      child: Column(
                        children: [
                          Text(
                            'Nothing planned for ${weekdayName(_day)}',
                            style: AppText.script(28),
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: AppSpace.sm),
                          Text(
                            'Pick a look from your lookbook and your morning is sorted.',
                            style: AppText.body,
                            textAlign: TextAlign.center,
                          ),
                        ],
                      ),
                    )
                  : Column(
                      key: ValueKey('look-$_day'),
                      children: [
                        SavedLookCard(
                          look: look,
                          title: '${weekdayName(_day)} · ${look.name}',
                          meta: 'Planned',
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute<void>(
                              builder: (_) => LookDetailScreen(look: look),
                            ),
                          ),
                        ),
                        const SizedBox(height: AppSpace.sm),
                        OotdButton.ghost(
                          'Clear ${weekdayName(_day)}',
                          onPressed: () async {
                            try {
                              await ref
                                  .read(plannerProvider.notifier)
                                  .clear(_day);
                            } catch (e) {
                              if (context.mounted) {
                                showToast(
                                  context,
                                  '$e',
                                  icon: Icons.error_outline_rounded,
                                );
                              }
                            }
                          },
                        ),
                      ],
                    ),
            ),
        ],
      ),
    );
  }
}
