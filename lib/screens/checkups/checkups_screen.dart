import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/api_client.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';
import 'checkup_form_screen.dart';

class CheckupsScreen extends StatelessWidget {
  const CheckupsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Doctor checkups'),
          bottom: const TabBar(
            labelColor: AppColors.primary,
            indicatorColor: AppColors.primary,
            tabs: [Tab(text: 'Waiting'), Tab(text: 'Completed')],
          ),
        ),
        body: const TabBarView(children: [
          _Queue(completed: false),
          _Queue(completed: true),
        ]),
      ),
    );
  }
}

class _Queue extends StatefulWidget {
  const _Queue({required this.completed});
  final bool completed;
  @override
  State<_Queue> createState() => _QueueState();
}

class _QueueState extends State<_Queue> {
  Timer? _debounce;
  String _query = '';
  int _version = 0;

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final api = context.read<ApiClient>();
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
        child: TextField(
          onChanged: (v) {
            _debounce?.cancel();
            _debounce = Timer(const Duration(milliseconds: 400), () {
              if (mounted) setState(() => _query = v.trim());
            });
          },
          decoration: const InputDecoration(hintText: 'Search patient', prefixIcon: Icon(Icons.search)),
        ),
      ),
      Expanded(
        child: Loader<List<Map<String, dynamic>>>(
          key: ValueKey('$_query|$_version'),
          load: () => api.getList(widget.completed ? '/api/checkups/completed' : '/api/checkups/pending', query: {'search': _query}),
          builder: (context, rows) {
            if (rows.isEmpty) {
              return ListView(physics: const AlwaysScrollableScrollPhysics(), children: [
                const SizedBox(height: 60),
                EmptyState(
                  icon: widget.completed ? Icons.fact_check_outlined : Icons.task_alt_rounded,
                  title: widget.completed ? 'No completed checkups' : 'No patients waiting',
                  subtitle: widget.completed ? 'Completed checkups appear here.' : 'You are all caught up.',
                ),
              ]);
            }
            return ListView.builder(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
              itemCount: rows.length,
              itemBuilder: (context, i) {
                final p = rows[i];
                return AppCard(
                  onTap: () async {
                    await Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => CheckupFormScreen(
                          patientId: toInt(p['patientId']),
                          completed: widget.completed,
                        ),
                      ),
                    );
                    if (mounted) setState(() => _version++);
                  },
                  child: Row(children: [
                    Avatar(name: str(p['patientName'], '?'), photoUrl: p['photoUrl'] as String?, radius: 26),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(str(p['patientName']), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                        Text('${str(p['age'])} yrs • ${str(p['gender'])} • ${str(p['bloodGroup'])}', style: const TextStyle(color: AppColors.muted, fontSize: 12.5)),
                        Text('Admitted ${fmtDate(p['admissionDate'])}', style: const TextStyle(color: AppColors.muted, fontSize: 12)),
                      ]),
                    ),
                    StatusChip(widget.completed ? 'Edit' : 'Start', color: widget.completed ? AppColors.info : AppColors.primary),
                  ]),
                );
              },
            );
          },
        ),
      ),
    ]);
  }
}
