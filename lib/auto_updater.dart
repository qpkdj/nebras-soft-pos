import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

class NebrasAutoUpdater {
  static const String githubOwner = 'qpkdj';
  static const String githubRepo = 'nebras-soft-pos';

  // رقم الإصدار الحالي للتطبيق (حدّثه مع كل إصدار جديد)
  static const String currentVersion = '1.2.0';

  /// مقارنة رقمي إصدار (مثال: 1.2.1 أكبر من 1.2.0)
  static bool _isNewerVersion(String latest, String current) {
    final lParts = latest.replaceFirst(RegExp(r'^v', caseSensitive: false), '').split('.');
    final cParts = current.replaceFirst(RegExp(r'^v', caseSensitive: false), '').split('.');
    final maxLen = lParts.length > cParts.length ? lParts.length : cParts.length;

    for (int i = 0; i < maxLen; i++) {
      final l = i < lParts.length ? (int.tryParse(lParts[i].replaceAll(RegExp(r'[^0-9]'), '')) ?? 0) : 0;
      final c = i < cParts.length ? (int.tryParse(cParts[i].replaceAll(RegExp(r'[^0-9]'), '')) ?? 0) : 0;
      if (l > c) return true;
      if (l < c) return false;
    }
    return false;
  }

  /// التحقق من وجود تحديث جديد على GitHub Releases
  /// [silent]: إذا كانت true لا تظهر رسائل عند عدم وجود تحديث أو انقطاع الإنترنت
  static Future<void> checkForUpdates(
    BuildContext context, {
    bool silent = true,
  }) async {
    if (!Platform.isWindows) return;

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      final uri = Uri.parse(
        'https://api.github.com/repos/$githubOwner/$githubRepo/releases/latest',
      );
      final req = await client.getUrl(uri);
      req.headers.set(HttpHeaders.userAgentHeader, 'NebrasSofT-Pos-Updater');
      req.headers.set(HttpHeaders.acceptHeader, 'application/vnd.github+json');

      final res = await req.close().timeout(const Duration(seconds: 12));
      if (res.statusCode != 200) {
        if (!silent && context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('تعذر التحقق من التحديثات حالياً')),
          );
        }
        return;
      }

      final body = await res.transform(utf8.decoder).join();
      final data = jsonDecode(body) as Map<String, dynamic>;

      final tagName = (data['tag_name'] ?? '').toString().trim();
      final releaseTitle = (data['name'] ?? '').toString().trim();
      final releaseNotes = (data['body'] ?? 'تحسينات وإصلاحات جديدة للنظام.').toString().trim();
      final assets = (data['assets'] as List<dynamic>?) ?? [];

      // تفعيل التحديث الإجباري إذا وُجدت كلمة [إجباري] أو [FORCE] في العنوان أو الملاحظات
      final isForced = releaseNotes.contains('[إجباري]') ||
          releaseTitle.contains('[إجباري]') ||
          releaseNotes.toUpperCase().contains('[FORCE]') ||
          releaseTitle.toUpperCase().contains('[FORCE]');

      String? downloadUrl;
      String? fileName;
      for (final asset in assets) {
        if (asset is Map<String, dynamic>) {
          final name = (asset['name'] ?? '').toString();
          if (name.toLowerCase().endsWith('.exe')) {
            downloadUrl = (asset['browser_download_url'] ?? '').toString();
            fileName = name;
            break;
          }
        }
      }

      if (tagName.isEmpty || downloadUrl == null || downloadUrl.isEmpty) return;

      if (_isNewerVersion(tagName, currentVersion)) {
        if (context.mounted) {
          await _showUpdateDialog(
            context,
            newVersion: tagName,
            notes: releaseNotes,
            downloadUrl: downloadUrl,
            fileName: fileName ?? 'NebrasSoft_Setup_$tagName.exe',
            isForced: isForced,
          );
        }
      } else if (!silent && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('أنت تستخدم أحدث إصدار من النظام (v$currentVersion)')),
        );
      }
    } catch (_) {
      if (!silent && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('لا يوجد اتصال بالإنترنت للتحقق من التحديثات')),
        );
      }
    } finally {
      client.close(force: true);
    }
  }

  static Future<void> _showUpdateDialog(
    BuildContext context, {
    required String newVersion,
    required String notes,
    required String downloadUrl,
    required String fileName,
    required bool isForced,
  }) async {
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => _UpdateDownloadDialog(
        newVersion: newVersion,
        notes: notes,
        downloadUrl: downloadUrl,
        fileName: fileName,
        isForced: isForced,
      ),
    );
  }
}

class _UpdateDownloadDialog extends StatefulWidget {
  final String newVersion;
  final String notes;
  final String downloadUrl;
  final String fileName;
  final bool isForced;

  const _UpdateDownloadDialog({
    required this.newVersion,
    required this.notes,
    required this.downloadUrl,
    required this.fileName,
    required this.isForced,
  });

  @override
  State<_UpdateDownloadDialog> createState() => _UpdateDownloadDialogState();
}

class _UpdateDownloadDialogState extends State<_UpdateDownloadDialog> {
  bool _downloading = false;
  double _progress = 0.0;
  String _statusText = '';
  String? _error;

  Future<void> _startDownloadAndInstall() async {
    setState(() {
      _downloading = true;
      _progress = 0.0;
      _error = null;
      _statusText = 'جاري الاتصال بالسيرفر...';
    });

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      final tempDir = await getTemporaryDirectory();
      final savePath = p.join(tempDir.path, widget.fileName);
      final outFile = File(savePath);

      final req = await client.getUrl(Uri.parse(widget.downloadUrl));
      req.headers.set(HttpHeaders.userAgentHeader, 'NebrasSofT-Pos-Updater');
      final res = await req.close();

      if (res.statusCode != 200) {
        throw Exception('فشل التحميل (كود ${res.statusCode})');
      }

      final totalBytes = res.contentLength;
      int receivedBytes = 0;
      final sink = outFile.openWrite();

      await for (final chunk in res) {
        sink.add(chunk);
        receivedBytes += chunk.length;
        if (mounted) {
          setState(() {
            if (totalBytes > 0) {
              _progress = receivedBytes / totalBytes;
              final pct = (_progress * 100).toStringAsFixed(0);
              final mbDone = (receivedBytes / (1024 * 1024)).toStringAsFixed(1);
              final mbTotal = (totalBytes / (1024 * 1024)).toStringAsFixed(1);
              _statusText = 'جاري التحميل: $pct% ($mbDone / $mbTotal MB)';
            } else {
              final mbDone = (receivedBytes / (1024 * 1024)).toStringAsFixed(1);
              _statusText = 'جاري التحميل: $mbDone MB';
            }
          });
        }
      }

      await sink.flush();
      await sink.close();

      if (mounted) {
        setState(() => _statusText = 'جاري تشغيل التحديث وإعادة تشغيل النظام...');
      }

      // تشغيل مثبّت Inno Setup بوضع صامت، وسيغلق التطبيق القديم ويعيد تشغيل الجديد تلقائياً
      await Process.start(
        savePath,
        ['/SILENT'],
        mode: ProcessStartMode.detached,
      );

      await Future.delayed(const Duration(milliseconds: 500));
      exit(0);
    } catch (e) {
      if (mounted) {
        setState(() {
          _downloading = false;
          _error = 'تعذر إكمال التحديث: $e';
        });
      }
    } finally {
      client.close(force: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !widget.isForced && !_downloading,
      child: Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.white,
          title: Row(
            children: [
              Icon(
                widget.isForced ? Icons.warning_amber_rounded : Icons.system_update_alt_rounded,
                color: widget.isForced ? const Color(0xFFDC2626) : const Color(0xFF1545B5),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  widget.isForced
                      ? 'تحديث إجباري مطلوب (${widget.newVersion})'
                      : 'تحديث جديد متوفر (${widget.newVersion})',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 16.5,
                    color: widget.isForced ? const Color(0xFFDC2626) : Colors.black87,
                  ),
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (widget.isForced)
                  Container(
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFEE2E2),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFFFCA5A5)),
                    ),
                    child: const Text(
                      'هذا التحديث ضروري ولا يمكن متابعة العمل على الإصدار القديم قبل تثبيته.',
                      style: TextStyle(
                        color: Color(0xFF991B1B),
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF3F4F6),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 160),
                    child: SingleChildScrollView(
                      child: Text(
                        widget.notes,
                        style: const TextStyle(fontSize: 13, height: 1.5),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                if (_downloading) ...[
                  LinearProgressIndicator(value: _progress > 0 ? _progress : null),
                  const SizedBox(height: 8),
                  Text(
                    _statusText,
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                  ),
                ],
                if (_error != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    _error!,
                    style: const TextStyle(color: Color(0xFFDC2626), fontSize: 12.5),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            if (!_downloading && !widget.isForced)
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('لاحقاً'),
              ),
            if (!_downloading && widget.isForced)
              TextButton(
                style: TextButton.styleFrom(foregroundColor: const Color(0xFFDC2626)),
                onPressed: () => exit(0),
                child: const Text('إغلاق البرنامج'),
              ),
            FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: const Color(0xFF16A34A)),
              onPressed: _downloading ? null : _startDownloadAndInstall,
              icon: const Icon(Icons.download_rounded),
              label: const Text('تحديث الآن'),
            ),
          ],
        ),
      ),
    );
  }
}
