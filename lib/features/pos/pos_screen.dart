import 'package:flutter/material.dart';
import 'package:sqflite/sqflite.dart';
import '../../core/constants/app_constants.dart';
import '../../core/database/database_helper.dart';
import '../../core/database/sector_and_activation_db.dart';
import '../../core/database/sector_inventory_service.dart';
import '../../core/printing/sector_printing_service.dart';
import '../inventory/widgets/sector_product_fields_widget.dart';

class PosCartItem {
  final Map<String, dynamic> product;
  double quantity;
  double unitPrice;

  PosCartItem({
    required this.product,
    this.quantity = 1,
    required this.unitPrice,
  });

  double get lineTotal => quantity * unitPrice;
}

class PosScreen extends StatefulWidget {
  const PosScreen({super.key});

  @override
  State<PosScreen> createState() => _PosScreenState();
}

class _PosScreenState extends State<PosScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  final TextEditingController _discountCtrl = TextEditingController(text: '0');

  List> _products = [];
  List> _contacts = [];
  final List<PosCartItem> _cart = [];

  BusinessSector _activeSector = BusinessSector.retail;
  bool _useWholesalePrice = false;
  String _paymentMethod = 'نقدي';
  int? _selectedContactId;
  String _selectedContactName = 'عميل نقدي عام';
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _initPos();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _discountCtrl.dispose();
    super.dispose();
  }

  Future<void> _initPos() async {
    setState(() => _isLoading = true);
    final sector = await SectorAndActivationDb.getActiveSector();
    final items = await SectorInventoryService.getProductsWithSectorAttributes(
      searchQuery: _searchCtrl.text,
    );

    List> contacts = [];
    try {
      final db = await DatabaseHelper.instance.database;
      contacts = await db.query('contacts', orderBy: 'name ASC');
    } catch (_) {}

    if (mounted) {
      setState(() {
        _activeSector = sector;
        _products = items;
        _contacts = contacts;
        _isLoading = false;
      });
    }
  }

  Future<void> _searchProducts(String query) async {
    final items = await SectorInventoryService.getProductsWithSectorAttributes(
      searchQuery: query,
    );
    if (mounted) {
      setState(() => _products = items);
    }
  }

  /// إضافة تلقائية عند مسح الباركود بجهاز قارئ الباركود
  Future<void> _onBarcodeSubmitted(String code) async {
    final clean = code.trim();
    if (clean.isEmpty) return;
    final exact = _products.where(
      (p) => p['barcode']?.toString().trim() == clean,
    );
    if (exact.length == 1) {
      await _addToCart(exact.first);
      _searchCtrl.clear();
      await _searchProducts('');
    }
  }

  Future<void> _addToCart(Map<String, dynamic> product) async {
    final attrs =
        (product['sector_attributes'] as Map<String, dynamic>?) ?? {};
    final expiryStatus = SectorInventoryService.checkExpiryStatus(attrs);

    if (expiryStatus == 'expired') {
      final proceed = await showDialog<bool>(
        context: context,
        builder: (ctx) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: const Row(
              children: [
                Icon(Icons.warning_amber_rounded, color: Colors.red, size: 28),
                SizedBox(width: 8),
                Text('تنبيه: صنف منتهي الصلاحية!'),
              ],
            ),
            content: Text(
              'الصنف "${product['name']}" منتهي الصلاحية (${attrs['expiry_date']}). هل أنت متأكد من إضافته للفاتورة؟',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('إلغاء ومنع البيع'),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
                onPressed: () => Navigator.pop(ctx, true),
                child:
                    const Text('متابعة', style: TextStyle(color: Colors.white)),
              ),
            ],
          ),
        ),
      );
      if (proceed != true) return;
    }

    final price = SectorInventoryService.resolveSellingPrice(
      product: product,
      useWholesalePrice: _useWholesalePrice,
    );

    setState(() {
      final index = _cart.indexWhere((c) => c.product['id'] == product['id']);
      if (index >= 0) {
        _cart[index].quantity += 1;
        _cart[index].unitPrice = price;
      } else {
        _cart.add(PosCartItem(product: product, unitPrice: price));
      }
    });
  }

  void _togglePricingMode(bool wholesale) {
    setState(() {
      _useWholesalePrice = wholesale;
      for (final item in _cart) {
        item.unitPrice = SectorInventoryService.resolveSellingPrice(
          product: item.product,
          useWholesalePrice: wholesale,
        );
      }
    });
  }

  double get _subTotal => _cart.fold(0.0, (sum, item) => sum + item.lineTotal);

  double get _discount => double.tryParse(_discountCtrl.text.trim()) ?? 0.0;

  double get _grandTotal => (_subTotal - _discount).clamp(0.0, double.infinity);

  Future<Set<String>> _getTableColumns(
      DatabaseExecutor db, String tableName) async {
    final info = await db.rawQuery('PRAGMA table_info($tableName)');
    return info.map((e) => e['name'].toString()).toSet();
  }

  Future<void> _completeSale() async {
    if (_cart.isEmpty) return;

    final db = await DatabaseHelper.instance.database;
    final invoiceNo = 'INV-${DateTime.now().millisecondsSinceEpoch}';
    final nowIso = DateTime.now().toIso8601String();

    final savedSubTotal = _subTotal;
    final savedDiscount = _discount;
    final savedGrandTotal = _grandTotal;
    final soldItemsSnapshot = List<PosCartItem>.from(_cart);

    await db.transaction((txn) async {
      final invCols = await _getTableColumns(txn, 'invoices');
      final itemCols = await _getTableColumns(txn, 'invoice_items');
      final prodCols = await _getTableColumns(txn, 'products');

      final invData = <String, dynamic>{};
      if (invCols.contains('invoice_number')) {
        invData['invoice_number'] = invoiceNo;
      }
      if (invCols.contains('type')) invData['type'] = 'sale';
      if (invCols.contains('contact_id')) {
        invData['contact_id'] = _selectedContactId;
      }
      if (invCols.contains('customer_name')) {
        invData['customer_name'] = _selectedContactName;
      }
      if (invCols.contains('payment_method')) {
        invData['payment_method'] = _paymentMethod;
      }
      if (invCols.contains('subtotal')) invData['subtotal'] = savedSubTotal;
      if (invCols.contains('discount')) invData['discount'] = savedDiscount;
      if (invCols.contains('total_amount')) {
        invData['total_amount'] = savedGrandTotal;
      } else if (invCols.contains('total')) {
        invData['total'] = savedGrandTotal;
      }
      if (invCols.contains('created_at')) invData['created_at'] = nowIso;

      final invoiceId = await txn.insert('invoices', invData);

      for (final item in soldItemsSnapshot) {
        final pid = item.product['id'] as int;
        final attrs =
            (item.product['sector_attributes'] as Map<String, dynamic>?) ?? {};
        final attrSummary = SectorInventoryService.formatAttributesForReceipt(
          _activeSector,
          attrs,
        );

        final lineData = <String, dynamic>{};
        if (itemCols.contains('invoice_id')) {
          lineData['invoice_id'] = invoiceId;
        }
        if (itemCols.contains('product_id')) lineData['product_id'] = pid;
        if (itemCols.contains('product_name')) {
          lineData['product_name'] = item.product['name'];
        }
        if (itemCols.contains('quantity')) {
          lineData['quantity'] = item.quantity;
        }
        if (itemCols.contains('unit_price')) {
          lineData['unit_price'] = item.unitPrice;
        } else if (itemCols.contains('price')) {
          lineData['price'] = item.unitPrice;
        }
        if (itemCols.contains('total')) lineData['total'] = item.lineTotal;
        if (itemCols.contains('notes') && attrSummary.isNotEmpty) {
          lineData['notes'] = attrSummary;
        }

        if (lineData.isNotEmpty) {
          await txn.insert('invoice_items', lineData);
        }

        // خصم الكمية المباعة من المخزون
        if (prodCols.contains('quantity')) {
          await txn.rawUpdate(
            'UPDATE products SET quantity = MAX(0, IFNULL(quantity, 0) - ?) WHERE id = ?',
            [item.quantity, pid],
          );
        } else if (prodCols.contains('stock')) {
          await txn.rawUpdate(
            'UPDATE products SET stock = MAX(0, IFNULL(stock, 0) - ?) WHERE id = ?',
            [item.quantity, pid],
          );
        }
      }
    });

    setState(() {
      _cart.clear();
      _discountCtrl.text = '0';
    });
    await _initPos();

    if (!mounted) return;
    await _showReceiptDialog(
      invoiceNo: invoiceNo,
      items: soldItemsSnapshot,
      subTotal: savedSubTotal,
      discount: savedDiscount,
      total: savedGrandTotal,
    );
  }

  Future<void> _triggerReceiptPrint({
    required String invoiceNo,
    required List<PosCartItem> items,
    required double subTotal,
    required double discount,
    required double total,
    required bool is58mm,
  }) async {
    final printItems = items.map((i) {
      return ReceiptPrintItem(
        name: i.product['name']?.toString() ?? '',
        barcode: i.product['barcode']?.toString() ?? '',
        quantity: i.quantity,
        unitPrice: i.unitPrice,
        lineTotal: i.lineTotal,
        sectorAttributes:
            (i.product['sector_attributes'] as Map<String, dynamic>?) ?? {},
      );
    }).toList();

    await SectorPrintingService.printThermalReceipt(
      context: context,
      invoiceNumber: invoiceNo,
      customerName: _selectedContactName,
      paymentMethod: _paymentMethod,
      isWholesale: _useWholesalePrice,
      items: printItems,
      subTotal: subTotal,
      discount: discount,
      grandTotal: total,
      is58mm: is58mm,
    );
  }

  Future<void> _showReceiptDialog({
    required String invoiceNo,
    required List<PosCartItem> items,
    required double subTotal,
    required double discount,
    required double total,
  }) async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Row(
            children: [
              Icon(Icons.check_circle, color: Colors.green, size: 28),
              SizedBox(width: 8),
              Text('تم حفظ الفاتورة بنجاح'),
            ],
          ),
          content: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('رقم الفاتورة: $invoiceNo',
                    style: const TextStyle(fontWeight: FontWeight.bold)),
                Text('العميل: $_selectedContactName'),
                Text('طريقة الدفع: $_paymentMethod'),
                Text(
                    'نوع التسعير: ${_useWholesalePrice ? 'جملة / موزع' : 'تجزئة'}'),
                const Divider(),
                ...items.map((item) {
                  final attrs = (item.product['sector_attributes']
                          as Map<String, dynamic>?) ??
                      {};
                  final meta =
                      SectorInventoryService.formatAttributesForReceipt(
                    _activeSector,
                    attrs,
                  );
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${item.product['name']} × ${item.quantity} = ${item.lineTotal.toStringAsFixed(2)}',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        if (meta.isNotEmpty)
                          Text(
                            meta,
                            style: const TextStyle(
                                fontSize: 11, color: Colors.blueGrey),
                          ),
                      ],
                    ),
                  );
                }),
                const Divider(),
                Text(
                  'الإجمالي النهائي: ${total.toStringAsFixed(2)}',
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF0D47A1),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppConstants.primaryBlue,
                foregroundColor: Colors.white,
              ),
              onPressed: () => _triggerReceiptPrint(
                invoiceNo: invoiceNo,
                items: items,
                subTotal: subTotal,
                discount: discount,
                total: total,
                is58mm: false,
              ),
              icon: const Icon(Icons.print_rounded, size: 18),
              label: const Text('طباعة 80mm'),
            ),
            OutlinedButton.icon(
              onPressed: () => _triggerReceiptPrint(
                invoiceNo: invoiceNo,
                items: items,
                subTotal: subTotal,
                discount: discount,
                total: total,
                is58mm: true,
              ),
              icon: const Icon(Icons.receipt_long_rounded, size: 18),
              label: const Text('58mm'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('إغلاق'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isWide = MediaQuery.of(context).size.width >= 820;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('نقطة البيع (POS)',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
              Text(
                _activeSector.arabicTitle,
                style: const TextStyle(fontSize: 12, color: Colors.white70),
              ),
            ],
          ),
          backgroundColor: AppConstants.primaryBlue,
          foregroundColor: Colors.white,
          actions: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: ChoiceChip(
                label: Text(
                  _useWholesalePrice ? 'سعر الجملة' : 'سعر التجزئة',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                selected: _useWholesalePrice,
                onSelected: _togglePricingMode,
              ),
            ),
          ],
        ),
        body: _isLoading
            ? const Center(child: CircularProgressIndicator())
            : isWide
                ? Row(
                    children: [
                      Expanded(flex: 3, child: _buildProductsPanel()),
                      const VerticalDivider(width: 1),
                      Expanded(flex: 2, child: _buildCartPanel()),
                    ],
                  )
                : Column(
                    children: [
                      Expanded(flex: 3, child: _buildProductsPanel()),
                      const Divider(height: 1),
                      Expanded(flex: 2, child: _buildCartPanel()),
                    ],
                  ),
      ),
    );
  }

  Widget _buildProductsPanel() {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: TextField(
            controller: _searchCtrl,
            onChanged: _searchProducts,
            onSubmitted: _onBarcodeSubmitted,
            decoration: InputDecoration(
              hintText:
                  'امسح الباركود أو ابحث بالاسم / رقم OEM / الاسم العلمي / السيريال...',
              prefixIcon: const Icon(Icons.qr_code_scanner_rounded),
              suffixIcon: _searchCtrl.text.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.clear),
                      onPressed: () {
                        _searchCtrl.clear();
                        _searchProducts('');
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
        Expanded(
          child: _products.isEmpty
              ? const Center(child: Text('لا توجد أصناف مطابقة'))
              : ListView.builder(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  itemCount: _products.length,
                  itemBuilder: (context, index) {
                    final product = _products[index];
                    final price = SectorInventoryService.resolveSellingPrice(
                      product: product,
                      useWholesalePrice: _useWholesalePrice,
                    );
                    final attrs = (product['sector_attributes']
                            as Map<String, dynamic>?) ??
                        {};

                    return Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () => _addToCart(product),
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      product['name']?.toString() ?? '',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 15,
                                      ),
                                    ),
                                    SectorAttributesBadges(
                                      attributes: attrs,
                                      sector: _activeSector,
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 10),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text(
                                    price.toStringAsFixed(2),
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 16,
                                      color: AppConstants.primaryBlue,
                                    ),
                                  ),
                                  const Icon(Icons.add_shopping_cart_rounded,
                                      size: 20, color: Colors.teal),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildCartPanel() {
    return Container(
      color: Colors.grey.shade50,
      padding: const EdgeInsets.all(12),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<int?>(
                  value: _selectedContactId,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'العميل / الموزع',
                    isDense: true,
                    border: OutlineInputBorder(),
                    filled: true,
                    fillColor: Colors.white,
                  ),
                  items: [
                    const DropdownMenuItem<int?>(
                      value: null,
                      child: Text('عميل نقدي عام'),
                    ),
                    ..._contacts.map((c) {
                      return DropdownMenuItem<int?>(
                        value: c['id'] as int,
                        child: Text(c['name']?.toString() ?? ''),
                      );
                    }),
                  ],
                  onChanged: (val) {
                    setState(() {
                      _selectedContactId = val;
                      if (val == null) {
                        _selectedContactName = 'عميل نقدي عام';
                      } else {
                        final found =
                            _contacts.firstWhere((e) => e['id'] == val);
                        _selectedContactName = found['name'].toString();
                      }
                    });
                  },
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 120,
                child: DropdownButtonFormField<String>(
                  value: _paymentMethod,
                  decoration: const InputDecoration(
                    labelText: 'الدفع',
                    isDense: true,
                    border: OutlineInputBorder(),
                    filled: true,
                    fillColor: Colors.white,
                  ),
                  items: const [
                    DropdownMenuItem(value: 'نقدي', child: Text('نقدي')),
                    DropdownMenuItem(value: 'آجل', child: Text('آجل')),
                    DropdownMenuItem(value: 'محفظة', child: Text('محفظة')),
                  ],
                  onChanged: (val) {
                    if (val != null) setState(() => _paymentMethod = val);
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Expanded(
            child: _cart.isEmpty
                ? const Center(
                    child: Text('السلة فارغة — اختر صنفاً لإضافته'),
                  )
                : ListView.builder(
                    itemCount: _cart.length,
                    itemBuilder: (context, idx) {
                      final item = _cart[idx];
                      return Card(
                        margin: const EdgeInsets.only(bottom: 6),
                        child: ListTile(
                          dense: true,
                          title: Text(
                            item.product['name']?.toString() ?? '',
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                          subtitle: Text(
                            '${item.unitPrice.toStringAsFixed(2)} × ${item.quantity} = ${item.lineTotal.toStringAsFixed(2)}',
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                icon: const Icon(Icons.remove_circle_outline,
                                    color: Colors.orange),
                                onPressed: () {
                                  setState(() {
                                    if (item.quantity > 1) {
                                      item.quantity -= 1;
                                    } else {
                                      _cart.removeAt(idx);
                                    }
                                  });
                                },
                              ),
                              IconButton(
                                icon: const Icon(Icons.add_circle_outline,
                                    color: Colors.green),
                                onPressed: () =>
                                    setState(() => item.quantity += 1),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
          const Divider(),
          Row(
            children: [
              SizedBox(
                width: 110,
                child: TextField(
                  controller: _discountCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    labelText: 'الخصم',
                    isDense: true,
                    border: OutlineInputBorder(),
                    filled: true,
                    fillColor: Colors.white,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      'الإجمالي: ${_grandTotal.toStringAsFixed(2)}',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: AppConstants.primaryBlue,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            height: 48,
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.green.shade700,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onPressed: _cart.isEmpty ? null : _completeSale,
              icon: const Icon(Icons.point_of_sale_rounded),
              label: const Text(
                'إتمام البيع وحفظ الفاتورة',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
