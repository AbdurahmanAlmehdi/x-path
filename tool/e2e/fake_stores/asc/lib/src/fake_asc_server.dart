import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:pointycastle/digests/md5.dart';
import 'package:xp_fake_asc/src/fake_asc_certificate.dart';
import 'package:xp_fake_asc/src/fake_asc_key.dart';
import 'package:xp_fake_asc/src/fake_asc_state.dart';
import 'package:xp_fake_asc/src/token_verifier.dart';

/// A fake App Store Connect API and iTunes lookup on a loopback port.
///
/// It serves the endpoints XPath uses (apps, builds, App Store versions,
/// review submissions, phased releases, build uploads) from state held in
/// memory, in JSON:API shape, and checks the bearer token like Apple does.
/// Tests fill the state with the `add*` methods, make it misbehave with
/// [failNext] and [rateLimitNext], decide how uploads end with
/// [uploadOutcomes], and read what it received from [requests].
///
/// The parts of a build upload go to `/upload/<file>/<part>` on the same
/// address, which takes no token, as Apple's upload hosts do.
class FakeAscServer {
  new _(this._server, this._verifier, this._now, this._quota) {
    _server.listen(_handle);
  }

  /// Starts a server that accepts tokens of [keys] (the test key by default)
  /// and checks their expiry against [now] (the system clock by default).
  /// [hourlyLimit] is the quota reported in `X-Rate-Limit`.
  static Future<FakeAscServer> start({
    Iterable<FakeAscKey> keys = const [fakeAscTestKey],
    DateTime Function()? now,
    int hourlyLimit = 3500,
  }) async {
    final clock = now ?? () => DateTime.now().toUtc();
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    return FakeAscServer._(
      server,
      AscTokenVerifier(keys: keys, now: clock),
      clock,
      hourlyLimit,
    );
  }

  final HttpServer _server;
  final AscTokenVerifier _verifier;
  final DateTime Function() _now;
  final int _quota;
  var _used = 0;
  var _ids = 0;
  final _failures = <_Failure>[];
  var _rateLimited = 0;
  int? _retryAfter;

  /// The apps, by id.
  final apps = <String, FakeAscApp>{};

  /// The builds.
  final builds = <FakeAscBuild>[];

  /// The App Store versions.
  final versions = <FakeAscVersion>[];

  /// The review submissions, by id.
  final submissions = <String, FakeAscSubmission>{};

  /// The phased releases, by id.
  final phasedReleases = <String, FakeAscPhasedRelease>{};

  /// The TestFlight groups, by id.
  final betaGroups = <String, FakeAscBetaGroup>{};

  /// Apple's beta review of each build: `WAITING_FOR_REVIEW`, ...
  final betaReviews = <String, String>{};

  /// How often a `PROCESSING` build shows in the build list before Apple
  /// finishes it (`VALID`); `null` keeps it processing.
  int? buildReadsBeforeValid;

  /// The iTunes lookup entries, by `bundleId country`.
  final itunes = <String, FakeItunesEntry>{};

  /// The build uploads, by id.
  final buildUploads = <String, FakeAscBuildUpload>{};

  /// The files of the build uploads, by id.
  final uploadFiles = <String, FakeAscUploadFile>{};

  /// How the next build uploads end, oldest first; once it is empty every
  /// upload completes.
  final uploadOutcomes = <FakeAscUploadOutcome>[];

  /// The size of each part of an upload but the last.
  int uploadPartSize = 5 * 1024 * 1024;

  /// How often a build upload is read while it processes before it ends: the
  /// first read is the one right after its file is marked uploaded.
  int uploadPollsBeforeDone = 2;

  /// The certificates of the team, by id.
  final certificates = <String, FakeAscCertificate>{};

  /// The registered bundle ids: resource id by identifier.
  final bundleIds = <String, String>{};

  /// The provisioning profiles, by id.
  final profiles = <String, FakeAscProfile>{};

  /// Every request received, oldest first.
  final requests = <FakeAscRequest>[];

  /// The address to point the client at.
  Uri get baseUrl => Uri(scheme: 'http', host: 'localhost', port: _server.port);

  /// Stops the server.
  Future<void> close() => _server.close(force: true);

  /// Adds an app.
  FakeAscApp addApp(String bundleId, {String? id, String name = 'App'}) {
    final app = FakeAscApp(
      id: id ?? '${1000000000 + ++_ids}',
      bundleId: bundleId,
      name: name,
    );
    return apps[app.id] = app;
  }

  /// Adds a build of [appId].
  FakeAscBuild addBuild(
    String appId, {
    required String buildNumber,
    required String version,
    String processingState = 'VALID',
    DateTime? uploadedDate,
    bool expired = false,
  }) {
    final build = FakeAscBuild(
      id: 'build-${++_ids}',
      appId: appId,
      buildNumber: buildNumber,
      shortVersion: version,
      processingState: processingState,
      uploadedDate: uploadedDate ?? DateTime.utc(2026, 10, 1, 0, 0, _ids),
      expired: expired,
    );
    builds.add(build);
    return build;
  }

  /// Adds an App Store version of [appId].
  FakeAscVersion addVersion(
    String appId,
    String versionString, {
    String appVersionState = 'PREPARE_FOR_SUBMISSION',
    DateTime? createdDate,
    String platform = 'IOS',
  }) {
    final version = FakeAscVersion(
      id: 'version-${++_ids}',
      appId: appId,
      versionString: versionString,
      appVersionState: appVersionState,
      createdDate: createdDate ?? DateTime.utc(2026, 9, 1, 0, 0, _ids),
      platform: platform,
    );
    versions.add(version);
    return version;
  }

  /// Adds a TestFlight group to [appId].
  FakeAscBetaGroup addBetaGroup(
    String appId,
    String name, {
    bool isInternal = false,
  }) {
    final group = FakeAscBetaGroup(
      id: 'group-${++_ids}',
      appId: appId,
      name: name,
      isInternal: isInternal,
    );
    return betaGroups[group.id] = group;
  }

  /// Adds a phased release to the version [versionId].
  FakeAscPhasedRelease addPhasedRelease(
    String versionId, {
    String state = 'INACTIVE',
    int? currentDayNumber,
  }) {
    final release = FakeAscPhasedRelease(
      id: 'phased-${++_ids}',
      versionId: versionId,
      state: state,
      currentDayNumber: currentDayNumber,
    );
    return phasedReleases[release.id] = release;
  }

  /// Makes the iTunes lookup know [bundleId] in the storefront [country].
  void addItunes(
    String bundleId, {
    required String version,
    String country = 'us',
    String? trackId,
  }) => itunes['$bundleId $country'] = FakeItunesEntry(
    bundleId: bundleId,
    trackId: trackId ?? '1000000001',
    version: version,
  );

  /// Makes the next request whose path starts with [pathPrefix] (any request
  /// by default) fail with [status].
  void failNext(
    int status, {
    String code = 'UNEXPECTED_ERROR',
    String title = 'An error occurred.',
    String? detail,
    String pathPrefix = '',
  }) => _failures.add(
    _Failure(pathPrefix, status, code: code, title: title, detail: detail),
  );

  /// Makes the next [count] requests answer 429, with `Retry-After`
  /// [retryAfterSeconds] if given.
  void rateLimitNext(int count, {int? retryAfterSeconds}) {
    _rateLimited = count;
    _retryAfter = retryAfterSeconds;
  }

  Future<void> _handle(HttpRequest request) async {
    final bytes = await request.fold(
      <int>[],
      (all, chunk) => all..addAll(chunk),
    );
    final uri = request.uri;
    final isLookup = uri.path == '/lookup';
    final isPart = uri.path.startsWith('/upload/');
    final text = isPart ? '' : utf8.decode(bytes);
    final Object? body = isPart
        ? bytes
        : text.isEmpty
        ? null
        : jsonDecode(text);
    final authorization = request.headers.value(
      HttpHeaders.authorizationHeader,
    );
    final token = authorization?.replaceFirst(RegExp('^Bearer '), '');
    final problem = isLookup || isPart ? null : _verifier.problem(token);
    requests.add(
      FakeAscRequest(
        method: request.method,
        uri: uri,
        body: body,
        tokenProblem: problem,
        authorization: authorization,
        contentType: request.headers.contentType?.mimeType,
      ),
    );

    final response = request.response;
    try {
      if (isLookup) {
        _send(response, 200, _lookup(uri));
        return;
      }
      if (isPart) {
        _takeFailure(uri);
        _send(response, 200, _receivePart(request.method, uri, bytes));
        return;
      }
      if (problem != null) {
        throw _AscError(
          401,
          'NOT_AUTHORIZED',
          'Authentication credentials '
              'are missing or invalid.',
          problem,
        );
      }
      if (_rateLimited > 0) {
        _rateLimited--;
        if (_retryAfter != null) {
          response.headers.set(HttpHeaders.retryAfterHeader, '$_retryAfter');
        }
        throw const _AscError(
          429,
          'RATE_LIMIT_EXCEEDED',
          'Rate limit exceeded.',
          'The rate limit for this key was exceeded.',
        );
      }
      _takeFailure(uri);
      _used++;
      response.headers.set(
        'X-Rate-Limit',
        'user-hour-lim:$_quota;user-hour-rem:${_quota - _used};',
      );
      final (status, json) = _route(request.method, uri, body);
      _send(response, status, json);
    } on _AscError catch (error) {
      _send(response, error.status, {
        'errors': [
          {
            'status': '${error.status}',
            'code': error.code,
            'title': error.title,
            'detail': ?error.detail,
          },
        ],
      });
    }
  }

  /// Throws the failure [failNext] set for [uri], once.
  void _takeFailure(Uri uri) {
    final failure = _failures
        .where((failure) => uri.path.startsWith(failure.pathPrefix))
        .firstOrNull;
    if (failure == null) return;
    _failures.remove(failure);
    throw _AscError(
      failure.status,
      failure.code,
      failure.title,
      failure.detail,
    );
  }

  void _send(HttpResponse response, int status, Object? body) {
    response
      ..statusCode = status
      ..headers.contentType = ContentType('application', 'json');
    if (body != null) response.write(jsonEncode(body));
    unawaited(response.close());
  }

  Map<String, Object?> _lookup(Uri uri) {
    final entry =
        itunes['${uri.queryParameters['bundleId']} '
            '${uri.queryParameters['country']}'];
    return {
      'resultCount': entry == null ? 0 : 1,
      'results': [
        if (entry != null)
          {
            'bundleId': entry.bundleId,
            'trackId': int.parse(entry.trackId),
            'version': entry.version,
            'currentVersionReleaseDate': entry.releaseDate,
          },
      ],
    };
  }

  (int, Object?) _route(String method, Uri uri, Object? body) {
    final path = uri.pathSegments;
    if (path.length < 2 || path.first != 'v1') throw _notFound(uri);
    final rest = path.sublist(1);
    final query = uri.queryParameters;
    switch ((method, rest)) {
      case ('GET', ['apps']):
        final bundleId = query['filter[bundleId]'];
        return _ok(uri, [
          for (final app in apps.values)
            if (bundleId == null || app.bundleId == bundleId) _app(app),
        ]);
      case ('GET', ['builds']):
        return _builds(uri);
      case ('GET', ['apps', final id, 'appStoreVersions']):
        _app404(id);
        final platform = query['filter[platform]'];
        final matching = [
          for (final version in versions)
            if (version.appId == id &&
                (platform == null || version.platform == platform))
              version,
        ]..sort((a, b) => b.createdDate.compareTo(a.createdDate));
        return _ok(uri, [for (final version in matching) _version(version)]);
      case ('GET', ['apps', final id, 'reviewSubmissions']):
        _app404(id);
        final matching = [
          for (final submission in submissions.values.toList().reversed)
            if (submission.appId == id) _submission(submission),
        ];
        return _ok(uri, matching);
      case ('POST', ['reviewSubmissions']):
        return _createSubmission(body);
      case ('GET', ['reviewSubmissions', final id]):
        return (200, {'data': _submission(_submission404(id))});
      case ('PATCH', ['reviewSubmissions', final id]):
        return _submit(id, body);
      case ('POST', ['reviewSubmissionItems']):
        return _addItem(body);
      case (
        'GET',
        ['appStoreVersions', final id, 'appStoreVersionPhasedRelease'],
      ):
        if (versions.every((version) => version.id != id)) {
          throw _AscError(404, 'NOT_FOUND', 'Not found.', 'No version $id.');
        }
        final release = phasedReleases.values
            .where((release) => release.versionId == id)
            .firstOrNull;
        if (release == null) {
          throw const _AscError(
            404,
            'NOT_FOUND',
            'The specified resource does not exist.',
            'The version has no phased release.',
          );
        }
        return (200, {'data': _phased(release)});
      case ('PATCH', ['appStoreVersionPhasedReleases', final id]):
        return _updatePhased(id, body);
      case ('POST', ['appStoreVersionPhasedReleases']):
        final versionId = _relationship(_data(body), 'appStoreVersion');
        _version404(versionId);
        if (phasedReleases.values.any((r) => r.versionId == versionId)) {
          throw const _AscError(
            409,
            'ENTITY_ERROR',
            'The version has a phased release.',
          );
        }
        return (201, {'data': _phased(addPhasedRelease(versionId))});
      case ('DELETE', ['appStoreVersionPhasedReleases', final id]):
        if (phasedReleases.remove(id) == null) {
          throw _AscError(404, 'NOT_FOUND', 'Not found.', 'No phased $id.');
        }
        return (204, null);
      case ('POST', ['appStoreVersions']):
        return _createVersion(body);
      case ('PATCH', ['appStoreVersions', final id]):
        final version = _version404(id);
        final attributes = _data(body)['attributes'] as Map<String, dynamic>?;
        if (attributes?['releaseType'] case final String type) {
          version.releaseType = type;
        }
        return (200, {'data': _version(version)});
      case ('GET', ['appStoreVersions', final id, 'relationships', 'build']):
        final buildId = _version404(id).buildId;
        return (
          200,
          {
            'data': buildId == null ? null : {'type': 'builds', 'id': buildId},
          },
        );
      case ('PATCH', ['appStoreVersions', final id, 'relationships', 'build']):
        final version = _version404(id);
        final build = _usableBuild(_relationshipOf(body));
        version.buildId = build.id;
        return (204, null);
      case (
        'GET',
        ['appStoreVersions', final id, 'appStoreVersionLocalizations'],
      ):
        final version = _version404(id);
        return _ok(uri, [
          for (final MapEntry(key: locale, value: text)
              in version.whatsNew.entries)
            {
              'type': 'appStoreVersionLocalizations',
              'id': '${version.id}~$locale',
              'attributes': {'locale': locale, 'whatsNew': text},
            },
        ]);
      case ('PATCH', ['appStoreVersionLocalizations', final id]):
        final [versionId, locale] = id.split('~');
        _version404(versionId).whatsNew[locale] = _attribute(body, 'whatsNew');
        return (200, {'data': <String, Object?>{}});
      case ('POST', ['appStoreVersionLocalizations']):
        final data = _data(body);
        final version = _version404(_relationship(data, 'appStoreVersion'));
        version.whatsNew[_attribute(body, 'locale')] = _attribute(
          body,
          'whatsNew',
        );
        return (201, {'data': <String, Object?>{}});
      case ('GET', ['apps', final id, 'betaGroups']):
        _app404(id);
        return _ok(uri, [
          for (final group in betaGroups.values)
            if (group.appId == id)
              {
                'type': 'betaGroups',
                'id': group.id,
                'attributes': {
                  'name': group.name,
                  'isInternalGroup': group.isInternal,
                },
              },
        ]);
      case ('GET', ['betaGroups', final id, 'relationships', 'builds']):
        return _ok(uri, [
          for (final buildId in _group404(id).buildIds)
            {'type': 'builds', 'id': buildId},
        ]);
      case ('POST', ['betaGroups', final id, 'relationships', 'builds']):
        final group = _group404(id);
        final data = (body as Map<String, dynamic>?)?['data'];
        for (final item in data is List<dynamic> ? data : const <Object?>[]) {
          if (item case {'id': final String buildId}) {
            group.buildIds.add(_usableBuild(buildId).id);
          }
        }
        return (204, null);
      case ('GET', ['builds', final id, 'betaAppReviewSubmission']):
        _build404(id);
        final state = betaReviews[id];
        return (
          200,
          {
            'data': state == null
                ? null
                : {
                    'type': 'betaAppReviewSubmissions',
                    'id': 'beta-$id',
                    'attributes': {'betaReviewState': state},
                  },
          },
        );
      case ('POST', ['betaAppReviewSubmissions']):
        final build = _usableBuild(_relationship(_data(body), 'build'));
        if (betaReviews.containsKey(build.id)) {
          throw const _AscError(
            409,
            'ENTITY_ERROR',
            'The build was submitted already.',
          );
        }
        betaReviews[build.id] = 'WAITING_FOR_REVIEW';
        return (
          201,
          {
            'data': {
              'type': 'betaAppReviewSubmissions',
              'id': 'beta-${build.id}',
              'attributes': {'betaReviewState': 'WAITING_FOR_REVIEW'},
            },
          },
        );
      case ('GET', ['builds', final id, 'betaBuildLocalizations']):
        final build = _build404(id);
        return _ok(uri, [
          for (final MapEntry(key: locale, value: text)
              in build.whatToTest.entries)
            {
              'type': 'betaBuildLocalizations',
              'id': '${build.id}~$locale',
              'attributes': {'locale': locale, 'whatsNew': text},
            },
        ]);
      case ('PATCH', ['betaBuildLocalizations', final id]):
        final [buildId, locale] = id.split('~');
        _build404(buildId).whatToTest[locale] = _attribute(body, 'whatsNew');
        return (200, {'data': <String, Object?>{}});
      case ('POST', ['betaBuildLocalizations']):
        final build = _build404(_relationship(_data(body), 'build'));
        build.whatToTest[_attribute(body, 'locale')] = _attribute(
          body,
          'whatsNew',
        );
        return (201, {'data': <String, Object?>{}});
      case ('POST', ['buildUploads']):
        return _createUpload(body);
      case ('GET', ['buildUploads', final id]):
        return (200, {'data': _upload(_readUpload(id))});
      case ('POST', ['buildUploadFiles']):
        return _createFile(body);
      case ('PATCH', ['buildUploadFiles', final id]):
        return _commitFile(id, body);
      case ('GET', ['certificates']):
        final type = query['filter[certificateType]'];
        return _ok(uri, [
          for (final certificate in certificates.values)
            if (type == null || certificate.certificateType == type)
              _certificate(certificate),
        ]);
      case ('POST', ['certificates']):
        return _createCertificate(body);
      case ('GET', ['bundleIds']):
        final identifier = query['filter[identifier]'];
        return _ok(uri, [
          for (final MapEntry(key: name, value: id) in bundleIds.entries)
            if (identifier == null || name.startsWith(identifier))
              {
                'type': 'bundleIds',
                'id': id,
                'attributes': {'identifier': name, 'platform': 'IOS'},
              },
        ]);
      case ('GET', ['profiles']):
        return _ok(uri, [
          for (final profile in profiles.values)
            if ((query['filter[name]'] ?? profile.name) == profile.name &&
                (query['filter[profileType]'] ?? profile.profileType) ==
                    profile.profileType &&
                (query['filter[profileState]'] ?? profile.state) ==
                    profile.state)
              _profile(profile),
        ]);
      case ('POST', ['profiles']):
        return _createProfile(body);
      case ('DELETE', ['profiles', final id]):
        if (profiles.remove(id) == null) {
          throw _AscError(404, 'NOT_FOUND', 'Not found.', 'No profile $id.');
        }
        return (204, null);
      case ('DELETE', ['certificates', final id]):
        if (certificates.remove(id) == null) {
          throw _AscError(
            404,
            'NOT_FOUND',
            'Not found.',
            'No certificate $id.',
          );
        }
        return (204, null);
    }
    throw _notFound(uri);
  }

  (int, Object?) _ok(
    Uri uri,
    List<Map<String, Object?>> data, {
    List<Object?>? included,
  }) {
    final query = uri.queryParameters;
    final limit = (int.tryParse(query['limit'] ?? '') ?? 50).clamp(1, 200);
    final start = int.tryParse(query['cursor'] ?? '') ?? 0;
    final end = (start + limit).clamp(0, data.length);
    final next = end < data.length
        ? uri.replace(
            scheme: baseUrl.scheme,
            host: baseUrl.host,
            port: baseUrl.port,
            queryParameters: {...query, 'cursor': '$end'},
          )
        : null;
    return (
      200,
      {
        'data': data.sublist(start.clamp(0, data.length), end),
        'included': ?included,
        'links': {'self': '$uri', 'next': ?next?.toString()},
        'meta': {
          'paging': {'total': data.length, 'limit': limit},
        },
      },
    );
  }

  (int, Object?) _builds(Uri uri) {
    final query = uri.queryParameters;
    final matching = [
      for (final build in builds)
        if ((query['filter[app]'] == null ||
                build.appId == query['filter[app]']) &&
            (query['filter[version]'] == null ||
                build.buildNumber == query['filter[version]']) &&
            (query['filter[preReleaseVersion.version]'] == null ||
                build.shortVersion ==
                    query['filter[preReleaseVersion.version]']) &&
            (query['filter[processingState]'] == null ||
                build.processingState == query['filter[processingState]']))
          build,
    ]..sort((a, b) => b.uploadedDate.compareTo(a.uploadedDate));
    final readsBeforeValid = buildReadsBeforeValid;
    if (readsBeforeValid != null) {
      for (final build in matching) {
        if (build.processingState == 'PROCESSING' &&
            ++build.processingReads > readsBeforeValid) {
          build.processingState = 'VALID';
        }
      }
    }
    final withTrain = (query['include'] ?? '').contains('preReleaseVersion');
    return _ok(
      uri,
      [for (final build in matching) _build(build)],
      included: withTrain
          ? [
              for (final train in {
                for (final build in matching)
                  _trainId(build): build.shortVersion,
              }.entries)
                {
                  'type': 'preReleaseVersions',
                  'id': train.key,
                  'attributes': {'version': train.value, 'platform': 'IOS'},
                },
            ]
          : null,
    );
  }

  (int, Object?) _createSubmission(Object? body) {
    final data = _data(body);
    final appId = _relationship(data, 'app');
    _app404(appId);
    final submission = FakeAscSubmission(
      id: 'submission-${++_ids}',
      appId: appId,
      platform:
          (data['attributes'] as Map<String, dynamic>?)?['platform']
              as String? ??
          'IOS',
    );
    submissions[submission.id] = submission;
    return (201, {'data': _submission(submission)});
  }

  (int, Object?) _createVersion(Object? body) {
    final data = _data(body);
    final appId = _relationship(data, 'app');
    _app404(appId);
    const done = {
      'READY_FOR_DISTRIBUTION',
      'REPLACED_WITH_NEW_VERSION',
      'REMOVED_FROM_SALE',
      'DEVELOPER_REMOVED_FROM_SALE',
    };
    if (versions.any(
      (v) => v.appId == appId && !done.contains(v.appVersionState),
    )) {
      throw const _AscError(
        409,
        'ENTITY_ERROR',
        'You cannot create a new version of the App in the current state.',
      );
    }
    final version = addVersion(
      appId,
      _attribute(body, 'versionString'),
      createdDate: _now(),
    );
    return (201, {'data': _version(version)});
  }

  /// The build [id], if Apple would let it go to testers or review: it is
  /// processed and its export compliance is answered.
  FakeAscBuild _usableBuild(String id) {
    final build = _build404(id);
    if (build.processingState != 'VALID') {
      throw _AscError(
        409,
        'ENTITY_ERROR',
        'The build is not processed.',
        'Build $id is ${build.processingState}.',
      );
    }
    if (build.usesNonExemptEncryption == null) {
      throw const _AscError(
        409,
        'ENTITY_ERROR',
        'The build is missing export compliance.',
      );
    }
    return build;
  }

  FakeAscVersion _version404(String id) =>
      versions.where((version) => version.id == id).firstOrNull ??
      (throw _AscError(404, 'NOT_FOUND', 'Not found.', 'No version $id.'));

  FakeAscBuild _build404(String id) =>
      builds.where((build) => build.id == id).firstOrNull ??
      (throw _AscError(404, 'NOT_FOUND', 'Not found.', 'No build $id.'));

  FakeAscBetaGroup _group404(String id) =>
      betaGroups[id] ??
      (throw _AscError(404, 'NOT_FOUND', 'Not found.', 'No group $id.'));

  /// The id of the one resource a relationship body links to.
  String _relationshipOf(Object? body) {
    final id = _data(body)['id'];
    if (id is String) return id;
    throw const _AscError(400, 'PARAMETER_ERROR.INVALID', 'No id.');
  }

  /// The string attribute [name] of the body's data.
  String _attribute(Object? body, String name) {
    final value = (_data(body)['attributes'] as Map<String, dynamic>?)?[name];
    if (value is String) return value;
    throw _AscError(
      409,
      'ENTITY_ERROR.ATTRIBUTE.REQUIRED',
      'A required attribute is missing.',
      'The attribute $name is required.',
    );
  }

  (int, Object?) _addItem(Object? body) {
    final data = _data(body);
    final submission = _submission404(_relationship(data, 'reviewSubmission'));
    final versionId = _relationship(data, 'appStoreVersion');
    if (versions.every((version) => version.id != versionId)) {
      throw _AscError(404, 'NOT_FOUND', 'Not found.', 'No version $versionId.');
    }
    submission.versionIds.add(versionId);
    return (
      201,
      {
        'data': {'type': 'reviewSubmissionItems', 'id': 'item-${++_ids}'},
      },
    );
  }

  (int, Object?) _submit(String id, Object? body) {
    final submission = _submission404(id);
    final attributes = _data(body)['attributes'] as Map<String, dynamic>?;
    if (attributes?['submitted'] == true) {
      if (submission.versionIds.isEmpty) {
        throw const _AscError(
          409,
          'ENTITY_ERROR',
          'The submission has no items.',
          'Add the app store version to the submission first.',
        );
      }
      for (final version in versions) {
        if (submission.versionIds.contains(version.id) &&
            version.buildId == null) {
          throw const _AscError(
            409,
            'ENTITY_ERROR',
            'The version has no build.',
            'Choose a build for the app store version first.',
          );
        }
      }
      submission
        ..state = 'WAITING_FOR_REVIEW'
        ..submittedDate = _now();
      for (final version in versions) {
        if (submission.versionIds.contains(version.id)) {
          version.appVersionState = 'WAITING_FOR_REVIEW';
        }
      }
    }
    return (200, {'data': _submission(submission)});
  }

  (int, Object?) _updatePhased(String id, Object? body) {
    final release = phasedReleases[id];
    if (release == null) {
      throw _AscError(404, 'NOT_FOUND', 'Not found.', 'No phased release $id.');
    }
    final state =
        (_data(body)['attributes']
            as Map<String, dynamic>?)?['phasedReleaseState'];
    if (!const {'INACTIVE', 'ACTIVE', 'PAUSED', 'COMPLETE'}.contains(state)) {
      throw _AscError(
        422,
        'ENTITY_ERROR.ATTRIBUTE.INVALID',
        'An attribute value is invalid.',
        'phasedReleaseState $state is not valid.',
      );
    }
    release.state = state! as String;
    return (200, {'data': _phased(release)});
  }

  Map<String, Object?> _certificate(FakeAscCertificate certificate) => {
    'type': 'certificates',
    'id': certificate.id,
    'attributes': {
      'serialNumber': certificate.serialNumber,
      'certificateType': certificate.certificateType,
      'name': certificate.name,
      'displayName': certificate.name,
      'expirationDate': certificate.expirationDate.toIso8601String(),
      'certificateContent': base64.encode(certificate.content),
    },
  };

  Map<String, Object?> _profile(FakeAscProfile profile) => {
    'type': 'profiles',
    'id': profile.id,
    'attributes': {
      'name': profile.name,
      'profileType': profile.profileType,
      'profileState': profile.state,
      'expirationDate': profile.expirationDate.toIso8601String(),
      'profileContent': base64.encode(profile.content),
    },
  };

  (int, Object?) _createCertificate(Object? body) {
    final attributes = _data(body)['attributes'] as Map<String, dynamic>?;
    final type = attributes?['certificateType'];
    final csr = attributes?['csrContent'];
    if (type is! String ||
        csr is! String ||
        !csr.contains('-----BEGIN CERTIFICATE REQUEST-----')) {
      throw const _AscError(
        409,
        'ENTITY_ERROR.ATTRIBUTE.INVALID',
        'An attribute value is invalid.',
        'certificateType and a PEM csrContent are required.',
      );
    }
    final certificate = FakeAscCertificate(
      id: 'certificate-${++_ids}',
      serialNumber: fakeDistributionSerial,
      certificateType: type,
      content: base64.decode(fakeDistributionCertificate),
      csr: csr,
    );
    certificates[certificate.id] = certificate;
    return (201, {'data': _certificate(certificate)});
  }

  (int, Object?) _createProfile(Object? body) {
    final data = _data(body);
    final attributes = data['attributes'] as Map<String, dynamic>?;
    final name = attributes?['name'];
    final type = attributes?['profileType'];
    if (name is! String || type is! String) {
      throw const _AscError(
        409,
        'ENTITY_ERROR.ATTRIBUTE.REQUIRED',
        'A required attribute is missing.',
        'name and profileType are required.',
      );
    }
    if (profiles.values.any((profile) => profile.name == name)) {
      throw _AscError(
        409,
        'ENTITY_ERROR.ATTRIBUTE.INVALID',
        'An attribute value is invalid.',
        'There is already a profile named $name.',
      );
    }
    final bundleIdId = _relationship(data, 'bundleId');
    if (!bundleIds.containsValue(bundleIdId)) {
      throw _AscError(
        404,
        'NOT_FOUND',
        'Not found.',
        'No bundle id $bundleIdId.',
      );
    }
    final relationships = data['relationships'] as Map<String, dynamic>;
    final certificateIds = [
      for (final item
          in (relationships['certificates'] as Map<String, dynamic>)['data']
              as List<dynamic>)
        (item as Map<String, dynamic>)['id'] as String,
    ];
    for (final id in certificateIds) {
      if (!certificates.containsKey(id)) {
        throw _AscError(404, 'NOT_FOUND', 'Not found.', 'No certificate $id.');
      }
    }
    final profile = FakeAscProfile(
      id: 'profile-${++_ids}',
      name: name,
      profileType: type,
      bundleIdId: bundleIdId,
      certificateIds: certificateIds,
      expirationDate: _now().add(const Duration(days: 365)),
    );
    profiles[profile.id] = profile;
    return (201, {'data': _profile(profile)});
  }

  (int, Object?) _createUpload(Object? body) {
    final data = _data(body);
    final appId = _relationship(data, 'app');
    _app404(appId);
    final attributes = data['attributes'] as Map<String, dynamic>?;
    final version = attributes?['cfBundleShortVersionString'];
    final buildNumber = attributes?['cfBundleVersion'];
    if (version is! String || buildNumber is! String) {
      throw const _AscError(
        409,
        'ENTITY_ERROR.ATTRIBUTE.REQUIRED',
        'A required attribute is missing.',
        'cfBundleShortVersionString and cfBundleVersion are required.',
      );
    }
    if (builds.any(
      (build) => build.appId == appId && build.buildNumber == buildNumber,
    )) {
      throw _AscError(
        409,
        'ENTITY_ERROR.ATTRIBUTE.INVALID.DUPLICATE',
        'The build number was used already.',
        'The bundle version $buildNumber must be higher than the previously '
            'uploaded version (90189).',
      );
    }
    final upload = FakeAscBuildUpload(
      id: 'upload-${++_ids}',
      appId: appId,
      version: version,
      buildNumber: buildNumber,
      outcome: uploadOutcomes.isEmpty
          ? const FakeAscUploadOutcome.complete()
          : uploadOutcomes.removeAt(0),
    );
    buildUploads[upload.id] = upload;
    return (201, {'data': _upload(upload)});
  }

  /// The upload [id], moved on by one read while it processes.
  FakeAscBuildUpload _readUpload(String id) {
    final upload = _upload404(id);
    if (upload.state != 'PROCESSING' || upload.outcome.stalls) return upload;
    if (++upload.polls < uploadPollsBeforeDone) return upload;
    if (upload.outcome.errors.isNotEmpty) {
      upload.state = 'FAILED';
    } else {
      upload
        ..state = 'COMPLETE'
        ..build = addBuild(
          upload.appId,
          buildNumber: upload.buildNumber,
          version: upload.version,
          processingState: 'PROCESSING',
        );
    }
    return upload;
  }

  (int, Object?) _createFile(Object? body) {
    final data = _data(body);
    final upload = _upload404(_relationship(data, 'buildUpload'));
    if (upload.file != null) {
      throw const _AscError(
        409,
        'ENTITY_ERROR',
        'The build upload has a file already.',
      );
    }
    final attributes = data['attributes'] as Map<String, dynamic>?;
    final fileName = attributes?['fileName'];
    final fileSize = attributes?['fileSize'];
    if (fileName is! String ||
        fileSize is! int ||
        attributes?['uti'] != 'com.apple.ipa' ||
        attributes?['assetType'] != 'ASSET') {
      throw const _AscError(
        409,
        'ENTITY_ERROR.ATTRIBUTE.INVALID',
        'An attribute value is invalid.',
        'fileName, fileSize, uti com.apple.ipa and assetType ASSET are '
            'required.',
      );
    }
    final file = FakeAscUploadFile(
      id: 'file-${++_ids}',
      uploadId: upload.id,
      fileName: fileName,
      fileSize: fileSize,
      partSize: uploadPartSize,
    );
    upload.file = uploadFiles[file.id] = file;
    return (201, {'data': _file(file)});
  }

  Object? _receivePart(String method, Uri uri, List<int> bytes) {
    final path = uri.pathSegments;
    final file = path.length == 3 ? uploadFiles[path[1]] : null;
    final part = path.length == 3 ? int.tryParse(path[2]) : null;
    if (method != 'PUT' ||
        file == null ||
        part == null ||
        part < 0 ||
        part >= file.partCount) {
      throw _notFound(uri);
    }
    final length = _partLength(file, part);
    if (bytes.length != length) {
      throw _AscError(
        400,
        'PARAMETER_ERROR.INVALID',
        'The part has the wrong size.',
        'Part $part has ${bytes.length} bytes, not $length.',
      );
    }
    file.parts[part] = bytes;
    return null;
  }

  (int, Object?) _commitFile(String id, Object? body) {
    final file =
        uploadFiles[id] ??
        (throw _AscError(404, 'NOT_FOUND', 'Not found.', 'No file $id.'));
    final attributes = _data(body)['attributes'] as Map<String, dynamic>?;
    final bytes = file.bytes;
    if (attributes?['uploaded'] != true || bytes == null) {
      throw const _AscError(
        409,
        'ENTITY_ERROR',
        'The file is not uploaded.',
        'Send every part, then set uploaded to true.',
      );
    }
    final checksums = attributes?['sourceFileChecksums'];
    final sent = checksums is Map<String, dynamic> ? checksums['file'] : null;
    final checksum = sent is Map<String, dynamic> ? sent['hash'] : null;
    final md5 = [
      for (final byte in MD5Digest().process(Uint8List.fromList(bytes)))
        byte.toRadixString(16).padLeft(2, '0'),
    ].join();
    if (checksum != md5) {
      throw const _AscError(
        409,
        'ENTITY_ERROR.ATTRIBUTE.INVALID',
        'The checksum does not match.',
        'sourceFileChecksums must hold the MD5 of the parts.',
      );
    }
    file.uploaded = true;
    buildUploads[file.uploadId]!.state = 'PROCESSING';
    return (200, {'data': _file(file)});
  }

  int _partLength(FakeAscUploadFile file, int part) {
    final start = part * file.partSize;
    final end = start + file.partSize;
    return (end > file.fileSize ? file.fileSize : end) - start;
  }

  Map<String, dynamic> _data(Object? body) {
    final data = body is Map<String, dynamic> ? body['data'] : null;
    if (data is! Map<String, dynamic>) {
      throw const _AscError(
        400,
        'PARAMETER_ERROR.INVALID',
        'The request body is invalid.',
        'There is no data object.',
      );
    }
    return data;
  }

  String _relationship(Map<String, dynamic> data, String name) {
    final relationships = data['relationships'] as Map<String, dynamic>?;
    final related = (relationships?[name] as Map<String, dynamic>?)?['data'];
    final id = related is Map<String, dynamic> ? related['id'] : null;
    if (id is! String) {
      throw _AscError(
        409,
        'ENTITY_ERROR.RELATIONSHIP.REQUIRED',
        'A required relationship is missing.',
        'The relationship $name is required.',
      );
    }
    return id;
  }

  void _app404(String id) {
    if (!apps.containsKey(id)) {
      throw _AscError(404, 'NOT_FOUND', 'Not found.', 'No app $id.');
    }
  }

  FakeAscBuildUpload _upload404(String id) =>
      buildUploads[id] ??
      (throw _AscError(404, 'NOT_FOUND', 'Not found.', 'No upload $id.'));

  FakeAscSubmission _submission404(String id) =>
      submissions[id] ??
      (throw _AscError(404, 'NOT_FOUND', 'Not found.', 'No submission $id.'));

  _AscError _notFound(Uri uri) => _AscError(
    404,
    'NOT_FOUND',
    'The specified resource does not exist.',
    'There is nothing at ${uri.path}.',
  );

  String _trainId(FakeAscBuild build) =>
      'train-${build.appId}-${build.shortVersion}';

  Map<String, Object?> _app(FakeAscApp app) => {
    'type': 'apps',
    'id': app.id,
    'attributes': {'name': app.name, 'bundleId': app.bundleId},
  };

  Map<String, Object?> _build(FakeAscBuild build) => {
    'type': 'builds',
    'id': build.id,
    'attributes': {
      'version': build.buildNumber,
      'uploadedDate': build.uploadedDate.toIso8601String(),
      'processingState': build.processingState,
      'expired': build.expired,
      'usesNonExemptEncryption': build.usesNonExemptEncryption,
    },
    'relationships': {
      'preReleaseVersion': {
        'data': {'type': 'preReleaseVersions', 'id': _trainId(build)},
      },
    },
  };

  Map<String, Object?> _version(FakeAscVersion version) => {
    'type': 'appStoreVersions',
    'id': version.id,
    'attributes': {
      'platform': version.platform,
      'versionString': version.versionString,
      // The deprecated field comes with a value of its own, to prove that the
      // client reads appVersionState.
      'appStoreState': 'LEGACY_${version.appVersionState}',
      'appVersionState': version.appVersionState,
      'createdDate': version.createdDate.toIso8601String(),
      'releaseType': version.releaseType,
    },
  };

  Map<String, Object?> _submission(FakeAscSubmission submission) => {
    'type': 'reviewSubmissions',
    'id': submission.id,
    'attributes': {
      'platform': submission.platform,
      'state': submission.state,
      'submittedDate': submission.submittedDate?.toIso8601String(),
    },
  };

  Map<String, Object?> _upload(FakeAscBuildUpload upload) {
    List<Map<String, Object?>> issues(List<FakeAscIssue> list) => [
      for (final issue in list)
        {'code': issue.code, 'description': issue.description},
    ];
    final build = upload.build;
    return {
      'type': 'buildUploads',
      'id': upload.id,
      'attributes': {
        'cfBundleShortVersionString': upload.version,
        'cfBundleVersion': upload.buildNumber,
        'platform': 'IOS',
        'state': {
          'state': upload.state,
          'errors': upload.state == 'FAILED'
              ? issues(upload.outcome.errors)
              : const <Object?>[],
          'warnings': upload.state == 'COMPLETE'
              ? issues(upload.outcome.warnings)
              : const <Object?>[],
          'infos': const <Object?>[],
        },
      },
      'relationships': {
        'build': {
          'data': build == null ? null : {'type': 'builds', 'id': build.id},
        },
      },
    };
  }

  Map<String, Object?> _file(FakeAscUploadFile file) => {
    'type': 'buildUploadFiles',
    'id': file.id,
    'attributes': {
      'fileName': file.fileName,
      'fileSize': file.fileSize,
      'uti': 'com.apple.ipa',
      'assetType': 'ASSET',
      'assetDeliveryState': {
        'state': file.uploaded ? 'COMPLETE' : 'AWAITING_UPLOAD',
      },
      'uploadOperations': [
        for (var part = 0; part < file.partCount; part++)
          {
            'method': 'PUT',
            'url': baseUrl.replace(path: '/upload/${file.id}/$part').toString(),
            'offset': part * file.partSize,
            'length': _partLength(file, part),
            'requestHeaders': [
              {'name': 'Content-Type', 'value': 'application/octet-stream'},
            ],
          },
      ],
    },
  };

  Map<String, Object?> _phased(FakeAscPhasedRelease release) => {
    'type': 'appStoreVersionPhasedReleases',
    'id': release.id,
    'attributes': {
      'phasedReleaseState': release.state,
      'currentDayNumber': release.currentDayNumber,
    },
  };
}

class _Failure {
  const new(
    this.pathPrefix,
    this.status, {
    required this.code,
    required this.title,
    required this.detail,
  });

  final String pathPrefix;
  final int status;
  final String code;
  final String title;
  final String? detail;
}

class _AscError implements Exception {
  const new(this.status, this.code, this.title, [this.detail]);

  final int status;
  final String code;
  final String title;
  final String? detail;
}
