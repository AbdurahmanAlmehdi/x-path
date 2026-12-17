import 'package:equatable/equatable.dart';
import 'package:xp_api/xp_api.dart';
import 'package:xp_engine/src/json_fields.dart';
import 'package:xp_engine/src/releases/release_texts_source.dart';
import 'package:xp_engine/src/secrets/secret_store.dart';
import 'package:xp_engine/src/steps/appstore/app_store_target.dart';
import 'package:xp_engine/src/steps/step.dart';
import 'package:xp_engine/src/steps/step_context.dart';
import 'package:xp_engine/src/stores/apple/app_store_connect.dart';
import 'package:xp_engine/src/stores/apple/asc_models.dart';

/// What `appStore.prepareVersion` takes.
class PrepareAppStoreVersionInput extends Equatable {
  /// Creates the input.
  const new({required this.target, this.release});

  /// Reads the input from its stored form.
  ///
  /// Throws a [FormatException] for a missing field or an unknown release.
  factory fromJson(Map<String, dynamic> json) => PrepareAppStoreVersionInput(
    target: AppStoreTarget.fromJson(json),
    release: switch (optionalString(json, 'release')) {
      null => null,
      final wire =>
        AppStoreRelease.fromWire(wire) ??
            (throw FormatException('"release" cannot be "$wire".')),
    },
  );

  /// The build and the app.
  final AppStoreTarget target;

  /// How the version goes live once approved; `null` leaves it as App Store
  /// Connect has it.
  final AppStoreRelease? release;

  /// The stored form.
  Map<String, dynamic> toJson() => {
    ...target.toJson(),
    'release': ?release?.wire,
  };

  @override
  List<Object?> get props => [target, release];
}

/// What `appStore.prepareVersion` did.
class PrepareAppStoreVersionResult extends Equatable {
  /// Creates the result.
  const new({
    required this.versionId,
    required this.buildId,
    this.created = false,
  });

  /// The App Store version.
  final String versionId;

  /// The build it holds.
  final String buildId;

  /// Whether the step created the version.
  final bool created;

  /// The stored form.
  Map<String, dynamic> toJson() => {
    'versionId': versionId,
    'buildId': buildId,
    'created': created,
  };

  @override
  List<Object?> get props => [versionId, buildId, created];
}

/// `appStore.prepareVersion`: makes the App Store version of a release ready
/// to submit. It waits until Apple has processed the build, creates the
/// version (or takes the one App Store Connect has for that version
/// number), sets how it goes live ([AppStoreRelease]), makes the build the
/// one it submits, and sets "What's New" from the release's texts (`en-US`).
///
/// It changes App Store Connect, so it has a side effect; running it again
/// sets the same values. It is done when the version holds the build.
class PrepareAppStoreVersionStep
    extends Step<PrepareAppStoreVersionInput, PrepareAppStoreVersionResult> {
  /// Creates the step.
  const new({
    required this.secrets,
    required this.connect,
    required this.texts,
    this.pollInterval = const Duration(seconds: 30),
    this.processingTimeout = const Duration(minutes: 60),
    this.sleep = Future.delayed,
  });

  /// Where the API key is read from.
  final SecretStore secrets;

  /// Makes the App Store Connect client of a key.
  final AppStoreConnectFactory connect;

  /// The texts of the release the job belongs to.
  final ReleaseTextsSource texts;

  /// How long to wait between two looks at a build Apple is processing.
  final Duration pollInterval;

  /// How long Apple may take to process the build.
  final Duration processingTimeout;

  /// Waits for a [Duration].
  final Future<void> Function(Duration) sleep;

  /// The states in which App Store Connect lets a version change: nothing
  /// was submitted, or Apple or the developer rejected it.
  static const Set<AppVersionState> editable = {
    AppVersionState.prepareForSubmission,
    AppVersionState.readyForReview,
    AppVersionState.waitingForExportCompliance,
    AppVersionState.rejected,
    AppVersionState.metadataRejected,
    AppVersionState.invalidBinary,
    AppVersionState.developerRejected,
  };

  @override
  String get kind => 'appStore.prepareVersion';

  @override
  bool sideEffectOf(PrepareAppStoreVersionInput input) => true;

  @override
  PrepareAppStoreVersionInput decodeInput(Map<String, dynamic> json) =>
      PrepareAppStoreVersionInput.fromJson(json);

  @override
  Map<String, dynamic> encodeInput(PrepareAppStoreVersionInput input) =>
      input.toJson();

  @override
  Map<String, dynamic> encodeResult(PrepareAppStoreVersionResult result) =>
      result.toJson();

  /// Done when the version holds the build. If App Store Connect cannot be
  /// asked, the step runs.
  @override
  Future<PrepareAppStoreVersionResult?> alreadyDone(
    PrepareAppStoreVersionInput input,
    StepContext context,
  ) async {
    try {
      final session = await AppStoreSession.open(
        input.target,
        secrets,
        connect,
      );
      final version = await session.version();
      final build = await session.build();
      if (version == null || build == null) return null;
      final held = await session.client.versionBuild(version.id);
      return held == build.id
          ? PrepareAppStoreVersionResult(versionId: version.id, buildId: held!)
          : null;
    } on Object {
      return null;
    }
  }

  @override
  Future<StepOutcome<PrepareAppStoreVersionResult>> run(
    PrepareAppStoreVersionInput input,
    StepContext context,
  ) async {
    try {
      final session = await AppStoreSession.open(
        input.target,
        secrets,
        connect,
      );
      final client = session.client;
      final build = await session.processedBuild(
        context,
        interval: pollInterval,
        timeout: processingTimeout,
        sleep: sleep,
      );
      final (version, created) = await _version(session);
      await _release(client, version, input.release);
      final held = await AppStoreSession.asking(
        'read the build of the version',
        () => client.versionBuild(version.id),
      );
      if (held != build.id) {
        await AppStoreSession.asking(
          'choose the build of the version',
          () => client.selectBuild(version.id, build.id),
        );
      }
      final whatsNew = (await texts.ofJob(context.jobId))?.whatsNew?.trim();
      if (whatsNew != null && whatsNew.isNotEmpty) {
        await AppStoreSession.asking(
          "set What's New",
          () => client.setWhatsNew(version.id, releaseTextsLanguage, whatsNew),
        );
      }
      return StepSucceeded(
        PrepareAppStoreVersionResult(
          versionId: version.id,
          buildId: build.id,
          created: created,
        ),
      );
    } on AppStoreStepException catch (error) {
      return error.outcome;
    }
  }

  /// The version of the target, made if App Store Connect has none, and
  /// whether it was made.
  Future<(AscAppStoreVersion, bool)> _version(AppStoreSession session) async {
    final versionString = session.target.versionString;
    final existing = await AppStoreSession.asking(
      'list the App Store versions',
      session.version,
    );
    if (existing == null) {
      final created = await AppStoreSession.asking(
        'create version $versionString',
        () => session.client.createVersion(
          session.target.appleAppId,
          versionString,
        ),
      );
      return (created, true);
    }
    if (!editable.contains(existing.state)) {
      throw AppStoreStepException(
        'Version $versionString is ${existing.state.wire} in App Store '
        'Connect, which no longer lets it change. Release a new version '
        'number.',
      );
    }
    return (existing, false);
  }

  /// Sets how [version] goes live: [release] or, when `null`, as it is.
  Future<void> _release(
    AppStoreConnect client,
    AscAppStoreVersion version,
    AppStoreRelease? release,
  ) async {
    if (release == null) return;
    final type = release == AppStoreRelease.manual
        ? AscReleaseType.manual
        : AscReleaseType.afterApproval;
    if (version.releaseType != type) {
      await AppStoreSession.asking(
        'set when the version goes live',
        () => client.setReleaseType(version.id, type),
      );
    }
    if (release == AppStoreRelease.manual) return;
    final phased = await AppStoreSession.asking(
      'read the phased release',
      () => client.phasedRelease(version.id),
    );
    if (release == AppStoreRelease.phased && phased == null) {
      await AppStoreSession.asking(
        'start a phased release',
        () => client.createPhasedRelease(version.id),
      );
    } else if (release == AppStoreRelease.automatic &&
        phased != null &&
        phased.state == PhasedReleaseState.inactive) {
      await AppStoreSession.asking(
        'remove the phased release',
        () => client.deletePhasedRelease(phased.id),
      );
    }
  }
}
