import 'dart:convert';

/// Daftar pecahan uang Rupiah (kertas & koin) untuk penghitungan Audit Kas.
const List<int> kRupiahDenominations = <int>[
  100000,
  50000,
  20000,
  10000,
  5000,
  2000,
  1000,
  500,
  200,
  100,
];

/// Riwayat Audit Kas (membandingkan hitungan fisik vs saldo dompet Tunai ledger).
class CashAudit {
  final String id;
  final DateTime tanggal;
  final int physicalTotal;
  final int ledgerTotal;
  final int diff; // physicalTotal - ledgerTotal
  final String status; // 'matched' | 'adjusted'
  final String? transactionId;
  final Map<int, int> denominations;
  final String? note;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? deletedAt;
  final bool isSynced;

  const CashAudit({
    required this.id,
    required this.tanggal,
    required this.physicalTotal,
    required this.ledgerTotal,
    required this.diff,
    required this.status,
    this.transactionId,
    this.denominations = const <int, int>{},
    this.note,
    required this.createdAt,
    required this.updatedAt,
    this.deletedAt,
    this.isSynced = false,
  });

  bool get isMatched => status == 'matched';

  static int computePhysicalTotal(Map<int, int> counts) {
    int total = 0;
    for (final entry in counts.entries) {
      if (entry.key > 0 && entry.value > 0) {
        total += entry.key * entry.value;
      }
    }
    return total;
  }

  static String encodeDenominations(Map<int, int> counts) {
    final map = <String, int>{};
    for (final entry in counts.entries) {
      if (entry.value > 0) {
        map[entry.key.toString()] = entry.value;
      }
    }
    return jsonEncode(map);
  }

  static Map<int, int> decodeDenominations(String? raw) {
    if (raw == null || raw.trim().isEmpty) return <int, int>{};
    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final result = <int, int>{};
      for (final entry in decoded.entries) {
        final denom = int.tryParse(entry.key);
        final qty = (entry.value as num?)?.toInt() ?? 0;
        if (denom != null && qty > 0) {
          result[denom] = qty;
        }
      }
      return result;
    } catch (_) {
      return <int, int>{};
    }
  }

  factory CashAudit.fromMap(Map<String, dynamic> map) {
    return CashAudit(
      id: map['id'] as String,
      tanggal: DateTime.parse(map['tanggal'] as String),
      physicalTotal: (map['physical_total'] as num).toInt(),
      ledgerTotal: (map['ledger_total'] as num).toInt(),
      diff: (map['diff'] as num).toInt(),
      status: map['status'] as String,
      transactionId: map['transaction_id'] as String?,
      denominations: decodeDenominations(map['denominations_json'] as String?),
      note: map['note'] as String?,
      createdAt: DateTime.parse(map['created_at'] as String),
      updatedAt: DateTime.parse(map['updated_at'] as String),
      deletedAt: map['deleted_at'] != null
          ? DateTime.parse(map['deleted_at'] as String)
          : null,
      isSynced: (map['is_synced'] as num?)?.toInt() == 1,
    );
  }

  Map<String, dynamic> toMap() {
    return <String, dynamic>{
      'id': id,
      'tanggal': tanggal.toIso8601String().split('T').first,
      'physical_total': physicalTotal,
      'ledger_total': ledgerTotal,
      'diff': diff,
      'status': status,
      'transaction_id': transactionId,
      'denominations_json': encodeDenominations(denominations),
      'note': note,
      'created_at': createdAt.toIso8601String(),
      'updated_at': updatedAt.toIso8601String(),
      'deleted_at': deletedAt?.toIso8601String(),
      'is_synced': isSynced ? 1 : 0,
    };
  }
}
