# ADR 0014: iOS builds on Linux runners via omarchy-apple-dev

- **Status:** Accepted (2026-10-25, after the Phase 0 receipt below)
- **Date:** 2026-10-22
- **Phase:** Follow-up to D-09, D-14, D-19 and D-20
- **Plan:** `docs/plan/2026-10-22-feat-ios-builds-on-linux-plan.md`, in git history; the open work
  is in [issue 45](https://github.com/AbdurahmanAlmehdi/x-path/issues/45) and
  [issue 46](https://github.com/AbdurahmanAlmehdi/x-path/issues/46)

## Context

Every iOS step needs a Mac with Xcode. `ios-sign` is probed only on macOS with `xcode-select`
and `xcodebuild` (D-19, D-20), and each iOS step checks `isMacOS` itself. `upload.appStore` runs
`xcrun altool` (D-14), needs `ios-sign` and only runs on the engine (D-09), so the engine must be
a Mac as well: the Docker image cannot ship an iOS build.

[omarchy-apple-dev](https://github.com/joshuaswarren/omarchy-apple-dev) (MIT) builds, signs and
uploads iOS apps on Linux. Its Flutter path runs `flutter assemble` with a Linux-hosted
`gen_snapshot`, compiles Runner and the plugins with SwiftBuild against a darwin SDK cut from a
user-supplied `Xcode.xip`, signs with rcodesign, and uploads through the App Store Connect
build-upload API. Builds made entirely on Linux have reached `VALID` in App Store Connect. The
signing, obfuscation, dSYM, strip and export-options pieces XPath needs were contributed upstream
(#72 to #76; #73 and #77 open at the time of writing).

It does not cover everything: no simulator, no Shorebird iOS, release builds only, no flavors, no
CocoaPods-only plugins, no app extensions in the Flutter path, and full Xcode-SDK mode is tested
on Arch/Omarchy only. Using the Xcode SDK on non-Apple hardware is likely outside Apple's SDK
agreement.

## Decision

**Linux iOS is an opt-in, experimental runner capability.** A new capability, `ios-linux`, is
reported only by a runner configured with an omarchy-apple-dev directory (`XP_IOS_LINUX_DIR`,
written into the runner's service unit so it survives restarts) whose probe finds the
toolchain (darwin SDK bundle, Swift, rcodesign, the pymobile3 python, LLVM binutils) and a pinned
omarchy-apple-dev commit. `ios-sign` keeps meaning a Mac with Xcode; existing workflow YAML is
unchanged.

**The same steps, a backend per host.** `build.ios` and `ios.stripAndReexport` accept either
`ios-sign` or `ios-linux` (the scheduler gains an any-of requirement and prefers a Mac when both are
free). On Linux, `build.ios` runs `flutter/build.sh` then `flutter/ship.sh` without upload, mapping
build name and number, dart defines, obfuscation, the export options plist and the app's
entitlements to that interface. Shorebird iOS keeps requiring `ios-sign`. When a job uses
something the Linux path cannot build (a Flutter flavor, Shorebird iOS, a debug or profile build,
an extension, a Simulator target), the planner narrows it to `ios-sign` with the reason; it fails
at plan time only if no paired runner offers `ios-sign`, and never mid-build. The any-of rule
ships with the Linux backend, so no runner receives an iOS job before it can build one.

**Uploads use the App Store Connect API.** `upload.appStore` uploads through the build-upload API
whenever the credential is an `asc_key`, on any engine; altool remains for `apple_id` credentials.
It no longer needs `ios-sign`. Uploads stay on the engine (D-09 unchanged on this point).

**No iOS Simulator in Linux workflows.** Integration tests and screenshots run on an Android
emulator; workflow validation refuses an iOS Simulator target in a job that can run on Linux.

**Gaps are closed upstream.** Flavors, app extensions, storyboards beyond Flutter's template and
multi-size or alternate app icons are delegated to omarchy-apple-dev; until each lands, the job is
narrowed to `ios-sign` and the scan says the app needs a Mac for iOS.
Shorebird iOS stays on `ios-sign`; whether to ask Shorebird for Linux support or fork it is decided
separately.

**XPath never fetches Apple software.** The user installs omarchy-apple-dev and supplies
`Xcode.xip`; XPath probes, pins and records the toolchain but does not download, bundle or
redistribute any Apple SDK.

**The engine creates the App Store profile; the ASC key stays on the engine.** For an
`ios-linux` job the engine creates the App Store provisioning profile with its own App Store
Connect client and grants the runner only the Apple Distribution identity and that profile, in
the job's tmpfs secret area (D-09 unchanged). The runner signs with rcodesign. This needs a small
upstream change so `asc.py identity` (or `flutter/ship.sh`) takes a given profile instead of
creating one. Rejected: sending the ASC key to the runner for the job so omarchy-apple-dev creates
the certificate and profile itself. It is less code, but it would widen D-09 and put a key that
manages the whole App Store team on remote runners, the machines most likely to be lost.

## Amendment (per-app opt-out, flavors, Shorebird)

The owner can turn Linux iOS builds off for one app with a project edit: `iosLinux: false` on the
app in `PATCH /projects/{id}` (`xp projects set <project> --no-ios-linux`), shown as
`AppProfile.iosLinux`. The planner then narrows every iOS job of the app to `ios-sign` with the
reason "Linux iOS builds are turned off for this app", listed before any other reason. It is the
rollback when a new omarchy-apple-dev pin breaks one app's build, short of downgrading XPath, so it
ships before the planner stops narrowing flavors. Like every other edit it survives rescans and needs
no migration: edits are stored as JSON, and edits stored before it leave Linux iOS builds on.

Flavors and entry points then moved to Linux
(the iOS flavors on Linux plan, now in git history): the
pinned omarchy-apple-dev builds each flavor's own configuration, icon set, storyboards and
entitlements, and a flavor's job is narrowed to `ios-sign` only where a Linux build would succeed
but differ from a Mac build (a Run Script phase beyond Flutter's own, a multi-size icon set, an
`INFOPLIST_FILE` other than `Runner/Info.plist`, an icon set outside `Runner/Assets.xcassets`).

The Shorebird question this ADR left open is settled: a fork of Shorebird is not viable. Lifting
the CLI's macOS check is easy, but Shorebird's iOS `gen_snapshot` and `analyze_snapshot` are
built from its private Dart fork, and upstream Dart's `gen_snapshot` lacks the linker flags and
snapshot hash Shorebird's updater checks, so there is nothing to build a Linux version from.
Shorebird iOS stays on `ios-sign` until Shorebird ships Linux support; the feature request is
[Shorebird issue 4455](https://github.com/shorebirdtech/shorebird/issues/4455). Everything
else in this ADR stands.

## Amendment (pin 7ca15300, CocoaPods plugins)

On 2026-12-13 XPath moved its omarchy-apple-dev pin from `79bda716bf20` (28 Oct 2026) to
`7ca15300e5e2` (11 Dec 2026), 175 commits later. Each case the planner narrows to `ios-sign` was
checked against the Flutter path of the new pin (`flutter/README.md`, `flutter/build.sh`,
`flutter/ship.sh` and `tools/asc.py`), and only a case that path builds was lifted.

**Lifted: plugins that build with CocoaPods.** `flutter/build.sh` builds the plugins that have only a
podspec with CocoaPods and xcbuild (`flutter/tools/pod-plugins.py`, upstream #213), and every other
plugin from its `Package.swift`, whatever the app uses on a Mac. The runner probe now asks for
CocoaPods (`pod`), which `install-toolchain.sh` installs, or `--cocoapods` alone, so such a build
cannot stop part-way for want of it. `pod-plugins.py` writes a Podfile of its own and never reads the
app's, so an app whose `ios/Podfile` adds to Flutter's stays on `ios-sign`: pods of its own, global
variables podspecs read (`$FirebaseSDKVersion`), or install hooks that change the pods
(permission_handler's `PERMISSION_` macros). Hooks that only set the deployment target, bitcode,
architectures or signing count as Flutter's. Upstream built the pods and linked the Runner for
`flutter_inappwebview` but did not run a whole build with them, so this rests on the experimental
label and the per-app opt-out above.

**Newly packaged, nothing to lift.** The rest of the Runner target's Copy Bundle Resources phase
now reaches the app, at the bundle root as on a Mac (upstream #193, #226), so a
`GoogleService-Info.plist` listed there is in a Linux build. A Run Script phase that copies one is
still skipped, and its rule stays. The Linux `ibtool` compiles more storyboards (upstream #211); one it
cannot compile still fails the build with its error, as before.

**Unchanged, still narrowed to `ios-sign`:**

- App extensions. The Flutter path builds them, but `asc.py given-identity`, the signing Linux runners
  do, refuses an app with extensions: it signs them only with the profiles `asc.py identity` creates
  with the App Store Connect key, which stays on the engine. Lifting it needs upstream to take a given
  profile per extension and the engine to create one per extension bundle id. The reason now says so.
- A Run Script phase beyond Flutter's own: `build.sh` runs none.
- A multi-size app icon set: `build.sh` still warns that App Store processing can hang on one.
- An `INFOPLIST_FILE` other than `Runner/Info.plist`: `build.sh` stops the build.
- An app icon set outside `Runner/Assets.xcassets`: `build.sh` compiles that catalog only.
- Debug and profile builds, and the iOS Simulator: the Flutter path makes release device builds only.
- Shorebird iOS, as settled above.
- `ios.stripAndReexport`. Upstream's `STRIP_FRAMEWORKS` predates the old pin; the step narrows the job
  because XPath has not wired it into the Linux build, which is XPath's work, not upstream's.

**Distributions.** Upstream's installer has verified runs on Fedora 44 and 45 with the Xcode SDK and on
Ubuntu 24.04 without it; Flutter builds with the Xcode SDK have receipts on Arch only. The runner guide
says so. Everything else in this ADR stands.

## Consequences

- A Linux engine (including the Docker image) with a Linux runner can run a whole release
  workflow, Android and iOS, for apps inside the supported subset.
- The API upload also removes the altool dependency for API-key flavors on Macs.
- XPath depends on a young upstream project; the runner pins its commit and the job records it.
- A Flutter version needs omarchy-apple-dev's one-time `flutter/setup.sh` (about 7 GB) in a
  dedicated Flutter install on each Linux runner.
- Support questions about Apple SDK licensing are the user's; the docs say so.

## Proof required before Accepted

Phase 0 of the plan: a real app built, signed and uploaded on Linux reaches `VALID` and installs
from TestFlight.

Passed on 2026-10-25: build 1.0.3 (10) of a real app, made, signed and uploaded on x86_64 Arch,
reached `VALID` and installed from TestFlight, where Google and Apple sign-in work. The receipt is in
Phase 0 of the plan, in git history.
