import 'package:flutter/material.dart';
import 'main.dart';

class RoleManager {
  /// true = وضع الكاشير (العامل - صلاحيات مبيعات فقط)
  /// false = وضع المدير (صاحب المحل - تحكم كامل)
  static final ValueNotifier<bool> isCashierMode = ValueNotifier<bool>(false);

  static const String _defaultPin = '1234';

  /// تحميل حالة الوضع المحفوظة عند تشغيل النظام
  static Future<void> loadRoleState() async {
    final settings = await DatabaseHelper.instance.getSettingsMap();
    final locked = (settings['is_cashier_mode'] ?? '0').trim() == '1';
    isCashierMode.value = locked;
  }

  /// تفعيل وضع الكاشير (قفل النظام بضغطة زر قبل تسليم الجهاز للعامل)
  static Future<void> enableCashierMode() async {
    await DatabaseHelper.instance.saveSetting('is_cashier_mode', '1');
    isCashierMode.value = true;
  }

  /// جلب الرقم السري الحالي للمدير
  static Future<String> _getManagerPin() async {
    final settings = await DatabaseHelper.instance.getSettingsMap();
    final saved = (settings['manager_pin'] ?? '').trim();
    return saved.isEmpty ? _defaultPin : saved;
  }

  /// التحقق من الرقم السري للمدير (لإلغاء القفل أو السماح بخصم/تعديل)
  static Future<bool> verifyManagerPin(
    BuildContext context, {
    String title = 'دخول المدير (الرقم السري)',
    bool unlockFullSystem = false,
  }) async {
    final pinCtrl = TextEditingController();
    final savedPin = await _getManagerPin();
    if (!context.mounted) return false;

    String? errorMsg;
    final verified = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            backgroundColor: Colors.white,
            surfaceTintColor: Colors.white,
            title: Row(
              children: [
                const Icon(Icons.lock_outline_rounded, color: Color(0xFF1545B5)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                  ),
                ),
              ],
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: pinCtrl,
                  autofocus: true,
                  obscureText: true,
                  keyboardType: TextInputType.number,
                  onSubmitted: (_) {
                    if (pinCtrl.text.trim() == savedPin) {
                      Navigator.of(ctx).pop(true);
                    } else {
                      setDialogState(() => errorMsg = 'الرقم السري غير صحيح');
                    }
                  },
                  decoration: InputDecoration(
                    labelText: 'أدخل الرقم السري للمدير',
                    hintText: 'الافتراضي: 1234',
                    errorText: errorMsg,
                    isDense: true,
                    border: const OutlineInputBorder(),
                  ),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: const Text('إلغاء'),
              ),
              FilledButton(
                onPressed: () {
                  if (pinCtrl.text.trim() == savedPin) {
                    Navigator.of(ctx).pop(true);
                  } else {
                    setDialogState(() => errorMsg = 'الرقم السري غير صحيح');
                  }
                },
                child: const Text('تأكيد'),
              ),
            ],
          ),
        ),
      ),
    );

    if (verified == true) {
      if (unlockFullSystem) {
        await DatabaseHelper.instance.saveSetting('is_cashier_mode', '0');
        isCashierMode.value = false;
      }
      return true;
    }
    return false;
  }

  /// نافذة تغيير الرقم السري للمدير من الإعدادات
  static Future<void> openChangePinDialog(BuildContext context) async {
    final oldCtrl = TextEditingController();
    final newCtrl = TextEditingController();
    final savedPin = await _getManagerPin();
    if (!context.mounted) return;

    String? errorMsg;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            backgroundColor: Colors.white,
            surfaceTintColor: Colors.white,
            title: const Text(
              'تغيير الرقم السري للمدير (PIN)',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: oldCtrl,
                  obscureText: true,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'الرقم السري الحالي (الافتراضي 1234)',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: newCtrl,
                  obscureText: true,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: 'الرقم السري الجديد (4 أرقام على الأقل)',
                    errorText: errorMsg,
                    isDense: true,
                    border: const OutlineInputBorder(),
                  ),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('إلغاء'),
              ),
              FilledButton(
                onPressed: () async {
                  if (oldCtrl.text.trim() != savedPin) {
                    setDialogState(() => errorMsg = 'الرقم السري الحالي غير صحيح');
                    return;
                  }
                  final nextPin = newCtrl.text.trim();
                  if (nextPin.length < 4) {
                    setDialogState(() => errorMsg = 'أدخل 4 أرقام على الأقل');
                    return;
                  }
                  await DatabaseHelper.instance.saveSetting('manager_pin', nextPin);
                  if (ctx.mounted) Navigator.of(ctx).pop();
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('تم تحديث الرقم السري للمدير بنجاح')),
                    );
                  }
                },
                child: const Text('حفظ الرقم الجديد'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
