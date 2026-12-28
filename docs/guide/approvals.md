# Approvals

Some actions change what your users get or what is on GitHub, so XPath waits for you before it does
them. A step behind a gate stops its job until a releaser approves or denies it in the app, the
[web dashboard](dashboard.md) or with `xp`. Agents can ask for these actions, but never approve
them.

## What waits for approval

A workflow puts a gate in front of a step with `gate: <action>`. The built-in workflows use these:

| Gate | Where | If you approve |
|---|---|---|
| `prod_release` | `prod-release`, before the release branch is cut | The release is built and uploaded to the stores. |
| `push` | `prod-release`, `shorebird-patch` | The release branch is pushed; the same approval covers the tag push at the end of the run. |
| `prod_patch` | `shorebird-patch`, `shorebird-track` | A Shorebird patch is published, promoted or rolled back. |
| `merge` | `release-merge` | The release pull request is merged with a merge commit. |
| `rollout` | `release-rollout`, `release-promote` | A store's phased or staged rollout changes, or a Play release moves to another track. |
| `store_submission` | `prod-release`, when the dispatch sets `submitForReview` | The iOS build is submitted to App Store review. |

Two more gates are there for your own workflows: `delete`, and `command`, which the next section
explains. A dev build or a test run has no gate, so it never waits.

## Steps that always wait

These steps wait for approval whatever the workflow says, whoever wrote it and whoever starts it. If
the workflow names no gate for one, the engine puts it there when the run is dispatched:

| Step | Gate |
|---|---|
| `git.push`, `github.createPr` | `push` |
| `github.mergePr` | `merge` |
| `shorebird.patch`, `shorebird.track` | `prod_patch` |
| `upload.play` to any track but `internal` | `prod_release` |
| `store.rollout`, `play.promote` | `rollout` |
| `appStore.submit` | `store_submission` |
| `command`, in a run an agent started or a workflow that names the `command` gate | `command` |

The engine looks at the track the run really uses, so a track that comes from an input counts too.
You approve once per gate and run: a gate the run already passed, earlier in the job or in an
earlier stage, is not asked again.

A `command` step can run any program on the engine, so read the workflow before you approve one.
An agent can save a workflow with a command only when a step names `gate: command`, and once one
does, every command of the workflow waits, also in a run you start yourself. To run them without
asking, check the workflow and save it without the gate. Commands in a workflow that names no such
gate run at once when you start it. That includes a workflow an agent saved before XPath had this
rule, so check those once.

Uploads to Firebase App Distribution, TestFlight and Google Play's `internal` track reach only
testers and do not wait, whichever flavor they build.

A runner cannot ask for approval. When the engine adds a gate to a job that only a runner can do,
such as an iOS patch with the engine on Linux, the dispatch is refused: put the gate on a step of
a job in an earlier stage, as `shorebird-patch` does.

A run started before the engine knew these gates cannot be resumed when it has such a step without
one. Run the workflow again.

While a job waits it is in `waiting_for_approval`. It holds no slot and no runner, but a run of a
workflow with `lock: project` keeps the project, so the next release or patch queues behind it.

## Who can approve

Two things decide: the person's role, and the kind of token they use (ADR 0017).

- **The role.** A `releaser` or an `admin` approves and denies. A `viewer` or a `developer` sees
  the approval but gets `403` on approve and deny; a developer may still ask for the gated
  release actions, which then wait for a releaser. [Roles](dashboard.md#roles) lists what each
  role may do, and an admin sets them in the dashboard's **People**.
- **The token.** The Mac app (`app`), the `xp` command line (`cli`) and the web dashboard (`web`)
  decide, for the person they belong to. An `mcp` token, the one `xp mcp` uses, and a runner's
  token get `403` whatever the role, and no MCP tool approves or denies. So an agent that
  dispatches a production release stops at the gate and tells you; see
  [Use XPath from an agent](mcp.md).

The approval records the person who decided, next to the device.

The same rules cover actions that move a release on without a gate step. Marking a store status by
hand, abandoning a release and setting its store texts need a releaser; deleting files to free disk
space needs an admin. `mcp` and runner tokens may do none of them.

## Approve in the app

- **The needs-you bar** of a project shows the approval that expires first, with "Review…" (⇧⌘A)
  and "Deny…".
- **Approvals** in the sidebar is the inbox, with the count of what waits: Pending, Decided and
  Expired.
- **A macOS notification** and the menu bar extra appear when an approval starts to wait. Neither
  decides; "Review…" opens the confirmation sheet.

The confirmation sheet is the only place the app decides. It shows what the approval is bound to
(project, flavor, version, commit, job) and what happens if you approve. Approve takes ⌘↩ or a
click once a one-second delay is over; Return never approves. Deny takes an optional reason.

## Approve in the dashboard

**Approvals** in the [web dashboard](dashboard.md) works like the app's inbox: the count of what
waits next to its name, and Pending, Decided and Expired. **Approve…** and **Deny…** open the
same review, with the same one-second delay, and ⌘↩ or Ctrl+↩ approves. After you decide, the
inbox moves to Decided, so the approval stays in view. A developer or a viewer sees the approval,
and that their role cannot decide it.

## Approve with xp

```sh
xp approvals list --state pending              # --project <p> for one project
xp approvals show apr_...                      # action, project, commit, version, expiry
xp approvals approve apr_... --reason "Checked the build on a device"
xp approvals deny apr_... --reason "Wrong commit"
```

`xp runs show <run>` also names the approval a waiting run needs. The `xp` you approve with must be
connected with a `cli` token of a releaser or an admin (see [Install XPath](install.md)). An `xp`
exit code of 77 means the token or its person's role may not decide; 73 means the approval was
decided already.

## What an approval covers

An approval binds to one project, action, commit, version and run. If the commit or the version
changes, or you dispatch again, the engine asks anew. Every job of the run that waits at the same
gate, such as each platform of a release, goes on with the one approval.

- **The first decision wins.** When two people or devices decide at once, one wins and the other
  is told who decided it.
- **Approved:** the jobs that wait go on.
- **Denied:** the gate step fails with your reason, and the run fails.

## When an approval expires

An approval nobody decides within 24 hours turns `expired`, which counts as denied: the job that
waited fails. A decided or expired approval is final for its run. To try again, dispatch the
workflow again; the new run asks for a new approval.

## Set the gates of a project

Every gate is on for a new project. You can turn a gate off for one project, and then that action
goes ahead without asking. Turning a gate off also lets the jobs that wait at it go on.

- **In the app:** Project settings, Gates. Tick or untick each action.
- **With xp:** read the gates, or turn gates on. The CLI cannot turn a gate off; only the app can.

Turning a gate on needs a releaser; turning one off needs an admin in the app. The web dashboard
has no gates page yet.

```sh
xp gates show acme/app
xp gates tighten acme/app push merge
```

An `mcp` token can read the gates (the MCP tool `get_gates`) but never change them.

More: [The `xp` command line](../reference/clients.md) and [Releases](releases.md).
