import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/api_client.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';

class MedicineReportScreen extends StatelessWidget {
  const MedicineReportScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final api = context.read<ApiClient>();
    return Scaffold(
      appBar: AppBar(title: const Text('Medicine report')),
      body: Loader<List<Map<String, dynamic>>>(
        load: () => api.getList('/api/medicine-report'),
        builder: (context, rows) {
          if (rows.isEmpty) {
            return ListView(physics: const AlwaysScrollableScrollPhysics(), children: const [
              SizedBox(height: 80),
              EmptyState(icon: Icons.medication_outlined, title: 'No medicines assigned yet'),
            ]);
          }
          final grouped = <int, List<Map<String, dynamic>>>{};
          for (final r in rows) {
            grouped.putIfAbsent(toInt(r['patientId']), () => []).add(r);
          }
          final total = rows.fold<int>(0, (s, r) => s + toInt(r['quantity']));
          return ListView(physics: const AlwaysScrollableScrollPhysics(), padding: const EdgeInsets.all(16), children: [
            Row(children: [
              Expanded(child: StatTile(icon: Icons.people_alt_outlined, label: 'Patients', value: '${grouped.length}', color: AppColors.primary)),
              const SizedBox(width: 10),
              Expanded(child: StatTile(icon: Icons.medication_outlined, label: 'Units given', value: '$total', color: AppColors.info)),
            ]),
            const SizedBox(height: 12),
            for (final entry in grouped.entries)
              AppCard(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Avatar(name: str(entry.value.first['patientName'], '?'), radius: 18),
                    const SizedBox(width: 10),
                    Expanded(child: Text(str(entry.value.first['patientName']), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15))),
                  ]),
                  const Divider(height: 20),
                  for (final m in entry.value)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Row(children: [
                        const Icon(Icons.circle, size: 6, color: AppColors.primary),
                        const SizedBox(width: 10),
                        Expanded(child: Text(str(m['itemName']))),
                        Text('× ${toInt(m['quantity'])}', style: const TextStyle(fontWeight: FontWeight.w700)),
                      ]),
                    ),
                ]),
              ),
          ]);
        },
      ),
    );
  }
}
