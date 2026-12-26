import 'package:test/test.dart';
import 'package:xp_engine/xp_engine.dart';

void main() {
  late FakeFirebaseAppDistribution firebase;

  setUp(() => firebase = FakeFirebaseAppDistribution());

  Stream<List<int>> content() => Stream.fromIterable([
    [1, 2],
    [3],
  ]);

  test('uploads numbered releases and records the bytes', () async {
    final first = await firebase.uploadRelease(
      'projects/1/apps/a',
      content: content,
      length: 3,
      fileName: 'dev.apk',
    );

    expect(first.done, isTrue);
    expect(first.release?.name, 'projects/1/apps/a/releases/rel-1');
    expect(first.result, FirebaseUploadResult.created);
    expect(firebase.uploads, [
      [1, 2, 3],
    ]);
    expect(firebase.uploadLengths, [3]);
    expect(firebase.uploadNames, ['dev.apk']);
    expect(firebase.calls, ['uploadRelease projects/1/apps/a 3 dev.apk']);
  });
}
