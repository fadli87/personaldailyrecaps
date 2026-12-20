import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sf_daily_recap/services/security_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('savePin menyimpan hash v2 bersalt acak, bukan plaintext', () async {
    await SecurityService.savePin(
      '1234',
      question: 'Kota lahir?',
      answer: 'Jakarta',
    );

    final prefs = await SharedPreferences.getInstance();
    final storedPin = prefs.getString('app_pin');
    final storedAnswer = prefs.getString('app_pin_answer');

    expect(storedPin, isNotNull);
    expect(storedPin, startsWith('v2:'));
    expect(storedPin, isNot('1234'));
    expect(storedPin!.contains('1234'), isFalse);

    expect(storedAnswer, isNotNull);
    expect(storedAnswer, startsWith('v2:'));
    expect(storedAnswer, isNot('jakarta'));
    expect(storedAnswer!.contains('jakarta'), isFalse);

    // Menyimpan PIN yang sama dua kali menghasilkan salt dan digest berbeda
    await SecurityService.savePin('1234');
    final storedPin2 = prefs.getString('app_pin');
    expect(storedPin2, startsWith('v2:'));
    expect(storedPin2, isNot(storedPin));
  });

  test('verifyPin dan verifyRecoveryAnswer memvalidasi input benar & salah',
      () async {
    await SecurityService.savePin(
      '2580',
      question: 'Nama hewan?',
      answer: 'Kucing Putih',
    );

    expect(await SecurityService.hasPin(), isTrue);
    expect(await SecurityService.verifyPin('2580'), isTrue);
    expect(await SecurityService.verifyPin('0000'), isFalse);

    expect(
      await SecurityService.getSecurityQuestion(),
      equals('Nama hewan?'),
    );
    expect(
      await SecurityService.verifyRecoveryAnswer('  kucing putih  '),
      isTrue,
    );
    expect(
      await SecurityService.verifyRecoveryAnswer('anjing'),
      isFalse,
    );
  });

  test('legacy plaintext PIN dan jawaban pemulihan otomatis upgrade ke v2',
      () async {
    SharedPreferences.setMockInitialValues({
      'app_pin': '4321',
      'app_pin_question': 'Makanan favorit?',
      'app_pin_answer': 'bandung',
      'pin_lock_enabled': true,
    });

    // Verifikasi legacy PIN berhasil dan otomatis meng-upgrade ke format v2
    expect(await SecurityService.verifyPin('4321'), isTrue);
    final prefs = await SharedPreferences.getInstance();
    final upgradedPin = prefs.getString('app_pin');
    expect(upgradedPin, startsWith('v2:'));
    expect(await SecurityService.verifyPin('4321'), isTrue);
    expect(await SecurityService.verifyPin('9999'), isFalse);

    // Verifikasi legacy recovery answer berhasil dan otomatis upgrade ke v2
    expect(
      await SecurityService.verifyRecoveryAnswer('  BANDUNG '),
      isTrue,
    );
    final upgradedAnswer = prefs.getString('app_pin_answer');
    expect(upgradedAnswer, startsWith('v2:'));
    expect(await SecurityService.verifyRecoveryAnswer('bandung'), isTrue);
  });

  test('clearAllSecurity menghapus PIN, pertanyaan, jawaban, dan lock flag',
      () async {
    await SecurityService.savePin(
      '7777',
      question: 'Warna favorit?',
      answer: 'Biru',
    );
    await SecurityService.setPinLockEnabled(true);

    expect(await SecurityService.isPinLockEnabled(), isTrue);
    expect(await SecurityService.hasPin(), isTrue);

    await SecurityService.clearAllSecurity();

    expect(await SecurityService.isPinLockEnabled(), isFalse);
    expect(await SecurityService.hasPin(), isFalse);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('app_pin'), isNull);
    expect(prefs.getString('app_pin_question'), isNull);
    expect(prefs.getString('app_pin_answer'), isNull);
  });
}
