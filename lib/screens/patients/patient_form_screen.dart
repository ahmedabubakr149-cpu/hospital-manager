import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/api_client.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';

const bloodGroups = ['A+', 'A-', 'B+', 'B-', 'AB+', 'AB-', 'O+', 'O-'];

class PatientFormScreen extends StatefulWidget {
  const PatientFormScreen({super.key, this.initial});
  final Map<String, dynamic>? initial; // set when editing
  @override
  State<PatientFormScreen> createState() => _PatientFormScreenState();
}

class _PatientFormScreenState extends State<PatientFormScreen> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _name, _cnic, _phone, _email;
  DateTime? _dob;
  late DateTime _admission;
  String _gender = 'Male';
  String? _blood;
  String? _existingPhoto;
  String? _pickedPath;
  bool _removePhoto = false;
  String? _dobError;
  bool _busy = false;

  bool get _editing => widget.initial != null;

  @override
  void initState() {
    super.initState();
    final p = widget.initial ?? {};
    _name = TextEditingController(text: p['patientName'] as String? ?? '');
    _cnic = TextEditingController(text: p['cnic'] as String? ?? '');
    _phone = TextEditingController(text: p['phoneNumber'] as String? ?? '');
    _email = TextEditingController(text: p['email'] as String? ?? '');
    _dob = DateTime.tryParse('${p['dob'] ?? ''}');
    _admission = DateTime.tryParse('${p['admissionDate'] ?? ''}') ?? DateTime.now();
    final g = '${p['gender'] ?? 'Male'}'.toLowerCase();
    _gender = g == 'female' ? 'Female' : (g == 'other' ? 'Other' : 'Male');
    final b = p['bloodGroup'] as String?;
    _blood = bloodGroups.contains(b) ? b : null;
    _existingPhoto = p['photoUrl'] as String?;
  }

  @override
  void dispose() {
    for (final c in [_name, _cnic, _phone, _email]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pickDate(bool dob) async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: dob ? (_dob ?? DateTime(now.year - 30)) : _admission,
      firstDate: dob ? DateTime(1900) : DateTime(now.year - 5),
      lastDate: now,
    );
    if (picked == null) return;
    setState(() {
      if (dob) {
        _dob = picked;
        _dobError = null;
      } else {
        _admission = picked;
      }
    });
  }

  Future<void> _save() async {
    final ok = _form.currentState!.validate();
    if (_dob == null) setState(() => _dobError = 'Date of birth is required');
    if (!ok || _dob == null) return;
    setState(() => _busy = true);
    try {
      final fields = {
        'patientName': _name.text.trim(),
        'cnic': _cnic.text.trim(),
        'phoneNumber': _phone.text.trim(),
        'email': _email.text.trim(),
        'dob': ymd(_dob!),
        'gender': _gender,
        'bloodGroup': _blood!,
        'admissionDate': ymd(_admission),
        if (_removePhoto && _pickedPath == null) 'removePhoto': 'true',
      };
      final api = context.read<ApiClient>();
      if (_editing) {
        await api.multipart('PUT', '/api/patients/${widget.initial!['patientId']}', fields, filePath: _pickedPath);
      } else {
        await api.multipart('POST', '/api/patients', fields, filePath: _pickedPath);
      }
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
      appBar: AppBar(title: Text(_editing ? 'Edit patient' : 'New patient')),
      body: Form(
        key: _form,
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
          PhotoPickerField(
            name: _name.text,
            existingUrl: _removePhoto ? null : _existingPhoto,
            pickedPath: _pickedPath,
            onPick: () async {
              final path = await pickPhoto(context);
              if (path != null) setState(() => _pickedPath = path);
            },
            onRemove: () => setState(() {
              _pickedPath = null;
              _removePhoto = true;
            }),
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _name,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(labelText: 'Full name', prefixIcon: Icon(Icons.person_outline)),
            validator: (v) => (v ?? '').trim().length < 2 ? 'Enter the patient name' : null,
          ),
          const SizedBox(height: 14),
          TextFormField(
            controller: _cnic,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'CNIC', hintText: '12345-1234567-1', prefixIcon: Icon(Icons.badge_outlined)),
            validator: (v) {
              final s = (v ?? '').trim();
              return RegExp(r'^[0-9\-]{5,20}$').hasMatch(s) ? null : 'Enter a valid CNIC';
            },
          ),
          const SizedBox(height: 14),
          TextFormField(
            controller: _phone,
            keyboardType: TextInputType.phone,
            decoration: const InputDecoration(labelText: 'Phone (optional)', prefixIcon: Icon(Icons.phone_outlined)),
            validator: (v) {
              final s = (v ?? '').trim();
              return s.isEmpty || RegExp(r'^[0-9+\-\s()]{7,20}$').hasMatch(s) ? null : 'Enter a valid phone number';
            },
          ),
          const SizedBox(height: 14),
          TextFormField(
            controller: _email,
            keyboardType: TextInputType.emailAddress,
            decoration: const InputDecoration(labelText: 'Email (optional)', prefixIcon: Icon(Icons.mail_outline)),
            validator: (v) {
              final s = (v ?? '').trim();
              return s.isEmpty || RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(s) ? null : 'Enter a valid email';
            },
          ),
          const SizedBox(height: 14),
          DateField(label: 'Date of birth', value: _dob, onTap: () => _pickDate(true), errorText: _dobError),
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
          DropdownButtonFormField<String>(
            value: _blood,
            decoration: const InputDecoration(labelText: 'Blood group', prefixIcon: Icon(Icons.bloodtype_outlined)),
            items: [for (final b in bloodGroups) DropdownMenuItem(value: b, child: Text(b))],
            onChanged: (v) => setState(() => _blood = v),
            validator: (v) => v == null ? 'Select a blood group' : null,
          ),
          const SizedBox(height: 14),
          DateField(label: 'Admission date', value: _admission, onTap: () => _pickDate(false)),
          const SizedBox(height: 24),
          BusyButton(label: _editing ? 'Save changes' : 'Register patient', busy: _busy, onPressed: _save),
        ]),
      ),
    );
  }
}
