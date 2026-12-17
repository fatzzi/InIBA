// Connecting the app's Sign Up and Log In screens to the backend
// (POST /auth/register and POST /auth/login, API doc 2.1 / 2.4).
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:iniba/core/storage/secure_storage.dart';
import 'package:iniba/features/auth/data/auth_repository.dart';
import 'package:iniba/features/auth/presentation/auth_controller.dart';
import 'package:iniba/features/auth/presentation/screens/login_screen.dart';

// ---------------------------------------------------------------- repository

class FakeAdapter implements HttpClientAdapter {
  FakeAdapter(this.status, this.body);
  final int status;
  final Map<String, Object?> body;
  RequestOptions? last;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    last = options;
    return ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

(AuthRepository, FakeAdapter) repoReturning(int status, Map<String, Object?> body) {
  final adapter = FakeAdapter(status, body);
  final dio = Dio(BaseOptions(baseUrl: 'http://test'))..httpClientAdapter = adapter;
  return (AuthRepository(dio), adapter);
}

Future<AuthException> errorOf(Future<Object?> call) async {
  try {
    await call;
  } on AuthException catch (e) {
    return e;
  }
  fail('expected an AuthException');
}

const okLogin = {
  'token': 'jwt-1',
  'expiresIn': 86400,
  'student': {
    'studentId': 12,
    'name': 'Zunaira',
    'batch': '2027',
    'department': 'Computer Science',
    'profilePhoto': null,
  },
};

// ---------------------------------------------------------------- screen

class FakeTokenStorage extends TokenStorage {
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
  AuthException? loginError;
  int resendCalls = 0;

  @override
  Future<AuthResult> login(String email, String password) async {
    if (loginError != null) throw loginError!;
    return const AuthResult(token: 'jwt', needsProfileSetup: false, studentId: 12);
  }

  @override
  Future<void> resendOtp(String email) async => resendCalls++;
}

Future<(ProviderContainer, FakeAuthRepository, FakeTokenStorage)> pumpLogin(
  WidgetTester tester,
) async {
  final repo = FakeAuthRepository();
  final tokens = FakeTokenStorage();
  final container = ProviderContainer(
    overrides: [
      authRepositoryProvider.overrideWithValue(repo),
      tokenStorageProvider.overrideWithValue(tokens),
    ],
  );
  addTearDown(container.dispose);
  final router = GoRouter(
    initialLocation: '/login',
    routes: [
      GoRoute(path: '/login', builder: (_, _) => const LoginScreen()),
      GoRoute(
        path: '/verify',
        builder: (_, state) => Scaffold(body: Text('verify ${state.extra}')),
      ),
      GoRoute(path: '/signup', builder: (_, _) => const Scaffold()),
    ],
  );
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(routerConfig: router),
    ),
  );
  await tester.pumpAndSettle();
  return (container, repo, tokens);
}

Future<void> fillAndSubmit(WidgetTester tester) async {
  final fields = find.byType(TextFormField);
  await tester.enterText(fields.at(0), 'zunaira@khi.iba.edu.pk');
  await tester.enterText(fields.at(1), 'password123');
  await tester.tap(find.widgetWithText(FilledButton, 'Log In'));
  await tester.pumpAndSettle();
}

void main() {
  group('AuthRepository.login', () {
    test('posts to /auth/login and reads token, id and profile status', () async {
      final (repo, adapter) = repoReturning(200, okLogin);

      final r = await repo.login(' Zunaira@KHI.iba.edu.pk ', 'password123');

      expect(adapter.last!.path, '/auth/login');
      expect(adapter.last!.data, {'email': 'zunaira@khi.iba.edu.pk', 'password': 'password123'});
      expect(r.token, 'jwt-1');
      expect(r.studentId, 12);
      expect(r.needsProfileSetup, isFalse);
    });

    test('no batch/department yet means Profile Setup', () async {
      final (repo, _) = repoReturning(200, {
        'token': 'jwt-1',
        'student': {'studentId': 12, 'batch': null, 'department': null},
      });

      expect((await repo.login('a@khi.iba.edu.pk', 'x')).needsProfileSetup, isTrue);
    });

    test('401 is a wrong email or password', () async {
      final (repo, _) = repoReturning(401, {'code': 401, 'message': 'Incorrect email or password'});

      final e = await errorOf(repo.login('a@khi.iba.edu.pk', 'x'));

      expect(e.message, 'Incorrect email or password.');
      expect(e.needsVerification, isFalse);
    });

    test('403 "verify first" asks for the OTP screen', () async {
      final (repo, _) = repoReturning(403, {'code': 403, 'message': 'Please verify your email first'});

      final e = await errorOf(repo.login('a@khi.iba.edu.pk', 'x'));

      expect(e.statusCode, 403);
      expect(e.needsVerification, isTrue);
    });

    test('403 suspended does not', () async {
      final (repo, _) = repoReturning(403, {'code': 403, 'message': 'Account is suspended'});

      final e = await errorOf(repo.login('a@khi.iba.edu.pk', 'x'));

      expect(e.message, 'Account is suspended.');
      expect(e.needsVerification, isFalse);
    });
  });

  group('AuthRepository.register', () {
    test('sends name, email, password and confirmPassword', () async {
      final (repo, adapter) = repoReturning(201, {'message': 'OTP sent', 'expiresInMinutes': 10});

      await repo.register(name: ' Zunaira ', email: 'Z@khi.iba.edu.pk', password: 'password123');

      expect(adapter.last!.path, '/auth/register');
      expect(adapter.last!.data, {
        'name': 'Zunaira',
        'email': 'z@khi.iba.edu.pk',
        'password': 'password123',
        'confirmPassword': 'password123',
      });
    });

    test('400 shows the backend reason in plain words', () async {
      final (repo, _) = repoReturning(400, {
        'code': 400,
        'message': 'Invalid input: email: Value error, Only @khi.iba.edu.pk email addresses can register',
      });

      final e = await errorOf(repo.register(name: 'Z', email: 'z@gmail.com', password: 'password123'));

      expect(e.message, 'Only @khi.iba.edu.pk email addresses can register.');
    });

    test('409 means already registered', () async {
      final (repo, _) = repoReturning(409, {'code': 409, 'message': 'Email already registered'});

      final e = await errorOf(repo.register(name: 'Z', email: 'z@khi.iba.edu.pk', password: 'password123'));

      expect(e.message, contains('already registered'));
    });
  });

  group('Log In screen', () {
    testWidgets('correct details log the student in', (tester) async {
      final (container, _, tokens) = await pumpLogin(tester);

      await fillAndSubmit(tester);

      expect(tokens.token, 'jwt');
      expect(container.read(authProvider).status, AuthStatus.authenticated);
    });

    testWidgets('wrong password shows the error and stays logged out', (tester) async {
      final (container, repo, tokens) = await pumpLogin(tester);
      repo.loginError = AuthException('Incorrect email or password.', statusCode: 401);

      await fillAndSubmit(tester);

      expect(find.text('Incorrect email or password.'), findsOneWidget);
      expect(tokens.token, isNull);
      expect(container.read(authProvider).status, AuthStatus.unauthenticated);
    });

    testWidgets('unverified account gets a new code and opens the OTP screen', (tester) async {
      final (_, repo, _) = await pumpLogin(tester);
      repo.loginError = AuthException(
        'Please verify your email first.',
        statusCode: 403,
        needsVerification: true,
      );

      await fillAndSubmit(tester);

      expect(repo.resendCalls, 1);
      expect(find.text('verify zunaira@khi.iba.edu.pk'), findsOneWidget);
    });
  });
}
