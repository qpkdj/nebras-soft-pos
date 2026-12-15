import 'dart:convert';
import 'dart:io';
import 'package:sqflite/sqflite.dart';
import 'database_helper.dart';

enum BusinessSector {
  retail,
  medical,
  spareParts,
  homeAppliances,
}

extension BusinessSectorExt on BusinessSector {
  String get code {
    switch (this) {
      case BusinessSector.retail:
        return 'retail';
      case BusinessSector.medical:
        return 'medical';
      case BusinessSector.spareParts:
        return 'spare_parts';
      case BusinessSector.homeAppliances:
        return 'home_appliances';
    }
  }

  String get arabicTitle {
    switch (this) {
      case BusinessSector.retail:
        return 'المحلات التجارية والسوبرماركت';
      case BusinessSector.medical:
        return 'المستشفيات / العيادات / الصيدليات';
      case BusinessSector.spareParts:
        return 'محلات قطع الغيار';
      case BusinessSector.homeAppliances:
        return 'الأدوات المنزلية والكهربائيات';
    }
  }

  List> get customFieldsSchema {
    switch (this) {
      case BusinessSector.retail:
        return [
          {'key': 'unit_type', 'label': 'وحدة البيع (حبة / كرتون / درزن)'},
          {'key': 'wholesale_price', 'label': 'سعر الجملة'},
          {'key': 'min_stock_alert', 'label': 'حد التنبيه للنواقص'},
          {'key': 'tax_rate', 'label': 'نسبة الضريبة %'},
        ];
      case BusinessSector.medical:
        return [
          {'key': 'scientific_name', 'label': 'الاسم العلمي / المادة الفعالة'},
          {'key': 'batch_number', 'label': 'رقم التشغيلة (Batch No)'},
          {'key': 'expiry_date', 'label': 'تاريخ انتهاء الصلاحية'},
          {'key': 'dosage_form', 'label': 'الجرعة / الشكل الدوائي'},
          {'key': 'requires_prescription', 'label': 'يتطلب وصفة طبية (نعم/لا)'},
        ];
      case BusinessSector.spareParts:
        return [
          {'key': 'oem_number', 'label': 'رقم القطعة الأصلي (OEM)'},
          {'key': 'compatible_models', 'label': 'الموديلات / المركبات المتوافقة'},
          {'key': 'brand_origin', 'label': 'الماركة وبلد المنشأ'},
          {'key': 'part_condition', 'label': 'حالة القطعة (جديد / وكالة / مستخدم)'},
          {'key': 'shelf_location', 'label': 'رقم الرف / الممر'},
        ];
      case BusinessSector.homeAppliances:
        return [
          {'key': 'model_number', 'label': 'رقم الموديل'},
          {'key': 'serial_imei', 'label': 'الرقم التسلسلي للقطعة (S/N)'},
          {'key': 'warranty_months', 'label': 'مدة الضمان (بالأشهر)'},
          {'key': 'color_size', 'label': 'اللون / المقاس / السعة'},
          {'key': 'power_specs', 'label': 'القدرة الكهربائية / المواصفات'},
        ];
    }
  }

  static BusinessSector fromCode(String code) {
    return BusinessSector.values.firstWhere(
      (e) => e.code == code,
      orElse: () => BusinessSector.retail,
    );
  }
}

class SectorAndActivationDb {
  SectorAndActivationDb._();

  /// توليد بصمة فريدة للجهاز (Windows / Android) بدون مكتبات خارجية
  static Future<String> getDeviceHardwareId() async {
    final raw = utf8.encode(
      '${Platform.operatingSystem}_${Platform.localHostname}_${Platform.numberOfProcessors}',
    );
    int h1 = 0x811c9dc5;
    int h2 = 0x1b873593;
    for (final b in raw) {
      h1 = ((h1 ^ b) * 0x01000193) & 0xFFFFFFFF;
      h2 = ((h2 + b) * 0x85ebca6b) & 0xFFFFFFFF;
    }
    final hex =
        '${h1.toRadixString(16).padLeft(8, '0')}${h2.toRadixString(16).padLeft(8, '0')}'
            .toUpperCase();
    return 'NBR-${hex.substring(0, 4)}-${hex.substring(4, 8)}-${hex.substring(8, 12)}';
  }

  /// إنشاء الجداول الإضافية للقطاعات وطابور المزامنة عند انقطاع الإنترنت
  static Future<void> ensureTablesInitialized() async {
    final db = await DatabaseHelper.instance.database;

    await db.execute('''
      CREATE TABLE IF NOT EXISTS sync_queue (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        operation_type TEXT NOT NULL,
        payload_json TEXT NOT NULL,
        status TEXT DEFAULT 'pending',
        retry_count INTEGER DEFAULT 0,
        last_error TEXT,
        created_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS product_sector_attributes (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        product_id INTEGER UNIQUE NOT NULL,
        sector_code TEXT NOT NULL,
        attributes_json TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');
  }

  /// تطبيق وتخصيص قاعدة البيانات حسب النشاط التجاري المختار
  static Future<void> applySectorConfiguration(BusinessSector sector) async {
    await ensureTablesInitialized();
    final db = await DatabaseHelper.instance.database;

    final entries = <String, String>{
      'active_sector': sector.code,
      'active_sector_title': sector.arabicTitle,
      'sector_fields_json': jsonEncode(sector.customFieldsSchema),
    };

    for (final entry in entries.entries) {
      await db.insert(
        'settings',
        {'key': entry.key, 'value': entry.value},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
  }

  /// جلب النشاط التجاري المفعل حالياً في النظام
  static Future<BusinessSector> getActiveSector() async {
    final db = await DatabaseHelper.instance.database;
    final rows = await db.query(
      'settings',
      where: 'key = ?',
      whereArgs: ['active_sector'],
      limit: 1,
    );
    if (rows.isEmpty) return BusinessSector.retail;
    return BusinessSectorExt.fromCode(rows.first['value']?.toString() ?? 'retail');
  }

  /// حفظ الحقول المخصصة لصنف معين حسب النشاط
  static Future<void> saveProductAttributes({
    required int productId,
    required BusinessSector sector,
    required Map<String, dynamic> attributes,
  }) async {
    await ensureTablesInitialized();
    final db = await DatabaseHelper.instance.database;
    await db.insert(
      'product_sector_attributes',
      {
        'product_id': productId,
        'sector_code': sector.code,
        'attributes_json': jsonEncode(attributes),
        'updated_at': DateTime.now().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// قراءة الحقول المخصصة لصنف معين
  static Future> getProductAttributes(int productId) async {
    await ensureTablesInitialized();
    final db = await DatabaseHelper.instance.database;
    final rows = await db.query(
      'product_sector_attributes',
      where: 'product_id = ?',
      whereArgs: [productId],
      limit: 1,
    );
    if (rows.isEmpty) return {};
    return jsonDecode(rows.first['attributes_json'].toString()) as Map<String, dynamic>;
  }

  /// إضافة طلب تفعيل أو مزامنة إلى طابور الانتظار عند انقطاع الإنترنت
  static Future<void> enqueueSyncTask({
    required String operationType,
    required Map<String, dynamic> payload,
  }) async {
    await ensureTablesInitialized();
    final db = await DatabaseHelper.instance.database;
    await db.insert('sync_queue', {
      'operation_type': operationType,
      'payload_json': jsonEncode(payload),
      'status': 'pending',
      'retry_count': 0,
      'created_at': DateTime.now().toIso8601String(),
    });
  }

  /// جلب جميع العمليات المعلقة في طابور الانتظار
  static Future<List>> getPendingSyncTasks() async {
    await ensureTablesInitialized();
    final db = await DatabaseHelper.instance.database;
    return db.query(
      'sync_queue',
      where: 'status = ?',
      whereArgs: ['pending'],
      orderBy: 'id ASC',
    );
  }

  /// تحديث حالة العملية إلى مكتملة بعد نجاح الإرسال إلى Supabase
  static Future<void> markSyncTaskCompleted(int id) async {
    final db = await DatabaseHelper.instance.database;
    await db.update(
      'sync_queue',
      {'status': 'completed'},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// تسجيل خطأ في المحاولة وزيادة عداد المحاولات
  static Future<void> updateSyncTaskError(int id, String error) async {
    final db = await DatabaseHelper.instance.database;
    await db.rawUpdate(
      'UPDATE sync_queue SET retry_count = retry_count + 1, last_error = ? WHERE id = ?',
      [error, id],
    );
  }
}
