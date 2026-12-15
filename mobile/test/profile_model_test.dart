import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:iniba/core/api_client.dart';
import 'package:iniba/features/profile/profile_model.dart';
import 'package:iniba/features/profile/profile_repository.dart';

// The example response from docs/api-doc.pdf 3.2.
const contractExample = {
  'studentId': 12,
  'name': 'Student Name',
  'batch': '2027',
  'department': 'Computer Science',
  'profilePhoto': 'https://cdn.iniba.pk/p/12.jpg',
  'bio': 'need coffee',
  'moodSticker': 'sleepy',
  'societies': ['IBA Tech Society'],
  'streak': 6,
  'tags': ['need coffee'],
  'posts': {
    'isMore': false,
    'items': [
      {'postId': 301, 'thumbnail': 'https://cdn.iniba.pk/301t.jpg', 'excerpt': 'Library grind'},
    ],
  },
};

void main() {
  test('Profile parses the API doc example', () {
    final p = Profile.fromJson(contractExample);
    expect(p.studentId, 12);
    expect(p.name, 'Student Name');
    expect(p.societies, ['IBA Tech Society']);
    expect(p.streak, 6);
    expect(p.tags, ['need coffee']);
    expect(p.posts.isMore, isFalse);
    expect(p.posts.items.single.postId, 301);
    expect(p.posts.items.single.excerpt, 'Library grind');
  });

  test('Profile tolerates nulls and a PATCH-style body without posts', () {
    final p = Profile.fromJson({'studentId': 3, 'name': null, 'societies': null, 'tags': null});
    expect(p.name, 'IBA student');
    expect(p.societies, isEmpty);
    expect(p.posts.items, isEmpty);
    expect(p.autoTags, isEmpty);
  });

  test('Profile reads the server-made autoTags apart from the student tags (SCRUM-35)', () {
    final p = Profile.fromJson({...contractExample, 'autoTags': ['on fire', 'bookworm']});
    expect(p.tags, ['need coffee']);
    expect(p.autoTags, ['on fire', 'bookworm']);
    expect(p.copyWith(tags: ['chai']).autoTags, ['on fire', 'bookworm']);
  });

  test('Profile reads frequentlyFound and keeps it on copyWith (SCRUM-88)', () {
    final p = Profile.fromJson({...contractExample, 'frequentlyFound': ['Library', 'CED']});
    expect(p.frequentlyFound, ['Library', 'CED']);
    expect(p.copyWith(bio: 'hi').frequentlyFound, ['Library', 'CED']);
    expect(Profile.fromJson({'studentId': 3}).frequentlyFound, isEmpty);
  });

  test('ProfileEdit sends tags only when given', () {
    expect(const ProfileEdit(bio: '', societies: []).toJson().containsKey('tags'), isFalse);
    expect(const ProfileEdit(bio: '', societies: [], tags: []).toJson()['tags'], isEmpty);
    expect(const ProfileEdit(bio: '', societies: [], tags: ['chai']).toJson()['tags'], ['chai']);
  });

  test('HttpProfileRepository sends the token and paging params', () async {
    late http.Request seen;
    final client = MockClient((req) async {
      seen = req;
      return http.Response(jsonEncode(contractExample), 200);
    });
    final repo = HttpProfileRepository(ApiClient(baseUrl: 'http://10.0.2.2:8000/', token: 'abc', httpClient: client));

    final page = await repo.fetchPosts(12, offset: 20);
    expect(seen.url.toString(), 'http://10.0.2.2:8000/profile/12?offset=20&limit=20');
    expect(seen.headers['Authorization'], 'Bearer abc');
    expect(page.items.single.postId, 301);
  });

  test('API errors surface the {code, message} body', () async {
    final client = MockClient((_) async => http.Response('{"code": 404, "message": "Student not found"}', 404));
    final repo = HttpProfileRepository(ApiClient(baseUrl: 'http://x', httpClient: client));
    expect(
      () => repo.fetchProfile(9),
      throwsA(isA<ApiException>().having((e) => e.code, 'code', 404).having((e) => e.message, 'message', 'Student not found')),
    );
  });

  test('non-JSON errors still become ApiException', () async {
    final client = MockClient((_) async => http.Response('<html>bad gateway</html>', 502));
    final repo = HttpProfileRepository(ApiClient(baseUrl: 'http://x', httpClient: client));
    expect(() => repo.fetchProfile(1), throwsA(isA<ApiException>().having((e) => e.code, 'code', 502)));
  });

  test('updateProfile without a photo sends a JSON PATCH', () async {
    late http.Request seen;
    final client = MockClient((req) async {
      seen = req;
      return http.Response(jsonEncode({...contractExample}..remove('posts')), 200);
    });
    final repo = HttpProfileRepository(ApiClient(baseUrl: 'http://x', token: 't', httpClient: client));
    await repo.updateProfile(12, const ProfileEdit(bio: 'hi', moodSticker: null, societies: ['IEEE']));

    expect(seen.method, 'PATCH');
    expect(seen.url.path, '/profile/12');
    expect(seen.headers['Content-Type'], startsWith('application/json'));
    expect(seen.headers['Authorization'], 'Bearer t');
    expect(jsonDecode(seen.body), {'bio': 'hi', 'moodSticker': '', 'societies': ['IEEE']});
  });

  test('updateProfile with a photo sends multipart with profilePhoto', () async {
    late String contentType;
    late String body;
    final client = MockClient((req) async {
      contentType = req.headers['content-type'] ?? req.headers['Content-Type']!;
      body = latin1.decode(req.bodyBytes);
      return http.Response(jsonEncode(contractExample), 200);
    });
    final repo = HttpProfileRepository(ApiClient(baseUrl: 'http://x', httpClient: client));
    await repo.updateProfile(
      12,
      ProfileEdit(bio: 'b', moodSticker: 'late', societies: const ['IEEE', 'Drama Society'], photoJpeg: Uint8List.fromList([1, 2, 3])),
    );

    expect(contentType, startsWith('multipart/form-data'));
    expect(body, contains('name="profilePhoto"; filename="profile.jpg"'));
    expect(body, contains('name="moodSticker"'));
    expect(body, contains('["IEEE","Drama Society"]'));
    expect(body, isNot(contains('name="tags"')));
  });

  test('multipart PATCH sends own tags as a JSON array', () async {
    late String body;
    final client = MockClient((req) async {
      body = latin1.decode(req.bodyBytes);
      return http.Response(jsonEncode(contractExample), 200);
    });
    final repo = HttpProfileRepository(ApiClient(baseUrl: 'http://x', httpClient: client));
    await repo.updateProfile(
      12,
      ProfileEdit(bio: 'b', societies: const [], tags: const ['chai', 'night owl'], photoJpeg: Uint8List.fromList([1])),
    );
    expect(body, contains('name="tags"'));
    expect(body, contains('["chai","night owl"]'));
  });

  test('a rejected PATCH surfaces the server message', () async {
    final client = MockClient((_) async => http.Response('{"code":400,"message":"Unknown society: X"}', 400));
    final repo = HttpProfileRepository(ApiClient(baseUrl: 'http://x', httpClient: client));
    expect(
      () => repo.updateProfile(1, const ProfileEdit(bio: '', societies: ['X'])),
      throwsA(isA<ApiException>().having((e) => e.message, 'message', 'Unknown society: X')),
    );
  });
}
