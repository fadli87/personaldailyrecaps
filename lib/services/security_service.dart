import 'dart:convert';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Service untuk menangani keamanan PIN & Pertanyaan Pemulihan dengan salted SHA-256 hash (per-entry random salt).
class SecurityService {
  static const String keyPinEnabled = 'pin_lock_enabled';
  static const String keyAppPin = 'app_pin';
  static const String keyPinQuestion = 'app_pin_question';
  static const String keyPinAnswer = 'app_pin_answer';

  // Legacy salt v1 (hanya untuk kompatibilitas migrasi dari versi lama)
  static const String _legacySaltV1 = 'sf_daily_pin_salt_2026_';
  static const String _v2Prefix = 'v2:';
  static const int _iterations = 10000;

  static String _generateSaltBase64([int byteLength = 16]) {
    final rng = Random.secure();
    final bytes = List<int>.generate(byteLength, (_) => rng.nextInt(256));
    return base64UrlEncode(bytes);
  }

  /// Menghasilkan hash v2 dengan random salt + SHA-256 iteratif: `v2:<salt>:<digestHex>`.
  static String hashWithSalt(String input, {String? salt}) {
    final effectiveSalt = salt ?? _generateSaltBase64();
    List<int> digest = utf8.encode('$effectiveSalt:$input');
    for (int i = 0; i < _iterations; i++) {
      digest = sha256.convert(digest).bytes;
    }
    final hex = digest.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '$_v2Prefix$effectiveSalt:$hex';
  }

  static bool _constantTimeEquals(String a, String b) {
    if (a.length != b.length) return false;
    int diff = 0;
    for (int i = 0; i < a.length; i++) {
      diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return diff == 0;
  }

  static String _legacyHashV1(String input) {
    final bytes = utf8.encode('$_legacySaltV1$input');
    int hash = 5381;
    for (final int b in bytes) {
      hash = ((hash << 5) + hash) + b;
    }
    return base64Encode(utf8.encode('$hash:$_legacySaltV1:${input.length}'));
  }

  static bool _verifyStoredSecret(String stored, String candidate) {
    if (stored.isEmpty) return false;
    if (stored.startsWith(_v2Prefix)) {
      final parts = stored.split(':');
      if (parts.length != 3) return false;
      final salt = parts[1];
      final expected = hashWithSalt(candidate, salt: salt);
      return _constantTimeEquals(stored, expected);
    }
    // Kompatibilitas legacy plaintext atau hash v1
    return _constantTimeEquals(stored, candidate) ||
        _constantTimeEquals(stored, _legacyHashV1(candidate));
  }

  static Future<bool> isPinLockEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    final enabled = prefs.getBool(keyPinEnabled) ?? false;
    final hasPinValue = (prefs.getString(keyAppPin) ?? '').isNotEmpty;
    return enabled && hasPinValue;
  }

  static Future<bool> hasPin() async {
    final prefs = await SharedPreferences.getInstance();
    final pin = prefs.getString(keyAppPin);
    return pin != null && pin.isNotEmpty;
  }

  static Future<bool> verifyPin(String inputPin) async {
    final prefs = await SharedPreferences.getInstance();
    final savedPin = prefs.getString(keyAppPin) ?? '';
    if (!_verifyStoredSecret(savedPin, inputPin)) {
      return false;
    }
    // Auto-upgrade legacy plaintext/v1 ke hash+salt v2 saat verifikasi berhasil
    if (!savedPin.startsWith(_v2Prefix)) {
      await prefs.setString(keyAppPin, hashWithSalt(inputPin));
    }
    return true;
  }

  static Future<void> savePin(
    String pin, {
    String? question,
    String? answer,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(keyAppPin, hashWithSalt(pin));
    await prefs.setBool(keyPinEnabled, true);
    if (question != null && question.isNotEmpty) {
      await prefs.setString(keyPinQuestion, question);
    }
    if (answer != null && answer.trim().isNotEmpty) {
      await prefs.setString(
        keyPinAnswer,
        hashWithSalt(answer.trim().toLowerCase()),
      );
    }
  }

  static Future<void> setPinLockEnabled(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(keyPinEnabled, enabled);
  }

  static Future<String> getSecurityQuestion() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(keyPinQuestion) ??
        'Pertanyaan Pemulihan belum diatur.';
  }

  static Future<bool> verifyRecoveryAnswer(String inputAnswer) async {
    final prefs = await SharedPreferences.getInstance();
    final savedAnswer = prefs.getString(keyPinAnswer) ?? '';
    final cleanInput = inputAnswer.trim().toLowerCase();
    if (!_verifyStoredSecret(savedAnswer, cleanInput)) {
      return false;
    }
    if (!savedAnswer.startsWith(_v2Prefix)) {
      await prefs.setString(keyPinAnswer, hashWithSalt(cleanInput));
    }
    return true;
  }

  static Future<void> clearAllSecurity() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(keyAppPin);
    await prefs.remove(keyPinQuestion);
    await prefs.remove(keyPinAnswer);
    await prefs.setBool(keyPinEnabled, false);
  }
}
