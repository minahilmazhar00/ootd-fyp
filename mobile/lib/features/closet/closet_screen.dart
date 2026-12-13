import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/tokens.dart';
import '../../core/widgets/buttons.dart';
import '../../core/widgets/fields.dart';
import '../../core/widgets/layout.dart';
import '../../core/widgets/states.dart';
import '../../core/widgets/wardrobe_widgets.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';
import '../../state/wardrobe_state.dart';
import 'add_item_screen.dart';
import 'item_detail_screen.dart';

const _filters = <(String?, String, Color)>[
  (null, 'All', AppColors.lilac),
  ('top', 'Tops', AppColors.lilac),
  ('bottom', 'Bottoms', AppColors.mint),
  ('one_piece', 'Dresses', AppColors.sky),
  ('layer', 'Layers', AppColors.peach),
  ('shoes', 'Shoes', AppColors.lilac),
  ('jewellery', 'Jewellery', AppColors.mint),
  ('bag', 'Bags', AppColors.sky),
];

/// Screen 06: "My closet" (the Digital Vault).
class ClosetScreen extends ConsumerStatefulWidget {
  const ClosetScreen({super.key});

  @override
  ConsumerState<ClosetScreen> createState() => _ClosetScreenState();
}

class _ClosetScreenState extends ConsumerState<ClosetScreen> {
  String? _slot;
  bool _searching = false;
  String _query = '';
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  bool _matches(Item i) {
    if (_slot != null && i.slot != _slot) return false;
    if (_query.isEmpty) return true;
    final q = _query.toLowerCase();
    return [i.displayName, i.category, i.colour, i.material, ...i.moodTags]
        .whereType<String>()
        .any((s) => s.toLowerCase().contains(q));
  }

  Future<void> _delete(Item item) async {
    final ok = await confirmDialog(
      context,
      title: 'Remove ${item.displayName}?',
      message: 'This piece and its photo will be removed from your closet.',
      confirmLabel: 'Remove piece',
    );
    if (!ok || !mounted) return;
    try {
      await ref.read(closetProvider.notifier).remove(item);
      if (mounted) showToast(context, '${item.displayName} removed');
    } catch (e) {
      if (mounted) showToast(context, '$e', icon: Icons.error_outline_rounded);
    }
  }

  @override
  Widget build(BuildContext context) {
    final closet = ref.watch(closetProvider);
    void push(Widget page) => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => page));

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          color: AppColors.cocoa,
          onRefresh: () => ref.read(closetProvider.notifier).refresh(),
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(AppSpace.xl, AppSpace.lg, AppSpace.xl, 0),
                sliver: SliverList.list(children: [
                  PageHeader(
                    eyebrow: 'Your collection',
                    title: 'My closet',
                    subtitle: 'All your favourites, in one place.',
                    trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                      SmallPillButton(
                        icon: _searching ? Icons.close_rounded : Icons.search_rounded,
                        onTap: () => setState(() {
                          _searching = !_searching;
                          if (!_searching) {
                            _search.clear();
                            _query = '';
                          }
                        }),
                      ),
                      const SizedBox(width: AppSpace.sm),
                      SmallPillButton(icon: Icons.add_rounded, label: 'Add', onTap: () => push(const AddItemScreen())),
                    ]),
                  ),
                  AnimatedSize(
                    duration: AppMotion.medium,
                    curve: AppMotion.curve,
                    child: _searching
                        ? Padding(
                            padding: const EdgeInsets.only(top: AppSpace.lg),
                            child: TextField(
                              controller: _search,
                              autofocus: true,
                              style: AppText.bodyInk,
                              onChanged: (v) => setState(() => _query = v.trim()),
                              decoration: ootdInputDecoration('Search by name, colour, mood…',
                                  prefix: const Icon(Icons.search_rounded, color: AppColors.muted)),
                            ),
                          )
                        : const SizedBox(width: double.infinity),
                  ),
                  const SizedBox(height: AppSpace.lg),
                  if (ref.watch(settingsProvider).demoMode) const DemoBanner(),
                ]),
              ),
              SliverToBoxAdapter(
                child: SizedBox(
                  height: 40,
                  child: ListView.separated(
                    padding: AppSpace.screen,
                    scrollDirection: Axis.horizontal,
                    itemCount: _filters.length,
                    separatorBuilder: (_, _) => const SizedBox(width: AppSpace.sm),
                    itemBuilder: (context, i) {
                      final (slot, label, colour) = _filters[i];
                      return PillChip(label, color: colour, selected: _slot == slot, onTap: () => setState(() => _slot = slot));
                    },
                  ),
                ),
              ),
              const SliverToBoxAdapter(child: SizedBox(height: AppSpace.lg)),
              ...closet.when(
                loading: () => [const SliverToBoxAdapter(child: SoftLoader(caption: 'Opening your closet…'))],
                error: (e, _) => [
                  SliverPadding(
                    padding: AppSpace.screen,
                    sliver: SliverToBoxAdapter(
                      child: ErrorState(
                        message: '$e',
                        onRetry: () => ref.read(closetProvider.notifier).refresh(),
                        altLabel: 'Use the demo wardrobe',
                        onAlt: () => ref.read(settingsProvider.notifier).update((s) => s.copyWith(demoMode: true)),
                      ),
                    ),
                  ),
                ],
                data: (items) {
                  final shown = items.where(_matches).toList();
                  if (items.isEmpty) {
                    return [
                      SliverPadding(
                        padding: AppSpace.screen,
                        sliver: SliverToBoxAdapter(
                          child: EmptyState(
                            icon: Icons.checkroom_rounded,
                            title: 'Your closet is waiting',
                            message: 'Snap your first piece and the AI will tag its category, colour and material.',
                            actionLabel: 'Add your first piece',
                            onAction: () => push(const AddItemScreen()),
                          ),
                        ),
                      ),
                    ];
                  }
                  if (shown.isEmpty) {
                    return [
                      SliverPadding(
                        padding: AppSpace.screen,
                        sliver: SliverToBoxAdapter(
                          child: EmptyState(
                            icon: Icons.search_off_rounded,
                            color: AppColors.lilac,
                            title: 'Nothing here yet',
                            message: _query.isNotEmpty ? 'No pieces match "$_query".' : 'No pieces in this group yet.',
                          ),
                        ),
                      ),
                    ];
                  }
                  return [
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(AppSpace.xl, 0, AppSpace.xl, AppSpace.xl),
                      sliver: SliverGrid.builder(
                        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 2,
                          mainAxisSpacing: AppSpace.md,
                          crossAxisSpacing: AppSpace.md,
                          childAspectRatio: 0.72,
                        ),
                        itemCount: shown.length,
                        itemBuilder: (context, i) => ItemCard(
                          item: shown[i],
                          badge: shown[i].aiUnsure ? 'Check tags' : null,
                          onTap: () => push(ItemDetailScreen(itemId: shown[i].id)),
                          onLongPress: () => _delete(shown[i]),
                        ),
                      ),
                    ),
                  ];
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}
