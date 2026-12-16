import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/constants/app_constants.dart';
import '../../core/sync/distributor_activation_service.dart';

class AdminLicensingPanelScreen extends StatefulWidget {
  const AdminLicensingPanelScreen({super.key});

  @override
  State<AdminLicensingPanelScreen> createState() =>
      _AdminLicensingPanelScreenState();
}

class _AdminLicensingPanelScreenState extends State<AdminLicensingPanelScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  bool _isLoading = true;

  List> _serials = [];
  List> _distributors = [];
  List> _clients = [];

  final TextEditingController _accountNoCtrl = TextEditingController();
  final TextEditingController _notesCtrl = TextEditingController();

  static Map<String, String> get _headers => <String, String>{
        'apikey': DistributorActivationService.supabaseAnonKey,
        'Authorization':
            'Bearer ${DistributorActivationService.supabaseAnonKey}',
        'Content-Type': 'application/json; charset=utf-8',
        'Prefer': 'return=representation',
      };

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    _loadAllData();
  }

  @override
  void dispose() {
    _tabController.dispose();
    _accountNoCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  Future> _request({
    required String method,
    required String path,
    Map<String, dynamic>? body,
  }) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      final uri =
          Uri.parse('${DistributorActivationService.supabaseUrl}/rest/v1/$path');
      final req = await client.openUrl(method, uri);
      _headers.forEach((k, v) => req.headers.set(k, v));
      if (body != null) {
        final bytes = utf8.encode(jsonEncode(body));
        req.headers.set(HttpHeaders.contentLengthHeader, bytes.length);
        req.add(bytes);
      }
      final res = await req.close().timeout(const Duration(seconds: 15));
      final text = await utf8.decodeStream(res);
      return <String, dynamic>{'statusCode': res.statusCode, 'body': text};
    } finally {
      client.close(force: true);
    }
  }

  Future<void> _loadAllData() async {
    setState(() => _isLoading = true);
    try {
      final results = await Future.wait>([
        _request(
          method: 'GET',
          path: 'agent_serials?select=*&order=created_at.desc',
        ),
        _request(
          method: 'GET',
          path: 'distributors?select=*&order=created_at.desc',
        ),
        _request(
          method: 'GET',
          path: 'activated_clients?select=*&order=created_at.desc',
        ),
      ]);

      final List> loadedSerials = [];
      final List> loadedDists = [];
      final List> loadedClients = [];

      if ((results[0]['statusCode'] as int) == 200) {
        final raw0 = jsonDecode(results[0]['body'] as String) as List<dynamic>;
        for (final item in raw0) {
          loadedSerials.add(Map<String, dynamic>.from(item as Map));
        }
      }

      if ((results[1]['statusCode'] as int) == 200) {
        final raw1 = jsonDecode(results[1]['body'] as String) as List<dynamic>;
        for (final item in raw1) {
          loadedDists.add(Map<String, dynamic>.from(item as Map));
        }
      }

      if ((results[2]['statusCode'] as int) == 200) {
        final raw2 = jsonDecode(results[2]['body'] as String) as List<dynamic>;
        for (final item in raw2) {
          loadedClients.add(Map<String, dynamic>.from(item as Map));
        }
      }

      if (mounted) {
        setState(() {
          _serials = loadedSerials;
          _distributors = loadedDists;
          _clients = loadedClients;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('تعذر جلب البيانات السحابية: $e')),
        );
      }
    }
  }

  String _generateRandomSerial() {
    const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final rnd = Random.secure();
    String block() =>
        List.generate(4, (_) => chars[rnd.nextInt(chars.length)]).join();
    return 'NBR-${block()}-${block()}-${block()}';
  }

  Future<void> _createAgentSerial() async {
    final accountNo = _accountNoCtrl.text.trim().toUpperCase();
    if (accountNo.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('يرجى إدخال رقم حساب الوكيل أولاً (مثل AGT-1003)')),
      );
      return;
    }

    final serial = _generateRandomSerial();
    final res = await _request(
      method: 'POST',
      path: 'agent_serials',
      body: <String, dynamic>{
        'serial_code': serial,
        'agent_account_no': accountNo,
        'notes': _notesCtrl.text.trim(),
        'is_used': false,
      },
    );

    final int code = res['statusCode'] as int;
    if (code == 200 || code == 201) {
      _accountNoCtrl.clear();
      _notesCtrl.clear();
      await Clipboard.setData(ClipboardData(text: serial));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('تم توليد ونسخ سيريال الوكيل بنجاح: $serial'),
            backgroundColor: Colors.green.shade700,
          ),
        );
      }
      await _loadAllData();
    } else {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('خطأ في إنشاء السيريال ($code): ${res['body']}'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  Future<void> _toggleDistributorStatus(String id, bool currentStatus) async {
    await _request(
      method: 'PATCH',
      path: 'distributors?id=eq.$id',
      body: <String, dynamic>{'is_active': !currentStatus},
    );
    await _loadAllData();
  }

  Future<void> _deleteUnusedSerial(String id) async {
    await _request(
      method: 'DELETE',
      path: 'agent_serials?id=eq.$id',
    );
    await _loadAllData();
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('لوحة إدارة الوكلاء والتراخيص',
              style: TextStyle(fontWeight: FontWeight.bold)),
          backgroundColor: const Color(0xFF0D47A1),
          foregroundColor: Colors.white,
          actions: [
            IconButton(
              icon: const Icon(Icons.refresh_rounded),
              tooltip: 'تحديث البيانات من السحابة',
              onPressed: _loadAllData,
            ),
          ],
          bottom: TabBar(
            controller: _tabController,
            indicatorColor: Colors.amber,
            labelColor: Colors.white,
            unselectedLabelColor: Colors.white70,
            tabs: [
              Tab(text: 'السيريالات (${_serials.length})'),
              Tab(text: 'الوكلاء (${_distributors.length})'),
              Tab(text: 'العملاء (${_clients.length})'),
            ],
          ),
        ),
        body: _isLoading
            ? const Center(child: CircularProgressIndicator())
            : TabBarView(
                controller: _tabController,
                children: [
                  _buildSerialsTab(),
                  _buildDistributorsTab(),
                  _buildClientsTab(),
                ],
              ),
      ),
    );
  }

  Widget _buildSerialsTab() {
    return Column(
      children: [
        Card(
          margin: const EdgeInsets.all(14),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'توليد سيريال تفعيل وكيل جديد',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _accountNoCtrl,
                        decoration: const InputDecoration(
                          labelText: 'رقم حساب الوكيل *',
                          hintText: 'AGT-1003',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: _notesCtrl,
                        decoration: const InputDecoration(
                          labelText: 'اسم الوكيل / ملاحظة',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppConstants.primaryBlue,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                  onPressed: _createAgentSerial,
                  icon: const Icon(Icons.vpn_key_rounded),
                  label: const Text('توليد السيريال ونسخه',
                      style: TextStyle(fontWeight: FontWeight.bold)),
                ),
              ],
            ),
          ),
        ),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            itemCount: _serials.length,
            itemBuilder: (context, index) {
              final s = _serials[index];
              final isUsed = s['is_used'] == true;
              final serialCode = s['serial_code']?.toString() ?? '';
              final accNo = s['agent_account_no']?.toString() ?? '';
              final notes = s['notes']?.toString() ?? '';

              return Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundColor:
                        isUsed ? Colors.grey.shade200 : Colors.green.shade50,
                    child: Icon(
                      isUsed ? Icons.lock_outline : Icons.vpn_key_rounded,
                      color: isUsed ? Colors.grey : Colors.green.shade700,
                    ),
                  ),
                  title: SelectableText(
                    serialCode,
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  subtitle: Text(
                    'رقم الحساب: $accNo ${notes.isNotEmpty ? "• $notes" : ""}\nالحالة: ${isUsed ? "مُستخدم ومرتبط بجهاز" : "متاح للتفعيل"}',
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: const Icon(Icons.copy_rounded),
                        tooltip: 'نسخ السيريال',
                        onPressed: () {
                          Clipboard.setData(ClipboardData(text: serialCode));
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('تم نسخ السيريال')),
                          );
                        },
                      ),
                      if (!isUsed)
                        IconButton(
                          icon: const Icon(Icons.delete_outline,
                              color: Colors.red),
                          onPressed: () =>
                              _deleteUnusedSerial(s['id'].toString()),
                        ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildDistributorsTab() {
    if (_distributors.isEmpty) {
      return const Center(child: Text('لا يوجد وكلاء مفعّلون حالياً.'));
    }
    return ListView.builder(
      padding: const EdgeInsets.all(14),
      itemCount: _distributors.length,
      itemBuilder: (context, index) {
        final d = _distributors[index];
        final isActive = d['is_active'] == true;
        final agentCode = d['agent_code']?.toString() ?? '';
        final deepLink = DistributorActivationService.buildDeepLink(agentCode);

        return Card(
          margin: const EdgeInsets.only(bottom: 10),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${d['full_name']} (${d['account_number']})',
                        style: const TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 16),
                      ),
                    ),
                    Switch(
                      value: isActive,
                      onChanged: (_) =>
                          _toggleDistributorStatus(d['id'].toString(), isActive),
                    ),
                  ],
                ),
                Text('الهاتف: ${d['country_code']}${d['phone_number']}'),
                Text('كود الموزع: $agentCode',
                    style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: AppConstants.primaryBlue)),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: deepLink));
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                          content: Text('تم نسخ رابط التفعيل المباشر للوكيل')),
                    );
                  },
                  icon: const Icon(Icons.link_rounded, size: 18),
                  label: const Text('نسخ رابط التفعيل المباشر'),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildClientsTab() {
    if (_clients.isEmpty) {
      return const Center(child: Text('لا يوجد عملاء مفعّلون حالياً.'));
    }
    return ListView.builder(
      padding: const EdgeInsets.all(14),
      itemCount: _clients.length,
      itemBuilder: (context, index) {
        final c = _clients[index];
        return Card(
          margin: const EdgeInsets.only(bottom: 8),
          child: ListTile(
            leading: const CircleAvatar(
              backgroundColor: Color(0xFFE3F2FD),
              child: Icon(Icons.store_rounded, color: Color(0xFF0D47A1)),
            ),
            title: Text(
              c['client_name']?.toString() ?? '',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            subtitle: Text(
              'الهاتف: ${c['client_phone']} | النشاط: ${c['sector_type']}\nالوكيل: ${c['agent_name']} (${c['agent_code']})',
            ),
          ),
        );
      },
    );
  }
}
