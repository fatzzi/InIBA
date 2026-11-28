// SCRUM-77: As a new student, I want my profile details saved when I tap
// Continue, so that I don't have to enter them again.
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iniba/core/storage/secure_storage.dart';
import 'package:iniba/features/auth/data/auth_repository.dart';
import 'package:iniba/features/auth/presentation/auth_controller.dart';
import 'package:iniba/features/auth/presentation/screens/profile_setup_screen.dart';
import 'package:iniba/features/profile/photo_crop.dart';

import 'helpers/fake_jwt.dart';

final photo = Uint8List.fromList([1, 2, 3]);
final nextYear = '${DateTime.now().year + 1}';

class FakeTokenStorage extends TokenStorage {
  FakeTokenStorage(this.token);
  String? token;
  @override
  Future<String?> read() async => token;
  @override
  Future<void> save(String t) async => token = t;
  @override
  Future<void> clear() async => token = null;
}

class SavedProfile {
  SavedProfile(this.studentId, this.batch, this.department, this.societies, this.photo);
  final int studentId;
  final String batch;
  final String department;
  final List<String> societies;
  final Uint8List? photo;
}

class FakeAuthRepository extends AuthRepository {
  FakeAuthRepository() : super(Dio());
  final saved = <SavedProfile>[];
  AuthException? saveError;

  @override
  Future<bool> profileNeedsSetup(int studentId) async => true;

  @override
  Future<void> saveProfile({
    required int studentId,
    required String batch,
    required String department,
    required List<String> societies,
    Uint8List? photoJpeg,
  }) async {
    if (saveError != null) throw saveError!;
    saved.add(SavedProfile(studentId, batch, department, societies, photoJpeg));
  }
}

Future<(ProviderContainer, FakeAuthRepository)> pumpSetup(WidgetTester tester) async {
  final repo = FakeAuthRepository();
  final container = ProviderContainer(
    overrides: [
      tokenStorageProvider.overrideWithValue(FakeTokenStorage(fakeJwt(studentId: 12))),
      authRepositoryProvider.overrideWithValue(repo),
      photoPickerProvider.overrideWithValue(() async => photo),
      photoCropperProvider.overrideWithValue((_, bytes) async => bytes),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: ProfileSetupScreen()),
    ),
  );
  await tester.pumpAndSettle(); // launch check: logged in as 12, setup needed
  expect(container.read(authProvider).needsProfileSetup, isTrue);
  return (container, repo);
}

Future<void> fillIn(WidgetTester tester, {bool withPhoto = true}) async {
  if (withPhoto) {
    await tester.tap(find.byKey(const Key('setup-photo')));
    await tester.pumpAndSettle();
  }
  await tester.enterText(find.byKey(const Key('setup-batch')), nextYear);
  await tester.enterText(find.byKey(const Key('setup-department')), ' Computer Science ');
  await tester.ensureVisible(find.byKey(const Key('setup-society-IEEE')));
  await tester.tap(find.byKey(const Key('setup-society-IEEE')));
  await tester.pump();
}

Future<void> tapContinue(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('setup-continue')));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Continue saves photo, batch, department and societies', (tester) async {
    final (container, repo) = await pumpSetup(tester);

    await fillIn(tester);
    await tapContinue(tester);

    expect(repo.saved, hasLength(1));
    final s = repo.saved.single;
    expect(s.studentId, 12);
    expect(s.batch, nextYear);
    expect(s.department, 'Computer Science');
    expect(s.societies, ['IEEE']);
    expect(s.photo, photo);
    // Router now opens the feed.
    expect(container.read(authProvider).needsProfileSetup, isFalse);
  });

  testWidgets('nothing is sent until the required fields are filled', (tester) async {
    final (container, repo) = await pumpSetup(tester);

    await tapContinue(tester);

    expect(repo.saved, isEmpty);
    expect(find.text('Please add a photo.'), findsOneWidget);
    expect(find.text('Required.'), findsNWidgets(2));
    expect(container.read(authProvider).needsProfileSetup, isTrue);
  });

  testWidgets('a photo is required', (tester) async {
    final (_, repo) = await pumpSetup(tester);

    await fillIn(tester, withPhoto: false);
    await tapContinue(tester);

    expect(repo.saved, isEmpty);
    expect(find.text('Please add a photo.'), findsOneWidget);
  });

  testWidgets('a bad batch year is caught before sending', (tester) async {
    final (_, repo) = await pumpSetup(tester);
    await fillIn(tester);

    await tester.enterText(find.byKey(const Key('setup-batch')), '1990');
    await tapContinue(tester);

    expect(repo.saved, isEmpty);
    expect(find.textContaining('graduating year'), findsWidgets);
  });

  testWidgets('if saving fails, the error shows and nothing typed is lost', (tester) async {
    final (container, repo) = await pumpSetup(tester);
    repo.saveError = AuthException('Unknown society: IEEE.', statusCode: 400);

    await fillIn(tester);
    await tapContinue(tester);

    expect(find.text('Unknown society: IEEE.'), findsOneWidget);
    expect(container.read(authProvider).needsProfileSetup, isTrue);
    expect(find.text(nextYear), findsOneWidget);
    expect(find.text(' Computer Science '), findsOneWidget);

    // Tapping Continue again works once the problem is gone.
    repo.saveError = null;
    await tapContinue(tester);
    expect(repo.saved, hasLength(1));
    expect(container.read(authProvider).needsProfileSetup, isFalse);
  });

  group('AuthRepository.saveProfile', () {
    test('PATCHes /profile/{id} as multipart with societies as a JSON array', () async {
      RequestOptions? sent;
      final dio = Dio(BaseOptions(baseUrl: 'http://test'))
        ..httpClientAdapter = _OkAdapter((o) => sent = o);

      await AuthRepository(dio).saveProfile(
        studentId: 12,
        batch: ' 2027 ',
        department: 'CS',
        societies: ['IEEE', 'Drama Society'],
        photoJpeg: photo,
      );

      expect(sent!.method, 'PATCH');
      expect(sent!.path, '/profile/12');
      final form = sent!.data as FormData;
      final fields = Map.fromEntries(form.fields);
      expect(fields['batch'], '2027');
      expect(fields['department'], 'CS');
      expect(jsonDecode(fields['societies']!), ['IEEE', 'Drama Society']);
      expect(form.files.single.key, 'profilePhoto');
    });
  });
}

class _OkAdapter implements HttpClientAdapter {
  _OkAdapter(this.onFetch);
  final void Function(RequestOptions) onFetch;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    onFetch(options);
    return ResponseBody.fromString(
      jsonEncode({'studentId': 12}),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
