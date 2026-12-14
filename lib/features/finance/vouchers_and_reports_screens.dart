import 'dart:async';
import 'package:flutter/material.dart';

import '../../core/accounting/models/accounting_models.dart';
import '../../core/accounting/services/accounting_engine.dart';
import '../../core/accounting/services/reporting_service.dart';
import '../../core/constants/app_constants.dart';
import '../../core/database/database_helper.dart';
import '../../core/hardware/thermal_print_service.dart';
import '../../supabase_sync.dart';

// =============================================================================
// 1. شاشة سندات القبض والصرف والقيود المحاسبية (VouchersScreen)
// =============================================================================
class VouchersScreen extends StatefulWidget {
  const VouchersScreen({super.key});

  @override
  State<VouchersScreen> createState() => _VouchersScreenState();
}

class _VouchersScreenState extends State<VouchersScreen> {
  List<VoucherModel> _vouchers = [];
  List> _customers = [];
  List> _suppliers = [];
  bool _loading = true;
  String _currency = 'ريال';

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    setState(() => _loading = true);
    final settings = await DatabaseHelper.instance.getSettingsMap();
    final list = await AccountingEngine.instance.queryVouchers();
    final custs =
        await DatabaseHelper.instance.queryContacts(type: 'customer');
    final supps =
        await DatabaseHelper.instance.queryContacts(type: 'supplier');

    if (!mounted) return;
    setState(() {
      _currency = (settings['currency_symbol'] ?? 'ريال').trim();
      _vouchers = list;
      _customers = custs;
      _suppliers = supps;
      _loading = false;
    });
  }

  Future<void> _showCreateVoucherDialog({required String voucherType}) async {
    final isReceipt = voucherType == 'receipt';
    String partyType = isReceipt ? 'customer' : 'supplier';
    int? selectedPartyId;
    final partyNameCtrl = TextEditingController();
    final amountCtrl = TextEditingController();
    final notesCtrl = TextEditingController();
    String channel = 'cash';

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final contactsList = partyType == 'customer'
              ? _customers
              : (partyType == 'supplier' ? _suppliers : >[]);

          return Directionality(
            textDirection: TextDirection.rtl,
            child: AlertDialog(
              title: Text(
                isReceipt ? 'إصدار سند قبض مالي' : 'إصدار سند صرف مالي',
              ),
              content: SizedBox(
                width: 430,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      DropdownButtonFormField<String>(
                        value: partyType,
                        decoration: const InputDecoration(
                          labelText: 'نوع الجهة',
                          border: OutlineInputBorder(),
                        ),
                        items: const [
                          DropdownMenuItem(
                              value: 'customer', child: Text('عميل')),
                          DropdownMenuItem(
                              value: 'supplier', child: Text('مورد')),
                          DropdownMenuItem(
                              value: 'general', child: Text('حساب عام / أخرى')),
                        ],
                        onChanged: (v) {
                          if (v != null) {
                            setDialogState(() {
                              partyType = v;
                              selectedPartyId = null;
                              partyNameCtrl.clear();
                            });
                          }
                        },
                      ),
                      const SizedBox(height: 10),
                      if (partyType != 'general' && contactsList.isNotEmpty)
                        DropdownButtonFormField<int?>(
                          value: selectedPartyId,
                          isExpanded: true,
                          decoration: InputDecoration(
                            labelText:
                                partyType == 'customer' ? 'اختر العميل' : 'اختر المورد',
                            border: const OutlineInputBorder(),
                          ),
                          items: contactsList
                              .map(
                                (c) => DropdownMenuItem<int?>(
                                  value: c['id'] as int,
                                  child: Text((c['name'] ?? '').toString()),
                                ),
                              )
                              .toList(),
                          onChanged: (id) {
                            setDialogState(() {
                              selectedPartyId = id;
                              if (id != null) {
                                final found = contactsList
                                    .firstWhere((e) => e['id'] == id);
                                partyNameCtrl.text =
                                    (found['name'] ?? '').toString();
                              }
                            });
                          },
                        )
                      else
                        TextField(
                          controller: partyNameCtrl,
                          decoration: const InputDecoration(
                            labelText: 'اسم المستلم / الدافع *',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: amountCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        decoration: InputDecoration(
                          labelText: 'المبلغ ($_currency) *',
                          border: const OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 10),
                      DropdownButtonFormField<String>(
                        value: channel,
                        decoration: const InputDecoration(
                          labelText: 'الخزينة / المحفظة',
                          border: OutlineInputBorder(),
                        ),
                        items: const [
                          DropdownMenuItem(
                              value: 'cash', child: Text('الصندوق النقدي')),
                          DropdownMenuItem(
                              value: 'wallet', child: Text('محفظة إلكترونية')),
                        ],
                        onChanged: (v) {
                          if (v != null) setDialogState(() => channel = v);
                        },
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: notesCtrl,
                        decoration: const InputDecoration(
                          labelText: 'البيان / مقابل',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text('إلغاء'),
                ),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: isReceipt
                        ? AppConstants.successGreen
                        : const Color(0xFFB45309),
                  ),
                  onPressed: () async {
                    final amt = double.tryParse(amountCtrl.text.trim()) ?? 0.0;
                    final pName = partyNameCtrl.text.trim();
                    if (amt <= 0 || pName.isEmpty) return;

                    final created =
                        await AccountingEngine.instance.createAndPostVoucher(
                      type: voucherType,
                      partyName: pName,
                      partyType: partyType,
                      partyId: selectedPartyId,
                      amount: amt,
                      paymentChannel: channel,
                      notes: notesCtrl.text.trim(),
                    );

                    unawaited(SupabaseSyncService.pushCashTransactionsSnapshot());
                    if (selectedPartyId != null) {
                      unawaited(SupabaseSyncService.pushContactsSnapshot());
                    }

                    if (ctx.mounted) Navigator.of(ctx).pop();
                    await _loadData();

                    if (!mounted) return;
                    await ThermalPrintService.printVoucher(
                      title: isReceipt ? 'سند قبض مالي' : 'سند صرف مالي',
                      partyLabel: isReceipt ? 'استلمنا من' : 'صرفنا إلى',
                      partyName: created.partyName,
                      amount: created.amount,
                      notes: created.notes,
                    );
                  },
                  child: const Text('ترحيل وطباعة السند'),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: AppConstants.surfaceBg,
        appBar: AppBar(
          title: const Text('سندات القبض والصرف'),
          backgroundColor: const Color(0xFFB45309),
          foregroundColor: Colors.white,
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Row(
                      children: [
                        Expanded(
                          child: FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: AppConstants.successGreen,
                              padding: const EdgeInsets.symmetric(vertical: 12),
                            ),
                            onPressed: () =>
                                _showCreateVoucherDialog(voucherType: 'receipt'),
                            icon: const Icon(Icons.call_received_rounded),
                            label: const Text('سند قبض جديد'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xFFB45309),
                              padding: const EdgeInsets.symmetric(vertical: 12),
                            ),
                            onPressed: () =>
                                _showCreateVoucherDialog(voucherType: 'payment'),
                            icon: const Icon(Icons.call_made_rounded),
                            label: const Text('سند صرف جديد'),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: _vouchers.isEmpty
                        ? const Center(
                            child: Text('لا توجد سندات قبض أو صرف مسجلة بعد'),
                          )
                        : ListView.builder(
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            itemCount: _vouchers.length,
                            itemBuilder: (_, idx) {
                              final v = _vouchers[idx];
                              final isRec = v.type == 'receipt';
                              return Card(
                                margin: const EdgeInsets.only(bottom: 8),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: ListTile(
                                  leading: CircleAvatar(
                                    backgroundColor: isRec
                                        ? AppConstants.successGreen
                                            .withValues(alpha: 0.12)
                                        : const Color(0xFFB45309)
                                            .withValues(alpha: 0.12),
                                    child: Icon(
                                      isRec
                                          ? Icons.call_received_rounded
                                          : Icons.call_made_rounded,
                                      color: isRec
                                          ? AppConstants.successGreen
                                          : const Color(0xFFB45309),
                                    ),
                                  ),
                                  title: Text(
                                    '${v.voucherNumber} — ${v.partyName}',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 13.5,
                                    ),
                                  ),
                                  subtitle: Text(
                                    '${isRec ? 'سند قبض' : 'سند صرف'} • ${v.notes.isEmpty ? 'بدون ملاحظات' : v.notes}',
                                    style: const TextStyle(fontSize: 12),
                                  ),
                                  trailing: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        '${v.amount.toStringAsFixed(1)} $_currency',
                                        style: TextStyle(
                                          fontWeight: FontWeight.bold,
                                          color: isRec
                                              ? AppConstants.successGreen
                                              : const Color(0xFFB45309),
                                        ),
                                      ),
                                      IconButton(
                                        icon: const Icon(Icons.print_outlined,
                                            size: 20),
                                        onPressed: () {
                                          ThermalPrintService.printVoucher(
                                            title: isRec
                                                ? 'سند قبض مالي'
                                                : 'سند صرف مالي',
                                            partyLabel: 'الجهة',
                                            partyName: v.partyName,
                                            amount: v.amount,
                                            notes: v.notes,
                                          );
                                        },
                                      ),
                                    ],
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
// 2. شاشة التقارير المحاسبية الشاملة (ReportsScreen)
// =============================================================================
class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key});

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;

  List> _trialBalance = [];
  Map<String, double> _pnl = {};
  Map<String, double> _balanceSheet = {};
  List<AccountModel> _accounts = [];
  String _selectedAccountCode = '1101';
  List> _accountStatement = [];

  bool _loading = true;
  String _currency = 'ريال';

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this);
    _loadAllReports();
  }

  Future<void> _loadAllReports() async {
    setState(() => _loading = true);
    final settings = await DatabaseHelper.instance.getSettingsMap();
    final tb = await ReportingService.instance.getTrialBalance();
    final pnl = await ReportingService.instance.getProfitAndLossSummary();
    final bs = await ReportingService.instance.getBalanceSheet();
    final accs = await AccountingEngine.instance.getAllAccounts();
    final leafAccs = accs.where((a) => a.parentCode != null).toList();

    if (leafAccs.isNotEmpty &&
        !leafAccs.any((a) => a.code == _selectedAccountCode)) {
      _selectedAccountCode = leafAccs.first.code;
    }

    final stmt = await ReportingService.instance
        .getAccountStatement(accountCode: _selectedAccountCode);

    if (!mounted) return;
    setState(() {
      _currency = (settings['currency_symbol'] ?? 'ريال').trim();
      _trialBalance = tb;
      _pnl = pnl;
      _balanceSheet = bs;
      _accounts = leafAccs;
      _accountStatement = stmt;
      _loading = false;
    });
  }

  Future<void> _reloadStatement(String code) async {
    setState(() => _selectedAccountCode = code);
    final stmt =
        await ReportingService.instance.getAccountStatement(accountCode: code);
    if (!mounted) return;
    setState(() => _accountStatement = stmt);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: AppConstants.surfaceBg,
        appBar: AppBar(
          title: const Text('التقارير المحاسبية'),
          backgroundColor: const Color(0xFFBE123C),
          foregroundColor: Colors.white,
          actions: [
            IconButton(
              icon: const Icon(Icons.refresh_rounded),
              onPressed: _loadAllReports,
            ),
          ],
          bottom: TabBar(
            controller: _tabController,
            isScrollable: true,
            indicatorColor: Colors.white,
            labelColor: Colors.white,
            unselectedLabelColor: Colors.white70,
            tabs: const [
              Tab(text: 'الأرباح والخسائر'),
              Tab(text: 'ميزان المراجعة'),
              Tab(text: 'الميزانية العمومية'),
              Tab(text: 'كشف حساب تفصيلي'),
            ],
          ),
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : TabBarView(
                controller: _tabController,
                children: [
                  _buildProfitAndLossTab(),
                  _buildTrialBalanceTab(),
                  _buildBalanceSheetTab(),
                  _buildAccountStatementTab(),
                ],
              ),
      ),
    );
  }

  Widget _buildProfitAndLossTab() {
    final rev = _pnl['total_revenue'] ?? 0.0;
    final exp = _pnl['total_expense'] ?? 0.0;
    final net = _pnl['net_profit'] ?? 0.0;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _reportSummaryCard(
          title: 'إجمالي الإيرادات',
          amount: rev,
          color: AppConstants.successGreen,
          icon: Icons.trending_up_rounded,
        ),
        const SizedBox(height: 10),
        _reportSummaryCard(
          title: 'إجمالي التكاليف والمصروفات',
          amount: exp,
          color: AppConstants.dangerRed,
          icon: Icons.trending_down_rounded,
        ),
        const SizedBox(height: 10),
        _reportSummaryCard(
          title: net >= 0 ? 'صافي الربح المحقق' : 'صافي الخسارة',
          amount: net,
          color: net >= 0 ? AppConstants.primaryBlue : AppConstants.dangerRed,
          icon: Icons.account_balance_rounded,
        ),
      ],
    );
  }

  Widget _buildTrialBalanceTab() {
    double sumDebit = 0.0;
    double sumCredit = 0.0;
    for (final r in _trialBalance) {
      sumDebit += (r['total_debit'] as num?)?.toDouble() ?? 0.0;
      sumCredit += (r['total_credit'] as num?)?.toDouble() ?? 0.0;
    }
    final isBalanced = (sumDebit - sumCredit).abs() <= 0.01;

    return Column(
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          color: isBalanced
              ? AppConstants.successGreen.withValues(alpha: 0.12)
              : AppConstants.dangerRed.withValues(alpha: 0.12),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                isBalanced
                    ? 'حالة الميزان: متوازن بالكامل ✅'
                    : 'حالة الميزان: غير متوازن ⚠️',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  color: isBalanced
                      ? AppConstants.successGreen
                      : AppConstants.dangerRed,
                ),
              ),
              Text(
                'مدين: ${sumDebit.toStringAsFixed(1)} | دائن: ${sumCredit.toStringAsFixed(1)}',
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.all(12),
            itemCount: _trialBalance.length,
            itemBuilder: (_, idx) {
              final r = _trialBalance[idx];
              final debit = (r['total_debit'] as num?)?.toDouble() ?? 0.0;
              final credit = (r['total_credit'] as num?)?.toDouble() ?? 0.0;
              final net = (r['net_balance'] as num?)?.toDouble() ?? 0.0;

              return Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  title: Text(
                    '${r['account_code']} - ${r['account_name']}',
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 13.5,
                    ),
                  ),
                  subtitle: Text(
                    'مدين: ${debit.toStringAsFixed(1)} | دائن: ${credit.toStringAsFixed(1)}',
                    style: const TextStyle(fontSize: 12),
                  ),
                  trailing: Text(
                    '${net.toStringAsFixed(1)} $_currency',
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      color: AppConstants.primaryBlue,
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

  Widget _buildBalanceSheetTab() {
    final assets = _balanceSheet['total_assets'] ?? 0.0;
    final liabilities = _balanceSheet['total_liabilities'] ?? 0.0;
    final equity = _balanceSheet['total_equity'] ?? 0.0;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _reportSummaryCard(
          title: 'إجمالي الأصول (النقدية، العملاء، المخزون)',
          amount: assets,
          color: AppConstants.primaryBlue,
          icon: Icons.account_balance_wallet_outlined,
        ),
        const SizedBox(height: 10),
        _reportSummaryCard(
          title: 'إجمالي الالتزامات (مستحقات الموردين)',
          amount: liabilities,
          color: AppConstants.warningAmber,
          icon: Icons.assignment_late_outlined,
        ),
        const SizedBox(height: 10),
        _reportSummaryCard(
          title: 'حقوق الملكية وصافي الأرباح المحتجزة',
          amount: equity,
          color: AppConstants.accentTeal,
          icon: Icons.pie_chart_outline_rounded,
        ),
      ],
    );
  }

  Widget _buildAccountStatementTab() {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: DropdownButtonFormField<String>(
            value: _selectedAccountCode,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'اختر الحساب لعرض كشف الحركة',
              filled: true,
              fillColor: Colors.white,
              border: OutlineInputBorder(),
            ),
            items: _accounts
                .map(
                  (a) => DropdownMenuItem<String>(
                    value: a.code,
                    child: Text('${a.code} — ${a.name}'),
                  ),
                )
                .toList(),
            onChanged: (code) {
              if (code != null) _reloadStatement(code);
            },
          ),
        ),
        Expanded(
          child: _accountStatement.isEmpty
              ? const Center(
                  child: Text('لا توجد قيود مرحّلة على هذا الحساب حتى الآن'),
                )
              : ListView.builder(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  itemCount: _accountStatement.length,
                  itemBuilder: (_, idx) {
                    final row = _accountStatement[idx];
                    final debit = (row['debit'] as num?)?.toDouble() ?? 0.0;
                    final credit = (row['credit'] as num?)?.toDouble() ?? 0.0;
                    final bal =
                        (row['running_balance'] as num?)?.toDouble() ?? 0.0;

                    return Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        title: Text(
                          (row['description'] ?? '').toString(),
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                          ),
                        ),
                        subtitle: Text(
                          '${row['entry_date']} | مدين: ${debit.toStringAsFixed(1)} | دائن: ${credit.toStringAsFixed(1)}',
                          style: const TextStyle(fontSize: 11.5),
                        ),
                        trailing: Text(
                          '${bal.toStringAsFixed(1)} $_currency',
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            color: AppConstants.primaryBlue,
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

  Widget _reportSummaryCard({
    required String title,
    required double amount,
    required Color color,
    required IconData icon,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 24,
            backgroundColor: color.withValues(alpha: 0.12),
            child: Icon(icon, color: color, size: 26),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(fontSize: 13, color: Colors.black54),
                ),
                const SizedBox(height: 4),
                Text(
                  '${amount.toStringAsFixed(2)} $_currency',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: color,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
