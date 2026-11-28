import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:iniba/core/storage/secure_storage.dart';
import 'package:iniba/features/auth/presentation/screens/login_screen.dart';
import 'package:iniba/features/auth/presentation/screens/signup_screen.dart';
import 'package:iniba/main.dart';

/// No saved login. The real flutter_secure_storage needs a phone, and in a
/// test it can hang, leaving the launch splash screen up forever (SCRUM-26).
class _NoSavedLogin extends TokenStorage {
  @override
  Future<String?> read() async => null;
  @override
  Future<void> save(String token) async {}
  @override
  Future<void> clear() async {}
}

Future<void> pumpApp(WidgetTester tester) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [tokenStorageProvider.overrideWithValue(_NoSavedLogin())],
      child: const InibaApp(),
    ),
  );
  await tester.pumpAndSettle(); // splash -> no saved login -> Welcome
}

void main() {
  testWidgets('Welcome screen shows app name and auth buttons', (
    WidgetTester tester,
  ) async {
    await pumpApp(tester);

    expect(find.text('InIBA'), findsOneWidget);
    expect(find.text('Log In'), findsOneWidget);
    expect(find.text('Sign Up with IBA email'), findsOneWidget);
  });

  testWidgets('Log In button opens Login screen', (
    WidgetTester tester,
  ) async {
    await pumpApp(tester);

    await tester.tap(find.text('Log In'));
    await tester.pumpAndSettle();

    expect(find.byType(LoginScreen), findsOneWidget);
  });

  testWidgets('Sign Up button opens SignUp screen', (
    WidgetTester tester,
  ) async {
    await pumpApp(tester);

    await tester.tap(find.text('Sign Up with IBA email'));
    await tester.pumpAndSettle();

    expect(find.byType(SignUpScreen), findsOneWidget);
  });
}
