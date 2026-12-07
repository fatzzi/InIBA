import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api_client.dart' show dioProvider;
import '../../core/router/app_router.dart' show routerProvider;
import '../auth/presentation/auth_controller.dart';
import 'push_platform.dart';

/// The route a tapped IBA Moment notification opens (SCRUM-82).
const kMomentRoute = '/moment';

/// Shared with MaterialApp so a push that arrives while the app is open can show a banner.
final scaffoldMessengerKey = GlobalKey<ScaffoldMessengerState>();

/// Sends this phone's push token to the backend (API doc 7.1).
class PushRepository {
  PushRepository(this._dio);

  final Dio _dio;

  Future<void> register(String token, String platform) =>
      _dio.post('/notifications/device-token', data: {'token': token, 'platform': platform});
}

/// SCRUM-82: after login, ask for notification permission and register the phone; when a Moment push is
/// tapped (or arrives while the app is open), open the 2-minute capture.
///
/// Logging out needs nothing here: the backend forgets the student's phones on POST /auth/logout.
class PushController {
  PushController({
    required this.platform,
    required this.repository,
    required this.auth,
    required this.openRoute,
    this.showBanner,
  });

  final PushPlatform platform;
  final PushRepository repository;
  final AuthState Function() auth;
  final void Function(String route) openRoute;
  final void Function(Map<String, dynamic> data)? showBanner;

  Future<bool>? _starting;
  final List<StreamSubscription<Object?>> _subs = [];
  bool _pendingMoment = false;

  bool get _loggedIn {
    final a = auth();
    return a.status == AuthStatus.authenticated && !a.needsProfileSetup;
  }

  static bool isMoment(Map<String, dynamic>? data) => data?['type'] == 'iba_moment';

  /// Call whenever the login state changes. Safe to call repeatedly.
  Future<void> onAuthChanged() async {
    if (!_loggedIn) return;
    if (!await (_starting ??= _start())) return;
    try {
      if (!await platform.requestPermission()) return;
      final token = await platform.token();
      if (token != null) await _register(token);
    } catch (e) {
      debugPrint('Push registration skipped: $e'); // never block the app over push
    }
    _flushPending();
  }

  Future<bool> _start() async {
    if (!await platform.start()) return false;
    _subs
      ..add(
        platform.tokenRefresh.listen((t) {
          if (_loggedIn) _register(t);
        }),
      )
      ..add(platform.opened.listen(_onTapped))
      ..add(
        platform.foreground.listen((data) {
          if (isMoment(data) && _loggedIn) showBanner?.call(data);
        }),
      );
    _onTapped(await platform.initialOpen());
    return true;
  }

  Future<void> _register(String token) async {
    try {
      await repository.register(token, platform.platformName);
    } catch (e) {
      debugPrint('Could not register this phone for pushes: $e'); // retried on the next login or token change
    }
  }

  void _onTapped(Map<String, dynamic>? data) {
    if (!isMoment(data)) return;
    _pendingMoment = true;
    _flushPending();
  }

  /// A tap that arrived before login finished (app launched from the notification) opens once logged in.
  void _flushPending() {
    if (_pendingMoment && _loggedIn) {
      _pendingMoment = false;
      openRoute(kMomentRoute);
    }
  }

  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
  }
}

final pushPlatformProvider = Provider<PushPlatform>((_) => FirebasePushPlatform());

final pushControllerProvider = Provider<PushController>((ref) {
  void open(String route) => ref.read(routerProvider).push(route);
  final controller = PushController(
    platform: ref.watch(pushPlatformProvider),
    repository: PushRepository(ref.watch(dioProvider)),
    auth: () => ref.read(authProvider),
    openRoute: open,
    showBanner: (_) {
      scaffoldMessengerKey.currentState
        ?..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: const Text('Your IBA Moment is open! You have 2 minutes.'),
            duration: const Duration(seconds: 10),
            action: SnackBarAction(label: 'Open', onPressed: () => open(kMomentRoute)),
          ),
        );
    },
  );
  ref.onDispose(controller.dispose);
  return controller;
});
