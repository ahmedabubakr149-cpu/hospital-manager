import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/api_client.dart';
import '../../core/auth_state.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';

class DoctorsScreen extends StatefulWidget {
  const DoctorsScreen({super.key});
  @override
  State<DoctorsScreen> createState() => _DoctorsScreenState();
}

class _DoctorsScreenState extends State<DoctorsScreen> {
  Timer? _debounce;
  String _query = '';
  int _version = 0;

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  Future<void> _open(Widget page) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => page));
    if (mounted) setState(() => _version++);
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthState>();
    final api = context.read<ApiClient>();
    final canWrite = auth.can('doctorsWrite');
    return Scaffold(
      appBar: AppBar(title: const Text('Doctors')),
      floatingActionButton: canWrite
          ? FloatingActionButton.extended(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              onPressed: () => _open(const DoctorFormScreen()),
              icon: const Icon(Icons.add),
              label: const Text('Add doctor'))
          : null,
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: TextField(
            onChanged: (v) {
              _debounce?.cancel();
              _debounce = Timer(const Duration(milliseconds: 400), () {
                if (mounted) setState(() => _query = v.trim());
              });
            },
            decoration: const InputDecoration(hintText: 'Search name or specialization', prefixIcon: Icon(Icons.search)),
          ),
        ),
        Expanded(
          child: Loader<List<Map<String, dynamic>>>(
            key: ValueKey('$_query|$_version'),
            load: () => api.getList('/api/doctors', query: {'search': _query}),
            builder: (context, rows) {
              if (rows.isEmpty) {
                return ListView(physics: const AlwaysScrollableScrollPhysics(), children: const [
                  SizedBox(height: 60),
                  EmptyState(icon: Icons.badge_outlined, title: 'No doctors found'),
                ]);
              }
              return ListView.builder(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 90),
                itemCount: rows.length,
                itemBuilder: (context, i) {
                  final d = rows[i];
                  return AppCard(
                    onTap: canWrite ? () => _open(DoctorFormScreen(initial: d)) : null,
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Avatar(name: str(d['doctorName'], '?'), photoUrl: d['photoUrl'] as String?, radius: 28),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text('Dr. ${str(d['doctorName'])}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                          Text(str(d['specialization']), style: const TextStyle(color: AppColors.primary, fontWeight: FontWeight.w600, fontSize: 13)),
                          const SizedBox(height: 4),
                          Text('${str(d['qualification'])} • ${str(d['experience'], '0')} yrs exp.', style: const TextStyle(color: AppColors.muted, fontSize: 12)),
                          Text('${str(d['availableDays'])}  ${str(d['availableTime'], '')}', style: const TextStyle(color: AppColors.muted, fontSize: 12)),
                          if (d['consultationFee'] != null)
                            Text('Fee: ${str(d['consultationFee'])}', style: const TextStyle(color: AppColors.muted, fontSize: 12)),
                        ]),
                      ),
                      StatusChip(str(d['status'], 'Active')),
                    ]),
                  );
                },
              );
            },
          ),
        ),
      ]),
    );
  }
}

class DoctorFormScreen extends StatefulWidget {
  const DoctorFormScreen({super.key, this.initial});
  final Map<String, dynamic>? initial;
  @override
  State<DoctorFormScreen> createState() => _DoctorFormScreenState();
}

class _DoctorFormScreenState extends State<DoctorFormScreen> {
  static const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  final _form = GlobalKey<FormState>();
  late final TextEditingController _name, _qual, _spec, _exp, _phone, _email, _fee;
  String _gender = 'Male';
  String _status = 'Active';
  final Set<String> _selectedDays = {};
  TimeOfDay _from = const TimeOfDay(hour: 9, minute: 0);
  TimeOfDay _to = const TimeOfDay(hour: 17, minute: 0);
  String? _existingPhoto;
  String? _pickedPath;
  bool _removePhoto = false;
  bool _busy = false;

  bool get _editing => widget.initial != null;

  static String _fmt(TimeOfDay t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  static TimeOfDay? _parse(String s) {
    final m = RegExp(r'^(\d{1,2}):(\d{2})').firstMatch(s.trim());
    if (m == null) return null;
    final h = int.parse(m.group(1)!), min = int.parse(m.group(2)!);
    return (h < 24 && min < 60) ? TimeOfDay(hour: h, minute: min) : null;
  }

  @override
  void initState() {
    super.initState();
    final d = widget.initial ?? {};
    String t(String k) => d[k] == null ? '' : '${d[k]}';
    _name = TextEditingController(text: t('doctorName'));
    _qual = TextEditingController(text: t('qualification'));
    _spec = TextEditingController(text: t('specialization'));
    _exp = TextEditingController(text: t('experience'));
    _phone = TextEditingController(text: t('phoneNumber'));
    _email = TextEditingController(text: t('email'));
    _fee = TextEditingController(text: t('consultationFee'));
    final g = t('gender').toLowerCase();
    _gender = g == 'female' ? 'Female' : (g == 'other' ? 'Other' : 'Male');
    _status = t('status').toLowerCase() == 'inactive' ? 'Inactive' : 'Active';
    for (final day in t('availableDays').split(',')) {
      final s = day.trim();
      if (_days.contains(s)) _selectedDays.add(s);
    }
    final parts = t('availableTime').split('-');
    if (parts.length == 2) {
      _from = _parse(parts[0]) ?? _from;
      _to = _parse(parts[1]) ?? _to;
    }
    _existingPhoto = d['photoUrl'] as String?;
  }

  @override
  void dispose() {
    for (final c in [_name, _qual, _spec, _exp, _phone, _email, _fee]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      final fields = {
        'doctorName': _name.text.trim(),
        'qualification': _qual.text.trim(),
        'specialization': _spec.text.trim(),
        'gender': _gender,
        'experience': _exp.text.trim().isEmpty ? '0' : _exp.text.trim(),
        'phoneNumber': _phone.text.trim(),
        'email': _email.text.trim(),
        'consultationFee': _fee.text.trim().isEmpty ? '0' : _fee.text.trim(),
        'availableDays': _days.where(_selectedDays.contains).join(', '),
        'availableTime': '${_fmt(_from)} - ${_fmt(_to)}',
        'status': _status,
        if (_removePhoto && _pickedPath == null) 'removePhoto': 'true',
      };
      final api = context.read<ApiClient>();
      if (_editing) {
        await api.multipart('PUT', '/api/doctors/${widget.initial!['doctorId']}', fields, filePath: _pickedPath);
      } else {
        await api.multipart('POST', '/api/doctors', fields, filePath: _pickedPath);
      }
      if (!mounted) return;
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) showMsg(context, errText(e), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete() async {
    final ok = await confirmDialog(context,
        title: 'Delete doctor?', message: 'This permanently removes ${_name.text.trim()}.', confirmLabel: 'Delete', danger: true);
    if (!ok || !mounted) return;
    try {
      await context.read<ApiClient>().delete('/api/doctors/${widget.initial!['doctorId']}');
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) showMsg(context, errText(e), error: true);
    }
  }

  Future<void> _pickTime(bool from) async {
    final t = await showTimePicker(context: context, initialTime: from ? _from : _to);
    if (t != null) setState(() => from ? _from = t : _to = t);
  }

  String? _required(String? v, String msg) => (v ?? '').trim().isEmpty ? msg : null;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_editing ? 'Edit doctor' : 'New doctor'),
        actions: [if (_editing) IconButton(icon: const Icon(Icons.delete_outline, color: AppColors.danger), onPressed: _delete)],
      ),
      body: Form(
        key: _form,
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
          PhotoPickerField(
            name: _name.text,
            existingUrl: _removePhoto ? null : _existingPhoto,
            pickedPath: _pickedPath,
            onPick: () async {
              final p = await pickPhoto(context);
              if (p != null) setState(() => _pickedPath = p);
            },
            onRemove: () => setState(() {
              _pickedPath = null;
              _removePhoto = true;
            }),
          ),
          const SizedBox(height: 16),
          TextFormField(controller: _name, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Full name'), validator: (v) => _required(v, 'Enter the doctor name')),
          const SizedBox(height: 14),
          TextFormField(controller: _spec, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Specialization')),
          const SizedBox(height: 14),
          TextFormField(controller: _qual, decoration: const InputDecoration(labelText: 'Qualification', hintText: 'e.g. MBBS, FCPS')),
          const SizedBox(height: 14),
          Row(children: [
            Expanded(
              child: TextFormField(
                controller: _exp,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Experience (yrs)'),
                validator: (v) {
                  final s = (v ?? '').trim();
                  if (s.isEmpty) return null;
                  final n = int.tryParse(s);
                  return n == null || n < 0 || n > 70 ? '0–70' : null;
                },
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: TextFormField(
                controller: _fee,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'Consultation fee'),
                validator: (v) {
                  final s = (v ?? '').trim();
                  return s.isEmpty || (double.tryParse(s) ?? -1) >= 0 ? null : 'Invalid';
                },
              ),
            ),
          ]),
          const SizedBox(height: 14),
          const Text('Gender', style: TextStyle(color: AppColors.muted, fontSize: 13)),
          const SizedBox(height: 6),
          SizedBox(
            width: double.infinity,
            child: SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'Male', label: Text('Male')),
                ButtonSegment(value: 'Female', label: Text('Female')),
                ButtonSegment(value: 'Other', label: Text('Other')),
              ],
              selected: {_gender},
              onSelectionChanged: (s) => setState(() => _gender = s.first),
            ),
          ),
          const SizedBox(height: 14),
          TextFormField(controller: _phone, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Phone (optional)'),
              validator: (v) {
                final s = (v ?? '').trim();
                return s.isEmpty || RegExp(r'^[0-9+\-\s()]{7,20}$').hasMatch(s) ? null : 'Enter a valid phone number';
              }),
          const SizedBox(height: 14),
          TextFormField(controller: _email, keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(labelText: 'Email'),
              validator: (v) => RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch((v ?? '').trim()) ? null : 'Enter a valid email'),
          const SectionTitle('Availability'),
          Wrap(spacing: 8, children: [
            for (final d in _days)
              FilterChip(
                label: Text(d),
                selected: _selectedDays.contains(d),
                onSelected: (v) => setState(() => v ? _selectedDays.add(d) : _selectedDays.remove(d)),
              ),
          ]),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: OutlinedButton(onPressed: () => _pickTime(true), child: Text('From  ${_from.format(context)}'))),
            const SizedBox(width: 12),
            Expanded(child: OutlinedButton(onPressed: () => _pickTime(false), child: Text('To  ${_to.format(context)}'))),
          ]),
          const SizedBox(height: 14),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Active'),
            subtitle: const Text('Inactive doctors stay in the directory but are marked unavailable'),
            value: _status == 'Active',
            onChanged: (v) => setState(() => _status = v ? 'Active' : 'Inactive'),
          ),
          const SizedBox(height: 16),
          BusyButton(label: _editing ? 'Save changes' : 'Add doctor', busy: _busy, onPressed: _save),
        ]),
      ),
    );
  }
}
