// =============================================================================
// ملف lib/core/navigation/erp_routes.dart — توجيه شاشات السندات والتقارير المحاسبية
// =============================================================================

import 'package:flutter/material.dart';

class ErpRoutes {
  ErpRoutes._();

  static const String vouchers = '/erp/vouchers';
  static const String reports = '/erp/reports';
  static const String journal = '/erp/journal';
  static const String ledger = '/erp/ledger';
  static const String trialBalance = '/erp/trial-balance';

  /// فتح شاشة السندات المالية (سندات القبض والصرف والقيود)
  static Future<void> openVouchers(BuildContext context) async {
    if (!context.mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.75,
          maxChildSize: 0.92,
          builder: (_, scrollCtrl) => Padding(
            padding: const EdgeInsets.all(16),
            child: ListView(
              controller: scrollCtrl,
              children: [
                Row(
                  children: [
                    const Icon(Icons.request_quote_rounded, color: Color(0xFF0F766E), size: 24),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        'السندات المالية والقيود',
                        style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(ctx).pop(),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
                const Divider(),
                const SizedBox(height: 8),
                const Text(
                  'اختر نوع السند أو اربط شاشة السندات الخاصة بك هنا:',
                  style: TextStyle(color: Color(0xFF6B7280), fontSize: 13.5),
                ),
                const SizedBox(height: 14),
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.arrow_downward_rounded, color: Color(0xFF16A34A)),
                    title: const Text('سند قبض (تحصيل)', style: TextStyle(fontWeight: FontWeight.bold)),
                    subtitle: const Text('تسجيل مقبوضات العملاء أو الإيرادات'),
                    trailing: const Icon(Icons.chevron_left),
                    onTap: () => Navigator.of(ctx).pop(),
                  ),
                ),
                const SizedBox(height: 8),
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.arrow_upward_rounded, color: Color(0xFFDC2626)),
                    title: const Text('سند صرف (دفع)', style: TextStyle(fontWeight: FontWeight.bold)),
                    subtitle: const Text('تسجيل مدفوعات الموردين أو المصروفات'),
                    trailing: const Icon(Icons.chevron_left),
                    onTap: () => Navigator.of(ctx).pop(),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// فتح شاشة التقارير المحاسبية (كشف الحساب وميزان المراجعة)
  static Future<void> openReports(BuildContext context) async {
    if (!context.mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.75,
          maxChildSize: 0.92,
          builder: (_, scrollCtrl) => Padding(
            padding: const EdgeInsets.all(16),
            child: ListView(
              controller: scrollCtrl,
              children: [
                Row(
                  children: [
                    const Icon(Icons.account_balance_wallet_rounded, color: Color(0xFF1D4ED8), size: 24),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        'التقارير المحاسبية',
                        style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(ctx).pop(),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
                const Divider(),
                const SizedBox(height: 8),
                const Text(
                  'التقارير المحاسبية المتاحة (يمكن ربطها بشاشاتك المحاسبية المباشرة):',
                  style: TextStyle(color: Color(0xFF6B7280), fontSize: 13.5),
                ),
                const SizedBox(height: 14),
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.receipt_long_outlined, color: Color(0xFF1D4ED8)),
                    title: const Text('كشف حساب تفصيلي', style: TextStyle(fontWeight: FontWeight.bold)),
                    subtitle: const Text('حركات الحسابات والعملاء والموردين'),
                    trailing: const Icon(Icons.chevron_left),
                    onTap: () => Navigator.of(ctx).pop(),
                  ),
                ),
                const SizedBox(height: 8),
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.balance_outlined, color: Color(0xFF0F766E)),
                    title: const Text('ميزان المراجعة', style: TextStyle(fontWeight: FontWeight.bold)),
                    subtitle: const Text('أرصدة المدين والدائن والحركة'),
                    trailing: const Icon(Icons.chevron_left),
                    onTap: () => Navigator.of(ctx).pop(),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
