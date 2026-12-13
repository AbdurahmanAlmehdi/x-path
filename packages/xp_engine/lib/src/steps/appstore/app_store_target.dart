import 'package:equatable/equatable.dart';
import 'package:xp_engine/src/json_fields.dart';
import 'package:xp_engine/src/secrets/secret_store.dart';
import 'package:xp_engine/src/steps/step.dart';
import 'package:xp_engine/src/steps/step_context.dart';
import 'package:xp_engine/src/stores/apple/app_store_connect.dart';
import 'package:xp_engine/src/stores/apple/asc_exceptions.dart';
import 'package:xp_engine/src/stores/apple/asc_key.dart';
import 'package:xp_engine/src/stores/apple/asc_models.dart';
import 'package:xp_engine/src/versioning/app_version.dart';

/// Which build of which app the App Store steps work on, and the key they
/// ask App Store Connect with: what `appStore.prepareVersion`,
/// `appStore.submit` and `testFlight.distribute` all take.
class AppStoreTarget extends Equatable {
  /// Creates the target. [version] must have a build number.
  const new({
    required this.appleAppId,
    required this.version,
    required this.keySecret,
  });

  /// Reads the fields of a target from a step's stored input.
  ///
  /// Throws a [FormatException] if one is missing or the version has no
  /// build number.
  factory fromJson(Map<String, dynamic> json) {
    final version = AppVersion.parse(requiredString(json, 'version'));
    if (version.build == null) {
      throw const FormatException('"version" needs a build number: x.y.z+n.');
    }
    return AppStoreTarget(
      appleAppId: requiredString(json, 'appleAppId'),
      version: version,
      keySecret: requiredString(json, 'keySecret'),
    );
  }

  /// The App Store Connect app id.
  final String appleAppId;

  /// The version and build number of the build.
  final AppVersion version;

  /// Where the App Store Connect API key is kept.
  final String keySecret;

  /// The marketing version, such as `5.4.1`.
  String get versionString => '${version.name}';

  /// The build number as text.
  String get buildNumber => '${version.build}';

  /// The stored form.
  Map<String, dynamic> toJson() => {
    'appleAppId': appleAppId,
    'version': '$version',
    'keySecret': keySecret,
  };

  @override
  List<Object?> get props => [appleAppId, version, keySecret];
}

/// A step could not go on; [message] says why, for the owner.
class AppStoreStepException implements Exception {
  /// Creates the exception.
  const new(this.message);

  /// Why.
  final String message;

  /// The step's outcome for it.
  StepFailed get outcome => StepFailed(message);
}

/// The App Store Connect client of a target's key, and the waits the App
/// Store steps share.
class AppStoreSession {
  /// Creates the session over [client].
  const new(this.client, this.target);

  /// Reads the key of [target] from [secrets] and makes its client.
  ///
  /// Throws an [AppStoreStepException] if there is no usable key.
  static Future<AppStoreSession> open(
    AppStoreTarget target,
    SecretStore secrets,
    AppStoreConnectFactory connect,
  ) async {
    final String? json;
    try {
      json = await secrets.read(target.keySecret);
    } on Object {
      throw AppStoreStepException(
        'The secret store could not read "${target.keySecret}".',
      );
    }
    if (json == null) {
      throw AppStoreStepException(
        'There is no ASC key under "${target.keySecret}" in the secret store.',
      );
    }
    try {
      return AppStoreSession(connect(AscKey.fromSecret(json)), target);
    } on FormatException catch (error) {
      throw AppStoreStepException(
        'The secret "${target.keySecret}" is not a usable ASC key: '
        '${error.message}',
      );
    }
  }

  /// The client.
  final AppStoreConnect client;

  /// What it works on.
  final AppStoreTarget target;

  /// The build of the target as App Store Connect has it now, or `null` if
  /// it has none.
  Future<AscBuild?> build() async => (await client.builds(
    target.appleAppId,
    version: target.versionString,
    buildNumber: target.buildNumber,
  )).where((build) => !build.expired).firstOrNull;

  /// Waits until Apple has processed the build of the target, asking every
  /// [interval] for at most [timeout], and returns it.
  ///
  /// Throws an [AppStoreStepException] when the build is missing, invalid,
  /// failed, lacks its export compliance answer, or is not processed in
  /// time, and when the job is stopping.
  Future<AscBuild> processedBuild(
    StepContext context, {
    required Duration interval,
    required Duration timeout,
    required Future<void> Function(Duration) sleep,
  }) async {
    final name = '${target.versionString} (${target.buildNumber})';
    final polls = timeout.inMilliseconds ~/ interval.inMilliseconds;
    for (var poll = 0; ; poll++) {
      if (context.isStopping) {
        throw const AppStoreStepException(
          'Stopped while waiting for Apple to process the build.',
        );
      }
      final build = await asking('read build $name', this.build);
      switch (build?.processingState) {
        case null:
          throw AppStoreStepException(
            'App Store Connect has no build $name. Upload it first '
            '(upload.appStore).',
          );
        case AscProcessingState.valid:
          if (build!.usesNonExemptEncryption == null) {
            throw AppStoreStepException(
              'Build $name is missing its export compliance answer, so '
              'Apple lets it go neither to testers nor to review. Add '
              'ITSAppUsesNonExemptEncryption to the Info.plist of the '
              'flavor (false for most apps), or answer it for this build '
              'in App Store Connect, then resume the step.',
            );
          }
          return build;
        case AscProcessingState.failed || AscProcessingState.invalid:
          throw AppStoreStepException(
            'Apple could not process build $name '
            '(${build!.processingState.wire}). Upload a new build.',
          );
        case AscProcessingState.processing || AscProcessingState.unknown:
          if (poll >= polls) {
            throw AppStoreStepException(
              'Apple did not finish processing build $name in '
              '${timeout.inMinutes} minutes. Resume the step later.',
            );
          }
          await sleep(interval);
      }
    }
  }

  /// The App Store version of the target, or `null` if there is none.
  Future<AscAppStoreVersion?> version() async =>
      (await client.versions(target.appleAppId))
          .where((version) => version.versionString == target.versionString)
          .firstOrNull;

  /// Runs [action] and turns what App Store Connect refuses into an
  /// [AppStoreStepException].
  static Future<T> asking<T>(String what, Future<T> Function() action) async {
    try {
      return await action();
    } on AppStoreConnectException catch (error) {
      final fix = error.fix;
      throw AppStoreStepException(
        'App Store Connect refused to $what: ${error.message}'
        '${fix == null ? '' : ' $fix'}',
      );
    }
  }
}
