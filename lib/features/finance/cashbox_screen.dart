import 'dart:async';
import 'package:flutter/material.dart';

import '../../core/accounting/services/accounting_engine.dart';
import '../../core/constants/app_constants.dart';
import '../../core/database/database_helper.dart';
import '../../supabase_sync.dart';

class CashboxScreen extends StatefulWidget {
  const CashboxScreen({super.key});

  @override
  State<CashboxScreen> createState() => _CashboxScreenState();
}

class _CashboxScreenState extends State<CashboxScreen> {
  List> _transactions = [];
  double _cashBalance = 0.0;
  double _walletBalance = 0.0;
  double _totalExpenses = 0.0;
  bool _loading = true;
  String _currency = 'ريال';

  @override
  void initState() {
    super.initState();
    _loadCashbox();
  }

  Future<void> _loadCashbox() async {
    setState(() => _loading = true);
    final settings = await DatabaseHelper.instance.getSettingsMap();
    final summary = await DatabaseHelper.instance.getFinancialSummary();
    final txs = await DatabaseHelper.instance.queryCashTransactions(limit: 250);

    if (!mounted) return;
    setState(() {
      _currency = (settings['currency_symbol'] ?? 'ريال').trim();
      _cashBalance = summary['cashBalance'] ?? 0.0;
      _walletBalance = summary['walletBalance'] ?? 0.0;
      _totalExpenses = summary['expensesTotal'] ?? 0.0;
      _transactions = txs;
      _loading = false;
    });
  }

  Future<void> _showNewEntryDialog({required bool isExpense}) async {
    final amountCtrl = TextEditingController();
    final categoryCtrl = TextEditingController(
      text: isExpense ? 'مصروفات تشغيلية' : 'إيرادات أخرى',
    );
    final descCtrl = TextEditingController();
    String channel = 'cash';

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: Row(
              children: [
                Icon(
                  isExpense ? Icons.remove_circle_outline : Icons.add_circle_outline,
                  color: isExpense
                      ? AppConstants.dangerRed
                      : AppConstants.successGreen,
                ),
                const SizedBox(width: 8),
                Text(isExpense ? 'تسجيل مصروف جديد' : 'تسجيل إيراد / إيداع نقدي'),
              ],
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: amountCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    autofocus: true,
                    decoration: InputDecoration(
                      labelText: 'المبلغ ($_currency) *',
                      border: const OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    value: channel,
                    decoration: const InputDecoration(
                      labelText: 'الحساب / الخزينة',
                      border: OutlineInputBorder(),
                    ),
                    items: const [
                      DropdownMenuItem(
                          value: 'cash', child: Text('الصندوق النقدي (كاش)')),
                      DropdownMenuItem(
                          value: 'wallet', child: Text('المحافظ الإلكترونية')),
                    ],
                    onChanged: (v) {
                      if (v != null) setDialogState(() => channel = v);
                    },
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: categoryCtrl,
                    decoration: const InputDecoration(
                      labelText: 'التصنيف (كهرباء، إيجار، صيانة...)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: descCtrl,
                    decoration: const InputDecoration(
                      labelText: 'البيان والتفاصيل *',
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
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: isExpense
                      ? AppConstants.dangerRed
                      : AppConstants.successGreen,
                ),
                onPressed: () async {
                  final amt = double.tryParse(amountCtrl.text.trim()) ?? 0.0;
                  final desc = descCtrl.text.trim();
                  if (amt <= 0) return;

                  await AccountingEngine.instance.createAndPostVoucher(
                    type: isExpense ? 'payment' : 'receipt',
                    partyName: categoryCtrl.text.trim().isEmpty
                        ? (isExpense ? 'مصروف عام' : 'إيراد عام')
                        : categoryCtrl.text.trim(),
                    partyType: 'general',
                    amount: amt,
                    paymentChannel: channel,
                    notes: desc.isEmpty
                        ? (isExpense ? 'مصروف تشغيلي' : 'إيداع نقدي')
                        : desc,
                  );

                  unawaited(SupabaseSyncService.pushCashTransactionsSnapshot());
                  if (ctx.mounted) Navigator.of(ctx).pop();
                  await _loadCashbox();
                },
                child: const Text('حفظ الحركة'),
              ),
            ],
          ),
        ),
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
          title: const Text('الصندوق والمصروفات'),
          backgroundColor: AppConstants.successGreen,
          foregroundColor: Colors.white,
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: _balanceBox(
                                'رصيد الكاش',
                                '${_cashBalance.toStringAsFixed(1)} $_currency',
                                AppConstants.primaryBlue,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _balanceBox(
                                'رصيد المحافظ',
                                '${_walletBalance.toStringAsFixed(1)} $_currency',
                                AppConstants.accentTeal,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _balanceBox(
                                'المصروفات',
                                '${_totalExpenses.toStringAsFixed(1)} $_currency',
                                AppConstants.dangerRed,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: FilledButton.icon(
                                style: FilledButton.styleFrom(
                                  backgroundColor: AppConstants.successGreen,
                                ),
                                onPressed: () =>
                                    _showNewEntryDialog(isExpense: false),
                                icon: const Icon(Icons.add_circle_outline),
                                label: const Text('إيراد / إيداع'),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: FilledButton.icon(
                                style: FilledButton.styleFrom(
                                  backgroundColor: AppConstants.dangerRed,
                                ),
                                onPressed: () =>
                                    _showNewEntryDialog(isExpense: true),
                                icon: const Icon(Icons.remove_circle_outline),
                                label: const Text('تسجيل مصروف'),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: _transactions.isEmpty
                        ? const Center(child: Text('لا توجد حركات مالية بعد'))
                        : ListView.builder(
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            itemCount: _transactions.length,
                            itemBuilder: (_, idx) {
                              final tx = _transactions[idx];
                              final type = (tx['type'] ?? 'in').toString();
                              final isIn = type == 'in';
                              final amt =
                                  (tx['amount'] as num?)?.toDouble() ?? 0.0;
                              final channel =
                                  (tx['payment_channel'] ?? 'cash').toString();
                              final dateStr = (tx['created_at'] ?? '')
                                  .toString()
                                  .replaceFirst('T', ' ')
                                  .split('.')
                                  .first;

                              return Card(
                                margin: const EdgeInsets.only(bottom: 7),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: ListTile(
                                  leading: CircleAvatar(
                                    backgroundColor: isIn
                                        ? AppConstants.successGreen
                                            .withValues(alpha: 0.12)
                                        : AppConstants.dangerRed
                                            .withValues(alpha: 0.12),
                                    child: Icon(
                                      isIn
                                          ? Icons.south_west_rounded
                                          : Icons.north_east_rounded,
                                      color: isIn
                                          ? AppConstants.successGreen
                                          : AppConstants.dangerRed,
                                    ),
                                  ),
                                  title: Text(
                                    (tx['description'] ??
                                            tx['category'] ??
                                            'حركة مالية')
                                        .toString(),
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 13.5,
                                    ),
                                  ),
                                  subtitle: Text(
                                    '${channel == 'wallet' ? 'محفظة' : 'كاش'} • $dateStr',
                                    style: const TextStyle(fontSize: 11.5),
                                  ),
                                  trailing: Text(
                                    '${isIn ? '+' : '-'}${amt.toStringAsFixed(1)} $_currency',
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 14,
                                      color: isIn
                                          ? AppConstants.successGreen
                                          : AppConstants.dangerRed,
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

  Widget _balanceBox(String title, String value, Color color) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        children: [
          Text(
            title,
            style: const TextStyle(fontSize: 11.5, color: Colors.black54),
          ),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 14,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
