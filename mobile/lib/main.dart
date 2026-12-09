import 'package:material_ui/material_ui.dart';

import 'screens/mood_screen.dart';
import 'screens/wardrobe_screen.dart';

void main() {
  runApp(const OotdApp());
}

class OotdApp extends StatelessWidget {
  const OotdApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'OOTD',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF8E3B5A)),
        useMaterial3: true,
      ),
      home: const HomeShell(),
    );
  }
}

/// Bottom navigation: Wardrobe (Digital Vault) and Style Me (StyleSense).
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _tab,
        children: const [WardrobeScreen(), MoodScreen()],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.checkroom_outlined), selectedIcon: Icon(Icons.checkroom), label: 'Wardrobe'),
          NavigationDestination(icon: Icon(Icons.auto_awesome_outlined), selectedIcon: Icon(Icons.auto_awesome), label: 'Style Me'),
        ],
      ),
    );
  }
}
