import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:iniba/core/api_client.dart';
import 'package:iniba/features/auth/presentation/auth_controller.dart';
import 'package:iniba/features/moment/moment_capture_screen.dart';
import 'package:iniba/features/moment/moment_launch_screen.dart';
import 'package:iniba/features/moment/moment_repository.dart';
import 'package:iniba/features/posts/post_composer_screen.dart';
import 'package:iniba/features/push/push_controller.dart';
import 'package:iniba/features/push/push_platform.dart';

/// SCRUM-82: register the phone after login; a tapped IBA Moment push opens the 2-minute capture.

class FakePushPlatform implements PushPlatform {
  FakePushPlatform({this.available = true, this.allowed = true, this.initial});

  bool available;
  bool allowed;
  Map<String, dynamic>? initial;
  String? currentToken = 'fcm-token-1';
  int starts = 0;
  int permissionAsks = 0;
  final refresh = StreamController<String>.broadcast();
  final taps = StreamController<Map<String, dynamic>>.broadcast();
  final inApp = StreamController<Map<String, dynamic>>.broadcast();

  @override
  String get platformName => 'android';
  @override
  Future<bool> start() async {
    starts++;
    return available;
  }

  @override
  Future<bool> requestPermission() async {
    permissionAsks++;
    return allowed;
  }

  @override
  Future<String?> token() async => currentToken;
  @override
  Stream<String> get tokenRefresh => refresh.stream;
  @override
  Stream<Map<String, dynamic>> get opened => taps.stream;
  @override
  Future<Map<String, dynamic>?> initialOpen() async => initial;
  @override
  Stream<Map<String, dynamic>> get foreground => inApp.stream;
}

class FakePushRepository extends PushRepository {
  FakePushRepository({this.fail = false}) : super(Dio());

  final bool fail;
  final List<(String, String)> registered = [];

  @override
  Future<void> register(String token, String platform) async {
    if (fail) throw DioException(requestOptions: RequestOptions(path: '/notifications/device-token'));
    registered.add((token, platform));
  }
}

const loggedIn = AuthState(status: AuthStatus.authenticated, token: 'jwt', studentId: 1);
const loggedOut = AuthState(status: AuthStatus.unauthenticated);
const moment = {'type': 'iba_moment', 'closesAt': '2026-12-06T09:02:00+00:00'};

class Harness {
  Harness({FakePushPlatform? platform, FakePushRepository? repo, this.state = loggedIn})
    : platform = platform ?? FakePushPlatform(),
      repo = repo ?? FakePushRepository() {
    controller = PushController(
      platform: this.platform,
      repository: this.repo,
      auth: () => state,
      openRoute: opened.add,
      showBanner: banners.add,
    );
  }

  final FakePushPlatform platform;
  final FakePushRepository repo;
  AuthState state;
  late final PushController controller;
  final opened = <String>[];
  final banners = <Map<String, dynamic>>[];
}

Future<void> settle() => Future<void>.delayed(Duration.zero);

void main() {
  group('PushController', () {
    test('after login it asks for permission and registers the phone', () async {
      final h = Harness();
      await h.controller.onAuthChanged();
      expect(h.platform.permissionAsks, 1);
      expect(h.repo.registered, [('fcm-token-1', 'android')]);
    });

    test('does nothing while logged out', () async {
      final h = Harness(state: loggedOut);
      await h.controller.onAuthChanged();
      expect(h.platform.starts, 0);
      expect(h.repo.registered, isEmpty);
    });

    test('waits for profile setup to finish', () async {
      final h = Harness(state: loggedIn.copyWith(needsProfileSetup: true));
      await h.controller.onAuthChanged();
      expect(h.repo.registered, isEmpty);
      h.state = loggedIn;
      await h.controller.onAuthChanged();
      expect(h.repo.registered, hasLength(1));
    });

    test('no permission: the phone is not registered', () async {
      final h = Harness(platform: FakePushPlatform(allowed: false));
      await h.controller.onAuthChanged();
      expect(h.repo.registered, isEmpty);
    });

    test('push not configured: no permission prompt at all', () async {
      final h = Harness(platform: FakePushPlatform(available: false));
      await h.controller.onAuthChanged();
      expect(h.platform.permissionAsks, 0);
      expect(h.repo.registered, isEmpty);
    });

    test('starts the push service only once', () async {
      final h = Harness();
      await h.controller.onAuthChanged();
      await h.controller.onAuthChanged();
      expect(h.platform.starts, 1);
    });

    test('a new token is sent while logged in, not after logging out', () async {
      final h = Harness();
      await h.controller.onAuthChanged();
      h.platform.refresh.add('fcm-token-2');
      await settle();
      h.state = loggedOut;
      h.platform.refresh.add('fcm-token-3');
      await settle();
      expect(h.repo.registered.map((r) => r.$1), ['fcm-token-1', 'fcm-token-2']);
    });

    test('a server error never breaks the app', () async {
      final h = Harness(repo: FakePushRepository(fail: true));
      await h.controller.onAuthChanged(); // no exception
      expect(h.opened, isEmpty);
    });

    test('tapping a Moment push opens the capture', () async {
      final h = Harness();
      await h.controller.onAuthChanged();
      h.platform.taps.add(moment);
      h.platform.taps.add({'type': 'reaction'}); // other pushes don't open it
      await settle();
      expect(h.opened, [kMomentRoute]);
    });

    test('a push that launched the app opens the capture once logged in', () async {
      final h = Harness(platform: FakePushPlatform(initial: moment));
      await h.controller.onAuthChanged();
      expect(h.opened, [kMomentRoute]);
      await h.controller.onAuthChanged();
      expect(h.opened, [kMomentRoute]); // only once
    });

    test('a Moment push while the app is open shows a banner', () async {
      final h = Harness();
      await h.controller.onAuthChanged();
      h.platform.inApp.add(moment);
      await settle();
      expect(h.banners, [moment]);
      expect(h.opened, isEmpty); // the student decides
    });
  });

  group('MomentLaunchScreen', () {
    final png = Uint8List.fromList(const [
      137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 13, 73, 72, 68, 82, 0, 0, 0, 1, 0, 0, 0, 1, 8, 6, 0, 0, 0, 31, //
      21, 196, 137, 0, 0, 0, 13, 73, 68, 65, 84, 120, 156, 99, 0, 1, 0, 0, 5, 0, 1, 13, 10, 45, 180, 0, 0, 0, 0,
      73, 69, 78, 68, 174, 66, 96, 130,
    ]);
    MomentPhotos photos() => MomentPhotos(
      front: XFile.fromData(png, name: 'front.png', path: 'front.png'),
      back: XFile.fromData(png, name: 'back.png', path: 'back.png'),
    );

    Future<void> pump(
      WidgetTester tester,
      FakeMomentRepository repo, {
      ComposerResult result = ComposerResult.posted,
    }) async {
      final router = GoRouter(
        initialLocation: '/start',
        routes: [
          GoRoute(
            path: '/start',
            builder: (_, _) => const Scaffold(body: Text('start')),
          ),
          GoRoute(
            path: '/feed',
            builder: (_, _) => const Scaffold(body: Text('feed page')),
          ),
          GoRoute(
            path: kMomentRoute,
            builder: (_, _) => MomentLaunchScreen(
              captureBuilder: (seconds) => Scaffold(
                body: Builder(
                  builder: (context) => Column(
                    children: [
                      Text('capture $seconds'),
                      TextButton(onPressed: () => Navigator.of(context).pop(photos()), child: const Text('use')),
                      TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('cancel')),
                    ],
                  ),
                ),
              ),
              composerBuilder: (back, front) => Scaffold(
                body: Builder(
                  builder: (context) => TextButton(
                    onPressed: () => Navigator.of(context).pop(result),
                    child: Text('composer ${back.filename} ${front.filename}'),
                  ),
                ),
              ),
            ),
          ),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [momentRepositoryProvider.overrideWithValue(repo)],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      router.push(kMomentRoute);
      await tester.pumpAndSettle();
    }

    FakeMomentRepository repoWith({bool active = true, bool posted = false, int seconds = 90}) => FakeMomentRepository(
      status: MomentStatus(active: active, secondsRemaining: seconds, alreadyPosted: posted, feedLocked: true),
    );

    testWidgets('open window: capture, then the Moment composer, then the feed', (tester) async {
      await pump(tester, repoWith());
      expect(find.text('capture 90'), findsOneWidget);

      await tester.tap(find.text('use'));
      await tester.pumpAndSettle();
      expect(find.text('composer back.png front.png'), findsOneWidget);

      await tester.tap(find.textContaining('composer'));
      await tester.pumpAndSettle();
      expect(find.text('feed page'), findsOneWidget);
      expect(find.text('IBA Moment posted!'), findsOneWidget);
    });

    testWidgets('closing the camera goes to the feed', (tester) async {
      await pump(tester, repoWith());
      await tester.tap(find.text('cancel'));
      await tester.pumpAndSettle();
      expect(find.text('feed page'), findsOneWidget);
    });

    testWidgets('Retake in the composer opens the capture again', (tester) async {
      await pump(tester, repoWith(), result: ComposerResult.retake);
      await tester.tap(find.text('use'));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('composer'));
      await tester.pumpAndSettle();
      expect(find.text('capture 90'), findsOneWidget);
    });

    testWidgets('window already closed: says so, Go to feed', (tester) async {
      await pump(tester, repoWith(active: false, seconds: 0));
      expect(find.text('This IBA Moment has closed'), findsOneWidget);
      expect(find.textContaining('capture'), findsNothing);
      await tester.tap(find.text('Go to feed'));
      await tester.pumpAndSettle();
      expect(find.text('feed page'), findsOneWidget);
    });

    testWidgets("already posted today: says so", (tester) async {
      await pump(tester, repoWith(posted: true));
      expect(find.text("You've posted today's IBA Moment"), findsOneWidget);
      expect(find.textContaining('capture'), findsNothing);
    });

    testWidgets('server error: message and Try again', (tester) async {
      final repo = FakeMomentRepository(failWith: ApiException(0, 'Could not reach the server.'));
      await pump(tester, repo);
      expect(find.text('Could not reach the server.'), findsOneWidget);

      repo.failWith = null;
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.textContaining('capture'), findsOneWidget);
    });
  });
}
