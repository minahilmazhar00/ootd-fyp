import 'package:material_ui/material_ui.dart';

import '../models/item.dart';
import '../services/api_service.dart';

/// Shows up to three outfits for a mood, each with its score breakdown and reason.
class OutfitScreen extends StatefulWidget {
  final Mood mood;
  final Item? anchor;
  const OutfitScreen({super.key, required this.mood, this.anchor});

  @override
  State<OutfitScreen> createState() => _OutfitScreenState();
}

class _OutfitScreenState extends State<OutfitScreen> {
  late Future<OutfitResult> _result =
      ApiService().getOutfits(widget.mood.key, anchorId: widget.anchor?.id);
  int _page = 0;

  static const _slotOrder = ['top', 'bottom', 'one_piece', 'layer', 'shoes', 'jewellery', 'bag'];
  static const _slotNames = {
    'top': 'Top',
    'bottom': 'Bottom',
    'one_piece': 'One-piece',
    'layer': 'Layer',
    'shoes': 'Shoes',
    'jewellery': 'Jewellery',
    'bag': 'Bag',
  };

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('${widget.mood.label} outfits')),
      body: FutureBuilder<OutfitResult>(
        future: _result,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Center(
              child: TextButton.icon(
                onPressed: () => setState(() => _result =
                    ApiService().getOutfits(widget.mood.key, anchorId: widget.anchor?.id)),
                icon: const Icon(Icons.refresh),
                label: Text('Error: ${snapshot.error}. Retry'),
              ),
            );
          }
          final result = snapshot.data!;
          if (result.outfits.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Text(result.message ?? 'No outfit found.', textAlign: TextAlign.center),
              ),
            );
          }
          return Column(
            children: [
              Expanded(
                child: PageView.builder(
                  itemCount: result.outfits.length,
                  onPageChanged: (i) => setState(() => _page = i),
                  itemBuilder: (context, i) => _buildOutfit(context, result.outfits[i]),
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(bottom: 16, top: 4),
                child: Text(
                  result.outfits.length > 1
                      ? 'Outfit ${_page + 1} of ${result.outfits.length}  ·  swipe for more'
                      : 'Outfit 1 of 1',
                  style: const TextStyle(color: Colors.grey),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildOutfit(BuildContext context, Outfit outfit) {
    final slots = _slotOrder.where(outfit.items.containsKey).toList();
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        GridView.count(
          crossAxisCount: 3,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
          childAspectRatio: 0.72,
          children: [
            for (final slot in slots) _ItemTile(slotName: _slotNames[slot]!, item: outfit.items[slot]!),
          ],
        ),
        const SizedBox(height: 16),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Text('Match score', style: Theme.of(context).textTheme.titleMedium),
                  const Spacer(),
                  Text('${(outfit.score * 100).round()}%',
                      style: Theme.of(context).textTheme.headlineSmall),
                ]),
                const SizedBox(height: 12),
                _ScoreBar(label: 'Mood fit', value: outfit.breakdown['mood_fit'] ?? 0),
                _ScoreBar(label: 'Colour harmony', value: outfit.breakdown['colour_harmony'] ?? 0),
                _ScoreBar(label: 'Accessories', value: outfit.breakdown['accessories'] ?? 0),
                const Divider(height: 24),
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Icon(Icons.lightbulb_outline, size: 20),
                  const SizedBox(width: 8),
                  Expanded(child: Text(outfit.reason)),
                ]),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _ItemTile extends StatelessWidget {
  final String slotName;
  final Item item;
  const _ItemTile({required this.slotName, required this.item});

  @override
  Widget build(BuildContext context) {
    return Card(
      clipBehavior: Clip.antiAlias,
      margin: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Image.network(item.imageUrl, fit: BoxFit.cover,
                errorBuilder: (_, _, _) => const Center(child: Icon(Icons.broken_image))),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 4, 6, 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(slotName, style: Theme.of(context).textTheme.labelSmall),
                Text(item.label, maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ScoreBar extends StatelessWidget {
  final String label;
  final double value;
  const _ScoreBar({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(children: [
        SizedBox(width: 120, child: Text(label)),
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(value: value.clamp(0, 1), minHeight: 8),
          ),
        ),
        SizedBox(width: 44, child: Text('${(value * 100).round()}%', textAlign: TextAlign.right)),
      ]),
    );
  }
}
