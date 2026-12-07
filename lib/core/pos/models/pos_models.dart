enum PriceTier { retail, halfWholesale, wholesale }

class PosCartItem {
  final int productId;
  final String name;
  final String? barcode;
  final int? unitId;
  final String unitName;
  final double conversionFactor;
  final double qty;
  final double unitPrice;
  final double costPrice;
  final PriceTier priceTier;
  final bool isSerial;

  const PosCartItem({
    required this.productId,
    required this.name,
    this.barcode,
    this.unitId,
    this.unitName = 'حبة',
    this.conversionFactor = 1.0,
    required this.qty,
    required this.unitPrice,
    this.costPrice = 0.0,
    this.priceTier = PriceTier.retail,
    this.isSerial = false,
  });

  double get lineTotal => qty * unitPrice;
  double get lineCost => qty * costPrice;
  bool get isBelowCost => costPrice > 0 && unitPrice < costPrice;

  Map<String, dynamic> toMap() => {
        'product_id': productId,
        'name': name,
        'barcode': barcode,
        'unit_id': unitId,
        'unit_name': unitName,
        'conversion_factor': conversionFactor,
        'qty': qty,
        'unit_price': unitPrice,
        'cost_price': costPrice,
        'price_tier': priceTier.name,
        'is_serial': isSerial,
      };

  factory PosCartItem.fromMap(Map<String, dynamic> map) => PosCartItem(
        productId: map['product_id'] as int,
        name: (map['name'] ?? '').toString(),
        barcode: map['barcode'] as String?,
        unitId: map['unit_id'] as int?,
        unitName: (map['unit_name'] ?? 'حبة').toString(),
        conversionFactor: ((map['conversion_factor'] ?? 1.0) as num).toDouble(),
        qty: ((map['qty'] ?? 1.0) as num).toDouble(),
        unitPrice: ((map['unit_price'] ?? 0.0) as num).toDouble(),
        costPrice: ((map['cost_price'] ?? 0.0) as num).toDouble(),
        priceTier: PriceTier.values.firstWhere(
          (e) => e.name == (map['price_tier'] ?? 'retail'),
          orElse: () => PriceTier.retail,
        ),
        isSerial: map['is_serial'] == true || map['is_serial'] == 1,
      );
}

class SplitPaymentInput {
  final double cashAmount;
  final double transferAmount;
  final double creditAmount;
  final int? cashAccountId;
  final int? bankAccountId;
  final int? customerAccountId;

  const SplitPaymentInput({
    this.cashAmount = 0.0,
    this.transferAmount = 0.0,
    this.creditAmount = 0.0,
    this.cashAccountId,
    this.bankAccountId,
    this.customerAccountId,
  });

  double get totalPaidAndCredit => cashAmount + transferAmount + creditAmount;
}
