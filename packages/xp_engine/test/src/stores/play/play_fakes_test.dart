import 'package:test/test.dart';
import 'package:xp_engine/xp_engine.dart';

void main() {
  group('FakeGooglePlay', () {
    late FakeGooglePlay play;

    setUp(() => play = FakeGooglePlay());

    test('reads the bytes of an upload and counts up version codes', () async {
      Stream<List<int>> content() => Stream.fromIterable([
        [1, 2],
        [3],
      ]);

      final first = await play.uploadBundle(
        'a.b',
        'e',
        content: content,
        length: 3,
      );
      play.uploadVersionCodes.add(77);
      final second = await play.uploadBundle(
        'a.b',
        'e',
        content: content,
        length: 3,
      );

      expect(first.versionCode, 1);
      expect(second.versionCode, 77);
      expect(play.uploads, [
        [1, 2, 3],
        [1, 2, 3],
      ]);
      expect(play.uploadLengths, [3, 3]);
    });

    test('lists bundles and releases', () async {
      play.bundlesOnPlay.add(const PlayBundle(versionCode: 9));
      play.releasesOf['internal'] = const [
        PlayReleaseSummary(
          track: 'internal',
          state: PlayLifecycleState.published,
          versionCodes: [9],
        ),
      ];

      expect(await play.bundles('a.b', 'e'), [
        const PlayBundle(versionCode: 9),
      ]);
      expect(await play.releases('a.b', 'internal'), hasLength(1));
      expect(await play.releases('a.b', 'beta'), isEmpty);
    });
  });
}
