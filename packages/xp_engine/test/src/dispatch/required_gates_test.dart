import 'dart:async';

import 'package:test/test.dart';
import 'package:xp_api/xp_api.dart';
import 'package:xp_engine/xp_engine.dart';

import '../../helpers/dispatch_harness.dart';

const _agent = RunOrigin(kind: RunOriginKind.agent);
const _person = RunOrigin(kind: RunOriginKind.person);

const _command = '''
          - kind: command
            with:
              executable: echo
''';

const _patch = '''
          - kind: shorebird.patch
            with:
              platform: android
              shorebirdAppId: sb-1
''';

const _patchRequest = DispatchRequest(releaseVersion: '1.2.0+30');

String _upload({String gate = ''}) => oneJobWorkflow(
  '''
          - kind: version.bump
          - kind: upload.play
$gate
            with:
              track: \${{ inputs.track }}
''',
  matrix: r'''
        matrix:
          flavor: ${{ flavors }}''',
  inputs: '''
inputs:
  track:
    type: string
    default: internal''',
);

/// The engine as a runner that takes every job and never ends one.
class _Engine implements SchedulerRunner {
  const new();

  @override
  String get id => localRunnerId;

  @override
  Set<Capability> get capabilities => const {
    Capability.android,
    Capability.flutter,
  };

  @override
  int get slots => 10;

  @override
  bool accepts(Iterable<String> stepKinds) => true;

  @override
  Future<void> launch(String jobId) async {}

  @override
  Future<void> whenFinished(String jobId) => Completer<void>().future;
}

void main() {
  late DispatchHarness harness;

  setUp(() async {
    harness = await DispatchHarness.create(releases: FakeReleaseOpener());
    await harness.saveCredential('dev', CredentialKind.playSa);
  });

  Future<List<String>> stepsOf(Run run) async => [
    for (final job in run.jobs)
      for (final step in await harness.jobs.jobs.steps(job.id))
        if (step.kind == 'gate') 'gate: ${step.input['action']}' else step.kind,
  ];

  Future<List<String>> steps(
    String yaml, {
    DispatchRequest request = const DispatchRequest(),
    RunOrigin? origin,
  }) async => await stepsOf(
    await harness.dispatcher.dispatch(
      'prj_1',
      await harness.custom(yaml),
      request,
      origin: origin,
    ),
  );

  group('a workflow that names no gate', () {
    test('waits before it pushes', () async {
      expect(
        await steps(
          oneJobWorkflow('''
          - kind: version.bump
          - kind: git.push
'''),
        ),
        ['version.bump', 'gate: push', 'git.push'],
      );
    });

    test('waits before it opens a pull request', () async {
      expect(
        await steps(
          oneJobWorkflow('''
          - kind: version.bump
          - kind: github.createPr
'''),
        ),
        ['version.bump', 'gate: push', 'github.createPr'],
      );
    });

    test('waits before it merges', () async {
      expect(
        await steps(
          oneJobWorkflow('          - kind: github.mergePr'),
          request: const DispatchRequest(release: 'rel_1'),
        ),
        ['gate: merge', 'github.mergePr'],
      );
    });

    test('waits before it publishes a patch', () async {
      harness = await DispatchHarness.create(runners: const [_Engine()]);

      expect(await steps(oneJobWorkflow(_patch), request: _patchRequest), [
        'gate: prod_patch',
        'shorebird.patch',
      ]);
    });

    test('waits before it uploads to a track the dispatch chose', () async {
      for (final track in ['production', 'beta', 'wear:production']) {
        expect(
          await steps(
            _upload(),
            request: DispatchRequest(inputs: {'track': track}),
          ),
          ['version.bump', 'gate: prod_release', 'upload.play'],
          reason: track,
        );
      }
    });

    test('uploads to the internal track without waiting', () async {
      expect(await steps(_upload()), ['version.bump', 'upload.play']);
    });

    test('waits once for steps that share a gate', () async {
      expect(
        await steps(
          oneJobWorkflow('''
          - kind: version.bump
          - kind: git.push
          - kind: github.createPr
'''),
        ),
        ['version.bump', 'gate: push', 'git.push', 'github.createPr'],
      );
    });
  });

  test('another gate does not stand in for the one a step needs', () async {
    expect(
      await steps(
        _upload(gate: '            gate: push'),
        request: const DispatchRequest(inputs: {'track': 'production'}),
      ),
      ['version.bump', 'gate: push', 'gate: prod_release', 'upload.play'],
    );
  });

  group('a gate of another job', () {
    String twoJobs({required bool sameStage}) =>
        '''
schema: 1
stages:
  - name: ask
    jobs:
      ask:
        steps:
          - kind: git.checkout
            gate: prod_patch
${sameStage ? '' : '  - name: patch\n    jobs:'}
      patch:
        steps:
$_patch''';

    test('counts from an earlier stage, so a runner takes the job', () async {
      expect(await steps(twoJobs(sameStage: false), request: _patchRequest), [
        'gate: prod_patch',
        'git.checkout',
        'shorebird.patch',
      ]);
    });

    test('does not count from the same stage', () async {
      harness = await DispatchHarness.create(runners: const [_Engine()]);

      expect(await steps(twoJobs(sameStage: true), request: _patchRequest), [
        'gate: prod_patch',
        'git.checkout',
        'gate: prod_patch',
        'shorebird.patch',
      ]);
    });
  });

  test('a job only a runner can do is refused, with the fix', () async {
    await expectLater(
      steps(oneJobWorkflow(_patch), request: _patchRequest),
      throwsA(
        isA<DispatchException>()
            .having(
              (e) => e.message,
              'message',
              'job has to wait for the "prod_patch" approval, which only the '
                  'engine asks for, and the engine cannot do android, flutter.',
            )
            .having((e) => e.hint, 'hint', contains('earlier stage')),
      ),
    );
  });

  group('a command', () {
    setUp(() async {
      harness = await DispatchHarness.create(runners: const [_Engine()]);
    });

    test('waits in a run an agent started', () async {
      expect(await steps(oneJobWorkflow(_command), origin: _agent), [
        'gate: command',
        'command',
      ]);
    });

    test('runs at once in a run a person started', () async {
      expect(await steps(oneJobWorkflow(_command), origin: _person), [
        'command',
      ]);
    });

    test('waits for a person too once the workflow names the gate', () async {
      expect(
        await steps(
          oneJobWorkflow('''
$_command
          - kind: command
            if: release
            gate: command
            with:
              executable: echo
'''),
          origin: _person,
        ),
        ['gate: command', 'command'],
      );
    });

    test('waits when an agent runs the run of a person again', () async {
      harness.git.refs[mainSha] = mainSha;
      final first = await harness.dispatcher.dispatch(
        'prj_1',
        await harness.custom(oneJobWorkflow(_command)),
        const DispatchRequest(),
        origin: _person,
      );

      final again = await harness.dispatcher.again(first.id, origin: _agent);

      expect(await stepsOf(again), ['gate: command', 'command']);
    });

    test('shows its gate in the dry run of an agent', () async {
      final id = await harness.custom(oneJobWorkflow(_command));

      Future<List<String>> gates(RunOrigin origin) async =>
          (await harness.dispatcher.plan(
            'prj_1',
            id,
            const DispatchRequest(),
            origin: origin,
          )).gates;

      expect(await gates(_agent), ['command']);
      expect(await gates(_person), isEmpty);
    });
  });

  test('the engine adds no gate to a built-in workflow', () async {
    await harness.saveCredential('prod', CredentialKind.playSa);
    for (final (name, request, gates) in [
      ('dev-build', const DispatchRequest(), <String>[]),
      ('test', const DispatchRequest(), <String>[]),
      ('smoke-build', const DispatchRequest(), <String>[]),
      (
        'prod-release',
        const DispatchRequest(inputs: {'playTrack': 'production'}),
        ['gate: prod_release', 'gate: push', 'gate: push'],
      ),
      (
        'shorebird-patch',
        const DispatchRequest(
          platforms: ['android'],
          releaseVersion: '1.2.0+30',
        ),
        ['gate: prod_patch', 'gate: push'],
      ),
    ]) {
      final run = await harness.dispatcher.dispatch(
        'prj_1',
        await harness.builtin(name),
        request,
        origin: _agent,
      );

      expect(
        (await stepsOf(run)).where((step) => step.startsWith('gate')),
        gates,
        reason: name,
      );
    }
  });
}
