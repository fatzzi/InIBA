// SCRUM-38: As a student, I want to optionally share a "Spotted at" location on
// my profile, so that friends know where on campus to find me.
// Wireframe 3.8; API doc 4.6 GET /locations, 4.7 GET /spotted-at, 4.8 PUT /spotted-at.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iniba/core/api_client.dart';
import 'package:iniba/features/profile/profile_providers.dart';
import 'package:iniba/features/spotted/spotted_repository.dart';
import 'package:iniba/features/spotted/spotted_screen.dart';

final now = DateTime.utc(2026, 11, 29, 14, 30);

SpottedEntry entry(int id, String name, int tagId, String zone, int minutesAgo) {
  final since = now.subtract(Duration(minutes: minutesAgo));
  return SpottedEntry(
    studentId: id,
    name: name,
    tagId: tagId,
    zoneName: zone,
    since: since,
    expiresAt: since.add(const Duration(hours: 2)),
  );
}

FakeSpottedRepository fakeRepo({List<SpottedEntry>? entries}) => FakeSpottedRepository(
  entries: entries ?? [entry(2, 'Sara A.', 1, 'Library', 5), entry(3, 'Hamza K.', 3, 'AMAN Tower', 20)],
  me: 1,
  meName: 'Fatima K.',
  latency: Duration.zero,
  clock: () => now,
);

Future<void> pumpScreen(WidgetTester tester, FakeSpottedRepository repo) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        spottedRepositoryProvider.overrideWithValue(repo),
        currentStudentIdProvider.overrideWithValue(1),
      ],
      child: MaterialApp(home: SpottedScreen(now: () => now)),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> scrollTo(WidgetTester tester, Key key) async {
  await tester.scrollUntilVisible(find.byKey(key), 200, scrollable: find.byType(Scrollable).first);
}

void main() {
  group('spottedAgo', () {
    test('matches the wireframe wording', () {
      expect(spottedAgo(now.subtract(const Duration(seconds: 20)), now), 'just now');
      expect(spottedAgo(now.subtract(const Duration(minutes: 5)), now), '5 min ago');
      expect(spottedAgo(now.subtract(const Duration(minutes: 60)), now), '1 h ago');
      expect(spottedAgo(now.subtract(const Duration(minutes: 95)), now), '1 h 35 min ago');
    });
  });

  testWidgets('ticker lists who is where, newest first (wireframe 3.8)', (tester) async {
    await pumpScreen(tester, fakeRepo());

    expect(find.text('Campus ticker: where friends were last seen'), findsOneWidget);
    expect(find.text('Sara A.'), findsOneWidget);
    expect(find.text('Library · 5 min ago'), findsOneWidget);
    expect(find.text('Hamza K.'), findsOneWidget);
    expect(find.text('AMAN Tower · 20 min ago'), findsOneWidget);
    final sara = tester.getTopLeft(find.text('Sara A.')).dy;
    final hamza = tester.getTopLeft(find.text('Hamza K.')).dy;
    expect(sara, lessThan(hamza));
  });

  testWidgets('expired entries (over 2 hours) are not shown', (tester) async {
    await pumpScreen(tester, fakeRepo(entries: [entry(2, 'Sara A.', 1, 'Library', 121)]));

    expect(find.text('Sara A.'), findsNothing);
    expect(find.byKey(const Key('spotted-empty')), findsOneWidget);
  });

  testWidgets('zones come from the preset list (GET /locations)', (tester) async {
    await pumpScreen(tester, fakeRepo());

    for (final z in FakeSpottedRepository.sampleZones) {
      expect(find.widgetWithText(ChoiceChip, z.zoneName), findsOneWidget);
    }
  });

  testWidgets('Set my spot is disabled until a zone is picked', (tester) async {
    final repo = fakeRepo();
    await pumpScreen(tester, repo);

    await scrollTo(tester, const Key('set-my-spot'));
    final button = tester.widget<FilledButton>(find.byKey(const Key('set-my-spot')));
    expect(button.onPressed, isNull);
    expect(repo.statusCalls, isEmpty);
  });

  testWidgets('picking a zone and tapping Set my spot sends only the zone id', (tester) async {
    final repo = fakeRepo();
    await pumpScreen(tester, repo);

    await tester.tap(find.byKey(const Key('zone-2'))); // CED
    await tester.pump();
    await scrollTo(tester, const Key('set-my-spot'));
    await tester.tap(find.byKey(const Key('set-my-spot')));
    await tester.pumpAndSettle();

    expect(repo.statusCalls, [2]);
    expect(find.text("You're spotted at CED for the next 2 hours."), findsOneWidget);
    // I'm now on the ticker too.
    expect(find.text('Fatima K.'), findsOneWidget);
    expect(find.text('CED · just now'), findsOneWidget);
  });

  testWidgets('my current spot is preselected and Clear removes it', (tester) async {
    final repo = fakeRepo(entries: [entry(1, 'Fatima K.', 1, 'Library', 10)]);
    await pumpScreen(tester, repo);

    expect(tester.widget<ChoiceChip>(find.byKey(const Key('zone-1'))).selected, isTrue);

    await scrollTo(tester, const Key('clear-my-spot'));
    await tester.tap(find.byKey(const Key('clear-my-spot')));
    await tester.pumpAndSettle();

    expect(repo.statusCalls, [null]);
    expect(find.text('Your spot is cleared.'), findsOneWidget);
    expect(find.text('Fatima K.'), findsNothing);
    expect(tester.widget<ChoiceChip>(find.byKey(const Key('zone-1'))).selected, isFalse);
  });

  testWidgets('Clear is disabled when I have not shared a spot', (tester) async {
    await pumpScreen(tester, fakeRepo());

    await scrollTo(tester, const Key('clear-my-spot'));
    expect(tester.widget<OutlinedButton>(find.byKey(const Key('clear-my-spot'))).onPressed, isNull);
  });

  testWidgets('a failed save shows the error and keeps my choice', (tester) async {
    final repo = fakeRepo();
    await pumpScreen(tester, repo);

    await tester.tap(find.byKey(const Key('zone-3')));
    await tester.pump();
    repo.failWith = ApiException(0, 'Could not reach the server. Check your connection.');
    await scrollTo(tester, const Key('set-my-spot'));
    await tester.tap(find.byKey(const Key('set-my-spot')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('spotted-error')), findsOneWidget);
    expect(find.text('Could not reach the server. Check your connection.'), findsOneWidget);
    expect(tester.widget<ChoiceChip>(find.byKey(const Key('zone-3'))).selected, isTrue);
  });

  testWidgets('if the ticker cannot load, Try again reloads it', (tester) async {
    final repo = fakeRepo()..failWith = ApiException(0, 'Could not reach the server. Check your connection.');
    await pumpScreen(tester, repo);

    expect(find.text('Try again'), findsOneWidget);

    repo.failWith = null;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();

    expect(find.text('Sara A.'), findsOneWidget);
  });

  testWidgets('profile line shows my spot and opens the ticker', (tester) async {
    var opened = 0;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          spottedRepositoryProvider.overrideWithValue(fakeRepo(entries: [entry(1, 'Fatima K.', 2, 'CED', 3)])),
          currentStudentIdProvider.overrideWithValue(1),
        ],
        child: MaterialApp(home: Scaffold(body: SpottedAtLine(onOpen: () => opened++))),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Spotted at: CED'), findsOneWidget);
    await tester.tap(find.byKey(const Key('spotted-at-line')));
    expect(opened, 1);
  });

  testWidgets('profile line invites me to share when I have no spot', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          spottedRepositoryProvider.overrideWithValue(fakeRepo()),
          currentStudentIdProvider.overrideWithValue(1),
        ],
        child: MaterialApp(home: Scaffold(body: SpottedAtLine(onOpen: () {}))),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Spotted at: share where you are'), findsOneWidget);
  });

  testWidgets('if zones cannot load, the ticker still shows', (tester) async {
    await pumpScreen(tester, _ZonesFail([entry(2, 'Sara A.', 1, 'Library', 5)]));

    expect(find.text('Sara A.'), findsOneWidget);
    expect(find.byKey(const Key('zones-error')), findsOneWidget);
    expect(find.byType(ChoiceChip), findsNothing);
  });

  group('HttpSpottedRepository JSON (API doc examples)', () {
    test('SpottedEntry', () {
      final e = SpottedEntry.fromJson({
        'student': {'studentId': 12, 'name': 'Student Name', 'profilePhoto': 'https://cdn.iniba.pk/p/12.jpg'},
        'tagId': 1,
        'zoneName': 'Library',
        'since': '2026-10-05T14:30:00Z',
        'expiresAt': '2026-10-05T16:30:00Z',
      });
      expect(e.studentId, 12);
      expect(e.zoneName, 'Library');
      expect(e.expiresAt.difference(e.since), const Duration(hours: 2));
    });

    test('SpottedStatus cleared', () {
      final s = SpottedStatus.fromJson({'tagId': null, 'zoneName': null, 'since': null, 'expiresAt': null});
      expect(s.isCleared, isTrue);
    });
  });
}

class _ZonesFail extends FakeSpottedRepository {
  _ZonesFail(List<SpottedEntry> entries)
    : super(entries: entries, me: 1, latency: Duration.zero, clock: () => now);

  @override
  Future<List<SpottedZone>> zones() async => throw ApiException(404, 'Not Found');
}