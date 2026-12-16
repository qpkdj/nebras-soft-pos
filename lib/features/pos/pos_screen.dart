import 'dart:convert';
import 'package:flutter/material.dart';
import '../../core/constants/app_constants.dart';
import '../../core/database/database_helper.dart';
import '../../core/services/credit_and_installments_service.dart';
import '../../core/services/pos_pro_service.dart';
import '../reports/shift_z_report_screen.dart';
import 'widgets/advanced_checkout_dialog.dart';

class PosScreen extends StatefulWidget {
  const PosScreen({super.key});

  @override
  State<PosScreen> createState() => _PosScreenState();
}

class _PosScreenState extends State<PosScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  final TextEditingController _customerNameCtrl =
      TextEditingController(text: 'عميل نقدي');
  final TextEditingController _customerIdCtrl =
      TextEditingController(text: '1');
  final TextEditingController _discountCtrl = TextEditingController(text: '0');

  List> _allProducts = >[];
  List> _filteredProducts = >[];
  final List> _cartItems = >[];
  int _heldCartsCount = 0;
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _initPos();
  }

  Future<void> _initPos() async {
    setState(() => _isLoading = true);
    await PosProService.ensureProTablesExist();
    await _loadProducts();
    await _refreshHeldCount();
    if (mounted) setState(() => _isLoading = false);
  }

  Future<void> _loadProducts() async {
    try {
      final db = await DatabaseHelper.instance.database;
      final rows = await db.query('products', orderBy: 'name ASC');
      if (!mounted) return;
      setState(() {
        _allProducts = rows.map((e) => Map<String, dynamic>.from(e)).toList();
        _filteredProducts = List>.from(_allProducts);
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _allProducts = >[];
          _filteredProducts = >[];
        });
      }
    }
  }

  Future<void> _refreshHeldCount() async {
    final held = await PosProService.getHeldCarts();
    if (mounted) setState(() => _heldCartsCount = held.length);
  }

  void _onSearchChanged(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) {
      setState(() {
        _filteredProducts = List>.from(_allProducts);
      });
      return;
    }

    // مطابقة باركود مباشرة لإضافته تلقائياً للسلة
    final exactBarcode = _allProducts.where(
      (p) => (p['barcode']?.toString().trim().toLowerCase() ?? '') == q,
    );
    if (exactBarcode.length == 1) {
      _addToCart(exactBarcode.first);
      _searchCtrl.clear();
      setState(() {
        _filteredProducts = List>.from(_allProducts);
      });
      return;
    }

    setState(() {
      _filteredProducts = _allProducts.where((p) {
        final name = (p['name']?.toString() ?? '').toLowerCase();
        final barcode = (p['barcode']?.toString() ?? '').toLowerCase();
        return name.contains(q) || barcode.contains(q);
      }).toList();
    });
  }

  void _addToCart(Map<String, dynamic> product) {
    final int prodId = (product['id'] as num?)?.toInt() ?? 0;
    final double stock =
        (product['stock_quantity'] as num?)?.toDouble() ?? 0.0;
    final double price = (product['sell_price'] as num?)?.toDouble() ??
        (product['price'] as num?)?.toDouble() ??
        0.0;

    final existingIndex =
        _cartItems.indexWhere((item) => item['product_id'] == prodId);

    if (existingIndex != -1) {
      final currentQty = (_cartItems[existingIndex]['qty'] as num).toDouble();
      if (stock > 0 && (currentQty + 1) > stock) {
        _msg('الكمية المطلوبة تتجاوز المتوفر في المخزون ($stock)', isError: true);
        return;
      }
      setState(() {
        _cartItems[existingIndex]['qty'] = currentQty + 1;
        _cartItems[existingIndex]['subtotal'] = (currentQty + 1) * price;
      });
    } else {
      if (stock <= 0) {
        _msg('هذا الصنف نفد من المخزون!', isError: true);
        return;
      }
      setState(() {
        _cartItems.add(<String, dynamic>{
          'product_id': prodId,
          'name': product['name']?.toString() ?? 'صنف',
          'price': price,
          'qty': 1.0,
          'subtotal': price,
          'stock': stock,
        });
      });
    }
  }

  void _updateCartQty(int index, double delta) {
    final item = _cartItems[index];
    final currentQty = (item['qty'] as num).toDouble();
    final newQty = currentQty + delta;
    final stock = (item['stock'] as num?)?.toDouble() ?? 9999.0;
    final price = (item['price'] as num).toDouble();

    if (newQty <= 0) {
      setState(() => _cartItems.removeAt(index));
      return;
    }
    if (newQty > stock) {
      _msg('الحد الأقصى المتوفر هو $stock', isError: true);
      return;
    }
    setState(() {
      _cartItems[index]['qty'] = newQty;
      _cartItems[index]['subtotal'] = newQty * price;
    });
  }

  double get _subTotal {
    double sum = 0.0;
    for (final item in _cartItems) {
      sum += (item['subtotal'] as num?)?.toDouble() ?? 0.0;
    }
    return sum;
  }

  double get _discountAmount {
    final d = double.tryParse(_discountCtrl.text.trim()) ?? 0.0;
    return d < 0 ? 0.0 : d;
  }

  double get _grandTotal {
    final total = _subTotal - _discountAmount;
    return total < 0 ? 0.0 : total;
  }

  void _msg(String text, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(text),
        backgroundColor: isError ? Colors.red.shade700 : Colors.green.shade700,
      ),
    );
  }

  // ===========================================================================
  // إتمام الدفع (Visa / MasterCard / نقدي / مختلط / محفظة / آجل)
  // ===========================================================================
  Future<void> _openCheckoutDialog() async {
    if (_cartItems.isEmpty) {
      _msg('السلة فارغة! أضف أصنافاً أولاً', isError: true);
      return;
    }

    final paymentResult = await showDialog>(
      context: context,
      barrierDismissible: false,
      builder: (_) => AdvancedCheckoutDialog(
        totalAmountYer: _grandTotal,
        customerName: _customerNameCtrl.text.trim().isEmpty
            ? 'عميل نقدي'
            : _customerNameCtrl.text.trim(),
      ),
    );

    if (paymentResult == null) return;

    try {
      final db = await DatabaseHelper.instance.database;
      final nowIso = DateTime.now().toIso8601String();
      final method = paymentResult['method']?.toString() ?? 'cash';
      final cardSummary = paymentResult['card_summary']?.toString() ?? '';
      final custName = _customerNameCtrl.text.trim().isEmpty
          ? 'عميل نقدي'
          : _customerNameCtrl.text.trim();

      int invoiceId = DateTime.now().millisecondsSinceEpoch;

      await db.transaction((txn) async {
        // 1. حفظ رأس الفاتورة في جدول المبيعات إن وجد
        try {
          invoiceId = await txn.insert('sales', <String, dynamic>{
            'customer_name': custName,
            'total_amount': _grandTotal,
            'discount': _discountAmount,
            'payment_method':
                cardSummary.isNotEmpty ? '$method - $cardSummary' : method,
            'items_json': jsonEncode(_cartItems),
            'created_at': nowIso,
          });
        } catch (_) {
          // في حال اختلاف أسماء أعمدة جدول sales في قاعدة العميل
        }

        // 2. خصم الكميات المباعة من المخزون
        for (final item in _cartItems) {
          final prodId = (item['product_id'] as num).toInt();
          final qty = (item['qty'] as num).toDouble();
          await txn.rawUpdate(
            'UPDATE products SET stock_quantity = stock_quantity - ? WHERE id = ?',
            [qty, prodId],
          );
        }
      });

      // 3. تسجيل تفاصيل المدفوعات (Visa / MasterCard / Cash / Split) في سجل المدفوعات البنكية
      final rawPayments = paymentResult['payments'] as List<dynamic>? ?? <dynamic>[];
      final typedPayments = rawPayments
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();

      await PosProService.recordInvoicePayments(
        invoiceId: invoiceId,
        payments: typedPayments,
      );

      // 4. إذا كانت الفاتورة آجلة، تُقيّد تلقائياً في كشف حساب العميل
      if (method == 'credit') {
        final custId = int.tryParse(_customerIdCtrl.text.trim()) ?? 1;
        await CreditAndInstallmentsService.recordTransaction(
          customerId: custId,
          customerName: custName,
          txType: 'invoice',
          amount: _grandTotal,
          notes: 'فاتورة مبيعات رقم #$invoiceId',
        );
      }

      if (!mounted) return;
      setState(() {
        _cartItems.clear();
        _discountCtrl.text = '0';
      });
      await _loadProducts();

      _msg(
        cardSummary.isNotEmpty
            ? 'تم اعتماد الفاتورة #$invoiceId بنجاح عبر البطاقة ($cardSummary)'
            : 'تم اعتماد وحفظ الفاتورة #$invoiceId بنجاح',
      );
    } catch (e) {
      _msg('حدث خطأ أثناء حفظ الفاتورة: $e', isError: true);
    }
  }

  // ===========================================================================
  // تعليق السلة الحالية واستعادة السلات المعلقة
  // ===========================================================================
  Future<void> _holdCurrentCart() async {
    if (_cartItems.isEmpty) {
      _msg('السلة فارغة ولا يمكن تعليقها', isError: true);
      return;
    }
    final label =
        'فاتورة معلقة (${_customerNameCtrl.text.trim()}) - ${_cartItems.length} أصناف';
    await PosProService.holdCurrentCart(
      label: label,
      customerName: _customerNameCtrl.text.trim(),
      items: _cartItems,
      totalAmount: _grandTotal,
    );
    if (!mounted) return;
    setState(() {
      _cartItems.clear();
      _discountCtrl.text = '0';
    });
    await _refreshHeldCount();
    _msg('تم تعليق الفاتورة بنجاح، يمكنك استعادتها في أي وقت');
  }

  Future<void> _showHeldCartsSheet() async {
    final heldList = await PosProService.getHeldCarts();
    if (!mounted) return;
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'الفواتير المعلقة (اضغط للاستعادة)',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17),
              ),
              const Divider(),
              if (heldList.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: Text('لا توجد فواتير معلقة حالياً')),
                )
              else
                Flexible(
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: heldList.length,
                    itemBuilder: (_, i) {
                      final h = heldList[i];
                      return ListTile(
                        leading: const Icon(Icons.pause_circle_filled_rounded,
                            color: Colors.orange),
                        title: Text(h['reference_label']?.toString() ?? ''),
                        subtitle: Text('الإجمالي: ${h['total_amount']}'),
                        trailing: ElevatedButton(
                          onPressed: () async {
                            final decoded = jsonDecode(
                                    h['cart_json']?.toString() ?? '[]')
                                as List<dynamic>;
                            setState(() {
                              _cartItems
                                ..clear()
                                ..addAll(decoded.map((e) =>
                                    Map<String, dynamic>.from(e as Map)));
                              _customerNameCtrl.text =
                                  h['customer_name']?.toString() ?? 'عميل نقدي';
                            });
                            await PosProService.removeHeldCart(
                                (h['id'] as num).toInt());
                            await _refreshHeldCount();
                            if (ctx.mounted) Navigator.pop(ctx);
                            _msg('تمت استعادة الفاتورة إلى السلة');
                          },
                          child: const Text('استعادة'),
                        ),
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  // ===========================================================================
  // نافذة مرتجع مبيعات سريع (Sales Return)
  // ===========================================================================
  Future<void> _showSalesReturnDialog() async {
    if (_allProducts.isEmpty) {
      _msg('لا توجد أصناف مسجلة لإجراء مرتجع', isError: true);
      return;
    }
    Map<String, dynamic> selectedProd = _allProducts.first;
    final qtyCtrl = TextEditingController(text: '1');
    final reasonCtrl = TextEditingController();
    String refundMethod = 'cash';

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: const Text('تسجيل مرتجع مبيعات وإعادة للمخزون'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonFormField<int>(
                    value: (selectedProd['id'] as num).toInt(),
                    decoration: const InputDecoration(
                      labelText: 'اختر الصنف المرتجع',
                      border: OutlineInputBorder(),
                    ),
                    items: _allProducts
                        .map(
                          (p) => DropdownMenuItem<int>(
                            value: (p['id'] as num).toInt(),
                            child: Text(p['name']?.toString() ?? ''),
                          ),
                        )
                        .toList(),
                    onChanged: (id) {
                      if (id != null) {
                        final found = _allProducts.firstWhere(
                            (p) => (p['id'] as num).toInt() == id);
                        setDialogState(() => selectedProd = found);
                      }
                    },
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: qtyCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'الكمية المرتجعة',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    value: refundMethod,
                    decoration: const InputDecoration(
                      labelText: 'طريقة رد المبلغ للزبون',
                      border: OutlineInputBorder(),
                    ),
                    items: const [
                      DropdownMenuItem<String>(
                          value: 'cash', child: Text('نقداً من الدرج (كاش)')),
                      DropdownMenuItem<String>(
                          value: 'bankCard',
                          child: Text('استرداد على البطاقة البنكية')),
                      DropdownMenuItem<String>(
                          value: 'credit',
                          child: Text('خصم من رصيد العميل الآجل')),
                    ],
                    onChanged: (v) {
                      if (v != null) setDialogState(() => refundMethod = v);
                    },
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: reasonCtrl,
                    decoration: const InputDecoration(
                      labelText: 'سبب الإرجاع (اختياري)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('إلغاء'),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.orange.shade800,
                  foregroundColor: Colors.white,
                ),
                onPressed: () async {
                  final qty = double.tryParse(qtyCtrl.text.trim()) ?? 1.0;
                  final unitPrice =
                      (selectedProd['sell_price'] as num?)?.toDouble() ??
                          (selectedProd['price'] as num?)?.toDouble() ??
                          0.0;
                  await PosProService.processSalesReturn(
                    productId: (selectedProd['id'] as num).toInt(),
                    productName: selectedProd['name']?.toString() ?? '',
                    quantity: qty,
                    refundAmount: qty * unitPrice,
                    refundMethod: refundMethod,
                    reason: reasonCtrl.text.trim(),
                  );
                  await _loadProducts();
                  if (ctx.mounted) Navigator.pop(ctx);
                  _msg('تم تسجيل المرتجع وإعادة الكمية إلى المخزون');
                },
                child: const Text('اعتماد المرتجع'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _customerNameCtrl.dispose();
    _customerIdCtrl.dispose();
    _discountCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bool isWide = MediaQuery.of(context).size.width >= 850;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: const Color(0xFFF4F6FA),
        appBar: AppBar(
          title: const Text('نقطة البيع الذكية (POS)'),
          backgroundColor: AppConstants.primaryBlue,
          foregroundColor: Colors.white,
          actions: [
            // زر الفواتير المعلقة
            Stack(
              alignment: Alignment.center,
              children: [
                IconButton(
                  tooltip: 'الفواتير المعلقة',
                  icon: const Icon(Icons.pause_presentation_rounded),
                  onPressed: _showHeldCartsSheet,
                ),
                if (_heldCartsCount > 0)
                  Positioned(
                    top: 8,
                    right: 8,
                    child: CircleAvatar(
                      radius: 8,
                      backgroundColor: Colors.orange,
                      child: Text(
                        '$_heldCartsCount',
                        style:
                            const TextStyle(fontSize: 10, color: Colors.white),
                      ),
                    ),
                  ),
              ],
            ),
            // زر المرتجعات
            IconButton(
              tooltip: 'مرتجع مبيعات',
              icon: const Icon(Icons.assignment_return_rounded),
              onPressed: _showSalesReturnDialog,
            ),
            // زر تقرير إغلاق الوردية والبنوك
            IconButton(
              tooltip: 'إغلاق الوردية والتقارير البنكية (Z-Report)',
              icon: const Icon(Icons.point_of_sale_rounded),
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const ShiftZReportScreen()),
              ),
            ),
          ],
        ),
        body: _isLoading
            ? const Center(child: CircularProgressIndicator())
            : isWide
                ? Row(
                    children: [
                      Expanded(flex: 3, child: _buildProductsSection()),
                      const VerticalDivider(width: 1),
                      Expanded(flex: 2, child: _buildCartSection()),
                    ],
                  )
                : Column(
                    children: [
                      Expanded(flex: 5, child: _buildProductsSection()),
                      const Divider(height: 1),
                      Expanded(flex: 6, child: _buildCartSection()),
                    ],
                  ),
      ),
    );
  }

  Widget _buildProductsSection() {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(10),
          child: TextField(
            controller: _searchCtrl,
            onChanged: _onSearchChanged,
            decoration: InputDecoration(
              hintText: 'ابحث باسم الصنف أو امسح الباركود...',
              prefixIcon: const Icon(Icons.qr_code_scanner_rounded),
              suffixIcon: _searchCtrl.text.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.clear),
                      onPressed: () {
                        _searchCtrl.clear();
                        _onSearchChanged('');
                      },
                    )
                  : null,
              filled: true,
              fillColor: Colors.white,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
        ),
        Expanded(
          child: _filteredProducts.isEmpty
              ? const Center(child: Text('لا توجد أصناف مطابقة'))
              : GridView.builder(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 190,
                    childAspectRatio: 1.15,
                    crossAxisSpacing: 8,
                    mainAxisSpacing: 8,
                  ),
                  itemCount: _filteredProducts.length,
                  itemBuilder: (_, i) {
                    final p = _filteredProducts[i];
                    final price = (p['sell_price'] as num?)?.toDouble() ??
                        (p['price'] as num?)?.toDouble() ??
                        0.0;
                    final stock =
                        (p['stock_quantity'] as num?)?.toDouble() ?? 0.0;
                    return InkWell(
                      onTap: () => _addToCart(p),
                      borderRadius: BorderRadius.circular(12),
                      child: Card(
                        elevation: 1.5,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(10),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                p['name']?.toString() ?? '',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold, fontSize: 13),
                              ),
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    price.toStringAsFixed(1),
                                    style: const TextStyle(
                                      color: Color(0xFF0D47A1),
                                      fontWeight: FontWeight.bold,
                                      fontSize: 14,
                                    ),
                                  ),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 6, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: stock > 5
                                          ? Colors.green.shade50
                                          : Colors.red.shade50,
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      'مخزون: ${stock.toInt()}',
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: stock > 5
                                            ? Colors.green.shade800
                                            : Colors.red.shade800,
                                      ),
                                    ),
                                  ),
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

  Widget _buildCartSection() {
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.all(12),
      child: Column(
        children: [
          // بيانات العميل
          Row(
            children: [
              Expanded(
                flex: 3,
                child: TextField(
                  controller: _customerNameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'اسم العميل',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 1,
                child: TextField(
                  controller: _discountCtrl,
                  keyboardType: TextInputType.number,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    labelText: 'خصم',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
            ],
          ),
          const Divider(height: 16),

          // قائمة أصناف الفاتورة
          Expanded(
            child: _cartItems.isEmpty
                ? const Center(
                    child: Text(
                      'السلة فارغة — اضغط على أي صنف لإضافته',
                      style: TextStyle(color: Colors.black45),
                    ),
                  )
                : ListView.separated(
                    itemCount: _cartItems.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (_, i) {
                      final item = _cartItems[i];
                      return ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          item['name']?.toString() ?? '',
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        subtitle: Text(
                            'السعر: ${item['price']} × ${item['qty']} = ${(item['subtotal'] as num).toStringAsFixed(1)}'),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              icon: const Icon(Icons.remove_circle_outline,
                                  color: Colors.red),
                              onPressed: () => _updateCartQty(i, -1),
                            ),
                            Text(
                              '${(item['qty'] as num).toInt()}',
                              style:
                                  const TextStyle(fontWeight: FontWeight.bold),
                            ),
                            IconButton(
                              icon: const Icon(Icons.add_circle_outline,
                                  color: Colors.green),
                              onPressed: () => _updateCartQty(i, 1),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
          const Divider(height: 12),

          // الإجمالي وأزرار التنفيذ
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text('الإجمالي الصافي:',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
              Text(
                _grandTotal.toStringAsFixed(2),
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 22,
                  color: Color(0xFF0D47A1),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              OutlinedButton.icon(
                onPressed: _holdCurrentCart,
                icon: const Icon(Icons.pause_rounded),
                label: const Text('تعليق'),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF1B5E20),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onPressed: _openCheckoutDialog,
                  icon: const Icon(Icons.credit_card_rounded),
                  label: const Text(
                    'الدفع (كاش / Visa / MasterCard)',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
