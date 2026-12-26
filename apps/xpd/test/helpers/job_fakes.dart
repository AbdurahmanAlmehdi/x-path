import 'dart:convert';
import 'dart:typed_data';

import 'package:xp_adapters/xp_adapters.dart';
import 'package:xp_engine/xp_engine.dart';

/// A [SecretStore] in memory.
class MemorySecretStore implements SecretStore {
  /// What is stored, by key.
  final values = <String, String>{};

  @override
  SecretsStatus get status => SecretsStatus.unlocked;

  @override
  Stream<SecretsStatus> get statusChanges => const Stream.empty();

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async => values[key] = value;

  @override
  Future<Uint8List?> readBytes(String key) async {
    final value = values[key];
    return value == null ? null : Uint8List.fromList(utf8.encode(value));
  }

  @override
  Future<void> writeBytes(String key, List<int> value) async =>
      values[key] = utf8.decode(value);

  @override
  Future<void> delete(String key) async => values.remove(key);
}

/// A [ReleaseModelRepository] that gives every project the default release
/// model, for projects whose ids the test does not know beforehand.
class DefaultReleaseModels implements ReleaseModelRepository {
  @override
  Future<ReleaseModel> get(String projectId) async => const ReleaseModel();

  @override
  Future<void> save(String projectId, ReleaseModel model) async {}
}

/// The context of a step of `job_1` that starts no process and has no secret.
class IdleStepContext implements StepContext {
  @override
  String get jobId => 'job_1';

  @override
  int get ordinal => 0;

  @override
  bool get isStopping => false;

  @override
  Future<String> readDartDefines(String secretKey) =>
      throw StateError('This step reads no define file.');

  @override
  Future<String> writeSecretFile(String name, String contents) =>
      throw StateError('This step writes no secret file.');

  @override
  Future<ProcessExit> run(
    ProcessCommand command, {
    void Function(OutputLine line)? onLine,
  }) => throw StateError('no process');
}

/// Adds the project `prj_1` with the app `app_1`, which flavors belong to.
void seedApp(SqliteDatabase database) {
  database.connection
    ..execute(
      'INSERT INTO project (id, host, source_key, github_repo_id, remote, '
      "default_base_branch) VALUES ('prj_1', 'github.com', '1', 1, "
      "'https://github.com/a/b.git', 'main')",
    )
    ..execute(
      'INSERT INTO app (id, project_id, path, framework, store_country) '
      "VALUES ('app_1', 'prj_1', '.', 'flutter', 'sa')",
    );
}

/// Gives the flavor [flavorId] a credential of [kind] whose secret is stored
/// under [secretKey].
void assignCredential(
  SqliteDatabase database,
  String flavorId,
  String kind,
  String secretKey,
) {
  final id = 'cred_${flavorId}_$kind';
  database.connection
    ..execute(
      'INSERT INTO credential (id, name, kind, secret_key) VALUES (?, ?, ?, ?)',
      [id, id, kind, secretKey],
    )
    ..execute(
      'INSERT INTO credential_assignment (flavor_id, kind, credential_id) '
      'VALUES (?, ?, ?)',
      [flavorId, kind, id],
    );
}
