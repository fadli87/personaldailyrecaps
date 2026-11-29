import 'package:uuid/uuid.dart';

enum DebtKind {
  cicilan,
  pinjol,
  paylater,
  kartuKredit,
  hutangOrang,
  lainnya;

  String get label {
    switch (this) {
      case DebtKind.cicilan:
        return 'Cicilan (Motor/Barang)';
      case DebtKind.pinjol:
        return 'Pinjaman Online';
      case DebtKind.paylater:
        return 'Paylater';
      case DebtKind.kartuKredit:
        return 'Kartu Kredit';
      case DebtKind.hutangOrang:
        return 'Hutang ke Orang';
      case DebtKind.lainnya:
        return 'Lainnya';
    }
  }

  String toDbString() {
    switch (this) {
      case DebtKind.cicilan:
        return 'cicilan';
      case DebtKind.pinjol:
        return 'pinjol';
      case DebtKind.paylater:
        return 'paylater';
      case DebtKind.kartuKredit:
        return 'kartu_kredit';
      case DebtKind.hutangOrang:
        return 'hutang_orang';
      case DebtKind.lainnya:
        return 'lainnya';
    }
  }

  static DebtKind fromDbString(String str) {
    switch (str.toLowerCase()) {
      case 'cicilan':
        return DebtKind.cicilan;
      case 'pinjol':
        return DebtKind.pinjol;
      case 'paylater':
        return DebtKind.paylater;
      case 'kartu_kredit':
        return DebtKind.kartuKredit;
      case 'hutang_orang':
        return DebtKind.hutangOrang;
      default:
        return DebtKind.lainnya;
    }
  }
}

class Debt {
  final String id;
  final String name;
  final DebtKind kind;
  final String? creditor;
  final int totalOwed;
  final int? installmentAmount;
  final int? tenorMonths;
  final int? dueDay;
  final String? interestNote;
  final DateTime startDate;
  final String status; // active | paid | paused
  final String? note;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? deletedAt;
  final int isSynced;

  // Calculated fields (tidak disimpan)
  final int remainingOwed;

  const Debt({
    required this.id,
    required this.name,
    required this.kind,
    this.creditor,
    required this.totalOwed,
    this.installmentAmount,
    this.tenorMonths,
    this.dueDay,
    this.interestNote,
    required this.startDate,
    this.status = 'active',
    this.note,
    required this.createdAt,
    required this.updatedAt,
    this.deletedAt,
    this.isSynced = 0,
    this.remainingOwed = 0,
  });

  factory Debt.fromMap(Map<String, dynamic> map, {int remaining = 0}) {
    int i(dynamic v) => (v as num?)?.toInt() ?? 0;
    return Debt(
      id: map['id'] as String,
      name: map['name'] as String,
      kind: DebtKind.fromDbString(map['kind'] as String),
      creditor: map['creditor'] as String?,
      totalOwed: i(map['total_owed']),
      installmentAmount: map['installment_amount'] != null ? i(map['installment_amount']) : null,
      tenorMonths: map['tenor_months'] != null ? i(map['tenor_months']) : null,
      dueDay: map['due_day'] != null ? i(map['due_day']) : null,
      interestNote: map['interest_note'] as String?,
      startDate: DateTime.parse(map['start_date'] as String),
      status: map['status'] as String? ?? 'active',
      note: map['note'] as String?,
      createdAt: DateTime.parse(map['created_at'] as String),
      updatedAt: DateTime.parse(map['updated_at'] as String),
      deletedAt: map['deleted_at'] != null ? DateTime.parse(map['deleted_at'] as String) : null,
      isSynced: i(map['is_synced']),
      remainingOwed: remaining > 0 ? remaining : i(map['total_owed']),
    );
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'name': name,
        'kind': kind.toDbString(),
        'creditor': creditor,
        'total_owed': totalOwed,
        'installment_amount': installmentAmount,
        'tenor_months': tenorMonths,
        'due_day': dueDay,
        'interest_note': interestNote,
        'start_date': startDate.toIso8601String().split('T').first,
        'status': status,
        'note': note,
        'created_at': createdAt.toIso8601String(),
        'updated_at': updatedAt.toIso8601String(),
        'deleted_at': deletedAt?.toIso8601String(),
        'is_synced': isSynced,
      };

  factory Debt.create({
    required String name,
    required DebtKind kind,
    String? creditor,
    required int totalOwed,
    int? installmentAmount,
    int? tenorMonths,
    int? dueDay,
    String? interestNote,
    DateTime? startDate,
    String? note,
  }) {
    final now = DateTime.now();
    return Debt(
      id: const Uuid().v4(),
      name: name,
      kind: kind,
      creditor: creditor,
      totalOwed: totalOwed,
      installmentAmount: installmentAmount,
      tenorMonths: tenorMonths,
      dueDay: dueDay,
      interestNote: interestNote,
      startDate: startDate ?? now,
      status: 'active',
      note: note,
      createdAt: now,
      updatedAt: now,
      remainingOwed: totalOwed,
    );
  }
}

class DebtEntry {
  final String id;
  final String debtId;
  final String entryType; // charge | payment | adjustment
  final int amount;
  final int direction; // 1 | -1
  final DateTime entryDate;
  final String? transactionId;
  final String? note;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? deletedAt;
  final int isSynced;

  const DebtEntry({
    required this.id,
    required this.debtId,
    required this.entryType,
    required this.amount,
    this.direction = 1,
    required this.entryDate,
    this.transactionId,
    this.note,
    required this.createdAt,
    required this.updatedAt,
    this.deletedAt,
    this.isSynced = 0,
  });

  factory DebtEntry.fromMap(Map<String, dynamic> map) {
    int i(dynamic v) => (v as num?)?.toInt() ?? 0;
    return DebtEntry(
      id: map['id'] as String,
      debtId: map['debt_id'] as String,
      entryType: map['entry_type'] as String,
      amount: i(map['amount']),
      direction: i(map['direction']) == -1 ? -1 : 1,
      entryDate: DateTime.parse(map['entry_date'] as String),
      transactionId: map['transaction_id'] as String?,
      note: map['note'] as String?,
      createdAt: DateTime.parse(map['created_at'] as String),
      updatedAt: DateTime.parse(map['updated_at'] as String),
      deletedAt: map['deleted_at'] != null ? DateTime.parse(map['deleted_at'] as String) : null,
      isSynced: i(map['is_synced']),
    );
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'debt_id': debtId,
        'entry_type': entryType,
        'amount': amount,
        'direction': direction,
        'entry_date': entryDate.toIso8601String().split('T').first,
        'transaction_id': transactionId,
        'note': note,
        'created_at': createdAt.toIso8601String(),
        'updated_at': updatedAt.toIso8601String(),
        'deleted_at': deletedAt?.toIso8601String(),
        'is_synced': isSynced,
      };

  factory DebtEntry.createPayment({
    required String debtId,
    required int amount,
    required String transactionId,
    DateTime? entryDate,
    String? note,
  }) {
    final now = DateTime.now();
    return DebtEntry(
      id: const Uuid().v4(),
      debtId: debtId,
      entryType: 'payment',
      amount: amount,
      direction: 1,
      entryDate: entryDate ?? now,
      transactionId: transactionId,
      note: note,
      createdAt: now,
      updatedAt: now,
    );
  }
}
