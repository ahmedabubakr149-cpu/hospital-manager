import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../core/api_client.dart';
import '../core/auth_state.dart';
import '../core/theme.dart';
import '../widgets/common.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _user = TextEditingController();
  final _pass = TextEditingController();
  final _confirm = TextEditingController();
  bool? _setup; // null while checking
  bool _hide = true;
  bool _busy = false;
  bool _sample = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    context.read<AuthState>().needsSetup().then((v) {
      if (mounted) setState(() => _setup = v);
    }).catchError((Object _) {
      if (mounted) setState(() => _setup = false);
    });
  }

  @override
  void dispose() {
    for (final c in [_name, _email, _user, _pass, _confirm]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final auth = context.read<AuthState>();
    try {
      if (_setup == true) {
        await auth.setup(
          fullName: _name.text.trim(),
          email: _email.text.trim(),
          username: _user.text.trim(),
          password: _pass.text,
          sampleData: _sample,
        );
      } else {
        await auth.login(_user.text, _pass.text);
      }
    } catch (e) {
      if (mounted) setState(() => _error = errText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _passwordField(TextEditingController c, String label, String? Function(String?) validator, {bool submit = false}) =>
      TextFormField(
        controller: c,
        obscureText: _hide,
        onFieldSubmitted: submit ? (_) => _submit() : null,
        decoration: InputDecoration(
          labelText: label,
          prefixIcon: const Icon(Icons.lock_outline),
          suffixIcon: IconButton(
              icon: Icon(_hide ? Icons.visibility_outlined : Icons.visibility_off_outlined),
              onPressed: () => setState(() => _hide = !_hide)),
        ),
        validator: validator,
      );

  @override
  Widget build(BuildContext context) {
    final setup = _setup == true;
    return Scaffold(
      backgroundColor: AppColors.primary,
      body: Stack(children: [
        Positioned(top: -80, right: -60, child: _blob(220, 0.10)),
        Positioned(bottom: -100, left: -70, child: _blob(260, 0.08)),
        SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Container(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(color: Colors.white.withOpacity(0.16), shape: BoxShape.circle),
                    child: const Icon(Icons.local_hospital_rounded, size: 46, color: Colors.white),
                  ),
                  const SizedBox(height: 16),
                  const Text('Hospital Manager', style: TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 4),
                  Text(setup ? 'Create the administrator account' : 'Sign in to continue',
                      style: TextStyle(color: Colors.white.withOpacity(0.85))),
                  const SizedBox(height: 28),
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(24)),
                    child: _setup == null
                        ? const Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator())
                        : Form(
                            key: _form,
                            child: Column(children: [
                              if (setup) ...[
                                TextFormField(
                                  controller: _name,
                                  textCapitalization: TextCapitalization.words,
                                  decoration: const InputDecoration(labelText: 'Full name', prefixIcon: Icon(Icons.badge_outlined)),
                                  validator: (v) => (v ?? '').trim().length < 2 ? 'Enter your name' : null,
                                ),
                                const SizedBox(height: 14),
                                TextFormField(
                                  controller: _email,
                                  keyboardType: TextInputType.emailAddress,
                                  decoration: const InputDecoration(labelText: 'Email', prefixIcon: Icon(Icons.mail_outline)),
                                  validator: (v) => RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch((v ?? '').trim()) ? null : 'Enter a valid email',
                                ),
                                const SizedBox(height: 14),
                              ],
                              TextFormField(
                                controller: _user,
                                autocorrect: false,
                                textInputAction: TextInputAction.next,
                                decoration: const InputDecoration(labelText: 'Username', prefixIcon: Icon(Icons.person_outline)),
                                validator: (v) {
                                  final s = (v ?? '').trim();
                                  if (s.isEmpty) return 'Enter your username';
                                  if (setup && !RegExp(r'^[A-Za-z0-9_.]{3,50}$').hasMatch(s)) return '3–50 letters, digits, "." or "_"';
                                  return null;
                                },
                              ),
                              const SizedBox(height: 14),
                              _passwordField(_pass, 'Password', (v) {
                                final s = v ?? '';
                                if (!setup) return s.isEmpty ? 'Enter your password' : null;
                                return s.length >= 8 && RegExp(r'[A-Za-z]').hasMatch(s) && RegExp(r'\d').hasMatch(s)
                                    ? null
                                    : 'At least 8 characters with letters and digits';
                              }, submit: !setup),
                              if (setup) ...[
                                const SizedBox(height: 14),
                                _passwordField(_confirm, 'Confirm password', (v) => v == _pass.text ? null : 'Passwords do not match', submit: true),
                                const SizedBox(height: 6),
                                SwitchListTile(
                                  contentPadding: EdgeInsets.zero,
                                  title: const Text('Add sample data'),
                                  subtitle: const Text('Demo patients, doctors and medicines'),
                                  value: _sample,
                                  onChanged: (v) => setState(() => _sample = v),
                                ),
                              ],
                              if (_error != null) ...[
                                const SizedBox(height: 10),
                                Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(color: AppColors.danger.withOpacity(0.08), borderRadius: BorderRadius.circular(12)),
                                  child: Text(_error!, style: const TextStyle(color: AppColors.danger)),
                                ),
                              ],
                              const SizedBox(height: 18),
                              BusyButton(label: setup ? 'Create account' : 'Sign in', busy: _busy, onPressed: _submit),
                            ]),
                          ),
                  ),
                ]),
              ),
            ),
          ),
        ),
      ]),
    );
  }

  Widget _blob(double size, double opacity) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(color: Colors.white.withOpacity(opacity), shape: BoxShape.circle),
      );
}
