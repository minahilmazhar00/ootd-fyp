import 'package:material_ui/material_ui.dart';

import '../models/item.dart';
import '../services/api_service.dart';
import 'outfit_screen.dart';

/// "Style Me": pick a mood. If [anchor] is given, the outfit is built around that item.
class MoodScreen extends StatefulWidget {
  final Item? anchor;
  const MoodScreen({super.key, this.anchor});

  @override
  State<MoodScreen> createState() => _MoodScreenState();
}

class _MoodScreenState extends State<MoodScreen> {
  late Future<List<Mood>> _moods = ApiService().getMoods();

  static const _style = <String, (IconData, Color)>{
    'desi': (Icons.local_florist, Color(0xFFB5523B)),
    'chic': (Icons.diamond_outlined, Color(0xFF2E2E3A)),
    'vintage': (Icons.camera_roll_outlined, Color(0xFF8A6A3B)),
    'modern': (Icons.bolt, Color(0xFF3B5BA5)),
    'clean_girl': (Icons.spa_outlined, Color(0xFF9C8F7A)),
    'cutesy': (Icons.favorite_border, Color(0xFFD66A93)),
  };

  @override
  Widget build(BuildContext context) {
    final anchor = widget.anchor;
    return Scaffold(
      appBar: AppBar(title: const Text('Style Me')),
      body: FutureBuilder<List<Mood>>(
        future: _moods,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Center(
              child: TextButton.icon(
                onPressed: () => setState(() => _moods = ApiService().getMoods()),
                icon: const Icon(Icons.refresh),
                label: const Text('Cannot reach the server. Retry'),
              ),
            );
          }
          final moods = snapshot.data!;
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (anchor != null)
                Card(
                  child: ListTile(
                    leading: ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: Image.network(anchor.imageUrl, width: 48, height: 48, fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => const Icon(Icons.checkroom)),
                    ),
                    title: Text('Building around your ${anchor.label}'),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text('How do you feel today?', style: Theme.of(context).textTheme.titleLarge),
              ),
              GridView.count(
                crossAxisCount: 2,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                childAspectRatio: 1.4,
                children: [
                  for (final mood in moods)
                    _MoodCard(
                      mood: mood,
                      icon: _style[mood.key]?.$1 ?? Icons.style,
                      color: _style[mood.key]?.$2 ?? Colors.blueGrey,
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => OutfitScreen(mood: mood, anchor: anchor)),
                      ),
                    ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

class _MoodCard extends StatelessWidget {
  final Mood mood;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  const _MoodCard({required this.mood, required this.icon, required this.color, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: color,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Icon(icon, color: Colors.white, size: 32),
              Text(mood.label,
                  style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w600)),
            ],
          ),
        ),
      ),
    );
  }
}
