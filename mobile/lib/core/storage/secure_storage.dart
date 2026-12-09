import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

const _jwtKey = 'inIba_jwt';

/// resetOnError: if Android can't decrypt what's stored (e.g. a reinstall restored old encrypted data but
/// the Keystore key is new -> BadPaddingException / BAD_DECRYPT), wipe it instead of failing every time.
const _defaultStorage = FlutterSecureStorage(aOptions: AndroidOptions(resetOnError: true));

/// The saved login (SCRUM-26). Reading never throws: a token that can't be read counts as "not logged in",
/// so the student logs in again instead of every request failing with "Network error".
class TokenStorage {
  TokenStorage([FlutterSecureStorage? storage]) : _storage = storage ?? _defaultStorage;
  final FlutterSecureStorage _storage;

  Future<String?> read() async {
    try {
      return await _storage.read(key: _jwtKey);
    } catch (e) {
      debugPrint('Saved login could not be read, clearing it: $e');
      await clear();
      return null;
    }
  }

  Future<void> save(String token) => _storage.write(key: _jwtKey, value: token);

  Future<void> clear() async {
    try {
      await _storage.delete(key: _jwtKey);
    } catch (_) {
      try {
        await _storage.deleteAll();
      } catch (_) {} // nothing more we can do; the next login overwrites it
    }
  }
}

final tokenStorageProvider = Provider<TokenStorage>((ref) => TokenStorage());
