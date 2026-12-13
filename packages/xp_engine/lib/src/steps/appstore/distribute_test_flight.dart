import 'package:equatable/equatable.dart';
import 'package:xp_engine/src/json_fields.dart';
import 'package:xp_engine/src/releases/release_texts_source.dart';
import 'package:xp_engine/src/secrets/secret_store.dart';
import 'package:xp_engine/src/steps/appstore/app_store_target.dart';
import 'package:xp_engine/src/steps/step.dart';
import 'package:xp_engine/src/steps/step_context.dart';
import 'package:xp_engine/src/stores/apple/app_store_connect.dart';
import 'package:xp_engine/src/stores/apple/asc_models.dart';

/// What `testFlight.distribute` takes.
class DistributeTestFlightInput extends Equatable {
  /// Creates the input.
  const new({required this.target, required this.groups});

  /// Reads the input from its stored form.
  ///
  /// Throws a [FormatException] for a missing field or no group.
  factory fromJson(Map<String, dynamic> json) {
    final groups = stringList(json, 'groups');
    if (groups.isEmpty) {
      throw const FormatException('"groups" names no TestFlight group.');
    }
    return DistributeTestFlightInput(
      target: AppStoreTarget.fromJson(json),
      groups: groups,
    );
  }

  /// The build and the app.
  final AppStoreTarget target;

  /// The names of the TestFlight groups that get the build.
  final List<String> groups;

  /// The stored form.
  Map<String, dynamic> toJson() => {...target.toJson(), 'groups': groups};

  @override
  List<Object?> get props => [target, groups];
}

/// What `testFlight.distribute` did.
class DistributeTestFlightResult extends Equatable {
  /// Creates the result.
  const new({required this.buildId, required this.added, this.betaReviewState});

  /// The build.
  final String buildId;

  /// The groups the step added the build to.
  final List<String> added;

  /// Where Apple's beta review of the build is, when a group is external;
  /// `null` for internal groups only.
  final String? betaReviewState;

  /// The stored form.
  Map<String, dynamic> toJson() => {
    'buildId': buildId,
    'added': added,
    'betaReviewState': ?betaReviewState,
  };

  @override
  List<Object?> get props => [buildId, added, betaReviewState];
}

/// `testFlight.distribute`: gives a build to TestFlight groups. It waits
/// until Apple has processed the build, sets "What to Test" from the
/// release's texts (`en-US`), adds the build to each group, and, when a
/// group is external, submits the build to Apple's beta review, which
/// external testers wait for.
///
/// It is done when every group holds the build and, for an external group,
/// the build went to beta review.
class DistributeTestFlightStep
    extends Step<DistributeTestFlightInput, DistributeTestFlightResult> {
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

  @override
  String get kind => 'testFlight.distribute';

  @override
  bool sideEffectOf(DistributeTestFlightInput input) => true;

  @override
  DistributeTestFlightInput decodeInput(Map<String, dynamic> json) =>
      DistributeTestFlightInput.fromJson(json);

  @override
  Map<String, dynamic> encodeInput(DistributeTestFlightInput input) =>
      input.toJson();

  @override
  Map<String, dynamic> encodeResult(DistributeTestFlightResult result) =>
      result.toJson();

  @override
  Future<DistributeTestFlightResult?> alreadyDone(
    DistributeTestFlightInput input,
    StepContext context,
  ) async {
    try {
      final session = await AppStoreSession.open(
        input.target,
        secrets,
        connect,
      );
      final build = await session.build();
      if (build == null) return null;
      final groups = await _groups(session.client, input);
      for (final group in groups) {
        final builds = await session.client.betaGroupBuilds(group.id);
        if (!builds.contains(build.id)) return null;
      }
      final review = groups.any((group) => !group.isInternal)
          ? await session.client.betaReview(build.id)
          : null;
      if (groups.any((group) => !group.isInternal) && review == null) {
        return null;
      }
      return DistributeTestFlightResult(
        buildId: build.id,
        added: const [],
        betaReviewState: review?.state.wire,
      );
    } on Object {
      return null;
    }
  }

  @override
  Future<StepOutcome<DistributeTestFlightResult>> run(
    DistributeTestFlightInput input,
    StepContext context,
  ) async {
    try {
      final session = await AppStoreSession.open(
        input.target,
        secrets,
        connect,
      );
      final client = session.client;
      final groups = await AppStoreSession.asking(
        'list the TestFlight groups',
        () => _groups(client, input),
      );
      final build = await session.processedBuild(
        context,
        interval: pollInterval,
        timeout: processingTimeout,
        sleep: sleep,
      );
      final whatToTest = (await texts.ofJob(context.jobId))?.whatToTest?.trim();
      if (whatToTest != null && whatToTest.isNotEmpty) {
        await AppStoreSession.asking(
          'set What to Test',
          () =>
              client.setWhatToTest(build.id, releaseTextsLanguage, whatToTest),
        );
      }
      final added = <String>[];
      for (final group in groups) {
        final builds = await AppStoreSession.asking(
          'list the builds of ${group.name}',
          () => client.betaGroupBuilds(group.id),
        );
        if (builds.contains(build.id)) continue;
        await AppStoreSession.asking(
          'add the build to ${group.name}',
          () => client.addBuildToBetaGroup(group.id, build.id),
        );
        added.add(group.name);
      }
      String? reviewState;
      if (groups.any((group) => !group.isInternal)) {
        final review =
            await AppStoreSession.asking(
              'read the beta review',
              () => client.betaReview(build.id),
            ) ??
            await AppStoreSession.asking<AscBetaReviewSubmission>(
              'submit the build to beta review',
              () => client.submitForBetaReview(build.id),
            );
        reviewState = review.state.wire;
      }
      return StepSucceeded(
        DistributeTestFlightResult(
          buildId: build.id,
          added: added,
          betaReviewState: reviewState,
        ),
      );
    } on AppStoreStepException catch (error) {
      return error.outcome;
    }
  }

  /// The groups [input] names, in its order.
  ///
  /// Throws an [AppStoreStepException] naming a group the app does not have.
  Future<List<AscBetaGroup>> _groups(
    AppStoreConnect client,
    DistributeTestFlightInput input,
  ) async {
    final all = await client.betaGroups(input.target.appleAppId);
    final names = all.isEmpty
        ? 'none'
        : all.map((group) => '"${group.name}"').join(', ');
    return [
      for (final name in input.groups)
        all.where((group) => group.name == name).firstOrNull ??
            (throw AppStoreStepException(
              'The app has no TestFlight group "$name". It has $names. '
              'Create the group in App Store Connect, or fix the name.',
            )),
    ];
  }
}
