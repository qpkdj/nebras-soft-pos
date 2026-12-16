import 'dart:convert';
import 'dart:io';
import 'package:shared_preferences/shared_preferences.dart';

enum UserRole {
  admin,    // مدير النظام (كامل الصلاحيات)
  cashier,  // كاشير (مبيعات وطباعة فقط - لا يرى الأرباح ولا يعدل الأسعار)
  storekeeper, // أمين مخزن (إضافة وجرد الأصناف فقط)
}

class EnterpriseFeaturesService {
  static const String _kSubType = 'nebras_sub_type';
  static const String _kExpiresAt = 'nebras_sub_expires_at';
  static const String _kActiveRole = 'nebras_active_role';
  static const String _kCashierPin = 'nebras_cashier_pin';
  static const String _kAdminPin = 'nebras_admin_pin';
  static const String _kExchangeSar = 'nebras_rate_sar'; // سعر الصرف مقابل الريال اليمني
  static const String _kExchangeUsd = 'nebras_rate_usd';

  // ===========================================================================
  // 1. إدارة الاشتراك والتحقق من الصلاحية
  // ===========================================================================
  static Future<void> saveSubscriptionInfo({
    required String subscriptionType, // monthly, yearly, lifetime
    String? expiresAtIso,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kSubType, subscriptionType);
    if (expiresAtIso != null && expiresAtIso.isNotEmpty) {
      await prefs.setString(_kExpiresAt, expiresAtIso);
    } else {
      await prefs.remove(_kExpiresAt);
    }
  }

  /// التحقق هل الاشتراك ساري المفعول وكم يوماً متبقياً
  static Future> getSubscriptionStatus() async {
    final prefs = await SharedPreferences.getInstance();
    final type = prefs.getString(_kSubType) ?? 'lifetime';
    final expStr = prefs.getString(_kExpiresAt);

    if (type == 'lifetime' || expStr == null || expStr.isEmpty) {
      return <String, dynamic>{
        'isValid': true,
        'type': 'مدى الحياة',
        'daysLeft': 9999,
        'isExpiringSoon': false,
      };
    }

    final expDate = DateTime.tryParse(expStr);
    if (expDate == null) {
      return <String, dynamic>{'isValid': true, 'type': type, 'daysLeft': 365, 'isExpiringSoon': false};
    }

    final now = DateTime.now();
    final diffDays = expDate.difference(now).inDays;

    return <String, dynamic>{
      'isValid': expDate.isAfter(now),
      'type': type == 'monthly' ? 'اشتراك شهري' : 'اشتراك سنوي',
      'daysLeft': diffDays < 0 ? 0 : diffDays,
      'isExpiringSoon': diffDays >= 0 && diffDays <= 5,
    };
  }

  // ===========================================================================
  // 2. نظام تعدد العملات وأسعار الصرف (YER / SAR / USD)
  // ===========================================================================
  static Future<void> setExchangeRates({
    required double sarToYer,
    required double usdToYer,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_kExchangeSar, sarToYer);
    await prefs.setDouble(_kExchangeUsd, usdToYer);
  }

  static Future> getExchangeRates() async {
    final prefs = await SharedPreferences.getInstance();
    return <String, double>{
      'YER': 1.0,
      'SAR': prefs.getDouble(_kExchangeSar) ?? 140.0,
      'USD': prefs.getDouble(_kExchangeUsd) ?? 530.0,
    };
  }

  static Future<double> convertAmount({
    required double amountInYer,
    required String targetCurrency, // YER, SAR, USD
  }) async {
    if (targetCurrency == 'YER') return amountInYer;
    final rates = await getExchangeRates();
    final rate = rates[targetCurrency] ?? 1.0;
    if (rate <= 0) return amountInYer;
    return double.parse((amountInYer / rate).toStringAsFixed(2));
  }

  // ===========================================================================
  // 3. صلاحيات الموظفين والكاشير (RBAC)
  // ===========================================================================
  static Future<void> configurePins({
    required String adminPin,
    required String cashierPin,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kAdminPin, adminPin);
    await prefs.setString(_kCashierPin, cashierPin);
  }

  static Future<bool> switchRoleWithPin(UserRole targetRole, String pin) async {
    final prefs = await SharedPreferences.getInstance();
    if (targetRole == UserRole.cashier) {
      await prefs.setString(_kActiveRole, UserRole.cashier.name);
      return true;
    }
    final savedAdminPin = prefs.getString(_kAdminPin) ?? '1234';
    if (pin.trim() == savedAdminPin) {
      await prefs.setString(_kActiveRole, targetRole.name);
      return true;
    }
    return false;
  }

  static Future<UserRole> getCurrentRole() async {
    final prefs = await SharedPreferences.getInstance();
    final r = prefs.getString(_kActiveRole) ?? UserRole.admin.name;
    return UserRole.values.firstWhere(
      (e) => e.name == r,
      orElse: () => UserRole.admin,
    );
  }

  /// التحقق من صلاحية محددة قبل فتح شاشة أو تنفيذ عملية
  static Future<bool> canPerform(String permission) async {
    final role = await getCurrentRole();
    if (role == UserRole.admin) return true;

    if (role == UserRole.cashier) {
      const allowedForCashier = {
        'pos_sell',
        'print_receipt',
        'view_products',
        'add_customer',
      };
      return allowedForCashier.contains(permission);
    }

    if (role == UserRole.storekeeper) {
      const allowedForStore = {
        'view_products',
        'edit_inventory',
        'print_barcode',
      };
      return allowedForStore.contains(permission);
    }
    return false;
  }

  // ===========================================================================
  // 4. فاحص التحديثات التلقائي من GitHub Releases
  // ===========================================================================
  static Future?> checkForAppUpdate({
    required String githubOwner,
    required String githubRepo,
    required String currentVersion,
  }) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      final uri = Uri.parse(
          'https://api.github.com/repos/$githubOwner/$githubRepo/releases/latest');
      final req = await client.getUrl(uri);
      req.headers.set('User-Agent', 'Nebras-SofT-POS');
      final res = await req.close().timeout(const Duration(seconds: 10));
      if (res.statusCode != 200) return null;

      final body = await utf8.decodeStream(res);
      final data = jsonDecode(body) as Map<String, dynamic>;
      final latestTag =
          (data['tag_name']?.toString() ?? '').replaceAll('v', '').trim();

      if (latestTag.isNotEmpty && latestTag != currentVersion.trim()) {
        return <String, dynamic>{
          'hasUpdate': true,
          'latestVersion': latestTag,
          'releaseNotes': data['body']?.toString() ?? 'تحسينات وإصلاحات جديدة',
          'downloadUrl': data['html_url']?.toString() ?? '',
        };
      }
      return <String, dynamic>{'hasUpdate': false};
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }
}
