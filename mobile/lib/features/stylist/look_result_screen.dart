import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/tokens.dart';
import '../../core/widgets/buttons.dart';
import '../../core/widgets/layout.dart';
import '../../core/widgets/states.dart';
import '../../core/widgets/wardrobe_widgets.dart';
import '../../data/models.dart';
import '../../data/taxonomy.dart';
import '../../state/app_state.dart';
import '../../state/wardrobe_state.dart';
import '../closet/add_item_screen.dart';
import '../closet/item_detail_screen.dart';
import '../mannequin/mannequin_screen.dart';
import '../shell/home_shell.dart';

/// Loads StyleSense outfits, then re-ranks them with the user's learnt taste.
final lookResultsProvider = FutureProvider.autoDispose.family<LookResults, ({String mood, int? anchorId})>((
  ref,
  args,
) async {
  final result = await ref.read(repositoryProvider).recommend(args.mood, anchorId: args.anchorId, limit: 3);
  return LookResults(ref.read(tasteProvider.notifier).personalise(result.looks), message: result.message);
});

/// Screen 09: "Your look is ready!" with up to three options, the reasoning, and feedback.
class LookResultScreen extends ConsumerStatefulWidget {
  final String moodKey;
  final Item? anchor;
  final String? occasion;

  const LookResultScreen({super.key, required this.moodKey, this.anchor, this.occasion});

  @override
  ConsumerState<LookResultScreen> createState() => _LookResultScreenState();
}

class _LookResultScreenState extends ConsumerState<LookResultScreen> {
  final _pages = PageController();
  int _index = 0;
  final Map<int, bool> _feedback = {}; // look index -> liked?
  final Set<int> _saved = {};
  bool _saving = false;

  ({String mood, int? anchorId}) get _args => (mood: widget.moodKey, anchorId: widget.anchor?.id);

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  Future<void> _react(Look look, bool liked, int count) async {
    setState(() => _feedback[_index] = liked);
    final id = look.recommendationId;
    if (id != null && ref.read(settingsProvider).learnFromFeedback) {
      try {
        await ref.read(repositoryProvider).lookFeedback(id, liked: liked);
      } catch (_) {
        // The like / pass still counts on this phone; only its server record is missed.
      }
    }
    await ref.read(tasteProvider.notifier).feedback(look, liked ? 1 : -1);
    if (!mounted) return;
    if (!liked && _index < count - 1) {
      _pages.nextPage(duration: AppMotion.medium, curve: AppMotion.curve);
      showToast(context, "Noted. Here's another idea", icon: Icons.swap_horiz_rounded, aboveBottomAction: true);
    } else {
      showToast(
        context,
        liked ? "Noted. I'll remember you love this" : 'Noted. I\'ll steer away from this',
        icon: liked ? Icons.favorite_rounded : Icons.thumb_down_alt_outlined,
        aboveBottomAction: true,
      );
    }
  }

  Future<void> _save(Look look) async {
    final controller = TextEditingController(text: 'The ${moodByKey(look.moodKey).label.toLowerCase()} edit');
    final name = await showDialog<String>(
      context: context,
      builder: (context) => Dialog(
        child: Padding(
          padding: const EdgeInsets.all(AppSpace.xl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Name this look', style: AppText.title),
              const SizedBox(height: AppSpace.lg),
              TextField(
                controller: controller,
                autofocus: true,
                style: AppText.bodyInk,
                onSubmitted: (v) => Navigator.pop(context, v),
                decoration: InputDecoration(
                  filled: true,
                  fillColor: AppColors.imageWell,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AppRadii.md),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              const SizedBox(height: AppSpace.lg),
              OotdButton.primary('Save to lookbook', onPressed: () => Navigator.pop(context, controller.text)),
            ],
          ),
        ),
      ),
    );
    if (name == null || name.trim().isEmpty) return;
    setState(() => _saving = true);
    try {
      await ref.read(savedLooksProvider.notifier).save(look, name.trim());
      await ref.read(tasteProvider.notifier).feedback(look, 1.5); // saving is the strongest signal
      if (!mounted) return;
      setState(() => _saved.add(_index));
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Saved "${name.trim()}" to your lookbook'),
          persist: false, // snackbars with an action otherwise stay until dismissed
          duration: const Duration(seconds: 5),
          action: SnackBarAction(
            label: 'View',
            textColor: AppColors.lilac,
            onPressed: () {
              Navigator.of(context).popUntil((r) => r.isFirst);
              ref.read(tabProvider.notifier).go(Tabs.saved);
            },
          ),
        ),
      );
    } catch (e) {
      if (mounted) showToast(context, '$e', icon: Icons.error_outline_rounded, aboveBottomAction: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final mood = moodByKey(widget.moodKey);
    final results = ref.watch(lookResultsProvider(_args));
    final looks = results.value?.looks ?? [];
    final current = looks.isEmpty ? null : looks[_index.clamp(0, looks.length - 1)];

    return Scaffold(
      body: ScreenBody(
        bottom: current == null
            ? null
            : OotdButton.primary(
                _saved.contains(_index) ? 'Saved to lookbook' : 'Save this outfit',
                loading: _saving,
                onPressed: _saved.contains(_index) ? null : () => _save(current),
              ),
        children: [
          PageHeader(
            eyebrow: 'Styled for you',
            title: results.isLoading
                ? 'Styling…'
                : looks.isEmpty
                ? 'Almost there'
                : 'Your look is ready!',
            subtitle:
                '${mood.label} · ${widget.occasion != null ? 'For ${widget.occasion!.toLowerCase()}' : mood.tagline}'
                '${widget.anchor != null ? ' · built around ${widget.anchor!.displayName.toLowerCase()}' : ''}',
            showBack: true,
          ),
          const SizedBox(height: AppSpace.xl),
          ...results.when(
            loading: () => [const SoftLoader(caption: 'Styling from your closet…')],
            error: (e, _) => [ErrorState(message: '$e', onRetry: () => ref.invalidate(lookResultsProvider(_args)))],
            data: (result) => result.looks.isEmpty
                ? [
                    EmptyState(
                      icon: Icons.checkroom_rounded,
                      title: 'Your closet needs a few more pieces',
                      message:
                          result.message ?? 'Add at least one top and one bottom, or a dress, so I can build a complete look.',
                      actionLabel: 'Add a piece',
                      onAction: () =>
                          Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const AddItemScreen())),
                    ),
                  ]
                : [
                    SizedBox(
                      height: _collageHeight(context, looks),
                      child: PageView.builder(
                        controller: _pages,
                        itemCount: looks.length,
                        onPageChanged: (i) => setState(() => _index = i),
                        itemBuilder: (context, i) => Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 2),
                          child: OutfitCollage(
                            items: looks[i].mainItems.isEmpty ? looks[i].orderedItems : looks[i].mainItems,
                            onItemTap: (item) => Navigator.push(
                              context,
                              MaterialPageRoute<void>(builder: (_) => ItemDetailScreen(itemId: item.id)),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: AppSpace.md),
                    _LookPager(count: looks.length, index: _index, personalised: current!.personalised),
                    if (current.finishingTouches.isNotEmpty) ...[
                      const SizedBox(height: AppSpace.xl),
                      Text('Finishing touches', style: AppText.title),
                      const SizedBox(height: AppSpace.md),
                      SizedBox(
                        height: 96,
                        child: Row(
                          children: [
                            for (final t in current.finishingTouches) ...[
                              AspectRatio(
                                aspectRatio: 1,
                                child: Pressable(
                                  onTap: () => Navigator.push(
                                    context,
                                    MaterialPageRoute<void>(builder: (_) => ItemDetailScreen(itemId: t.id)),
                                  ),
                                  child: ItemImage(item: t, radius: AppRadii.md),
                                ),
                              ),
                              const SizedBox(width: AppSpace.sm),
                            ],
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: AppSpace.xl),
                    Text('Why it works', style: AppText.title),
                    const SizedBox(height: AppSpace.sm),
                    Text(current.reason, style: AppText.body),
                    const SizedBox(height: AppSpace.lg),
                    _ScoreBars(look: current),
                    const SizedBox(height: AppSpace.xl),
                    Row(
                      children: [
                        Expanded(
                          child: PillChip(
                            'Love it',
                            icon: Icons.favorite_border_rounded,
                            color: AppColors.mint,
                            selected: _feedback[_index] == true,
                            onTap: () => _react(current, true, looks.length),
                          ),
                        ),
                        const SizedBox(width: AppSpace.sm),
                        Expanded(
                          child: PillChip(
                            'Not for me',
                            icon: Icons.swap_horiz_rounded,
                            color: AppColors.peach,
                            selected: _feedback[_index] == false,
                            onTap: () => _react(current, false, looks.length),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpace.sm),
                    Row(
                      children: [
                        Expanded(
                          child: PillChip(
                            'Try it on',
                            icon: Icons.accessibility_new_rounded,
                            color: AppColors.sky,
                            onTap: () => Navigator.push(
                              context,
                              MaterialPageRoute<void>(builder: (_) => MannequinScreen(initial: current.orderedItems)),
                            ),
                          ),
                        ),
                        const SizedBox(width: AppSpace.sm),
                        Expanded(
                          child: PillChip(
                            'Wore it today',
                            icon: Icons.check_rounded,
                            color: AppColors.lilac,
                            onTap: () async {
                              try {
                                await ref.read(wearLogProvider.notifier).wore(current.orderedItems);
                                if (context.mounted) showToast(context, 'Logged for today. Looking good!', aboveBottomAction: true);
                              } catch (e) {
                                if (context.mounted) showToast(context, '$e', icon: Icons.error_outline_rounded, aboveBottomAction: true);
                              }
                            },
                          ),
                        ),
                      ],
                    ),
                  ],
          ),
        ],
      ),
    );
  }

  double _collageHeight(BuildContext context, List<Look> looks) {
    final width = MediaQuery.sizeOf(context).width - AppSpace.xl * 2;
    final maxMain = looks
        .map((l) => (l.mainItems.isEmpty ? l.orderedItems : l.mainItems).length)
        .reduce((a, b) => a > b ? a : b);
    final rows = (maxMain / 2).ceil();
    return rows * (width / 2) + 8;
  }
}

class _LookPager extends StatelessWidget {
  final int count;
  final int index;
  final bool personalised;
  const _LookPager({required this.count, required this.index, required this.personalised});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Text('Look ${index + 1} of $count', style: AppText.meta),
        const SizedBox(width: AppSpace.sm),
        for (var i = 0; i < count; i++)
          AnimatedContainer(
            duration: AppMotion.medium,
            margin: const EdgeInsets.only(right: 5),
            width: i == index ? 16 : 6,
            height: 6,
            decoration: BoxDecoration(
              color: i == index ? AppColors.cocoa : AppColors.lilac,
              borderRadius: BorderRadius.circular(AppRadii.pill),
            ),
          ),
        const Spacer(),
        if (personalised) const TagBadge('Picked for you', color: AppColors.lilac),
        if (count > 1 && !personalised) Text('Swipe for more ›', style: AppText.meta),
      ],
    );
  }
}

class _ScoreBars extends StatelessWidget {
  final Look look;
  const _ScoreBars({required this.look});

  @override
  Widget build(BuildContext context) {
    final rows = [
      ('Mood fit', look.breakdown['mood_fit'] ?? 0, AppColors.lilac),
      ('Colour harmony', look.breakdown['colour_harmony'] ?? 0, AppColors.mint),
      ('Finishing touches', look.breakdown['accessories'] ?? 0, AppColors.sky),
    ];
    return SoftCard(
      padding: const EdgeInsets.all(AppSpace.lg),
      child: Column(
        children: [
          Row(
            children: [
              Text('Match score', style: AppText.cardTitle),
              const Spacer(),
              Text('${(look.score * 100).round()}%', style: AppText.title.copyWith(color: AppColors.cocoa)),
            ],
          ),
          const SizedBox(height: AppSpace.md),
          for (final (label, value, colour) in rows)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpace.sm),
              child: Row(
                children: [
                  SizedBox(width: 128, child: Text(label, style: AppText.meta)),
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(AppRadii.pill),
                      child: TweenAnimationBuilder<double>(
                        tween: Tween(begin: 0, end: value.clamp(0, 1)),
                        duration: const Duration(milliseconds: 700),
                        curve: AppMotion.curve,
                        builder: (context, v, _) => LinearProgressIndicator(
                          value: v,
                          minHeight: 8,
                          backgroundColor: AppColors.imageWell,
                          valueColor: AlwaysStoppedAnimation(Color.lerp(colour, AppColors.cocoa, 0.35)!),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpace.sm),
                  SizedBox(
                    width: 44,
                    child: Text('${(value * 100).round()}%', style: AppText.meta, textAlign: TextAlign.right),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
