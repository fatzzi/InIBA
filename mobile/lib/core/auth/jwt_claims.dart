import 'dart:convert';

/// The parts of our JWT the app needs (SCRUM-26). The backend signs the token;
/// the app only *reads* it to know who is logged in and when the token runs out.
/// Reading is safe without the secret: the server still checks the signature
/// on every request.
class JwtClaims {
  const JwtClaims({required this.studentId, required this.expiresAt});

  /// `sub` claim: the logged-in student's id.
  final int studentId;

  /// `exp` claim (24 h after login).
  final DateTime expiresAt;

  /// Treat a token as expired a minute early, so it doesn't run out mid-request.
  bool isExpired([DateTime? now]) => !(now ?? DateTime.now())
      .isBefore(expiresAt.subtract(const Duration(minutes: 1)));

  /// Returns null for anything that isn't a readable JWT with `sub` and `exp`.
  static JwtClaims? tryParse(String? token) {
    if (token == null) return null;
    final parts = token.split('.');
    if (parts.length != 3) return null;
    try {
      final payload =
          jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))));
      if (payload is! Map) return null;
      final sub = int.tryParse('${payload['sub']}');
      final exp = payload['exp'];
      if (sub == null || exp is! num) return null;
      return JwtClaims(
        studentId: sub,
        expiresAt: DateTime.fromMillisecondsSinceEpoch(
          (exp * 1000).toInt(),
          isUtc: true,
        ),
      );
    } on FormatException {
      return null;
    }
  }
}
