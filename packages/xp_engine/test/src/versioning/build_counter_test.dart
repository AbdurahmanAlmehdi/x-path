import 'package:test/test.dart';
import 'package:xp_engine/xp_engine.dart';

void main() {
  late InMemoryBuildCounterRepository counters;

  setUp(
    () => counters = InMemoryBuildCounterRepository(
      [('prj_1', '.'), ('prj_1', 'apps/b')],
      counters: {('prj_1', 'apps/b'): 40},
    ),
  );

  test('refuses an unknown app and a negative seed', () {
    expect(
      counters.allocate(projectId: 'prj_1', appPath: 'nope', seed: 0),
      throwsA(
        isA<UnknownAppException>()
            .having((e) => e.projectId, 'projectId', 'prj_1')
            .having((e) => e.appPath, 'appPath', 'nope')
            .having((e) => '$e', 'text', contains('no app at nope')),
      ),
    );
    expect(
      counters.allocate(projectId: 'prj_1', appPath: '.', seed: -1),
      throwsRangeError,
    );
    expect(
      () => counters.counterOf('x', 'y'),
      throwsA(isA<UnknownAppException>()),
    );
  });
}
