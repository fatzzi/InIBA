import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

/// Firebase settings, given at build time like the server address (SCRUM-82):
///
///   flutter build apk --dart-define=API_BASE_URL=... --dart-define-from-file=firebase.json
///
/// where firebase.json holds FIREBASE_API_KEY, FIREBASE_APP_ID, FIREBASE_SENDER_ID and FIREBASE_PROJECT_ID
/// (Firebase console > Project settings > Your apps). Without them the app works normally, just without pushes.
FirebaseOptions? firebaseOptionsFromEnvironment() {
  const apiKey = String.fromEnvironment('FIREBASE_API_KEY');
  const appId = String.fromEnvironment('FIREBASE_APP_ID');
  const senderId = String.fromEnvironment('FIREBASE_SENDER_ID');
  const projectId = String.fromEnvironment('FIREBASE_PROJECT_ID');
  if (apiKey.isEmpty || appId.isEmpty || senderId.isEmpty || projectId.isEmpty) return null;
  return const FirebaseOptions(apiKey: apiKey, appId: appId, messagingSenderId: senderId, projectId: projectId);
}

/// What the app needs from the push service. [FirebasePushPlatform] is the real one; tests use a fake.
abstract class PushPlatform {
  /// Set up the service. False when push isn't available (not configured, or not Android/iOS).
  Future<bool> start();

  /// Ask the student (Android 13+ / iOS shows a prompt). False if they said no.
  Future<bool> requestPermission();

  Future<String?> token();

  Stream<String> get tokenRefresh;

  /// Data of a notification the student tapped while the app was in the background.
  Stream<Map<String, dynamic>> get opened;

  /// Data of the notification that launched the app from closed, if any.
  Future<Map<String, dynamic>?> initialOpen();

  /// Data of a push that arrived while the app was open (Android shows nothing by itself then).
  Stream<Map<String, dynamic>> get foreground;

  /// 'android' or 'ios', as the API expects (API doc 7.1).
  String get platformName;
}

class FirebasePushPlatform implements PushPlatform {
  FirebasePushPlatform({FirebaseOptions? options}) : _options = options ?? firebaseOptionsFromEnvironment();

  final FirebaseOptions? _options;
  FirebaseMessaging get _messaging => FirebaseMessaging.instance;

  @override
  String get platformName => defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'android';

  @override
  Future<bool> start() async {
    final options = _options;
    final mobile =
        !kIsWeb && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);
    if (options == null || !mobile) return false;
    try {
      if (Firebase.apps.isEmpty) await Firebase.initializeApp(options: options);
      return true;
    } catch (e) {
      debugPrint('Push disabled: Firebase could not start ($e)');
      return false;
    }
  }

  @override
  Future<bool> requestPermission() async {
    final settings = await _messaging.requestPermission();
    return settings.authorizationStatus == AuthorizationStatus.authorized ||
        settings.authorizationStatus == AuthorizationStatus.provisional;
  }

  // The classic FCM registration token: the backend sends to it with firebase-admin's messaging.send(token=...).
  // firebase_messaging 17 prefers register()/onRegistered, which yield installation IDs instead; switch when
  // the backend sends to those.
  @override
  // ignore: deprecated_member_use
  Future<String?> token() => _messaging.getToken();

  @override
  // ignore: deprecated_member_use
  Stream<String> get tokenRefresh => _messaging.onTokenRefresh;

  @override
  Stream<Map<String, dynamic>> get opened => FirebaseMessaging.onMessageOpenedApp.map((m) => m.data);

  @override
  Future<Map<String, dynamic>?> initialOpen() async => (await _messaging.getInitialMessage())?.data;

  @override
  Stream<Map<String, dynamic>> get foreground => FirebaseMessaging.onMessage.map((m) => m.data);
}
