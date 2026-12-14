import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'core/constants/app_constants.dart';
import 'role_manager.dart';

class RolePasswordService {
  RolePasswordService._();

  static Future<String> getAdminPassword() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(AppConstants.prefAdminPassword) ?? '';
  }

  static Future<String> getCashierPassword() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(AppConstants.prefCashierPassword) ?? '';
  }

  static Future<void> savePasswords({
    required String adminPassword,
    required String cashierPassword,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(AppConstants.prefAdminPassword, adminPassword.trim());
    await prefs.setString(
        AppConstants.prefCashierPassword, cashierPassword.trim());
  }

  /// التحقق من كلمة مرور المدير قبل الانتقال من وضع الكاشير إلى المدير
  static Future<bool> requestAdminUnlock(BuildContext context) async {
    final savedPass = await getAdminPassword();
    if (savedPass.isEmpty) {
      await RoleManager.switchToAdmin();
      return true;
    }

    if (!context.mounted) return false;
    final ctrl = TextEditingController();
    final verified = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Row(
            children: [
              Icon(Icons.lock_outline, color: AppConstants.primaryBlue),
              SizedBox(width: 8),
              Text('تأكيد صلاحية المدير'),
            ],
          ),
          content: TextField(
            controller: ctrl,
            obscureText: true,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: 'أدخل كلمة مرور المدير',
              border: OutlineInputBorder(),
            ),
            onSubmitted: (_) {
              Navigator.of(ctx).pop(ctrl.text.trim() == savedPass);
            },
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () =>
                  Navigator.of(ctx).pop(ctrl.text.trim() == savedPass),
              child: const Text('فتح الصلاحيات'),
            ),
          ],
        ),
      ),
    );

    if (verified == true) {
      await RoleManager.switchToAdmin();
      return true;
    }

    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('كلمة مرور المدير غير صحيحة'),
          backgroundColor: AppConstants.dangerRed,
        ),
      );
    }
    return false;
  }

  /// نافذة إدارة كلمات مرور المدير والكاشير (تُستدعى من الإعدادات والمساعد الذكي)
  static Future<void> showAdminSetPasswordsDialog(BuildContext context) async {
    final currentAdmin = await getAdminPassword();
    final currentCashier = await getCashierPassword();
    if (!context.mounted) return;

    final adminCtrl = TextEditingController(text: currentAdmin);
    final cashierCtrl = TextEditingController(text: currentCashier);

    await showDialog<void>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Row(
            children: [
              Icon(Icons.admin_panel_settings, color: AppConstants.primaryBlue),
              SizedBox(width: 8),
              Text('إدارة كلمات المرور والصلاحيات'),
            ],
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'اترك الحقل فارغاً لإلغاء القفل بكلمة مرور لهذا الدور.',
                  style: TextStyle(fontSize: 12.5, color: Colors.black54),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: adminCtrl,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'كلمة مرور المدير المحاسبي',
                    prefixIcon: Icon(Icons.security),
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: cashierCtrl,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'كلمة مرور الكاشير (اختياري)',
                    prefixIcon: Icon(Icons.point_of_sale),
                    border: OutlineInputBorder(),
                  ),
                ),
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
                await savePasswords(
                  adminPassword: adminCtrl.text,
                  cashierPassword: cashierCtrl.text,
                );
                if (ctx.mounted) Navigator.of(ctx).pop();
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('تم حفظ كلمات مرور الصلاحيات بنجاح'),
                      backgroundColor: AppConstants.successGreen,
                    ),
                  );
                }
              },
              child: const Text('حفظ التغييرات'),
            ),
          ],
        ),
      ),
    );
  }
}
