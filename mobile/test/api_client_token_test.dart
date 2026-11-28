import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:iniba/core/api_client.dart';

/// The Moment card, search and profile use ApiClient. After login, it must send the saved JWT.
void main() {
  Future<String?> sentToken(ApiClient Function(http.Client) build) async {
    String? auth;
    final client = MockClient((req) async {
      auth = req.headers['Authorization'];
      return http.Response('{}', 200);
    });
    await build(client).getJson('/moments/current');
    return auth;
  }

  test('sends the JWT that login saved', () async {
    final auth = await sentToken(
      (c) => ApiClient(baseUrl: 'http://x', httpClient: c, readToken: () async => 'saved.jwt'),
    );
    expect(auth, 'Bearer saved.jwt');
  });

  test('an explicit dev token wins over the saved one', () async {
    final auth = await sentToken(
      (c) => ApiClient(baseUrl: 'http://x', token: 'dev', httpClient: c, readToken: () async => 'saved.jwt'),
    );
    expect(auth, 'Bearer dev');
  });

  test('not logged in: no Authorization header', () async {
    final auth = await sentToken((c) => ApiClient(baseUrl: 'http://x', httpClient: c, readToken: () async => null));
    expect(auth, isNull);
  });

  test('broken storage does not break the request', () async {
    final auth = await sentToken(
      (c) => ApiClient(baseUrl: 'http://x', httpClient: c, readToken: () async => throw Exception('no keychain')),
    );
    expect(auth, isNull);
  });
}
