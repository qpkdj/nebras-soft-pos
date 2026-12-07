import 'package:flutter/material.dart';

import '../models/accounting_models.dart';
import '../services/accounting_service.dart';
import '../services/reporting_service.dart';

class AccountingReportsScreen extends StatefulWidget {
  const AccountingReportsScreen({super.key});

  @override
  State<AccountingReportsScreen> createState() =>
      _AccountingReportsScreenState();
}

class _AccountingReportsScreenState extends State<AccountingReportsScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;

  List<AccountModel> _accounts = [];
  int? _selectedAccountId;
  List> _statementRows = [];
  List> _trialBalanceRows = [];
  bool _isLoading = true;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _loadInitialData();
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _loadInitialData() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final accounts = await AccountingService.instance.getAccounts();
      final trial = await ReportingService.instance.getTrialBalance();

      final defaultAccountId = accounts.isNotEmpty
          ? (accounts.firstWhere(
                (a) => a.code == '1101',
                orElse: () => accounts.first,
              ))
              .id
          : null;

      List> statement = [];
      if (defaultAccountId != null) {
        statement = await ReportingService.instance.getAccountStatement(
          accountId: defaultAccountId,
        );
      }

      if (!mounted) return;
      setState(() {
        _accounts = accounts;
        _selectedAccountId = defaultAccountId;
        _trialBalanceRows = trial;
        _statementRows = statement;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = e.toString();
        _isLoading = false;
      });
    }
  }

  Future<void> _onAccountChanged(int? accountId) async {
    if (accountId == null) return;
    setState(() {
      _selectedAccountId = accountId;
      _isLoading = true;
    });
    try {
      final rows = await ReportingService.instance.getAccountStatement(
        accountId: accountId,
      );
      if (!mounted) return;
      setState(() {
        _statementRows = rows;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = e.toString();
        _isLoading = false;
      });
    }
  }

  String _fmt(dynamic value) {
    final numVal = (value is num)
        ? value.toDouble()
        : double.tryParse((value ?? '0').toString()) ?? 0.0;
    return numVal.toStringAsFixed(2);
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('التقارير المحاسبية'),
          actions: [
            IconButton(
              icon: const Icon(Icons.refresh),
              tooltip: 'تحديث',
              onPressed: _loadInitialData,
            ),
          ],
          bottom: TabBar(
            controller: _tabController,
            tabs: const [
              Tab(icon: Icon(Icons.receipt_long), text: 'كشف حساب'),
              Tab(icon: Icon(Icons.balance), text: 'ميزان المراجعة'),
            ],
          ),
        ),
        body: _isLoading
            ? const Center(child: CircularProgressIndicator())
            : _errorMessage != null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        _errorMessage!,
                        style: const TextStyle(color: Colors.red),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  )
                : TabBarView(
                    controller: _tabController,
                    children: [
                      _buildAccountStatementTab(),
                      _buildTrialBalanceTab(),
                    ],
                  ),
      ),
    );
  }

  Widget _buildAccountStatementTab() {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: DropdownButtonFormField<int>(
            value: _selectedAccountId,
            decoration: const InputDecoration(
              labelText: 'اختر الحساب',
              border: OutlineInputBorder(),
            ),
            items: _accounts
                .where((a) => a.id != null)
                .map(
                  (acc) => DropdownMenuItem<int>(
                    value: acc.id,
                    child: Text('${acc.code} - ${acc.name}'),
                  ),
                )
                .toList(),
            onChanged: _onAccountChanged,
          ),
        ),
        Expanded(
          child: _statementRows.isEmpty
              ? const Center(child: Text('لا توجد حركات مسجلة لهذا الحساب'))
              : ListView.separated(
                  itemCount: _statementRows.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (context, index) {
                    final row = _statementRows[index];
                    final entryNo = (row['entry_number'] ?? '').toString();
                    final desc = (row['description'] ?? row['note'] ?? '')
                        .toString();
                    final dateStr = (row['entry_date'] ?? '').toString();
                    final shortDate = dateStr.length >= 10
                        ? dateStr.substring(0, 10)
                        : dateStr;

                    return ListTile(
                      title: Text(desc.isEmpty ? entryNo : '$entryNo • $desc'),
                      subtitle: Text(
                        '$shortDate | مدين: ${_fmt(row['base_debit'])} | دائن: ${_fmt(row['base_credit'])}',
                      ),
                      trailing: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          const Text(
                            'الرصيد',
                            style: TextStyle(fontSize: 11, color: Colors.grey),
                          ),
                          Text(
                            _fmt(row['running_balance']),
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ],
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildTrialBalanceTab() {
    double sumDebit = 0.0;
    double sumCredit = 0.0;
    for (final r in _trialBalanceRows) {
      sumDebit += ((r['total_debit'] ?? 0.0) as num).toDouble();
      sumCredit += ((r['total_credit'] ?? 0.0) as num).toDouble();
    }
    final isBalanced = (sumDebit - sumCredit).abs() <= 0.01;

    return Column(
      children: [
        Container(
          width: double.infinity,
          margin: const EdgeInsets.all(12),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: isBalanced
                ? Colors.green.withValues(alpha: 0.1)
                : Colors.red.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: isBalanced ? Colors.green : Colors.red,
            ),
          ),
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            runSpacing: 8,
            children: [
              Text('إجمالي المدين: ${_fmt(sumDebit)}'),
              Text('إجمالي الدائن: ${_fmt(sumCredit)}'),
              Text(
                isBalanced ? 'ميزان المراجعة متوازن' : 'تنبيه: يوجد فرق توازن',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  color: isBalanced ? Colors.green[800] : Colors.red[800],
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: _trialBalanceRows.isEmpty
              ? const Center(child: Text('لا توجد حسابات لعرضها'))
              : ListView.separated(
                  itemCount: _trialBalanceRows.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (context, index) {
                    final r = _trialBalanceRows[index];
                    final code = (r['code'] ?? '').toString();
                    final name = (r['name'] ?? '').toString();
                    return ListTile(
                      title: Text('$code - $name'),
                      subtitle: Text(
                        'مدين: ${_fmt(r['total_debit'])} | دائن: ${_fmt(r['total_credit'])}',
                      ),
                      trailing: Text(
                        _fmt(r['net_balance']),
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}
