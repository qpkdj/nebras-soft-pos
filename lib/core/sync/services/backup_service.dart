import 'dart:convert';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../database/database_helper.dart';
import '../database/db_schema.dart';

class BackupService {
  BackupService._();

  /// إنشاء نسخة احتياطية كاملة من ملف SQLite وإرجاع مسارها
  static Future<File> createLocalDatabaseBackup() async {
    final sourcePath = await DatabaseHelper.instance.getDatabaseFilePath();
    final sourceFile = File(sourcePath);

    final docsDir = await getApplicationDocumentsDirectory();
    final backupDir = Directory(p.join(docsDir.path, 'NebrasSofT_Backups'));
    if (!await backupDir.exists()) {
      await backupDir.create(recursive: true);
    }

    final now = DateTime.now();
    final stamp =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}_'
        '${now.hour.toString().padLeft(2, '0')}-${now.minute.toString().padLeft(2, '0')}';
    final destPath = p.join(backupDir.path, 'NebrasPos_Backup_$stamp.db');

    return sourceFile.copy(destPath);
  }

  /// مشاركة النسخة الاحتياطية عبر واتساب / تليجرام / البريد
  static Future<void> exportAndShareBackup() async {
    final backupFile = await createLocalDatabaseBackup();
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(backupFile.path)],
        text: 'نسخة احتياطية لقاعدة بيانات النظام المحاسبي - نبراس SofT',
      ),
    );
  }

  /// تصدير لقطة JSON شاملة قابلة للقراءة والمراجعة
  static Future<File> exportJsonSnapshot() async {
    final db = await DatabaseHelper.instance.database;
    final snapshot = <String, dynamic>{
      'exported_at': DateTime.now().toIso8601String(),
      'settings': await db.query(DbSchema.tableSettings),
      'categories': await db.query(DbSchema.tableCategories),
      'products': await db.query(DbSchema.tableProducts),
      'contacts': await db.query(DbSchema.tableContacts),
      'invoices': await db.query(DbSchema.tableInvoices),
      'invoice_items': await db.query(DbSchema.tableInvoiceItems),
      'cash_transactions': await db.query(DbSchema.tableCashTransactions),
      'wallets': await db.query(DbSchema.tableWallets),
      'accounts': await db.query(DbSchema.tableAccounts),
      'journal_entries': await db.query(DbSchema.tableJournalEntries),
      'journal_lines': await db.query(DbSchema.tableJournalLines),
      'vouchers': await db.query(DbSchema.tableVouchers),
    };

    final docsDir = await getApplicationDocumentsDirectory();
    final backupDir = Directory(p.join(docsDir.path, 'NebrasSofT_Backups'));
    if (!await backupDir.exists()) {
      await backupDir.create(recursive: true);
    }

    final file = File(
      p.join(
        backupDir.path,
        'NebrasPos_Snapshot_${DateTime.now().millisecondsSinceEpoch}.json',
      ),
    );
    await file.writeAsString(const JsonEncoder.withIndent('  ').convert(snapshot));
    return file;
  }

  /// استعادة قاعدة البيانات من ملف .db خارجي بأمان
  static Future<bool> restoreDatabaseFromFile() async {
    final picked = await FilePicker.platform.pickFiles(type: FileType.any);
    final filePath = picked?.files.single.path;
    if (filePath == null || filePath.trim().isEmpty) return false;

    final pickedFile = File(filePath);
    if (!await pickedFile.exists()) return false;

    // التحقق من ترويسة ملف SQLite القياسية (SQLite format 3)
    final headerBytes = await pickedFile.openRead(0, 16).first;
    final headerStr = ascii.decode(headerBytes, allowInvalid: true);
    if (!headerStr.startsWith('SQLite format 3')) {
      throw const FormatException('الملف المختار ليس ملف قاعدة بيانات SQLite صالحاً.');
    }

    final targetPath = await DatabaseHelper.instance.getDatabaseFilePath();
    await DatabaseHelper.instance.closeDatabase();

    await pickedFile.copy(targetPath);
    // إعادة فتح القاعدة للتحقق من سلامتها
    await DatabaseHelper.instance.database;
    return true;
  }
}

class WalletConfigHelper {
  WalletConfigHelper._();

  /// اختيار صورة باركود QR للمحفظة الإلكترونية وحفظها محلياً
  static Future<String?> pickAndSaveQrImage() async {
    final picked = await FilePicker.platform.pickFiles(type: FileType.image);
    final filePath = picked?.files.single.path;
    if (filePath == null || filePath.trim().isEmpty) return null;

    final src = File(filePath);
    if (!await src.exists()) return null;

    final docsDir = await getApplicationDocumentsDirectory();
    final qrDir = Directory(p.join(docsDir.path, 'NebrasSofT_WalletQRs'));
    if (!await qrDir.exists()) {
      await qrDir.create(recursive: true);
    }

    final ext = p.extension(filePath).isEmpty ? '.png' : p.extension(filePath);
    final destPath = p.join(
      qrDir.path,
      'wallet_qr_${DateTime.now().millisecondsSinceEpoch}$ext',
    );
    final saved = await src.copy(destPath);
    return saved.path;
  }
}
