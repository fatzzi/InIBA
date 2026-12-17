import 'dart:convert';

/// A JWT-shaped string the app can read (SCRUM-26). Not signed; the app never
/// checks signatures, the backend does.
String fakeJwt({int studentId = 12, Duration expiresIn = const Duration(hours: 24)}) {
  String part(Map<String, Object> m) =>
      base64Url.encode(utf8.encode(jsonEncode(m))).replaceAll('=', '');
  final exp = DateTime.now().add(expiresIn).millisecondsSinceEpoch ~/ 1000;
  return '${part({'alg': 'HS256', 'typ': 'JWT'})}'
      '.${part({'sub': '$studentId', 'role': 'student', 'ver': 0, 'exp': exp})}'
      '.signature';
}
