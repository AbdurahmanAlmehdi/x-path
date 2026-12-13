import 'package:test/test.dart';
import 'package:xp_api/xp_api.dart';
import 'package:xp_engine/xp_engine.dart';

import '../../../helpers/job_harness.dart';
import '../../../helpers/step_context.dart';

const _key = AscKey(
  keyId: 'ABC123DEF4',
  issuerId: '57246542-96fe-1a63-e053-0824d011072a',
  privateKey: '-----BEGIN PRIVATE KEY-----\nMIG\n-----END PRIVATE KEY-----\n',
);

const _app = '1234567890';

final _target = AppStoreTarget(
  appleAppId: _app,
  version: AppVersion.parse('5.4.1+45'),
  keySecret: 'asc.prod',
);

AscBuild _build({
  String id = 'build-45',
  AscProcessingState state = AscProcessingState.valid,
  bool? encryption = false,
  bool expired = false,
}) => AscBuild(
  id: id,
  buildNumber: '45',
  version: '5.4.1',
  processingState: state,
  usesNonExemptEncryption: encryption,
  expired: expired,
);

AscAppStoreVersion _version({
  AppVersionState state = AppVersionState.prepareForSubmission,
  AscReleaseType? releaseType = AscReleaseType.afterApproval,
}) => AscAppStoreVersion(
  id: 'ver-1',
  versionString: '5.4.1',
  platform: 'IOS',
  state: state,
  releaseType: releaseType,
);

class _StoppingContext extends NoProcessContext {
  @override
  bool get isStopping => true;
}

class _BrokenSecrets extends MemorySecretStore {
  @override
  Future<String?> read(String key) => throw StateError('locked');
}

void main() {
  late MemorySecretStore secrets;
  late FakeAppStoreConnect asc;
  late FakeReleaseTextsSource texts;
  late List<Duration> sleeps;
  final context = NoProcessContext();

  setUp(() {
    secrets = MemorySecretStore()..values['asc.prod'] = _key.toSecret();
    asc = FakeAppStoreConnect()..buildsOf[_app] = [_build()];
    texts = FakeReleaseTextsSource(
      const ReleaseTexts(whatsNew: 'Faster sync.', whatToTest: 'The sync.'),
    );
    sleeps = [];
  });

  group('AppStoreTarget', () {
    test('round-trips and needs a build number', () {
      expect(AppStoreTarget.fromJson(_target.toJson()), _target);
      expect(_target.versionString, '5.4.1');
      expect(_target.buildNumber, '45');
      expect(
        () =>
            AppStoreTarget.fromJson({..._target.toJson(), 'version': '5.4.1'}),
        throwsFormatException,
      );
    });
  });

  group('AppStoreSession', () {
    Future<Object?> failure(SecretStore store) => AppStoreSession.open(
      _target,
      store,
      (_) => asc,
    ).then<Object?>((_) => null, onError: (Object e) => e);

    test('says why there is no usable key', () async {
      final missing = MemorySecretStore();
      final bad = MemorySecretStore()..values['asc.prod'] = 'not json';

      for (final (store, reason) in [
        (_BrokenSecrets(), 'could not read'),
        (missing, 'There is no ASC key'),
        (bad, 'not a usable ASC key'),
      ]) {
        expect(
          await failure(store),
          isA<AppStoreStepException>().having(
            (e) => e.message,
            'message',
            contains(reason),
          ),
        );
      }
    });

    test('waits for processing and refuses a build it cannot use', () async {
      final session = await AppStoreSession.open(_target, secrets, (_) => asc);
      Future<Object?> wait([StepContext? on]) => session
          .processedBuild(
            on ?? context,
            interval: const Duration(seconds: 30),
            timeout: const Duration(minutes: 1),
            sleep: (duration) async {
              sleeps.add(duration);
              asc.buildsOf[_app] = [_build()];
            },
          )
          .then<Object?>((build) => build, onError: (Object e) => e);
      Matcher fails(String reason) => isA<AppStoreStepException>().having(
        (e) => e.message,
        'message',
        contains(reason),
      );

      asc.buildsOf[_app] = [_build(state: AscProcessingState.processing)];
      expect(await wait(), _build());
      expect(sleeps, [const Duration(seconds: 30)]);

      asc.buildsOf[_app] = [];
      expect(await wait(), fails('has no build 5.4.1 (45)'));
      asc.buildsOf[_app] = [_build(expired: true)];
      expect(await wait(), fails('has no build'));
      asc.buildsOf[_app] = [_build(encryption: null)];
      expect(await wait(), fails('export compliance'));
      asc.buildsOf[_app] = [_build(state: AscProcessingState.invalid)];
      expect(await wait(), fails('could not process build 5.4.1 (45)'));
      asc.buildsOf[_app] = [_build(state: AscProcessingState.processing)];
      expect(await wait(_StoppingContext()), fails('Stopped'));
    });

    test('gives up on a build that stays in processing', () async {
      final session = await AppStoreSession.open(_target, secrets, (_) => asc);
      asc.buildsOf[_app] = [_build(state: AscProcessingState.unknown)];

      await expectLater(
        session.processedBuild(
          context,
          interval: const Duration(seconds: 30),
          timeout: const Duration(minutes: 1),
          sleep: (duration) async => sleeps.add(duration),
        ),
        throwsA(
          isA<AppStoreStepException>().having(
            (e) => e.message,
            'message',
            contains('in 1 minutes'),
          ),
        ),
      );
      expect(sleeps, hasLength(2));
    });

    test('turns a refusal into a step failure with the fix', () async {
      final error = await AppStoreSession.asking<void>(
        'do it',
        () => throw const AscNotFoundException('Gone.'),
      ).then<Object?>((_) => null, onError: (Object e) => e);

      expect(
        (error! as AppStoreStepException).outcome.message,
        startsWith('App Store Connect refused to do it: Gone. Check'),
      );
      expect(
        (await AppStoreSession.asking<void>(
          'do it',
          () => throw const AppStoreConnectException(500, 'Down.'),
        ).then<Object?>((_) => null, onError: (Object e) => e)).toString(),
        isNotEmpty,
      );
    });
  });

  group('appStore.prepareVersion', () {
    PrepareAppStoreVersionStep step() => PrepareAppStoreVersionStep(
      secrets: secrets,
      connect: (_) => asc,
      texts: texts,
      pollInterval: const Duration(seconds: 1),
      processingTimeout: const Duration(seconds: 2),
      sleep: (duration) async => sleeps.add(duration),
    );

    PrepareAppStoreVersionInput input([AppStoreRelease? release]) =>
        PrepareAppStoreVersionInput(target: _target, release: release);

    test('has an input that round-trips', () {
      final with_ = input(AppStoreRelease.phased);

      expect(step().decodeInput(step().encodeInput(with_)), with_);
      expect(step().decodeInput(step().encodeInput(input())), input());
      expect(step().kind, 'appStore.prepareVersion');
      expect(step().sideEffectOf(with_), isTrue);
      expect(
        () => step().decodeInput({..._target.toJson(), 'release': 'later'}),
        throwsFormatException,
      );
    });

    test("creates the version, picks the build, sets What's New and a "
        'manual release', () async {
      final outcome = await step().run(input(AppStoreRelease.manual), context);

      final result =
          (outcome as StepSucceeded<PrepareAppStoreVersionResult>).result;
      expect(result.created, isTrue);
      expect(result.buildId, 'build-45');
      expect(step().encodeResult(result), {
        'versionId': result.versionId,
        'buildId': 'build-45',
        'created': true,
      });
      expect(asc.versionsOf[_app]!.single.releaseType, AscReleaseType.manual);
      expect(asc.versionBuilds[result.versionId], 'build-45');
      expect(asc.whatsNew['${result.versionId} en-US'], 'Faster sync.');
      expect(asc.phasedReleases, isEmpty);
    });

    test('takes the version there is, and keeps what is set already', () async {
      asc
        ..versionsOf[_app] = [_version()]
        ..versionBuilds['ver-1'] = 'build-45';
      texts.texts = const ReleaseTexts(whatsNew: '  ');

      final outcome = await step().run(input(), context);

      expect(
        (outcome as StepSucceeded<PrepareAppStoreVersionResult>).result,
        const PrepareAppStoreVersionResult(
          versionId: 'ver-1',
          buildId: 'build-45',
        ),
      );
      expect(
        asc.calls.where(
          (call) =>
              call.startsWith('select') ||
              call.startsWith('setWhatsNew') ||
              call.startsWith('setReleaseType'),
        ),
        isEmpty,
      );
    });

    test('a phased release is made once; automatic removes an unstarted '
        'one', () async {
      asc.versionsOf[_app] = [_version()];

      await step().run(input(AppStoreRelease.phased), context);
      expect(asc.phasedReleases['ver-1']!.state, PhasedReleaseState.inactive);
      await step().run(input(AppStoreRelease.phased), context);
      expect(
        asc.calls.where((call) => call.startsWith('createPhasedRelease')),
        hasLength(1),
      );

      await step().run(input(AppStoreRelease.automatic), context);
      expect(asc.phasedReleases, isEmpty);
      await step().run(input(AppStoreRelease.automatic), context);
      expect(
        asc.calls.where((call) => call.startsWith('deletePhasedRelease')),
        hasLength(1),
      );
    });

    test('an automatic release keeps a phased release that started', () async {
      asc
        ..versionsOf[_app] = [_version()]
        ..phasedReleases['ver-1'] = const AscPhasedRelease(
          id: 'phr',
          state: PhasedReleaseState.active,
        );

      await step().run(input(AppStoreRelease.automatic), context);

      expect(asc.phasedReleases['ver-1'], isNotNull);
      expect(asc.calls, isNot(contains(startsWith('setReleaseType'))));
    });

    test('fails on a version that can no longer change', () async {
      asc.versionsOf[_app] = [_version(state: AppVersionState.inReview)];

      final outcome = await step().run(input(), context);

      expect(
        (outcome as StepFailed).message,
        contains('IN_REVIEW in App Store Connect'),
      );
    });

    test('fails on a refusal or a missing key', () async {
      asc.failure = const AppStoreConnectException(500, 'Down.');
      expect(
        ((await step().run(input(), context)) as StepFailed).message,
        isNotEmpty,
      );

      asc.failure = null;
      secrets.values.clear();
      expect(
        ((await step().run(input(), context)) as StepFailed).message,
        contains('There is no ASC key'),
      );
    });

    test('a refused write says what it was doing', () async {
      asc
        ..versionsOf[_app] = [_version()]
        ..failures['versionBuild'] = const AppStoreConnectException(
          500,
          'Down.',
        );

      final outcome = await step().run(input(), context);

      expect(
        (outcome as StepFailed).message,
        contains('refused to read the build of the version'),
      );
    });

    test('is done when the version holds the build', () async {
      expect(await step().alreadyDone(input(), context), isNull);
      asc.versionsOf[_app] = [_version()];
      expect(await step().alreadyDone(input(), context), isNull);

      asc.versionBuilds['ver-1'] = 'build-45';
      expect(
        await step().alreadyDone(input(), context),
        const PrepareAppStoreVersionResult(
          versionId: 'ver-1',
          buildId: 'build-45',
        ),
      );

      secrets.values.clear();
      expect(await step().alreadyDone(input(), context), isNull);
    });
  });

  group('appStore.submit', () {
    SubmitAppStoreVersionStep step() =>
        SubmitAppStoreVersionStep(secrets: secrets, connect: (_) => asc);

    setUp(() {
      asc
        ..versionsOf[_app] = [_version()]
        ..versionBuilds['ver-1'] = 'build-45';
    });

    test('has the target as its input', () {
      expect(step().decodeInput(step().encodeInput(_target)), _target);
      expect(step().kind, 'appStore.submit');
      expect(step().sideEffectOf(_target), isTrue);
    });

    test('submits the version for review', () async {
      final outcome = await step().run(_target, context);

      final result =
          (outcome as StepSucceeded<SubmitAppStoreVersionResult>).result;
      expect(result.state, 'WAITING_FOR_REVIEW');
      expect(step().encodeResult(result), {
        'versionId': 'ver-1',
        'state': 'WAITING_FOR_REVIEW',
        'submissionId': result.submissionId,
        'alreadySubmitted': false,
      });
      expect(
        asc.versionsOf[_app]!.single.state,
        AppVersionState.waitingForReview,
      );
      expect(await step().alreadyDone(_target, context), isNotNull);
    });

    test('submits the submission a stopped run left open', () async {
      asc.submissionsOf[_app] = [
        const AscReviewSubmission(
          id: 'open',
          state: ReviewSubmissionState.readyForReview,
          platform: 'IOS',
        ),
      ];

      final outcome = await step().run(_target, context);

      expect(
        (outcome as StepSucceeded<SubmitAppStoreVersionResult>)
            .result
            .submissionId,
        'open',
      );
      expect(asc.calls, isNot(contains(startsWith('createReviewSubmission'))));
    });

    test('does nothing for a version Apple has', () async {
      asc.versionsOf[_app] = [_version(state: AppVersionState.inReview)];

      final outcome = await step().run(_target, context);

      expect(
        (outcome as StepSucceeded<SubmitAppStoreVersionResult>).result,
        const SubmitAppStoreVersionResult(
          versionId: 'ver-1',
          state: 'IN_REVIEW',
          alreadySubmitted: true,
        ),
      );
      expect(
        (await step().alreadyDone(_target, context))!.alreadySubmitted,
        isTrue,
      );
    });

    test('needs the version to hold the build', () async {
      asc.versionBuilds.clear();
      expect(
        ((await step().run(_target, context)) as StepFailed).message,
        contains('Run appStore.prepareVersion'),
      );
      asc.versionsOf[_app] = [];
      expect(
        ((await step().run(_target, context)) as StepFailed).message,
        contains('does not hold build 45'),
      );
      expect(await step().alreadyDone(_target, context), isNull);
    });

    test('fails on a missing key, and is not done then', () async {
      secrets.values.clear();

      expect(await step().run(_target, context), isA<StepFailed>());
      expect(await step().alreadyDone(_target, context), isNull);
    });

    test('every accepted state counts as submitted', () {
      expect(
        [
          for (final state in AppVersionState.values)
            if (SubmitAppStoreVersionStep.submitted(state)) state,
        ],
        containsAll([
          AppVersionState.waitingForReview,
          AppVersionState.accepted,
          AppVersionState.pendingDeveloperRelease,
          AppVersionState.readyForDistribution,
        ]),
      );
      expect(
        SubmitAppStoreVersionStep.submitted(AppVersionState.rejected),
        isFalse,
      );
    });
  });

  group('testFlight.distribute', () {
    DistributeTestFlightStep step() => DistributeTestFlightStep(
      secrets: secrets,
      connect: (_) => asc,
      texts: texts,
      pollInterval: const Duration(seconds: 1),
      processingTimeout: const Duration(seconds: 2),
      sleep: (duration) async => sleeps.add(duration),
    );

    DistributeTestFlightInput input(List<String> groups) =>
        DistributeTestFlightInput(target: _target, groups: groups);

    setUp(() {
      asc.betaGroupsOf[_app] = const [
        AscBetaGroup(id: 'g-team', name: 'Team', isInternal: true),
        AscBetaGroup(id: 'g-friends', name: 'Friends', isInternal: false),
      ];
    });

    test('has an input that round-trips and names a group', () {
      final value = input(['Team']);

      expect(step().decodeInput(step().encodeInput(value)), value);
      expect(step().kind, 'testFlight.distribute');
      expect(step().sideEffectOf(value), isTrue);
      expect(
        () => step().decodeInput({..._target.toJson(), 'groups': <String>[]}),
        throwsFormatException,
      );
    });

    test('gives the build to internal testers without beta review', () async {
      final outcome = await step().run(input(['Team']), context);

      final result =
          (outcome as StepSucceeded<DistributeTestFlightResult>).result;
      expect(step().encodeResult(result), {
        'buildId': 'build-45',
        'added': ['Team'],
      });
      expect(asc.groupBuilds['g-team'], {'build-45'});
      expect(asc.whatToTest['build-45 en-US'], 'The sync.');
      expect(asc.betaReviews, isEmpty);
      expect(
        await step().alreadyDone(input(['Team']), context),
        const DistributeTestFlightResult(buildId: 'build-45', added: []),
      );
    });

    test('submits to beta review for an external group, once', () async {
      texts.texts = null;

      final first = await step().run(input(['Team', 'Friends']), context);
      final again = await step().run(input(['Team', 'Friends']), context);

      expect(
        (first as StepSucceeded<DistributeTestFlightResult>)
            .result
            .betaReviewState,
        'WAITING_FOR_REVIEW',
      );
      expect(
        (again as StepSucceeded<DistributeTestFlightResult>).result.added,
        isEmpty,
      );
      expect(
        asc.calls.where((call) => call.startsWith('submitForBetaReview')),
        hasLength(1),
      );
      expect(asc.calls, isNot(contains(startsWith('setWhatToTest'))));
      expect(
        (await step().alreadyDone(
          input(['Friends']),
          context,
        ))!.betaReviewState,
        'WAITING_FOR_REVIEW',
      );
    });

    test('names the groups the app has when one is unknown', () async {
      final outcome = await step().run(input(['Beta']), context);

      expect(
        (outcome as StepFailed).message,
        contains('no TestFlight group "Beta". It has "Team", "Friends".'),
      );
      asc.betaGroupsOf.clear();
      expect(
        ((await step().run(input(['Beta']), context)) as StepFailed).message,
        contains('It has none.'),
      );
    });

    test('is not done while a group lacks the build or beta review is '
        'missing', () async {
      expect(await step().alreadyDone(input(['Team']), context), isNull);

      asc.groupBuilds['g-friends'] = {'build-45'};
      expect(await step().alreadyDone(input(['Friends']), context), isNull);

      asc.buildsOf[_app] = [];
      expect(await step().alreadyDone(input(['Team']), context), isNull);

      secrets.values.clear();
      expect(await step().alreadyDone(input(['Team']), context), isNull);
      expect(await step().run(input(['Team']), context), isA<StepFailed>());
    });
  });
}
