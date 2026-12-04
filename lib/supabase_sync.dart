import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'main.dart';
import 'role_manager.dart';

typedef JsonMap = Map<String, dynamic>;

class SupabaseSyncService {
  static const String _supabaseUrl = 'https://udognrypdragwmydhmzn.supabase.co';
  static const String _publishableKey =
      'sb_publishable_PEdJTNOK3EwUvFarWqlzBg_JG42WIbC';

  static const Set<String> _syncableSettingKeys = {
    'store_name',
    'store_phone',
    'store_address',
    'currency_symbol',
    'exchange_rate',
    'receipt_footer',
    'paper_width',
  };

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

      final res = await req.close().timeout(const Duration(seconds: 15));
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

      final res = await req.close().timeout(const Duration(seconds: 15));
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

  /// رفع التصنيفات والمخزون الحالي إلى Supabase
  static Future<bool> pushInventorySnapshot() async {
    final storeKey = await _getStoreKey();
    final categories = await DatabaseHelper.instance.queryAllCategories();
    final products = await DatabaseHelper.instance.queryAllProducts();

    final Map<int, String> catMap = {};
    final List<JsonMap> catPayload = [];
    for (final c in categories) {
      final id = c['id'] as int?;
      final name = (c['name'] ?? '').toString().trim();
      if (id != null && name.isNotEmpty) {
        catMap[id] = name;
        catPayload.add({
          'store_key': storeKey,
          'name': name,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        });
      }
    }

    if (catPayload.isNotEmpty) {
      await _postJson(
        path: 'sync_categories?on_conflict=store_key,name',
        body: catPayload,
        prefer: 'resolution=merge-duplicates,return=minimal',
      );
    }

    final List<JsonMap> prodPayload = [];
    for (final p in products) {
      final barcode = (p['barcode'] ?? '').toString().trim();
      final name = (p['name'] ?? '').toString().trim();
      if (name.isEmpty) continue;
      final safeBarcode = barcode.isNotEmpty ? barcode : 'ID-${p['id']}';
      final catId = p['category_id'] as int?;

      prodPayload.add({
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

    if (prodPayload.isEmpty) return true;
    return _postJson(
      path: 'sync_products?on_conflict=store_key,barcode',
      body: prodPayload,
      prefer: 'resolution=merge-duplicates,return=minimal',
    );
  }

  /// رفع العملاء والموردين وأرصدتهم
  static Future<bool> pushContactsSnapshot() async {
    final storeKey = await _getStoreKey();
    final contacts = await DatabaseHelper.instance.queryContacts();
    if (contacts.isEmpty) return true;

    final List<JsonMap> payload = contacts
        .where((c) => (c['name'] ?? '').toString().trim().isNotEmpty)
        .map((c) => {
              'store_key': storeKey,
              'type': (c['type'] ?? 'customer').toString(),
              'name': (c['name'] ?? '').toString().trim(),
              'phone': (c['phone'] ?? '').toString(),
              'address': (c['address'] ?? '').toString(),
              'balance': (c['balance'] as num?)?.toDouble() ?? 0.0,
              'notes': (c['notes'] ?? '').toString(),
              'created_at': (c['created_at'] ?? DateTime.now().toUtc().toIso8601String()).toString(),
              'updated_at': DateTime.now().toUtc().toIso8601String(),
            })
        .toList();

    if (payload.isEmpty) return true;
    return _postJson(
      path: 'sync_contacts?on_conflict=store_key,type,name',
      body: payload,
      prefer: 'resolution=merge-duplicates,return=minimal',
    );
  }

  /// رفع إعدادات المتجر الأساسية فقط (دون سريال التفعيل ومعرّف الجهاز)
  static Future<bool> pushSettingsSnapshot() async {
    final storeKey = await _getStoreKey();
    final settings = await DatabaseHelper.instance.getSettingsMap();

    final List<JsonMap> payload = [];
    for (final key in _syncableSettingKeys) {
      if (settings.containsKey(key)) {
        payload.add({
          'store_key': storeKey,
          'setting_key': key,
          'setting_value': settings[key] ?? '',
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        });
      }
    }

    if (payload.isEmpty) return true;
    return _postJson(
      path: 'sync_settings?on_conflict=store_key,setting_key',
      body: payload,
      prefer: 'resolution=merge-duplicates,return=minimal',
    );
  }

  /// رفع حركات الصندوق والمصاريف والمحافظ
  static Future<bool> pushCashTransactionsSnapshot() async {
    final storeKey = await _getStoreKey();
    final txns = await DatabaseHelper.instance.queryCashTransactions();
    if (txns.isEmpty) return true;

    final List<JsonMap> payload = txns.take(300).map((t) {
      return {
        'store_key': storeKey,
        'type': (t['type'] ?? 'in').toString(),
        'amount': (t['amount'] as num?)?.toDouble() ?? 0.0,
        'category': (t['category'] ?? '').toString(),
        'description': (t['description'] ?? '').toString(),
        'payment_channel': (t['payment_channel'] ?? 'cash').toString(),
        'wallet_name': (t['wallet_name'] ?? '').toString(),
        'wallet_ref': (t['wallet_ref'] ?? '').toString(),
        'created_at': (t['created_at'] ?? DateTime.now().toIso8601String()).toString(),
      };
    }).toList();

    return _postJson(
      path: 'sync_cash_transactions?on_conflict=store_key,created_at,type,amount,category',
      body: payload,
      prefer: 'resolution=merge-duplicates,return=minimal',
    );
  }

  /// رفع فاتورة محددة (مبيعات أو مشتريات) + تحديث المخزون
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
    final Map<int, String> prodBarcodeById = {};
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
      path: 'sync_invoices?on_conflict=store_key,invoice_number',
      body: {
        'store_key': storeKey,
        'invoice_number': invNum,
        'invoice_type': (inv['type'] ?? 'sale').toString(),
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
        path: 'sync_invoice_items?on_conflict=store_key,invoice_number,product_name,quantity,unit_price',
        body: itemPayload,
        prefer: 'resolution=merge-duplicates,return=minimal',
      );
    }

    await pushInventorySnapshot();
    await pushContactsSnapshot();
    await pushCashTransactionsSnapshot();
    return invoiceOk;
  }

  /// رفع أحدث الفواتير المحلية (مبيعات ومشتريات)
  static Future<void> pushRecentInvoicesSnapshot() async {
    final invoices = await DatabaseHelper.instance.queryInvoices();
    for (final inv in invoices.take(100)) {
      final id = inv['id'] as int?;
      if (id != null) {
        await pushSaleInvoiceById(id);
      }
    }
  }

  /// سحب جميع البيانات من Supabase إلى قاعدة البيانات المحلية دون تكرار
  static Future<bool> pullToLocal() async {
    final storeKey = await _getStoreKey();
    final encodedKey = Uri.encodeComponent(storeKey);

    final remoteSettings = await _getJson('sync_settings?store_key=eq.$encodedKey');
    final remoteCategories = await _getJson('sync_categories?store_key=eq.$encodedKey&order=id.asc');
    final remoteProducts = await _getJson('sync_products?store_key=eq.$encodedKey&order=id.desc');
    final remoteContacts = await _getJson('sync_contacts?store_key=eq.$encodedKey&order=id.asc');
    final remoteInvoices = await _getJson('sync_invoices?store_key=eq.$encodedKey&order=id.desc&limit=200');
    final remoteCashTxns = await _getJson('sync_cash_transactions?store_key=eq.$encodedKey&order=id.desc&limit=300');

    if (remoteProducts == null && remoteInvoices == null && remoteContacts == null) {
      return false;
    }

    final db = await DatabaseHelper.instance.database;

    // 1) الإعدادات
    if (remoteSettings != null) {
      for (final row in remoteSettings) {
        if (row is! Map) continue;
        final k = (row['setting_key'] ?? '').toString().trim();
        final v = (row['setting_value'] ?? '').toString();
        if (_syncableSettingKeys.contains(k) && v.isNotEmpty) {
          await DatabaseHelper.instance.saveSetting(k, v);
        }
      }
    }

    // 2) التصنيفات
    final existingCats = await DatabaseHelper.instance.queryAllCategories();
    final Map<String, int> catIdByName = {};
    for (final c in existingCats) {
      final name = (c['name'] ?? '').toString().trim();
      final id = c['id'] as int?;
      if (name.isNotEmpty && id != null) catIdByName[name] = id;
    }
    if (remoteCategories != null) {
      for (final row in remoteCategories) {
        if (row is! Map) continue;
        final name = (row['name'] ?? '').toString().trim();
        if (name.isNotEmpty && !catIdByName.containsKey(name)) {
          final newId = await db.insert('categories', {'name': name});
          catIdByName[name] = newId;
        }
      }
    }

    // 3) المخزون والمنتجات
    if (remoteProducts != null) {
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
            ? await db.query('products', where: 'barcode = ? AND is_active = 1', whereArgs: [barcode], limit: 1)
            : await db.query('products', where: 'name = ? AND is_active = 1', whereArgs: [name], limit: 1);

        final Map<String, Object?> values = {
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
          await db.update('products', values, where: 'id = ?', whereArgs: [existing.first['id']]);
        } else {
          await db.insert('products', values);
        }
      }
    }

    // 4) العملاء والموردين
    if (remoteContacts != null) {
      for (final row in remoteContacts) {
        if (row is! Map) continue;
        final name = (row['name'] ?? '').toString().trim();
        final type = (row['type'] ?? 'customer').toString().trim();
        if (name.isEmpty) continue;

        final existing = await db.query(
          'contacts',
          where: 'type = ? AND name = ?',
          whereArgs: [type, name],
          limit: 1,
        );

        final Map<String, Object?> values = {
          'name': name,
          'type': type,
          'phone': (row['phone'] ?? '').toString(),
          'address': (row['address'] ?? '').toString(),
          'balance': (row['balance'] as num?)?.toDouble() ?? 0.0,
          'notes': (row['notes'] ?? '').toString(),
          'created_at': (row['created_at'] ?? DateTime.now().toIso8601String()).toString(),
        };

        if (existing.isNotEmpty) {
          await db.update('contacts', values, where: 'id = ?', whereArgs: [existing.first['id']]);
        } else {
          await db.insert('contacts', values);
        }
      }
    }

    // 5) الفواتير (مبيعات + مشتريات)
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

        final invType = (inv['invoice_type'] ?? 'sale').toString();
        final isCashierSale = inv['is_cashier_sale'] == true;
        final baseNotes = (inv['notes'] ?? '').toString().trim();
        final tag = isCashierSale ? '[مبيعات العامل]' : '[مزامنة]';
        final mergedNotes = baseNotes.isEmpty ? tag : '$tag $baseNotes';

        final localInvId = await db.insert('invoices', {
          'invoice_number': invNum,
          'type': invType,
          'contact_id': null,
          'contact_name': (inv['contact_name'] ?? (invType == 'sale' ? 'عميل نقدي' : 'مورد نقدي')).toString(),
          'subtotal': (inv['subtotal'] as num?)?.toDouble() ?? 0.0,
          'discount': (inv['discount'] as num?)?.toDouble() ?? 0.0,
          'tax': (inv['tax'] as num?)?.toDouble() ?? 0.0,
          'total': (inv['total'] as num?)?.toDouble() ?? 0.0,
          'paid': (inv['paid'] as num?)?.toDouble() ?? 0.0,
          'remaining': (inv['remaining'] as num?)?.toDouble() ?? 0.0,
          'payment_method': (inv['payment_method'] ?? 'cash').toString(),
          'wallet_name': (inv['wallet_name'] ?? '').toString(),
          'wallet_ref': (inv['wallet_ref'] ?? '').toString(),
          'notes': mergedNotes,
          'created_at': (inv['created_at'] ?? DateTime.now().toIso8601String()).toString(),
        });

        final remoteItems = await _getJson(
          'sync_invoice_items?store_key=eq.$encodedKey&invoice_number=eq.${Uri.encodeComponent(invNum)}',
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
      }
    }

    // 6) حركات الصندوق والمصاريف
    if (remoteCashTxns != null) {
      for (final t in remoteCashTxns) {
        if (t is! Map) continue;
        final createdAt = (t['created_at'] ?? '').toString().trim();
        final type = (t['type'] ?? 'in').toString();
        final amount = (t['amount'] as num?)?.toDouble() ?? 0.0;
        final category = (t['category'] ?? '').toString();
        if (createdAt.isEmpty) continue;

        final exists = await db.query(
          'cash_transactions',
          where: 'created_at = ? AND type = ? AND amount = ? AND category = ?',
          whereArgs: [createdAt, type, amount, category],
          limit: 1,
        );
        if (exists.isNotEmpty) continue;

        await db.insert('cash_transactions', {
          'type': type,
          'amount': amount,
          'category': category,
          'description': (t['description'] ?? '').toString(),
          'payment_channel': (t['payment_channel'] ?? 'cash').toString(),
          'wallet_name': (t['wallet_name'] ?? '').toString(),
          'wallet_ref': (t['wallet_ref'] ?? '').toString(),
          'contact_id': null,
          'created_at': createdAt,
        });
      }
    }

    return true;
  }

  /// مزامنة كاملة للنظام: رفع المحلي ثم سحب التحديثات من الأجهزة الأخرى
  static Future<bool> syncNow() async {
    if (isSyncing.value) return false;
    isSyncing.value = true;
    try {
      await pushSettingsSnapshot();
      await pushInventorySnapshot();
      await pushContactsSnapshot();
      await pushCashTransactionsSnapshot();
      final pulled = await pullToLocal();

      final nowLabel =
          DateTime.now().toIso8601String().replaceAll('T', ' ').split('.').first;
      if (pulled) {
        lastSyncStatus.value = 'تمت المزامنة الشاملة: $nowLabel';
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
