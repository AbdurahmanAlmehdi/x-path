import 'package:test/test.dart';
import 'package:xp_api/xp_api.dart';

import '../../../helpers/release_helpers.dart';
import '../../../helpers/workflow_helpers.dart';

void main() {
  late ReleaseClient client;

  setUp(() async => client = await ReleaseClient.start());
  tearDown(() => client.close());

  Future<Run> dispatchAsAgent(String yaml, [DispatchRequest? request]) async {
    final base = '/projects/${client.projectId}/workflows';
    final created = await client.send(
      'POST',
      base,
      kind: DeviceTokenKind.mcp,
      body: {'name': 'agent', 'yaml': yaml},
    );
    final response = await client.send(
      'POST',
      '$base/${created.json['id']}/dispatch',
      kind: DeviceTokenKind.mcp,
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

    final run = await dispatchAsAgent('''
schema: 1
stages:
  - name: merge
    jobs:
      merge:
        steps:
          - kind: github.mergePr
''', DispatchRequest(release: id));

    expect(run.state, RunState.waitingForApproval, reason: '${run.jobs}');
    expect((await client.engine.approvals.list()).single.action, 'merge');
  });

  test('an agent cannot run a command unapproved', () async {
    final run = await dispatchAsAgent(echoWorkflow);

    expect(run.state, RunState.waitingForApproval, reason: '${run.jobs}');
  });

  test('an agent runs a failed job again once its gate was approved', () async {
    client.engine.supervisor.handler = (process) => 1;
    final run = await dispatchAsAgent(echoWorkflow);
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
}
