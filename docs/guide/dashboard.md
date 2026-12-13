# The web dashboard

The engine serves a web dashboard on its own address: a setup checklist, the projects and their
settings, the runs, dispatching a workflow, the live log of a job and its artifacts, approvals,
releases, runners and the engine's health, in any browser. It is how a team on a Linux engine gets a GUI,
and how people other than the owner use XPath. Every page shows only what your role allows, and
the engine checks every request again.

## Sign in

There are no passwords. You sign in with a one-time sign-in code: 16 letters and digits, shown as
`XXXX-XXXX-XXXX-XXXX`. A code works once, for 10 minutes. A browser stays signed in for 8 hours,
then asks for a new code. Sign out from the top bar.

- **On the Mac app:** Settings, Web dashboard, Open dashboard. The browser opens signed in as you.
- **From the terminal:** `xp dashboard` does the same. `xp dashboard --print` prints the link
  instead of opening it.
- **With a code an admin gave you:** open the engine's address and enter the code on the sign-in
  page.

The link the app and `xp dashboard` open carries the code after `#`, which the browser never sends
to a server, and the dashboard takes it out of the address at once. To open it, they pass the link
to `open` (macOS) or `xdg-open` (Linux) as an argument, so for that moment the code is in the
machine's process list. That is the one place XPath puts a secret in a process argument, on
purpose: the code works once, expires in 10 minutes, and the browser uses it within seconds. On a
shared machine, `xp dashboard --print` keeps it out of the process list.

### The first admin of a new engine

An engine without the Mac app (a Linux bundle or the Docker image) starts with one admin, `Owner`,
and no sign-in code, so no one can sign in yet. On a server, put the [proxy](#behind-a-proxy) in
front of the engine first. Then, on the engine's machine, as the user that runs `xpd`:

```sh
xpd settings public-url https://<machine>.<tailnet>.ts.net
xpd person create --name Sam --role admin   # prints the id, and the code and a sign-in link on stderr
xpd person code Sam                         # a new code and link, when that one has expired
```

Open the link from any device that reaches the public URL: it signs you in. Like `xpd person`,
`xpd settings public-url` needs no token, and a running engine uses the new URL at once.

Without a public URL the commands print the code only. Enter it on the sign-in page:

- **On the engine machine,** when it has a desktop: open `http://127.0.0.1:7480` and enter the
  code.
- **Through an SSH tunnel,** for a server without a browser or a proxy. On your own machine:

  ```sh
  ssh -N -L 7480:127.0.0.1:7480 you@server
  ```

  Then open `http://localhost:7480` there and enter the code. Keep the local port the same as the
  engine's: the engine accepts a browser on the address of its own port only, so a tunnel from
  another local port is refused.

`xpd person code Owner` gives a code for `Owner` instead. An engine upgraded from an earlier
version has `Owner` too, who owns every token the engine had.

In Docker, run them with `docker exec xpath xpd person ...`. The engine in the container sees a
browser on the host come from Docker's network, not from its own machine, so a Docker engine's
dashboard needs the [proxy](#behind-a-proxy) even on the same machine.

## Roles

Each person has one role. A role includes everything the roles before it may do.

| Role | May |
|---|---|
| `viewer` | See every project, run, job, log, release and approval. Never a secret's value. |
| `developer` | Dispatch workflows, run again, cancel and resume jobs, add, update and scan projects (base branch, store ids, iOS builds on Linux), edit workflows, pin artifacts, and ask for the gated release actions (a new build, a merge, a rollout change, a patch move), whose approval needs a releaser. |
| `releaser` | Approve or deny gates, abandon a release, set its notes, store texts and store status, and turn a gate on. |
| `admin` | Manage people, sign-in codes and everyone's tokens, credentials, runners, storage, the GitHub token and the public URL; remove projects, and turn a gate off. |

A viewer sees no Dispatch button and no Cancel or Run again. A role change applies to the next
request; a person who is removed, or whose sign-in is revoked, is signed out at once, in every tab.

## The home page

The home page is where a new engine starts:

- **Get to a first build**, the setup checklist the Mac app has too: connect GitHub, add a project,
  add its credentials, set its store ids, find a machine for the builds (shown only when no runner
  can run a dev build) and run a first build. Each step that is not done has the button that does
  it, and the first one leads. It follows the engine's first project, and hides once every step is
  done or the project has a release.
- **Waiting for approval**: the gates that wait, each linked to its review.
- **Recent runs** of every project.
- **Engine health**: what the engine finds on its own machine (`GET /doctor`, the checks of
  `xp doctor`): its runner's tools, its secrets, its GitHub token, credentials refused at their
  last check and SSH to other git hosts, each missing one with its fix. **Check again** runs them
  again.

## Project settings

A project's **Settings** (from its page) has:

- **Repository**: the git host and remote, and the **base branch** releases start from.
- **Store ids** of each flavor: the Firebase Android and iOS app ids and the App Store Connect app
  id. The built-in workflows upload to them when a dispatch names none, so a `dev-build` after
  saving uploads to Firebase with no input. An empty id removes it. The scan fills in the Firebase
  ids the app's files name; your edits are kept apart from the scan, so a rescan never undoes them.
- **iOS builds on Linux**: whether Linux runners may build each iOS app (ADR 0014), with the
  reasons the project gives against it. Off sends every iOS job of the app to a Mac.
- **Gates**: the actions that wait for an approval. A releaser may turn a gate on; turning one off
  takes an admin and a confirmation, and lets the jobs that wait at it go on.
- **Remove the project** (admins): the engine forgets it, its workflows and runs; the repository,
  the stores and the credentials are not touched. A project with releases or jobs cannot be
  removed.

Changing the base branch, store ids and iOS-on-Linux switch takes a developer.

## Dispatch and follow a run

1. Open **Projects** and pick a project. Its page shows the apps and their flavors, and the newest
   runs.
2. **Dispatch…** (developers and up) opens the form: the workflow, the app, the flavors and
   platforms, the ref, the version and the workflow's inputs. It starts with the inputs of the
   workflow's last run. Below the form, the engine's plan says which jobs would run where, which
   gates they would stop at, and what is left out and why.
3. **Dispatch** starts the run and opens its page: its state, who started it, and its jobs by
   stage. The page follows the engine, so states change on their own.
4. Pick a job to see its steps and its log. The log follows the job live; scroll up to read and it
   stops following, **Follow** goes back to the end. The text can be selected and copied. If the
   connection drops, the log carries on from the last line it showed, without repeating a line.
5. **Artifacts** on the job's page lists the files it stored (the APK, AAB or IPA and the
   manifest) with their size and SHA-256. **Download** saves one; the engine sends its SHA-256
   in `X-Content-SHA256` to check it by. **Pin** (developers and up) keeps it when the engine frees
   up space.

**Runs** lists the runs of every project, newest first. The project, workflow and state filters
are in the address, so a filtered list can be bookmarked or shared.

## Edit a workflow

A project's **Workflows** shows a workflow as a pipeline next to its YAML; an edit in one shows in
the other, and the engine checks the YAML as you type. Select the workflow itself to edit its name,
description, lock and inputs (name, type, whether a dispatch must give it, options and default);
select a stage or a job to edit those. **Save** (⌘S or Ctrl+S) makes a new version; runs keep the
version they ran. A built-in workflow is read-only: **Copy to edit** makes one of your own from it.

**Import…** opens a YAML file as a new workflow to save under a name, and **Export…** saves the
YAML being edited as a file. **More** has **Versions…**, which compares any two versions and saves
an older one again as the newest, and, for a workflow of your own, **Rename…**, **Archive** (it
keeps its versions and runs and is no longer offered to dispatch) and **Delete…** (a workflow that
ran cannot be deleted; archive it instead). Viewers read workflows, compare versions and export;
changing them takes a developer.

## Pair a runner

**Runners**, **Pair runner…** (admins) makes a pairing token for a name. It works once, for 15
minutes, and is shown only in the dialog. The dialog has the commands for a **Linux** box (the
install script with `--runner --with-android`), a **Mac** (the install script) and **Docker** (the
runner image, with a volume that keeps its pairing): install, `xp runner pair` with the engine's
runner URL and the token, `xp runner install-service` to keep it running, and `xp runner doctor`
to see what it offers. Each has a copy button. [Runners](runners.md) has the details.

## Approve a gate, follow a release

**Approvals** shows how many gates wait next to its name. Pick one to see what it is bound to (the
project, flavor, version, commit and the job that waits) and what approving does. **Approve…**
and **Deny…** (releasers and up) open the review: Approve works a moment after it opens, and
Return never approves; ⌘↩ or Ctrl+↩ does. The first decision counts: if someone decided first, or
the approval expired, the review says who and how. The approval records your name, and the inbox
moves to Decided, so it stays in view.

A project's **Releases** shows each production release with its App Store and Google Play lanes,
its timeline, release notes, store texts, pull request and Shorebird patches. **Refresh** asks the
stores at once. **Merge**, a new build of a rejected version, the rollout buttons and the patch
moves (developers and up) each start a run that waits for a releaser's approval. Marking a store
by hand and saving the store texts need a releaser. A project's
**Tests** shows a test run against its baseline, new failures first; a job that ran tests links to
its results.

## Open the dashboard from another machine

The engine has no TLS of its own, and a sign-in cookie must not cross a network in the clear. So a
browser signs in only:

- on the engine's own machine, at `http://127.0.0.1:7480` or `http://localhost:7480`; or
- through the engine's **public URL**: an `https://` address of a proxy in front of the engine.

An engine started with `xpd serve --host` on an address other machines reach serves them the
sign-in page at `http://<engine-ip>:7480`, but it refuses the sign-in with the reason and the fix:
"A browser signs in only on the engine machine, or through the engine's HTTPS public URL", and to
put an HTTPS proxy in front of the engine and set its address as the public URL.

### Behind a proxy

Put an HTTPS proxy in front of the engine, then tell the engine its address. Any proxy that passes
WebSockets and the `Origin` header through works; these two are the shortest.

**Caddy**, on a machine with a domain name that points to it. Caddy gets the certificate by
itself. In the `Caddyfile`:

```text
xpath.example.com {
	reverse_proxy 127.0.0.1:7480
}
```

**Tailscale**, for a dashboard only your tailnet reaches (see
[Reaching the engine](runners.md#reaching-the-engine) for the setup):

```sh
tailscale serve --bg http://127.0.0.1:7480
tailscale serve status        # prints https://<machine>.<tailnet>.ts.net
```

A proxy on the engine machine must pass the browser's `Host` on (nginx: `proxy_set_header Host
$host;`; Caddy and `tailscale serve` do by default). One that rewrites `Host` to
`127.0.0.1:<port>` makes the engine treat public visitors as loopback and give them the cookie
without `Secure`.

Then set the public URL, as an admin, or on the engine machine with `xpd settings public-url`,
which needs no token:

```sh
xp settings public-url https://xpath.example.com
xp settings public-url --clear       # back to the engine machine only
```

Through the public URL the session cookie is `__Host-xp_session`, sent only over HTTPS; on the
engine's own machine it is `xp_session_<port>` (for example `xp_session_7480`), named after the
engine's port so two engines on one machine keep separate sessions. The public URL is the one address, besides the engine's
own, that the engine accepts a browser from: a page of any other site cannot use your session.

**Tell the engine about the proxy.** The engine stops taking sign-in codes from an address after 20
wrong ones in 10 minutes. Behind a proxy every browser comes from the proxy's address, so one
person's typos would lock everyone out. Start the engine with the proxy's address, and it counts
each browser the proxy forwards (from `X-Forwarded-For`) on its own:

```sh
xpd serve --trusted-proxy 127.0.0.1          # a proxy on the engine machine
XPATH_TRUSTED_PROXY=172.17.0.0/16 xpd serve  # or from a variable, for example in Docker
```

It takes addresses and CIDR ranges, separated by commas. Name only your proxy: the engine believes
what a trusted address forwards, and nothing else reads the header.

The public URL and the runner URL (`xp runners url`) are separate settings. They can be the same
address when runners reach the engine through the same proxy.
