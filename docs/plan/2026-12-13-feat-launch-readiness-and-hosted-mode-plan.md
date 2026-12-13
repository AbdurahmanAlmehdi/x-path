---
title: "feat: launch readiness and a hosted mode for xpd"
type: feat
date: 2026-12-13
status: accepted; the owner accepted every recommended answer (2026-12-13)
---

## feat: launch readiness and a hosted mode for xpd

## Overview

Two parts, both in this repository and both Apache-2.0:

- **Part A: launch readiness.** Security fixes, the dashboard gaps, App Store submission and the website, ending with
  the public launch of self-hosted XPath.
- **Part B: a hosted mode for `xpd`.** `xpd serve --hosted` makes an engine safe to put on the internet and to run
  for people who do not own the machine: it runs no customer code, refuses inputs that reach the engine's host,
  takes its members and limits from an operator, and gives an operator what they need to run many engines (JSON logs,
  metrics, a readiness check, backup and restore). A team that exposes its own an engine to the internet gets the same
  protections, and a hosted XPath service can run one hosted-mode engine per team.

Shorebird is out of scope: nothing here adds, removes or changes Shorebird support.

## Problem Statement

The engine is built for one trusted team on its own machine:

- **The engine runs customer code.** It always registers a `LocalRunner` (`apps/xpd/lib/src/cli/serve_command.dart:486`),
  `--slots` must be at least 1 (`serve_command.dart:162-167`), `LocalRunner.accepts` takes every step kind, and the
  scheduler prefers the engine (`packages/xp_engine/lib/src/scheduler/scheduler.dart:43-49`). A `command` step runs any
  executable with the engine's environment. `test` is engine-only (`remote_step_policy.dart`, D-21) and runs
  `flutter test`, which is the project's own code.
- **A workflow can read any secret.** A `command` step's `secretEnvironment` and `secretFiles` come straight from the
  workflow document (`packages/xp_engine/lib/src/dispatch/step_planners.dart:199-224`), and
  `JobRunner._secretEnvironment` reads any key from the store (`packages/xp_engine/lib/src/jobs/job_runner.dart:678-712`),
  the GitHub token included. Only deliveries to runners are limited (`RunnerSecretGrants`). So a `developer` can save
  a workflow that writes an admin-only secret to a file.
- **The engine's host is reachable through the API.** `POST /projects` with `path` scans any folder on the engine
  machine, and `file://` origins are accepted (`project_service.dart:92-101,170-182`, ADR 0015).
- **Nothing limits a request.** `readJsonBody` reads a whole body (`apps/xpd/lib/src/api/request_body.dart:20-38`),
  runner artifact uploads have no maximum (`runners_routes.dart:111-133`), there are no quotas, and the only rate
  limit is the sign-in code counter, which counts by remote address. Behind a reverse proxy every caller has the
  proxy's address, so 20 wrong codes from one person lock out everyone.
- **People come only from a shell on the engine host or an admin.** There is no way for another system to create
  people, issue sign-in codes, set limits or read usage.
- **Nothing helps an operator.** No metrics, logs in plain text, no backup or restore command (the only copy is
  `VACUUM INTO` before a migration, `sqlite_database.dart:136-141`), and `/health` answers OK whenever the process
  answers.
- **Product gaps a new team hits first:**
  - App Store review submission is never called (`createReviewSubmission` and `submitReviewSubmission` in
    `app_store_connect.dart:41-47` are used only by tests). There are no TestFlight groups or external testers.
  - Google Play has no promotion between tracks.
  - The dashboard cannot edit store ids, gates, base branch or the iOS-on-Linux toggle (`PATCH /projects/{id}` and
    `PUT /projects/{id}/gates` are unused in `apps/xp_web`). It cannot download artifacts, and its home page is a
    placeholder.
  - Pairing a runner shows only the `xp runner pair` line, not how to install `xp` or keep it running.
  - The website still says XPath needs a Mac and does not mention the dashboard.

## Proposed Solution

1. **Part A** closes the security bugs and the product gaps above, refreshes the site and launches self-hosted XPath.
2. **Part B** adds `--hosted` (or `XPATH_HOSTED=1`), off by default:
   - the engine runs no customer code: no local slots, and only engine-safe step kinds run on it; `test` moves to
     runners on every engine;
   - no `path`, `file://` or `local` projects, no `gh auth token` import, and git hosts on private addresses refused;
   - a `control` token kind and `/api/v1/control/*` routes for people, sign-in codes, limits, state, usage and
     backups, so an operator's system can manage the engine;
   - people get an email and an external id;
   - limits on bodies, artifacts, projects, runners, people, storage and concurrent jobs, and a `read_only` state;
   - JSON logs, `/metrics`, `/ready`, and `xpd backup` / `xpd restore`.

## Decisions

Each decision has a recommended answer. **The owner accepted all nine recommended answers on 2026-12-13.** An
answer can still change in review without restructuring the plan, except H-01.

| # | Question | Recommended answer |
|---|---|---|
| H-01 | Does a hosted deployment share one engine between teams, or run one engine per team? | **One engine per team.** Sharing needs a team column in every table, a server database, and the scheduler, runner hub, limiter and events moved out of process memory: most of `xpd` rewritten. One engine per team reuses it and keeps each team's keys apart. Hosted mode is built for that. |
| H-02 | Where do App Store Connect, Play and Firebase credentials live on a hosted engine? | **On the engine, as today, encrypted with a master key that is not on the same disk as `secrets.enc`** (the engine already reads it from `$CREDENTIALS_DIRECTORY/xpath-master-key`). Moving uploads to runners is a large change to D-09 and ADR 0010; it is the first item under Future Considerations. |
| H-03 | Who owns people and roles on a hosted engine? | **The operator, through the control API.** The People page becomes read-only in hosted mode. Tokens stay on the engine and are made from the dashboard as today. Amends ADR 0017. |
| H-04 | Which steps may a hosted engine run itself? | **Only steps that run no project code:** `git.checkout`, `git.push`, `git.tag`, `git.releaseBranch`, `version.bump`, `guard`, `gate`, `record.manifest`, `upload.*`, `github.*`, `store.rollout`. Everything else, `test` and `command` included, needs a runner. |
| H-05 | iOS builds on Linux with hosted engines? | **Not offered or advertised.** ADR 0014 says it is likely outside Apple's SDK agreement. A team's own Linux runner may still opt in, as today. |
| H-06 | Retention defaults in hosted mode? | **Artifacts: the newest 3 per flavor and 30 days. Logs: 30 days.** The operator can change them through limits. |
| H-07 | Telemetry? | **D-24 stays: no telemetry in the engine, CLI or app.** `/metrics` is pulled by the operator, never sent anywhere by the engine. |
| H-08 | Is `--hosted` documented for teams that host their own engine? | **Yes.** It is the recommended setting for an engine reachable from the internet. |
| H-09 | When is the self-hosted launch? | **At the end of Part A.** Part B does not block it. |

## Technical Approach

### Hosted mode

Each rule is checked in one place, a `HostedPolicy` in `xp_engine`, so the rest of the code asks the policy instead
of reading the flag.

| Area | Self-hosted (today) | Hosted |
|---|---|---|
| Local execution | `LocalRunner` with `--slots ≥ 1` | `--slots 0` allowed and the default; the engine runs only H-04 kinds through an `EngineStepRunner` that starts no process but `git` |
| `test` | engine-only | runner-eligible on every engine; the runner sends the result and the engine judges it against the baseline |
| `command` secrets | any key | only keys of credentials assigned to the job's project and flavor, never `github.token` (fixed on every engine in Phase A1) |
| Projects | git URL, `path`, `file://` | git URL over HTTPS or SSH; hosts on private, loopback or link-local addresses refused |
| Git identity | the engine user's SSH key and the GitHub token | an SSH key the engine generates and shows, to add as a deploy key, and the GitHub token |
| People | admins create people and codes | the control API creates people and codes; the People page is read-only |
| Public and runner URL | `xpd settings public-url`, the Settings page | `XPATH_PUBLIC_URL`, read-only in the dashboard |
| Limits | none | body size, artifact size, projects, runners, people, storage, concurrent jobs |
| State | always active | `active`, `read_only` (no dispatch, no new runners or credentials), `suspended` (control API and `/health` only) |
| Sign-in limiter | per remote address | per client address from `X-Forwarded-For` of the one trusted proxy, plus per code |
| Logs and metrics | plain text | JSON lines on stdout, `/metrics` for the control token |

### The control API

A new token kind `control`: one per engine, given to the engine at start as a SHA-256 hash in
`XPATH_CONTROL_TOKEN_SHA256`, so its value is never stored by the engine. It reaches only `/api/v1/control/*`:

| Route | What |
|---|---|
| `PUT /control/people/{externalId}` | create or update a person (name, email, role) |
| `DELETE /control/people/{externalId}` | remove a person (soft, as today) |
| `POST /control/people/{externalId}/sign-in-codes` | a one-time sign-in code for that person (ADR 0018, D9) |
| `PUT /control/limits` | limits and retention |
| `PUT /control/state` | `active`, `read_only` or `suspended` |
| `GET /control/usage` | people, projects, runners, jobs in a period, storage bytes |
| `POST /control/backups` | write a consistent backup into the data directory |

The docs tell operators to keep `/api/v1/control/*` off the public internet at their proxy.

### Data model

Migration v27:
- `person.email TEXT` and `person.external_id TEXT`, each unique when not null;
- the `device_token` rebuild to add the `control` kind (as v23 did for `web`);
- `engine_setting` rows `hosted_limits` (JSON) and `hosted_state`.

### Runners, CLI and agents against a hosted engine

Nothing new is needed on the runner side: a runner dials out over HTTPS to `/runners/connect`, so it works from
behind NAT without a tunnel. The pair dialog (Phase A2) shows the full install and pairing commands. The runner still
needs its own deploy key for the repository (ADR 0009). `xp connect https://<engine>` and `xp mcp` work with a `cli`
or `mcp` token from the Tokens page.

## Implementation Phases

Each phase is one PR, leaves the gate green, and lands its own ADR, migration golden, contract tests and `xp_client`
methods where it touches the engine. Sizes are rough: S (under 1k lines), M (1–3k), L (over 3k).

Shell setup for the engine phases:

```sh
export PATH="$PWD/.fvm/flutter_sdk/bin:$HOME/.pub-cache/bin:$PATH"
```

### Part A: launch readiness

#### Phase A1: Secrets and internet-exposure fixes (S)

- **Status:** In review
- **Built (notes for later phases):**
  - `CredentialMaterial.keysOf(kind, secretKey)` lists every secret key of a credential; the `command`
    planner (`_flavorSecrets`) and `erase` use it. A job without a flavor may name no secret.
  - `TrustedProxies` (`apps/xpd/lib/src/api/trusted_proxies.dart`) is a serve option, ADR 0020. Hosted mode
    passes its edge proxy here.
  - `BodyLimits` (`apps/xpd/lib/src/api/body_limits.dart`): `--max-body` and `--max-artifact` in MiB, `413
    payload_too_large`. Hosted mode's limits (B3) can reuse it.
  - Review triage: 44 of the 51 web dashboard findings were already fixed and 2 are by design. Open, all P3
    cleanups: FINDING-26 (stores not on `useLoad`/`useCommand`), 30 (workflow keys copied in `xp_web`), 35 (no
    ADR note on which layer is authoritative for roles), 36 (`TokenInfo`/`Me` mapping repeated), 45
    (`Permission.minimumRole` in `xp_api`). The global sign-in ceiling (200 in 10 minutes) can still keep
    everyone out for 10 minutes; a code has 80 random bits, so it stays.
- **Scope:**
  - A `command` step may name only secrets of credentials assigned to the job's project and flavor (and their
    passwords); `github.token` and other projects' credentials are refused when the run is planned, with a clear
    message. The built-in planners keep working (`step_planners.dart:1153-1160`).
  - A trusted proxy option (`xpd serve --trusted-proxy <ranges>` or `XPATH_TRUSTED_PROXY`): when the peer is that
    proxy, the sign-in limiter keys on the rightmost `X-Forwarded-For` address that is not a proxy (ADR 0020). It is
    a serve option, not a setting, because it describes how the engine is deployed. No per-code counter: a code has
    80 random bits, and the global limit already keeps guessing from many addresses slow.
  - A maximum JSON body (1 MiB default, configurable) in `readJsonBody`, `413` above it; a maximum artifact upload
    (4 GiB default, configurable) checked against `Content-Length` before reading.
  - SECURITY.md scope names the web dashboard.
  - Triage the open P2 and P3 findings of the web dashboard review: fix each or file an issue for it.
- **Files touched:** `packages/xp_engine/lib/src/dispatch/step_planners.dart`, `packages/xp_engine/lib/src/jobs/job_runner.dart`,
  `packages/xp_engine/lib/src/signin/sign_in_code_service.dart`,
  `apps/xpd/lib/src/api/{request_body,allowed_origins,session/session_routes,runners/runners_routes}.dart`,
  `apps/xpd/lib/src/cli/settings_command.dart`, `packages/xp_api/openapi.yaml`, `SECURITY.md`, tests.
- **Acceptance criteria:**
  - A workflow with `secretEnvironment: {X: github.token}` fails to dispatch with `422` and names the key.
  - Behind a trusted proxy, 20 wrong codes from one forwarded address do not block another address.
  - A 2 MiB JSON body gets `413`; an artifact over the limit is refused before any byte is written.
- **Validation:** `melos run test:coverage:strict && melos run test:contract`

#### Phase A2: Dashboard gaps (M)

- **Status:** Not started
- **Scope:**
  - A project settings page: store ids per flavor (Apple app id, Firebase Android and iOS app ids), base branch,
    gates, the iOS-on-Linux toggle, remove project. Uses `PATCH /projects/{id}` and `PUT /projects/{id}/gates`.
  - Artifact download and pin on the job view (`/artifacts/*`).
  - A real home page: a setup checklist (GitHub token, project, credentials, store ids, runner, first build), like
    the Mac app's `setup_checklist.dart`, then recent runs and pending approvals.
  - An engine health panel from `/doctor` and `/status`.
  - The pair dialog shows, per OS, the install one-liner, the Docker command, `xp runner pair`, then
    `xp runner install-service` and `xp runner doctor`.
  - `docs/guide/quickstart.md` gains a browser path.
- **Files touched:** `apps/xp_web/src/features/{projects,jobs,runners}/**`, new `apps/xp_web/src/features/{home,engine}`,
  `apps/xp_web/src/app/router.ts`, `docs/guide/{quickstart,dashboard,runners}.md`, unit and end-to-end specs.
- **Acceptance criteria:**
  - An end-to-end run against a real `xpd` goes from sign-in to a green `test` run on a paired runner without `xp`.
  - Store ids set on the web are used by the next `dev-build` without dispatch inputs.
- **Validation:** `(cd apps/xp_web && npm run lint && npm run test && npm run test:e2e) && tool/e2e/web_e2e.sh`

#### Phase A3: App Store submission, TestFlight groups and Play promotion (M)

- **Status:** Done, in one pull request (the owner's choice).
- **Notes:**
  - How a version goes live once Apple approves it is a setting of each flavor (`appStoreRelease`: `manual`,
    `automatic` or `phased`; unset leaves App Store Connect as it is), in the profile and the web settings page,
    not a dispatch input (the owner's choice).
  - `submitForReview` is off by default; `testFlightGroups` gives the build to groups without a submission. Both
    run in a `submit` stage after `finalize`, so the release is tagged before anything goes to Apple.
  - Apple processes a build after the upload returns: the new Apple steps wait for `VALID` (up to an hour) and fail
    on a build with no export compliance answer.
  - Promotion is a release action like a rollout: `POST /releases/{id}/promote`, the `release-promote` built-in,
    `xp releases promote`, the MCP tool `request_promotion` and a button on the web release page. Its run counts as
    a rollout run of the release, and the release's Play entry follows the build to the new track (`track` in
    the store status).
- **Scope:**
  - After `upload.appStore`, new steps: `appStore.prepareVersion` (create or reuse the App Store version, attach the
    build, set "What's new") and `appStore.submit` (create and submit the review submission), behind the existing
    `store_submission` gate.
  - `testFlight.distribute`: add the build to named beta groups, and submit it for beta review when a group is
    external.
  - `play.promote`: move a release from one track to another, gated like a rollout.
  - The built-in `prod-release` gains the submit step as an option (input `submitForReview`, default off), in a new
    built-in workflow version.
  - The store fakes under `tool/e2e/fake_stores` cover each new call.
- **Files touched:** `packages/xp_engine/lib/src/stores/{apple,play}/**`, `packages/xp_engine/lib/src/steps/**`,
  `packages/xp_engine/lib/src/dispatch/step_planners.dart`, the built-in workflow documents,
  `packages/xp_api/openapi.yaml`, `docs/guide/releases.md`, `docs/reference/stores.md`, `tool/e2e/**`.
- **Acceptance criteria:**
  - `release_e2e.sh prod` against the fakes ends with a submitted review and a build in an external beta group.
  - Without the gate approved, nothing is submitted.
- **Validation:** `melos run test:coverage:strict && tool/e2e/release_e2e.sh prod`

#### Phase A4: Website, docs and the self-hosted launch (S)

- **Status:** Not started
- **Scope:**
  - The site says what XPath does today: the dashboard, runners on your own machines, agents behind approvals. It
    drops "needs a Mac" and does not advertise iOS on Linux (H-05). A docs section rendered from `docs/guide`, and the
    demo video.
  - Repository topics, the social preview, a pinned discussion for feedback.
  - Launch posts in the Flutter community.
- **Files touched:** `site/**`, `README.md`, `demo-video/` (the source; the render published as a release asset or
  a video link).
- **Acceptance criteria:** the site makes no claim the code does not back.

### Part B: hosted mode

#### Phase B1: An engine that runs no project code (L)

- **Status:** Not started
- **Research first (in the phase):** measure idle memory and CPU of one `xpd` with no slots, five projects and two
  runners connected; confirm which scan and probe calls start processes (the scanner is believed to only parse
  files); list every place that calls the process supervisor on the engine.
- **Scope:**
  - `--slots 0` is allowed. `HostedPolicy.engineRunnable(kind)` holds the H-04 list. With `--hosted`, the
    `LocalRunner` is replaced by an `EngineStepRunner` that accepts only those kinds; a job with any other kind waits
    for a runner and says so.
  - `test` becomes runner-eligible on every engine: the runner sends the test report over the lease protocol, the
    engine stores the run and judges it against the baseline (D-21 keeps the judgement on the engine). Update
    `RemoteStepPolicy`, the runner agent, and ADR 0010's note on `test`.
  - Built-in workflows get new versions where a job mixes engine-only and project-code steps.
  - ADR 0021: hosted mode and what an engine may run.
- **Files touched:** `packages/xp_engine/lib/src/{scheduler,runners,steps,dispatch,testing}/**`,
  `apps/xpd/lib/src/cli/serve_command.dart`, `apps/xp/lib/src/runner/**`, `packages/xp_api/lib/src/**` (lease
  frames), `docs/adr/0021-hosted-mode.md`, `docs/reference/{runners,workflows}.md`, tests and
  `tool/e2e/runner_loss_e2e.sh`.
- **Acceptance criteria:**
  - With `--hosted --slots 0` and no runner, `dev-build`'s `check` and `upload` jobs run on the engine and its
    `build` job waits for a runner; a `command` job never starts on the engine.
  - A test proves a hosted engine starts no process but `git`.
  - A `test` run on a runner records a baseline and shows new failures exactly as an engine-run test did.
  - An engine without `--hosted` behaves as before.
- **Validation:** `melos run test:coverage:strict && tool/e2e/release_e2e.sh dev && tool/e2e/runner_loss_e2e.sh`

#### Phase B2: Hosted restrictions on projects, git and settings (M)

- **Status:** Not started
- **Scope:**
  - In hosted mode `POST /projects` refuses `path`, `file://` and `local`; git URLs whose host resolves to a private,
    loopback or link-local address are refused, and checked again at fetch time.
  - The engine generates its own SSH key pair on first start (kept in the secret store) and shows the public key in
    the dashboard and `xp`, to add as a deploy key. Hosted engines use only that key.
  - `POST /github-token/import` (runs `gh auth token`) is refused in hosted mode.
  - The public and runner URL come from `XPATH_PUBLIC_URL` and are read-only.
- **Files touched:** `packages/xp_engine/lib/src/{projects,git,signin}/**`,
  `packages/xp_adapters/lib/src/git/cli_git_service.dart`, `apps/xpd/lib/src/api/{projects,github,settings}/**`,
  `apps/xp_web/src/features/{projects,settings}/**`, docs.
- **Acceptance criteria:** each refused input returns `403` with a reason; a GitHub and a Bitbucket project clone with
  the engine's deploy key.

#### Phase B3: The control API, people and limits (M)

- **Status:** Not started
- **Scope:**
  - Migration v27, the `control` token kind, `AccessPolicy` rows for it (it may use only `/control/*`), and the
    routes in "The control API".
  - Limits enforced where things are created: projects, runners (pairing), people, concurrent jobs (the scheduler),
    storage (artifact upload and housekeeping), with `402` and a message naming the limit.
  - `read_only` refuses dispatch, pairing and new credentials with `402`; `suspended` refuses everything but
    `/control/*` and `/health`.
  - The dashboard shows a banner for `read_only` and for a limit reached; the People page is read-only in hosted mode.
  - ADR 0022: the control API, and people owned by the operator in hosted mode (amends ADR 0017).
- **Files touched:** `packages/xp_adapters/lib/src/sqlite/migrations.dart` and `snapshots/v27.sql`,
  `packages/xp_engine/lib/src/{access,people,tokens,scheduler,artifacts,runners,projects}/**`,
  `apps/xpd/lib/src/api/control/**` (new), `apps/xpd/lib/src/api/api_handler.dart`, `packages/xp_api/openapi.yaml`,
  `apps/xp_web/src/features/people/**`, `docs/adr/0022-control-api.md`.
- **Acceptance criteria:** contract tests for every control route; a limit test per resource; a `read_only` engine
  still serves the dashboard and logs.

#### Phase B4: Operating engines (M)

- **Status:** Not started
- **Scope:**
  - `XPATH_LOG_FORMAT=json`: one JSON object per line with level, time, component, and job, run and project ids.
  - `/metrics` (Prometheus text format, control token only): jobs by state, queue wait, runner count and lease
    losses, store poll errors, storage bytes, request counts and latency by route.
  - `/ready`: database writable, data directory has free space, secret store unlocked.
  - `xpd backup <dir>`: an online SQLite backup plus a copy of `secrets.enc`, consistent with each other, without the
    master key; `xpd restore <dir>` into an empty data directory. Documented for every engine.
- **Files touched:** `apps/xpd/lib/src/{cli,api,service}/**`, `packages/xp_adapters/lib/src/sqlite/sqlite_database.dart`,
  `packages/xp_secrets/lib/src/encrypted_file/**`, `docs/guide/storage.md`, `docs/reference/engine.md`.
- **Acceptance criteria:** a backup taken during a running job restores to an engine that starts, unlocks with the
  original master key and shows the job as interrupted (ADR 0006).

## Alternative Approaches Considered

- **One engine shared by many teams.** See H-01. Revisit only if per-engine memory, measured in B1, turns out too
  high.
- **Store credentials only on runners now.** The strongest trust story, but it moves uploads, store polling and
  credential health checks off the engine. Kept as the first follow-up (H-02).

## Success Criteria

- A new team goes from the website to a green build on its own runner with only a browser and one command on the
  runner.
- A hosted engine starts no process but `git`, proven by a test.
- An engine restores from `xpd backup` with its projects, credentials, runs and releases.

## Dependencies & Prerequisites

- The owner's answers to H-01 to H-09.
- The triggers and pull-request feedback work (brainstormed 2026-11-12) is a separate plan; a hosted engine has a
  public URL, so webhooks work there without polling.

## Risk Analysis & Mitigation

| Risk | Mitigation |
|---|---|
| A step kind that runs project code slips into the engine list | `HostedPolicy` is one list with a test per kind, and B1's test asserts no process but `git` starts |
| Store credentials sit on an engine someone else operates (H-02) | the master key off the data disk, documented clearly; runner-held uploads as the first follow-up |
| Moving `test` to runners changes baseline behaviour | B1 compares results of the same suite run on the engine and on a runner |
| Apple SDK terms | no iOS on Linux advertised for hosted engines (H-05) |

## Future Considerations

- Store uploads and status checks on the team's own runner, so no store key leaves their machines.
- A GitHub App: installation tokens instead of a pasted token, check runs and webhooks.
- Per-job containers and declared caches on Linux runners (brainstormed 2026-11-12).

## Documentation Plan

- ADR 0020 (a trusted proxy for the sign-in limiter, Phase A1), ADR 0021 (hosted mode) and ADR 0022 (the
  control API, amending ADR 0017).
- `docs/guide`: a browser quickstart, runners from the dashboard, backup and restore, the `--hosted` flag.
- `docs/reference/engine.md`: hosted mode, metrics, readiness, logs.

## References & Research

- ADR 0002 (SQLite), 0006 (job recovery), 0009 (runner source access), 0010 (split built-in workflows), 0011 (runner
  token scope), 0013 (named credentials), 0014 (iOS builds on Linux), 0015 (any git host), 0017 (people and roles),
  0018 (web dashboard), 0019 (token expiry).
- `packages/xp_engine/lib/src/runners/remote_step_policy.dart`, `runner_secret_grants.dart`
- `packages/xp_engine/lib/src/scheduler/scheduler.dart`, `scheduler_runner.dart`
- `packages/xp_engine/lib/src/jobs/job_runner.dart:678-712`, `dispatch/step_planners.dart:172-228`
- `packages/xp_secrets/lib/src/encrypted_file/master_key.dart`
- `apps/xpd/lib/src/cli/serve_command.dart`, `apps/xpd/lib/src/api/request_body.dart`
- The 2026-11-12 brainstorm (CI triggers, web dashboard, per-job containers), in git history before #47.
