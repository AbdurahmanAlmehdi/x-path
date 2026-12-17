import 'dart:convert';

import 'package:xp_engine/src/stores/apple/asc_exceptions.dart';
import 'package:xp_engine/src/stores/apple/asc_key.dart';
import 'package:xp_engine/src/stores/apple/asc_models.dart';

/// The App Store Connect REST API, for one API key.
///
/// Every call can throw an [AppStoreConnectException] (or one of its
/// subtypes). `xp_adapters` has the HTTP implementation. API keys only: an
/// Apple ID with an app-specific password cannot use the REST API (D-14).
abstract interface class AppStoreConnect {
  /// How much quota the key had left after the last call, or `null` before a
  /// call or if Apple did not say.
  AscRateLimit? get rateLimit;

  /// The app with bundle id [bundleId], or `null` if the team has none.
  Future<AscApp?> findApp(String bundleId);

  /// The builds of the app [appId], newest first, optionally only those of
  /// the marketing version [version] and the build number [buildNumber].
  Future<List<AscBuild>> builds(
    String appId, {
    String? version,
    String? buildNumber,
  });

  /// The App Store versions of the app [appId] for iOS, newest first, with
  /// their `appVersionState`.
  Future<List<AscAppStoreVersion>> versions(String appId);

  /// The review submissions of the app [appId] for iOS, in the order App Store
  /// Connect returns them.
  Future<List<AscReviewSubmission>> reviewSubmissions(String appId);

  /// The review submission [id].
  Future<AscReviewSubmission> reviewSubmission(String id);

  /// Creates a review submission of the app [appId] that holds the version
  /// [versionId]. It is not sent to Apple until [submitReviewSubmission].
  Future<AscReviewSubmission> createReviewSubmission(
    String appId,
    String versionId,
  );

  /// Sends the review submission [id] to Apple.
  Future<AscReviewSubmission> submitReviewSubmission(String id);

  /// The phased release of the version [versionId], or `null` if it has none.
  Future<AscPhasedRelease?> phasedRelease(String versionId);

  /// Moves the phased release [id] to [state] (pause, resume, complete).
  Future<AscPhasedRelease> updatePhasedRelease(
    String id,
    PhasedReleaseState state,
  );

  /// Creates the iOS App Store version [versionString] of the app [appId].
  /// Apple allows one version that is not live yet at a time.
  Future<AscAppStoreVersion> createVersion(String appId, String versionString);

  /// Sets when the version [versionId] goes live once approved.
  Future<AscAppStoreVersion> setReleaseType(
    String versionId,
    AscReleaseType releaseType,
  );

  /// The id of the build the version [versionId] holds, or `null` if it has
  /// none yet.
  Future<String?> versionBuild(String versionId);

  /// Makes the build [buildId] the one the version [versionId] submits.
  Future<void> selectBuild(String versionId, String buildId);

  /// Sets the "What's New in This Version" text of the version [versionId]
  /// in [locale] (`en-US`), creating the localization if the version has
  /// none in it.
  Future<void> setWhatsNew(String versionId, String locale, String text);

  /// Gives the version [versionId] a phased release that starts when the
  /// version goes live.
  Future<AscPhasedRelease> createPhasedRelease(String versionId);

  /// Deletes the phased release [id], so the version goes to everyone at
  /// once.
  Future<void> deletePhasedRelease(String id);

  /// The TestFlight groups of the app [appId].
  Future<List<AscBetaGroup>> betaGroups(String appId);

  /// The ids of the builds in the TestFlight group [groupId].
  Future<Set<String>> betaGroupBuilds(String groupId);

  /// Adds the build [buildId] to the TestFlight group [groupId].
  Future<void> addBuildToBetaGroup(String groupId, String buildId);

  /// Apple's beta review of the build [buildId], or `null` if it was never
  /// submitted.
  Future<AscBetaReviewSubmission?> betaReview(String buildId);

  /// Submits the build [buildId] to Apple's beta review, which external
  /// TestFlight groups wait for.
  Future<AscBetaReviewSubmission> submitForBetaReview(String buildId);

  /// Sets the "What to Test" text of the build [buildId] in [locale]
  /// (`en-US`), creating the localization if the build has none in it.
  Future<void> setWhatToTest(String buildId, String locale, String text);

  /// Uploads the IPA [content] ([length] bytes, named [fileName]) as the
  /// build [buildNumber] of the version [version] of the app [appId], through
  /// the build-upload API: it creates the build upload and its file, sends the
  /// parts App Store Connect asks for and marks the file uploaded. The token
  /// is never sent with the parts, which go to the addresses Apple names.
  ///
  /// App Store Connect goes on processing the upload after it returns; ask
  /// [buildUpload] until its state is final.
  Future<AscBuildUpload> uploadBuild(
    String appId, {
    required String version,
    required String buildNumber,
    required String fileName,
    required int length,
    required Stream<List<int>> Function() content,
  });

  /// The build upload [id], with its state, errors and warnings.
  Future<AscBuildUpload> buildUpload(String id);

  /// Proves that Apple accepts the key: it reads one app (`GET /v1/apps` with
  /// a limit of 1). Credential checks use it; a `401` is an expired or revoked
  /// key.
  Future<void> verifyAccess();

  /// The distribution certificates of the team (`DISTRIBUTION`, which Apple
  /// shows as Apple Distribution), revoked ones left out.
  Future<List<AscCertificate>> distributionCertificates();

  /// Creates an Apple Distribution certificate (`DISTRIBUTION`) for the
  /// certificate signing request [csr] (PEM) and returns it with its content.
  Future<AscCertificate> createDistributionCertificate(String csr);

  /// The id of the bundle id resource registered for [identifier], or
  /// `null` if the team has none.
  Future<String?> bundleIdOf(String identifier);

  /// The active App Store profiles called [name].
  Future<List<AscProfile>> appStoreProfiles(String name);

  /// Deletes the profile [id].
  Future<void> deleteProfile(String id);

  /// Revokes the certificate [id].
  Future<void> revokeCertificate(String id);

  /// Creates the App Store profile [name] for the bundle id resource
  /// [bundleId] with the certificate [certificateId].
  Future<AscProfile> createAppStoreProfile({
    required String name,
    required String bundleId,
    required String certificateId,
  });
}

/// Makes the client for an API key.
typedef AppStoreConnectFactory = AppStoreConnect Function(AscKey key);

/// An [AppStoreConnect] over data the test gives it.
class FakeAppStoreConnect implements AppStoreConnect {
  /// Creates a fake with nothing in it.
  new();

  /// The apps, by bundle id.
  final apps = <String, AscApp>{};

  /// The builds of each app id.
  final buildsOf = <String, List<AscBuild>>{};

  /// The versions of each app id.
  final versionsOf = <String, List<AscAppStoreVersion>>{};

  /// The submissions of each app id.
  final submissionsOf = <String, List<AscReviewSubmission>>{};

  /// The phased release of each version id.
  final phasedReleases = <String, AscPhasedRelease>{};

  /// The build each version id holds.
  final versionBuilds = <String, String>{};

  /// The version each review submission id holds.
  final submissionVersions = <String, String>{};

  /// "What's New" of each version, by `<version id> <locale>`.
  final whatsNew = <String, String>{};

  /// The TestFlight groups of each app id.
  final betaGroupsOf = <String, List<AscBetaGroup>>{};

  /// The builds in each TestFlight group id.
  final groupBuilds = <String, Set<String>>{};

  /// The beta review of each build id.
  final betaReviews = <String, AscBetaReviewSubmission>{};

  /// "What to Test" of each build, by `<build id> <locale>`.
  final whatToTest = <String, String>{};

  /// What [buildUpload] answers, oldest first; the last one is answered
  /// again. With none, every upload is complete.
  final uploadAnswers = <AscBuildUpload>[];

  /// The bytes of each upload, by its id.
  final uploads = <String, List<int>>{};

  /// The distribution certificates of the team.
  final certificates = <AscCertificate>[];

  /// The content of the certificates [createDistributionCertificate] makes.
  List<int> createdContent = const [0x30];

  /// The certificate signing requests [createDistributionCertificate] got.
  final requests = <String>[];

  /// The bundle id resources, by identifier.
  final bundleIds = <String, String>{};

  /// The active App Store profiles.
  final profiles = <AscProfile>[];

  /// The expiry of the profiles [createAppStoreProfile] makes.
  DateTime profileExpiry = DateTime.utc(2027);

  /// What the next call throws, once; `null` for nothing.
  AppStoreConnectException? failure;

  /// What the next call of a method throws, once, by the method's name.
  final failures = <String, AppStoreConnectException>{};

  @override
  AscRateLimit? rateLimit;

  /// Every call as `name argument ...`, oldest first.
  final calls = <String>[];

  void _call(String call) {
    calls.add(call);
    final error = failure ?? failures.remove(call.split(' ').first);
    if (error != null) {
      failure = null;
      throw error;
    }
  }

  @override
  Future<AscApp?> findApp(String bundleId) async {
    _call('findApp $bundleId');
    return apps[bundleId];
  }

  @override
  Future<List<AscBuild>> builds(
    String appId, {
    String? version,
    String? buildNumber,
  }) async {
    _call('builds $appId $version $buildNumber');
    return [
      for (final build in buildsOf[appId] ?? const <AscBuild>[])
        if ((version == null || build.version == version) &&
            (buildNumber == null || build.buildNumber == buildNumber))
          build,
    ];
  }

  @override
  Future<List<AscAppStoreVersion>> versions(String appId) async {
    _call('versions $appId');
    return versionsOf[appId] ?? const [];
  }

  @override
  Future<List<AscReviewSubmission>> reviewSubmissions(String appId) async {
    _call('reviewSubmissions $appId');
    return submissionsOf[appId] ?? const [];
  }

  @override
  Future<AscReviewSubmission> reviewSubmission(String id) async {
    _call('reviewSubmission $id');
    return _submission(id);
  }

  @override
  Future<AscReviewSubmission> createReviewSubmission(
    String appId,
    String versionId,
  ) async {
    _call('createReviewSubmission $appId $versionId');
    final submission = AscReviewSubmission(
      id: 'submission-${calls.length}',
      state: ReviewSubmissionState.readyForReview,
      platform: 'IOS',
    );
    submissionsOf.putIfAbsent(appId, () => []).insert(0, submission);
    submissionVersions[submission.id] = versionId;
    return submission;
  }

  @override
  Future<AscReviewSubmission> submitReviewSubmission(String id) async {
    _call('submitReviewSubmission $id');
    final versionId = submissionVersions[id];
    if (versionId != null &&
        versionsOf.values.any((all) => all.any((v) => v.id == versionId))) {
      _replaceVersion(
        versionId,
        (version) =>
            _versionWith(version, state: AppVersionState.waitingForReview),
      );
    }
    return _replace(
      id,
      (submission) => AscReviewSubmission(
        id: id,
        state: ReviewSubmissionState.waitingForReview,
        platform: submission.platform,
        submittedDate: DateTime.utc(2026),
      ),
    );
  }

  @override
  Future<AscPhasedRelease?> phasedRelease(String versionId) async {
    _call('phasedRelease $versionId');
    return phasedReleases[versionId];
  }

  @override
  Future<AscPhasedRelease> updatePhasedRelease(
    String id,
    PhasedReleaseState state,
  ) async {
    _call('updatePhasedRelease $id ${state.wire}');
    final entry = phasedReleases.entries.firstWhere(
      (entry) => entry.value.id == id,
    );
    return phasedReleases[entry.key] = AscPhasedRelease(
      id: id,
      state: state,
      currentDayNumber: entry.value.currentDayNumber,
    );
  }

  @override
  Future<AscAppStoreVersion> createVersion(
    String appId,
    String versionString,
  ) async {
    _call('createVersion $appId $versionString');
    final version = AscAppStoreVersion(
      id: 'version-${calls.length}',
      versionString: versionString,
      platform: 'IOS',
      state: AppVersionState.prepareForSubmission,
      releaseType: AscReleaseType.afterApproval,
    );
    versionsOf.putIfAbsent(appId, () => []).insert(0, version);
    return version;
  }

  @override
  Future<AscAppStoreVersion> setReleaseType(
    String versionId,
    AscReleaseType releaseType,
  ) async {
    _call('setReleaseType $versionId ${releaseType.wire}');
    return _replaceVersion(
      versionId,
      (version) => _versionWith(version, releaseType: releaseType),
    );
  }

  @override
  Future<String?> versionBuild(String versionId) async {
    _call('versionBuild $versionId');
    return versionBuilds[versionId];
  }

  @override
  Future<void> selectBuild(String versionId, String buildId) async {
    _call('selectBuild $versionId $buildId');
    versionBuilds[versionId] = buildId;
  }

  @override
  Future<void> setWhatsNew(String versionId, String locale, String text) async {
    _call('setWhatsNew $versionId $locale');
    whatsNew['$versionId $locale'] = text;
  }

  @override
  Future<AscPhasedRelease> createPhasedRelease(String versionId) async {
    _call('createPhasedRelease $versionId');
    return phasedReleases[versionId] = AscPhasedRelease(
      id: 'phased-${calls.length}',
      state: PhasedReleaseState.inactive,
    );
  }

  @override
  Future<void> deletePhasedRelease(String id) async {
    _call('deletePhasedRelease $id');
    phasedReleases.removeWhere((_, release) => release.id == id);
  }

  @override
  Future<List<AscBetaGroup>> betaGroups(String appId) async {
    _call('betaGroups $appId');
    return betaGroupsOf[appId] ?? const [];
  }

  @override
  Future<Set<String>> betaGroupBuilds(String groupId) async {
    _call('betaGroupBuilds $groupId');
    return {...?groupBuilds[groupId]};
  }

  @override
  Future<void> addBuildToBetaGroup(String groupId, String buildId) async {
    _call('addBuildToBetaGroup $groupId $buildId');
    groupBuilds.putIfAbsent(groupId, () => {}).add(buildId);
  }

  @override
  Future<AscBetaReviewSubmission?> betaReview(String buildId) async {
    _call('betaReview $buildId');
    return betaReviews[buildId];
  }

  @override
  Future<AscBetaReviewSubmission> submitForBetaReview(String buildId) async {
    _call('submitForBetaReview $buildId');
    return betaReviews[buildId] = AscBetaReviewSubmission(
      id: 'beta-review-${calls.length}',
      state: BetaReviewState.waitingForReview,
    );
  }

  @override
  Future<void> setWhatToTest(String buildId, String locale, String text) async {
    _call('setWhatToTest $buildId $locale');
    whatToTest['$buildId $locale'] = text;
  }

  AscAppStoreVersion _replaceVersion(
    String id,
    AscAppStoreVersion Function(AscAppStoreVersion version) change,
  ) {
    for (final versions in versionsOf.values) {
      final index = versions.indexWhere((version) => version.id == id);
      if (index >= 0) return versions[index] = change(versions[index]);
    }
    throw AscNotFoundException('There is no App Store version $id.');
  }

  static AscAppStoreVersion _versionWith(
    AscAppStoreVersion version, {
    AppVersionState? state,
    AscReleaseType? releaseType,
  }) => AscAppStoreVersion(
    id: version.id,
    versionString: version.versionString,
    platform: version.platform,
    state: state ?? version.state,
    createdDate: version.createdDate,
    releaseType: releaseType ?? version.releaseType,
  );

  @override
  Future<AscBuildUpload> uploadBuild(
    String appId, {
    required String version,
    required String buildNumber,
    required String fileName,
    required int length,
    required Stream<List<int>> Function() content,
  }) async {
    _call('uploadBuild $appId $version $buildNumber $fileName $length');
    final id = 'upload-${calls.length}';
    uploads[id] = [await for (final chunk in content()) ...chunk];
    return AscBuildUpload(id: id, state: AscBuildUploadState.processing);
  }

  @override
  Future<AscBuildUpload> buildUpload(String id) async {
    _call('buildUpload $id');
    if (uploadAnswers.isEmpty) {
      return AscBuildUpload(
        id: id,
        state: AscBuildUploadState.complete,
        buildId: 'build-of-$id',
      );
    }
    return uploadAnswers.length == 1
        ? uploadAnswers.single
        : uploadAnswers.removeAt(0);
  }

  @override
  Future<void> verifyAccess() async => _call('verifyAccess');

  @override
  Future<List<AscCertificate>> distributionCertificates() async {
    _call('distributionCertificates');
    return [...certificates];
  }

  @override
  Future<AscCertificate> createDistributionCertificate(String csr) async {
    _call('createDistributionCertificate');
    requests.add(csr);
    final certificate = AscCertificate(
      id: 'certificate-${calls.length}',
      serialNumber: '${calls.length}',
      content: createdContent,
    );
    certificates.add(certificate);
    return certificate;
  }

  @override
  Future<String?> bundleIdOf(String identifier) async {
    _call('bundleIdOf $identifier');
    return bundleIds[identifier];
  }

  @override
  Future<List<AscProfile>> appStoreProfiles(String name) async {
    _call('appStoreProfiles $name');
    return [
      for (final profile in profiles)
        if (profile.name == name) profile,
    ];
  }

  @override
  Future<void> deleteProfile(String id) async {
    _call('deleteProfile $id');
    profiles.removeWhere((profile) => profile.id == id);
  }

  @override
  Future<void> revokeCertificate(String id) async {
    _call('revokeCertificate $id');
    certificates.removeWhere((certificate) => certificate.id == id);
  }

  @override
  Future<AscProfile> createAppStoreProfile({
    required String name,
    required String bundleId,
    required String certificateId,
  }) async {
    _call('createAppStoreProfile $name $bundleId $certificateId');
    if (profiles.any((profile) => profile.name == name)) {
      throw AscConflictException('There is a profile named $name already.');
    }
    final profile = AscProfile(
      id: 'profile-${calls.length}',
      name: name,
      content: utf8.encode('profile $name $bundleId $certificateId'),
      expirationDate: profileExpiry,
    );
    profiles.add(profile);
    return profile;
  }

  AscReviewSubmission _submission(String id) =>
      [for (final list in submissionsOf.values) ...list]
          .firstWhere((submission) => submission.id == id);

  AscReviewSubmission _replace(
    String id,
    AscReviewSubmission Function(AscReviewSubmission) change,
  ) {
    for (final list in submissionsOf.values) {
      final index = list.indexWhere((submission) => submission.id == id);
      if (index >= 0) return list[index] = change(list[index]);
    }
    throw StateError('There is no submission $id.');
  }
}
