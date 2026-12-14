import 'package:flutter/material.dart';

import '../../features/finance/cashbox_screen.dart';
import '../../features/finance/contacts_screen.dart';
import '../../features/finance/vouchers_and_reports_screens.dart';
import '../../features/inventory/barcode_label_printer_screen.dart';
import '../../features/inventory/inventory_screen.dart';
import '../../features/pos/invoices_history_screen.dart';
import '../../features/pos/pos_screen.dart';
import '../../features/pos/purchases_screen.dart';
import '../../features/settings/backup_and_settings_screen.dart';

class ErpRoutes {
  ErpRoutes._();

  static Future<T?> _push<T>(BuildContext context, Widget page) {
    return Navigator.of(context).push<T>(
      MaterialPageRoute(builder: (_) => page),
    );
  }

  static Future<void> openPos(BuildContext context) =>
      _push<void>(context, const PosScreen());

  static Future<void> openPurchases(BuildContext context) =>
      _push<void>(context, const PurchasesScreen());

  static Future<void> openInvoicesHistory(BuildContext context) =>
      _push<void>(context, const InvoicesHistoryScreen());

  static Future<void> openInventory(
    BuildContext context, {
    bool openAddDialogOnStart = false,
  }) =>
      _push<void>(
        context,
        InventoryScreen(openAddDialogOnStart: openAddDialogOnStart),
      );

  static Future<void> openBarcodePrinter(BuildContext context) =>
      _push<void>(context, const BarcodeLabelPrinterScreen());

  static Future<void> openContacts(BuildContext context) =>
      _push<void>(context, const ContactsScreen());

  static Future<void> openCashbox(BuildContext context) =>
      _push<void>(context, const CashboxScreen());

  static Future<void> openVouchers(BuildContext context) =>
      _push<void>(context, const VouchersScreen());

  static Future<void> openReports(BuildContext context) =>
      _push<void>(context, const ReportsScreen());

  static Future<void> openSettings(BuildContext context) =>
      _push<void>(context, const BackupAndSettingsScreen());
}
