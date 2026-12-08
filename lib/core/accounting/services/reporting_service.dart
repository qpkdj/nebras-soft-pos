// =============================================================================
// ملف lib/core/accounting/services/reporting_service.dart
// =============================================================================

import 'package:sqflite/sqflite.dart';

import '../../../db_helper.dart';

class ReportingService {
  ReportingService._();
  static final ReportingService instance = ReportingService._();

  Future<Database> get _db => DbHelper.instance.database;

  /// كشف حساب مع رصيد تراكمي بالعملة الأساسية
  Future<List>> getAccountStatement({
    required int accountId,
    String? fromDateIso,
    String? toDateIso,
  }) async {
    final db = await _db;

    final accRows = await db.query(
      'accounts',
      where: 'id = ?',
      whereArgs: [accountId],
      limit: 1,
    );
    if (accRows.isEmpty) return [];

    final nature = (accRows.first['nature'] ?? 'debit').toString();
    double runningBalance =
        ((accRows.first['opening_balance'] ?? 0.0) as num).toDouble();

    final whereClauses = <String>['jl.account_id = ?'];
    final args = <Object?>[accountId];

    if (fromDateIso != null && fromDateIso.isNotEmpty) {
      whereClauses.add('je.entry_date >= ?');
      args.add(fromDateIso);
    }
    if (toDateIso != null && toDateIso.isNotEmpty) {
      whereClauses.add('je.entry_date <= ?');
      args.add(toDateIso);
    }

    final rows = await db.rawQuery('''
      SELECT je.id AS entry_id, je.entry_number, je.entry_date,
             je.description, je.currency_code, je.exchange_rate,
             jl.debit, jl.credit, jl.base_debit, jl.base_credit, jl.note
      FROM journal_lines jl
      INNER JOIN journal_entries je ON je.id = jl.journal_entry_id
      WHERE ${whereClauses.join(' AND ')}
      ORDER BY je.entry_date ASC, je.id ASC, jl.id ASC
    ''', args);

    final statement = >[];
    for (final r in rows) {
      final bDebit = ((r['base_debit'] ?? 0.0) as num).toDouble();
      final bCredit = ((r['base_credit'] ?? 0.0) as num).toDouble();

      runningBalance += nature == 'debit'
          ? (bDebit - bCredit)
          : (bCredit - bDebit);

      statement.add({
        ...r,
        'running_balance': runningBalance,
      });
    }

    return statement;
  }

  /// ميزان المراجعة لجميع الحسابات
  Future<List>> getTrialBalance() async {
    final db = await _db;
    final rows = await db.rawQuery('''
      SELECT a.id, a.code, a.name, a.account_type, a.nature, a.opening_balance,
             COALESCE(SUM(jl.base_debit), 0.0) AS total_debit,
             COALESCE(SUM(jl.base_credit), 0.0) AS total_credit
      FROM accounts a
      LEFT JOIN journal_lines jl ON jl.account_id = a.id
      GROUP BY a.id
      ORDER BY a.code ASC
    ''');

    return rows.map((r) {
      final nature = (r['nature'] ?? 'debit').toString();
      final opening = ((r['opening_balance'] ?? 0.0) as num).toDouble();
      final debit = ((r['total_debit'] ?? 0.0) as num).toDouble();
      final credit = ((r['total_credit'] ?? 0.0) as num).toDouble();

      final netBalance = nature == 'debit'
          ? (opening + debit - credit)
          : (opening + credit - debit);

      return {
        ...r,
        'net_balance': netBalance,
      };
    }).toList();
  }

  /// ملخص الأرباح والخسائر (الإيرادات مقابل المصروفات والتكاليف)
  Future> getProfitAndLossSummary({
    String? fromDateIso,
    String? toDateIso,
  }) async {
    final db = await _db;
    final whereClauses = <String>["a.account_type IN ('revenue', 'expense')"];
    final args = <Object?>[];

    if (fromDateIso != null && fromDateIso.isNotEmpty) {
      whereClauses.add('je.entry_date >= ?');
      args.add(fromDateIso);
    }
    if (toDateIso != null && toDateIso.isNotEmpty) {
      whereClauses.add('je.entry_date <= ?');
      args.add(toDateIso);
    }

    final rows = await db.rawQuery('''
      SELECT a.account_type,
             COALESCE(SUM(jl.base_debit), 0.0) AS sum_debit,
             COALESCE(SUM(jl.base_credit), 0.0) AS sum_credit
      FROM journal_lines jl
      INNER JOIN journal_entries je ON je.id = jl.journal_entry_id
      INNER JOIN accounts a ON a.id = jl.account_id
      WHERE ${whereClauses.join(' AND ')}
      GROUP BY a.account_type
    ''', args);

    double totalRevenue = 0.0;
    double totalExpense = 0.0;

    for (final r in rows) {
      final type = (r['account_type'] ?? '').toString();
      final debit = ((r['sum_debit'] ?? 0.0) as num).toDouble();
      final credit = ((r['sum_credit'] ?? 0.0) as num).toDouble();
      if (type == 'revenue') {
        totalRevenue += (credit - debit);
      } else if (type == 'expense') {
        totalExpense += (debit - credit);
      }
    }

    return {
      'total_revenue': totalRevenue,
      'total_expense': totalExpense,
      'net_profit': totalRevenue - totalExpense,
    };
  }
}
