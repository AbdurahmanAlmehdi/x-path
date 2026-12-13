import 'dart:async';
import 'dart:convert';

import 'package:shelf/shelf.dart';
import 'package:test/test.dart';
import 'package:xpd/xpd.dart';

void main() {
  /// The body limit in front of the error middleware and a handler that
  /// reads the whole body, as `buildApiHandler` puts them.
  Handler pipeline(BodyLimits limits) => bodyLimitMiddleware(limits)(
    errorMiddleware()((request) async {
      final body = await request.readAsString();
      return Response.ok('read ${body.length}');
    }),
  );

  Request post(String path, Object body, {Map<String, String>? headers}) =>
      Request(
        'POST',
        Uri.parse('http://127.0.0.1:7480$path'),
        body: body,
        headers: headers,
      );

  Future<Map<String, dynamic>> errorOf(Response response) async =>
      (jsonDecode(await response.readAsString())
              as Map<String, dynamic>)['error']!
          as Map<String, dynamic>;

  group('bodyLimitMiddleware', () {
    const limits = BodyLimits(body: 8);

    test('passes a body within the limit', () async {
      final response = await pipeline(limits)(post('/api/v1/x', '12345678'));

      expect(response.statusCode, 200);
      expect(await response.readAsString(), 'read 8');
    });

    test('answers 413 at once when Content-Length is over the limit', () async {
      final response = await pipeline(limits)(post('/api/v1/x', '123456789'));

      expect(response.statusCode, 413);
      final error = await errorOf(response);
      expect(error['code'], 'payload_too_large');
      expect(
        error['message'],
        'The body is larger than the 8 bytes this '
        'engine takes.',
      );
    });

    test('answers 413 when a body without a length grows past it', () async {
      final chunks = StreamController<List<int>>();
      final response = pipeline(limits)(post('/api/v1/x', chunks.stream));
      chunks
        ..add(utf8.encode('12345'))
        ..add(utf8.encode('67890'));
      unawaited(chunks.close());

      expect((await response).statusCode, 413);
    });

    test('leaves an artifact upload to its route', () async {
      final upload = Request(
        'PUT',
        Uri.parse(
          'http://127.0.0.1:7480/api/v1/runners/jobs/job_1/artifacts/a.apk',
        ),
        body: 'a larger body than eight bytes',
      );

      final response = await pipeline(limits)(upload);

      expect(response.statusCode, 200);
    });
  });

  group('BodyLimits', () {
    test('names the artifact upload under /api/v1 and at the root', () {
      Request request(String method, String path) =>
          Request(method, Uri.parse('http://127.0.0.1:7480$path'));

      expect(
        BodyLimits.isArtifactUpload(
          request('PUT', '/runners/jobs/j/artifacts/a.apk'),
        ),
        isTrue,
      );
      expect(
        BodyLimits.isArtifactUpload(
          request('PUT', '/api/v1/runners/jobs/j/artifacts/a.apk'),
        ),
        isTrue,
      );
      expect(
        BodyLimits.isArtifactUpload(
          request('POST', '/api/v1/runners/jobs/j/artifacts/a.apk'),
        ),
        isFalse,
      );
      expect(
        BodyLimits.isArtifactUpload(request('PUT', '/api/v1/projects/p')),
        isFalse,
      );
    });

    test('defaults to 1 MiB of body and 4 GiB of artifact', () {
      const limits = BodyLimits();

      expect(limits.body, 1 << 20);
      expect(limits.artifact, 4 << 30);
      expect(
        const PayloadTooLargeException(1 << 20).message,
        contains('1 MiB'),
      );
      expect(
        const PayloadTooLargeException(4 << 30).message,
        contains('4 GiB'),
      );
    });
  });
}
