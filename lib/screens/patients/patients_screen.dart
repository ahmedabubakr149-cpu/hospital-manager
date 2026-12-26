import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/api_client.dart';
import '../../core/auth_state.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';
import 'patient_detail_screen.dart';
import 'patient_form_screen.dart';
import 'patient_report_screen.dart';

class PatientsScreen extends StatefulWidget {
  const PatientsScreen({super.key});
  @override
  State<PatientsScreen> createState() => _PatientsScreenState();
}

class _PatientsScreenState extends State<PatientsScreen> {
  Timer? _debounce;
  String _query = '';
  String _status = '';
  int _version = 0;

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  void _onSearch(String v) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), () {
      if (mounted) setState(() => _query = v.trim());
    });
  }

  Future<void> _open(Widget page) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => page));
    if (mounted) setState(() => _version++);
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthState>();
    final api = context.read<ApiClient>();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Patients'),
        actions: [
          IconButton(
            tooltip: 'Registration report',
            icon: const Icon(Icons.bar_chart_rounded),
            onPressed: () => _open(const PatientReportScreen()),
          ),
        ],
      ),
      floatingActionButton: auth.can('patientsWrite')
          ? FloatingActionButton.extended(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              onPressed: () => _open(const PatientFormScreen()),
              icon: const Icon(Icons.person_add_alt_1_rounded),
              label: const Text('Add patient'),
            )
          : null,
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: TextField(
            onChanged: _onSearch,
            decoration: const InputDecoration(hintText: 'Search name, CNIC or phone', prefixIcon: Icon(Icons.search)),
          ),
        ),
        SizedBox(
          height: 44,
          child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 16), children: [
            for (final f in const [['All', ''], ['Admitted', 'Admitted'], ['Discharged', 'Discharged']])
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  label: Text(f[0]),
                  selected: _status == f[1],
                  onSelected: (_) => setState(() => _status = f[1]),
                ),
              ),
          ]),
        ),
        Expanded(
          child: Loader<List<Map<String, dynamic>>>(
            key: ValueKey('$_query|$_status|$_version'),
            load: () => api.getList('/api/patients', query: {'search': _query, 'status': _status}),
            builder: (context, rows) {
              if (rows.isEmpty) {
                return ListView(physics: const AlwaysScrollableScrollPhysics(), children: const [
                  SizedBox(height: 60),
                  EmptyState(icon: Icons.people_outline, title: 'No patients found', subtitle: 'Try a different search or filter.'),
                ]);
              }
              return ListView.builder(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 90),
                itemCount: rows.length,
                itemBuilder: (context, i) {
                  final p = rows[i];
                  return AppCard(
                    onTap: () => _open(PatientDetailScreen(id: toInt(p['patientId']))),
                    child: Row(children: [
                      Avatar(name: str(p['patientName'], '?'), photoUrl: p['photoUrl'] as String?, radius: 26),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(str(p['patientName']), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                          const SizedBox(height: 2),
                          Text('${str(p['age'])} yrs • ${str(p['gender'])} • ${str(p['bloodGroup'])}', style: const TextStyle(color: AppColors.muted, fontSize: 12.5)),
                          Text('Admitted ${fmtDate(p['admissionDate'])}', style: const TextStyle(color: AppColors.muted, fontSize: 12)),
                        ]),
                      ),
                      StatusChip(str(p['status'], 'Unknown')),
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
