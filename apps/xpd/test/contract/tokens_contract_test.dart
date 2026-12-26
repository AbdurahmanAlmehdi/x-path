@Tags(['contract'])
library;

import 'dart:convert';

import 'package:test/test.dart';
import 'package:xp_api/testing.dart';
import 'package:xp_api/xp_api.dart';
import 'package:xp_engine/xp_engine.dart' show TokenService;

import '../helpers/test_engine.dart';

/// Every response of the token, status and doctor endpoints (U5b) is checked
/// against `openapi.yaml`.
void main() {
  late OpenApiContract contract;
  late TestEngine engine;
  late String mcp;
  late String runner;

  setUpAll(() async => contract = await OpenApiContract.load());
  setUp(() async {
    engine = await TestEngine.start();
    mcp = await engine.tokenOf(DeviceTokenKind.mcp);
    runner = await engine.tokenOf(DeviceTokenKind.runner);
  });
  tearDown(() => engine.close());

  test('request bodies match their schemas', () {
    expect(
      contract.validateSchema('CreateTokenRequest', {
        'name': 'xp',
        'kind': 'cli',
      }),
      isEmpty,
    );
    expect(
      contract.validateSchema('CreateTokenRequest', {
        'name': 'xp',
        'kind': 'app',
      }),
      isNotEmpty,
    );
  });

  test('POST /tokens 201, 400, 401 and 403', () async {
    await contract.expectRequest(
      engine,
      'POST',
      '/tokens',
      201,
      body: {'name': 'xp on MacBook', 'kind': 'cli'},
    );
    await contract.expectRequest(
      engine,
      'POST',
      '/tokens',
      400,
      body: {'name': 'x'},
    );
    await contract.expectRequest(
      engine,
      'POST',
      '/tokens',
      401,
      token: '',
      body: {},
    );
    await contract.expectRequest(
      engine,
      'POST',
      '/tokens',
      403,
      token: mcp,
      body: {'name': 'x', 'kind': 'cli'},
    );
  });

  test('GET /tokens 200, 401 and 403', () async {
    await contract.expectRequest(engine, 'GET', '/tokens', 200);
    await contract.expectRequest(engine, 'GET', '/tokens', 401, token: '');
    await contract.expectRequest(engine, 'GET', '/tokens', 403, token: mcp);
    await contract.expectRequest(engine, 'GET', '/tokens', 403, token: runner);
  });

  test('DELETE /tokens/{id} 204, 401, 403 and 404', () async {
    final created = CreatedToken.fromJson(
      (await engine.request(
        '/tokens',
        method: 'POST',
        body: jsonEncode({'name': 'xp', 'kind': 'cli'}),
      )).json,
    );
    final path = '/tokens/${created.info.id}';

    final viewer = await engine.tokenFor(PersonRole.viewer);
    await contract.expectRequest(engine, 'DELETE', path, 404, token: viewer);
    await contract.expectRequest(engine, 'DELETE', path, 401, token: '');
    await contract.expectRequest(engine, 'DELETE', path, 403, token: mcp);
    await contract.expectRequest(engine, 'DELETE', path, 204);
    await contract.expectRequest(engine, 'DELETE', path, 404);
  });

  test('GET /status 200, 401 and 403', () async {
    await contract.expectRequest(engine, 'GET', '/status', 200, token: mcp);
    await contract.expectRequest(engine, 'GET', '/status', 401, token: '');
    await contract.expectRequest(engine, 'GET', '/status', 403, token: runner);
  });

  test('401 for an expired token says so', () async {
    engine.clock.advance(TokenService.clientTokenLifetime);

    final response = await engine.request('/status', token: mcp);

    expect(response.statusCode, 401);
    contract.expectResponse(
      method: 'GET',
      path: '/status',
      statusCode: response.statusCode,
      contentType: response.contentType,
      body: response.body,
    );
    final error = ApiError.fromJson(
      response.json['error'] as Map<String, dynamic>,
    );
    expect(error.code, ApiErrorCode.unauthorized);
    expect(error.details, {
      'reason': ErrorReason.tokenExpired,
      'expiredAt': engine.clock.now().toIso8601String(),
    });
    expect(
      error.message,
      'The bearer token expired at ${engine.clock.now().toIso8601String()}.',
    );
  });

  test('GET /doctor 200, 401 and 403', () async {
    await contract.expectRequest(engine, 'GET', '/doctor', 200);
    await contract.expectRequest(engine, 'GET', '/doctor', 401, token: '');
    await contract.expectRequest(engine, 'GET', '/doctor', 403, token: runner);
  });
}
