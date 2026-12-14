import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';

import '../../core/accounting/services/accounting_engine.dart';
import '../../core/constants/app_constants.dart';
import '../../core/database/database_helper.dart';
import '../../core/hardware/barcode_scanner_screen.dart';
import '../../core/hardware/thermal_print_service.dart';
import '../../supabase_sync.dart';

class _CartLine {
  final int productId;
  final String name;
  final String barcode;
  final double costPrice;
  final double retailPrice;
  final double wholesalePrice;
  final double specialPrice;
  double unitPrice;
  double quantity;

  _CartLine({
    required this.productId,
    required this.name,
    required this.barcode,
    required this.costPrice,
    required this.retailPrice,
    required this.wholesalePrice,
    required this.specialPrice,
    required this.unitPrice,
    this.quantity = 1.0,
  });

  double get lineTotal => unitPrice * quantity;
}

class PosScreen extends StatefulWidget {
  const PosScreen({super.key});

  @override
  State<PosScreen> createState() => _PosScreenState();
}

class _PosScreenState extends State<PosScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  final TextEditingController _discountCtrl = TextEditingController(text: '0');
  final TextEditingController _paidCtrl = TextEditingController();
  final TextEditingController _notesCtrl = TextEditingController();

  List> _allProducts = [];
  List> _categories = [];
  List> _customers = [];
  List> _wallets = [];

  final List<_CartLine> _cart = [];

  int? _selectedCategoryId;
  int? _selectedCustomerId;
  String _selectedCustomerName = 'عميل نقدي';
  String _priceTier = 'retail'; // retail, wholesale, special
  String _paymentChannel = 'cash'; // cash, wallet
  int? _selectedWalletId;
  bool _autoPrint = true;
  bool _loading = true;
  bool _saving = false;
  String _currency = 'ريال';

  @override
  void initState() {
    super.initState();
    _loadInitialData();
  }

  Future<void> _loadInitialData() async {
    setState(() => _loading = true);
    final settings = await DatabaseHelper.instance.getSettingsMap();
    final products = await DatabaseHelper.instance.queryAllProducts();
    final categories = await DatabaseHelper.instance.queryAllCategories();
    final customers =
        await DatabaseHelper.instance.queryContacts(type: 'customer');
    final wallets = await DatabaseHelper.instance.queryWallets();

    if (!mounted) return;
    setState(() {
      _currency = (settings['currency_symbol'] ?? 'ريال').trim();
      _allProducts = products;
      _categories = categories;
      _customers = customers;
      _wallets = wallets;
      if (_wallets.isNotEmpty) {
        _selectedWalletId = _wallets.first['id'] as int?;
      }
      _loading = false;
    });
  }

  double get _subtotal =>
      _cart.fold<double>(0.0, (sum, item) => sum + item.lineTotal);

  double get _discount =>
      (double.tryParse(_discountCtrl.text.trim()) ?? 0.0).clamp(0.0, _subtotal);

  double get _netTotal => (_subtotal - _discount).clamp(0.0, double.infinity);

  double _resolvePriceForTier(Map<String, dynamic> p) {
    final retail = (p['sale_price'] as num?)?.toDouble() ?? 0.0;
    final wholesale = (p['wholesale_price'] as num?)?.toDouble() ?? 0.0;
    final special = (p['special_price'] as num?)?.toDouble() ?? 0.0;

    if (_priceTier == 'wholesale' && wholesale > 0) return wholesale;
    if (_priceTier == 'special' && special > 0) return special;
    return retail;
  }

  void _applyTierToCart(String tier) {
    setState(() {
      _priceTier = tier;
      for (final line in _cart) {
        if (tier == 'wholesale' && line.wholesalePrice > 0) {
          line.unitPrice = line.wholesalePrice;
        } else if (tier == 'special' && line.specialPrice > 0) {
          line.unitPrice = line.specialPrice;
        } else {
          line.unitPrice = line.retailPrice;
        }
      }
      _syncPaidFieldWithTotal();
    });
  }

  void _syncPaidFieldWithTotal() {
    _paidCtrl.text = _netTotal.toStringAsFixed(0);
  }

  void _addProductToCart(Map<String, dynamic> product) {
    final id = product['id'] as int;
    final stock = (product['stock_quantity'] as num?)?.toDouble() ?? 0.0;
    final existingIdx = _cart.indexWhere((e) => e.productId == id);

    if (existingIdx >= 0) {
      final line = _cart[existingIdx];
      if (line.quantity + 1 > stock) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('تنبيه: الكمية المتوفرة بالمخزن (${stock.toInt()}) فقط'),
            duration: const Duration(milliseconds: 1100),
          ),
        );
      }
      setState(() {
        line.quantity += 1;
        _syncPaidFieldWithTotal();
      });
      return;
    }

    if (stock <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('تنبيه: رصيد "${product['name']}" في المخزن صفر!'),
          duration: const Duration(milliseconds: 1100),
        ),
      );
    }

    final retail = (product['sale_price'] as num?)?.toDouble() ?? 0.0;
    final wholesale = (product['wholesale_price'] as num?)?.toDouble() ?? 0.0;
    final special = (product['special_price'] as num?)?.toDouble() ?? 0.0;
    final cost = (product['purchase_price'] as num?)?.toDouble() ?? 0.0;

    setState(() {
      _cart.add(
        _CartLine(
          productId: id,
          name: (product['name'] ?? '').toString(),
          barcode: (product['barcode'] ?? '').toString(),
          costPrice: cost,
          retailPrice: retail,
          wholesalePrice: wholesale,
          specialPrice: special,
          unitPrice: _resolvePriceForTier(product),
          quantity: 1.0,
        ),
      );
      _syncPaidFieldWithTotal();
    });
  }

  Future<void> _scanBarcodeAndAdd() async {
    final code = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => const BarcodeScannerScreen(title: 'إضافة صنف بالباركود'),
      ),
    );
    if (code == null || code.trim().isEmpty || !mounted) return;

    final product =
        await DatabaseHelper.instance.findProductByBarcode(code.trim());
    if (!mounted) return;

    if (product == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('لم أجد منتجاً بالباركود: $code')),
      );
      return;
    }
    _addProductToCart(product);
  }

  void _handleSearchSubmit(String value) {
    final q = value.trim();
    if (q.isEmpty) return;

    // إذا كان المدخل يطابق باركود منتج تماماً (قارئ USB) يضاف للسلة فوراً
    final exactBarcode = _allProducts.where(
      (p) => (p['barcode'] ?? '').toString().trim() == q,
    );
    if (exactBarcode.isNotEmpty) {
      _addProductToCart(exactBarcode.first);
      _searchCtrl.clear();
      setState(() {});
    }
  }

  Future<void> _editCartLineDialog(_CartLine line) async {
    final qtyCtrl = TextEditingController(
      text: line.quantity == line.quantity.roundToDouble()
          ? line.quantity.toInt().toString()
          : line.quantity.toString(),
    );
    final priceCtrl =
        TextEditingController(text: line.unitPrice.toStringAsFixed(1));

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
                  labelText: 'الكمية',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: priceCtrl,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  labelText: 'سعر الوحدة ($_currency)',
                  border: const OutlineInputBorder(),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () {
                setState(() {
                  _cart.remove(line);
                  _syncPaidFieldWithTotal();
                });
                Navigator.of(ctx).pop();
              },
              child: const Text('حذف الصنف',
                  style: TextStyle(color: AppConstants.dangerRed)),
            ),
            FilledButton(
              onPressed: () {
                final newQty = double.tryParse(qtyCtrl.text.trim()) ?? 0.0;
                final newPrice =
                    double.tryParse(priceCtrl.text.trim()) ?? line.unitPrice;
                setState(() {
                  if (newQty <= 0) {
                    _cart.remove(line);
                  } else {
                    line.quantity = newQty;
                    line.unitPrice = newPrice < 0 ? 0 : newPrice;
                  }
                  _syncPaidFieldWithTotal();
                });
                Navigator.of(ctx).pop();
              },
              child: const Text('تطبيق'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _completeSale() async {
    if (_cart.isEmpty || _saving) return;

    final total = _netTotal;
    final paidInput = double.tryParse(_paidCtrl.text.trim());
    final paid = (paidInput ?? total).clamp(0.0, total);
    final remaining = (total - paid).clamp(0.0, total);

    if (remaining > 0.01 && _selectedCustomerId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('يرجى اختيار عميل محدد عند البيع الآجل أو الجزئي'),
          backgroundColor: AppConstants.warningAmber,
        ),
      );
      return;
    }

    setState(() => _saving = true);
    try {
      final now = DateTime.now();
      final invNumber =
          'SAL-${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}-'
          '${now.hour.toString().padLeft(2, '0')}${now.minute.toString().padLeft(2, '0')}${now.second.toString().padLeft(2, '0')}';

      final paymentMethod = remaining <= 0.01
          ? (_paymentChannel == 'wallet' ? 'wallet' : 'cash')
          : (paid > 0 ? 'partial' : 'credit');

      double totalCogs = 0.0;
      final itemMaps = _cart.map((line) {
        totalCogs += line.costPrice * line.quantity;
        return <String, dynamic>{
          'product_id': line.productId,
          'product_name': line.name,
          'quantity': line.quantity,
          'unit_price': line.unitPrice,
          'cost_price': line.costPrice,
          'total': line.lineTotal,
        };
      }).toList();

      final invoiceId = await DatabaseHelper.instance.createInvoiceWithItems(
        invoiceData: {
          'invoice_number': invNumber,
          'type': 'sale',
          'contact_id': _selectedCustomerId,
          'contact_name': _selectedCustomerName,
          'subtotal': _subtotal,
          'discount': _discount,
          'tax': 0.0,
          'total': total,
          'paid': paid,
          'remaining': remaining,
          'payment_method': paymentMethod,
          'payment_channel': _paymentChannel,
          'notes': _notesCtrl.text.trim(),
          'created_at': now.toIso8601String(),
        },
        items: itemMaps,
      );

      // ترحيل القيد المحاسبي المزدوج للفاتورة
      await AccountingEngine.instance.postSaleInvoiceEntry(
        invoiceId: invoiceId,
        invoiceNumber: invNumber,
        totalAmount: total,
        paidAmount: paid,
        remainingAmount: remaining,
        totalCostOfGoods: totalCogs,
        paymentChannel: _paymentChannel,
        customerName: _selectedCustomerName,
      );

      // مزامنة سحابية في الخلفية
      unawaited(SupabaseSyncService.pushInventorySnapshot());
      unawaited(SupabaseSyncService.pushInvoicesSnapshot());
      unawaited(SupabaseSyncService.pushCashTransactionsSnapshot());
      if (_selectedCustomerId != null && remaining > 0) {
        unawaited(SupabaseSyncService.pushContactsSnapshot());
      }

      if (_autoPrint) {
        await ThermalPrintService.printInvoiceById(invoiceId);
      }

      if (!mounted) return;
      setState(() {
        _cart.clear();
        _discountCtrl.text = '0';
        _paidCtrl.clear();
        _notesCtrl.clear();
        _selectedCustomerId = null;
        _selectedCustomerName = 'عميل نقدي';
        _saving = false;
      });
      await _loadInitialData();

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('تم حفظ الفاتورة ($invNumber) بنجاح'),
          backgroundColor: AppConstants.successGreen,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('تعذر حفظ الفاتورة: $e'),
          backgroundColor: AppConstants.dangerRed,
        ),
      );
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _discountCtrl.dispose();
    _paidCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final query = _searchCtrl.text.trim().toLowerCase();
    final filteredProducts = _allProducts.where((p) {
      final matchesCat = _selectedCategoryId == null ||
          p['category_id'] == _selectedCategoryId;
      if (!matchesCat) return false;
      if (query.isEmpty) return true;
      final name = (p['name'] ?? '').toString().toLowerCase();
      final barcode = (p['barcode'] ?? '').toString().toLowerCase();
      return name.contains(query) || barcode.contains(query);
    }).toList();

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: AppConstants.surfaceBg,
        appBar: AppBar(
          title: const Text('نقطة البيع (POS)'),
          backgroundColor: AppConstants.primaryBlue,
          foregroundColor: Colors.white,
          actions: [
            IconButton(
              tooltip: 'مسح باركود بالكاميرا',
              icon: const Icon(Icons.qr_code_scanner_rounded),
              onPressed: _scanBarcodeAndAdd,
            ),
            IconButton(
              tooltip: 'إفراغ السلة',
              icon: const Icon(Icons.delete_sweep_outlined),
              onPressed: _cart.isEmpty
                  ? null
                  : () {
                      setState(() {
                        _cart.clear();
                        _paidCtrl.clear();
                      });
                    },
            ),
          ],
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : LayoutBuilder(
                builder: (context, constraints) {
                  final isDesktop = constraints.maxWidth >= 900;
                  if (isDesktop) {
                    return Row(
                      children: [
                        Expanded(
                          flex: 6,
                          child: _buildProductsCatalogPane(filteredProducts),
                        ),
                        const VerticalDivider(width: 1),
                        Expanded(
                          flex: 5,
                          child: _buildCartAndCheckoutPane(),
                        ),
                      ],
                    );
                  }
                  return DefaultTabController(
                    length: 2,
                    child: Column(
                      children: [
                        Container(
                          color: Colors.white,
                          child: TabBar(
                            labelColor: AppConstants.primaryBlue,
                            indicatorColor: AppConstants.primaryBlue,
                            tabs: [
                              const Tab(
                                icon: Icon(Icons.grid_view_rounded),
                                text: 'الأصناف',
                              ),
                              Tab(
                                icon: Badge(
                                  label: Text('${_cart.length}'),
                                  isLabelVisible: _cart.isNotEmpty,
                                  child: const Icon(Icons.shopping_cart_outlined),
                                ),
                                text: 'السلة والدفع (${_netTotal.toStringAsFixed(0)})',
                              ),
                            ],
                          ),
                        ),
                        Expanded(
                          child: TabBarView(
                            children: [
                              _buildProductsCatalogPane(filteredProducts),
                              _buildCartAndCheckoutPane(),
                            ],
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
      ),
    );
  }

  Widget _buildProductsCatalogPane(List> products) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _searchCtrl,
                  onChanged: (_) => setState(() {}),
                  onSubmitted: _handleSearchSubmit,
                  decoration: InputDecoration(
                    hintText: 'ابحث بالاسم أو امسح الباركود...',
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
              const SizedBox(width: 8),
              FilledButton.tonalIcon(
                onPressed: _scanBarcodeAndAdd,
                icon: const Icon(Icons.qr_code_scanner, size: 20),
                label: const Text('باركود'),
              ),
            ],
          ),
        ),
        // شريط التصنيفات وفئة السعر
        SizedBox(
          height: 44,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            children: [
              Padding(
                padding: const EdgeInsets.only(left: 6),
                child: ChoiceChip(
                  label: const Text('الكل'),
                  selected: _selectedCategoryId == null,
                  onSelected: (_) => setState(() => _selectedCategoryId = null),
                ),
              ),
              ..._categories.map((c) {
                final catId = c['id'] as int;
                return Padding(
                  padding: const EdgeInsets.only(left: 6),
                  child: ChoiceChip(
                    label: Text((c['name'] ?? '').toString()),
                    selected: _selectedCategoryId == catId,
                    onSelected: (_) =>
                        setState(() => _selectedCategoryId = catId),
                  ),
                );
              }),
            ],
          ),
        ),
        Expanded(
          child: products.isEmpty
              ? const Center(
                  child: Text('لا توجد أصناف مطابقة للبحث'),
                )
              : GridView.builder(
                  padding: const EdgeInsets.all(12),
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 200,
                    mainAxisSpacing: 10,
                    crossAxisSpacing: 10,
                    childAspectRatio: 1.15,
                  ),
                  itemCount: products.length,
                  itemBuilder: (_, idx) {
                    final p = products[idx];
                    final price = _resolvePriceForTier(p);
                    final stock =
                        (p['stock_quantity'] as num?)?.toDouble() ?? 0.0;
                    final outOfStock = stock <= 0;

                    return Material(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(14),
                      elevation: 1,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: () => _addProductToCart(p),
                        child: Padding(
                          padding: const EdgeInsets.all(10),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                (p['name'] ?? '').toString(),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13.5,
                                ),
                              ),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${price.toStringAsFixed(1)} $_currency',
                                    style: const TextStyle(
                                      color: AppConstants.primaryBlue,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 14,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    'المتوفر: ${stock.toInt()}',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: outOfStock
                                          ? AppConstants.dangerRed
                                          : AppConstants.accentTeal,
                                      fontWeight: FontWeight.w600,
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

  Widget _buildCartAndCheckoutPane() {
    Map<String, dynamic>? activeWallet;
    if (_paymentChannel == 'wallet' && _wallets.isNotEmpty) {
      activeWallet = _wallets.firstWhere(
        (w) => w['id'] == _selectedWalletId,
        orElse: () => _wallets.first,
      );
    }

    return Container(
      color: Colors.white,
      child: Column(
        children: [
          // شريط اختيار العميل وفئة السعر
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
            child: Row(
              children: [
                Expanded(
                  flex: 3,
                  child: DropdownButtonFormField<int?>(
                    value: _selectedCustomerId,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'العميل',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                    items: [
                      const DropdownMenuItem<int?>(
                        value: null,
                        child: Text('عميل نقدي'),
                      ),
                      ..._customers.map(
                        (c) => DropdownMenuItem<int?>(
                          value: c['id'] as int,
                          child: Text((c['name'] ?? '').toString()),
                        ),
                      ),
                    ],
                    onChanged: (val) {
                      setState(() {
                        _selectedCustomerId = val;
                        if (val == null) {
                          _selectedCustomerName = 'عميل نقدي';
                        } else {
                          final found =
                              _customers.firstWhere((c) => c['id'] == val);
                          _selectedCustomerName =
                              (found['name'] ?? 'عميل').toString();
                        }
                      });
                    },
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 2,
                  child: DropdownButtonFormField<String>(
                    value: _priceTier,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'التسعيرة',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                    items: const [
                      DropdownMenuItem(value: 'retail', child: Text('تجزئة')),
                      DropdownMenuItem(value: 'wholesale', child: Text('جملة')),
                      DropdownMenuItem(value: 'special', child: Text('خاص')),
                    ],
                    onChanged: (val) {
                      if (val != null) _applyTierToCart(val);
                    },
                  ),
                ),
              ],
            ),
          ),

          // قائمة أصناف السلة
          Expanded(
            child: _cart.isEmpty
                ? const Center(
                    child: Text(
                      'السلة فارغة — اختر أصنافاً للبدء',
                      style: TextStyle(color: Colors.black54),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    itemCount: _cart.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (_, idx) {
                      final line = _cart[idx];
                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        onTap: () => _editCartLineDialog(line),
                        title: Text(
                          line.name,
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 13.5,
                          ),
                        ),
                        subtitle: Text(
                          '${line.unitPrice.toStringAsFixed(1)} × ${line.quantity == line.quantity.roundToDouble() ? line.quantity.toInt() : line.quantity} = ${line.lineTotal.toStringAsFixed(1)} $_currency',
                          style: const TextStyle(fontSize: 12),
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              icon: const Icon(Icons.remove_circle_outline,
                                  color: AppConstants.dangerRed, size: 21),
                              onPressed: () {
                                setState(() {
                                  if (line.quantity > 1) {
                                    line.quantity -= 1;
                                  } else {
                                    _cart.removeAt(idx);
                                  }
                                  _syncPaidFieldWithTotal();
                                });
                              },
                            ),
                            Text(
                              line.quantity == line.quantity.roundToDouble()
                                  ? line.quantity.toInt().toString()
                                  : line.quantity.toStringAsFixed(1),
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 14,
                              ),
                            ),
                            IconButton(
                              icon: const Icon(Icons.add_circle_outline,
                                  color: AppConstants.primaryBlue, size: 21),
                              onPressed: () {
                                setState(() {
                                  line.quantity += 1;
                                  _syncPaidFieldWithTotal();
                                });
                              },
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),

          // قسم الدفع والإجماليات
          Container(
            padding: const EdgeInsets.all(12),
            decoration: const BoxDecoration(
              color: Color(0xFFF8FAFC),
              border: Border(top: BorderSide(color: Color(0xFFE2E8F0))),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: SegmentedButton<String>(
                        segments: const [
                          ButtonSegment(
                            value: 'cash',
                            label: Text('نقدي (كاش)'),
                            icon: Icon(Icons.payments_outlined, size: 17),
                          ),
                          ButtonSegment(
                            value: 'wallet',
                            label: Text('محفظة / QR'),
                            icon: Icon(Icons.qr_code_2, size: 17),
                          ),
                        ],
                        selected: {_paymentChannel},
                        onSelectionChanged: (set) {
                          setState(() => _paymentChannel = set.first);
                        },
                      ),
                    ),
                  ],
                ),
                if (_paymentChannel == 'wallet' && activeWallet != null) ...[
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: AppConstants.accentTeal),
                    ),
                    child: Row(
                      children: [
                        if ((activeWallet['qr_image_path'] ?? '')
                                .toString()
                                .isNotEmpty &&
                            File(activeWallet['qr_image_path'].toString())
                                .existsSync())
                          ClipRRect(
                            borderRadius: BorderRadius.circular(6),
                            child: Image.file(
                              File(activeWallet['qr_image_path'].toString()),
                              width: 56,
                              height: 56,
                              fit: BoxFit.cover,
                            ),
                          )
                        else
                          const Icon(Icons.qr_code_2,
                              size: 44, color: AppConstants.accentTeal),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                (activeWallet['name'] ?? 'محفظة إلكترونية')
                                    .toString(),
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13,
                                ),
                              ),
                              if ((activeWallet['account_number'] ?? '')
                                  .toString()
                                  .isNotEmpty)
                                Text(
                                  'رقم الحساب/النقطة: ${activeWallet['account_number']}',
                                  style: const TextStyle(fontSize: 12),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _discountCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        onChanged: (_) {
                          setState(() => _syncPaidFieldWithTotal());
                        },
                        decoration: const InputDecoration(
                          labelText: 'الخصم',
                          isDense: true,
                          filled: true,
                          fillColor: Colors.white,
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _paidCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        onChanged: (_) => setState(() {}),
                        decoration: const InputDecoration(
                          labelText: 'المدفوع الآن',
                          isDense: true,
                          filled: true,
                          fillColor: Colors.white,
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        Checkbox(
                          value: _autoPrint,
                          onChanged: (v) =>
                              setState(() => _autoPrint = v ?? true),
                        ),
                        const Text('طباعة تلقائية',
                            style: TextStyle(fontSize: 12.5)),
                      ],
                    ),
                    Text(
                      'الصافي: ${_netTotal.toStringAsFixed(2)} $_currency',
                      style: const TextStyle(
                        fontSize: 16.5,
                        fontWeight: FontWeight.bold,
                        color: AppConstants.primaryBlue,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: AppConstants.successGreen,
                    padding: const EdgeInsets.symmetric(vertical: 13),
                  ),
                  onPressed: (_cart.isEmpty || _saving) ? null : _completeSale,
                  icon: _saving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.check_circle_outline),
                  label: Text(
                    _saving ? 'جاري الحفظ...' : 'إتمام البيع وحفظ الفاتورة',
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
