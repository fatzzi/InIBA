// SCRUM-41: As a student, I want to scroll a feed of post cards and tap one to see it in full.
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
import 'package:iniba/features/feed/post_detail_screen.dart';
import 'package:iniba/features/profile/profile_providers.dart';
import 'package:iniba/features/profile/profile_repository.dart';
import 'package:iniba/screens/feed_screen.dart';

// The example item from docs/api-doc.pdf 4.1 / 4.4.
const docPost = {
  'postId': 301,
  'studentId': 12,
  'author': {
    'studentId': 12,
    'name': 'Student Name',
    'profilePhoto': 'https://cdn.iniba.pk/p/12.jpg',
  },
  'content': 'Library grind',
  'imageBack': 'https://cdn.iniba.pk/posts/301b.jpg',
  'imageFront': 'https://cdn.iniba.pk/posts/301f.jpg',
  'timestamp': '2026-10-05T14:30:00Z',
  'isRemoved': false,
  'isMoment': true,
  'locationTag': {'tagId': 1, 'zoneName': 'Library'},
  'reactionCount': 14,
  'commentCount': 2,
  'yourReaction': 'fire',
};

Future<FakeFeedRepository> pumpFeed(
  WidgetTester tester, {
  FakeFeedRepository? repo,
  VoidCallback? onCreatePost,
}) async {
  final fake = repo ?? FakeFeedRepository(latency: Duration.zero);
  // A phone-sized screen (390 x 844), like the wireframes.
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
      child: MaterialApp(home: FeedScreen(onCreatePost: onCreatePost)),
    ),
  );
  await tester.pumpAndSettle();
  return fake;
}

void main() {
  group('model', () {
    test('Post parses the API doc example', () {
      final p = Post.fromJson(docPost);
      expect(p.postId, 301);
      expect(p.author.name, 'Student Name');
      expect(p.timestamp, DateTime.utc(2026, 10, 5, 14, 30));
      expect(p.hasPhoto, isTrue);
      expect(p.isMoment, isTrue);
      expect(p.locationTag, const Zone(tagId: 1, zoneName: 'Library'));
      expect(p.reactionCount, 14);
      expect(p.commentCount, 2);
      expect(p.yourReaction, 'fire');
    });

    test('text-only post without a zone or reaction', () {
      final p = Post.fromJson({
        ...docPost,
        'imageBack': null,
        'imageFront': null,
        'locationTag': null,
        'yourReaction': null,
        'author': {'studentId': 12, 'name': null, 'profilePhoto': null},
      });
      expect(p.hasPhoto, isFalse);
      expect(p.locationTag, isNull);
      expect(p.yourReaction, isNull);
      expect(p.author.name, 'IBA student');
    });

    test('timeAgo', () {
      final now = DateTime.utc(2026, 11, 29, 12);
      expect(
        timeAgo(now.subtract(const Duration(seconds: 20)), now: now),
        'just now',
      );
      expect(
        timeAgo(now.subtract(const Duration(minutes: 2)), now: now),
        '2 min ago',
      );
      expect(
        timeAgo(now.subtract(const Duration(hours: 3)), now: now),
        '3 h ago',
      );
      expect(
        timeAgo(now.subtract(const Duration(days: 2)), now: now),
        '2 d ago',
      );
      expect(timeAgo(DateTime.utc(2026, 10, 5, 9), now: now), '5 Oct');
    });

    test(
      'HttpFeedRepository pages GET /feed and loads GET /posts/{id}',
      () async {
        final seen = <http.Request>[];
        final client = MockClient((req) async {
          seen.add(req);
          final body = req.url.path == '/feed'
              ? {
                  'isMore': true,
                  'items': [docPost],
                }
              : docPost;
          return http.Response(jsonEncode(body), 200);
        });
        final repo = HttpFeedRepository(
          ApiClient(baseUrl: 'http://x', token: 't', httpClient: client),
        );
        final page = await repo.fetchFeed(offset: 20);
        expect(page.isMore, isTrue);
        expect(page.items.single.postId, 301);
        expect(seen.first.url.queryParameters, {'offset': '20', 'limit': '20'});
        expect(seen.first.headers['Authorization'], 'Bearer t');
        expect((await repo.fetchPost(301)).content, 'Library grind');
        expect(seen.last.url.path, '/posts/301');
      },
    );

    test('a locked feed surfaces the 403 message', () async {
      final client = MockClient(
        (_) async => http.Response(
          jsonEncode({
            'code': 403,
            'message': 'Post something today to unlock the feed',
          }),
          403,
        ),
      );
      final repo = HttpFeedRepository(
        ApiClient(baseUrl: 'http://x', httpClient: client),
      );
      expect(
        repo.fetchFeed(offset: 0),
        throwsA(isA<ApiException>().having((e) => e.code, 'code', 403)),
      );
    });
  });

  group('feed screen', () {
    testWidgets('shows post cards with author, caption, zone and reactions', (
      tester,
    ) async {
      await pumpFeed(tester);
      final first = find.byKey(const Key('post-500'));
      expect(first, findsOneWidget);
      expect(
        find.descendant(of: first, matching: find.text('Sara A.')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: first, matching: find.text('Library grind begins')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: first, matching: find.text('Library')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: first, matching: find.textContaining('min ago')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: first, matching: find.text('🔥')),
        findsOneWidget,
      ); // your reaction
      final textPost = find.byKey(const Key('post-499'));
      expect(
        find.descendant(
          of: textPost,
          matching: find.text('anyone up for chai at the tower?'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: textPost, matching: find.text('🤍')),
        findsOneWidget,
      );
    });

    testWidgets(
      'scrolling to the end loads the next pages until there are no more',
      (tester) async {
        final repo = await pumpFeed(tester);
        expect(repo.requestedOffsets, [0]);
        for (var i = 0; i < 12; i++) {
          await tester.fling(
            find.byKey(const Key('feed-list')),
            const Offset(0, -3000),
            3000,
          );
          await tester.pumpAndSettle();
        }
        expect(repo.requestedOffsets, [0, 20, 40]);
        expect(
          find.byKey(const Key('post-456')),
          findsOneWidget,
        ); // the 45th and last post
        expect(find.byKey(const Key('feed-more-loading')), findsNothing);
      },
    );

    testWidgets('a failed next page keeps the posts and offers Try again', (
      tester,
    ) async {
      final repo = FakeFeedRepository(latency: Duration.zero)
        ..failNextPagesWith = ApiException(0, 'No connection.');
      await pumpFeed(tester, repo: repo);
      for (var i = 0; i < 6; i++) {
        await tester.fling(
          find.byKey(const Key('feed-list')),
          const Offset(0, -3000),
          3000,
        );
        await tester.pumpAndSettle();
      }
      expect(find.byKey(const Key('feed-more-error')), findsOneWidget);
      expect(find.text('No connection.'), findsOneWidget);
      expect(repo.requestedOffsets, [0, 20]); // no retry loop

      repo.failNextPagesWith = null;
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(repo.requestedOffsets, [0, 20, 20]);
      expect(find.byKey(const Key('feed-more-error')), findsNothing);
    });

    testWidgets(
      'tapping a card opens the full post with the front photo as an inset',
      (tester) async {
        await pumpFeed(tester);
        await tester.tap(find.text('Library grind begins').first);
        await tester.pumpAndSettle();
        expect(find.byType(PostDetailScreen), findsOneWidget);
        expect(find.text('Post'), findsOneWidget);
        expect(find.byKey(const Key('post-caption')), findsOneWidget);
        expect(find.byKey(const Key('image-main')), findsOneWidget);
        expect(find.byKey(const Key('image-inset')), findsOneWidget);
        expect(
          find.textContaining('Library ·'),
          findsOneWidget,
        ); // zone in the header, as in wireframe 2-2

        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(find.byType(FeedScreen), findsOneWidget);
      },
    );

    testWidgets('a text post opens without images', (tester) async {
      await pumpFeed(tester);
      await tester.tap(find.text('anyone up for chai at the tower?').first);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('image-main')), findsNothing);
      expect(find.text('anyone up for chai at the tower?'), findsOneWidget);
    });

    testWidgets('empty feed shows the empty state', (tester) async {
      var posted = 0;
      await pumpFeed(
        tester,
        repo: FakeFeedRepository(latency: Duration.zero, posts: []),
        onCreatePost: () => posted++,
      );
      expect(find.byKey(const Key('feed-empty')), findsOneWidget);
      await tester.tap(find.text('Post something'));
      expect(posted, 1);
    });

    testWidgets('locked feed explains why and opens the Post tab', (
      tester,
    ) async {
      var posted = 0;
      final repo = FakeFeedRepository(latency: Duration.zero)
        ..failWith = ApiException(
          403,
          'Post something today to unlock the feed',
        );
      await pumpFeed(tester, repo: repo, onCreatePost: () => posted++);
      expect(find.byKey(const Key('feed-locked')), findsOneWidget);
      expect(
        find.text('Post something today to unlock the feed'),
        findsOneWidget,
      );
      await tester.tap(find.text('Post now'));
      expect(posted, 1);
    });

    testWidgets('error state retries', (tester) async {
      final repo = FakeFeedRepository(latency: Duration.zero)
        ..failWith = ApiException(0, 'Could not reach the server.');
      await pumpFeed(tester, repo: repo);
      expect(find.byKey(const Key('feed-error')), findsOneWidget);
      repo.failWith = null;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('post-500')), findsOneWidget);
    });

    testWidgets('loading shows a spinner', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            feedRepositoryProvider.overrideWithValue(
              FakeFeedRepository(latency: const Duration(seconds: 1)),
            ),
          ],
          child: const MaterialApp(home: FeedScreen()),
        ),
      );
      expect(find.byKey(const Key('feed-loading')), findsOneWidget);
      await tester.pumpAndSettle(const Duration(seconds: 2));
    });

    testWidgets('pull to refresh reloads from the top', (tester) async {
      final repo = await pumpFeed(tester);
      await tester.fling(
        find.byKey(const Key('feed-list')),
        const Offset(0, 400),
        1000,
      );
      await tester.pumpAndSettle();
      expect(repo.requestedOffsets, [0, 0]);
    });
  });

  group('full post view', () {
    Future<void> openDetail(
      WidgetTester tester,
      FakeFeedRepository repo,
      int id,
    ) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [feedRepositoryProvider.overrideWithValue(repo)],
          child: MaterialApp(home: PostDetailScreen(postId: id)),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('a removed post says so', (tester) async {
      await openDetail(tester, FakeFeedRepository(latency: Duration.zero), 1);
      expect(find.text('This post was removed.'), findsOneWidget);
      expect(find.text('Retry'), findsNothing);
    });

    testWidgets('a network error offers Retry', (tester) async {
      final repo = FakeFeedRepository(latency: Duration.zero)
        ..failWith = ApiException(0, 'Could not reach the server.');
      await openDetail(tester, repo, 500);
      expect(find.text('Could not reach the server.'), findsOneWidget);
      repo.failWith = null;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('post-caption')), findsOneWidget);
    });
  });
}
