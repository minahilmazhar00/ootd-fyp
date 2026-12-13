import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/tokens.dart';
import '../../core/widgets/buttons.dart';
import '../../core/widgets/fields.dart';
import '../../core/widgets/layout.dart';
import '../../core/widgets/wardrobe_widgets.dart';
import '../../data/models.dart';
import '../../data/taxonomy.dart';
import '../../state/app_state.dart';
import '../../state/wardrobe_state.dart';
import 'look_result_screen.dart';

/// Screen 08: "What's the vibe?" - the stylist's three-step flow from the proposal:
///   1. intent: a full look, or build around a piece you've chosen
///   2. mood (+ where you're headed), picked or typed in your own words
///   3. finishing touches (shoes, jewellery, bag) are added on the result screen
class StylistScreen extends ConsumerStatefulWidget {
  final Item? anchor;
  const StylistScreen({super.key, this.anchor});

  @override
  ConsumerState<StylistScreen> createState() => _StylistScreenState();
}

class _StylistScreenState extends ConsumerState<StylistScreen> {
  Item? _anchor;
  String? _mood;
  String? _occasion;
  String? _stylistReply;
  final _ask = TextEditingController();

  @override
  void initState() {
    super.initState();
    _anchor = widget.anchor;
    final favourites = ref.read(settingsProvider).favouriteMoods;
    if (favourites.length == 1) _mood = favourites.first;
  }

  @override
  void dispose() {
    _ask.dispose();
    super.dispose();
  }

  /// Tiny keyword-based intent parser (prototype of the proposal's NLP chatbot).
  void _understand(String text) {
    final words = text.toLowerCase();
    if (words.trim().isEmpty) return;
    String? mood;
    String? occasion;
    for (final o in occasions.keys) {
      if (words.contains(o.toLowerCase())) occasion = o;
    }
    for (final m in moods) {
      if (m.keywords.any(words.contains)) {
        mood = m.key;
        break;
      }
    }
    mood ??= occasion == null ? null : occasions[occasion];
    setState(() {
      if (mood != null) _mood = mood;
      if (occasion != null) _occasion = occasion;
      _stylistReply = mood == null
          ? "I didn't quite catch the vibe. Pick a mood below and I'll take it from there."
          : 'Sounds like a ${moodByKey(mood).label.toLowerCase()} day${occasion != null ? ' for ${occasion.toLowerCase()}' : ''}. '
                "I've set that up for you.";
    });
    _ask.clear();
    FocusScope.of(context).unfocus();
  }

  Future<void> _pickAnchor() async {
    final items = ref.read(closetProvider).value ?? [];
    final picked = await showModalBottomSheet<Item>(
      context: context,
      isScrollControlled: true,
      builder: (context) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.75,
        maxChildSize: 0.92,
        builder: (context, controller) => Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(AppSpace.xl, 0, AppSpace.xl, AppSpace.md),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text('Which piece are we styling?', style: AppText.title),
              ),
            ),
            Expanded(
              child: items.isEmpty
                  ? Center(child: Text('Your closet is empty.', style: AppText.body))
                  : GridView.builder(
                      controller: controller,
                      padding: const EdgeInsets.fromLTRB(AppSpace.xl, 0, AppSpace.xl, AppSpace.xl),
                      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 2,
                        mainAxisSpacing: AppSpace.md,
                        crossAxisSpacing: AppSpace.md,
                        childAspectRatio: 0.72,
                      ),
                      itemCount: items.length,
                      itemBuilder: (context, i) =>
                          ItemCard(item: items[i], onTap: () => Navigator.pop(context, items[i])),
                    ),
            ),
          ],
        ),
      ),
    );
    if (picked != null) setState(() => _anchor = picked);
  }

  void _styleMe() {
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => LookResultScreen(moodKey: _mood!, anchor: _anchor, occasion: _occasion),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final standalone = widget.anchor != null; // opened from an item, not the tab
    return Scaffold(
      body: ScreenBody(
        bottom: OotdButton.primary('Style me', onPressed: _mood == null ? null : _styleMe),
        children: [
          PageHeader(
            eyebrow: 'Your personal stylist',
            title: "What's the vibe?",
            subtitle: "Pick a mood and we'll style an outfit from your closet.",
            showBack: standalone,
          ),
          const SizedBox(height: AppSpace.xl),
          // ---- Step 1: intent ----
          Text('Start with', style: AppText.label),
          const SizedBox(height: AppSpace.sm),
          Row(
            children: [
              Expanded(
                child: _IntentCard(
                  title: 'A full look',
                  subtitle: 'Surprise me',
                  icon: Icons.auto_awesome_outlined,
                  selected: _anchor == null,
                  onTap: () => setState(() => _anchor = null),
                ),
              ),
              const SizedBox(width: AppSpace.md),
              Expanded(
                child: _anchor == null
                    ? _IntentCard(
                        title: 'A piece I love',
                        subtitle: 'Build around it',
                        icon: Icons.checkroom_outlined,
                        selected: false,
                        onTap: _pickAnchor,
                      )
                    : _AnchorCard(item: _anchor!, onTap: _pickAnchor),
              ),
            ],
          ),
          const SizedBox(height: AppSpace.xl),
          // ---- Step 2: mood, in words or by tapping ----
          TextField(
            controller: _ask,
            style: AppText.bodyInk,
            textInputAction: TextInputAction.send,
            onSubmitted: _understand,
            decoration: ootdInputDecoration(
              'Tell me where you\'re going… e.g. "office meeting"',
              suffix: IconButton(
                tooltip: 'Ask the stylist',
                icon: const Icon(Icons.arrow_upward_rounded, color: AppColors.cocoa),
                onPressed: () => _understand(_ask.text),
              ),
            ),
          ),
          AnimatedSwitcher(
            duration: AppMotion.medium,
            child: _stylistReply == null
                ? const SizedBox(height: AppSpace.lg)
                : Padding(
                    key: ValueKey(_stylistReply),
                    padding: const EdgeInsets.symmetric(vertical: AppSpace.md),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        CircleAvatar(
                          radius: 14,
                          backgroundColor: AppColors.lilac,
                          child: Text('o', style: AppText.script(18)),
                        ),
                        const SizedBox(width: AppSpace.sm),
                        Expanded(
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: AppSpace.md, vertical: 10),
                            decoration: const BoxDecoration(
                              color: AppColors.surface,
                              borderRadius: BorderRadius.only(
                                topRight: Radius.circular(AppRadii.md),
                                bottomLeft: Radius.circular(AppRadii.md),
                                bottomRight: Radius.circular(AppRadii.md),
                              ),
                            ),
                            child: Text(_stylistReply!, style: AppText.bodyInk.copyWith(fontSize: 14.5)),
                          ),
                        ),
                      ],
                    ),
                  ),
          ),
          GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: AppSpace.md,
            crossAxisSpacing: AppSpace.md,
            childAspectRatio: 1.45,
            children: [
              for (final m in moods)
                _MoodCard(mood: m, selected: _mood == m.key, onTap: () => setState(() => _mood = m.key)),
            ],
          ),
          const SizedBox(height: AppSpace.xl),
          Text('Where are you headed?', style: AppText.title),
          const SizedBox(height: AppSpace.md),
          Wrap(
            spacing: AppSpace.sm,
            runSpacing: AppSpace.sm,
            children: [
              for (final (i, o) in occasions.keys.indexed)
                PillChip(
                  o,
                  color: occasionColours[i % occasionColours.length],
                  selected: _occasion == o,
                  onTap: () => setState(() {
                    _occasion = _occasion == o ? null : o;
                    if (_occasion != null && _mood == null) _mood = occasions[o];
                  }),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MoodCard extends StatelessWidget {
  final MoodInfo mood;
  final bool selected;
  final VoidCallback onTap;
  const _MoodCard({required this.mood, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: onTap,
      semanticLabel: '${mood.label} mood${selected ? ', selected' : ''}',
      child: AnimatedContainer(
        duration: AppMotion.medium,
        curve: AppMotion.curve,
        padding: const EdgeInsets.all(AppSpace.lg),
        decoration: BoxDecoration(
          color: mood.color,
          borderRadius: BorderRadius.circular(AppRadii.xl),
          border: Border.all(color: selected ? AppColors.cocoa : Colors.transparent, width: 2),
        ),
        child: Stack(
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(mood.label, style: AppText.title.copyWith(fontSize: 19)),
                const SizedBox(height: 6),
                Text(mood.tagline, style: AppText.meta),
              ],
            ),
            if (selected)
              const Positioned(
                right: 0,
                bottom: 0,
                child: CircleAvatar(
                  radius: 12,
                  backgroundColor: AppColors.cocoa,
                  child: Icon(Icons.check_rounded, size: 16, color: AppColors.white),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _IntentCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  const _IntentCard({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: onTap,
      semanticLabel: title,
      child: AnimatedContainer(
        duration: AppMotion.medium,
        height: 92,
        padding: const EdgeInsets.all(AppSpace.md),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(AppRadii.lg),
          border: Border.all(color: selected ? AppColors.cocoa : Colors.transparent, width: 2),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: AppColors.cocoa, size: 22),
            const Spacer(),
            Text(title, style: AppText.cardTitle),
            Text(subtitle, style: AppText.meta),
          ],
        ),
      ),
    );
  }
}

class _AnchorCard extends StatelessWidget {
  final Item item;
  final VoidCallback onTap;
  const _AnchorCard({required this.item, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: onTap,
      semanticLabel: 'Styling around ${item.displayName}. Tap to change.',
      child: Container(
        height: 92,
        padding: const EdgeInsets.all(AppSpace.sm),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(AppRadii.lg),
          border: Border.all(color: AppColors.cocoa, width: 2),
        ),
        child: Row(
          children: [
            AspectRatio(
              aspectRatio: 1,
              child: ItemImage(item: item, radius: AppRadii.sm),
            ),
            const SizedBox(width: AppSpace.sm),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.displayName,
                    style: AppText.cardTitle.copyWith(fontSize: 14),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    'Change',
                    style: AppText.meta.copyWith(color: AppColors.cocoa, fontWeight: FontWeight.w700),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
