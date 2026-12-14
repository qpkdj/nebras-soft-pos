import 'dart:async';
import 'package:flutter/material.dart';

import '../../core/accounting/services/accounting_engine.dart';
import '../../core/constants/app_constants.dart';
import '../../core/database/database_helper.dart';
import '../../core/hardware/barcode_scanner_screen.dart';
import '../../core/hardware/thermal_print_service.dart';
import '../../supabase_sync.dart';

class _PurchaseLine {
  final int productId;
  final String name;
  double costPrice;
  double quantity;

  _PurchaseLine({
    required this.productId,
    required this.name,
    required this.costPrice,
    this.quantity = 1.0,
  });

  double get total => costPrice * quantity;
}

class PurchasesScreen extends StatefulWidget {
  const PurchasesScreen({super.key});

  @override
  State<PurchasesScreen> createState() => _PurchasesScreenState();
}

class _PurchasesScreenState extends State<PurchasesScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  final TextEditingController _paidCtrl = TextEditingController();
  final TextEditingController _notesCtrl = TextEditingController();

  List> _products = [];
  List> _suppliers = [];
  final List<_PurchaseLine> _lines = [];

  int? _selectedSupplierId;
  String _selectedSupplierName = 'مورد نقدي';
  String _paymentChannel = 'cash';
  bool _loading = true;
  bool _saving = false;
  String _currency = 'ريال';

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    setState(() => _loading = true);
    final settings = await DatabaseHelper.instance.getSettingsMap();
    final prods = await DatabaseHelper.instance.queryAllProducts();
    final supps =
        await DatabaseHelper.instance.queryContacts(type: 'supplier');
    if (!mounted) return;
    setState(() {
      _currency = (settings['currency_symbol'] ?? 'ريال').trim();
      _products = prods;
      _suppliers = supps;
      _loading = false;
    });
  }

  double get _totalAmount =>
      _lines.fold<double>(0.0, (sum, item) => sum + item.total);

  void _addProduct(Map<String, dynamic> p) {
    final id = p['id'] as int;
    final cost = (p['purchase_price'] as num?)?.toDouble() ?? 0.0;
    final idx = _lines.indexWhere((e) => e.productId == id);
    setState(() {
      if (idx >= 0) {
        _lines[idx].quantity += 1;
      } else {
        _lines.add(
          _PurchaseLine(
            productId: id,
            name: (p['name'] ?? '').toString(),
            costPrice: cost,
            quantity: 1.0,
          ),
        );
      }
      _paidCtrl.text = _totalAmount.toStringAsFixed(0);
    });
  }

  Future<void> _scanAndAdd() async {
    final code = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) =>
            const BarcodeScannerScreen(title: 'توريد صنف بالباركود'),
      ),
    );
    if (code == null || code.trim().isEmpty || !mounted) return;
    final p = await DatabaseHelper.instance.findProductByBarcode(code.trim());
    if (!mounted) return;
    if (p == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('الصنف غير مسجل بالباركود: $code')),
      );
      return;
    }
    _addProduct(p);
  }

  Future<void> _editLine(_PurchaseLine line) async {
    final qtyCtrl = TextEditingController(text: line.quantity.toString());
    final costCtrl = TextEditingController(text: line.costPrice.toString());

    await showDialog<void>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text(line.name),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: qtyCtrl,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'الكمية المشتراة',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: costCtrl,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  labelText: 'سعر التكلفة للوحدة ($_currency)',
                  border: const OutlineInputBorder(),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () {
                setState(() {
                  _lines.remove(line);
                  _paidCtrl.text = _totalAmount.toStringAsFixed(0);
                });
                Navigator.of(ctx).pop();
              },
              child: const Text('حذف',
                  style: TextStyle(color: AppConstants.dangerRed)),
            ),
            FilledButton(
              onPressed: () {
                final q = double.tryParse(qtyCtrl.text.trim()) ?? 0.0;
                final c = double.tryParse(costCtrl.text.trim()) ?? 0.0;
                setState(() {
                  if (q <= 0) {
                    _lines.remove(line);
                  } else {
                    line.quantity = q;
                    line.costPrice = c < 0 ? 0 : c;
                  }
                  _paidCtrl.text = _totalAmount.toStringAsFixed(0);
                });
                Navigator.of(ctx).pop();
              },
              child: const Text('حفظ'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _submitPurchase() async {
    if (_lines.isEmpty || _saving) return;

    final total = _totalAmount;
    final paidInput = double.tryParse(_paidCtrl.text.trim());
    final paid = (paidInput ?? total).clamp(0.0, total);
    final remaining = (total - paid).clamp(0.0, total);

    if (remaining > 0.01 && _selectedSupplierId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('يرجى تحديد المورد عند الشراء الآجل'),
          backgroundColor: AppConstants.warningAmber,
        ),
      );
      return;
    }

    setState(() => _saving = true);
    try {
      final now = DateTime.now();
      final invNumber =
          'PUR-${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}-'
          '${now.hour.toString().padLeft(2, '0')}${now.minute.toString().padLeft(2, '0')}${now.second.toString().padLeft(2, '0')}';

      final paymentMethod = remaining <= 0.01
          ? (_paymentChannel == 'wallet' ? 'wallet' : 'cash')
          : (paid > 0 ? 'partial' : 'credit');

      final items = _lines
          .map((l) => <String, dynamic>{
                'product_id': l.productId,
                'product_name': l.name,
                'quantity': l.quantity,
                'unit_price': l.costPrice,
                'cost_price': l.costPrice,
                'total': l.total,
              })
          .toList();

      final invoiceId = await DatabaseHelper.instance.createInvoiceWithItems(
        invoiceData: {
          'invoice_number': invNumber,
          'type': 'purchase',
          'contact_id': _selectedSupplierId,
          'contact_name': _selectedSupplierName,
          'subtotal': total,
          'discount': 0.0,
          'tax': 0.0,
          'total': total,
          'paid': paid,
          'remaining': remaining,
          'payment_method': paymentMethod,
          'payment_channel': _paymentChannel,
          'notes': _notesCtrl.text.trim(),
          'created_at': now.toIso8601String(),
        },
        items: items,
      );

      await AccountingEngine.instance.postPurchaseInvoiceEntry(
        invoiceId: invoiceId,
        invoiceNumber: invNumber,
        totalAmount: total,
        paidAmount: paid,
        remainingAmount: remaining,
        paymentChannel: _paymentChannel,
        supplierName: _selectedSupplierName,
      );

      unawaited(SupabaseSyncService.pushInventorySnapshot());
      unawaited(SupabaseSyncService.pushInvoicesSnapshot());
      unawaited(SupabaseSyncService.pushCashTransactionsSnapshot());
      if (_selectedSupplierId != null && remaining > 0) {
        unawaited(SupabaseSyncService.pushContactsSnapshot());
      }

      if (!mounted) return;
      setState(() {
        _lines.clear();
        _paidCtrl.clear();
        _notesCtrl.clear();
        _saving = false;
      });
      await _loadData();

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('تم تسجيل فاتورة المشتريات ($invNumber) وتحديث المخزون'),
          backgroundColor: AppConstants.successGreen,
          action: SnackBarAction(
            label: 'طباعة',
            textColor: Colors.white,
            onPressed: () => ThermalPrintService.printInvoiceById(invoiceId),
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('خطأ أثناء حفظ المشتريات: $e')),
      );
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _paidCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final q = _searchCtrl.text.trim().toLowerCase();
    final filtered = _products.where((p) {
      if (q.isEmpty) return true;
      return (p['name'] ?? '').toString().toLowerCase().contains(q) ||
          (p['barcode'] ?? '').toString().toLowerCase().contains(q);
    }).toList();

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: AppConstants.surfaceBg,
        appBar: AppBar(
          title: const Text('فواتير المشتريات والتوريد'),
          backgroundColor: const Color(0xFF0369A1),
          foregroundColor: Colors.white,
          actions: [
            IconButton(
              tooltip: 'مسح باركود',
              icon: const Icon(Icons.qr_code_scanner),
              onPressed: _scanAndAdd,
            ),
          ],
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  children: [
                    // اختيار المورد والبحث
                    Row(
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<int?>(
                            value: _selectedSupplierId,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'المورد',
                              isDense: true,
                              filled: true,
                              fillColor: Colors.white,
                              border: OutlineInputBorder(),
                            ),
                            items: [
                              const DropdownMenuItem<int?>(
                                value: null,
                                child: Text('مورد نقدي'),
                              ),
                              ..._suppliers.map(
                                (s) => DropdownMenuItem<int?>(
                                  value: s['id'] as int,
                                  child: Text((s['name'] ?? '').toString()),
                                ),
                              ),
                            ],
                            onChanged: (val) {
                              setState(() {
                                _selectedSupplierId = val;
                                if (val == null) {
                                  _selectedSupplierName = 'مورد نقدي';
                                } else {
                                  final s = _suppliers
                                      .firstWhere((e) => e['id'] == val);
                                  _selectedSupplierName =
                                      (s['name'] ?? 'مورد').toString();
                                }
                              });
                            },
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: _searchCtrl,
                            onChanged: (_) => setState(() {}),
                            decoration: const InputDecoration(
                              hintText: 'اختر صنفاً لإضافته...',
                              prefixIcon: Icon(Icons.search),
                              isDense: true,
                              filled: true,
                              fillColor: Colors.white,
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    // شريط الاختيار السريع للأصناف
                    SizedBox(
                      height: 44,
                      child: ListView.builder(
                        scrollDirection: Axis.horizontal,
                        itemCount: filtered.take(20).length,
                        itemBuilder: (_, idx) {
                          final p = filtered[idx];
                          return Padding(
                            padding: const EdgeInsets.only(left: 6),
                            child: ActionChip(
                              avatar: const Icon(Icons.add_box_outlined,
                                  size: 17, color: Color(0xFF0369A1)),
                              label: Text((p['name'] ?? '').toString()),
                              onPressed: () => _addProduct(p),
                            ),
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 8),
                    // جدول الأصناف الموردة
                    Expanded(
                      child: Container(
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: _lines.isEmpty
                            ? const Center(
                                child: Text(
                                  'اختر الأصناف أعلاه لإضافتها إلى فاتورة المشتريات',
                                  style: TextStyle(color: Colors.black54),
                                ),
                              )
                            : ListView.separated(
                                padding: const EdgeInsets.all(10),
                                itemCount: _lines.length,
                                separatorBuilder: (_, __) => const Divider(),
                                itemBuilder: (_, idx) {
                                  final line = _lines[idx];
                                  return ListTile(
                                    onTap: () => _editLine(line),
                                    title: Text(
                                      line.name,
                                      style: const TextStyle(
                                          fontWeight: FontWeight.bold),
                                    ),
                                    subtitle: Text(
                                      'الكمية: ${line.quantity} × التكلفة: ${line.costPrice.toStringAsFixed(1)} $_currency',
                                    ),
                                    trailing: Text(
                                      '${line.total.toStringAsFixed(1)} $_currency',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        color: Color(0xFF0369A1),
                                      ),
                                    ),
                                  );
                                },
                              ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    // الدفع والحفظ
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Column(
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: _paidCtrl,
                                  keyboardType:
                                      const TextInputType.numberWithOptions(
                                          decimal: true),
                                  decoration: const InputDecoration(
                                    labelText: 'المبلغ المدفوع للمورد',
                                    isDense: true,
                                    border: OutlineInputBorder(),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: DropdownButtonFormField<String>(
                                  value: _paymentChannel,
                                  decoration: const InputDecoration(
                                    labelText: 'طريقة السداد',
                                    isDense: true,
                                    border: OutlineInputBorder(),
                                  ),
                                  items: const [
                                    DropdownMenuItem(
                                        value: 'cash', child: Text('الصندوق')),
                                    DropdownMenuItem(
                                        value: 'wallet',
                                        child: Text('محفظة إلكترونية')),
                                  ],
                                  onChanged: (v) {
                                    if (v != null) {
                                      setState(() => _paymentChannel = v);
                                    }
                                  },
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                'إجمالي الفاتورة: ${_totalAmount.toStringAsFixed(2)} $_currency',
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 16,
                                  color: Color(0xFF0369A1),
                                ),
                              ),
                              FilledButton.icon(
                                style: FilledButton.styleFrom(
                                  backgroundColor: const Color(0xFF0369A1),
                                ),
                                onPressed: (_lines.isEmpty || _saving)
                                    ? null
                                    : _submitPurchase,
                                icon: const Icon(Icons.save_outlined),
                                label: const Text('حفظ التوريد'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
      ),
    );
  }
}
