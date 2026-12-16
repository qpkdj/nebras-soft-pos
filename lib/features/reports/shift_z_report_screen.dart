import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import '../../core/constants/app_constants.dart';
import '../../core/services/pos_pro_service.dart';

class ShiftZReportScreen extends StatefulWidget {
  const ShiftZReportScreen({super.key});

  @override
  State<ShiftZReportScreen> createState() => _ShiftZReportScreenState();
}

class _ShiftZReportScreenState extends State<ShiftZReportScreen> {
  bool _isLoading = true;
  DateTime _selectedDate = DateTime.now();
  Map<String, double> _breakdown = <String, double>{};

  final TextEditingController _openingCashCtrl =
      TextEditingController(text: '0');
  final TextEditingController _actualDrawerCashCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _loadReport();
  }

  Future<void> _loadReport() async {
    setState(() => _isLoading = true);
    final start = DateTime(
      _selectedDate.year,
      _selectedDate.month,
      _selectedDate.day,
      0,
      0,
      0,
    ).toIso8601String();
    final end = DateTime(
      _selectedDate.year,
      _selectedDate.month,
      _selectedDate.day,
      23,
      59,
      59,
    ).toIso8601String();

    final data = await PosProService.getShiftFinancialBreakdown(start, end);
    if (!mounted) return;
    setState(() {
      _breakdown = data;
      _isLoading = false;
    });
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2024),
      lastDate: DateTime(2030),
    );
    if (picked != null && mounted) {
      setState(() => _selectedDate = picked);
      await _loadReport();
    }
  }

  Future<void> _shareZReport() async {
    final dateStr =
        '${_selectedDate.year}-${_selectedDate.month.toString().padLeft(2, '0')}-${_selectedDate.day.toString().padLeft(2, '0')}';
    final cash = _breakdown['cash'] ?? 0.0;
    final visa = _breakdown['visa'] ?? 0.0;
    final master = _breakdown['mastercard'] ?? 0.0;
    final otherBank = _breakdown['other_bank'] ?? 0.0;
    final wallet = _breakdown['wallet'] ?? 0.0;
    final credit = _breakdown['credit'] ?? 0.0;
    final fees = _breakdown['bank_fees'] ?? 0.0;
    final grandTotal = cash + visa + master + otherBank + wallet + credit;

    final buffer = StringBuffer();
    buffer.writeln('*تقرير إغلاق الوردية (Z-Report)*');
    buffer.writeln('نظام نبراس SofT POS');
    buffer.writeln('التاريخ: $dateStr');
    buffer.writeln('---------------------------');
    buffer.writeln('💵 المبيعات النقدية (الكاش): ${cash.toStringAsFixed(2)}');
    buffer.writeln('💳 بطاقات Visa: ${visa.toStringAsFixed(2)}');
    buffer.writeln('💳 بطاقات MasterCard: ${master.toStringAsFixed(2)}');
    if (otherBank > 0) {
      buffer.writeln('💳 بطاقات بنكية أخرى: ${otherBank.toStringAsFixed(2)}');
    }
    buffer.writeln('📱 المحافظ الإلكترونية: ${wallet.toStringAsFixed(2)}');
    buffer.writeln('📝 المبيعات الآجلة: ${credit.toStringAsFixed(2)}');
    buffer.writeln('---------------------------');
    buffer.writeln('🏦 إجمالي عمولات البنك: ${fees.toStringAsFixed(2)}');
    buffer.writeln('*💰 الإجمالي الكلي للمبيعات: ${grandTotal.toStringAsFixed(2)}*');

    await Share.share(buffer.toString());
  }

  @override
  void dispose() {
    _openingCashCtrl.dispose();
    _actualDrawerCashCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final double cashSales = _breakdown['cash'] ?? 0.0;
    final double visaSales = _breakdown['visa'] ?? 0.0;
    final double masterSales = _breakdown['mastercard'] ?? 0.0;
    final double otherBankSales = _breakdown['other_bank'] ?? 0.0;
    final double walletSales = _breakdown['wallet'] ?? 0.0;
    final double creditSales = _breakdown['credit'] ?? 0.0;
    final double bankFees = _breakdown['bank_fees'] ?? 0.0;

    final double openingCash =
        double.tryParse(_openingCashCtrl.text.trim()) ?? 0.0;
    final double expectedDrawerCash = openingCash + cashSales;
    final double? actualCash =
        double.tryParse(_actualDrawerCashCtrl.text.trim());
    final double variance =
        actualCash != null ? (actualCash - expectedDrawerCash) : 0.0;

    final dateLabel =
        '${_selectedDate.year}-${_selectedDate.month.toString().padLeft(2, '0')}-${_selectedDate.day.toString().padLeft(2, '0')}';

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: const Color(0xFFF4F6FA),
        appBar: AppBar(
          title: const Text('إغلاق الوردية والتقارير البنكية'),
          backgroundColor: AppConstants.primaryBlue,
          foregroundColor: Colors.white,
          actions: [
            IconButton(
              tooltip: 'اختيار التاريخ',
              icon: const Icon(Icons.calendar_month_rounded),
              onPressed: _pickDate,
            ),
            IconButton(
              tooltip: 'مشاركة التقرير',
              icon: const Icon(Icons.share_rounded),
              onPressed: _shareZReport,
            ),
          ],
        ),
        body: _isLoading
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  // شريط التاريخ
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 12),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.blueGrey.shade100),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'تقرير حركة اليوم: $dateLabel',
                          style: const TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 15),
                        ),
                        TextButton.icon(
                          onPressed: _pickDate,
                          icon: const Icon(Icons.edit_calendar_rounded),
                          label: const Text('تغيير التاريخ'),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),

                  // تفصيل وسائل الدفع
                  _summaryCard(
                    title: 'المبيعات النقدية (درج الكاشير)',
                    amount: cashSales,
                    icon: Icons.payments_rounded,
                    color: const Color(0xFF1B5E20),
                  ),
                  _summaryCard(
                    title: 'مدفوعات بطاقة Visa',
                    amount: visaSales,
                    icon: Icons.credit_card_rounded,
                    color: const Color(0xFF0D47A1),
                  ),
                  _summaryCard(
                    title: 'مدفوعات بطاقة MasterCard',
                    amount: masterSales,
                    icon: Icons.credit_score_rounded,
                    color: const Color(0xFFE65100),
                  ),
                  if (otherBankSales > 0)
                    _summaryCard(
                      title: 'بطاقات بنكية أخرى / مدى',
                      amount: otherBankSales,
                      icon: Icons.account_balance_rounded,
                      color: Colors.indigo,
                    ),
                  _summaryCard(
                    title: 'المحافظ الإلكترونية (جوالي / ون كاش / كريمي)',
                    amount: walletSales,
                    icon: Icons.account_balance_wallet_rounded,
                    color: Colors.teal.shade800,
                  ),
                  _summaryCard(
                    title: 'المبيعات الآجلة (ذمم العملاء)',
                    amount: creditSales,
                    icon: Icons.receipt_long_rounded,
                    color: Colors.brown.shade700,
                  ),
                  const SizedBox(height: 10),

                  // حاسبة مطابقة درج الكاشير
                  Card(
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14)),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const Text(
                            'مطابقة وجرد درج الكاشير (Z-Report)',
                            style: TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 16),
                          ),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: _openingCashCtrl,
                                  keyboardType: TextInputType.number,
                                  onChanged: (_) => setState(() {}),
                                  decoration: const InputDecoration(
                                    labelText: 'الرصيد الافتتاحي بالدرج',
                                    border: OutlineInputBorder(),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: TextField(
                                  controller: _actualDrawerCashCtrl,
                                  keyboardType: TextInputType.number,
                                  onChanged: (_) => setState(() {}),
                                  decoration: const InputDecoration(
                                    labelText: 'الجرد الفعلي للكاش الآن',
                                    border: OutlineInputBorder(),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const Divider(height: 24),
                          Text(
                            'النقد المفترض وجوده في الدرج: ${expectedDrawerCash.toStringAsFixed(2)}',
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                          if (actualCash != null) ...[
                            const SizedBox(height: 6),
                            Text(
                              variance == 0
                                  ? '✅ الصندوق مطابق تماماً (لا يوجد عجز أو زيادة)'
                                  : (variance > 0
                                      ? '⚠️ زيادة في الصندوق بمقدار: +${variance.toStringAsFixed(2)}'
                                      : '❌ عجز في الصندوق بمقدار: ${variance.toStringAsFixed(2)}'),
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                color: variance == 0
                                    ? Colors.green.shade700
                                    : (variance > 0
                                        ? Colors.orange.shade800
                                        : Colors.red.shade700),
                              ),
                            ),
                          ],
                          if (bankFees > 0) ...[
                            const SizedBox(height: 8),
                            Text(
                              'إجمالي عمولات الشبكة البنكية المستقطعة: ${bankFees.toStringAsFixed(2)}',
                              style: const TextStyle(
                                  color: Colors.black54, fontSize: 13),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  Widget _summaryCard({
    required String title,
    required double amount,
    required IconData icon,
    required Color color,
  }) {
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: color.withValues(alpha: 0.12),
          foregroundColor: color,
          child: Icon(icon),
        ),
        title: Text(title,
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
        trailing: Text(
          amount.toStringAsFixed(2),
          style: TextStyle(
              fontWeight: FontWeight.bold, fontSize: 16, color: color),
        ),
      ),
    );
  }
}
