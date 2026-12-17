// SCRUM-81: As a student, I want a FAQ and a way to send feedback from Settings, so that I can get help and
// report problems. Wireframes 5.7 and 5.8; Deliverable 3 6.2.8 and 6.2.11; Test Strategy SUP-01, SUP-02.
// Acceptance: FAQ loads without login; feedback sends and shows a confirmation; errors use {code, message}.
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:iniba/core/api_client.dart';
import 'package:iniba/core/storage/secure_storage.dart';
import 'package:iniba/features/auth/data/auth_repository.dart';
import 'package:iniba/features/settings/settings_screen.dart';
import 'package:iniba/features/support/feedback_screen.dart';
import 'package:iniba/features/support/help_faq_screen.dart';
import 'package:iniba/features/support/support_repository.dart';

import 'helpers/fake_jwt.dart';

class _Tokens extends TokenStorage {
  String? token = fakeJwt();
  @override
  Future<String?> read() async => token;
  @override
  Future<void> save(String t) async => token = t;
  @override
  Future<void> clear() async => token = null;
}

class _Auth extends AuthRepository {
  _Auth() : super(Dio());
  @override
  Future<bool> profileNeedsSetup(int studentId) async => false;
  @override
  Future<void> logout() async {}
}

Future<FakeSupportRepository> pumpApp(WidgetTester tester, Widget home, {FakeSupportRepository? repo}) async {
  tester.view.physicalSize = const Size(1170, 2532); // a 390 x 844 phone
  tester.view.devicePixelRatio = 3.0;
  addTearDown(tester.view.reset);
  final fake = repo ?? FakeSupportRepository(latency: Duration.zero);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        supportRepositoryProvider.overrideWithValue(fake),
        tokenStorageProvider.overrideWithValue(_Tokens()),
        authRepositoryProvider.overrideWithValue(_Auth()),
      ],
      child: MaterialApp(home: home),
    ),
  );
  await tester.pumpAndSettle();
  return fake;
}

void main() {
  group('Help & FAQ (wireframe 5.7)', () {
    testWidgets('Settings -> Help & FAQ shows the questions and answers', (tester) async {
      await pumpApp(tester, const SettingsScreen());

      await tester.tap(find.byKey(const Key('help-faq-tile')));
      await tester.pumpAndSettle();

      expect(find.byType(HelpFaqScreen), findsOneWidget);
      expect(find.text('What is IBA Moment?'), findsOneWidget);
      expect(find.text('A daily random time when everyone has 2 minutes to post.'), findsOneWidget);
      expect(find.text('Why only @khi.iba.edu.pk?'), findsOneWidget);
      expect(find.text('How do I report a post?'), findsOneWidget);
      expect(find.byKey(const Key('faq-contact')), findsNothing); // no SUPPORT_EMAIL yet
    });

    testWidgets('shows the contact email when the team has set one', (tester) async {
      await pumpApp(
        tester,
        const HelpFaqScreen(),
        repo: FakeSupportRepository(latency: Duration.zero, contactEmail: 'team@example.com'),
      );
      expect(find.byKey(const Key('faq-contact')), findsOneWidget);
      expect(find.text('team@example.com'), findsOneWidget);
    });

    testWidgets('a failed load shows the server message and Try again works', (tester) async {
      final repo = FakeSupportRepository(latency: Duration.zero)
        ..failWith = ApiException(0, 'Could not reach the server. Check your connection.');
      await pumpApp(tester, const HelpFaqScreen(), repo: repo);

      expect(find.byKey(const Key('faq-error')), findsOneWidget);
      expect(find.text('Could not reach the server. Check your connection.'), findsOneWidget);

      repo.failWith = null;
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.text('What is IBA Moment?'), findsOneWidget);
    });

    testWidgets('the Send feedback button opens the Feedback screen', (tester) async {
      await pumpApp(tester, const HelpFaqScreen());
      await tester.tap(find.byKey(const Key('faq-send-feedback')));
      await tester.pumpAndSettle();
      expect(find.byType(FeedbackScreen), findsOneWidget);
    });
  });

  group('Feedback (wireframe 5.8)', () {
    Future<FakeSupportRepository> openFromSettings(WidgetTester tester, {FakeSupportRepository? repo}) async {
      final fake = await pumpApp(tester, const SettingsScreen(), repo: repo);
      await tester.tap(find.byKey(const Key('send-feedback-tile')));
      await tester.pumpAndSettle();
      expect(find.byType(FeedbackScreen), findsOneWidget);
      return fake;
    }

    bool enabled(WidgetTester tester, String key) =>
        tester.widget<ButtonStyleButton>(find.byKey(Key(key))).onPressed != null;

    testWidgets('Send stays off until there is a rating or a message', (tester) async {
      await openFromSettings(tester);
      expect(find.text('How are you finding InIBA?'), findsOneWidget);
      expect(enabled(tester, 'feedback-send'), isFalse);
      expect(enabled(tester, 'feedback-send-top'), isFalse);

      await tester.enterText(find.byKey(const Key('feedback-message')), '   ');
      await tester.pump();
      expect(enabled(tester, 'feedback-send'), isFalse); // spaces only

      await tester.tap(find.byKey(const Key('star-3')));
      await tester.pump();
      expect(enabled(tester, 'feedback-send'), isTrue);
      expect(find.byIcon(Icons.star), findsNWidgets(3));
      expect(find.byIcon(Icons.star_border), findsNWidgets(2));
    });

    testWidgets('sending a rating and a message shows a confirmation and returns to Settings', (tester) async {
      final repo = await openFromSettings(tester);

      await tester.tap(find.byKey(const Key('star-4')));
      await tester.enterText(find.byKey(const Key('feedback-message')), 'Dark mode please');
      await tester.pump();
      await tester.tap(find.byKey(const Key('feedback-send')));
      await tester.pumpAndSettle();

      expect(repo.sent, [(4, 'Dark mode please')]);
      expect(find.byKey(const Key('feedback-sent')), findsOneWidget);
      expect(find.text('Thanks! Your feedback was sent.'), findsOneWidget);
      expect(find.byType(FeedbackScreen), findsNothing);
      expect(find.byType(SettingsScreen), findsOneWidget);
    });

    testWidgets('a message alone can be sent with the top Send button', (tester) async {
      final repo = await openFromSettings(tester);
      await tester.enterText(find.byKey(const Key('feedback-message')), 'Love it');
      await tester.pump();
      await tester.tap(find.byKey(const Key('feedback-send-top')));
      await tester.pumpAndSettle();
      expect(repo.sent, [(null, 'Love it')]);
    });

    testWidgets('tapping the same star again clears the rating', (tester) async {
      await openFromSettings(tester);
      await tester.tap(find.byKey(const Key('star-2')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('star-2')));
      await tester.pump();
      expect(find.byIcon(Icons.star), findsNothing);
      expect(enabled(tester, 'feedback-send'), isFalse);
    });

    testWidgets('a server error shows its message and keeps what was typed', (tester) async {
      final repo = FakeSupportRepository(latency: Duration.zero)
        ..failWith = ApiException(400, 'Invalid input: rating: Input should be less than or equal to 5');
      await openFromSettings(tester, repo: repo);

      await tester.tap(find.byKey(const Key('star-5')));
      await tester.enterText(find.byKey(const Key('feedback-message')), 'Great app');
      await tester.pump();
      await tester.tap(find.byKey(const Key('feedback-send')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('feedback-error')), findsOneWidget);
      expect(find.text('Invalid input: rating: Input should be less than or equal to 5'), findsOneWidget);
      expect(find.byType(FeedbackScreen), findsOneWidget); // still here
      expect(find.text('Great app'), findsOneWidget);
      expect(find.byKey(const Key('feedback-sent')), findsNothing);
    });

    testWidgets('Cancel goes back without sending', (tester) async {
      final repo = await openFromSettings(tester);
      await tester.tap(find.byKey(const Key('star-1')));
      await tester.tap(find.byKey(const Key('feedback-cancel')));
      await tester.pumpAndSettle();
      expect(repo.sent, isEmpty);
      expect(find.byType(SettingsScreen), findsOneWidget);
    });
  });

  group('HttpSupportRepository (API calls)', () {
    late http.Request seen;

    HttpSupportRepository repo({String? token, int status = 200, Map<String, Object?>? body}) =>
        HttpSupportRepository(
          ApiClient(
            baseUrl: 'http://test',
            token: token,
            httpClient: MockClient((req) async {
              seen = req;
              return http.Response(jsonEncode(body ?? {}), status, headers: {'content-type': 'application/json'});
            }),
          ),
        );

    test('GET /support/faq works without a token (SUP-01)', () async {
      final faq = await repo(body: {
        'contactEmail': 'team@example.com',
        'items': [
          {'question': 'Q?', 'answer': 'A.'},
        ],
      }).faq();

      expect(seen.method, 'GET');
      expect(seen.url.path, '/support/faq');
      expect(seen.headers.containsKey('Authorization'), isFalse);
      expect(faq.contactEmail, 'team@example.com');
      expect(faq.items.single.question, 'Q?');
    });

    test('POST /feedback sends the rating and the trimmed message with the token', () async {
      await repo(token: 'jwt', status: 201, body: {'feedbackId': 1, 'message': 'Thanks for your feedback!'})
          .sendFeedback(rating: 4, message: '  Nice  ');

      expect(seen.method, 'POST');
      expect(seen.url.path, '/feedback');
      expect(seen.headers['Authorization'], 'Bearer jwt');
      expect(jsonDecode(seen.body), {'rating': 4, 'message': 'Nice'});
    });

    test('POST /feedback leaves out what was not given', () async {
      await repo(token: 'jwt', status: 201, body: {'feedbackId': 1, 'message': 'ok'}).sendFeedback(rating: 2);
      expect(jsonDecode(seen.body), {'rating': 2});
    });

    test('errors come back as the server {code, message} (SUP-02: 401 without a token)', () async {
      await expectLater(
        repo(status: 401, body: {'code': 401, 'message': 'Not authenticated'}).sendFeedback(rating: 3),
        throwsA(isA<ApiException>()
            .having((e) => e.code, 'code', 401)
            .having((e) => e.message, 'message', 'Not authenticated')),
      );
    });
  });
}
