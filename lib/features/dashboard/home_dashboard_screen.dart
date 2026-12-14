import 'package:flutter/material.dart';

import '../../core/constants/app_constants.dart';
import '../../core/database/database_helper.dart';
import '../../core/hardware/barcode_scanner_screen.dart';
import '../../core/navigation/erp_routes.dart';
import '../../role_manager.dart';
import '../../role_password_service.dart';
import '../../supabase_sync.dart';

class HomeDashboardScreen extends StatefulWidget {
  const HomeDashboardScreen({super.key});

  @override
  State<HomeDashboardScreen> createState() => _HomeDashboardScreenState();
}

class _HomeDashboardScreenState extends State<HomeDashboardScreen> {
  bool _loading = true;
  String _storeName = AppConstants.developerName;
  String _currency = 'ريال';
  int _lowStockCount = 0;

  Map<String, double> _todaySummary = {};
  Map<String, double> _overallSummary = {};

  @override
  void initState() {
    super.initState();
    _loadDashboardData();
  }

  Future<void> _loadDashboardData() async {
    setState(() => _loading = true);
    try {
      final settings = await DatabaseHelper.instance.getSettingsMap();
      final todayPrefix = DateTime.now().toIso8601String().split('T').first;
      final todaySum = await DatabaseHelper.instance
          .getFinancialSummary(datePrefix: todayPrefix);
      final overallSum = await DatabaseHelper.instance.getFinancialSummary();
      final products = await DatabaseHelper.instance.queryAllProducts();

      final lowCount = products.where((p) {
        final stock = (p['stock_quantity'] as num?)?.toDouble() ?? 0.0;
        final minStock = (p['min_stock'] as num?)?.toDouble() ?? 2.0;
        return stock <= minStock;
      }).length;

      if (!mounted) return;
      setState(() {
        _storeName = (settings['store_name'] ?? AppConstants.developerName).trim();
        _currency = (settings['currency_symbol'] ?? 'ريال').trim();
        _todaySummary = todaySum;
        _overallSummary = overallSum;
        _lowStockCount = lowCount;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  Future<void> _openAndRefresh(Future<void> Function(BuildContext) routeFn) async {
    await routeFn(context);
    if (mounted) {
      await _loadDashboardData();
    }
  }

  Future<void> _quickPriceCheckByBarcode() async {
    final code = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => const BarcodeScannerScreen(title: 'فحص سعر منتج بالباركود'),
      ),
    );
    if (code == null || code.trim().isEmpty || !mounted) return;

    final product = await DatabaseHelper.instance.findProductByBarcode(code.trim());
    if (!mounted) return;

    if (product == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('لم يتم العثور على منتج بالباركود: $code')),
      );
      return;
    }

    final sale = (product['sale_price'] as num?)?.toDouble() ?? 0.0;
    final wholesale = (product['wholesale_price'] as num?)?.toDouble() ?? 0.0;
    final stock = (product['stock_quantity'] as num?)?.toDouble() ?? 0.0;

    await showDialog<void>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text((product['name'] ?? '').toString()),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('الباركود: ${product['barcode'] ?? '-'}'),
              const SizedBox(height: 8),
              Text(
                'سعر البيع: ${sale.toStringAsFixed(2)} $_currency',
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.bold,
                  color: AppConstants.primaryBlue,
                ),
              ),
              if (wholesale > 0)
                Text('سعر الجملة: ${wholesale.toStringAsFixed(2)} $_currency'),
              const SizedBox(height: 6),
              Text('الكمية المتوفرة بالمخزن: ${stock.toInt()}'),
            ],
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('إغلاق'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: RoleManager.isCashierMode,
      builder: (context, isCashier, _) {
        return Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            backgroundColor: AppConstants.surfaceBg,
            appBar: AppBar(
              backgroundColor: AppConstants.primaryBlue,
              foregroundColor: Colors.white,
              elevation: 0,
              title: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _storeName,
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 17,
                    ),
                  ),
                  Text(
                    isCashier ? 'وضع الكاشير السريع' : 'لوحة الإدارة والمحاسبة',
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: Color(0xFFDBEAFE),
                    ),
                  ),
                ],
              ),
              actions: [
                if (!isCashier)
                  IconButton(
                    tooltip: 'مزامنة سحابية الآن',
                    icon: const Icon(Icons.cloud_sync_rounded),
                    onPressed: () async {
                      final ok = await SupabaseSyncService.syncNow();
                      if (!mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            ok
                                ? 'تمت المزامنة السحابية بنجاح'
                                : SupabaseSyncService.lastSyncStatus.value,
                          ),
                        ),
                      );
                    },
                  ),
                IconButton(
                  tooltip: 'تحديث البيانات',
                  icon: const Icon(Icons.refresh_rounded),
                  onPressed: _loadDashboardData,
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: isCashier
                          ? AppConstants.warningAmber
                          : Colors.white24,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                    ),
                    onPressed: () async {
                      if (isCashier) {
                        await RolePasswordService.requestAdminUnlock(context);
                      } else {
                        await RoleManager.switchToCashier();
                      }
                    },
                    icon: Icon(
                      isCashier ? Icons.lock_open_rounded : Icons.point_of_sale,
                      size: 18,
                    ),
                    label: Text(
                      isCashier ? 'وضع المدير' : 'وضع الكاشير',
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                ),
              ],
            ),
            body: _loading
                ? const Center(child: CircularProgressIndicator())
                : RefreshIndicator(
                    onRefresh: _loadDashboardData,
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final isWide = constraints.maxWidth >= 820;
                        return SingleChildScrollView(
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: const EdgeInsets.all(16),
                          child: Center(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 1200),
                              child: isCashier
                                  ? _buildCashierView(isWide)
                                  : _buildAdminView(isWide),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
          ),
        );
      },
    );
  }

  // ===========================================================================
  // واجهة الكاشير المبسطة والآمنة
  // ===========================================================================
  Widget _buildCashierView(bool isWide) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [AppConstants.primaryBlue, AppConstants.accentTeal],
              begin: Alignment.topRight,
              end: Alignment.bottomLeft,
            ),
            borderRadius: BorderRadius.circular(18),
          ),
          child: const Row(
            children: [
              Icon(Icons.point_of_sale_rounded, color: Colors.white, size: 40),
              SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'أهلاً بك في شاشة الكاشير',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    SizedBox(height: 4),
                    Text(
                      'ابدأ البيع المباشر، امسح الباركود، أو استعرض فواتير اليوم.',
                      style: TextStyle(color: Color(0xFFE0F2FE), fontSize: 13),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        GridView.count(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          crossAxisCount: isWide ? 3 : 1,
          mainAxisSpacing: 14,
          crossAxisSpacing: 14,
          childAspectRatio: isWide ? 1.5 : 2.7,
          children: [
            _buildModuleCard(
              title: 'نقطة البيع (POS)',
              subtitle: 'إصدار فواتير مبيعات وطباعة الإيصالات',
              icon: Icons.shopping_cart_checkout_rounded,
              color: AppConstants.primaryBlue,
              onTap: () => _openAndRefresh(ErpRoutes.openPos),
            ),
            _buildModuleCard(
              title: 'فحص سعر بالباركود',
              subtitle: 'كشف السعر والكمية بالكاميرا أو القارئ',
              icon: Icons.qr_code_scanner_rounded,
              color: AppConstants.accentTeal,
              onTap: _quickPriceCheckByBarcode,
            ),
            _buildModuleCard(
              title: 'سجل الفواتير',
              subtitle: 'استعراض وإعادة طباعة الفواتير السابقة',
              icon: Icons.receipt_long_rounded,
              color: const Color(0xFF4F46E5),
              onTap: () => _openAndRefresh(ErpRoutes.openInvoicesHistory),
            ),
          ],
        ),
      ],
    );
  }

  // ===========================================================================
  // واجهة المدير المحاسبي الشاملة
  // ===========================================================================
  Widget _buildAdminView(bool isWide) {
    final todaySales = _todaySummary['salesTotal'] ?? 0.0;
    final todayProfit = _todaySummary['netProfit'] ?? 0.0;
    final cashBal = _overallSummary['cashBalance'] ?? 0.0;
    final walletBal = _overallSummary['walletBalance'] ?? 0.0;
    final custDebt = _overallSummary['customersDebt'] ?? 0.0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // شريط حالة المزامنة السحابية
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0xFFE5E7EB)),
          ),
          child: Row(
            children: [
              const Icon(Icons.cloud_done_outlined,
                  color: AppConstants.accentTeal, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: ValueListenableBuilder<String>(
                  valueListenable: SupabaseSyncService.lastSyncStatus,
                  builder: (_, status, __) => Text(
                    'حالة السحابة: $status',
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: AppConstants.darkText,
                    ),
                  ),
                ),
              ),
              TextButton.icon(
                onPressed: () async {
                  await SupabaseSyncService.syncNow();
                },
                icon: const Icon(Icons.sync, size: 17),
                label: const Text('مزامنة', style: TextStyle(fontSize: 12)),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // بطاقات المؤشرات المالية الحية (KPIs)
        GridView.count(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          crossAxisCount: isWide ? 3 : 2,
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          childAspectRatio: isWide ? 2.4 : 1.75,
          children: [
            _buildKpiCard(
              title: 'مبيعات اليوم',
              value: '${todaySales.toStringAsFixed(1)} $_currency',
              icon: Icons.point_of_sale,
              color: AppConstants.primaryBlue,
            ),
            _buildKpiCard(
              title: 'صافي ربح اليوم',
              value: '${todayProfit.toStringAsFixed(1)} $_currency',
              icon: Icons.trending_up_rounded,
              color: todayProfit >= 0
                  ? AppConstants.successGreen
                  : AppConstants.dangerRed,
            ),
            _buildKpiCard(
              title: 'رصيد الصندوق (كاش)',
              value: '${cashBal.toStringAsFixed(1)} $_currency',
              icon: Icons.account_balance_wallet_outlined,
              color: const Color(0xFF0284C7),
            ),
            _buildKpiCard(
              title: 'رصيد المحافظ الإلكترونية',
              value: '${walletBal.toStringAsFixed(1)} $_currency',
              icon: Icons.qr_code_2_rounded,
              color: AppConstants.accentTeal,
            ),
            _buildKpiCard(
              title: 'ديون العملاء لنا',
              value: '${custDebt.toStringAsFixed(1)} $_currency',
              icon: Icons.people_alt_outlined,
              color: const Color(0xFF7C3AED),
            ),
            _buildKpiCard(
              title: 'تنبيه نواقص المخزون',
              value: '$_lowStockCount صنف',
              icon: Icons.warning_amber_rounded,
              color: _lowStockCount > 0
                  ? AppConstants.warningAmber
                  : AppConstants.successGreen,
            ),
          ],
        ),
        const SizedBox(height: 18),

        const Text(
          'الأقسام والوحدات المحاسبية',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.bold,
            color: AppConstants.darkText,
          ),
        ),
        const SizedBox(height: 10),

        // شبكة وحدات النظام المحاسبي ونقاط البيع
        GridView.count(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          crossAxisCount: isWide ? 4 : 2,
          mainAxisSpacing: 12,
          crossAxisSpacing: 12,
          childAspectRatio: isWide ? 1.35 : 1.18,
          children: [
            _buildModuleCard(
              title: 'نقطة البيع (POS)',
              subtitle: 'كاش، آجل، محافظ وطباعة',
              icon: Icons.shopping_cart_checkout_rounded,
              color: AppConstants.primaryBlue,
              onTap: () => _openAndRefresh(ErpRoutes.openPos),
            ),
            _buildModuleCard(
              title: 'المشتريات والتوريد',
              subtitle: 'فواتير الشراء وتحديث التكلفة',
              icon: Icons.local_shipping_outlined,
              color: const Color(0xFF0369A1),
              onTap: () => _openAndRefresh(ErpRoutes.openPurchases),
            ),
            _buildModuleCard(
              title: 'إدارة المخزون',
              subtitle: 'الأصناف، الجرد والأسعار',
              icon: Icons.inventory_2_outlined,
              color: AppConstants.accentTeal,
              badge: _lowStockCount > 0 ? '$_lowStockCount' : null,
              onTap: () => _openAndRefresh(ErpRoutes.openInventory),
            ),
            _buildModuleCard(
              title: 'ملصقات الباركود',
              subtitle: 'تصميم وطباعة الباركود',
              icon: Icons.qr_code_rounded,
              color: const Color(0xFF334155),
              onTap: () => _openAndRefresh(ErpRoutes.openBarcodePrinter),
            ),
            _buildModuleCard(
              title: 'سجل الفواتير',
              subtitle: 'المبيعات والمشتريات السابقة',
              icon: Icons.receipt_long_outlined,
              color: const Color(0xFF4F46E5),
              onTap: () => _openAndRefresh(ErpRoutes.openInvoicesHistory),
            ),
            _buildModuleCard(
              title: 'العملاء والموردون',
              subtitle: 'كشوف الحسابات والتحصيل',
              icon: Icons.groups_outlined,
              color: const Color(0xFF7C3AED),
              onTap: () => _openAndRefresh(ErpRoutes.openContacts),
            ),
            _buildModuleCard(
              title: 'الصندوق والمصروفات',
              subtitle: 'حركات الكاش والمحافظ',
              icon: Icons.payments_outlined,
              color: AppConstants.successGreen,
              onTap: () => _openAndRefresh(ErpRoutes.openCashbox),
            ),
            _buildModuleCard(
              title: 'السندات المالية',
              subtitle: 'سندات القبض والصرف والقيود',
              icon: Icons.request_quote_outlined,
              color: const Color(0xFFB45309),
              onTap: () => _openAndRefresh(ErpRoutes.openVouchers),
            ),
            _buildModuleCard(
              title: 'التقارير المحاسبية',
              subtitle: 'ميزان المراجعة والأرباح',
              icon: Icons.bar_chart_rounded,
              color: const Color(0xFFBE123C),
              onTap: () => _openAndRefresh(ErpRoutes.openReports),
            ),
            _buildModuleCard(
              title: 'الإعدادات والنسخ',
              subtitle: 'النسخ الاحتياطي، السحابة والصلاحيات',
              icon: Icons.settings_outlined,
              color: const Color(0xFF475569),
              onTap: () => _openAndRefresh(ErpRoutes.openSettings),
            ),
          ],
        ),
        const SizedBox(height: 70),
      ],
    );
  }

  Widget _buildKpiCard({
    required String title,
    required String value,
    required IconData icon,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0A000000),
            blurRadius: 6,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: color, size: 22),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: Colors.black54,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: color,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildModuleCard({
    required String title,
    required String subtitle,
    required IconData icon,
    required Color color,
    required VoidCallback onTap,
    String? badge,
  }) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      elevation: 1,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(icon, color: color, size: 25),
                  ),
                  if (badge != null)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: AppConstants.dangerRed,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        badge,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                ],
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                      color: AppConstants.darkText,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    subtitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: Colors.black54,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
