import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'core/theme/app_theme.dart';
import 'features/auth/sign_in_screen.dart';
import 'features/onboarding/onboarding_screen.dart';
import 'features/shell/home_shell.dart';
import 'state/app_state.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();
  runApp(ProviderScope(
    retry: (_, _) => null, // show errors straight away; screens offer their own retry
    overrides: [prefsProvider.overrideWithValue(prefs)],
    child: const OotdApp(),
  ));
}

class OotdApp extends StatelessWidget {
  const OotdApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'OOTD',
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(),
      home: const RootGate(),
    );
  }
}

/// Onboarding -> sign in -> the app.
class RootGate extends ConsumerWidget {
  const RootGate({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(settingsProvider);
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 350),
      child: !s.onboarded
          ? const OnboardingScreen(key: ValueKey('onboarding'))
          : !s.signedIn
              ? const SignInScreen(key: ValueKey('signin'))
              : const HomeShell(key: ValueKey('home')),
    );
  }
}
