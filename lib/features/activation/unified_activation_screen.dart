import 'package:app_links/app_links.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/constants/app_constants.dart';
import '../../core/database/sector_and_activation_db.dart';
import '../../core/sync/distributor_activation_service.dart';
import '../admin/admin_licensing_panel_screen.dart';
import '../home/home_screen.dart';

class UnifiedActivationScreen extends StatefulWidget {
  final String? initialAgentCode;

  const UnifiedActivationScreen({super.key, this.initialAgentCode});

  @override
  State<UnifiedActivationScreen> createState() =>
      _UnifiedActivationScreenState();
}

class _UnifiedActivationScreenState extends State<UnifiedActivationScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  bool _isSubmitting = false;

  // رمز الإدارة السري (يمكنك تغييره كما تشاء)
  static const String _adminSecretCode = 'NEBRAS-ADMIN-2026';

  // حقول تفعيل العميل / صاحب المحل
  final TextEditingController _clientNameCtrl = TextEditingController();
  final TextEditingController _clientPhoneCtrl = TextEditingController();
  final TextEditingController _agentCodeCtrl = TextEditingController();
  String _clientCountryCode = '+967';
  BusinessSector _selectedSector = BusinessSector.retail;

  // حقول تفعيل الوكيل / الموزع
  final TextEditingController _agentNameCtrl = TextEditingController();
  final TextEditingController _agentPhoneCtrl = TextEditingController();
  final TextEditingController _agentAccountCtrl = TextEditingController();
  final TextEditingController _agentSerialCtrl = TextEditingController();
  String _agentCountryCode = '+967';

  String? _generatedAgentCode;
  String? _generatedDeepLink;

  static const List> _countryCodes = >[
    <String, String>{'code': '+967', 'label': 'اليمن (+967)'},
    <String, String>{'code': '+966', 'label': 'السعودية (+966)'},
    <String, String>{'code': '+971', 'label': 'الإمارات (+971)'},
    <String, String>{'code': '+968', 'label': 'عُمان (+968)'},
    <String, String>{'code': '+965', 'label': 'الكويت (+965)'},
    <String, String>{'code': '+974', 'label': 'قطر (+974)'},
    <String, String>{'code': '+20', 'label': 'مصر (+20)'},
  ];

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    if (widget.initialAgentCode != null &&
        widget.initialAgentCode!.trim().isNotEmpty) {
      _agentCodeCtrl.text = widget.initialAgentCode!.trim().toUpperCase();
    }
    _listenIncomingDeepLinks();
  }

  Future<void> _listenIncomingDeepLinks() async {
    try {
      final appLinks = AppLinks();
      final initialUri = await appLinks.getInitialLink();
      if (initialUri != null) {
        _applyDeepLinkUri(initialUri);
      }
      appLinks.uriLinkStream.listen((uri) {
        _applyDeepLinkUri(uri);
      });
    } catch (_) {}
  }

  void _applyDeepLinkUri(Uri uri) {
    final code = uri.queryParameters['agent'];
    if (code != null && code.trim().isNotEmpty && mounted) {
      setState(() {
        _tabController.index = 0;
        _agentCodeCtrl.text = code.trim().toUpperCase();
      });
    }
  }

  @override
  void dispose() {
    _tabController.dispose();
    _clientNameCtrl.dispose();
    _clientPhoneCtrl.dispose();
    _agentCodeCtrl.dispose();
    _agentNameCtrl.dispose();
    _agentPhoneCtrl.dispose();
    _agentAccountCtrl.dispose();
    _agentSerialCtrl.dispose();
    super.dispose();
  }

  // نافذة التحقق من رمز الإدارة السري
  void _promptAdminPanelAccess() {
    final passCtrl = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          title: const Row(
            children: [
              Icon(Icons.admin_panel_settings_rounded, color: Color(0xFF0D47A1)),
              SizedBox(width: 8),
              Text('دخول الإدارة العليا', style: TextStyle(fontSize: 18)),
            ],
          ),
          content: TextField(
            controller: passCtrl,
            obscureText: true,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: 'رمز الإدارة السري',
              border: OutlineInputBorder(),
              prefixIcon: Icon(Icons.lock_outline_rounded),
            ),
            onSubmitted: (_) => _verifyAndOpenAdmin(ctx, passCtrl.text),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('إلغاء'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF0D47A1),
                foregroundColor: Colors.white,
              ),
              onPressed: () => _verifyAndOpenAdmin(ctx, passCtrl.text),
              child: const Text('دخول'),
            ),
          ],
        ),
      ),
    );
  }

  void _verifyAndOpenAdmin(BuildContext dialogContext, String input) {
    if (input.trim() == _adminSecretCode) {
      Navigator.pop(dialogContext);
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => const AdminLicensingPanelScreen(),
        ),
      );
    } else {
      Navigator.pop(dialogContext);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('رمز الإدارة غير صحيح'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  Future<void> _activateClient() async {
    final name = _clientNameCtrl.text.trim();
    final phone = _clientPhoneCtrl.text.trim();
    final agentCode = _agentCodeCtrl.text.trim().toUpperCase();

    if (name.isEmpty || phone.isEmpty || agentCode.isEmpty) {
      _showMsg('يرجى تعبئة اسم المحل، رقم الهاتف، وكود الموزع.', isError: true);
      return;
    }

    setState(() => _isSubmitting = true);
    try {
      final res = await DistributorActivationService.activateClientWithAgent(
        clientName: name,
        clientPhone: '$_clientCountryCode$phone',
        agentCode: agentCode,
        sector: _selectedSector,
      );

      if (!mounted) return;
      if (res['success'] == true) {
        await SectorAndActivationDb.setActiveSector(_selectedSector);
        _showMsg(res['message']?.toString() ?? 'تم التفعيل بنجاح!');
        if (!mounted) return;
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(builder: (_) => const HomeScreen()),
        );
      } else {
        _showMsg(
          res['message']?.toString() ?? 'فشل التفعيل، تحقق من كود الموزع.',
          isError: true,
        );
      }
    } catch (e) {
      if (mounted) {
        _showMsg('حدث خطأ أثناء التفعيل: $e', isError: true);
      }
    } finally {
      if (mounted) {
        setState(() => _isSubmitting = false);
      }
    }
  }

  Future<void> _activateDistributor() async {
    final fullName = _agentNameCtrl.text.trim();
    final phone = _agentPhoneCtrl.text.trim();
    final accountNo = _agentAccountCtrl.text.trim().toUpperCase();
    final serialCode = _agentSerialCtrl.text.trim().toUpperCase();

    if (fullName.isEmpty ||
        phone.isEmpty ||
        accountNo.isEmpty ||
        serialCode.isEmpty) {
      _showMsg('يرجى إدخال جميع بيانات الوكيل ورقم الحساب والسيريال.',
          isError: true);
      return;
    }

    setState(() => _isSubmitting = true);
    try {
      final res = await DistributorActivationService.activateDistributorAccount(
        fullName: fullName,
        countryCode: _agentCountryCode,
        phoneNumber: phone,
        accountNumber: accountNo,
        serialCode: serialCode,
      );

      if (!mounted) return;
      if (res['success'] == true) {
        final code = res['agent_code']?.toString() ?? '';
        setState(() {
          _generatedAgentCode = code;
          _generatedDeepLink = DistributorActivationService.buildDeepLink(code);
        });
        _showMsg(res['message']?.toString() ?? 'تم تفعيل حساب الوكيل بنجاح!');
      } else {
        _showMsg(
          res['message']?.toString() ?? 'تعذر تفعيل الوكيل، تأكد من السيريال.',
          isError: true,
        );
      }
    } catch (e) {
      if (mounted) {
        _showMsg('حدث خطأ أثناء تفعيل الوكيل: $e', isError: true);
      }
    } finally {
      if (mounted) {
        setState(() => _isSubmitting = false);
      }
    }
  }

  void _showMsg(String msg, {bool isError = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: isError ? Colors.red.shade700 : Colors.green.shade700,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: const Color(0xFFF4F6FA),
        appBar: AppBar(
          backgroundColor: const Color(0xFF0D47A1),
          foregroundColor: Colors.white,
          centerTitle: true,
          elevation: 2,
          title: GestureDetector(
            onLongPress: _promptAdminPanelAccess,
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.verified_user_rounded, size: 22),
                SizedBox(width: 8),
                Text(
                  'نظام نبراس SofT POS',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 19),
                ),
              ],
            ),
          ),
          bottom: TabBar(
            controller: _tabController,
            indicatorColor: Colors.amber,
            indicatorWeight: 3,
            labelColor: Colors.white,
            unselectedLabelColor: Colors.white70,
            tabs: const [
              Tab(
                icon: Icon(Icons.storefront_rounded),
                text: 'تفعيل عميل / محل',
              ),
              Tab(
                icon: Icon(Icons.support_agent_rounded),
                text: 'تفعيل وكيل / موزع',
              ),
            ],
          ),
        ),
        body: TabBarView(
          controller: _tabController,
          children: [
            _buildClientTab(),
            _buildAgentTab(),
          ],
        ),
      ),
    );
  }

  Widget _buildClientTab() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(18),
      child: Card(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        elevation: 2,
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'تفعيل نسخة نقطة البيع والمحاسبة',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17),
              ),
              const SizedBox(height: 6),
              const Text(
                'اختر نشاطك التجاري وأدخل كود التفعيل المرسل من الوكيل المعتمد.',
                style: TextStyle(color: Colors.black54, fontSize: 13),
              ),
              const SizedBox(height: 18),
              DropdownButtonFormField<BusinessSector>(
                value: _selectedSector,
                decoration: const InputDecoration(
                  labelText: 'القطاع / النشاط التجاري *',
                  border: OutlineInputBorder(),
                  prefixIcon: Icon(Icons.category_rounded),
                ),
                items: BusinessSector.values.map((sector) {
                  return DropdownMenuItem<BusinessSector>(
                    value: sector,
                    child: Text(sector.arabicName),
                  );
                }).toList(),
                onChanged: (val) {
                  if (val != null) {
                    setState(() => _selectedSector = val);
                  }
                },
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _clientNameCtrl,
                decoration: const InputDecoration(
                  labelText: 'اسم المحل أو المنشأة *',
                  border: OutlineInputBorder(),
                  prefixIcon: Icon(Icons.store_rounded),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  SizedBox(
                    width: 145,
                    child: DropdownButtonFormField<String>(
                      value: _clientCountryCode,
                      decoration: const InputDecoration(
                        labelText: 'الدولة',
                        border: OutlineInputBorder(),
                      ),
                      items: _countryCodes.map((c) {
                        return DropdownMenuItem<String>(
                          value: c['code'],
                          child: Text(c['label'] ?? ''),
                        );
                      }).toList(),
                      onChanged: (val) {
                        if (val != null) {
                          setState(() => _clientCountryCode = val);
                        }
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _clientPhoneCtrl,
                      keyboardType: TextInputType.phone,
                      decoration: const InputDecoration(
                        labelText: 'رقم هاتف صاحب المحل *',
                        hintText: '77xxxxxxx',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _agentCodeCtrl,
                textCapitalization: TextCapitalization.characters,
                decoration: const InputDecoration(
                  labelText: 'كود الموزع / الوكيل *',
                  hintText: 'مثال: DIST-1001',
                  border: OutlineInputBorder(),
                  prefixIcon: Icon(Icons.vpn_key_rounded),
                ),
              ),
              const SizedBox(height: 20),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppConstants.primaryBlue,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                onPressed: _isSubmitting ? null : _activateClient,
                icon: _isSubmitting
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.check_circle_rounded),
                label: Text(
                  _isSubmitting ? 'جاري التفعيل...' : 'تفعيل النظام وبدء العمل',
                  style: const TextStyle(
                      fontWeight: FontWeight.bold, fontSize: 16),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAgentTab() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Card(
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            elevation: 2,
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'تسجيل وتفعيل حساب وكيل معتمد',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'أدخل رقم الحساب والسيريال الصادر من إدارة نبراس SofT لربط الجهاز وإصدار كود التوزيع الخاص بك.',
                    style: TextStyle(color: Colors.black54, fontSize: 13),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _agentNameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'اسم الوكيل الكامل *',
                      border: OutlineInputBorder(),
                      prefixIcon: Icon(Icons.person_rounded),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      SizedBox(
                        width: 145,
                        child: DropdownButtonFormField<String>(
                          value: _agentCountryCode,
                          decoration: const InputDecoration(
                            labelText: 'الدولة',
                            border: OutlineInputBorder(),
                          ),
                          items: _countryCodes.map((c) {
                            return DropdownMenuItem<String>(
                              value: c['code'],
                              child: Text(c['label'] ?? ''),
                            );
                          }).toList(),
                          onChanged: (val) {
                            if (val != null) {
                              setState(() => _agentCountryCode = val);
                            }
                          },
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: _agentPhoneCtrl,
                          keyboardType: TextInputType.phone,
                          decoration: const InputDecoration(
                            labelText: 'رقم هاتف الوكيل *',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: _agentAccountCtrl,
                    textCapitalization: TextCapitalization.characters,
                    decoration: const InputDecoration(
                      labelText: 'رقم حساب الوكيل *',
                      hintText: 'AGT-1001',
                      border: OutlineInputBorder(),
                      prefixIcon: Icon(Icons.badge_rounded),
                    ),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: _agentSerialCtrl,
                    textCapitalization: TextCapitalization.characters,
                    decoration: const InputDecoration(
                      labelText: 'سيريال تفعيل الوكيل *',
                      hintText: 'NBR-AGT-2026-8841',
                      border: OutlineInputBorder(),
                      prefixIcon: Icon(Icons.vpn_key_outlined),
                    ),
                  ),
                  const SizedBox(height: 20),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF1B5E20),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed: _isSubmitting ? null : _activateDistributor,
                    icon: const Icon(Icons.verified_rounded),
                    label: Text(
                      _isSubmitting
                          ? 'جاري التحقق والتفعيل...'
                          : 'تفعيل حساب الوكيل وإصدار الكود',
                      style: const TextStyle(
                          fontWeight: FontWeight.bold, fontSize: 15),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (_generatedAgentCode != null) ...[
            const SizedBox(height: 16),
            Card(
              color: Colors.green.shade50,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: BorderSide(color: Colors.green.shade300),
              ),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      'بيانات التوزيع الخاصة بالوكيل:',
                      style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                          color: Color(0xFF1B5E20)),
                    ),
                    const SizedBox(height: 10),
                    SelectableText(
                      'كود الموزع: $_generatedAgentCode',
                      style: const TextStyle(
                          fontWeight: FontWeight.bold, fontSize: 16),
                    ),
                    const SizedBox(height: 6),
                    SelectableText(
                      'رابط التفعيل المباشر:\n$_generatedDeepLink',
                      style: const TextStyle(fontSize: 13),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () {
                              Clipboard.setData(
                                  ClipboardData(text: _generatedAgentCode!));
                              _showMsg('تم نسخ كود الموزع');
                            },
                            icon: const Icon(Icons.copy_rounded, size: 18),
                            label: const Text('نسخ الكود'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppConstants.primaryBlue,
                              foregroundColor: Colors.white,
                            ),
                            onPressed: () {
                              Clipboard.setData(
                                  ClipboardData(text: _generatedDeepLink!));
                              _showMsg('تم نسخ رابط التفعيل المباشر');
                            },
                            icon: const Icon(Icons.link_rounded, size: 18),
                            label: const Text('نسخ الرابط'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
