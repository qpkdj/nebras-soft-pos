import 'dart:io';
import 'package:flutter/material.dart';

import '../../core/constants/app_constants.dart';
import '../../core/database/database_helper.dart';
import '../../core/sync/backup_service.dart';
import '../../role_password_service.dart';
import '../../supabase_sync.dart';

class BackupAndSettingsScreen extends StatefulWidget {
  const BackupAndSettingsScreen({super.key});

  @override
  State<BackupAndSettingsScreen> createState() =>
      _BackupAndSettingsScreenState();
}

class _BackupAndSettingsScreenState extends State<BackupAndSettingsScreen> {
  final TextEditingController _storeNameCtrl = TextEditingController();
  final TextEditingController _currencyCtrl = TextEditingController();
  final TextEditingController _phoneCtrl = TextEditingController();
  final TextEditingController _addressCtrl = TextEditingController();
  final TextEditingController _footerCtrl = TextEditingController();

  final TextEditingController _supabaseUrlCtrl = TextEditingController();
  final TextEditingController _supabaseKeyCtrl = TextEditingController();
  final TextEditingController _storeSyncIdCtrl = TextEditingController();

  List> _wallets = [];
  bool _loading = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  Future<void> _loadSettings() async {
    setState(() => _loading = true);
    final map = await DatabaseHelper.instance.getSettingsMap();
    final wallets = await DatabaseHelper.instance.queryWallets();

    if (!mounted) return;
    setState(() {
      _storeNameCtrl.text = map['store_name'] ?? AppConstants.developerName;
      _currencyCtrl.text = map['currency_symbol'] ?? 'ريال';
      _phoneCtrl.text = map['store_phone'] ?? AppConstants.supportPhone;
      _addressCtrl.text = map['store_address'] ?? '';
      _footerCtrl.text =
          map['receipt_footer'] ?? 'شكراً لتعاملكم مع نبراس SofT';

      _supabaseUrlCtrl.text = map['supabase_url'] ?? '';
      _supabaseKeyCtrl.text = map['supabase_anon_key'] ?? '';
      _storeSyncIdCtrl.text = map['store_sync_id'] ?? '';

      _wallets = wallets;
      _loading = false;
    });
  }

  Future<void> _saveAllSettings() async {
    setState(() => _saving = true);
    await DatabaseHelper.instance.updateSettingsBatch({
      'store_name': _storeNameCtrl.text.trim(),
      'currency_symbol': _currencyCtrl.text.trim().isEmpty
          ? 'ريال'
          : _currencyCtrl.text.trim(),
      'store_phone': _phoneCtrl.text.trim(),
      'store_address': _addressCtrl.text.trim(),
      'receipt_footer': _footerCtrl.text.trim(),
      'supabase_url': _supabaseUrlCtrl.text.trim(),
      'supabase_anon_key': _supabaseKeyCtrl.text.trim(),
      'store_sync_id': _storeSyncIdCtrl.text.trim(),
    });

    if (!mounted) return;
    setState(() => _saving = false);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('تم حفظ جميع الإعدادات بنجاح'),
        backgroundColor: AppConstants.successGreen,
      ),
    );
  }

  Future<void> _showWalletEditorDialog({Map<String, dynamic>? wallet}) async {
    final isEdit = wallet != null;
    final nameCtrl =
        TextEditingController(text: (wallet?['name'] ?? '').toString());
    final accCtrl = TextEditingController(
        text: (wallet?['account_number'] ?? '').toString());
    String qrPath = (wallet?['qr_image_path'] ?? '').toString();

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: Text(isEdit ? 'تعديل المحفظة الإلكترونية' : 'إضافة محفظة'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'اسم المحفظة (جوالي، ون كاش، فلوسك...)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: accCtrl,
                    decoration: const InputDecoration(
                      labelText: 'رقم الحساب / نقطة البيع',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: () async {
                      final picked =
                          await WalletConfigHelper.pickAndSaveQrImage();
                      if (picked != null) {
                        setDialogState(() => qrPath = picked);
                      }
                    },
                    icon: const Icon(Icons.qr_code_2),
                    label: const Text('اختيار صورة باركود QR من الجهاز'),
                  ),
                  if (qrPath.isNotEmpty && File(qrPath).existsSync()) ...[
                    const SizedBox(height: 10),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: Image.file(
                        File(qrPath),
                        width: 110,
                        height: 110,
                        fit: BoxFit.cover,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('إلغاء'),
              ),
              FilledButton(
                onPressed: () async {
                  final name = nameCtrl.text.trim();
                  if (name.isEmpty) return;

                  final data = <String, dynamic>{
                    'name': name,
                    'account_number': accCtrl.text.trim(),
                    'qr_image_path': qrPath,
                    'is_active': 1,
                  };

                  if (isEdit) {
                    await DatabaseHelper.instance
                        .updateWallet(wallet['id'] as int, data);
                  } else {
                    await DatabaseHelper.instance.insertWallet(data);
                  }

                  if (ctx.mounted) Navigator.of(ctx).pop();
                  await _loadSettings();
                },
                child: const Text('حفظ المحفظة'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    _storeNameCtrl.dispose();
    _currencyCtrl.dispose();
    _phoneCtrl.dispose();
    _addressCtrl.dispose();
    _footerCtrl.dispose();
    _supabaseUrlCtrl.dispose();
    _supabaseKeyCtrl.dispose();
    _storeSyncIdCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: AppConstants.surfaceBg,
        appBar: AppBar(
          title: const Text('الإعدادات والنسخ الاحتياطي'),
          backgroundColor: const Color(0xFF475569),
          foregroundColor: Colors.white,
          actions: [
            IconButton(
              tooltip: 'حفظ الإعدادات',
              icon: const Icon(Icons.save_rounded),
              onPressed: _saving ? null : _saveAllSettings,
            ),
          ],
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 760),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // 1. بيانات المتجر والفواتير
                        _sectionCard(
                          title: 'بيانات المتجر وترويسة الفواتير',
                          icon: Icons.storefront_outlined,
                          children: [
                            TextField(
                              controller: _storeNameCtrl,
                              decoration: const InputDecoration(
                                labelText: 'اسم المتجر / الشركة',
                                border: OutlineInputBorder(),
                              ),
                            ),
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                Expanded(
                                  child: TextField(
                                    controller: _currencyCtrl,
                                    decoration: const InputDecoration(
                                      labelText: 'رمز العملة (ريال، دولار...)',
                                      border: OutlineInputBorder(),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: TextField(
                                    controller: _phoneCtrl,
                                    decoration: const InputDecoration(
                                      labelText: 'رقم هاتف المتجر',
                                      border: OutlineInputBorder(),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            TextField(
                              controller: _addressCtrl,
                              decoration: const InputDecoration(
                                labelText: 'العنوان',
                                border: OutlineInputBorder(),
                              ),
                            ),
                            const SizedBox(height: 10),
                            TextField(
                              controller: _footerCtrl,
                              decoration: const InputDecoration(
                                labelText: 'تذييل الفاتورة الحرارية',
                                border: OutlineInputBorder(),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),

                        // 2. المحافظ الإلكترونية وباركود الدفع QR
                        _sectionCard(
                          title: 'المحافظ الإلكترونية وباركود QR',
                          icon: Icons.qr_code_2_rounded,
                          trailing: TextButton.icon(
                            onPressed: () => _showWalletEditorDialog(),
                            icon: const Icon(Icons.add),
                            label: const Text('إضافة محفظة'),
                          ),
                          children: _wallets.map((w) {
                            return ListTile(
                              contentPadding: EdgeInsets.zero,
                              leading: const Icon(Icons.account_balance_wallet,
                                  color: AppConstants.accentTeal),
                              title: Text((w['name'] ?? '').toString()),
                              subtitle: Text(
                                  'رقم الحساب: ${(w['account_number'] ?? '-').toString()}'),
                              trailing: IconButton(
                                icon: const Icon(Icons.edit_outlined),
                                onPressed: () =>
                                    _showWalletEditorDialog(wallet: w),
                              ),
                            );
                          }).toList(),
                        ),
                        const SizedBox(height: 14),

                        // 3. المزامنة السحابية (Supabase)
                        _sectionCard(
                          title: 'إعدادات المزامنة السحابية (Supabase)',
                          icon: Icons.cloud_sync_outlined,
                          children: [
                            TextField(
                              controller: _supabaseUrlCtrl,
                              decoration: const InputDecoration(
                                labelText: 'رابط المشروع (Supabase URL)',
                                border: OutlineInputBorder(),
                              ),
                            ),
                            const SizedBox(height: 10),
                            TextField(
                              controller: _supabaseKeyCtrl,
                              obscureText: true,
                              decoration: const InputDecoration(
                                labelText: 'مفتاح الربط (Anon Key)',
                                border: OutlineInputBorder(),
                              ),
                            ),
                            const SizedBox(height: 10),
                            TextField(
                              controller: _storeSyncIdCtrl,
                              decoration: const InputDecoration(
                                labelText: 'معرّف الفرع / المتجر (Store ID)',
                                border: OutlineInputBorder(),
                              ),
                            ),
                            const SizedBox(height: 10),
                            FilledButton.tonalIcon(
                              onPressed: () async {
                                await _saveAllSettings();
                                final ok = await SupabaseSyncService.syncNow();
                                if (!mounted) return;
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      ok
                                          ? 'تم الاتصال والمزامنة بنجاح!'
                                          : SupabaseSyncService
                                              .lastSyncStatus.value,
                                    ),
                                  ),
                                );
                              },
                              icon: const Icon(Icons.sync),
                              label: const Text('حفظ واختبار المزامنة الآن'),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),

                        // 4. الصلاحيات وكلمات المرور
                        _sectionCard(
                          title: 'الأمان وصلاحيات الكاشير والمدير',
                          icon: Icons.security_outlined,
                          children: [
                            ListTile(
                              contentPadding: EdgeInsets.zero,
                              leading: const Icon(Icons.password_rounded,
                                  color: AppConstants.primaryBlue),
                              title: const Text('إدارة كلمات مرور الصلاحيات'),
                              subtitle: const Text(
                                  'تعيين كلمة مرور لفتح وضع المدير المحاسبي'),
                              trailing: FilledButton.tonal(
                                onPressed: () => RolePasswordService
                                    .showAdminSetPasswordsDialog(context),
                                child: const Text('تعديل'),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),

                        // 5. النسخ الاحتياطي والاستعادة
                        _sectionCard(
                          title: 'النسخ الاحتياطي واستعادة البيانات',
                          icon: Icons.backup_outlined,
                          children: [
                            Wrap(
                              spacing: 10,
                              runSpacing: 10,
                              children: [
                                FilledButton.icon(
                                  style: FilledButton.styleFrom(
                                    backgroundColor: AppConstants.primaryBlue,
                                  ),
                                  onPressed: () async {
                                    final file = await BackupService
                                        .createLocalDatabaseBackup();
                                    if (!mounted) return;
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(
                                            'تم حفظ النسخة محلياً: ${file.path}'),
                                      ),
                                    );
                                  },
                                  icon: const Icon(Icons.save_alt_rounded),
                                  label: const Text('نسخة احتياطية محلية'),
                                ),
                                FilledButton.icon(
                                  style: FilledButton.styleFrom(
                                    backgroundColor: AppConstants.accentTeal,
                                  ),
                                  onPressed: () =>
                                      BackupService.exportAndShareBackup(),
                                  icon: const Icon(Icons.share_rounded),
                                  label: const Text('مشاركة النسخة (واتساب/سحابة)'),
                                ),
                                OutlinedButton.icon(
                                  onPressed: () async {
                                    final file = await BackupService
                                        .exportJsonSnapshot();
                                    if (!mounted) return;
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content:
                                            Text('تم تصدير JSON: ${file.path}'),
                                      ),
                                    );
                                  },
                                  icon: const Icon(Icons.code_rounded),
                                  label: const Text('تصدير JSON'),
                                ),
                                OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: AppConstants.dangerRed,
                                  ),
                                  onPressed: () async {
                                    try {
                                      final ok = await BackupService
                                          .restoreDatabaseFromFile();
                                      if (!mounted) return;
                                      if (ok) {
                                        await _loadSettings();
                                        if (!mounted) return;
                                        ScaffoldMessenger.of(context)
                                            .showSnackBar(
                                          const SnackBar(
                                            content: Text(
                                                'تمت استعادة قاعدة البيانات بنجاح!'),
                                            backgroundColor:
                                                AppConstants.successGreen,
                                          ),
                                        );
                                      }
                                    } catch (e) {
                                      if (!mounted) return;
                                      ScaffoldMessenger.of(context)
                                          .showSnackBar(
                                        SnackBar(
                                          content: Text('فشل الاستعادة: $e'),
                                          backgroundColor:
                                              AppConstants.dangerRed,
                                        ),
                                      );
                                    }
                                  },
                                  icon: const Icon(Icons.restore_page_outlined),
                                  label: const Text('استعادة من ملف .db'),
                                ),
                              ],
                            ),
                          ],
                        ),
                        const SizedBox(height: 18),
                        FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: AppConstants.successGreen,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                          ),
                          onPressed: _saving ? null : _saveAllSettings,
                          icon: const Icon(Icons.check_circle_outline),
                          label: const Text(
                            'حفظ جميع الإعدادات',
                            style: TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        const SizedBox(height: 60),
                      ],
                    ),
                  ),
                ),
              ),
      ),
    );
  }

  Widget _sectionCard({
    required String title,
    required IconData icon,
    required List<Widget> children,
    Widget? trailing,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(icon, color: AppConstants.primaryBlue, size: 22),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                    color: AppConstants.darkText,
                  ),
                ),
              ),
              if (trailing != null) trailing,
            ],
          ),
          const Divider(height: 20),
          ...children,
        ],
      ),
    );
  }
}
