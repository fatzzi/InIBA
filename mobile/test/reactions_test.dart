// SCRUM-46: As a student, I want to react to a post with an emoji and take my reaction back.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:iniba/core/api_client.dart';
import 'package:iniba/features/feed/feed_providers.dart';
import 'package:iniba/features/feed/feed_repository.dart';
import 'package:iniba/features/profile/profile_providers.dart';
import 'package:iniba/features/profile/profile_repository.dart';
import 'package:iniba/screens/feed_screen.dart';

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

/// The first card is post 500: 0 reactions in the sample data... except `yourReaction: fire`, count 0 (i*5%17).
Finder inCard(int id, Finder f) =>
    find.descendant(of: find.byKey(Key('post-$id')), matching: f);

void main() {
  group('repository (HTTP)', () {
    test('react sends POST {emoji} and parses the result', () async {
      late http.Request seen;
      final api = ApiClient(
        baseUrl: 'http://x',
        token: 't',
        httpClient: MockClient((req) async {
          seen = req;
          return http.Response(
            jsonEncode({
              'postId': 301,
              'reactionCount': 15,
              'yourReaction': 'fire',
            }),
            200,
          );
        }),
      );
      final r = await HttpFeedRepository(api).react(301, 'fire');
      expect(seen.method, 'POST');
      expect(seen.url.path, '/posts/301/reactions');
      expect(jsonDecode(seen.body), {'emoji': 'fire'});
      expect(seen.headers['Authorization'], 'Bearer t');
      expect(r.reactionCount, 15);
      expect(r.yourReaction, 'fire');
    });

    test('removeReaction sends DELETE and gets a null reaction', () async {
      late http.Request seen;
      final api = ApiClient(
        baseUrl: 'http://x',
        httpClient: MockClient((req) async {
          seen = req;
          return http.Response(
            jsonEncode({
              'postId': 301,
              'reactionCount': 14,
              'yourReaction': null,
            }),
            200,
          );
        }),
      );
      final r = await HttpFeedRepository(api).removeReaction(301);
      expect(seen.method, 'DELETE');
      expect(seen.url.path, '/posts/301/reactions');
      expect(r.reactionCount, 14);
      expect(r.yourReaction, isNull);
    });
  });

  group('feed card', () {
    testWidgets('react: the emoji and count show at once', (tester) async {
      final repo = await pump(tester);
      // Post 499 has no reaction yet (i=1: count 5).
      expect(inCard(499, find.text('🤍')), findsOneWidget);
      expect(inCard(499, find.byKey(const Key('reaction-count'))), findsOneWidget);
      await tester.tap(inCard(499, find.byKey(const Key('reaction-button'))));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('emoji-clap')), findsOneWidget);
      await tester.tap(find.byKey(const Key('emoji-clap')));
      await tester.pumpAndSettle();
      expect(repo.reactionCalls, ['react:499:clap']);
      expect(inCard(499, find.text('👏')), findsOneWidget);
      expect(
        tester
            .widget<Text>(inCard(499, find.byKey(const Key('reaction-count'))))
            .data,
        '6',
      );
    });

    testWidgets('change to another emoji keeps the count', (tester) async {
      final repo = await pump(tester);
      // Post 500 is already reacted with fire.
      expect(inCard(500, find.text('🔥')), findsOneWidget);
      final before = tester
          .widget<Text>(inCard(500, find.byKey(const Key('reaction-count'))))
          .data;
      await tester.tap(inCard(500, find.byKey(const Key('reaction-button'))));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('emoji-wow')));
      await tester.pumpAndSettle();
      expect(repo.reactionCalls, ['react:500:wow']);
      expect(inCard(500, find.text('😮')), findsOneWidget);
      expect(
        tester
            .widget<Text>(inCard(500, find.byKey(const Key('reaction-count'))))
            .data,
        before,
      );
    });

    testWidgets('tapping your own emoji takes it back', (tester) async {
      final repo = await pump(tester);
      await tester.tap(inCard(500, find.byKey(const Key('reaction-button'))));
      await tester.pumpAndSettle();
      expect(find.text('Tap your reaction again to take it back'), findsOneWidget);
      await tester.tap(find.byKey(const Key('emoji-fire')));
      await tester.pumpAndSettle();
      expect(repo.reactionCalls, ['remove:500']);
      expect(inCard(500, find.text('🤍')), findsOneWidget);
      expect(inCard(500, find.text('🔥')), findsNothing);
    });

    testWidgets('a failed call is rolled back and explained', (tester) async {
      final repo = FakeFeedRepository(latency: Duration.zero)
        ..failReactionsWith = ApiException(404, 'Post not found');
      await pump(tester, repo: repo);
      await tester.tap(inCard(499, find.byKey(const Key('reaction-button'))));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('emoji-heart')));
      await tester.pumpAndSettle();
      expect(find.text('Post not found'), findsOneWidget);
      expect(inCard(499, find.text('🤍')), findsOneWidget);
      expect(
        tester
            .widget<Text>(inCard(499, find.byKey(const Key('reaction-count'))))
            .data,
        '5',
      );
    });

    testWidgets('dismissing the picker changes nothing', (tester) async {
      final repo = await pump(tester);
      await tester.tap(inCard(499, find.byKey(const Key('reaction-button'))));
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(10, 10)); // the barrier
      await tester.pumpAndSettle();
      expect(repo.reactionCalls, isEmpty);
    });
  });
}
