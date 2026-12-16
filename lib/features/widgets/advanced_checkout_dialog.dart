import 'package:flutter/material.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/services/enterprise_features_service.dart';
import '../../../core/services/pos_pro_service.dart';

class AdvancedCheckoutDialog extends StatefulWidget {
  final double totalAmountYer;
  final String customerName;

  const AdvancedCheckoutDialog({
    super.key,
    required this.totalAmountYer,
    this.customerName = 'عميل نقدي',
  });

  @override
  State<AdvancedCheckoutDialog> createState() => _AdvancedCheckoutDialogState();
}

class _AdvancedCheckoutDialogState extends State<AdvancedCheckoutDialog> {
  String _selectedMethod = 'cash'; // cash, bankCard, wallet, credit, split
  String _selectedCurrency = 'YER'; // YER, SAR, USD
  Map<String, double> _rates = <String, double>{'YER': 1.0, 'SAR': 140.0, 'USD': 530.0};

  // بيانات البطاقة البنكية (Visa / MasterCard)
  String _cardBrand = 'Visa';
  final TextEditingController _lastFourCtrl = TextEditingController();
  final TextEditingController _authCodeCtrl = TextEditingController();
  final TextEditingController _bankNameCtrl = TextEditingController(text: 'الحساب البنكي الرئيسي');
  final TextEditingController _bankFeeCtrl = TextEditingController(text: '0');

  // بيانات الدفع النقدي والمختلط
  final TextEditingController _cashPaidCtrl = TextEditingController();
  final TextEditingController _cardPaidCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _loadRates();
    _cashPaidCtrl.text = widget.totalAmountYer.toStringAsFixed(2);
  }

  Future<void> _loadRates() async {
    final r = await EnterpriseFeaturesService.getExchangeRates();
    if (!mounted) return;
    setState(() {
      _rates = r;
      _recalculateDefaultAmounts();
    });
  }

  double get _convertedTotal {
    final rate = _rates[_selectedCurrency] ?? 1.0;
    if (rate <= 0) return widget.totalAmountYer;
    return double.parse((widget.totalAmountYer / rate).toStringAsFixed(2));
  }

  void _recalculateDefaultAmounts() {
    final tot = _convertedTotal;
    if (_selectedMethod == 'cash') {
      _cashPaidCtrl.text = tot.toStringAsFixed(2);
      _cardPaidCtrl.text = '0';
    } else if (_selectedMethod == 'bankCard') {
      _cashPaidCtrl.text = '0';
      _cardPaidCtrl.text = tot.toStringAsFixed(2);
    } else if (_selectedMethod == 'split') {
      final half = (tot / 2);
      _cashPaidCtrl.text = half.toStringAsFixed(2);
      _cardPaidCtrl.text = (tot - half).toStringAsFixed(2);
    }
  }

  @override
  void dispose() {
    _lastFourCtrl.dispose();
    _authCodeCtrl.dispose();
    _bankNameCtrl.dispose();
    _bankFeeCtrl.dispose();
    _cashPaidCtrl.dispose();
    _cardPaidCtrl.dispose();
    super.dispose();
  }

  void _confirmPayment() {
    final tot = _convertedTotal;
    final rate = _rates[_selectedCurrency] ?? 1.0;
    final List> payments = >[];

    if (_selectedMethod == 'cash') {
      payments.add(<String, dynamic>{
        'method': 'cash',
        'amount': tot,
        'currency': _selectedCurrency,
        'exchange_rate': rate,
      });
    } else if (_selectedMethod == 'bankCard') {
      payments.add(<String, dynamic>{
        'method': 'bankCard',
        'amount': tot,
        'currency': _selectedCurrency,
        'exchange_rate': rate,
        'card_brand': _cardBrand,
        'card_last_four': _lastFourCtrl.text.trim(),
        'card_auth_code': _authCodeCtrl.text.trim(),
        'bank_name': _bankNameCtrl.text.trim(),
        'bank_fee_percent': double.tryParse(_bankFeeCtrl.text.trim()) ?? 0.0,
      });
    } else if (_selectedMethod == 'wallet') {
      payments.add(<String, dynamic>{
        'method': 'wallet',
        'amount': tot,
        'currency': _selectedCurrency,
        'exchange_rate': rate,
      });
    } else if (_selectedMethod == 'credit') {
      payments.add(<String, dynamic>{
        'method': 'credit',
        'amount': tot,
        'currency': _selectedCurrency,
        'exchange_rate': rate,
      });
    } else if (_selectedMethod == 'split') {
      final cashPart = double.tryParse(_cashPaidCtrl.text.trim()) ?? 0.0;
      final cardPart = double.tryParse(_cardPaidCtrl.text.trim()) ?? 0.0;
      if ((cashPart + cardPart) < (tot - 0.5)) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('مجموع المبلغ النقدي والبطاقة أقل من إجمالي الفاتورة!'),
            backgroundColor: Colors.red,
          ),
        );
        return;
      }
      if (cashPart > 0) {
        payments.add(<String, dynamic>{
          'method': 'cash',
          'amount': cashPart,
          'currency': _selectedCurrency,
          'exchange_rate': rate,
        });
      }
      if (cardPart > 0) {
        payments.add(<String, dynamic>{
          'method': 'bankCard',
          'amount': cardPart,
          'currency': _selectedCurrency,
          'exchange_rate': rate,
          'card_brand': _cardBrand,
          'card_last_four': _lastFourCtrl.text.trim(),
          'card_auth_code': _authCodeCtrl.text.trim(),
          'bank_name': _bankNameCtrl.text.trim(),
          'bank_fee_percent': double.tryParse(_bankFeeCtrl.text.trim()) ?? 0.0,
        });
      }
    }

    Navigator.pop(context, <String, dynamic>{
      'method': _selectedMethod,
      'currency': _selectedCurrency,
      'total_converted': tot,
      'payments': payments,
      'card_summary': (_selectedMethod == 'bankCard' || _selectedMethod == 'split')
          ? '$_cardBrand ${_lastFourCtrl.text.isNotEmpty ? "(****${_lastFourCtrl.text})" : ""}'
          : '',
    });
  }

  @override
  Widget build(BuildContext context) {
    final bool showCardFields =
        _selectedMethod == 'bankCard' || _selectedMethod == 'split';
    final double cashInput = double.tryParse(_cashPaidCtrl.text.trim()) ?? 0.0;
    final double changeDue =
        _selectedMethod == 'cash' ? (cashInput - _convertedTotal) : 0.0;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text('إتمام الدفع والتحصيل',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
            DropdownButton<String>(
              value: _selectedCurrency,
              underline: const SizedBox(),
              items: const [
                DropdownMenuItem<String>(value: 'YER', child: Text('ريال يمني (YER)')),
                DropdownMenuItem<String>(value: 'SAR', child: Text('ريال سعودي (SAR)')),
                DropdownMenuItem<String>(value: 'USD', child: Text('دولار (USD)')),
              ],
              onChanged: (val) {
                if (val != null) {
                  setState(() {
                    _selectedCurrency = val;
                    _recalculateDefaultAmounts();
                  });
                }
              },
            ),
          ],
        ),
        content: SizedBox(
          width: 460,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // شريط المبلغ الإجمالي
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0D47A1),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    children: [
                      const Text('المطلوب سداده',
                          style: TextStyle(color: Colors.white70, fontSize: 13)),
                      const SizedBox(height: 4),
                      Text(
                        '$_convertedTotal $_selectedCurrency',
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 26,
                            fontWeight: FontWeight.bold),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),

                // اختيار وسيلة الدفع
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _methodChip('cash', 'نقداً (كاش)', Icons.payments_rounded),
                    _methodChip('bankCard', 'بطاقة بنكية (Visa/Master)',
                        Icons.credit_card_rounded),
                    _methodChip('wallet', 'محفظة إلكترونية',
                        Icons.account_balance_wallet_rounded),
                    _methodChip('split', 'دفع مختلط (كاش + بطاقة)',
                        Icons.call_split_rounded),
                    _methodChip('credit', 'آجل (على الحساب)',
                        Icons.receipt_long_rounded),
                  ],
                ),
                const SizedBox(height: 14),

                // حقول الدفع النقدي
                if (_selectedMethod == 'cash' || _selectedMethod == 'split') ...[
                  TextField(
                    controller: _cashPaidCtrl,
                    keyboardType: TextInputType.number,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      labelText: _selectedMethod == 'split'
                          ? 'المبلغ المدفوع نقداً'
                          : 'المبلغ المستلم من العميل',
                      border: const OutlineInputBorder(),
                      prefixIcon: const Icon(Icons.money_rounded),
                    ),
                  ),
                  if (_selectedMethod == 'cash' && changeDue > 0)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        'المتبقي للعميل (الباقي): ${changeDue.toStringAsFixed(2)} $_selectedCurrency',
                        style: const TextStyle(
                            color: Colors.green, fontWeight: FontWeight.bold),
                      ),
                    ),
                  const SizedBox(height: 12),
                ],

                // حقول البطاقة البنكية (Visa / MasterCard)
                if (showCardFields) ...[
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.blueGrey.shade50,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.blueGrey.shade200),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Text(
                          'تفاصيل البطاقة البنكية (POS Terminal)',
                          style: TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 14),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: DropdownButtonFormField<String>(
                                value: _cardBrand,
                                decoration: const InputDecoration(
                                  labelText: 'نوع البطاقة',
                                  border: OutlineInputBorder(),
                                  filled: true,
                                  fillColor: Colors.white,
                                ),
                                items: const [
                                  DropdownMenuItem<String>(
                                      value: 'Visa', child: Text('💳 Visa (فيزا)')),
                                  DropdownMenuItem<String>(
                                      value: 'MasterCard',
                                      child: Text('💳 MasterCard (ماستر كارد)')),
                                  DropdownMenuItem<String>(
                                      value: 'Mada / Local',
                                      child: Text('💳 بطاقة محلية / مدى')),
                                ],
                                onChanged: (v) {
                                  if (v != null) setState(() => _cardBrand = v);
                                },
                              ),
                            ),
                            const SizedBox(width: 10),
                            SizedBox(
                              width: 130,
                              child: TextField(
                                controller: _lastFourCtrl,
                                maxLength: 4,
                                keyboardType: TextInputType.number,
                                decoration: const InputDecoration(
                                  labelText: 'آخر 4 أرقام',
                                  counterText: '',
                                  border: OutlineInputBorder(),
                                  filled: true,
                                  fillColor: Colors.white,
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (_selectedMethod == 'split') ...[
                          const SizedBox(height: 10),
                          TextField(
                            controller: _cardPaidCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'المبلغ المسحوب من البطاقة',
                              border: OutlineInputBorder(),
                              filled: true,
                              fillColor: Colors.white,
                            ),
                          ),
                        ],
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _authCodeCtrl,
                                decoration: const InputDecoration(
                                  labelText: 'رقم المرجع / التفويض (Auth)',
                                  border: OutlineInputBorder(),
                                  filled: true,
                                  fillColor: Colors.white,
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            SizedBox(
                              width: 110,
                              child: TextField(
                                controller: _bankFeeCtrl,
                                keyboardType: TextInputType.number,
                                decoration: const InputDecoration(
                                  labelText: 'عمولة البنك %',
                                  border: OutlineInputBorder(),
                                  filled: true,
                                  fillColor: Colors.white,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          controller: _bankNameCtrl,
                          decoration: const InputDecoration(
                            labelText: 'البنك المستقبل (الكريمي، التضامن، الدولي...)',
                            border: OutlineInputBorder(),
                            filled: true,
                            fillColor: Colors.white,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('إلغاء'),
          ),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF1B5E20),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            ),
            onPressed: _confirmPayment,
            icon: const Icon(Icons.check_circle_rounded),
            label: const Text('اعتماد الفاتورة والطباعة',
                style: TextStyle(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  Widget _methodChip(String code, String label, IconData icon) {
    final selected = _selectedMethod == code;
    return ChoiceChip(
      selected: selected,
      selectedColor: AppConstants.primaryBlue,
      labelStyle: TextStyle(
        color: selected ? Colors.white : Colors.black87,
        fontWeight: FontWeight.bold,
        fontSize: 12,
      ),
      avatar: Icon(icon, size: 16, color: selected ? Colors.white : Colors.black54),
      label: Text(label),
      onSelected: (_) {
        setState(() {
          _selectedMethod = code;
          _recalculateDefaultAmounts();
        });
      },
    );
  }
}
