import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  runApp(const OwnerSalesApp());
}

class OwnerSalesApp extends StatelessWidget {
  const OwnerSalesApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'MiXCOM Owner Sales',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF0F172A),
          brightness: Brightness.light,
        ),
        scaffoldBackgroundColor: const Color(0xFFF1F5F9),
        useMaterial3: true,
      ),
      home: const OwnerSalesDashboard(),
    );
  }
}

enum EntryType { sale, expense }

class SalesLedgerEntry {
  final String id;
  final String shopName;
  final EntryType type;
  final String title;
  final double amount;
  final String paymentMode; // Cash, UPI / QR, Card, Credit
  final String dateLabel;
  final bool isSynced;

  const SalesLedgerEntry({
    required this.id,
    required this.shopName,
    required this.type,
    required this.title,
    required this.amount,
    required this.paymentMode,
    required this.dateLabel,
    required this.isSynced,
  });

  SalesLedgerEntry copyWith({bool? isSynced}) {
    return SalesLedgerEntry(
      id: id,
      shopName: shopName,
      type: type,
      title: title,
      amount: amount,
      paymentMode: paymentMode,
      dateLabel: dateLabel,
      isSynced: isSynced ?? this.isSynced,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'shopName': shopName,
        'type': type.name,
        'title': title,
        'amount': amount,
        'paymentMode': paymentMode,
        'dateLabel': dateLabel,
        'isSynced': isSynced,
      };

  factory SalesLedgerEntry.fromJson(Map<String, dynamic> json) {
    final typeStr = json['type'] as String? ?? 'sale';
    return SalesLedgerEntry(
      id: json['id'] as String,
      shopName: json['shopName'] as String? ?? 'Main Counter',
      type: typeStr == 'expense' ? EntryType.expense : EntryType.sale,
      title: json['title'] as String,
      amount: (json['amount'] as num).toDouble(),
      paymentMode: json['paymentMode'] as String? ?? 'Cash',
      dateLabel: json['dateLabel'] as String? ?? '',
      isSynced: json['isSynced'] as bool? ?? false,
    );
  }
}

class OwnerSalesDashboard extends StatefulWidget {
  const OwnerSalesDashboard({super.key});

  @override
  State<OwnerSalesDashboard> createState() => _OwnerSalesDashboardState();
}

class _OwnerSalesDashboardState extends State<OwnerSalesDashboard> {
  static const String _storageEntriesKey = 'mixcom_owner_sales_entries_v1';
  static const String _storageShopsKey = 'mixcom_owner_shops_v1';
  static const String _storageOnlineKey = 'mixcom_owner_online_v1';

  List<String> _shops = ['Main Counter', 'Branch / Kiosk'];
  String _selectedShopFilter = 'All Shops';

  final List<SalesLedgerEntry> _entries = [];
  bool _isOnline = false;
  bool _isSyncing = false;
  bool _isLoading = true;
  int _filterTab = 0; // 0 = All, 1 = Sales Only, 2 = Expenses Only

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedOnline = prefs.getBool(_storageOnlineKey) ?? false;
      final rawShops = prefs.getStringList(_storageShopsKey);
      final rawEntries = prefs.getString(_storageEntriesKey);

      final loadedEntries = <SalesLedgerEntry>[];
      if (rawEntries != null && rawEntries.isNotEmpty) {
        final decoded = jsonDecode(rawEntries) as List;
        for (final item in decoded) {
          loadedEntries.add(
            SalesLedgerEntry.fromJson(Map<String, dynamic>.from(item as Map)),
          );
        }
      }

      if (!mounted) return;
      setState(() {
        _isOnline = savedOnline;
        if (rawShops != null && rawShops.isNotEmpty) {
          _shops = List.of(rawShops);
        }
        _entries
          ..clear()
          ..addAll(loadedEntries);
        _isLoading = false;
      });

      if (_isOnline) {
        await _syncPending();
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _isLoading = false);
    }
  }

  Future<void> _persistData() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_storageShopsKey, _shops);
      await prefs.setString(
        _storageEntriesKey,
        jsonEncode(_entries.map((e) => e.toJson()).toList()),
      );
      await prefs.setBool(_storageOnlineKey, _isOnline);
    } catch (_) {}
  }

  List<SalesLedgerEntry> get _shopFilteredEntries {
    return _entries.where((e) {
      if (_selectedShopFilter != 'All Shops' && e.shopName != _selectedShopFilter) {
        return false;
      }
      if (_filterTab == 1 && e.type != EntryType.sale) return false;
      if (_filterTab == 2 && e.type != EntryType.expense) return false;
      return true;
    }).toList();
  }

  double _sumBy(bool Function(SalesLedgerEntry) predicate) {
    return _entries.where((e) {
      if (_selectedShopFilter != 'All Shops' && e.shopName != _selectedShopFilter) {
        return false;
      }
      return predicate(e);
    }).fold(0.0, (sum, e) => sum + e.amount);
  }

  String _nowLabel() {
    final now = DateTime.now();
    final d = now.day.toString().padLeft(2, '0');
    final m = now.month.toString().padLeft(2, '0');
    final h24 = now.hour;
    final period = h24 >= 12 ? 'PM' : 'AM';
    final h12 = (h24 % 12 == 0 ? 12 : h24 % 12).toString().padLeft(2, '0');
    final min = now.minute.toString().padLeft(2, '0');
    return '$d/$m/${now.year} $h12:$min $period';
  }

  Future<void> _openAddShopDialog() async {
    final ctrl = TextEditingController();
    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add Shop / Counter'),
        content: TextField(
          controller: ctrl,
          decoration: const InputDecoration(
            labelText: 'Shop or Counter Name',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () async {
              final name = ctrl.text.trim();
              if (name.isEmpty) return;
              if (!_shops.contains(name)) {
                setState(() {
                  _shops.add(name);
                  _selectedShopFilter = name;
                });
                await _persistData();
              }
              if (ctx.mounted) Navigator.of(ctx).pop();
            },
            child: const Text('Add'),
          ),
        ],
      ),
    );
  }

  Future<void> _openEntryDialog(EntryType initialType) async {
    EntryType selectedType = initialType;
    String selectedShop =
        _selectedShopFilter != 'All Shops' ? _selectedShopFilter : _shops.first;
    String selectedPayment = 'Cash';
    final titleCtrl = TextEditingController();
    final amountCtrl = TextEditingController();

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (dialogCtx, setDialogState) => AlertDialog(
          title: Text(
            selectedType == EntryType.sale ? 'Record New Sale' : 'Record Shop Expense',
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SegmentedButton<EntryType>(
                  segments: const [
                    ButtonSegment(value: EntryType.sale, label: Text('Sale (+)')),
                    ButtonSegment(value: EntryType.expense, label: Text('Expense (-)')),
                  ],
                  selected: {selectedType},
                  onSelectionChanged: (s) {
                    setDialogState(() => selectedType = s.first);
                  },
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  value: selectedShop,
                  decoration: const InputDecoration(
                    labelText: 'Shop / Counter',
                    border: OutlineInputBorder(),
                  ),
                  items: _shops
                      .map((s) => DropdownMenuItem(value: s, child: Text(s)))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setDialogState(() => selectedShop = v);
                  },
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: titleCtrl,
                  decoration: InputDecoration(
                    labelText: selectedType == EntryType.sale
                        ? 'Sale Note / Batch (e.g. Morning Counter)'
                        : 'Expense Note (e.g. Electricity / Supplies)',
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: amountCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'Amount (₹)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  value: selectedPayment,
                  decoration: const InputDecoration(
                    labelText: 'Payment Mode',
                    border: OutlineInputBorder(),
                  ),
                  items: const [
                    DropdownMenuItem(value: 'Cash', child: Text('Cash')),
                    DropdownMenuItem(value: 'UPI / QR', child: Text('UPI / QR')),
                    DropdownMenuItem(value: 'Card', child: Text('Card')),
                    DropdownMenuItem(value: 'Credit', child: Text('Credit')),
                  ],
                  onChanged: (v) {
                    if (v != null) setDialogState(() => selectedPayment = v);
                  },
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () async {
                final title = titleCtrl.text.trim();
                final amount = double.tryParse(amountCtrl.text.trim()) ?? 0.0;
                if (title.isEmpty || amount <= 0) return;

                final entry = SalesLedgerEntry(
                  id: 'E${DateTime.now().millisecondsSinceEpoch}',
                  shopName: selectedShop,
                  type: selectedType,
                  title: title,
                  amount: amount,
                  paymentMode: selectedPayment,
                  dateLabel: _nowLabel(),
                  isSynced: false,
                );

                setState(() => _entries.insert(0, entry));
                await _persistData();

                if (_isOnline) {
                  await _syncPending();
                }
                if (ctx.mounted) Navigator.of(ctx).pop();
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _deleteEntry(String id) async {
    setState(() => _entries.removeWhere((e) => e.id == id));
    await _persistData();
  }

  Future<void> _syncPending() async {
    if (!_isOnline || _isSyncing) return;
    if (!_entries.any((e) => !e.isSynced)) return;

    setState(() => _isSyncing = true);
    await Future.delayed(const Duration(milliseconds: 1000));

    if (!mounted) return;
    setState(() {
      for (int i = 0; i < _entries.length; i++) {
        if (!_entries[i].isSynced) {
          _entries[i] = _entries[i].copyWith(isSynced: true);
        }
      }
      _isSyncing = false;
    });
    await _persistData();
  }

  @override
  Widget build(BuildContext context) {
    final totalSales = _sumBy((e) => e.type == EntryType.sale);
    final totalExpenses = _sumBy((e) => e.type == EntryType.expense);
    final netProfit = totalSales - totalExpenses;
    final cashSales = _sumBy((e) => e.type == EntryType.sale && e.paymentMode == 'Cash');
    final upiSales = _sumBy((e) => e.type == EntryType.sale && e.paymentMode == 'UPI / QR');
    final pendingCount = _entries.where((e) => !e.isSynced).length;
    final visibleEntries = _shopFilteredEntries;

    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xFF0F172A),
        foregroundColor: Colors.white,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'MiXCOM Owner Sales Console',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17),
            ),
            Text(
              _isSyncing
                  ? 'Syncing to Cloud...'
                  : _isOnline
                      ? 'Online • Sync Active'
                      : 'Offline • Saved Locally ($pendingCount pending)',
              style: TextStyle(
                fontSize: 11.5,
                color: _isOnline ? Colors.greenAccent : Colors.amberAccent,
              ),
            ),
          ],
        ),
        actions: [
          Row(
            children: [
              Text(
                _isOnline ? 'ON' : 'OFF',
                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
              ),
              Switch(
                value: _isOnline,
                onChanged: (val) async {
                  setState(() => _isOnline = val);
                  await _persistData();
                  if (val) await _syncPending();
                },
              ),
            ],
          ),
        ],
      ),
      floatingActionButton: Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          FloatingActionButton.extended(
            heroTag: 'expense_fab',
            onPressed: () => _openEntryDialog(EntryType.expense),
            backgroundColor: Colors.red.shade700,
            foregroundColor: Colors.white,
            icon: const Icon(Icons.remove_circle_outline),
            label: const Text('Expense'),
          ),
          const SizedBox(width: 10),
          FloatingActionButton.extended(
            heroTag: 'sale_fab',
            onPressed: () => _openEntryDialog(EntryType.sale),
            backgroundColor: const Color(0xFF0F172A),
            foregroundColor: Colors.white,
            icon: const Icon(Icons.add_circle_outline),
            label: const Text('Add Sale'),
          ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Shop Filter Bar
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          value: _selectedShopFilter,
                          decoration: InputDecoration(
                            labelText: 'Active View',
                            filled: true,
                            fillColor: Colors.white,
                            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                          items: ['All Shops', ..._shops]
                              .map((s) => DropdownMenuItem(value: s, child: Text(s)))
                              .toList(),
                          onChanged: (v) {
                            if (v != null) setState(() => _selectedShopFilter = v);
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      ElevatedButton.icon(
                        onPressed: _openAddShopDialog,
                        icon: const Icon(Icons.storefront, size: 18),
                        label: const Text('Shop'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),

                  // Summary Cards Row
                  Row(
                    children: [
                      Expanded(
                        child: _MetricCard(
                          label: 'Total Sales',
                          value: '₹${totalSales.toStringAsFixed(0)}',
                          color: Colors.green.shade800,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _MetricCard(
                          label: 'Expenses',
                          value: '₹${totalExpenses.toStringAsFixed(0)}',
                          color: Colors.red.shade800,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _MetricCard(
                          label: 'Net Balance',
                          value: '₹${netProfit.toStringAsFixed(0)}',
                          color: const Color(0xFF0F172A),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),

                  // Payment Split Strip
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('Cash Sales: ₹${cashSales.toStringAsFixed(0)}', style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12.5)),
                        Text('UPI / QR Sales: ₹${upiSales.toStringAsFixed(0)}', style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12.5)),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),

                  // Ledger Filter Chips
                  Row(
                    children: [
                      ChoiceChip(
                        label: const Text('All'),
                        selected: _filterTab == 0,
                        onSelected: (_) => setState(() => _filterTab = 0),
                      ),
                      const SizedBox(width: 8),
                      ChoiceChip(
                        label: const Text('Sales'),
                        selected: _filterTab == 1,
                        onSelected: (_) => setState(() => _filterTab = 1),
                      ),
                      const SizedBox(width: 8),
                      ChoiceChip(
                        label: const Text('Expenses'),
                        selected: _filterTab == 2,
                        onSelected: (_) => setState(() => _filterTab = 2),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),

                  // Ledger List
                  Expanded(
                    child: visibleEntries.isEmpty
                        ? const Center(
                            child: Text(
                              'No sales or expense records yet. Tap "Add Sale" to start.',
                              style: TextStyle(color: Colors.grey),
                            ),
                          )
                        : ListView.separated(
                            padding: const EdgeInsets.only(bottom: 76),
                            itemCount: visibleEntries.length,
                            separatorBuilder: (_, __) => const SizedBox(height: 8),
                            itemBuilder: (context, index) {
                              final item = visibleEntries[index];
                              final isSale = item.type == EntryType.sale;
                              return Card(
                                color: Colors.white,
                                child: ListTile(
                                  leading: CircleAvatar(
                                    backgroundColor:
                                        isSale ? Colors.green.shade50 : Colors.red.shade50,
                                    child: Icon(
                                      isSale ? Icons.trending_up : Icons.trending_down,
                                      color: isSale ? Colors.green.shade800 : Colors.red.shade800,
                                    ),
                                  ),
                                  title: Text(
                                    item.title,
                                    style: const TextStyle(fontWeight: FontWeight.bold),
                                  ),
                                  subtitle: Text(
                                    '${item.shopName} • ${item.paymentMode} • ${item.dateLabel}\n${item.isSynced ? 'Synced' : 'Pending Sync'}',
                                    style: const TextStyle(fontSize: 12),
                                  ),
                                  isThreeLine: true,
                                  trailing: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        '${isSale ? '+' : '-'}₹${item.amount.toStringAsFixed(0)}',
                                        style: TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 15,
                                          color: isSale
                                              ? Colors.green.shade800
                                              : Colors.red.shade800,
                                        ),
                                      ),
                                      IconButton(
                                        icon: const Icon(Icons.delete_outline, size: 20),
                                        onPressed: () => _deleteEntry(item.id),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                  ),
                ],
              ),
            ),
    );
  }
}

class _MetricCard extends StatelessWidget {
  final String label;
  final String value;
  final Color color;

  const _MetricCard({
    required this.label,
    required this.value,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      color: Colors.white,
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: const TextStyle(fontSize: 11.5, color: Colors.black54)),
            const SizedBox(height: 4),
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
