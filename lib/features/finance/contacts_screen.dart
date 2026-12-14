import 'dart:async';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/accounting/services/accounting_engine.dart';
import '../../core/constants/app_constants.dart';
import '../../core/database/database_helper.dart';
import '../../core/hardware/thermal_print_service.dart';
import '../../supabase_sync.dart';

class ContactsScreen extends StatefulWidget {
  const ContactsScreen({super.key});

  @override
  State<ContactsScreen> createState() => _ContactsScreenState();
}

class _ContactsScreenState extends State<ContactsScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  final TextEditingController _searchCtrl = TextEditingController();

  List> _customers = [];
  List> _suppliers = [];
  bool _loading = true;
  String _currency = 'ريال';
  String _storeName = AppConstants.developerName;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _tabController.addListener(() {
      if (mounted) setState(() {});
    });
    _loadContacts();
  }

  Future<void> _loadContacts() async {
    setState(() => _loading = true);
    final settings = await DatabaseHelper.instance.getSettingsMap();
    final custs =
        await DatabaseHelper.instance.queryContacts(type: 'customer');
    final supps =
        await DatabaseHelper.instance.queryContacts(type: 'supplier');

    if (!mounted) return;
    setState(() {
      _currency = (settings['currency_symbol'] ?? 'ريال').trim();
      _storeName = (settings['store_name'] ?? AppConstants.developerName).trim();
      _customers = custs;
      _suppliers = supps;
      _loading = false;
    });
  }

  Future<void> _showContactDialog({
    required String type,
    Map<String, dynamic>? existing,
  }) async {
    final isEdit = existing != null;
    final isCustomer = type == 'customer';
    final nameCtrl =
        TextEditingController(text: (existing?['name'] ?? '').toString());
    final phoneCtrl =
        TextEditingController(text: (existing?['phone'] ?? '').toString());
    final addressCtrl =
        TextEditingController(text: (existing?['address'] ?? '').toString());
    final balanceCtrl = TextEditingController(
      text: isEdit
          ? ((existing['balance'] as num?)?.toDouble() ?? 0.0).toString()
          : '0',
    );

    await showDialog<void>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text(
            isEdit
                ? 'تعديل بيانات ${isCustomer ? 'العميل' : 'المورد'}'
                : 'إضافة ${isCustomer ? 'عميل' : 'مورد'} جديد',
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  autofocus: true,
                  decoration: InputDecoration(
                    labelText: 'اسم ${isCustomer ? 'العميل' : 'المورد'} *',
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: phoneCtrl,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                    labelText: 'رقم الهاتف / واتساب',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: addressCtrl,
                  decoration: const InputDecoration(
                    labelText: 'العنوان',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: balanceCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    labelText: isCustomer
                        ? 'الرصيد الافتتاحي (عليه لنا - $_currency)'
                        : 'الرصيد الافتتاحي (له علينا - $_currency)',
                    border: const OutlineInputBorder(),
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
                final name = nameCtrl.text.trim();
                if (name.isEmpty) return;

                final data = <String, dynamic>{
                  'name': name,
                  'phone': phoneCtrl.text.trim(),
                  'address': addressCtrl.text.trim(),
                  'type': type,
                  'balance': double.tryParse(balanceCtrl.text.trim()) ?? 0.0,
                };

                if (isEdit) {
                  await DatabaseHelper.instance
                      .updateContact(existing['id'] as int, data);
                } else {
                  await DatabaseHelper.instance.insertContact(data);
                }

                unawaited(SupabaseSyncService.pushContactsSnapshot());
                if (ctx.mounted) Navigator.of(ctx).pop();
                await _loadContacts();
              },
              child: const Text('حفظ'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showPaymentDialog(Map<String, dynamic> contact) async {
    final isCustomer = contact['type'] == 'customer';
    final contactId = contact['id'] as int;
    final contactName = (contact['name'] ?? '').toString();
    final currentBal = (contact['balance'] as num?)?.toDouble() ?? 0.0;

    final amountCtrl = TextEditingController(
      text: currentBal > 0 ? currentBal.toStringAsFixed(0) : '',
    );
    final notesCtrl = TextEditingController();
    String channel = 'cash';

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: Text(
              isCustomer
                  ? 'سند قبض من عميل: $contactName'
                  : 'سند صرف لمورد: $contactName',
              style: const TextStyle(fontSize: 16),
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'الرصيد الحالي: ${currentBal.toStringAsFixed(2)} $_currency',
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      color: AppConstants.primaryBlue,
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: amountCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    autofocus: true,
                    decoration: InputDecoration(
                      labelText: 'المبلغ المدفوع ($_currency) *',
                      border: const OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    value: channel,
                    decoration: const InputDecoration(
                      labelText: 'طريقة الدفع',
                      border: OutlineInputBorder(),
                    ),
                    items: const [
                      DropdownMenuItem(value: 'cash', child: Text('نقدي (كاش)')),
                      DropdownMenuItem(
                          value: 'wallet', child: Text('محفظة إلكترونية')),
                    ],
                    onChanged: (v) {
                      if (v != null) setDialogState(() => channel = v);
                    },
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: notesCtrl,
                    decoration: const InputDecoration(
                      labelText: 'البيان / ملاحظات',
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
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: AppConstants.successGreen,
                ),
                onPressed: () async {
                  final amt = double.tryParse(amountCtrl.text.trim()) ?? 0.0;
                  if (amt <= 0) return;

                  await AccountingEngine.instance.createAndPostVoucher(
                    type: isCustomer ? 'receipt' : 'payment',
                    partyName: contactName,
                    partyType: isCustomer ? 'customer' : 'supplier',
                    partyId: contactId,
                    amount: amt,
                    paymentChannel: channel,
                    notes: notesCtrl.text.trim(),
                  );

                  unawaited(SupabaseSyncService.pushContactsSnapshot());
                  unawaited(SupabaseSyncService.pushCashTransactionsSnapshot());

                  final newBal = currentBal - amt;
                  if (ctx.mounted) Navigator.of(ctx).pop();
                  await _loadContacts();

                  if (!mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        'تم تسجيل السند بنجاح — الرصيد المتبقي: ${newBal.toStringAsFixed(2)} $_currency',
                      ),
                      backgroundColor: AppConstants.successGreen,
                      action: SnackBarAction(
                        label: 'طباعة',
                        textColor: Colors.white,
                        onPressed: () {
                          ThermalPrintService.printVoucher(
                            title: isCustomer ? 'سند قبض عميل' : 'سند صرف لمورد',
                            partyLabel: isCustomer ? 'العميل' : 'المورد',
                            partyName: contactName,
                            amount: amt,
                            remainingBalance: newBal,
                            notes: notesCtrl.text.trim(),
                          );
                        },
                      ),
                    ),
                  );
                },
                icon: const Icon(Icons.check_circle_outline),
                label: const Text('اعتماد السند'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _sendWhatsAppReminder(Map<String, dynamic> customer) async {
    final name = (customer['name'] ?? '').toString();
    final rawPhone =
        (customer['phone'] ?? '').toString().replaceAll(RegExp(r'[^0-9]'), '');
    final bal = (customer['balance'] as num?)?.toDouble() ?? 0.0;

    if (rawPhone.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('لا يوجد رقم هاتف مسجل لهذا العميل')),
      );
      return;
    }

    final fullPhone = rawPhone.startsWith('967') ? rawPhone : '967$rawPhone';
    final msg =
        'السلام عليكم أخي $name، نذكركم بلطف بأن الرصيد المتبقي عليكم لدى $_storeName هو ${bal.toStringAsFixed(2)} $_currency. شكراً لتعاملكم معنا.';
    final uri =
        Uri.parse('https://wa.me/$fullPhone?text=${Uri.encodeComponent(msg)}');
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  @override
  void dispose() {
    _tabController.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isCustomerTab = _tabController.index == 0;
    final activeList = isCustomerTab ? _customers : _suppliers;
    final q = _searchCtrl.text.trim().toLowerCase();
    final filtered = activeList.where((c) {
      if (q.isEmpty) return true;
      final name = (c['name'] ?? '').toString().toLowerCase();
      final phone = (c['phone'] ?? '').toString().toLowerCase();
      return name.contains(q) || phone.contains(q);
    }).toList();

    final totalDebt = activeList.fold<double>(
      0.0,
      (sum, c) {
        final b = (c['balance'] as num?)?.toDouble() ?? 0.0;
        return b > 0 ? sum + b : sum;
      },
    );

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: AppConstants.surfaceBg,
        appBar: AppBar(
          title: const Text('العملاء والموردون'),
          backgroundColor: const Color(0xFF7C3AED),
          foregroundColor: Colors.white,
          bottom: TabBar(
            controller: _tabController,
            indicatorColor: Colors.white,
            labelColor: Colors.white,
            unselectedLabelColor: Colors.white70,
            tabs: [
              Tab(text: 'العملاء (${_customers.length})'),
              Tab(text: 'الموردون (${_suppliers.length})'),
            ],
          ),
        ),
        floatingActionButton: FloatingActionButton.extended(
          backgroundColor: const Color(0xFF7C3AED),
          foregroundColor: Colors.white,
          onPressed: () => _showContactDialog(
            type: isCustomerTab ? 'customer' : 'supplier',
          ),
          icon: const Icon(Icons.person_add_alt_1),
          label: Text(isCustomerTab ? 'إضافة عميل' : 'إضافة مورد'),
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : Column(
                children: [
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 10),
                    color: Colors.white,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          isCustomerTab
                              ? 'إجمالي ديون العملاء لنا:'
                              : 'إجمالي مستحقات الموردين:',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        Text(
                          '${totalDebt.toStringAsFixed(2)} $_currency',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 15.5,
                            color: isCustomerTab
                                ? AppConstants.primaryBlue
                                : AppConstants.dangerRed,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: TextField(
                      controller: _searchCtrl,
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(
                        hintText: 'ابحث بالاسم أو رقم الهاتف...',
                        prefixIcon: const Icon(Icons.search),
                        filled: true,
                        fillColor: Colors.white,
                        isDense: true,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: filtered.isEmpty
                        ? Center(
                            child: Text(
                              isCustomerTab
                                  ? 'لا يوجد عملاء مسجلون'
                                  : 'لا يوجد موردون مسجلون',
                            ),
                          )
                        : ListView.builder(
                            padding: const EdgeInsets.fromLTRB(12, 0, 12, 85),
                            itemCount: filtered.length,
                            itemBuilder: (_, idx) {
                              final item = filtered[idx];
                              final bal =
                                  (item['balance'] as num?)?.toDouble() ?? 0.0;
                              final phone = (item['phone'] ?? '').toString();

                              return Card(
                                margin: const EdgeInsets.only(bottom: 8),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: ListTile(
                                  onTap: () => _showContactDialog(
                                    type: item['type'].toString(),
                                    existing: item,
                                  ),
                                  leading: CircleAvatar(
                                    backgroundColor: const Color(0xFF7C3AED)
                                        .withValues(alpha: 0.12),
                                    child: const Icon(Icons.person_outline,
                                        color: Color(0xFF7C3AED)),
                                  ),
                                  title: Text(
                                    (item['name'] ?? '').toString(),
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 14,
                                    ),
                                  ),
                                  subtitle: Text(
                                    '${phone.isEmpty ? 'بدون رقم' : phone} | الرصيد: ${bal.toStringAsFixed(2)} $_currency',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: bal > 0
                                          ? AppConstants.dangerRed
                                          : Colors.black54,
                                      fontWeight: bal > 0
                                          ? FontWeight.w600
                                          : FontWeight.normal,
                                    ),
                                  ),
                                  trailing: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      if (isCustomerTab && bal > 0)
                                        IconButton(
                                          tooltip: 'تذكير واتساب',
                                          icon: const Icon(Icons.chat_outlined,
                                              color: AppConstants.successGreen),
                                          onPressed: () =>
                                              _sendWhatsAppReminder(item),
                                        ),
                                      FilledButton.tonal(
                                        onPressed: () =>
                                            _showPaymentDialog(item),
                                        child: Text(
                                          isCustomerTab ? 'تحصيل' : 'سداد',
                                          style: const TextStyle(fontSize: 12),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                  ),
                ],
              ),
      ),
    );
  }
}
