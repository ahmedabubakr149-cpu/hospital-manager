import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/api_client.dart';
import '../../core/auth_state.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';

class InventoryScreen extends StatefulWidget {
  const InventoryScreen({super.key});
  @override
  State<InventoryScreen> createState() => _InventoryScreenState();
}

class _InventoryScreenState extends State<InventoryScreen> {
  Timer? _debounce;
  String _query = '';
  int _version = 0;

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  Future<void> _open([Map<String, dynamic>? item]) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => ItemFormScreen(initial: item)));
    if (mounted) setState(() => _version++);
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthState>();
    final api = context.read<ApiClient>();
    final canWrite = auth.can('inventoryWrite');
    return Scaffold(
      appBar: AppBar(title: const Text('Inventory')),
      floatingActionButton: canWrite
          ? FloatingActionButton.extended(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              onPressed: () => _open(),
              icon: const Icon(Icons.add),
              label: const Text('Add item'))
          : null,
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: TextField(
            onChanged: (v) {
              _debounce?.cancel();
              _debounce = Timer(const Duration(milliseconds: 300), () {
                if (mounted) setState(() => _query = v.trim());
              });
            },
            decoration: const InputDecoration(hintText: 'Search items', prefixIcon: Icon(Icons.search)),
          ),
        ),
        Expanded(
          child: Loader<List<Map<String, dynamic>>>(
            key: ValueKey('$_query|$_version'),
            load: () => api.getList('/api/items', query: {'search': _query}),
            builder: (context, rows) {
              if (rows.isEmpty) {
                return ListView(physics: const AlwaysScrollableScrollPhysics(), children: const [
                  SizedBox(height: 60),
                  EmptyState(icon: Icons.inventory_2_outlined, title: 'No items found'),
                ]);
              }
              return ListView.builder(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 90),
                itemCount: rows.length,
                itemBuilder: (context, i) {
                  final it = rows[i];
                  final stock = toInt(it['currentStock']);
                  final color = stock == 0 ? AppColors.danger : (stock < 10 ? AppColors.warn : AppColors.success);
                  return AppCard(
                    onTap: canWrite ? () => _open(it) : null,
                    child: Row(children: [
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(color: AppColors.primary.withOpacity(0.1), borderRadius: BorderRadius.circular(12)),
                        child: const Icon(Icons.medication_outlined, color: AppColors.primary),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(str(it['itemName']), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                          Text('${str(it['categoryName'], 'No category')} • ${str(it['sectionName'], 'No section')}',
                              style: const TextStyle(color: AppColors.muted, fontSize: 12.5)),
                        ]),
                      ),
                      Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                        Text('$stock', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: color)),
                        Text(stock == 0 ? 'Out of stock' : (stock < 10 ? 'Low stock' : 'In stock'), style: TextStyle(fontSize: 11, color: color)),
                      ]),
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

class ItemFormScreen extends StatefulWidget {
  const ItemFormScreen({super.key, this.initial});
  final Map<String, dynamic>? initial;
  @override
  State<ItemFormScreen> createState() => _ItemFormScreenState();
}

class _ItemFormScreenState extends State<ItemFormScreen> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _name, _stock;
  List<Map<String, dynamic>> _categories = [];
  List<Map<String, dynamic>> _sections = [];
  int? _categoryId;
  int? _sectionId;
  bool _busy = false;

  bool get _editing => widget.initial != null;

  @override
  void initState() {
    super.initState();
    final i = widget.initial ?? {};
    _name = TextEditingController(text: i['itemName'] as String? ?? '');
    _stock = TextEditingController(text: i['currentStock'] == null ? '' : '${i['currentStock']}');
    _categoryId = i['categoryId'] == null ? null : toInt(i['categoryId']);
    _sectionId = i['sectionId'] == null ? null : toInt(i['sectionId']);
    _loadLookups();
  }

  Future<void> _loadLookups() async {
    try {
      final api = context.read<ApiClient>();
      final c = await api.getList('/api/categories');
      final s = await api.getList('/api/sections');
      if (!mounted) return;
      setState(() {
        _categories = c;
        _sections = s;
        if (!_categories.any((e) => toInt(e['id']) == _categoryId)) _categoryId = null;
        if (!_sections.any((e) => toInt(e['id']) == _sectionId)) _sectionId = null;
      });
    } catch (e) {
      if (mounted) showMsg(context, errText(e), error: true);
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _stock.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      final body = {
        'itemName': _name.text.trim(),
        'categoryId': _categoryId,
        'sectionId': _sectionId,
        'currentStock': int.parse(_stock.text.trim()),
      };
      final api = context.read<ApiClient>();
      if (_editing) {
        await api.put('/api/items/${widget.initial!['itemId']}', body);
      } else {
        await api.post('/api/items', body);
      }
      if (!mounted) return;
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) showMsg(context, errText(e), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  List<DropdownMenuItem<int?>> _opts(List<Map<String, dynamic>> src, String none) => [
        DropdownMenuItem<int?>(value: null, child: Text(none)),
        for (final e in src) DropdownMenuItem<int?>(value: toInt(e['id']), child: Text(str(e['name']))),
      ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(_editing ? 'Edit item' : 'New item')),
      body: Form(
        key: _form,
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
          TextFormField(
            controller: _name,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(labelText: 'Item name', prefixIcon: Icon(Icons.medication_outlined)),
            validator: (v) => (v ?? '').trim().isEmpty ? 'Item name is required' : null,
          ),
          const SizedBox(height: 14),
          DropdownButtonFormField<int?>(
            value: _categoryId,
            decoration: const InputDecoration(labelText: 'Category', prefixIcon: Icon(Icons.category_outlined)),
            items: _opts(_categories, 'No category'),
            onChanged: (v) => setState(() => _categoryId = v),
          ),
          const SizedBox(height: 14),
          DropdownButtonFormField<int?>(
            value: _sectionId,
            decoration: const InputDecoration(labelText: 'Section', prefixIcon: Icon(Icons.warehouse_outlined)),
            items: _opts(_sections, 'No section'),
            onChanged: (v) => setState(() => _sectionId = v),
          ),
          const SizedBox(height: 14),
          TextFormField(
            controller: _stock,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Current stock', prefixIcon: Icon(Icons.numbers)),
            validator: (v) {
              final n = int.tryParse((v ?? '').trim());
              if (n == null) return 'Enter a whole number';
              if (n < 0) return 'Stock cannot be negative';
              return null;
            },
          ),
          const SizedBox(height: 24),
          BusyButton(label: _editing ? 'Save changes' : 'Add item', busy: _busy, onPressed: _save),
        ]),
      ),
    );
  }
}
