import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'main.dart';
import 'role_manager.dart';

class SupabaseSyncService {
  static const String _supabaseUrl = 'https://udognrypdragwmydhmzn.supabase.co';
  static const String _publishableKey =
      'sb_publishable_PEdJTNOK3EwUvFarWqlzBg_JG42WIbC';

  static final ValueNotifier<bool> isSyncing = ValueNotifier<bool>(false);
  static final ValueNotifier<String> lastSyncStatus =
      ValueNotifier<String>('لم تتم المزامنة بعد');

  static Future<String> _getStoreKey() async {
    final settings = await DatabaseHelper.instance.getSettingsMap();
    final customKey = (settings['sync_store_key'] ?? '').trim();
    if (customKey.isNotEmpty) return customKey;
    final serial = (settings['activation_serial'] ?? '').trim();
    if (serial.isNotEmpty) return serial;
    final devId = (settings['device_hardware_id'] ?? '').trim();
    return devId.isNotEmpty ? devId : 'default_store';
  }

  static Future<String> _getDeviceId() async {
    final settings = await DatabaseHelper.instance.getSettingsMap();
    return (settings['device_hardware_id'] ?? Platform.localHostname).trim();
  }

  static Future<bool> _postJson({
    required String path,
    required Object body,
    String prefer = 'return=minimal',
  }) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      final uri = Uri.parse('$_supabaseUrl/rest/v1/$path');
      final req = await client.postUrl(uri);
      req.headers.set(
        HttpHeaders.contentTypeHeader,
        'application/json; charset=utf-8',
      );
      req.headers.set('apikey', _publishableKey);
      req.headers.set('Authorization', 'Bearer $_publishableKey');
      req.headers.set('Prefer', prefer);
      req.add(utf8.encode(jsonEncode(body)));

      final res = await req.close().timeout(const Duration(seconds: 12));
      await res.drain<void>();
      return res.statusCode >= 200 && res.statusCode < 300;
    } catch (_) {
      return false;
    } finally {
      client.close(force: true);
    }
  }

  static Future<List<dynamic>?> _getJson(String queryPath) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      final uri = Uri.parse('$_supabaseUrl/rest/v1/$queryPath');
      final req = await client.getUrl(uri);
      req.headers.set('apikey', _publishableKey);
      req.headers.set('Authorization', 'Bearer $_publishableKey');

      final res = await req.close().timeout(const Duration(seconds: 12));
      final text = await res.transform(utf8.decoder).join();
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final decoded = jsonDecode(text);
        if (decoded is List<dynamic>) return decoded;
      }
      return null;
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  /// رفع المخزون الحالي بالكامل إلى Supabase
  static Future<bool> pushInventorySnapshot() async {
    final storeKey = await _getStoreKey();
    final products = await DatabaseHelper.instance.queryAllProducts();
    final categories = await DatabaseHelper.instance.queryAllCategories();

    final catMap = <int, String>{};
    for (final c in categories) {
      final id = c['id'] as int?;
      if (id != null) catMap[id] = (c['name'] ?? 'عام').toString();
    }

    final payload = >[];
    for (final p in products) {
      final barcode = (p['barcode'] ?? '').toString().trim();
      final name = (p['name'] ?? '').toString().trim();
      if (name.isEmpty) continue;
      final safeBarcode = barcode.isNotEmpty ? barcode : 'ID-${p['id']}';
      final catId = p['category_id'] as int?;

      payload.add({
        'store_key': storeKey,
        'barcode': safeBarcode,
        'name': name,
        'category_name': catId != null ? (catMap[catId] ?? 'عام') : 'عام',
        'purchase_price': (p['purchase_price'] as num?)?.toDouble() ?? 0.0,
        'sale_price': (p['sale_price'] as num?)?.toDouble() ?? 0.0,
        'wholesale_price': (p['wholesale_price'] as num?)?.toDouble() ?? 0.0,
        'special_price': (p['special_price'] as num?)?.toDouble() ?? 0.0,
        'stock_quantity': (p['stock_quantity'] as num?)?.toDouble() ?? 0.0,
        'min_stock': (p['min_stock'] as num?)?.toDouble() ?? 2.0,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      });
    }

    if (payload.isEmpty) return true;
    return _postJson(
      path: 'sync_products?on_conflict=store_key,barcode',
      body: payload,
      prefer: 'resolution=merge-duplicates,return=minimal',
    );
  }

  /// رفع فاتورة مبيعات محددة (مثلاً مبيعات العامل) + تحديث المخزون المتبقي
  static Future<bool> pushSaleInvoiceById(int invoiceId) async {
    final db = await DatabaseHelper.instance.database;
    final invRows = await db.query(
      'invoices',
      where: 'id = ?',
      whereArgs: [invoiceId],
      limit: 1,
    );
    if (invRows.isEmpty) return false;

    final inv = invRows.first;
    final invNum = (inv['invoice_number'] ?? '').toString().trim();
    if (invNum.isEmpty) return false;

    final items = await DatabaseHelper.instance.queryInvoiceItems(invoiceId);
    final products = await DatabaseHelper.instance.queryAllProducts();
    final prodBarcodeById = <int, String>{};
    for (final p in products) {
      final pid = p['id'] as int?;
      if (pid != null) {
        prodBarcodeById[pid] = (p['barcode'] ?? 'ID-$pid').toString();
      }
    }

    final storeKey = await _getStoreKey();
    final deviceId = await _getDeviceId();
    final isCashier = RoleManager.isCashierMode.value;

    final invoiceOk = await _postJson(
      path: 'sync_sales_invoices?on_conflict=store_key,invoice_number',
      body: {
        'store_key': storeKey,
        'invoice_number': invNum,
        'device_id': deviceId,
        'is_cashier_sale': isCashier,
        'contact_name': (inv['contact_name'] ?? 'عميل نقدي').toString(),
        'subtotal': (inv['subtotal'] as num?)?.toDouble() ?? 0.0,
        'discount': (inv['discount'] as num?)?.toDouble() ?? 0.0,
        'tax': (inv['tax'] as num?)?.toDouble() ?? 0.0,
        'total': (inv['total'] as num?)?.toDouble() ?? 0.0,
        'paid': (inv['paid'] as num?)?.toDouble() ?? 0.0,
        'remaining': (inv['remaining'] as num?)?.toDouble() ?? 0.0,
        'payment_method': (inv['payment_method'] ?? 'cash').toString(),
        'wallet_name': (inv['wallet_name'] ?? '').toString(),
        'wallet_ref': (inv['wallet_ref'] ?? '').toString(),
        'notes': (inv['notes'] ?? '').toString(),
        'created_at': (inv['created_at'] ?? DateTime.now().toUtc().toIso8601String()).toString(),
      },
      prefer: 'resolution=merge-duplicates,return=minimal',
    );

    if (items.isNotEmpty) {
      final itemPayload = items.map((it) {
        final pid = it['product_id'] as int?;
        return {
          'store_key': storeKey,
          'invoice_number': invNum,
          'product_name': (it['product_name'] ?? '').toString(),
          'barcode': pid != null ? (prodBarcodeById[pid] ?? '') : '',
          'quantity': (it['quantity'] as num?)?.toDouble() ?? 1.0,
          'unit_price': (it['unit_price'] as num?)?.toDouble() ?? 0.0,
          'cost_price': (it['cost_price'] as num?)?.toDouble() ?? 0.0,
          'total': (it['total'] as num?)?.toDouble() ?? 0.0,
        };
      }).toList();

      await _postJson(
        path:
            'sync_sale_items?on_conflict=store_key,invoice_number,product_name,quantity,unit_price',
        body: itemPayload,
        prefer: 'resolution=merge-duplicates,return=minimal',
      );
    }

    await pushInventorySnapshot();
    return invoiceOk;
  }

  /// سحب المخزون المتبقي ومبيعات العامل من Supabase إلى قاعدة البيانات المحلية
  static Future<bool> pullToLocal() async {
    final storeKey = await _getStoreKey();
    final encodedKey = Uri.encodeComponent(storeKey);

    final remoteProducts = await _getJson(
      'sync_products?store_key=eq.$encodedKey&order=id.desc',
    );
    final remoteInvoices = await _getJson(
      'sync_sales_invoices?store_key=eq.$encodedKey&order=id.desc&limit=200',
    );

    if (remoteProducts == null && remoteInvoices == null) {
      return false;
    }

    final db = await DatabaseHelper.instance.database;

    if (remoteProducts != null) {
      final categories = await DatabaseHelper.instance.queryAllCategories();
      final catIdByName = <String, int>{};
      for (final c in categories) {
        final name = (c['name'] ?? '').toString().trim();
        final id = c['id'] as int?;
        if (name.isNotEmpty && id != null) catIdByName[name] = id;
      }

      for (final row in remoteProducts) {
        if (row is! Map) continue;
        final barcode = (row['barcode'] ?? '').toString().trim();
        final name = (row['name'] ?? '').toString().trim();
        if (name.isEmpty) continue;

        final catName = (row['category_name'] ?? 'عام').toString().trim();
        int? catId = catIdByName[catName];
        if (catId == null && catName.isNotEmpty) {
          catId = await db.insert('categories', {'name': catName});
          catIdByName[catName] = catId;
        }

        final existing = barcode.isNotEmpty
            ? await db.query(
                'products',
                where: 'barcode = ? AND is_active = 1',
                whereArgs: [barcode],
                limit: 1,
              )
            : await db.query(
                'products',
                where: 'name = ? AND is_active = 1',
                whereArgs: [name],
                limit: 1,
              );

        final values = <String, Object?>{
          'name': name,
          'category_id': catId,
          'barcode': barcode,
          'purchase_price': (row['purchase_price'] as num?)?.toDouble() ?? 0.0,
          'sale_price': (row['sale_price'] as num?)?.toDouble() ?? 0.0,
          'wholesale_price': (row['wholesale_price'] as num?)?.toDouble() ?? 0.0,
          'special_price': (row['special_price'] as num?)?.toDouble() ?? 0.0,
          'stock_quantity': (row['stock_quantity'] as num?)?.toDouble() ?? 0.0,
          'min_stock': (row['min_stock'] as num?)?.toDouble() ?? 2.0,
          'is_active': 1,
        };

        if (existing.isNotEmpty) {
          await db.update(
            'products',
            values,
            where: 'id = ?',
            whereArgs: [existing.first['id']],
          );
        } else {
          await db.insert('products', values);
        }
      }
    }

    if (remoteInvoices != null) {
      for (final inv in remoteInvoices) {
        if (inv is! Map) continue;
        final invNum = (inv['invoice_number'] ?? '').toString().trim();
        if (invNum.isEmpty) continue;

        final exists = await db.query(
          'invoices',
          where: 'invoice_number = ?',
          whereArgs: [invNum],
          limit: 1,
        );
        if (exists.isNotEmpty) continue;

        final isCashierSale = inv['is_cashier_sale'] == true;
        final baseNotes = (inv['notes'] ?? '').toString().trim();
        final tag = isCashierSale ? '[مبيعات العامل]' : '[مزامنة]';
        final mergedNotes = baseNotes.isEmpty ? tag : '$tag $baseNotes';

        final paid = (inv['paid'] as num?)?.toDouble() ?? 0.0;
        final payMethod = (inv['payment_method'] ?? 'cash').toString();
        final walletName = (inv['wallet_name'] ?? '').toString();
        final walletRef = (inv['wallet_ref'] ?? '').toString();
        final createdAt =
            (inv['created_at'] ?? DateTime.now().toIso8601String()).toString();
        final contactName = (inv['contact_name'] ?? 'عميل نقدي').toString();

        final localInvId = await db.insert('invoices', {
          'invoice_number': invNum,
          'type': 'sale',
          'contact_id': null,
          'contact_name': contactName,
          'subtotal': (inv['subtotal'] as num?)?.toDouble() ?? 0.0,
          'discount': (inv['discount'] as num?)?.toDouble() ?? 0.0,
          'tax': (inv['tax'] as num?)?.toDouble() ?? 0.0,
          'total': (inv['total'] as num?)?.toDouble() ?? 0.0,
          'paid': paid,
          'remaining': (inv['remaining'] as num?)?.toDouble() ?? 0.0,
          'payment_method': payMethod,
          'wallet_name': walletName,
          'wallet_ref': walletRef,
          'notes': mergedNotes,
          'created_at': createdAt,
        });

        final remoteItems = await _getJson(
          'sync_sale_items?store_key=eq.$encodedKey&invoice_number=eq.${Uri.encodeComponent(invNum)}',
        );
        if (remoteItems != null) {
          for (final it in remoteItems) {
            if (it is! Map) continue;
            await db.insert('invoice_items', {
              'invoice_id': localInvId,
              'product_id': null,
              'product_name': (it['product_name'] ?? '').toString(),
              'quantity': (it['quantity'] as num?)?.toDouble() ?? 1.0,
              'unit_price': (it['unit_price'] as num?)?.toDouble() ?? 0.0,
              'cost_price': (it['cost_price'] as num?)?.toDouble() ?? 0.0,
              'total': (it['total'] as num?)?.toDouble() ?? 0.0,
            });
          }
        }

        if (paid > 0) {
          final isWallet = payMethod == 'wallet';
          await db.insert('cash_transactions', {
            'type': 'in',
            'amount': paid,
            'category': isWallet ? 'مبيعات محفظة ($walletName)' : 'مبيعات',
            'description': '$tag فاتورة $invNum ($contactName)',
            'payment_channel': isWallet ? 'wallet' : 'cash',
            'wallet_name': isWallet ? walletName : '',
            'wallet_ref': isWallet ? walletRef : '',
            'contact_id': null,
            'created_at': createdAt,
          });
        }
      }
    }

    return true;
  }

  /// مزامنة كاملة: رفع المحلي ثم سحب التحديثات القادمة من الأجهزة الأخرى
  static Future<bool> syncNow() async {
    if (isSyncing.value) return false;
    isSyncing.value = true;
    try {
      await pushInventorySnapshot();
      final pulled = await pullToLocal();
      final nowLabel =
          DateTime.now().toIso8601String().replaceAll('T', ' ').split('.').first;
      if (pulled) {
        lastSyncStatus.value = 'تمت المزامنة: $nowLabel';
        return true;
      } else {
        lastSyncStatus.value = 'تعذر الاتصال بالسيرفر (يعمل محلياً)';
        return false;
      }
    } finally {
      isSyncing.value = false;
    }
  }
}
