import 'dart:convert';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../database/database_helper.dart';

class WalletConfigHelper {
  WalletConfigHelper._();

  static Future<String?> pickAndSaveQrImage() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.image,
    );
    final sourcePath = result?.files.single.path;
    if (sourcePath == null || sourcePath.isEmpty) return null;

    final docsDir = await getApplicationDocumentsDirectory();
    final qrDir = Directory(p.join(docsDir.path, 'nebras_pos_qr'));
    if (!await qrDir.exists()) {
      await qrDir.create(recursive: true);
    }

    final ext = p.extension(sourcePath).isEmpty ? '.png' : p.extension(sourcePath);
    final destPath = p.join(
      qrDir.path,
      'qr_${DateTime.now().millisecondsSinceEpoch}$ext',
    );
    final saved = await File(sourcePath).copy(destPath);
    return saved.path;
  }
}

class BackupService {
  BackupService._();

  static Future<Directory> _getBackupDir() async {
    final docsDir = await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(docsDir.path, 'nebras_pos_backups'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  static Future<File> createLocalDatabaseBackup() async {
    final db = await DatabaseHelper.instance.database;
    final backupDir = await _getBackupDir();
    final now = DateTime.now();
    final stamp =
        '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}_'
        '${now.hour.toString().padLeft(2, '0')}${now.minute.toString().padLeft(2, '0')}';
    final destPath = p.join(backupDir.path, 'nebras_pos_backup_$stamp.db');
    return File(db.path).copy(destPath);
  }

  static Future<void> exportAndShareBackup() async {
    final file = await createLocalDatabaseBackup();
    await Share.shareXFiles(
      [XFile(file.path)],
      text: 'نسخة احتياطية لقاعدة بيانات نظام نبراس SofT المحاسبي',
    );
  }

  static Future<File> exportJsonSnapshot() async {
    final db = await DatabaseHelper.instance.database;
    final backupDir = await _getBackupDir();
    final tables = [
      'settings',
      'categories',
      'products',
      'contacts',
      'wallets',
      'invoices',
      'invoice_items',
      'cash_transactions',
      'accounts',
      'journal_entries',
      'journal_lines',
      'vouchers',
    ];

    final snapshot = <String, dynamic>{
      'exported_at': DateTime.now().toIso8601String(),
      'app': 'Nebras SofT Pos',
    };

    for (final table in tables) {
      try {
        snapshot[table] = await db.query(table);
      } catch (_) {
        snapshot[table] = [];
      }
    }

    final filePath = p.join(
      backupDir.path,
      'nebras_pos_snapshot_${DateTime.now().millisecondsSinceEpoch}.json',
    );
    final file = File(filePath);
    await file.writeAsString(
      const JsonEncoder.withIndent('  ').convert(snapshot),
    );
    return file;
  }

  static Future<bool> restoreDatabaseFromFile() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.any,
    );
    final pickedPath = result?.files.single.path;
    if (pickedPath == null || pickedPath.isEmpty) return false;

    final sourceFile = File(pickedPath);
    if (!await sourceFile.exists()) {
      throw Exception('الملف المحدد غير موجود');
    }

    final headerBytes = await sourceFile.openRead(0, 16).first;
    final headerStr = ascii.decode(headerBytes, allowInvalid: true);
    if (!headerStr.startsWith('SQLite format 3')) {
      throw Exception('الملف المختار ليس قاعدة بيانات SQLite صالحة (.db)');
    }

    final db = await DatabaseHelper.instance.database;
    final targetPath = db.path;
    await db.close();
    await sourceFile.copy(targetPath);
    return true;
  }
}
