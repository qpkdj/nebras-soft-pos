import 'package:sqflite/sqflite.dart';
import '../database/database_helper.dart';

class CreditAndInstallmentsService {
  static Future<void> ensureTablesExist() async {
    final db = await DatabaseHelper.instance.database;
    await db.execute('''
      CREATE TABLE IF NOT EXISTS customer_ledger (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        customer_id INTEGER NOT NULL,
        customer_name TEXT NOT NULL,
        tx_type TEXT NOT NULL, -- invoice, payment
        amount REAL NOT NULL,
        currency TEXT DEFAULT 'YER',
        notes TEXT,
        due_date TEXT,
        created_at TEXT NOT NULL
      )
    ''');
  }

  /// تسجيل فاتورة آجلة أو دفعة سداد في كشف حساب العميل
  static Future<void> recordTransaction({
    required int customerId,
    required String customerName,
    required String txType, // 'invoice' للآجل أو 'payment' للسداد
    required double amount,
    String currency = 'YER',
    String notes = '',
    String? dueDate,
  }) async {
    await ensureTablesExist();
    final db = await DatabaseHelper.instance.database;
    await db.insert('customer_ledger', <String, dynamic>{
      'customer_id': customerId,
      'customer_name': customerName,
      'tx_type': txType,
      'amount': amount,
      'currency': currency,
      'notes': notes,
      'due_date': dueDate,
      'created_at': DateTime.now().toIso8601String(),
    });
  }

  /// حساب الرصيد المتبقي على العميل وجلب حركاته
  static Future> getCustomerStatement(
      int customerId) async {
    await ensureTablesExist();
    final db = await DatabaseHelper.instance.database;
    final rows = await db.query(
      'customer_ledger',
      where: 'customer_id = ?',
      whereArgs: [customerId],
      orderBy: 'id ASC',
    );

    double totalDebit = 0;
    double totalCredit = 0;
    for (final r in rows) {
      final amt = (r['amount'] as num?)?.toDouble() ?? 0.0;
      if (r['tx_type'] == 'invoice') {
        totalDebit += amt;
      } else {
        totalCredit += amt;
      }
    }

    return <String, dynamic>{
      'transactions': rows,
      'totalDebit': totalDebit,
      'totalCredit': totalCredit,
      'balance': totalDebit - totalCredit,
    };
  }

  /// تجهيز نص كشف الحساب للإرسال المباشر عبر واتساب
  static Future<String> buildWhatsAppStatementText({
    required int customerId,
    required String customerName,
    required String storeName,
  }) async {
    final st = await getCustomerStatement(customerId);
    final balance = st['balance'] as double;
    final buffer = StringBuffer();
    buffer.writeln('*$storeName*');
    buffer.writeln('كشف حساب العميل: *$customerName*');
    buffer.writeln('---------------------------');
    buffer.writeln('إجمالي المشتريات الآجلة: ${st['totalDebit']}');
    buffer.writeln('إجمالي السدادات: ${st['totalCredit']}');
    buffer.writeln('*الرصيد المتبقي عليكم: $balance*');
    buffer.writeln('---------------------------');
    buffer.writeln('شكراً لتعاملكم معنا.');
    return buffer.toString();
  }
}
