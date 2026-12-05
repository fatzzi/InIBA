// SCRUM-80: As a student, I want to open my daily timeline and any post from a profile.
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
import 'package:iniba/features/profile/profile_screen.dart';
import 'package:iniba/features/profile/timeline_view.dart';

const me = 1;

Future<FakeProfileRepository> pump(
  WidgetTester tester, {
  int? studentId,
  FakeProfileRepository? repo,
  List<Post>? feedPosts,
}) async {
  final fake = repo ?? FakeProfileRepository(latency: Duration.zero);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        currentStudentIdProvider.overrideWithValue(me),
        profileRepositoryProvider.overrideWithValue(fake),
        feedRepositoryProvider.overrideWithValue(
          FakeFeedRepository(
            latency: Duration.zero,
            posts: feedPosts ?? const [],
          ),
        ),
      ],
      child: MaterialApp(home: ProfileScreen(studentId: studentId)),
    ),
  );
  await tester.pumpAndSettle();
  return fake;
}

Future<void> openTimeline(WidgetTester tester) async {
  await tester.tap(find.text('Timeline'));
  await tester.pumpAndSettle();
}

void main() {
  group('model and repository', () {
    test('GET /profile/{id}/timeline is paged by days and parsed', () async {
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
                  'date': '2026-12-04',
                  'posts': [
                    {
                      'postId': 7,
                      'thumbnail': '/media/p/7.jpg',
                      'excerpt': null,
                      'timestamp': '2026-12-04T09:30:00Z',
                    },
                    {
                      'postId': 6,
                      'thumbnail': null,
                      'excerpt': 'chai?',
                      'timestamp': '2026-12-04T07:00:00Z',
                    },
                  ],
                },
              ],
            }),
            200,
          );
        }),
      );
      final page = await HttpProfileRepository(api)
          .fetchTimeline(12, offset: 14, limit: 14);
      expect(seen.url.path, '/profile/12/timeline');
      expect(seen.url.queryParameters, {'offset': '14', 'limit': '14'});
      expect(page.isMore, isTrue);
      final day = page.items.single;
      expect(day.date, DateTime(2026, 12, 4));
      expect(day.posts.map((p) => p.postId), [7, 6]);
      expect(day.posts.first.hasPhoto, isTrue);
      expect(day.posts.last.excerpt, 'chai?');
      expect(day.posts.first.timestamp, DateTime.utc(2026, 12, 4, 9, 30));
    });

    test('dayLabel says Today, Yesterday, then the date', () {
      final now = DateTime(2026, 12, 5, 10);
      expect(dayLabel(DateTime(2026, 12, 5), now: now), 'Today');
      expect(dayLabel(DateTime(2026, 12, 4), now: now), 'Yesterday');
      expect(dayLabel(DateTime(2026, 11, 30), now: now), 'Mon, 30 Nov');
    });
  });

  group('timeline tab', () {
    testWidgets('own profile: days newest first with their posts', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1170, 4000); // tall enough to build two days
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final repo = await pump(tester);
      expect(repo.timelineRequests, isEmpty); // loaded only when the tab opens
      await openTimeline(tester);
      expect(repo.timelineRequests, ['0:14']);
      expect(find.text('Today'), findsOneWidget);
      expect(find.text('Yesterday'), findsOneWidget);
      expect(find.byKey(const Key('timeline-list')), findsOneWidget);
      // Student 1 has 45 posts, 3 a day: the newest is 1045 and sits under Today.
      final today = tester.getTopLeft(find.text('Today')).dy;
      final first = tester.getTopLeft(find.byKey(const Key('post-1045'))).dy;
      final yesterday = tester.getTopLeft(find.text('Yesterday')).dy;
      expect(first, greaterThan(today));
      expect(first, lessThan(yesterday));
    });

    testWidgets("another student's profile shows their timeline too", (
      tester,
    ) async {
      await pump(tester, studentId: 2);
      await openTimeline(tester);
      expect(find.text('Today'), findsOneWidget);
      expect(find.byKey(const Key('post-2009')), findsOneWidget);
    });

    testWidgets('a student with no posts gets an empty state', (tester) async {
      await pump(tester, studentId: 3);
      await openTimeline(tester);
      expect(find.byKey(const Key('timeline-empty')), findsOneWidget);
    });

    testWidgets('more days load as you scroll, 14 at a time', (tester) async {
      final repo = FakeProfileRepository(
        latency: Duration.zero,
        postCounts: const {1: 90, 2: 0, 3: 0},
      );
      await pump(tester, repo: repo);
      await openTimeline(tester);
      expect(repo.timelineRequests, ['0:14']); // 90 posts / 3 = 30 days
      await tester.scrollUntilVisible(
        find.byKey(const Key('post-1003')),
        400,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(repo.timelineRequests, ['0:14', '14:14', '28:14']);
      expect(
        find.byKey(const Key('post-1003')),
        findsOneWidget,
      ); // the last post of the 30th day
    });

    testWidgets('an error offers Retry', (tester) async {
      final repo = FakeProfileRepository(latency: Duration.zero);
      await pump(tester, repo: repo);
      repo.failWith = ApiException(500, 'Server error');
      await openTimeline(tester);
      expect(find.byKey(const Key('timeline-error')), findsOneWidget);
      expect(find.text('Server error'), findsOneWidget);
      repo.failWith = null;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.text('Today'), findsOneWidget);
    });

    testWidgets('tapping a timeline post opens it in full', (tester) async {
      await pump(
        tester,
        feedPosts: [
          Post(
            postId: 1045,
            author: const Author(studentId: 1, name: 'Fatima K.'),
            timestamp: DateTime.now().toUtc(),
            content: 'Opened from the timeline',
          ),
        ],
      );
      await openTimeline(tester);
      await tester.tap(find.byKey(const Key('post-1045')));
      await tester.pumpAndSettle();
      expect(find.text('Opened from the timeline'), findsOneWidget);
    });

    testWidgets('a removed post says so instead of crashing', (tester) async {
      await pump(tester); // the feed fake has no post 1045
      await openTimeline(tester);
      await tester.tap(find.byKey(const Key('post-1045')));
      await tester.pumpAndSettle();
      expect(find.text('This post was removed.'), findsOneWidget);
    });
  });
}
