import 'package:flutter/material.dart';

import '../../core/constants/app_constants.dart';
import '../../core/database/database_helper.dart';
import '../../core/hardware/thermal_print_service.dart';
import '../../role_manager.dart';

class InvoicesHistoryScreen extends StatefulWidget {
  const InvoicesHistoryScreen({super.key});

  @override
  State<InvoicesHistoryScreen> createState() => _InvoicesHistoryScreenState();
}

class _InvoicesHistoryScreenState extends State<InvoicesHistoryScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  List> _invoices = [];
  String _filterType = 'all'; // all, sale, purchase
  bool _loading = true;
  String _currency = 'ريال';

  @override
  void initState() {
    super.initState();
    _loadInvoices();
  }

  Future<void> _loadInvoices() async {
    setState(() => _loading = true);
    final settings = await DatabaseHelper.instance.getSettingsMap();
    final isCashier = RoleManager.isCashierMode.value;
    final effectiveType = isCashier
        ? 'sale'
        : (_filterType == 'all' ? null : _filterType);

    final list = await DatabaseHelper.instance.queryInvoices(
      type: effectiveType,
      limit: 300,
    );

    if (!mounted) return;
    setState(() {
      _currency = (settings['currency_symbol'] ?? 'ريال').trim();
      _invoices = list;
      _loading = false;
    });
  }

  Future<void> _showInvoiceDetails(int invoiceId) async {
    final data = await DatabaseHelper.instance.getInvoiceWithItems(invoiceId);
    if (data == null || !mounted) return;

    final inv = data['invoice'] as Map<String, dynamic>;
    final items = (data['items'] as List).cast>();
    final isSale = inv['type'] == 'sale';

    await showDialog<void>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text(
            '${isSale ? 'فاتورة مبيعات' : 'فاتورة مشتريات'} #${inv['invoice_number']}',
            style: const TextStyle(fontSize: 16),
          ),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('${isSale ? 'العميل' : 'المورد'}: ${inv['contact_name']}'),
                  Text(
                    'التاريخ: ${(inv['created_at'] ?? '').toString().replaceFirst('T', ' ').split('.').first}',
                  ),
                  const Divider(),
                  ...items.map((it) => Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Text(
                                '${it['product_name']} (×${it['quantity']})',
                                style: const TextStyle(fontSize: 13),
                              ),
                            ),
                            Text(
                              '${((it['total'] as num?)?.toDouble() ?? 0.0).toStringAsFixed(1)} $_currency',
                              style: const TextStyle(fontWeight: FontWeight.bold),
                            ),
                          ],
                        ),
                      )),
                  const Divider(),
                  Text(
                    'الإجمالي: ${((inv['total'] as num?)?.toDouble() ?? 0.0).toStringAsFixed(2)} $_currency',
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 15,
                      color: AppConstants.primaryBlue,
                    ),
                  ),
                  Text(
                    'المدفوع: ${((inv['paid'] as num?)?.toDouble() ?? 0.0).toStringAsFixed(2)} | المتبقي: ${((inv['remaining'] as num?)?.toDouble() ?? 0.0).toStringAsFixed(2)}',
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('إغلاق'),
            ),
            FilledButton.icon(
              onPressed: () {
                Navigator.of(ctx).pop();
                ThermalPrintService.printInvoiceById(invoiceId);
              },
              icon: const Icon(Icons.print_outlined),
              label: const Text('طباعة حرارية'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isCashier = RoleManager.isCashierMode.value;
    final q = _searchCtrl.text.trim().toLowerCase();
    final filtered = _invoices.where((inv) {
      if (q.isEmpty) return true;
      final numStr = (inv['invoice_number'] ?? '').toString().toLowerCase();
      final nameStr = (inv['contact_name'] ?? '').toString().toLowerCase();
      return numStr.contains(q) || nameStr.contains(q);
    }).toList();

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: AppConstants.surfaceBg,
        appBar: AppBar(
          title: const Text('سجل الفواتير'),
          backgroundColor: const Color(0xFF4F46E5),
          foregroundColor: Colors.white,
        ),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                children: [
                  TextField(
                    controller: _searchCtrl,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      hintText: 'ابحث برقم الفاتورة أو اسم العميل / المورد...',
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
                  if (!isCashier) ...[
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        ChoiceChip(
                          label: const Text('الكل'),
                          selected: _filterType == 'all',
                          onSelected: (_) {
                            _filterType = 'all';
                            _loadInvoices();
                          },
                        ),
                        const SizedBox(width: 8),
                        ChoiceChip(
                          label: const Text('المبيعات'),
                          selected: _filterType == 'sale',
                          onSelected: (_) {
                            _filterType = 'sale';
                            _loadInvoices();
                          },
                        ),
                        const SizedBox(width: 8),
                        ChoiceChip(
                          label: const Text('المشتريات'),
                          selected: _filterType == 'purchase',
                          onSelected: (_) {
                            _filterType = 'purchase';
                            _loadInvoices();
                          },
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : filtered.isEmpty
                      ? const Center(child: Text('لا توجد فواتير مسجلة'))
                      : ListView.builder(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          itemCount: filtered.length,
                          itemBuilder: (_, idx) {
                            final inv = filtered[idx];
                            final id = inv['id'] as int;
                            final isSale = inv['type'] == 'sale';
                            final total =
                                (inv['total'] as num?)?.toDouble() ?? 0.0;
                            final rem =
                                (inv['remaining'] as num?)?.toDouble() ?? 0.0;

                            return Card(
                              margin: const EdgeInsets.only(bottom: 8),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: ListTile(
                                onTap: () => _showInvoiceDetails(id),
                                leading: CircleAvatar(
                                  backgroundColor: isSale
                                      ? AppConstants.primaryBlue
                                          .withValues(alpha: 0.12)
                                      : const Color(0xFF0369A1)
                                          .withValues(alpha: 0.12),
                                  child: Icon(
                                    isSale
                                        ? Icons.arrow_upward_rounded
                                        : Icons.arrow_downward_rounded,
                                    color: isSale
                                        ? AppConstants.primaryBlue
                                        : const Color(0xFF0369A1),
                                  ),
                                ),
                                title: Text(
                                  '${inv['invoice_number']} — ${inv['contact_name']}',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 13.5,
                                  ),
                                ),
                                subtitle: Text(
                                  'الإجمالي: ${total.toStringAsFixed(1)} $_currency'
                                  '${rem > 0 ? ' | متبقي: ${rem.toStringAsFixed(1)}' : ''}',
                                  style: const TextStyle(fontSize: 12),
                                ),
                                trailing: IconButton(
                                  tooltip: 'طباعة الفاتورة',
                                  icon: const Icon(Icons.print_outlined,
                                      color: AppConstants.primaryBlue),
                                  onPressed: () =>
                                      ThermalPrintService.printInvoiceById(id),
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
