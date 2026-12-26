import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/api_client.dart';
import '../../core/auth_state.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';
import 'patient_form_screen.dart';

class PatientDetailScreen extends StatefulWidget {
  const PatientDetailScreen({super.key, required this.id});
  final int id;
  @override
  State<PatientDetailScreen> createState() => _PatientDetailScreenState();
}

class _PatientDetailScreenState extends State<PatientDetailScreen> {
  int _version = 0;
  Map<String, dynamic>? _loaded;

  Future<void> _edit() async {
    final changed = await Navigator.push<bool>(
        context, MaterialPageRoute(builder: (_) => PatientFormScreen(initial: _loaded)));
    if (changed == true && mounted) setState(() => _version++);
  }

  Future<void> _toggleStatus(String current) async {
    final admitted = current.toLowerCase() == 'admitted';
    final ok = await confirmDialog(context,
        title: admitted ? 'Discharge patient?' : 'Re-admit patient?',
        message: admitted ? 'The discharge date will be set to today.' : 'The patient will be marked as admitted again.',
        confirmLabel: admitted ? 'Discharge' : 'Re-admit');
    if (!ok || !mounted) return;
    try {
      await context.read<ApiClient>().patch('/api/patients/${widget.id}/status', {'status': admitted ? 'Discharged' : 'Admitted'});
      if (mounted) setState(() => _version++);
    } catch (e) {
      if (mounted) showMsg(context, errText(e), error: true);
    }
  }

  Future<void> _delete(String name) async {
    final ok = await confirmDialog(context,
        title: 'Delete patient?',
        message: 'This permanently removes $name and returns any assigned medicines to stock.',
        confirmLabel: 'Delete',
        danger: true);
    if (!ok || !mounted) return;
    try {
      await context.read<ApiClient>().delete('/api/patients/${widget.id}');
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) showMsg(context, errText(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthState>();
    final api = context.read<ApiClient>();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Patient'),
        actions: [
          if (auth.can('patientsWrite') && _loaded != null) IconButton(icon: const Icon(Icons.edit_outlined), onPressed: _edit),
          if (auth.can('patientsDelete') && _loaded != null)
            IconButton(icon: const Icon(Icons.delete_outline, color: AppColors.danger), onPressed: () => _delete(str(_loaded!['patientName'], 'this patient'))),
        ],
      ),
      body: Loader<Map<String, dynamic>>(
        key: ValueKey(_version),
        load: () async {
          final d = await api.getMap('/api/patients/${widget.id}');
          _loaded = Map<String, dynamic>.from(d['patient'] as Map);
          if (mounted) WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? setState(() {}) : null);
          return d;
        },
        builder: (context, d) {
          final p = Map<String, dynamic>.from(d['patient'] as Map);
          final meds = (d['medicines'] as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
          final status = str(p['status'], 'Unknown');
          final hasClinical = [p['symptoms'], p['diagnosis'], p['testsRecommended'], p['doctorNotes']].any((v) => '${v ?? ''}'.trim().isNotEmpty);
          return ListView(physics: const AlwaysScrollableScrollPhysics(), padding: const EdgeInsets.all(16), children: [
            AppCard(
              child: Column(children: [
                Avatar(name: str(p['patientName'], '?'), photoUrl: p['photoUrl'] as String?, radius: 44),
                const SizedBox(height: 12),
                Text(str(p['patientName']), textAlign: TextAlign.center, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                const SizedBox(height: 6),
                StatusChip(status),
                const SizedBox(height: 4),
                Text('Patient #${p['patientId']}', style: const TextStyle(color: AppColors.muted, fontSize: 12)),
              ]),
            ),
            const SectionTitle('Details'),
            AppCard(
              child: Column(children: [
                InfoRow('CNIC', str(p['cnic'])),
                InfoRow('Age / Gender', '${str(p['age'])} yrs • ${str(p['gender'])}'),
                InfoRow('Blood group', str(p['bloodGroup'])),
                InfoRow('Date of birth', fmtDate(p['dob'])),
                InfoRow('Phone', str(p['phoneNumber'])),
                InfoRow('Email', str(p['email'])),
                InfoRow('Admitted', fmtDate(p['admissionDate'])),
                if (status.toLowerCase() == 'discharged') InfoRow('Discharged', fmtDate(p['dischargeDate'])),
                InfoRow('Registered', fmtDate(p['registrationDate'])),
              ]),
            ),
            if (hasClinical || meds.isNotEmpty) ...[
              const SectionTitle('Clinical'),
              AppCard(
                child: Column(children: [
                  InfoRow('Symptoms', str(p['symptoms'])),
                  InfoRow('Diagnosis', str(p['diagnosis'])),
                  InfoRow('Tests', str(p['testsRecommended'])),
                  InfoRow('Doctor notes', str(p['doctorNotes'])),
                ]),
              ),
              if (meds.isNotEmpty)
                AppCard(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Text('Medicines', style: TextStyle(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 6),
                    for (final m in meds)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(children: [
                          const Icon(Icons.medication_outlined, size: 18, color: AppColors.primary),
                          const SizedBox(width: 8),
                          Expanded(child: Text(str(m['itemName']))),
                          Text('× ${toInt(m['quantity'])}', style: const TextStyle(fontWeight: FontWeight.w700)),
                        ]),
                      ),
                  ]),
                ),
            ],
            if (auth.can('patientsWrite')) ...[
              const SizedBox(height: 8),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                icon: Icon(status.toLowerCase() == 'admitted' ? Icons.logout_rounded : Icons.login_rounded),
                label: Text(status.toLowerCase() == 'admitted' ? 'Discharge patient' : 'Re-admit patient'),
                onPressed: () => _toggleStatus(status),
              ),
            ],
          ]);
        },
      ),
    );
  }
}
