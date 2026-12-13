import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/tokens.dart';
import '../../core/widgets/layout.dart';
import '../../core/widgets/states.dart';
import '../../core/widgets/wardrobe_widgets.dart';
import '../../state/wardrobe_state.dart';
import '../stylist/stylist_screen.dart';

/// Fights "inventory blindness": pieces not worn in 21+ days, each one tap away from a new look.
class RediscoverScreen extends ConsumerWidget {
  const RediscoverScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final underworn = ref.watch(underwornProvider);
    final log = ref.read(wearLogProvider.notifier);
    return Scaffold(
      body: ScreenBody(children: [
        const PageHeader(
          eyebrow: 'Rediscover',
          title: 'Forgotten favourites',
          subtitle: "Pieces you haven't worn in three weeks. Tap one and we'll style it.",
          showBack: true,
        ),
        const SizedBox(height: AppSpace.xl),
        ...underworn.when(
          loading: () => [const SoftLoader()],
          error: (e, _) => [Text('$e', style: AppText.body)],
          data: (items) => items.isEmpty
              ? [
                  const EmptyState(
                    icon: Icons.favorite_border_rounded,
                    title: 'Everything gets worn',
                    message: 'Nothing has been sitting unworn for 21 days. Your closet is in full rotation!',
                  ),
                ]
              : [
                  GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 2,
                      mainAxisSpacing: AppSpace.md,
                      crossAxisSpacing: AppSpace.md,
                      childAspectRatio: 0.72,
                    ),
                    itemCount: items.length,
                    itemBuilder: (context, i) => ItemCard(
                      item: items[i],
                      badge: '${log.idleDays(items[i])} days idle',
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute<void>(builder: (_) => StylistScreen(anchor: items[i])),
                      ),
                    ),
                  ),
                  const ScriptNote('Old love, new look.'),
                ],
        ),
      ]),
    );
  }
}
