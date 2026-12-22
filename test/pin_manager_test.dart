import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sola/services/auth/pin_manager.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Map<String, String> storage;
  late PinManager manager;
  const regular = '1234';
  const duress = '067890';

  setUp(() {
    storage = {};
    FlutterSecureStorage.setMockInitialValues(storage);
    manager = PinManager();
  });

  test('legacy regular PIN remains valid without a duress record', () async {
    storage['sola_pin_salt'] = '000102030405060708090a0b0c0d0e0f';
    storage['sola_pin_hash'] = sha256.convert([
      ...regular.codeUnits,
      for (var i = 0; i < 16; i++) i,
    ]).toString();
    expect(await manager.verifyPin(regular), isTrue);
    expect(await manager.hasDuressPin(), isFalse);
    expect(await manager.verifyDuressPin(duress), isFalse);
    expect(storage, hasLength(2));
  });

  test('one salted record survives reopening and matches only six digits',
      () async {
    await manager.setPin(regular);
    final originals = Map.of(storage);
    await manager.configureDuressPin(regular, duress);
    final key = storage.keys.where((k) => !originals.containsKey(k)).single;
    final fields = storage[key]!.split(':');
    expect(fields.map((s) => s.length), [2, 32, 64, 32, 64]);
    expect(fields[1], isNot(fields[3]));
    expect(storage.values, isNot(contains(duress)));
    final reopened = PinManager();
    expect(await reopened.hasDuressPin(), isTrue);
    expect(await reopened.verifyDuressPin(duress), isTrue);
    for (final wrong in ['0678', '06789', '067891', '0678900', regular]) {
      expect(await reopened.verifyDuressPin(wrong), isFalse);
    }
    expect(await reopened.verifyPin(duress), isFalse);
    expect(await reopened.verifyPin(regular), isTrue);
    await reopened.configureDuressPin(regular, duress);
    expect(storage[key]!.split(':')[1], isNot(fields[1]));
    await reopened.configureDuressPin(regular, '987654');
    expect(await reopened.verifyDuressPin(duress), isFalse);
    expect(await reopened.verifyDuressPin('987654'), isTrue);
    await reopened.configureDuressPin(regular, null);
    expect(storage, originals);
    expect(await reopened.hasDuressPin(), isFalse);
  });

  test('only the regular PIN permits enrollment, replacement or removal',
      () async {
    await expectLater(
        manager.configureDuressPin(regular, duress), throwsArgumentError);
    await manager.setPin(regular);
    await expectLater(
        manager.configureDuressPin('4567', duress), throwsArgumentError);
    expect(await manager.hasDuressPin(), isFalse);
    await manager.configureDuressPin(regular, duress);
    for (final replacement in ['234567', null]) {
      await expectLater(
          manager.configureDuressPin(duress, replacement),
          throwsA(isA<ArgumentError>().having(
              (e) => e.message, 'message', 'Current PIN is incorrect.')));
    }
    expect(await manager.verifyDuressPin(duress), isTrue);
  });

  test('invalid formats leave enrollment unchanged', () async {
    await manager.setPin(regular);
    for (final invalid in [
      '',
      '123',
      '06789',
      '0678901',
      '12ab45',
      '12345 ',
      '１２３４５６'
    ]) {
      await expectLater(
          manager.configureDuressPin(regular, invalid), throwsArgumentError);
    }
    expect(await manager.hasDuressPin(), isFalse);
  });

  for (final pin in ['1234', '12345', '123456']) {
    test(
        'either PIN change rejects matching first four digits for a ${pin.length}-digit PIN',
        () async {
      await manager.setPin(pin);
      await manager.configureDuressPin(pin, duress);
      final before = Map.of(storage);
      final collision = throwsA(isA<ArgumentError>().having(
        (e) => e.message,
        'message',
        contains('first four digits'),
      ));
      await expectLater(manager.configureDuressPin(pin, '123499'), collision);
      await expectLater(
          PinManager().setPin(duress.substring(0, pin.length)), collision);
      expect(storage, before);
      await manager.setPin('7890');
      expect(await manager.verifyPin(pin), isFalse);
      expect(await manager.verifyPin('7890'), isTrue);
      expect(await manager.verifyDuressPin(duress), isTrue);
    });
  }

  test('simultaneous changes cannot admit matching prefixes', () async {
    await manager.setPin(regular);
    final enrollment = manager.configureDuressPin(regular, duress);
    final conflicting = manager.setPin('067811');
    await expectLater(conflicting, throwsArgumentError);
    await enrollment;
    expect(await manager.verifyPin(regular), isTrue);
    expect(await manager.verifyDuressPin(duress), isTrue);
  });

  test('malformed duress data cannot match or replace a regular PIN', () async {
    await manager.setPin(regular);
    storage['sola_duress_pin'] = 'v1:incomplete';
    await expectLater(
        manager.verifyDuressPin(duress), throwsA(isA<PinStorageException>()));
    await expectLater(
        manager.setPin('7890'), throwsA(isA<PinStorageException>()));
    expect(await manager.verifyPin(regular), isTrue);
    await manager.configureDuressPin(regular, null);
    expect(await manager.hasDuressPin(), isFalse);
  });

  test('deletePin removes both records without deleting unrelated data',
      () async {
    await manager.setPin(regular);
    await manager.configureDuressPin(regular, duress);
    storage['unrelated'] = 'keep';
    await manager.deletePin();
    expect(storage, {'unrelated': 'keep'});
    expect(await manager.hasPin(), isFalse);
    expect(await manager.hasDuressPin(), isFalse);
    expect(await manager.verifyPin(regular), isFalse);
    expect(await manager.verifyDuressPin(duress), isFalse);
  });
}
