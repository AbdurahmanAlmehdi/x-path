import 'package:flutter/widgets.dart' show Brightness;
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:xp_api/xp_api.dart';
import 'package:xp_desktop/app/app_services.dart';
import 'package:xp_desktop/projects/bloc/projects_bloc.dart';
import 'package:xp_desktop/shell/cubit/shell_cubit.dart';
import 'package:xp_desktop/toast/cubit/toast_cubit.dart';
import 'package:xp_desktop/workflow_builder/workflow_builder.dart';

import '../helpers/fakes.dart';
import '../helpers/pump_app.dart';

final created = DateTime.utc(2026, 10, 13, 9);

WorkflowVersionInfo versionInfo(int version) => WorkflowVersionInfo(
  id: 'wfv_$version',
  version: version,
  createdAt: created,
);

/// A workflow of the owner's: a check stage, then a matrix build with a
/// gated step.
const releaseYaml = r'''
schema: 1
name: Store release
description: Builds and uploads the prod flavor.
lock: project
inputs:
  notes:
    description: Release notes.
    default: ''
stages:
  - name: check
    jobs:
      check:
        steps:
          - kind: git.checkout
          - kind: guard
            with:
              checks: [source, credentials]
  - name: build
    jobs:
      build:
        name: Build ${{ flavor.name }} for ${{ platform }}
        matrix:
          platform: ${{ platforms }}
          flavor: [prod]
        if: flavor.prod
        capabilities: [flutter]
        steps:
          - kind: git.checkout
          - kind: build.android
            if: platform == 'android'
            with:
              artifact: aab
          - kind: upload.play
            gate: store_submission
            with:
              track: internal
''';

final releaseWorkflow = Workflow(
  id: 'wf_mine',
  projectId: 'prj_1',
  name: 'store-release',
  builtin: false,
  version: versionInfo(2),
  versions: [versionInfo(1), versionInfo(2)],
  yaml: releaseYaml,
);

Workflow mine({DateTime? archivedAt, WorkflowBasedOn? basedOn}) => Workflow(
  id: 'wf_mine',
  projectId: 'prj_1',
  name: 'store-release',
  builtin: false,
  version: releaseWorkflow.version,
  versions: releaseWorkflow.versions,
  yaml: releaseYaml,
  archivedAt: archivedAt,
  basedOn: basedOn,
);

final devBuild = Workflow(
  id: 'wf_dev',
  projectId: 'prj_1',
  name: 'dev-build',
  builtin: true,
  version: versionInfo(1),
  versions: [versionInfo(1)],
  yaml:
      'schema: 1\nname: Dev build\nstages:\n  - name: build\n    jobs:\n'
      '      build:\n        steps:\n          - kind: git.checkout\n',
);

WorkflowSummary summaryOf(Workflow workflow) => WorkflowSummary(
  id: workflow.id,
  projectId: workflow.projectId,
  name: workflow.name,
  builtin: workflow.builtin,
  version: workflow.version,
);

const schema = WorkflowSchema(
  schema: 1,
  steps: [
    StepType(
      kind: 'build.android',
      withKeys: ['artifact', 'obfuscate'],
      title: 'Build Android',
      description: 'Builds an APK or an App Bundle.',
      group: 'Build',
      keys: [
        StepKeySchema(
          name: 'artifact',
          type: StepKeyType.string,
          options: ['apk', 'aab'],
          defaultValue: 'apk',
          description: 'What to build.',
        ),
        StepKeySchema(
          name: 'obfuscate',
          type: StepKeyType.boolean,
          defaultValue: false,
        ),
      ],
    ),
    StepType(
      kind: 'build.ios',
      withKeys: ['exportOptionsPlist'],
      title: 'Build iOS',
      description: 'Builds and signs an IPA.',
      group: 'Build',
      keys: [
        StepKeySchema(
          name: 'exportOptionsPlist',
          type: StepKeyType.string,
          required: true,
          description: 'The export options plist.',
        ),
      ],
    ),
    StepType(kind: 'command', withKeys: ['run']),
    StepType(kind: 'git.checkout', withKeys: ['commitFrom']),
    StepType(kind: 'guard', withKeys: ['checks']),
    StepType(kind: 'upload.play', withKeys: ['artifactsFrom', 'track']),
  ],
  gates: ['prod_release', 'push', 'store_submission'],
  capabilities: ['android', 'flutter', 'ios-sign'],
  matrixAxes: ['platform', 'flavor'],
  platforms: ['android', 'ios'],
  variables: ['flavor', 'flavor.name', 'flavor.prod', 'platform'],
);

/// The templates the engine offers in these tests.
const templates = [
  WorkflowTemplate(
    id: 'blank',
    title: 'Blank',
    description: 'One job.',
    yaml:
        'schema: 1\nname: New workflow\nstages:\n  - name: build\n'
        '    jobs:\n      build:\n        steps:\n'
        '          - kind: git.checkout\n',
  ),
  WorkflowTemplate(
    id: 'tests',
    title: 'Tests only',
    description: 'Runs the tests.',
    yaml:
        'schema: 1\nname: Test\nstages:\n  - name: test\n'
        '    jobs:\n      test:\n        steps:\n'
        '          - kind: git.checkout\n',
  ),
];

/// A workflows repository over [releaseWorkflow] and [devBuild], whose
/// engine finds no issue.
MockWorkflowsRepository workflowsRepository() {
  final repository = MockWorkflowsRepository();
  when(
    () => repository.listWorkflows('prj_1'),
  ).thenAnswer((_) async => [summaryOf(devBuild), summaryOf(releaseWorkflow)]);
  when(repository.schema).thenAnswer((_) async => schema);
  when(repository.templates).thenAnswer((_) async => templates);
  when(() => repository.getWorkflow('prj_1', 'wf_mine'))
      .thenAnswer((_) async => releaseWorkflow);
  when(() => repository.getWorkflow('prj_1', 'wf_dev'))
      .thenAnswer((_) async => devBuild);
  when(() => repository.validate('prj_1', any()))
      .thenAnswer((_) async => const ValidateWorkflowResponse(valid: true));
  return repository;
}

/// Pumps the builder of `prj_1` over [repository] and lets it load.
Future<void> pumpBuilder(
  WidgetTester tester, {
  MockWorkflowsRepository? repository,
  String? workflowId,
  Brightness brightness = Brightness.light,
  FilePicker? pickFile,
  FileSaver? saveFile,
  ShellCubit? shell,
  ToastCubit? toasts,
}) async {
  await tester.pumpApp(
    WorkflowBuilderPage(projectId: 'prj_1', workflowId: workflowId),
    shell: shell,
    toasts: toasts,
    workflowsRepository: repository ?? workflowsRepository(),
    services: testServices(pickFile: pickFile, saveFile: saveFile),
    brightness: brightness,
    projects: projectsIn(const ProjectsState(loaded: true, projects: [orbit])),
  );
  await settle(tester);
}

/// Lets the loads and the debounced check finish.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 500));
  }
}
