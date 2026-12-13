import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'core/theme/app_theme.dart';
import 'features/auth/sign_in_screen.dart';
import 'features/onboarding/onboarding_screen.dart';
import 'features/shell/home_shell.dart';
import 'state/app_state.dart';
import 'state/session.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();
  final token = await const TokenVault().read(); // login token from the OS keystore
  runApp(ProviderScope(
    retry: (_, _) => null, // show errors straight away; screens offer their own retry
    overrides: [
      prefsProvider.overrideWithValue(prefs),
      initialTokenProvider.overrideWithValue(token),
    ],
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

/// Onboarding -> sign in -> the app. Without a valid session only the sign-in screens are reachable.
class RootGate extends ConsumerWidget {
  const RootGate({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(settingsProvider);
    final signedIn = ref.watch(sessionProvider) != null;
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 350),
      child: !s.onboarded
          ? const OnboardingScreen(key: ValueKey('onboarding'))
          : !signedIn
              ? const SignInScreen(key: ValueKey('signin'))
              : const HomeShell(key: ValueKey('home')),
    );
  }
}
