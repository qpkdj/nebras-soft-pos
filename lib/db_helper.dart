import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class DbHelper {
  DbHelper._();
  static final DbHelper instance = DbHelper._();
  static Database? _db;

  Future<Database> get database async {
    if (_db != null) return _db!;
    _db = await _initDatabase();
    return _db!;
  }

  Future<Database> _initDatabase() async {
    if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
    }

    // حفظ قاعدة البيانات في مجلد بيانات التطبيق لحمايتها عند التحديث
    final docsDir = await getApplicationSupportDirectory();
    final dbPath = p.join(docsDir.path, 'nebras_soft_pos.db');

    return await openDatabase(
      dbPath,
      version: 2,
      onCreate: (db, version) async {
        await _createBaseTables(db);
        await _createSerialBarcodesTable(db);
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await _createSerialBarcodesTable(db);
        }
      },
    );
  }

  Future<void> _createBaseTables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS products (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        barcode TEXT,
        name TEXT NOT NULL,
        description TEXT,
        sale_price REAL NOT NULL DEFAULT 0.0,
        sale_price_2 REAL NOT NULL DEFAULT 0.0,
        sale_price_3 REAL NOT NULL DEFAULT 0.0,
        cost_price REAL NOT NULL DEFAULT 0.0,
        quantity INTEGER NOT NULL DEFAULT 0,
        reorder_level INTEGER NOT NULL DEFAULT 0,
        expiry_date TEXT
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS sales (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        total REAL NOT NULL DEFAULT 0.0,
        created_at TEXT NOT NULL
      )
    ''');
  }

  Future<void> _createSerialBarcodesTable(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS product_barcodes (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        product_id INTEGER NOT NULL,
        barcode TEXT NOT NULL UNIQUE,
        serial_index INTEGER,
        is_sold INTEGER NOT NULL DEFAULT 0,
        FOREIGN KEY (product_id) REFERENCES products(id) ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_product_barcodes_product_id
      ON product_barcodes(product_id)
    ''');
  }

  /// إحصائية المتبقي غير المباع من الكرتون التسلسلي
  Future> getSerialPackStats(int productId) async {
    final db = await database;
    final rows = await db.rawQuery('''
      SELECT
        COUNT(*) AS total_serials,
        SUM(CASE WHEN is_sold = 0 THEN 1 ELSE 0 END) AS remaining_serials,
        SUM(CASE WHEN is_sold = 1 THEN 1 ELSE 0 END) AS sold_serials
      FROM product_barcodes
      WHERE product_id = ? AND serial_index IS NOT NULL
    ''', [productId]);

    final row = rows.isNotEmpty ? rows.first : <String, Object?>{};
    return {
      'total': int.tryParse((row['total_serials'] ?? 0).toString()) ?? 0,
      'remaining': int.tryParse((row['remaining_serials'] ?? 0).toString()) ?? 0,
      'sold': int.tryParse((row['sold_serials'] ?? 0).toString()) ?? 0,
    };
  }

  /// البحث عن منتج بأي باركود (تسلسلي أو موحّد)
  Future?> findProductByAnyBarcode(String rawCode) async {
    final code = rawCode.trim();
    if (code.isEmpty) return null;
    final db = await database;

    final rows = await db.rawQuery('''
      SELECT p.*, pb.id AS barcode_row_id, pb.barcode AS matched_barcode,
             pb.serial_index, pb.is_sold
      FROM product_barcodes pb
      INNER JOIN products p ON p.id = pb.product_id
      WHERE pb.barcode = ?
      LIMIT 1
    ''', [code]);

    if (rows.isNotEmpty) return rows.first;

    final direct = await db.query(
      'products',
      where: 'barcode = ?',
      whereArgs: [code],
      limit: 1,
    );
    if (direct.isNotEmpty) {
      return {
        ...direct.first,
        'matched_barcode': code,
        'serial_index': null,
        'is_sold': 0,
      };
    }
    return null;
  }

  /// اعتماد الفاتورة وتعليم الباركودات التسلسلية كمباعة ومزامنة المخزون
  Future<void> completeSale({
    required double total,
    required List> cartItems,
  }) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.insert('sales', {
        'total': total,
        'created_at': DateTime.now().toIso8601String(),
      });

      final serialAffectedProductIds = <int>{};

      for (final item in cartItems) {
        final int productId = item['product_id'] as int;
        final bool isSerial = item['is_serial'] == true;
        final String code = (item['barcode'] ?? '').toString();
        final int qty = (item['qty'] ?? 1) as int;

        if (isSerial && code.isNotEmpty) {
          await txn.update(
            'product_barcodes',
            {'is_sold': 1},
            where: 'barcode = ? AND serial_index IS NOT NULL',
            whereArgs: [code],
          );
          serialAffectedProductIds.add(productId);
        } else {
          await txn.rawUpdate(
            'UPDATE products SET quantity = MAX(0, quantity - ?) WHERE id = ?',
            [qty, productId],
          );
        }
      }

      for (final pid in serialAffectedProductIds) {
        final remRows = await txn.rawQuery('''
          SELECT COUNT(*) AS rem
          FROM product_barcodes
          WHERE product_id = ? AND serial_index IS NOT NULL AND is_sold = 0
        ''', [pid]);
        final rem = int.tryParse((remRows.first['rem'] ?? 0).toString()) ?? 0;
        await txn.update(
          'products',
          {'quantity': rem},
          where: 'id = ?',
          whereArgs: [pid],
        );
      }
    });
  }
}
