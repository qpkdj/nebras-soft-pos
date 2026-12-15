import 'dart:math';
import 'package:flutter/material.dart';
import 'package:sqflite/sqflite.dart';
import '../../core/constants/app_constants.dart';
import '../../core/database/database_helper.dart';
import '../../core/database/sector_and_activation_db.dart';
import '../../core/database/sector_inventory_service.dart';
import '../../core/printing/sector_printing_service.dart';
import 'widgets/sector_product_fields_widget.dart';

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
  BusinessSector _activeSector = BusinessSector.retail;
  String _filterMode = 'all'; // all, low_stock, expiry
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadData().then((_) {
      if (widget.openAddDialogOnStart && mounted) {
        _openProductForm();
      }
    });
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadData() async {
    setState(() => _isLoading = true);
    final sector = await SectorAndActivationDb.getActiveSector();
    final items = await SectorInventoryService.getProductsWithSectorAttributes(
      searchQuery: _searchCtrl.text,
    );
    if (mounted) {
      setState(() {
        _activeSector = sector;
        _products = items;
        _isLoading = false;
      });
    }
  }

  double _readNum(Map<String, dynamic> row, List<String> keys) {
    for (final k in keys) {
      if (row.containsKey(k) && row[k] != null) {
        final parsed = double.tryParse(row[k].toString());
        if (parsed != null) return parsed;
      }
    }
    return 0.0;
  }

  List> get _filteredProducts {
    return _products.where((p) {
      final qty = _readNum(p, ['quantity', 'stock', 'qty']);
      final attrs = (p['sector_attributes'] as Map<String, dynamic>?) ?? {};
      final minAlert =
          double.tryParse(attrs['min_stock_alert']?.toString() ?? '') ?? 5.0;

      if (_filterMode == 'low_stock') {
        return qty <= minAlert;
      }
      if (_filterMode == 'expiry') {
        final status = SectorInventoryService.checkExpiryStatus(attrs);
        return status == 'expired' || status == 'near_expiry';
      }
      return true;
    }).toList();
  }

  Future<Set<String>> _getTableColumns(Database db, String tableName) async {
    final info = await db.rawQuery('PRAGMA table_info($tableName)');
    return info.map((e) => e['name'].toString()).toSet();
  }

  Future<void> _promptAndPrintBarcode(Map<String, dynamic> product) async {
    final qty = _readNum(product, ['quantity', 'stock', 'qty']).toInt();
    final copiesCtrl = TextEditingController(text: qty > 0 ? '$qty' : '1');

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Row(
            children: [
              Icon(Icons.qr_code_2_rounded, color: Color(0xFF0D47A1)),
              SizedBox(width: 8),
              Text('طباعة ملصقات الباركود'),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'الصنف: ${product['name']}',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: copiesCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'عدد الملصقات المطلوب طباعتها',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء'),
            ),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppConstants.primaryBlue,
                foregroundColor: Colors.white,
              ),
              onPressed: () => Navigator.pop(ctx, true),
              icon: const Icon(Icons.print_rounded, size: 18),
              label: const Text('طباعة (50×30mm)'),
            ),
          ],
        ),
      ),
    );

    final copies = int.tryParse(copiesCtrl.text.trim()) ?? 1;
    copiesCtrl.dispose();

    if (confirmed == true) {
      await SectorPrintingService.printProductBarcodeLabels(
        product: product,
        copies: copies,
      );
    }
  }

  Future<void> _openProductForm({Map<String, dynamic>? existingProduct}) async {
    final isEdit = existingProduct != null;
    final nameCtrl = TextEditingController(
      text: existingProduct?['name']?.toString() ?? '',
    );
    final barcodeCtrl = TextEditingController(
      text: existingProduct?['barcode']?.toString() ?? '',
    );
    final buyPriceCtrl = TextEditingController(
      text: isEdit
          ? _readNum(existingProduct, ['buy_price', 'cost_price', 'cost'])
              .toString()
          : '',
    );
    final sellPriceCtrl = TextEditingController(
      text: isEdit
          ? _readNum(existingProduct, ['sell_price', 'price']).toString()
          : '',
    );
    final qtyCtrl = TextEditingController(
      text: isEdit
          ? _readNum(existingProduct, ['quantity', 'stock', 'qty']).toString()
          : '1',
    );

    final sectorFieldsCtrl = SectorFieldsController();
    final formKey = GlobalKey<FormState>();

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return Directionality(
          textDirection: TextDirection.rtl,
          child: Padding(
            padding: EdgeInsets.only(
              left: 20,
              right: 20,
              top: 20,
              bottom: MediaQuery.of(ctx).viewInsets.bottom + 20,
            ),
            child: SingleChildScrollView(
              child: Form(
                key: formKey,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Icon(
                          isEdit
                              ? Icons.edit_note_rounded
                              : Icons.add_box_rounded,
                          color: AppConstants.primaryBlue,
                          size: 28,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            isEdit
                                ? 'تعديل بيانات الصنف'
                                : 'إضافة صنف جديد للمخزون',
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close),
                          onPressed: () => Navigator.pop(ctx),
                        ),
                      ],
                    ),
                    const Divider(),
                    const SizedBox(height: 8),
                    TextFormField(
                      controller: nameCtrl,
                      decoration: const InputDecoration(
                        labelText: 'اسم الصنف / الدواء / القطعة *',
                        prefixIcon: Icon(Icons.inventory_2_outlined),
                        border: OutlineInputBorder(),
                      ),
                      validator: (v) => (v == null || v.trim().isEmpty)
                          ? 'يرجى إدخال اسم الصنف'
                          : null,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: barcodeCtrl,
                      decoration: InputDecoration(
                        labelText: 'الباركود',
                        prefixIcon: const Icon(Icons.qr_code_scanner_rounded),
                        suffixIcon: IconButton(
                          icon: const Icon(Icons.auto_awesome),
                          tooltip: 'توليد باركود تلقائي',
                          onPressed: () {
                            final rnd = 10000000 + Random().nextInt(89999999);
                            barcodeCtrl.text = '629$rnd';
                          },
                        ),
                        border: const OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: buyPriceCtrl,
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true),
                            decoration: const InputDecoration(
                              labelText: 'سعر التكلفة / الشراء',
                              prefixIcon: Icon(Icons.shopping_bag_outlined),
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextFormField(
                            controller: sellPriceCtrl,
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true),
                            decoration: const InputDecoration(
                              labelText: 'سعر البيع *',
                              prefixIcon: Icon(Icons.sell_outlined),
                              border: OutlineInputBorder(),
                            ),
                            validator: (v) {
                              final val = double.tryParse(v ?? '');
                              if (val == null || val < 0) {
                                return 'أدخل سعر بيع صحيح';
                              }
                              return null;
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: qtyCtrl,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                        labelText: 'الكمية المتوفرة في المخزن',
                        prefixIcon: Icon(Icons.numbers_rounded),
                        border: OutlineInputBorder(),
                      ),
                    ),
                    SectorDynamicFieldsSection(
                      controller: sectorFieldsCtrl,
                      editingProductId: existingProduct?['id'] as int?,
                    ),
                    const SizedBox(height: 14),
                    SizedBox(
                      height: 50,
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppConstants.primaryBlue,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed: () async {
                          if (!formKey.currentState!.validate()) return;

                          final db = await DatabaseHelper.instance.database;
                          final cols = await _getTableColumns(db, 'products');

                          final buyVal =
                              double.tryParse(buyPriceCtrl.text.trim()) ?? 0.0;
                          final sellVal =
                              double.tryParse(sellPriceCtrl.text.trim()) ?? 0.0;
                          final qtyVal =
                              double.tryParse(qtyCtrl.text.trim()) ?? 0.0;

                          final data = <String, dynamic>{
                            'name': nameCtrl.text.trim(),
                          };
                          if (cols.contains('barcode')) {
                            data['barcode'] = barcodeCtrl.text.trim();
                          }
                          if (cols.contains('buy_price')) {
                            data['buy_price'] = buyVal;
                          } else if (cols.contains('cost_price')) {
                            data['cost_price'] = buyVal;
                          }
                          if (cols.contains('sell_price')) {
                            data['sell_price'] = sellVal;
                          } else if (cols.contains('price')) {
                            data['price'] = sellVal;
                          }
                          if (cols.contains('quantity')) {
                            data['quantity'] = qtyVal;
                          } else if (cols.contains('stock')) {
                            data['stock'] = qtyVal;
                          }
                          if (cols.contains('updated_at')) {
                            data['updated_at'] =
                                DateTime.now().toIso8601String();
                          }

                          int productId;
                          if (isEdit) {
                            productId = existingProduct['id'] as int;
                            await db.update(
                              'products',
                              data,
                              where: 'id = ?',
                              whereArgs: [productId],
                            );
                          } else {
                            if (cols.contains('created_at')) {
                              data['created_at'] =
                                  DateTime.now().toIso8601String();
                            }
                            productId = await db.insert('products', data);
                          }

                          await sectorFieldsCtrl.saveForProduct(productId);

                          if (ctx.mounted) Navigator.pop(ctx);
                          await _loadData();
                        },
                        icon: const Icon(Icons.save_rounded),
                        label: Text(
                          isEdit ? 'حفظ التعديلات' : 'حفظ الصنف في المخزون',
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );

    nameCtrl.dispose();
    barcodeCtrl.dispose();
    buyPriceCtrl.dispose();
    sellPriceCtrl.dispose();
    qtyCtrl.dispose();
    sectorFieldsCtrl.dispose();
  }

  Future<void> _deleteProduct(int id, String name) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('تأكيد الحذف'),
          content: Text('هل تريد حذف الصنف "$name" من المخزون؟'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('حذف', style: TextStyle(color: Colors.white)),
            ),
          ],
        ),
      ),
    );

    if (confirm == true) {
      final db = await DatabaseHelper.instance.database;
      await db.delete('products', where: 'id = ?', whereArgs: [id]);
      await db.delete('product_sector_attributes',
          where: 'product_id = ?', whereArgs: [id]);
      await _loadData();
    }
  }

  @override
  Widget build(BuildContext context) {
    final list = _filteredProducts;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('إدارة المخزون والأصناف',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
              Text(
                'النشاط: ${_activeSector.arabicTitle}',
                style: const TextStyle(fontSize: 12, color: Colors.white70),
              ),
            ],
          ),
          backgroundColor: AppConstants.primaryBlue,
          foregroundColor: Colors.white,
          actions: [
            IconButton(
              icon: const Icon(Icons.refresh_rounded),
              onPressed: _loadData,
            ),
          ],
        ),
        floatingActionButton: FloatingActionButton.extended(
          backgroundColor: AppConstants.primaryBlue,
          foregroundColor: Colors.white,
          onPressed: () => _openProductForm(),
          icon: const Icon(Icons.add_rounded),
          label: const Text('إضافة صنف'),
        ),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
              child: TextField(
                controller: _searchCtrl,
                onChanged: (_) => _loadData(),
                decoration: InputDecoration(
                  hintText:
                      'بحث بالاسم، الباركود، رقم OEM، الاسم العلمي، أو السيريال...',
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: _searchCtrl.text.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.clear),
                          onPressed: () {
                            _searchCtrl.clear();
                            _loadData();
                          },
                        )
                      : null,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  filled: true,
                  fillColor: Colors.white,
                ),
              ),
            ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Row(
                children: [
                  ChoiceChip(
                    label: Text('الكل (${_products.length})'),
                    selected: _filterMode == 'all',
                    onSelected: (_) => setState(() => _filterMode = 'all'),
                  ),
                  const SizedBox(width: 8),
                  ChoiceChip(
                    label: const Text('نواقص المخزون'),
                    selected: _filterMode == 'low_stock',
                    onSelected: (_) =>
                        setState(() => _filterMode = 'low_stock'),
                  ),
                  if (_activeSector == BusinessSector.medical) ...[
                    const SizedBox(width: 8),
                    ChoiceChip(
                      label: const Text('تنبيهات الصلاحية'),
                      selected: _filterMode == 'expiry',
                      onSelected: (_) =>
                          setState(() => _filterMode = 'expiry'),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: _isLoading
                  ? const Center(child: CircularProgressIndicator())
                  : list.isEmpty
                      ? const Center(
                          child: Text(
                            'لا توجد أصناف مطابقة حالياً.\nاضغط على "إضافة صنف" لبدء الإدخال.',
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 15, color: Colors.grey),
                          ),
                        )
                      : ListView.builder(
                          padding: const EdgeInsets.fromLTRB(14, 4, 14, 90),
                          itemCount: list.length,
                          itemBuilder: (context, index) {
                            final item = list[index];
                            final id = item['id'] as int;
                            final name = item['name']?.toString() ?? '';
                            final barcode = item['barcode']?.toString() ?? '';
                            final sellPrice =
                                _readNum(item, ['sell_price', 'price']);
                            final qty =
                                _readNum(item, ['quantity', 'stock', 'qty']);
                            final attrs = (item['sector_attributes']
                                    as Map<String, dynamic>?) ??
                                {};

                            return Card(
                              margin: const EdgeInsets.only(bottom: 10),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.all(14),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            name,
                                            style: const TextStyle(
                                              fontWeight: FontWeight.bold,
                                              fontSize: 16,
                                            ),
                                          ),
                                        ),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 10, vertical: 4),
                                          decoration: BoxDecoration(
                                            color: qty <= 5
                                                ? Colors.red.shade50
                                                : Colors.green.shade50,
                                            borderRadius:
                                                BorderRadius.circular(8),
                                          ),
                                          child: Text(
                                            'الكمية: $qty',
                                            style: TextStyle(
                                              fontWeight: FontWeight.bold,
                                              fontSize: 12,
                                              color: qty <= 5
                                                  ? Colors.red.shade800
                                                  : Colors.green.shade800,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 6),
                                    Row(
                                      children: [
                                        Text(
                                          'سعر البيع: ${sellPrice.toStringAsFixed(2)}',
                                          style: TextStyle(
                                            fontWeight: FontWeight.bold,
                                            color: AppConstants.primaryBlue,
                                          ),
                                        ),
                                        if (barcode.isNotEmpty) ...[
                                          const SizedBox(width: 14),
                                          Text(
                                            'باركود: $barcode',
                                            style: const TextStyle(
                                              fontSize: 12,
                                              color: Colors.grey,
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                    SectorAttributesBadges(
                                      attributes: attrs,
                                      sector: _activeSector,
                                    ),
                                    const Divider(height: 16),
                                    Row(
                                      mainAxisAlignment: MainAxisAlignment.end,
                                      children: [
                                        TextButton.icon(
                                          onPressed: () =>
                                              _promptAndPrintBarcode(item),
                                          icon: const Icon(
                                              Icons.qr_code_2_rounded,
                                              size: 18),
                                          label: const Text('باركود'),
                                        ),
                                        const SizedBox(width: 4),
                                        TextButton.icon(
                                          onPressed: () => _openProductForm(
                                              existingProduct: item),
                                          icon: const Icon(Icons.edit, size: 18),
                                          label: const Text('تعديل'),
                                        ),
                                        const SizedBox(width: 4),
                                        TextButton.icon(
                                          style: TextButton.styleFrom(
                                              foregroundColor: Colors.red),
                                          onPressed: () =>
                                              _deleteProduct(id, name),
                                          icon: const Icon(Icons.delete_outline,
                                              size: 18),
                                          label: const Text('حذف'),
                                        ),
                                      ],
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
