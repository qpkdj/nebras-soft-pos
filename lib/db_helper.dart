// =============================================================================
// ملف lib/db_helper.dart — قاعدة بيانات SQLite والمحاسبة والباركود التسلسلي
// =============================================================================

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'core/accounting/services/accounting_service.dart';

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
      version: 6,
      onCreate: (db, version) async {
        await _createBaseTables(db);
        await _createSerialBarcodesTable(db);
        await _createAccountingTables(db);
        await _seedDefaultAccountsAndCurrencies(db);
        await _createInventoryAndUnitsTables(db);
        await _createVouchersTable(db);
        await _createHeldSalesTable(db);
        await _createAuditAndSyncTables(db);
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await _createSerialBarcodesTable(db);
        }
        if (oldVersion < 3) {
          await _createAccountingTables(db);
          await _seedDefaultAccountsAndCurrencies(db);
          await _upgradeSalesForMultiCurrency(db);
        }
        if (oldVersion < 4) {
          await _createInventoryAndUnitsTables(db);
        }
        if (oldVersion < 5) {
          await _createVouchersTable(db);
          await _createHeldSalesTable(db);
        }
        if (oldVersion < 6) {
          await _createAuditAndSyncTables(db);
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
        currency_code TEXT NOT NULL DEFAULT 'YER',
        exchange_rate REAL NOT NULL DEFAULT 1.0,
        total_base REAL NOT NULL DEFAULT 0.0,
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

  Future<void> _createAccountingTables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS currencies (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        code TEXT NOT NULL UNIQUE,
        name TEXT NOT NULL,
        symbol TEXT NOT NULL,
        exchange_rate REAL NOT NULL DEFAULT 1.0,
        is_base INTEGER NOT NULL DEFAULT 0,
        is_active INTEGER NOT NULL DEFAULT 1
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS accounts (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        code TEXT NOT NULL UNIQUE,
        name TEXT NOT NULL,
        account_type TEXT NOT NULL,
        nature TEXT NOT NULL,
        parent_id INTEGER,
        is_postable INTEGER NOT NULL DEFAULT 1,
        opening_balance REAL NOT NULL DEFAULT 0.0,
        FOREIGN KEY (parent_id) REFERENCES accounts(id) ON DELETE RESTRICT
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS journal_entries (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        entry_number TEXT NOT NULL UNIQUE,
        entry_date TEXT NOT NULL,
        description TEXT,
        currency_code TEXT NOT NULL DEFAULT 'YER',
        exchange_rate REAL NOT NULL DEFAULT 1.0,
        reference_type TEXT,
        reference_id INTEGER,
        created_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS journal_lines (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        journal_entry_id INTEGER NOT NULL,
        account_id INTEGER NOT NULL,
        debit REAL NOT NULL DEFAULT 0.0,
        credit REAL NOT NULL DEFAULT 0.0,
        base_debit REAL NOT NULL DEFAULT 0.0,
        base_credit REAL NOT NULL DEFAULT 0.0,
        note TEXT,
        FOREIGN KEY (journal_entry_id) REFERENCES journal_entries(id) ON DELETE CASCADE,
        FOREIGN KEY (account_id) REFERENCES accounts(id) ON DELETE RESTRICT
      )
    ''');

    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_journal_lines_entry_id
      ON journal_lines(journal_entry_id)
    ''');
  }

  Future<void> _upgradeSalesForMultiCurrency(Database db) async {
    final columns = await db.rawQuery('PRAGMA table_info(sales)');
    final existingNames = columns
        .map((col) => (col['name'] ?? '').toString())
        .toSet();

    if (!existingNames.contains('currency_code')) {
      await db.execute(
        "ALTER TABLE sales ADD COLUMN currency_code TEXT NOT NULL DEFAULT 'YER'",
      );
    }
    if (!existingNames.contains('exchange_rate')) {
      await db.execute(
        'ALTER TABLE sales ADD COLUMN exchange_rate REAL NOT NULL DEFAULT 1.0',
      );
    }
    if (!existingNames.contains('total_base')) {
      await db.execute(
        'ALTER TABLE sales ADD COLUMN total_base REAL NOT NULL DEFAULT 0.0',
      );
    }

    await db.execute(
      'UPDATE sales SET total_base = total WHERE total_base = 0.0',
    );
  }

  Future<void> _seedDefaultAccountsAndCurrencies(Database db) async {
    await db.insert(
      'currencies',
      {
        'code': 'YER',
        'name': 'ريال يمني',
        'symbol': 'ر.ي',
        'exchange_rate': 1.0,
        'is_base': 1,
        'is_active': 1,
      },
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );

    final defaultAccounts = >[
      {
        'code': '1',
        'name': 'الأصول',
        'account_type': 'asset',
        'nature': 'debit',
        'parent_id': null,
        'is_postable': 0,
        'opening_balance': 0.0,
      },
      {
        'code': '11',
        'name': 'الأصول المتداولة',
        'account_type': 'asset',
        'nature': 'debit',
        'parent_id': null,
        'is_postable': 0,
        'opening_balance': 0.0,
      },
      {
        'code': '1101',
        'name': 'الصندوق الرئيسي',
        'account_type': 'asset',
        'nature': 'debit',
        'parent_id': null,
        'is_postable': 1,
        'opening_balance': 0.0,
      },
      {
        'code': '1102',
        'name': 'المخزون',
        'account_type': 'asset',
        'nature': 'debit',
        'parent_id': null,
        'is_postable': 1,
        'opening_balance': 0.0,
      },
      {
        'code': '1103',
        'name': 'العملاء',
        'account_type': 'asset',
        'nature': 'debit',
        'parent_id': null,
        'is_postable': 1,
        'opening_balance': 0.0,
      },
      {
        'code': '2',
        'name': 'الخصوم',
        'account_type': 'liability',
        'nature': 'credit',
        'parent_id': null,
        'is_postable': 0,
        'opening_balance': 0.0,
      },
      {
        'code': '2101',
        'name': 'الموردون',
        'account_type': 'liability',
        'nature': 'credit',
        'parent_id': null,
        'is_postable': 1,
        'opening_balance': 0.0,
      },
      {
        'code': '3',
        'name': 'حقوق الملكية',
        'account_type': 'equity',
        'nature': 'credit',
        'parent_id': null,
        'is_postable': 0,
        'opening_balance': 0.0,
      },
      {
        'code': '4',
        'name': 'الإيرادات',
        'account_type': 'revenue',
        'nature': 'credit',
        'parent_id': null,
        'is_postable': 0,
        'opening_balance': 0.0,
      },
      {
        'code': '4101',
        'name': 'إيرادات المبيعات',
        'account_type': 'revenue',
        'nature': 'credit',
        'parent_id': null,
        'is_postable': 1,
        'opening_balance': 0.0,
      },
      {
        'code': '5',
        'name': 'المصروفات',
        'account_type': 'expense',
        'nature': 'debit',
        'parent_id': null,
        'is_postable': 0,
        'opening_balance': 0.0,
      },
      {
        'code': '5101',
        'name': 'تكلفة البضاعة المباعة',
        'account_type': 'expense',
        'nature': 'debit',
        'parent_id': null,
        'is_postable': 1,
        'opening_balance': 0.0,
      },
    ];

    for (final acc in defaultAccounts) {
      await db.insert(
        'accounts',
        acc,
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
    }
  }

  Future<void> _createInventoryAndUnitsTables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS warehouses (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        code TEXT NOT NULL UNIQUE,
        name TEXT NOT NULL,
        location TEXT,
        is_default INTEGER NOT NULL DEFAULT 0,
        is_active INTEGER NOT NULL DEFAULT 1
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS product_units (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        product_id INTEGER NOT NULL,
        unit_name TEXT NOT NULL,
        barcode TEXT UNIQUE,
        conversion_factor REAL NOT NULL DEFAULT 1.0,
        sale_price REAL NOT NULL DEFAULT 0.0,
        sale_price_2 REAL NOT NULL DEFAULT 0.0,
        sale_price_3 REAL NOT NULL DEFAULT 0.0,
        cost_price REAL NOT NULL DEFAULT 0.0,
        is_base_unit INTEGER NOT NULL DEFAULT 0,
        is_default_sale_unit INTEGER NOT NULL DEFAULT 0,
        FOREIGN KEY (product_id) REFERENCES products(id) ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS warehouse_stock (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        warehouse_id INTEGER NOT NULL,
        product_id INTEGER NOT NULL,
        quantity_base REAL NOT NULL DEFAULT 0.0,
        UNIQUE(warehouse_id, product_id),
        FOREIGN KEY (warehouse_id) REFERENCES warehouses(id) ON DELETE CASCADE,
        FOREIGN KEY (product_id) REFERENCES products(id) ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_product_units_product_id
      ON product_units(product_id)
    ''');

    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_product_units_barcode
      ON product_units(barcode)
    ''');

    await db.insert(
      'warehouses',
      {
        'code': 'WH-01',
        'name': 'المخزن الرئيسي',
        'location': 'الفرع الرئيسي',
        'is_default': 1,
        'is_active': 1,
      },
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
  }

  Future<void> _createVouchersTable(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS vouchers (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        voucher_number TEXT NOT NULL UNIQUE,
        voucher_type TEXT NOT NULL,
        voucher_date TEXT NOT NULL,
        cash_bank_account_id INTEGER NOT NULL,
        counter_account_id INTEGER NOT NULL,
        amount REAL NOT NULL DEFAULT 0.0,
        currency_code TEXT NOT NULL DEFAULT 'YER',
        exchange_rate REAL NOT NULL DEFAULT 1.0,
        amount_base REAL NOT NULL DEFAULT 0.0,
        payment_method TEXT DEFAULT 'cash',
        reference_no TEXT,
        notes TEXT,
        created_at TEXT NOT NULL,
        FOREIGN KEY (cash_bank_account_id) REFERENCES accounts(id) ON DELETE RESTRICT,
        FOREIGN KEY (counter_account_id) REFERENCES accounts(id) ON DELETE RESTRICT
      )
    ''');

    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_vouchers_date_type
      ON vouchers(voucher_date, voucher_type)
    ''');
  }

  Future<void> _createHeldSalesTable(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS held_sales (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        customer_name TEXT,
        note TEXT,
        currency_code TEXT NOT NULL DEFAULT 'YER',
        total REAL NOT NULL DEFAULT 0.0,
        items_json TEXT NOT NULL,
        created_at TEXT NOT NULL
      )
    ''');
  }

  Future<void> _createAuditAndSyncTables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS audit_logs (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        action TEXT NOT NULL,
        entity_type TEXT NOT NULL,
        entity_id TEXT,
        actor_role TEXT,
        details_json TEXT,
        created_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS sync_queue (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        entity_type TEXT NOT NULL,
        entity_id TEXT,
        operation TEXT NOT NULL,
        payload_json TEXT NOT NULL,
        status TEXT NOT NULL DEFAULT 'pending',
        retry_count INTEGER NOT NULL DEFAULT 0,
        error_message TEXT,
        created_at TEXT NOT NULL,
        synced_at TEXT
      )
    ''');

    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_sync_queue_status
      ON sync_queue(status, id)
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

    if (rows.isNotEmpty) {
      return Map<String, dynamic>.from(rows.first);
    }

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

  /// اعتماد الفاتورة وتحديث المخزون وتوليد القيد المحاسبي الآلي
  Future<int> completeSale({
    required double total,
    required List> cartItems,
    String currencyCode = 'YER',
    double exchangeRate = 1.0,
    bool isCreditSale = false,
    int? customerAccountId,
  }) async {
    final db = await database;
    final safeRate = exchangeRate <= 0 ? 1.0 : exchangeRate;
    final totalBase = total * safeRate;

    return await db.transaction((txn) async {
      final saleId = await txn.insert('sales', {
        'total': total,
        'currency_code': currencyCode.toUpperCase(),
        'exchange_rate': safeRate,
        'total_base': totalBase,
        'created_at': DateTime.now().toIso8601String(),
      });

      final serialAffectedProductIds = <int>{};
      double totalCost = 0.0;

      for (final item in cartItems) {
        final int productId = item['product_id'] as int;
        final bool isSerial = item['is_serial'] == true;
        final String code = (item['barcode'] ?? '').toString();
        final double qty = ((item['qty'] ?? 1) as num).toDouble();
        final double factor = ((item['conversion_factor'] ?? 1.0) as num)
            .toDouble();
        final double safeFactor = factor <= 0 ? 1.0 : factor;
        final double baseQtyToDeduct = qty * safeFactor;

        double itemUnitCost = ((item['cost_price'] ?? 0.0) as num).toDouble();
        if (itemUnitCost == 0.0) {
          final prodRows = await txn.query(
            'products',
            columns: ['cost_price'],
            where: 'id = ?',
            whereArgs: [productId],
            limit: 1,
          );
          if (prodRows.isNotEmpty) {
            itemUnitCost =
                ((prodRows.first['cost_price'] ?? 0.0) as num).toDouble() *
                    safeFactor;
          }
        }
        totalCost += qty * itemUnitCost;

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
            'UPDATE products SET quantity = CAST(MAX(0.0, quantity - ?) AS INTEGER) WHERE id = ?',
            [baseQtyToDeduct, productId],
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

      await AccountingService.instance.recordSaleJournalEntry(
        txn,
        saleId: saleId,
        total: total,
        totalCost: totalCost,
        currencyCode: currencyCode,
        exchangeRate: safeRate,
        isCreditSale: isCreditSale,
        customerAccountId: customerAccountId,
      );

      return saleId;
    });
  }
}
