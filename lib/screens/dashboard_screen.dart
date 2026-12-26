import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../core/api_client.dart';
import '../core/auth_state.dart';
import '../core/format.dart';
import '../core/theme.dart';
import '../widgets/common.dart';

class DashboardScreen extends StatelessWidget {
  const DashboardScreen({super.key});

  String _greeting() {
    final h = DateTime.now().hour;
    return h < 12 ? 'Good morning' : (h < 17 ? 'Good afternoon' : 'Good evening');
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthState>();
    final api = context.read<ApiClient>();
    final tileWidth = (MediaQuery.of(context).size.width - 32 - 12) / 2;

    return Scaffold(
      body: Loader<Map<String, dynamic>>(
        load: () => api.getMap('/api/dashboard'),
        builder: (context, d) {
          final c = Map<String, dynamic>.from(d['counts'] as Map);
          final blood = (d['bloodGroups'] as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
          final recent = (d['recentPatients'] as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
          final male = toInt(c['malePatients']);
          final female = toInt(c['femalePatients']);
          final maxBlood = blood.fold<int>(1, (m, e) => toInt(e['total']) > m ? toInt(e['total']) : m);

          Widget tile(IconData i, String l, dynamic v, Color col) =>
              SizedBox(width: tileWidth, child: StatTile(icon: i, label: l, value: v is String ? v : '${toInt(v)}', color: col));

          return ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.zero,
            children: [
              Container(
                padding: EdgeInsets.fromLTRB(20, MediaQuery.of(context).padding.top + 20, 20, 28),
                decoration: const BoxDecoration(
                  gradient: LinearGradient(colors: [AppColors.primary, AppColors.primaryDark], begin: Alignment.topLeft, end: Alignment.bottomRight),
                  borderRadius: BorderRadius.vertical(bottom: Radius.circular(28)),
                ),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(_greeting(), style: TextStyle(color: Colors.white.withOpacity(0.85), fontSize: 14)),
                  const SizedBox(height: 2),
                  Text(auth.firstName.isEmpty ? 'Welcome' : auth.firstName,
                      style: const TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 10),
                  StatusChip(auth.role, color: Colors.white),
                ]),
              ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Wrap(spacing: 12, runSpacing: 12, children: [
                    tile(Icons.groups_rounded, 'Total patients', c['totalPatients'], AppColors.primary),
                    tile(Icons.bed_rounded, 'Admitted', c['admittedPatients'], AppColors.info),
                    tile(Icons.exit_to_app_rounded, 'Discharged', c['dischargedPatients'], AppColors.muted),
                    tile(Icons.pending_actions_rounded, 'Awaiting checkup', c['pendingCheckups'], AppColors.warn),
                    tile(Icons.medical_information_rounded, 'Doctors', c['totalDoctors'], AppColors.success),
                    tile(Icons.person_rounded, 'Male / Female doctors', '${toInt(c['maleDoctors'])}/${toInt(c['femaleDoctors'])}', AppColors.pink),
                  ]),
                  const SectionTitle('Patients by gender'),
                  AppCard(
                    child: Column(children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: SizedBox(
                          height: 14,
                          child: (male + female) == 0
                              ? Container(color: AppColors.line)
                              : Row(children: [
                                  if (male > 0) Expanded(flex: male, child: Container(color: AppColors.info)),
                                  if (female > 0) Expanded(flex: female, child: Container(color: AppColors.pink)),
                                ]),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                        _legend(AppColors.info, 'Male', male),
                        _legend(AppColors.pink, 'Female', female),
                      ]),
                    ]),
                  ),
                  const SectionTitle('Blood groups'),
                  AppCard(
                    child: blood.isEmpty
                        ? const Padding(padding: EdgeInsets.all(8), child: Text('No data yet', style: TextStyle(color: AppColors.muted)))
                        : Column(children: [
                            for (final b in blood)
                              Padding(
                                padding: const EdgeInsets.symmetric(vertical: 5),
                                child: Row(children: [
                                  SizedBox(width: 36, child: Text('${b['bloodGroup']}', style: const TextStyle(fontWeight: FontWeight.w700))),
                                  Expanded(
                                    child: LinearProgressIndicator(
                                      value: toInt(b['total']) / maxBlood,
                                      minHeight: 10,
                                      borderRadius: BorderRadius.circular(6),
                                      backgroundColor: AppColors.line,
                                      color: AppColors.danger.withOpacity(0.8),
                                    ),
                                  ),
                                  SizedBox(width: 36, child: Text('${toInt(b['total'])}', textAlign: TextAlign.end, style: const TextStyle(color: AppColors.muted))),
                                ]),
                              ),
                          ]),
                  ),
                  if (recent.isNotEmpty) ...[
                    const SectionTitle('Recent patients'),
                    for (final p in recent)
                      AppCard(
                        child: Row(children: [
                          Avatar(name: str(p['patientName'], '?'), photoUrl: p['photoUrl'] as String?, radius: 22),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(str(p['patientName']), style: const TextStyle(fontWeight: FontWeight.w700)),
                              Text('${str(p['age'])} yrs • ${str(p['gender'])} • ${str(p['bloodGroup'])}',
                                  style: const TextStyle(color: AppColors.muted, fontSize: 12)),
                            ]),
                          ),
                          StatusChip(str(p['status'], 'Unknown')),
                        ]),
                      ),
                  ],
                ]),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _legend(Color c, String label, int n) => Row(children: [
        Container(width: 10, height: 10, decoration: BoxDecoration(color: c, shape: BoxShape.circle)),
        const SizedBox(width: 6),
        Text('$label  ', style: const TextStyle(color: AppColors.muted)),
        Text('$n', style: const TextStyle(fontWeight: FontWeight.w800)),
      ]);
}
