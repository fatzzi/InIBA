// SCRUM-56: shared setup for the end-to-end tests in this folder.
//
// These tests run the REAL app (InibaApp, real router, real HTTP) on an Android emulator/phone or an iOS
// simulator/iPhone, against a real backend started with `python -m scripts.e2e_server` (see docs/e2e-tests.md).
// Only three things that live outside the app are replaced, because a test cannot tap the phone's own screens:
//   * the system camera  -> returns a generated JPEG (the upload, backend and feed are real),
//   * the camera permission prompt -> answered "allow",
//   * push notifications -> off (no Firebase prompt).
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
import 'package:permission_handler_platform_interface/permission_handler_platform_interface.dart';

import 'package:iniba/core/storage/secure_storage.dart';
import 'package:iniba/features/push/push_controller.dart' show pushPlatformProvider;
import 'package:iniba/features/push/push_platform.dart';
import 'package:iniba/main.dart';

/// Must match backend/scripts/e2e_server.py. Override with --dart-define if you change them there.
const e2eOtp = String.fromEnvironment('E2E_OTP', defaultValue: '123456');
const e2ePassword = String.fromEnvironment('E2E_PASSWORD', defaultValue: 'e2e-pass-123');

/// Sample students from backend/scripts/seed.py (domain khi.iba.edu.pk).
const saraEmail = 'sara.a@khi.iba.edu.pk'; // 2027, Business; has a Library post today
const hamzaEmail = 'hamza.k@khi.iba.edu.pk'; // 2026, Computer Science
const ayeshaEmail = 'ayesha.r@khi.iba.edu.pk'; // 2028, Economics

/// Unique per run, so tests never collide with data from an earlier run.
String uniqueTag() => DateTime.now().millisecondsSinceEpoch.toString();

/// Install the fakes for the phone's own screens. Call once in setUpAll.
Future<void> installDeviceFakes() async {
  ImagePickerPlatform.instance = FakeCamera(await _writeTestJpeg());
  PermissionHandlerPlatform.instance = AllowAllPermissions();
}

/// Start the app like a cold launch. [loggedOut] wipes the saved session first.
Future<void> launchApp(WidgetTester tester, {bool loggedOut = true}) async {
  if (loggedOut) await TokenStorage().clear();
  // A fresh ProviderScope = a fresh app process: nothing cached from the previous launch.
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pumpWidget(
    ProviderScope(
      key: UniqueKey(),
      overrides: [pushPlatformProvider.overrideWithValue(NoPush())],
      child: const InibaApp(),
    ),
  );
  await tester.pump();
}

/// Pump real time until [finder] shows up. Network calls take real time, so pumpAndSettle is not enough.
Future<void> waitFor(WidgetTester tester, Finder finder, {Duration timeout = const Duration(seconds: 30)}) async {
  final end = DateTime.now().add(timeout);
  while (finder.evaluate().isEmpty) {
    if (DateTime.now().isAfter(end)) {
      throw TestFailure('Timed out after ${timeout.inSeconds}s waiting for $finder');
    }
    await tester.pump(const Duration(milliseconds: 200));
  }
  await tester.pump(const Duration(milliseconds: 300));
}

/// Like [waitFor], for something further down a scrolling list. Lists only build what is on screen, and on a
/// small phone (or with the keyboard open) that can be very little, so scroll down while waiting.
Future<void> scrollTo(WidgetTester tester, Finder finder,
    {Finder? list, Duration timeout = const Duration(seconds: 30)}) async {
  FocusManager.instance.primaryFocus?.unfocus(); // the keyboard takes half a small screen
  await tester.pump(const Duration(milliseconds: 500));
  final scrollable = list ?? find.byType(ListView).last;
  final end = DateTime.now().add(timeout);
  while (finder.evaluate().isEmpty) {
    if (DateTime.now().isAfter(end)) {
      throw TestFailure('Timed out after ${timeout.inSeconds}s scrolling to $finder');
    }
    if (scrollable.evaluate().isNotEmpty) await tester.drag(scrollable, const Offset(0, -200));
    await tester.pump(const Duration(milliseconds: 300));
  }
  await tester.ensureVisible(finder);
  await tester.pump(const Duration(milliseconds: 300));
}

/// Wait until [finder] is gone.
Future<void> waitGone(WidgetTester tester, Finder finder, {Duration timeout = const Duration(seconds: 30)}) async {
  final end = DateTime.now().add(timeout);
  while (finder.evaluate().isNotEmpty) {
    if (DateTime.now().isAfter(end)) throw TestFailure('Timed out waiting for $finder to disappear');
    await tester.pump(const Duration(milliseconds: 200));
  }
}

/// Close the keyboard, scroll [finder] into view, tap it.
Future<void> tapOn(WidgetTester tester, Finder finder) async {
  FocusManager.instance.primaryFocus?.unfocus();
  await tester.pump(const Duration(milliseconds: 300));
  await tester.ensureVisible(finder);
  await tester.pump(const Duration(milliseconds: 300));
  await tester.tap(finder);
  await tester.pump(const Duration(milliseconds: 300));
}

Future<void> typeInto(WidgetTester tester, Finder field, String text) async {
  await tester.ensureVisible(field);
  await tester.enterText(field, text);
  await tester.pump(const Duration(milliseconds: 200));
}

/// A widget whose key starts with [prefix] (e.g. 'zone-') and that shows [label]. Ids differ per database,
/// names don't.
Finder keyedChip(String prefix, String label) => find.ancestor(
      of: find.text(label),
      matching: find.byWidgetPredicate((w) {
        final key = w.key;
        return key is ValueKey<String> && key.value.startsWith(prefix);
      }),
    );

/// Welcome -> Log In -> feed, as a seeded sample student.
Future<void> logIn(WidgetTester tester, String email) async {
  await waitFor(tester, find.text('Sign Up with IBA email'));
  await tapOn(tester, find.widgetWithText(OutlinedButton, 'Log In'));
  await waitFor(tester, find.byType(TextFormField));
  final fields = find.byType(TextFormField);
  await typeInto(tester, fields.at(0), email);
  await typeInto(tester, fields.at(1), e2ePassword);
  await tapOn(tester, find.widgetWithText(FilledButton, 'Log In'));
  await waitFor(tester, find.byKey(const Key('nav-post')));
}

/// Bottom tab by its label ('Feed', 'Search', 'Post', 'Profile').
Future<void> openTab(WidgetTester tester, String label) async {
  if (label == 'Post') return tapOn(tester, find.byKey(const Key('nav-post')));
  await tapOn(tester, find.text(label).first);
}

// ---------------------------------------------------------------------------------------------------------------
// Fakes for the phone's own screens

/// The system camera app: every photo is the same generated JPEG.
class FakeCamera extends ImagePickerPlatform {
  FakeCamera(this.path);
  final String path;
  int shots = 0;

  @override
  Future<XFile?> getImageFromSource({required ImageSource source, ImagePickerOptions options = const ImagePickerOptions()}) async {
    shots++;
    return XFile(path, mimeType: 'image/jpeg');
  }
}

/// Answers "Allow" to every permission prompt.
class AllowAllPermissions extends PermissionHandlerPlatform {
  @override
  Future<PermissionStatus> checkPermissionStatus(Permission permission) async => PermissionStatus.granted;

  @override
  Future<ServiceStatus> checkServiceStatus(Permission permission) async => ServiceStatus.enabled;

  @override
  Future<Map<Permission, PermissionStatus>> requestPermissions(List<Permission> permissions) async =>
      {for (final p in permissions) p: PermissionStatus.granted};

  @override
  Future<bool> shouldShowRequestPermissionRationale(Permission permission) async => false;

  @override
  Future<bool> openAppSettings() async => true;
}

/// Push notifications switched off (as when Firebase isn't configured).
class NoPush implements PushPlatform {
  @override
  Future<bool> start() async => false;
  @override
  Future<bool> requestPermission() async => false;
  @override
  Future<String?> token() async => null;
  @override
  Stream<String> get tokenRefresh => const Stream.empty();
  @override
  Stream<Map<String, dynamic>> get opened => const Stream.empty();
  @override
  Future<Map<String, dynamic>?> initialOpen() async => null;
  @override
  Stream<Map<String, dynamic>> get foreground => const Stream.empty();
  @override
  String get platformName => Platform.isIOS ? 'ios' : 'android';
}

Future<String> _writeTestJpeg() async {
  final image = img.Image(width: 480, height: 640);
  img.fill(image, color: img.ColorRgb8(30, 110, 200));
  final dir = await Directory.systemTemp.createTemp('iniba_e2e');
  final file = File('${dir.path}/photo.jpg');
  await file.writeAsBytes(img.encodeJpg(image, quality: 80));
  return file.path;
}
