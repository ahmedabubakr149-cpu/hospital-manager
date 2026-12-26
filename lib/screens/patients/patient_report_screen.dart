import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/api_client.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';

class PatientReportScreen extends StatefulWidget {
  const PatientReportScreen({super.key});
  @override
  State<PatientReportScreen> createState() => _PatientReportScreenState();
}

class _PatientReportScreenState extends State<PatientReportScreen> {
  late DateTimeRange _range;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _range = DateTimeRange(start: DateTime(now.year, now.month, now.day).subtract(const Duration(days: 30)), end: DateTime(now.year, now.month, now.day));
  }

  Future<void> _pick() async {
    final r = await showDateRangePicker(
      context: context,
      initialDateRange: _range,
      firstDate: DateTime(2000),
      lastDate: DateTime.now(),
    );
    if (r != null) setState(() => _range = r);
  }

  @override
  Widget build(BuildContext context) {
    final api = context.read<ApiClient>();
    return Scaffold(
      appBar: AppBar(title: const Text('Registration report')),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(48),
              backgroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            onPressed: _pick,
            icon: const Icon(Icons.date_range_outlined),
            label: Text('${fmtDate(_range.start.toIso8601String())}  –  ${fmtDate(_range.end.toIso8601String())}'),
          ),
        ),
        Expanded(
          child: Loader<Map<String, dynamic>>(
            key: ValueKey('${_range.start}|${_range.end}'),
            load: () => api.getMap('/api/patients/report', query: {'from': ymd(_range.start), 'to': ymd(_range.end)}),
            builder: (context, d) {
              final rows = (d['patients'] as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
              return ListView(physics: const AlwaysScrollableScrollPhysics(), padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
                Row(children: [
                  Expanded(child: StatTile(icon: Icons.groups_rounded, label: 'Registered', value: '${toInt(d['total'])}', color: AppColors.primary)),
                  const SizedBox(width: 10),
                  Expanded(child: StatTile(icon: Icons.bed_rounded, label: 'Admitted', value: '${toInt(d['admitted'])}', color: AppColors.info)),
                ]),
                const SizedBox(height: 10),
                if (rows.isEmpty)
                  const EmptyState(icon: Icons.inbox_outlined, title: 'No registrations in this period')
                else
                  for (final p in rows)
                    AppCard(
                      child: Row(children: [
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(str(p['patientName']), style: const TextStyle(fontWeight: FontWeight.w700)),
                            Text('${str(p['age'])} yrs • ${str(p['gender'])} • ${str(p['bloodGroup'])}', style: const TextStyle(color: AppColors.muted, fontSize: 12)),
                            Text('Registered ${fmtDate(p['registrationDate'])}', style: const TextStyle(color: AppColors.muted, fontSize: 12)),
                          ]),
                        ),
                        StatusChip(str(p['status'], 'Unknown')),
                      ]),
                    ),
              ]);
            },
          ),
        ),
      ]),
    );
  }
}
