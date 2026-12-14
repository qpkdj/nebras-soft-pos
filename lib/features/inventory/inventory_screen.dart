import 'dart:async';
import 'package:flutter/material.dart';

import '../../core/constants/app_constants.dart';
import '../../core/database/database_helper.dart';
import '../../core/hardware/barcode_scanner_screen.dart';
import '../../supabase_sync.dart';
import 'barcode_label_printer_screen.dart';

class InventoryScreen extends StatefulWidget {
  final bool openAddDialogOnStart;

  const InventoryScreen({
    super.key,
    this.openAddDialogOnStart = false,
  });

  @override
  State<InventoryScreen> createState() => _InventoryScreenState();
}

class _InventoryScreenState extends State<InventoryScreen> {
  final TextEditingController _searchCtrl = TextEditingController();

  List> _products = [];
  List> _categories = [];
  int? _selectedCategoryId;
  bool _onlyLowStock = false;
  bool _loading = true;
  String _currency = 'ريال';

  @override
  void initState() {
    super.initState();
    _loadInventory().then((_) {
      if (widget.openAddDialogOnStart && mounted) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _showProductEditorDialog();
        });
      }
    });
  }

  Future<void> _loadInventory() async {
    setState(() => _loading = true);
    final settings = await DatabaseHelper.instance.getSettingsMap();
    final products = await DatabaseHelper.instance.queryAllProducts();
    final categories = await DatabaseHelper.instance.queryAllCategories();

    if (!mounted) return;
    setState(() {
      _currency = (settings['currency_symbol'] ?? 'ريال').trim();
      _products = products;
      _categories = categories;
      _loading = false;
    });
  }

  Future<void> _scanToSearch() async {
    final code = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) =>
            const BarcodeScannerScreen(title: 'بحث عن صنف بالباركود'),
      ),
    );
    if (code == null || code.trim().isEmpty || !mounted) return;
    setState(() {
      _searchCtrl.text = code.trim();
    });
  }

  Future<void> _showAddCategoryDialog() async {
    final ctrl = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('إضافة تصنيف جديد'),
          content: TextField(
            controller: ctrl,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: 'اسم التصنيف (مثال: شواحن، سماعات...)',
              border: OutlineInputBorder(),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () async {
                final name = ctrl.text.trim();
                if (name.isEmpty) return;
                await DatabaseHelper.instance.insertCategory(name);
                if (ctx.mounted) Navigator.of(ctx).pop();
                await _loadInventory();
              },
              child: const Text('حفظ التصنيف'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showProductEditorDialog({Map<String, dynamic>? existing}) async {
    final isEdit = existing != null;
    final nameCtrl =
        TextEditingController(text: (existing?['name'] ?? '').toString());
    final barcodeCtrl =
        TextEditingController(text: (existing?['barcode'] ?? '').toString());
    final purchaseCtrl = TextEditingController(
      text: isEdit
          ? ((existing['purchase_price'] as num?)?.toDouble() ?? 0.0).toString()
          : '0',
    );
    final saleCtrl = TextEditingController(
      text: isEdit
          ? ((existing['sale_price'] as num?)?.toDouble() ?? 0.0).toString()
          : '',
    );
    final wholesaleCtrl = TextEditingController(
      text: isEdit
          ? ((existing['wholesale_price'] as num?)?.toDouble() ?? 0.0)
              .toString()
          : '0',
    );
    final specialCtrl = TextEditingController(
      text: isEdit
          ? ((existing['special_price'] as num?)?.toDouble() ?? 0.0).toString()
          : '0',
    );
    final stockCtrl = TextEditingController(
      text: isEdit
          ? ((existing['stock_quantity'] as num?)?.toDouble() ?? 0.0).toString()
          : '0',
    );
    final minStockCtrl = TextEditingController(
      text: isEdit
          ? ((existing['min_stock'] as num?)?.toDouble() ?? 2.0).toString()
          : '2',
    );

    int? selectedCatId = existing?['category_id'] as int? ??
        (_categories.isNotEmpty ? _categories.first['id'] as int? : null);

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: Row(
              children: [
                Icon(
                  isEdit ? Icons.edit_note_rounded : Icons.add_box_rounded,
                  color: AppConstants.accentTeal,
                ),
                const SizedBox(width: 8),
                Text(isEdit ? 'تعديل بيانات الصنف' : 'إضافة صنف جديد للمخزون'),
              ],
            ),
            content: SizedBox(
              width: 460,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: nameCtrl,
                      decoration: const InputDecoration(
                        labelText: 'اسم الصنف *',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<int?>(
                      value: selectedCatId,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'التصنيف',
                        border: OutlineInputBorder(),
                      ),
                      items: _categories
                          .map(
                            (c) => DropdownMenuItem<int?>(
                              value: c['id'] as int,
                              child: Text((c['name'] ?? '').toString()),
                            ),
                          )
                          .toList(),
                      onChanged: (v) => setDialogState(() => selectedCatId = v),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: barcodeCtrl,
                            decoration: const InputDecoration(
                              labelText: 'الباركود',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        IconButton.filledTonal(
                          tooltip: 'توليد باركود تلقائي',
                          icon: const Icon(Icons.auto_fix_high_rounded),
                          onPressed: () {
                            barcodeCtrl.text =
                                '${DateTime.now().millisecondsSinceEpoch}';
                          },
                        ),
                        IconButton.filledTonal(
                          tooltip: 'مسح بالكاميرا',
                          icon: const Icon(Icons.qr_code_scanner),
                          onPressed: () async {
                            final scanned =
                                await Navigator.of(ctx).push<String>(
                              MaterialPageRoute(
                                builder: (_) => const BarcodeScannerScreen(
                                  title: 'التقاط باركود الصنف',
                                ),
                              ),
                            );
                            if (scanned != null && scanned.trim().isNotEmpty) {
                              barcodeCtrl.text = scanned.trim();
                            }
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: purchaseCtrl,
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true),
                            decoration: InputDecoration(
                              labelText: 'سعر التكلفة ($_currency)',
                              border: const OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: saleCtrl,
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true),
                            decoration: InputDecoration(
                              labelText: 'سعر البيع ($_currency) *',
                              border: const OutlineInputBorder(),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: wholesaleCtrl,
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true),
                            decoration: InputDecoration(
                              labelText: 'سعر الجملة ($_currency)',
                              border: const OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: specialCtrl,
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true),
                            decoration: InputDecoration(
                              labelText: 'سعر خاص ($_currency)',
                              border: const OutlineInputBorder(),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: stockCtrl,
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true),
                            decoration: const InputDecoration(
                              labelText: 'الكمية الحالية',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: minStockCtrl,
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true),
                            decoration: const InputDecoration(
                              labelText: 'حد التنبيه (النواقص)',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('إلغاء'),
              ),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: AppConstants.accentTeal,
                ),
                onPressed: () async {
                  final name = nameCtrl.text.trim();
                  final salePrice =
                      double.tryParse(saleCtrl.text.trim()) ?? -1.0;
                  if (name.isEmpty || salePrice < 0) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('يرجى إدخال اسم الصنف وسعر البيع الصحيح'),
                      ),
                    );
                    return;
                  }

                  final barcode = barcodeCtrl.text.trim().isEmpty
                      ? '${DateTime.now().millisecondsSinceEpoch}'
                      : barcodeCtrl.text.trim();

                  final data = <String, dynamic>{
                    'name': name,
                    'category_id': selectedCatId,
                    'barcode': barcode,
                    'purchase_price':
                        double.tryParse(purchaseCtrl.text.trim()) ?? 0.0,
                    'sale_price': salePrice,
                    'wholesale_price':
                        double.tryParse(wholesaleCtrl.text.trim()) ?? 0.0,
                    'special_price':
                        double.tryParse(specialCtrl.text.trim()) ?? 0.0,
                    'stock_quantity':
                        double.tryParse(stockCtrl.text.trim()) ?? 0.0,
                    'min_stock':
                        double.tryParse(minStockCtrl.text.trim()) ?? 2.0,
                    'is_active': 1,
                  };

                  if (isEdit) {
                    await DatabaseHelper.instance
                        .updateProduct(existing['id'] as int, data);
                  } else {
                    await DatabaseHelper.instance.insertProduct(data);
                  }

                  unawaited(SupabaseSyncService.pushInventorySnapshot());
                  if (ctx.mounted) Navigator.of(ctx).pop();
                  await _loadInventory();

                  if (!mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        isEdit
                            ? 'تم تحديث الصنف "$name" بنجاح'
                            : 'تمت إضافة الصنف "$name" للمخزون',
                      ),
                      backgroundColor: AppConstants.successGreen,
                    ),
                  );
                },
                icon: const Icon(Icons.save_outlined),
                label: const Text('حفظ الصنف'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _confirmDeleteProduct(Map<String, dynamic> product) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('حذف الصنف'),
          content: Text('هل تريد أرشفة وحذف الصنف "${product['name']}"؟'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: AppConstants.dangerRed,
              ),
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('حذف'),
            ),
          ],
        ),
      ),
    );

    if (confirmed == true) {
      await DatabaseHelper.instance.deleteProduct(product['id'] as int);
      unawaited(SupabaseSyncService.pushInventorySnapshot());
      await _loadInventory();
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final q = _searchCtrl.text.trim().toLowerCase();
    final filtered = _products.where((p) {
      if (_selectedCategoryId != null &&
          p['category_id'] != _selectedCategoryId) {
        return false;
      }
      final stock = (p['stock_quantity'] as num?)?.toDouble() ?? 0.0;
      final minStock = (p['min_stock'] as num?)?.toDouble() ?? 2.0;
      if (_onlyLowStock && stock > minStock) {
        return false;
      }
      if (q.isEmpty) return true;
      final name = (p['name'] ?? '').toString().toLowerCase();
      final barcode = (p['barcode'] ?? '').toString().toLowerCase();
      return name.contains(q) || barcode.contains(q);
    }).toList();

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: AppConstants.surfaceBg,
        appBar: AppBar(
          title: const Text('إدارة المخزون والأصناف'),
          backgroundColor: AppConstants.accentTeal,
          foregroundColor: Colors.white,
          actions: [
            IconButton(
              tooltip: 'إضافة تصنيف',
              icon: const Icon(Icons.create_new_folder_outlined),
              onPressed: _showAddCategoryDialog,
            ),
            IconButton(
              tooltip: 'مسح باركود',
              icon: const Icon(Icons.qr_code_scanner_rounded),
              onPressed: _scanToSearch,
            ),
          ],
        ),
        floatingActionButton: FloatingActionButton.extended(
          backgroundColor: AppConstants.accentTeal,
          foregroundColor: Colors.white,
          onPressed: () => _showProductEditorDialog(),
          icon: const Icon(Icons.add),
          label: const Text('إضافة صنف'),
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
                    child: TextField(
                      controller: _searchCtrl,
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(
                        hintText: 'ابحث باسم الصنف أو الباركود...',
                        prefixIcon: const Icon(Icons.search),
                        suffixIcon: _searchCtrl.text.isNotEmpty
                            ? IconButton(
                                icon: const Icon(Icons.clear),
                                onPressed: () {
                                  _searchCtrl.clear();
                                  setState(() {});
                                },
                              )
                            : null,
                        filled: true,
                        fillColor: Colors.white,
                        isDense: true,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                  ),
                  SizedBox(
                    height: 44,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(left: 6),
                          child: FilterChip(
                            label: const Text('النواقص فقط'),
                            selected: _onlyLowStock,
                            selectedColor:
                                AppConstants.warningAmber.withValues(alpha: 0.2),
                            onSelected: (v) =>
                                setState(() => _onlyLowStock = v),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.only(left: 6),
                          child: ChoiceChip(
                            label: const Text('جميع التصنيفات'),
                            selected: _selectedCategoryId == null,
                            onSelected: (_) =>
                                setState(() => _selectedCategoryId = null),
                          ),
                        ),
                        ..._categories.map((c) {
                          final id = c['id'] as int;
                          return Padding(
                            padding: const EdgeInsets.only(left: 6),
                            child: ChoiceChip(
                              label: Text((c['name'] ?? '').toString()),
                              selected: _selectedCategoryId == id,
                              onSelected: (_) =>
                                  setState(() => _selectedCategoryId = id),
                            ),
                          );
                        }),
                      ],
                    ),
                  ),
                  Expanded(
                    child: filtered.isEmpty
                        ? const Center(
                            child: Text('لا توجد أصناف مطابقة للعرض'),
                          )
                        : ListView.builder(
                            padding: const EdgeInsets.fromLTRB(12, 6, 12, 85),
                            itemCount: filtered.length,
                            itemBuilder: (_, idx) {
                              final p = filtered[idx];
                              final sale =
                                  (p['sale_price'] as num?)?.toDouble() ?? 0.0;
                              final cost =
                                  (p['purchase_price'] as num?)?.toDouble() ??
                                      0.0;
                              final stock =
                                  (p['stock_quantity'] as num?)?.toDouble() ??
                                      0.0;
                              final minStock =
                                  (p['min_stock'] as num?)?.toDouble() ?? 2.0;
                              final isLow = stock <= minStock;

                              return Card(
                                margin: const EdgeInsets.only(bottom: 8),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: ListTile(
                                  onTap: () =>
                                      _showProductEditorDialog(existing: p),
                                  leading: CircleAvatar(
                                    backgroundColor: isLow
                                        ? AppConstants.dangerRed
                                            .withValues(alpha: 0.12)
                                        : AppConstants.accentTeal
                                            .withValues(alpha: 0.12),
                                    child: Text(
                                      '${stock.toInt()}',
                                      style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 13,
                                        color: isLow
                                            ? AppConstants.dangerRed
                                            : AppConstants.accentTeal,
                                      ),
                                    ),
                                  ),
                                  title: Text(
                                    (p['name'] ?? '').toString(),
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 14,
                                    ),
                                  ),
                                  subtitle: Text(
                                    'البيع: ${sale.toStringAsFixed(1)} $_currency | التكلفة: ${cost.toStringAsFixed(1)} | باركود: ${p['barcode'] ?? '-'}',
                                    style: const TextStyle(fontSize: 12),
                                  ),
                                  trailing: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      IconButton(
                                        tooltip: 'طباعة ملصق باركود',
                                        icon: const Icon(Icons.qr_code_2,
                                            color: AppConstants.primaryBlue),
                                        onPressed: () {
                                          Navigator.of(context).push(
                                            MaterialPageRoute(
                                              builder: (_) =>
                                                  BarcodeLabelPrinterScreen(
                                                initialProduct: p,
                                              ),
                                            ),
                                          );
                                        },
                                      ),
                                      IconButton(
                                        tooltip: 'حذف الصنف',
                                        icon: const Icon(
                                          Icons.delete_outline,
                                          color: AppConstants.dangerRed,
                                        ),
                                        onPressed: () =>
                                            _confirmDeleteProduct(p),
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
