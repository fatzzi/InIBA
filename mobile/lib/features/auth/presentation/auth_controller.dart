import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/auth/jwt_claims.dart';
import '../../../core/storage/secure_storage.dart';
import '../../profile/profile_providers.dart';
import '../data/auth_repository.dart';

enum AuthStatus { unknown, unauthenticated, authenticated }

class AuthState {
  const AuthState({
    this.status = AuthStatus.unknown,
    this.isLoading = false,
    this.error,
    this.needsProfileSetup = false,
    this.token,
    this.studentId,
    this.sessionExpired = false,
  });
  final AuthStatus status;
  final bool isLoading;
  final String? error;
  final bool needsProfileSetup;

  /// The JWT in use (SCRUM-26). Every API call sends it as `Bearer`.
  final String? token;

  /// The logged-in student (from the login/verify response or the JWT's `sub`).
  final int? studentId;

  /// True when the student was signed out because the token expired or was
  /// revoked (the router still opens Welcome, per FR4; the Log In screen then
  /// shows "Your session has expired").
  final bool sessionExpired;

  AuthState copyWith({
    AuthStatus? status,
    bool? isLoading,
    String? error,
    bool clearError = false,
    bool? needsProfileSetup,
  }) => AuthState(
    status: status ?? this.status,
    isLoading: isLoading ?? this.isLoading,
    error: clearError ? null : (error ?? this.error),
    needsProfileSetup: needsProfileSetup ?? this.needsProfileSetup,
    token: token,
    studentId: studentId,
    sessionExpired: sessionExpired,
  );
}

class AuthController extends Notifier<AuthState> {
  AuthRepository get _repo => ref.read(authRepositoryProvider);
  TokenStorage get _tokens => ref.read(tokenStorageProvider);

  /// How long the launch check waits for the server before trusting the token.
  static const launchCheckTimeout = Duration(seconds: 8);

  @override
  AuthState build() {
    _restoreSession();
    return const AuthState();
  }

  /// SCRUM-26 / FR4 (Deliverable 3): on launch, read the JWT from secure storage.
  /// - missing                -> Welcome
  /// - unreadable or expired  -> deleted, Welcome ("session expired" on Log In)
  /// - valid                  -> Main Feed, skipping login (Profile Setup if
  ///                             batch/department were never saved, API doc 2.2)
  /// The server is asked once, to catch a token revoked by logging out on
  /// another device. If the phone is offline, the token is trusted.
  Future<void> _restoreSession() async {
    String? token;
    try {
      token = await _tokens.read();
    } catch (_) {
      token = null; // storage unavailable (e.g. in tests)
    }
    if (token == null || token.isEmpty) {
      state = const AuthState(status: AuthStatus.unauthenticated);
      return;
    }

    final claims = JwtClaims.tryParse(token);
    if (claims == null || claims.isExpired()) {
      await _clearStoredToken();
      state = const AuthState(
        status: AuthStatus.unauthenticated,
        sessionExpired: true,
        error: 'Your session has expired. Please log in again.',
      );
      return;
    }

    var needsSetup = false;
    try {
      needsSetup = await _repo
          .profileNeedsSetup(claims.studentId)
          .timeout(launchCheckTimeout);
    } on AuthException catch (e) {
      if (e.statusCode == 401 || e.statusCode == 403 || e.statusCode == 404) {
        // 401 revoked/expired, 403 suspended, 404 account deleted.
        await _clearStoredToken();
        state = AuthState(
          status: AuthStatus.unauthenticated,
          sessionExpired: true,
          error: e.statusCode == 403
              ? e.message
              : 'Your session has expired. Please log in again.',
        );
        return;
      }
      // Network or server trouble: keep the student logged in.
    } on TimeoutException {
      // Slow network: keep the student logged in.
    }

    state = AuthState(
      status: AuthStatus.authenticated,
      needsProfileSetup: needsSetup,
      token: token,
      studentId: claims.studentId,
    );
  }

  void clearError() => state = state.copyWith(clearError: true);

  Future<bool> register({
    required String name,
    required String email,
    required String password,
  }) async {
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      await _repo.register(name: name, email: email, password: password);
      state = state.copyWith(isLoading: false);
      return true;
    } on AuthException catch (e) {
      state = state.copyWith(isLoading: false, error: e.message);
      return false;
    }
  }

  /// SCRUM-25. Returns the HTTP status on failure (e.g. 429) or null on success.
  /// On success the router sends the student to Profile Setup (first time) or
  /// the Main Feed (profile already filled in).
  Future<int?> verifyOtp(String email, String code) async {
    if (state.isLoading) return null;
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      final result = await _repo.verifyOtp(email, code);
      await _startSession(result);
      return null;
    } on AuthException catch (e) {
      state = state.copyWith(isLoading: false, error: e.message);
      return e.statusCode ?? 0;
    }
  }

  /// SCRUM-25. Returns null when a new code was sent, otherwise the error
  /// (its retryAfterSeconds tells the screen how long to count down).
  Future<AuthException?> resendOtp(String email) async {
    state = state.copyWith(clearError: true);
    try {
      await _repo.resendOtp(email);
      return null;
    } on AuthException catch (e) {
      state = state.copyWith(error: e.message);
      return e;
    }
  }

  /// 1.6. Returns null on success (the router then opens the feed, or Profile
  /// Setup if batch/department are still empty), otherwise the error.
  Future<AuthException?> login(String email, String password) async {
    if (state.isLoading) return null;
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      final result = await _repo.login(email, password);
      await _startSession(result);
      return null;
    } on AuthException catch (e) {
      state = state.copyWith(isLoading: false, error: e.message);
      return e;
    }
  }

  /// SCRUM-26: keep the JWT in secure storage (Keychain / Android Keystore),
  /// never in plain preferences, so the next launch can restore the session.
  Future<void> _startSession(AuthResult result) async {
    await _tokens.save(result.token);
    ref.invalidate(profileControllerProvider); // no data from a previous user
    state = AuthState(
      status: AuthStatus.authenticated,
      needsProfileSetup: result.needsProfileSetup,
      token: result.token,
      studentId:
          result.studentId ?? JwtClaims.tryParse(result.token)?.studentId,
    );
  }

  /// SCRUM-77: saves Profile Setup (1.7) on the server when the student taps
  /// Continue. On success the router opens the feed, and the profile/edit
  /// screens show these details, so they never have to be typed again.
  /// On failure nothing on the screen is cleared.
  Future<bool> completeProfile({
    required String batch,
    required String department,
    required List<String> societies,
    Uint8List? photoJpeg,
  }) async {
    if (state.isLoading) return false;
    final id = state.studentId;
    if (id == null) {
      state = state.copyWith(error: 'Please log in again.');
      return false;
    }
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      await _repo.saveProfile(
        studentId: id,
        batch: batch,
        department: department,
        societies: societies,
        photoJpeg: photoJpeg,
      );
      ref.invalidate(profileControllerProvider); // profile shows the new details
      state = state.copyWith(isLoading: false, needsProfileSetup: false);
      return true;
    } on AuthException catch (e) {
      state = state.copyWith(isLoading: false, error: e.message);
      return false;
    }
  }

  /// 1.8 / SCRUM-70: ends the session so nobody else can use the account on this device.
  /// 1. Tells the backend to revoke the JWT (best effort, never blocks logout).
  /// 2. Deletes the JWT from secure storage (SCRUM-26: "Log Out discards the token").
  /// 3. Drops cached data of the old user (profile, posts) from memory.
  /// 4. Sets status to unauthenticated -> the router sends the user to /welcome.
  Future<void> logout() async {
    if (state.isLoading) return;
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      await _repo.logout();
    } catch (_) {
      // Ignore: logging out must work offline too.
    }
    await _endSession();
  }

  /// Used when the server says the token is no longer valid (401), e.g. it
  /// expired or was revoked by logging out on another device. No server call.
  /// FR4: "the server rejects expired or tampered sessions" -> Welcome.
  Future<void> sessionExpired() async {
    if (state.status != AuthStatus.authenticated) return;
    await _endSession(
      error: 'Your session has expired. Please log in again.',
      expired: true,
    );
  }

  Future<void> _endSession({String? error, bool expired = false}) async {
    await _clearStoredToken();
    ref.invalidate(profileControllerProvider);
    state = AuthState(
      status: AuthStatus.unauthenticated,
      error: error,
      sessionExpired: expired,
    );
  }

  Future<void> _clearStoredToken() async {
    try {
      await _tokens.clear();
    } catch (_) {
      // storage unavailable (e.g. in tests); the state still logs the user out
    }
  }
}

final authProvider = NotifierProvider<AuthController, AuthState>(
  AuthController.new,
);
