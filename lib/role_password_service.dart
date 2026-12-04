import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'main.dart';

class RolePasswordService {
  static const String _cashierKey = 'role_pwd_hash_cashier';
  static const String _accountantKey = 'role_pwd_hash_accountant';

  static String _hashPassword(String password) {
    return sha256.convert(utf8.encode(password.trim())).toString();
  }

  static Future<bool> hasPassword(String role) async {
    final settings = await DatabaseHelper.instance.getSettingsMap();
    final key = role == 'accountant' ? _accountantKey : _cashierKey;
    final hash = (settings[key] ?? '').trim();
    return hash.isNotEmpty;
  }

  static Future<void> setPassword({
    required String role,
    required String password,
  }) async {
    final db = await DatabaseHelper.instance.database;
    final key = role == 'accountant' ? _accountantKey : _cashierKey;
    final hashed = password.trim().isEmpty ? '' : _hashPassword(password);

    final existing = await db.query(
      'settings',
      where: 'key = ?',
      whereArgs: [key],
      limit: 1,
    );

    if (existing.isNotEmpty) {
      await db.update(
        'settings',
        {'value': hashed},
        where: 'key = ?',
        whereArgs: [key],
      );
    } else {
      await db.insert('settings', {'key': key, 'value': hashed});
    }
  }

  static Future<bool> verifyPassword({
    required String role,
    required String password,
  }) async {
    final settings = await DatabaseHelper.instance.getSettingsMap();
    final key = role == 'accountant' ? _accountantKey : _cashierKey;
    final savedHash = (settings[key] ?? '').trim();

    // إذا لم يقم المدير بتعيين كلمة مرور لهذا الدور بعد، يُسمح بالدخول مباشرة
    if (savedHash.isEmpty) return true;

    return _hashPassword(password) == savedHash;
  }

  /// نافذة يفتحها المدير لتعيين أو تحديث كلمة مرور الكاشير أو المدير المحاسبي
  static Future<void> showAdminSetPasswordsDialog(BuildContext context) async {
    String selectedRole = 'cashier';
    final pwdController = TextEditingController();
    final confirmController = TextEditingController();
    bool obscure = true;

    await showDialog<void>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setState) {
            return AlertDialog(
              title: const Text('إدارة كلمات مرور الأدوار'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    DropdownButtonFormField<String>(
                      value: selectedRole,
                      decoration: const InputDecoration(
                        labelText: 'اختر الدور',
                        border: OutlineInputBorder(),
                      ),
                      items: const [
                        DropdownMenuItem(
                          value: 'cashier',
                          child: Text('الكاشير'),
                        ),
                        DropdownMenuItem(
                          value: 'accountant',
                          child: Text('المدير المحاسبي'),
                        ),
                      ],
                      onChanged: (val) {
                        if (val != null) {
                          setState(() {
                            selectedRole = val;
                            pwdController.clear();
                            confirmController.clear();
                          });
                        }
                      },
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: pwdController,
                      obscureText: obscure,
                      decoration: InputDecoration(
                        labelText: 'كلمة المرور الجديدة',
                        helperText: 'اتركها فارغة لإلغاء كلمة المرور لهذا الدور',
                        border: const OutlineInputBorder(),
                        suffixIcon: IconButton(
                          icon: Icon(
                            obscure ? Icons.visibility_off : Icons.visibility,
                          ),
                          onPressed: () => setState(() => obscure = !obscure),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: confirmController,
                      obscureText: obscure,
                      decoration: const InputDecoration(
                        labelText: 'تأكيد كلمة المرور',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('إلغاء'),
                ),
                ElevatedButton(
                  onPressed: () async {
                    final p1 = pwdController.text.trim();
                    final p2 = confirmController.text.trim();
                    if (p1 != p2) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('كلمتا المرور غير متطابقتين'),
                        ),
                      );
                      return;
                    }
                    await setPassword(role: selectedRole, password: p1);
                    if (ctx.mounted) Navigator.pop(ctx);
                    if (context.mounted) {
                      final roleLabel = selectedRole == 'accountant'
                          ? 'المدير المحاسبي'
                          : 'الكاشير';
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            p1.isEmpty
                                ? 'تم إلغاء كلمة مرور $roleLabel'
                                : 'تم حفظ كلمة مرور $roleLabel بنجاح',
                          ),
                        ),
                      );
                    }
                  },
                  child: const Text('حفظ'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  /// نافذة التحقق من كلمة المرور عند الدخول إلى وضع الكاشير أو المدير المحاسبي
  static Future<bool> promptRoleLogin(
    BuildContext context, {
    required String role,
    required String roleTitle,
  }) async {
    final exists = await hasPassword(role);
    if (!exists) return true;

    final controller = TextEditingController();
    bool obscure = true;
    bool verified = false;

    if (!context.mounted) return false;

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setState) {
            return AlertDialog(
              title: Text('دخول $roleTitle'),
              content: TextField(
                controller: controller,
                obscureText: obscure,
                autofocus: true,
                decoration: InputDecoration(
                  labelText: 'أدخل كلمة المرور',
                  border: const OutlineInputBorder(),
                  suffixIcon: IconButton(
                    icon: Icon(
                      obscure ? Icons.visibility_off : Icons.visibility,
                    ),
                    onPressed: () => setState(() => obscure = !obscure),
                  ),
                ),
                onSubmitted: (_) async {
                  final ok = await verifyPassword(
                    role: role,
                    password: controller.text,
                  );
                  if (ok) {
                    verified = true;
                    if (ctx.mounted) Navigator.pop(ctx);
                  } else if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('كلمة المرور غير صحيحة')),
                    );
                  }
                },
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('إلغاء'),
                ),
                ElevatedButton(
                  onPressed: () async {
                    final ok = await verifyPassword(
                      role: role,
                      password: controller.text,
                    );
                    if (ok) {
                      verified = true;
                      if (ctx.mounted) Navigator.pop(ctx);
                    } else if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('كلمة المرور غير صحيحة')),
                      );
                    }
                  },
                  child: const Text('دخول'),
                ),
              ],
            );
          },
        );
      },
    );

    return verified;
  }
}
