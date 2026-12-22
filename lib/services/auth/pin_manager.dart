import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

typedef _DuressRecord = ({
  Uint8List salt,
  Uint8List digest,
  Uint8List prefixSalt,
  Uint8List prefixDigest,
});

/// Manages PIN creation and verification for the Cara app lock screen.
///
/// PINs are never stored in plaintext. A cryptographically random 16-byte
/// salt is generated at [setPin] time; the PIN string code units are
/// concatenated with the salt bytes and hashed with SHA-256. Both the
/// resulting hash and the salt are persisted in hardware-backed secure storage.
///
/// PIN lifecycle:
/// - First launch  : [setPin] called during onboarding PIN setup.
/// - Auth          : [verifyPin] called on lock screen entry.
/// - Change PIN    : call [verifyPin] first, then [setPin] with the new PIN.
/// - Delete data   : [deletePin] removes both PINs.
class PinManager {
  PinManager({FlutterSecureStorage? storage})
      : _storage = storage ??
            const FlutterSecureStorage(
              aOptions: _androidOptions,
              iOptions: _iosOptions,
            );

  static const String _hashStorageKey = 'sola_pin_hash';
  static const String _saltStorageKey = 'sola_pin_salt';
  static const _duressStorageKey = 'sola_duress_pin';
  static final _regularFormat = RegExp(r'^[0-9]{4,6}$');
  static final _duressFormat = RegExp(r'^[0-9]{6}$');
  static const _collision = 'Choose a PIN with different first four digits.';

  /// Salt length in bytes. 16 bytes = 128 bits of entropy.
  static const int _saltLength = 16;

  static const AndroidOptions _androidOptions = AndroidOptions(
    resetOnError: false,
    migrateOnAlgorithmChange: true,
    keyCipherAlgorithm:
        KeyCipherAlgorithm.RSA_ECB_OAEPwithSHA_256andMGF1Padding,
    storageCipherAlgorithm: StorageCipherAlgorithm.AES_GCM_NoPadding,
  );

  static const IOSOptions _iosOptions = IOSOptions(
    accessibility: KeychainAccessibility.first_unlock,
    synchronizable: false,
  );

  final FlutterSecureStorage _storage;

  // Serialize validation and writes on the shared manager. A simultaneous
  // change of both PINs must see the other change before accepting a prefix.
  Future<void> _pending = Future.value();

  Future<void> _mutate(Future<void> Function() change) {
    final result = _pending.then((_) => change());
    _pending = result.catchError((Object _) {});
    return result;
  }

  // -------------------------------------------------------------------------
  // Public API
  // -------------------------------------------------------------------------

  /// Creates or replaces the PIN.
  ///
  /// Generates a fresh cryptographically random 16-byte salt, derives
  /// SHA-256(pin_bytes + salt), and persists both the hash and salt to
  /// hardware-backed secure storage. Any previously stored PIN is overwritten.
  ///
  /// Throws a [PinStorageException] if the secure storage write fails.
  Future<void> setPin(String pin) => _mutate(() async {
        if (!_regularFormat.hasMatch(pin)) {
          throw ArgumentError('Enter a PIN with 4 to 6 digits.');
        }
        final duress = await _readDuress();
        if (duress != null &&
            _secureCompare(
              _hashPin(pin.substring(0, 4), duress.prefixSalt),
              duress.prefixDigest,
            )) {
          throw ArgumentError(_collision);
        }

        final salt = _generateSalt();
        final hash = _hashPin(pin, salt);
        final saltHex = _bytesToHex(salt);
        final hashHex = _bytesToHex(hash);

        try {
          await _storage.write(key: _saltStorageKey, value: saltHex);
          await _storage.write(key: _hashStorageKey, value: hashHex);
        } catch (e) {
          throw PinStorageException(
            'Failed to store PIN in secure storage.',
            cause: e,
          );
        }
      });

  /// Returns true if [pin] matches the stored PIN hash, false otherwise.
  ///
  /// Performs a constant-time comparison via [_secureCompare] to avoid
  /// timing side-channels. Returns false when no PIN is set.
  ///
  /// Throws a [PinStorageException] if the secure storage read fails.
  Future<bool> verifyPin(String pin) async {
    if (!_regularFormat.hasMatch(pin)) return false;
    final String? saltHex;
    final String? storedHashHex;

    try {
      saltHex = await _storage.read(key: _saltStorageKey);
      storedHashHex = await _storage.read(key: _hashStorageKey);
    } catch (e) {
      throw PinStorageException(
        'Failed to read PIN data from secure storage.',
        cause: e,
      );
    }

    if (saltHex == null || storedHashHex == null) {
      return false;
    }

    final Uint8List salt;
    final Uint8List storedHash;
    try {
      salt = _hexToBytes(saltHex);
      storedHash = _hexToBytes(storedHashHex);
    } on FormatException catch (e) {
      throw PinStorageException(
        'Stored PIN data is malformed and cannot be decoded.',
        cause: e,
      );
    }

    final candidateHash = _hashPin(pin, salt);
    return _secureCompare(candidateHash, storedHash);
  }

  /// Returns true if a PIN hash is currently stored in secure storage.
  ///
  /// Used for first-run detection: if no PIN exists, the onboarding PIN setup
  /// screen must be shown before the app can be used.
  ///
  /// Throws a [PinStorageException] if the storage query fails.
  Future<bool> hasPin() async {
    try {
      return await _storage.containsKey(key: _hashStorageKey);
    } catch (e) {
      throw PinStorageException(
        'Failed to check PIN existence in secure storage.',
        cause: e,
      );
    }
  }

  Future<bool> hasDuressPin() async => await _readDuress() != null;

  /// A partial PIN can never trigger the duress action.
  Future<bool> verifyDuressPin(String candidate) async {
    if (!_duressFormat.hasMatch(candidate)) return false;
    final record = await _readDuress();
    return record != null &&
        _secureCompare(_hashPin(candidate, record.salt), record.digest);
  }

  /// Setting, changing and disabling the duress PIN all require the current
  /// regular PIN. A null [duress] disables it.
  Future<void> configureDuressPin(String regular, String? duress) =>
      _mutate(() async {
        if (!await verifyPin(regular)) {
          throw ArgumentError('Current PIN is incorrect.');
        }
        if (duress != null) {
          if (!_duressFormat.hasMatch(duress)) {
            throw ArgumentError('Enter a 6-digit duress PIN.');
          }
          if (regular.substring(0, 4) == duress.substring(0, 4)) {
            throw ArgumentError(_collision);
          }
        }

        try {
          if (duress == null) {
            await _storage.delete(key: _duressStorageKey);
            return;
          }
          final salt = _generateSalt();
          final prefixSalt = _generateSalt();
          // One secure-storage write replaces both verifiers. Only setPin uses
          // the separate prefix verifier, never the lock screen.
          final record = [
            'v1',
            _bytesToHex(salt),
            _bytesToHex(_hashPin(duress, salt)),
            _bytesToHex(prefixSalt),
            _bytesToHex(_hashPin(duress.substring(0, 4), prefixSalt)),
          ].join(':');
          await _storage.write(key: _duressStorageKey, value: record);
        } catch (_) {
          throw const PinStorageException('Could not update the duress PIN.');
        }
      });

  /// Remove the duress record before the regular PIN that controls it.
  Future<void> deletePin() => _mutate(() async {
        try {
          await _storage.delete(key: _duressStorageKey);
          await _storage.delete(key: _hashStorageKey);
          await _storage.delete(key: _saltStorageKey);
        } catch (e) {
          throw PinStorageException(
            'Failed to delete PIN data from secure storage.',
            cause: e,
          );
        }
      });

  // -------------------------------------------------------------------------
  // Private helpers
  // -------------------------------------------------------------------------

  Future<_DuressRecord?> _readDuress() async {
    final String? value;
    try {
      value = await _storage.read(key: _duressStorageKey);
    } catch (_) {
      throw const PinStorageException('Could not read the duress PIN.');
    }
    if (value == null) return null;
    if (!RegExp(r'^v1(:[0-9a-f]{32}:[0-9a-f]{64}){2}$').hasMatch(value)) {
      throw const PinStorageException('Stored duress PIN data is malformed.');
    }
    final fields = value.split(':');
    return (
      salt: _hexToBytes(fields[1]),
      digest: _hexToBytes(fields[2]),
      prefixSalt: _hexToBytes(fields[3]),
      prefixDigest: _hexToBytes(fields[4]),
    );
  }

  /// Generates a cryptographically secure random [_saltLength]-byte salt.
  static Uint8List _generateSalt() {
    final random = Random.secure();
    final salt = Uint8List(_saltLength);
    for (var i = 0; i < salt.length; i++) {
      salt[i] = random.nextInt(256);
    }
    return salt;
  }

  /// Hashes [pin] with [salt] using SHA-256.
  ///
  /// The PIN is encoded as UTF-16 code units (Dart String.codeUnits) and the
  /// salt bytes are appended before hashing, ensuring hashes are unique per
  /// PIN+salt pair.
  static Uint8List _hashPin(String pin, Uint8List salt) {
    final pinBytes = Uint8List.fromList(pin.codeUnits);
    final input = Uint8List(pinBytes.length + salt.length)
      ..setRange(0, pinBytes.length, pinBytes)
      ..setRange(pinBytes.length, pinBytes.length + salt.length, salt);
    final digest = sha256.convert(input);
    return Uint8List.fromList(digest.bytes);
  }

  /// Compares two [Uint8List] values in constant time to prevent timing attacks.
  static bool _secureCompare(Uint8List a, Uint8List b) {
    if (a.length != b.length) return false;
    var result = 0;
    for (var i = 0; i < a.length; i++) {
      result |= a[i] ^ b[i];
    }
    return result == 0;
  }

  /// Converts a [Uint8List] to a lowercase hexadecimal string.
  static String _bytesToHex(Uint8List bytes) {
    final buffer = StringBuffer();
    for (final byte in bytes) {
      buffer.write(byte.toRadixString(16).padLeft(2, '0'));
    }
    return buffer.toString();
  }

  /// Converts a lowercase hexadecimal string back to a [Uint8List].
  ///
  /// Throws a [FormatException] if [hex] has an odd length.
  static Uint8List _hexToBytes(String hex) {
    if (hex.length.isOdd) {
      throw FormatException('Hex string has odd length: ${hex.length}');
    }
    final bytes = Uint8List(hex.length ~/ 2);
    for (var i = 0; i < bytes.length; i++) {
      bytes[i] = int.parse(hex.substring(i * 2, i * 2 + 2), radix: 16);
    }
    return bytes;
  }
}

/// Thrown when a secure-storage operation for PIN data fails.
class PinStorageException implements Exception {
  const PinStorageException(this.message, {this.cause});

  final String message;
  final Object? cause;

  @override
  String toString() => cause != null
      ? 'PinStorageException: $message\nCause: $cause'
      : 'PinStorageException: $message';
}
