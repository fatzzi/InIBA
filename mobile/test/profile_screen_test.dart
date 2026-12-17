import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:iniba/core/api_client.dart';
import 'package:iniba/features/feed/feed_model.dart';
import 'package:iniba/features/feed/feed_providers.dart';
import 'package:iniba/features/feed/feed_repository.dart';
import 'package:iniba/features/profile/profile_providers.dart';
import 'package:iniba/features/profile/profile_repository.dart';
import 'package:iniba/features/profile/profile_screen.dart';

const me = 1;

Future<FakeProfileRepository> pumpProfile(
  WidgetTester tester, {
  int? studentId,
  FakeProfileRepository? repo,
}) async {
  final fake = repo ?? FakeProfileRepository(latency: Duration.zero);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        currentStudentIdProvider.overrideWithValue(me),
        profileRepositoryProvider.overrideWithValue(fake),
        feedRepositoryProvider.overrideWithValue(
          FakeFeedRepository(latency: Duration.zero, posts: [
            Post(
              postId: 1045,
              author: const Author(studentId: 1, name: 'Fatima K.'),
              timestamp: DateTime.now().toUtc(),
              content: 'Opened from the grid',
            ),
          ]),
        ),
      ],
      child: MaterialApp(home: ProfileScreen(studentId: studentId)),
    ),
  );
  await tester.pumpAndSettle();
  return fake;
}

void main() {
  testWidgets('own profile shows name, pills, mood, bio, streak, tags and Edit', (tester) async {
    await pumpProfile(tester);

    expect(find.text('Fatima K.'), findsOneWidget);
    expect(find.text('2027 · Business · Debating Society'), findsOneWidget); // one line, as in wireframe 3.1
    for (final pill in ['#nightowl', '#chai', '7 day streak', 'Mood: ☕ need coffee']) {
      expect(find.widgetWithText(Pill, pill), findsOneWidget, reason: pill);
    }
    expect(find.text('Settings'), findsOneWidget);
    expect(find.byType(BackButton), findsNothing); // own profile is a tab, no back arrow
    expect(find.text('Mood: ☕ need coffee'), findsOneWidget);
    expect(find.text('spreadsheet enthusiast, tea over coffee.'), findsOneWidget);
    expect(find.text('7 day streak'), findsOneWidget);
    expect(find.text('Edit profile'), findsOneWidget);
    expect(find.text('Profile'), findsOneWidget); // app bar title for own profile
  });

  testWidgets("auto tags show next to the student's own tags (SCRUM-35)", (tester) async {
    await pumpProfile(tester);
    expect(find.byKey(const Key('auto-tag-on fire')), findsOneWidget);
    expect(find.widgetWithText(Pill, '✨ night owl'), findsOneWidget);
    expect(find.widgetWithText(Pill, '#nightowl'), findsOneWidget);
  });

  testWidgets('"Frequently found" lists the top zones (SCRUM-88)', (tester) async {
    await pumpProfile(tester);
    expect(find.byKey(const Key('frequently-found')), findsOneWidget);
    expect(find.text('Frequently found: Library, CED, AMAN Tower'), findsOneWidget);
  });

  testWidgets('"Frequently found" is hidden when the student has no tagged posts (SCRUM-88)', (tester) async {
    await pumpProfile(tester, studentId: 2); // Sara has no recent posts with a location tag
    expect(find.text('Sara A.'), findsWidgets); // the profile loaded (name in the app bar and header)
    expect(find.byKey(const Key('frequently-found')), findsNothing);
    expect(find.textContaining('Frequently found'), findsNothing);
  });

  testWidgets('passing your own id still counts as your profile', (tester) async {
    await pumpProfile(tester, studentId: me);
    expect(find.text('Edit profile'), findsOneWidget);
  });

  testWidgets("another student's profile has no edit control and no email", (tester) async {
    await pumpProfile(tester, studentId: 2);

    expect(find.text('Sara A.'), findsNWidgets(2)); // app bar + header
    expect(find.text('Mood: 😵 midterms'), findsOneWidget);
    expect(find.text('12 day streak'), findsOneWidget);
    expect(find.text('Edit profile'), findsNothing);
    expect(find.text('Settings'), findsNothing);
    expect(find.byIcon(Icons.edit_outlined), findsNothing);
    expect(find.textContaining('@'), findsNothing);
  });

  testWidgets('Edit profile opens the edit screen', (tester) async {
    await pumpProfile(tester);
    await tester.tap(find.text('Edit profile'));
    await tester.pumpAndSettle();
    expect(find.text('Change photo'), findsOneWidget);
    expect(find.text('Save'), findsOneWidget);
  });

  testWidgets('student with no posts shows an empty state', (tester) async {
    await pumpProfile(tester, studentId: 3);
    expect(find.text('Hamza K.'), findsNWidgets(2));
    expect(find.text('No posts yet'), findsOneWidget);
    await tester.tap(find.text('Text'));
    await tester.pumpAndSettle();
    expect(find.text('No posts yet'), findsOneWidget);
    expect(find.byKey(const Key('mood-pill')), findsNothing);
  });

  testWidgets('error state shows the message and Retry reloads', (tester) async {
    final repo = FakeProfileRepository(latency: Duration.zero, failWith: ApiException(500, 'Server is down'));
    await pumpProfile(tester, repo: repo);

    expect(find.text('Server is down'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);

    repo.failWith = null;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('Fatima K.'), findsOneWidget);
    expect(find.text('Retry'), findsNothing);
  });

  testWidgets('unknown student shows a 404 message', (tester) async {
    await pumpProfile(tester, studentId: 99);
    expect(find.text('Student not found'), findsOneWidget);
  });

  testWidgets('loading state shows a spinner', (tester) async {
    final repo = FakeProfileRepository(latency: const Duration(milliseconds: 100));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [profileRepositoryProvider.overrideWithValue(repo)],
        child: const MaterialApp(home: ProfileScreen()),
      ),
    );
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  // The fake gives student 1 45 posts, 20 per page; every third one (1045, 1042, ... 1003) has a photo.
  testWidgets('Photos tab shows photo posts; Text tab lists text posts', (tester) async {
    await pumpProfile(tester);

    expect(find.byKey(const Key('post-grid')), findsOneWidget);
    expect(find.byKey(const Key('post-1045')), findsOneWidget); // newest photo post
    expect(find.byKey(const Key('post-1044')), findsNothing); // a text post

    await tester.tap(find.text('Text'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('text-list')), findsOneWidget);
    expect(find.byKey(const Key('post-1044')), findsOneWidget);
    expect(find.descendant(of: find.byKey(const Key('post-1044')), matching: find.text('Chai at the cafeteria')),
        findsOneWidget);
    expect(find.byKey(const Key('post-1045')), findsNothing);
  });

  testWidgets('both tabs load later pages as you scroll', (tester) async {
    final repo = await pumpProfile(tester);

    await tester.scrollUntilVisible(find.byKey(const Key('post-1003')), 300,
        scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('post-1003')), findsOneWidget); // oldest photo, on page 3
    expect(repo.fetchPostsCalls, 2);

    await tester.tap(find.text('Text'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.byKey(const Key('post-1001')), 300,
        scrollable: find.byType(Scrollable).first);
    expect(find.byKey(const Key('post-1001')), findsOneWidget); // oldest post overall
    expect(repo.fetchPostsCalls, 2); // already loaded, nothing fetched twice
  });

  testWidgets('a failed next page shows retry and keeps loaded posts', (tester) async {
    final repo = FakeProfileRepository(latency: Duration.zero);
    await pumpProfile(tester, repo: repo);
    final before = repo.fetchPostsCalls;
    repo.failWith = ApiException(503, 'Try again later.');

    await tester.tap(find.text('Text'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.textContaining('Tap to retry'), 300,
        scrollable: find.byType(Scrollable).first);
    expect(repo.fetchPostsCalls, before + 1); // one failed attempt, no retry loop
    expect(find.byKey(const Key('post-1044')), findsNothing); // scrolled past, but...
    await tester.scrollUntilVisible(find.byKey(const Key('post-1044')), -300,
        scrollable: find.byType(Scrollable).first);
    expect(find.byKey(const Key('post-1044')), findsOneWidget); // ...loaded posts are still there

    repo.failWith = null;
    await tester.dragUntilVisible(find.textContaining('Tap to retry'), find.byType(Scrollable).first,
        const Offset(0, -300));
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -300)); // bring it fully into view
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Tap to retry'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Tap to retry'), findsNothing);
    expect(repo.fetchPostsCalls, greaterThan(before + 1));
  });

  testWidgets('tapping a post opens it in full (SCRUM-80)', (tester) async {
    await pumpProfile(tester);
    await tester.ensureVisible(find.byKey(const Key('post-1045')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('post-1045')));
    await tester.pumpAndSettle();
    expect(find.text('Post'), findsOneWidget); // the full post view's app bar
    expect(find.text('Opened from the grid'), findsOneWidget);
  });

  testWidgets('pull to refresh reloads the profile', (tester) async {
    final repo = await pumpProfile(tester);
    expect(repo.fetchProfileCalls, 1);
    await tester.fling(find.text('Fatima K.'), const Offset(0, 400), 1000);
    await tester.pumpAndSettle();
    expect(repo.fetchProfileCalls, 2);
    expect(find.text('Fatima K.'), findsOneWidget);
  });

  testWidgets('Settings opens the settings screen (SCRUM-70)', (tester) async {
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => const ProfileScreen()),
        GoRoute(
          path: '/settings',
          builder: (_, _) => const Scaffold(body: Text('settings page')),
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentStudentIdProvider.overrideWithValue(me),
          profileRepositoryProvider.overrideWithValue(FakeProfileRepository(latency: Duration.zero)),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    expect(find.text('settings page'), findsOneWidget);
  });

  test('a text post cut off by the API ends in an ellipsis', () {
    expect(textPostLabel('x' * kExcerptLen), '${'x' * kExcerptLen}…');
    expect(textPostLabel('short post'), 'short post');
  });
}
