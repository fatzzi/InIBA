// SCRUM-87: As a student, I want to turn comments on or off for my post.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iniba/features/feed/comments_screen.dart';
import 'package:iniba/features/feed/feed_model.dart';
import 'package:iniba/features/feed/feed_providers.dart';
import 'package:iniba/features/feed/feed_repository.dart';

Post post({required bool commentsEnabled}) => Post(
  postId: 499,
  author: const Author(studentId: 2, name: 'Sara A.'),
  timestamp: DateTime.now().toUtc(),
  content: 'chai?',
  commentsEnabled: commentsEnabled,
);

Future<void> pumpComments(WidgetTester tester, Post p) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        feedRepositoryProvider.overrideWithValue(FakeFeedRepository(latency: Duration.zero)),
      ],
      child: MaterialApp(home: CommentsScreen(post: p)),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  test('Post reads commentsEnabled, defaulting to on', () {
    final base = {
      'postId': 1,
      'author': {'studentId': 2, 'name': 'Sara A.'},
      'timestamp': '2026-12-15T10:00:00Z',
    };
    expect(Post.fromJson(base).commentsEnabled, isTrue);
    expect(Post.fromJson({...base, 'commentsEnabled': false}).commentsEnabled, isFalse);
  });

  testWidgets('comments on: the comment box is shown', (tester) async {
    await pumpComments(tester, post(commentsEnabled: true));
    expect(find.byKey(const Key('comment-field')), findsOneWidget);
    expect(find.byKey(const Key('comments-off')), findsNothing);
  });

  testWidgets('comments off: no comment box, "Comments are off" instead', (tester) async {
    await pumpComments(tester, post(commentsEnabled: false));
    expect(find.byKey(const Key('comment-field')), findsNothing);
    expect(find.byKey(const Key('comment-send')), findsNothing);
    expect(find.text('Comments are off for this post'), findsOneWidget);
  });
}
