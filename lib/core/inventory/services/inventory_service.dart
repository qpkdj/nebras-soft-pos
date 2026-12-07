import 'package:sqflite/sqflite.dart';

import '../../../db_helper.dart';
import '../models/inventory_models.dart';

class InventoryService {
  InventoryService._();
  static final InventoryService instance = InventoryService._();

  Future<Database> get _db => DbHelper.instance.database;

  /// جلب وحدات صنف معين
  Future<List<ProductUnitModel>> getUnitsForProduct(int productId) async {
    final db = await _db;
    final rows = await db.query(
      'product_units',
      where: 'product_id = ?',
      whereArgs: [productId],
      orderBy: 'is_base_unit DESC, conversion_factor ASC, id ASC',
    );
    return rows.map((r) => ProductUnitModel.fromMap(r)).toList();
  }

  /// إضافة أو تحديث وحدة لصنف مع ضمان وجود وحدة أساس واحدة على الأقل
  Future<void> upsertProductUnit(ProductUnitModel unit) async {
    if (unit.conversionFactor <= 0) {
      throw ArgumentError('معامل التحويل يجب أن يكون أكبر من صفر');
    }

    final db = await _db;
    await db.transaction((txn) async {
      if (unit.isBaseUnit) {
        await txn.update(
          'product_units',
          {'is_base_unit': 0},
          where: 'product_id = ?',
          whereArgs: [unit.productId],
        );
      }

      if (unit.isDefaultSaleUnit) {
        await txn.update(
          'product_units',
          {'is_default_sale_unit': 0},
          where: 'product_id = ?',
          whereArgs: [unit.productId],
        );
      }

      final data = unit.toMap();
      if (unit.id == null) {
        await txn.insert(
          'product_units',
          data,
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      } else {
        await txn.update(
          'product_units',
          data,
          where: 'id = ?',
          whereArgs: [unit.id],
        );
      }
    });
  }

  /// البحث عن صنف ووحدته المطابقة لأي باركود (تسلسلي / وحدة / صنف)
  Future?> findItemWithUnitByBarcode(String rawCode) async {
    final code = rawCode.trim();
    if (code.isEmpty) return null;
    final db = await _db;

    final unitRows = await db.rawQuery('''
      SELECT p.*, pu.id AS unit_id, pu.unit_name, pu.conversion_factor,
             pu.sale_price AS unit_sale_price,
             pu.sale_price_2 AS unit_sale_price_2,
             pu.sale_price_3 AS unit_sale_price_3,
             pu.cost_price AS unit_cost_price,
             pu.barcode AS matched_barcode
      FROM product_units pu
      INNER JOIN products p ON p.id = pu.product_id
      WHERE pu.barcode = ?
      LIMIT 1
    ''', [code]);

    if (unitRows.isNotEmpty) {
      return {
        ...unitRows.first,
        'match_type': 'unit',
      };
    }

    final legacyMatch = await DbHelper.instance.findProductByAnyBarcode(code);
    if (legacyMatch != null) {
      return {
        ...legacyMatch,
        'match_type': 'legacy',
        'conversion_factor': 1.0,
      };
    }

    return null;
  }

  /// تحويل مخزني بين مستودعين بالوحدة الأساسية
  Future<void> transferStock({
    required int fromWarehouseId,
    required int toWarehouseId,
    required int productId,
    required double quantityBase,
  }) async {
    if (fromWarehouseId == toWarehouseId) {
      throw ArgumentError('يجب اختيار مخزنين مختلفين للتحويل');
    }
    if (quantityBase <= 0) {
      throw ArgumentError('كمية التحويل يجب أن تكون أكبر من صفر');
    }

    final db = await _db;
    await db.transaction((txn) async {
      final sourceRows = await txn.query(
        'warehouse_stock',
        where: 'warehouse_id = ? AND product_id = ?',
        whereArgs: [fromWarehouseId, productId],
        limit: 1,
      );

      final currentQty = sourceRows.isEmpty
          ? 0.0
          : ((sourceRows.first['quantity_base'] ?? 0.0) as num).toDouble();

      if (currentQty < quantityBase) {
        throw StateError(
          'الرصيد المتاح في المخزن المصدر ($currentQty) غير كافٍ للتحويل',
        );
      }

      await txn.update(
        'warehouse_stock',
        {'quantity_base': currentQty - quantityBase},
        where: 'warehouse_id = ? AND product_id = ?',
        whereArgs: [fromWarehouseId, productId],
      );

      final destRows = await txn.query(
        'warehouse_stock',
        where: 'warehouse_id = ? AND product_id = ?',
        whereArgs: [toWarehouseId, productId],
        limit: 1,
      );

      if (destRows.isEmpty) {
        await txn.insert('warehouse_stock', {
          'warehouse_id': toWarehouseId,
          'product_id': productId,
          'quantity_base': quantityBase,
        });
      } else {
        final destQty = ((destRows.first['quantity_base'] ?? 0.0) as num)
            .toDouble();
        await txn.update(
          'warehouse_stock',
          {'quantity_base': destQty + quantityBase},
          where: 'warehouse_id = ? AND product_id = ?',
          whereArgs: [toWarehouseId, productId],
        );
      }
    });
  }
}
