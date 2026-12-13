import 'package:equatable/equatable.dart';
import 'package:xp_engine/src/secrets/secret_store.dart';
import 'package:xp_engine/src/steps/appstore/app_store_target.dart';
import 'package:xp_engine/src/steps/step.dart';
import 'package:xp_engine/src/steps/step_context.dart';
import 'package:xp_engine/src/stores/apple/app_store_connect.dart';
import 'package:xp_engine/src/stores/apple/asc_models.dart';

/// What `appStore.submit` did.
class SubmitAppStoreVersionResult extends Equatable {
  /// Creates the result.
  const new({
    required this.versionId,
    required this.state,
    this.submissionId,
    this.alreadySubmitted = false,
  });

  /// The App Store version.
  final String versionId;

  /// The state of the version after the step, such as `WAITING_FOR_REVIEW`.
  final String state;

  /// The review submission; `null` when the version was submitted before.
  final String? submissionId;

  /// Whether the version was in review, or past it, before the step.
  final bool alreadySubmitted;

  /// The stored form.
  Map<String, dynamic> toJson() => {
    'versionId': versionId,
    'state': state,
    'submissionId': ?submissionId,
    'alreadySubmitted': alreadySubmitted,
  };

  @override
  List<Object?> get props => [versionId, state, submissionId, alreadySubmitted];
}

/// `appStore.submit`: submits the App Store version of a release, which
/// `appStore.prepareVersion` made ready, to Apple's review. It runs only
/// behind `gate: store_submission` (D-13).
///
/// It takes the review submission App Store Connect has open, if a run
/// stopped between making one and submitting it, or makes one with the
/// version. It is done when the version is in review or past it.
class SubmitAppStoreVersionStep
    extends Step<AppStoreTarget, SubmitAppStoreVersionResult> {
  /// Creates the step.
  const new({required this.secrets, required this.connect});

  /// Where the API key is read from.
  final SecretStore secrets;

  /// Makes the App Store Connect client of a key.
  final AppStoreConnectFactory connect;

  @override
  String get kind => 'appStore.submit';

  @override
  bool sideEffectOf(AppStoreTarget input) => true;

  @override
  AppStoreTarget decodeInput(Map<String, dynamic> json) =>
      AppStoreTarget.fromJson(json);

  @override
  Map<String, dynamic> encodeInput(AppStoreTarget input) => input.toJson();

  @override
  Map<String, dynamic> encodeResult(SubmitAppStoreVersionResult result) =>
      result.toJson();

  /// Whether Apple has the version: in review, or reviewed.
  static bool submitted(AppVersionState state) =>
      state.isInReview ||
      state.isApprovedNotLive ||
      state.isLive ||
      state == AppVersionState.accepted;

  @override
  Future<SubmitAppStoreVersionResult?> alreadyDone(
    AppStoreTarget input,
    StepContext context,
  ) async {
    try {
      final session = await AppStoreSession.open(input, secrets, connect);
      final version = await session.version();
      return version != null && submitted(version.state)
          ? SubmitAppStoreVersionResult(
              versionId: version.id,
              state: version.state.wire,
              alreadySubmitted: true,
            )
          : null;
    } on Object {
      return null;
    }
  }

  @override
  Future<StepOutcome<SubmitAppStoreVersionResult>> run(
    AppStoreTarget input,
    StepContext context,
  ) async {
    try {
      final session = await AppStoreSession.open(input, secrets, connect);
      final client = session.client;
      final version = await AppStoreSession.asking(
        'list the App Store versions',
        session.version,
      );
      final build = await AppStoreSession.asking(
        'read the build',
        session.build,
      );
      final held = version == null
          ? null
          : await AppStoreSession.asking(
              'read the build of the version',
              () => client.versionBuild(version.id),
            );
      if (version == null || build == null || held != build.id) {
        return StepFailed(
          'Version ${input.versionString} does not hold build '
          '${input.buildNumber} in App Store Connect. Run '
          'appStore.prepareVersion before appStore.submit.',
        );
      }
      if (submitted(version.state)) {
        return StepSucceeded(
          SubmitAppStoreVersionResult(
            versionId: version.id,
            state: version.state.wire,
            alreadySubmitted: true,
          ),
        );
      }
      final versionId = version.id;
      final open = (await AppStoreSession.asking(
        'list the review submissions',
        () => client.reviewSubmissions(input.appleAppId),
      )).where((s) => s.state == ReviewSubmissionState.readyForReview);
      final submission =
          open.firstOrNull ??
          await AppStoreSession.asking<AscReviewSubmission>(
            'make a review submission',
            () => client.createReviewSubmission(input.appleAppId, versionId),
          );
      final sent = await AppStoreSession.asking(
        'submit version ${input.versionString} for review',
        () => client.submitReviewSubmission(submission.id),
      );
      return StepSucceeded(
        SubmitAppStoreVersionResult(
          versionId: version.id,
          state: sent.state.wire,
          submissionId: sent.id,
        ),
      );
    } on AppStoreStepException catch (error) {
      return error.outcome;
    }
  }
}
