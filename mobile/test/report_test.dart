// SCRUM-50: As a student, I want to report a post or a student with a reason, so
// that the team can deal with harmful content.
// Deliverable 3 use case 4.4.6 and FR 6.2.10; API doc 5.5 and 3.9; wireframes 5.3 and 5.4.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:iniba/core/api_client.dart';
import 'package:iniba/features/feed/feed_model.dart';
import 'package:iniba/features/feed/post_card.dart';
import 'package:iniba/features/reports/report_flow.dart';
import 'package:iniba/features/reports/report_repository.dart';

/// A text post, so no images need loading.
final textPost = Post.fromJson({
  'postId': 301,
  'author': {'studentId': 12, 'name': 'Hamza K.', 'profilePhoto': null},
  'timestamp': '2026-12-02T14:30:00Z',
  'content': 'Anyone up for chai?',
  'imageBack': null,
  'imageFront': null,
  'isMoment': false,
  'locationTag': null,
  'reactionCount': 0,
  'commentCount': 0,
  'yourReaction': null,
});

Future<FakeReportRepository> pump(WidgetTester tester, Widget child, {FakeReportRepository? repo}) async {
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3.0;
  addTearDown(tester.view.reset);
  final fake = repo ?? FakeReportRepository(latency: Duration.zero);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [reportRepositoryProvider.overrideWithValue(fake)],
      child: MaterialApp(home: Scaffold(body: Center(child: child))),
    ),
  );
  await tester.pumpAndSettle();
  return fake;
}

/// A button that starts the flow, standing in for the "···" menu.
Widget starter(ReportTarget target, int id) => Builder(
  builder: (context) => TextButton(
    onPressed: () => startReport(context, target, id),
    child: const Text('start'),
  ),
);

Future<void> openDialog(WidgetTester tester) async {
  await tester.tap(find.text('start'));
  await tester.pumpAndSettle();
}

Future<void> tapReport(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('report-send')));
  await tester.pumpAndSettle();
}

void main() {
  group('Report a post (wireframe 5.3 / 5.4, API doc 5.5)', () {
    testWidgets('dialog lists the four reasons, first one selected', (tester) async {
      await pump(tester, starter(ReportTarget.post, 301));
      await openDialog(tester);

      expect(find.text('Report this post'), findsOneWidget);
      for (final r in kReportReasons) {
        expect(find.text(r), findsOneWidget);
      }
      final first = tester.widget<RadioListTile<String>>(find.byKey(const Key('report-reason-Inappropriate content')));
      expect(first.value, first.groupValue);
      expect(find.text('Cancel'), findsOneWidget);
      expect(find.text('Report'), findsOneWidget);
    });

    testWidgets('Cancel closes without reporting', (tester) async {
      final repo = await pump(tester, starter(ReportTarget.post, 301));
      await openDialog(tester);

      await tester.tap(find.byKey(const Key('report-cancel')));
      await tester.pumpAndSettle();

      expect(repo.sent, isEmpty);
      expect(find.text('Report this post'), findsNothing);
      expect(find.text('start'), findsOneWidget);
    });

    testWidgets('sends the chosen reason, thanks the student, and goes back', (tester) async {
      final repo = await pump(tester, starter(ReportTarget.post, 301));
      await openDialog(tester);

      await tester.tap(find.text('Spam'));
      await tester.pump();
      await tapReport(tester);

      expect(repo.sent, [(ReportTarget.post, 301, 'Spam')]);
      expect(find.text("Thanks, we'll take a look"), findsOneWidget);
      expect(find.text('The post stays visible until the team reviews it.'), findsOneWidget);

      await tester.tap(find.text('Back to feed'));
      await tester.pumpAndSettle();
      expect(find.text('start'), findsOneWidget);
    });

    testWidgets('a second report while the first is pending: "You\'ve already reported this" (409)', (tester) async {
      final repo = await pump(tester, starter(ReportTarget.post, 301));
      await openDialog(tester);
      await tapReport(tester);
      await tester.tap(find.text('Back to feed'));
      await tester.pumpAndSettle();

      await openDialog(tester);
      await tapReport(tester);

      expect(repo.sent, hasLength(1));
      expect(find.text("You've already reported this"), findsOneWidget);
      expect(find.text('Back to feed'), findsOneWidget);
    });

    testWidgets('other errors stay on the dialog so the student can try again', (tester) async {
      final repo = FakeReportRepository(latency: Duration.zero)
        ..failWith = ApiException(0, 'Could not reach the server. Check your connection.');
      await pump(tester, starter(ReportTarget.post, 301), repo: repo);
      await openDialog(tester);

      await tapReport(tester);
      expect(find.byKey(const Key('report-error')), findsOneWidget);
      expect(find.text('Report this post'), findsOneWidget);

      repo.failWith = null;
      await tapReport(tester);
      expect(find.text("Thanks, we'll take a look"), findsOneWidget);
    });

    testWidgets('every post card has the "···" menu with Report post (use case 4.4.6)', (tester) async {
      final repo = await pump(tester, PostCard(post: textPost, onTap: () {}));

      await tester.tap(find.byKey(const Key('post-menu-301')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Report post'));
      await tester.pumpAndSettle();
      expect(find.text('Report this post'), findsOneWidget);

      await tester.tap(find.text('Harassment or bullying'));
      await tester.pump();
      await tapReport(tester);
      expect(repo.sent, [(ReportTarget.post, 301, 'Harassment or bullying')]);
    });
  });

  group('Report a student (API doc 3.9)', () {
    testWidgets('uses the same reasons and says the account stays active', (tester) async {
      final repo = await pump(tester, starter(ReportTarget.student, 12));
      await openDialog(tester);

      expect(find.text('Report this student'), findsOneWidget);
      await tapReport(tester);

      expect(repo.sent, [(ReportTarget.student, 12, 'Inappropriate content')]);
      expect(find.text('The account stays active until the team reviews it.'), findsOneWidget);
      expect(find.text('Back to profile'), findsOneWidget);
    });

    testWidgets('the profile "···" menu opens the student report', (tester) async {
      await pump(tester, const ReportStudentButton(studentId: 12));

      await tester.tap(find.byKey(const Key('profile-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Report student'));
      await tester.pumpAndSettle();

      expect(find.text('Report this student'), findsOneWidget);
    });
  });

  group('HttpReportRepository (API doc 5.5 / 3.9)', () {
    Future<(http.Request, int)> send(ReportTarget target, int id, {int status = 200, String? body}) async {
      late http.Request seen;
      final client = MockClient((req) async {
        seen = req;
        return http.Response(
          body ?? jsonEncode({'reportId': 9, 'message': 'Report submitted'}),
          status,
          headers: {'content-type': 'application/json'},
        );
      });
      final repo = HttpReportRepository(ApiClient(baseUrl: 'http://test', token: 'jwt', httpClient: client));
      final reportId = await repo.report(target, id, 'Spam');
      return (seen, reportId);
    }

    test('post report: POST /posts/{id}/report with the reason', () async {
      final (req, reportId) = await send(ReportTarget.post, 301);
      expect(req.method, 'POST');
      expect(req.url.path, '/posts/301/report');
      expect(jsonDecode(req.body), {'reason': 'Spam'});
      expect(req.headers['Authorization'], 'Bearer jwt');
      expect(reportId, 9);
    });

    test('student report: POST /students/{id}/report', () async {
      final (req, _) = await send(ReportTarget.student, 12);
      expect(req.url.path, '/students/12/report');
    });

    test('409 comes back as an ApiException with code 409', () async {
      await expectLater(
        send(
          ReportTarget.post,
          301,
          status: 409,
          body: jsonEncode({'code': 409, 'message': "You've already reported this post"}),
        ),
        throwsA(isA<ApiException>().having((e) => e.code, 'code', 409)),
      );
    });
  });
}
