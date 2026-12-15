import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/database/sector_and_activation_db.dart';
import '../../core/sync/distributor_activation_service.dart';

class UnifiedActivationScreen extends StatefulWidget {
  final String? initialDeepLinkAgentCode;
  final VoidCallback onActivationSuccess;

  const UnifiedActivationScreen({
    super.key,
    this.initialDeepLinkAgentCode,
    required this.onActivationSuccess,
  });

  @override
  State<UnifiedActivationScreen> createState() =>
      _UnifiedActivationScreenState();
}

class _UnifiedActivationScreenState extends State<UnifiedActivationScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;

  // متحكمات تبويب العميل (المستخدم)
  final _clientFormKey = GlobalKey<FormState>();
  final TextEditingController _clientNameCtrl = TextEditingController();
  final TextEditingController _clientPhoneCtrl = TextEditingController();
  final TextEditingController _agentCodeCtrl = TextEditingController();
  BusinessSector _selectedSector = BusinessSector.retail;

  // متحكمات تبويب الوكيل (الموزع)
  final _distFormKey = GlobalKey<FormState>();
  final TextEditingController _distNameCtrl = TextEditingController();
  final TextEditingController _distPhoneCtrl = TextEditingController();
  final TextEditingController _serialCtrl = TextEditingController();
  String _selectedCountryCode = '+967';

  String _deviceHwid = 'جاري القراءة...';
  bool _isSubmitting = false;

  // نتيجة تفعيل الوكيل لعرض كوده ورابطه المباشر فور التفعيل
  ActivationResult? _distributorSuccessResult;

  static const List> _countryCodes = [
    {'code': '+967', 'name': 'اليمن (+967)'},
    {'code': '+966', 'name': 'السعودية (+966)'},
    {'code': '+971', 'name': 'الإمارات (+971)'},
    {'code': '+968', 'name': 'عُمان (+968)'},
    {'code': '+965', 'name': 'الكويت (+965)'},
    {'code': '+974', 'name': 'قطر (+974)'},
    {'code': '+973', 'name': 'البحرين (+973)'},
    {'code': '+20', 'name': 'مصر (+20)'},
    {'code': '+962', 'name': 'الأردن (+962)'},
    {'code': '+964', 'name': 'العراق (+964)'},
    {'code': '+249', 'name': 'السودان (+249)'},
    {'code': '+963', 'name': 'سوريا (+963)'},
    {'code': '+961', 'name': 'لبنان (+961)'},
    {'code': '+218', 'name': 'ليبيا (+218)'},
    {'code': '+213', 'name': 'الجزائر (+213)'},
    {'code': '+212', 'name': 'المغرب (+212)'},
    {'code': '+216', 'name': 'تونس (+216)'},
  ];

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _loadHardwareId();

    if (widget.initialDeepLinkAgentCode != null &&
        widget.initialDeepLinkAgentCode!.isNotEmpty) {
      _agentCodeCtrl.text = DistributorActivationService.extractAgentCode(
        widget.initialDeepLinkAgentCode!,
      );
    }
  }

  @override
  void didUpdateWidget(covariant UnifiedActivationScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialDeepLinkAgentCode != null &&
        widget.initialDeepLinkAgentCode != oldWidget.initialDeepLinkAgentCode) {
      _agentCodeCtrl.text = DistributorActivationService.extractAgentCode(
        widget.initialDeepLinkAgentCode!,
      );
      _tabController.animateTo(0);
    }
  }

  @override
  void dispose() {
    _tabController.dispose();
    _clientNameCtrl.dispose();
    _clientPhoneCtrl.dispose();
    _agentCodeCtrl.dispose();
    _distNameCtrl.dispose();
    _distPhoneCtrl.dispose();
    _serialCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadHardwareId() async {
    final hwid = await SectorAndActivationDb.getDeviceHardwareId();
    if (mounted) {
      setState(() => _deviceHwid = hwid);
    }
  }

  Future<void> _pasteAgentCodeFromClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final raw = data?.text?.trim() ?? '';
    if (raw.isNotEmpty) {
      setState(() {
        _agentCodeCtrl.text =
            DistributorActivationService.extractAgentCode(raw);
      });
    }
  }

  Future<void> _submitClientActivation() async {
    if (!_clientFormKey.currentState!.validate()) return;
    if (_isSubmitting) return;

    setState(() => _isSubmitting = true);
    try {
      final result =
          await DistributorActivationService.activateClientWithDistributor(
        clientName: _clientNameCtrl.text.trim(),
        clientPhone: _clientPhoneCtrl.text.trim(),
        rawAgentCodeOrLink: _agentCodeCtrl.text.trim(),
        sector: _selectedSector,
      );

      if (!mounted) return;

      if (result.success) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(result.message),
            backgroundColor: result.queuedOffline
                ? Colors.orange.shade800
                : Colors.green.shade700,
            duration: const Duration(seconds: 4),
          ),
        );
        widget.onActivationSuccess();
      } else {
        _showErrorDialog(result.message);
      }
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  Future<void> _submitDistributorActivation() async {
    if (!_distFormKey.currentState!.validate()) return;
    if (_isSubmitting) return;

    setState(() => _isSubmitting = true);
    try {
      final result =
          await DistributorActivationService.activateDistributorOnline(
        fullName: _distNameCtrl.text.trim(),
        countryCode: _selectedCountryCode,
        phoneNumber: _distPhoneCtrl.text.trim(),
        serialCode: _serialCtrl.text.trim(),
      );

      if (!mounted) return;

      if (result.success) {
        setState(() {
          _distributorSuccessResult = result;
        });
      } else {
        _showErrorDialog(result.message);
      }
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  void _showErrorDialog(String message) {
    showDialog<void>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Row(
            children: [
              Icon(Icons.error_outline_rounded, color: Colors.red, size: 26),
              SizedBox(width: 8),
              Text('تعذر إتمام التفعيل'),
            ],
          ),
          content: Text(message),
          actions: [
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('حسناً'),
            ),
          ],
        ),
      ),
    );
  }

  String _buildShareableAgentInvite(ActivationResult res) {
    final code = res.agentCode ?? '';
    final link = res.deepLink ?? DistributorActivationService.buildDeepLink(code);
    return '''
نظام *نبراس SofT POS* المحاسبي ونقاط البيع
━━━━━━━━━━━━━━━━━━
👤 الوكيل المعتمد: ${_distNameCtrl.text.trim()}
🆔 رقم حساب الوكيل: ${res.agentAccountNo ?? ''}
🔑 كود التفعيل الخاص بك: $code
🔗 رابط التفعيل المباشر:
$link
━━━━━━━━━━━━━━━━━━
افتح التطبيق واختر نشاطك التجاري ثم الصق الكود أو اضغط على الرابط للتفعيل الفوري.
''';
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: const Color(0xFFF3F6FA),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Column(
                children: [
                  _buildHeaderBanner(),
                  Container(
                    margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: Colors.grey.shade300),
                    ),
                    child: TabBar(
                      controller: _tabController,
                      indicatorSize: TabBarIndicatorSize.tab,
                      indicator: BoxDecoration(
                        color: const Color(0xFF0D47A1),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      labelColor: Colors.white,
                      unselectedLabelColor: Colors.black87,
                      labelStyle: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                      ),
                      tabs: const [
                        Tab(
                          icon: Icon(Icons.storefront_rounded, size: 20),
                          text: 'تفعيل عميل / منشأة',
                        ),
                        Tab(
                          icon: Icon(Icons.badge_rounded, size: 20),
                          text: 'الوكيل / الموزع ورقم حسابه',
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: TabBarView(
                      controller: _tabController,
                      children: [
                        _buildClientTab(),
                        _buildDistributorTab(),
                      ],
                    ),
                  ),
                  _buildHardwareIdFooter(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeaderBanner() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xFF0D47A1), Color(0xFF1565C0)],
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
        ),
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(24)),
      ),
      child: const Column(
        children: [
          Icon(Icons.verified_user_rounded, color: Colors.amberAccent, size: 42),
          SizedBox(height: 8),
          Text(
            'بوابة التفعيل والترخيص - نبراس SofT POS',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Colors.white,
              fontSize: 18,
              fontWeight: FontWeight.bold,
            ),
          ),
          SizedBox(height: 4),
          Text(
            'اختر وضع التفعيل المناسب وتخصيص النظام حسب نشاطك التجاري',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.white70, fontSize: 12),
          ),
        ],
      ),
    );
  }

  /// التبويب الأول: تفعيل نسخة العميل وتخصيص النشاط التجاري
  Widget _buildClientTab() {
    final schemaPreview = _selectedSector.customFieldsSchema
        .map((f) => f['label']!.split('(').first.trim())
        .join(' • ');

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Card(
        elevation: 1,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Form(
            key: _clientFormKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'بيانات المنشأة وتخصيص القطاع',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF0D47A1),
                  ),
                ),
                const SizedBox(height: 14),
                TextFormField(
                  controller: _clientNameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'اسم المحل / الصيدلية / الشركة *',
                    prefixIcon: Icon(Icons.business_rounded),
                    border: OutlineInputBorder(),
                  ),
                  validator: (v) => (v == null || v.trim().isEmpty)
                      ? 'يرجى إدخال اسم المنشأة أو العميل'
                      : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _clientPhoneCtrl,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                    labelText: 'رقم هاتف العميل *',
                    prefixIcon: Icon(Icons.phone_android_rounded),
                    border: OutlineInputBorder(),
                  ),
                  validator: (v) => (v == null || v.trim().length < 6)
                      ? 'يرجى إدخال رقم هاتف صحيح'
                      : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _agentCodeCtrl,
                  decoration: InputDecoration(
                    labelText: 'كود الموزع (الوكيل) أو رابط التفعيل المباشر *',
                    hintText: 'مثال: AGT-1001-XXXX أو nebrassoft://...',
                    prefixIcon: const Icon(Icons.vpn_key_rounded),
                    suffixIcon: IconButton(
                      icon: const Icon(Icons.content_paste_rounded),
                      tooltip: 'لصق من الحافظة',
                      onPressed: _pasteAgentCodeFromClipboard,
                    ),
                    border: const OutlineInputBorder(),
                  ),
                  validator: (v) => (v == null || v.trim().isEmpty)
                      ? 'يرجى إدخال كود الموزع أو لصق رابط التفعيل'
                      : null,
                ),
                const SizedBox(height: 16),
                const Text(
                  'اختر نوع النشاط التجاري لتخصيص الجداول والحقول:',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                ),
                const SizedBox(height: 8),
                ...BusinessSector.values.map((sector) {
                  final selected = sector == _selectedSector;
                  return Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    decoration: BoxDecoration(
                      color: selected
                          ? Colors.blue.shade50
                          : Colors.grey.shade50,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: selected
                            ? const Color(0xFF0D47A1)
                            : Colors.grey.shade300,
                        width: selected ? 1.6 : 1,
                      ),
                    ),
                    child: RadioListTile<BusinessSector>(
                      value: sector,
                      groupValue: _selectedSector,
                      activeColor: const Color(0xFF0D47A1),
                      dense: true,
                      title: Text(
                        sector.arabicTitle,
                        style: TextStyle(
                          fontWeight:
                              selected ? FontWeight.bold : FontWeight.w500,
                          fontSize: 14,
                        ),
                      ),
                      secondary: Icon(
                        _sectorIcon(sector),
                        color: selected
                            ? const Color(0xFF0D47A1)
                            : Colors.blueGrey,
                      ),
                      onChanged: (val) {
                        if (val != null) setState(() => _selectedSector = val);
                      },
                    ),
                  );
                }),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.teal.shade50,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: Colors.teal.shade200),
                  ),
                  child: Text(
                    'الحقول التي ستُفعّل تلقائياً: $schemaPreview',
                    style: TextStyle(
                      fontSize: 12,
                      color: Colors.teal.shade900,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                SizedBox(
                  height: 50,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF0D47A1),
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed: _isSubmitting ? null : _submitClientActivation,
                    icon: _isSubmitting
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.check_circle_outline_rounded),
                    label: Text(
                      _isSubmitting
                          ? 'جاري التحقق وتخصيص النظام...'
                          : 'تفعيل النظام وتخصيص النشاط',
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// التبويب الثاني: تسجيل وتفعيل حساب الوكيل / الموزع
  Widget _buildDistributorTab() {
    if (_distributorSuccessResult != null &&
        _distributorSuccessResult!.success) {
      return _buildDistributorSuccessCard(_distributorSuccessResult!);
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Card(
        elevation: 1,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Form(
            key: _distFormKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'تسجيل وتفعيل حساب وكيل / موزع معتمد',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF0D47A1),
                  ),
                ),
                const SizedBox(height: 6),
                const Text(
                  'يتطلب تفعيل حساب الوكيل اتصالاً بالإنترنت للربط مع السحابة واستخراج كود الموزع ورابط التفعيل المباشر.',
                  style: TextStyle(fontSize: 12, color: Colors.black54),
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _distNameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'الاسم الكامل للوكيل / الموزع *',
                    prefixIcon: Icon(Icons.person_rounded),
                    border: OutlineInputBorder(),
                  ),
                  validator: (v) => (v == null || v.trim().isEmpty)
                      ? 'يرجى إدخال اسم الوكيل الكامل'
                      : null,
                ),
                const SizedBox(height: 12),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 145,
                      child: DropdownButtonFormField<String>(
                        value: _selectedCountryCode,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'الدولة',
                          border: OutlineInputBorder(),
                        ),
                        items: _countryCodes.map((c) {
                          return DropdownMenuItem<String>(
                            value: c['code'],
                            child: Text(
                              c['name']!,
                              style: const TextStyle(fontSize: 12),
                              overflow: TextOverflow.ellipsis,
                            ),
                          );
                        }).toList(),
                        onChanged: (val) {
                          if (val != null) {
                            setState(() => _selectedCountryCode = val);
                          }
                        },
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextFormField(
                        controller: _distPhoneCtrl,
                        keyboardType: TextInputType.phone,
                        decoration: const InputDecoration(
                          labelText: 'رقم هاتف الوكيل *',
                          prefixIcon: Icon(Icons.phone_rounded),
                          border: OutlineInputBorder(),
                        ),
                        validator: (v) => (v == null || v.trim().length < 6)
                            ? 'أدخل رقم هاتف صحيح'
                            : null,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _serialCtrl,
                  textCapitalization: TextCapitalization.characters,
                  decoration: const InputDecoration(
                    labelText: 'سيريال تفعيل الوكيل (Agent Serial) *',
                    hintText: 'NBR-AGT-XXXX-XXXX',
                    prefixIcon: Icon(Icons.key_rounded),
                    border: OutlineInputBorder(),
                  ),
                  validator: (v) => (v == null || v.trim().isEmpty)
                      ? 'يرجى إدخال سيريال الوكيل الممنوح من الإدارة'
                      : null,
                ),
                const SizedBox(height: 20),
                SizedBox(
                  height: 50,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.teal.shade700,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed:
                        _isSubmitting ? null : _submitDistributorActivation,
                    icon: _isSubmitting
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.cloud_done_rounded),
                    label: Text(
                      _isSubmitting
                          ? 'جاري التحقق من السيريال...'
                          : 'تفعيل حساب الوكيل أونلاين',
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// بطاقة عرض بيانات الوكيل المشفرة ورابط التفعيل المباشر بعد نجاح التسجيل
  Widget _buildDistributorSuccessCard(ActivationResult result) {
    final agentCode = result.agentCode ?? '';
    final accountNo = result.agentAccountNo ?? '';
    final deepLink =
        result.deepLink ?? DistributorActivationService.buildDeepLink(agentCode);

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Card(
        elevation: 2,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Icon(Icons.check_circle_rounded,
                  color: Colors.green, size: 60),
              const SizedBox(height: 10),
              const Text(
                'تم تفعيل حساب الوكيل بنجاح!',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: Colors.green,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'رقم حساب الوكيل المعتمد: $accountNo',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 15,
                ),
              ),
              const Divider(height: 24),
              const Text(
                'كود الموزع المشفّر الخاص بك:',
                style: TextStyle(fontSize: 12, color: Colors.grey),
              ),
              const SizedBox(height: 4),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.blue.shade50,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.blue.shade200),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: SelectableText(
                        agentCode,
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF0D47A1),
                        ),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.copy_rounded),
                      tooltip: 'نسخ الكود',
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: agentCode));
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('تم نسخ كود الموزع')),
                        );
                      },
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                'رابط التفعيل المباشر لعملائك (Deep Link):',
                style: TextStyle(fontSize: 12, color: Colors.grey),
              ),
              const SizedBox(height: 4),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.grey.shade100,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.grey.shade300),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: SelectableText(
                        deepLink,
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 13,
                        ),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.copy_rounded),
                      tooltip: 'نسخ الرابط',
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: deepLink));
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                              content: Text('تم نسخ رابط التفعيل المباشر')),
                        );
                      },
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.teal.shade700,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                onPressed: () {
                  Share.share(_buildShareableAgentInvite(result));
                },
                icon: const Icon(Icons.share_rounded),
                label: const Text(
                  'مشاركة بيانات التفعيل للعملاء (واتساب / تيليجرام)',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                onPressed: widget.onActivationSuccess,
                icon: const Icon(Icons.dashboard_rounded),
                label: const Text(
                  'الدخول إلى لوحة تحكم النظام',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHardwareIdFooter() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () {
          Clipboard.setData(ClipboardData(text: _deviceHwid));
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('تم نسخ معرّف الجهاز (HWID)')),
          );
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.devices_rounded, size: 15, color: Colors.grey),
              const SizedBox(width: 6),
              Text(
                'معرّف الجهاز: $_deviceHwid',
                style: const TextStyle(
                  fontSize: 12,
                  color: Colors.grey,
                  fontFamily: 'monospace',
                ),
              ),
              const SizedBox(width: 6),
              const Icon(Icons.copy, size: 13, color: Colors.grey),
            ],
          ),
        ),
      ),
    );
  }

  IconData _sectorIcon(BusinessSector s) {
    switch (s) {
      case BusinessSector.retail:
        return Icons.storefront_rounded;
      case BusinessSector.medical:
        return Icons.local_pharmacy_rounded;
      case BusinessSector.spareParts:
        return Icons.build_circle_rounded;
      case BusinessSector.homeAppliances:
        return Icons.kitchen_rounded;
    }
  }
}
