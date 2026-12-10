import 'package:uuid/uuid.dart';

class Account {
  final String id;
  final String name;
  final String kind; // cash | bank | ewallet | aset | investasi
  final String? walletKey; // shopeefood | grab_kredit | grab_tunai | grab_ovo | cash | bca_utama | bca_cadangan
  final String? assetKey; // identitas stabil produk aset/investasi
  final String? subtype; // emas | reksadana | saham | crypto | obligasi | deposito | lainnya | bebas
  final String? platform; // Bibit | Ajaib | Pegadaian | bebas
  final double? quantity; // opsional untuk produk berunit (gram/lembar/koin)
  final String? unit; // gram | lembar | koin | unit
  final int openingBalance;
  final DateTime? openingDate;
  final DateTime? openingLockedAt;
  final bool isActive;
  final int sortOrder;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? deletedAt;
  final int isSynced;

  const Account({
    required this.id,
    required this.name,
    required this.kind,
    this.walletKey,
    this.assetKey,
    this.subtype,
    this.platform,
    this.quantity,
    this.unit,
    this.openingBalance = 0,
    this.openingDate,
    this.openingLockedAt,
    this.isActive = true,
    this.sortOrder = 0,
    required this.createdAt,
    required this.updatedAt,
    this.deletedAt,
    this.isSynced = 0,
  });

  bool get isOpeningLocked => openingLockedAt != null;
  bool get isAssetOrInvestment => kind == 'aset' || kind == 'investasi';
  bool get isInvestment => kind == 'investasi';

  String get kindText {
    switch (kind) {
      case 'cash':
        return 'Tunai';
      case 'bank':
        return 'Bank';
      case 'ewallet':
        return 'E-Wallet';
      case 'aset':
        return 'Aset';
      case 'investasi':
        return 'Investasi';
      default:
        return kind;
    }
  }

  factory Account.fromMap(Map<String, dynamic> map) {
    int i(dynamic v) => (v as num?)?.toInt() ?? 0;

    return Account(
      id: map['id'] as String,
      name: map['name'] as String,
      kind: map['kind'] as String,
      walletKey: map['wallet_key'] as String?,
      assetKey: map['asset_key'] as String?,
      subtype: map['subtype'] as String?,
      platform: map['platform'] as String?,
      quantity: (map['quantity'] as num?)?.toDouble(),
      unit: map['unit'] as String?,
      openingBalance: i(map['opening_balance']),
      openingDate: map['opening_date'] != null ? DateTime.parse(map['opening_date'] as String) : null,
      openingLockedAt: map['opening_locked_at'] != null ? DateTime.parse(map['opening_locked_at'] as String) : null,
      isActive: map['is_active'] == 1 || map['is_active'] == true,
      sortOrder: i(map['sort_order']),
      createdAt: DateTime.parse(map['created_at'] as String),
      updatedAt: DateTime.parse(map['updated_at'] as String),
      deletedAt: map['deleted_at'] != null
          ? DateTime.parse(map['deleted_at'] as String)
          : null,
      isSynced: i(map['is_synced']),
    );
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'name': name,
        'kind': kind,
        'wallet_key': walletKey,
        'asset_key': assetKey,
        'subtype': subtype,
        'platform': platform,
        'quantity': quantity,
        'unit': unit,
        'opening_balance': openingBalance,
        'opening_date': openingDate?.toIso8601String().split('T').first,
        'opening_locked_at': openingLockedAt?.toIso8601String(),
        'is_active': isActive ? 1 : 0,
        'sort_order': sortOrder,
        'created_at': createdAt.toIso8601String(),
        'updated_at': updatedAt.toIso8601String(),
        'deleted_at': deletedAt?.toIso8601String(),
        'is_synced': isSynced,
      };

  factory Account.create({
    required String name,
    required String kind,
    String? walletKey,
    String? assetKey,
    String? subtype,
    String? platform,
    double? quantity,
    String? unit,
    int openingBalance = 0,
    DateTime? openingDate,
    bool isActive = true,
    int sortOrder = 0,
  }) {
    final now = DateTime.now();
    final id = const Uuid().v4();
    return Account(
      id: id,
      name: name,
      kind: kind,
      walletKey: walletKey,
      assetKey: assetKey ?? ((kind == 'aset' || kind == 'investasi') ? id : null),
      subtype: subtype,
      platform: platform,
      quantity: quantity,
      unit: unit,
      openingBalance: openingBalance,
      openingDate: openingDate,
      isActive: isActive,
      sortOrder: sortOrder,
      createdAt: now,
      updatedAt: now,
    );
  }

  Account copyWith({
    String? id,
    String? name,
    String? kind,
    String? walletKey,
    String? assetKey,
    String? subtype,
    String? platform,
    double? quantity,
    String? unit,
    int? openingBalance,
    DateTime? openingDate,
    DateTime? openingLockedAt,
    bool? isActive,
    int? sortOrder,
    DateTime? createdAt,
    DateTime? updatedAt,
    DateTime? deletedAt,
    int? isSynced,
  }) {
    return Account(
      id: id ?? this.id,
      name: name ?? this.name,
      kind: kind ?? this.kind,
      walletKey: walletKey ?? this.walletKey,
      assetKey: assetKey ?? this.assetKey,
      subtype: subtype ?? this.subtype,
      platform: platform ?? this.platform,
      quantity: quantity ?? this.quantity,
      unit: unit ?? this.unit,
      openingBalance: openingBalance ?? this.openingBalance,
      openingDate: openingDate ?? this.openingDate,
      openingLockedAt: openingLockedAt ?? this.openingLockedAt,
      isActive: isActive ?? this.isActive,
      sortOrder: sortOrder ?? this.sortOrder,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      deletedAt: deletedAt ?? this.deletedAt,
      isSynced: isSynced ?? this.isSynced,
    );
  }
}
