import 'package:flutter/material.dart';
import '../../../core/database/sector_and_activation_db.dart';
import '../../../core/database/sector_inventory_service.dart';

/// وحدة تحكم لحفظ وقراءة قيم الحقول المخصصة في شاشة إضافة/تعديل الصنف
class SectorFieldsController {
  final Map<String, TextEditingController> _controllers = {};
  BusinessSector activeSector = BusinessSector.retail;

  TextEditingController controllerFor(String key, [String initialValue = '']) {
    return _controllers.putIfAbsent(
      key,
      () => TextEditingController(text: initialValue),
    );
  }

  void loadValues(Map<String, dynamic> existingAttributes) {
    existingAttributes.forEach((key, value) {
      controllerFor(key).text = value?.toString() ?? '';
    });
  }

  Map<String, dynamic> collectValues() {
    final result = <String, dynamic>{};
    for (final field in activeSector.customFieldsSchema) {
      final key = field['key']!;
      final val = _controllers[key]?.text.trim() ?? '';
      if (val.isNotEmpty) {
        result[key] = val;
      }
    }
    return result;
  }

  Future<void> saveForProduct(int productId) async {
    final values = collectValues();
    await SectorAndActivationDb.saveProductAttributes(
      productId: productId,
      sector: activeSector,
      attributes: values,
    );
  }

  void dispose() {
    for (final c in _controllers.values) {
      c.dispose();
    }
    _controllers.clear();
  }
}

/// 1. قسم الحقول المخصصة الديناميكية داخل شاشة إضافة / تعديل الصنف (المخزون)
class SectorDynamicFieldsSection extends StatefulWidget {
  final SectorFieldsController controller;
  final int? editingProductId;

  const SectorDynamicFieldsSection({
    super.key,
    required this.controller,
    this.editingProductId,
  });

  @override
  State<SectorDynamicFieldsSection> createState() =>
      _SectorDynamicFieldsSectionState();
}

class _SectorDynamicFieldsSectionState
    extends State<SectorDynamicFieldsSection> {
  bool _loading = true;
  BusinessSector _sector = BusinessSector.retail;

  @override
  void initState() {
    super.initState();
    _initSectorAndData();
  }

  Future<void> _initSectorAndData() async {
    final sector = await SectorAndActivationDb.getActiveSector();
    widget.controller.activeSector = sector;

    if (widget.editingProductId != null) {
      final existing = await SectorAndActivationDb.getProductAttributes(
        widget.editingProductId!,
      );
      widget.controller.loadValues(existing);
    }

    if (mounted) {
      setState(() {
        _sector = sector;
        _loading = false;
      });
    }
  }

  Future<void> _pickDate(TextEditingController ctrl) async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime.tryParse(ctrl.text) ?? now.add(const Duration(days: 180)),
      firstDate: DateTime(now.year - 2),
      lastDate: DateTime(now.year + 15),
    );
    if (picked != null) {
      final formatted =
          '${picked.year}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}';
      setState(() => ctrl.text = formatted);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 12),
        child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
      );
    }

    final fields = _sector.customFieldsSchema;

    return Container(
      margin: const EdgeInsets.symmetric(vertical: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.blue.shade50.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.blue.shade200),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(_sectorIcon(_sector), color: const Color(0xFF0D47A1), size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'مواصفات النشاط: ${_sector.arabicTitle}',
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                    color: Color(0xFF0D47A1),
                  ),
                ),
              ),
            ],
          ),
          const Divider(height: 18),
          ...fields.map((field) {
            final key = field['key']!;
            final label = field['label']!;
            final ctrl = widget.controller.controllerFor(key);

            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _buildFieldInput(key, label, ctrl),
            );
          }),
        ],
      ),
    );
  }

  Widget _buildFieldInput(
    String key,
    String label,
    TextEditingController ctrl,
  ) {
    // حقل تاريخ انتهاء الصلاحية (للصيدليات)
    if (key == 'expiry_date') {
      return TextFormField(
        controller: ctrl,
        readOnly: true,
        onTap: () => _pickDate(ctrl),
        decoration: InputDecoration(
          labelText: label,
          hintText: 'YYYY-MM-DD',
          prefixIcon: const Icon(Icons.event_available_rounded),
          suffixIcon: IconButton(
            icon: const Icon(Icons.calendar_month),
            onPressed: () => _pickDate(ctrl),
          ),
          border: const OutlineInputBorder(),
          filled: true,
          fillColor: Colors.white,
        ),
      );
    }

    // حقول القوائم الجاهزة
    final List<String>? presetOptions = _getPresetOptions(key);
    if (presetOptions != null) {
      final currentVal = presetOptions.contains(ctrl.text) ? ctrl.text : null;
      return DropdownButtonFormField<String>(
        value: currentVal,
        decoration: InputDecoration(
          labelText: label,
          prefixIcon: const Icon(Icons.list_alt_rounded),
          border: const OutlineInputBorder(),
          filled: true,
          fillColor: Colors.white,
        ),
        items: presetOptions
            .map((opt) => DropdownMenuItem(value: opt, child: Text(opt)))
            .toList(),
        onChanged: (val) {
          if (val != null) setState(() => ctrl.text = val);
        },
      );
    }

    // حقول رقمية
    final isNumeric = key == 'wholesale_price' ||
        key == 'min_stock_alert' ||
        key == 'tax_rate' ||
        key == 'warranty_months';

    return TextFormField(
      controller: ctrl,
      keyboardType: isNumeric
          ? const TextInputType.numberWithOptions(decimal: true)
          : TextInputType.text,
      decoration: InputDecoration(
        labelText: label,
        prefixIcon: Icon(_fieldIcon(key)),
        border: const OutlineInputBorder(),
        filled: true,
        fillColor: Colors.white,
      ),
    );
  }

  List<String>? _getPresetOptions(String key) {
    switch (key) {
      case 'unit_type':
        return ['حبة / قطعة', 'كرتون', 'درزن', 'باكت', 'كيلو', 'متر'];
      case 'requires_prescription':
        return ['لا (صرف مباشر)', 'نعم (يتطلب وصفة طبية)'];
      case 'part_condition':
        return ['جديد أصلي (وكالة)', 'جديد تجاري / بديل', 'مستخدم / تشليح'];
      default:
        return null;
    }
  }

  IconData _sectorIcon(BusinessSector s) {
    switch (s) {
      case BusinessSector.retail:
        return Icons.storefront_rounded;
      case BusinessSector.medical:
        return Icons.local_pharmacy_rounded;
      case BusinessSector.spareParts:
        return Icons.build_circle_rounded;
      case BusinessSector.homeAppliances:
        return Icons.kitchen_rounded;
    }
  }

  IconData _fieldIcon(String key) {
    switch (key) {
      case 'oem_number':
      case 'model_number':
      case 'serial_imei':
        return Icons.qr_code_rounded;
      case 'scientific_name':
        return Icons.science_rounded;
      case 'batch_number':
        return Icons.confirmation_number_rounded;
      case 'wholesale_price':
        return Icons.sell_rounded;
      case 'shelf_location':
        return Icons.shelves;
      case 'warranty_months':
        return Icons.verified_rounded;
      default:
        return Icons.tune_rounded;
    }
  }
}

/// 2. شارات عرض خصائص الصنف وتنبيه الصلاحية في بطاقات المخزون ونقطة البيع (POS)
class SectorAttributesBadges extends StatelessWidget {
  final Map<String, dynamic> attributes;
  final BusinessSector sector;

  const SectorAttributesBadges({
    super.key,
    required this.attributes,
    required this.sector,
  });

  @override
  Widget build(BuildContext context) {
    if (attributes.isEmpty) return const SizedBox.shrink();

    final expiryStatus = SectorInventoryService.checkExpiryStatus(attributes);
    final chips = <Widget>[];

    if (expiryStatus == 'expired') {
      chips.add(_badge('منتهي الصلاحية!', Colors.red.shade700, Colors.red.shade50));
    } else if (expiryStatus == 'near_expiry') {
      chips.add(_badge('قرب الانتهاء', Colors.orange.shade800, Colors.orange.shade50));
    }

    for (final field in sector.customFieldsSchema) {
      final key = field['key']!;
      final shortLabel = field['label']!.split('(').first.trim();
      final val = attributes[key]?.toString().trim() ?? '';
      if (val.isNotEmpty) {
        chips.add(
          _badge('$shortLabel: $val', Colors.blueGrey.shade800, Colors.grey.shade100),
        );
      }
    }

    if (chips.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Wrap(
        spacing: 6,
        runSpacing: 4,
        children: chips,
      ),
    );
  }

  Widget _badge(String text, Color textColor, Color bgColor) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: textColor.withValues(alpha: 0.3)),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: textColor,
        ),
      ),
    );
  }
}
