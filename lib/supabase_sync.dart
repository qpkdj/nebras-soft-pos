import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'core/database/database_helper.dart';

class SupabaseSyncService {
  SupabaseSyncService._();

  static final ValueNotifier<String> lastSyncStatus =
      ValueNotifier<String>('جاهز للمزامنة السحابية');

  static bool _isSyncing = false;

  static Future?> _getCredentials() async {
    final settings = await DatabaseHelper.instance.getSettingsMap();
    final url = (settings['supabase_url'] ?? '').trim();
    final key = (settings['supabase_anon_key'] ?? '').trim();
    final storeId = (settings['store_sync_id'] ?? '').trim();

    if (url.isEmpty || key.isEmpty) {
      return null;
    }
    return {
      'url': url.endsWith('/') ? url.substring(0, url.length - 1) : url,
      'key': key,
      'store_id': storeId.isEmpty ? 'default_store' : storeId,
    };
  }

  static String _formattedTime() {
    final now = DateTime.now();
    return '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
  }

  static Future<bool> _upsertTable({
    required String baseUrl,
    required String apiKey,
    required String tableName,
    required List> rows,
  }) async {
    if (rows.isEmpty) return true;

    try {
      final uri = Uri.parse('$baseUrl/rest/v1/$tableName?on_conflict=sync_key');
      final response = await http
          .post(
            uri,
            headers: {
              'apikey': apiKey,
              'Authorization': 'Bearer $apiKey',
              'Content-Type': 'application/json',
              'Prefer': 'resolution=merge-duplicates,return=minimal',
            },
            body: jsonEncode(rows),
          )
          .timeout(const Duration(seconds: 15));

      return response.statusCode >= 200 && response.statusCode < 300;
    } catch (_) {
      return false;
    }
  }

  /// مزامنة لقطة المخزون والمنتجات
  static Future<bool> pushInventorySnapshot() async {
    final creds = await _getCredentials();
    if (creds == null) {
      lastSyncStatus.value = 'غير مربوط بالسحابة (وضع أوفلاين)';
      return false;
    }

    final storeId = creds['store_id']!;
    final products = await DatabaseHelper.instance.queryAllProducts(onlyActive: false);
    final payload = products.map((p) {
      return <String, dynamic>{
        'sync_key': '${storeId}_prod_${p['id']}',
        'store_id': storeId,
        'local_id': p['id'],
        'name': p['name'],
        'barcode': p['barcode'] ?? '',
        'purchase_price': p['purchase_price'] ?? 0,
        'sale_price': p['sale_price'] ?? 0,
        'wholesale_price': p['wholesale_price'] ?? 0,
        'stock_quantity': p['stock_quantity'] ?? 0,
        'is_active': p['is_active'] ?? 1,
        'updated_at': p['updated_at'] ?? DateTime.now().toIso8601String(),
      };
    }).toList();

    final ok = await _upsertTable(
      baseUrl: creds['url']!,
      apiKey: creds['key']!,
      tableName: 'pos_products',
      rows: payload,
    );

    if (ok) {
      lastSyncStatus.value = 'تمت مزامنة المخزون (${_formattedTime()})';
    }
    return ok;
  }

  /// مزامنة العملاء والموردين
  static Future<bool> pushContactsSnapshot() async {
    final creds = await _getCredentials();
    if (creds == null) return false;

    final storeId = creds['store_id']!;
    final contacts = await DatabaseHelper.instance.queryContacts();
    final payload = contacts.map((c) {
      return <String, dynamic>{
        'sync_key': '${storeId}_contact_${c['id']}',
        'store_id': storeId,
        'local_id': c['id'],
        'name': c['name'],
        'phone': c['phone'] ?? '',
        'address': c['address'] ?? '',
        'type': c['type'] ?? 'customer',
        'balance': c['balance'] ?? 0,
        'updated_at': c['updated_at'] ?? DateTime.now().toIso8601String(),
      };
    }).toList();

    final ok = await _upsertTable(
      baseUrl: creds['url']!,
      apiKey: creds['key']!,
      tableName: 'pos_contacts',
      rows: payload,
    );

    if (ok) {
      lastSyncStatus.value = 'تمت مزامنة العملاء والموردين (${_formattedTime()})';
    }
    return ok;
  }

  /// مزامنة حركات الصندوق والمحافظ
  static Future<bool> pushCashTransactionsSnapshot() async {
    final creds = await _getCredentials();
    if (creds == null) return false;

    final storeId = creds['store_id']!;
    final txs = await DatabaseHelper.instance.queryCashTransactions(limit: 500);
    final payload = txs.map((t) {
      return <String, dynamic>{
        'sync_key': '${storeId}_tx_${t['id']}',
        'store_id': storeId,
        'local_id': t['id'],
        'type': t['type'],
        'amount': t['amount'] ?? 0,
        'category': t['category'] ?? '',
        'description': t['description'] ?? '',
        'payment_channel': t['payment_channel'] ?? 'cash',
        'created_at': t['created_at'] ?? DateTime.now().toIso8601String(),
      };
    }).toList();

    final ok = await _upsertTable(
      baseUrl: creds['url']!,
      apiKey: creds['key']!,
      tableName: 'pos_cash_transactions',
      rows: payload,
    );

    if (ok) {
      lastSyncStatus.value = 'تمت مزامنة الصندوق (${_formattedTime()})';
    }
    return ok;
  }

  /// مزامنة الفواتير
  static Future<bool> pushInvoicesSnapshot() async {
    final creds = await _getCredentials();
    if (creds == null) return false;

    final storeId = creds['store_id']!;
    final invoices = await DatabaseHelper.instance.queryInvoices(limit: 500);
    final payload = invoices.map((inv) {
      return <String, dynamic>{
        'sync_key': '${storeId}_inv_${inv['id']}',
        'store_id': storeId,
        'local_id': inv['id'],
        'invoice_number': inv['invoice_number'],
        'type': inv['type'],
        'contact_name': inv['contact_name'] ?? 'عميل نقدي',
        'total': inv['total'] ?? 0,
        'paid': inv['paid'] ?? 0,
        'remaining': inv['remaining'] ?? 0,
        'payment_method': inv['payment_method'] ?? 'cash',
        'created_at': inv['created_at'] ?? DateTime.now().toIso8601String(),
      };
    }).toList();

    return _upsertTable(
      baseUrl: creds['url']!,
      apiKey: creds['key']!,
      tableName: 'pos_invoices',
      rows: payload,
    );
  }

  /// تنفيذ المزامنة الشاملة لكافة الجداول
  static Future<bool> syncNow() async {
    if (_isSyncing) return false;
    final creds = await _getCredentials();
    if (creds == null) {
      lastSyncStatus.value = 'أوفلاين — لم يتم ضبط رابط ومفتاح السحابة';
      return false;
    }

    _isSyncing = true;
    lastSyncStatus.value = 'جاري المزامنة الشاملة...';

    try {
      final results = await Future.wait<bool>([
        pushInventorySnapshot(),
        pushContactsSnapshot(),
        pushCashTransactionsSnapshot(),
        pushInvoicesSnapshot(),
      ]);

      final allOk = results.every((e) => e);
      if (allOk) {
        lastSyncStatus.value = 'متصل ومحدّث بالكامل (${_formattedTime()})';
      } else if (results.any((e) => e)) {
        lastSyncStatus.value = 'مزامنة جزئية (${_formattedTime()})';
      } else {
        lastSyncStatus.value = 'تعذر الاتصال بالسيرفر (${_formattedTime()})';
      }
      return results.any((e) => e);
    } finally {
      _isSyncing = false;
    }
  }
}
