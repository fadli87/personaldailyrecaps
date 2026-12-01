import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../logic/ledger_math.dart';

/// Layanan manajemen kategori berkelompok + kategori kustom milik pemilik
/// (Keputusan Pemilik 1 Des 2026 malam).
class CategoryService {
  static const String _prefsKey = 'custom_transaction_categories_v1';

  Future<Map<String, List<String>>> getCustomCategoriesByGroup() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefsKey);
      if (raw == null || raw.isEmpty) return <String, List<String>>{};
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final result = <String, List<String>>{};
      for (final entry in decoded.entries) {
        final list = (entry.value as List<dynamic>)
            .map((e) => e.toString().trim())
            .where((e) => e.isNotEmpty)
            .toList();
        result[entry.key] = list;
      }
      return result;
    } catch (_) {
      return <String, List<String>>{};
    }
  }

  /// Mengembalikan peta lengkap kelompok -> daftar kategori (default + kustom tanpa duplikat).
  Future<Map<String, List<String>>> getAllCategoriesByGroup() async {
    final custom = await getCustomCategoriesByGroup();
    final merged = <String, List<String>>{};
    for (final group in CategoryGroups.allGroups) {
      final base = List<String>.from(
        CategoryGroups.defaultCategories[group] ?? const <String>[],
      );
      final extras = custom[group] ?? const <String>[];
      for (final item in extras) {
        final exists =
            base.any((b) => b.toLowerCase() == item.trim().toLowerCase());
        if (!exists && item.trim().isNotEmpty) {
          base.add(item.trim());
        }
      }
      merged[group] = base;
    }
    return merged;
  }

  Future<void> addCustomCategory({
    required String group,
    required String name,
  }) async {
    final cleaned = name.trim();
    if (cleaned.isEmpty) {
      throw ArgumentError('Nama kategori tidak boleh kosong.');
    }
    if (!CategoryGroups.allGroups.contains(group)) {
      throw ArgumentError('Kelompok kategori tidak valid: $group');
    }

    final custom = await getCustomCategoriesByGroup();
    final defaults =
        CategoryGroups.defaultCategories[group] ?? const <String>[];
    final current = List<String>.from(custom[group] ?? const <String>[]);

    final alreadyExists = defaults
            .any((d) => d.toLowerCase() == cleaned.toLowerCase()) ||
        current.any((c) => c.toLowerCase() == cleaned.toLowerCase());
    if (!alreadyExists) {
      current.add(cleaned);
      custom[group] = current;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefsKey, jsonEncode(custom));
    }
  }

  /// Menemukan kelompok tempat suatu kategori berada (null bila tidak ditemukan).
  String? findGroupForCategory(
    String? category,
    Map<String, List<String>> allByGroup,
  ) {
    if (category == null || category.trim().isEmpty) return null;
    final lower = category.trim().toLowerCase();
    for (final entry in allByGroup.entries) {
      for (final item in entry.value) {
        if (item.toLowerCase() == lower) {
          return entry.key;
        }
      }
    }
    // Heuristik kompatibilitas untuk kategori lama (mis. 'Gapok', 'Penghasilan ojol')
    if (lower.contains('gaji') ||
        lower.contains('gapok') ||
        lower.contains('insentif') ||
        lower.contains('ojol')) {
      return CategoryGroups.pemasukanKerja;
    }
    if (isVehicleCostCategory(lower)) {
      return CategoryGroups.biayaKendaraan;
    }
    if (isDebtPaymentCategory(lower) ||
        isCashDiffCategory(lower) ||
        lower.contains('bunga') ||
        lower.contains('denda')) {
      return CategoryGroups.khusus;
    }
    return CategoryGroups.pribadi;
  }
}
