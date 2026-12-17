import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';
import 'package:xp_adapters/xp_adapters.dart';
import 'package:xp_engine/xp_engine.dart';
import 'package:xp_fake_asc/xp_fake_asc.dart';

const _key = AscKey(
  keyId: fakeAscKeyId,
  issuerId: fakeAscIssuerId,
  privateKey: fakeAscPrivateKeyPem,
);

void main() {
  late ManualClock clock;
  late FakeAscServer server;
  late List<Duration> sleeps;

  HttpAppStoreConnect client({
    AscKey key = _key,
    http.Client? httpClient,
    Uri? baseUrl,
    int maxAttempts = 3,
    Duration timeout = const Duration(seconds: 60),
    Duration uploadTimeout = const Duration(minutes: 10),
  }) {
    final created = HttpAppStoreConnect(
      key: key,
      clock: clock,
      client: httpClient,
      baseUrl: baseUrl ?? server.baseUrl,
      maxAttempts: maxAttempts,
      timeout: timeout,
      uploadTimeout: uploadTimeout,
      sleep: (duration) async => sleeps.add(duration),
    );
    addTearDown(created.close);
    return created;
  }

  setUp(() async {
    clock = ManualClock(DateTime.utc(2026, 10, 13, 12));
    sleeps = [];
    server = await FakeAscServer.start(now: clock.now);
    addTearDown(server.close);
  });

  group('verifyAccess', () {
    test('reads one app with the key', () async {
      server
        ..addApp('ly.example.app')
        ..addApp('ly.example.other');

      await client().verifyAccess();

      final request = server.requests.single;
      expect(request.uri.path, '/v1/apps');
      expect(request.uri.queryParameters['limit'], '1');
      expect(request.tokenProblem, isNull);
    });

    test('is a 401 for a key Apple does not know', () async {
      final error = await client(
        key: const AscKey(
          keyId: 'OTHERKEY01',
          issuerId: fakeAscIssuerId,
          privateKey: fakeAscPrivateKeyPem,
        ),
      ).verifyAccess().then<Object?>((_) => null, onError: (Object e) => e);

      expect(error, isA<AscAuthException>());
    });
  });

  group('the bearer token', () {
    test('is a valid team token on every call', () async {
      server.addApp('ly.example.app');

      await client().findApp('ly.example.app');

      expect(server.requests.single.tokenProblem, isNull);
    });

    test(
      'is refused with a fix when the key is not the one registered',
      () async {
        server.addApp('ly.example.app');

        final error =
            await client(
                  key: const AscKey(
                    keyId: 'OTHERKEY01',
                    issuerId: fakeAscIssuerId,
                    privateKey: fakeAscPrivateKeyPem,
                  ),
                )
                .findApp('ly.example.app')
                .then<Object?>((_) => null, onError: (Object e) => e);

        expect(error, isA<AscAuthException>());
        final exception = error! as AscAuthException;
        expect(exception.message, 'The key id OTHERKEY01 is unknown.');
        expect(exception.code, 'NOT_AUTHORIZED');
        expect(exception.fix, contains('key id'));
      },
    );

    test('cannot be made from a private key that is not a .p8', () async {
      final api = client(
        key: const AscKey(keyId: 'K', issuerId: 'I', privateKey: 'nope'),
      );

      await expectLater(
        api.findApp('a.b'),
        throwsA(
          isA<AscAuthException>().having(
            (e) => e.message,
            'message',
            allOf(contains('cannot be used'), isNot(contains('nope'))),
          ),
        ),
      );
      expect(server.requests, isEmpty);
    });

    test('is renewed as time passes', () async {
      server.addApp('ly.example.app');
      final api = client();

      await api.findApp('ly.example.app');
      clock.advance(const Duration(hours: 2));
      await api.findApp('ly.example.app');

      expect(server.requests.map((r) => r.tokenProblem), [null, null]);
    });
  });

  group('findApp', () {
    test('finds the app by bundle id', () async {
      final app = server.addApp('ly.example.app', id: '777', name: 'Example');
      server.addApp('ly.example.other');

      expect(
        await client().findApp('ly.example.app'),
        AscApp(id: app.id, bundleId: 'ly.example.app', name: 'Example'),
      );
      final uri = server.requests.single.uri;
      expect(uri.path, '/v1/apps');
      expect(uri.queryParameters['filter[bundleId]'], 'ly.example.app');
    });

    test('is null for an app the team does not have', () async {
      expect(await client().findApp('ly.example.none'), isNull);
    });
  });

  group('builds', () {
    late FakeAscApp app;

    setUp(() {
      app = server.addApp('ly.example.app');
    });

    test('are read with their train and processing state', () async {
      server
        ..addBuild(
          app.id,
          buildNumber: '3282',
          version: '5.4.0',
          expired: true,
          uploadedDate: DateTime.utc(2026, 9),
        )
        ..addBuild(
          app.id,
          buildNumber: '3283',
          version: '5.4.1',
          processingState: 'PROCESSING',
          uploadedDate: DateTime.utc(2026, 10, 12),
        );

      final builds = await client().builds(app.id);

      expect(builds.map((b) => b.buildNumber), ['3283', '3282']);
      expect(builds.first.version, '5.4.1');
      expect(builds.first.processingState, AscProcessingState.processing);
      expect(builds.first.uploadedDate, DateTime.utc(2026, 10, 12));
      expect(builds.last.expired, isTrue);
      expect(builds.last.processingState, AscProcessingState.valid);
      final query = server.requests.single.uri.queryParameters;
      expect(query['filter[app]'], app.id);
      expect(query['include'], 'preReleaseVersion');
      expect(query['sort'], '-uploadedDate');
      expect(query.containsKey('filter[version]'), isFalse);
    });

    test('are filtered by version and build number', () async {
      server
        ..addBuild(app.id, buildNumber: '3283', version: '5.4.1')
        ..addBuild(app.id, buildNumber: '3283', version: '5.4.2')
        ..addBuild(app.id, buildNumber: '3284', version: '5.4.1');

      final builds = await client().builds(
        app.id,
        version: '5.4.1',
        buildNumber: '3283',
      );

      expect(builds.map((b) => '${b.version}+${b.buildNumber}'), [
        '5.4.1+3283',
      ]);
      final query = server.requests.single.uri.queryParameters;
      expect(query['filter[preReleaseVersion.version]'], '5.4.1');
      expect(query['filter[version]'], '3283');
    });

    test('follow links.next to the last page', () async {
      for (var i = 1; i <= 450; i++) {
        server.addBuild(app.id, buildNumber: '$i', version: '5.4.1');
      }

      final builds = await client().builds(app.id);

      expect(builds, hasLength(450));
      expect(server.requests, hasLength(3));
      expect(server.requests.map((r) => r.uri.queryParameters['cursor']), [
        null,
        '200',
        '400',
      ]);
    });
  });

  group('versions', () {
    test('are read from appVersionState, newest first', () async {
      final app = server.addApp('ly.example.app');
      server
        ..addVersion(
          app.id,
          '5.4.0',
          appVersionState: 'READY_FOR_DISTRIBUTION',
          createdDate: DateTime.utc(2026, 8),
        )
        ..addVersion(
          app.id,
          '5.4.1',
          appVersionState: 'PENDING_DEVELOPER_RELEASE',
          createdDate: DateTime.utc(2026, 9),
        )
        ..addVersion(
          app.id,
          '5.5.0',
          appVersionState: 'BRAND_NEW_STATE',
          createdDate: DateTime.utc(2026, 10),
        );

      final versions = await client().versions(app.id);

      expect(versions.map((v) => v.versionString), ['5.5.0', '5.4.1', '5.4.0']);
      expect(versions.map((v) => v.state), [
        AppVersionState.unknown,
        AppVersionState.pendingDeveloperRelease,
        AppVersionState.readyForDistribution,
      ]);
      expect(versions.last.platform, 'IOS');
      expect(versions.last.createdDate, DateTime.utc(2026, 8));
      expect(
        server.requests.single.uri.queryParameters['filter[platform]'],
        'IOS',
      );
    });

    test('of an app that is not there is a 404', () async {
      await expectLater(
        client().versions('missing'),
        throwsA(isA<AscNotFoundException>()),
      );
    });
  });

  group('review submissions', () {
    late FakeAscApp app;
    late FakeAscVersion version;

    setUp(() {
      app = server.addApp('ly.example.app');
      version = server.addVersion(app.id, '5.4.1')
        ..buildId = server
            .addBuild(app.id, buildNumber: '45', version: '5.4.1')
            .id;
    });

    test('are created with the version, submitted and read', () async {
      final api = client();

      final created = await api.createReviewSubmission(app.id, version.id);

      expect(created.state, ReviewSubmissionState.readyForReview);
      expect(created.platform, 'IOS');
      expect(server.submissions[created.id]!.versionIds, [version.id]);
      expect(server.requests.map((r) => r.toString()), [
        'POST /v1/reviewSubmissions',
        'POST /v1/reviewSubmissionItems',
      ]);

      final submitted = await api.submitReviewSubmission(created.id);

      expect(submitted.state, ReviewSubmissionState.waitingForReview);
      expect(submitted.submittedDate, DateTime.utc(2026, 10, 13, 12));
      expect(await api.reviewSubmission(created.id), submitted);
      expect(await api.reviewSubmissions(app.id), [submitted]);
    });

    test('cannot be submitted empty: 409 with the reason', () async {
      final submission = FakeAscSubmission(
        id: 'empty',
        appId: app.id,
        platform: 'IOS',
      );
      server.submissions['empty'] = submission;

      await expectLater(
        client().submitReviewSubmission('empty'),
        throwsA(
          isA<AscConflictException>()
              .having((e) => e.code, 'code', 'ENTITY_ERROR')
              .having(
                (e) => e.message,
                'message',
                contains('Add the app store version'),
              ),
        ),
      );
    });

    test('are 404 for an unknown id', () async {
      await expectLater(
        client().reviewSubmission('nope'),
        throwsA(isA<AscNotFoundException>()),
      );
    });
  });

  group('versions, builds and TestFlight', () {
    late FakeAscApp app;
    late FakeAscBuild build;

    setUp(() {
      app = server.addApp('ly.example.app');
      build = server.addBuild(app.id, buildNumber: '45', version: '5.4.1');
    });

    test('a version is created, given a release type, a build and '
        "What's New", () async {
      final api = client();

      final created = await api.createVersion(app.id, '5.4.1');
      final manual = await api.setReleaseType(
        created.id,
        AscReleaseType.manual,
      );
      expect(await api.versionBuild(created.id), isNull);
      await api.selectBuild(created.id, build.id);
      await api.setWhatsNew(created.id, 'en-US', 'Faster sync.');
      await api.setWhatsNew(created.id, 'fr-FR', 'Plus rapide.');

      expect(created.versionString, '5.4.1');
      expect(created.state, AppVersionState.prepareForSubmission);
      expect(created.releaseType, AscReleaseType.afterApproval);
      expect(manual.releaseType, AscReleaseType.manual);
      expect(await api.versionBuild(created.id), build.id);
      final version = server.versions.single;
      expect(version.whatsNew, {
        'en-US': 'Faster sync.',
        'fr-FR': 'Plus rapide.',
      });
      expect(
        server.requests.map((r) => r.toString()),
        containsAllInOrder([
          'POST /v1/appStoreVersions',
          'PATCH /v1/appStoreVersions/${created.id}',
          'PATCH /v1/appStoreVersions/${created.id}/relationships/build',
          'PATCH /v1/appStoreVersionLocalizations/${created.id}~en-US',
          'POST /v1/appStoreVersionLocalizations',
        ]),
      );
    });

    test('a second version that is not live is a 409', () async {
      server.addVersion(app.id, '5.4.0');

      await expectLater(
        client().createVersion(app.id, '5.4.1'),
        throwsA(isA<AscConflictException>()),
      );
    });

    test(
      'a build that is processing or misses compliance cannot be chosen',
      () async {
        final version = server.addVersion(app.id, '5.4.1');
        final processing = server.addBuild(
          app.id,
          buildNumber: '46',
          version: '5.4.1',
          processingState: 'PROCESSING',
        );
        build.usesNonExemptEncryption = null;

        for (final id in [processing.id, build.id]) {
          await expectLater(
            client().selectBuild(version.id, id),
            throwsA(isA<AscConflictException>()),
            reason: id,
          );
        }
      },
    );

    test('reads the export compliance answer of a build', () async {
      server
        ..addBuild(
          app.id,
          buildNumber: '46',
          version: '5.4.1',
        ).usesNonExemptEncryption = true
        ..addBuild(
          app.id,
          buildNumber: '47',
          version: '5.4.1',
        ).usesNonExemptEncryption = null;

      final builds = await client().builds(app.id);

      expect(
        {for (final b in builds) b.buildNumber: b.usesNonExemptEncryption},
        {'45': false, '46': true, '47': null},
      );
    });

    test('a phased release is made and deleted', () async {
      final version = server.addVersion(app.id, '5.4.1');
      final api = client();

      final phased = await api.createPhasedRelease(version.id);
      expect(phased.state, PhasedReleaseState.inactive);
      expect(await api.phasedRelease(version.id), phased);

      await api.deletePhasedRelease(phased.id);
      expect(await api.phasedRelease(version.id), isNull);
    });

    test('a build goes to TestFlight groups and to beta review', () async {
      final internal = server.addBetaGroup(app.id, 'Team', isInternal: true);
      final external = server.addBetaGroup(app.id, 'Friends');
      final api = client();

      expect(await api.betaGroups(app.id), [
        AscBetaGroup(id: internal.id, name: 'Team', isInternal: true),
        AscBetaGroup(id: external.id, name: 'Friends', isInternal: false),
      ]);
      expect(await api.betaGroupBuilds(external.id), isEmpty);
      await api.addBuildToBetaGroup(external.id, build.id);
      expect(await api.betaGroupBuilds(external.id), {build.id});

      expect(await api.betaReview(build.id), isNull);
      final submitted = await api.submitForBetaReview(build.id);
      expect(submitted.state, BetaReviewState.waitingForReview);
      server.betaReviews[build.id] = 'APPROVED';
      expect((await api.betaReview(build.id))!.state, BetaReviewState.approved);

      await api.setWhatToTest(build.id, 'en-US', 'The new sync.');
      await api.setWhatToTest(build.id, 'en-US', 'The new sync, again.');
      expect(build.whatToTest, {'en-US': 'The new sync, again.'});
    });
  });

  group('phased releases', () {
    late FakeAscVersion version;

    setUp(() {
      final app = server.addApp('ly.example.app');
      version = server.addVersion(app.id, '5.4.1');
    });

    test('are read and updated', () async {
      final release = server.addPhasedRelease(
        version.id,
        state: 'ACTIVE',
        currentDayNumber: 4,
      );
      final api = client();

      expect(
        await api.phasedRelease(version.id),
        AscPhasedRelease(
          id: release.id,
          state: PhasedReleaseState.active,
          currentDayNumber: 4,
        ),
      );

      final paused = await api.updatePhasedRelease(
        release.id,
        PhasedReleaseState.paused,
      );

      expect(paused.state, PhasedReleaseState.paused);
      expect(release.state, 'PAUSED');
    });

    test('are null for a version without one', () async {
      expect(await client().phasedRelease(version.id), isNull);
    });

    test('refuse an unknown release: 404', () async {
      await expectLater(
        client().updatePhasedRelease('nope', PhasedReleaseState.complete),
        throwsA(isA<AscNotFoundException>()),
      );
    });
  });

  group('build uploads', () {
    late FakeAscApp app;
    final ipa = utf8.encode('an IPA of 23 bytes, ok.');

    setUp(() {
      app = server.addApp('ly.example.app');
      server.uploadPartSize = 10;
    });

    Future<AscBuildUpload> upload({
      HttpAppStoreConnect? api,
      List<List<int>>? chunks,
      int? length,
    }) => (api ?? client()).uploadBuild(
      app.id,
      version: '5.4.1',
      buildNumber: '3283',
      fileName: 'prod-5.4.1+3283.ipa',
      length: length ?? ipa.length,
      content: () => Stream.fromIterable(
        chunks ?? [ipa.sublist(0, 7), ipa.sublist(7, 12), ipa.sublist(12)],
      ),
    );

    test('send the parts without the token and mark the file', () async {
      final started = await upload();

      expect(started.state, AscBuildUploadState.processing);
      final created = server.buildUploads[started.id]!;
      expect(created.version, '5.4.1');
      expect(created.buildNumber, '3283');
      expect(created.appId, app.id);
      final file = created.file!;
      expect(file.fileName, 'prod-5.4.1+3283.ipa');
      expect(file.fileSize, ipa.length);
      expect(file.bytes, ipa);
      expect(file.uploaded, isTrue);
      final parts = [
        for (final request in server.requests)
          if (request.uri.path.startsWith('/upload/')) request,
      ];
      expect(parts, hasLength(3));
      expect(parts.map((part) => part.method).toSet(), {'PUT'});
      expect(parts.map((part) => part.authorization).toSet(), {null});
      expect(
        parts.map((part) => part.contentType),
        everyElement('application/octet-stream'),
      );
      expect(
        server.requests
            .where((request) => request.uri.path.startsWith('/v1/'))
            .map((request) => request.tokenProblem)
            .toSet(),
        {null},
      );
    });

    test('are read until App Store Connect made the build', () async {
      final api = client();
      final started = await upload(api: api);

      final done = await api.buildUpload(started.id);

      expect(done.state, AscBuildUploadState.complete);
      expect(done.buildId, server.builds.single.id);
      expect(server.builds.single.buildNumber, '3283');
      expect(done.errors, isEmpty);
    });

    test('carry the errors of a rejection', () async {
      server
        ..uploadPollsBeforeDone = 1
        ..uploadOutcomes.add(
          const FakeAscUploadOutcome.rejected([
            FakeAscIssue('90186', 'The train is closed.'),
          ]),
        );

      final rejected = await upload();

      expect(rejected.state, AscBuildUploadState.failed);
      expect(rejected.errors, const [
        AscUploadIssue(code: '90186', description: 'The train is closed.'),
      ]);
      expect(rejected.buildId, isNull);
    });

    test('of a used build number are a conflict with its code', () async {
      server.addBuild(app.id, buildNumber: '3283', version: '5.4.1');

      await expectLater(
        upload(),
        throwsA(
          isA<AscConflictException>().having(
            (e) => e.code,
            'code',
            'ENTITY_ERROR.ATTRIBUTE.INVALID.DUPLICATE',
          ),
        ),
      );
    });

    test('stop when a part is refused', () async {
      server.failNext(500, pathPrefix: '/upload/');

      await expectLater(
        upload(),
        throwsA(
          isA<AscServerException>().having(
            (e) => e.message,
            'message',
            'App Store Connect refused part 1 of the upload (HTTP 500).',
          ),
        ),
      );
      expect(sleeps, isEmpty);
    });

    /// A client whose App Store Connect answers every call with a file of
    /// one part at [partUrl], and whose upload host does what [part] says.
    HttpAppStoreConnect onePart(
      Uri partUrl,
      Future<http.Response> Function(http.BaseRequest request) part, {
      Duration uploadTimeout = const Duration(minutes: 10),
    }) => client(
      uploadTimeout: uploadTimeout,
      httpClient: MockClient((request) async {
        if (request.url.host == partUrl.host) return await part(request);
        return http.Response(
          jsonEncode({
            'data': {
              'type': 'buildUploadFiles',
              'id': 'x',
              'attributes': {
                'uploadOperations': [
                  {
                    'method': 'PUT',
                    'url': '$partUrl',
                    'offset': 0,
                    'length': ipa.length,
                    'requestHeaders': [
                      {
                        'name': 'Content-Type',
                        'value': 'application/octet-stream',
                      },
                    ],
                  },
                ],
              },
            },
          }),
          201,
        );
      }),
    );

    final signed = Uri.parse(
      'https://upload.example/part/1?X-Amz-Signature=SECRET&expires=9',
    );

    test('send each part as told, without following a redirect', () async {
      http.BaseRequest? sent;
      final api = onePart(signed, (request) async {
        sent = request;
        return http.Response('', 200);
      });

      await upload(api: api);

      expect(sent!.method, 'PUT');
      expect(sent!.url, signed);
      expect(sent!.followRedirects, isFalse);
      expect(sent!.headers['Content-Type'], 'application/octet-stream');
      expect(sent!.headers.containsKey('Authorization'), isFalse);
    });

    test('never name the signed address of a part that fails', () async {
      final api = onePart(
        signed,
        (request) async =>
            throw http.ClientException('Connection reset by $signed', signed),
      );

      final error = await upload(api: api)
          .then<Object?>((_) => null, onError: (Object error) => error);

      final message = (error! as AscServerException).message;
      expect(message, startsWith('App Store Connect is not reachable: '));
      expect(message, isNot(contains('SECRET')));
      expect(message, isNot(contains('X-Amz-Signature')));
      expect('$error', isNot(contains('SECRET')));
    });

    test('give up on a part that is not answered in time', () async {
      final never = Completer<http.Response>();
      final api = onePart(
        signed,
        (request) => never.future,
        uploadTimeout: const Duration(milliseconds: 20),
      );

      await expectLater(
        upload(api: api),
        throwsA(
          isA<AscServerException>().having(
            (e) => e.message,
            'message',
            contains('did not answer in time'),
          ),
        ),
      );
    });

    test('refuse an IPA that is not the size it was said to be', () async {
      await expectLater(
        upload(chunks: [ipa.sublist(0, 12)]),
        throwsA(
          isA<AscServerException>().having(
            (e) => e.message,
            'message',
            contains('not the size'),
          ),
        ),
      );
      await expectLater(
        upload(chunks: [ipa, ipa]),
        throwsA(isA<AscServerException>()),
      );
    });

    Map<String, Object?> operation(int offset, int length) => {
      'method': 'PUT',
      'url': 'https://upload.example/$offset',
      'offset': offset,
      'length': length,
    };

    /// A client whose App Store Connect answers every call with a file of
    /// [operations], and whose upload host keeps each part's bytes by URL.
    HttpAppStoreConnect listing(
      List<Object?> operations, {
      Map<String, List<int>>? parts,
      List<Object?>? patches,
    }) => client(
      httpClient: MockClient((request) async {
        if (request.url.host == 'upload.example') {
          parts?['${request.url}'] = request.bodyBytes;
          return http.Response('', 200);
        }
        if (request.method == 'PATCH') patches?.add(jsonDecode(request.body));
        return http.Response(
          jsonEncode({
            'data': {
              'type': request.url.path.endsWith('Files')
                  ? 'buildUploadFiles'
                  : 'buildUploads',
              'id': 'x',
              'attributes': {'uploadOperations': operations},
            },
          }),
          201,
        );
      }),
    );

    // Incident: App Store Connect listed the parts of a real IPA out of
    // order, and the upload stopped before sending a byte.
    test('send parts listed in any order by their own offsets', () async {
      final parts = <String, List<int>>{};
      final patches = <Object?>[];
      final api = listing(
        [operation(20, 3), operation(0, 10), operation(10, 10)],
        parts: parts,
        patches: patches,
      );

      await upload(api: api);

      expect(parts, {
        'https://upload.example/0': ipa.sublist(0, 10),
        'https://upload.example/10': ipa.sublist(10, 20),
        'https://upload.example/20': ipa.sublist(20),
      });
      expect(
        patches.single,
        containsPair(
          'data',
          containsPair(
            'attributes',
            containsPair('sourceFileChecksums', {
              'file': {'hash': '${md5.convert(ipa)}', 'algorithm': 'MD5'},
            }),
          ),
        ),
      );
    });

    test('refuse parts that do not cover the IPA', () async {
      const cover =
          'App Store Connect asked for upload parts that do not '
          'cover the IPA: ';
      for (final (operations, problem) in [
        (<Object?>[], '${cover}it sent none.'),
        (
          [operation(12, 11), operation(0, 10)],
          '${cover}a gap at byte 10 of 23.',
        ),
        (
          [operation(0, 12), operation(10, 13)],
          '${cover}an overlap at byte 10 of 23.',
        ),
        ([operation(0, 10)], '${cover}they cover 10 of 23 bytes.'),
        (
          [operation(10, 14), operation(0, 10)],
          '${cover}they cover 24 of 23 bytes.',
        ),
        ([operation(0, 10)..['offset'] = '0'], 'no "offset"'),
      ]) {
        final parts = <String, List<int>>{};
        final api = listing(operations, parts: parts);

        await expectLater(
          upload(api: api),
          throwsA(
            isA<AscServerException>().having(
              (e) => e.message,
              'message',
              contains(problem),
            ),
          ),
        );
        expect(parts, isEmpty, reason: 'no part is sent before the check');
      }
    });

    test('read a state without details as unknown', () async {
      final api = client(
        httpClient: MockClient(
          (_) async => http.Response(
            jsonEncode({
              'data': {
                'type': 'buildUploads',
                'id': 'u',
                'attributes': {
                  'state': {
                    'state': 'SIDEWAYS',
                    'errors': [
                      {'code': 7},
                    ],
                  },
                },
                'relationships': {'build': 'none'},
              },
            }),
            200,
          ),
        ),
      );

      final read = await api.buildUpload('u');

      expect(read.state, AscBuildUploadState.unknown);
      expect(read.errors, const [AscUploadIssue(code: '', description: '')]);
      expect(read.buildId, isNull);
    });

    test('read an upload without a state as unknown', () async {
      final api = client(
        httpClient: MockClient(
          (_) async => http.Response(
            jsonEncode({
              'data': {'type': 'buildUploads', 'id': 'u'},
            }),
            200,
          ),
        ),
      );

      expect((await api.buildUpload('u')).state, AscBuildUploadState.unknown);
    });
  });

  group('signing for Linux builds', () {
    setUp(() {
      server
        ..certificates['cert-1'] = FakeAscCertificate(
          id: 'cert-1',
          serialNumber: '0A1B2C3D4E5F',
          certificateType: 'DISTRIBUTION',
          content: [1, 2, 3],
          expirationDate: DateTime.utc(2027, 3),
        )
        ..certificates['cert-2'] = FakeAscCertificate(
          id: 'cert-2',
          serialNumber: '99',
          certificateType: 'DEVELOPMENT',
          content: [4],
        )
        ..bundleIds['ly.example.app.widget'] = 'bundle-widget'
        ..bundleIds['ly.example.app'] = 'bundle-1';
    });

    test('distribution certificates are listed, the others left out', () async {
      final listed = await client().distributionCertificates();

      expect(listed, [
        AscCertificate(
          id: 'cert-1',
          serialNumber: '0A1B2C3D4E5F',
          name: 'Apple Distribution: Fake Team',
          expirationDate: DateTime.utc(2027, 3),
          content: const [1, 2, 3],
        ),
      ]);
      expect(
        server.requests.single.uri.queryParameters['filter[certificateType]'],
        'DISTRIBUTION',
      );
    });

    test('a distribution certificate is created for a request, with its '
        'content', () async {
      const csr =
          '-----BEGIN CERTIFICATE REQUEST-----\nMIIC\n'
          '-----END CERTIFICATE REQUEST-----\n';

      final created = await client().createDistributionCertificate(csr);

      expect(created.serialNumber, fakeDistributionSerial);
      expect(created.content, base64.decode(fakeDistributionCertificate));
      expect(server.certificates[created.id]?.csr, csr);
      expect(server.certificates[created.id]?.certificateType, 'DISTRIBUTION');
      await expectLater(
        client().createDistributionCertificate('not a request'),
        throwsA(isA<AscConflictException>()),
      );
    });

    test('a bundle id is found only by its exact identifier', () async {
      final api = client();

      expect(await api.bundleIdOf('ly.example.app'), 'bundle-1');
      expect(await api.bundleIdOf('ly.example'), isNull);
    });

    test('an App Store profile is created, then found by name', () async {
      final api = client();

      final created = await api.createAppStoreProfile(
        name: 'XPath ly.example.app 0A1B2C3D4E5F',
        bundleId: 'bundle-1',
        certificateId: 'cert-1',
      );
      final found = await api.appStoreProfiles(created.name);

      expect(found, [created]);
      expect(
        utf8.decode(created.content),
        'fake profile XPath ly.example.app 0A1B2C3D4E5F bundle-1 cert-1',
      );
      expect(created.expirationDate, DateTime.utc(2027, 10, 13, 12));
      expect(server.profiles.values.single.profileType, 'IOS_APP_STORE');
      expect(await api.appStoreProfiles('XPath other'), isEmpty);
      server.profiles.values.single.state = 'INVALID';
      expect(await api.appStoreProfiles(created.name), isEmpty);
    });

    test('a profile is deleted and a certificate revoked', () async {
      final api = client();
      final profile = await api.createAppStoreProfile(
        name: 'XPath ly.example.app',
        bundleId: 'bundle-1',
        certificateId: 'cert-1',
      );

      await api.deleteProfile(profile.id);
      await api.revokeCertificate('cert-1');

      expect(server.profiles, isEmpty);
      expect(server.certificates.keys, ['cert-2']);
      await expectLater(
        api.deleteProfile(profile.id),
        throwsA(isA<AscNotFoundException>()),
      );
      await expectLater(
        api.revokeCertificate('cert-1'),
        throwsA(isA<AscNotFoundException>()),
      );
    });

    test('a second profile of the same name is a conflict', () async {
      final api = client();
      Future<AscProfile> create() => api.createAppStoreProfile(
        name: 'XPath ly.example.app',
        bundleId: 'bundle-1',
        certificateId: 'cert-1',
      );
      await create();

      await expectLater(create(), throwsA(isA<AscConflictException>()));
    });

    test('a profile Apple sends without base64 content is a server '
        'error', () async {
      final api = client(
        httpClient: MockClient(
          (_) async => http.Response(
            jsonEncode({
              'data': [
                {
                  'type': 'profiles',
                  'id': 'p',
                  'attributes': {'name': 'n', 'profileContent': '!!'},
                },
              ],
            }),
            200,
          ),
        ),
      );

      await expectLater(
        api.appStoreProfiles('n'),
        throwsA(
          isA<AscServerException>().having(
            (e) => e.message,
            'message',
            contains('not base64'),
          ),
        ),
      );
    });
  });

  group('errors', () {
    Future<Object?> failure(Future<Object?> call) =>
        call.then<Object?>((_) => null, onError: (Object e) => e);

    for (final (status, matcher) in <(int, Matcher)>[
      (403, isA<AscForbiddenException>()),
      (404, isA<AscNotFoundException>()),
      (409, isA<AscConflictException>()),
      (422, isA<AscValidationException>()),
      (400, isA<AscServerException>()),
    ]) {
      test('$status is typed, with the message and code of Apple', () async {
        server.failNext(
          status,
          code: 'SOME_CODE',
          title: 'Title',
          detail: 'Detail of $status.',
        );

        final error = await failure(client().findApp('a.b'));

        expect(error, matcher);
        final exception = error! as AppStoreConnectException;
        expect(exception.statusCode, status);
        expect(exception.message, 'Detail of $status.');
        expect(exception.code, 'SOME_CODE');
        expect(exception.fix, isNotEmpty);
        expect(sleeps, isEmpty);
      });
    }

    test('without a detail fall back to the title', () async {
      server.failNext(403, title: 'Forbidden title');

      final error = await failure(client().findApp('a.b'));

      expect((error! as AppStoreConnectException).message, 'Forbidden title');
    });

    test('a body that is not JSON still gives the status', () async {
      final api = client(
        httpClient: MockClient((_) async => http.Response('<html>', 418)),
      );

      final error = await failure(api.findApp('a.b'));

      expect(error, isA<AscServerException>());
      expect(
        (error! as AppStoreConnectException).message,
        'App Store Connect refused (HTTP 418).',
      );
    });

    test('an error body without errors says it refused', () async {
      final api = client(
        httpClient: MockClient((_) async => http.Response('{}', 400)),
      );

      final error = await failure(api.findApp('a.b'));

      expect(
        (error! as AppStoreConnectException).message,
        'App Store Connect refused.',
      );
      expect((error as AppStoreConnectException).code, isNull);
    });

    test('several errors are joined', () async {
      final api = client(
        httpClient: MockClient(
          (_) async => http.Response(
            jsonEncode({
              'errors': [
                {'title': 'One', 'code': 'A'},
                {'detail': 'Two'},
                'junk',
              ],
            }),
            422,
          ),
        ),
      );

      final error = await failure(api.findApp('a.b'));

      expect((error! as AppStoreConnectException).message, 'One; Two');
      expect((error as AppStoreConnectException).code, 'A');
    });

    test('an answer that is not a JSON object is a server error', () async {
      final api = client(
        httpClient: MockClient((_) async => http.Response('[1]', 200)),
      );

      final error = await failure(api.findApp('a.b'));

      expect(error, isA<AscServerException>());
      expect(
        (error! as AppStoreConnectException).message,
        contains('not a JSON object'),
      );
    });

    test('an answer without a resource is a server error', () async {
      final api = client(
        httpClient: MockClient((_) async => http.Response('', 204)),
      );

      await expectLater(
        api.reviewSubmission('x'),
        throwsA(
          isA<AscServerException>().having(
            (e) => e.message,
            'message',
            contains('no resource'),
          ),
        ),
      );
    });

    test('an app without a bundle id is a server error', () async {
      final api = client(
        httpClient: MockClient(
          (_) async => http.Response(
            jsonEncode({
              'data': [
                {'type': 'apps', 'id': '1', 'attributes': <String, Object>{}},
                {'type': 'apps', 'id': '2'},
              ],
            }),
            200,
          ),
        ),
      );

      await expectLater(
        api.findApp('a.b'),
        throwsA(
          isA<AscServerException>().having(
            (e) => e.message,
            'message',
            contains('"bundleId"'),
          ),
        ),
      );
    });

    test('an unknown phased release state is a server error', () async {
      final api = client(
        httpClient: MockClient(
          (_) async => http.Response(
            jsonEncode({
              'data': {
                'type': 'appStoreVersionPhasedReleases',
                'id': 'p',
                'attributes': {'phasedReleaseState': 'SIDEWAYS'},
              },
            }),
            200,
          ),
        ),
      );

      await expectLater(
        api.phasedRelease('v'),
        throwsA(isA<AscServerException>()),
      );
    });

    test('a missing date or optional field is tolerated', () async {
      final api = client(
        httpClient: MockClient(
          (_) async => http.Response(
            jsonEncode({
              'data': {
                'type': 'reviewSubmissions',
                'id': 's',
                'attributes': {'submittedDate': 'not a date'},
              },
            }),
            200,
          ),
        ),
      );

      final submission = await api.reviewSubmission('s');

      expect(submission.state, ReviewSubmissionState.unknown);
      expect(submission.platform, 'IOS');
      expect(submission.submittedDate, isNull);
    });

    test('a request that is not answered in time is a server error', () async {
      final never = Completer<http.Response>();
      final api = client(
        httpClient: MockClient((_) => never.future),
        timeout: const Duration(milliseconds: 20),
      );

      await expectLater(
        api.findApp('a.b'),
        throwsA(
          isA<AscServerException>().having(
            (e) => e.message,
            'message',
            contains('did not answer in time'),
          ),
        ),
      );
    });

    test('a connection that fails is a server error', () async {
      final api = client(
        httpClient: MockClient(
          (_) async => throw http.ClientException('connection refused'),
        ),
      );

      await expectLater(
        api.findApp('a.b'),
        throwsA(
          isA<AscServerException>().having(
            (e) => e.message,
            'message',
            contains('not reachable'),
          ),
        ),
      );
    });
  });

  group('retries', () {
    test('a 5xx on a read is retried with backoff', () async {
      server
        ..addApp('ly.example.app')
        ..failNext(503, code: 'SERVICE_UNAVAILABLE')
        ..failNext(500);

      final app = await client().findApp('ly.example.app');

      expect(app, isNotNull);
      expect(sleeps, [const Duration(seconds: 1), const Duration(seconds: 2)]);
      expect(server.requests, hasLength(3));
    });

    test('a 5xx on a read is given up on after the attempts', () async {
      server
        ..failNext(500)
        ..failNext(500);

      await expectLater(
        client(maxAttempts: 2).findApp('a.b'),
        throwsA(isA<AscServerException>()),
      );
      expect(server.requests, hasLength(2));
      expect(sleeps, [const Duration(seconds: 1)]);
    });

    test('a 5xx on a write is not retried', () async {
      final app = server.addApp('ly.example.app');
      final version = server.addVersion(app.id, '5.4.1');
      server.failNext(500, pathPrefix: '/v1/reviewSubmissions');

      await expectLater(
        client().createReviewSubmission(app.id, version.id),
        throwsA(isA<AscServerException>()),
      );
      expect(server.requests, hasLength(1));
      expect(sleeps, isEmpty);
    });

    test('a 429 with Retry-After waits that long, then goes on', () async {
      server
        ..addApp('ly.example.app')
        ..rateLimitNext(2, retryAfterSeconds: 3);

      final app = await client().findApp('ly.example.app');

      expect(app, isNotNull);
      expect(sleeps, [const Duration(seconds: 3), const Duration(seconds: 3)]);
    });

    test('a 429 without Retry-After backs off', () async {
      server
        ..addApp('ly.example.app')
        ..rateLimitNext(2);

      await client().findApp('ly.example.app');

      expect(sleeps, [const Duration(seconds: 1), const Duration(seconds: 2)]);
    });

    test('a 429 is retried for a write too', () async {
      final app = server.addApp('ly.example.app');
      final version = server.addVersion(app.id, '5.4.1');
      server.rateLimitNext(1, retryAfterSeconds: 1);

      final submission = await client().createReviewSubmission(
        app.id,
        version.id,
      );

      expect(submission.state, ReviewSubmissionState.readyForReview);
    });

    test('a 429 that outlasts the attempts says how long to wait', () async {
      server.rateLimitNext(5, retryAfterSeconds: 4);

      final error = await client(maxAttempts: 2)
          .findApp('a.b')
          .then<Object?>((_) => null, onError: (Object e) => e);

      expect(error, isA<AscRateLimitedException>());
      final limited = error! as AscRateLimitedException;
      expect(limited.retryAfter, const Duration(seconds: 4));
      expect(limited.code, 'RATE_LIMIT_EXCEEDED');
      expect(limited.fix, contains('rate limit'));
      expect(sleeps, [const Duration(seconds: 4)]);
    });

    test('a 429 that asks for an hour is not waited out', () async {
      server.rateLimitNext(1, retryAfterSeconds: 3600);

      final error = await client()
          .findApp('a.b')
          .then<Object?>((_) => null, onError: (Object e) => e);

      expect(
        (error! as AscRateLimitedException).retryAfter,
        const Duration(hours: 1),
      );
      expect(sleeps, isEmpty);
      expect(server.requests, hasLength(1));
    });

    test(
      'a 429 without Retry-After and no attempts left has no wait',
      () async {
        server.rateLimitNext(5);

        final error = await client(maxAttempts: 1)
            .findApp('a.b')
            .then<Object?>((_) => null, onError: (Object e) => e);

        expect((error! as AscRateLimitedException).retryAfter, isNull);
      },
    );
  });

  group('the quota', () {
    test('is read from X-Rate-Limit after each answer', () async {
      server.addApp('ly.example.app');
      final api = client();

      expect(api.rateLimit, isNull);

      await api.findApp('ly.example.app');
      expect(api.rateLimit, const AscRateLimit(limit: 3500, remaining: 3499));

      await api.findApp('ly.example.app');
      expect(api.rateLimit!.remaining, 3498);
    });

    test('keeps the last reading when an answer has none', () async {
      server.addApp('ly.example.app');
      final api = client();
      await api.findApp('ly.example.app');

      server.rateLimitNext(1, retryAfterSeconds: 1);
      await api.findApp('ly.example.app');

      expect(api.rateLimit, isNotNull);
    });
  });

  group('pagination safety', () {
    String page(Uri next) => jsonEncode({
      'data': <Object?>[],
      'links': {'next': next.toString()},
    });

    test('does not follow links.next to another host', () async {
      final api = client(
        httpClient: MockClient(
          (_) async => http.Response(
            page(Uri.parse('https://evil.example/v1/apps?cursor=2')),
            200,
          ),
        ),
        baseUrl: Uri.parse('https://api.appstoreconnect.apple.com'),
      );

      await expectLater(
        api.findApp('a.b'),
        throwsA(
          isA<AscServerException>().having(
            (e) => e.message,
            'message',
            contains('another host, evil.example'),
          ),
        ),
      );
    });

    test('stops a list that never ends', () async {
      final base = Uri.parse('https://api.appstoreconnect.apple.com');
      var calls = 0;
      final api = client(
        httpClient: MockClient((_) async {
          calls++;
          return http.Response(page(base.replace(path: '/v1/apps')), 200);
        }),
        baseUrl: base,
      );

      await expectLater(api.findApp('a.b'), throwsA(isA<AscServerException>()));
      expect(calls, 50);
    });
  });

  test('the default base URL is the real API', () async {
    final seen = <Uri>[];
    final api = HttpAppStoreConnect(
      key: _key,
      clock: clock,
      client: MockClient((request) async {
        seen.add(request.url);
        return http.Response('{"data": []}', 200);
      }),
    );

    await api.findApp('a.b');

    expect(seen.single.host, 'api.appstoreconnect.apple.com');
    expect(seen.single.scheme, 'https');
    api.close();
  });

  test('sleeps with Future.delayed by default', () async {
    server
      ..addApp('ly.example.app')
      ..rateLimitNext(1, retryAfterSeconds: 0);
    final api = HttpAppStoreConnect(
      key: _key,
      clock: clock,
      baseUrl: server.baseUrl,
    );
    addTearDown(api.close);

    expect(await api.findApp('ly.example.app'), isNotNull);
  });
}
