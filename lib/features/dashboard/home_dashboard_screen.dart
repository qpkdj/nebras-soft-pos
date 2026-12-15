import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:sqflite/sqflite.dart';

import '../../core/constants/app_constants.dart';
import '../../core/database/database_helper.dart';
import '../../core/database/sector_and_activation_db.dart';
import '../../core/database/sector_inventory_service.dart';
import '../../core/sync/distributor_activation_service.dart';
import '../../supabase_sync.dart';
import '../admin/admin_licensing_panel_screen.dart';
import '../inventory/inventory_screen.dart';
import '../pos/pos_screen.dart';

class HomeDashboardScreen extends StatefulWidget {
  const HomeDashboardScreen({super.key});

  @override
  State<HomeDashboardScreen> createState() => _HomeDashboardScreenState();
}

class _HomeDashboardScreenState extends State<HomeDashboardScreen> {
  bool _isLoading = true;
  bool _isSyncing = false;

  BusinessSector _activeSector = BusinessSector.retail;
  String _ownerName = 'نبراس SofT';
  String _activationRole = 'client'; // client أو distributor
  String _agentName = '';
  String _agentAccountNo = '';
  String _agentCode = '';
  String _deviceHwid = '';
  bool _isVerifiedOnline = false;

  int _pendingSyncCount = 0;
  int _totalProducts = 0;
  int _lowStockCount = 0;
  int _expiryAlertsCount = 0;
  double _todaySales = 0.0;

  @override
  void initState() {
    super.initState();
    _loadDashboardData();
  }

  Future<void> _loadDashboardData() async {
    setState(() => _isLoading = true);

    try {
      await SectorAndActivationDb.ensureTablesInitialized();
      final db = await DatabaseHelper.instance.database;

      // 1. جلب بيانات الترخيص والوكيل والنشاط من جدول settings
      final settingsRows = await db.query('settings');
      final settingsMap = <String, String>{};
      for (final row in settingsRows) {
        final k = row['key']?.toString() ?? '';
        final v = row['value']?.toString() ?? '';
        if (k.isNotEmpty) settingsMap[k] = v;
      }

      final sector = BusinessSectorExt.fromCode(
        settingsMap['active_sector'] ?? 'retail',
      );
      final hwid = settingsMap['device_hwid'] ??
          await SectorAndActivationDb.getDeviceHardwareId();

      // 2. فحص العمليات المعلقة في طابور المزامنة sync_queue
      final pendingTasks = await SectorAndActivationDb.getPendingSyncTasks();

      // 3. إحصائيات المخزون وتنبيهات الصلاحية والنواقص
      final products =
          await SectorInventoryService.getProductsWithSectorAttributes();
      int lowStock = 0;
      int expiryAlerts = 0;

      for (final p in products) {
        final qty = double.tryParse(
                (p['quantity'] ?? p['stock'] ?? p['qty'] ?? 0).toString()) ??
            0.0;
        final attrs =
            (p['sector_attributes'] as Map<String, dynamic>?) ?? {};
        final minAlert =
            double.tryParse(attrs['min_stock_alert']?.toString() ?? '') ?? 5.0;

        if (qty <= minAlert) lowStock++;

        final expStatus = SectorInventoryService.checkExpiryStatus(attrs);
        if (expStatus == 'expired' || expStatus == 'near_expiry') {
          expiryAlerts++;
        }
      }

      // 4. إجمالي مبيعات اليوم (متوافق مع مختلف أسماء الأعمدة في جدول invoices)
      double todayTotal = 0.0;
      try {
        final info = await db.rawQuery('PRAGMA table_info(invoices)');
        final cols = info.map((e) => e['name'].toString()).toSet();
        final amountCol = cols.contains('total_amount')
            ? 'total_amount'
            : (cols.contains('total') ? 'total' : null);

        if (amountCol != null) {
          final todayPrefix =
              DateTime.now().toIso8601String().substring(0, 10);
          final res = cols.contains('created_at')
              ? await db.rawQuery(
                  "SELECT SUM(IFNULL($amountCol, 0)) AS s FROM invoices WHERE created_at LIKE ?",
                  ['$todayPrefix%'],
                )
              : await db.rawQuery(
                  "SELECT SUM(IFNULL($amountCol, 0)) AS s FROM invoices",
                );
          if (res.isNotEmpty && res.first['s'] != null) {
            todayTotal = double.tryParse(res.first['s'].toString()) ?? 0.0;
          }
        }
      } catch (_) {}

      if (mounted) {
        setState(() {
          _activeSector = sector;
          _ownerName = settingsMap['registered_owner_name'] ?? 'نبراس SofT';
          _activationRole = settingsMap['activation_role'] ?? 'client';
          _agentName = settingsMap['activated_by_agent_name'] ?? '';
          _agentAccountNo = settingsMap['activated_agent_account_no'] ?? '';
          _agentCode = settingsMap['activated_agent_code'] ?? '';
          _deviceHwid = hwid;
          _isVerifiedOnline =
              settingsMap['activation_verified_online'] == 'true';
          _pendingSyncCount = pendingTasks.length;
          _totalProducts = products.length;
          _lowStockCount = lowStock;
          _expiryAlertsCount = expiryAlerts;
          _todaySales = todayTotal;
          _isLoading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _syncEverythingNow() async {
    if (_isSyncing) return;
    setState(() => _isSyncing = true);

    try {
      await DistributorActivationService.processPendingSyncQueue();
      await SupabaseSyncService.syncNow();
      await _loadDashboardData();

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('تمت المزامنة السحابية وتحديث حالة التفعيل بنجاح'),
            backgroundColor: Colors.green,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('تعذر الاتصال بالإنترنت حالياً: $e'),
            backgroundColor: Colors.orange.shade800,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isSyncing = false);
    }
  }

  void _openAdminPanel() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => const AdminLicensingPanelScreen(),
      ),
    ).then((_) => _loadDashboardData());
  }

  Future<void> _showSwitchSectorDialog() async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('تخصيص النظام حسب النشاط التجاري'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: BusinessSector.values.map((sector) {
              final isSelected = sector == _activeSector;
              return ListTile(
                leading: Icon(
                  isSelected
                      ? Icons.radio_button_checked
                      : Icons.radio_button_off,
                  color: AppConstants.primaryBlue,
                ),
                title: Text(
                  sector.arabicTitle,
                  style: TextStyle(
                    fontWeight:
                        isSelected ? FontWeight.bold : FontWeight.normal,
                  ),
                ),
                onTap: () async {
                  await SectorAndActivationDb.applySectorConfiguration(sector);
                  if (ctx.mounted) Navigator.pop(ctx);
                  await _loadDashboardData();
                },
              );
            }).toList(),
          ),
        ),
      ),
    );
  }

  void _showLicenseDetailsSheet() {
    final deepLink = DistributorActivationService.buildDeepLink(_agentCode);
    showModalBottomSheet<void>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.verified_user_rounded,
                      color: AppConstants.primaryBlue, size: 28),
                  const SizedBox(width: 10),
                  const Text(
                    'بيانات الترخيص والوكيل المعتمد',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                ],
              ),
              const Divider(height: 20),
              _infoRow('اسم المنشأة / الحساب:', _ownerName),
              _infoRow('نوع الحساب:',
                  _activationRole == 'distributor' ? 'وكيل / موزع معتمد' : 'مستخدم (عميل)'),
              _infoRow('النشاط المفعل:', _activeSector.arabicTitle),
              if (_agentName.isNotEmpty)
                _infoRow('الوكيل المسؤول:', _agentName),
              if (_agentAccountNo.isNotEmpty)
                _infoRow('رقم حساب الوكيل:', _agentAccountNo),
              if (_agentCode.isNotEmpty) _infoRow('كود الموزع:', _agentCode),
              _infoRow('معرّف الجهاز (HWID):', _deviceHwid),
              _infoRow(
                'حالة التوثيق السحابي:',
                _isVerifiedOnline
                    ? 'موثق أونلاين في Supabase'
                    : 'بانتظار المزامنة (sync_queue: $_pendingSyncCount)',
              ),
              if (_activationRole == 'distributor' &&
                  _agentCode.isNotEmpty) ...[
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.teal.shade700,
                      foregroundColor: Colors.white,
                    ),
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: deepLink));
                      Navigator.pop(ctx);
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                            content:
                                Text('تم نسخ رابط التفعيل المباشر لعملائك')),
                      );
                    },
                    icon: const Icon(Icons.copy),
                    label: const Text('نسخ رابط التفعيل المباشر للعملاء'),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _infoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$label ',
            style: const TextStyle(
                fontWeight: FontWeight.bold, color: Colors.black87),
          ),
          Expanded(
            child: SelectableText(
              value,
              style: const TextStyle(color: Colors.black54),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: AppConstants.surfaceBg,
        appBar: AppBar(
          backgroundColor: AppConstants.primaryBlue,
          foregroundColor: Colors.white,
          // الضغط المطوّل على اسم النظام يفتح لوحة تحكم الإدارة والتراخيص
          title: GestureDetector(
            onLongPress: _openAdminPanel,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  AppConstants.appName,
                  style: const TextStyle(
                      fontWeight: FontWeight.bold, fontSize: 18),
                ),
                Text(
                  _activeSector.arabicTitle,
                  style: const TextStyle(fontSize: 12, color: Colors.white70),
                ),
              ],
            ),
          ),
          actions: [
            IconButton(
              icon: _isSyncing
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: Colors.white),
                    )
                  : Badge(
                      isLabelVisible: _pendingSyncCount > 0,
                      label: Text('$_pendingSyncCount'),
                      child: const Icon(Icons.cloud_sync_rounded),
                    ),
              tooltip: 'مزامنة السحابة وطابور الانتظار',
              onPressed: _syncEverythingNow,
            ),
            IconButton(
              icon: const Icon(Icons.verified_user_outlined),
              tooltip: 'بيانات الترخيص والوكيل',
              onPressed: _showLicenseDetailsSheet,
            ),
          ],
        ),
        body: _isLoading
            ? const Center(child: CircularProgressIndicator())
            : RefreshIndicator(
                onRefresh: _loadDashboardData,
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    _buildWelcomeAndAgentBanner(),
                    const SizedBox(height: 14),
                    _buildKpiGrid(),
                    const SizedBox(height: 18),
                    const Text(
                      'الأقسام والعمليات الرئيسية',
                      style:
                          TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 10),
                    _buildNavigationGrid(context),
                  ],
                ),
              ),
      ),
    );
  }

  Widget _buildWelcomeAndAgentBanner() {
    final isDistributor = _activationRole == 'distributor';
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            AppConstants.primaryBlue,
            AppConstants.primaryBlue.withValues(alpha: 0.85),
          ],
        ),
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(
            color: AppConstants.primaryBlue.withValues(alpha: 0.25),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 24,
                backgroundColor: Colors.white24,
                child: Icon(
                  isDistributor ? Icons.badge_rounded : Icons.store_rounded,
                  color: Colors.white,
                  size: 28,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'مرحباً، $_ownerName',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 17,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      isDistributor
                          ? 'وكيل معتمد | رقم الحساب: $_agentAccountNo'
                          : (_agentName.isNotEmpty
                              ? 'مفعّل عبر الوكيل: $_agentName'
                              : 'نسخة مرخصة - ${_activeSector.arabicTitle}'),
                      style:
                          const TextStyle(color: Colors.white70, fontSize: 12),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (isDistributor && _agentCode.isNotEmpty) ...[
            const Divider(color: Colors.white24, height: 22),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'كود التفعيل لعملائك: $_agentCode',
                    style: const TextStyle(
                      color: Colors.amberAccent,
                      fontWeight: FontWeight.bold,
                      fontFamily: 'monospace',
                    ),
                  ),
                ),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: AppConstants.primaryBlue,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  ),
                  onPressed: () {
                    final link =
                        DistributorActivationService.buildDeepLink(_agentCode);
                    Clipboard.setData(ClipboardData(text: link));
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                          content: Text('تم نسخ رابط التفعيل المباشر')),
                    );
                  },
                  icon: const Icon(Icons.copy, size: 16),
                  label: const Text('نسخ الرابط',
                      style: TextStyle(fontWeight: FontWeight.bold)),
                ),
              ],
            ),
          ],
          if (_pendingSyncCount > 0) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.amber.shade700,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  const Icon(Icons.sync_problem, color: Colors.white, size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'يوجد $_pendingSyncCount طلب تفعيل في انتظار الإنترنت (sync_queue)',
                      style: const TextStyle(color: Colors.white, fontSize: 12),
                    ),
                  ),
                  TextButton(
                    onPressed: _syncEverythingNow,
                    child: const Text('مزامنة الآن',
                        style: TextStyle(
                            color: Colors.white, fontWeight: FontWeight.bold)),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildKpiGrid() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= 700;
        final cards = [
          _kpiCard(
            title: 'مبيعات اليوم',
            value: _todaySales.toStringAsFixed(2),
            icon: Icons.point_of_sale_rounded,
            color: Colors.green.shade700,
          ),
          _kpiCard(
            title: 'إجمالي الأصناف',
            value: '$_totalProducts',
            icon: Icons.inventory_2_rounded,
            color: AppConstants.primaryBlue,
          ),
          _kpiCard(
            title: 'نواقص المخزون',
            value: '$_lowStockCount',
            icon: Icons.warning_amber_rounded,
            color: Colors.orange.shade800,
          ),
          if (_activeSector == BusinessSector.medical)
            _kpiCard(
              title: 'تنبيهات الصلاحية',
              value: '$_expiryAlertsCount',
              icon: Icons.event_busy_rounded,
              color: Colors.red.shade700,
            ),
        ];

        if (isWide) {
          return Row(
            children: cards
                .map((c) => Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: c,
                      ),
                    ))
                .toList(),
          );
        }

        return GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          crossAxisSpacing: 10,
          mainAxisSpacing: 10,
          childAspectRatio: 1.85,
          children: cards,
        );
      },
    );
  }

  Widget _kpiCard({
    required String title,
    required String value,
    required IconData icon,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.2)),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: color, size: 24),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  value,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: color,
                  ),
                ),
                Text(
                  title,
                  style: const TextStyle(fontSize: 12, color: Colors.black87),
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildNavigationGrid(BuildContext context) {
    final width = MediaQuery.of(context).size.width;
    final crossAxisCount = width >= 900 ? 4 : (width >= 600 ? 3 : 2);

    final actions = [
      _DashboardMenuItem(
        title: 'نقطة البيع (POS)',
        subtitle: 'إصدار فواتير وبيع سريع',
        icon: Icons.point_of_sale_rounded,
        color: Colors.green.shade700,
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const PosScreen()),
        ).then((_) => _loadDashboardData()),
      ),
      _DashboardMenuItem(
        title: 'المخزون والأصناف',
        subtitle: 'إدارة المنتجات وحقول النشاط',
        icon: Icons.inventory_2_rounded,
        color: AppConstants.primaryBlue,
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const InventoryScreen()),
        ).then((_) => _loadDashboardData()),
      ),
      _DashboardMenuItem(
        title: 'تخصيص النشاط',
        subtitle: _activeSector.arabicTitle,
        icon: Icons.category_rounded,
        color: Colors.teal.shade700,
        onTap: _showSwitchSectorDialog,
      ),
      _DashboardMenuItem(
        title: 'بيانات الترخيص',
        subtitle: 'الوكيل ومعرّف الجهاز',
        icon: Icons.verified_user_rounded,
        color: Colors.indigo,
        onTap: _showLicenseDetailsSheet,
      ),
      _DashboardMenuItem(
        title: 'مزامنة السحابة',
        subtitle: 'Supabase و sync_queue',
        icon: Icons.cloud_sync_rounded,
        color: Colors.deepOrange,
        onTap: _syncEverythingNow,
      ),
      _DashboardMenuItem(
        title: 'إدارة التراخيص',
        subtitle: 'سيريالات الوكلاء (للمالك)',
        icon: Icons.admin_panel_settings_rounded,
        color: Colors.blueGrey.shade800,
        onTap: _openAdminPanel,
      ),
    ];

    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: actions.length,
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: crossAxisCount,
        crossAxisSpacing: 12,
        mainAxisSpacing: 12,
        childAspectRatio: 1.25,
      ),
      itemBuilder: (context, index) {
        final item = actions[index];
        return InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: item.onTap,
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Colors.grey.shade200),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.03),
                  blurRadius: 6,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                CircleAvatar(
                  radius: 24,
                  backgroundColor: item.color.withValues(alpha: 0.12),
                  child: Icon(item.icon, color: item.color, size: 26),
                ),
                const SizedBox(height: 10),
                Text(
                  item.title,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  item.subtitle,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11, color: Colors.grey),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _DashboardMenuItem {
  final String title;
  final String subtitle;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  _DashboardMenuItem({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.color,
    required this.onTap,
  });
}
