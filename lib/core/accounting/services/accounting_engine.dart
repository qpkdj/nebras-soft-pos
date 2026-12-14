import 'package:sqflite/sqflite.dart';
import '../../database/database_helper.dart';
import '../../database/db_schema.dart';
import '../models/accounting_models.dart';

class AccountingEngine {
  AccountingEngine._();
  static final AccountingEngine instance = AccountingEngine._();

  // أكواد الحسابات القياسية
  static const String accCash = '1101';
  static const String accWallet = '1102';
  static const String accReceivables = '1200';
  static const String accInventory = '1300';
  static const String accPayables = '2100';
  static const String accCapital = '3100';
  static const String accSalesRevenue = '4100';
  static const String accOtherRevenue = '4200';
  static const String accCogs = '5100';
  static const String accGeneralExpense = '5200';

  String _generateNumber(String prefix) {
    final now = DateTime.now();
    final stamp =
        '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}-'
        '${now.hour.toString().padLeft(2, '0')}${now.minute.toString().padLeft(2, '0')}${now.second.toString().padLeft(2, '0')}';
    return '$prefix-$stamp';
  }

  // ===========================================================================
  // إدارة شجرة الحسابات
  // ===========================================================================
  Future<List<AccountModel>> getAllAccounts() async {
    final db = await DatabaseHelper.instance.database;
    final rows = await db.query(
      DbSchema.tableAccounts,
      orderBy: 'code ASC',
    );
    return rows.map(AccountModel.fromMap).toList();
  }

  Future<AccountModel?> getAccountByCode(String code) async {
    final db = await DatabaseHelper.instance.database;
    final rows = await db.query(
      DbSchema.tableAccounts,
      where: 'code = ?',
      whereArgs: [code.trim()],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return AccountModel.fromMap(rows.first);
  }

  Future<int> addCustomAccount(AccountModel account) async {
    final db = await DatabaseHelper.instance.database;
    return db.insert(
      DbSchema.tableAccounts,
      account.toMap(),
      conflictAlgorithm: ConflictAlgorithm.abort,
    );
  }

  // ===========================================================================
  // ترحيل القيود المحاسبية المزدوجة (Double-Entry Validation)
  // ===========================================================================
  Future<int> recordJournalEntry({
    required String description,
    required List<JournalLineModel> lines,
    String? entryDate,
    String? referenceType,
    int? referenceId,
  }) async {
    final validLines =
        lines.where((l) => l.debit > 0.0001 || l.credit > 0.0001).toList();
    if (validLines.length < 2) {
      throw ArgumentError('يجب أن يحتوي القيد المحاسبي على طرفين على الأقل.');
    }

    double totalDebit = 0.0;
    double totalCredit = 0.0;
    for (final line in validLines) {
      totalDebit += line.debit;
      totalCredit += line.credit;
    }

    if ((totalDebit - totalCredit).abs() > 0.01) {
      throw StateError(
        'القيد غير متوازن! إجمالي المدين ($totalDebit) لا يساوي إجمالي الدائن ($totalCredit).',
      );
    }

    final db = await DatabaseHelper.instance.database;
    final now = DateTime.now().toIso8601String();
    final date = entryDate ?? now.split('T').first;
    final entryNumber = _generateNumber('JV');

    return db.transaction<int>((txn) async {
      final entryId = await txn.insert(DbSchema.tableJournalEntries, {
        'entry_number': entryNumber,
        'entry_date': date,
        'description': description,
        'reference_type': referenceType ?? 'manual',
        'reference_id': referenceId,
        'created_at': now,
      });

      for (final line in validLines) {
        await txn.insert(
          DbSchema.tableJournalLines,
          line.toMap(overrideEntryId: entryId),
        );
      }
      return entryId;
    });
  }

  // ===========================================================================
  // الترحيل الآلي لفواتير المبيعات والمشتريات
  // ===========================================================================
  Future<void> postSaleInvoiceEntry({
    required int invoiceId,
    required String invoiceNumber,
    required double totalAmount,
    required double paidAmount,
    required double remainingAmount,
    required double totalCostOfGoods,
    required String paymentChannel,
    String customerName = 'عميل نقدي',
  }) async {
    if (totalAmount <= 0) return;

    final cashAccCode = paymentChannel == 'wallet' ? accWallet : accCash;
    final cashAccName = paymentChannel == 'wallet'
        ? 'المحافظ الإلكترونية'
        : 'الصندوق الرئيسي (كاش)';

    final lines = <JournalLineModel>[];

    if (paidAmount > 0) {
      lines.add(
        JournalLineModel(
          accountCode: cashAccCode,
          accountName: cashAccName,
          debit: paidAmount,
          memo: 'تحصيل نقدي/محفظة - فاتورة $invoiceNumber',
        ),
      );
    }

    if (remainingAmount > 0) {
      lines.add(
        JournalLineModel(
          accountCode: accReceivables,
          accountName: 'الذمم المدينة (العملاء)',
          debit: remainingAmount,
          memo: 'مبيعات آجلة - $customerName ($invoiceNumber)',
        ),
      );
    }

    lines.add(
      JournalLineModel(
        accountCode: accSalesRevenue,
        accountName: 'إيرادات المبيعات',
        credit: totalAmount,
        memo: 'إيراد فاتورة مبيعات رقم $invoiceNumber',
      ),
    );

    // قيد إثبات تكلفة البضاعة المباعة وتخفيض المخزون
    if (totalCostOfGoods > 0) {
      lines.add(
        JournalLineModel(
          accountCode: accCogs,
          accountName: 'تكلفة البضاعة المباعة',
          debit: totalCostOfGoods,
          memo: 'تكلفة مبيعات فاتورة $invoiceNumber',
        ),
      );
      lines.add(
        JournalLineModel(
          accountCode: accInventory,
          accountName: 'المخزون السلعي',
          credit: totalCostOfGoods,
          memo: 'صرف مخزني - فاتورة $invoiceNumber',
        ),
      );
    }

    await recordJournalEntry(
      description: 'قيد مبيعات آلي - فاتورة $invoiceNumber ($customerName)',
      lines: lines,
      referenceType: 'sale',
      referenceId: invoiceId,
    );
  }

  Future<void> postPurchaseInvoiceEntry({
    required int invoiceId,
    required String invoiceNumber,
    required double totalAmount,
    required double paidAmount,
    required double remainingAmount,
    required String paymentChannel,
    String supplierName = 'مورد عام',
  }) async {
    if (totalAmount <= 0) return;

    final cashAccCode = paymentChannel == 'wallet' ? accWallet : accCash;
    final cashAccName = paymentChannel == 'wallet'
        ? 'المحافظ الإلكترونية'
        : 'الصندوق الرئيسي (كاش)';

    final lines = <JournalLineModel>[
      JournalLineModel(
        accountCode: accInventory,
        accountName: 'المخزون السلعي',
        debit: totalAmount,
        memo: 'توريد بضاعة - فاتورة مشتريات $invoiceNumber',
      ),
    ];

    if (paidAmount > 0) {
      lines.add(
        JournalLineModel(
          accountCode: cashAccCode,
          accountName: cashAccName,
          credit: paidAmount,
          memo: 'سداد مشتريات - فاتورة $invoiceNumber',
        ),
      );
    }

    if (remainingAmount > 0) {
      lines.add(
        JournalLineModel(
          accountCode: accPayables,
          accountName: 'الذمم الدائنة (الموردون)',
          credit: remainingAmount,
          memo: 'مشتريات آجلة - $supplierName ($invoiceNumber)',
        ),
      );
    }

    await recordJournalEntry(
      description: 'قيد مشتريات آلي - فاتورة $invoiceNumber ($supplierName)',
      lines: lines,
      referenceType: 'purchase',
      referenceId: invoiceId,
    );
  }

  // ===========================================================================
  // سندات القبض والصرف وترحيلها الآلي
  // ===========================================================================
  Future<VoucherModel> createAndPostVoucher({
    required String type, // 'receipt' (قبض) أو 'payment' (صرف)
    required String partyName,
    required double amount,
    String? partyType, // 'customer', 'supplier', 'general'
    int? partyId,
    String paymentChannel = 'cash',
    String? customAccountCode,
    String notes = '',
  }) async {
    if (amount <= 0) {
      throw ArgumentError('يجب أن يكون مبلغ السند أكبر من صفر.');
    }

    final isReceipt = type == 'receipt';
    final now = DateTime.now().toIso8601String();
    final voucherNumber = _generateNumber(isReceipt ? 'RCV' : 'PAY');

    final cashAccCode = paymentChannel == 'wallet' ? accWallet : accCash;
    final cashAccName = paymentChannel == 'wallet'
        ? 'المحافظ الإلكترونية'
        : 'الصندوق الرئيسي (كاش)';

    String contraCode = customAccountCode ?? '';
    if (contraCode.isEmpty) {
      if (partyType == 'customer') {
        contraCode = accReceivables;
      } else if (partyType == 'supplier') {
        contraCode = accPayables;
      } else {
        contraCode = isReceipt ? accOtherRevenue : accGeneralExpense;
      }
    }

    final contraAccount = await getAccountByCode(contraCode);
    final contraName = contraAccount?.name ??
        (isReceipt ? 'الذمم المدينة / إيرادات' : 'الذمم الدائنة / مصروفات');

    final db = await DatabaseHelper.instance.database;
    final voucher = VoucherModel(
      voucherNumber: voucherNumber,
      type: type,
      partyType: partyType ?? 'general',
      partyId: partyId,
      partyName: partyName.trim(),
      amount: amount,
      paymentChannel: paymentChannel,
      accountCode: contraCode,
      notes: notes.trim(),
      createdAt: now,
    );

    final voucherId = await db.insert(DbSchema.tableVouchers, voucher.toMap());

    // تحديث رصيد العميل أو المورد إذا كان السند مرتبطاً بجهة
    if (partyId != null &&
        (partyType == 'customer' || partyType == 'supplier')) {
      await DatabaseHelper.instance.recordContactPayment(
        contactId: partyId,
        contactType: partyType!,
        amount: amount,
        paymentChannel: paymentChannel,
        notes: '${isReceipt ? 'سند قبض' : 'سند صرف'} رقم $voucherNumber - $notes',
      );
    } else {
      // تسجيل الحركة في الصندوق العام
      await DatabaseHelper.instance.insertCashTransaction({
        'type': isReceipt ? 'in' : 'expense',
        'amount': amount,
        'category': isReceipt ? 'سند قبض' : 'سند صرف',
        'description':
            '${isReceipt ? 'سند قبض' : 'سند صرف'} ($voucherNumber) - $partyName: $notes',
        'payment_channel': paymentChannel,
        'reference_id': voucherId.toString(),
        'created_at': now,
      });
    }

    // إنشاء القيد المزدوج للسند
    final lines = isReceipt
        ? <JournalLineModel>[
            JournalLineModel(
              accountCode: cashAccCode,
              accountName: cashAccName,
              debit: amount,
              memo: 'سند قبض $voucherNumber من $partyName',
            ),
            JournalLineModel(
              accountCode: contraCode,
              accountName: contraName,
              credit: amount,
              memo: notes.isEmpty ? 'سند قبض $voucherNumber' : notes,
            ),
          ]
        : <JournalLineModel>[
            JournalLineModel(
              accountCode: contraCode,
              accountName: contraName,
              debit: amount,
              memo: notes.isEmpty ? 'سند صرف $voucherNumber' : notes,
            ),
            JournalLineModel(
              accountCode: cashAccCode,
              accountName: cashAccName,
              credit: amount,
              memo: 'سند صرف $voucherNumber إلى $partyName',
            ),
          ];

    await recordJournalEntry(
      description:
          '${isReceipt ? 'سند قبض' : 'سند صرف'} رقم $voucherNumber - $partyName',
      lines: lines,
      referenceType: 'voucher',
      referenceId: voucherId,
    );

    return VoucherModel(
      id: voucherId,
      voucherNumber: voucher.voucherNumber,
      type: voucher.type,
      partyType: voucher.partyType,
      partyId: voucher.partyId,
      partyName: voucher.partyName,
      amount: voucher.amount,
      paymentChannel: voucher.paymentChannel,
      accountCode: voucher.accountCode,
      notes: voucher.notes,
      createdAt: voucher.createdAt,
    );
  }

  Future<List<VoucherModel>> queryVouchers({String? type}) async {
    final db = await DatabaseHelper.instance.database;
    final rows = await db.query(
      DbSchema.tableVouchers,
      where: type != null ? 'type = ?' : null,
      whereArgs: type != null ? [type] : null,
      orderBy: 'id DESC',
      limit: 200,
    );
    return rows.map(VoucherModel.fromMap).toList();
  }

  Future<List<JournalEntryModel>> queryJournalEntries({int limit = 100}) async {
    final db = await DatabaseHelper.instance.database;
    final entryRows = await db.query(
      DbSchema.tableJournalEntries,
      orderBy: 'id DESC',
      limit: limit,
    );

    final results = <JournalEntryModel>[];
    for (final row in entryRows) {
      final entryId = row['id'] as int;
      final lineRows = await db.query(
        DbSchema.tableJournalLines,
        where: 'entry_id = ?',
        whereArgs: [entryId],
        orderBy: 'id ASC',
      );
      results.add(
        JournalEntryModel.fromMap(
          row,
          lines: lineRows.map(JournalLineModel.fromMap).toList(),
        ),
      );
    }
    return results;
  }
}
