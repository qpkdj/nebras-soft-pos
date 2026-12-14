import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'core/constants/app_constants.dart';

class RoleManager {
  RoleManager._();

  /// true = وضع الكاشير (صلاحيات محدودة)
  /// false = وضع المدير المحاسبي (صلاحيات كاملة)
  static final ValueNotifier<bool> isCashierMode = ValueNotifier<bool>(false);

  static Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    isCashierMode.value = prefs.getBool(AppConstants.prefIsCashierMode) ?? false;
  }

  static Future<void> setCashierMode(bool enabled) async {
    isCashierMode.value = enabled;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(AppConstants.prefIsCashierMode, enabled);
  }

  static Future<void> switchToCashier() => setCashierMode(true);

  static Future<void> switchToAdmin() => setCashierMode(false);
}
