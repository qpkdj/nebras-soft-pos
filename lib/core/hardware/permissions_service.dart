import 'dart:io';
import 'package:permission_handler/permission_handler.dart';

class AppPermissionsService {
  AppPermissionsService._();

  static bool get _isMobile => Platform.isAndroid || Platform.isIOS;

  /// طلب إذن الميكروفون للأوامر الصوتية في المساعد الذكي
  static Future<bool> ensureMicrophonePermission() async {
    if (!_isMobile) return true;
    final status = await Permission.microphone.status;
    if (status.isGranted) return true;
    final result = await Permission.microphone.request();
    return result.isGranted;
  }

  /// طلب إذن الكاميرا لمسح الباركود
  static Future<bool> ensureCameraPermission() async {
    if (!_isMobile) return true;
    final status = await Permission.camera.status;
    if (status.isGranted) return true;
    final result = await Permission.camera.request();
    return result.isGranted;
  }

  /// طلب أذونات البلوتوث للطابعات الحرارية المحمولة
  static Future<bool> ensureBluetoothPermissions() async {
    if (!Platform.isAndroid) return true;

    final statuses = await [
      Permission.bluetooth,
      Permission.bluetoothConnect,
      Permission.bluetoothScan,
    ].request();

    final connectOk =
        statuses[Permission.bluetoothConnect]?.isGranted ?? false;
    final legacyOk = statuses[Permission.bluetooth]?.isGranted ?? false;
    return connectOk || legacyOk;
  }
}
