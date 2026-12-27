@Tags(['contract'])
library;

import 'package:test/test.dart';
import 'package:xp_api/testing.dart';
import 'package:xp_api/xp_api.dart';

import '../helpers/test_engine.dart';

/// Every response of `/settings/public-url` (ADR 0018) is checked against
/// `openapi.yaml`.
void main() {
  late OpenApiContract contract;
  late TestEngine engine;

  setUpAll(() async => contract = await OpenApiContract.load());
  setUp(() async => engine = await TestEngine.start());
  tearDown(() => engine.close());

  const path = '/settings/public-url';

  test('request bodies match their schemas', () {
    expect(
      contract.validateSchema('SetPublicUrlRequest', {'url': null}),
      isEmpty,
    );
    expect(
      contract.validateSchema('SetPublicUrlRequest', const {}),
      isNotEmpty,
    );
  });

  test('GET and PUT 200, 400, 401 and 403', () async {
    final viewer = await engine.tokenFor(PersonRole.viewer);

    await contract.expectRequest(engine, 'GET', path, 200, token: viewer);
    await contract.expectRequest(engine, 'GET', path, 401, token: '');
    final set = await contract.expectRequest(
      engine,
      'PUT',
      path,
      200,
      body: {'url': 'https://xpath.example.com/'},
    );
    expect(set.json, {'url': 'https://xpath.example.com'});
    expect(
      (await contract.expectRequest(engine, 'GET', path, 200)).json,
      set.json,
    );
    await contract.expectRequest(
      engine,
      'PUT',
      path,
      400,
      body: {'url': 'http://a.example'},
    );
    await contract.expectRequest(engine, 'PUT', path, 400, body: const {});
    await contract.expectRequest(
      engine,
      'PUT',
      path,
      403,
      token: viewer,
      body: {'url': null},
    );
    expect(
      (await contract.expectRequest(
        engine,
        'PUT',
        path,
        200,
        body: {'url': null},
      )).json,
      isEmpty,
    );
  });
}
