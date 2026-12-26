import 'dart:math';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../core/auth_state.dart';
import '../core/theme.dart';
import '../widgets/common.dart';
import 'admin/users_screen.dart';
import 'checkups/checkups_screen.dart';
import 'checkups/medicine_report_screen.dart';
import 'dashboard_screen.dart';
import 'doctors/doctors_screen.dart';
import 'inventory/inventory_screen.dart';
import 'patients/patients_screen.dart';

class _Tab {
  const _Tab(this.label, this.icon, this.selectedIcon, this.page);
  final String label;
  final IconData icon;
  final IconData selectedIcon;
  final Widget page;
}

class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthState>();
    final tabs = <_Tab>[
      const _Tab('Home', Icons.dashboard_outlined, Icons.dashboard_rounded, DashboardScreen()),
      if (auth.can('patients')) const _Tab('Patients', Icons.people_outline, Icons.people_rounded, PatientsScreen()),
      if (auth.can('checkups'))
        const _Tab('Checkups', Icons.medical_services_outlined, Icons.medical_services_rounded, CheckupsScreen()),
      if (auth.can('inventory'))
        const _Tab('Inventory', Icons.inventory_2_outlined, Icons.inventory_2_rounded, InventoryScreen()),
      const _Tab('More', Icons.grid_view_outlined, Icons.grid_view_rounded, MoreScreen()),
    ];
    final idx = min(_index, tabs.length - 1);
    return Scaffold(
      body: IndexedStack(index: idx, children: [for (final t in tabs) t.page]),
      bottomNavigationBar: NavigationBar(
        selectedIndex: idx,
        onDestinationSelected: (v) => setState(() => _index = v),
        destinations: [
          for (final t in tabs)
            NavigationDestination(icon: Icon(t.icon), selectedIcon: Icon(t.selectedIcon, color: AppColors.primary), label: t.label),
        ],
      ),
    );
  }
}

class MoreScreen extends StatelessWidget {
  const MoreScreen({super.key});

  void _go(BuildContext context, Widget page) =>
      Navigator.push(context, MaterialPageRoute(builder: (_) => page));

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthState>();
    Widget tile(IconData icon, String title, String sub, VoidCallback onTap) => AppCard(
          onTap: onTap,
          child: Row(children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: AppColors.primary.withOpacity(0.1), borderRadius: BorderRadius.circular(12)),
              child: Icon(icon, color: AppColors.primary),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
                Text(sub, style: const TextStyle(color: AppColors.muted, fontSize: 12)),
              ]),
            ),
            const Icon(Icons.chevron_right, color: AppColors.muted),
          ]),
        );

    return Scaffold(
      appBar: AppBar(title: const Text('More')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        AppCard(
          child: Row(children: [
            Avatar(name: auth.fullName, radius: 28),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(auth.fullName, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                Text('${auth.user?['email'] ?? ''}', style: const TextStyle(color: AppColors.muted)),
                const SizedBox(height: 6),
                StatusChip(auth.role, color: AppColors.primary),
              ]),
            ),
          ]),
        ),
        const SectionTitle('Manage'),
        if (auth.can('doctors')) tile(Icons.badge_outlined, 'Doctors', 'Directory and availability', () => _go(context, const DoctorsScreen())),
        if (auth.can('medicineReport'))
          tile(Icons.medication_outlined, 'Medicine report', 'Medicines assigned to patients', () => _go(context, const MedicineReportScreen())),
        if (auth.can('users')) tile(Icons.admin_panel_settings_outlined, 'Staff accounts', 'Create and manage logins', () => _go(context, const UsersScreen())),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(50),
            foregroundColor: AppColors.danger,
            side: const BorderSide(color: AppColors.danger),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
          icon: const Icon(Icons.logout),
          label: const Text('Sign out'),
          onPressed: () async {
            if (await confirmDialog(context, title: 'Sign out?', message: 'You will need to sign in again.', confirmLabel: 'Sign out')) {
              await auth.logout();
            }
          },
        ),
      ]),
    );
  }
}
