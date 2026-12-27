import 'package:test/test.dart';
import 'package:xp_engine/xp_engine.dart';

import '../../helpers/test_run_records.dart';

void main() {
  late InMemoryTestRunRepository repository;

  setUp(() => repository = InMemoryTestRunRepository());

  test('lists the current baseline of every app and branch', () async {
    await repository.save(
      testRunRecord(id: 'a-main', jobId: 'j1', appPath: 'apps/a'),
    );
    await repository.save(
      testRunRecord(
        id: 'a-main-new',
        jobId: 'j2',
        appPath: 'apps/a',
        createdAt: DateTime.utc(2026, 11),
      ),
    );
    await repository.save(
      testRunRecord(id: 'a-dev', jobId: 'j3', appPath: 'apps/a', branch: 'dev'),
    );
    await repository.save(testRunRecord(id: 'root', jobId: 'j4'));
    await repository.save(
      testRunRecord(id: 'other project', jobId: 'j5', projectId: 'prj_2'),
    );
    await repository.save(
      testRunRecord(id: 'branch run', jobId: 'j6', baseline: false),
    );

    expect(
      [for (final run in await repository.baselines('prj_1')) run.id],
      ['root', 'a-dev', 'a-main-new'],
    );
  });
}
