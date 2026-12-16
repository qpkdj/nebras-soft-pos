import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import '../../core/constants/app_constants.dart';
import '../../core/services/credit_and_installments_service.dart';
import '../../core/services/enterprise_features_service.dart';
import '../reports/shift_z_report_screen.dart';

class EnterpriseControlScreen extends StatefulWidget {
  const EnterpriseControlScreen({super.key});

  @override
  State<EnterpriseControlScreen> createState() =>
      _EnterpriseControlScreenState();
}

class _EnterpriseControlScreenState extends State<EnterpriseControlScreen> {
  bool _isLoading = true;
  Map<String, dynamic> _subStatus = <String, dynamic>{};
  UserRole _currentRole = UserRole.admin;

  final TextEditingController _sarRateCtrl = TextEditingController();
  final TextEditingController _usdRateCtrl = TextEditingController();
  final TextEditingController _adminPinCtrl = TextEditingController();
  final TextEditingController _cashierPinCtrl = TextEditingController();

  // حقول كشف الحساب والديون السريع
  final TextEditingController _custIdCtrl = TextEditingController(text: '1');
  final TextEditingController _custNameCtrl = TextEditingController();
  final TextEditingController _txAmountCtrl = TextEditingController();
  final TextEditingController _txNotesCtrl = TextEditingController();
  String _txType = 'invoice'; // invoice | payment
  Map<String, dynamic>? _statementResult;

  @override
  void initState() {
    super.initState();
    _loadAllData();
  }

  Future<void> _loadAllData() async {
    setState(() => _isLoading = true);
    final sub = await EnterpriseFeaturesService.getSubscriptionStatus();
    final rates = await EnterpriseFeaturesService.getExchangeRates();
    final role = await EnterpriseFeaturesService.getCurrentRole();

    if (!mounted) return;
    setState(() {
      _subStatus = sub;
      _currentRole = role;
      _sarRateCtrl.text = (rates['SAR'] ?? 140.0).toString();
      _usdRateCtrl.text = (rates['USD'] ?? 530.0).toString();
      _isLoading = false;
    });
  }

  @override
  void dispose() {
    _sarRateCtrl.dispose();
    _usdRateCtrl.dispose();
    _adminPinCtrl.dispose();
    _cashierPinCtrl.dispose();
    _custIdCtrl.dispose();
    _custNameCtrl.dispose();
    _txAmountCtrl.dispose();
    _txNotesCtrl.dispose();
    super.dispose();
  }

  void _msg(String text, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(text),
        backgroundColor: isError ? Colors.red.shade700 : Colors.green.shade700,
      ),
    );
  }

  Future<void> _saveRates() async {
    final sar = double.tryParse(_sarRateCtrl.text.trim()) ?? 140.0;
    final usd = double.tryParse(_usdRateCtrl.text.trim()) ?? 530.0;
    await EnterpriseFeaturesService.setExchangeRates(
      sarToYer: sar,
      usdToYer: usd,
    );
    _msg('تم تحديث أسعار الصرف بنجاح');
  }

  Future<void> _savePins() async {
    final adminPin = _adminPinCtrl.text.trim();
    final cashierPin = _cashierPinCtrl.text.trim();
    if (adminPin.isEmpty || cashierPin.isEmpty) {
      _msg('يرجى إدخال رمز المدير ورمز الكاشير', isError: true);
      return;
    }
    await EnterpriseFeaturesService.configurePins(
      adminPin: adminPin,
      cashierPin: cashierPin,
    );
    _msg('تم حفظ رموز الأمان والصلاحيات');
  }

  Future<void> _toggleRole() async {
    if (_currentRole == UserRole.admin) {
      await EnterpriseFeaturesService.switchRoleWithPin(UserRole.cashier, '');
      await _loadAllData();
      _msg('تم التبديل إلى وضع الكاشير (صلاحيات محدودة)');
    } else {
      final pinCtrl = TextEditingController();
      if (!mounted) return;
      showDialog(
        context: context,
        builder: (ctx) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: const Text('العودة لوضع المدير'),
            content: TextField(
              controller: pinCtrl,
              obscureText: true,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'أدخل رمز PIN للمدير (الافتراضي 1234)',
                border: OutlineInputBorder(),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('إلغاء'),
              ),
              ElevatedButton(
                onPressed: () async {
                  final ok = await EnterpriseFeaturesService.switchRoleWithPin(
                    UserRole.admin,
                    pinCtrl.text,
                  );
                  if (!ctx.mounted) return;
                  Navigator.pop(ctx);
                  if (ok) {
                    await _loadAllData();
                    _msg('تم تفعيل صلاحيات المدير الكاملة');
                  } else {
                    _msg('رمز PIN غير صحيح', isError: true);
                  }
                },
                child: const Text('تأكيد'),
              ),
            ],
          ),
        ),
      );
    }
  }

  Future<void> _recordLedgerTx() async {
    final custId = int.tryParse(_custIdCtrl.text.trim()) ?? 1;
    final custName = _custNameCtrl.text.trim();
    final amt = double.tryParse(_txAmountCtrl.text.trim()) ?? 0.0;
    if (custName.isEmpty || amt <= 0) {
      _msg('أدخل اسم العميل والمبلغ الصحيح', isError: true);
      return;
    }

    await CreditAndInstallmentsService.recordTransaction(
      customerId: custId,
      customerName: custName,
      txType: _txType,
      amount: amt,
      notes: _txNotesCtrl.text.trim(),
    );

    final st = await CreditAndInstallmentsService.getCustomerStatement(custId);
    if (!mounted) return;
    setState(() {
      _statementResult = st;
      _txAmountCtrl.clear();
      _txNotesCtrl.clear();
    });
    _msg('تم قيد الحركة في كشف حساب العميل');
  }

  Future<void> _shareWhatsAppStatement() async {
    final custId = int.tryParse(_custIdCtrl.text.trim()) ?? 1;
    final custName = _custNameCtrl.text.trim().isEmpty
        ? 'عميل رقم $custId'
        : _custNameCtrl.text.trim();
    final text = await CreditAndInstallmentsService.buildWhatsAppStatementText(
      customerId: custId,
      customerName: custName,
      storeName: 'نظام نبراس SofT POS',
    );
    await Share.share(text);
  }

  Future<void> _checkUpdates() async {
    _msg('جاري التحقق من التحديثات على GitHub...');
    final res = await EnterpriseFeaturesService.checkForAppUpdate(
      githubOwner: 'nebrassoft',
      githubRepo: 'nebras-soft-pos',
      currentVersion: '1.0.0',
    );
    if (!mounted) return;
    if (res == null) {
      _msg('تعذر الاتصال بخادم التحديثات حالياً', isError: true);
    } else if (res['hasUpdate'] == true) {
      showDialog(
        context: context,
        builder: (ctx) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: Text('تحديث جديد متوفر (${res['latestVersion']})'),
            content: Text(res['releaseNotes']?.toString() ?? ''),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('إغلاق'),
              ),
            ],
          ),
        ),
      );
    } else {
      _msg('أنت تستخدم أحدث إصدار من النظام');
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool isAdmin = _currentRole == UserRole.admin;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: const Color(0xFFF4F6FA),
        appBar: AppBar(
          title: const Text('الإدارة المتقدمة والعملات والبنوك'),
          backgroundColor: AppConstants.primaryBlue,
          foregroundColor: Colors.white,
          actions: [
            IconButton(
              tooltip: 'فحص التحديثات',
              icon: const Icon(Icons.system_update_rounded),
              onPressed: _checkUpdates,
            ),
          ],
        ),
        body: _isLoading
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  // 0. بطاقة تقرير إغلاق الوردية والبطاقات البنكية (Z-Report)
                  Card(
                    color: const Color(0xFFE8F5E9),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                      side: const BorderSide(color: Color(0xFFA5D6A7)),
                    ),
                    child: ListTile(
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 8),
                      leading: const CircleAvatar(
                        backgroundColor: Color(0xFF1B5E20),
                        foregroundColor: Colors.white,
                        child: Icon(Icons.credit_score_rounded),
                      ),
                      title: const Text(
                        'تقرير إغلاق الوردية وحركة البنوك (Z-Report)',
                        style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF1B5E20)),
                      ),
                      subtitle: const Text(
                        'تفصيل مبيعات Visa و MasterCard، الكاش الفعلي، والمحافظ الإلكترونية وجرد الدرج',
                        style: TextStyle(fontSize: 12),
                      ),
                      trailing: const Icon(Icons.arrow_forward_ios_rounded,
                          size: 16, color: Color(0xFF1B5E20)),
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const ShiftZReportScreen(),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),

                  // 1. بطاقة حالة الاشتراك والصلاحية
                  Card(
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14)),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              const Icon(Icons.verified_rounded,
                                  color: Colors.green),
                              const SizedBox(width: 8),
                              Text(
                                'حالة الترخيص: ${_subStatus['type'] ?? 'مدى الحياة'}',
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold, fontSize: 16),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'الأيام المتبقية: ${_subStatus['daysLeft'] == 9999 ? 'غير محدود' : '${_subStatus['daysLeft']} يوم'}',
                            style: const TextStyle(color: Colors.black54),
                          ),
                          const Divider(height: 24),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(
                                child: Text(
                                  'الوضع الحالي: ${isAdmin ? 'مدير النظام (كامل الصلاحيات)' : 'كاشير (مبيعات فقط)'}',
                                  style: const TextStyle(
                                      fontWeight: FontWeight.bold),
                                ),
                              ),
                              ElevatedButton.icon(
                                onPressed: _toggleRole,
                                icon: Icon(isAdmin
                                    ? Icons.lock_person_rounded
                                    : Icons.admin_panel_settings_rounded),
                                label: Text(
                                    isAdmin ? 'قفل كـ كاشير' : 'فتح كـ مدير'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),

                  // 2. بطاقة أسعار الصرف (تعدد العملات)
                  if (isAdmin)
                    Card(
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14)),
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const Text(
                              'أسعار الصرف مقابل الريال اليمني (YER)',
                              style: TextStyle(
                                  fontWeight: FontWeight.bold, fontSize: 16),
                            ),
                            const SizedBox(height: 12),
                            Row(
                              children: [
                                Expanded(
                                  child: TextField(
                                    controller: _sarRateCtrl,
                                    keyboardType: TextInputType.number,
                                    decoration: const InputDecoration(
                                      labelText: '1 ريال سعودي (SAR)',
                                      border: OutlineInputBorder(),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: TextField(
                                    controller: _usdRateCtrl,
                                    keyboardType: TextInputType.number,
                                    decoration: const InputDecoration(
                                      labelText: '1 دولار أمريكي (USD)',
                                      border: OutlineInputBorder(),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppConstants.primaryBlue,
                                foregroundColor: Colors.white,
                              ),
                              onPressed: _saveRates,
                              icon: const Icon(Icons.save_rounded),
                              label: const Text('حفظ أسعار الصرف'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  const SizedBox(height: 14),

                  // 3. بطاقة الديون والأقساط وكشف الحساب
                  Card(
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14)),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const Text(
                            'إدارة الديون والأقساط وكشف الحساب',
                            style: TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 16),
                          ),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              SizedBox(
                                width: 90,
                                child: TextField(
                                  controller: _custIdCtrl,
                                  keyboardType: TextInputType.number,
                                  decoration: const InputDecoration(
                                    labelText: 'رقم العميل',
                                    border: OutlineInputBorder(),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: TextField(
                                  controller: _custNameCtrl,
                                  decoration: const InputDecoration(
                                    labelText: 'اسم العميل',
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
                                  value: _txType,
                                  decoration: const InputDecoration(
                                    labelText: 'نوع الحركة',
                                    border: OutlineInputBorder(),
                                  ),
                                  items: const [
                                    DropdownMenuItem<String>(
                                      value: 'invoice',
                                      child: Text('فاتورة آجلة (عليه)'),
                                    ),
                                    DropdownMenuItem<String>(
                                      value: 'payment',
                                      child: Text('سند قبض / سداد (له)'),
                                    ),
                                  ],
                                  onChanged: (val) {
                                    if (val != null) {
                                      setState(() => _txType = val);
                                    }
                                  },
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: TextField(
                                  controller: _txAmountCtrl,
                                  keyboardType: TextInputType.number,
                                  decoration: const InputDecoration(
                                    labelText: 'المبلغ',
                                    border: OutlineInputBorder(),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          TextField(
                            controller: _txNotesCtrl,
                            decoration: const InputDecoration(
                              labelText: 'ملاحظات / تاريخ استحقاق القسط',
                              border: OutlineInputBorder(),
                            ),
                          ),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Expanded(
                                child: ElevatedButton.icon(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: const Color(0xFF1B5E20),
                                    foregroundColor: Colors.white,
                                  ),
                                  onPressed: _recordLedgerTx,
                                  icon: const Icon(Icons.add_card_rounded),
                                  label: const Text('تسجيل الحركة'),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: OutlinedButton.icon(
                                  onPressed: _shareWhatsAppStatement,
                                  icon: const Icon(Icons.share_rounded),
                                  label: const Text('إرسال كشف واتساب'),
                                ),
                              ),
                            ],
                          ),
                          if (_statementResult != null) ...[
                            const Divider(height: 20),
                            Text(
                              'الرصيد المتبقي على العميل: ${_statementResult!['balance']}',
                              style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  color: Colors.red,
                                  fontSize: 15),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),

                  // 4. إعداد رموز الأمان للمدير والكاشير
                  if (isAdmin)
                    Card(
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14)),
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const Text(
                              'رموز الحماية (PIN) للمدير والكاشير',
                              style: TextStyle(
                                  fontWeight: FontWeight.bold, fontSize: 16),
                            ),
                            const SizedBox(height: 12),
                            Row(
                              children: [
                                Expanded(
                                  child: TextField(
                                    controller: _adminPinCtrl,
                                    keyboardType: TextInputType.number,
                                    decoration: const InputDecoration(
                                      labelText: 'رمز PIN المدير الجديد',
                                      border: OutlineInputBorder(),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: TextField(
                                    controller: _cashierPinCtrl,
                                    keyboardType: TextInputType.number,
                                    decoration: const InputDecoration(
                                      labelText: 'رمز PIN الكاشير',
                                      border: OutlineInputBorder(),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            ElevatedButton(
                              onPressed: _savePins,
                              child: const Text('تحديث رموز الأمان'),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
      ),
    );
  }
}
