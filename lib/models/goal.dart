import 'package:uuid/uuid.dart';

enum GoalType {
  savings,
  debtPayoff,
  emergencyFund,
  custom;

  String get label {
    switch (this) {
      case GoalType.savings:
        return 'Tabungan Target';
      case GoalType.debtPayoff:
        return 'Pelunasan Hutang';
      case GoalType.emergencyFund:
        return 'Dana Darurat';
      case GoalType.custom:
        return 'Kustom';
    }
  }

  String toDbString() {
    switch (this) {
      case GoalType.savings:
        return 'savings';
      case GoalType.debtPayoff:
        return 'debt_payoff';
      case GoalType.emergencyFund:
        return 'emergency_fund';
      case GoalType.custom:
        return 'custom';
    }
  }

  static GoalType fromDbString(String str) {
    switch (str.toLowerCase()) {
      case 'debt_payoff':
        return GoalType.debtPayoff;
      case 'emergency_fund':
        return GoalType.emergencyFund;
      case 'custom':
        return GoalType.custom;
      default:
        return GoalType.savings;
    }
  }
}

class Goal {
  final String id;
  final String name;
  final GoalType type;
  final int? targetAmount;
  final int? targetMonths;
  final double? targetQuantity;
  final int startAmount;
  final DateTime startDate;
  final DateTime? targetDate;
  final String? icon;
  final String? color;
  final bool showOnHome;
  final String status; // active | paused | achieved | archived
  final DateTime? achievedAt;
  final List<String> linkedAccountIds;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? deletedAt;
  final int isSynced;

  // Calculated fields (tidak disimpan)
  final int currentAmount;

  const Goal({
    required this.id,
    required this.name,
    required this.type,
    this.targetAmount,
    this.targetMonths,
    this.targetQuantity,
    this.startAmount = 0,
    required this.startDate,
    this.targetDate,
    this.icon,
    this.color,
    this.showOnHome = false,
    this.status = 'active',
    this.achievedAt,
    this.linkedAccountIds = const [],
    required this.createdAt,
    required this.updatedAt,
    this.deletedAt,
    this.isSynced = 0,
    this.currentAmount = 0,
  });

  factory Goal.fromMap(Map<String, dynamic> map, {List<String> linked = const [], int current = 0}) {
    int i(dynamic v) => (v as num?)?.toInt() ?? 0;
    return Goal(
      id: map['id'] as String,
      name: map['name'] as String,
      type: GoalType.fromDbString(map['type'] as String),
      targetAmount: map['target_amount'] != null ? i(map['target_amount']) : null,
      targetMonths: map['target_months'] != null ? i(map['target_months']) : null,
      targetQuantity: (map['target_quantity'] as num?)?.toDouble(),
      startAmount: i(map['start_amount']),
      startDate: DateTime.parse(map['start_date'] as String),
      targetDate: map['target_date'] != null ? DateTime.parse(map['target_date'] as String) : null,
      icon: map['icon'] as String?,
      color: map['color'] as String?,
      showOnHome: map['show_on_home'] == 1 || map['show_on_home'] == true,
      status: map['status'] as String? ?? 'active',
      achievedAt: map['achieved_at'] != null ? DateTime.parse(map['achieved_at'] as String) : null,
      linkedAccountIds: linked,
      createdAt: DateTime.parse(map['created_at'] as String),
      updatedAt: DateTime.parse(map['updated_at'] as String),
      deletedAt: map['deleted_at'] != null ? DateTime.parse(map['deleted_at'] as String) : null,
      isSynced: i(map['is_synced']),
      currentAmount: current,
    );
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'name': name,
        'type': type.toDbString(),
        'target_amount': targetAmount,
        'target_months': targetMonths,
        'target_quantity': targetQuantity,
        'start_amount': startAmount,
        'start_date': startDate.toIso8601String().split('T').first,
        'target_date': targetDate?.toIso8601String().split('T').first,
        'icon': icon,
        'color': color,
        'show_on_home': showOnHome ? 1 : 0,
        'status': status,
        'achieved_at': achievedAt?.toIso8601String(),
        'created_at': createdAt.toIso8601String(),
        'updated_at': updatedAt.toIso8601String(),
        'deleted_at': deletedAt?.toIso8601String(),
        'is_synced': isSynced,
      };

  double get progressRatio {
    if (targetAmount == null || targetAmount! <= 0) return 0.0;
    return (currentAmount / targetAmount!).clamp(0.0, 1.0);
  }

  factory Goal.create({
    required String name,
    required GoalType type,
    int? targetAmount,
    DateTime? targetDate,
    bool showOnHome = false,
    List<String> linkedAccountIds = const [],
  }) {
    final now = DateTime.now();
    return Goal(
      id: const Uuid().v4(),
      name: name,
      type: type,
      targetAmount: targetAmount,
      startDate: now,
      targetDate: targetDate,
      showOnHome: showOnHome,
      linkedAccountIds: linkedAccountIds,
      createdAt: now,
      updatedAt: now,
    );
  }
}
