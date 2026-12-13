import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/tokens.dart';
import '../../core/widgets/buttons.dart';
import '../../core/widgets/layout.dart';
import '../../core/widgets/states.dart';
import '../../core/widgets/wardrobe_widgets.dart';
import '../../data/models.dart';
import '../../data/taxonomy.dart';
import '../../state/wardrobe_state.dart';
import '../shell/home_shell.dart';
import 'look_detail_screen.dart';

String savedWhen(DateTime d) {
  final days = DateTime.now().difference(DateTime(d.year, d.month, d.day)).inDays;
  if (days <= 0) return 'Saved today';
  if (days == 1) return 'Saved yesterday';
  if (days < 7) return 'Saved $days days ago';
  return 'Saved ${d.day}/${d.month}/${d.year}';
}

/// Screen 10: "Saved looks" - the lookbook.
class SavedScreen extends ConsumerStatefulWidget {
  const SavedScreen({super.key});

  @override
  ConsumerState<SavedScreen> createState() => _SavedScreenState();
}

class _SavedScreenState extends ConsumerState<SavedScreen> {
  String? _mood;

  @override
  Widget build(BuildContext context) {
    final saved = ref.watch(savedLooksProvider);
    return Scaffold(
      body: ScreenBody(
        onRefresh: () => ref.read(savedLooksProvider.notifier).refresh(),
        children: [
          const PageHeader(
            eyebrow: 'Your little lookbook',
            title: 'Saved looks',
            subtitle: 'All the outfits worth repeating.',
          ),
          const SizedBox(height: AppSpace.xl),
          ...saved.when(
            loading: () => [const SoftLoader(caption: 'Flipping through your lookbook…')],
            error: (e, _) => [ErrorState(message: '$e', onRetry: () => ref.read(savedLooksProvider.notifier).refresh())],
            data: (looks) {
              if (looks.isEmpty) {
                return [
                  EmptyState(
                    icon: Icons.bookmark_border_rounded,
                    color: AppColors.lilac,
                    title: 'No saved looks yet',
                    message: 'When your stylist puts together something you love, save it here to wear again.',
                    actionLabel: 'Style me a look',
                    onAction: () => ref.read(tabProvider.notifier).go(Tabs.stylist),
                  ),
                ];
              }
              final moodsPresent = looks.map((l) => l.moodKey).toSet().toList();
              final shown = _mood == null ? looks : looks.where((l) => l.moodKey == _mood).toList();
              return [
                if (moodsPresent.length > 1) ...[
                  SizedBox(
                    height: 40,
                    child: ListView(scrollDirection: Axis.horizontal, children: [
                      PillChip('All', selected: _mood == null, onTap: () => setState(() => _mood = null)),
                      for (final m in moodsPresent) ...[
                        const SizedBox(width: AppSpace.sm),
                        PillChip(moodByKey(m).label,
                            color: moodByKey(m).color, selected: _mood == m, onTap: () => setState(() => _mood = m)),
                      ],
                    ]),
                  ),
                  const SizedBox(height: AppSpace.lg),
                ],
                for (final look in shown) ...[
                  SavedLookCard(
                    look: look,
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute<void>(builder: (_) => LookDetailScreen(look: look)),
                    ),
                  ),
                  const SizedBox(height: AppSpace.lg),
                ],
                const ScriptNote('Make more memories in these.'),
              ];
            },
          ),
        ],
      ),
    );
  }
}

class SavedLookCard extends StatelessWidget {
  final SavedLook look;
  final VoidCallback? onTap;
  final String? meta;
  final String? title;
  const SavedLookCard({super.key, required this.look, this.onTap, this.meta, this.title});

  @override
  Widget build(BuildContext context) {
    return SoftCard(
      onTap: onTap,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        OutfitStrip(items: look.items),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, AppSpace.lg, 4, 2),
          child: Text(title ?? look.name, style: AppText.title.copyWith(fontSize: 19)),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 4),
          child: Text(meta ?? '${moodByKey(look.moodKey).label} · ${savedWhen(look.savedAt)}', style: AppText.meta),
        ),
      ]),
    );
  }
}
