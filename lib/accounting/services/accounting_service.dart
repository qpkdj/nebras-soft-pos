import 'package:sqflite/sqflite.dart';

import '../../../db_helper.dart';
import '../models/accounting_models.dart';

class AccountingService {
  AccountingService._();
  static final AccountingService instance = AccountingService._();

  Future<Database> get _db => DbHelper.instance.database;

  /// جلب جميع العملات النشطة
  Future<List<CurrencyModel>> getCurrencies({bool onlyActive = true}) async {
    final db = await _db;
    final rows = await db.query(
      'currencies',
      where: onlyActive ? 'is_active = 1' : null,
      orderBy: 'is_base DESC, id ASC',
    );
    return rows.map((r) => CurrencyModel.fromMap(r)).toList();
  }

  /// إضافة أو تحديث عملة وسعر صرفها مقابل العملة الأساسية
  Future<void> upsertCurrency(CurrencyModel currency) async {
    final db = await _db;
    await db.transaction((txn) async {
      if (currency.isBase) {
        await txn.update('currencies', {'is_base': 0});
      }

      final data = currency.toMap();
      if (currency.isBase) {
        data['exchange_rate'] = 1.0;
      } else if (((data['exchange_rate'] as num?) ?? 0).toDouble() <= 0) {
        throw ArgumentError('سعر الصرف يجب أن يكون أكبر من صفر');
      }

      if (currency.id == null) {
        await txn.insert(
          'currencies',
          data,
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      } else {
        await txn.update(
          'currencies',
          data,
          where: 'id = ?',
          whereArgs: [currency.id],
        );
      }
    });
  }

  /// جلب جميع حسابات شجرة الحسابات
  Future<List<AccountModel>> getAccounts({bool onlyPostable = false}) async {
    final db = await _db;
    final rows = await db.query(
      'accounts',
      where: onlyPostable ? 'is_postable = 1' : null,
      orderBy: 'code ASC',
    );
    return rows.map((r) => AccountModel.fromMap(r)).toList();
  }

  /// توليد رقم قيد تسلسلي تلقائي مثل JV-20261207-0001
  Future<String> generateEntryNumber(DatabaseExecutor exec, {String prefix = 'JV'}) async {
    final now = DateTime.now();
    final y = now.year.toString().padLeft(4, '0');
    final m = now.month.toString().padLeft(2, '0');
    final d = now.day.toString().padLeft(2, '0');
    final datePart = '$y$m$d';

    final rows = await exec.rawQuery(
      'SELECT COUNT(*) AS cnt FROM journal_entries WHERE entry_number LIKE ?',
      ['$prefix-$datePart-%'],
    );
    final count = (int.tryParse((rows.first['cnt'] ?? 0).toString()) ?? 0) + 1;
    return '$prefix-$datePart-${count.toString().padLeft(4, '0')}';
  }

  /// ترحيل قيد محاسبي متوازن داخل معاملة قاعدة البيانات
  Future<int> postJournalEntry(
    DatabaseExecutor exec, {
    required List<JournalLineModel> lines,
    String? description,
    String currencyCode = 'YER',
    double exchangeRate = 1.0,
    String? referenceType,
    int? referenceId,
    DateTime? entryDate,
    String prefix = 'JV',
  }) async {
    if (lines.length < 2) {
      throw ArgumentError('يجب أن يحتوي القيد المحاسبي على سطرين على الأقل');
    }

    final safeRate = exchangeRate <= 0 ? 1.0 : exchangeRate;
    double totalDebit = 0.0;
    double totalCredit = 0.0;

    for (final line in lines) {
      if (line.debit < 0 || line.credit < 0) {
        throw ArgumentError('قيم المدين والدائن لا يمكن أن تكون سالبة');
      }
      if (line.debit > 0 && line.credit > 0) {
        throw ArgumentError('لا يمكن أن يكون السطر مديناً ودائناً في نفس الوقت');
      }
      if (line.debit == 0 && line.credit == 0) {
        throw ArgumentError('يجب إدخال قيمة في المدين أو الدائن لكل سطر');
      }
      totalDebit += line.debit;
      totalCredit += line.credit;
    }

    // التحقق من التوازن المحاسبي مع هامش تقريب عشري بسيط
    if ((totalDebit - totalCredit).abs() > 0.005) {
      throw StateError(
        'القيد المحاسبي غير متوازن: المدين ($totalDebit) لا يساوي الدائن ($totalCredit)',
      );
    }

    final nowIso = DateTime.now().toIso8601String();
    final dateIso = (entryDate ?? DateTime.now()).toIso8601String();
    final entryNumber = await generateEntryNumber(exec, prefix: prefix);

    final entryId = await exec.insert('journal_entries', {
      'entry_number': entryNumber,
      'entry_date': dateIso,
      'description': description,
      'currency_code': currencyCode.toUpperCase().trim(),
      'exchange_rate': safeRate,
      'reference_type': referenceType,
      'reference_id': referenceId,
      'created_at': nowIso,
    });

    for (final line in lines) {
      await exec.insert('journal_lines', {
        'journal_entry_id': entryId,
        'account_id': line.accountId,
        'debit': line.debit,
        'credit': line.credit,
        'base_debit': line.debit * safeRate,
        'base_credit': line.credit * safeRate,
        'note': line.note,
      });
    }

    return entryId;
  }

  /// توليد القيد المحاسبي الآلي لفاتورة المبيعات (إيراد + تكلفة مخزون)
  Future<void> recordSaleJournalEntry(
    DatabaseExecutor exec, {
    required int saleId,
    required double total,
    required double totalCost,
    String currencyCode = 'YER',
    double exchangeRate = 1.0,
    bool isCreditSale = false,
    int? customerAccountId,
  }) async {
    if (total <= 0) return;

    final debitAccountCode = isCreditSale ? '1103' : '1101'; // العملاء أو الصندوق الرئيسي
    final resolvedDebitAccountId = customerAccountId ??
        await _getAccountIdByCode(exec, debitAccountCode);
    final salesRevenueAccountId = await _getAccountIdByCode(exec, '4101');

    final lines = <JournalLineModel>[
      JournalLineModel(
        accountId: resolvedDebitAccountId,
        debit: total,
        note: 'فاتورة مبيعات رقم #$saleId',
      ),
      JournalLineModel(
        accountId: salesRevenueAccountId,
        credit: total,
        note: 'إيراد فاتورة مبيعات رقم #$saleId',
      ),
    ];

    await postJournalEntry(
      exec,
      lines: lines,
      description: 'قيد آلي لفاتورة مبيعات رقم #$saleId',
      currencyCode: currencyCode,
      exchangeRate: exchangeRate,
      referenceType: 'sale',
      referenceId: saleId,
      prefix: 'SL',
    );

    if (totalCost > 0) {
      final cogsAccountId = await _getAccountIdByCode(exec, '5101'); // تكلفة البضاعة المباعة
      final inventoryAccountId = await _getAccountIdByCode(exec, '1102'); // المخزون

      await postJournalEntry(
        exec,
        lines: [
          JournalLineModel(
            accountId: cogsAccountId,
            debit: totalCost,
            note: 'تكلفة مبيعات فاتورة رقم #$saleId',
          ),
          JournalLineModel(
            accountId: inventoryAccountId,
            credit: totalCost,
            note: 'صرف مخزني لفاتورة رقم #$saleId',
          ),
        ],
        description: 'قيد تكلفة المخزون لفاتورة مبيعات رقم #$saleId',
        currencyCode: currencyCode,
        exchangeRate: exchangeRate,
        referenceType: 'sale_cogs',
        referenceId: saleId,
        prefix: 'COGS',
      );
    }
  }

  Future<int> _getAccountIdByCode(DatabaseExecutor exec, String code) async {
    final rows = await exec.query(
      'accounts',
      columns: ['id'],
      where: 'code = ?',
      whereArgs: [code],
      limit: 1,
    );
    if (rows.isEmpty || rows.first['id'] == null) {
      throw StateError('الحساب المحاسبي برمز ($code) غير موجود في شجرة الحسابات');
    }
    return rows.first['id'] as int;
  }
}
