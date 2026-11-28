import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/utils/validators.dart';
import '../auth_controller.dart';
import '../widgets/error_text.dart';

/// Wireframe 1.6 (SCRUM-22). On success the router redirects to /feed.
class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});
  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) {
      return;
    }
    final email = _email.text.trim().toLowerCase();
    final auth = ref.read(authProvider.notifier);
    final error = await auth.login(email, _password.text);
    // Success: the router opens the feed (or Profile Setup) by itself.
    if (error == null || !error.needsVerification || !mounted) return;

    // Signed up but never entered the OTP: send a fresh code and open 1.4.
    await auth.resendOtp(email);
    if (mounted) context.push('/verify', extra: email);
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Log In')),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('University email'),
                        const SizedBox(height: 6),
                        TextFormField(
                          controller: _email,
                          keyboardType: TextInputType.emailAddress,
                          autocorrect: false,
                          decoration: const InputDecoration(
                            hintText: 'name@khi.iba.edu.pk',
                          ),
                          validator: Validators.email,
                        ),
                        const SizedBox(height: 16),
                        const Text('Password'),
                        const SizedBox(height: 6),
                        TextFormField(
                          controller: _password,
                          obscureText: true,
                          decoration: const InputDecoration(
                            hintText: 'Password',
                          ),
                          validator: (v) => (v == null || v.isEmpty)
                              ? 'Password is required.'
                              : null,
                        ),
                        ErrorText(auth.error),
                      ],
                    ),
                  ),
                ),
                FilledButton(
                  onPressed: auth.isLoading ? null : _submit,
                  child: auth.isLoading
                      ? const SizedBox(
                          height: 20,
                          width: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Text('Log In'),
                ),
                TextButton(
                  onPressed: () {
                    ref.read(authProvider.notifier).clearError();
                    context.pushReplacement('/signup');
                  },
                  child: const Text('New here? Sign Up'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
