import 'dart:io';
import 'package:flutter/foundation.dart';
import 'distributor_activation_service.dart';

class DeepLinkHandler {
  DeepLinkHandler._();

  /// إشعار حيّ يحدث تلقائياً عند فتح التطبيق عبر رابط تفعيل مباشر
  static final ValueNotifier<String?> agentCodeNotifier =
      ValueNotifier<String?>(null);

  /// 1. تسجيل بروتوكول nebrassoft:// في سجل الويندوز تلقائياً عند التشغيل
  static Future<void> registerWindowsProtocolIfNeeded() async {
    if (!Platform.isWindows) return;

    try {
      final exePath = Platform.resolvedExecutable;
      const baseKey = r'HKCU\Software\Classes\nebrassoft';

      await Process.run('reg', [
        'add',
        baseKey,
        '/ve',
        '/d',
        'URL:Nebras SofT POS Activation',
        '/f',
      ]);

      await Process.run('reg', [
        'add',
        baseKey,
        '/v',
        'URL Protocol',
        '/d',
        '',
        '/f',
      ]);

      await Process.run('reg', [
        'add',
        '$baseKey\\shell\\open\\command',
        '/ve',
        '/d',
        '"$exePath" "%1"',
        '/f',
      ]);
    } catch (_) {
      // تجاهل أي خطأ في البيئات المقيدة
    }
  }

  /// 2. استخراج كود الموزع من معاملات التشغيل (Windows) أو المسار الافتراضي (Android)
  static void captureFromStartup({
    List<String> cliArgs = const [],
    String? initialRoute,
  }) {
    for (final arg in cliArgs) {
      if (_tryExtractAndNotify(arg)) return;
    }
    if (initialRoute != null && initialRoute.isNotEmpty) {
      _tryExtractAndNotify(initialRoute);
    }
  }

  /// 3. استخراج كود الموزع عند وصول رابط والتطبيق مفتوح في الخلفية
  static bool handleIncomingUriString(String? uriString) {
    if (uriString == null || uriString.isEmpty) return false;
    return _tryExtractAndNotify(uriString);
  }

  static bool _tryExtractAndNotify(String raw) {
    if (!raw.contains('nebrassoft://') && !raw.contains('agent=')) {
      return false;
    }
    final code = DistributorActivationService.extractAgentCode(raw);
    if (code.isNotEmpty) {
      agentCodeNotifier.value = code;
      return true;
    }
    return false;
  }
}
