import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../data/models.dart';
import '../../data/taxonomy.dart';
import '../theme/tokens.dart';
import 'buttons.dart';

/// A garment photo on the warm grey tile used throughout the design.
class ItemImage extends StatelessWidget {
  final Item item;
  final double radius;
  final BoxFit fit;

  const ItemImage({super.key, required this.item, this.radius = AppRadii.md, this.fit = BoxFit.cover});

  @override
  Widget build(BuildContext context) {
    Widget fallback() => Center(
          child: Icon(Icons.checkroom_rounded, color: namedColours[item.colour] ?? AppColors.muted, size: 36),
        );
    final img = switch (item.image) {
      AssetImageRef(:final path) => Image.asset(path, fit: fit, errorBuilder: (_, _, _) => fallback()),
      FileImageRef(:final path) => Image.file(File(path), fit: fit, errorBuilder: (_, _, _) => fallback()),
      NetworkImageRef(:final url) => Image.network(
          url,
          fit: fit,
          errorBuilder: (_, _, _) => fallback(),
          loadingBuilder: (context, child, progress) => progress == null
              ? child
              : const Center(child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))),
        ),
    };
    return Semantics(
      image: true,
      label: item.displayName,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: ColoredBox(color: AppColors.imageTile, child: SizedBox.expand(child: img)),
      ),
    );
  }
}

/// Closet grid card: photo, bold name, "Denim · Blue".
class ItemCard extends StatelessWidget {
  final Item item;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final bool selected;
  final String? badge;

  const ItemCard({super.key, required this.item, this.onTap, this.onLongPress, this.selected = false, this.badge});

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: onTap,
      onLongPress: onLongPress,
      semanticLabel: item.displayName,
      child: AnimatedContainer(
        duration: AppMotion.medium,
        padding: const EdgeInsets.all(AppSpace.sm),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(AppRadii.lg),
          border: Border.all(color: selected ? AppColors.cocoa : Colors.transparent, width: 2),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Stack(children: [
                Hero(tag: 'item-${item.id}', child: ItemImage(item: item)),
                if (badge != null)
                  Positioned(left: 8, top: 8, child: TagBadge(badge!)),
                if (selected)
                  const Positioned(
                    right: 8,
                    top: 8,
                    child: CircleAvatar(
                      radius: 12,
                      backgroundColor: AppColors.cocoa,
                      child: Icon(Icons.check_rounded, size: 16, color: AppColors.white),
                    ),
                  ),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 10, 4, 2),
              child: Text(item.displayName, style: AppText.cardTitle, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Text(item.meta, style: AppText.meta, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
          ],
        ),
      ),
    );
  }
}

class TagBadge extends StatelessWidget {
  final String text;
  final Color color;
  const TagBadge(this.text, {super.key, this.color = AppColors.mint});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(AppRadii.pill)),
        child: Text(text, style: AppText.meta.copyWith(color: AppColors.ink, fontSize: 12, fontWeight: FontWeight.w600)),
      );
}

/// The "image well" with a row of product tiles used on Home, Saved and Planner cards.
class OutfitStrip extends StatelessWidget {
  final List<Item> items;
  final double height;

  const OutfitStrip({super.key, required this.items, this.height = 218});

  @override
  Widget build(BuildContext context) {
    final shown = items.take(3).toList();
    return Container(
      height: height,
      decoration: BoxDecoration(color: AppColors.imageWell, borderRadius: BorderRadius.circular(AppRadii.lg)),
      alignment: Alignment.center,
      child: shown.isEmpty
          ? const Icon(Icons.checkroom_rounded, color: AppColors.muted)
          : Row(
              children: [
                for (var i = 0; i < shown.length; i++) ...[
                  if (i > 0) const SizedBox(width: AppSpace.sm),
                  Expanded(child: AspectRatio(aspectRatio: 1, child: ItemImage(item: shown[i], radius: AppRadii.md))),
                ],
                if (items.length > 3) ...[
                  const SizedBox(width: AppSpace.sm),
                  Text('+${items.length - 3}', style: AppText.meta),
                  const SizedBox(width: AppSpace.sm),
                ],
              ],
            ),
    );
  }
}

/// "Your look is ready!" collage: two tiles on top, the rest centred underneath.
class OutfitCollage extends StatelessWidget {
  final List<Item> items;
  final void Function(Item)? onItemTap;

  const OutfitCollage({super.key, required this.items, this.onItemTap});

  @override
  Widget build(BuildContext context) {
    Widget tile(Item i, {int flex = 1}) => Expanded(
          flex: flex,
          child: AspectRatio(
            aspectRatio: 1,
            child: Pressable(
              onTap: onItemTap == null ? null : () => onItemTap!(i),
              child: ItemImage(item: i, radius: AppRadii.md),
            ),
          ),
        );
    final rows = <List<Item>>[];
    for (var i = 0; i < items.length; i += 2) {
      rows.add(items.sublist(i, (i + 2).clamp(0, items.length)));
    }
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(color: AppColors.imageWell, borderRadius: BorderRadius.circular(AppRadii.lg)),
      child: Column(
        children: [
          for (final row in rows)
            Padding(
              padding: const EdgeInsets.all(1),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: row.length == 1
                    ? [const Spacer(), tile(row.first, flex: 2), const Spacer()]
                    : [tile(row[0]), const SizedBox(width: 2), tile(row[1])],
              ),
            ),
        ],
      ),
    );
  }
}

/// Colour dot used in pickers and item details.
class ColourDot extends StatelessWidget {
  final String colour;
  final double size;
  const ColourDot(this.colour, {super.key, this.size = 22});

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: namedColours[colour] ?? AppColors.muted,
          shape: BoxShape.circle,
          border: Border.all(color: AppColors.imageTile, width: 1.5),
        ),
      );
}
