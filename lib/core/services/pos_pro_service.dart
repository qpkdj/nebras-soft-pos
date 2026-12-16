import 'dart:convert';
import 'package:sqflite/sqflite.dart';
import '../database/database_helper.dart';

enum PaymentMethodType {
  cash,       // نقداً (درج الكاشير)
  bankCard,   // بطاقة بنكية (Visa / MasterCard)
  wallet,     // محفظة إلكترونية (جوالي / ون كاش / كريمي)
  credit,     // آجل على حساب العميل
  split,      // دفع مختلط (أكثر من وسيلة في نفس الفاتورة)
}

class BankCardPaymentDetails {
  final String cardBrand;      // Visa, MasterCard, Other
  final String lastFourDigits; // آخر 4 أرقام من البطاقة
  final String authCode;       // رقم المرجع / التفويض من جهاز الشبكة
  final String bankName;       // اسم البنك المستقبل (الكريمي، التضامن، الدولي...)
  final double bankFeePercent; // نسبة عمولة البنك (مثلاً 1.5% أو 0%)

  const BankCardPaymentDetails({
    required this.cardBrand,
    this.lastFourDigits = '',
    this.authCode = '',
    this.bankName = 'الحساب البنكي الرئيسي',
    this.bankFeePercent = 0.0,
  });

  Map<String, dynamic> toJson() => <String, dynamic>{
        'card_brand': cardBrand,
        'last_four': lastFourDigits,
        'auth_code': authCode,
        'bank_name': bankName,
        'fee_percent': bankFeePercent,
      };
}

class PosProService {
  static Future<void> ensureProTablesExist() async {
    final db = await DatabaseHelper.instance.database;

    // 1. جدول مدفوعات الفواتير التفصيلية (يدعم البطاقة البنكية والدفع المختلط)
    await db.execute('''
      CREATE TABLE IF NOT EXISTS invoice_payments (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        invoice_id INTEGER NOT NULL,
        payment_method TEXT NOT NULL, -- cash, bankCard, wallet, credit
        amount REAL NOT NULL,
        currency TEXT DEFAULT 'YER',
        exchange_rate REAL DEFAULT 1.0,
        card_brand TEXT,              -- Visa, MasterCard
        card_last_four TEXT,
        card_auth_code TEXT,
        bank_name TEXT,
        bank_fee_amount REAL DEFAULT 0.0,
        created_at TEXT NOT NULL
      )
    ''');

    // 2. جدول الفواتير المعلقة (Hold Carts)
    await db.execute('''
      CREATE TABLE IF NOT EXISTS held_carts (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        reference_label TEXT NOT NULL,
        customer_name TEXT,
        cart_json TEXT NOT NULL,
        total_amount REAL NOT NULL,
        created_at TEXT NOT NULL
      )
    ''');

    // 3. جدول مرتجعات المبيعات (Sales Returns)
    await db.execute('''
      CREATE TABLE IF NOT EXISTS sales_returns (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        original_invoice_id INTEGER,
        product_id INTEGER NOT NULL,
        product_name TEXT NOT NULL,
        quantity REAL NOT NULL,
        refund_amount REAL NOT NULL,
        refund_method TEXT NOT NULL, -- cash, bankCard, credit
        reason TEXT,
        created_at TEXT NOT NULL
      )
    ''');
  }

  /// تسجيل دفعة بنكية (Visa / MasterCard) أو دفعة مختلطة لفاتورة
  static Future<void> recordInvoicePayments({
    required int invoiceId,
    required List> payments,
  }) async {
    await ensureProTablesExist();
    final db = await DatabaseHelper.instance.database;

    for (final p in payments) {
      final amount = (p['amount'] as num?)?.toDouble() ?? 0.0;
      final feePct = (p['bank_fee_percent'] as num?)?.toDouble() ?? 0.0;
      final feeAmount = double.parse((amount * (feePct / 100.0)).toStringAsFixed(2));

      await db.insert('invoice_payments', <String, dynamic>{
        'invoice_id': invoiceId,
        'payment_method': p['method']?.toString() ?? 'cash',
        'amount': amount,
        'currency': p['currency']?.toString() ?? 'YER',
        'exchange_rate': (p['exchange_rate'] as num?)?.toDouble() ?? 1.0,
        'card_brand': p['card_brand']?.toString(),
        'card_last_four': p['card_last_four']?.toString(),
        'card_auth_code': p['card_auth_code']?.toString(),
        'bank_name': p['bank_name']?.toString(),
        'bank_fee_amount': feeAmount,
        'created_at': DateTime.now().toIso8601String(),
      });
    }
  }

  /// ملخص إغلاق الوردية (Z-Report): يفصل الكاش عن البطاقات البنكية والمحافظ
  static Future> getShiftFinancialBreakdown(
      String fromIso, String toIso) async {
    await ensureProTablesExist();
    final db = await DatabaseHelper.instance.database;
    final rows = await db.query(
      'invoice_payments',
      where: 'created_at >= ? AND created_at <= ?',
      whereArgs: [fromIso, toIso],
    );

    double cashTotal = 0.0;
    double visaTotal = 0.0;
    double masterCardTotal = 0.0;
    double otherBankTotal = 0.0;
    double walletTotal = 0.0;
    double creditTotal = 0.0;
    double bankFeesTotal = 0.0;

    for (final r in rows) {
      final method = r['payment_method']?.toString() ?? 'cash';
      final amt = (r['amount'] as num?)?.toDouble() ?? 0.0;
      final rate = (r['exchange_rate'] as num?)?.toDouble() ?? 1.0;
      final baseAmt = amt * rate;
      final fee = (r['bank_fee_amount'] as num?)?.toDouble() ?? 0.0;

      if (method == 'cash') {
        cashTotal += baseAmt;
      } else if (method == 'bankCard') {
        final brand = (r['card_brand']?.toString() ?? '').toLowerCase();
        if (brand.contains('visa')) {
          visaTotal += baseAmt;
        } else if (brand.contains('master')) {
          masterCardTotal += baseAmt;
        } else {
          otherBankTotal += baseAmt;
        }
        bankFeesTotal += (fee * rate);
      } else if (method == 'wallet') {
        walletTotal += baseAmt;
      } else if (method == 'credit') {
        creditTotal += baseAmt;
      }
    }

    return <String, double>{
      'cash': cashTotal,
      'visa': visaTotal,
      'mastercard': masterCardTotal,
      'other_bank': otherBankTotal,
      'total_bank_cards': visaTotal + masterCardTotal + otherBankTotal,
      'wallet': walletTotal,
      'credit': creditTotal,
      'bank_fees': bankFeesTotal,
    };
  }

  /// تعليق سلة مبيعات حالية
  static Future<int> holdCurrentCart({
    required String label,
    String? customerName,
    required List> items,
    required double totalAmount,
  }) async {
    await ensureProTablesExist();
    final db = await DatabaseHelper.instance.database;
    return await db.insert('held_carts', <String, dynamic>{
      'reference_label': label,
      'customer_name': customerName ?? 'عميل عام',
      'cart_json': jsonEncode(items),
      'total_amount': totalAmount,
      'created_at': DateTime.now().toIso8601String(),
    });
  }

  /// جلب السلات المعلقة
  static Future<List>> getHeldCarts() async {
    await ensureProTablesExist();
    final db = await DatabaseHelper.instance.database;
    return await db.query('held_carts', orderBy: 'id DESC');
  }

  /// حذف سلة معلقة بعد استعادتها
  static Future<void> removeHeldCart(int id) async {
    await ensureProTablesExist();
    final db = await DatabaseHelper.instance.database;
    await db.delete('held_carts', where: 'id = ?', whereArgs: [id]);
  }

  /// تسجيل مرتجع مبيعات وإعادة الكمية للمخزون
  static Future<void> processSalesReturn({
    int? originalInvoiceId,
    required int productId,
    required String productName,
    required double quantity,
    required double refundAmount,
    required String refundMethod,
    String reason = '',
  }) async {
    await ensureProTablesExist();
    final db = await DatabaseHelper.instance.database;

    await db.transaction((txn) async {
      await txn.insert('sales_returns', <String, dynamic>{
        'original_invoice_id': originalInvoiceId,
        'product_id': productId,
        'product_name': productName,
        'quantity': quantity,
        'refund_amount': refundAmount,
        'refund_method': refundMethod,
        'reason': reason,
        'created_at': DateTime.now().toIso8601String(),
      });

      // إعادة الكمية المرتجعة إلى رصيد الصنف في المخزون
      await txn.rawUpdate(
        'UPDATE products SET stock_quantity = stock_quantity + ? WHERE id = ?',
        [quantity, productId],
      );
    });
  }
}
