class ProductUnitModel {
  final int? id;
  final int productId;
  final String unitName; // مثال: حبة، باكت، كرتون
  final String? barcode;
  final double conversionFactor; // عدد الوحدات الأساسية داخل هذه الوحدة
  final double salePrice;
  final double salePrice2;
  final double salePrice3;
  final double costPrice;
  final bool isBaseUnit;
  final bool isDefaultSaleUnit;

  const ProductUnitModel({
    this.id,
    required this.productId,
    required this.unitName,
    this.barcode,
    this.conversionFactor = 1.0,
    this.salePrice = 0.0,
    this.salePrice2 = 0.0,
    this.salePrice3 = 0.0,
    this.costPrice = 0.0,
    this.isBaseUnit = false,
    this.isDefaultSaleUnit = false,
  });

  Map<String, dynamic> toMap() => {
        if (id != null) 'id': id,
        'product_id': productId,
        'unit_name': unitName.trim(),
        'barcode': barcode?.trim().isEmpty == true ? null : barcode?.trim(),
        'conversion_factor': isBaseUnit ? 1.0 : conversionFactor,
        'sale_price': salePrice,
        'sale_price_2': salePrice2,
        'sale_price_3': salePrice3,
        'cost_price': costPrice,
        'is_base_unit': isBaseUnit ? 1 : 0,
        'is_default_sale_unit': isDefaultSaleUnit ? 1 : 0,
      };

  factory ProductUnitModel.fromMap(Map<String, dynamic> map) => ProductUnitModel(
        id: map['id'] as int?,
        productId: map['product_id'] as int,
        unitName: (map['unit_name'] ?? '').toString(),
        barcode: map['barcode'] as String?,
        conversionFactor: ((map['conversion_factor'] ?? 1.0) as num).toDouble(),
        salePrice: ((map['sale_price'] ?? 0.0) as num).toDouble(),
        salePrice2: ((map['sale_price_2'] ?? 0.0) as num).toDouble(),
        salePrice3: ((map['sale_price_3'] ?? 0.0) as num).toDouble(),
        costPrice: ((map['cost_price'] ?? 0.0) as num).toDouble(),
        isBaseUnit: (map['is_base_unit'] ?? 0) == 1,
        isDefaultSaleUnit: (map['is_default_sale_unit'] ?? 0) == 1,
      );
}

class WarehouseModel {
  final int? id;
  final String code;
  final String name;
  final String? location;
  final bool isDefault;
  final bool isActive;

  const WarehouseModel({
    this.id,
    required this.code,
    required this.name,
    this.location,
    this.isDefault = false,
    this.isActive = true,
  });

  Map<String, dynamic> toMap() => {
        if (id != null) 'id': id,
        'code': code.trim(),
        'name': name.trim(),
        'location': location?.trim(),
        'is_default': isDefault ? 1 : 0,
        'is_active': isActive ? 1 : 0,
      };

  factory WarehouseModel.fromMap(Map<String, dynamic> map) => WarehouseModel(
        id: map['id'] as int?,
        code: (map['code'] ?? '').toString(),
        name: (map['name'] ?? '').toString(),
        location: map['location'] as String?,
        isDefault: (map['is_default'] ?? 0) == 1,
        isActive: (map['is_active'] ?? 1) == 1,
      );
}
