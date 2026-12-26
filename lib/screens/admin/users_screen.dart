import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/api_client.dart';
import '../../core/auth_state.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';

class UsersScreen extends StatefulWidget {
  const UsersScreen({super.key});
  @override
  State<UsersScreen> createState() => _UsersScreenState();
}

class _UsersScreenState extends State<UsersScreen> {
  int _version = 0;

  Future<void> _toggle(Map<String, dynamic> u, bool active) async {
    try {
      await context.read<ApiClient>().patch('/api/users/${u['accountId']}/active', {'isActive': active});
      if (mounted) setState(() => _version++);
    } catch (e) {
      if (mounted) showMsg(context, errText(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final api = context.read<ApiClient>();
    final me = context.watch<AuthState>().user?['accountId'];
    return Scaffold(
      appBar: AppBar(title: const Text('Staff accounts')),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.person_add_alt_1),
        label: const Text('New staff'),
        onPressed: () async {
          await Navigator.push(context, MaterialPageRoute(builder: (_) => const UserFormScreen()));
          if (mounted) setState(() => _version++);
        },
      ),
      body: Loader<List<Map<String, dynamic>>>(
        key: ValueKey(_version),
        load: () => api.getList('/api/users'),
        builder: (context, rows) {
          if (rows.isEmpty) {
            return ListView(physics: const AlwaysScrollableScrollPhysics(), children: const [
              SizedBox(height: 80),
              EmptyState(icon: Icons.group_outlined, title: 'No staff yet'),
            ]);
          }
          return ListView.builder(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 90),
            itemCount: rows.length,
            itemBuilder: (context, i) {
              final u = rows[i];
              final hasAccount = u['accountId'] != null;
              final isMe = hasAccount && u['accountId'] == me;
              return AppCard(
                child: Row(children: [
                  Avatar(name: str(u['fullName'], '?'), radius: 24),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(str(u['fullName']), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                      Text('@${str(u['username'], 'no-login')}', style: const TextStyle(color: AppColors.muted, fontSize: 12.5)),
                      const SizedBox(height: 4),
                      Wrap(spacing: 6, children: [
                        StatusChip(str(u['roleName']), color: AppColors.primary),
                        if (str(u['department'], '').isNotEmpty) StatusChip(str(u['department']), color: AppColors.info),
                      ]),
                    ]),
                  ),
                  if (hasAccount)
                    Switch(
                      value: u['isActive'] == true,
                      onChanged: isMe ? null : (v) => _toggle(u, v),
                    ),
                ]),
              );
            },
          );
        },
      ),
    );
  }
}

class UserFormScreen extends StatefulWidget {
  const UserFormScreen({super.key});
  @override
  State<UserFormScreen> createState() => _UserFormScreenState();
}

class _UserFormScreenState extends State<UserFormScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _phone = TextEditingController();
  final _dept = TextEditingController();
  final _user = TextEditingController();
  final _pass = TextEditingController();
  final _confirm = TextEditingController();
  List<Map<String, dynamic>> _roles = [];
  int? _roleId;
  bool _busy = false;
  bool _hide = true;

  @override
  void initState() {
    super.initState();
    context.read<ApiClient>().getList('/api/roles').then((r) {
      if (mounted) setState(() => _roles = r);
    }).catchError((Object e) {
      if (mounted) showMsg(context, errText(e), error: true);
    });
  }

  @override
  void dispose() {
    for (final c in [_name, _email, _phone, _dept, _user, _pass, _confirm]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      await context.read<ApiClient>().post('/api/users', {
        'fullName': _name.text.trim(),
        'email': _email.text.trim(),
        'phoneNumber': _phone.text.trim(),
        'department': _dept.text.trim(),
        'username': _user.text.trim(),
        'password': _pass.text,
        'roleId': _roleId,
      });
      if (!mounted) return;
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) showMsg(context, errText(e), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('New staff member')),
      body: Form(
        key: _form,
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
          TextFormField(controller: _name, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Full name'),
              validator: (v) => (v ?? '').trim().length < 2 ? 'Enter the full name' : null),
          const SizedBox(height: 14),
          TextFormField(controller: _email, keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(labelText: 'Email'),
              validator: (v) => RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch((v ?? '').trim()) ? null : 'Enter a valid email'),
          const SizedBox(height: 14),
          TextFormField(controller: _phone, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Phone (optional)'),
              validator: (v) {
                final s = (v ?? '').trim();
                return s.isEmpty || RegExp(r'^[0-9+\-\s()]{7,20}$').hasMatch(s) ? null : 'Enter a valid phone number';
              }),
          const SizedBox(height: 14),
          TextFormField(controller: _dept, decoration: const InputDecoration(labelText: 'Department (optional)')),
          const SizedBox(height: 14),
          DropdownButtonFormField<int>(
            value: _roleId,
            decoration: const InputDecoration(labelText: 'Role'),
            items: [for (final r in _roles) DropdownMenuItem(value: toInt(r['id']), child: Text(str(r['name'])))],
            onChanged: (v) => setState(() => _roleId = v),
            validator: (v) => v == null ? 'Select a role' : null,
          ),
          const SectionTitle('Login'),
          TextFormField(controller: _user, autocorrect: false, decoration: const InputDecoration(labelText: 'Username'),
              validator: (v) => RegExp(r'^[A-Za-z0-9_.]{3,50}$').hasMatch((v ?? '').trim()) ? null : '3–50 letters, digits, "." or "_"'),
          const SizedBox(height: 14),
          TextFormField(
            controller: _pass,
            obscureText: _hide,
            decoration: InputDecoration(
              labelText: 'Password',
              suffixIcon: IconButton(icon: Icon(_hide ? Icons.visibility_outlined : Icons.visibility_off_outlined), onPressed: () => setState(() => _hide = !_hide)),
            ),
            validator: (v) {
              final s = v ?? '';
              return s.length >= 8 && RegExp(r'[A-Za-z]').hasMatch(s) && RegExp(r'\d').hasMatch(s) ? null : 'At least 8 characters with letters and digits';
            },
          ),
          const SizedBox(height: 14),
          TextFormField(controller: _confirm, obscureText: _hide, decoration: const InputDecoration(labelText: 'Confirm password'),
              validator: (v) => v == _pass.text ? null : 'Passwords do not match'),
          const SizedBox(height: 24),
          BusyButton(label: 'Create account', busy: _busy, onPressed: _save),
        ]),
      ),
    );
  }
}
