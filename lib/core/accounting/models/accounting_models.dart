class AccountModel {
  final int? id;
  final String code;
  final String name;
  final String type; // asset, liability, equity, revenue, expense
  final String? parentCode;
  final bool isSystem;
  final String? createdAt;

  const AccountModel({
    this.id,
    required this.code,
    required this.name,
    required this.type,
    this.parentCode,
    this.isSystem = false,
    this.createdAt,
  });

  factory AccountModel.fromMap(Map<String, dynamic> map) {
    return AccountModel(
      id: map['id'] as int?,
      code: (map['code'] ?? '').toString(),
      name: (map['name'] ?? '').toString(),
      type: (map['type'] ?? 'asset').toString(),
      parentCode: map['parent_code']?.toString(),
      isSystem: ((map['is_system'] as num?)?.toInt() ?? 0) == 1,
      createdAt: map['created_at']?.toString(),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      if (id != null) 'id': id,
      'code': code.trim(),
      'name': name.trim(),
      'type': type.trim(),
      'parent_code': parentCode,
      'is_system': isSystem ? 1 : 0,
      'created_at': createdAt ?? DateTime.now().toIso8601String(),
    };
  }

  String get typeArabic {
    switch (type) {
      case 'asset':
        return 'أصول';
      case 'liability':
        return 'التزامات';
      case 'equity':
        return 'حقوق ملكية';
      case 'revenue':
        return 'إيرادات';
      case 'expense':
        return 'مصروفات وتكاليف';
      default:
        return type;
    }
  }
}

class JournalLineModel {
  final int? id;
  final int? entryId;
  final String accountCode;
  final String accountName;
  final double debit;
  final double credit;
  final String? memo;

  const JournalLineModel({
    this.id,
    this.entryId,
    required this.accountCode,
    required this.accountName,
    this.debit = 0.0,
    this.credit = 0.0,
    this.memo,
  });

  factory JournalLineModel.fromMap(Map<String, dynamic> map) {
    return JournalLineModel(
      id: map['id'] as int?,
      entryId: map['entry_id'] as int?,
      accountCode: (map['account_code'] ?? '').toString(),
      accountName: (map['account_name'] ?? '').toString(),
      debit: (map['debit'] as num?)?.toDouble() ?? 0.0,
      credit: (map['credit'] as num?)?.toDouble() ?? 0.0,
      memo: map['memo']?.toString(),
    );
  }

  Map<String, dynamic> toMap({int? overrideEntryId}) {
    return {
      if (id != null) 'id': id,
      'entry_id': overrideEntryId ?? entryId,
      'account_code': accountCode,
      'account_name': accountName,
      'debit': debit,
      'credit': credit,
      'memo': memo ?? '',
    };
  }
}

class JournalEntryModel {
  final int? id;
  final String entryNumber;
  final String entryDate;
  final String description;
  final String? referenceType; // sale, purchase, voucher, manual
  final int? referenceId;
  final String? createdAt;
  final List<JournalLineModel> lines;

  const JournalEntryModel({
    this.id,
    required this.entryNumber,
    required this.entryDate,
    required this.description,
    this.referenceType,
    this.referenceId,
    this.createdAt,
    this.lines = const [],
  });

  factory JournalEntryModel.fromMap(
    Map<String, dynamic> map, {
    List<JournalLineModel> lines = const [],
  }) {
    return JournalEntryModel(
      id: map['id'] as int?,
      entryNumber: (map['entry_number'] ?? '').toString(),
      entryDate: (map['entry_date'] ?? '').toString(),
      description: (map['description'] ?? '').toString(),
      referenceType: map['reference_type']?.toString(),
      referenceId: map['reference_id'] as int?,
      createdAt: map['created_at']?.toString(),
      lines: lines,
    );
  }
}

class VoucherModel {
  final int? id;
  final String voucherNumber;
  final String type; // receipt (سند قبض), payment (سند صرف)
  final String? partyType; // customer, supplier, general
  final int? partyId;
  final String partyName;
  final double amount;
  final String paymentChannel; // cash, wallet
  final String accountCode;
  final String notes;
  final String createdAt;

  const VoucherModel({
    this.id,
    required this.voucherNumber,
    required this.type,
    this.partyType,
    this.partyId,
    required this.partyName,
    required this.amount,
    this.paymentChannel = 'cash',
    required this.accountCode,
    this.notes = '',
    required this.createdAt,
  });

  factory VoucherModel.fromMap(Map<String, dynamic> map) {
    return VoucherModel(
      id: map['id'] as int?,
      voucherNumber: (map['voucher_number'] ?? '').toString(),
      type: (map['type'] ?? 'receipt').toString(),
      partyType: map['party_type']?.toString(),
      partyId: map['party_id'] as int?,
      partyName: (map['party_name'] ?? '').toString(),
      amount: (map['amount'] as num?)?.toDouble() ?? 0.0,
      paymentChannel: (map['payment_channel'] ?? 'cash').toString(),
      accountCode: (map['account_code'] ?? '').toString(),
      notes: (map['notes'] ?? '').toString(),
      createdAt: (map['created_at'] ?? '').toString(),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      if (id != null) 'id': id,
      'voucher_number': voucherNumber,
      'type': type,
      'party_type': partyType,
      'party_id': partyId,
      'party_name': partyName,
      'amount': amount,
      'payment_channel': paymentChannel,
      'account_code': accountCode,
      'notes': notes,
      'created_at': createdAt,
    };
  }
}
