import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import '../../core/theme/tokens.dart';
import '../../core/widgets/buttons.dart';
import '../../core/widgets/fields.dart';
import '../../core/widgets/layout.dart';
import '../../data/auth_api.dart';
import '../../state/app_state.dart';
import '../../state/session.dart';

// ---------------- validation (mirrors the server's rules) ----------------
final _emailPattern = RegExp(r"^[A-Za-z0-9.!#$%&'*+/=?^_`{|}~-]+@[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+$");

String? validateEmail(String? v) {
  final value = v?.trim() ?? '';
  if (value.isEmpty) return 'Please enter your email address';
  if (value.length > 254 || !_emailPattern.hasMatch(value)) return "That email doesn't look quite right";
  return null;
}

/// Sign in: only checks something was typed (the server decides if it's right).
String? validatePassword(String? v) => (v == null || v.isEmpty) ? 'Please enter your password' : null;

/// New passwords: 8-128 characters, at least one letter and one number, no outer spaces.
String? validateNewPassword(String? v) {
  final value = v ?? '';
  if (value.isEmpty) return 'Please choose a password';
  if (value.length < 8) return 'Use at least 8 characters';
  if (value.length > 128) return 'Use at most 128 characters';
  if (!RegExp(r'[A-Za-z]').hasMatch(value) || !RegExp(r'\d').hasMatch(value)) {
    return 'Include at least one letter and one number';
  }
  if (value.trim() != value) return "Password can't start or end with a space";
  return null;
}

String? validateName(String? v) {
  final value = (v ?? '').trim();
  if (value.isEmpty) return 'What should we call you?';
  if (value.length > 60) return 'Use at most 60 characters';
  if (RegExp(r'[<>{}\\]').hasMatch(value)) return "Please don't use < > { } or \\";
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
  String? _emailError, _passwordError, _error;
  bool _offline = false;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _signIn() async {
    setState(() {
      _error = _emailError = _passwordError = null;
      _offline = false;
    });
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      await ref.read(sessionProvider.notifier).signIn(_email.text, _password.text);
      // RootGate switches to the app.
    } on AuthException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        switch (e.status) {
          case 404:
            _emailError = 'No account found with this email. Create one below.';
          case 401:
            _passwordError = 'Incorrect password';
          default:
            _error = e.message;
            _offline = e.offline;
        }
      });
      _form.currentState!.validate();
    }
  }

  void _forgot() => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        builder: (_) => ForgotPasswordSheet(initialEmail: _email.text.trim()),
      );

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
                  validator: (v) => validateEmail(v) ?? _emailError,
                  keyboardType: TextInputType.emailAddress,
                  textInputAction: TextInputAction.next,
                  autofillHints: const [AutofillHints.email],
                ),
                OotdTextField(
                  label: 'Password',
                  hint: 'Enter your password',
                  controller: _password,
                  validator: (v) => validatePassword(v) ?? _passwordError,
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
                FormErrorBox(message: _error, action: _offline ? 'Server settings' : null, onAction: () => showServerSheet(context)),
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

/// Red explanation box under a form, with an optional action link.
class FormErrorBox extends StatelessWidget {
  final String? message;
  final String? action;
  final VoidCallback? onAction;
  const FormErrorBox({super.key, required this.message, this.action, this.onAction});

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: AppMotion.medium,
      child: message == null
          ? const SizedBox(height: AppSpace.sm)
          : Container(
              key: ValueKey(message),
              margin: const EdgeInsets.only(bottom: AppSpace.md),
              padding: const EdgeInsets.all(AppSpace.md),
              decoration: BoxDecoration(color: AppColors.errorSoft, borderRadius: BorderRadius.circular(AppRadii.md)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(message!, style: AppText.meta.copyWith(color: AppColors.error)),
                if (action != null)
                  GestureDetector(
                    onTap: onAction,
                    child: Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(action!, style: AppText.meta.copyWith(color: AppColors.cocoa, fontWeight: FontWeight.w800)),
                    ),
                  ),
              ]),
            ),
    );
  }
}

/// "Forgot password?": asks the server to email a reset link.
class ForgotPasswordSheet extends ConsumerStatefulWidget {
  final String initialEmail;
  const ForgotPasswordSheet({super.key, this.initialEmail = ''});

  @override
  ConsumerState<ForgotPasswordSheet> createState() => _ForgotPasswordSheetState();
}

class _ForgotPasswordSheetState extends ConsumerState<ForgotPasswordSheet> {
  final _form = GlobalKey<FormState>();
  late final _email = TextEditingController(text: widget.initialEmail);
  bool _busy = false;
  String? _error, _sent;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    setState(() => _error = null);
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      final message = await ref.read(authApiProvider).forgotPassword(_email.text.trim());
      if (mounted) setState(() => _sent = message);
    } on AuthException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(AppSpace.xl, 0, AppSpace.xl, AppSpace.xl + MediaQuery.viewInsetsOf(context).bottom),
      child: Form(
        key: _form,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Reset your password', style: AppText.title),
          const SizedBox(height: AppSpace.sm),
          if (_sent == null) ...[
            Text("Enter the email you signed up with and we'll send you a link to choose a new password.",
                style: AppText.body),
            const SizedBox(height: AppSpace.lg),
            OotdTextField(
              label: 'Email address',
              hint: 'you@example.com',
              controller: _email,
              validator: validateEmail,
              keyboardType: TextInputType.emailAddress,
              textInputAction: TextInputAction.send,
              onSubmitted: (_) => _send(),
            ),
            FormErrorBox(message: _error),
            OotdButton.primary('Send reset link', loading: _busy, onPressed: _send),
          ] else ...[
            Container(
              padding: const EdgeInsets.all(AppSpace.lg),
              decoration: BoxDecoration(color: AppColors.mint, borderRadius: BorderRadius.circular(AppRadii.md)),
              child: Text('$_sent\n\nThe link works once and expires in 30 minutes. Check your spam folder too.',
                  style: AppText.bodyInk),
            ),
            const SizedBox(height: AppSpace.lg),
            OotdButton.primary('Back to sign in', onPressed: () => Navigator.pop(context)),
          ],
        ]),
      ),
    );
  }
}

/// Lets the user point the app at their OOTD server before signing in.
Future<void> showServerSheet(BuildContext context) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const _ServerSheet(),
    );

class _ServerSheet extends ConsumerStatefulWidget {
  const _ServerSheet();

  @override
  ConsumerState<_ServerSheet> createState() => _ServerSheetState();
}

class _ServerSheetState extends ConsumerState<_ServerSheet> {
  late final _url = TextEditingController(text: ref.read(settingsProvider).serverUrl);
  bool _busy = false;
  String? _result;
  bool _ok = false;

  @override
  void dispose() {
    _url.dispose();
    super.dispose();
  }

  Future<void> _test() async {
    final url = _url.text.trim().replaceAll(RegExp(r'/+$'), '');
    setState(() {
      _busy = true;
      _result = null;
    });
    try {
      final r = await http.get(Uri.parse('$url/status')).timeout(const Duration(seconds: 6));
      _ok = r.statusCode == 200;
      _result = _ok ? 'Connected to $url' : 'Server answered with ${r.statusCode}';
      if (_ok) await ref.read(settingsProvider.notifier).update((s) => s.copyWith(serverUrl: url));
    } catch (_) {
      _ok = false;
      _result = "Couldn't reach $url";
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(AppSpace.xl, 0, AppSpace.xl, AppSpace.xl + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('OOTD server', style: AppText.title),
        const SizedBox(height: AppSpace.sm),
        Text('The address of the computer running the OOTD backend.', style: AppText.body),
        const SizedBox(height: AppSpace.lg),
        OotdTextField(label: 'Server address', hint: 'http://192.168.1.10:8000', controller: _url, keyboardType: TextInputType.url),
        OotdButton.secondary('Test & save', loading: _busy, onPressed: _test),
        if (_result != null)
          Padding(
            padding: const EdgeInsets.only(top: AppSpace.sm),
            child: Text(_result!,
                textAlign: TextAlign.center,
                style: AppText.meta.copyWith(color: _ok ? AppColors.success : AppColors.error)),
          ),
      ]),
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
  final _confirm = TextEditingController();
  bool _hide = true;
  bool _busy = false;
  String? _emailError, _error;
  bool _offline = false;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    setState(() {
      _error = _emailError = null;
      _offline = false;
    });
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      await ref.read(sessionProvider.notifier).register(_name.text, _email.text, _password.text, _confirm.text);
      if (mounted) Navigator.of(context).popUntil((r) => r.isFirst);
    } on AuthException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        if (e.status == 409) {
          _emailError = 'An account with this email already exists. Try signing in.';
        } else {
          _error = e.message;
          _offline = e.offline;
        }
      });
      _form.currentState!.validate();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Form(
          key: _form,
          child: AutofillGroup(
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
                  validator: validateName,
                ),
                OotdTextField(
                  label: 'Email address',
                  hint: 'you@example.com',
                  controller: _email,
                  validator: (v) => validateEmail(v) ?? _emailError,
                  keyboardType: TextInputType.emailAddress,
                  textInputAction: TextInputAction.next,
                  autofillHints: const [AutofillHints.email],
                ),
                OotdTextField(
                  label: 'Password',
                  hint: '8+ characters, a letter and a number',
                  controller: _password,
                  validator: validateNewPassword,
                  obscure: _hide,
                  textInputAction: TextInputAction.next,
                  autofillHints: const [AutofillHints.newPassword],
                  suffix: IconButton(
                    tooltip: _hide ? 'Show password' : 'Hide password',
                    icon: Icon(_hide ? Icons.visibility_outlined : Icons.visibility_off_outlined, color: AppColors.muted),
                    onPressed: () => setState(() => _hide = !_hide),
                  ),
                ),
                OotdTextField(
                  label: 'Confirm password',
                  hint: 'Type it once more',
                  controller: _confirm,
                  obscure: _hide,
                  validator: (v) => (v == null || v.isEmpty)
                      ? 'Please confirm your password'
                      : v != _password.text
                          ? "Passwords don't match"
                          : null,
                  autofillHints: const [AutofillHints.newPassword],
                  onSubmitted: (_) => _create(),
                ),
                FormErrorBox(message: _error, action: _offline ? 'Server settings' : null, onAction: () => showServerSheet(context)),
                OotdButton.primary('Create account', loading: _busy, onPressed: _create),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
