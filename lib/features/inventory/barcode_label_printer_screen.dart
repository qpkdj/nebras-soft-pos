import 'package:barcode_widget/barcode_widget.dart';
import 'package:flutter/material.dart';

import '../../core/constants/app_constants.dart';
import '../../core/database/database_helper.dart';
import '../../core/hardware/thermal_print_service.dart';

class BarcodeLabelPrinterScreen extends StatefulWidget {
  final Map<String, dynamic>? initialProduct;

  const BarcodeLabelPrinterScreen({
    super.key,
    this.initialProduct,
  });

  @override
  State<BarcodeLabelPrinterScreen> createState() =>
      _BarcodeLabelPrinterScreenState();
}

class _BarcodeLabelPrinterScreenState extends State<BarcodeLabelPrinterScreen> {
  final TextEditingController _nameCtrl = TextEditingController();
  final TextEditingController _barcodeCtrl = TextEditingController();
  final TextEditingController _priceCtrl = TextEditingController();
  final TextEditingController _copiesCtrl = TextEditingController(text: '1');

  List> _products = [];
  int? _selectedProductId;
  String _storeName = AppConstants.developerName;
  String _currency = 'ريال';
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _initData();
  }

  Future<void> _initData() async {
    final settings = await DatabaseHelper.instance.getSettingsMap();
    final products = await DatabaseHelper.instance.queryAllProducts();

    if (!mounted) return;
    setState(() {
      _storeName = (settings['store_name'] ?? AppConstants.developerName).trim();
      _currency = (settings['currency_symbol'] ?? 'ريال').trim();
      _products = products;
      _loading = false;
    });

    if (widget.initialProduct != null) {
      _applyProduct(widget.initialProduct!);
    } else if (_products.isNotEmpty) {
      _applyProduct(_products.first);
    } else {
      _barcodeCtrl.text = '${DateTime.now().millisecondsSinceEpoch}';
    }
  }

  void _applyProduct(Map<String, dynamic> p) {
    setState(() {
      _selectedProductId = p['id'] as int?;
      _nameCtrl.text = (p['name'] ?? '').toString();
      final code = (p['barcode'] ?? '').toString().trim();
      _barcodeCtrl.text =
          code.isEmpty ? '${DateTime.now().millisecondsSinceEpoch}' : code;
      _priceCtrl.text =
          ((p['sale_price'] as num?)?.toDouble() ?? 0.0).toStringAsFixed(1);
    });
  }

  Future<void> _printNow() async {
    final name = _nameCtrl.text.trim();
    final code = _barcodeCtrl.text.trim();
    final price = double.tryParse(_priceCtrl.text.trim()) ?? 0.0;
    final copies = int.tryParse(_copiesCtrl.text.trim()) ?? 1;

    if (name.isEmpty || code.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('يرجى إدخال اسم المنتج ورقم الباركود أولاً'),
        ),
      );
      return;
    }

    await ThermalPrintService.printBarcodeLabels(
      productName: name,
      barcode: code,
      price: price,
      copies: copies,
      currency: _currency,
    );
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _barcodeCtrl.dispose();
    _priceCtrl.dispose();
    _copiesCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final previewName =
        _nameCtrl.text.trim().isEmpty ? 'اسم المنتج' : _nameCtrl.text.trim();
    final previewCode =
        _barcodeCtrl.text.trim().isEmpty ? '1234567890' : _barcodeCtrl.text.trim();
    final previewPrice = double.tryParse(_priceCtrl.text.trim()) ?? 0.0;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: AppConstants.surfaceBg,
        appBar: AppBar(
          title: const Text('تصميم وطباعة ملصقات الباركود'),
          backgroundColor: const Color(0xFF334155),
          foregroundColor: Colors.white,
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 640),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // بطاقة المعاينة الحية للملصق (50mm × 30mm)
                        Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: const Color(0xFFCBD5E1)),
                          ),
                          child: Column(
                            children: [
                              const Text(
                                'معاينة ملصق الباركود (50mm × 30mm)',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: Colors.black54,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              const SizedBox(height: 12),
                              Container(
                                width: 250,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 10,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                    color: Colors.black87,
                                    width: 1.2,
                                  ),
                                  boxShadow: const [
                                    BoxShadow(
                                      color: Color(0x14000000),
                                      blurRadius: 6,
                                      offset: Offset(0, 3),
                                    ),
                                  ],
                                ),
                                child: Column(
                                  children: [
                                    Text(
                                      _storeName,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 11,
                                      ),
                                    ),
                                    Text(
                                      previewName,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(fontSize: 12),
                                    ),
                                    const SizedBox(height: 6),
                                    BarcodeWidget(
                                      barcode: Barcode.code128(),
                                      data: previewCode,
                                      width: 200,
                                      height: 52,
                                      style: const TextStyle(fontSize: 11),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      'السعر: ${previewPrice.toStringAsFixed(1)} $_currency',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 12.5,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),

                        // بيانات الملصق
                        Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (_products.isNotEmpty) ...[
                                DropdownButtonFormField<int?>(
                                  value: _selectedProductId,
                                  isExpanded: true,
                                  decoration: const InputDecoration(
                                    labelText: 'اختر منتجاً من المخزون',
                                    border: OutlineInputBorder(),
                                  ),
                                  items: _products
                                      .map(
                                        (p) => DropdownMenuItem<int?>(
                                          value: p['id'] as int,
                                          child:
                                              Text((p['name'] ?? '').toString()),
                                        ),
                                      )
                                      .toList(),
                                  onChanged: (id) {
                                    if (id == null) return;
                                    final found = _products
                                        .firstWhere((e) => e['id'] == id);
                                    _applyProduct(found);
                                  },
                                ),
                                const SizedBox(height: 12),
                              ],
                              TextField(
                                controller: _nameCtrl,
                                onChanged: (_) => setState(() {}),
                                decoration: const InputDecoration(
                                  labelText: 'اسم الصنف على الملصق',
                                  border: OutlineInputBorder(),
                                ),
                              ),
                              const SizedBox(height: 12),
                              Row(
                                children: [
                                  Expanded(
                                    child: TextField(
                                      controller: _barcodeCtrl,
                                      onChanged: (_) => setState(() {}),
                                      decoration: const InputDecoration(
                                        labelText: 'رقم الباركود (Code128)',
                                        border: OutlineInputBorder(),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  IconButton.filledTonal(
                                    tooltip: 'توليد رقم جديد',
                                    icon: const Icon(Icons.refresh_rounded),
                                    onPressed: () {
                                      setState(() {
                                        _barcodeCtrl.text =
                                            '${DateTime.now().millisecondsSinceEpoch}';
                                      });
                                    },
                                  ),
                                ],
                              ),
                              const SizedBox(height: 12),
                              Row(
                                children: [
                                  Expanded(
                                    child: TextField(
                                      controller: _priceCtrl,
                                      keyboardType:
                                          const TextInputType.numberWithOptions(
                                              decimal: true),
                                      onChanged: (_) => setState(() {}),
                                      decoration: InputDecoration(
                                        labelText: 'السعر ($_currency)',
                                        border: const OutlineInputBorder(),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: TextField(
                                      controller: _copiesCtrl,
                                      keyboardType: TextInputType.number,
                                      decoration: const InputDecoration(
                                        labelText: 'عدد الملصقات (النسخ)',
                                        border: OutlineInputBorder(),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 16),
                              FilledButton.icon(
                                style: FilledButton.styleFrom(
                                  backgroundColor: const Color(0xFF334155),
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 14),
                                ),
                                onPressed: _printNow,
                                icon: const Icon(Icons.print_rounded),
                                label: const Text(
                                  'طباعة ملصقات الباركود الآن',
                                  style: TextStyle(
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
                  ),
                ),
              ),
      ),
    );
  }
}
