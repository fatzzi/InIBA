// SCRUM-47: As a student, I want to open a post's comments and add my own.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:iniba/core/api_client.dart';
import 'package:iniba/features/feed/feed_model.dart';
import 'package:iniba/features/feed/feed_providers.dart';
import 'package:iniba/features/feed/feed_repository.dart';
import 'package:iniba/features/profile/profile_providers.dart';
import 'package:iniba/features/profile/profile_repository.dart';
import 'package:iniba/screens/feed_screen.dart';

Comment comment(int id, String text, {int postId = 499}) => Comment(
  commentId: id,
  postId: postId,
  author: Author(studentId: 2, name: 'Sara A.'),
  text: text,
  timestamp: DateTime.now().toUtc().subtract(const Duration(minutes: 5)),
);

Future<FakeFeedRepository> pump(
  WidgetTester tester, {
  FakeFeedRepository? repo,
}) async {
  final fake = repo ?? FakeFeedRepository(latency: Duration.zero);
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        feedRepositoryProvider.overrideWithValue(fake),
        profileRepositoryProvider.overrideWithValue(
          FakeProfileRepository(latency: Duration.zero),
        ),
        currentStudentIdProvider.overrideWithValue(1),
      ],
      child: const MaterialApp(home: FeedScreen()),
    ),
  );
  await tester.pumpAndSettle();
  return fake;
}

Finder inCard(int id, Finder f) =>
    find.descendant(of: find.byKey(Key('post-$id')), matching: f);

Future<void> openComments(WidgetTester tester, int postId) async {
  await tester.tap(inCard(postId, find.byKey(const Key('comments-button'))));
  await tester.pumpAndSettle();
}

void main() {
  group('repository (HTTP)', () {
    test('fetchComments pages GET and parses the API doc example', () async {
      late http.Request seen;
      final api = ApiClient(
        baseUrl: 'http://x',
        httpClient: MockClient((req) async {
          seen = req;
          return http.Response(
            jsonEncode({
              'isMore': true,
              'items': [
                {
                  'commentId': 88,
                  'postId': 301,
                  'studentId': 15,
                  'author': {
                    'studentId': 15,
                    'name': 'Another Student',
                    'profilePhoto': 'https://cdn.iniba.pk/p/15.jpg',
                  },
                  'text': 'Same table tomorrow?',
                  'timestamp': '2026-10-05T14:41:00Z',
                },
              ],
            }),
            200,
          );
        }),
      );
      final page = await HttpFeedRepository(api)
          .fetchComments(301, offset: 20, limit: 20);
      expect(seen.method, 'GET');
      expect(seen.url.path, '/posts/301/comments');
      expect(seen.url.queryParameters, {'offset': '20', 'limit': '20'});
      expect(page.isMore, isTrue);
      expect(page.items.single.author.name, 'Another Student');
      expect(page.items.single.timestamp, DateTime.utc(2026, 10, 5, 14, 41));
    });

    test('addComment sends POST {text}', () async {
      late http.Request seen;
      final api = ApiClient(
        baseUrl: 'http://x',
        httpClient: MockClient((req) async {
          seen = req;
          return http.Response(
            jsonEncode({
              'commentId': 88,
              'postId': 301,
              'studentId': 15,
              'author': {'studentId': 15, 'name': 'A', 'profilePhoto': null},
              'text': 'hi',
              'timestamp': '2026-10-05T14:41:00Z',
            }),
            201,
          );
        }),
      );
      final c = await HttpFeedRepository(api).addComment(301, 'hi');
      expect(seen.method, 'POST');
      expect(seen.url.path, '/posts/301/comments');
      expect(jsonDecode(seen.body), {'text': 'hi'});
      expect(c.commentId, 88);
    });
  });

  group('comments screen', () {
    testWidgets('tapping the count opens the thread, oldest first', (
      tester,
    ) async {
      final repo = FakeFeedRepository(latency: Duration.zero)
        ..comments[499] = [comment(1, 'first one'), comment(2, 'second one')];
      await pump(tester, repo: repo);
      await openComments(tester, 499);
      expect(find.text('Comments'), findsOneWidget);
      expect(find.text('first one'), findsOneWidget);
      expect(find.text('second one'), findsOneWidget);
      expect(find.text('Sara A.'), findsNWidgets(2));
      expect(
        tester.getTopLeft(find.text('first one')).dy,
        lessThan(tester.getTopLeft(find.text('second one')).dy),
      );
    });

    testWidgets('an empty thread says so', (tester) async {
      await pump(tester);
      await openComments(tester, 499);
      expect(find.byKey(const Key('comments-empty')), findsOneWidget);
    });

    testWidgets('adding a comment shows it and raises the count', (
      tester,
    ) async {
      await pump(tester);
      final before = tester
          .widget<Text>(inCard(499, find.byKey(const Key('comment-count'))))
          .data;
      await openComments(tester, 499);
      await tester.enterText(
        find.byKey(const Key('comment-field')),
        '  Same table tomorrow?  ',
      );
      await tester.tap(find.byKey(const Key('comment-send')));
      await tester.pumpAndSettle();
      expect(find.text('Same table tomorrow?'), findsOneWidget);
      expect(find.byKey(const Key('comments-empty')), findsNothing);
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('comment-field')))
            .controller!
            .text,
        '',
      );
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<Text>(inCard(499, find.byKey(const Key('comment-count'))))
            .data,
        '${int.parse(before!) + 1}',
      );
    });

    testWidgets('a blank comment is not sent', (tester) async {
      final repo = await pump(tester);
      await openComments(tester, 499);
      await tester.enterText(find.byKey(const Key('comment-field')), '   ');
      await tester.tap(find.byKey(const Key('comment-send')));
      await tester.pumpAndSettle();
      expect(repo.comments[499], isNull);
    });

    testWidgets('a failed comment keeps the text and explains', (tester) async {
      final repo = FakeFeedRepository(latency: Duration.zero);
      await pump(tester, repo: repo);
      await openComments(tester, 499);
      repo.failCommentsWith = ApiException(404, 'Post not found');
      await tester.enterText(find.byKey(const Key('comment-field')), 'hello');
      await tester.tap(find.byKey(const Key('comment-send')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('comment-error')), findsOneWidget);
      expect(find.text('Post not found'), findsOneWidget);
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('comment-field')))
            .controller!
            .text,
        'hello',
      );
    });

    testWidgets('a long thread loads more on request', (tester) async {
      final repo = FakeFeedRepository(latency: Duration.zero)
        ..comments[499] = [for (var i = 0; i < 25; i++) comment(i + 1, 'c$i')];
      await pump(tester, repo: repo);
      await openComments(tester, 499);
      expect(find.text('c0'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byKey(const Key('comments-more')),
        300,
        scrollable: find.descendant(
          of: find.byKey(const Key('comments-list')),
          matching: find.byType(Scrollable),
        ),
      );
      await tester.tap(find.byKey(const Key('comments-more')));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('c24'),
        300,
        scrollable: find.descendant(
          of: find.byKey(const Key('comments-list')),
          matching: find.byType(Scrollable),
        ),
      );
      expect(find.text('c24'), findsOneWidget);
      expect(find.byKey(const Key('comments-more')), findsNothing);
    });

    testWidgets('a load error offers Retry', (tester) async {
      final repo = FakeFeedRepository(latency: Duration.zero)
        ..failCommentsWith = ApiException(500, 'Server error');
      await pump(tester, repo: repo);
      await openComments(tester, 499);
      expect(find.byKey(const Key('comments-error')), findsOneWidget);
      repo.failCommentsWith = null;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('comments-empty')), findsOneWidget);
    });
  });
}
