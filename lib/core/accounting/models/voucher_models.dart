enum VoucherType { receipt, payment } // قبض أو صرف

class VoucherModel {
  final int? id;
  final String voucherNumber;
  final VoucherType type;
  final String voucherDate;
  final int cashOrBankAccountId; // مثلاً الصندوق الرئيسي 1101
  final int counterAccountId; // الحساب المقابل: عميل، مورد، مصروف...
  final double amount;
  final String currencyCode;
  final double exchangeRate;
  final double amountBase;
  final String? paymentMethod; // cash, transfer, check
  final String? referenceNo;
  final String? notes;
  final String createdAt;

  const VoucherModel({
    this.id,
    required this.voucherNumber,
    required this.type,
    required this.voucherDate,
    required this.cashOrBankAccountId,
    required this.counterAccountId,
    required this.amount,
    this.currencyCode = 'YER',
    this.exchangeRate = 1.0,
    required this.amountBase,
    this.paymentMethod = 'cash',
    this.referenceNo,
    this.notes,
    required this.createdAt,
  });

  Map<String, dynamic> toMap() => {
        if (id != null) 'id': id,
        'voucher_number': voucherNumber.trim(),
        'voucher_type': type.name,
        'voucher_date': voucherDate,
        'cash_bank_account_id': cashOrBankAccountId,
        'counter_account_id': counterAccountId,
        'amount': amount,
        'currency_code': currencyCode.toUpperCase().trim(),
        'exchange_rate': exchangeRate,
        'amount_base': amountBase,
        'payment_method': paymentMethod ?? 'cash',
        'reference_no': referenceNo?.trim(),
        'notes': notes?.trim(),
        'created_at': createdAt,
      };

  factory VoucherModel.fromMap(Map<String, dynamic> map) => VoucherModel(
        id: map['id'] as int?,
        voucherNumber: (map['voucher_number'] ?? '').toString(),
        type: VoucherType.values.firstWhere(
          (e) => e.name == (map['voucher_type'] ?? 'receipt'),
          orElse: () => VoucherType.receipt,
        ),
        voucherDate: (map['voucher_date'] ?? '').toString(),
        cashOrBankAccountId: map['cash_bank_account_id'] as int,
        counterAccountId: map['counter_account_id'] as int,
        amount: ((map['amount'] ?? 0.0) as num).toDouble(),
        currencyCode: (map['currency_code'] ?? 'YER').toString(),
        exchangeRate: ((map['exchange_rate'] ?? 1.0) as num).toDouble(),
        amountBase: ((map['amount_base'] ?? 0.0) as num).toDouble(),
        paymentMethod: map['payment_method'] as String?,
        referenceNo: map['reference_no'] as String?,
        notes: map['notes'] as String?,
        createdAt: (map['created_at'] ?? '').toString(),
      );
}
