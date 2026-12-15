import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:sqflite/sqflite.dart';
import '../database/database_helper.dart';
import '../database/sector_and_activation_db.dart';

class ActivationResult {
  final bool success;
  final bool queuedOffline;
  final String message;
  final String? agentCode;
  final String? agentAccountNo;
  final String? deepLink;

  ActivationResult({
    required this.success,
    this.queuedOffline = false,
    required this.message,
    this.agentCode,
    this.agentAccountNo,
    this.deepLink,
  });
}

class DistributorActivationService {
  DistributorActivationService._();

  // بيانات مشروعك في Supabase (تم ربطها تلقائياً)
  static const String supabaseUrl = 'https://udognrypdragwmydhmzn.supabase.co';
  static const String supabaseAnonKey =
      'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6InVkb2ducnlwZHJhZ3dteWRobXpuIiwicm9sZSI6ImFub24iLCJpYXQiOjE3OTYwMjc2MjIsImV4cCI6MjExMTYwMzYyMn0.y4rc25UjKYQP7I3LeFkrQDwpLxi9aG3YeWZv5ceR6Po';

  // ضع هنا بيانات بوت تيليجرام الخاص بك أو رابط Webhook لاستلام الإشعارات الفورية
  static const String telegramBotToken = 'YOUR_TELEGRAM_BOT_TOKEN';
  static const String telegramChatId = 'YOUR_ADMIN_CHAT_ID';
  static const String customWebhookUrl = ''; // اختياري: رابط API / Webhook خارجي

  static Map<String, String> get _supabaseHeaders => {
        'apikey': supabaseAnonKey,
        'Authorization': 'Bearer $supabaseAnonKey',
        'Content-Type': 'application/json; charset=utf-8',
        'Prefer': 'return=representation',
      };

  /// تنفيذ طلبات HTTP مع دعم كامل للترميز العربي UTF-8
  static Future> _sendJsonRequest({
    required String method,
    required String url,
    Map<String, String>? headers,
    Map<String, dynamic>? body,
  }) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      final uri = Uri.parse(url);
      final request = await client.openUrl(method, uri);
      headers?.forEach((k, v) => request.headers.set(k, v));

      if (body != null) {
        final encoded = utf8.encode(jsonEncode(body));
        request.headers.set(HttpHeaders.contentLengthHeader, encoded.length);
        request.add(encoded);
      }

      final response = await request.close().timeout(const Duration(seconds: 15));
      final responseBody = await utf8.decodeStream(response);
      return {
        'statusCode': response.statusCode,
        'body': responseBody,
      };
    } finally {
      client.close(force: true);
    }
  }

  /// استخراج كود الموزع من كود مشفّر أو رابط تفعيل مباشر (Deep Link)
  static String extractAgentCode(String rawInput) {
    final trimmed = rawInput.trim();
    if (trimmed.contains('agent=')) {
      final uri = Uri.tryParse(trimmed);
      final param = uri?.queryParameters['agent'];
      if (param != null && param.isNotEmpty) return param.trim().toUpperCase();
    }
    return trimmed.toUpperCase();
  }

  /// توليد كود موزع مشفّر ورابط تفعيل مباشر خاص به
  static String _generateEncryptedAgentCode(String accountNo, String serial) {
    final input = utf8.encode('$accountNo:$serial:NEBRAS_SOFT_2026');
    int hash = 0x811c9dc5;
    for (final b in input) {
      hash ^= b;
      hash = (hash * 0x01000193) & 0xFFFFFFFF;
    }
    final signature = hash.toRadixString(16).toUpperCase().padLeft(8, '0');
    return '$accountNo-$signature';
  }

  static String buildDeepLink(String agentCode) {
    return 'nebrassoft://activate?agent=$agentCode';
  }

  /// 1. تفعيل حساب الموزع (الوكيل) أونلاين عبر Supabase
  static Future<ActivationResult> activateDistributorOnline({
    required String fullName,
    required String countryCode,
    required String phoneNumber,
    required String serialCode,
  }) async {
    final cleanSerial = serialCode.trim().toUpperCase();
    final deviceId = await SectorAndActivationDb.getDeviceHardwareId();

    try {
      final checkRes = await _sendJsonRequest(
        method: 'GET',
        url: '$supabaseUrl/rest/v1/agent_serials?serial_code=eq.$cleanSerial&select=*',
        headers: _supabaseHeaders,
      );

      final int status = checkRes['statusCode'] as int;
      if (status != 200) {
        return ActivationResult(
          success: false,
          message: 'تعذر الاتصال بخادم التفعيل ($status): ${checkRes['body']}',
        );
      }

      final List<dynamic> serialRows = jsonDecode(checkRes['body'] as String);
      if (serialRows.isEmpty) {
        return ActivationResult(
          success: false,
          message: 'سيريال التفعيل غير صحيح أو غير مسجل في النظام.',
        );
      }

      final serialData = serialRows.first as Map<String, dynamic>;
      final bool isUsed = serialData['is_used'] == true;
      final String? usedDevice = serialData['used_by_device']?.toString();
      final String accountNo = serialData['agent_account_no'].toString();

      if (isUsed && usedDevice != null && usedDevice.isNotEmpty && usedDevice != deviceId) {
        return ActivationResult(
          success: false,
          message: 'هذا السيريال مستخدم مسبقاً على جهاز آخر ولا يمكن نقله.',
        );
      }

      final agentCode = _generateEncryptedAgentCode(accountNo, cleanSerial);
      final deepLink = buildDeepLink(agentCode);

      final distRes = await _sendJsonRequest(
        method: 'POST',
        url: '$supabaseUrl/rest/v1/distributors',
        headers: {
          ..._supabaseHeaders,
          'Prefer': 'resolution=merge-duplicates,return=representation',
        },
        body: {
          'account_number': accountNo,
          'full_name': fullName.trim(),
          'country_code': countryCode,
          'phone_number': phoneNumber.trim(),
          'serial_code': cleanSerial,
          'agent_code': agentCode,
          'device_id': deviceId,
          'is_active': true,
        },
      );

      final int distStatus = distRes['statusCode'] as int;
      if (distStatus != 200 && distStatus != 201) {
        return ActivationResult(
          success: false,
          message: 'فشل تسجيل بيانات الموزع: ${distRes['body']}',
        );
      }

      // تعليم السيريال كمستخدم وربطه بالجهاز
      await _sendJsonRequest(
        method: 'PATCH',
        url: '$supabaseUrl/rest/v1/agent_serials?serial_code=eq.$cleanSerial',
        headers: _supabaseHeaders,
        body: {'is_used': true, 'used_by_device': deviceId},
      );

      await _saveLocalActivationState(
        role: 'distributor',
        name: fullName.trim(),
        phone: '$countryCode${phoneNumber.trim()}',
        agentCode: agentCode,
        agentAccountNo: accountNo,
        agentName: fullName.trim(),
        sector: BusinessSector.retail,
        deviceId: deviceId,
        isVerifiedOnline: true,
      );

      await sendInstantNotification(
        title: 'تفعيل حساب وكيل / موزع جديد',
        agentName: fullName.trim(),
        agentAccountNo: accountNo,
        clientName: 'حساب وكيل معتمد ($countryCode${phoneNumber.trim()})',
        sectorTitle: 'لوحة الوكلاء والموزعين',
        deviceId: deviceId,
      );

      return ActivationResult(
        success: true,
        message: 'تم تفعيل حساب الوكيل بنجاح!',
        agentCode: agentCode,
        agentAccountNo: accountNo,
        deepLink: deepLink,
      );
    } on SocketException {
      return ActivationResult(
        success: false,
        message: 'لا يوجد اتصال بالإنترنت. تفعيل الوكيل يتطلب اتصالاً مباشراً بالإنترنت.',
      );
    } catch (e) {
      return ActivationResult(success: false, message: 'حدث خطأ أثناء التفعيل: $e');
    }
  }

  /// 2. تفعيل المستخدم (العميل) عبر كود الموزع أو رابط التفعيل المباشر + تخصيص النشاط
  static Future<ActivationResult> activateClientWithDistributor({
    required String clientName,
    required String clientPhone,
    required String rawAgentCodeOrLink,
    required BusinessSector sector,
  }) async {
    final agentCode = extractAgentCode(rawAgentCodeOrLink);
    final deviceId = await SectorAndActivationDb.getDeviceHardwareId();

    // تطبيق إعدادات وجداول النشاط التجاري المختار فوراً
    await SectorAndActivationDb.applySectorConfiguration(sector);

    try {
      final distRes = await _sendJsonRequest(
        method: 'GET',
        url: '$supabaseUrl/rest/v1/distributors?agent_code=eq.$agentCode&is_active=eq.true&select=*',
        headers: _supabaseHeaders,
      );

      if ((distRes['statusCode'] as int) != 200) {
        throw HttpException('Server error ${distRes['statusCode']}');
      }

      final List<dynamic> distList = jsonDecode(distRes['body'] as String);
      if (distList.isEmpty) {
        return ActivationResult(
          success: false,
          message: 'كود الموزع أو رابط التفعيل غير صحيح أو موقوف.',
        );
      }

      final distributor = distList.first as Map<String, dynamic>;
      final String agentName = distributor['full_name'].toString();
      final String agentAccountNo = distributor['account_number'].toString();

      await _registerClientInSupabase(
        clientName: clientName.trim(),
        clientPhone: clientPhone.trim(),
        sector: sector,
        deviceId: deviceId,
        agentCode: agentCode,
        agentName: agentName,
        agentAccountNo: agentAccountNo,
      );

      await _saveLocalActivationState(
        role: 'client',
        name: clientName.trim(),
        phone: clientPhone.trim(),
        agentCode: agentCode,
        agentAccountNo: agentAccountNo,
        agentName: agentName,
        sector: sector,
        deviceId: deviceId,
        isVerifiedOnline: true,
      );

      return ActivationResult(
        success: true,
        message: 'تم تفعيل النظام وتخصيصه لـ (${sector.arabicTitle}) عبر الوكيل: $agentName',
        agentCode: agentCode,
        agentAccountNo: agentAccountNo,
      );
    } on SocketException {
      // حفظ الطلب في sync_queue عند انقطاع الإنترنت ليُرسل الإشعار فور عودة الاتصال
      await SectorAndActivationDb.enqueueSyncTask(
        operationType: 'client_activation',
        payload: {
          'client_name': clientName.trim(),
          'client_phone': clientPhone.trim(),
          'sector_code': sector.code,
          'sector_title': sector.arabicTitle,
          'device_id': deviceId,
          'agent_code': agentCode,
        },
      );

      await _saveLocalActivationState(
        role: 'client',
        name: clientName.trim(),
        phone: clientPhone.trim(),
        agentCode: agentCode,
        agentAccountNo: '',
        agentName: 'بانتظار التحقق السحابي ($agentCode)',
        sector: sector,
        deviceId: deviceId,
        isVerifiedOnline: false,
      );

      return ActivationResult(
        success: true,
        queuedOffline: true,
        message:
            'لا يوجد إنترنت حالياً: تم حفظ طلب التفعيل في سجل الانتظار (sync_queue) وسيكتمل التفعيل ويُرسل الإشعار تلقائياً فور عودة الاتصال.',
        agentCode: agentCode,
      );
    } catch (e) {
      return ActivationResult(success: false, message: 'تعذر إتمام التفعيل: $e');
    }
  }

  static Future<void> _registerClientInSupabase({
    required String clientName,
    required String clientPhone,
    required BusinessSector sector,
    required String deviceId,
    required String agentCode,
    required String agentName,
    required String agentAccountNo,
  }) async {
    final res = await _sendJsonRequest(
      method: 'POST',
      url: '$supabaseUrl/rest/v1/activated_clients',
      headers: {
        ..._supabaseHeaders,
        'Prefer': 'resolution=merge-duplicates,return=representation',
      },
      body: {
        'client_name': clientName,
        'client_phone': clientPhone,
        'sector_type': sector.code,
        'device_id': deviceId,
        'agent_code': agentCode,
        'agent_name': agentName,
      },
    );

    final int status = res['statusCode'] as int;
    if (status != 200 && status != 201) {
      throw Exception('Supabase client insert failed: ${res['body']}');
    }

    await sendInstantNotification(
      title: 'تفعيل نسخة عميل جديدة - نبراس SofT POS',
      agentName: agentName,
      agentAccountNo: agentAccountNo,
      clientName: '$clientName ($clientPhone)',
      sectorTitle: sector.arabicTitle,
      deviceId: deviceId,
    );
  }

  /// 3. معالجة سجل الانتظار sync_queue تلقائياً فور عودة الاتصال بالإنترنت
  static Future<void> processPendingSyncQueue() async {
    final pendingTasks = await SectorAndActivationDb.getPendingSyncTasks();
    if (pendingTasks.isEmpty) return;

    for (final task in pendingTasks) {
      final int id = task['id'] as int;
      final String opType = task['operation_type'].toString();
      final Map<String, dynamic> payload = jsonDecode(task['payload_json'].toString());

      try {
        if (opType == 'client_activation') {
          final agentCode = payload['agent_code'].toString();
          final distRes = await _sendJsonRequest(
            method: 'GET',
            url: '$supabaseUrl/rest/v1/distributors?agent_code=eq.$agentCode&is_active=eq.true&select=*',
            headers: _supabaseHeaders,
          );

          if ((distRes['statusCode'] as int) == 200) {
            final List<dynamic> distList = jsonDecode(distRes['body'] as String);
            if (distList.isNotEmpty) {
              final dist = distList.first as Map<String, dynamic>;
              final sector = BusinessSectorExt.fromCode(payload['sector_code'].toString());

              await _registerClientInSupabase(
                clientName: payload['client_name'].toString(),
                clientPhone: payload['client_phone'].toString(),
                sector: sector,
                deviceId: payload['device_id'].toString(),
                agentCode: agentCode,
                agentName: dist['full_name'].toString(),
                agentAccountNo: dist['account_number'].toString(),
              );

              final db = await DatabaseHelper.instance.database;
              await db.insert(
                'settings',
                {'key': 'activation_verified_online', 'value': 'true'},
                conflictAlgorithm: ConflictAlgorithm.replace,
              );
              await db.insert(
                'settings',
                {'key': 'activated_by_agent_name', 'value': dist['full_name'].toString()},
                conflictAlgorithm: ConflictAlgorithm.replace,
              );
            }
            await SectorAndActivationDb.markSyncTaskCompleted(id);
          }
        }
      } catch (e) {
        await SectorAndActivationDb.updateSyncTaskError(id, e.toString());
      }
    }
  }

  /// 4. إرسال إشعار فوري باسم الموزع والعميل والنشاط ومعرّف الجهاز (Telegram + Webhook)
  static Future<void> sendInstantNotification({
    required String title,
    required String agentName,
    required String agentAccountNo,
    required String clientName,
    required String sectorTitle,
    required String deviceId,
  }) async {
    final message = '''
🔔 *$title*
━━━━━━━━━━━━━━━━━━
👤 *اسم الموزع:* $agentName
🆔 *رقم حساب الوكيل:* `$agentAccountNo`
🏪 *اسم العميل:* $clientName
📂 *نوع النشاط:* $sectorTitle
💻 *معرّف الجهاز:* `$deviceId`
🕒 *الوقت:* ${DateTime.now().toLocal()}
''';

    if (!telegramBotToken.contains('YOUR_') && !telegramChatId.contains('YOUR_')) {
      try {
        await _sendJsonRequest(
          method: 'POST',
          url: 'https://api.telegram.org/bot$telegramBotToken/sendMessage',
          headers: {'Content-Type': 'application/json; charset=utf-8'},
          body: {
            'chat_id': telegramChatId,
            'text': message,
            'parse_mode': 'Markdown',
          },
        );
      } catch (_) {}
    }

    if (customWebhookUrl.isNotEmpty) {
      try {
        await _sendJsonRequest(
          method: 'POST',
          url: customWebhookUrl,
          headers: {'Content-Type': 'application/json; charset=utf-8'},
          body: {
            'event': title,
            'agent_name': agentName,
            'agent_account_no': agentAccountNo,
            'client_name': clientName,
            'sector': sectorTitle,
            'device_id': deviceId,
            'timestamp': DateTime.now().toIso8601String(),
          },
        );
      } catch (_) {}
    }
  }

  static Future<void> _saveLocalActivationState({
    required String role,
    required String name,
    required String phone,
    required String agentCode,
    required String agentAccountNo,
    required String agentName,
    required BusinessSector sector,
    required String deviceId,
    required bool isVerifiedOnline,
  }) async {
    final db = await DatabaseHelper.instance.database;
    final data = <String, String>{
      'is_activated': 'true',
      'activation_role': role,
      'registered_owner_name': name,
      'registered_phone': phone,
      'activated_agent_code': agentCode,
      'activated_agent_account_no': agentAccountNo,
      'activated_by_agent_name': agentName,
      'active_sector': sector.code,
      'device_hwid': deviceId,
      'activation_verified_online': isVerifiedOnline.toString(),
    };

    for (final item in data.entries) {
      await db.insert(
        'settings',
        {'key': item.key, 'value': item.value},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
  }
}
