import 'package:material_ui/material_ui.dart';

import '../models/item.dart';
import '../services/api_service.dart';
import 'mood_screen.dart';

/// Shows an item's photo and AI tags; lets the user fix wrong tags or delete it.
/// Pops with `true` if the item was changed or deleted, so the wardrobe refreshes.
class ItemDetailScreen extends StatefulWidget {
  final Item item;
  const ItemDetailScreen({super.key, required this.item});

  @override
  State<ItemDetailScreen> createState() => _ItemDetailScreenState();
}

class _ItemDetailScreenState extends State<ItemDetailScreen> {
  final _api = ApiService();
  late Item _item = widget.item;
  bool _changed = false;
  bool _saving = false;

  Future<void> _edit({required bool category}) async {
    List<String> options;
    try {
      options = category ? await _api.getCategories() : await _api.getColours();
    } catch (e) {
      _showMessage('Could not load options: $e');
      return;
    }
    if (!mounted) return;
    final current = category ? _item.category : _item.colour;
    final picked = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => ListView(
        children: [
          for (final option in options)
            ListTile(
              title: Text(option),
              trailing: option == current ? const Icon(Icons.check) : null,
              onTap: () => Navigator.pop(context, option),
            ),
        ],
      ),
    );
    if (picked == null || picked == current) return;
    setState(() => _saving = true);
    try {
      final updated = category
          ? await _api.updateItem(_item.id, category: picked)
          : await _api.updateItem(_item.id, colour: picked);
      setState(() {
        _item = updated;
        _changed = true;
      });
    } catch (e) {
      _showMessage('Save failed: $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete item?'),
        content: const Text('This removes the photo from your wardrobe.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await _api.deleteItem(_item.id);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      _showMessage('Delete failed: $e');
    }
  }

  void _showMessage(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  Widget build(BuildContext context) {
    final confidence = _item.confidence;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.pop(context, _changed);
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(_item.label),
          actions: [
            IconButton(onPressed: _delete, icon: const Icon(Icons.delete_outline), tooltip: 'Delete'),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: AspectRatio(
                aspectRatio: 1,
                child: Image.network(_item.imageUrl, fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => const Center(child: Icon(Icons.broken_image))),
              ),
            ),
            const SizedBox(height: 16),
            if (_saving) const LinearProgressIndicator(),
            Card(
              child: Column(children: [
                ListTile(
                  leading: const Icon(Icons.checkroom),
                  title: const Text('Category'),
                  subtitle: Text(_item.category ?? 'Unknown'),
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    if (confidence != null)
                      Chip(label: Text(confidence >= 1 ? 'confirmed' : '${(confidence * 100).round()}% sure')),
                    const Icon(Icons.edit),
                  ]),
                  onTap: () => _edit(category: true),
                ),
                ListTile(
                  leading: const Icon(Icons.palette_outlined),
                  title: const Text('Colour'),
                  subtitle: Text(_item.colour ?? 'Unknown'),
                  trailing: const Icon(Icons.edit),
                  onTap: () => _edit(category: false),
                ),
                ListTile(
                  leading: const Icon(Icons.thermostat),
                  title: const Text('Tone'),
                  subtitle: Text(_item.tone ?? 'Unknown'),
                ),
                ListTile(
                  leading: const Icon(Icons.layers_outlined),
                  title: const Text('Outfit slot'),
                  subtitle: Text(_item.slot?.replaceAll('_', '-') ?? 'Unknown'),
                ),
              ]),
            ),
            const SizedBox(height: 8),
            const Text('Wrong tag? Tap it to correct it. Your corrections are marked as confirmed.',
                style: TextStyle(color: Colors.grey)),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: _item.slot == null
                  ? null
                  : () => Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => MoodScreen(anchor: _item)),
                      ),
              icon: const Icon(Icons.auto_awesome),
              label: const Text('Style this piece'),
            ),
          ],
        ),
      ),
    );
  }
}
