import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/tokens.dart';
import '../../core/widgets/buttons.dart';
import '../../core/widgets/fields.dart';
import '../../core/widgets/layout.dart';
import '../../core/widgets/wardrobe_widgets.dart';
import '../../data/models.dart';
import '../../data/taxonomy.dart';
import '../../state/wardrobe_state.dart';
import '../stylist/stylist_screen.dart';
import 'tag_pickers.dart';

/// Item detail: photo, AI tags (editable), wear history, "Style this piece".
class ItemDetailScreen extends ConsumerWidget {
  final int itemId;
  const ItemDetailScreen({super.key, required this.itemId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final item = ref.watch(closetProvider).value?.where((i) => i.id == itemId).firstOrNull;
    if (item == null) {
      return const Scaffold(body: Center(child: Text('This piece is no longer in your closet.')));
    }
    final lastWorn = ref.watch(wearLogProvider)[item.id];
    final idle = ref.read(wearLogProvider.notifier).idleDays(item);

    Future<void> edit({String? name, String? category, String? colour, String? material}) async {
      try {
        await ref.read(closetProvider.notifier).edit(
              item,
              name: name,
              category: category ?? item.category,
              colour: colour ?? item.colour,
              material: material ?? item.material,
            );
        if (context.mounted) showToast(context, 'Updated');
      } catch (e) {
        if (context.mounted) showToast(context, '$e', icon: Icons.error_outline_rounded);
      }
    }

    Future<void> rename() async {
      final controller = TextEditingController(text: item.name ?? '');
      final name = await showDialog<String>(
        context: context,
        builder: (context) => Dialog(
          child: Padding(
            padding: const EdgeInsets.all(AppSpace.xl),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('Name this piece', style: AppText.title),
              const SizedBox(height: AppSpace.lg),
              TextField(
                controller: controller,
                autofocus: true,
                style: AppText.bodyInk,
                decoration: ootdInputDecoration('e.g. favourite blue jeans').copyWith(fillColor: AppColors.imageWell),
                onSubmitted: (v) => Navigator.pop(context, v),
              ),
              const SizedBox(height: AppSpace.lg),
              OotdButton.primary('Save', onPressed: () => Navigator.pop(context, controller.text)),
            ]),
          ),
        ),
      );
      if (name != null && name.trim().isNotEmpty) await edit(name: name.trim());
    }

    final confidenceText = item.confidence == null
        ? null
        : item.confidence! >= 0.999
            ? 'Confirmed'
            : 'AI · ${(item.confidence! * 100).round()}% sure';

    return Scaffold(
      body: ScreenBody(
        bottom: OotdButton.primary(
          'Style this piece',
          icon: Icons.auto_awesome_rounded,
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute<void>(builder: (_) => StylistScreen(anchor: item)),
          ),
        ),
        children: [
          PageHeader(
            eyebrow: 'Closet / ${item.slot == null ? 'Piece' : slotLabel(item.slot!)}',
            title: item.displayName,
            showBack: true,
            trailing: SmallPillButton(icon: Icons.edit_outlined, label: 'Rename', onTap: rename),
          ),
          const SizedBox(height: AppSpace.xl),
          SoftCard(
            padding: const EdgeInsets.all(AppSpace.sm),
            child: AspectRatio(aspectRatio: 1, child: Hero(tag: 'item-${item.id}', child: ItemImage(item: item, radius: AppRadii.lg))),
          ),
          const SizedBox(height: AppSpace.xl),
          const SectionTitle('What the AI sees'),
          if (item.aiUnsure)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpace.md),
              child: SoftCard(
                color: AppColors.peach,
                child: Text("The AI wasn't sure about this one. Tap a tag to correct it and your stylist gets smarter.",
                    style: AppText.meta.copyWith(color: AppColors.cocoa)),
              ),
            ),
          SettingsTile(
            title: 'Category',
            subtitle: item.category == null ? 'Not tagged yet' : capitalise(item.category!),
            trailing: confidenceText == null ? null : TagBadge(confidenceText, color: item.aiUnsure ? AppColors.peach : AppColors.mint),
            onTap: () async {
              final c = await pickCategory(context, item.category);
              if (c != null) await edit(category: c);
            },
          ),
          SettingsTile(
            title: 'Colour',
            subtitle: item.colour == null ? 'Not tagged yet' : '${capitalise(item.colour!)} · ${item.tone ?? ''} tone',
            trailing: item.colour == null ? null : ColourDot(item.colour!, size: 26),
            onTap: () async {
              final c = await pickColour(context, item.colour);
              if (c != null) await edit(colour: c);
            },
          ),
          SettingsTile(
            title: 'Material',
            subtitle: item.material == null ? 'Tap to add' : capitalise(item.material!),
            onTap: () async {
              final m = await pickMaterial(context, item.material);
              if (m != null) await edit(material: m);
            },
          ),
          if (item.moodTags.isNotEmpty) ...[
            const SizedBox(height: AppSpace.sm),
            Text('Fits these moods', style: AppText.label),
            const SizedBox(height: AppSpace.sm),
            Wrap(spacing: AppSpace.sm, runSpacing: AppSpace.sm, children: [
              for (final m in item.moodTags) PillChip(moodByKey(m).label, dense: true, color: moodByKey(m).color),
            ]),
          ],
          const SizedBox(height: AppSpace.xl),
          const SectionTitle('Wear history'),
          SoftCard(
            padding: const EdgeInsets.all(AppSpace.lg),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(
                    lastWorn == null ? 'Not worn yet' : idle == 0 ? 'Worn today' : 'Last worn $idle ${idle == 1 ? 'day' : 'days'} ago',
                    style: AppText.cardTitle,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    idle >= WearLogNotifier.underwornDays ? 'Ready for a comeback' : 'In regular rotation',
                    style: AppText.meta,
                  ),
                ]),
              ),
              SmallPillButton(
                label: 'Wore it today',
                color: AppColors.lilac,
                onTap: () async {
                  try {
                    await ref.read(wearLogProvider.notifier).wore([item]);
                    if (context.mounted) showToast(context, 'Logged. Nice choice!');
                  } catch (e) {
                    if (context.mounted) showToast(context, '$e', icon: Icons.error_outline_rounded);
                  }
                },
              ),
            ]),
          ),
          const SizedBox(height: AppSpace.lg),
          Center(
            child: OotdButton.ghost('Remove from closet', onPressed: () async {
              final ok = await confirmDialog(
                context,
                title: 'Remove ${item.displayName}?',
                message: 'This piece and its photo will be removed from your closet.',
                confirmLabel: 'Remove piece',
              );
              if (!ok) return;
              try {
                await ref.read(closetProvider.notifier).remove(item);
                if (context.mounted) Navigator.pop(context);
              } catch (e) {
                if (context.mounted) showToast(context, '$e', icon: Icons.error_outline_rounded);
              }
            }),
          ),
        ],
      ),
    );
  }
}
