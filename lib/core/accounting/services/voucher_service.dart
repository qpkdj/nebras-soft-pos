import 'package:sqflite/sqflite.dart';

import '../../../db_helper.dart';
import '../models/accounting_models.dart';
import '../models/voucher_models.dart';
import 'accounting_service.dart';

class VoucherService {
  VoucherService._();
  static final VoucherService instance = VoucherService._();

  Future<Database> get _db => DbHelper.instance.database;

  Future<String> _generateVoucherNumber(
    DatabaseExecutor exec,
    VoucherType type,
  ) async {
    final prefix = type == VoucherType.receipt ? 'RV' : 'PV';
    final now = DateTime.now();
    final datePart =
        '${now.year.toString().padLeft(4, '0')}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}';

    final rows = await exec.rawQuery(
      'SELECT COUNT(*) AS cnt FROM vouchers WHERE voucher_number LIKE ?',
      ['$prefix-$datePart-%'],
    );
    final count = (int.tryParse((rows.first['cnt'] ?? 0).toString()) ?? 0) + 1;
    return '$prefix-$datePart-${count.toString().padLeft(4, '0')}';
  }

  /// اعتماد سند قبض أو صرف وتوليد القيد المحاسبي المتوازن تلقائياً
  Future<int> createVoucher({
    required VoucherType type,
    required int cashOrBankAccountId,
    required int counterAccountId,
    required double amount,
    String currencyCode = 'YER',
    double exchangeRate = 1.0,
    String paymentMethod = 'cash',
    String? referenceNo,
    String? notes,
    DateTime? voucherDate,
  }) async {
    if (amount <= 0) {
      throw ArgumentError('مبلغ السند يجب أن يكون أكبر من صفر');
    }
    if (cashOrBankAccountId == counterAccountId) {
      throw ArgumentError('لا يمكن أن يكون الحساب المقابل نفس حساب الصندوق أو البنك');
    }

    final db = await _db;
    final safeRate = exchangeRate <= 0 ? 1.0 : exchangeRate;
    final amountBase = amount * safeRate;
    final nowIso = DateTime.now().toIso8601String();
    final vDateIso = (voucherDate ?? DateTime.now()).toIso8601String();
    final cleanCurrency = currencyCode.toUpperCase().trim();

    return await db.transaction((txn) async {
      final voucherNumber = await _generateVoucherNumber(txn, type);

      final voucherId = await txn.insert('vouchers', {
        'voucher_number': voucherNumber,
        'voucher_type': type.name,
        'voucher_date': vDateIso,
        'cash_bank_account_id': cashOrBankAccountId,
        'counter_account_id': counterAccountId,
        'amount': amount,
        'currency_code': cleanCurrency,
        'exchange_rate': safeRate,
        'amount_base': amountBase,
        'payment_method': paymentMethod,
        'reference_no': referenceNo,
        'notes': notes,
        'created_at': nowIso,
      });

      final isReceipt = type == VoucherType.receipt;
      final label = isReceipt ? 'سند قبض' : 'سند صرف';
      final noteText = notes?.trim().isNotEmpty == true
          ? '$label رقم $voucherNumber - ${notes!.trim()}'
          : '$label رقم $voucherNumber';

      final lines = isReceipt
          ? <JournalLineModel>[
              JournalLineModel(
                accountId: cashOrBankAccountId,
                debit: amount,
                note: noteText,
              ),
              JournalLineModel(
                accountId: counterAccountId,
                credit: amount,
                note: noteText,
              ),
            ]
          : <JournalLineModel>[
              JournalLineModel(
                accountId: counterAccountId,
                debit: amount,
                note: noteText,
              ),
              JournalLineModel(
                accountId: cashOrBankAccountId,
                credit: amount,
                note: noteText,
              ),
            ];

      await AccountingService.instance.postJournalEntry(
        txn,
        lines: lines,
        description: noteText,
        currencyCode: cleanCurrency,
        exchangeRate: safeRate,
        referenceType: isReceipt ? 'receipt_voucher' : 'payment_voucher',
        referenceId: voucherId,
        entryDate: voucherDate ?? DateTime.now(),
        prefix: isReceipt ? 'RV' : 'PV',
      );

      return voucherId;
    });
  }

  /// جلب السندات المالية مرتبة من الأحدث إلى الأقدم
  Future<List<VoucherModel>> getVouchers({VoucherType? type, int limit = 100}) async {
    final db = await _db;
    final rows = await db.query(
      'vouchers',
      where: type != null ? 'voucher_type = ?' : null,
      whereArgs: type != null ? [type.name] : null,
      orderBy: 'id DESC',
      limit: limit,
    );
    return rows.map((r) => VoucherModel.fromMap(r)).toList();
  }
}
