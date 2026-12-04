// =============================================================================
// ملف lib/main.dart — الجزء (1 من 10)
// =============================================================================

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'auto_updater.dart';
import 'nebras_bot.dart';
import 'role_manager.dart';
import 'role_password_service.dart';
import 'supabase_sync.dart';

import 'package:cryptography/cryptography.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:url_launcher/url_launcher.dart';

typedef DbRow = Map<String, Object?>;
typedef DbRows = List<DbRow>;
typedef StrMap = Map<String, String>;
typedef WalletConfigs = Map<String, StrMap>;
typedef NumMap = Map<String, double>;
typedef IntMap = Map<String, int>;
typedef StrMatrix = List<List<String>>;

final ValueNotifier<bool> nebrasBotVisible = ValueNotifier<bool>(false);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // تهيئة قاعدة البيانات SQLite لنظام ويندوز 10 (64-bit) ولينكس
  if (Platform.isWindows || Platform.isLinux) {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  }

  // تثبيت الاتجاه العمودي على الجوال فقط
  if (Platform.isAndroid || Platform.isIOS) {
    await SystemChrome.setPreferredOrientations([
      DeviceOrientation.portraitUp,
      DeviceOrientation.portraitDown,
    ]);
  }

  runApp(const NebrasPosApp());
}

class NebrasPosApp extends StatefulWidget {
  const NebrasPosApp({super.key});

  @override
  State<NebrasPosApp> createState() => _NebrasPosAppState();
}

class _NebrasPosAppState extends State<NebrasPosApp> {
  final GlobalKey<NavigatorState> _navKey = GlobalKey<NavigatorState>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      AppPermissionsService.requestStartupPermissions();
    });
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: _navKey,
      title: 'Nebras SofT Pos',
      debugShowCheckedModeBanner: false,
      locale: const Locale('ar', 'YE'),
      supportedLocales: const [
        Locale('ar', 'YE'),
        Locale('ar', 'SA'),
        Locale('ar'),
      ],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: ThemeData(
        useMaterial3: true,
        colorSchemeSeed: const Color(0xFF1545B5),
        scaffoldBackgroundColor: const Color(0xFFF3F4F6),
        appBarTheme: const AppBarTheme(
          backgroundColor: Colors.white,
          foregroundColor: Color(0xFF1F2937),
          elevation: 0.5,
        ),
      ),
      builder: (context, child) {
        return Stack(
          children: [
            if (child != null) child,
            ValueListenableBuilder<bool>(
              valueListenable: nebrasBotVisible,
              builder: (_, isVisible, __) {
                if (!isVisible) return const SizedBox.shrink();
                return FloatingDraggableBotButton(navigatorKey: _navKey);
              },
            ),
          ],
        );
      },
      home: const AppStartupGateScreen(),
    );
  }
}

class ForceUpdateGuardService {
  static Future<void> exitAppCompletely() async {
    try {
      if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
        exit(0);
      }
      await SystemNavigator.pop();
    } catch (_) {
      exit(0);
    }
  }
}

class AppPermissionsService {
  static Future<void> requestStartupPermissions() async {
    if (!Platform.isAndroid && !Platform.isIOS) return;
    try {
      final permissions = <Permission>[
        Permission.camera,
        Permission.bluetoothScan,
        Permission.bluetoothConnect,
        Permission.bluetoothAdvertise,
        Permission.storage,
        Permission.photos,
        Permission.videos,
        Permission.audio,
        Permission.phone,
        Permission.locationWhenInUse,
        Permission.contacts,
      ];
      await permissions.request();
    } catch (_) {}
  }

  static Future<bool> ensureCameraPermission({bool openSettingsIfDenied = false}) async {
    if (!Platform.isAndroid && !Platform.isIOS) return true;
    try {
      var status = await Permission.camera.status;
      if (status.isGranted) return true;

      status = await Permission.camera.request();
      if (status.isGranted) return true;

      if (status.isPermanentlyDenied && openSettingsIfDenied) {
        await openAppSettings();
      }
      return false;
    } catch (_) {
      return true;
    }
  }

  static Future<bool> ensureMicrophonePermission({bool openSettingsIfDenied = false}) async {
    if (!Platform.isAndroid && !Platform.isIOS) return false;
    try {
      var status = await Permission.microphone.status;
      if (status.isGranted) return true;

      status = await Permission.microphone.request();
      if (status.isGranted) return true;

      if (status.isPermanentlyDenied && openSettingsIfDenied) {
        await openAppSettings();
      }
      return false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> ensureStoragePermissions() async {
    if (!Platform.isAndroid && !Platform.isIOS) return;
    try {
      await [
        Permission.storage,
        Permission.photos,
        Permission.videos,
        Permission.audio,
      ].request();
    } catch (_) {}
  }
}

class CsvExportService {
  static Future<File> writeCsvAndShare({
    required String fileNamePrefix,
    required List<String> headers,
    required StrMatrix rows,
    String shareSubject = 'تقرير نظام نبراس SofT',
  }) async {
    await AppPermissionsService.ensureStoragePermissions();
    final dir = await getApplicationDocumentsDirectory();
    final ts = DateTime.now().millisecondsSinceEpoch;
    final file = File(p.join(dir.path, '${fileNamePrefix}_$ts.csv'));

    final buffer = StringBuffer('\uFEFF');
    buffer.writeln(headers.map(_escapeCell).join(','));
    for (final row in rows) {
      buffer.writeln(row.map(_escapeCell).join(','));
    }

    await file.writeAsString(buffer.toString(), encoding: utf8);
    if (Platform.isAndroid || Platform.isIOS) {
      await SharePlus.instance.share(
        ShareParams(files: [XFile(file.path)], text: shareSubject),
      );
    }
    return file;
  }

  static String _escapeCell(String value) {
    final cleaned = value.replaceAll('"', '""').replaceAll('\n', ' ').trim();
    return '"$cleaned"';
  }
}
// =============================================================================
// ملف lib/main.dart — الجزء (2 من 10): قاعدة البيانات SQLite
// =============================================================================

class DatabaseHelper {
  DatabaseHelper._internal();
  static final DatabaseHelper instance = DatabaseHelper._internal();

  static const String _dbName = 'nebras_soft_pos.db';
  static const int _dbVersion = 4;
  Database? _db;

  Future<Database> get database async {
    if (_db != null) return _db!;
    _db = await _initDatabase();
    return _db!;
  }

  Future<String> getDatabaseFilePath() async {
    if (Platform.isWindows || Platform.isLinux) {
      final supportDir = await getApplicationSupportDirectory();
      if (!await supportDir.exists()) {
        await supportDir.create(recursive: true);
      }
      return p.join(supportDir.path, _dbName);
    }
    final dbDir = await getDatabasesPath();
    return p.join(dbDir, _dbName);
  }

  Future<void> closeAndResetForRestore() async {
    if (_db != null) {
      await _db!.close();
      _db = null;
    }
  }

  Future<Database> _initDatabase() async {
    final path = await getDatabaseFilePath();
    return openDatabase(
      path,
      version: _dbVersion,
      onCreate: _onCreate,
      onUpgrade: _onUpgrade,
    );
  }

  Future<void> _onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE settings (
        key TEXT PRIMARY KEY,
        value TEXT
      )
    ''');

    await db.execute('''
      CREATE TABLE categories (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE products (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        category_id INTEGER,
        barcode TEXT,
        purchase_price REAL DEFAULT 0,
        sale_price REAL DEFAULT 0,
        wholesale_price REAL DEFAULT 0,
        special_price REAL DEFAULT 0,
        stock_quantity REAL DEFAULT 0,
        min_stock REAL DEFAULT 2,
        description TEXT,
        expiry_date TEXT,
        tax_rate TEXT,
        unit_name TEXT,
        unit_pack REAL DEFAULT 0,
        higher_unit TEXT,
        tile_color TEXT,
        image_path TEXT,
        is_active INTEGER DEFAULT 1
      )
    ''');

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

    await db.execute('''
      CREATE TABLE contacts (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        phone TEXT,
        address TEXT,
        type TEXT NOT NULL DEFAULT 'customer',
        balance REAL DEFAULT 0,
        notes TEXT,
        created_at TEXT
      )
    ''');

    await db.execute('''
      CREATE TABLE invoices (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        invoice_number TEXT,
        type TEXT NOT NULL,
        contact_id INTEGER,
        contact_name TEXT,
        subtotal REAL DEFAULT 0,
        discount REAL DEFAULT 0,
        tax REAL DEFAULT 0,
        total REAL DEFAULT 0,
        paid REAL DEFAULT 0,
        remaining REAL DEFAULT 0,
        payment_method TEXT DEFAULT 'cash',
        wallet_name TEXT,
        wallet_ref TEXT,
        notes TEXT,
        created_at TEXT
      )
    ''');

    await db.execute('''
      CREATE TABLE invoice_items (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        invoice_id INTEGER NOT NULL,
        product_id INTEGER,
        product_name TEXT NOT NULL,
        quantity REAL NOT NULL,
        unit_price REAL NOT NULL,
        cost_price REAL DEFAULT 0,
        total REAL NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE cash_transactions (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        type TEXT NOT NULL,
        amount REAL NOT NULL,
        category TEXT,
        description TEXT,
        payment_channel TEXT DEFAULT 'cash',
        wallet_name TEXT,
        wallet_ref TEXT,
        contact_id INTEGER,
        created_at TEXT
      )
    ''');

    const defaultSettings = <String, String>{
      'store_name': 'نبراس SofT',
      'store_phone': '',
      'store_address': '',
      'currency_symbol': 'ريال',
      'exchange_rate': '1',
      'receipt_footer': 'شكراً لتعاملكم معنا',
      'paper_width': '80',
    };
    for (final entry in defaultSettings.entries) {
      await db.insert('settings', {'key': entry.key, 'value': entry.value});
    }

    await db.insert('categories', {'name': 'عام'});
  }

  Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    const productColumns = [
      'wholesale_price REAL DEFAULT 0',
      'special_price REAL DEFAULT 0',
      'min_stock REAL DEFAULT 2',
      'description TEXT',
      'expiry_date TEXT',
      'tax_rate TEXT',
      'unit_name TEXT',
      'unit_pack REAL DEFAULT 0',
      'higher_unit TEXT',
      'tile_color TEXT',
      'image_path TEXT',
      'is_active INTEGER DEFAULT 1',
    ];
    for (final col in productColumns) {
      try {
        await db.execute('ALTER TABLE products ADD COLUMN $col');
      } catch (_) {}
    }

    const extraMigrations = [
      'ALTER TABLE invoices ADD COLUMN wallet_name TEXT',
      'ALTER TABLE invoices ADD COLUMN wallet_ref TEXT',
      "ALTER TABLE cash_transactions ADD COLUMN payment_channel TEXT DEFAULT 'cash'",
      'ALTER TABLE cash_transactions ADD COLUMN wallet_name TEXT',
      'ALTER TABLE cash_transactions ADD COLUMN wallet_ref TEXT',
    ];
    for (final sql in extraMigrations) {
      try {
        await db.execute(sql);
      } catch (_) {}
    }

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

  Future<StrMap> getSettingsMap() async {
    final db = await database;
    final rows = await db.query('settings');
    final map = StrMap();
    for (final r in rows) {
      final k = (r['key'] ?? '').toString();
      if (k.isNotEmpty) {
        map[k] = (r['value'] ?? '').toString();
      }
    }
    return map;
  }

  Future<void> saveSetting(String key, String value) async {
    final db = await database;
    await db.insert(
      'settings',
      {'key': key, 'value': value},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<DbRows> queryAllCategories() async {
    final db = await database;
    return db.query('categories', orderBy: 'id ASC');
  }

  Future<DbRows> queryAllProducts() async {
    final db = await database;
    return db.query('products', where: 'is_active = 1', orderBy: 'id DESC');
  }

  Future<int> insertProduct(DbRow row) async {
    final db = await database;
    return db.insert('products', row);
  }

  Future<void> insertSerialBarcodes(int productId, List<String> barcodes) async {
    if (barcodes.isEmpty) return;
    final db = await database;
    final batch = db.batch();
    for (int i = 0; i < barcodes.length; i++) {
      batch.insert(
        'product_barcodes',
        {
          'product_id': productId,
          'barcode': barcodes[i],
          'serial_index': i + 1,
          'is_sold': 0,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    await batch.commit(noResult: true);
  }

  Future<IntMap> getSerialPackStats(int productId) async {
    final db = await database;
    final rows = await db.rawQuery('''
      SELECT
        COUNT(*) AS total_serials,
        SUM(CASE WHEN is_sold = 0 THEN 1 ELSE 0 END) AS remaining_serials,
        SUM(CASE WHEN is_sold = 1 THEN 1 ELSE 0 END) AS sold_serials
      FROM product_barcodes
      WHERE product_id = ? AND serial_index IS NOT NULL
    ''', [productId]);
    final r = rows.isNotEmpty ? rows.first : <String, Object?>{};
    return {
      'total': int.tryParse((r['total_serials'] ?? 0).toString()) ?? 0,
      'remaining': int.tryParse((r['remaining_serials'] ?? 0).toString()) ?? 0,
      'sold': int.tryParse((r['sold_serials'] ?? 0).toString()) ?? 0,
    };
  }

  Future<DbRow?> findProductByBarcode(String barcode) async {
    final code = barcode.trim();
    if (code.isEmpty) return null;
    final db = await database;

    final serialRows = await db.rawQuery('''
      SELECT p.*, pb.barcode AS matched_barcode, pb.serial_index, pb.is_sold
      FROM product_barcodes pb
      INNER JOIN products p ON p.id = pb.product_id
      WHERE pb.barcode = ? AND p.is_active = 1
      LIMIT 1
    ''', [code]);
    if (serialRows.isNotEmpty) return serialRows.first;

    final rows = await db.query(
      'products',
      where: 'barcode = ? AND is_active = 1',
      whereArgs: [code],
      limit: 1,
    );
    return rows.isNotEmpty ? rows.first : null;
  }

  Future<DbRows> queryContacts({String? type}) async {
    final db = await database;
    if (type != null && type.isNotEmpty) {
      return db.query('contacts', where: 'type = ?', whereArgs: [type], orderBy: 'name ASC');
    }
    return db.query('contacts', orderBy: 'name ASC');
  }

  Future<int> insertContact(DbRow row) async {
    final db = await database;
    final data = DbRow.from(row);
    data['created_at'] ??= DateTime.now().toIso8601String();
    return db.insert('contacts', data);
  }

  Future<void> recordContactPayment({
    required int contactId,
    required String contactType,
    required double amount,
    String notes = '',
  }) async {
    if (amount <= 0) return;
    final db = await database;
    final nowStr = DateTime.now().toIso8601String();

    await db.transaction((txn) async {
      final rows = await txn.query('contacts', where: 'id = ?', whereArgs: [contactId], limit: 1);
      if (rows.isEmpty) return;
      final contact = rows.first;
      final currentBal = (contact['balance'] as num?)?.toDouble() ?? 0.0;
      final nextBal = currentBal - amount;
      final contactName = (contact['name'] ?? '').toString();

      await txn.update('contacts', {'balance': nextBal}, where: 'id = ?', whereArgs: [contactId]);

      final isCustomer = contactType == 'customer';
      await txn.insert('cash_transactions', {
        'type': isCustomer ? 'in' : 'out',
        'amount': amount,
        'category': isCustomer ? 'سند قبض عميل' : 'سند صرف مورد',
        'description': notes.isNotEmpty
            ? '$contactName - $notes'
            : (isCustomer ? 'تحصيل دفعة من العميل: $contactName' : 'سداد دفعة للمورد: $contactName'),
        'payment_channel': 'cash',
        'contact_id': contactId,
        'created_at': nowStr,
      });
    });
  }

  Future<int> createSaleInvoice({
    int? customerId,
    String? customerName,
    required DbRows items,
    double discount = 0.0,
    double tax = 0.0,
    required double paid,
    String paymentMethod = 'cash',
    String walletName = '',
    String walletRef = '',
    String notes = '',
    String? invoiceDate,
  }) async {
    final db = await database;
    final nowStr = invoiceDate ?? DateTime.now().toIso8601String();
    final isWallet = paymentMethod == 'wallet';

    double subtotal = 0.0;
    for (final item in items) {
      subtotal += (item['total'] as num?)?.toDouble() ?? 0.0;
    }
    final total = (subtotal - discount + tax).clamp(0.0, double.infinity);
    final remaining = (total - paid).clamp(0.0, double.infinity);

    return db.transaction((txn) async {
      final invNumber = 'SL-${DateTime.now().millisecondsSinceEpoch % 1000000}';
      final invId = await txn.insert('invoices', {
        'invoice_number': invNumber,
        'type': 'sale',
        'contact_id': customerId,
        'contact_name': customerName ?? 'عميل نقدي',
        'subtotal': subtotal,
        'discount': discount,
        'tax': tax,
        'total': total,
        'paid': paid,
        'remaining': remaining,
        'payment_method': paymentMethod,
        'wallet_name': isWallet ? walletName : '',
        'wallet_ref': isWallet ? walletRef : '',
        'notes': notes,
        'created_at': nowStr,
      });

      for (final item in items) {
        final prodId = item['product_id'] as int?;
        final qty = (item['quantity'] as num?)?.toDouble() ?? 0.0;
        final price = (item['unit_price'] as num?)?.toDouble() ?? 0.0;
        final cost = (item['cost_price'] as num?)?.toDouble() ?? 0.0;
        final lineTotal = (item['total'] as num?)?.toDouble() ?? (qty * price);

        await txn.insert('invoice_items', {
          'invoice_id': invId,
          'product_id': prodId,
          'product_name': (item['product_name'] ?? '').toString(),
          'quantity': qty,
          'unit_price': price,
          'cost_price': cost,
          'total': lineTotal,
        });

        final serialCode = (item['serial_barcode'] ?? '').toString().trim();
        if (serialCode.isNotEmpty) {
          await txn.update(
            'product_barcodes',
            {'is_sold': 1},
            where: 'barcode = ? AND serial_index IS NOT NULL',
            whereArgs: [serialCode],
          );
        }

        if (prodId != null && qty > 0) {
          await txn.rawUpdate(
            'UPDATE products SET stock_quantity = MAX(0, stock_quantity - ?) WHERE id = ?',
            [qty, prodId],
          );
        }
      }

      if (customerId != null && remaining > 0) {
        await txn.rawUpdate('UPDATE contacts SET balance = balance + ? WHERE id = ?', [remaining, customerId]);
      }

      if (paid > 0) {
        await txn.insert('cash_transactions', {
          'type': 'in',
          'amount': paid,
          'category': isWallet ? 'مبيعات محفظة ($walletName)' : 'مبيعات',
          'description': isWallet
              ? 'فاتورة $invNumber | مرجع: $walletRef (${customerName ?? 'عميل نقدي'})'
              : 'فاتورة مبيعات رقم $invNumber (${customerName ?? 'عميل نقدي'})',
          'payment_channel': isWallet ? 'wallet' : 'cash',
          'wallet_name': isWallet ? walletName : '',
          'wallet_ref': isWallet ? walletRef : '',
          'contact_id': customerId,
          'created_at': nowStr,
        });
      }

      return invId;
    });
  }

  Future<int> createPurchaseInvoice({
    int? supplierId,
    String? supplierName,
    required DbRows items,
    double discount = 0.0,
    required double paid,
    String paymentMethod = 'cash',
    String notes = '',
    String? invoiceDate,
  }) async {
    final db = await database;
    final nowStr = invoiceDate ?? DateTime.now().toIso8601String();

    double subtotal = 0.0;
    for (final item in items) {
      subtotal += (item['total'] as num?)?.toDouble() ?? 0.0;
    }
    final total = (subtotal - discount).clamp(0.0, double.infinity);
    final remaining = (total - paid).clamp(0.0, double.infinity);

    return db.transaction((txn) async {
      final invNumber = 'PR-${DateTime.now().millisecondsSinceEpoch % 1000000}';
      final invId = await txn.insert('invoices', {
        'invoice_number': invNumber,
        'type': 'purchase',
        'contact_id': supplierId,
        'contact_name': supplierName ?? 'مورد نقدي',
        'subtotal': subtotal,
        'discount': discount,
        'tax': 0.0,
        'total': total,
        'paid': paid,
        'remaining': remaining,
        'payment_method': paymentMethod,
        'notes': notes,
        'created_at': nowStr,
      });

      for (final item in items) {
        final prodId = item['product_id'] as int?;
        final qty = (item['quantity'] as num?)?.toDouble() ?? 0.0;
        final cost = (item['unit_price'] as num?)?.toDouble() ?? 0.0;
        final lineTotal = (item['total'] as num?)?.toDouble() ?? (qty * cost);

        await txn.insert('invoice_items', {
          'invoice_id': invId,
          'product_id': prodId,
          'product_name': (item['product_name'] ?? '').toString(),
          'quantity': qty,
          'unit_price': cost,
          'cost_price': cost,
          'total': lineTotal,
        });

        if (prodId != null && qty > 0) {
          await txn.rawUpdate(
            'UPDATE products SET stock_quantity = stock_quantity + ?, purchase_price = ? WHERE id = ?',
            [qty, cost, prodId],
          );
        }
      }

      if (supplierId != null && remaining > 0) {
        await txn.rawUpdate('UPDATE contacts SET balance = balance + ? WHERE id = ?', [remaining, supplierId]);
      }

      if (paid > 0) {
        await txn.insert('cash_transactions', {
          'type': 'out',
          'amount': paid,
          'category': 'مشتريات',
          'description': 'فاتورة مشتريات رقم $invNumber (${supplierName ?? 'مورد نقدي'})',
          'payment_channel': 'cash',
          'contact_id': supplierId,
          'created_at': nowStr,
        });
      }

      return invId;
    });
  }

  Future<DbRows> queryInvoices({String? type, String? datePrefix}) async {
    final db = await database;
    final whereParts = <String>[];
    final args = <Object?>[];
    if (type != null && type.isNotEmpty) {
      whereParts.add('type = ?');
      args.add(type);
    }
    if (datePrefix != null && datePrefix.isNotEmpty) {
      whereParts.add('created_at LIKE ?');
      args.add('$datePrefix%');
    }
    return db.query(
      'invoices',
      where: whereParts.isEmpty ? null : whereParts.join(' AND '),
      whereArgs: args.isEmpty ? null : args,
      orderBy: 'id DESC',
    );
  }

  Future<DbRows> queryInvoiceItems(int invoiceId) async {
    final db = await database;
    return db.query('invoice_items', where: 'invoice_id = ?', whereArgs: [invoiceId], orderBy: 'id ASC');
  }

  Future<DbRows> queryCashTransactions({String? datePrefix}) async {
    final db = await database;
    if (datePrefix != null && datePrefix.isNotEmpty) {
      return db.query('cash_transactions', where: 'created_at LIKE ?', whereArgs: ['$datePrefix%'], orderBy: 'id DESC');
    }
    return db.query('cash_transactions', orderBy: 'id DESC');
  }

  Future<int> insertCashTransaction(DbRow row) async {
    final db = await database;
    final data = DbRow.from(row);
    data['payment_channel'] ??= 'cash';
    data['created_at'] ??= DateTime.now().toIso8601String();
    return db.insert('cash_transactions', data);
  }

  Future<NumMap> getFinancialSummary({String? datePrefix}) async {
    final db = await database;
    final dateFilter = (datePrefix != null && datePrefix.isNotEmpty) ? '$datePrefix%' : null;

    Future<double> sumQuery(String sql, [List<Object?>? args]) async {
      final res = await db.rawQuery(sql, args);
      if (res.isEmpty) return 0.0;
      return (res.first.values.first as num?)?.toDouble() ?? 0.0;
    }

    final salesTotal = dateFilter != null
        ? await sumQuery("SELECT COALESCE(SUM(total),0) FROM invoices WHERE type='sale' AND created_at LIKE ?", [dateFilter])
        : await sumQuery("SELECT COALESCE(SUM(total),0) FROM invoices WHERE type='sale'");

    final purchasesTotal = dateFilter != null
        ? await sumQuery("SELECT COALESCE(SUM(total),0) FROM invoices WHERE type='purchase' AND created_at LIKE ?", [dateFilter])
        : await sumQuery("SELECT COALESCE(SUM(total),0) FROM invoices WHERE type='purchase'");

    final grossProfit = dateFilter != null
        ? await sumQuery('''
            SELECT COALESCE(SUM((ii.unit_price - ii.cost_price) * ii.quantity), 0)
            FROM invoice_items ii
            INNER JOIN invoices inv ON inv.id = ii.invoice_id
            WHERE inv.type = 'sale' AND inv.created_at LIKE ?
          ''', [dateFilter])
        : await sumQuery('''
            SELECT COALESCE(SUM((ii.unit_price - ii.cost_price) * ii.quantity), 0)
            FROM invoice_items ii
            INNER JOIN invoices inv ON inv.id = ii.invoice_id
            WHERE inv.type = 'sale'
          ''');

    final expensesTotal = dateFilter != null
        ? await sumQuery("SELECT COALESCE(SUM(amount),0) FROM cash_transactions WHERE type='expense' AND created_at LIKE ?", [dateFilter])
        : await sumQuery("SELECT COALESCE(SUM(amount),0) FROM cash_transactions WHERE type='expense'");

    final cashIn = await sumQuery(
      "SELECT COALESCE(SUM(amount),0) FROM cash_transactions WHERE type='in' AND (payment_channel IS NULL OR payment_channel = 'cash')",
    );
    final cashOut = await sumQuery(
      "SELECT COALESCE(SUM(amount),0) FROM cash_transactions WHERE type IN ('out', 'expense') AND (payment_channel IS NULL OR payment_channel = 'cash')",
    );
    final walletIn = await sumQuery(
      "SELECT COALESCE(SUM(amount),0) FROM cash_transactions WHERE type='in' AND payment_channel = 'wallet'",
    );
    final walletOut = await sumQuery(
      "SELECT COALESCE(SUM(amount),0) FROM cash_transactions WHERE type IN ('out', 'expense') AND payment_channel = 'wallet'",
    );

    final customersDebt = await sumQuery("SELECT COALESCE(SUM(balance),0) FROM contacts WHERE type='customer' AND balance > 0");
    final suppliersDebt = await sumQuery("SELECT COALESCE(SUM(balance),0) FROM contacts WHERE type='supplier' AND balance > 0");
    final inventoryCostValue = await sumQuery("SELECT COALESCE(SUM(stock_quantity * purchase_price),0) FROM products WHERE is_active=1");
    final inventorySaleValue = await sumQuery("SELECT COALESCE(SUM(stock_quantity * sale_price),0) FROM products WHERE is_active=1");

    return {
      'salesTotal': salesTotal,
      'purchasesTotal': purchasesTotal,
      'grossProfit': grossProfit,
      'expensesTotal': expensesTotal,
      'netProfit': grossProfit - expensesTotal,
      'cashIn': cashIn,
      'cashOut': cashOut,
      'cashBalance': cashIn - cashOut,
      'walletIn': walletIn,
      'walletOut': walletOut,
      'walletBalance': walletIn - walletOut,
      'customersDebt': customersDebt,
      'suppliersDebt': suppliersDebt,
      'inventoryCostValue': inventoryCostValue,
      'inventorySaleValue': inventorySaleValue,
    };
  }
}
// =============================================================================
// ملف lib/main.dart — الجزء (3 من 10): قارئ الباركود بالكاميرا
// =============================================================================

class BarcodeScannerScreen extends StatefulWidget {
  final String title;

  const BarcodeScannerScreen({
    super.key,
    this.title = 'مسح الباركود بالكاميرا',
  });

  @override
  State<BarcodeScannerScreen> createState() => _BarcodeScannerScreenState();
}

class _BarcodeScannerScreenState extends State<BarcodeScannerScreen> {
  final MobileScannerController _controller = MobileScannerController(
    detectionSpeed: DetectionSpeed.noDuplicates,
    facing: CameraFacing.back,
    torchEnabled: false,
  );
  bool _handled = false;
  bool _checkingPermission = true;
  bool _permissionGranted = false;
  bool _torchOn = false;

  @override
  void initState() {
    super.initState();
    _initCameraWithPermission();
  }

  Future<void> _initCameraWithPermission() async {
    setState(() => _checkingPermission = true);
    final granted = await AppPermissionsService.ensureCameraPermission(
      openSettingsIfDenied: false,
    );
    if (!mounted) return;
    if (granted) {
      await Future.delayed(const Duration(milliseconds: 300));
      if (!mounted) return;
    }
    setState(() {
      _permissionGranted = granted;
      _checkingPermission = false;
    });
  }

  Future<void> _enterBarcodeManually() async {
    final ctrl = TextEditingController();
    final code = await showDialog<String>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text(
            'إدخال الباركود يدوياً',
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
          content: TextField(
            controller: ctrl,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: 'اكتب أو الصق رقم الباركود',
              border: OutlineInputBorder(),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
              child: const Text('تأكيد'),
            ),
          ],
        ),
      ),
    );
    if (code != null && code.isNotEmpty && mounted && !_handled) {
      _handled = true;
      Navigator.of(context).pop(code);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_handled) return;
    for (final barcode in capture.barcodes) {
      final raw = barcode.rawValue?.trim();
      if (raw != null && raw.isNotEmpty) {
        _handled = true;
        Navigator.of(context).pop(raw);
        break;
      }
    }
  }

  Future<void> _toggleFlash() async {
    try {
      await _controller.toggleTorch();
      if (mounted) {
        setState(() => _torchOn = !_torchOn);
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: _checkingPermission
          ? const Center(child: CircularProgressIndicator(color: Colors.white))
          : !_permissionGranted
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.no_photography, size: 52, color: Colors.orange),
                        const SizedBox(height: 12),
                        const Text(
                          'يلزم السماح بإذن الكاميرا لمسح الباركود.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(height: 14),
                        FilledButton.icon(
                          onPressed: _initCameraWithPermission,
                          icon: const Icon(Icons.refresh),
                          label: const Text('طلب إذن الكاميرا الآن'),
                        ),
                        const SizedBox(height: 8),
                        OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(foregroundColor: Colors.white),
                          onPressed: () async {
                            await AppPermissionsService.ensureCameraPermission(
                              openSettingsIfDenied: true,
                            );
                          },
                          icon: const Icon(Icons.settings),
                          label: const Text('فتح إعدادات التطبيق'),
                        ),
                      ],
                    ),
                  ),
                )
              : Stack(
                  fit: StackFit.expand,
                  children: [
                    MobileScanner(
                      controller: _controller,
                      onDetect: _onDetect,
                      errorBuilder: (context, error) {
                        final errDetail = error.errorDetails?.message ?? error.errorCode.name;
                        return Center(
                          child: Padding(
                            padding: const EdgeInsets.all(20),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.videocam_off, size: 52, color: Colors.redAccent),
                                const SizedBox(height: 12),
                                const Text(
                                  'تعذر تشغيل الكاميرا، تأكد من منح إذن الكاميرا للتطبيق أو أن الكاميرا غير مشغلة بتطبيق آخر.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(fontSize: 14, color: Colors.white),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  'السبب: $errDetail',
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(fontSize: 12, color: Colors.white70),
                                ),
                                const SizedBox(height: 14),
                                FilledButton.icon(
                                  onPressed: _initCameraWithPermission,
                                  icon: const Icon(Icons.refresh),
                                  label: const Text('إعادة تشغيل الكاميرا'),
                                ),
                                const SizedBox(height: 8),
                                OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(foregroundColor: Colors.white),
                                  onPressed: _enterBarcodeManually,
                                  icon: const Icon(Icons.keyboard),
                                  label: const Text('إدخال الباركود يدوياً'),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                    IgnorePointer(
                      child: CustomPaint(
                        painter: _NsScannerViewfinderPainter(),
                        size: Size.infinite,
                      ),
                    ),
                    SafeArea(
                      child: Directionality(
                        textDirection: TextDirection.ltr,
                        child: Align(
                          alignment: Alignment.topCenter,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                  color: const Color(0xFFFF0000),
                                  child: const Text(
                                    'NS-soft-Pos',
                                    style: TextStyle(
                                      color: Colors.black,
                                      fontWeight: FontWeight.w900,
                                      fontStyle: FontStyle.italic,
                                      fontSize: 19,
                                      letterSpacing: 0.3,
                                    ),
                                  ),
                                ),
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    IconButton(
                                      tooltip: 'تبديل الكاميرا',
                                      onPressed: () async {
                                        try {
                                          await _controller.switchCamera();
                                        } catch (_) {}
                                      },
                                      icon: const Icon(
                                        Icons.center_focus_strong,
                                        color: Colors.white,
                                        size: 28,
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                    IconButton(
                                      tooltip: 'تشغيل / إيقاف الفلاش',
                                      onPressed: _toggleFlash,
                                      icon: Icon(
                                        _torchOn ? Icons.flash_on : Icons.flash_off,
                                        color: _torchOn ? const Color(0xFFFACC15) : Colors.white,
                                        size: 28,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    SafeArea(
                      child: Align(
                        alignment: Alignment.bottomCenter,
                        child: Padding(
                          padding: const EdgeInsets.only(bottom: 18, left: 16, right: 16),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              IconButton(
                                style: IconButton.styleFrom(backgroundColor: Colors.black54),
                                tooltip: 'رجوع',
                                icon: const Icon(Icons.arrow_back, color: Colors.white),
                                onPressed: () => Navigator.of(context).pop(),
                              ),
                              TextButton.icon(
                                style: TextButton.styleFrom(
                                  backgroundColor: Colors.black54,
                                  foregroundColor: Colors.white,
                                ),
                                onPressed: _enterBarcodeManually,
                                icon: const Icon(Icons.keyboard, size: 18),
                                label: const Text('إدخال يدوي'),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
    );
  }
}

class _NsScannerViewfinderPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final overlayPaint = Paint()..color = Colors.black.withAlpha(122);
    final boxWidth = size.width * 0.78;
    final boxHeight = size.height * 0.30;
    final left = (size.width - boxWidth) / 2;
    final top = (size.height - boxHeight) / 2;
    final rect = Rect.fromLTWH(left, top, boxWidth, boxHeight);

    final fullPath = Path()..addRect(Rect.fromLTWH(0, 0, size.width, size.height));
    final holePath = Path()..addRRect(RRect.fromRectAndRadius(rect, const Radius.circular(12)));
    final maskPath = Path.combine(PathOperation.difference, fullPath, holePath);
    canvas.drawPath(maskPath, overlayPaint);

    final cornerPaint = Paint()
      ..color = const Color(0xFFEF4444)
      ..strokeWidth = 4.0
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    const cLen = 28.0;
    canvas.drawLine(Offset(left, top + cLen), Offset(left, top), cornerPaint);
    canvas.drawLine(Offset(left, top), Offset(left + cLen, top), cornerPaint);
    canvas.drawLine(Offset(left + boxWidth - cLen, top), Offset(left + boxWidth, top), cornerPaint);
    canvas.drawLine(Offset(left + boxWidth, top), Offset(left + boxWidth, top + cLen), cornerPaint);
    canvas.drawLine(Offset(left, top + boxHeight - cLen), Offset(left, top + boxHeight), cornerPaint);
    canvas.drawLine(Offset(left, top + boxHeight), Offset(left + cLen, top + boxHeight), cornerPaint);
    canvas.drawLine(
      Offset(left + boxWidth - cLen, top + boxHeight),
      Offset(left + boxWidth, top + boxHeight),
      cornerPaint,
    );
    canvas.drawLine(
      Offset(left + boxWidth, top + boxHeight - cLen),
      Offset(left + boxWidth, top + boxHeight),
      cornerPaint,
    );

    final laserPaint = Paint()
      ..color = const Color(0xFFFF1744)
      ..strokeWidth = 2.2;
    final midY = top + (boxHeight / 2);
    canvas.drawLine(Offset(left + 12, midY), Offset(left + boxWidth - 12, midY), laserPaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
// =============================================================================
// ملف lib/main.dart — الجزء (4 من 10): خدمة الطباعة الحرارية والفواتير والسندات
// =============================================================================

class ThermalPrintService {
  static String _escapeHtml(String input) {
    return input
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;')
        .replaceAll('"', '&quot;');
  }

  static Future<void> printInvoiceById(int invoiceId) async {
    final db = await DatabaseHelper.instance.database;
    final invRows = await db.query(
      'invoices',
      where: 'id = ?',
      whereArgs: [invoiceId],
      limit: 1,
    );
    if (invRows.isEmpty) return;
    final items = await DatabaseHelper.instance.queryInvoiceItems(invoiceId);
    await printInvoiceData(invoice: invRows.first, items: items);
  }

  static Future<void> printInvoiceData({
    required DbRow invoice,
    required DbRows items,
  }) async {
    final settings = await DatabaseHelper.instance.getSettingsMap();
    final storeName = _escapeHtml((settings['store_name'] ?? 'نبراس SofT').trim());
    final storePhone = _escapeHtml((settings['store_phone'] ?? '').trim());
    final storeAddress = _escapeHtml((settings['store_address'] ?? '').trim());
    final currency = _escapeHtml((settings['currency_symbol'] ?? 'ريال').trim());
    final footer = _escapeHtml((settings['receipt_footer'] ?? 'شكراً لتعاملكم معنا').trim());
    final paperWidth = (settings['paper_width'] ?? '80').trim();

    final isSale = (invoice['type'] ?? 'sale').toString() == 'sale';
    final invTitle = isSale ? 'فاتورة مبيعات' : 'فاتورة مشتريات';
    final invNumber = _escapeHtml((invoice['invoice_number'] ?? '#${invoice['id'] ?? ''}').toString());
    final contactName = _escapeHtml(
      (invoice['contact_name'] ?? (isSale ? 'عميل نقدي' : 'مورد نقدي')).toString(),
    );
    final rawDate = (invoice['created_at'] ?? DateTime.now().toIso8601String()).toString();
    final formattedDate = rawDate.replaceAll('T', ' ').split('.').first;

    final subtotal = (invoice['subtotal'] as num?)?.toDouble() ?? 0.0;
    final discount = (invoice['discount'] as num?)?.toDouble() ?? 0.0;
    final tax = (invoice['tax'] as num?)?.toDouble() ?? 0.0;
    final total = (invoice['total'] as num?)?.toDouble() ?? 0.0;
    final paid = (invoice['paid'] as num?)?.toDouble() ?? 0.0;
    final remaining = (invoice['remaining'] as num?)?.toDouble() ?? 0.0;
    final notes = _escapeHtml((invoice['notes'] ?? '').toString().trim());
    final paymentMethod = (invoice['payment_method'] ?? 'cash').toString();
    final walletName = _escapeHtml((invoice['wallet_name'] ?? '').toString().trim());
    final walletRef = _escapeHtml((invoice['wallet_ref'] ?? '').toString().trim());

    final itemsHtml = StringBuffer();
    for (final item in items) {
      final pName = _escapeHtml((item['product_name'] ?? '').toString());
      final qty = (item['quantity'] as num?)?.toDouble() ?? 0.0;
      final price = (item['unit_price'] as num?)?.toDouble() ?? 0.0;
      final lineTotal = (item['total'] as num?)?.toDouble() ?? (qty * price);
      final qtyText = qty == qty.roundToDouble() ? qty.toInt().toString() : qty.toStringAsFixed(2);

      itemsHtml.writeln('''
        <tr>
          <td class="pname">$pName</td>
          <td>$qtyText</td>
          <td>${price.toStringAsFixed(2)}</td>
          <td>${lineTotal.toStringAsFixed(2)}</td>
        </tr>
      ''');
    }

    final maxPx = paperWidth == '58' ? '210px' : '290px';
    final html = '''
    <!DOCTYPE html>
    <html dir="rtl" lang="ar">
    <head>
      <meta charset="UTF-8">
      <style>
        body {
          font-family: sans-serif;
          direction: rtl;
          margin: 0 auto;
          padding: 8px;
          max-width: $maxPx;
          color: #000;
          font-size: 12px;
        }
        .center { text-align: center; }
        .store { font-size: 16px; font-weight: bold; margin-bottom: 2px; }
        .sub { font-size: 11px; margin: 1px 0; }
        .badge {
          border-top: 1px dashed #000;
          border-bottom: 1px dashed #000;
          padding: 4px 0;
          margin: 6px 0;
          font-weight: bold;
          font-size: 13px;
          text-align: center;
        }
        .meta { font-size: 11.5px; line-height: 1.5; margin-bottom: 6px; }
        table { width: 100%; border-collapse: collapse; margin-top: 4px; font-size: 11px; }
        th {
          border-top: 1px solid #000;
          border-bottom: 1px solid #000;
          padding: 4px 2px;
          text-align: center;
          font-weight: bold;
        }
        td {
          border-bottom: 1px dotted #888;
          padding: 4px 2px;
          text-align: center;
        }
        td.pname { text-align: right; font-weight: 600; }
        .totals {
          margin-top: 8px;
          border-top: 1px dashed #000;
          padding-top: 6px;
          font-size: 12px;
          line-height: 1.6;
        }
        .grand {
          font-size: 14px;
          font-weight: bold;
          border-top: 1px solid #000;
          border-bottom: 1px solid #000;
          padding: 4px 0;
          margin: 4px 0;
        }
        .footer {
          text-align: center;
          margin-top: 10px;
          border-top: 1px dashed #000;
          padding-top: 6px;
          font-size: 11.5px;
        }
      </style>
    </head>
    <body>
      <div class="center">
        <div class="store">$storeName</div>
        ${storeAddress.isNotEmpty ? '<div class="sub">$storeAddress</div>' : ''}
        ${storePhone.isNotEmpty ? '<div class="sub">هاتف: $storePhone</div>' : ''}
      </div>

      <div class="badge">$invTitle</div>

      <div class="meta">
        <div>رقم الفاتورة: <strong>$invNumber</strong></div>
        <div>التاريخ: $formattedDate</div>
        <div>${isSale ? 'العميل' : 'المورد'}: <strong>$contactName</strong></div>
      </div>

      <table>
        <thead>
          <tr>
            <th style="text-align:right;">الصنف</th>
            <th>الكمية</th>
            <th>السعر</th>
            <th>الإجمالي</th>
          </tr>
        </thead>
        <tbody>
          $itemsHtml
        </tbody>
      </table>

      <div class="totals">
        <div>المجموع الفرعي: <strong>${subtotal.toStringAsFixed(2)} $currency</strong></div>
        ${discount > 0 ? '<div>الخصم: <strong>${discount.toStringAsFixed(2)} $currency</strong></div>' : ''}
        ${tax > 0 ? '<div>الضريبة: <strong>${tax.toStringAsFixed(2)} $currency</strong></div>' : ''}
        <div class="grand">الإجمالي النهائي: ${total.toStringAsFixed(2)} $currency</div>
        <div>المدفوع: <strong>${paid.toStringAsFixed(2)} $currency</strong></div>
        <div>المتبقي (الآجل): <strong>${remaining.toStringAsFixed(2)} $currency</strong></div>
        ${paymentMethod == 'wallet' ? '<div>الدفع الإلكتروني: <strong>$walletName</strong> (مرجع: $walletRef)</div>' : ''}
        ${notes.isNotEmpty ? '<div>ملاحظات: $notes</div>' : ''}
      </div>

      <div class="footer">
        <div>$footer</div>
        <div style="font-size:10px;margin-top:3px;">Nebras SofT Pos</div>
      </div>
    </body>
    </html>
    ''';

    final pageFormat = paperWidth == '58' ? PdfPageFormat.roll57 : PdfPageFormat.roll80;
    await Printing.layoutPdf(
      format: pageFormat,
      onLayout: (format) => Printing.convertHtml(format: format, html: html),
    );
  }

  static Future<void> printVoucher({
    required String title,
    required String partyLabel,
    required String partyName,
    required double amount,
    double? remainingBalance,
    String notes = '',
    String? dateStr,
  }) async {
    final settings = await DatabaseHelper.instance.getSettingsMap();
    final storeName = _escapeHtml((settings['store_name'] ?? 'نبراس SofT').trim());
    final storePhone = _escapeHtml((settings['store_phone'] ?? '').trim());
    final currency = _escapeHtml((settings['currency_symbol'] ?? 'ريال').trim());
    final paperWidth = (settings['paper_width'] ?? '80').trim();
    final formattedDate =
        (dateStr ?? DateTime.now().toIso8601String()).replaceAll('T', ' ').split('.').first;

    final maxPx = paperWidth == '58' ? '210px' : '290px';
    final html = '''
    <!DOCTYPE html>
    <html dir="rtl" lang="ar">
    <head>
      <meta charset="UTF-8">
      <style>
        body {
          font-family: sans-serif;
          direction: rtl;
          margin: 0 auto;
          padding: 10px;
          max-width: $maxPx;
          font-size: 12.5px;
          line-height: 1.6;
        }
        .center { text-align: center; }
        .store { font-size: 16px; font-weight: bold; }
        .title {
          border-top: 1px dashed #000;
          border-bottom: 1px dashed #000;
          padding: 5px 0;
          margin: 8px 0;
          font-size: 14px;
          font-weight: bold;
          text-align: center;
        }
        .amount-box {
          border: 1px solid #000;
          padding: 6px;
          margin: 8px 0;
          text-align: center;
          font-size: 15px;
          font-weight: bold;
        }
      </style>
    </head>
    <body>
      <div class="center">
        <div class="store">$storeName</div>
        ${storePhone.isNotEmpty ? '<div>هاتف: $storePhone</div>' : ''}
      </div>
      <div class="title">${_escapeHtml(title)}</div>
      <div>التاريخ: $formattedDate</div>
      <div>${_escapeHtml(partyLabel)}: <strong>${_escapeHtml(partyName)}</strong></div>
      <div class="amount-box">المبلغ: ${amount.toStringAsFixed(2)} $currency</div>
      ${remainingBalance != null ? '<div>الرصيد المتبقي: <strong>${remainingBalance.toStringAsFixed(2)} $currency</strong></div>' : ''}
      ${notes.trim().isNotEmpty ? '<div>البيان: ${_escapeHtml(notes.trim())}</div>' : ''}
      <div class="center" style="margin-top:12px;border-top:1px dashed #000;padding-top:6px;font-size:11px;">
        Nebras SofT Pos
      </div>
    </body>
    </html>
    ''';

    final pageFormat = paperWidth == '58' ? PdfPageFormat.roll57 : PdfPageFormat.roll80;
    await Printing.layoutPdf(
      format: pageFormat,
      onLayout: (format) => Printing.convertHtml(format: format, html: html),
    );
  }
}
// =============================================================================
// ملف lib/main.dart — الجزء (5 من 10): الواجهة الرئيسية المتجاوبة (جوال + حاسوب)
// =============================================================================

class HomeDashboardScreen extends StatefulWidget {
  const HomeDashboardScreen({super.key});

  @override
  State<HomeDashboardScreen> createState() => _HomeDashboardScreenState();
}

class _HomeDashboardScreenState extends State<HomeDashboardScreen> {
  String _storeName = 'نبراس SofT';
  String _currencySymbol = 'ريال';
  double _todaySales = 0.0;
  double _cashBalance = 0.0;
  int _lowStockCount = 0;
  int _totalProductsCount = 0;
  bool _loading = true;
  int _desktopSelectedIndex = 0;

  @override
  void initState() {
    super.initState();
    nebrasBotVisible.value = true;
    _loadDashboardData();
    RoleManager.loadRoleState();
    unawaited(
      SupabaseSyncService.syncNow().then((ok) {
        if (ok && mounted) _loadDashboardData();
      }),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      NebrasAutoUpdater.checkForUpdates(context, silent: true);
    });
  }

  Future<void> _loadDashboardData() async {
    try {
      final settings = await DatabaseHelper.instance.getSettingsMap();
      final todayPrefix = DateTime.now().toIso8601String().split('T').first;
      final summary = await DatabaseHelper.instance.getFinancialSummary(
        datePrefix: todayPrefix,
      );
      final products = await DatabaseHelper.instance.queryAllProducts();

      int lowCount = 0;
      for (final prod in products) {
        final stock = (prod['stock_quantity'] as num?)?.toDouble() ?? 0.0;
        final minStock = (prod['min_stock'] as num?)?.toDouble() ?? 2.0;
        if (stock <= minStock) {
          lowCount++;
        }
      }

      if (!mounted) return;
      setState(() {
        final savedName = (settings['store_name'] ?? '').trim();
        _storeName = savedName.isEmpty ? 'نبراس SofT' : savedName;
        final savedCurr = (settings['currency_symbol'] ?? '').trim();
        _currencySymbol = savedCurr.isEmpty ? 'ريال' : savedCurr;
        _todaySales = summary['salesTotal'] ?? 0.0;
        _cashBalance = summary['cashBalance'] ?? 0.0;
        _totalProductsCount = products.length;
        _lowStockCount = lowCount;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  Future<void> _openScreen(Widget screen, {int? desktopTabIndex}) async {
    final isDesktop = MediaQuery.of(context).size.width >= 900;
    if (isDesktop && desktopTabIndex != null) {
      setState(() => _desktopSelectedIndex = desktopTabIndex);
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => screen),
    );
    await _loadDashboardData();
  }

  Widget _buildStatCard({
    required String title,
    required String value,
    required IconData icon,
    required Color accentColor,
    VoidCallback? onTap,
  }) {
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFFE5E7EB)),
            boxShadow: const [
              BoxShadow(
                color: Color(0x0D000000),
                blurRadius: 4,
                offset: Offset(0, 2),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF6B7280),
                      ),
                    ),
                  ),
                  Icon(icon, size: 20, color: accentColor),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                  color: accentColor,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildModuleTile({
    required String title,
    required String subtitle,
    required IconData icon,
    required Color color,
    required VoidCallback onTap,
    String? badgeText,
  }) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
      elevation: 1.2,
      shadowColor: const Color(0x1A000000),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0xFFE5E7EB)),
          ),
          child: Stack(
            children: [
              Center(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Container(
                      width: 52,
                      height: 52,
                      decoration: BoxDecoration(
                        color: color.withAlpha(28),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(icon, size: 28, color: color),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      title,
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF1F2937),
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      subtitle,
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: Color(0xFF6B7280),
                      ),
                    ),
                  ],
                ),
              ),
              if (badgeText != null && badgeText.isNotEmpty)
                Positioned(
                  top: 0,
                  left: 0,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(
                      color: const Color(0xFFDC2626),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      badgeText,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDashboardContent({required bool isDesktop}) {
    return Column(
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          decoration: BoxDecoration(
            color: const Color(0xFF1545B5),
            borderRadius: isDesktop
                ? BorderRadius.zero
                : const BorderRadius.vertical(bottom: Radius.circular(20)),
          ),
          child: Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: Colors.white.withAlpha(38),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(
                  Icons.point_of_sale_rounded,
                  color: Colors.white,
                  size: 26,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _storeName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 2),
                    const Text(
                      'Nebras SofT Pos • النظام المحاسبي ونقاط البيع',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: Color(0xFFDBEAFE),
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'تفعيل وضع الكاشير (قفل النظام للعامل)',
                onPressed: () async {
                  final allowed = await RolePasswordService.promptRoleLogin(
                    context,
                    role: 'cashier',
                    roleTitle: 'الكاشير',
                  );
                  if (!allowed || !mounted) return;
                  await RoleManager.enableCashierMode();
                },
                icon: const Icon(Icons.lock_person_rounded, color: Color(0xFFFDE047)),
              ),
              IconButton(
                tooltip: 'مزامنة المبيعات والمخزون مع السحابة',
                onPressed: () async {
                  final ok = await SupabaseSyncService.syncNow();
                  await _loadDashboardData();
                  if (!mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        ok
                            ? 'تمت مزامنة المبيعات والمخزون بنجاح'
                            : 'تعذر الاتصال بالسيرفر، النظام يعمل محلياً',
                      ),
                    ),
                  );
                },
                icon: const Icon(Icons.cloud_sync_rounded, color: Colors.white),
              ),
              IconButton(
                tooltip: 'تحديث البيانات',
                onPressed: _loadDashboardData,
                icon: const Icon(Icons.refresh_rounded, color: Colors.white),
              ),
              if (!isDesktop)
                IconButton(
                  tooltip: 'الإعدادات والنسخ الاحتياطي',
                  onPressed: () => _openScreen(const BackupAndSettingsScreen(), desktopTabIndex: 7),
                  icon: const Icon(Icons.settings_outlined, color: Colors.white),
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
          child: _loading
              ? const LinearProgressIndicator(minHeight: 2)
              : Row(
                  children: [
                    _buildStatCard(
                      title: 'مبيعات اليوم',
                      value: '${_todaySales.toStringAsFixed(1)}$_currencySymbol',
                      icon: Icons.trending_up_rounded,
                      accentColor: const Color(0xFF16A34A),
                      onTap: () => _openScreen(const ReportsScreen(), desktopTabIndex: 6),
                    ),
                    const SizedBox(width: 10),
                    _buildStatCard(
                      title: 'رصيد الصندوق',
                      value: '${_cashBalance.toStringAsFixed(1)}$_currencySymbol',
                      icon: Icons.account_balance_wallet_outlined,
                      accentColor: const Color(0xFF1545B5),
                      onTap: () => _openScreen(const CashboxScreen(), desktopTabIndex: 5),
                    ),
                    const SizedBox(width: 10),
                    _buildStatCard(
                      title: 'نواقص المخزن',
                      value: '$_lowStockCount / $_totalProductsCount',
                      icon: Icons.warning_amber_rounded,
                      accentColor: _lowStockCount > 0
                          ? const Color(0xFFDC2626)
                          : const Color(0xFF4B5563),
                      onTap: () => _openScreen(const InventoryScreen(), desktopTabIndex: 3),
                    ),
                  ],
                ),
        ),
        Expanded(
          child: GridView.count(
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 16),
            crossAxisCount: isDesktop ? 4 : 2,
            mainAxisSpacing: 12,
            crossAxisSpacing: 12,
            childAspectRatio: isDesktop ? 1.35 : 1.18,
            children: [
              _buildModuleTile(
                title: 'المبيعات',
                subtitle: 'نقطة البيع والفواتير',
                icon: Icons.shopping_cart_checkout_rounded,
                color: const Color(0xFF16A34A),
                onTap: () => _openScreen(const SalesScreen(), desktopTabIndex: 1),
              ),
              _buildModuleTile(
                title: 'المشتريات',
                subtitle: 'فواتير الشراء والتوريد',
                icon: Icons.add_shopping_cart_rounded,
                color: const Color(0xFF2563EB),
                onTap: () => _openScreen(const PurchasesScreen(), desktopTabIndex: 2),
              ),
              _buildModuleTile(
                title: 'المخزون',
                subtitle: 'الأصناف والأسعار والباركود',
                icon: Icons.inventory_2_rounded,
                color: const Color(0xFFD97706),
                badgeText: _lowStockCount > 0 ? '$_lowStockCount' : null,
                onTap: () => _openScreen(const InventoryScreen(), desktopTabIndex: 3),
              ),
              _buildModuleTile(
                title: 'العملاء والموردين',
                subtitle: 'الحسابات والديون والسندات',
                icon: Icons.people_alt_rounded,
                color: const Color(0xFF7C3AED),
                onTap: () => _openScreen(const ContactsScreen(), desktopTabIndex: 4),
              ),
              _buildModuleTile(
                title: 'الصندوق والمصاريف',
                subtitle: 'المقبوضات والمصروفات',
                icon: Icons.account_balance_wallet_rounded,
                color: const Color(0xFF0D9488),
                onTap: () => _openScreen(const CashboxScreen(), desktopTabIndex: 5),
              ),
              _buildModuleTile(
                title: 'التقارير والأرباح',
                subtitle: 'كشوفات الأرباح والجرد',
                icon: Icons.bar_chart_rounded,
                color: const Color(0xFFDC2626),
                onTap: () => _openScreen(const ReportsScreen(), desktopTabIndex: 6),
              ),
              _buildModuleTile(
                title: 'النسخ الاحتياطي',
                subtitle: 'الحفظ والاستعادة والإعدادات',
                icon: Icons.backup_rounded,
                color: const Color(0xFF4B5563),
                onTap: () => _openScreen(const BackupAndSettingsScreen(), desktopTabIndex: 7),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildDesktopSidebar() {
    const items = <({String label, IconData icon})>[
      (label: 'الرئيسية', icon: Icons.dashboard_rounded),
      (label: 'المبيعات (الكاشير)', icon: Icons.point_of_sale_rounded),
      (label: 'المشتريات', icon: Icons.add_shopping_cart_rounded),
      (label: 'المخزون', icon: Icons.inventory_2_rounded),
      (label: 'العملاء والموردين', icon: Icons.people_alt_rounded),
      (label: 'الصندوق والمصاريف', icon: Icons.account_balance_wallet_rounded),
      (label: 'التقارير والأرباح', icon: Icons.bar_chart_rounded),
      (label: 'النسخ الاحتياطي والإعدادات', icon: Icons.settings_rounded),
    ];

    return Container(
      width: 240,
      color: const Color(0xFF0F172A),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 18),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: Color(0xFF1E293B))),
            ),
            child: Row(
              children: [
                const NebrasAppLogoWidget(size: 40),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _storeName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                        ),
                      ),
                      const Text(
                        'نسخة سطح المكتب',
                        style: TextStyle(color: Color(0xFF94A3B8), fontSize: 11),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
              itemCount: items.length,
              itemBuilder: (_, idx) {
                final item = items[idx];
                final selected = _desktopSelectedIndex == idx;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Material(
                    color: selected ? const Color(0xFF1545B5) : Colors.transparent,
                    borderRadius: BorderRadius.circular(10),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () {
                        setState(() => _desktopSelectedIndex = idx);
                        if (idx == 0) _loadDashboardData();
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                        child: Row(
                          children: [
                            Icon(
                              item.icon,
                              size: 21,
                              color: selected ? Colors.white : const Color(0xFF94A3B8),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                item.label,
                                style: TextStyle(
                                  color: selected ? Colors.white : const Color(0xFFE2E8F0),
                                  fontWeight: selected ? FontWeight.bold : FontWeight.w500,
                                  fontSize: 13.5,
                                ),
                              ),
                            ),
                            if (idx == 3 && _lowStockCount > 0)
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFDC2626),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(
                                  '$_lowStockCount',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          const Padding(
            padding: EdgeInsets.all(10),
            child: Text(
              'Nebras SofT Pos • Desktop',
              style: TextStyle(color: Color(0xFF64748B), fontSize: 11),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDesktopActivePage() {
    switch (_desktopSelectedIndex) {
      case 1:
        return const SalesScreen();
      case 2:
        return const PurchasesScreen();
      case 3:
        return const InventoryScreen();
      case 4:
        return const ContactsScreen();
      case 5:
        return const CashboxScreen();
      case 6:
        return const ReportsScreen();
      case 7:
        return const BackupAndSettingsScreen();
      default:
        return _buildDashboardContent(isDesktop: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDesktop = MediaQuery.of(context).size.width >= 900;

    return ValueListenableBuilder<bool>(
      valueListenable: RoleManager.isCashierMode,
      builder: (_, isCashier, __) {
        if (isCashier) {
          return const SalesScreen();
        }
        return Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            backgroundColor: const Color(0xFFF3F4F6),
            body: isDesktop
                ? Row(
                    children: [
                      _buildDesktopSidebar(),
                      Expanded(child: _buildDesktopActivePage()),
                    ],
                  )
                : SafeArea(child: _buildDashboardContent(isDesktop: false)),
          ),
        );
      },
    );
  }
}
// =============================================================================
// ملف lib/main.dart — الجزء (6 من 10): شاشة المبيعات المتجاوبة (مع صلاحيات الكاشير)
// =============================================================================

class SalesScreen extends StatefulWidget {
  const SalesScreen({super.key});

  @override
  State<SalesScreen> createState() => _SalesScreenState();
}

class _SalesScreenState extends State<SalesScreen> {
  DbRows _allProducts = [];
  DbRows _categories = [];
  DbRows _customers = [];
  final DbRows _cartItems = [];

  String _currencySymbol = 'ريال';
  double _exchangeRate = 1.0;

  int? _selectedCategoryId;
  int? _selectedCustomerId;
  String? _selectedCustomerName;
  String _priceTier = 'sale_price';
  String _searchQuery = '';
  double _discount = 0.0;
  bool _loading = true;
  bool _saving = false;

  final TextEditingController _searchCtrl = TextEditingController();
  final FocusNode _searchFocus = FocusNode();

  @override
  void initState() {
    super.initState();
    _loadInitialData();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  Future<void> _loadInitialData() async {
    setState(() => _loading = true);
    final settings = await DatabaseHelper.instance.getSettingsMap();
    final products = await DatabaseHelper.instance.queryAllProducts();
    final categories = await DatabaseHelper.instance.queryAllCategories();
    final customers = await DatabaseHelper.instance.queryContacts(type: 'customer');

    if (!mounted) return;
    setState(() {
      _currencySymbol = (settings['currency_symbol'] ?? 'ريال').trim();
      final rate = double.tryParse((settings['exchange_rate'] ?? '1').trim()) ?? 1.0;
      _exchangeRate = rate > 0 ? rate : 1.0;
      _allProducts = products;
      _categories = categories;
      _customers = customers;
      _loading = false;
    });
  }

  double _getProductPriceForTier(DbRow product) {
    final baseSale = (product['sale_price'] as num?)?.toDouble() ?? 0.0;
    if (_priceTier == 'wholesale_price') {
      final w = (product['wholesale_price'] as num?)?.toDouble() ?? 0.0;
      return w > 0 ? w : baseSale;
    }
    if (_priceTier == 'special_price') {
      final s = (product['special_price'] as num?)?.toDouble() ?? 0.0;
      return s > 0 ? s : baseSale;
    }
    return baseSale;
  }

  double get _subtotal {
    double sum = 0.0;
    for (final item in _cartItems) {
      sum += (item['total'] as num?)?.toDouble() ?? 0.0;
    }
    return sum;
  }

  double get _grandTotal {
    final val = _subtotal - _discount;
    return val > 0 ? val : 0.0;
  }

  void _addProductToCart(DbRow product, {double addQty = 1.0}) {
    final isSerial = product['serial_index'] != null;
    final isSold = (int.tryParse((product['is_sold'] ?? 0).toString()) ?? 0) == 1;
    final matchedCode = (product['matched_barcode'] ?? '').toString();

    if (isSerial && isSold) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: const Color(0xFFDC2626),
          content: Text('ممنوع: الباركود التسلسلي ($matchedCode) مباع مسبقاً!'),
        ),
      );
      return;
    }

    if (isSerial && _cartItems.any((e) => e['serial_barcode'] == matchedCode)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('الباركود التسلسلي ($matchedCode) مضاف بالفعل في الفاتورة')),
      );
      return;
    }

    final int? prodId = product['id'] as int?;
    final String name = (product['name'] ?? '').toString();
    final double availableStock = (product['stock_quantity'] as num?)?.toDouble() ?? 0.0;
    final double unitPrice = _getProductPriceForTier(product);
    final double costPrice = (product['purchase_price'] as num?)?.toDouble() ?? 0.0;

    final existingIdx = isSerial
        ? -1
        : _cartItems.indexWhere(
            (item) => item['product_id'] == prodId && prodId != null && (item['serial_barcode'] ?? '').toString().isEmpty,
          );

    if (existingIdx != -1) {
      final currentQty = (_cartItems[existingIdx]['quantity'] as num?)?.toDouble() ?? 0.0;
      final nextQty = currentQty + addQty;
      if (availableStock > 0 && nextQty > availableStock) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('الكمية المتوفرة في المخزن من "$name" هي $availableStock فقط')),
        );
      }
      setState(() {
        _cartItems[existingIdx]['quantity'] = nextQty;
        _cartItems[existingIdx]['unit_price'] = unitPrice;
        _cartItems[existingIdx]['total'] = double.parse((nextQty * unitPrice).toStringAsFixed(2));
      });
    } else {
      if (availableStock <= 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('تنبيه: رصيد "$name" في المخزن صفر')),
        );
      }
      setState(() {
        _cartItems.add({
          'product_id': prodId,
          'product_name': isSerial ? '$name ($matchedCode)' : name,
          'serial_barcode': isSerial ? matchedCode : '',
          'quantity': isSerial ? 1.0 : addQty,
          'unit_price': unitPrice,
          'cost_price': costPrice,
          'total': double.parse(((isSerial ? 1.0 : addQty) * unitPrice).toStringAsFixed(2)),
        });
      });
    }
  }

  Future<void> _onSearchSubmitted(String query) async {
    final code = query.trim();
    if (code.isEmpty) return;

    final byBarcode = await DatabaseHelper.instance.findProductByBarcode(code);
    if (!mounted) return;
    if (byBarcode != null) {
      _addProductToCart(byBarcode);
      _searchCtrl.clear();
      setState(() => _searchQuery = '');
      _searchFocus.requestFocus();
      return;
    }

    final matches = _filteredProducts;
    if (matches.length == 1) {
      _addProductToCart(matches.first);
      _searchCtrl.clear();
      setState(() => _searchQuery = '');
      _searchFocus.requestFocus();
    }
  }

  void _updateCartItemQuantity(int index, double delta) {
    final currentQty = (_cartItems[index]['quantity'] as num?)?.toDouble() ?? 1.0;
    final nextQty = currentQty + delta;
    if (nextQty <= 0) {
      setState(() => _cartItems.removeAt(index));
      return;
    }
    final price = (_cartItems[index]['unit_price'] as num?)?.toDouble() ?? 0.0;
    setState(() {
      _cartItems[index]['quantity'] = nextQty;
      _cartItems[index]['total'] = double.parse((nextQty * price).toStringAsFixed(2));
    });
  }

  Future<void> _editCartItemDialog(int index) async {
    final item = _cartItems[index];
    final qtyCtrl = TextEditingController(
      text: ((item['quantity'] as num?)?.toDouble() ?? 1.0).toString(),
    );
    final priceCtrl = TextEditingController(
      text: ((item['unit_price'] as num?)?.toDouble() ?? 0.0).toString(),
    );

    await showDialog<void>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text(
            (item['product_name'] ?? '').toString(),
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: qtyCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'الكمية',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: priceCtrl,
                enabled: !RoleManager.isCashierMode.value,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  labelText: RoleManager.isCashierMode.value
                      ? 'سعر الوحدة (مقفل للكاشير)'
                      : 'سعر الوحدة',
                  border: const OutlineInputBorder(),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () {
                setState(() => _cartItems.removeAt(index));
                Navigator.of(ctx).pop();
              },
              child: const Text('حذف الصنف', style: TextStyle(color: Color(0xFFDC2626))),
            ),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () {
                final q = double.tryParse(qtyCtrl.text.trim()) ?? 0.0;
                final p = double.tryParse(priceCtrl.text.trim()) ?? 0.0;
                if (q <= 0) {
                  setState(() => _cartItems.removeAt(index));
                } else {
                  setState(() {
                    _cartItems[index]['quantity'] = q;
                    _cartItems[index]['unit_price'] = p;
                    _cartItems[index]['total'] = double.parse((q * p).toStringAsFixed(2));
                  });
                }
                Navigator.of(ctx).pop();
              },
              child: const Text('تحديث'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _scanBarcodeAndAdd() async {
    final code = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => const BarcodeScannerScreen(title: 'مسح باركود للبيع'),
      ),
    );
    if (code == null || code.trim().isEmpty || !mounted) return;

    final product = await DatabaseHelper.instance.findProductByBarcode(code.trim());
    if (!mounted) return;
    if (product != null) {
      _addProductToCart(product);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          duration: const Duration(milliseconds: 900),
          content: Text('تمت إضافة: ${product['name']}'),
        ),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('لم يتم العثور على منتج بالباركود: ${code.trim()}')),
      );
    }
  }

  Future<void> _openCustomerPickerDialog() async {
    final nameCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();

    await showDialog<void>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.white,
          title: const Text(
            'اختيار أو إضافة عميل',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16.5),
          ),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ListTile(
                    dense: true,
                    leading: const Icon(Icons.person_outline, color: Color(0xFF16A34A)),
                    title: const Text('عميل نقدي (بدون اسم)', style: TextStyle(fontWeight: FontWeight.bold)),
                    trailing: _selectedCustomerId == null
                        ? const Icon(Icons.check_circle, color: Color(0xFF16A34A))
                        : null,
                    onTap: () {
                      setState(() {
                        _selectedCustomerId = null;
                        _selectedCustomerName = null;
                      });
                      Navigator.of(ctx).pop();
                    },
                  ),
                  const Divider(),
                  if (_customers.isNotEmpty)
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 190),
                      child: ListView.builder(
                        shrinkWrap: true,
                        itemCount: _customers.length,
                        itemBuilder: (_, idx) {
                          final c = _customers[idx];
                          final cid = c['id'] as int;
                          final bal = (c['balance'] as num?)?.toDouble() ?? 0.0;
                          return ListTile(
                            dense: true,
                            title: Text((c['name'] ?? '').toString(), style: const TextStyle(fontWeight: FontWeight.w600)),
                            subtitle: Text('الرصيد: ${bal.toStringAsFixed(2)} $_currencySymbol'),
                            trailing: _selectedCustomerId == cid
                                ? const Icon(Icons.check_circle, color: Color(0xFF1545B5))
                                : null,
                            onTap: () {
                              setState(() {
                                _selectedCustomerId = cid;
                                _selectedCustomerName = (c['name'] ?? '').toString();
                              });
                              Navigator.of(ctx).pop();
                            },
                          );
                        },
                      ),
                    ),
                  const Divider(),
                  const Align(
                    alignment: Alignment.centerRight,
                    child: Text(
                      'إضافة عميل جديد سريع:',
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                    ),
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'اسم العميل *',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: phoneCtrl,
                          keyboardType: TextInputType.phone,
                          decoration: const InputDecoration(
                            labelText: 'رقم الهاتف',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        onPressed: () async {
                          final cName = nameCtrl.text.trim();
                          if (cName.isEmpty) return;
                          final newId = await DatabaseHelper.instance.insertContact({
                            'name': cName,
                            'phone': phoneCtrl.text.trim(),
                            'type': 'customer',
                            'balance': 0.0,
                          });
                          final updated = await DatabaseHelper.instance.queryContacts(type: 'customer');
                          if (!mounted) return;
                          setState(() {
                            _customers = updated;
                            _selectedCustomerId = newId;
                            _selectedCustomerName = cName;
                          });
                          if (ctx.mounted) Navigator.of(ctx).pop();
                        },
                        child: const Text('إضافة'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _openDiscountDialog() async {
    if (RoleManager.isCashierMode.value) {
      final ok = await RoleManager.verifyManagerPin(
        context,
        title: 'إذن المدير مطلوب لعمل خصم',
      );
      if (!ok || !mounted) return;
    }

    final discCtrl = TextEditingController(text: _discount > 0 ? _discount.toString() : '');
    await showDialog<void>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('خصم على الفاتورة', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
          content: TextField(
            controller: discCtrl,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: 'قيمة الخصم ($_currencySymbol)',
              border: const OutlineInputBorder(),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () {
                setState(() => _discount = 0.0);
                Navigator.of(ctx).pop();
              },
              child: const Text('إلغاء الخصم'),
            ),
            FilledButton(
              onPressed: () {
                final val = double.tryParse(discCtrl.text.trim()) ?? 0.0;
                setState(() => _discount = val < 0 ? 0.0 : val);
                Navigator.of(ctx).pop();
              },
              child: const Text('تطبيق'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openCheckoutDialog() async {
    if (_cartItems.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('السلة فارغة، أضف صنفاً واحداً على الأقل')),
      );
      return;
    }

    final walletConfigs = await WalletConfigHelper.loadAll();
    if (!mounted) return;

    const wallets = WalletConfigHelper.supportedWallets;
    final total = _grandTotal;
    String payMode = 'cash';
    String selectedWallet = wallets.first;
    final paidCtrl = TextEditingController(text: total.toStringAsFixed(2));
    final walletRefCtrl = TextEditingController();
    final notesCtrl = TextEditingController();
    bool printReceipt = true;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final paidVal = (payMode == 'cash' || payMode == 'wallet')
              ? total
              : (payMode == 'credit' ? 0.0 : (double.tryParse(paidCtrl.text.trim()) ?? 0.0));
          final remainingVal = (total - paidVal).clamp(0.0, double.infinity);

          return Directionality(
            textDirection: TextDirection.rtl,
            child: AlertDialog(
              backgroundColor: Colors.white,
              surfaceTintColor: Colors.white,
              title: const Text(
                'إتمام وحفظ فاتورة المبيعات',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17),
              ),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF0FDF4),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFFBBF7D0)),
                      ),
                      child: Column(
                        children: [
                          Text(
                            'الإجمالي المطلوب: ${total.toStringAsFixed(2)} $_currencySymbol',
                            style: const TextStyle(
                              fontSize: 16.5,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFF15803D),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'العميل: ${_selectedCustomerName ?? 'عميل نقدي'}',
                            style: const TextStyle(fontSize: 13, color: Colors.black87),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    SegmentedButton<String>(
                      segments: const [
                        ButtonSegment(value: 'cash', label: Text('نقدي', style: TextStyle(fontSize: 12))),
                        ButtonSegment(value: 'wallet', label: Text('محفظة', style: TextStyle(fontSize: 12))),
                        ButtonSegment(value: 'credit', label: Text('آجل', style: TextStyle(fontSize: 12))),
                        ButtonSegment(value: 'partial', label: Text('جزئي', style: TextStyle(fontSize: 12))),
                      ],
                      selected: {payMode},
                      onSelectionChanged: (sel) {
                        setDialogState(() {
                          payMode = sel.first;
                          if (payMode == 'cash' || payMode == 'wallet') {
                            paidCtrl.text = total.toStringAsFixed(2);
                          } else if (payMode == 'credit') {
                            paidCtrl.text = '0';
                          }
                        });
                      },
                    ),
                    const SizedBox(height: 10),
                    if (payMode == 'wallet') ...[
                      DropdownButtonFormField<String>(
                        value: selectedWallet,
                        decoration: const InputDecoration(
                          labelText: 'اختر المحفظة الإلكترونية *',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                        items: wallets
                            .map((w) => DropdownMenuItem(value: w, child: Text(w)))
                            .toList(),
                        onChanged: (v) {
                          if (v != null) setDialogState(() => selectedWallet = v);
                        },
                      ),
                      Builder(
                        builder: (_) {
                          final cfg = walletConfigs[selectedWallet];
                          final acc = (cfg?['account'] ?? '').trim();
                          final qrPath = (cfg?['qr_path'] ?? '').trim();
                          final hasQr = qrPath.isNotEmpty && File(qrPath).existsSync();
                          if (acc.isEmpty && !hasQr) return const SizedBox.shrink();

                          return Container(
                            margin: const EdgeInsets.only(top: 8),
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF8FAFC),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: const Color(0xFFCBD5E1)),
                            ),
                            child: Column(
                              children: [
                                if (acc.isNotEmpty)
                                  Text(
                                    'رقم الحساب / النقطة: $acc',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 13.5,
                                      color: Color(0xFF0F172A),
                                    ),
                                  ),
                                if (hasQr) ...[
                                  const SizedBox(height: 6),
                                  InkWell(
                                    onTap: () {
                                      showDialog<void>(
                                        context: ctx,
                                        builder: (zCtx) => Dialog(
                                          child: Padding(
                                            padding: const EdgeInsets.all(14),
                                            child: Column(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Text(
                                                  selectedWallet,
                                                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 17),
                                                ),
                                                if (acc.isNotEmpty) ...[
                                                  const SizedBox(height: 4),
                                                  Text(acc, style: const TextStyle(fontSize: 15)),
                                                ],
                                                const SizedBox(height: 10),
                                                Image.file(File(qrPath), width: 280, height: 280, fit: BoxFit.contain),
                                                const SizedBox(height: 8),
                                                TextButton(
                                                  onPressed: () => Navigator.of(zCtx).pop(),
                                                  child: const Text('إغلاق'),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      );
                                    },
                                    child: Column(
                                      children: [
                                        Image.file(File(qrPath), height: 115, width: 115, fit: BoxFit.contain),
                                        const Text(
                                          'اضغط لتكبير رمز QR للعميل',
                                          style: TextStyle(fontSize: 11, color: Color(0xFF0284C7)),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          );
                        },
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: walletRefCtrl,
                        decoration: const InputDecoration(
                          labelText: 'رقم المرجع / العملية *',
                          hintText: 'أدخل رقم الحوالة أو المرجع',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 8),
                    ],
                    if (payMode == 'partial') ...[
                      TextField(
                        controller: paidCtrl,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        onChanged: (_) => setDialogState(() {}),
                        decoration: InputDecoration(
                          labelText: 'المبلغ المدفوع نقداً ($_currencySymbol)',
                          border: const OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 8),
                    ],
                    if (remainingVal > 0)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text(
                          'المتبقي (آجل على العميل): ${remainingVal.toStringAsFixed(2)} $_currencySymbol',
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            color: Color(0xFFDC2626),
                            fontSize: 13.5,
                          ),
                        ),
                      ),
                    TextField(
                      controller: notesCtrl,
                      decoration: const InputDecoration(
                        labelText: 'ملاحظات على الفاتورة (اختياري)',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                    ),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      value: printReceipt,
                      onChanged: (v) => setDialogState(() => printReceipt = v ?? true),
                      title: const Text('طباعة الفاتورة حرارياً بعد الحفظ', style: TextStyle(fontSize: 13.5)),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text('إلغاء'),
                ),
                FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: const Color(0xFF16A34A)),
                  onPressed: _saving
                      ? null
                      : () async {
                          if (payMode == 'wallet' && walletRefCtrl.text.trim().isEmpty) {
                            ScaffoldMessenger.of(ctx).showSnackBar(
                              const SnackBar(content: Text('يرجى إدخال رقم المرجع / العملية للمحفظة')),
                            );
                            return;
                          }
                          if (remainingVal > 0 && _selectedCustomerId == null) {
                            ScaffoldMessenger.of(ctx).showSnackBar(
                              const SnackBar(
                                content: Text('يرجى اختيار اسم العميل أولاً لتسجيل المبلغ الآجل في حسابه'),
                              ),
                            );
                            return;
                          }

                          setState(() => _saving = true);
                          try {
                            final invId = await DatabaseHelper.instance.createSaleInvoice(
                              customerId: _selectedCustomerId,
                              customerName: _selectedCustomerName ?? 'عميل نقدي',
                              items: DbRows.from(_cartItems),
                              discount: _discount,
                              paid: paidVal,
                              paymentMethod: payMode,
                              walletName: payMode == 'wallet' ? selectedWallet : '',
                              walletRef: payMode == 'wallet' ? walletRefCtrl.text.trim() : '',
                              notes: notesCtrl.text.trim(),
                            );
                            unawaited(SupabaseSyncService.pushSaleInvoiceById(invId));

                            if (ctx.mounted) Navigator.of(ctx).pop();
                            setState(() {
                              _cartItems.clear();
                              _discount = 0.0;
                              _selectedCustomerId = null;
                              _selectedCustomerName = null;
                              _saving = false;
                            });
                            await _loadInitialData();

                            if (mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(content: Text('تم حفظ فاتورة المبيعات بنجاح')),
                              );
                            }
                            if (printReceipt) {
                              await ThermalPrintService.printInvoiceById(invId);
                            }
                          } catch (_) {
                            if (mounted) setState(() => _saving = false);
                          }
                        },
                  icon: const Icon(Icons.check_circle_outline),
                  label: const Text('حفظ الفاتورة'),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _openRecentSalesInvoices() async {
    final invoices = await DatabaseHelper.instance.queryInvoices(type: 'sale');
    if (!mounted) return;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.72,
          maxChildSize: 0.92,
          builder: (_, scrollCtrl) => Column(
            children: [
              const Padding(
                padding: EdgeInsets.all(14),
                child: Text(
                  'سجل فواتير المبيعات السابقة',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: invoices.isEmpty
                    ? const Center(child: Text('لا توجد فواتير مبيعات مسجلة بعد'))
                    : ListView.separated(
                        controller: scrollCtrl,
                        itemCount: invoices.length,
                        separatorBuilder: (_, __) => const Divider(height: 1),
                        itemBuilder: (_, idx) {
                          final inv = invoices[idx];
                          final invId = inv['id'] as int;
                          final total = (inv['total'] as num?)?.toDouble() ?? 0.0;
                          final rem = (inv['remaining'] as num?)?.toDouble() ?? 0.0;
                          final dateText = (inv['created_at'] ?? '').toString().replaceAll('T', ' ').split('.').first;

                          return ListTile(
                            title: Text(
                              '${inv['invoice_number']} • ${inv['contact_name'] ?? 'عميل نقدي'}',
                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                            ),
                            subtitle: Text(
                              'الإجمالي: ${total.toStringAsFixed(2)} $_currencySymbol'
                              '${rem > 0 ? ' (متبقي: ${rem.toStringAsFixed(2)})' : ''}\n$dateText',
                              style: const TextStyle(fontSize: 12),
                            ),
                            trailing: IconButton(
                              tooltip: 'إعادة طباعة الفاتورة',
                              icon: const Icon(Icons.print_outlined, color: Color(0xFF1545B5)),
                              onPressed: () => ThermalPrintService.printInvoiceById(invId),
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

  DbRows get _filteredProducts {
    final q = _searchQuery.trim().toLowerCase();
    return _allProducts.where((p) {
      if (_selectedCategoryId != null && p['category_id'] != _selectedCategoryId) {
        return false;
      }
      if (q.isEmpty) return true;
      final name = (p['name'] ?? '').toString().toLowerCase();
      final barcode = (p['barcode'] ?? '').toString().toLowerCase();
      return name.contains(q) || barcode.contains(q);
    }).toList();
  }

  Widget _buildSearchAndTierBar({required bool isDesktop}) {
    final isMobilePlatform = Platform.isAndroid || Platform.isIOS;
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _searchCtrl,
                  focusNode: _searchFocus,
                  onChanged: (v) => setState(() => _searchQuery = v),
                  onSubmitted: _onSearchSubmitted,
                  decoration: InputDecoration(
                    hintText: isDesktop
                        ? 'ابحث بالاسم أو امسح بقارئ الباركود USB ثم Enter (اختصار F2)...'
                        : (_selectedCustomerName != null
                            ? 'العميل: $_selectedCustomerName'
                            : 'ابحث عن صنف أو امسح الباركود...'),
                    prefixIcon: const Icon(Icons.search, size: 20),
                    suffixIcon: _searchQuery.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.close, size: 18),
                            onPressed: () {
                              _searchCtrl.clear();
                              setState(() => _searchQuery = '');
                            },
                          )
                        : null,
                    isDense: true,
                    filled: true,
                    fillColor: const Color(0xFFF3F4F6),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
              if (isMobilePlatform) ...[
                const SizedBox(width: 6),
                IconButton.filled(
                  style: IconButton.styleFrom(backgroundColor: const Color(0xFF1545B5)),
                  tooltip: 'مسح باركود بالكاميرا',
                  icon: const Icon(Icons.qr_code_scanner, color: Colors.white),
                  onPressed: _scanBarcodeAndAdd,
                ),
              ],
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              const Text('التسعيرة: ', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold)),
              ChoiceChip(
                label: const Text('قطاعي 1', style: TextStyle(fontSize: 11.5)),
                selected: _priceTier == 'sale_price',
                onSelected: (_) => setState(() => _priceTier = 'sale_price'),
              ),
              const SizedBox(width: 4),
              ChoiceChip(
                label: const Text('جملة 2', style: TextStyle(fontSize: 11.5)),
                selected: _priceTier == 'wholesale_price',
                onSelected: (_) => setState(() => _priceTier = 'wholesale_price'),
              ),
              const SizedBox(width: 4),
              ChoiceChip(
                label: const Text('خاص 3', style: TextStyle(fontSize: 11.5)),
                selected: _priceTier == 'special_price',
                onSelected: (_) => setState(() => _priceTier = 'special_price'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildDesktopCategoriesBar() {
    if (_categories.isEmpty) return const SizedBox.shrink();
    return Container(
      height: 44,
      color: const Color(0xFFF9FAFB),
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 6),
            child: ChoiceChip(
              label: const Text('الكل', style: TextStyle(fontSize: 12)),
              selected: _selectedCategoryId == null,
              onSelected: (_) => setState(() => _selectedCategoryId = null),
            ),
          ),
          ..._categories.map((cat) {
            final cid = cat['id'] as int;
            return Padding(
              padding: const EdgeInsets.only(left: 6),
              child: ChoiceChip(
                label: Text((cat['name'] ?? '').toString(), style: const TextStyle(fontSize: 12)),
                selected: _selectedCategoryId == cid,
                onSelected: (_) => setState(() => _selectedCategoryId = cid),
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _buildCartPanel({required bool isDesktop}) {
    final secondaryTotal = _exchangeRate > 0 ? (_grandTotal / _exchangeRate) : 0.0;
    return Column(
      children: [
        if (isDesktop)
          Container(
            color: const Color(0xFF1545B5),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: [
                const Icon(Icons.shopping_cart_outlined, color: Colors.white, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _selectedCustomerName != null
                        ? 'الفاتورة • العميل: $_selectedCustomerName'
                        : 'فاتورة المبيعات (عميل نقدي)',
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: 14.5,
                    ),
                  ),
                ),
                TextButton.icon(
                  style: TextButton.styleFrom(foregroundColor: Colors.white),
                  onPressed: _openCustomerPickerDialog,
                  icon: const Icon(Icons.person_add_alt_1, size: 18),
                  label: const Text('العميل'),
                ),
              ],
            ),
          ),
        Container(
          color: const Color(0xFFE5E7EB),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          child: const Row(
            children: [
              Expanded(flex: 4, child: Text('الصنف', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13))),
              Expanded(flex: 2, child: Text('السعر', textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13))),
              Expanded(flex: 3, child: Text('الكمية', textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13))),
              Expanded(flex: 2, child: Text('الإجمالي', textAlign: TextAlign.left, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13))),
            ],
          ),
        ),
        Expanded(
          child: _cartItems.isEmpty
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.shopping_basket_outlined, size: 52, color: Colors.grey.shade400),
                      const SizedBox(height: 8),
                      Text(
                        isDesktop
                            ? 'اضغط على أي صنف من القائمة أو امسح الباركود لإضافته للفاتورة'
                            : 'اضغط على أي صنف أعلاه أو امسح الباركود لإضافته للفاتورة',
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.black54, fontSize: 13),
                      ),
                    ],
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  itemCount: _cartItems.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (_, idx) {
                    final item = _cartItems[idx];
                    final qty = (item['quantity'] as num?)?.toDouble() ?? 1.0;
                    final price = (item['unit_price'] as num?)?.toDouble() ?? 0.0;
                    final lineTotal = (item['total'] as num?)?.toDouble() ?? 0.0;

                    return InkWell(
                      onTap: () => _editCartItemDialog(idx),
                      child: Container(
                        color: Colors.white,
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                        child: Row(
                          children: [
                            Expanded(
                              flex: 4,
                              child: Text(
                                (item['product_name'] ?? '').toString(),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5),
                              ),
                            ),
                            Expanded(
                              flex: 2,
                              child: Text(
                                price.toStringAsFixed(1),
                                textAlign: TextAlign.center,
                                style: const TextStyle(fontSize: 13),
                              ),
                            ),
                            Expanded(
                              flex: 3,
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  InkWell(
                                    onTap: () => _updateCartItemQuantity(idx, 1),
                                    child: const Icon(Icons.add_circle, color: Color(0xFF16A34A), size: 22),
                                  ),
                                  Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 6),
                                    child: Text(
                                      qty == qty.roundToDouble() ? '${qty.toInt()}' : qty.toStringAsFixed(1),
                                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                                    ),
                                  ),
                                  InkWell(
                                    onTap: () => _updateCartItemQuantity(idx, -1),
                                    child: const Icon(Icons.remove_circle, color: Color(0xFFDC2626), size: 22),
                                  ),
                                ],
                              ),
                            ),
                            Expanded(
                              flex: 2,
                              child: Text(
                                lineTotal.toStringAsFixed(1),
                                textAlign: TextAlign.left,
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13.5,
                                  color: Color(0xFF1545B5),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
        Container(
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
          decoration: const BoxDecoration(
            color: Colors.white,
            boxShadow: [
              BoxShadow(
                color: Color(0x14000000),
                blurRadius: 6,
                offset: Offset(0, -2),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  const Text(
                    'الإجمالي:',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFE6EE9C),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: Colors.black38),
                      ),
                      child: Text(
                        '${_grandTotal.toStringAsFixed(2)} $_currencySymbol',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFFD32F2F),
                        ),
                      ),
                    ),
                  ),
                  if (_exchangeRate != 1.0) ...[
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 8),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF3F4F6),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: Colors.black26),
                      ),
                      child: Text(
                        secondaryTotal.toStringAsFixed(2),
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFFD32F2F),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  OutlinedButton.icon(
                    onPressed: _openDiscountDialog,
                    icon: const Icon(Icons.percent, size: 17),
                    label: Text(_discount > 0 ? 'خصم: $_discount' : (isDesktop ? 'خصم (F4)' : 'خصم')),
                  ),
                  const SizedBox(width: 6),
                  if (_cartItems.isNotEmpty)
                    IconButton(
                      tooltip: 'تفريغ السلة',
                      icon: const Icon(Icons.delete_sweep_outlined, color: Color(0xFFDC2626)),
                      onPressed: () => setState(() {
                        _cartItems.clear();
                        _discount = 0.0;
                      }),
                    ),
                  const Spacer(),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF16A34A),
                      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
                    ),
                    onPressed: _openCheckoutDialog,
                    icon: const Icon(Icons.save_outlined),
                    label: Text(
                      isDesktop ? 'حفظ وطباعة (F9)' : 'حفظ وطباعة الفاتورة',
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final products = _filteredProducts;
    final isDesktop = MediaQuery.of(context).size.width >= 900;

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.f2): () => _searchFocus.requestFocus(),
        const SingleActivator(LogicalKeyboardKey.f4): _openDiscountDialog,
        const SingleActivator(LogicalKeyboardKey.f9): _openCheckoutDialog,
      },
      child: Focus(
        autofocus: isDesktop,
        child: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            backgroundColor: const Color(0xFFF3F4F6),
            appBar: AppBar(
              backgroundColor: Colors.white,
              surfaceTintColor: Colors.white,
              titleSpacing: 4,
              title: const Text(
                'المبيعات (نقطة البيع)',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17.5),
              ),
              actions: [
                if (RoleManager.isCashierMode.value)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: FilledButton.tonalIcon(
                      onPressed: () async {
                        final ok = await RolePasswordService.promptRoleLogin(
                          context,
                          role: 'accountant',
                          roleTitle: 'المدير المحاسبي',
                        );
                        if (!ok || !context.mounted) return;
                        await RoleManager.verifyManagerPin(
                          context,
                          title: 'فتح النظام الكامل (المدير)',
                          unlockFullSystem: true,
                        );
                      },
                      icon: const Icon(Icons.admin_panel_settings_outlined, size: 18),
                      label: const Text('دخول المدير'),
                    ),
                  ),
                if (isDesktop)
                  const Center(
                    child: Padding(
                      padding: EdgeInsets.symmetric(horizontal: 10),
                      child: Text(
                        'F2 بحث  •  F4 خصم  •  F9 حفظ وطباعة',
                        style: TextStyle(fontSize: 12, color: Color(0xFF6B7280), fontWeight: FontWeight.w600),
                      ),
                    ),
                  ),
                IconButton(
                  tooltip: 'فواتير المبيعات السابقة',
                  icon: const Icon(Icons.receipt_long_outlined),
                  onPressed: _openRecentSalesInvoices,
                ),
                IconButton(
                  tooltip: 'اختيار العميل',
                  icon: Icon(
                    _selectedCustomerId != null ? Icons.person : Icons.person_add_alt_1_outlined,
                    color: _selectedCustomerId != null ? const Color(0xFF1545B5) : null,
                  ),
                  onPressed: _openCustomerPickerDialog,
                ),
              ],
            ),
            body: isDesktop
                ? Row(
                    children: [
                      Expanded(
                        flex: 6,
                        child: Column(
                          children: [
                            _buildSearchAndTierBar(isDesktop: true),
                            _buildDesktopCategoriesBar(),
                            const Divider(height: 1),
                            Expanded(
                              child: _loading
                                  ? const Center(child: CircularProgressIndicator())
                                  : products.isEmpty
                                      ? const Center(
                                          child: Text(
                                            'لا توجد أصناف مطابقة، أضف منتجاتك من قسم المخزون أولاً',
                                            style: TextStyle(color: Colors.black54),
                                          ),
                                        )
                                      : GridView.builder(
                                          padding: const EdgeInsets.all(10),
                                          gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                                            maxCrossAxisExtent: 175,
                                            childAspectRatio: 1.35,
                                            crossAxisSpacing: 9,
                                            mainAxisSpacing: 9,
                                          ),
                                          itemCount: products.length,
                                          itemBuilder: (_, idx) {
                                            final prod = products[idx];
                                            final price = _getProductPriceForTier(prod);
                                            final qty = (prod['stock_quantity'] as num?)?.toDouble() ?? 0.0;
                                            return Material(
                                              color: Colors.white,
                                              borderRadius: BorderRadius.circular(10),
                                              elevation: 1,
                                              child: InkWell(
                                                borderRadius: BorderRadius.circular(10),
                                                onTap: () => _addProductToCart(prod),
                                                child: Container(
                                                  padding: const EdgeInsets.all(10),
                                                  decoration: BoxDecoration(
                                                    borderRadius: BorderRadius.circular(10),
                                                    border: Border.all(color: const Color(0xFFE5E7EB)),
                                                  ),
                                                  child: Column(
                                                    crossAxisAlignment: CrossAxisAlignment.start,
                                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                                    children: [
                                                      Text(
                                                        (prod['name'] ?? '').toString(),
                                                        maxLines: 2,
                                                        overflow: TextOverflow.ellipsis,
                                                        style: const TextStyle(
                                                          fontWeight: FontWeight.bold,
                                                          fontSize: 13.5,
                                                        ),
                                                      ),
                                                      Row(
                                                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                                        children: [
                                                          Text(
                                                            '${price.toStringAsFixed(1)} $_currencySymbol',
                                                            style: const TextStyle(
                                                              color: Color(0xFF16A34A),
                                                              fontWeight: FontWeight.bold,
                                                              fontSize: 13,
                                                            ),
                                                          ),
                                                          Text(
                                                            'مخزن: ${qty.toInt()}',
                                                            style: TextStyle(
                                                              fontSize: 11,
                                                              color: qty <= 2 ? const Color(0xFFDC2626) : Colors.black54,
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
                        ),
                      ),
                      const VerticalDivider(width: 1),
                      Expanded(
                        flex: 5,
                        child: _buildCartPanel(isDesktop: true),
                      ),
                    ],
                  )
                : Column(
                    children: [
                      _buildSearchAndTierBar(isDesktop: false),
                      SizedBox(
                        height: 82,
                        child: _loading
                            ? const Center(child: CircularProgressIndicator())
                            : products.isEmpty
                                ? const Center(
                                    child: Text(
                                      'لا توجد أصناف في المخزن، أضف منتجاتك من قسم المخزون أولاً',
                                      style: TextStyle(fontSize: 12.5, color: Colors.black54),
                                    ),
                                  )
                                : ListView.builder(
                                    scrollDirection: Axis.horizontal,
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                                    itemCount: products.length,
                                    itemBuilder: (_, idx) {
                                      final prod = products[idx];
                                      final price = _getProductPriceForTier(prod);
                                      final qty = (prod['stock_quantity'] as num?)?.toDouble() ?? 0.0;
                                      return Container(
                                        width: 132,
                                        margin: const EdgeInsets.only(left: 7),
                                        child: Material(
                                          color: Colors.white,
                                          borderRadius: BorderRadius.circular(10),
                                          elevation: 1,
                                          child: InkWell(
                                            borderRadius: BorderRadius.circular(10),
                                            onTap: () => _addProductToCart(prod),
                                            child: Padding(
                                              padding: const EdgeInsets.all(7),
                                              child: Column(
                                                crossAxisAlignment: CrossAxisAlignment.start,
                                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                                children: [
                                                  Text(
                                                    (prod['name'] ?? '').toString(),
                                                    maxLines: 1,
                                                    overflow: TextOverflow.ellipsis,
                                                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5),
                                                  ),
                                                  Row(
                                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                                    children: [
                                                      Text(
                                                        price.toStringAsFixed(1),
                                                        style: const TextStyle(
                                                          color: Color(0xFF16A34A),
                                                          fontWeight: FontWeight.bold,
                                                          fontSize: 12.5,
                                                        ),
                                                      ),
                                                      Text(
                                                        'مخزن: ${qty.toInt()}',
                                                        style: const TextStyle(fontSize: 10.5, color: Colors.black54),
                                                      ),
                                                    ],
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                      ),
                      Expanded(child: _buildCartPanel(isDesktop: false)),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}
// =============================================================================
// ملف lib/main.dart — الجزء (7 من 10): شاشة المشتريات والتوريد (PurchasesScreen)
// =============================================================================

class PurchasesScreen extends StatefulWidget {
  const PurchasesScreen({super.key});

  @override
  State<PurchasesScreen> createState() => _PurchasesScreenState();
}

class _PurchasesScreenState extends State<PurchasesScreen> {
  DbRows _allProducts = [];
  DbRows _suppliers = [];
  final DbRows _cartItems = [];

  String _currencySymbol = 'ريال';
  int? _selectedSupplierId;
  String? _selectedSupplierName;
  String _searchQuery = '';
  double _discount = 0.0;
  bool _loading = true;
  bool _saving = false;

  final TextEditingController _searchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadData() async {
    setState(() => _loading = true);
    final settings = await DatabaseHelper.instance.getSettingsMap();
    final products = await DatabaseHelper.instance.queryAllProducts();
    final suppliers = await DatabaseHelper.instance.queryContacts(type: 'supplier');
    if (!mounted) return;
    setState(() {
      _currencySymbol = (settings['currency_symbol'] ?? 'ريال').trim();
      _allProducts = products;
      _suppliers = suppliers;
      _loading = false;
    });
  }

  double get _subtotal {
    double sum = 0.0;
    for (final item in _cartItems) {
      sum += (item['total'] as num?)?.toDouble() ?? 0.0;
    }
    return sum;
  }

  double get _grandTotal {
    final val = _subtotal - _discount;
    return val > 0 ? val : 0.0;
  }

  void _addProductToPurchaseCart(DbRow product, {double addQty = 1.0}) {
    final prodId = product['id'] as int?;
    final name = (product['name'] ?? '').toString();
    final costPrice = (product['purchase_price'] as num?)?.toDouble() ?? 0.0;

    final idx = _cartItems.indexWhere((e) => e['product_id'] == prodId && prodId != null);
    if (idx != -1) {
      final currentQty = (_cartItems[idx]['quantity'] as num?)?.toDouble() ?? 0.0;
      final nextQty = currentQty + addQty;
      final unitCost = (_cartItems[idx]['unit_price'] as num?)?.toDouble() ?? costPrice;
      setState(() {
        _cartItems[idx]['quantity'] = nextQty;
        _cartItems[idx]['total'] = double.parse((nextQty * unitCost).toStringAsFixed(2));
      });
    } else {
      setState(() {
        _cartItems.add({
          'product_id': prodId,
          'product_name': name,
          'quantity': addQty,
          'unit_price': costPrice,
          'total': double.parse((addQty * costPrice).toStringAsFixed(2)),
        });
      });
    }
  }

  Future<void> _editCartItemDialog(int index) async {
    final item = _cartItems[index];
    final qtyCtrl = TextEditingController(
      text: ((item['quantity'] as num?)?.toDouble() ?? 1.0).toString(),
    );
    final costCtrl = TextEditingController(
      text: ((item['unit_price'] as num?)?.toDouble() ?? 0.0).toString(),
    );

    await showDialog<void>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text(
            (item['product_name'] ?? '').toString(),
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: qtyCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'الكمية المشتراة',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: costCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'سعر الشراء (التكلفة للوحدة)',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () {
                setState(() => _cartItems.removeAt(index));
                Navigator.of(ctx).pop();
              },
              child: const Text('حذف', style: TextStyle(color: Color(0xFFDC2626))),
            ),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () {
                final q = double.tryParse(qtyCtrl.text.trim()) ?? 0.0;
                final c = double.tryParse(costCtrl.text.trim()) ?? 0.0;
                if (q <= 0) {
                  setState(() => _cartItems.removeAt(index));
                } else {
                  setState(() {
                    _cartItems[index]['quantity'] = q;
                    _cartItems[index]['unit_price'] = c;
                    _cartItems[index]['total'] = double.parse((q * c).toStringAsFixed(2));
                  });
                }
                Navigator.of(ctx).pop();
              },
              child: const Text('تحديث'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openSupplierPickerDialog() async {
    final nameCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();

    await showDialog<void>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('اختيار أو إضافة مورد', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16.5)),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ListTile(
                    dense: true,
                    leading: const Icon(Icons.storefront_outlined, color: Color(0xFF2563EB)),
                    title: const Text('مورد نقدي (بدون اسم)', style: TextStyle(fontWeight: FontWeight.bold)),
                    trailing: _selectedSupplierId == null
                        ? const Icon(Icons.check_circle, color: Color(0xFF2563EB))
                        : null,
                    onTap: () {
                      setState(() {
                        _selectedSupplierId = null;
                        _selectedSupplierName = null;
                      });
                      Navigator.of(ctx).pop();
                    },
                  ),
                  const Divider(),
                  if (_suppliers.isNotEmpty)
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 180),
                      child: ListView.builder(
                        shrinkWrap: true,
                        itemCount: _suppliers.length,
                        itemBuilder: (_, idx) {
                          final s = _suppliers[idx];
                          final sid = s['id'] as int;
                          final bal = (s['balance'] as num?)?.toDouble() ?? 0.0;
                          return ListTile(
                            dense: true,
                            title: Text((s['name'] ?? '').toString(), style: const TextStyle(fontWeight: FontWeight.w600)),
                            subtitle: Text('الرصيد المستحق له: ${bal.toStringAsFixed(2)} $_currencySymbol'),
                            trailing: _selectedSupplierId == sid
                                ? const Icon(Icons.check_circle, color: Color(0xFF1545B5))
                                : null,
                            onTap: () {
                              setState(() {
                                _selectedSupplierId = sid;
                                _selectedSupplierName = (s['name'] ?? '').toString();
                              });
                              Navigator.of(ctx).pop();
                            },
                          );
                        },
                      ),
                    ),
                  const Divider(),
                  TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'اسم مورد جديد *',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: phoneCtrl,
                          keyboardType: TextInputType.phone,
                          decoration: const InputDecoration(
                            labelText: 'رقم الهاتف',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        onPressed: () async {
                          final sName = nameCtrl.text.trim();
                          if (sName.isEmpty) return;
                          final newId = await DatabaseHelper.instance.insertContact({
                            'name': sName,
                            'phone': phoneCtrl.text.trim(),
                            'type': 'supplier',
                            'balance': 0.0,
                          });
                          final updated = await DatabaseHelper.instance.queryContacts(type: 'supplier');
                          if (!mounted) return;
                          setState(() {
                            _suppliers = updated;
                            _selectedSupplierId = newId;
                            _selectedSupplierName = sName;
                          });
                          if (ctx.mounted) Navigator.of(ctx).pop();
                        },
                        child: const Text('إضافة'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _openSavePurchaseDialog() async {
    if (_cartItems.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('أضف صنفاً واحداً على الأقل لفاتورة المشتريات')),
      );
      return;
    }

    final total = _grandTotal;
    String payMode = 'cash';
    final paidCtrl = TextEditingController(text: total.toStringAsFixed(2));
    final notesCtrl = TextEditingController();

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final paidVal = payMode == 'cash'
              ? total
              : (payMode == 'credit' ? 0.0 : (double.tryParse(paidCtrl.text.trim()) ?? 0.0));
          final remainingVal = (total - paidVal).clamp(0.0, double.infinity);

          return Directionality(
            textDirection: TextDirection.rtl,
            child: AlertDialog(
              title: const Text('حفظ فاتورة المشتريات', style: TextStyle(fontWeight: FontWeight.bold)),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'الإجمالي: ${total.toStringAsFixed(2)} $_currencySymbol',
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: Color(0xFF1545B5)),
                    ),
                    const SizedBox(height: 4),
                    Text('المورد: ${_selectedSupplierName ?? 'مورد نقدي'}'),
                    const SizedBox(height: 10),
                    SegmentedButton<String>(
                      segments: const [
                        ButtonSegment(value: 'cash', label: Text('نقدي')),
                        ButtonSegment(value: 'credit', label: Text('آجل')),
                        ButtonSegment(value: 'partial', label: Text('جزئي')),
                      ],
                      selected: {payMode},
                      onSelectionChanged: (sel) {
                        setDialogState(() {
                          payMode = sel.first;
                          if (payMode == 'cash') {
                            paidCtrl.text = total.toStringAsFixed(2);
                          } else if (payMode == 'credit') {
                            paidCtrl.text = '0';
                          }
                        });
                      },
                    ),
                    const SizedBox(height: 10),
                    if (payMode == 'partial') ...[
                      TextField(
                        controller: paidCtrl,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        onChanged: (_) => setDialogState(() {}),
                        decoration: InputDecoration(
                          labelText: 'المبلغ المدفوع للمورد ($_currencySymbol)',
                          border: const OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 8),
                    ],
                    if (remainingVal > 0)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text(
                          'المتبقي للمورد: ${remainingVal.toStringAsFixed(2)} $_currencySymbol',
                          style: const TextStyle(color: Color(0xFFDC2626), fontWeight: FontWeight.bold),
                        ),
                      ),
                    TextField(
                      controller: notesCtrl,
                      decoration: const InputDecoration(
                        labelText: 'ملاحظات (اختياري)',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text('إلغاء'),
                ),
                FilledButton.icon(
                  onPressed: _saving
                      ? null
                      : () async {
                          if (remainingVal > 0 && _selectedSupplierId == null) {
                            ScaffoldMessenger.of(ctx).showSnackBar(
                              const SnackBar(content: Text('اختر اسم المورد أولاً لتسجيل المبلغ الآجل')),
                            );
                            return;
                          }
                          setState(() => _saving = true);
                          try {
                            await DatabaseHelper.instance.createPurchaseInvoice(
                              supplierId: _selectedSupplierId,
                              supplierName: _selectedSupplierName ?? 'مورد نقدي',
                              items: DbRows.from(_cartItems),
                              discount: _discount,
                              paid: paidVal,
                              paymentMethod: payMode,
                              notes: notesCtrl.text.trim(),
                            );
                            if (ctx.mounted) Navigator.of(ctx).pop();
                            setState(() {
                              _cartItems.clear();
                              _discount = 0.0;
                              _selectedSupplierId = null;
                              _selectedSupplierName = null;
                              _saving = false;
                            });
                            await _loadData();
                            if (mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(content: Text('تم حفظ فاتورة المشتريات وتحديث المخزون بنجاح')),
                              );
                            }
                          } catch (_) {
                            if (mounted) setState(() => _saving = false);
                          }
                        },
                  icon: const Icon(Icons.save_outlined),
                  label: const Text('حفظ وتوريد للمخزن'),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _openRecentPurchaseInvoices() async {
    final invoices = await DatabaseHelper.instance.queryInvoices(type: 'purchase');
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.7,
          builder: (_, scrollCtrl) => Column(
            children: [
              const Padding(
                padding: EdgeInsets.all(14),
                child: Text('سجل فواتير المشتريات', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
              ),
              const Divider(height: 1),
              Expanded(
                child: invoices.isEmpty
                    ? const Center(child: Text('لا توجد فواتير مشتريات مسجلة بعد'))
                    : ListView.separated(
                        controller: scrollCtrl,
                        itemCount: invoices.length,
                        separatorBuilder: (_, __) => const Divider(height: 1),
                        itemBuilder: (_, idx) {
                          final inv = invoices[idx];
                          final invId = inv['id'] as int;
                          final total = (inv['total'] as num?)?.toDouble() ?? 0.0;
                          final dateText = (inv['created_at'] ?? '').toString().replaceAll('T', ' ').split('.').first;
                          return ListTile(
                            title: Text('${inv['invoice_number']} • ${inv['contact_name'] ?? 'مورد نقدي'}'),
                            subtitle: Text('الإجمالي: ${total.toStringAsFixed(2)} $_currencySymbol • $dateText'),
                            trailing: IconButton(
                              icon: const Icon(Icons.print_outlined, color: Color(0xFF1545B5)),
                              onPressed: () => ThermalPrintService.printInvoiceById(invId),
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

  DbRows get _filteredProducts {
    final q = _searchQuery.trim().toLowerCase();
    if (q.isEmpty) return _allProducts;
    return _allProducts.where((p) {
      final name = (p['name'] ?? '').toString().toLowerCase();
      final barcode = (p['barcode'] ?? '').toString().toLowerCase();
      return name.contains(q) || barcode.contains(q);
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final products = _filteredProducts;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: const Color(0xFFF3F4F6),
        appBar: AppBar(
          title: const Text('المشتريات والتوريد', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17.5)),
          actions: [
            IconButton(
              tooltip: 'فواتير المشتريات السابقة',
              icon: const Icon(Icons.receipt_long_outlined),
              onPressed: _openRecentPurchaseInvoices,
            ),
            IconButton(
              tooltip: 'اختيار المورد',
              icon: Icon(
                _selectedSupplierId != null ? Icons.storefront : Icons.add_business_outlined,
                color: _selectedSupplierId != null ? const Color(0xFF2563EB) : null,
              ),
              onPressed: _openSupplierPickerDialog,
            ),
          ],
        ),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(10),
              child: TextField(
                controller: _searchCtrl,
                onChanged: (v) => setState(() => _searchQuery = v),
                decoration: InputDecoration(
                  hintText: _selectedSupplierName != null
                      ? 'المورد: $_selectedSupplierName • ابحث عن صنف...'
                      : 'ابحث عن صنف لتوريده للمخزن...',
                  prefixIcon: const Icon(Icons.search),
                  isDense: true,
                  filled: true,
                  fillColor: Colors.white,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                ),
              ),
            ),
            SizedBox(
              height: 82,
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : ListView.builder(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      itemCount: products.length,
                      itemBuilder: (_, idx) {
                        final prod = products[idx];
                        final cost = (prod['purchase_price'] as num?)?.toDouble() ?? 0.0;
                        return Container(
                          width: 145,
                          margin: const EdgeInsets.only(left: 8),
                          child: Material(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(10),
                            elevation: 1,
                            child: InkWell(
                              borderRadius: BorderRadius.circular(10),
                              onTap: () => _addProductToPurchaseCart(prod),
                              child: Padding(
                                padding: const EdgeInsets.all(8),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text(
                                      (prod['name'] ?? '').toString(),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                                    ),
                                    Text(
                                      'التكلفة: ${cost.toStringAsFixed(1)} $_currencySymbol',
                                      style: const TextStyle(fontSize: 12, color: Color(0xFF2563EB)),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: _cartItems.isEmpty
                  ? const Center(child: Text('اختر الأصناف أعلاه لإضافتها لفاتورة المشتريات'))
                  : ListView.separated(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      itemCount: _cartItems.length,
                      separatorBuilder: (_, __) => const Divider(height: 1),
                      itemBuilder: (_, idx) {
                        final item = _cartItems[idx];
                        final qty = (item['quantity'] as num?)?.toDouble() ?? 1.0;
                        final cost = (item['unit_price'] as num?)?.toDouble() ?? 0.0;
                        final total = (item['total'] as num?)?.toDouble() ?? 0.0;
                        return ListTile(
                          tileColor: Colors.white,
                          onTap: () => _editCartItemDialog(idx),
                          title: Text((item['product_name'] ?? '').toString(), style: const TextStyle(fontWeight: FontWeight.bold)),
                          subtitle: Text('الكمية: $qty × التكلفة: ${cost.toStringAsFixed(2)}'),
                          trailing: Text(
                            '${total.toStringAsFixed(2)} $_currencySymbol',
                            style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF2563EB)),
                          ),
                        );
                      },
                    ),
            ),
            Container(
              padding: const EdgeInsets.all(12),
              color: Colors.white,
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'الإجمالي: ${_grandTotal.toStringAsFixed(2)} $_currencySymbol',
                      style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.bold, color: Color(0xFF1545B5)),
                    ),
                  ),
                  FilledButton.icon(
                    onPressed: _openSavePurchaseDialog,
                    icon: const Icon(Icons.save_outlined),
                    label: const Text('حفظ المشتريات'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
// =============================================================================
// ملف lib/main.dart — الجزء (8 من 10): شاشة المخزون الشجرية (InventoryScreen)
// =============================================================================

class InventoryScreen extends StatefulWidget {
  final bool openAddDialogOnStart;

  const InventoryScreen({
    super.key,
    this.openAddDialogOnStart = false,
  });

  @override
  State<InventoryScreen> createState() => _InventoryScreenState();
}

class _InventoryScreenState extends State<InventoryScreen> {
  DbRows _products = [];
  DbRows _categories = [];
  String _currencySymbol = 'ريال';
  String _searchQuery = '';
  bool _onlyLowStock = false;
  bool _loading = true;

  // null = عرض الشجرة (التصنيفات)، قيمة رقمية = عرض منتجات تصنيف محدد، -1 = عرض كل المنتجات
  int? _activeCategoryViewId;
  String _activeCategoryViewName = '';

  @override
  void initState() {
    super.initState();
    _loadInventory().then((_) {
      if (widget.openAddDialogOnStart && mounted) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _openProductForm();
        });
      }
    });
  }

  Future<void> _loadInventory() async {
    setState(() => _loading = true);
    final settings = await DatabaseHelper.instance.getSettingsMap();
    final products = await DatabaseHelper.instance.queryAllProducts();
    final categories = await DatabaseHelper.instance.queryAllCategories();
    if (!mounted) return;
    setState(() {
      _currencySymbol = (settings['currency_symbol'] ?? 'ريال').trim();
      _products = products;
      _categories = categories;
      _loading = false;
    });
  }

  Future<void> _openAddCategoryDialog() async {
    final catCtrl = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.white,
          title: const Text('إضافة تصنيف جديد', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16.5)),
          content: TextField(
            controller: catCtrl,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: 'اسم التصنيف (مثال: هواتف، إكسسوارات، شواحن)',
              isDense: true,
              border: OutlineInputBorder(),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('إلغاء')),
            FilledButton(
              onPressed: () async {
                final name = catCtrl.text.trim();
                if (name.isEmpty) return;
                final db = await DatabaseHelper.instance.database;
                await db.insert('categories', {'name': name});
                if (ctx.mounted) Navigator.of(ctx).pop();
                await _loadInventory();
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('تمت إضافة التصنيف "$name" بنجاح')),
                  );
                }
              },
              child: const Text('إضافة التصنيف'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openEditCategoryDialog({
    required int categoryId,
    required String currentName,
  }) async {
    final catCtrl = TextEditingController(text: currentName);
    await showDialog<void>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.white,
          title: const Text('تعديل اسم التصنيف', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16.5)),
          content: TextField(
            controller: catCtrl,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: 'الاسم الجديد للتصنيف',
              isDense: true,
              border: OutlineInputBorder(),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('إلغاء')),
            FilledButton(
              onPressed: () async {
                final newName = catCtrl.text.trim();
                if (newName.isEmpty) return;
                final db = await DatabaseHelper.instance.database;
                await db.update(
                  'categories',
                  {'name': newName},
                  where: 'id = ?',
                  whereArgs: [categoryId],
                );
                if (ctx.mounted) Navigator.of(ctx).pop();
                await _loadInventory();
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('تم تعديل اسم التصنيف إلى "$newName"')),
                  );
                }
              },
              child: const Text('حفظ التعديل'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _confirmDeleteCategory({
    required int categoryId,
    required String categoryName,
    required int productCount,
  }) async {
    if (_categories.length <= 1) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('لا يمكن حذف التصنيف الوحيد في النظام')),
      );
      return;
    }

    final fallbackCat = _categories.firstWhere((c) => c['id'] != categoryId);
    final fallbackId = fallbackCat['id'] as int;
    final fallbackName = (fallbackCat['name'] ?? '').toString();

    await showDialog<void>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.white,
          title: const Text('تأكيد حذف التصنيف', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16.5)),
          content: Text(
            productCount > 0
                ? 'هل تريد حذف تصنيف "$categoryName"؟\nسيتم نقل جميع المنتجات الموجودة بداخله ($productCount منتج) تلقائياً إلى تصنيف "$fallbackName" دون فقدان أي منتج.'
                : 'هل أنت متأكد من حذف تصنيف "$categoryName"؟',
            style: const TextStyle(fontSize: 13.5, height: 1.5),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('إلغاء')),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: const Color(0xFFDC2626)),
              onPressed: () async {
                final db = await DatabaseHelper.instance.database;
                if (productCount > 0) {
                  await db.update(
                    'products',
                    {'category_id': fallbackId},
                    where: 'category_id = ?',
                    whereArgs: [categoryId],
                  );
                }
                await db.delete('categories', where: 'id = ?', whereArgs: [categoryId]);
                if (ctx.mounted) Navigator.of(ctx).pop();
                await _loadInventory();
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('تم حذف تصنيف "$categoryName" بنجاح')),
                  );
                }
              },
              child: const Text('حذف التصنيف'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openProductForm({DbRow? existing, int? defaultCategoryId}) async {
    final isEdit = existing != null;
    final nameCtrl = TextEditingController(text: (existing?['name'] ?? '').toString());
    final barcodeCtrl = TextEditingController(text: (existing?['barcode'] ?? '').toString());
    final costCtrl = TextEditingController(text: ((existing?['purchase_price'] as num?)?.toDouble() ?? 0.0).toString());
    final saleCtrl = TextEditingController(text: ((existing?['sale_price'] as num?)?.toDouble() ?? 0.0).toString());
    final wholesaleCtrl = TextEditingController(text: ((existing?['wholesale_price'] as num?)?.toDouble() ?? 0.0).toString());
    final specialCtrl = TextEditingController(text: ((existing?['special_price'] as num?)?.toDouble() ?? 0.0).toString());
    final stockCtrl = TextEditingController(text: ((existing?['stock_quantity'] as num?)?.toDouble() ?? 0.0).toString());
    final minStockCtrl = TextEditingController(text: ((existing?['min_stock'] as num?)?.toDouble() ?? 2.0).toString());
    final packCountCtrl = TextEditingController(text: '28');
    bool enableSerial = false;
    int? selectedCatId = existing?['category_id'] as int? ??
        defaultCategoryId ??
        (_categories.isNotEmpty ? _categories.first['id'] as int? : null);

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            backgroundColor: Colors.white,
            surfaceTintColor: Colors.white,
            title: Text(
              isEdit ? 'تعديل بيانات المنتج' : 'إضافة منتج جديد للمخزون',
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16.5),
            ),
            content: SizedBox(
              width: 440,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: nameCtrl,
                      decoration: const InputDecoration(
                        labelText: 'اسم المنتج *',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: barcodeCtrl,
                            decoration: const InputDecoration(
                              labelText: 'الباركود',
                              isDense: true,
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        if (Platform.isAndroid || Platform.isIOS) ...[
                          const SizedBox(width: 6),
                          IconButton.filled(
                            icon: const Icon(Icons.qr_code_scanner),
                            onPressed: () async {
                              final code = await Navigator.of(ctx).push<String>(
                                MaterialPageRoute(
                                  builder: (_) => const BarcodeScannerScreen(title: 'مسح باركود المنتج'),
                                ),
                              );
                              if (code != null && code.trim().isNotEmpty) {
                                setDialogState(() => barcodeCtrl.text = code.trim());
                              }
                            },
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 10),
                    if (_categories.isNotEmpty) ...[
                      DropdownButtonFormField<int>(
                        value: selectedCatId,
                        decoration: const InputDecoration(
                          labelText: 'القسم / التصنيف',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                        items: _categories.map((c) {
                          return DropdownMenuItem<int>(
                            value: c['id'] as int,
                            child: Text((c['name'] ?? '').toString()),
                          );
                        }).toList(),
                        onChanged: (v) => setDialogState(() => selectedCatId = v),
                      ),
                      const SizedBox(height: 10),
                    ],
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: costCtrl,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            decoration: const InputDecoration(
                              labelText: 'سعر الشراء',
                              isDense: true,
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: saleCtrl,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            decoration: const InputDecoration(
                              labelText: 'سعر البيع (قطاعي)',
                              isDense: true,
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: wholesaleCtrl,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            decoration: const InputDecoration(
                              labelText: 'سعر الجملة',
                              isDense: true,
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: specialCtrl,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            decoration: const InputDecoration(
                              labelText: 'سعر خاص',
                              isDense: true,
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: stockCtrl,
                            enabled: !enableSerial,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            decoration: InputDecoration(
                              labelText: enableSerial ? 'الكمية (حسب الكرتون)' : 'الكمية المتوفرة',
                              isDense: true,
                              border: const OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: minStockCtrl,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            decoration: const InputDecoration(
                              labelText: 'حد التنبيه للنواقص',
                              isDense: true,
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (!isEdit) ...[
                      const SizedBox(height: 8),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text(
                          'باركود تسلسلي لكل حبة (1 ← العدد)',
                          style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.bold),
                        ),
                        value: enableSerial,
                        onChanged: (v) => setDialogState(() => enableSerial = v),
                      ),
                      if (enableSerial)
                        TextField(
                          controller: packCountCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'عدد الحبات في الكرتون (مثال: 28)',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                        ),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              if (isEdit)
                TextButton(
                  onPressed: () async {
                    final db = await DatabaseHelper.instance.database;
                    await db.update('products', {'is_active': 0}, where: 'id = ?', whereArgs: [existing['id']]);
                    if (ctx.mounted) Navigator.of(ctx).pop();
                    await _loadInventory();
                  },
                  child: const Text('حذف', style: TextStyle(color: Color(0xFFDC2626))),
                ),
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('إلغاء'),
              ),
              FilledButton(
                onPressed: () async {
                  final name = nameCtrl.text.trim();
                  if (name.isEmpty) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('يرجى إدخال اسم المنتج أولاً')),
                    );
                    return;
                  }

                  try {
                    final packCount = int.tryParse(packCountCtrl.text.trim()) ?? 0;
                    final finalQty = (!isEdit && enableSerial && packCount > 0)
                        ? packCount.toDouble()
                        : (double.tryParse(stockCtrl.text.trim()) ?? 0.0);

                    final baseBarcode = barcodeCtrl.text.trim().isEmpty
                        ? '${DateTime.now().millisecondsSinceEpoch}'
                        : barcodeCtrl.text.trim();

                    final data = <String, Object?>{
                      'name': name,
                      'category_id': selectedCatId,
                      'barcode': baseBarcode,
                      'purchase_price': double.tryParse(costCtrl.text.trim()) ?? 0.0,
                      'sale_price': double.tryParse(saleCtrl.text.trim()) ?? 0.0,
                      'wholesale_price': double.tryParse(wholesaleCtrl.text.trim()) ?? 0.0,
                      'special_price': double.tryParse(specialCtrl.text.trim()) ?? 0.0,
                      'stock_quantity': finalQty,
                      'min_stock': double.tryParse(minStockCtrl.text.trim()) ?? 2.0,
                      'is_active': 1,
                    };

                    final db = await DatabaseHelper.instance.database;
                    if (isEdit) {
                      await db.update('products', data, where: 'id = ?', whereArgs: [existing['id']]);
                    } else {
                      final newId = await DatabaseHelper.instance.insertProduct(data);
                      if (enableSerial && packCount > 0) {
                        final serials = List<String>.generate(packCount, (i) => '$baseBarcode-${i + 1}');
                        await DatabaseHelper.instance.insertSerialBarcodes(newId, serials);
                        final safeName = name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
                        try {
                          await CsvExportService.writeCsvAndShare(
                            fileNamePrefix: 'serial_barcodes_$safeName',
                            headers: const ['التسلسل', 'اسم المنتج', 'الباركود', 'السعر'],
                            rows: List.generate(
                              serials.length,
                              (i) => ['${i + 1}', name, serials[i], saleCtrl.text.trim()],
                            ),
                            shareSubject: 'باركودات $name التسلسلية',
                          );
                        } catch (_) {}
                      }
                    }

                    if (ctx.mounted) Navigator.of(ctx).pop();
                    await _loadInventory();
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text(isEdit ? 'تم تعديل المنتج بنجاح' : 'تمت إضافة المنتج بنجاح')),
                      );
                    }
                  } catch (e) {
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          backgroundColor: const Color(0xFFDC2626),
                          content: Text('فشل حفظ المنتج: $e'),
                        ),
                      );
                    }
                  }
                },
                child: Text(isEdit ? 'حفظ التعديلات' : 'إضافة المنتج'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// نافذة تعديل أسعار منتجات تصنيف محدد بسرعة
  Future<void> _openEditPricesDialog({required int categoryId, required String categoryName}) async {
    final catProducts = _products.where((p) => p['category_id'] == categoryId).toList();
    if (catProducts.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('لا توجد منتجات داخل تصنيف "$categoryName" لتعديل أسعارها')),
      );
      return;
    }

    final saleCtrls = <int, TextEditingController>{};
    final costCtrls = <int, TextEditingController>{};
    for (final p in catProducts) {
      final pid = p['id'] as int;
      saleCtrls[pid] = TextEditingController(text: ((p['sale_price'] as num?)?.toDouble() ?? 0.0).toString());
      costCtrls[pid] = TextEditingController(text: ((p['purchase_price'] as num?)?.toDouble() ?? 0.0).toString());
    }

    await showDialog<void>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.white,
          title: Text(
            'تعديل أسعار منتجات: $categoryName',
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16.5),
          ),
          content: SizedBox(
            width: 480,
            height: 400,
            child: ListView.separated(
              itemCount: catProducts.length,
              separatorBuilder: (_, __) => const Divider(height: 12),
              itemBuilder: (_, idx) {
                final prod = catProducts[idx];
                final pid = prod['id'] as int;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      (prod['name'] ?? '').toString(),
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: costCtrls[pid],
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            decoration: InputDecoration(
                              labelText: 'سعر الشراء ($_currencySymbol)',
                              isDense: true,
                              border: const OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: saleCtrls[pid],
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            decoration: InputDecoration(
                              labelText: 'سعر البيع ($_currencySymbol)',
                              isDense: true,
                              border: const OutlineInputBorder(),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                );
              },
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('إلغاء')),
            FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: const Color(0xFF16A34A)),
              onPressed: () async {
                final db = await DatabaseHelper.instance.database;
                final batch = db.batch();
                for (final prod in catProducts) {
                  final pid = prod['id'] as int;
                  final newCost = double.tryParse(costCtrls[pid]!.text.trim()) ?? 0.0;
                  final newSale = double.tryParse(saleCtrls[pid]!.text.trim()) ?? 0.0;
                  batch.update(
                    'products',
                    {'purchase_price': newCost, 'sale_price': newSale},
                    where: 'id = ?',
                    whereArgs: [pid],
                  );
                }
                await batch.commit(noResult: true);
                if (ctx.mounted) Navigator.of(ctx).pop();
                await _loadInventory();
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('تم تحديث أسعار منتجات "$categoryName" بنجاح')),
                  );
                }
              },
              icon: const Icon(Icons.save_outlined),
              label: const Text('حفظ جميع الأسعار'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _exportInventoryCsv() async {
    final rows = _products.map((p) {
      return <String>[
        (p['name'] ?? '').toString(),
        (p['barcode'] ?? '').toString(),
        ((p['purchase_price'] as num?)?.toDouble() ?? 0.0).toStringAsFixed(2),
        ((p['sale_price'] as num?)?.toDouble() ?? 0.0).toStringAsFixed(2),
        ((p['stock_quantity'] as num?)?.toDouble() ?? 0.0).toString(),
      ];
    }).toList();
    final file = await CsvExportService.writeCsvAndShare(
      fileNamePrefix: 'inventory_report',
      headers: const ['اسم المنتج', 'الباركود', 'سعر الشراء', 'سعر البيع', 'الكمية'],
      rows: rows,
      shareSubject: 'جرد المخزون - Nebras SofT Pos',
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('تم تصدير ملف الجرد: ${file.path}')),
    );
  }

  DbRows get _filteredProducts {
    final q = _searchQuery.trim().toLowerCase();
    return _products.where((p) {
      if (_activeCategoryViewId != null && _activeCategoryViewId != -1) {
        if (p['category_id'] != _activeCategoryViewId) return false;
      }
      final stock = (p['stock_quantity'] as num?)?.toDouble() ?? 0.0;
      final minStock = (p['min_stock'] as num?)?.toDouble() ?? 2.0;
      if (_onlyLowStock && stock > minStock) return false;
      if (q.isEmpty) return true;
      final name = (p['name'] ?? '').toString().toLowerCase();
      final barcode = (p['barcode'] ?? '').toString().toLowerCase();
      return name.contains(q) || barcode.contains(q);
    }).toList();
  }

  Widget _buildTreeBranchCard({
    required String title,
    required IconData icon,
    required Color color,
    required VoidCallback onTap,
  }) {
    return Expanded(
      child: Material(
        color: color.withAlpha(18),
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: color.withAlpha(80)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, color: color, size: 24),
                const SizedBox(height: 6),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.bold,
                    color: color,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// عرض الشجرة المتفرعة للتصنيفات
  Widget _buildCategoryTreeView() {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
          child: Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF1545B5),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                  onPressed: _openAddCategoryDialog,
                  icon: const Icon(Icons.create_new_folder_outlined),
                  label: const Text('إضافة تصنيف جديد', style: TextStyle(fontWeight: FontWeight.bold)),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  backgroundColor: Colors.white,
                ),
                onPressed: () {
                  setState(() {
                    _activeCategoryViewId = -1;
                    _activeCategoryViewName = 'جميع المنتجات';
                    _searchQuery = '';
                    _onlyLowStock = false;
                  });
                },
                icon: const Icon(Icons.list_alt_rounded),
                label: Text('كل المنتجات (${_products.length})'),
              ),
            ],
          ),
        ),
        Expanded(
          child: _categories.isEmpty
              ? const Center(child: Text('لا توجد تصنيفات بعد، اضغط "إضافة تصنيف جديد"'))
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(12, 6, 12, 24),
                  itemCount: _categories.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (_, idx) {
                    final cat = _categories[idx];
                    final cid = cat['id'] as int;
                    final cName = (cat['name'] ?? '').toString();
                    final count = _products.where((p) => p['category_id'] == cid).length;

                    return Card(
                      color: Colors.white,
                      elevation: 1,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: const BorderSide(color: Color(0xFFE5E7EB)),
                      ),
                      child: Theme(
                        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
                        child: ExpansionTile(
                          initiallyExpanded: idx == 0,
                          leading: const CircleAvatar(
                            backgroundColor: Color(0xFFFEF3C7),
                            child: Icon(Icons.account_tree_rounded, color: Color(0xFFD97706)),
                          ),
                          title: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  cName,
                                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15.5),
                                ),
                              ),
                              IconButton(
                                tooltip: 'تعديل اسم التصنيف',
                                visualDensity: VisualDensity.compact,
                                icon: const Icon(Icons.edit_outlined, size: 19, color: Color(0xFF1545B5)),
                                onPressed: () => _openEditCategoryDialog(
                                  categoryId: cid,
                                  currentName: cName,
                                ),
                              ),
                              IconButton(
                                tooltip: 'حذف التصنيف',
                                visualDensity: VisualDensity.compact,
                                icon: const Icon(Icons.delete_outline, size: 19, color: Color(0xFFDC2626)),
                                onPressed: () => _confirmDeleteCategory(
                                  categoryId: cid,
                                  categoryName: cName,
                                  productCount: count,
                                ),
                              ),
                            ],
                          ),
                          subtitle: Text(
                            'عدد المنتجات: $count',
                            style: const TextStyle(fontSize: 12, color: Color(0xFF6B7280)),
                          ),
                          childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                          children: [
                            Container(
                              padding: const EdgeInsets.only(right: 10, top: 6),
                              decoration: const BoxDecoration(
                                border: Border(
                                  right: BorderSide(color: Color(0xFFCBD5E1), width: 2.5),
                                ),
                              ),
                              child: Row(
                                children: [
                                  _buildTreeBranchCard(
                                    title: 'إضافة منتج جديد',
                                    icon: Icons.add_box_rounded,
                                    color: const Color(0xFF0284C7),
                                    onTap: () => _openProductForm(defaultCategoryId: cid),
                                  ),
                                  const SizedBox(width: 8),
                                  _buildTreeBranchCard(
                                    title: 'عرض المنتجات ($count)',
                                    icon: Icons.inventory_2_rounded,
                                    color: const Color(0xFF16A34A),
                                    onTap: () {
                                      setState(() {
                                        _activeCategoryViewId = cid;
                                        _activeCategoryViewName = cName;
                                        _searchQuery = '';
                                        _onlyLowStock = false;
                                      });
                                    },
                                  ),
                                  const SizedBox(width: 8),
                                  _buildTreeBranchCard(
                                    title: 'تعديل أسعار المنتجات',
                                    icon: Icons.price_change_rounded,
                                    color: const Color(0xFFD97706),
                                    onTap: () => _openEditPricesDialog(categoryId: cid, categoryName: cName),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  /// عرض قائمة المنتجات داخل التصنيف المختار (أو كل المنتجات)
  Widget _buildProductsListView() {
    final items = _filteredProducts;
    return Column(
      children: [
        Container(
          color: const Color(0xFFEFF6FF),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Row(
            children: [
              TextButton.icon(
                onPressed: () => setState(() => _activeCategoryViewId = null),
                icon: const Icon(Icons.account_tree_rounded, size: 18),
                label: const Text('العودة لشجرة التصنيفات', style: TextStyle(fontWeight: FontWeight.bold)),
              ),
              const Spacer(),
              Text(
                'القسم: $_activeCategoryViewName',
                style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF1545B5)),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 10, 10, 6),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  onChanged: (v) => setState(() => _searchQuery = v),
                  decoration: InputDecoration(
                    hintText: 'ابحث بالاسم أو الباركود...',
                    prefixIcon: const Icon(Icons.search),
                    isDense: true,
                    filled: true,
                    fillColor: Colors.white,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              FilterChip(
                label: const Text('النواقص فقط'),
                selected: _onlyLowStock,
                onSelected: (v) => setState(() => _onlyLowStock = v),
              ),
            ],
          ),
        ),
        Expanded(
          child: items.isEmpty
              ? const Center(child: Text('لا توجد منتجات مطابقة للعرض في هذا التصنيف'))
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(10, 4, 10, 80),
                  itemCount: items.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 6),
                  itemBuilder: (_, idx) {
                    final prod = items[idx];
                    final pid = prod['id'] as int;
                    final stock = (prod['stock_quantity'] as num?)?.toDouble() ?? 0.0;
                    final minStock = (prod['min_stock'] as num?)?.toDouble() ?? 2.0;
                    final isLow = stock <= minStock;
                    final sale = (prod['sale_price'] as num?)?.toDouble() ?? 0.0;
                    final cost = (prod['purchase_price'] as num?)?.toDouble() ?? 0.0;

                    return Card(
                      color: Colors.white,
                      elevation: 0.8,
                      child: ListTile(
                        onTap: () => _openProductForm(existing: prod),
                        leading: CircleAvatar(
                          backgroundColor: isLow ? const Color(0xFFFEE2E2) : const Color(0xFFDBEAFE),
                          child: Icon(
                            Icons.inventory_2_outlined,
                            color: isLow ? const Color(0xFFDC2626) : const Color(0xFF1545B5),
                          ),
                        ),
                        title: Text(
                          (prod['name'] ?? '').toString(),
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'شراء: ${cost.toStringAsFixed(1)} | بيع: ${sale.toStringAsFixed(1)} $_currencySymbol'
                              '${(prod['barcode'] ?? '').toString().isNotEmpty ? ' • باركود: ${prod['barcode']}' : ''}',
                              style: const TextStyle(fontSize: 12.5),
                            ),
                            FutureBuilder<IntMap>(
                              future: DatabaseHelper.instance.getSerialPackStats(pid),
                              builder: (_, snap) {
                                final total = snap.data?['total'] ?? 0;
                                final rem = snap.data?['remaining'] ?? 0;
                                if (total <= 0) return const SizedBox.shrink();
                                return Padding(
                                  padding: const EdgeInsets.only(top: 2),
                                  child: Text(
                                    'المتبقي من الكرتون: $rem من $total حبة',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold,
                                      color: rem == 0 ? const Color(0xFFDC2626) : const Color(0xFF15803D),
                                    ),
                                  ),
                                );
                              },
                            ),
                          ],
                        ),
                        trailing: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                          decoration: BoxDecoration(
                            color: isLow ? const Color(0xFFDC2626) : const Color(0xFF16A34A),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            stock == stock.roundToDouble() ? '${stock.toInt()}' : stock.toStringAsFixed(1),
                            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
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

  @override
  Widget build(BuildContext context) {
    final isShowingProducts = _activeCategoryViewId != null;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: const Color(0xFFF3F4F6),
        appBar: AppBar(
          title: Text(
            isShowingProducts ? 'المخزون • $_activeCategoryViewName' : 'المخزون (شجرة التصنيفات)',
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 17.5),
          ),
          actions: [
            IconButton(
              tooltip: 'تصدير المخزون CSV',
              icon: const Icon(Icons.download_outlined),
              onPressed: _exportInventoryCsv,
            ),
            IconButton(
              tooltip: 'إضافة تصنيف جديد',
              icon: const Icon(Icons.create_new_folder_outlined),
              onPressed: _openAddCategoryDialog,
            ),
          ],
        ),
        floatingActionButton: isShowingProducts
            ? FloatingActionButton.extended(
                backgroundColor: const Color(0xFF1545B5),
                foregroundColor: Colors.white,
                onPressed: () => _openProductForm(
                  defaultCategoryId: _activeCategoryViewId == -1 ? null : _activeCategoryViewId,
                ),
                icon: const Icon(Icons.add),
                label: const Text('إضافة منتج'),
              )
            : null,
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : (isShowingProducts ? _buildProductsListView() : _buildCategoryTreeView()),
      ),
    );
  }
}
// =============================================================================
// ملف lib/main.dart — الجزء (9 من 10): العملاء والموردين والصندوق (مع المزامنة التلقائية)
// =============================================================================

class ContactsScreen extends StatefulWidget {
  const ContactsScreen({super.key});

  @override
  State<ContactsScreen> createState() => _ContactsScreenState();
}

class _ContactsScreenState extends State<ContactsScreen> with SingleTickerProviderStateMixin {
  late final TabController _tabCtrl;
  DbRows _customers = [];
  DbRows _suppliers = [];
  String _currencySymbol = 'ريال';
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 2, vsync: this);
    _loadContacts();
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadContacts() async {
    setState(() => _loading = true);
    final settings = await DatabaseHelper.instance.getSettingsMap();
    final customers = await DatabaseHelper.instance.queryContacts(type: 'customer');
    final suppliers = await DatabaseHelper.instance.queryContacts(type: 'supplier');
    if (!mounted) return;
    setState(() {
      _currencySymbol = (settings['currency_symbol'] ?? 'ريال').trim();
      _customers = customers;
      _suppliers = suppliers;
      _loading = false;
    });
  }

  Future<void> _addContactDialog(String type) async {
    final nameCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final addressCtrl = TextEditingController();
    final balCtrl = TextEditingController(text: '0');

    await showDialog<void>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text(
            type == 'customer' ? 'إضافة عميل جديد' : 'إضافة مورد جديد',
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(labelText: 'الاسم *', isDense: true, border: OutlineInputBorder()),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: phoneCtrl,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(labelText: 'رقم الجوال', isDense: true, border: OutlineInputBorder()),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: addressCtrl,
                  decoration: const InputDecoration(labelText: 'العنوان', isDense: true, border: OutlineInputBorder()),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: balCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'الرصيد الافتتاحي', isDense: true, border: OutlineInputBorder()),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('إلغاء')),
            FilledButton(
              onPressed: () async {
                final name = nameCtrl.text.trim();
                if (name.isEmpty) return;
                await DatabaseHelper.instance.insertContact({
                  'name': name,
                  'phone': phoneCtrl.text.trim(),
                  'address': addressCtrl.text.trim(),
                  'type': type,
                  'balance': double.tryParse(balCtrl.text.trim()) ?? 0.0,
                });
                unawaited(SupabaseSyncService.pushContactsSnapshot());
                if (ctx.mounted) Navigator.of(ctx).pop();
                await _loadContacts();
              },
              child: const Text('حفظ'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _recordPaymentDialog(DbRow contact) async {
    final isCustomer = (contact['type'] ?? 'customer').toString() == 'customer';
    final amountCtrl = TextEditingController();
    final notesCtrl = TextEditingController();
    bool printVoucher = true;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: Text(
              isCustomer ? 'سند قبض من: ${contact['name']}' : 'سند صرف للمورد: ${contact['name']}',
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: amountCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    labelText: 'المبلغ ($_currencySymbol) *',
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: notesCtrl,
                  decoration: const InputDecoration(
                    labelText: 'البيان / ملاحظات',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                ),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: printVoucher,
                  onChanged: (v) => setDialogState(() => printVoucher = v ?? true),
                  title: const Text('طباعة السند حرارياً', style: TextStyle(fontSize: 13.5)),
                ),
              ],
            ),
            actions: [
              TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('إلغاء')),
              FilledButton(
                onPressed: () async {
                  final amt = double.tryParse(amountCtrl.text.trim()) ?? 0.0;
                  if (amt <= 0) return;
                  final currentBal = (contact['balance'] as num?)?.toDouble() ?? 0.0;
                  await DatabaseHelper.instance.recordContactPayment(
                    contactId: contact['id'] as int,
                    contactType: isCustomer ? 'customer' : 'supplier',
                    amount: amt,
                    notes: notesCtrl.text.trim(),
                  );
                  unawaited(SupabaseSyncService.pushContactsSnapshot());
                  unawaited(SupabaseSyncService.pushCashTransactionsSnapshot());
                  if (ctx.mounted) Navigator.of(ctx).pop();
                  await _loadContacts();
                  if (printVoucher) {
                    await ThermalPrintService.printVoucher(
                      title: isCustomer ? 'سند قبض عميل' : 'سند صرف مورد',
                      partyLabel: isCustomer ? 'العميل' : 'المورد',
                      partyName: (contact['name'] ?? '').toString(),
                      amount: amt,
                      remainingBalance: currentBal - amt,
                      notes: notesCtrl.text.trim(),
                    );
                  }
                },
                child: const Text('حفظ السند'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildContactsList(DbRows rows, String type) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (rows.isEmpty) {
      return Center(
        child: Text(type == 'customer' ? 'لا يوجد عملاء مسجلون بعد' : 'لا يوجد موردون مسجلون بعد'),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 80),
      itemCount: rows.length,
      separatorBuilder: (_, __) => const SizedBox(height: 6),
      itemBuilder: (_, idx) {
        final c = rows[idx];
        final bal = (c['balance'] as num?)?.toDouble() ?? 0.0;
        return Card(
          color: Colors.white,
          child: ListTile(
            leading: CircleAvatar(
              backgroundColor: const Color(0xFFEDE9FE),
              child: Icon(
                type == 'customer' ? Icons.person : Icons.storefront,
                color: const Color(0xFF7C3AED),
              ),
            ),
            title: Text((c['name'] ?? '').toString(), style: const TextStyle(fontWeight: FontWeight.bold)),
            subtitle: Text('هاتف: ${(c['phone'] ?? '-').toString()} • الرصيد: ${bal.toStringAsFixed(2)}$_currencySymbol'),
            trailing: FilledButton.tonal(
              onPressed: () => _recordPaymentDialog(c),
              child: Text(type == 'customer' ? 'سند قبض' : 'سند صرف'),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: const Color(0xFFF3F4F6),
        appBar: AppBar(
          title: const Text('العملاء والموردين', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17.5)),
          bottom: TabBar(
            controller: _tabCtrl,
            tabs: const [
              Tab(text: 'العملاء'),
              Tab(text: 'الموردين'),
            ],
          ),
        ),
        floatingActionButton: FloatingActionButton.extended(
          backgroundColor: const Color(0xFF7C3AED),
          foregroundColor: Colors.white,
          onPressed: () => _addContactDialog(_tabCtrl.index == 0 ? 'customer' : 'supplier'),
          icon: const Icon(Icons.person_add_alt_1),
          label: const Text('إضافة جديد'),
        ),
        body: TabBarView(
          controller: _tabCtrl,
          children: [
            _buildContactsList(_customers, 'customer'),
            _buildContactsList(_suppliers, 'supplier'),
          ],
        ),
      ),
    );
  }
}

class CashboxScreen extends StatefulWidget {
  const CashboxScreen({super.key});

  @override
  State<CashboxScreen> createState() => _CashboxScreenState();
}

class _CashboxScreenState extends State<CashboxScreen> {
  DbRows _transactions = [];
  String _currencySymbol = 'ريال';
  double _cashBalance = 0.0;
  double _walletBalance = 0.0;
  double _cashIn = 0.0;
  double _cashOut = 0.0;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadCashbox();
  }

  Future<void> _loadCashbox() async {
    setState(() => _loading = true);
    final settings = await DatabaseHelper.instance.getSettingsMap();
    final summary = await DatabaseHelper.instance.getFinancialSummary();
    final txns = await DatabaseHelper.instance.queryCashTransactions();
    if (!mounted) return;
    setState(() {
      _currencySymbol = (settings['currency_symbol'] ?? 'ريال').trim();
      _cashBalance = summary['cashBalance'] ?? 0.0;
      _walletBalance = summary['walletBalance'] ?? 0.0;
      _cashIn = summary['cashIn'] ?? 0.0;
      _cashOut = summary['cashOut'] ?? 0.0;
      _transactions = txns;
      _loading = false;
    });
  }

  Future<void> _addTransactionDialog(String type) async {
    final amountCtrl = TextEditingController();
    final catCtrl = TextEditingController(text: type == 'in' ? 'إيراد إضافي' : 'مصروفات عامة');
    final descCtrl = TextEditingController();

    await showDialog<void>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text(
            type == 'in' ? 'إضافة قبض / إيراد للصندوق' : 'تسجيل مصروف من الصندوق',
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: amountCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(labelText: 'المبلغ ($_currencySymbol) *', border: const OutlineInputBorder()),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: catCtrl,
                decoration: const InputDecoration(labelText: 'البند / التصنيف', isDense: true, border: OutlineInputBorder()),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: descCtrl,
                decoration: const InputDecoration(labelText: 'التفاصيل / البيان', isDense: true, border: OutlineInputBorder()),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('إلغاء')),
            FilledButton(
              onPressed: () async {
                final amt = double.tryParse(amountCtrl.text.trim()) ?? 0.0;
                if (amt <= 0) return;
                await DatabaseHelper.instance.insertCashTransaction({
                  'type': type,
                  'amount': amt,
                  'category': catCtrl.text.trim(),
                  'description': descCtrl.text.trim(),
                  'payment_channel': 'cash',
                });
                unawaited(SupabaseSyncService.pushCashTransactionsSnapshot());
                if (ctx.mounted) Navigator.of(ctx).pop();
                await _loadCashbox();
              },
              child: const Text('حفظ الحركة'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: const Color(0xFFF3F4F6),
        appBar: AppBar(
          title: const Text('الصندوق والمصاريف', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17.5)),
        ),
        body: Column(
          children: [
            Container(
              margin: const EdgeInsets.all(12),
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: const Color(0xFF0D9488),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(
                children: [
                  const Text('الرصيد النقدي الحالي في الصندوق', style: TextStyle(color: Colors.white70, fontSize: 13)),
                  const SizedBox(height: 4),
                  Text(
                    '${_cashBalance.toStringAsFixed(2)}$_currencySymbol',
                    style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                      color: Colors.white.withAlpha(32),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      'رصيد المحافظ الإلكترونية: ${_walletBalance.toStringAsFixed(2)}$_currencySymbol',
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 13.5,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      Text('المقبوضات النقدية: ${_cashIn.toStringAsFixed(1)}', style: const TextStyle(color: Colors.white, fontSize: 13)),
                      Text('المصروفات النقدية: ${_cashOut.toStringAsFixed(1)}', style: const TextStyle(color: Colors.white, fontSize: 13)),
                    ],
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(backgroundColor: const Color(0xFF16A34A)),
                      onPressed: () => _addTransactionDialog('in'),
                      icon: const Icon(Icons.add_circle_outline),
                      label: const Text('إيراد / قبض'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(backgroundColor: const Color(0xFFDC2626)),
                      onPressed: () => _addTransactionDialog('expense'),
                      icon: const Icon(Icons.remove_circle_outline),
                      label: const Text('تسجيل مصروف'),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _transactions.isEmpty
                      ? const Center(child: Text('لا توجد حركات مالية مسجلة بعد'))
                      : ListView.separated(
                          padding: const EdgeInsets.all(10),
                          itemCount: _transactions.length,
                          separatorBuilder: (_, __) => const SizedBox(height: 5),
                          itemBuilder: (_, idx) {
                            final t = _transactions[idx];
                            final isIn = (t['type'] ?? '') == 'in';
                            final isWallet = (t['payment_channel'] ?? 'cash') == 'wallet';
                            final amt = (t['amount'] as num?)?.toDouble() ?? 0.0;
                            final dateText = (t['created_at'] ?? '').toString().replaceAll('T', ' ').split('.').first;
                            return Card(
                              color: Colors.white,
                              child: ListTile(
                                leading: Icon(
                                  isWallet
                                      ? Icons.account_balance_wallet_outlined
                                      : (isIn ? Icons.arrow_downward_rounded : Icons.arrow_upward_rounded),
                                  color: isWallet
                                      ? const Color(0xFF0284C7)
                                      : (isIn ? const Color(0xFF16A34A) : const Color(0xFFDC2626)),
                                ),
                                title: Text((t['category'] ?? '').toString(), style: const TextStyle(fontWeight: FontWeight.bold)),
                                subtitle: Text('${t['description'] ?? ''}\n$dateText', style: const TextStyle(fontSize: 12)),
                                trailing: Text(
                                  '${isIn ? '+' : '-'}${amt.toStringAsFixed(2)}$_currencySymbol',
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    color: isWallet
                                        ? const Color(0xFF0284C7)
                                        : (isIn ? const Color(0xFF16A34A) : const Color(0xFFDC2626)),
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
            ),
          ],
        ),
      ),
    );
  }
}
// =============================================================================
// ملف lib/main.dart — الجزء (10 من 10): التقارير، المحافظ QR، الإعدادات، وبوابة التفعيل
// =============================================================================

class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key});

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  NumMap _summary = {};
  String _currencySymbol = 'ريال';
  bool _onlyToday = true;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadReports();
  }

  Future<void> _loadReports() async {
    setState(() => _loading = true);
    final settings = await DatabaseHelper.instance.getSettingsMap();
    final today = DateTime.now().toIso8601String().split('T').first;
    final summary = await DatabaseHelper.instance.getFinancialSummary(
      datePrefix: _onlyToday ? today : null,
    );
    if (!mounted) return;
    setState(() {
      _currencySymbol = (settings['currency_symbol'] ?? 'ريال').trim();
      _summary = summary;
      _loading = false;
    });
  }

  Widget _reportCard(String title, double value, Color color, IconData icon) {
    return Card(
      color: Colors.white,
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: color.withAlpha(28),
          child: Icon(icon, color: color),
        ),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
        trailing: Text(
          '${value.toStringAsFixed(2)} $_currencySymbol',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: color),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: const Color(0xFFF3F4F6),
        appBar: AppBar(
          title: const Text('التقارير والأرباح', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17.5)),
          actions: [
            IconButton(
              icon: const Icon(Icons.refresh),
              onPressed: _loadReports,
            ),
          ],
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.all(12),
                children: [
                  SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment(value: true, label: Text('تقرير اليوم')),
                      ButtonSegment(value: false, label: Text('التقرير الشامل (الكل)')),
                    ],
                    selected: {_onlyToday},
                    onSelectionChanged: (s) {
                      setState(() => _onlyToday = s.first);
                      _loadReports();
                    },
                  ),
                  const SizedBox(height: 12),
                  _reportCard('إجمالي المبيعات', _summary['salesTotal'] ?? 0.0, const Color(0xFF16A34A), Icons.trending_up),
                  _reportCard('إجمالي المشتريات', _summary['purchasesTotal'] ?? 0.0, const Color(0xFF2563EB), Icons.shopping_cart),
                  _reportCard('مجمل الربح', _summary['grossProfit'] ?? 0.0, const Color(0xFF0D9488), Icons.attach_money),
                  _reportCard('إجمالي المصروفات', _summary['expensesTotal'] ?? 0.0, const Color(0xFFDC2626), Icons.money_off),
                  _reportCard('صافي الربح', _summary['netProfit'] ?? 0.0, const Color(0xFF1545B5), Icons.account_balance),
                  const Divider(height: 24),
                  _reportCard('رصيد الصندوق النقدي', _summary['cashBalance'] ?? 0.0, const Color(0xFF0F766E), Icons.account_balance_wallet),
                  _reportCard('رصيد المحافظ الإلكترونية', _summary['walletBalance'] ?? 0.0, const Color(0xFF0284C7), Icons.account_balance_wallet_outlined),
                  _reportCard('ديون العملاء لنا', _summary['customersDebt'] ?? 0.0, const Color(0xFF7C3AED), Icons.people),
                  _reportCard('مستحقات الموردين لهم', _summary['suppliersDebt'] ?? 0.0, const Color(0xFFD97706), Icons.storefront),
                  _reportCard('قيمة المخزون (بالتكلفة)', _summary['inventoryCostValue'] ?? 0.0, const Color(0xFF4B5563), Icons.inventory_2),
                ],
              ),
      ),
    );
  }
}

class WalletConfigHelper {
  static const List<String> supportedWallets = [
    'جيب (Jaib)',
    'ون كاش (OneCash)',
    'جوالي (Jawali)',
    'فلوسك (Floosak)',
    'كاش (Cash)',
    'إم فلوس (M-Floos)',
    'الكريمي (Kuraimi)',
    'محفظة أخرى',
  ];

  static Future<WalletConfigs> loadAll() async {
    final settings = await DatabaseHelper.instance.getSettingsMap();
    final raw = (settings['wallets_config_json'] ?? '').trim();
    if (raw.isEmpty) return WalletConfigs();
    try {
      final decoded = jsonDecode(raw);
      final result = WalletConfigs();
      if (decoded is Map) {
        decoded.forEach((k, v) {
          if (v is Map) {
            result[k.toString()] = <String, String>{
              'account': (v['account'] ?? '').toString(),
              'qr_path': (v['qr_path'] ?? '').toString(),
            };
          }
        });
      }
      return result;
    } catch (_) {
      return WalletConfigs();
    }
  }

  static Future<void> saveWallet({
    required String walletName,
    required String accountNumber,
    required String qrPath,
  }) async {
    final all = await loadAll();
    all[walletName] = <String, String>{
      'account': accountNumber.trim(),
      'qr_path': qrPath.trim(),
    };
    await DatabaseHelper.instance.saveSetting(
      'wallets_config_json',
      jsonEncode(all),
    );
  }

  static Future<String?> pickAndSaveQrImage(String walletName) async {
    final picked = await FilePicker.pickFile(type: FileType.image);
    if (picked == null || picked.path == null) return null;

    final src = File(picked.path!);
    final supportDir = await getApplicationSupportDirectory();
    final qrDir = Directory(p.join(supportDir.path, 'wallet_qrs'));
    if (!await qrDir.exists()) {
      await qrDir.create(recursive: true);
    }

    final ext = p.extension(src.path).isEmpty ? '.png' : p.extension(src.path);
    final safeName = walletName.hashCode.abs().toString();
    final dest = File(p.join(qrDir.path, 'qr_$safeName$ext'));
    await src.copy(dest.path);
    return dest.path;
  }
}

class BackupAndSettingsScreen extends StatefulWidget {
  const BackupAndSettingsScreen({super.key});

  @override
  State<BackupAndSettingsScreen> createState() => _BackupAndSettingsScreenState();
}

class _BackupAndSettingsScreenState extends State<BackupAndSettingsScreen> {
  final TextEditingController _storeNameCtrl = TextEditingController();
  final TextEditingController _storePhoneCtrl = TextEditingController();
  final TextEditingController _storeAddressCtrl = TextEditingController();
  final TextEditingController _currencyCtrl = TextEditingController();
  final TextEditingController _exchangeRateCtrl = TextEditingController();
  final TextEditingController _footerCtrl = TextEditingController();
  final TextEditingController _syncStoreKeyCtrl = TextEditingController();
  String _paperWidth = '80';
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  @override
  void dispose() {
    _storeNameCtrl.dispose();
    _storePhoneCtrl.dispose();
    _storeAddressCtrl.dispose();
    _currencyCtrl.dispose();
    _exchangeRateCtrl.dispose();
    _footerCtrl.dispose();
    _syncStoreKeyCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadSettings() async {
    final s = await DatabaseHelper.instance.getSettingsMap();
    if (!mounted) return;
    setState(() {
      _storeNameCtrl.text = s['store_name'] ?? 'نبراس SofT';
      _storePhoneCtrl.text = s['store_phone'] ?? '';
      _storeAddressCtrl.text = s['store_address'] ?? '';
      _currencyCtrl.text = s['currency_symbol'] ?? 'ريال';
      _exchangeRateCtrl.text = s['exchange_rate'] ?? '1';
      _footerCtrl.text = s['receipt_footer'] ?? 'شكراً لتعاملكم معنا';
      _syncStoreKeyCtrl.text = s['sync_store_key'] ?? '';
      _paperWidth = (s['paper_width'] ?? '80') == '58' ? '58' : '80';
      _loading = false;
    });
  }

  Future<void> _saveSettings() async {
    await DatabaseHelper.instance.saveSetting('store_name', _storeNameCtrl.text.trim());
    await DatabaseHelper.instance.saveSetting('store_phone', _storePhoneCtrl.text.trim());
    await DatabaseHelper.instance.saveSetting('store_address', _storeAddressCtrl.text.trim());
    await DatabaseHelper.instance.saveSetting('currency_symbol', _currencyCtrl.text.trim());
    await DatabaseHelper.instance.saveSetting('exchange_rate', _exchangeRateCtrl.text.trim());
    await DatabaseHelper.instance.saveSetting('receipt_footer', _footerCtrl.text.trim());
    await DatabaseHelper.instance.saveSetting('sync_store_key', _syncStoreKeyCtrl.text.trim());
    await DatabaseHelper.instance.saveSetting('paper_width', _paperWidth);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('تم حفظ الإعدادات بنجاح')),
    );
  }

  Future<void> _saveSyncKeyAndSyncNow() async {
    await DatabaseHelper.instance.saveSetting(
      'sync_store_key',
      _syncStoreKeyCtrl.text.trim(),
    );
    final ok = await SupabaseSyncService.syncNow();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? 'تم حفظ مفتاح الربط ومزامنة النظام بالكامل بنجاح'
              : 'تم حفظ المفتاح، لكن تعذر الاتصال بالسيرفر حالياً',
        ),
      ),
    );
  }

  Future<void> _openWalletsConfigDialog() async {
    var configs = await WalletConfigHelper.loadAll();
    String selectedWallet = WalletConfigHelper.supportedWallets.first;
    final accCtrl = TextEditingController(text: configs[selectedWallet]?['account'] ?? '');
    String currentQrPath = configs[selectedWallet]?['qr_path'] ?? '';

    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            backgroundColor: Colors.white,
            surfaceTintColor: Colors.white,
            title: const Text(
              'إعدادات المحافظ الإلكترونية (QR)',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16.5),
            ),
            content: SizedBox(
              width: 420,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    DropdownButtonFormField<String>(
                      value: selectedWallet,
                      decoration: const InputDecoration(
                        labelText: 'اختر المحفظة',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                      items: WalletConfigHelper.supportedWallets
                          .map((w) => DropdownMenuItem(value: w, child: Text(w)))
                          .toList(),
                      onChanged: (v) {
                        if (v == null) return;
                        setDialogState(() {
                          selectedWallet = v;
                          accCtrl.text = configs[v]?['account'] ?? '';
                          currentQrPath = configs[v]?['qr_path'] ?? '';
                        });
                      },
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: accCtrl,
                      decoration: const InputDecoration(
                        labelText: 'رقم الحساب / نقطة البيع (يظهر للعميل)',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (currentQrPath.isNotEmpty && File(currentQrPath).existsSync()) ...[
                      Center(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: Image.file(
                            File(currentQrPath),
                            height: 170,
                            width: 170,
                            fit: BoxFit.contain,
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                    ],
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () async {
                              final savedPath = await WalletConfigHelper.pickAndSaveQrImage(selectedWallet);
                              if (savedPath != null) {
                                setDialogState(() => currentQrPath = savedPath);
                              }
                            },
                            icon: const Icon(Icons.qr_code_2),
                            label: Text(currentQrPath.isEmpty ? 'اختيار صورة QR' : 'تغيير صورة QR'),
                          ),
                        ),
                        if (currentQrPath.isNotEmpty) ...[
                          const SizedBox(width: 6),
                          IconButton(
                            tooltip: 'حذف الصورة',
                            icon: const Icon(Icons.delete_outline, color: Color(0xFFDC2626)),
                            onPressed: () => setDialogState(() => currentQrPath = ''),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('إغلاق'),
              ),
              FilledButton.icon(
                onPressed: () async {
                  await WalletConfigHelper.saveWallet(
                    walletName: selectedWallet,
                    accountNumber: accCtrl.text.trim(),
                    qrPath: currentQrPath,
                  );
                  configs = await WalletConfigHelper.loadAll();
                  if (ctx.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('تم حفظ بيانات محفظة $selectedWallet بنجاح')),
                    );
                  }
                },
                icon: const Icon(Icons.save_outlined),
                label: const Text('حفظ المحفظة'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _backupDatabase() async {
    try {
      await AppPermissionsService.ensureStoragePermissions();
      final dbPath = await DatabaseHelper.instance.getDatabaseFilePath();
      final src = File(dbPath);
      if (!await src.exists()) return;

      final docsDir = await getApplicationDocumentsDirectory();
      final ts = DateTime.now().millisecondsSinceEpoch;
      final outFile = File(p.join(docsDir.path, 'nebras_pos_backup_$ts.db'));
      await src.copy(outFile.path);

      if (Platform.isAndroid || Platform.isIOS) {
        await SharePlus.instance.share(
          ShareParams(
            files: [XFile(outFile.path)],
            text: 'نسخة احتياطية - Nebras SofT Pos',
          ),
        );
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('تم إنشاء النسخة الاحتياطية بنجاح:\n${outFile.path}')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('فشل النسخ الاحتياطي: $e')));
    }
  }

  Future<void> _restoreDatabase() async {
    try {
      final picked = await FilePicker.pickFile(type: FileType.any);
      if (picked == null || picked.path == null) return;
      final pickedFile = File(picked.path!);

      await DatabaseHelper.instance.closeAndResetForRestore();
      final dbPath = await DatabaseHelper.instance.getDatabaseFilePath();
      await pickedFile.copy(dbPath);
      await DatabaseHelper.instance.database;

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تمت استعادة النسخة الاحتياطية بنجاح')),
      );
      await _loadSettings();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('فشل الاستعادة: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: const Color(0xFFF3F4F6),
        appBar: AppBar(
          title: const Text('الإعدادات والنسخ الاحتياطي', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17.5)),
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.all(14),
                children: [
                  Card(
                    color: Colors.white,
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const Text('بيانات المتجر والفاتورة', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                          const SizedBox(height: 12),
                          TextField(
                            controller: _storeNameCtrl,
                            decoration: const InputDecoration(labelText: 'اسم المتجر / الشركة', isDense: true, border: OutlineInputBorder()),
                          ),
                          const SizedBox(height: 10),
                          TextField(
                            controller: _storePhoneCtrl,
                            decoration: const InputDecoration(labelText: 'رقم الهاتف', isDense: true, border: OutlineInputBorder()),
                          ),
                          const SizedBox(height: 10),
                          TextField(
                            controller: _storeAddressCtrl,
                            decoration: const InputDecoration(labelText: 'العنوان', isDense: true, border: OutlineInputBorder()),
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: _currencyCtrl,
                                  decoration: const InputDecoration(labelText: 'رمز العملة', isDense: true, border: OutlineInputBorder()),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: TextField(
                                  controller: _exchangeRateCtrl,
                                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                  decoration: const InputDecoration(labelText: 'سعر الصرف (اختياري)', isDense: true, border: OutlineInputBorder()),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          TextField(
                            controller: _footerCtrl,
                            decoration: const InputDecoration(labelText: 'تذييل الفاتورة', isDense: true, border: OutlineInputBorder()),
                          ),
                          const SizedBox(height: 10),
                          SegmentedButton<String>(
                            segments: const [
                              ButtonSegment(value: '80', label: Text('ورق حراري 80mm')),
                              ButtonSegment(value: '58', label: Text('ورق حراري 58mm')),
                            ],
                            selected: {_paperWidth},
                            onSelectionChanged: (s) => setState(() => _paperWidth = s.first),
                          ),
                          const SizedBox(height: 14),
                          FilledButton.icon(
                            onPressed: _saveSettings,
                            icon: const Icon(Icons.save_outlined),
                            label: const Text('حفظ الإعدادات'),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Card(
                    color: Colors.white,
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const Text(
                            'المزامنة السحابية (ربط الكمبيوتر بالجوال)',
                            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                          ),
                          const SizedBox(height: 6),
                          const Text(
                            'اكتب نفس رمز المتجر على الكمبيوتر والجوال لربط المبيعات والمخزون والحسابات معاً عبر السحابة.',
                            style: TextStyle(fontSize: 12, color: Color(0xFF6B7280)),
                          ),
                          const SizedBox(height: 10),
                          TextField(
                            controller: _syncStoreKeyCtrl,
                            decoration: const InputDecoration(
                              labelText: 'مفتاح ربط المتجر (مثال: nebras-shop-01)',
                              prefixIcon: Icon(Icons.cloud_done_outlined),
                              isDense: true,
                              border: OutlineInputBorder(),
                            ),
                          ),
                          const SizedBox(height: 10),
                          ValueListenableBuilder<bool>(
                            valueListenable: SupabaseSyncService.isSyncing,
                            builder: (_, syncing, __) {
                              return FilledButton.icon(
                                style: FilledButton.styleFrom(backgroundColor: const Color(0xFF0284C7)),
                                onPressed: syncing ? null : _saveSyncKeyAndSyncNow,
                                icon: syncing
                                    ? const SizedBox(
                                        width: 18,
                                        height: 18,
                                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                                      )
                                    : const Icon(Icons.cloud_sync_rounded),
                                label: Text(syncing ? 'جاري المزامنة...' : 'حفظ المفتاح ومزامنة الآن'),
                              );
                            },
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Card(
                    color: Colors.white,
                    child: ListTile(
                      leading: const CircleAvatar(
                        backgroundColor: Color(0xFFE0F2FE),
                        child: Icon(Icons.qr_code_2_rounded, color: Color(0xFF0284C7)),
                      ),
                      title: const Text('المحافظ الإلكترونية ورموز QR', style: TextStyle(fontWeight: FontWeight.bold)),
                      subtitle: const Text('إضافة أرقام الحسابات وصور QR لكل محفظة'),
                      trailing: const Icon(Icons.chevron_left),
                      onTap: _openWalletsConfigDialog,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Card(
                    color: Colors.white,
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const Text('النسخ الاحتياطي والاستعادة', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                          const SizedBox(height: 12),
                          FilledButton.icon(
                            style: FilledButton.styleFrom(backgroundColor: const Color(0xFF16A34A)),
                            onPressed: _backupDatabase,
                            icon: const Icon(Icons.backup_rounded),
                            label: const Text('إنشاء نسخة احتياطية الآن'),
                          ),
                          const SizedBox(height: 8),
                          OutlinedButton.icon(
                            onPressed: _restoreDatabase,
                            icon: const Icon(Icons.restore_rounded),
                            label: const Text('استعادة نسخة احتياطية من ملف'),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Card(
                    color: Colors.white,
                    child: ListTile(
                      leading: const CircleAvatar(
                        backgroundColor: Color(0xFFFEF3C7),
                        child: Icon(Icons.lock_reset_rounded, color: Color(0xFFD97706)),
                      ),
                      title: const Text('الرقم السري للمدير (صلاحيات الكاشير)', style: TextStyle(fontWeight: FontWeight.bold)),
                      subtitle: const Text('تغيير رمز PIN الخاص بقفل النظام للعامل (الافتراضي: 1234)'),
                      trailing: const Icon(Icons.chevron_left),
                      onTap: () => RoleManager.openChangePinDialog(context),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Card(
                    color: Colors.white,
                    child: ListTile(
                      leading: const CircleAvatar(
                        backgroundColor: Color(0xFFEDE9FE),
                        child: Icon(Icons.manage_accounts_rounded, color: Color(0xFF7C3AED)),
                      ),
                      title: const Text(
                        'كلمات مرور الكاشير والمدير المحاسبي',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                      subtitle: const Text('إنشاء أو تعديل أو إلغاء كلمة مرور كل دور'),
                      trailing: const Icon(Icons.chevron_left),
                      onTap: () => RolePasswordService.showAdminSetPasswordsDialog(context),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Card(
                    color: Colors.white,
                    child: ListTile(
                      leading: const CircleAvatar(
                        backgroundColor: Color(0xFFDBEAFE),
                        child: Icon(Icons.system_update_alt_rounded, color: Color(0xFF1545B5)),
                      ),
                      title: const Text('التحقق من وجود تحديثات', style: TextStyle(fontWeight: FontWeight.bold)),
                      subtitle: const Text('الإصدار الحالي: v${NebrasAutoUpdater.currentVersion}'),
                      trailing: const Icon(Icons.chevron_left),
                      onTap: () => NebrasAutoUpdater.checkForUpdates(context, silent: false),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

class NebrasAppLogoWidget extends StatelessWidget {
  final double size;
  const NebrasAppLogoWidget({super.key, this.size = 72});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF1545B5), Color(0xFF0D9488)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(size * 0.24),
        boxShadow: const [
          BoxShadow(color: Color(0x33000000), blurRadius: 8, offset: Offset(0, 3)),
        ],
      ),
      child: Center(
        child: Text(
          'NS',
          style: TextStyle(
            color: Colors.white,
            fontSize: size * 0.42,
            fontWeight: FontWeight.w900,
            letterSpacing: 1,
          ),
        ),
      ),
    );
  }
}

class AppStartupGateScreen extends StatefulWidget {
  const AppStartupGateScreen({super.key});

  @override
  State<AppStartupGateScreen> createState() => _AppStartupGateScreenState();
}

class _AppStartupGateScreenState extends State<AppStartupGateScreen> {
  String? _errorMsg;

  @override
  void initState() {
    super.initState();
    nebrasBotVisible.value = false;
    _bootApp();
  }

  bool _isLicenseExpiredLocally(String? expiry) {
    final clean = (expiry ?? '').trim();
    if (clean.isEmpty || clean == '00000000' || clean.length != 8) {
      return false;
    }
    final now = DateTime.now();
    final today =
        '${now.year.toString().padLeft(4, '0')}'
        '${now.month.toString().padLeft(2, '0')}'
        '${now.day.toString().padLeft(2, '0')}';
    return today.compareTo(clean) > 0;
  }

  Future<bool> _isClockTampered(StrMap settings) async {
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    final lastSeenMs = int.tryParse((settings['last_seen_timestamp'] ?? '').trim()) ?? 0;
    const toleranceMs = 60 * 60 * 1000;

    if (lastSeenMs > 0 && nowMs < (lastSeenMs - toleranceMs)) {
      return true;
    }
    if (nowMs > lastSeenMs) {
      await DatabaseHelper.instance.saveSetting('last_seen_timestamp', nowMs.toString());
    }
    return false;
  }

  Future<void> _bootApp() async {
    try {
      await DatabaseHelper.instance.database;
      var settings = await DatabaseHelper.instance.getSettingsMap();
      bool isActivated = (settings['is_activated'] ?? '0').trim() == '1';

      if (isActivated) {
        final savedSerial = (settings['activation_serial'] ?? '').trim();
        final deviceId = (settings['device_hardware_id'] ?? '').trim();

        if (savedSerial.isNotEmpty && !savedSerial.startsWith('NSACT-') && deviceId.isNotEmpty) {
          final check = await OnlineActivationService.checkLicenseOnline(
            licenseKey: savedSerial,
            deviceId: deviceId,
          );
          if (!check.networkError && !check.isValid) {
            await DatabaseHelper.instance.saveSetting('is_activated', '0');
            isActivated = false;
          } else {
            settings = await DatabaseHelper.instance.getSettingsMap();
          }
        }

        if (isActivated) {
          final savedExpiry = (settings['license_expiry'] ?? '').trim();
          final isTemporaryLicense = savedExpiry.isNotEmpty && savedExpiry != '00000000';
          if (isTemporaryLicense) {
            final clockTampered = await _isClockTampered(settings);
            final expiredLocally = _isLicenseExpiredLocally(savedExpiry);
            if (clockTampered || expiredLocally) {
              await DatabaseHelper.instance.saveSetting('is_activated', '0');
              isActivated = false;
            }
          }
        }
      }

      await Future.delayed(const Duration(milliseconds: 400));
      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) =>
              isActivated ? const HomeDashboardScreen() : const LoginScreen(),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _errorMsg = e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: const Color(0xFF0F172A),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const NebrasAppLogoWidget(size: 86),
                const SizedBox(height: 18),
                const Text(
                  'Nebras SofT Pos',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 24,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 6),
                const Text(
                  'النظام المحاسبي ونقاط البيع • نبراس SofT',
                  style: TextStyle(color: Color(0xFF94A3B8), fontSize: 13.5),
                ),
                const SizedBox(height: 24),
                if (_errorMsg == null)
                  const CircularProgressIndicator(color: Color(0xFF38BDF8))
                else ...[
                  Text(
                    'حدث خطأ أثناء تهيئة قاعدة البيانات:\n$_errorMsg',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Color(0xFFF87171), fontSize: 13),
                  ),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: () {
                      setState(() => _errorMsg = null);
                      _bootApp();
                    },
                    child: const Text('إعادة المحاولة'),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CountryDialItem {
  final String flag;
  final String name;
  final String dialCode;

  const _CountryDialItem({
    required this.flag,
    required this.name,
    required this.dialCode,
  });
}

class _ScrollingTickerBar extends StatefulWidget {
  final String text;
  const _ScrollingTickerBar({required this.text});

  @override
  State<_ScrollingTickerBar> createState() => _ScrollingTickerBarState();
}

class _ScrollingTickerBarState extends State<_ScrollingTickerBar> {
  final ScrollController _scrollCtrl = ScrollController();
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _timer = Timer.periodic(const Duration(milliseconds: 35), (_) {
        if (!_scrollCtrl.hasClients) return;
        final maxScroll = _scrollCtrl.position.maxScrollExtent;
        if (maxScroll <= 0) return;
        final next = _scrollCtrl.offset + 1.4;
        if (next >= maxScroll) {
          _scrollCtrl.jumpTo(0);
        } else {
          _scrollCtrl.jumpTo(next);
        }
      });
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _scrollCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 36,
      width: double.infinity,
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xFF1545B5), Color(0xFF0D7C66)],
        ),
      ),
      child: ListView(
        controller: _scrollCtrl,
        scrollDirection: Axis.horizontal,
        physics: const NeverScrollableScrollPhysics(),
        children: [
          Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Text(
                '${widget.text}     ✦     ${widget.text}     ✦     ${widget.text}',
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class OnlineActivationService {
  static const String _supabaseUrl = 'https://udognrypdragwmydhmzn.supabase.co';
  static const String _supabasePublishableKey =
      'sb_publishable_PEdJTNOK3EwUvFarWqlzBg_JG42WIbC';

  static Future<({bool ok, String message, String? expiresAt})> activateOnline({
    required String licenseKey,
    required String deviceId,
    required String ownerName,
    required String ownerPhone,
  }) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 12);
    try {
      final uri = Uri.parse('$_supabaseUrl/rest/v1/rpc/activate_license');
      final request = await client.postUrl(uri);
      request.headers.set(
        HttpHeaders.contentTypeHeader,
        'application/json; charset=utf-8',
      );
      request.headers.set('apikey', _supabasePublishableKey);

      request.add(utf8.encode(jsonEncode({
        'p_license_key': licenseKey.trim(),
        'p_device_id': deviceId.trim(),
        'p_owner_name': ownerName.trim(),
        'p_owner_phone': ownerPhone.trim(),
        'p_platform': Platform.isWindows ? 'windows' : 'android',
      })));

      final response = await request.close().timeout(const Duration(seconds: 15));
      final body = await response.transform(utf8.decoder).join();
      final data = jsonDecode(body) as Map<String, dynamic>;

      if (response.statusCode == 200 && data['status'] == 'valid') {
        final expiresAt = (data['expires_at'] ?? '00000000').toString();
        await DatabaseHelper.instance.saveSetting('is_activated', '1');
        await DatabaseHelper.instance.saveSetting('activation_serial', licenseKey.trim());
        await DatabaseHelper.instance.saveSetting('license_expiry', expiresAt);
        await DatabaseHelper.instance.saveSetting(
          'last_seen_timestamp',
          DateTime.now().toUtc().millisecondsSinceEpoch.toString(),
        );
        return (ok: true, message: 'تم التفعيل بنجاح عبر السيرفر', expiresAt: expiresAt);
      }

      return (
        ok: false,
        message: (data['message'] ?? 'السريال غير صالح أو مستخدم على جهاز آخر').toString(),
        expiresAt: null,
      );
    } on SocketException {
      return (ok: false, message: 'لا يوجد اتصال بالإنترنت، تحقق من الشبكة', expiresAt: null);
    } on TimeoutException {
      return (ok: false, message: 'انتهت مهلة الاتصال بالسيرفر، حاول مجدداً', expiresAt: null);
    } catch (e) {
      return (ok: false, message: 'خطأ في الاتصال بالسيرفر: $e', expiresAt: null);
    } finally {
      client.close(force: true);
    }
  }

  static Future<({bool isValid, bool networkError, String message})> checkLicenseOnline({
    required String licenseKey,
    required String deviceId,
  }) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final uri = Uri.parse('$_supabaseUrl/rest/v1/rpc/check_license');
      final request = await client.postUrl(uri);
      request.headers.set(
        HttpHeaders.contentTypeHeader,
        'application/json; charset=utf-8',
      );
      request.headers.set('apikey', _supabasePublishableKey);

      request.add(utf8.encode(jsonEncode({
        'p_license_key': licenseKey.trim(),
        'p_device_id': deviceId.trim(),
      })));

      final response = await request.close().timeout(const Duration(seconds: 10));
      final body = await response.transform(utf8.decoder).join();
      final data = jsonDecode(body) as Map<String, dynamic>;

      if (response.statusCode == 200 && data['status'] == 'valid') {
        final expiresAt = (data['expires_at'] ?? '00000000').toString();
        await DatabaseHelper.instance.saveSetting('license_expiry', expiresAt);
        return (isValid: true, networkError: false, message: 'الترخيص ساري المفعول');
      }

      return (
        isValid: false,
        networkError: false,
        message: (data['message'] ?? 'تم إيقاف الترخيص').toString(),
      );
    } catch (_) {
      return (isValid: true, networkError: true, message: 'وضع عدم الاتصال');
    } finally {
      client.close(force: true);
    }
  }
}

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  static const String _hiddenTelegramUser = 'Nebras_SofT';
  static const String _hiddenWhatsAppNumber = '967735114406';

  static const String _ed25519PublicKeyBase64 =
      'X8jSVCQEgtRmLiSW6M/F3vmTN233FDo8aIZB7uqOqYI=';

  static const List<_CountryDialItem> _countries = [
    _CountryDialItem(flag: '🇾🇪', name: 'اليمن', dialCode: '+967'),
    _CountryDialItem(flag: '🇸🇦', name: 'السعودية', dialCode: '+966'),
    _CountryDialItem(flag: '🇦🇪', name: 'الإمارات', dialCode: '+971'),
    _CountryDialItem(flag: '🇴🇲', name: 'عُمان', dialCode: '+968'),
    _CountryDialItem(flag: '🇰🇼', name: 'الكويت', dialCode: '+965'),
    _CountryDialItem(flag: '🇶🇦', name: 'قطر', dialCode: '+974'),
    _CountryDialItem(flag: '🇧🇭', name: 'البحرين', dialCode: '+973'),
    _CountryDialItem(flag: '🇪🇬', name: 'مصر', dialCode: '+20'),
    _CountryDialItem(flag: '🇯🇴', name: 'الأردن', dialCode: '+962'),
    _CountryDialItem(flag: '🇮🇶', name: 'العراق', dialCode: '+964'),
  ];

  final TextEditingController _nameCtrl = TextEditingController();
  final TextEditingController _phoneCtrl = TextEditingController();
  final TextEditingController _serialCtrl = TextEditingController();

  _CountryDialItem _selectedCountry = _countries.first;
  String _deviceId = '...';
  bool _verifying = false;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    nebrasBotVisible.value = false;
    _loadOrCreateDeviceId();
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _serialCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadOrCreateDeviceId() async {
    final settings = await DatabaseHelper.instance.getSettingsMap();
    String id = (settings['device_hardware_id'] ?? '').trim();

    if (id.isEmpty) {
      final raw =
          '${Platform.operatingSystem}-${Platform.localHostname}-${DateTime.now().millisecondsSinceEpoch}';
      final hash = await Sha256().hash(utf8.encode(raw));
      final hex = hash.bytes
          .take(6)
          .map((b) => b.toRadixString(16).padLeft(2, '0').toUpperCase())
          .join();
      id = 'NSFP-${hex.substring(0, 4)}-${hex.substring(4, 8)}-${hex.substring(8, 12)}';
      await DatabaseHelper.instance.saveSetting('device_hardware_id', id);
    } else if (!id.startsWith('NSFP-')) {
      id = id.startsWith('NS-') ? id.replaceFirst('NS-', 'NSFP-') : 'NSFP-$id';
      await DatabaseHelper.instance.saveSetting('device_hardware_id', id);
    }

    if (!mounted) return;
    setState(() {
      _deviceId = id;
      _nameCtrl.text = (settings['owner_name'] ?? '').trim();
      _phoneCtrl.text = (settings['owner_phone'] ?? '').trim();
    });
  }

  String _buildActivationRequestMessage() {
    final name = _nameCtrl.text.trim();
    final phone = '${_selectedCountry.dialCode}${_phoneCtrl.text.trim()}';
    final platformName = Platform.isWindows ? 'Windows 10/11 (64-bit)' : 'Android';
    return 'السلام عليكم، أرجو إرسال سريال تفعيل نظام Nebras SofT Pos:\n'
        '• الاسم: $name\n'
        '• الجوال: $phone (${_selectedCountry.name})\n'
        '• النظام: $platformName\n'
        '• معرّف الجهاز: $_deviceId';
  }

  Future<bool> _validateBasicFields() async {
    final name = _nameCtrl.text.trim();
    final phone = _phoneCtrl.text.trim();
    if (name.length < 3 || phone.length < 7) {
      setState(() {
        _errorText = 'يرجى إدخال الاسم الكامل (3 أحرف على الأقل) ورقم الجوال الصحيح';
      });
      return false;
    }
    setState(() => _errorText = null);
    await DatabaseHelper.instance.saveSetting('owner_name', name);
    await DatabaseHelper.instance.saveSetting('owner_phone', phone);
    return true;
  }

  Future<void> _sendViaWhatsApp() async {
    if (!await _validateBasicFields()) return;
    final msg = Uri.encodeComponent(_buildActivationRequestMessage());
    final uri = Uri.parse('https://wa.me/$_hiddenWhatsAppNumber?text=$msg');
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  Future<void> _sendViaTelegram() async {
    if (!await _validateBasicFields()) return;
    final msg = Uri.encodeComponent(_buildActivationRequestMessage());
    final uri = Uri.parse('https://t.me/$_hiddenTelegramUser?text=$msg');
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  Uint8List? _tryDecodeBase64(String input) {
    try {
      final normalized = base64Url.normalize(input.trim());
      return Uint8List.fromList(base64Url.decode(normalized));
    } catch (_) {
      try {
        final normalized = base64.normalize(input.trim());
        return Uint8List.fromList(base64.decode(normalized));
      } catch (_) {
        return null;
      }
    }
  }

  Future<bool> _verifyEd25519Serial(String serialInput) async {
    final cleanSerial = serialInput.trim();
    if (cleanSerial.isEmpty) return false;

    final pubKeyBytes = base64Decode(_ed25519PublicKeyBase64);
    final publicKey = SimplePublicKey(pubKeyBytes, type: KeyPairType.ed25519);
    final algorithm = Ed25519();

    if (cleanSerial.startsWith('NSACT-')) {
      final firstDash = cleanSerial.indexOf('-');
      final secondDash = cleanSerial.indexOf('-', firstDash + 1);
      if (secondDash > firstDash) {
        final expiryStr = cleanSerial.substring(firstDash + 1, secondDash).trim();
        final sigPart = cleanSerial.substring(secondDash + 1).trim();

        if (expiryStr != '00000000' && expiryStr.length == 8) {
          final y = int.tryParse(expiryStr.substring(0, 4));
          final m = int.tryParse(expiryStr.substring(4, 6));
          final d = int.tryParse(expiryStr.substring(6, 8));
          if (y == null || m == null || d == null) return false;
          final expDate = DateTime(y, m, d, 23, 59, 59);
          if (DateTime.now().isAfter(expDate)) return false;
        }

        final sigBytes = _tryDecodeBase64(sigPart);
        if (sigBytes != null && sigBytes.length == 64) {
          final sig = Signature(sigBytes, publicKey: publicKey);
          final dev = _deviceId.trim();
          final devUpper = dev.toUpperCase();

          final candidates = <String>[
            '$dev|$expiryStr',
            '$devUpper|$expiryStr',
            'NSACT|$dev|$expiryStr',
            'NSACT|$devUpper|$expiryStr',
            '$dev-$expiryStr',
            '$devUpper-$expiryStr',
            'NSACT-$expiryStr-$dev',
            'NSACT-$expiryStr-$devUpper',
            '$dev:$expiryStr',
            '$expiryStr|$dev',
            dev,
            devUpper,
          ];

          for (final msg in candidates) {
            if (await algorithm.verify(utf8.encode(msg), signature: sig)) {
              await DatabaseHelper.instance.saveSetting('license_expiry', expiryStr);
              return true;
            }
          }
        }
      }
    }

    if (cleanSerial.contains('.')) {
      final parts = cleanSerial.split('.');
      if (parts.length == 2) {
        final payloadPart = parts[0].trim();
        final sigBytes = _tryDecodeBase64(parts[1]);
        if (sigBytes != null && sigBytes.length == 64) {
          final sig = Signature(sigBytes, publicKey: publicKey);
          final payloadBytes = _tryDecodeBase64(payloadPart) ??
              Uint8List.fromList(utf8.encode(payloadPart));

          final okDecoded = await algorithm.verify(payloadBytes, signature: sig);
          final okRaw = okDecoded
              ? true
              : await algorithm.verify(utf8.encode(payloadPart), signature: sig);

          if (okRaw) {
            final payloadText = utf8.decode(payloadBytes, allowMalformed: true);
            if (payloadText.contains(_deviceId) || !payloadText.contains('NSFP-')) {
              return true;
            }
          }
        }
      }
    }

    final directSig = _tryDecodeBase64(cleanSerial);
    if (directSig != null && directSig.length == 64) {
      final sig = Signature(directSig, publicKey: publicKey);
      if (await algorithm.verify(utf8.encode(_deviceId), signature: sig)) {
        return true;
      }
      if (await algorithm.verify(utf8.encode(_deviceId.toUpperCase()), signature: sig)) {
        return true;
      }
    }

    return false;
  }

  Future<void> _verifyAndActivate() async {
    final entered = _serialCtrl.text.trim();
    if (entered.isEmpty) {
      setState(() => _errorText = 'يرجى إدخال سريال التفعيل المرسل من المطور');
      return;
    }

    if (!await _validateBasicFields()) return;

    setState(() {
      _verifying = true;
      _errorText = null;
    });

    try {
      if (!entered.startsWith('NSACT-')) {
        final onlineRes = await OnlineActivationService.activateOnline(
          licenseKey: entered,
          deviceId: _deviceId,
          ownerName: _nameCtrl.text.trim(),
          ownerPhone: '${_selectedCountry.dialCode}${_phoneCtrl.text.trim()}',
        );
        if (onlineRes.ok) {
          await DatabaseHelper.instance.saveSetting('owner_name', _nameCtrl.text.trim());
          await DatabaseHelper.instance.saveSetting('owner_phone', _phoneCtrl.text.trim());
          if (!mounted) return;
          Navigator.of(context).pushReplacement(
            MaterialPageRoute(builder: (_) => const HomeDashboardScreen()),
          );
          return;
        } else {
          if (!mounted) return;
          setState(() {
            _errorText = onlineRes.message;
            _verifying = false;
          });
          return;
        }
      }

      final isValid = await _verifyEd25519Serial(entered);
      if (isValid) {
        await DatabaseHelper.instance.saveSetting('is_activated', '1');
        await DatabaseHelper.instance.saveSetting('activation_serial', entered);
        await DatabaseHelper.instance.saveSetting('owner_name', _nameCtrl.text.trim());
        await DatabaseHelper.instance.saveSetting('owner_phone', _phoneCtrl.text.trim());
        await DatabaseHelper.instance.saveSetting(
          'last_seen_timestamp',
          DateTime.now().toUtc().millisecondsSinceEpoch.toString(),
        );
        if (!mounted) return;
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => const HomeDashboardScreen()),
        );
      } else {
        if (!mounted) return;
        setState(() {
          _errorText = 'سريال التفعيل غير صحيح لهذا الجهاز، تأكد منه أو تواصل مع المطور';
          _verifying = false;
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorText = 'حدث خطأ أثناء التحقق: $e';
        _verifying = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: const Color(0xFF0F172A),
        body: Column(
          children: [
            const SafeArea(
              bottom: false,
              child: _ScrollingTickerBar(
                text:
                    'أهلاً بكم في النظام المحاسبي ونقاط البيع Nebras SofT Pos • أدخل بياناتك وأرسل طلب التفعيل للمطور للحصول على سريال التفعيل الخاص بجهازك فوراً',
              ),
            ),
            Expanded(
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(20),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 460),
                    child: Card(
                      color: Colors.white,
                      elevation: 10,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(22),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const Center(child: NebrasAppLogoWidget(size: 68)),
                            const SizedBox(height: 12),
                            const Text(
                              'طلب تسجيل الدخول وتفعيل النظام',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 19,
                                fontWeight: FontWeight.bold,
                                color: Color(0xFF0F172A),
                              ),
                            ),
                            const SizedBox(height: 4),
                            const Text(
                              'Nebras SofT Pos • نسخة سطح المكتب والجوال',
                              textAlign: TextAlign.center,
                              style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                            ),
                            const SizedBox(height: 14),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF1F5F9),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: const Color(0xFFCBD5E1)),
                              ),
                              child: Row(
                                children: [
                                  const Icon(Icons.devices_rounded, size: 20, color: Color(0xFF1545B5)),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      'معرّف الجهاز: $_deviceId',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 12.5,
                                        color: Color(0xFF1E293B),
                                      ),
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: 'نسخ معرّف الجهاز',
                                    icon: const Icon(Icons.copy_rounded, size: 18),
                                    onPressed: () {
                                      Clipboard.setData(ClipboardData(text: _deviceId));
                                      ScaffoldMessenger.of(context).showSnackBar(
                                        const SnackBar(content: Text('تم نسخ معرّف الجهاز')),
                                      );
                                    },
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 14),
                            TextField(
                              controller: _nameCtrl,
                              textInputAction: TextInputAction.next,
                              decoration: InputDecoration(
                                labelText: 'الاسم الكامل / اسم المحل *',
                                prefixIcon: const Icon(Icons.person_outline),
                                isDense: true,
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                            ),
                            const SizedBox(height: 12),
                            Row(
                              children: [
                                Expanded(
                                  child: TextField(
                                    controller: _phoneCtrl,
                                    keyboardType: TextInputType.phone,
                                    textInputAction: TextInputAction.next,
                                    decoration: InputDecoration(
                                      labelText: 'رقم الجوال *',
                                      prefixIcon: const Icon(Icons.phone_android_rounded),
                                      isDense: true,
                                      border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8),
                                  decoration: BoxDecoration(
                                    border: Border.all(color: Colors.grey.shade400),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: DropdownButtonHideUnderline(
                                    child: DropdownButton<_CountryDialItem>(
                                      value: _selectedCountry,
                                      items: _countries.map((c) {
                                        return DropdownMenuItem<_CountryDialItem>(
                                          value: c,
                                          child: Text(
                                            '${c.flag} ${c.dialCode}',
                                            style: const TextStyle(
                                              fontWeight: FontWeight.bold,
                                              fontSize: 13.5,
                                            ),
                                          ),
                                        );
                                      }).toList(),
                                      onChanged: (val) {
                                        if (val != null) {
                                          setState(() => _selectedCountry = val);
                                        }
                                      },
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 14),
                            Row(
                              children: [
                                Expanded(
                                  child: FilledButton.icon(
                                    style: FilledButton.styleFrom(
                                      backgroundColor: const Color(0xFF16A34A),
                                      padding: const EdgeInsets.symmetric(vertical: 11),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                    ),
                                    onPressed: _sendViaWhatsApp,
                                    icon: const Icon(Icons.chat_rounded, size: 18),
                                    label: const Text('طلب عبر واتساب', style: TextStyle(fontSize: 13)),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: FilledButton.icon(
                                    style: FilledButton.styleFrom(
                                      backgroundColor: const Color(0xFF0284C7),
                                      padding: const EdgeInsets.symmetric(vertical: 11),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                    ),
                                    onPressed: _sendViaTelegram,
                                    icon: const Icon(Icons.send_rounded, size: 18),
                                    label: const Text('طلب عبر تليجرام', style: TextStyle(fontSize: 13)),
                                  ),
                                ),
                              ],
                            ),
                            const Padding(
                              padding: EdgeInsets.symmetric(vertical: 14),
                              child: Divider(height: 1),
                            ),
                            TextField(
                              controller: _serialCtrl,
                              onSubmitted: (_) => _verifyAndActivate(),
                              decoration: InputDecoration(
                                labelText: 'سريال التفعيل (من المطور)',
                                hintText: 'الصق سريال التفعيل هنا',
                                prefixIcon: const Icon(Icons.vpn_key_outlined),
                                isDense: true,
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                            ),
                            if (_errorText != null) ...[
                              const SizedBox(height: 10),
                              Text(
                                _errorText!,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  color: Color(0xFFDC2626),
                                  fontWeight: FontWeight.w600,
                                  fontSize: 12.5,
                                ),
                              ),
                            ],
                            const SizedBox(height: 16),
                            FilledButton.icon(
                              style: FilledButton.styleFrom(
                                backgroundColor: const Color(0xFF1545B5),
                                padding: const EdgeInsets.symmetric(vertical: 13),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                              onPressed: _verifying ? null : _verifyAndActivate,
                              icon: _verifying
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white,
                                      ),
                                    )
                                  : const Icon(Icons.verified_user_rounded),
                              label: const Text(
                                'تفعيل النظام والدخول',
                                style: TextStyle(
                                  fontSize: 15.5,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
