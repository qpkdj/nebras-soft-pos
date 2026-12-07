enum AccountType { asset, liability, equity, revenue, expense }

enum AccountNature { debit, credit }

class CurrencyModel {
  final int? id;
  final String code; // مثال: YER, SAR, USD
  final String name;
  final String symbol;
  final double exchangeRate; // قيمة الوحدة الواحدة بالعملة الأساسية
  final bool isBase;
  final bool isActive;

  const CurrencyModel({
    this.id,
    required this.code,
    required this.name,
    required this.symbol,
    required this.exchangeRate,
    this.isBase = false,
    this.isActive = true,
  });

  Map<String, dynamic> toMap() => {
        if (id != null) 'id': id,
        'code': code.toUpperCase().trim(),
        'name': name.trim(),
        'symbol': symbol.trim(),
        'exchange_rate': isBase ? 1.0 : exchangeRate,
        'is_base': isBase ? 1 : 0,
        'is_active': isActive ? 1 : 0,
      };

  factory CurrencyModel.fromMap(Map<String, dynamic> map) => CurrencyModel(
        id: map['id'] as int?,
        code: (map['code'] ?? 'YER').toString(),
        name: (map['name'] ?? '').toString(),
        symbol: (map['symbol'] ?? '').toString(),
        exchangeRate: ((map['exchange_rate'] ?? 1.0) as num).toDouble(),
        isBase: (map['is_base'] ?? 0) == 1,
        isActive: (map['is_active'] ?? 1) == 1,
      );
}

class AccountModel {
  final int? id;
  final String code; // مثال: 1101
  final String name;
  final AccountType type;
  final AccountNature nature;
  final int? parentId;
  final bool isPostable; // true للحسابات الفرعية التي تقبل قيوداً مباشرة
  final double openingBalance;

  const AccountModel({
    this.id,
    required this.code,
    required this.name,
    required this.type,
    required this.nature,
    this.parentId,
    this.isPostable = true,
    this.openingBalance = 0.0,
  });

  Map<String, dynamic> toMap() => {
        if (id != null) 'id': id,
        'code': code.trim(),
        'name': name.trim(),
        'account_type': type.name,
        'nature': nature.name,
        'parent_id': parentId,
        'is_postable': isPostable ? 1 : 0,
        'opening_balance': openingBalance,
      };

  factory AccountModel.fromMap(Map<String, dynamic> map) => AccountModel(
        id: map['id'] as int?,
        code: (map['code'] ?? '').toString(),
        name: (map['name'] ?? '').toString(),
        type: AccountType.values.firstWhere(
          (e) => e.name == (map['account_type'] ?? 'asset'),
          orElse: () => AccountType.asset,
        ),
        nature: AccountNature.values.firstWhere(
          (e) => e.name == (map['nature'] ?? 'debit'),
          orElse: () => AccountNature.debit,
        ),
        parentId: map['parent_id'] as int?,
        isPostable: (map['is_postable'] ?? 1) == 1,
        openingBalance: ((map['opening_balance'] ?? 0.0) as num).toDouble(),
      );
}

class JournalLineModel {
  final int accountId;
  final double debit;
  final double credit;
  final String? note;

  const JournalLineModel({
    required this.accountId,
    this.debit = 0.0,
    this.credit = 0.0,
    this.note,
  });
}
