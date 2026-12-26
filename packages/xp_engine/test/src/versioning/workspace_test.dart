import 'package:test/test.dart';
import 'package:xp_engine/xp_engine.dart';

void main() {
  test('an in-memory workspace writes only to files that exist', () {
    final workspace = InMemoryWorkspace({'a.txt': 'one'});

    expect(() => workspace.write('b.txt', 'x'), throwsStateError);
    expect(workspace.writes, isEmpty);
  });
}
