import 'package:test/test.dart';
import 'package:xp_api/xp_api.dart';
import 'package:xp_engine/xp_engine.dart';

import '../../../helpers/credential_harness.dart';
import '../../../helpers/notify_harness.dart';
import '../../../helpers/step_context.dart';

PlayPromoteInput _input(String track, [double? fraction]) => PlayPromoteInput(
  releaseId: 'rel_1',
  request: PromoteRequest(track: track, userFraction: fraction),
);

void main() {
  late InMemoryReleaseRepository releases;
  late FakeGooglePlay play;
  late PlayPromoteStep step;
  final context = NoProcessContext();

  Future<void> release({Map<ReleaseStore, StoreEntry>? stores}) =>
      releases.create(
        releaseRecord(
          build: 4,
          stores:
              stores ??
              const {
                ReleaseStore.play: StoreEntry(
                  store: ReleaseStore.play,
                  state: StoreState.live,
                  source: StatusSource.api,
                  identity: {'packageName': 'ly.demo', 'track': 'internal'},
                ),
              },
        ),
      );

  setUp(() async {
    releases = InMemoryReleaseRepository();
    play = FakeGooglePlay();
    step = PlayPromoteStep(
      releases: releases,
      playCredentials: FakePlayCredentialSource({
        'ly.demo': testServiceAccount,
      }),
      googlePlay: (_) => play,
    );
    play.tracksOf['internal'] = const PlayTrack(
      name: 'internal',
      releases: [
        PlayRelease(
          versionCodes: [4],
          status: PlayReleaseStatus.completed,
          name: '1.2.0',
          releaseNotes: {'en-US': 'Faster.'},
        ),
      ],
    );
  });

  group('the input', () {
    test('round-trips and refuses a bad request', () {
      final input = _input('production', 0.2);

      expect(step.decodeInput(step.encodeInput(input)), input);
      expect(step.sideEffectOf(input), isTrue);
      expect(step.kind, 'play.promote');
      expect(
        () => step.decodeInput({'releaseId': 'rel_1', 'track': ' '}),
        throwsFormatException,
      );
      expect(
        () => step.decodeInput({
          'releaseId': 'rel_1',
          'track': 'production',
          'userFraction': 1,
        }),
        throwsFormatException,
      );
    });
  });

  group('run', () {
    test('copies the release to the track, for everyone', () async {
      await release();

      final outcome = await step.run(_input('production'), context);

      final result = (outcome as StepSucceeded<PlayPromoteResult>).result;
      expect(result.from, 'internal');
      expect(result.status, 'completed');
      expect(step.encodeResult(result), {
        'from': 'internal',
        'track': 'production',
        'status': 'completed',
        'alreadyDone': false,
      });
      expect(
        play.tracksOf['production']!.releases.single,
        const PlayRelease(
          versionCodes: [4],
          status: PlayReleaseStatus.completed,
          name: '1.2.0',
          releaseNotes: {'en-US': 'Faster.'},
        ),
      );
      expect(play.committed, hasLength(1));
      expect(
        result,
        const PlayPromoteResult(
          from: 'internal',
          track: 'production',
          status: 'completed',
        ),
      );
    });

    test('stages it to a share of users', () async {
      await release();

      final outcome = await step.run(_input('production', 0.1), context);

      final result = (outcome as StepSucceeded<PlayPromoteResult>).result;
      expect(result.status, 'inProgress');
      expect(result.userFraction, 0.1);
      expect(
        play.tracksOf['production']!.releases.single.status,
        PlayReleaseStatus.inProgress,
      );
    });

    test('fails when the source track lacks the build', () async {
      await release();
      play.tracksOf['internal'] = const PlayTrack(name: 'internal');

      final outcome = await step.run(_input('production'), context);

      expect((outcome as StepFailed).message, contains('nothing to promote'));
      expect(play.deleted, hasLength(1));
      expect(play.committed, isEmpty);
    });

    test('discards the edit when Google Play refuses', () async {
      await release();
      play.failures['commitEdit'] = const PlayException(400, 'Nope.');

      final outcome = await step.run(_input('production'), context);

      expect((outcome as StepFailed).message, 'Google Play: Nope.');
      expect(play.deleted, hasLength(1));
    });

    test('fails without a release, a Play entry, a key, or on the same '
        'track', () async {
      expect(
        ((await step.run(_input('production'), context)) as StepFailed).message,
        contains('no release rel_1'),
      );

      await release(stores: const {});
      expect(
        ((await step.run(_input('production'), context)) as StepFailed).message,
        contains('did not go to Google Play'),
      );

      releases = InMemoryReleaseRepository();
      step = PlayPromoteStep(
        releases: releases,
        playCredentials: FakePlayCredentialSource(const {}),
        googlePlay: (_) => play,
      );
      await release();
      expect(
        ((await step.run(_input('production'), context)) as StepFailed).message,
        contains('No Google Play service account'),
      );
      expect(
        ((await step.run(_input('internal'), context)) as StepFailed).message,
        contains('on the internal track already'),
      );
    });
  });

  group('alreadyDone', () {
    test('is the result when the track has the build as asked', () async {
      await release();
      await step.run(_input('production', 0.1), context);

      final done = await step.alreadyDone(_input('production', 0.1), context);

      expect(done!.alreadyDone, isTrue);
      expect(done.userFraction, 0.1);
      expect(await step.alreadyDone(_input('production'), context), isNull);
    });

    test('is null when the track lacks it, there is no target, or Google '
        'Play fails', () async {
      expect(await step.alreadyDone(_input('production'), context), isNull);

      await release();
      expect(await step.alreadyDone(_input('production'), context), isNull);

      play.failures['insertEdit'] = const PlayException(500, 'Down.');
      expect(await step.alreadyDone(_input('production'), context), isNull);
    });
  });
}
