import 'dart:async';

import 'package:shelf/shelf.dart';
import 'package:xp_api/xp_api.dart';
import 'package:xpd/src/api/responses.dart';

/// How large a body the engine takes, in bytes.
///
/// Every route reads its whole body before it answers, so without a limit one
/// request could fill the engine's memory. The one exception is a runner's
/// artifact upload, which streams to disk and is limited by [artifact].
class BodyLimits {
  /// The limits; the defaults suit every client of this engine.
  const new({this.body = defaultBody, this.artifact = defaultArtifact});

  /// 1 MiB: far above the largest credential or workflow a client sends.
  static const int defaultBody = 1 << 20;

  /// 4 GiB: above any IPA, AAB or symbols archive seen so far.
  static const int defaultArtifact = 4 << 30;

  /// The largest body of any route but the artifact upload.
  final int body;

  /// The largest artifact a runner may upload.
  final int artifact;

  /// Whether [request] is a runner's artifact upload
  /// (`PUT /runners/jobs/{id}/artifacts/{name}`, under `/api/v1` or not),
  /// the one route [body] does not apply to.
  static bool isArtifactUpload(Request request) =>
      request.method == 'PUT' &&
      _artifactUpload.hasMatch(request.requestedUri.path);

  static final _artifactUpload = RegExp(
    r'^(/api/v1)?/runners/jobs/[^/]+/artifacts/[^/]+$',
  );
}

/// A body grew past its limit while it was read.
class PayloadTooLargeException implements Exception {
  /// Creates the exception for a limit of [limit] bytes.
  const new(this.limit);

  /// The limit, in bytes.
  final int limit;

  /// What the client is told.
  String get message =>
      'The body is larger than the ${_size(limit)} this engine takes.';
}

/// Refuses, with `413 payload_too_large`, a body larger than
/// [BodyLimits.body]: at once when `Content-Length` says so, otherwise as
/// soon as a body without one grows past it (the [PayloadTooLargeException]
/// that reading it then throws becomes the `413` in `errorMiddleware`). A
/// runner's artifact upload is left to its route, which checks
/// [BodyLimits.artifact].
Middleware bodyLimitMiddleware(BodyLimits limits) =>
    (inner) => (request) {
      if (BodyLimits.isArtifactUpload(request)) return inner(request);
      final limit = limits.body;
      final declared = request.contentLength;
      if (declared != null && declared > limit) {
        return tooLarge(limit);
      }
      return inner(
        declared == null
            ? request.change(body: _capped(request.read(), limit))
            : request,
      );
    };

/// The `413` answer for a limit of [limit] bytes.
Response tooLarge(int limit) => errorResponse(
  ApiErrorCode.payloadTooLarge,
  PayloadTooLargeException(limit).message,
);

Stream<List<int>> _capped(Stream<List<int>> body, int limit) async* {
  var read = 0;
  await for (final chunk in body) {
    read += chunk.length;
    if (read > limit) throw PayloadTooLargeException(limit);
    yield chunk;
  }
}

String _size(int bytes) => bytes >= 1 << 30 && bytes % (1 << 30) == 0
    ? '${bytes >> 30} GiB'
    : bytes >= 1 << 20 && bytes % (1 << 20) == 0
    ? '${bytes >> 20} MiB'
    : '$bytes bytes';
