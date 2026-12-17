import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api_client.dart';

class AuthException implements Exception {
  AuthException(
    this.message, {
    this.statusCode,
    this.retryAfterSeconds,
    this.needsVerification = false,
  });
  final String message;
  final int? statusCode;

  /// Set when the backend says how long to wait before resending (429).
  final int? retryAfterSeconds;

  /// Login said the email isn't verified yet -> send the student to the OTP screen.
  final bool needsVerification;
  @override
  String toString() => message;
}

/// What POST /auth/verify and POST /auth/login return (API doc 2.2 / 2.4).
class AuthResult {
  const AuthResult({
    required this.token,
    required this.needsProfileSetup,
    this.studentId,
  });
  final String token;

  /// True when the student has not filled in batch/department yet -> Profile
  /// Setup (1.7). False -> straight to the Main Feed.
  final bool needsProfileSetup;

  /// `student.studentId` from the response.
  final int? studentId;
}

/// Older name, kept so existing code and tests still compile.
typedef VerifyResult = AuthResult;

class AuthRepository {
  AuthRepository(this._dio);
  final Dio _dio;

  /// POST /auth/register (1.2). Backend emails a 6-digit OTP.
  /// The backend needs `confirmPassword` and `name` too (API doc 2.1).
  Future<void> register({
    required String name,
    required String email,
    required String password,
  }) async {
    try {
      await _dio.post(
        '/auth/register',
        data: {
          'name': name.trim(),
          'email': email.trim().toLowerCase(),
          'password': password,
          'confirmPassword': password,
        },
      );
    } on DioException catch (e) {
      final code = e.response?.statusCode;
      if (code == null) {
        throw AuthException('Network error. Please check your connection.');
      }
      if (code == 409) {
        throw AuthException(
          'This email is already registered. Try logging in.',
          statusCode: code,
        );
      }
      if (code == 400 || code == 422) {
        throw AuthException(
          _cleanValidation(_serverMessage(e)) ??
              'Invalid email or password format.',
          statusCode: code,
        );
      }
      throw AuthException(
        'Something went wrong. Please try again.',
        statusCode: code,
      );
    }
  }

  /// POST /auth/verify -> JWT (1.4 / 1.5, SCRUM-25). Backend: SCRUM-21.
  Future<VerifyResult> verifyOtp(String email, String code) async {
    try {
      final res = await _dio.post(
        '/auth/verify',
        data: {'email': email.trim().toLowerCase(), 'code': code},
      );
      return _authResult(res);
    } on DioException catch (e) {
      final status = e.response?.statusCode;
      if (status == null) {
        throw AuthException('Network error. Please check your connection.');
      }
      if (status == 429) {
        // Backend locks the code after 5 wrong tries; only a new code helps.
        throw AuthException(
          'Too many wrong attempts. Tap "Resend code" to get a new one.',
          statusCode: 429,
        );
      }
      if (status == 404) {
        throw AuthException(
          'This account is already verified. Please log in.',
          statusCode: 404,
        );
      }
      if (status == 400) {
        // "Invalid verification code", "Verification code has expired", ...
        throw AuthException(
          _serverMessage(e) ?? 'Wrong or expired code. Try again.',
          statusCode: 400,
        );
      }
      throw AuthException(
        'Something went wrong. Please try again.',
        statusCode: status,
      );
    }
  }

  /// POST /auth/resend-otp (1.4, SCRUM-25). Backend: SCRUM-20.
  Future<void> resendOtp(String email) async {
    try {
      await _dio.post(
        '/auth/resend-otp',
        data: {'email': email.trim().toLowerCase()},
      );
    } on DioException catch (e) {
      final status = e.response?.statusCode;
      if (status == null) {
        throw AuthException('Network error. Please check your connection.');
      }
      if (status == 429) {
        // Backend: "Please wait 42 seconds before requesting another code"
        final msg = _serverMessage(e);
        final match = RegExp(r'(\d+)\s*second').firstMatch(msg ?? '');
        final wait = match != null ? int.parse(match.group(1)!) : 60;
        throw AuthException(
          'Please wait $wait seconds before requesting another code.',
          statusCode: 429,
          retryAfterSeconds: wait,
        );
      }
      if (status == 409) {
        throw AuthException(
          'This account is already verified. Please log in.',
          statusCode: 409,
        );
      }
      if (status == 404) {
        throw AuthException(
          'No account found for this email. Please sign up again.',
          statusCode: 404,
        );
      }
      if (status == 503) {
        throw AuthException(
          "We couldn't send the email. Try again in a moment.",
          statusCode: 503,
        );
      }
      throw AuthException(
        'Could not resend code. Try again.',
        statusCode: status,
      );
    }
  }

  /// POST /auth/login -> JWT (1.6, API doc 2.4).
  Future<AuthResult> login(String email, String password) async {
    try {
      final res = await _dio.post(
        '/auth/login',
        data: {'email': email.trim().toLowerCase(), 'password': password},
      );
      return _authResult(res);
    } on DioException catch (e) {
      final code = e.response?.statusCode;
      if (code == null) {
        throw AuthException('Network error. Please check your connection.');
      }
      if (code == 401) {
        throw AuthException('Incorrect email or password.', statusCode: code);
      }
      if (code == 403) {
        // "Please verify your email first" or "Account is suspended".
        final msg = _serverMessage(e) ?? '';
        throw AuthException(
          msg.isEmpty ? 'You can\'t log in with this account.' : '$msg.',
          statusCode: code,
          needsVerification: msg.toLowerCase().contains('verify'),
        );
      }
      if (code == 400 || code == 422) {
        throw AuthException('Enter your email and password.', statusCode: code);
      }
      throw AuthException(
        'Something went wrong. Please try again.',
        statusCode: code,
      );
    }
  }

  /// SCRUM-26 launch check: GET /profile/{id} with the stored token.
  /// Confirms the token still works (not revoked) and tells whether Profile
  /// Setup is still needed. Throws AuthException with 401/403/404, or without
  /// a status when the server can't be reached.
  Future<bool> profileNeedsSetup(int studentId) async {
    try {
      final res = await _dio.get(
        '/profile/$studentId',
        queryParameters: {'limit': 1},
      );
      final data = res.data;
      if (data is! Map) return false;
      bool blank(Object? v) => v == null || '$v'.isEmpty;
      return blank(data['batch']) || blank(data['department']);
    } on DioException catch (e) {
      final code = e.response?.statusCode;
      throw AuthException(
        _serverMessage(e) ?? 'Could not reach the server.',
        statusCode: code,
      );
    }
  }

  /// POST /auth/logout (1.8, SCRUM-70). Revokes the JWT on the server so a copied token
  /// stops working. Best effort: if the phone is offline we still log out locally.
  Future<void> logout() async {
    try {
      await _dio.post(
        '/auth/logout',
        options: Options(
          sendTimeout: const Duration(seconds: 5),
          receiveTimeout: const Duration(seconds: 5),
        ),
      );
    } on DioException {
      // 401 means the token was already invalid; network errors are ignored on purpose.
    }
  }

  /// SCRUM-77: PATCH /profile/{id} (API doc 3.3) when the student taps
  /// Continue on Profile Setup (1.7). Multipart, so the photo goes in the same
  /// request; `societies` is sent as a JSON array, which the backend accepts.
  Future<void> saveProfile({
    required int studentId,
    required String batch,
    required String department,
    required List<String> societies,
    Uint8List? photoJpeg,
  }) async {
    try {
      final form = FormData.fromMap({
        'batch': batch.trim(),
        'department': department.trim(),
        'societies': jsonEncode(societies),
        if (photoJpeg != null)
          'profilePhoto': MultipartFile.fromBytes(
            photoJpeg,
            filename: 'profile.jpg',
          ),
      });
      await _dio.patch('/profile/$studentId', data: form);
    } on DioException catch (e) {
      final code = e.response?.statusCode;
      if (code == null) {
        throw AuthException(
          'No connection. Your details are still here, tap Continue to try again.',
        );
      }
      if (code == 401) {
        throw AuthException(
          'Your session has expired. Please log in again.',
          statusCode: code,
        );
      }
      if (code == 400) {
        // e.g. "Profile photo must be at least 400x400 pixels", "Unknown society: X"
        throw AuthException(
          _cleanValidation(_serverMessage(e)) ?? 'Please check your details.',
          statusCode: code,
        );
      }
      throw AuthException(
        'Could not save your profile. Try again.',
        statusCode: code,
      );
    }
  }

  /// The backend's error body is {"code": int, "message": str} (API doc 1.3).
  String? _serverMessage(DioException e) {
    final data = e.response?.data;
    if (data is Map && data['message'] is String) {
      return data['message'] as String;
    }
    return null;
  }

  /// "Invalid input: email: Value error, Only @khi.iba.edu.pk email addresses can register"
  /// -> "Only @khi.iba.edu.pk email addresses can register."
  String? _cleanValidation(String? msg) {
    if (msg == null) return null;
    final i = msg.lastIndexOf(', ');
    var text = msg.startsWith('Invalid input') && i != -1
        ? msg.substring(i + 2)
        : msg;
    text = text.replaceFirst(RegExp(r'^Value error, '), '');
    if (text.isEmpty) return null;
    text = text[0].toUpperCase() + text.substring(1);
    return text.endsWith('.') ? text : '$text.';
  }

  AuthResult _authResult(Response res) {
    final data = res.data as Map;
    final student = data['student'];
    var needsSetup = true;
    int? studentId;
    if (student is Map) {
      bool blank(Object? v) => v == null || '$v'.isEmpty;
      needsSetup = blank(student['batch']) || blank(student['department']);
      final id = student['studentId'];
      studentId = id is int ? id : int.tryParse('$id');
    }
    return AuthResult(
      token: _token(res),
      needsProfileSetup: needsSetup,
      studentId: studentId,
    );
  }

  String _token(Response res) {
    final data = res.data as Map;
    final token = (data['access_token'] ?? data['token']) as String?;
    if (token == null) {
      throw AuthException('Unexpected server response.');
    }
    return token;
  }
}

final authRepositoryProvider = Provider<AuthRepository>(
  (ref) => AuthRepository(ref.watch(dioProvider)),
);
