import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/api_client.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';

class CheckupFormScreen extends StatefulWidget {
  const CheckupFormScreen({super.key, required this.patientId, required this.completed});
  final int patientId;
  final bool completed; // true = editing an existing checkup
  @override
  State<CheckupFormScreen> createState() => _CheckupFormScreenState();
}

class _CheckupFormScreenState extends State<CheckupFormScreen> {
  static const _known = ['Fever', 'Cough', 'Headache', 'Chest pain', 'Breathing difficulty', 'Nausea', 'Vomiting', 'Abdominal pain'];

  bool _loading = true;
  bool _busy = false;
  String? _error;
  Map<String, dynamic> _patient = {};
  List<Map<String, dynamic>> _stock = [];
  final Set<String> _symptoms = {};
  final _other = TextEditingController();
  final _diagnosis = TextEditingController();
  final _tests = TextEditingController();
  final _notes = TextEditingController();
  final Map<int, int> _meds = {}; // itemId -> quantity chosen
  final Map<int, int> _assigned = {}; // itemId -> quantity already given (when editing)
  final Map<int, String> _names = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in [_other, _diagnosis, _tests, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final api = context.read<ApiClient>();
    try {
      final detail = await api.getMap('/api/checkups/${widget.patientId}');
      final stock = await api.getList('/api/items');
      final p = Map<String, dynamic>.from(detail['patient'] as Map);
      final extras = <String>[];
      for (final s in '${p['symptoms'] ?? ''}'.split(',')) {
        final t = s.trim();
        if (t.isEmpty) continue;
        _known.contains(t) ? _symptoms.add(t) : extras.add(t);
      }
      _other.text = extras.join(', ');
      _diagnosis.text = '${p['diagnosis'] ?? ''}';
      _tests.text = '${p['testsRecommended'] ?? ''}';
      _notes.text = '${p['doctorNotes'] ?? ''}';
      for (final m in (detail['medicines'] as List)) {
        final row = Map<String, dynamic>.from(m as Map);
        final id = toInt(row['itemId']);
        _meds[id] = toInt(row['quantity']);
        _assigned[id] = toInt(row['quantity']);
        _names[id] = str(row['itemName']);
      }
      for (final s in stock) {
        _names[toInt(s['itemId'])] = str(s['itemName']);
      }
      if (!mounted) return;
      setState(() {
        _patient = p;
        _stock = stock;
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = errText(e);
          _loading = false;
        });
      }
    }
  }

  int _available(int itemId) {
    final s = _stock.where((e) => toInt(e['itemId']) == itemId);
    final inStock = s.isEmpty ? 0 : toInt(s.first['currentStock']);
    return inStock + (_assigned[itemId] ?? 0);
  }

  Future<void> _addMedicine() async {
    final id = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => _MedicinePicker(
        stock: _stock,
        exclude: _meds.keys.toSet(),
        available: _available,
      ),
    );
    if (id != null) setState(() => _meds[id] = 1);
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    try {
      final symptoms = [..._known.where(_symptoms.contains), if (_other.text.trim().isNotEmpty) _other.text.trim()].join(', ');
      final body = {
        'symptoms': symptoms,
        'diagnosis': _diagnosis.text.trim(),
        'testsRecommended': _tests.text.trim(),
        'doctorNotes': _notes.text.trim(),
        'medicines': [for (final e in _meds.entries) {'itemId': e.key, 'quantity': e.value}],
      };
      final api = context.read<ApiClient>();
      if (widget.completed) {
        await api.put('/api/checkups/${widget.patientId}', body);
      } else {
        await api.post('/api/checkups/${widget.patientId}/complete', body);
      }
      if (!mounted) return;
      showMsg(context, widget.completed ? 'Checkup updated' : 'Checkup completed');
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
      appBar: AppBar(title: Text(widget.completed ? 'Edit checkup' : 'Patient checkup')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? ErrorState(message: _error!, onRetry: _load)
              : _buildForm(),
      bottomNavigationBar: (_loading || _error != null)
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: BusyButton(label: widget.completed ? 'Save changes' : 'Complete checkup', busy: _busy, onPressed: _save),
              ),
            ),
    );
  }

  Widget _buildForm() {
    return ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
      AppCard(
        child: Row(children: [
          Avatar(name: str(_patient['patientName'], '?'), photoUrl: _patient['photoUrl'] as String?, radius: 28),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(str(_patient['patientName']), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
              Text('${str(_patient['age'])} yrs • ${str(_patient['gender'])} • ${str(_patient['bloodGroup'])}', style: const TextStyle(color: AppColors.muted)),
              Text('Admitted ${fmtDate(_patient['admissionDate'])}', style: const TextStyle(color: AppColors.muted, fontSize: 12)),
            ]),
          ),
        ]),
      ),
      const SectionTitle('Symptoms'),
      Wrap(spacing: 8, runSpacing: 4, children: [
        for (final s in _known)
          FilterChip(
            label: Text(s),
            selected: _symptoms.contains(s),
            onSelected: (v) => setState(() => v ? _symptoms.add(s) : _symptoms.remove(s)),
          ),
      ]),
      const SizedBox(height: 10),
      TextField(controller: _other, decoration: const InputDecoration(labelText: 'Other symptoms')),
      const SectionTitle('Assessment'),
      TextField(controller: _diagnosis, maxLines: 3, maxLength: 1000, decoration: const InputDecoration(labelText: 'Diagnosis', alignLabelWithHint: true)),
      const SizedBox(height: 6),
      TextField(controller: _tests, maxLines: 2, maxLength: 1000, decoration: const InputDecoration(labelText: 'Tests recommended', alignLabelWithHint: true)),
      const SizedBox(height: 6),
      TextField(controller: _notes, maxLines: 3, maxLength: 1000, decoration: const InputDecoration(labelText: 'Doctor notes', alignLabelWithHint: true)),
      SectionTitle('Medicines',
          trailing: TextButton.icon(onPressed: _addMedicine, icon: const Icon(Icons.add), label: const Text('Add'))),
      if (_meds.isEmpty)
        const AppCard(child: Text('No medicines selected.', style: TextStyle(color: AppColors.muted)))
      else
        for (final e in _meds.entries) _medRow(e.key, e.value),
    ]);
  }

  Widget _medRow(int id, int qty) {
    final avail = _available(id);
    return AppCard(
      padding: const EdgeInsets.fromLTRB(14, 8, 6, 8),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(_names[id] ?? 'Item #$id', style: const TextStyle(fontWeight: FontWeight.w700)),
            Text('Available: $avail', style: TextStyle(fontSize: 12, color: qty > avail ? AppColors.danger : AppColors.muted)),
          ]),
        ),
        IconButton(
          icon: const Icon(Icons.remove_circle_outline),
          onPressed: qty > 1 ? () => setState(() => _meds[id] = qty - 1) : null,
        ),
        SizedBox(width: 28, child: Text('$qty', textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16))),
        IconButton(
          icon: const Icon(Icons.add_circle_outline),
          onPressed: qty < avail ? () => setState(() => _meds[id] = qty + 1) : null,
        ),
        IconButton(
          icon: const Icon(Icons.delete_outline, color: AppColors.danger),
          onPressed: () => setState(() => _meds.remove(id)),
        ),
      ]),
    );
  }
}

class _MedicinePicker extends StatefulWidget {
  const _MedicinePicker({required this.stock, required this.exclude, required this.available});
  final List<Map<String, dynamic>> stock;
  final Set<int> exclude;
  final int Function(int itemId) available;
  @override
  State<_MedicinePicker> createState() => _MedicinePickerState();
}

class _MedicinePickerState extends State<_MedicinePicker> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final items = widget.stock
        .where((s) => !widget.exclude.contains(toInt(s['itemId'])))
        .where((s) => str(s['itemName'], '').toLowerCase().contains(_q.toLowerCase()))
        .toList();
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.7,
        child: Column(children: [
          const SizedBox(height: 12),
          Container(width: 40, height: 4, decoration: BoxDecoration(color: AppColors.line, borderRadius: BorderRadius.circular(2))),
          Padding(
            padding: const EdgeInsets.all(16),
            child: TextField(
              autofocus: false,
              onChanged: (v) => setState(() => _q = v),
              decoration: const InputDecoration(hintText: 'Search medicine', prefixIcon: Icon(Icons.search)),
            ),
          ),
          Expanded(
            child: items.isEmpty
                ? const Center(child: Text('No medicines found', style: TextStyle(color: AppColors.muted)))
                : ListView.builder(
                    itemCount: items.length,
                    itemBuilder: (context, i) {
                      final id = toInt(items[i]['itemId']);
                      final avail = widget.available(id);
                      return ListTile(
                        enabled: avail > 0,
                        leading: const Icon(Icons.medication_outlined),
                        title: Text(str(items[i]['itemName'])),
                        subtitle: Text(avail > 0 ? 'Available: $avail' : 'Out of stock'),
                        onTap: avail > 0 ? () => Navigator.pop(context, id) : null,
                      );
                    },
                  ),
          ),
        ]),
      ),
    );
  }
}
