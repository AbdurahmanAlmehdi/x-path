import 'dart:io';

import 'package:test/test.dart';
import 'package:xp/src/config/client_secret_store.dart';
import 'package:xp/src/config/token_vault.dart';
import 'package:xp_api/xp_api.dart';
import 'package:xp_secrets/xp_secrets.dart';

import '../../helpers/memory_secret_store.dart';

void main() {
  group('SecretStoreTokenVault', () {
    test('keeps a token per kind', () async {
      final secrets = MemorySecretStore();
      final vault = SecretStoreTokenVault(secrets);

      await vault.write(DeviceTokenKind.cli, 'c');
      await vault.write(DeviceTokenKind.mcp, 'm');

      expect(await vault.read(DeviceTokenKind.cli), 'c');
      expect(await vault.read(DeviceTokenKind.mcp), 'm');
      expect(secrets.values.keys, unorderedEquals(['token.cli', 'token.mcp']));
    });

    test('reads nothing that was never saved', () async {
      expect(
        await SecretStoreTokenVault(MemorySecretStore())
            .read(DeviceTokenKind.cli),
        isNull,
      );
    });
  });

  group('createClientSecretStore', () {
    late Directory directory;

    setUp(() => directory = Directory.systemTemp.createTempSync('xp_secrets'));
    tearDown(() => directory.deleteSync(recursive: true));

    test('on macOS is the Keychain under the client service', () {
      final store = createClientSecretStore(
        configDir: directory.path,
        environment: const {},
        operatingSystem: 'macos',
      );

      expect(store, isA<KeychainSecretStore>());
      expect((store as KeychainSecretStore).scope, clientKeychainScope);
    });

    test('on Linux is the encrypted file in the config folder', () async {
      final store = createClientSecretStore(
        configDir: directory.path,
        environment: const {},
        operatingSystem: 'linux',
      );

      expect(store, isA<EncryptedFileSecretStore>());
      await store.write('token.cli', 'secret');
      expect(await store.read('token.cli'), 'secret');
      expect(File('${directory.path}/secrets.enc').existsSync(), isTrue);
      expect(
        String.fromCharCodes(
          File('${directory.path}/secrets.enc').readAsBytesSync(),
        ),
        isNot(contains('secret')),
      );
    });

    test('XP_TEST_FILE_SECRETS keeps the tokens out of the Keychain', () {
      final store = createClientSecretStore(
        configDir: directory.path,
        environment: const {fileSecretsVariable: '1'},
        operatingSystem: 'macos',
      );

      expect(store, isA<EncryptedFileSecretStore>());
    });

    test('on another system is unsupported', () {
      expect(
        () => createClientSecretStore(
          configDir: directory.path,
          environment: const {},
          operatingSystem: 'windows',
        ),
        throwsUnsupportedError,
      );
    });
  });
}
