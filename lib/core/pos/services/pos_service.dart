import 'dart:convert';
import 'package:sqflite/sqflite.dart';

import '../../../db_helper.dart';
import '../../accounting/models/accounting_models.dart';
import '../../accounting/services/accounting_service.dart';
import '../models/pos_models.dart';

class PosService {
  PosService._();
  static final PosService instance = PosService._();

  Future<Database> get _db => DbHelper.instance.database;

  /// استخراج السعر المناسب حسب مستوى التسعير مع بديل آمن
  double resolvePriceByTier({
    required Map<String, dynamic> itemRow,
    required PriceTier tier,
    bool useUnitPrices = false,
  }) {
    final p1 = ((useUnitPrices
                ? (itemRow['unit_sale_price'] ?? itemRow['sale_price'])
                : itemRow['sale_price']) ??
            0.0) as num;
    final p2 = ((useUnitPrices
                ? (itemRow['unit_sale_price_2'] ?? itemRow['sale_price_2'])
                : itemRow['sale_price_2']) ??
            0.0) as num;
    final p3 = ((useUnitPrices
                ? (itemRow['unit_sale_price_3'] ?? itemRow['sale_price_3'])
                : itemRow['sale_price_3']) ??
            0.0) as num;

    switch (tier) {
      case PriceTier.retail:
        return p1.toDouble();
      case PriceTier.halfWholesale:
        return p2 > 0 ? p2.toDouble() : p1.toDouble();
      case PriceTier.wholesale:
        return p3 > 0 ? p3.toDouble() : (p2 > 0 ? p2.toDouble() : p1.toDouble());
    }
  }

  /// التحقق من السعر مقابل التكلفة قبل الإضافة للسلة
  void validateItemPrice({
    required PosCartItem item,
    required bool allowSellBelowCost,
  }) {
    if (item.qty <= 0) {
      throw ArgumentError('الكمية يجب أن تكون أكبر من صفر');
    }
    if (item.unitPrice < 0) {
      throw ArgumentError('سعر البيع لا يمكن أن يكون سالباً');
    }
    if (!allowSellBelowCost && item.isBelowCost) {
      throw StateError(
        'غير مسموح بالبيع بأقل من سعر التكلفة (${item.costPrice}) للصنف: ${item.name}',
      );
    }
  }

  /// تعليق الفاتورة الحالية لاستدعائها لاحقاً
  Future<int> holdInvoice({
    required List<PosCartItem> items,
    String? customerName,
    String? note,
    String currencyCode = 'YER',
  }) async {
    if (items.isEmpty) {
      throw ArgumentError('لا يمكن تعليق فاتورة فارغة');
    }
    final db = await _db;
    final total = items.fold<double>(0.0, (sum, e) => sum + e.lineTotal);
    final payload = jsonEncode(items.map((e) => e.toMap()).toList());

    return await db.insert('held_sales', {
      'customer_name': customerName?.trim(),
      'note': note?.trim(),
      'currency_code': currencyCode.toUpperCase(),
      'total': total,
      'items_json': payload,
      'created_at': DateTime.now().toIso8601String(),
    });
  }

  /// جلب قائمة الفواتير المعلقة
  Future<List>> getHeldInvoices() async {
    final db = await _db;
    return await db.query('held_sales', orderBy: 'id DESC');
  }

  /// استعادة فاتورة معلقة وحذفها من قائمة الانتظار
  Future<List<PosCartItem>> resumeHeldInvoice(int heldId) async {
    final db = await _db;
    final rows = await db.query(
      'held_sales',
      where: 'id = ?',
      whereArgs: [heldId],
      limit: 1,
    );
    if (rows.isEmpty) return [];

    final rawJson = (rows.first['items_json'] ?? '[]').toString();
    final decoded = jsonDecode(rawJson) as List<dynamic>;
    await db.delete('held_sales', where: 'id = ?', whereArgs: [heldId]);

    return decoded
        .map((e) => PosCartItem.fromMap(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  /// اعتماد فاتورة نقطة البيع مع دعم الدفع المختلط (نقدي + حوالة/شبكة + آجل)
  Future<int> checkoutWithSplitPayment({
    required List<PosCartItem> items,
    required SplitPaymentInput payment,
    String currencyCode = 'YER',
    double exchangeRate = 1.0,
    double discount = 0.0,
    bool allowSellBelowCost = false,
  }) async {
    if (items.isEmpty) {
      throw ArgumentError('السلة فارغة');
    }

    for (final item in items) {
      validateItemPrice(item: item, allowSellBelowCost: allowSellBelowCost);
    }

    final subTotal = items.fold<double>(0.0, (sum, e) => sum + e.lineTotal);
    final netTotal = subTotal - discount;
    if (netTotal <= 0) {
      throw ArgumentError('صافي الفاتورة يجب أن يكون أكبر من صفر');
    }

    if ((payment.totalPaidAndCredit - netTotal).abs() > 0.01) {
      throw StateError(
        'مجموع المدفوع والآجل (${payment.totalPaidAndCredit}) لا يطابق صافي الفاتورة ($netTotal)',
      );
    }

    final db = await _db;
    final safeRate = exchangeRate <= 0 ? 1.0 : exchangeRate;
    final totalBase = netTotal * safeRate;
    final cleanCurrency = currencyCode.toUpperCase().trim();

    return await db.transaction((txn) async {
      final saleId = await txn.insert('sales', {
        'total': netTotal,
        'currency_code': cleanCurrency,
        'exchange_rate': safeRate,
        'total_base': totalBase,
        'created_at': DateTime.now().toIso8601String(),
      });

      final serialAffectedProductIds = <int>{};
      double totalCost = 0.0;

      for (final item in items) {
        final safeFactor = item.conversionFactor <= 0 ? 1.0 : item.conversionFactor;
        final baseQty = item.qty * safeFactor;
        totalCost += item.lineCost;

        if (item.isSerial && (item.barcode?.isNotEmpty ?? false)) {
          await txn.update(
            'product_barcodes',
            {'is_sold': 1},
            where: 'barcode = ? AND serial_index IS NOT NULL',
            whereArgs: [item.barcode],
          );
          serialAffectedProductIds.add(item.productId);
        } else {
          await txn.rawUpdate(
            'UPDATE products SET quantity = CAST(MAX(0.0, quantity - ?) AS INTEGER) WHERE id = ?',
            [baseQty, item.productId],
          );
        }
      }

      for (final pid in serialAffectedProductIds) {
        final remRows = await txn.rawQuery('''
          SELECT COUNT(*) AS rem
          FROM product_barcodes
          WHERE product_id = ? AND serial_index IS NOT NULL AND is_sold = 0
        ''', [pid]);
        final rem = int.tryParse((remRows.first['rem'] ?? 0).toString()) ?? 0;
        await txn.update(
          'products',
          {'quantity': rem},
          where: 'id = ?',
          whereArgs: [pid],
        );
      }

      // بناء سطور القيد المحاسبي المركب للدفع المختلط
      final journalLines = <JournalLineModel>[];

      if (payment.cashAmount > 0) {
        final cashAccId = payment.cashAccountId ?? await _accountIdByCode(txn, '1101');
        journalLines.add(JournalLineModel(
          accountId: cashAccId,
          debit: payment.cashAmount,
          note: 'تحصيل نقدي - فاتورة #$saleId',
        ));
      }

      if (payment.transferAmount > 0) {
        final bankAccId = payment.bankAccountId ?? await _accountIdByCode(txn, '1101');
        journalLines.add(JournalLineModel(
          accountId: bankAccId,
          debit: payment.transferAmount,
          note: 'تحصيل حوالة/شبكة - فاتورة #$saleId',
        ));
      }

      if (payment.creditAmount > 0) {
        final custAccId = payment.customerAccountId ?? await _accountIdByCode(txn, '1103');
        journalLines.add(JournalLineModel(
          accountId: custAccId,
          debit: payment.creditAmount,
          note: 'مبيعات آجلة - فاتورة #$saleId',
        ));
      }

      final revenueAccId = await _accountIdByCode(txn, '4101');
      journalLines.add(JournalLineModel(
        accountId: revenueAccId,
        credit: netTotal,
        note: 'إيراد فاتورة مبيعات #$saleId',
      ));

      await AccountingService.instance.postJournalEntry(
        txn,
        lines: journalLines,
        description: 'قيد مبيعات POS رقم #$saleId',
        currencyCode: cleanCurrency,
        exchangeRate: safeRate,
        referenceType: 'pos_sale',
        referenceId: saleId,
        prefix: 'POS',
      );

      if (totalCost > 0) {
        final cogsAccId = await _accountIdByCode(txn, '5101');
        final invAccId = await _accountIdByCode(txn, '1102');
        await AccountingService.instance.postJournalEntry(
          txn,
          lines: [
            JournalLineModel(
              accountId: cogsAccId,
              debit: totalCost,
              note: 'تكلفة مبيعات POS #$saleId',
            ),
            JournalLineModel(
              accountId: invAccId,
              credit: totalCost,
              note: 'صرف مخزون POS #$saleId',
            ),
          ],
          description: 'قيد تكلفة المخزون لفاتورة POS #$saleId',
          currencyCode: cleanCurrency,
          exchangeRate: safeRate,
          referenceType: 'pos_sale_cogs',
          referenceId: saleId,
          prefix: 'COGS',
        );
      }

      return saleId;
    });
  }

  Future<int> _accountIdByCode(DatabaseExecutor exec, String code) async {
    final rows = await exec.query(
      'accounts',
      columns: ['id'],
      where: 'code = ?',
      whereArgs: [code],
      limit: 1,
    );
    if (rows.isEmpty || rows.first['id'] == null) {
      throw StateError('الحساب المحاسبي برمز ($code) غير موجود');
    }
    return rows.first['id'] as int;
  }
}
