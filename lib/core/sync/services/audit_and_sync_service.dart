import 'dart:convert';
import 'package:sqflite/sqflite.dart';

import '../../../db_helper.dart';

class AuditAndSyncService {
  AuditAndSyncService._();
  static final AuditAndSyncService instance = AuditAndSyncService._();

  Future<Database> get _db => DbHelper.instance.database;

  /// تسجيل عملية في سجل الرقابة وإضافتها لطابور المزامنة عند الحاجة
  Future<void> logAction({
    required String action,
    required String entityType,
    String? entityId,
    String? actorRole,
    Map<String, dynamic>? details,
    bool enqueueForSync = true,
  }) async {
    final db = await _db;
    final nowIso = DateTime.now().toIso8601String();
    final detailsJson = details == null ? null : jsonEncode(details);

    await db.transaction((txn) async {
      await txn.insert('audit_logs', {
        'action': action.trim(),
        'entity_type': entityType.trim(),
        'entity_id': entityId,
        'actor_role': actorRole ?? 'system',
        'details_json': detailsJson,
        'created_at': nowIso,
      });

      if (enqueueForSync) {
        await txn.insert('sync_queue', {
          'entity_type': entityType.trim(),
          'entity_id': entityId,
          'operation': action.trim(),
          'payload_json': detailsJson ?? '{}',
          'status': 'pending',
          'retry_count': 0,
          'created_at': nowIso,
        });
      }
    });
  }

  /// جلب العمليات المعلقة في طابور المزامنة
  Future<List>> getPendingSyncItems({int limit = 50}) async {
    final db = await _db;
    return await db.query(
      'sync_queue',
      where: "status IN ('pending', 'failed')",
      orderBy: 'id ASC',
      limit: limit,
    );
  }

  /// تعليم عنصر كمزامن بنجاح أو تسجيل محاولة فاشلة
  Future<void> markSyncResult({
    required int queueId,
    required bool success,
    String? errorMessage,
  }) async {
    final db = await _db;
    if (success) {
      await db.update(
        'sync_queue',
        {
          'status': 'synced',
          'error_message': null,
          'synced_at': DateTime.now().toIso8601String(),
        },
        where: 'id = ?',
        whereArgs: [queueId],
      );
    } else {
      await db.rawUpdate('''
        UPDATE sync_queue
        SET status = 'failed',
            retry_count = retry_count + 1,
            error_message = ?
        WHERE id = ?
      ''', [errorMessage ?? 'Sync error', queueId]);
    }
  }
}
