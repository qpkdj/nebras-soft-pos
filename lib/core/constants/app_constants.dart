import 'package:flutter/material.dart';

class AppConstants {
  AppConstants._();

  static const String appName = 'النظام المحاسبي - نبراس SofT';
  static const String appVersion = '2.5.0';
  static const String developerName = 'نبراس SofT';
  static const String supportPhone = '735114406';

  // الألوان الأساسية للهوية البصرية
  static const Color primaryBlue = Color(0xFF1545B5);
  static const Color accentTeal = Color(0xFF0D9488);
  static const Color surfaceBg = Color(0xFFF3F4F6);
  static const Color darkText = Color(0xFF1F2937);
  static const Color dangerRed = Color(0xFFDC2626);
  static const Color successGreen = Color(0xFF16A34A);
  static const Color warningAmber = Color(0xFFD97706);

  // مفاتيح التخزين المحلي
  static const String prefIsCashierMode = 'role_is_cashier_mode';
  static const String prefAdminPassword = 'role_admin_password';
  static const String prefCashierPassword = 'role_cashier_password';
}
