import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/tokens.dart';
import '../../core/widgets/buttons.dart';
import '../../core/widgets/fields.dart';
import '../../core/widgets/layout.dart';
import '../../state/app_state.dart';

final _emailPattern = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

String? validateEmail(String? v) {
  if (v == null || v.trim().isEmpty) return 'Please enter your email address';
  if (!_emailPattern.hasMatch(v.trim())) return "That email doesn't look quite right";
  return null;
}

String? validatePassword(String? v) {
  if (v == null || v.isEmpty) return 'Please enter your password';
  if (v.length < 6) return 'Use at least 6 characters';
  return null;
}

/// Screen 04: "Good to see you!"
class SignInScreen extends ConsumerStatefulWidget {
  const SignInScreen({super.key});

  @override
  ConsumerState<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends ConsumerState<SignInScreen> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _hide = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _email.text = ref.read(settingsProvider).email;
  }

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _signIn() async {
    setState(() => _error = null);
    if (!_form.currentState!.validate()) return;
    final notifier = ref.read(settingsProvider.notifier);
    final email = _email.text.trim();
    setState(() => _busy = true);
    await Future<void>.delayed(const Duration(milliseconds: 700));
    if (!mounted) return;
    if (!notifier.isRegistered(email)) {
      setState(() {
        _busy = false;
        _error = 'No account found for this email yet. Create one below.';
      });
      return;
    }
    await notifier.signIn(email: email);
  }

  void _forgot() {
    final email = _email.text.trim();
    showModalBottomSheet<void>(
      context: context,
      builder: (context) => Padding(
        padding: const EdgeInsets.fromLTRB(AppSpace.xl, 0, AppSpace.xl, AppSpace.xl),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Reset your password', style: AppText.title),
          const SizedBox(height: AppSpace.sm),
          Text(
            validateEmail(email) == null
                ? "We'll send a reset link to $email. (Password reset is simulated in this prototype.)"
                : 'Enter your email address first, then tap "Forgot password?" again.',
            style: AppText.body,
          ),
          const SizedBox(height: AppSpace.xl),
          OotdButton.primary(validateEmail(email) == null ? 'Send reset link' : 'Okay', onPressed: () {
            Navigator.pop(context);
            if (validateEmail(email) == null) showToast(this.context, 'Reset link sent to $email');
          }),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Form(
          key: _form,
          child: AutofillGroup(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(AppSpace.xl, 56, AppSpace.xl, AppSpace.xl),
              children: [
                Text('ootd.', style: AppText.script(56)),
                const SizedBox(height: AppSpace.lg),
                Text('Good to see you!', style: AppText.headline.copyWith(fontSize: 31)),
                const SizedBox(height: AppSpace.sm),
                Text('A little outfit inspiration goes a long way.', style: AppText.body),
                const SizedBox(height: AppSpace.xxl),
                OotdTextField(
                  label: 'Email address',
                  hint: 'you@example.com',
                  controller: _email,
                  validator: validateEmail,
                  keyboardType: TextInputType.emailAddress,
                  textInputAction: TextInputAction.next,
                  autofillHints: const [AutofillHints.email],
                ),
                OotdTextField(
                  label: 'Password',
                  hint: 'Enter your password',
                  controller: _password,
                  validator: validatePassword,
                  obscure: _hide,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _signIn(),
                  autofillHints: const [AutofillHints.password],
                  suffix: IconButton(
                    tooltip: _hide ? 'Show password' : 'Hide password',
                    icon: Icon(_hide ? Icons.visibility_outlined : Icons.visibility_off_outlined, color: AppColors.muted),
                    onPressed: () => setState(() => _hide = !_hide),
                  ),
                ),
                AnimatedSwitcher(
                  duration: AppMotion.medium,
                  child: _error == null
                      ? const SizedBox(height: AppSpace.sm)
                      : Container(
                          key: ValueKey(_error),
                          margin: const EdgeInsets.only(bottom: AppSpace.md),
                          padding: const EdgeInsets.all(AppSpace.md),
                          decoration: BoxDecoration(color: AppColors.errorSoft, borderRadius: BorderRadius.circular(AppRadii.md)),
                          child: Text(_error!, style: AppText.meta.copyWith(color: AppColors.error)),
                        ),
                ),
                OotdButton.primary('Sign in', loading: _busy, onPressed: _signIn),
                const SizedBox(height: AppSpace.md),
                OotdButton.secondary('Create an account', onPressed: () {
                  Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const CreateAccountScreen()));
                }),
                const SizedBox(height: AppSpace.sm),
                Center(child: OotdButton.ghost('Forgot password?', onPressed: _forgot)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Create an account: same visual language as Sign in.
class CreateAccountScreen extends ConsumerStatefulWidget {
  const CreateAccountScreen({super.key});

  @override
  ConsumerState<CreateAccountScreen> createState() => _CreateAccountScreenState();
}

class _CreateAccountScreenState extends ConsumerState<CreateAccountScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    final notifier = ref.read(settingsProvider.notifier);
    await Future<void>.delayed(const Duration(milliseconds: 700));
    await notifier.register(_email.text.trim());
    await notifier.signIn(email: _email.text.trim(), name: _name.text.trim());
    if (mounted) Navigator.of(context).popUntil((r) => r.isFirst);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Form(
          key: _form,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(AppSpace.xl, AppSpace.lg, AppSpace.xl, AppSpace.xl),
            children: [
              const PageHeader(
                eyebrow: 'Welcome to ootd.',
                title: "Let's get you dressed",
                subtitle: 'Create your account to start building your digital closet.',
                showBack: true,
              ),
              const SizedBox(height: AppSpace.xl),
              OotdTextField(
                label: 'Your name',
                hint: 'e.g. Minahil',
                controller: _name,
                textInputAction: TextInputAction.next,
                autofillHints: const [AutofillHints.name],
                validator: (v) => (v == null || v.trim().isEmpty) ? 'What should we call you?' : null,
              ),
              OotdTextField(
                label: 'Email address',
                hint: 'you@example.com',
                controller: _email,
                validator: validateEmail,
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.next,
                autofillHints: const [AutofillHints.email],
              ),
              OotdTextField(
                label: 'Password',
                hint: 'At least 6 characters',
                controller: _password,
                validator: validatePassword,
                obscure: true,
                autofillHints: const [AutofillHints.newPassword],
                onSubmitted: (_) => _create(),
              ),
              const SizedBox(height: AppSpace.sm),
              OotdButton.primary('Create account', loading: _busy, onPressed: _create),
              const SizedBox(height: AppSpace.md),
              Text(
                'Prototype note: accounts are stored on this phone only. Secure sign-in arrives with the cloud backend.',
                style: AppText.meta,
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
