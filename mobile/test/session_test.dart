// SCRUM-26: As a student, I want the app to remember my login securely when I
// reopen it, so that I don't have to sign in every time.
//
// FR4 (Deliverable 3): valid JWT skips login and goes to the Main Feed; a
// missing or expired JWT goes to the Welcome Screen.
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iniba/core/auth/jwt_claims.dart';
import 'package:iniba/core/router/app_router.dart';
import 'package:iniba/core/storage/secure_storage.dart';
import 'package:iniba/features/auth/data/auth_repository.dart';
import 'package:iniba/features/auth/presentation/auth_controller.dart';
import 'package:iniba/features/auth/presentation/screens/login_screen.dart';
import 'package:iniba/features/auth/presentation/screens/profile_setup_screen.dart';
import 'package:iniba/features/feed/feed_providers.dart';
import 'package:iniba/features/feed/feed_repository.dart';
import 'package:iniba/features/profile/profile_providers.dart';
import 'package:iniba/features/profile/profile_repository.dart';
import 'package:iniba/screens/home_shell.dart';
import 'package:iniba/screens/welcome_screen.dart';

import 'helpers/fake_jwt.dart';

/// Stands in for flutter_secure_storage, which needs a real phone.
class FakeTokenStorage extends TokenStorage {
  FakeTokenStorage([this.token]);
  String? token;
  @override
  Future<String?> read() async => token;
  @override
  Future<void> save(String t) async => token = t;
  @override
  Future<void> clear() async => token = null;
}

class FakeAuthRepository extends AuthRepository {
  FakeAuthRepository() : super(Dio());

  /// What GET /profile/{id} does on launch.
  bool needsSetup = false;
  AuthException? profileError;
  final checkedIds = <int>[];

  @override
  Future<bool> profileNeedsSetup(int studentId) async {
    checkedIds.add(studentId);
    if (profileError != null) throw profileError!;
    return needsSetup;
  }

  @override
  Future<AuthResult> login(String email, String password) async =>
      AuthResult(token: fakeJwt(studentId: 7), needsProfileSetup: false, studentId: 7);

  @override
  Future<void> logout() async {}
}

ProviderContainer makeContainer(FakeTokenStorage tokens, FakeAuthRepository repo) {
  final c = ProviderContainer(
    overrides: [
      tokenStorageProvider.overrideWithValue(tokens),
      authRepositoryProvider.overrideWithValue(repo),
      profileRepositoryProvider.overrideWithValue(FakeProfileRepository(latency: Duration.zero)),
      feedRepositoryProvider.overrideWithValue(FakeFeedRepository(latency: Duration.zero)),
    ],
  );
  addTearDown(c.dispose);
  return c;
}

/// "Opens the app": builds the auth state and waits for the launch check.
Future<AuthState> launch(ProviderContainer c) async {
  c.read(authProvider);
  for (var i = 0; i < 10 && c.read(authProvider).status == AuthStatus.unknown; i++) {
    await Future<void>.delayed(Duration.zero);
  }
  return c.read(authProvider);
}

void main() {
  group('JwtClaims', () {
    test('reads the student id and expiry', () {
      final claims = JwtClaims.tryParse(fakeJwt(studentId: 42))!;
      expect(claims.studentId, 42);
      expect(claims.isExpired(), isFalse);
    });

    test('an old token is expired', () {
      final claims = JwtClaims.tryParse(fakeJwt(expiresIn: const Duration(hours: -1)))!;
      expect(claims.isExpired(), isTrue);
    });

    test('expires a minute early so it never runs out mid-request', () {
      final claims = JwtClaims.tryParse(fakeJwt(expiresIn: const Duration(seconds: 30)))!;
      expect(claims.isExpired(), isTrue);
    });

    test('garbage is not a token', () {
      for (final t in [null, '', 'abc', 'a.b.c', 'a.!!!.c']) {
        expect(JwtClaims.tryParse(t), isNull, reason: '$t');
      }
    });
  });

  group('launch', () {
    test('no saved token -> logged out, Welcome', () async {
      final repo = FakeAuthRepository();
      final s = await launch(makeContainer(FakeTokenStorage(), repo));

      expect(s.status, AuthStatus.unauthenticated);
      expect(s.sessionExpired, isFalse);
      expect(repo.checkedIds, isEmpty);
    });

    test('valid token -> stays logged in, no sign-in needed', () async {
      final tokens = FakeTokenStorage(fakeJwt(studentId: 12));
      final repo = FakeAuthRepository();

      final s = await launch(makeContainer(tokens, repo));

      expect(s.status, AuthStatus.authenticated);
      expect(s.studentId, 12);
      expect(s.token, tokens.token);
      expect(s.needsProfileSetup, isFalse);
      expect(repo.checkedIds, [12]);
    });

    test('valid token but profile unfinished -> Profile Setup', () async {
      final repo = FakeAuthRepository()..needsSetup = true;
      final s = await launch(makeContainer(FakeTokenStorage(fakeJwt()), repo));

      expect(s.status, AuthStatus.authenticated);
      expect(s.needsProfileSetup, isTrue);
    });

    test('expired token -> deleted, session expired', () async {
      final tokens = FakeTokenStorage(fakeJwt(expiresIn: const Duration(hours: -2)));
      final repo = FakeAuthRepository();

      final s = await launch(makeContainer(tokens, repo));

      expect(s.status, AuthStatus.unauthenticated);
      expect(s.sessionExpired, isTrue);
      expect(s.error, contains('expired'));
      expect(tokens.token, isNull);
      expect(repo.checkedIds, isEmpty); // no point asking the server
    });

    test('unreadable token -> deleted, session expired', () async {
      final tokens = FakeTokenStorage('not-a-jwt');
      final s = await launch(makeContainer(tokens, FakeAuthRepository()));

      expect(s.status, AuthStatus.unauthenticated);
      expect(s.sessionExpired, isTrue);
      expect(tokens.token, isNull);
    });

    test('token revoked on the server (401) -> deleted, session expired', () async {
      final tokens = FakeTokenStorage(fakeJwt());
      final repo = FakeAuthRepository()
        ..profileError = AuthException('Session has ended', statusCode: 401);

      final s = await launch(makeContainer(tokens, repo));

      expect(s.status, AuthStatus.unauthenticated);
      expect(s.sessionExpired, isTrue);
      expect(tokens.token, isNull);
    });

    test('offline -> trusts the saved token', () async {
      final tokens = FakeTokenStorage(fakeJwt());
      final repo = FakeAuthRepository()..profileError = AuthException('Could not reach the server.');

      final s = await launch(makeContainer(tokens, repo));

      expect(s.status, AuthStatus.authenticated);
      expect(tokens.token, isNotNull);
    });
  });

  group('during use', () {
    test('logging in saves the token for the next launch', () async {
      final tokens = FakeTokenStorage();
      final c = makeContainer(tokens, FakeAuthRepository());
      await launch(c);

      await c.read(authProvider.notifier).login('a@khi.iba.edu.pk', 'password123');

      expect(tokens.token, isNotNull);
      expect(c.read(authProvider).studentId, 7);
      expect(c.read(currentStudentIdProvider), 7);
      expect(c.read(authTokenProvider), tokens.token);
    });

    test('Log Out discards the token', () async {
      final tokens = FakeTokenStorage(fakeJwt());
      final c = makeContainer(tokens, FakeAuthRepository());
      await launch(c);

      await c.read(authProvider.notifier).logout();

      expect(tokens.token, isNull);
      expect(c.read(authProvider).status, AuthStatus.unauthenticated);
      expect(c.read(authProvider).sessionExpired, isFalse); // -> Welcome
      expect(c.read(authTokenProvider), isNull);
    });

    test('a 401 mid-use ends the session and marks it expired', () async {
      final tokens = FakeTokenStorage(fakeJwt());
      final c = makeContainer(tokens, FakeAuthRepository());
      await launch(c);

      await c.read(authProvider.notifier).sessionExpired();

      expect(tokens.token, isNull);
      expect(c.read(authProvider).sessionExpired, isTrue); // -> Welcome, message on Log In
    });
  });

  group('which screen opens on launch', () {
    Future<void> open(WidgetTester tester, FakeTokenStorage tokens, FakeAuthRepository repo) async {
      final c = makeContainer(tokens, repo);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: c,
          child: Consumer(
            builder: (_, ref, _) => MaterialApp.router(routerConfig: ref.watch(routerProvider)),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('no token -> Welcome', (tester) async {
      await open(tester, FakeTokenStorage(), FakeAuthRepository());
      expect(find.byType(WelcomeScreen), findsOneWidget);
    });

    testWidgets('valid token -> Main Feed', (tester) async {
      await open(tester, FakeTokenStorage(fakeJwt()), FakeAuthRepository());
      expect(find.byType(HomeShell), findsOneWidget);
    });

    testWidgets('valid token, profile unfinished -> Profile Setup', (tester) async {
      await open(tester, FakeTokenStorage(fakeJwt()), FakeAuthRepository()..needsSetup = true);
      expect(find.byType(ProfileSetupScreen), findsOneWidget);
    });

    testWidgets('expired token -> Welcome (FR4), Log In then explains why', (tester) async {
      await open(
        tester,
        FakeTokenStorage(fakeJwt(expiresIn: const Duration(hours: -1))),
        FakeAuthRepository(),
      );
      expect(find.byType(WelcomeScreen), findsOneWidget);

      await tester.tap(find.text('Log In'));
      await tester.pumpAndSettle();
      expect(find.byType(LoginScreen), findsOneWidget);
      expect(find.text('Your session has expired. Please log in again.'), findsOneWidget);
    });
  });
}
