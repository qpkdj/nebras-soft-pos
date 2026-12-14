import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../constants/app_constants.dart';
import 'db_schema.dart';

class DatabaseHelper {
  DatabaseHelper._();
  static final DatabaseHelper instance = DatabaseHelper._();

  static Database? _database;

  Future<Database> get database async {
    if (_database != null && _database!.isOpen) return _database!;
    _database = await _initDatabase();
    return _database!;
  }

  Future<String> getDatabaseFilePath() async {
    if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
      final dir = await getApplicationSupportDirectory();
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      return p.join(dir.path, DbSchema.dbName);
    }
    final dbDir = await getDatabasesPath();
    return p.join(dbDir, DbSchema.dbName);
  }

  Future<Database> _initDatabase() async {
    if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
    }

    final dbPath = await getDatabaseFilePath();
    return openDatabase(
      dbPath,
      version: DbSchema.dbVersion,
      onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
      },
      onCreate: (db, version) async {
        for (final sql in DbSchema.createTableStatements) {
          await db.execute(sql);
        }
        for (final idxSql in DbSchema.createIndexStatements) {
          await db.execute(idxSql);
        }
        await _seedInitialData(db);
      },
    );
  }

  Future<void> closeDatabase() async {
    if (_database != null && _database!.isOpen) {
      await _database!.close();
      _database = null;
    }
  }

  Future<void> _seedInitialData(Database db) async {
    final now = DateTime.now().toIso8601String();

    final defaultSettings = <String, String>{
      'store_name': AppConstants.developerName,
      'currency_symbol': 'ريال',
      'store_phone': AppConstants.supportPhone,
      'store_address': 'صنعاء - اليمن',
      'tax_rate': '0',
      'receipt_footer': 'شكراً لتعاملكم مع نبراس SofT',
      'supabase_url': '',
      'supabase_anon_key': '',
      'store_sync_id': '',
    };

    for (final entry in defaultSettings.entries) {
      await db.insert(
        DbSchema.tableSettings,
        {'key': entry.key, 'value': entry.value},
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
    }

    await db.insert(DbSchema.tableCategories, {
      'name': 'عام',
      'created_at': now,
    });

    await db.insert(DbSchema.tableWallets, {
      'name': 'جوالي / محفظة إلكترونية',
      'account_number': '',
      'qr_image_path': '',
      'balance': 0.0,
      'is_active': 1,
    });

    // شجرة الحسابات القياسية للنظام المحاسبي المزدوج
    final chartOfAccounts = >[
      {'code': '1000', 'name': 'الأصول', 'type': 'asset', 'parent_code': null},
      {'code': '1100', 'name': 'النقدية والبنوك', 'type': 'asset', 'parent_code': '1000'},
      {'code': '1101', 'name': 'الصندوق الرئيسي (كاش)', 'type': 'asset', 'parent_code': '1100'},
      {'code': '1102', 'name': 'المحافظ الإلكترونية', 'type': 'asset', 'parent_code': '1100'},
      {'code': '1200', 'name': 'الذمم المدينة (العملاء)', 'type': 'asset', 'parent_code': '1000'},
      {'code': '1300', 'name': 'المخزون السلعي', 'type': 'asset', 'parent_code': '1000'},
      {'code': '2000', 'name': 'الالتزامات', 'type': 'liability', 'parent_code': null},
      {'code': '2100', 'name': 'الذمم الدائنة (الموردون)', 'type': 'liability', 'parent_code': '2000'},
      {'code': '3000', 'name': 'حقوق الملكية', 'type': 'equity', 'parent_code': null},
      {'code': '3100', 'name': 'رأس المال', 'type': 'equity', 'parent_code': '3000'},
      {'code': '4000', 'name': 'الإيرادات', 'type': 'revenue', 'parent_code': null},
      {'code': '4100', 'name': 'إيرادات المبيعات', 'type': 'revenue', 'parent_code': '4000'},
      {'code': '4200', 'name': 'إيرادات أخرى', 'type': 'revenue', 'parent_code': '4000'},
      {'code': '5000', 'name': 'المصروفات والتكاليف', 'type': 'expense', 'parent_code': null},
      {'code': '5100', 'name': 'تكلفة البضاعة المباعة', 'type': 'expense', 'parent_code': '5000'},
      {'code': '5200', 'name': 'مصروفات تشغيلية وعامة', 'type': 'expense', 'parent_code': '5000'},
    ];

    for (final acc in chartOfAccounts) {
      await db.insert(
        DbSchema.tableAccounts,
        {
          ...acc,
          'is_system': 1,
          'created_at': now,
        },
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
    }
  }

  // ===========================================================================
  // الإعدادات (Settings)
  // ===========================================================================
  Future> getSettingsMap() async {
    final db = await database;
    final rows = await db.query(DbSchema.tableSettings);
    final map = <String, String>{};
    for (final r in rows) {
      final k = (r['key'] ?? '').toString();
      if (k.isNotEmpty) {
        map[k] = (r['value'] ?? '').toString();
      }
    }
    return map;
  }

  Future<void> setSetting(String key, String value) async {
    final db = await database;
    await db.insert(
      DbSchema.tableSettings,
      {'key': key, 'value': value},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> updateSettingsBatch(Map<String, String> updates) async {
    final db = await database;
    await db.transaction((txn) async {
      for (final e in updates.entries) {
        await txn.insert(
          DbSchema.tableSettings,
          {'key': e.key, 'value': e.value},
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
    });
  }

  // ===========================================================================
  // التصنيفات والمنتجات (Categories & Products)
  // ===========================================================================
  Future<List>> queryAllCategories() async {
    final db = await database;
    return db.query(DbSchema.tableCategories, orderBy: 'id ASC');
  }

  Future<int> insertCategory(String name) async {
    final db = await database;
    return db.insert(DbSchema.tableCategories, {
      'name': name.trim(),
      'created_at': DateTime.now().toIso8601String(),
    });
  }

  Future<List>> queryAllProducts({
    bool onlyActive = true,
  }) async {
    final db = await database;
    return db.query(
      DbSchema.tableProducts,
      where: onlyActive ? 'is_active = 1' : null,
      orderBy: 'id DESC',
    );
  }

  Future?> findProductByBarcode(String barcode) async {
    final db = await database;
    final rows = await db.query(
      DbSchema.tableProducts,
      where: 'barcode = ? AND is_active = 1',
      whereArgs: [barcode.trim()],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.first;
  }

  Future<int> insertProduct(Map<String, dynamic> data) async {
    final db = await database;
    final now = DateTime.now().toIso8601String();
    return db.insert(DbSchema.tableProducts, {
      ...data,
      'created_at': data['created_at'] ?? now,
      'updated_at': now,
    });
  }

  Future<int> updateProduct(int id, Map<String, dynamic> data) async {
    final db = await database;
    return db.update(
      DbSchema.tableProducts,
      {
        ...data,
        'updated_at': DateTime.now().toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<int> deleteProduct(int id) async {
    final db = await database;
    return db.update(
      DbSchema.tableProducts,
      {'is_active': 0, 'updated_at': DateTime.now().toIso8601String()},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  // ===========================================================================
  // العملاء والموردون (Contacts)
  // ===========================================================================
  Future<List>> queryContacts({String? type}) async {
    final db = await database;
    return db.query(
      DbSchema.tableContacts,
      where: type != null ? 'type = ?' : null,
      whereArgs: type != null ? [type] : null,
      orderBy: 'id DESC',
    );
  }

  Future<int> insertContact(Map<String, dynamic> data) async {
    final db = await database;
    final now = DateTime.now().toIso8601String();
    return db.insert(DbSchema.tableContacts, {
      ...data,
      'created_at': data['created_at'] ?? now,
      'updated_at': now,
    });
  }

  Future<int> updateContact(int id, Map<String, dynamic> data) async {
    final db = await database;
    return db.update(
      DbSchema.tableContacts,
      {
        ...data,
        'updated_at': DateTime.now().toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// تسجيل دفعة تحصيل من عميل أو سداد لمورد وتحديث الرصيد والصندوق
  Future<void> recordContactPayment({
    required int contactId,
    required String contactType,
    required double amount,
    String paymentChannel = 'cash',
    String notes = '',
  }) async {
    final db = await database;
    final now = DateTime.now().toIso8601String();

    await db.transaction((txn) async {
      final rows = await txn.query(
        DbSchema.tableContacts,
        where: 'id = ?',
        whereArgs: [contactId],
        limit: 1,
      );
      if (rows.isEmpty) return;

      final contact = rows.first;
      final contactName = (contact['name'] ?? '').toString();
      final currentBal = (contact['balance'] as num?)?.toDouble() ?? 0.0;
      final updatedBal = currentBal - amount;

      await txn.update(
        DbSchema.tableContacts,
        {'balance': updatedBal, 'updated_at': now},
        where: 'id = ?',
        whereArgs: [contactId],
      );

      final isCustomer = contactType == 'customer';
      await txn.insert(DbSchema.tableCashTransactions, {
        'type': isCustomer ? 'in' : 'out',
        'amount': amount,
        'category': isCustomer ? 'تحصيل من عميل' : 'سداد لمورد',
        'description': notes.isNotEmpty
            ? '$notes ($contactName)'
            : '${isCustomer ? 'سند قبض من' : 'سند صرف إلى'} $contactName',
        'payment_channel': paymentChannel,
        'contact_id': contactId,
        'created_at': now,
      });
    });
  }

  // ===========================================================================
  // الفواتير وحركات الصندوق (Invoices & Cash Transactions)
  // ===========================================================================
  Future<int> createInvoiceWithItems({
    required Map<String, dynamic> invoiceData,
    required List> items,
  }) async {
    final db = await database;
    final now = DateTime.now().toIso8601String();
    final type = (invoiceData['type'] ?? 'sale').toString();
    final isSale = type == 'sale';

    return db.transaction<int>((txn) async {
      final invoiceId = await txn.insert(DbSchema.tableInvoices, {
        ...invoiceData,
        'created_at': invoiceData['created_at'] ?? now,
      });

      for (final item in items) {
        final productId = item['product_id'] as int?;
        final qty = (item['quantity'] as num?)?.toDouble() ?? 0.0;

        await txn.insert(DbSchema.tableInvoiceItems, {
          ...item,
          'invoice_id': invoiceId,
        });

        if (productId != null && qty > 0) {
          final prodRows = await txn.query(
            DbSchema.tableProducts,
            where: 'id = ?',
            whereArgs: [productId],
            limit: 1,
          );
          if (prodRows.isNotEmpty) {
            final currentStock =
                (prodRows.first['stock_quantity'] as num?)?.toDouble() ?? 0.0;
            final nextStock =
                isSale ? (currentStock - qty) : (currentStock + qty);
            await txn.update(
              DbSchema.tableProducts,
              {
                'stock_quantity': nextStock,
                if (!isSale && (item['unit_price'] as num?) != null)
                  'purchase_price': (item['unit_price'] as num).toDouble(),
                'updated_at': now,
              },
              where: 'id = ?',
              whereArgs: [productId],
            );
          }
        }
      }

      // تحديث رصيد العميل/المورد إذا وجد متبقي آجل
      final contactId = invoiceData['contact_id'] as int?;
      final remaining = (invoiceData['remaining'] as num?)?.toDouble() ?? 0.0;
      if (contactId != null && remaining > 0) {
        final cRows = await txn.query(
          DbSchema.tableContacts,
          where: 'id = ?',
          whereArgs: [contactId],
          limit: 1,
        );
        if (cRows.isNotEmpty) {
          final oldBal = (cRows.first['balance'] as num?)?.toDouble() ?? 0.0;
          await txn.update(
            DbSchema.tableContacts,
            {'balance': oldBal + remaining, 'updated_at': now},
            where: 'id = ?',
            whereArgs: [contactId],
          );
        }
      }

      // تسجيل المبلغ المدفوع في الصندوق أو المحفظة
      final paid = (invoiceData['paid'] as num?)?.toDouble() ?? 0.0;
      final channel = (invoiceData['payment_channel'] ?? 'cash').toString();
      if (paid > 0) {
        await txn.insert(DbSchema.tableCashTransactions, {
          'type': isSale ? 'in' : 'out',
          'amount': paid,
          'category': isSale ? 'مبيعات' : 'مشتريات',
          'description':
              'فاتورة ${isSale ? 'مبيعات' : 'مشتريات'} رقم ${invoiceData['invoice_number'] ?? invoiceId}',
          'payment_channel': channel,
          'contact_id': contactId,
          'reference_id': invoiceId.toString(),
          'created_at': now,
        });
      }

      return invoiceId;
    });
  }

  Future<List>> queryInvoices({
    String? type,
    int limit = 200,
  }) async {
    final db = await database;
    return db.query(
      DbSchema.tableInvoices,
      where: type != null ? 'type = ?' : null,
      whereArgs: type != null ? [type] : null,
      orderBy: 'id DESC',
      limit: limit,
    );
  }

  Future?> getInvoiceWithItems(int invoiceId) async {
    final db = await database;
    final invRows = await db.query(
      DbSchema.tableInvoices,
      where: 'id = ?',
      whereArgs: [invoiceId],
      limit: 1,
    );
    if (invRows.isEmpty) return null;

    final items = await db.query(
      DbSchema.tableInvoiceItems,
      where: 'invoice_id = ?',
      whereArgs: [invoiceId],
      orderBy: 'id ASC',
    );

    return {
      'invoice': invRows.first,
      'items': items,
    };
  }

  Future<int> insertCashTransaction(Map<String, dynamic> data) async {
    final db = await database;
    return db.insert(DbSchema.tableCashTransactions, {
      ...data,
      'payment_channel': data['payment_channel'] ?? 'cash',
      'created_at': data['created_at'] ?? DateTime.now().toIso8601String(),
    });
  }

  Future<List>> queryCashTransactions({
    int limit = 200,
  }) async {
    final db = await database;
    return db.query(
      DbSchema.tableCashTransactions,
      orderBy: 'id DESC',
      limit: limit,
    );
  }

  // ===========================================================================
  // المحافظ الإلكترونية (Wallets)
  // ===========================================================================
  Future<List>> queryWallets() async {
    final db = await database;
    return db.query(DbSchema.tableWallets, orderBy: 'id ASC');
  }

  Future<int> insertWallet(Map<String, dynamic> data) async {
    final db = await database;
    return db.insert(DbSchema.tableWallets, data);
  }

  Future<int> updateWallet(int id, Map<String, dynamic> data) async {
    final db = await database;
    return db.update(
      DbSchema.tableWallets,
      data,
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  // ===========================================================================
  // الملخص المالي الشامل (للوحة التحكم والتقارير والمساعد الذكي)
  // ===========================================================================
  Future> getFinancialSummary({String? datePrefix}) async {
    final db = await database;
    final hasDate = datePrefix != null && datePrefix.trim().isNotEmpty;
    final dateLike = hasDate ? '${datePrefix.trim()}%' : null;

    // 1. إجمالي المبيعات
    final salesRes = await db.rawQuery(
      hasDate
          ? "SELECT COALESCE(SUM(total), 0) AS val FROM ${DbSchema.tableInvoices} WHERE type = 'sale' AND created_at LIKE ?"
          : "SELECT COALESCE(SUM(total), 0) AS val FROM ${DbSchema.tableInvoices} WHERE type = 'sale'",
      hasDate ? [dateLike] : null,
    );
    final salesTotal = (salesRes.first['val'] as num?)?.toDouble() ?? 0.0;

    // 2. إجمالي المشتريات
    final purchRes = await db.rawQuery(
      hasDate
          ? "SELECT COALESCE(SUM(total), 0) AS val FROM ${DbSchema.tableInvoices} WHERE type = 'purchase' AND created_at LIKE ?"
          : "SELECT COALESCE(SUM(total), 0) AS val FROM ${DbSchema.tableInvoices} WHERE type = 'purchase'",
      hasDate ? [dateLike] : null,
    );
    final purchasesTotal = (purchRes.first['val'] as num?)?.toDouble() ?? 0.0;

    // 3. تكلفة البضاعة المباعة (COGS)
    final cogsRes = await db.rawQuery(
      hasDate
          ? '''
            SELECT COALESCE(SUM(ii.quantity * ii.cost_price), 0) AS val
            FROM ${DbSchema.tableInvoiceItems} ii
            INNER JOIN ${DbSchema.tableInvoices} inv ON inv.id = ii.invoice_id
            WHERE inv.type = 'sale' AND inv.created_at LIKE ?
            '''
          : '''
            SELECT COALESCE(SUM(ii.quantity * ii.cost_price), 0) AS val
            FROM ${DbSchema.tableInvoiceItems} ii
            INNER JOIN ${DbSchema.tableInvoices} inv ON inv.id = ii.invoice_id
            WHERE inv.type = 'sale'
            ''',
      hasDate ? [dateLike] : null,
    );
    final cogsTotal = (cogsRes.first['val'] as num?)?.toDouble() ?? 0.0;

    // 4. المصروفات
    final expRes = await db.rawQuery(
      hasDate
          ? "SELECT COALESCE(SUM(amount), 0) AS val FROM ${DbSchema.tableCashTransactions} WHERE type = 'expense' AND created_at LIKE ?"
          : "SELECT COALESCE(SUM(amount), 0) AS val FROM ${DbSchema.tableCashTransactions} WHERE type = 'expense'",
      hasDate ? [dateLike] : null,
    );
    final expensesTotal = (expRes.first['val'] as num?)?.toDouble() ?? 0.0;

    // 5. أرصدة الصندوق النقدي والمحافظ (تراكمي)
    final cashInRes = await db.rawQuery(
      "SELECT COALESCE(SUM(amount), 0) AS val FROM ${DbSchema.tableCashTransactions} WHERE type = 'in' AND payment_channel = 'cash'",
    );
    final cashOutRes = await db.rawQuery(
      "SELECT COALESCE(SUM(amount), 0) AS val FROM ${DbSchema.tableCashTransactions} WHERE (type = 'out' OR type = 'expense') AND payment_channel = 'cash'",
    );
    final cashBalance = ((cashInRes.first['val'] as num?)?.toDouble() ?? 0.0) -
        ((cashOutRes.first['val'] as num?)?.toDouble() ?? 0.0);

    final walletInRes = await db.rawQuery(
      "SELECT COALESCE(SUM(amount), 0) AS val FROM ${DbSchema.tableCashTransactions} WHERE type = 'in' AND payment_channel = 'wallet'",
    );
    final walletOutRes = await db.rawQuery(
      "SELECT COALESCE(SUM(amount), 0) AS val FROM ${DbSchema.tableCashTransactions} WHERE (type = 'out' OR type = 'expense') AND payment_channel = 'wallet'",
    );
    final walletBalance =
        ((walletInRes.first['val'] as num?)?.toDouble() ?? 0.0) -
            ((walletOutRes.first['val'] as num?)?.toDouble() ?? 0.0);

    // 6. ديون العملاء ومستحقات الموردين
    final custDebtRes = await db.rawQuery(
      "SELECT COALESCE(SUM(balance), 0) AS val FROM ${DbSchema.tableContacts} WHERE type = 'customer' AND balance > 0",
    );
    final customersDebt = (custDebtRes.first['val'] as num?)?.toDouble() ?? 0.0;

    final suppDebtRes = await db.rawQuery(
      "SELECT COALESCE(SUM(balance), 0) AS val FROM ${DbSchema.tableContacts} WHERE type = 'supplier' AND balance > 0",
    );
    final suppliersDebt = (suppDebtRes.first['val'] as num?)?.toDouble() ?? 0.0;

    // 7. تقييم المخزون الحالي
    final invValRes = await db.rawQuery(
      '''
      SELECT
        COALESCE(SUM(stock_quantity * purchase_price), 0) AS cost_val,
        COALESCE(SUM(stock_quantity * sale_price), 0) AS sale_val
      FROM ${DbSchema.tableProducts}
      WHERE is_active = 1 AND stock_quantity > 0
      ''',
    );
    final inventoryCostValue =
        (invValRes.first['cost_val'] as num?)?.toDouble() ?? 0.0;
    final inventorySaleValue =
        (invValRes.first['sale_val'] as num?)?.toDouble() ?? 0.0;

    final grossProfit = salesTotal - cogsTotal;
    final netProfit = grossProfit - expensesTotal;

    return {
      'salesTotal': salesTotal,
      'purchasesTotal': purchasesTotal,
      'cogsTotal': cogsTotal,
      'expensesTotal': expensesTotal,
      'grossProfit': grossProfit,
      'netProfit': netProfit,
      'cashBalance': cashBalance,
      'walletBalance': walletBalance,
      'customersDebt': customersDebt,
      'suppliersDebt': suppliersDebt,
      'inventoryCostValue': inventoryCostValue,
      'inventorySaleValue': inventorySaleValue,
    };
  }
}
