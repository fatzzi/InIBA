import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iniba/core/storage/secure_storage.dart';

/// Android after a reinstall: the backed-up encrypted value is back, but its key is not.
class BrokenStorage extends FlutterSecureStorage {
  BrokenStorage();

  bool deleted = false;

  @override
  Future<String?> read({
    required String key,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    throw PlatformException(
      code: 'Exception encountered',
      message: 'read, javax.crypto.BadPaddingException: error:1e000065:Cipher functions:OPENSSL_internal:BAD_DECRYPT',
    );
  }

  @override
  Future<void> delete({
    required String key,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    deleted = true;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('an unreadable saved login counts as logged out and is cleared', () async {
    final broken = BrokenStorage();
    final tokens = TokenStorage(broken);

    expect(await tokens.read(), isNull); // no exception, so requests still go out
    expect(broken.deleted, isTrue);
  });

  test('a readable saved login is returned as before', () async {
    FlutterSecureStorage.setMockInitialValues({'inIba_jwt': 'jwt-123'});
    expect(await TokenStorage(const FlutterSecureStorage()).read(), 'jwt-123');
  });
}
