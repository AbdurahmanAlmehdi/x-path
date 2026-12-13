import 'package:equatable/equatable.dart';
import 'package:xp_api/xp_api.dart';
import 'package:xp_engine/src/json_fields.dart';
import 'package:xp_engine/src/releases/release_repository.dart';
import 'package:xp_engine/src/steps/step.dart';
import 'package:xp_engine/src/steps/step_context.dart';
import 'package:xp_engine/src/stores/play/google_play.dart';
import 'package:xp_engine/src/stores/play/play_credential_source.dart';
import 'package:xp_engine/src/stores/play/play_exceptions.dart';
import 'package:xp_engine/src/stores/play/play_models.dart';

/// What `play.promote` takes.
class PlayPromoteInput extends Equatable {
  /// Creates the input.
  const new({required this.releaseId, required this.request});

  /// Reads the input from its stored form.
  ///
  /// Throws a [FormatException] for a missing field or a request that is
  /// not valid.
  factory fromJson(Map<String, dynamic> json) {
    final request = PromoteRequest.fromJson(json);
    if (request.problem case final problem?) throw FormatException(problem);
    return PlayPromoteInput(
      releaseId: requiredString(json, 'releaseId'),
      request: request,
    );
  }

  /// The release whose build moves.
  final String releaseId;

  /// Where it goes.
  final PromoteRequest request;

  /// The stored form.
  Map<String, dynamic> toJson() => {
    'releaseId': releaseId,
    ...request.toJson(),
  };

  @override
  List<Object?> get props => [releaseId, request];
}

/// What `play.promote` did.
class PlayPromoteResult extends Equatable {
  /// Creates the result.
  const new({
    required this.from,
    required this.track,
    required this.status,
    this.userFraction,
    this.alreadyDone = false,
  });

  /// The track the build was on.
  final String from;

  /// The track it is on now.
  final String track;

  /// The status of its release there.
  final String status;

  /// The share of users who get it, for a staged rollout.
  final double? userFraction;

  /// Whether the track had the build already, so nothing changed.
  final bool alreadyDone;

  /// The stored form.
  Map<String, dynamic> toJson() => {
    'from': from,
    'track': track,
    'status': status,
    'userFraction': ?userFraction,
    'alreadyDone': alreadyDone,
  };

  @override
  List<Object?> get props => [from, track, status, userFraction, alreadyDone];
}

/// `play.promote`: moves the build of a release from the Google Play track
/// it went to (such as `internal`) to another one (such as `production`),
/// with the same release notes, to every user of the track or to a share of
/// them. The new release replaces what the track held; the old track keeps
/// its release. Promoting changes what users get, so it runs only behind
/// `gate: rollout` (D-13).
///
/// It is done when the target track holds the build with the status the
/// request asks for.
class PlayPromoteStep extends Step<PlayPromoteInput, PlayPromoteResult> {
  /// Creates the step.
  const new({
    required this.releases,
    required this.playCredentials,
    required this.googlePlay,
  });

  /// The releases, for the package name, the track and the build.
  final ReleaseRepository releases;

  /// Finds the service account of a package.
  final PlayCredentialSource playCredentials;

  /// Makes the Google Play client of a service account.
  final GooglePlayFactory googlePlay;

  @override
  String get kind => 'play.promote';

  @override
  bool sideEffectOf(PlayPromoteInput input) => true;

  @override
  PlayPromoteInput decodeInput(Map<String, dynamic> json) =>
      PlayPromoteInput.fromJson(json);

  @override
  Map<String, dynamic> encodeInput(PlayPromoteInput input) => input.toJson();

  @override
  Map<String, dynamic> encodeResult(PlayPromoteResult result) =>
      result.toJson();

  @override
  Future<PlayPromoteResult?> alreadyDone(
    PlayPromoteInput input,
    StepContext context,
  ) async {
    try {
      final target = await _find(input);
      if (target is! _Target) return null;
      final edit = await target.client.insertEdit(target.packageName);
      try {
        final track = await target.client.track(
          target.packageName,
          edit.id,
          input.request.track,
        );
        final release = _releaseOf(track, target.build);
        final want = _status(input.request);
        return release != null &&
                release.status == want &&
                release.userFraction == input.request.userFraction
            ? PlayPromoteResult(
                from: target.from,
                track: input.request.track,
                status: release.status.wire,
                userFraction: release.userFraction,
                alreadyDone: true,
              )
            : null;
      } finally {
        await target.client.deleteEdit(target.packageName, edit.id);
      }
    } on Exception {
      // Google Play cannot be asked now: the step runs, and says why.
      return null;
    }
  }

  @override
  Future<StepOutcome<PlayPromoteResult>> run(
    PlayPromoteInput input,
    StepContext context,
  ) async {
    try {
      final found = await _find(input);
      if (found case _Missing(:final reason)) return StepFailed(reason);
      return await _promote(found as _Target, input.request);
    } on PlayException catch (error) {
      return StepFailed('Google Play: ${error.message}');
    }
  }

  Future<StepOutcome<PlayPromoteResult>> _promote(
    _Target target,
    PromoteRequest request,
  ) async {
    final _Target(:client, :packageName, :from, :build) = target;
    final edit = await client.insertEdit(packageName);
    try {
      final source = _releaseOf(
        await client.track(packageName, edit.id, from),
        build,
      );
      if (source == null) {
        await client.deleteEdit(packageName, edit.id);
        return StepFailed(
          'The $from track of Google Play has no release with version code '
          '$build: there is nothing to promote.',
        );
      }
      final status = _status(request);
      await client.updateTrack(
        packageName,
        edit.id,
        PlayTrack(
          name: request.track,
          releases: [
            PlayRelease(
              versionCodes: source.versionCodes,
              status: status,
              userFraction: request.userFraction,
              name: source.name,
              releaseNotes: source.releaseNotes,
            ),
          ],
        ),
      );
      await client.commitEdit(packageName, edit.id);
      return StepSucceeded(
        PlayPromoteResult(
          from: from,
          track: request.track,
          status: status.wire,
          userFraction: request.userFraction,
        ),
      );
    } on PlayException {
      await client.deleteEdit(packageName, edit.id);
      rethrow;
    }
  }

  static PlayReleaseStatus _status(PromoteRequest request) =>
      request.userFraction == null
      ? PlayReleaseStatus.completed
      : PlayReleaseStatus.inProgress;

  static PlayRelease? _releaseOf(PlayTrack track, int build) => track.releases
      .where((release) => release.versionCodes.contains(build))
      .firstOrNull;

  Future<_Found> _find(PlayPromoteInput input) async {
    final release = await releases.get(input.releaseId);
    if (release == null) {
      return _Missing('There is no release ${input.releaseId}.');
    }
    final entry = release.stores[ReleaseStore.play];
    if (entry == null) {
      return _Missing(
        'The release ${release.id} did not go to Google Play: there is '
        'nothing to promote.',
      );
    }
    final from = entry.identity['track']!;
    if (from == input.request.track) {
      return _Missing(
        'The release ${release.id} is on the ${input.request.track} track '
        'already. Use a rollout to change its share of users.',
      );
    }
    final packageName = entry.identity['packageName']!;
    final account = await playCredentials.forAndroidAppId(packageName);
    if (account == null) {
      return _Missing(
        'No Google Play service account reaches $packageName: promote the '
        'release in the Play Console.',
      );
    }
    return _Target(googlePlay(account), packageName, from, release.build);
  }
}

sealed class _Found {
  const new();
}

final class _Missing extends _Found {
  const new(this.reason);

  final String reason;
}

final class _Target extends _Found {
  const new(this.client, this.packageName, this.from, this.build);

  final GooglePlay client;
  final String packageName;
  final String from;
  final int build;
}
