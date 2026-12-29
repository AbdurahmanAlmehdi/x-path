import 'package:test/test.dart';
import 'package:xp_api/xp_api.dart';

import '../../../helpers/release_helpers.dart';
import '../../../helpers/workflow_helpers.dart';

void main() {
  late ReleaseClient client;

  setUp(() async => client = await ReleaseClient.start());
  tearDown(() => client.close());

  String base() => '/projects/${client.projectId}/workflows';

  Future<Run> saveAndDispatch(
    String yaml, {
    DispatchRequest? request,
    DeviceTokenKind savedBy = DeviceTokenKind.mcp,
    DeviceTokenKind startedBy = DeviceTokenKind.mcp,
  }) async {
    final created = await client.send(
      'POST',
      base(),
      kind: savedBy,
      body: {'name': 'flow', 'yaml': yaml},
    );
    expect(created.statusCode, 201, reason: created.body);
    final response = await client.send(
      'POST',
      '${base()}/${created.json['id']}/dispatch',
      kind: startedBy,
      body: request?.toJson(),
    );
    expect(response.statusCode, 202, reason: response.body);
    return await WorkflowClient(client.engine, client.projectId).until(
      Run.fromJson(response.json).id,
      {RunState.waitingForApproval, RunState.succeeded, RunState.failed},
    );
  }

  test('an agent cannot merge with a workflow that names no gate', () async {
    final id = await client.uploaded();
    await client.markLive(id);

    final run = await saveAndDispatch('''
schema: 1
stages:
  - name: merge
    jobs:
      merge:
        steps:
          - kind: github.mergePr
''', request: DispatchRequest(release: id));

    expect(run.state, RunState.waitingForApproval, reason: '${run.jobs}');
    expect((await client.engine.approvals.list()).single.action, 'merge');
  });

  test('an agent cannot run a command unapproved', () async {
    final run = await saveAndDispatch(
      echoWorkflow,
      savedBy: DeviceTokenKind.app,
    );

    expect(run.state, RunState.waitingForApproval, reason: '${run.jobs}');
  });

  test('an agent runs a failed job again once its gate was approved', () async {
    client.engine.supervisor.handler = (process) => 1;
    final run = await saveAndDispatch(
      echoWorkflow,
      savedBy: DeviceTokenKind.app,
    );
    final workflows = WorkflowClient(client.engine, client.projectId);
    final approval = (await client.engine.approvals.list()).single;
    expect(approval.action, 'command');
    final refused = await client.send(
      'POST',
      '/approvals/${approval.id}/approve',
      kind: DeviceTokenKind.mcp,
    );
    expect(refused.statusCode, 403);
    await client.send('POST', '/approvals/${approval.id}/approve');
    await workflows.until(run.id, {RunState.failed});
    client.engine.supervisor.handler = (process) => 0;

    final response = await client.send(
      'POST',
      '/runs/${run.id}/rerun-failed',
      kind: DeviceTokenKind.mcp,
    );

    expect(response.statusCode, 200, reason: response.body);
    await workflows.until(run.id, {RunState.succeeded});
  });

  group('a command in a workflow an agent saves', () {
    test('needs the command gate', () async {
      final mine = await client.send(
        'POST',
        base(),
        body: {'name': 'mine', 'yaml': echoWorkflow},
      );
      for (final (method, path, body) in [
        ('POST', base(), {'name': 'agent', 'yaml': echoWorkflow}),
        ('PUT', '${base()}/${mine.json['id']}', {'yaml': echoWorkflow}),
      ]) {
        final response = await client.send(
          method,
          path,
          kind: DeviceTokenKind.mcp,
          body: body,
        );

        expect(response.statusCode, 422, reason: response.body);
        expect(response.body, contains('gate: command'));
      }
    });

    test('is an issue when an agent checks the document', () async {
      Future<bool> valid(DeviceTokenKind kind) async =>
          ValidateWorkflowResponse.fromJson(
            (await client.send(
              'POST',
              '/workflows/validate',
              kind: kind,
              body: {'yaml': echoWorkflow},
            )).json,
          ).valid;

      expect(await valid(DeviceTokenKind.mcp), isFalse);
      expect(await valid(DeviceTokenKind.app), isTrue);
    });

    test('waits when a person starts it, also with a gate that is '
        'skipped', () async {
      final run = await saveAndDispatch('''
schema: 1
stages:
  - name: run
    jobs:
      job:
        steps:
          - kind: git.checkout
          - kind: command
            if: release
            gate: command
            with:
              executable: echo
          - kind: command
            with:
              executable: curl
''', startedBy: DeviceTokenKind.app);

      expect(run.state, RunState.waitingForApproval, reason: '${run.jobs}');
      expect((await client.engine.approvals.list()).single.action, 'command');
    });
  });
}
