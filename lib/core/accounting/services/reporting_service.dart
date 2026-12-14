import '../../database/database_helper.dart';
import '../../database/db_schema.dart';

class ReportingService {
  ReportingService._();
  static final ReportingService instance = ReportingService._();

  /// ميزان المراجعة (Trial Balance)
  /// يُرجع قائمة بالحسابات مع إجمالي المدين وإجمالي الدائن والرصيد لكل حساب
  Future<List>> getTrialBalance({
    String? fromDate,
    String? toDate,
  }) async {
    final db = await DatabaseHelper.instance.database;

    final conditions = <String>[];
    final args = <dynamic>[];

    if (fromDate != null && fromDate.trim().isNotEmpty) {
      conditions.add('je.entry_date >= ?');
      args.add(fromDate.trim());
    }
    if (toDate != null && toDate.trim().isNotEmpty) {
      conditions.add('je.entry_date <= ?');
      args.add(toDate.trim());
    }

    final dateFilter =
        conditions.isEmpty ? '' : 'AND ${conditions.join(' AND ')}';

    final rows = await db.rawQuery('''
      SELECT
        a.code AS account_code,
        a.name AS account_name,
        a.type AS account_type,
        COALESCE(SUM(jl.debit), 0) AS total_debit,
        COALESCE(SUM(jl.credit), 0) AS total_credit
      FROM ${DbSchema.tableAccounts} a
      LEFT JOIN ${DbSchema.tableJournalLines} jl
        ON jl.account_code = a.code
      LEFT JOIN ${DbSchema.tableJournalEntries} je
        ON je.id = jl.entry_id $dateFilter
      WHERE a.parent_code IS NOT NULL
      GROUP BY a.code, a.name, a.type
      ORDER BY a.code ASC
    ''', args);

    return rows.map((r) {
      final debit = (r['total_debit'] as num?)?.toDouble() ?? 0.0;
      final credit = (r['total_credit'] as num?)?.toDouble() ?? 0.0;
      final type = (r['account_type'] ?? 'asset').toString();
      final isDebitNature = type == 'asset' || type == 'expense';
      final netBalance = isDebitNature ? (debit - credit) : (credit - debit);

      return <String, dynamic>{
        'account_code': r['account_code'],
        'account_name': r['account_name'],
        'account_type': type,
        'total_debit': debit,
        'total_credit': credit,
        'net_balance': netBalance,
      };
    }).toList();
  }

  /// ملخص قائمة الأرباح والخسائر (Profit & Loss)
  Future> getProfitAndLossSummary({
    String? fromDate,
    String? toDate,
  }) async {
    final db = await DatabaseHelper.instance.database;

    final conditions = <String>[];
    final args = <dynamic>[];
    if (fromDate != null && fromDate.trim().isNotEmpty) {
      conditions.add('je.entry_date >= ?');
      args.add(fromDate.trim());
    }
    if (toDate != null && toDate.trim().isNotEmpty) {
      conditions.add('je.entry_date <= ?');
      args.add(toDate.trim());
    }

    final whereClause =
        conditions.isEmpty ? '' : 'WHERE ${conditions.join(' AND ')}';

    final res = await db.rawQuery('''
      SELECT
        COALESCE(SUM(CASE WHEN a.type = 'revenue' THEN (jl.credit - jl.debit) ELSE 0 END), 0) AS total_revenue,
        COALESCE(SUM(CASE WHEN a.type = 'expense' THEN (jl.debit - jl.credit) ELSE 0 END), 0) AS total_expense
      FROM ${DbSchema.tableJournalLines} jl
      INNER JOIN ${DbSchema.tableAccounts} a ON a.code = jl.account_code
      INNER JOIN ${DbSchema.tableJournalEntries} je ON je.id = jl.entry_id
      $whereClause
    ''', args);

    double revenue = (res.first['total_revenue'] as num?)?.toDouble() ?? 0.0;
    double expense = (res.first['total_expense'] as num?)?.toDouble() ?? 0.0;

    // في حال عدم وجود قيود مرحّلة بعد، يتم القراءة من الملخص التشغيلي المباشر
    if (revenue == 0.0 && expense == 0.0 && fromDate == null && toDate == null) {
      final fallback = await DatabaseHelper.instance.getFinancialSummary();
      revenue = fallback['salesTotal'] ?? 0.0;
      expense =
          (fallback['cogsTotal'] ?? 0.0) + (fallback['expensesTotal'] ?? 0.0);
    }

    return {
      'total_revenue': revenue,
      'total_expense': expense,
      'net_profit': revenue - expense,
    };
  }

  /// كشف حساب تفصيلي لحساب محدد من شجرة الحسابات (General Ledger Statement)
  Future<List>> getAccountStatement({
    required String accountCode,
    String? fromDate,
    String? toDate,
  }) async {
    final db = await DatabaseHelper.instance.database;

    final accRows = await db.query(
      DbSchema.tableAccounts,
      where: 'code = ?',
      whereArgs: [accountCode],
      limit: 1,
    );
    final accType = accRows.isNotEmpty
        ? (accRows.first['type'] ?? 'asset').toString()
        : 'asset';
    final isDebitNature = accType == 'asset' || accType == 'expense';

    final conditions = <String>['jl.account_code = ?'];
    final args = <dynamic>[accountCode];

    if (fromDate != null && fromDate.trim().isNotEmpty) {
      conditions.add('je.entry_date >= ?');
      args.add(fromDate.trim());
    }
    if (toDate != null && toDate.trim().isNotEmpty) {
      conditions.add('je.entry_date <= ?');
      args.add(toDate.trim());
    }

    final rows = await db.rawQuery('''
      SELECT
        je.entry_number,
        je.entry_date,
        je.description AS entry_description,
        jl.debit,
        jl.credit,
        jl.memo
      FROM ${DbSchema.tableJournalLines} jl
      INNER JOIN ${DbSchema.tableJournalEntries} je ON je.id = jl.entry_id
      WHERE ${conditions.join(' AND ')}
      ORDER BY je.entry_date ASC, je.id ASC, jl.id ASC
    ''', args);

    double runningBalance = 0.0;
    final statement = >[];

    for (final r in rows) {
      final debit = (r['debit'] as num?)?.toDouble() ?? 0.0;
      final credit = (r['credit'] as num?)?.toDouble() ?? 0.0;
      runningBalance += isDebitNature ? (debit - credit) : (credit - debit);

      statement.add({
        'entry_number': r['entry_number'],
        'entry_date': r['entry_date'],
        'description': (r['memo']?.toString().isNotEmpty ?? false)
            ? r['memo']
            : r['entry_description'],
        'debit': debit,
        'credit': credit,
        'running_balance': runningBalance,
      });
    }

    return statement;
  }

  /// ملخص الميزانية العمومية (Balance Sheet)
  Future> getBalanceSheet() async {
    final tb = await getTrialBalance();
    double totalAssets = 0.0;
    double totalLiabilities = 0.0;
    double totalEquity = 0.0;

    for (final row in tb) {
      final type = (row['account_type'] ?? '').toString();
      final bal = (row['net_balance'] as num?)?.toDouble() ?? 0.0;
      if (type == 'asset') {
        totalAssets += bal;
      } else if (type == 'liability') {
        totalLiabilities += bal;
      } else if (type == 'equity') {
        totalEquity += bal;
      }
    }

    final pnl = await getProfitAndLossSummary();
    final retainedEarnings = pnl['net_profit'] ?? 0.0;

    return {
      'total_assets': totalAssets,
      'total_liabilities': totalLiabilities,
      'total_equity': totalEquity + retainedEarnings,
      'retained_earnings': retainedEarnings,
    };
  }
}
