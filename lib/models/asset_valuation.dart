import 'package:uuid/uuid.dart';

class AssetValuation {
  final String id;
  final String accountId;
  final DateTime date;
  final int value;
  final double? quantity;
  final int? unitPrice;
  final String? note;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? deletedAt;
  final int isSynced;

  const AssetValuation({
    required this.id,
    required this.accountId,
    required this.date,
    required this.value,
    this.quantity,
    this.unitPrice,
    this.note,
    required this.createdAt,
    required this.updatedAt,
    this.deletedAt,
    this.isSynced = 0,
  });

  factory AssetValuation.fromMap(Map<String, dynamic> map) {
    return AssetValuation(
      id: map['id'] as String,
      accountId: map['account_id'] as String,
      date: DateTime.parse(map['date'] as String),
      value: (map['value'] as num?)?.toInt() ?? 0,
      quantity: (map['quantity'] as num?)?.toDouble(),
      unitPrice: (map['unit_price'] as num?)?.toInt(),
      note: map['note'] as String?,
      createdAt: DateTime.parse(map['created_at'] as String),
      updatedAt: DateTime.parse(map['updated_at'] as String),
      deletedAt: map['deleted_at'] != null
          ? DateTime.parse(map['deleted_at'] as String)
          : null,
      isSynced: (map['is_synced'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'account_id': accountId,
        'date': date.toIso8601String().split('T').first,
        'value': value,
        'quantity': quantity,
        'unit_price': unitPrice,
        'note': note,
        'created_at': createdAt.toIso8601String(),
        'updated_at': updatedAt.toIso8601String(),
        'deleted_at': deletedAt?.toIso8601String(),
        'is_synced': isSynced,
      };

  factory AssetValuation.create({
    required String accountId,
    required DateTime date,
    required int value,
    double? quantity,
    int? unitPrice,
    String? note,
  }) {
    final now = DateTime.now();
    return AssetValuation(
      id: const Uuid().v4(),
      accountId: accountId,
      date: DateTime(date.year, date.month, date.day),
      value: value,
      quantity: quantity,
      unitPrice: unitPrice,
      note: note,
      createdAt: now,
      updatedAt: now,
    );
  }
}
