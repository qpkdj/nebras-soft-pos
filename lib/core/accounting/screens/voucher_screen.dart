import 'package:flutter/material.dart';

import '../../sync/services/audit_and_sync_service.dart';
import '../models/accounting_models.dart';
import '../models/voucher_models.dart';
import '../services/accounting_service.dart';
import '../services/voucher_service.dart';

class VoucherScreen extends StatefulWidget {
  const VoucherScreen({super.key});

  @override
  State<VoucherScreen> createState() => _VoucherScreenState();
}

class _VoucherScreenState extends State<VoucherScreen> {
  final _formKey = GlobalKey<FormState>();
  final _amountController = TextEditingController();
  final _rateController = TextEditingController(text: '1.0');
  final _refController = TextEditingController();
  final _notesController = TextEditingController();

  VoucherType _selectedType = VoucherType.receipt;
  List<AccountModel> _postableAccounts = [];
  List<CurrencyModel> _currencies = [];
  List<VoucherModel> _vouchers = [];

  int? _cashAccountId;
  int? _counterAccountId;
  String _selectedCurrency = 'YER';
  String _paymentMethod = 'cash';

  bool _isLoading = true;
  bool _isSubmitting = false;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  @override
  void dispose() {
    _amountController.dispose();
    _rateController.dispose();
    _refController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _loadData() async {
    setState(() => _isLoading = true);
    try {
      final accounts =
          await AccountingService.instance.getAccounts(onlyPostable: true);
      final currencies = await AccountingService.instance.getCurrencies();
      final vouchers = await VoucherService.instance.getVouchers(limit: 50);

      int? defaultCashId = _cashAccountId;
      if (defaultCashId == null && accounts.isNotEmpty) {
        final cashAcc = accounts.firstWhere(
          (a) => a.code == '1101',
          orElse: () => accounts.first,
        );
        defaultCashId = cashAcc.id;
      }

      int? defaultCounterId = _counterAccountId;
      if (defaultCounterId == null && accounts.isNotEmpty) {
        final targetCode =
            _selectedType == VoucherType.receipt ? '1103' : '2101';
        final counterAcc = accounts.firstWhere(
          (a) => a.code == targetCode,
          orElse: () => accounts.firstWhere(
            (a) => a.id != defaultCashId,
            orElse: () => accounts.first,
          ),
        );
        defaultCounterId = counterAcc.id;
      }

      String defaultCurrency = _selectedCurrency;
      double defaultRate = double.tryParse(_rateController.text) ?? 1.0;
      if (currencies.isNotEmpty) {
        final cur = currencies.firstWhere(
          (c) => c.code == defaultCurrency,
          orElse: () => currencies.first,
        );
        defaultCurrency = cur.code;
        defaultRate = cur.exchangeRate;
      }

      if (!mounted) return;
      setState(() {
        _postableAccounts = accounts;
        _currencies = currencies;
        _vouchers = vouchers;
        _cashAccountId = defaultCashId;
        _counterAccountId = defaultCounterId;
        _selectedCurrency = defaultCurrency;
        _rateController.text = defaultRate.toString();
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _isLoading = false);
      _showSnack('تعذر تحميل البيانات: $e', isError: true);
    }
  }

  void _onVoucherTypeChanged(VoucherType newType) {
    setState(() {
      _selectedType = newType;
      if (_postableAccounts.isNotEmpty) {
        final targetCode = newType == VoucherType.receipt ? '1103' : '2101';
        final match = _postableAccounts.where((a) => a.code == targetCode);
        if (match.isNotEmpty && match.first.id != _cashAccountId) {
          _counterAccountId = match.first.id;
        }
      }
    });
  }

  void _onCurrencyChanged(String? code) {
    if (code == null) return;
    final found = _currencies.where((c) => c.code == code);
    setState(() {
      _selectedCurrency = code;
      if (found.isNotEmpty) {
        _rateController.text = found.first.exchangeRate.toString();
      }
    });
  }

  Future<void> _submitVoucher() async {
    if (!_formKey.currentState!.validate()) return;
    if (_cashAccountId == null || _counterAccountId == null) {
      _showSnack('يرجى اختيار حساب الصندوق والحساب المقابل', isError: true);
      return;
    }

    final amount = double.tryParse(_amountController.text.trim()) ?? 0.0;
    final rate = double.tryParse(_rateController.text.trim()) ?? 1.0;

    setState(() => _isSubmitting = true);
    try {
      final voucherId = await VoucherService.instance.createVoucher(
        type: _selectedType,
        cashOrBankAccountId: _cashAccountId!,
        counterAccountId: _counterAccountId!,
        amount: amount,
        currencyCode: _selectedCurrency,
        exchangeRate: rate,
        paymentMethod: _paymentMethod,
        referenceNo:
            _refController.text.trim().isEmpty ? null : _refController.text.trim(),
        notes: _notesController.text.trim().isEmpty
            ? null
            : _notesController.text.trim(),
      );

      await AuditAndSyncService.instance.logAction(
        action: _selectedType == VoucherType.receipt
            ? 'create_receipt_voucher'
            : 'create_payment_voucher',
        entityType: 'voucher',
        entityId: voucherId.toString(),
        details: {
          'type': _selectedType.name,
          'amount': amount,
          'currency': _selectedCurrency,
          'exchange_rate': rate,
        },
      );

      _amountController.clear();
      _refController.clear();
      _notesController.clear();

      await _loadData();
      if (!mounted) return;
      _showSnack(
        _selectedType == VoucherType.receipt
            ? 'تم اعتماد سند القبض وترحيل القيد بنجاح'
            : 'تم اعتماد سند الصرف وترحيل القيد بنجاح',
      );
    } catch (e) {
      if (!mounted) return;
      _showSnack('خطأ أثناء حفظ السند: $e', isError: true);
    } finally {
      if (mounted) {
        setState(() => _isSubmitting = false);
      }
    }
  }

  void _showSnack(String message, {bool isError = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? Colors.red[700] : Colors.green[700],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('سندات القبض والصرف'),
          actions: [
            IconButton(
              icon: const Icon(Icons.refresh),
              tooltip: 'تحديث',
              onPressed: _loadData,
            ),
          ],
        ),
        body: _isLoading
            ? const Center(child: CircularProgressIndicator())
            : Column(
                children: [
                  SingleChildScrollView(
                    padding: const EdgeInsets.all(12),
                    child: Form(
                      key: _formKey,
                      child: Card(
                        elevation: 2,
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              SegmentedButton<VoucherType>(
                                segments: const [
                                  ButtonSegment(
                                    value: VoucherType.receipt,
                                    label: Text('سند قبض'),
                                    icon: Icon(Icons.arrow_downward),
                                  ),
                                  ButtonSegment(
                                    value: VoucherType.payment,
                                    label: Text('سند صرف'),
                                    icon: Icon(Icons.arrow_upward),
                                  ),
                                ],
                                selected: {_selectedType},
                                onSelectionChanged: (set) {
                                  if (set.isNotEmpty) {
                                    _onVoucherTypeChanged(set.first);
                                  }
                                },
                              ),
                              const SizedBox(height: 12),
                              DropdownButtonFormField<int>(
                                value: _cashAccountId,
                                decoration: const InputDecoration(
                                  labelText: 'حساب الصندوق / البنك',
                                  border: OutlineInputBorder(),
                                ),
                                items: _postableAccounts
                                    .where((a) => a.id != null)
                                    .map(
                                      (a) => DropdownMenuItem<int>(
                                        value: a.id,
                                        child: Text('${a.code} - ${a.name}'),
                                      ),
                                    )
                                    .toList(),
                                onChanged: (v) =>
                                    setState(() => _cashAccountId = v),
                              ),
                              const SizedBox(height: 10),
                              DropdownButtonFormField<int>(
                                value: _counterAccountId,
                                decoration: const InputDecoration(
                                  labelText: 'الحساب المقابل (عميل / مورد / مصروف)',
                                  border: OutlineInputBorder(),
                                ),
                                items: _postableAccounts
                                    .where((a) => a.id != null)
                                    .map(
                                      (a) => DropdownMenuItem<int>(
                                        value: a.id,
                                        child: Text('${a.code} - ${a.name}'),
                                      ),
                                    )
                                    .toList(),
                                onChanged: (v) =>
                                    setState(() => _counterAccountId = v),
                              ),
                              const SizedBox(height: 10),
                              Row(
                                children: [
                                  Expanded(
                                    flex: 2,
                                    child: TextFormField(
                                      controller: _amountController,
                                      keyboardType:
                                          const TextInputType.numberWithOptions(
                                        decimal: true,
                                      ),
                                      decoration: const InputDecoration(
                                        labelText: 'المبلغ',
                                        border: OutlineInputBorder(),
                                      ),
                                      validator: (val) {
                                        final parsed =
                                            double.tryParse((val ?? '').trim());
                                        if (parsed == null || parsed <= 0) {
                                          return 'أدخل مبلغاً صحيحاً';
                                        }
                                        return null;
                                      },
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: DropdownButtonFormField<String>(
                                      value: _selectedCurrency,
                                      decoration: const InputDecoration(
                                        labelText: 'العملة',
                                        border: OutlineInputBorder(),
                                      ),
                                      items: (_currencies.isEmpty
                                              ? [
                                                  const CurrencyModel(
                                                    code: 'YER',
                                                    name: 'ريال يمني',
                                                    symbol: 'ر.ي',
                                                    exchangeRate: 1.0,
                                                    isBase: true,
                                                  ),
                                                ]
                                              : _currencies)
                                          .map(
                                            (c) => DropdownMenuItem<String>(
                                              value: c.code,
                                              child: Text(c.code),
                                            ),
                                          )
                                          .toList(),
                                      onChanged: _onCurrencyChanged,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: TextFormField(
                                      controller: _rateController,
                                      keyboardType:
                                          const TextInputType.numberWithOptions(
                                        decimal: true,
                                      ),
                                      decoration: const InputDecoration(
                                        labelText: 'سعر الصرف',
                                        border: OutlineInputBorder(),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              Row(
                                children: [
                                  Expanded(
                                    child: DropdownButtonFormField<String>(
                                      value: _paymentMethod,
                                      decoration: const InputDecoration(
                                        labelText: 'طريقة الدفع',
                                        border: OutlineInputBorder(),
                                      ),
                                      items: const [
                                        DropdownMenuItem(
                                          value: 'cash',
                                          child: Text('نقداً'),
                                        ),
                                        DropdownMenuItem(
                                          value: 'transfer',
                                          child: Text('حوالة / شبكة'),
                                        ),
                                        DropdownMenuItem(
                                          value: 'check',
                                          child: Text('شيك'),
                                        ),
                                      ],
                                      onChanged: (v) {
                                        if (v != null) {
                                          setState(() => _paymentMethod = v);
                                        }
                                      },
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: TextFormField(
                                      controller: _refController,
                                      decoration: const InputDecoration(
                                        labelText: 'رقم مرجع (اختياري)',
                                        border: OutlineInputBorder(),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              TextFormField(
                                controller: _notesController,
                                decoration: const InputDecoration(
                                  labelText: 'البيان / الملاحظات',
                                  border: OutlineInputBorder(),
                                ),
                              ),
                              const SizedBox(height: 12),
                              FilledButton.icon(
                                onPressed: _isSubmitting ? null : _submitVoucher,
                                icon: _isSubmitting
                                    ? const SizedBox(
                                        width: 18,
                                        height: 18,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: Colors.white,
                                        ),
                                      )
                                    : const Icon(Icons.check_circle_outline),
                                label: Text(
                                  _selectedType == VoucherType.receipt
                                      ? 'اعتماد سند القبض'
                                      : 'اعتماد سند الصرف',
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: Text(
                        'آخر السندات المرحّلة',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                  ),
                  Expanded(
                    child: _vouchers.isEmpty
                        ? const Center(child: Text('لا توجد سندات مسجلة بعد'))
                        : ListView.separated(
                            itemCount: _vouchers.length,
                            separatorBuilder: (_, __) =>
                                const Divider(height: 1),
                            itemBuilder: (context, index) {
                              final v = _vouchers[index];
                              final isReceipt = v.type == VoucherType.receipt;
                              return ListTile(
                                leading: Icon(
                                  isReceipt
                                      ? Icons.arrow_downward
                                      : Icons.arrow_upward,
                                  color: isReceipt ? Colors.green : Colors.red,
                                ),
                                title: Text(
                                  '${isReceipt ? "قبض" : "صرف"} • ${v.voucherNumber}',
                                ),
                                subtitle: Text(
                                  (v.notes?.isNotEmpty ?? false)
                                      ? v.notes!
                                      : v.voucherDate.substring(
                                          0,
                                          v.voucherDate.length >= 10
                                              ? 10
                                              : v.voucherDate.length,
                                        ),
                                ),
                                trailing: Text(
                                  '${v.amount.toStringAsFixed(2)} ${v.currencyCode}',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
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
