import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class AdminLicensingPanelScreen extends StatefulWidget {
  const AdminLicensingPanelScreen({super.key});

  @override
  State<AdminLicensingPanelScreen> createState() =>
      _AdminLicensingPanelScreenState();
}

class _AdminLicensingPanelScreenState extends State<AdminLicensingPanelScreen>
    with SingleTickerProviderStateMixin {
  // الرمز السري الخاص بك للدخول إلى لوحة الإدارة (يمكنك تغييره كما تشاء)
  static const String _adminMasterPin = '202699';

  // بيانات الربط السحابي Supabase
  static const String _supabaseUrl =
      'https://udognrypdragwmydhmzn.supabase.co';
  static const String _supabaseAnonKey =
      'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6InVkb2ducnlwZHJhZ3dteWRobXpuIiwicm9sZSI6ImFub24iLCJpYXQiOjE3OTYwMjc2MjIsImV4cCI6MjExMTYwMzYyMn0.y4rc25UjKYQP7I3LeFkrQDwpLxi9aG3YeWZv5ceR6Po';

  static Map<String, String> get _headers => {
        'apikey': _supabaseAnonKey,
        'Authorization': 'Bearer $_supabaseAnonKey',
        'Content-Type': 'application/json; charset=utf-8',
        'Prefer': 'return=representation',
      };

  late final TabController _tabController;
  final TextEditingController _pinCtrl = TextEditingController();
  final TextEditingController _accountNoCtrl = TextEditingController();
  final TextEditingController _serialCtrl = TextEditingController();
  final TextEditingController _maxClientsCtrl =
      TextEditingController(text: '100');
  final TextEditingController _clientSearchCtrl = TextEditingController();

  bool _isUnlocked = false;
  bool _isLoading = false;
  bool _isCreating = false;
  String _selectedSectorFilter = 'all';

  List> _serials = [];
  List> _distributors = [];
  List> _clients = [];

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    _pinCtrl.dispose();
    _accountNoCtrl.dispose();
    _serialCtrl.dispose();
    _maxClientsCtrl.dispose();
    _clientSearchCtrl.dispose();
    super.dispose();
  }

  Future> _request({
    required String method,
    required String path,
    Map<String, dynamic>? body,
  }) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      final uri = Uri.parse('$_supabaseUrl/rest/v1/$path');
      final req = await client.openUrl(method, uri);
      _headers.forEach((k, v) => req.headers.set(k, v));

      if (body != null) {
        final bytes = utf8.encode(jsonEncode(body));
        req.headers.set(HttpHeaders.contentLengthHeader, bytes.length);
        req.add(bytes);
      }

      final res = await req.close().timeout(const Duration(seconds: 15));
      final resBody = await utf8.decodeStream(res);
      return {'status': res.statusCode, 'body': resBody};
    } finally {
      client.close(force: true);
    }
  }

  void _verifyPin() {
    if (_pinCtrl.text.trim() == _adminMasterPin) {
      setState(() => _isUnlocked = true);
      _loadAllData();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('الرمز السري غير صحيح!'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  Future<void> _loadAllData() async {
    setState(() => _isLoading = true);
    try {
      final results = await Future.wait([
        _request(
            method: 'GET',
            path: 'agent_serials?select=*&order=created_at.desc'),
        _request(
            method: 'GET',
            path: 'distributors?select=*&order=activated_at.desc'),
        _request(
            method: 'GET',
            path: 'activated_clients?select=*&order=activated_at.desc'),
      ]);

      if (!mounted) return;

      final serialsList = results[0]['status'] == 200
          ? List>.from(
              jsonDecode(results[0]['body'] as String))
          : >[];

      final distList = results[1]['status'] == 200
          ? List>.from(
              jsonDecode(results[1]['body'] as String))
          : >[];

      final clientsList = results[2]['status'] == 200
          ? List>.from(
              jsonDecode(results[2]['body'] as String))
          : >[];

      setState(() {
        _serials = serialsList;
        _distributors = distList;
        _clients = clientsList;
        _isLoading = false;
      });

      _suggestNextAgentCredentials();
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        _showSnack('تعذر جلب البيانات من السحابة: $e', isError: true);
      }
    }
  }

  void _suggestNextAgentCredentials() {
    int maxNum = 1000;
    for (final s in _serials) {
      final acc = s['agent_account_no']?.toString() ?? '';
      final match = RegExp(r'(\d+)').firstMatch(acc);
      if (match != null) {
        final numVal = int.tryParse(match.group(1)!) ?? 1000;
        if (numVal > maxNum) maxNum = numVal;
      }
    }
    _accountNoCtrl.text = 'AGT-${maxNum + 1}';
    _generateRandomSerial();
  }

  void _generateRandomSerial() {
    const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final rnd = Random.secure();
    String block() =>
        List.generate(4, (_) => chars[rnd.nextInt(chars.length)]).join();
    setState(() {
      _serialCtrl.text = 'NBR-AGT-${block()}-${block()}';
    });
  }

  Future<void> _createNewSerial() async {
    final acc = _accountNoCtrl.text.trim().toUpperCase();
    final serial = _serialCtrl.text.trim().toUpperCase();
    final maxClients = int.tryParse(_maxClientsCtrl.text.trim()) ?? 100;

    if (acc.isEmpty || serial.isEmpty) {
      _showSnack('يرجى إدخال رقم حساب الوكيل والسيريال', isError: true);
      return;
    }

    setState(() => _isCreating = true);
    try {
      final res = await _request(
        method: 'POST',
        path: 'agent_serials',
        body: {
          'serial_code': serial,
          'agent_account_no': acc,
          'max_client_activations': maxClients,
          'is_used': false,
        },
      );

      if (res['status'] == 200 || res['status'] == 201) {
        _copyAgentInviteMessage(acc, serial);
        _showSnack('تم إنشاء السيريال ($serial) ونسخ رسالة التفعيل للحافظة!');
        await _loadAllData();
      } else {
        _showSnack('فشل الإنشاء: ${res['body']}', isError: true);
      }
    } finally {
      if (mounted) setState(() => _isCreating = false);
    }
  }

  void _copyAgentInviteMessage(String accountNo, String serialCode) {
    final msg = '''
مرحباً بك كوكيل معتمد لنظام *نبراس SofT POS*
━━━━━━━━━━━━━━━━━━
🆔 رقم حساب الوكيل: $accountNo
🔑 سيريال التفعيل: $serialCode
━━━━━━━━━━━━━━━━━━
افتح التطبيق واختر تبويب (الوكيل / الموزع ورقم حسابه) ثم الصق السيريال لتفعيل لوحتك فوراً.
''';
    Clipboard.setData(ClipboardData(text: msg));
  }

  Future<void> _resetSerialDevice(String serialCode) async {
    final res = await _request(
      method: 'PATCH',
      path: 'agent_serials?serial_code=eq.$serialCode',
      body: {'is_used': false, 'used_by_device': null},
    );
    if (res['status'] == 200) {
      _showSnack('تم فك ارتباط الجهاز عن السيريال $serialCode');
      await _loadAllData();
    }
  }

  Future<void> _deleteSerial(String serialCode) async {
    final res = await _request(
      method: 'DELETE',
      path: 'agent_serials?serial_code=eq.$serialCode',
    );
    if (res['status'] == 200 || res['status'] == 204) {
      _showSnack('تم حذف السيريال بنجاح');
      await _loadAllData();
    } else {
      _showSnack('لا يمكن حذف سيريال مرتبط بوكيل مسجل مسبقاً', isError: true);
    }
  }

  Future<void> _toggleDistributorStatus(String id, bool isActive) async {
    final res = await _request(
      method: 'PATCH',
      path: 'distributors?id=eq.$id',
      body: {'is_active': isActive},
    );
    if (res['status'] == 200) {
      _showSnack(isActive ? 'تم تفعيل حساب الوكيل' : 'تم إيقاف حساب الوكيل');
      await _loadAllData();
    }
  }

  Future<void> _deleteClient(String id) async {
    final res = await _request(
      method: 'DELETE',
      path: 'activated_clients?id=eq.$id',
    );
    if (res['status'] == 200 || res['status'] == 204) {
      _showSnack('تم إلغاء ترخيص العميل وإتاحته للتفعيل من جديد');
      await _loadAllData();
    }
  }

  void _showSnack(String text, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(text),
        backgroundColor: isError ? Colors.red.shade700 : Colors.green.shade700,
      ),
    );
  }

  String _sectorArabicName(String code) {
    switch (code) {
      case 'medical':
        return 'المستشفيات / العيادات / الصيدليات';
      case 'spare_parts':
        return 'محلات قطع الغيار';
      case 'home_appliances':
        return 'الأدوات المنزلية والكهربائيات';
      case 'retail':
      default:
        return 'المحلات التجارية والسوبرماركت';
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: const Color(0xFFF3F6FA),
        appBar: AppBar(
          title: const Text('لوحة تحكم الإدارة والتراخيص'),
          backgroundColor: const Color(0xFF0D47A1),
          foregroundColor: Colors.white,
          actions: [
            if (_isUnlocked)
              IconButton(
                icon: const Icon(Icons.refresh_rounded),
                tooltip: 'تحديث البيانات',
                onPressed: _loadAllData,
              ),
          ],
          bottom: _isUnlocked
              ? TabBar(
                  controller: _tabController,
                  indicatorColor: Colors.amberAccent,
                  labelColor: Colors.white,
                  unselectedLabelColor: Colors.white70,
                  tabs: [
                    Tab(
                        icon: const Icon(Icons.vpn_key),
                        text: 'السيريالات (${_serials.length})'),
                    Tab(
                        icon: const Icon(Icons.badge),
                        text: 'الوكلاء (${_distributors.length})'),
                    Tab(
                        icon: const Icon(Icons.storefront),
                        text: 'العملاء (${_clients.length})'),
                  ],
                )
              : null,
        ),
        body: !_isUnlocked ? _buildPinLockView() : _buildAdminDashboard(),
      ),
    );
  }

  /// شاشة القفل بالرمز السري الخاص بالمالك
  Widget _buildPinLockView() {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: Card(
          margin: const EdgeInsets.all(20),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.admin_panel_settings_rounded,
                    size: 64, color: Color(0xFF0D47A1)),
                const SizedBox(height: 12),
                const Text(
                  'دخول الإدارة العليا - نبراس SofT',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 6),
                const Text(
                  'أدخل رمز الإدارة السري لتوليد سيريالات الوكلاء ومتابعة التفعيلات',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, color: Colors.grey),
                ),
                const SizedBox(height: 20),
                TextField(
                  controller: _pinCtrl,
                  obscureText: true,
                  keyboardType: TextInputType.number,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      fontSize: 22, letterSpacing: 6, fontWeight: FontWeight.bold),
                  onSubmitted: (_) => _verifyPin(),
                  decoration: const InputDecoration(
                    labelText: 'الرمز السري للإدارة',
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(Icons.lock_outline),
                  ),
                ),
                const SizedBox(height: 18),
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF0D47A1),
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12)),
                    ),
                    onPressed: _verifyPin,
                    icon: const Icon(Icons.login_rounded),
                    label: const Text('فتح لوحة التحكم',
                        style: TextStyle(
                            fontSize: 16, fontWeight: FontWeight.bold)),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildAdminDashboard() {
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    return Column(
      children: [
        _buildTopSummaryCards(),
        Expanded(
          child: TabBarView(
            controller: _tabController,
            children: [
              _buildSerialsTab(),
              _buildDistributorsTab(),
              _buildClientsTab(),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildTopSummaryCards() {
    final activeAgents =
        _distributors.where((d) => d['is_active'] == true).length;
    final availableSerials =
        _serials.where((s) => s['is_used'] != true).length;

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
      child: Row(
        children: [
          _kpiBox('سيريالات متاحة', '$availableSerials', Colors.teal),
          const SizedBox(width: 8),
          _kpiBox('وكلاء نشطون', '$activeAgents', const Color(0xFF0D47A1)),
          const SizedBox(width: 8),
          _kpiBox('عملاء مفعلون', '${_clients.length}', Colors.deepOrange),
        ],
      ),
    );
  }

  Widget _kpiBox(String label, String value, Color color) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withValues(alpha: 0.25)),
        ),
        child: Column(
          children: [
            Text(
              value,
              style: TextStyle(
                  fontSize: 20, fontWeight: FontWeight.bold, color: color),
            ),
            Text(label,
                style: const TextStyle(fontSize: 11, color: Colors.black87)),
          ],
        ),
      ),
    );
  }

  /// التبويب 1: توليد سيريالات الوكلاء وإدارتها
  Widget _buildSerialsTab() {
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Card(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'توليد سيريال جديد لوكيل / موزع',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      flex: 2,
                      child: TextField(
                        controller: _accountNoCtrl,
                        decoration: const InputDecoration(
                          labelText: 'رقم حساب الوكيل',
                          hintText: 'AGT-1002',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 2,
                      child: TextField(
                        controller: _maxClientsCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'حد العملاء المسموح',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _serialCtrl,
                  decoration: InputDecoration(
                    labelText: 'سيريال التفعيل',
                    border: const OutlineInputBorder(),
                    isDense: true,
                    suffixIcon: IconButton(
                      icon: const Icon(Icons.autorenew_rounded),
                      tooltip: 'توليد سيريال عشوائي جديد',
                      onPressed: _generateRandomSerial,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  height: 46,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.teal.shade700,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12)),
                    ),
                    onPressed: _isCreating ? null : _createNewSerial,
                    icon: _isCreating
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                                strokeWidth: 2, color: Colors.white))
                        : const Icon(Icons.add_circle_outline_rounded),
                    label: const Text(
                      'حفظ السيريال في Supabase ونسخ رسالة الوكيل',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        const Text(
          'سجل السيريالات المصدرة:',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
        ),
        const SizedBox(height: 8),
        ..._serials.map((item) {
          final serial = item['serial_code']?.toString() ?? '';
          final accNo = item['agent_account_no']?.toString() ?? '';
          final isUsed = item['is_used'] == true;
          final device = item['used_by_device']?.toString() ?? '';

          return Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: ListTile(
              leading: CircleAvatar(
                backgroundColor:
                    isUsed ? Colors.orange.shade100 : Colors.green.shade100,
                child: Icon(
                  isUsed ? Icons.lock_person : Icons.vpn_key,
                  color: isUsed ? Colors.orange.shade800 : Colors.green.shade800,
                ),
              ),
              title: Text(
                '$accNo  |  $serial',
                style:
                    const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
              ),
              subtitle: Text(
                isUsed
                    ? 'مستخدم على جهاز: $device'
                    : 'جاهز للإرسال (غير مستخدم بعد)',
                style: TextStyle(
                  fontSize: 12,
                  color: isUsed ? Colors.orange.shade900 : Colors.green.shade800,
                ),
              ),
              trailing: PopupMenuButton<String>(
                onSelected: (action) {
                  if (action == 'copy') {
                    _copyAgentInviteMessage(accNo, serial);
                    _showSnack('تم نسخ بيانات التفعيل للحافظة');
                  } else if (action == 'reset') {
                    _resetSerialDevice(serial);
                  } else if (action == 'delete') {
                    _deleteSerial(serial);
                  }
                },
                itemBuilder: (ctx) => [
                  const PopupMenuItem(
                      value: 'copy', child: Text('نسخ رسالة التفعيل للوكيل')),
                  if (isUsed)
                    const PopupMenuItem(
                        value: 'reset',
                        child: Text('فك ارتباط الجهاز (نقل لجهاز آخر)')),
                  const PopupMenuItem(
                      value: 'delete',
                      child: Text('حذف السيريال',
                          style: TextStyle(color: Colors.red))),
                ],
              ),
            ),
          );
        }),
      ],
    );
  }

  /// التبويب 2: الوكلاء / الموزعون المعتمدون وإحصائياتهم
  Widget _buildDistributorsTab() {
    if (_distributors.isEmpty) {
      return const Center(child: Text('لا يوجد وكلاء مفعلون حتى الآن'));
    }

    return ListView.builder(
      padding: const EdgeInsets.all(14),
      itemCount: _distributors.length,
      itemBuilder: (context, index) {
        final dist = _distributors[index];
        final id = dist['id'].toString();
        final name = dist['full_name']?.toString() ?? '';
        final accNo = dist['account_number']?.toString() ?? '';
        final phone =
            '${dist['country_code'] ?? ''}${dist['phone_number'] ?? ''}';
        final agentCode = dist['agent_code']?.toString() ?? '';
        final isActive = dist['is_active'] == true;

        final clientCount = _clients
            .where((c) => c['agent_code']?.toString() == agentCode)
            .length;

        return Card(
          margin: const EdgeInsets.only(bottom: 10),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '$name ($accNo)',
                        style: const TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 16),
                      ),
                    ),
                    Switch(
                      value: isActive,
                      activeColor: Colors.green,
                      onChanged: (val) => _toggleDistributorStatus(id, val),
                    ),
                  ],
                ),
                Text('الهاتف: $phone'),
                SelectableText(
                  'كود الموزع: $agentCode',
                  style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 13,
                      color: Color(0xFF0D47A1)),
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: Colors.blue.shade50,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        'عدد العملاء المفعلين بواسطته: $clientCount',
                        style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 12,
                            color: Colors.blue.shade900),
                      ),
                    ),
                    TextButton.icon(
                      onPressed: () {
                        Clipboard.setData(ClipboardData(
                            text: 'nebrassoft://activate?agent=$agentCode'));
                        _showSnack('تم نسخ رابط التفعيل المباشر للوكيل');
                      },
                      icon: const Icon(Icons.copy, size: 16),
                      label: const Text('نسخ الرابط'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// التبويب 3: العملاء المفعلون وتوزيعهم حسب النشاط والوكيل
  Widget _buildClientsTab() {
    final query = _clientSearchCtrl.text.trim().toLowerCase();
    final filtered = _clients.where((c) {
      final matchesSector = _selectedSectorFilter == 'all' ||
          c['sector_type']?.toString() == _selectedSectorFilter;
      if (!matchesSector) return false;
      if (query.isEmpty) return true;

      final cName = c['client_name']?.toString().toLowerCase() ?? '';
      final aName = c['agent_name']?.toString().toLowerCase() ?? '';
      final dev = c['device_id']?.toString().toLowerCase() ?? '';
      return cName.contains(query) ||
          aName.contains(query) ||
          dev.contains(query);
    }).toList();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
          child: TextField(
            controller: _clientSearchCtrl,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              hintText: 'بحث باسم العميل، اسم الوكيل، أو معرّف الجهاز...',
              prefixIcon: Icon(Icons.search),
              border: OutlineInputBorder(),
              isDense: true,
              filled: true,
              fillColor: Colors.white,
            ),
          ),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Row(
            children: [
              _sectorChip('all', 'الكل'),
              _sectorChip('retail', 'المحلات'),
              _sectorChip('medical', 'الصيدليات'),
              _sectorChip('spare_parts', 'قطع الغيار'),
              _sectorChip('home_appliances', 'الأدوات المنزلية'),
            ],
          ),
        ),
        const SizedBox(height: 6),
        Expanded(
          child: filtered.isEmpty
              ? const Center(child: Text('لا توجد تفعيلات عملاء مطابقة'))
              : ListView.builder(
                  padding: const EdgeInsets.all(14),
                  itemCount: filtered.length,
                  itemBuilder: (context, index) {
                    final cl = filtered[index];
                    final id = cl['id'].toString();
                    final cName = cl['client_name']?.toString() ?? '';
                    final cPhone = cl['client_phone']?.toString() ?? '';
                    final sectorCode = cl['sector_type']?.toString() ?? 'retail';
                    final agentName = cl['agent_name']?.toString() ?? '';
                    final deviceId = cl['device_id']?.toString() ?? '';

                    return Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        title: Text('$cName ($cPhone)',
                            style:
                                const TextStyle(fontWeight: FontWeight.bold)),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('النشاط: ${_sectorArabicName(sectorCode)}'),
                            Text('الوكيل المفعّل: $agentName',
                                style: const TextStyle(color: Colors.teal)),
                            Text('الجهاز: $deviceId',
                                style: const TextStyle(
                                    fontSize: 11, fontFamily: 'monospace')),
                          ],
                        ),
                        trailing: IconButton(
                          icon: const Icon(Icons.delete_outline,
                              color: Colors.red),
                          tooltip: 'إلغاء تفعيل هذا الجهاز',
                          onPressed: () => _deleteClient(id),
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _sectorChip(String code, String label) {
    return Padding(
      padding: const EdgeInsets.only(left: 6),
      child: ChoiceChip(
        label: Text(label),
        selected: _selectedSectorFilter == code,
        onSelected: (_) => setState(() => _selectedSectorFilter = code),
      ),
    );
  }
}
