import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import '../../core/database/sector_and_activation_db.dart';
import '../../core/sync/distributor_activation_service.dart';

class CountryDialItem {
  final String flag;
  final String name;
  final String dialCode;

  const CountryDialItem({
    required this.flag,
    required this.name,
    required this.dialCode,
  });
}

const List<CountryDialItem> kArabCountries = [
  CountryDialItem(flag: '🇾🇪', name: 'اليمن', dialCode: '+967'),
  CountryDialItem(flag: '🇸🇦', name: 'السعودية', dialCode: '+966'),
  CountryDialItem(flag: '🇦🇪', name: 'الإمارات', dialCode: '+971'),
  CountryDialItem(flag: '🇴🇲', name: 'عمان', dialCode: '+968'),
  CountryDialItem(flag: '🇶🇦', name: 'قطر', dialCode: '+974'),
  CountryDialItem(flag: '🇰🇼', name: 'الكويت', dialCode: '+965'),
  CountryDialItem(flag: '🇧🇭', name: 'البحرين', dialCode: '+973'),
  CountryDialItem(flag: '🇪🇬', name: 'مصر', dialCode: '+20'),
  CountryDialItem(flag: '🇯🇴', name: 'الأردن', dialCode: '+962'),
  CountryDialItem(flag: '🇮🇶', name: 'العراق', dialCode: '+964'),
];

class UnifiedActivationScreen extends StatefulWidget {
  final VoidCallback onActivationSuccess;
  final String? initialDeepLinkAgentCode;

  const UnifiedActivationScreen({
    super.key,
    required this.onActivationSuccess,
    this.initialDeepLinkAgentCode,
  });

  @override
  State<UnifiedActivationScreen> createState() => _UnifiedActivationScreenState();
}

class _UnifiedActivationScreenState extends State<UnifiedActivationScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  final _clientFormKey = GlobalKey<FormState>();
  final _agentFormKey = GlobalKey<FormState>();

  // حقول واجهة المستخدم (العميل)
  final _clientNameCtrl = TextEditingController();
  final _clientPhoneCtrl = TextEditingController();
  final _agentCodeCtrl = TextEditingController();
  BusinessSector _selectedSector = BusinessSector.retail;
  CountryDialItem _clientCountry = kArabCountries.first;

  // حقول واجهة الوكيل (الموزع)
  final _agentNameCtrl = TextEditingController();
  final _agentPhoneCtrl = TextEditingController();
  final _agentSerialCtrl = TextEditingController();
  CountryDialItem _agentCountry = kArabCountries.first;

  bool _isLoading = false;
  String _deviceId = '...';
  String? _activatedAgentAccountNo;
  String? _activatedAgentCode;
  String? _activatedDeepLink;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    if (widget.initialDeepLinkAgentCode != null &&
        widget.initialDeepLinkAgentCode!.isNotEmpty) {
      _agentCodeCtrl.text = DistributorActivationService.extractAgentCode(
        widget.initialDeepLinkAgentCode!,
      );
    }
    _initDeviceAndSync();
  }

  Future<void> _initDeviceAndSync() async {
    final id = await SectorAndActivationDb.getDeviceHardwareId();
    if (mounted) setState(() => _deviceId = id);
    await DistributorActivationService.processPendingSyncQueue();
  }

  @override
  void dispose() {
    _tabController.dispose();
    _clientNameCtrl.dispose();
    _clientPhoneCtrl.dispose();
    _agentCodeCtrl.dispose();
    _agentNameCtrl.dispose();
    _agentPhoneCtrl.dispose();
    _agentSerialCtrl.dispose();
    super.dispose();
  }

  Future<void> _pasteFromClipboard(TextEditingController controller) async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (data?.text != null && data!.text!.trim().isNotEmpty) {
      setState(() => controller.text = data.text!.trim());
    }
  }

  Future<void> _submitClientActivation() async {
    if (!_clientFormKey.currentState!.validate()) return;
    setState(() => _isLoading = true);

    final res = await DistributorActivationService.activateClientWithDistributor(
      clientName: _clientNameCtrl.text,
      clientPhone: '${_clientCountry.dialCode}${_clientPhoneCtrl.text.trim()}',
      rawAgentCodeOrLink: _agentCodeCtrl.text,
      sector: _selectedSector,
    );

    if (!mounted) return;
    setState(() => _isLoading = false);

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(res.message),
        backgroundColor: res.success ? Colors.green.shade700 : Colors.red.shade700,
      ),
    );

    if (res.success) {
      widget.onActivationSuccess();
    }
  }

  Future<void> _submitDistributorActivation() async {
    if (!_agentFormKey.currentState!.validate()) return;
    setState(() => _isLoading = true);

    final res = await DistributorActivationService.activateDistributorOnline(
      fullName: _agentNameCtrl.text,
      countryCode: _agentCountry.dialCode,
      phoneNumber: _agentPhoneCtrl.text,
      serialCode: _agentSerialCtrl.text,
    );

    if (!mounted) return;
    setState(() {
      _isLoading = false;
      if (res.success) {
        _activatedAgentAccountNo = res.agentAccountNo;
        _activatedAgentCode = res.agentCode;
        _activatedDeepLink = res.deepLink;
      }
    });

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(res.message),
        backgroundColor: res.success ? Colors.green.shade700 : Colors.red.shade700,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: const Color(0xFFF3F6FA),
        body: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 580),
              child: Card(
                elevation: 6,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.verified_user_rounded, size: 54, color: Color(0xFF0D47A1)),
                      const SizedBox(height: 10),
                      Text(
                        'النظام المحاسبي ونقاط البيع - نبراس SofT',
                        style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                        decoration: BoxDecoration(
                          color: Colors.blue.shade50,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          'معرّف الجهاز: $_deviceId',
                          style: TextStyle(fontSize: 12, color: Colors.blue.shade900, fontFamily: 'monospace'),
                        ),
                      ),
                      const SizedBox(height: 18),
                      Container(
                        decoration: BoxDecoration(
                          color: Colors.grey.shade200,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: TabBar(
                          controller: _tabController,
                          indicator: BoxDecoration(
                            color: const Color(0xFF0D47A1),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          labelColor: Colors.white,
                          unselectedLabelColor: Colors.black87,
                          tabs: const [
                            Tab(icon: Icon(Icons.storefront), text: 'تفعيل مستخدم (عميل)'),
                            Tab(icon: Icon(Icons.badge_rounded), text: 'الوكيل / الموزع ورقم حسابه'),
                          ],
                        ),
                      ),
                      const SizedBox(height: 20),
                      SizedBox(
                        height: 540,
                        child: TabBarView(
                          controller: _tabController,
                          children: [
                            _buildClientTab(),
                            _buildDistributorTab(),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// واجهة تسجيل وتخصيص المستخدم (العميل) وربطه بالموزع
  Widget _buildClientTab() {
    return Form(
      key: _clientFormKey,
      child: ListView(
        children: [
          TextFormField(
            controller: _clientNameCtrl,
            decoration: const InputDecoration(
              labelText: 'اسم المحل / المنشأة أو العميل',
              prefixIcon: Icon(Icons.business),
              border: OutlineInputBorder(),
            ),
            validator: (v) => (v == null || v.trim().length < 3) ? 'أدخل اسم المنشأة' : null,
          ),
          const SizedBox(height: 12),
          _buildPhoneRow(
            selectedCountry: _clientCountry,
            controller: _clientPhoneCtrl,
            onCountryChanged: (c) => setState(() => _clientCountry = c),
          ),
          const SizedBox(height: 14),
          const Text(
            '1. اختر نوع النشاط لتخصيص الجداول والحقول تلقائياً:',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<BusinessSector>(
            value: _selectedSector,
            decoration: const InputDecoration(
              border: OutlineInputBorder(),
              prefixIcon: Icon(Icons.category_rounded),
            ),
            items: BusinessSector.values
                .map((s) => DropdownMenuItem(value: s, child: Text(s.arabicTitle)))
                .toList(),
            onChanged: (val) {
              if (val != null) setState(() => _selectedSector = val);
            },
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Colors.amber.shade50,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: Colors.amber.shade300),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'الحقول المخصصة التي سيتم تفعيلها في قاعدة البيانات:',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                ),
                const SizedBox(height: 4),
                ..._selectedSector.customFieldsSchema.map(
                  (f) => Text('• ${f['label']}', style: const TextStyle(fontSize: 12)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          TextFormField(
            controller: _agentCodeCtrl,
            decoration: InputDecoration(
              labelText: 'كود الموزع المشفّر أو رابط التفعيل المباشر',
              hintText: 'AGT-1001-XXXXXX أو رابط التفعيل',
              prefixIcon: const Icon(Icons.vpn_key_rounded),
              suffixIcon: IconButton(
                icon: const Icon(Icons.paste_rounded),
                tooltip: 'لصق',
                onPressed: () => _pasteFromClipboard(_agentCodeCtrl),
              ),
              border: const OutlineInputBorder(),
            ),
            validator: (v) => (v == null || v.trim().isEmpty) ? 'أدخل كود الموزع أو رابط التفعيل' : null,
          ),
          const SizedBox(height: 18),
          SizedBox(
            height: 48,
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF0D47A1),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              onPressed: _isLoading ? null : _submitClientActivation,
              icon: _isLoading
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : const Icon(Icons.cloud_done_rounded),
              label: const Text('تفعيل النظام وتخصيص النشاط الآن', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
            ),
          ),
        ],
      ),
    );
  }

  /// واجهة تسجيل وتفعيل الموزع (الوكيل) ورقم حسابه
  Widget _buildDistributorTab() {
    return Form(
      key: _agentFormKey,
      child: ListView(
        children: [
          TextFormField(
            controller: _agentNameCtrl,
            // السماح بالحروف العربية والإنجليزية والمسافات فقط ومنع الأرقام والرموز
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'[a-zA-Z\u0600-\u06FF\s]')),
            ],
            decoration: const InputDecoration(
              labelText: 'اسم الوكيل الكامل (حروف عربية أو إنجليزية فقط)',
              prefixIcon: Icon(Icons.person_pin_rounded),
              border: OutlineInputBorder(),
            ),
            validator: (v) {
              if (v == null || v.trim().length < 3) {
                return 'أدخل اسم الوكيل (3 أحرف على الأقل)';
              }
              if (!RegExp(r'^[a-zA-Z\u0600-\u06FF\s]+$').hasMatch(v.trim())) {
                return 'يُسمح بالحروف العربية والإنجليزية فقط دون أرقام';
              }
              return null;
            },
          ),
          const SizedBox(height: 12),
          _buildPhoneRow(
            selectedCountry: _agentCountry,
            controller: _agentPhoneCtrl,
            onCountryChanged: (c) => setState(() => _agentCountry = c),
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _agentSerialCtrl,
            decoration: InputDecoration(
              labelText: 'سيريال تفعيل الوكيل (المرسل من الإدارة)',
              hintText: 'NBR-AGT-XXXX-XXXX',
              prefixIcon: const Icon(Icons.qr_code_2_rounded),
              suffixIcon: IconButton(
                icon: const Icon(Icons.paste_rounded),
                tooltip: 'لصق السيريال',
                onPressed: () => _pasteFromClipboard(_agentSerialCtrl),
              ),
              border: const OutlineInputBorder(),
            ),
            validator: (v) => (v == null || v.trim().isEmpty) ? 'يرجى لصق سيريال التفعيل' : null,
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: 48,
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.teal.shade700,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              onPressed: _isLoading ? null : _submitDistributorActivation,
              icon: _isLoading
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : const Icon(Icons.verified_rounded),
              label: const Text('تفعيل حساب الوكيل أونلاين', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
            ),
          ),
          if (_activatedAgentCode != null) ...[
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.green.shade50,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.green.shade400),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'رقم حساب الوكيل: $_activatedAgentAccountNo',
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: Colors.green),
                  ),
                  const SizedBox(height: 6),
                  SelectableText('كود الموزع لعملائك: $_activatedAgentCode'),
                  const SizedBox(height: 4),
                  SelectableText(
                    'رابط التفعيل المباشر: $_activatedDeepLink',
                    style: const TextStyle(fontSize: 12, color: Colors.blue),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () {
                            Clipboard.setData(ClipboardData(text: _activatedDeepLink!));
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('تم نسخ رابط التفعيل المباشر')),
                            );
                          },
                          icon: const Icon(Icons.copy, size: 18),
                          label: const Text('نسخ الرابط'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: ElevatedButton.icon(
                          onPressed: () {
                            Share.share(
                              'تفعيل نظام نبراس SofT POS عبر الوكيل المعتمد (${_agentNameCtrl.text}):\n'
                              'كود التفعيل: $_activatedAgentCode\n'
                              'رابط التفعيل المباشر: $_activatedDeepLink',
                            );
                          },
                          icon: const Icon(Icons.share, size: 18),
                          label: const Text('مشاركة للعميل'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: TextButton(
                      onPressed: widget.onActivationSuccess,
                      child: const Text('الدخول إلى النظام الآن ←'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// خانة رقم الهاتف مع العلم ومفتاح الدولة
  Widget _buildPhoneRow({
    required CountryDialItem selectedCountry,
    required TextEditingController controller,
    required ValueChanged<CountryDialItem> onCountryChanged,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 138,
          child: DropdownButtonFormField<CountryDialItem>(
            value: selectedCountry,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'الدولة',
              border: OutlineInputBorder(),
              contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 14),
            ),
            items: kArabCountries.map((country) {
              return DropdownMenuItem(
                value: country,
                child: Directionality(
                  textDirection: TextDirection.ltr,
                  child: Text('${country.flag} ${country.dialCode}', style: const TextStyle(fontSize: 13)),
                ),
              );
            }).toList(),
            onChanged: (val) {
              if (val != null) onCountryChanged(val);
            },
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: TextFormField(
            controller: controller,
            keyboardType: TextInputType.phone,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: const InputDecoration(
              labelText: 'رقم الهاتف',
              hintText: '77XXXXXXX',
              prefixIcon: Icon(Icons.phone_android),
              border: OutlineInputBorder(),
            ),
            validator: (v) => (v == null || v.trim().length < 7) ? 'أدخل رقم هاتف صحيح' : null,
          ),
        ),
      ],
    );
  }
}
