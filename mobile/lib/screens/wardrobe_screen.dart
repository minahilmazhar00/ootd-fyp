import 'package:material_ui/material_ui.dart';
import 'package:image_picker/image_picker.dart';

import '../config.dart';
import '../models/item.dart';
import '../services/api_service.dart';
import 'item_detail_screen.dart';

/// Digital Vault: grid of saved items, add from camera/gallery, long-press to delete.
class WardrobeScreen extends StatefulWidget {
  const WardrobeScreen({super.key});

  @override
  State<WardrobeScreen> createState() => _WardrobeScreenState();
}

class _WardrobeScreenState extends State<WardrobeScreen> {
  final _api = ApiService();
  final _picker = ImagePicker();
  late Future<List<Item>> _items;
  bool _uploading = false;

  @override
  void initState() {
    super.initState();
    _items = _api.getItems();
  }

  Future<void> _refresh() async {
    final future = _api.getItems();
    setState(() => _items = future);
    await future.catchError((_) => <Item>[]);
  }

  Future<void> _addItem(ImageSource source) async {
    // maxWidth + imageQuality make the picker return a smaller JPEG.
    final photo = await _picker.pickImage(
      source: source,
      maxWidth: 1600,
      imageQuality: 85,
    );
    if (photo == null) return;
    setState(() => _uploading = true);
    try {
      final item = await _api.uploadItem(photo);
      await _refresh();
      _showMessage('Saved: ${item.label}');
    } catch (e) {
      _showMessage('Upload failed: $e');
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _confirmDelete(Item item) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete item?'),
        content: const Text('This removes the photo from your wardrobe.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Delete')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await _api.deleteItem(item.id);
      await _refresh();
    } catch (e) {
      _showMessage('Delete failed: $e');
    }
  }

  Future<void> _openItem(Item item) async {
    final changed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => ItemDetailScreen(item: item)),
    );
    if (changed == true) await _refresh();
  }

  void _showAddOptions() {
    showModalBottomSheet<void>(
      context: context,
      builder: (context) => SafeArea(
        child: Wrap(children: [
          ListTile(
            leading: const Icon(Icons.photo_camera),
            title: const Text('Take a photo'),
            onTap: () {
              Navigator.pop(context);
              _addItem(ImageSource.camera);
            },
          ),
          ListTile(
            leading: const Icon(Icons.photo_library),
            title: const Text('Choose from gallery'),
            onTap: () {
              Navigator.pop(context);
              _addItem(ImageSource.gallery);
            },
          ),
        ]),
      ),
    );
  }

  void _showMessage(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('My Wardrobe')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _uploading ? null : _showAddOptions,
        icon: _uploading
            ? const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2))
            : const Icon(Icons.add_a_photo),
        label: Text(_uploading ? 'Tagging…' : 'Add item'),
      ),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: FutureBuilder<List<Item>>(
          future: _items,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError) {
              return _CenteredMessage(
                icon: Icons.wifi_off,
                text: 'Cannot reach the server at\n$apiBaseUrl\n\n'
                    'Is the backend running? Pull down to retry.',
              );
            }
            final items = snapshot.data ?? [];
            if (items.isEmpty) {
              return const _CenteredMessage(
                icon: Icons.checkroom,
                text: 'Your wardrobe is empty.\nTap "Add item" to add your first piece.',
              );
            }
            return GridView.builder(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                childAspectRatio: 0.75,
              ),
              itemCount: items.length,
              itemBuilder: (context, i) => _ItemCard(
                item: items[i],
                onTap: () => _openItem(items[i]),
                onLongPress: () => _confirmDelete(items[i]),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _ItemCard extends StatelessWidget {
  final Item item;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  const _ItemCard({required this.item, required this.onTap, required this.onLongPress});

  @override
  Widget build(BuildContext context) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Image.network(
                item.imageUrl,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) =>
                    const Center(child: Icon(Icons.broken_image)),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(8),
              child: Text(
                item.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CenteredMessage extends StatelessWidget {
  final IconData icon;
  final String text;

  const _CenteredMessage({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    // ListView so pull-to-refresh still works on an empty screen.
    return ListView(
      children: [
        const SizedBox(height: 120),
        Icon(icon, size: 64, color: Colors.grey),
        const SizedBox(height: 16),
        Text(text, textAlign: TextAlign.center),
      ],
    );
  }
}
