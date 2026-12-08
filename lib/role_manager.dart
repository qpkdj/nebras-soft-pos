import 'package:flutter/material.dart';

import 'main.dart';

class RoleManager {
  RoleManager._();

  static final ValueNotifier<bool> isCashierMode = ValueNotifier<bool>(false);
  static const String _defaultAdminPin = '1234';

  static Future<void> loadRoleState() async {
    try {
      final settings = await DatabaseHelper.instance.getSettingsMap();
      final mode = (settings['cashier_mode'] ?? '0').trim();
      final role = (settings['active_role'] ?? 'admin').trim();
      isCashierMode.value = mode == '1' || role == 'cashier';
    } catch (_) {
      isCashierMode.value = false;
    }
  }

  static Future<void> enableCashierMode() async {
    isCashierMode.value = true;
    await DatabaseHelper.instance.saveSetting('cashier_mode', '1');
    await DatabaseHelper.instance.saveSetting('active_role', 'cashier');
  }

  static Future<void> disableCashierMode() async {
    isCashierMode.value = false;
    await DatabaseHelper.instance.saveSetting('cashier_mode', '0');
    await DatabaseHelper.instance.saveSetting('active_role', 'admin');
  }

  static Future<String> getAdminPin() async {
    final settings = await DatabaseHelper.instance.getSettingsMap();
    final savedPin = (settings['manager_pin'] ?? '').trim();
    return savedPin.isEmpty ? _defaultAdminPin : savedPin;
  }

  static Future<bool> verifyManagerPin(
    BuildContext context, {
    String title = 'إدخال الرقم السري للمدير',
  }) async {
    final pinCtrl = TextEditingController();
    final expectedPin = await getAdminPin();
    bool verified = false;
    String? errorText;

    if (!context.mounted) return false;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            backgroundColor: Colors.white,
            surfaceTintColor: Colors.white,
            title: Text(
              title,
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16.5),
            ),
            content: TextField(
              controller: pinCtrl,
              autofocus: true,
              obscureText: true,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: 'الرقم السري (PIN)',
                errorText: errorText,
                border: const OutlineInputBorder(),
              ),
              onSubmitted: (_) {
                if (pinCtrl.text.trim() == expectedPin) {
                  verified = true;
                  Navigator.of(ctx).pop();
                } else {
                  setDialogState(() => errorText = 'الرقم السري غير صحيح');
                }
              },
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('إلغاء'),
              ),
              FilledButton(
                onPressed: () {
                  if (pinCtrl.text.trim() == expectedPin) {
                    verified = true;
                    Navigator.of(ctx).pop();
                  } else {
                    setDialogState(() => errorText = 'الرقم السري غير صحيح');
                  }
                },
                child: const Text('تأكيد'),
              ),
            ],
          ),
        ),
      ),
    );

    return verified;
  }

  static Future<void> openChangePinDialog(BuildContext context) async {
    final currentPinCtrl = TextEditingController();
    final newPinCtrl = TextEditingController();
    final expectedPin = await getAdminPin();
    String? errorText;

    if (!context.mounted) return;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            backgroundColor: Colors.white,
            surfaceTintColor: Colors.white,
            title: const Text(
              'تغيير الرقم السري للمدير',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16.5),
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: currentPinCtrl,
                  obscureText: true,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'الرقم السري الحالي',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: newPinCtrl,
                  obscureText: true,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: 'الرقم السري الجديد (4 أرقام أو أكثر)',
                    errorText: errorText,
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
                  if (currentPinCtrl.text.trim() != expectedPin) {
                    setDialogState(() => errorText = 'الرقم السري الحالي غير صحيح');
                    return;
                  }
                  if (newPinCtrl.text.trim().length < 4) {
                    setDialogState(() => errorText = 'أدخل 4 أرقام على الأقل');
                    return;
                  }
                  await DatabaseHelper.instance.saveSetting(
                    'manager_pin',
                    newPinCtrl.text.trim(),
                  );
                  if (ctx.mounted) Navigator.of(ctx).pop();
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('تم تحديث الرقم السري للمدير بنجاح')),
                    );
                  }
                },
                child: const Text('حفظ'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
