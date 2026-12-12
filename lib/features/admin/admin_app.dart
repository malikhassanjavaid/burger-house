import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_loader.dart';
import '../kitchen/services/kitchen_service.dart';
import 'admin_shell.dart';
import 'widgets/dashboard_scale.dart';
import 'widgets/dashboard_widgets.dart';

/// The manager dashboard app: sign in, check staff access, then the shell.
class AdminApp extends StatelessWidget {
  const AdminApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Hungry Spot Manager',
      debugShowCheckedModeBanner: false,
      theme: dashboardTheme(),
      builder: (_, child) => DashboardScale(child: child!),
      home: const AdminGate(),
    );
  }
}

/// Shows the login page, a "no access" page, or the dashboard.
class AdminGate extends StatelessWidget {
  const AdminGate({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<User?>(
      stream: FirebaseAuth.instance.authStateChanges(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Scaffold(body: Center(child: AppLoader()));
        }
        final user = snapshot.data;
        if (user == null) {
          return const DashboardUnscaled(child: AdminLoginPage());
        }
        return _StaffCheck(user: user);
      },
    );
  }
}

class _StaffCheck extends StatefulWidget {
  const _StaffCheck({required this.user});

  final User user;

  @override
  State<_StaffCheck> createState() => _StaffCheckState();
}

class _StaffCheckState extends State<_StaffCheck> {
  late final Stream<bool> _isStaff = KitchenService().watchIsAdmin(
    widget.user.uid,
  );

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<bool>(
      stream: _isStaff,
      builder: (context, snapshot) {
        if (!snapshot.hasData && !snapshot.hasError) {
          return const Scaffold(body: Center(child: AppLoader()));
        }
        if (snapshot.data == true) return AdminShell(user: widget.user);
        return DashboardUnscaled(
          child: _NoAccessPage(email: widget.user.email ?? ''),
        );
      },
    );
  }
}

class AdminLoginPage extends StatefulWidget {
  const AdminLoginPage({super.key});

  @override
  State<AdminLoginPage> createState() => _AdminLoginPageState();
}

class _AdminLoginPageState extends State<AdminLoginPage> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _loading = false;
  bool _obscure = true;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _signIn() async {
    if (_loading || !_formKey.currentState!.validate()) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await FirebaseAuth.instance.signInWithEmailAndPassword(
        email: _email.text.trim(),
        password: _password.text,
      );
    } on FirebaseAuthException catch (error) {
      setState(
        () => _error = switch (error.code) {
          'invalid-credential' ||
          'wrong-password' ||
          'user-not-found' ||
          'invalid-email' => 'That email and password don’t match an account.',
          'too-many-requests' =>
            'Too many attempts. Wait a minute and try again.',
          'network-request-failed' =>
            'No connection. Check your internet and try again.',
          _ => 'Sign-in failed. Please try again.',
        },
      );
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final form = Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 380),
          child: Form(
            key: _formKey,
            child: AutofillGroup(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Align(
                    alignment: Alignment.centerLeft,
                    child: DashboardLogo(width: 150),
                  ),
                  const SizedBox(height: 24),
                  const Text(
                    'Manager dashboard',
                    style: TextStyle(
                      color: AppColors.dark,
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -.5,
                    ),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Sign in with a Hungry Spot staff account.',
                    style: TextStyle(color: AppColors.muted, fontSize: 14),
                  ),
                  const SizedBox(height: 24),
                  TextFormField(
                    key: const ValueKey('admin-email'),
                    controller: _email,
                    keyboardType: TextInputType.emailAddress,
                    autofillHints: const [AutofillHints.email],
                    textInputAction: TextInputAction.next,
                    decoration: const InputDecoration(labelText: 'Email'),
                    validator: (value) => (value ?? '').trim().contains('@')
                        ? null
                        : 'Enter your email address',
                  ),
                  const SizedBox(height: 14),
                  TextFormField(
                    key: const ValueKey('admin-password'),
                    controller: _password,
                    obscureText: _obscure,
                    autofillHints: const [AutofillHints.password],
                    onFieldSubmitted: (_) => _signIn(),
                    decoration: InputDecoration(
                      labelText: 'Password',
                      suffixIcon: IconButton(
                        tooltip: _obscure ? 'Show password' : 'Hide password',
                        onPressed: () => setState(() => _obscure = !_obscure),
                        icon: Icon(
                          _obscure
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                        ),
                      ),
                    ),
                    validator: (value) =>
                        (value ?? '').isEmpty ? 'Enter your password' : null,
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 14),
                    Text(
                      _error!,
                      style: const TextStyle(
                        color: AppColors.redDark,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                  const SizedBox(height: 22),
                  SizedBox(
                    height: 50,
                    child: FilledButton(
                      key: const ValueKey('admin-sign-in'),
                      onPressed: _loading ? null : _signIn,
                      style: FilledButton.styleFrom(
                        backgroundColor: DashboardColors.red,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      child: _loading
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.4,
                                color: Colors.white,
                              ),
                            )
                          : const Text('Sign in'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    return Scaffold(
      backgroundColor: Colors.white,
      body: LayoutBuilder(
        builder: (context, constraints) => Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: form),
            if (constraints.maxWidth >= 960)
              const Expanded(child: _SignInBanner()),
          ],
        ),
      ),
    );
  }
}

/// The brand side of the sign-in page on wide screens.
class _SignInBanner extends StatelessWidget {
  const _SignInBanner();

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.all(20),
      padding: const EdgeInsets.all(48),
      decoration: BoxDecoration(
        color: DashboardColors.red,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Center(
              child: ExcludeSemantics(
                child: Image.asset(
                  'assets/images/firehouse_burger-cutout.webp',
                  fit: BoxFit.contain,
                  filterQuality: FilterQuality.medium,
                ),
              ),
            ),
          ),
          const SizedBox(height: 32),
          const Text(
            'See every order as it arrives.',
            style: TextStyle(
              color: Colors.white,
              fontSize: 36,
              height: 1.15,
              fontWeight: FontWeight.w700,
              letterSpacing: -1.2,
            ),
          ),
          const SizedBox(height: 12),
          const Text(
            'Start orders, send them out and see today’s sales in one place.',
            style: TextStyle(color: Colors.white, fontSize: 16, height: 1.45),
          ),
        ],
      ),
    );
  }
}

class _NoAccessPage extends StatelessWidget {
  const _NoAccessPage({required this.email});

  final String email;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: DashboardColors.page,
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.lock_outline_rounded,
                  size: 44,
                  color: AppColors.muted,
                ),
                const SizedBox(height: 14),
                const Text(
                  'This account isn’t staff',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: AppColors.dark,
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '$email can order from Hungry Spot but can’t open the '
                  'dashboard. Ask the owner to add this account to the staff '
                  'list.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: AppColors.muted,
                    fontSize: 14,
                    height: 1.45,
                  ),
                ),
                const SizedBox(height: 20),
                OutlinedButton(
                  onPressed: () => unawaited(FirebaseAuth.instance.signOut()),
                  child: const Text('Use another account'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
