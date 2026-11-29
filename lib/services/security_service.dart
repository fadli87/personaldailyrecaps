import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

/// Service untuk menangani keamanan PIN & Pertanyaan Pemulihan dengan salt hash
class SecurityService {
  static const String keyPinEnabled = 'pin_lock_enabled';
  static const String keyAppPin = 'app_pin';
  static const String keyPinQuestion = 'app_pin_question';
  static const String keyPinAnswer = 'app_pin_answer';

  // Salt tetap sederhana untuk mengamankan penyimpanan lokal
  static const String _salt = 'sf_daily_pin_salt_2026_';

  static String _hash(String input) {
    final bytes = utf8.encode('$_salt$input');
    // Simple fast DJB2-like / 64-bit folding hash string if crypto package is omitted
    int hash = 5381;
    for (int b in bytes) {
      hash = ((hash << 5) + hash) + b;
    }
    return base64Encode(utf8.encode('$hash:$_salt:${input.length}'));
  }

  static Future<bool> isPinLockEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    final enabled = prefs.getBool(keyPinEnabled) ?? false;
    final hasPinValue = prefs.getString(keyAppPin) != null;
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
    if (savedPin.isEmpty) return false;
    // Dukung kompatibilitas hash baru & legacy plaintext
    if (savedPin == inputPin || savedPin == _hash(inputPin)) {
      return true;
    }
    return false;
  }

  static Future<void> savePin(
    String pin, {
    String? question,
    String? answer,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(keyAppPin, _hash(pin));
    await prefs.setBool(keyPinEnabled, true);
    if (question != null && question.isNotEmpty) {
      await prefs.setString(keyPinQuestion, question);
    }
    if (answer != null && answer.isNotEmpty) {
      await prefs.setString(keyPinAnswer, _hash(answer.trim().toLowerCase()));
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
    if (savedAnswer.isEmpty) return false;
    final cleanInput = inputAnswer.trim().toLowerCase();
    return savedAnswer == cleanInput || savedAnswer == _hash(cleanInput);
  }

  static Future<void> clearAllSecurity() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(keyAppPin);
    await prefs.remove(keyPinQuestion);
    await prefs.remove(keyPinAnswer);
    await prefs.setBool(keyPinEnabled, false);
  }
}
