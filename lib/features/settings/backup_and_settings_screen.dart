import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import '../../core/constants/app_constants.dart';
import '../../core/database/database_helper.dart';
import '../../core/services/backup_service.dart';
import 'enterprise_control_screen.dart';

class BackupAndSettingsScreen extends StatefulWidget {
  const BackupAndSettingsScreen({super.key});

  @override
  State<BackupAndSettingsScreen> createState() =>
      _BackupAndSettingsScreenState();
}

class _BackupAndSettingsScreenState extends State<BackupAndSettingsScreen> {
  final TextEditingController _storeNameCtrl = TextEditingController();
  final TextEditingController _storePhoneCtrl = TextEditingController();
  final TextEditingController _storeAddressCtrl = TextEditingController();
  final TextEditingController _footerNoteCtrl = TextEditingController();

  String _selectedWallet = 'جوالي / ون كاش / كريمي';
  String? _walletQrPath;
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  Future<void> _loadSettings() async {
    setState(() => _isLoading = true);
    try {
      final db = await DatabaseHelper.instance.database;
      final rows = await db.query('settings');
      final map = <String, String>{};
      for (final r in rows) {
        final k = r['key']?.toString() ?? '';
        final v = r['value']?.toString() ?? '';
        if (k.isNotEmpty) map[k] = v;
      }
      if (!mounted) return;
      setState(() {
        _storeNameCtrl.text = map['store_name'] ?? 'نظام نبراس SofT POS';
        _storePhoneCtrl.text = map['store_phone'] ?? '';
        _storeAddressCtrl.text = map['store_address'] ?? '';
        _footerNoteCtrl.text =
            map['receipt_footer'] ?? 'شكراً لزيارتكم - نتمنى لكم يوماً سعيداً';
        _selectedWallet = map['wallet_provider'] ?? 'جوالي / ون كاش / كريمي';
        _walletQrPath = map['wallet_qr_path'];
        _isLoading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _saveSettings() async {
    try {
      final db = await DatabaseHelper.instance.database;
      final items = <String, String>{
        'store_name': _storeNameCtrl.text.trim(),
        'store_phone': _storePhoneCtrl.text.trim(),
        'store_address': _storeAddressCtrl.text.trim(),
        'receipt_footer': _footerNoteCtrl.text.trim(),
        'wallet_provider': _selectedWallet,
        'wallet_qr_path': _walletQrPath ?? '',
      };

      for (final entry in items.entries) {
        await db.rawInsert(
          'INSERT OR REPLACE INTO settings (key, value) VALUES (?, ?)',
          [entry.key, entry.value],
        );
      }
      _msg('تم حفظ إعدادات المتجر والفواتير بنجاح');
    } catch (e) {
      _msg('خطأ في حفظ الإعدادات: $e', isError: true);
    }
  }

  Future<void> _pickQrImage() async {
    final path = await WalletConfigHelper.pickAndSaveQrImage(_selectedWallet);
    if (path != null && mounted) {
      setState(() => _walletQrPath = path);
      _msg('تم اختيار صورة QR المحفظة، اضغط حفظ الإعدادات لاعتمادها');
    }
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

  @override
  void dispose() {
    _storeNameCtrl.dispose();
    _storePhoneCtrl.dispose();
    _storeAddressCtrl.dispose();
    _footerNoteCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: const Color(0xFFF4F6FA),
        appBar: AppBar(
          title: const Text('الإعدادات والنسخ الاحتياطي'),
          backgroundColor: AppConstants.primaryBlue,
          foregroundColor: Colors.white,
        ),
        body: _isLoading
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  // 1. بطاقة الإدارة المتقدمة (العملات، الديون، صلاحيات الكاشير، التحديثات)
                  Card(
                    color: const Color(0xFFE3F2FD),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                      side: const BorderSide(color: Color(0xFF90CAF9)),
                    ),
                    child: ListTile(
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 8),
                      leading: const CircleAvatar(
                        backgroundColor: Color(0xFF0D47A1),
                        foregroundColor: Colors.white,
                        child: Icon(Icons.account_balance_wallet_rounded),
                      ),
                      title: const Text(
                        'الإدارة المتقدمة والعملات والديون',
                        style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF0D47A1)),
                      ),
                      subtitle: const Text(
                        'أسعار الصرف (يمني/سعودي/دولار)، صلاحيات الكاشير، كشف حساب الأقساط، وفحص التحديثات',
                        style: TextStyle(fontSize: 12),
                      ),
                      trailing: const Icon(Icons.arrow_forward_ios_rounded,
                          size: 16, color: Color(0xFF0D47A1)),
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const EnterpriseControlScreen(),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),

                  // 2. بيانات المتجر وترويسة الفواتير
                  Card(
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14)),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const Text(
                            'بيانات المنشأة وترويسة الطباعة',
                            style: TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 16),
                          ),
                          const SizedBox(height: 14),
                          TextField(
                            controller: _storeNameCtrl,
                            decoration: const InputDecoration(
                              labelText: 'اسم المحل أو الشركة',
                              border: OutlineInputBorder(),
                              prefixIcon: Icon(Icons.store_rounded),
                            ),
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            controller: _storePhoneCtrl,
                            keyboardType: TextInputType.phone,
                            decoration: const InputDecoration(
                              labelText: 'أرقام التواصل',
                              border: OutlineInputBorder(),
                              prefixIcon: Icon(Icons.phone_rounded),
                            ),
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            controller: _storeAddressCtrl,
                            decoration: const InputDecoration(
                              labelText: 'العنوان (المدينة - الشارع)',
                              border: OutlineInputBorder(),
                              prefixIcon: Icon(Icons.location_on_rounded),
                            ),
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            controller: _footerNoteCtrl,
                            decoration: const InputDecoration(
                              labelText: 'عبارة تذييل الفاتورة',
                              border: OutlineInputBorder(),
                              prefixIcon: Icon(Icons.notes_rounded),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),

                  // 3. إعدادات الدفع الإلكتروني وباركود المحافظ
                  Card(
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14)),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const Text(
                            'باركود الدفع الإلكتروني (QR المحفظة)',
                            style: TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 16),
                          ),
                          const SizedBox(height: 12),
                          DropdownButtonFormField<String>(
                            value: WalletConfigHelper.supportedWallets
                                    .contains(_selectedWallet)
                                ? _selectedWallet
                                : WalletConfigHelper.supportedWallets.first,
                            decoration: const InputDecoration(
                              labelText: 'المحفظة الإلكترونية المعتمدة',
                              border: OutlineInputBorder(),
                            ),
                            items: WalletConfigHelper.supportedWallets
                                .map((w) => DropdownMenuItem<String>(
                                      value: w,
                                      child: Text(w),
                                    ))
                                .toList(),
                            onChanged: (val) {
                              if (val != null) {
                                setState(() => _selectedWallet = val);
                              }
                            },
                          ),
                          const SizedBox(height: 12),
                          if (_walletQrPath != null &&
                              _walletQrPath!.isNotEmpty &&
                              File(_walletQrPath!).existsSync())
                            Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: Center(
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(10),
                                  child: Image.file(
                                    File(_walletQrPath!),
                                    height: 130,
                                    width: 130,
                                    fit: BoxFit.cover,
                                  ),
                                ),
                              ),
                            ),
                          OutlinedButton.icon(
                            onPressed: _pickQrImage,
                            icon: const Icon(Icons.qr_code_2_rounded),
                            label: const Text('اختيار صورة QR المحفظة'),
                          ),
                          const SizedBox(height: 14),
                          ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppConstants.primaryBlue,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(vertical: 14),
                            ),
                            onPressed: _saveSettings,
                            icon: const Icon(Icons.save_rounded),
                            label: const Text(
                              'حفظ كافة الإعدادات',
                              style: TextStyle(fontWeight: FontWeight.bold),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),

                  // 4. النسخ الاحتياطي والاستعادة
                  Card(
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14)),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const Text(
                            'النسخ الاحتياطي واستعادة البيانات',
                            style: TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 16),
                          ),
                          const SizedBox(height: 12),
                          ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF1B5E20),
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(vertical: 12),
                            ),
                            onPressed: () async {
                              final f = await BackupService
                                  .createLocalDatabaseBackup();
                              _msg('تم حفظ النسخة الاحتياطية في:\n${f.path}');
                            },
                            icon: const Icon(Icons.backup_rounded),
                            label: const Text('إنشاء نسخة احتياطية محلية (.db)'),
                          ),
                          const SizedBox(height: 10),
                          OutlinedButton.icon(
                            onPressed: () async {
                              await BackupService.exportAndShareBackup();
                            },
                            icon: const Icon(Icons.share_rounded),
                            label: const Text(
                                'تصدير ومشاركة النسخة الاحتياطية (واتساب / تيليجرام)'),
                          ),
                          const SizedBox(height: 10),
                          OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: Colors.orange.shade800,
                            ),
                            onPressed: () async {
                              final ok = await BackupService
                                  .restoreDatabaseFromFile();
                              if (ok) {
                                _msg('تمت استعادة قاعدة البيانات بنجاح');
                                await _loadSettings();
                              }
                            },
                            icon: const Icon(Icons.restore_rounded),
                            label:
                                const Text('استعادة قاعدة البيانات من ملف سابق'),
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

class WalletConfigHelper {
  static String get defaultProvider => 'جوالي / ون كاش / كريمي';
  static List<String> get supportedWallets => <String>[
        'جوالي / ون كاش / كريمي',
        'جوالي',
        'ون كاش',
        'كريمي',
        'فلوسك',
        'محفظتي',
      ];

  static Future<String?> pickAndSaveQrImage([String? provider]) async {
    final res = await FilePicker.platform.pickFiles(type: FileType.image);
    return res?.files.single.path;
  }
}
