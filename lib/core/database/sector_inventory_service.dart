import 'dart:convert';
import 'database_helper.dart';
import 'sector_and_activation_db.dart';

class SectorInventoryService {
  SectorInventoryService._();

  /// جلب جميع الأصناف مدمجة مع الحقول المخصصة للنشاط التجاري الحالي
  static Future<List>> getProductsWithSectorAttributes({
    String searchQuery = '',
  }) async {
    await SectorAndActivationDb.ensureTablesInitialized();
    final db = await DatabaseHelper.instance.database;

    final q = searchQuery.trim();
    final List> rows;

    if (q.isEmpty) {
      rows = await db.rawQuery('''
        SELECT p.*, psa.attributes_json, psa.sector_code AS attr_sector_code
        FROM products p
        LEFT JOIN product_sector_attributes psa ON psa.product_id = p.id
        ORDER BY p.id DESC
      ''');
    } else {
      final pattern = '%$q%';
      // البحث في اسم الصنف أو الباركود أو أي حقل مخصص داخل attributes_json (مثل OEM أو الاسم العلمي أو السيريال)
      rows = await db.rawQuery('''
        SELECT p.*, psa.attributes_json, psa.sector_code AS attr_sector_code
        FROM products p
        LEFT JOIN product_sector_attributes psa ON psa.product_id = p.id
        WHERE p.name LIKE ?
           OR IFNULL(p.barcode, '') LIKE ?
           OR IFNULL(psa.attributes_json, '') LIKE ?
        ORDER BY p.id DESC
      ''', [pattern, pattern, pattern]);
    }

    return rows.map((row) {
      final copy = Map<String, dynamic>.from(row);
      final rawJson = copy['attributes_json']?.toString();
      if (rawJson != null && rawJson.isNotEmpty) {
        try {
          copy['sector_attributes'] =
              Map<String, dynamic>.from(jsonDecode(rawJson) as Map);
        } catch (_) {
          copy['sector_attributes'] = <String, dynamic>{};
        }
      } else {
        copy['sector_attributes'] = <String, dynamic>{};
      }
      return copy;
    }).toList();
  }

  /// فحص صلاحية الصنف (خاص بقطاع الصيدليات والمستشفيات)
  /// يعيد: 'expired' إذا انتهت، 'near_expiry' إذا بقي أقل من 30 يوماً، أو null إذا سليم
  static String? checkExpiryStatus(Map<String, dynamic> attributes) {
    final rawDate = attributes['expiry_date']?.toString().trim();
    if (rawDate == null || rawDate.isEmpty) return null;

    final expiry = DateTime.tryParse(rawDate);
    if (expiry == null) return null;

    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final diffDays = expiry.difference(today).inDays;

    if (diffDays < 0) return 'expired';
    if (diffDays <= 30) return 'near_expiry';
    return null;
  }

  /// احتساب السعر المناسب في نقطة البيع (تجزئة أو جملة/موزع)
  static double resolveSellingPrice({
    required Map<String, dynamic> product,
    bool useWholesalePrice = false,
  }) {
    final basePrice =
        double.tryParse(product['sell_price']?.toString() ?? '') ??
            double.tryParse(product['price']?.toString() ?? '') ??
            0.0;

    if (!useWholesalePrice) return basePrice;

    final attrs =
        (product['sector_attributes'] as Map<String, dynamic>?) ?? {};
    final wholesale =
        double.tryParse(attrs['wholesale_price']?.toString() ?? '') ?? 0.0;

    return wholesale > 0 ? wholesale : basePrice;
  }

  /// تنسيق ملخص نصي قصير للخصائص لطباعته في الفاتورة الحرارية أو سلة المبيعات
  static String formatAttributesForReceipt(
    BusinessSector sector,
    Map<String, dynamic> attributes,
  ) {
    if (attributes.isEmpty) return '';
    final parts = <String>[];
    for (final field in sector.customFieldsSchema) {
      final key = field['key']!;
      final label = field['label']!.split('(').first.trim();
      final val = attributes[key]?.toString().trim() ?? '';
      if (val.isNotEmpty) {
        parts.add('$label: $val');
      }
    }
    return parts.join(' | ');
  }
}
