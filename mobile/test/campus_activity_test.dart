// SCRUM-86: As a student, I want a campus heat map of where people are posting from today, so that I can see
// where things are happening. Acceptance: each zone with today's post count (colour by count); tapping a zone
// opens the feed filtered to that zone; GET /locations/activity; quiet zones shown, not hidden.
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
import 'package:iniba/features/heatmap/campus_activity_repository.dart';
import 'package:iniba/features/heatmap/campus_activity_screen.dart';
import 'package:iniba/features/profile/profile_providers.dart';
import 'package:iniba/features/profile/profile_repository.dart';
import 'package:iniba/screens/feed_screen.dart';

void usePhone(WidgetTester tester) {
  tester.view.physicalSize = const Size(1170, 2532); // 390 x 844
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

/// A page with one button that opens the heat map and remembers the zone it returned.
Future<(FakeCampusActivityRepository, List<Zone?>)> pumpHeatMap(
  WidgetTester tester, {
  FakeCampusActivityRepository? repo,
}) async {
  usePhone(tester);
  final fake = repo ?? FakeCampusActivityRepository(latency: Duration.zero);
  final picked = <Zone?>[];
  await tester.pumpWidget(
    ProviderScope(
      overrides: [campusActivityRepositoryProvider.overrideWithValue(fake)],
      child: MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () async => picked.add(await openCampusActivity(context)),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return (fake, picked);
}

Color tileColor(WidgetTester tester, int tagId) =>
    tester.widget<Material>(find.byKey(Key('zone-tile-$tagId'))).color!;

void main() {
  group('heat level', () {
    test('quiet is 0; the busiest zone is 1; any post is at least 0.25', () {
      expect(heat(0, 8), 0);
      expect(heat(0, 0), 0);
      expect(heat(8, 8), 1);
      expect(heat(1, 100), closeTo(0.2575, 1e-9));
      expect(heat(4, 8), closeTo(0.625, 1e-9));
    });
  });

  group('heat map screen', () {
    testWidgets('shows every zone with today\'s count; quiet zones are shown, not hidden', (tester) async {
      await pumpHeatMap(tester); // fake: Library 5, CED 2, AMAN Tower 1, Cafeteria 8; others quiet

      for (final z in FakeFeedRepository.zones) {
        expect(find.byKey(Key('zone-tile-${z.tagId}')), findsOneWidget, reason: z.zoneName);
        expect(find.text(z.zoneName), findsOneWidget);
      }
      expect(find.text('5 posts'), findsOneWidget); // Library
      expect(find.text('1 post'), findsOneWidget); // AMAN Tower
      expect(find.text('8 posts'), findsOneWidget); // Cafeteria
      expect(find.text('Quiet'), findsNWidgets(3 + 1)); // Hostel, Sports Complex, Main Gate + legend
      expect(find.text('16 tagged posts today. Tap a zone to see them.'), findsOneWidget);
    });

    testWidgets('busier zones are coloured stronger; quiet zones are grey', (tester) async {
      await pumpHeatMap(tester);
      final cafeteria = tileColor(tester, 6); // 8, the busiest
      final library = tileColor(tester, 1); // 5
      final aman = tileColor(tester, 3); // 1
      final hostel = tileColor(tester, 4); // 0

      final scheme = Theme.of(tester.element(find.byKey(const Key('heatmap')))).colorScheme;
      double distanceFromPrimary(Color c) =>
          (c.r - scheme.primary.r).abs() + (c.g - scheme.primary.g).abs() + (c.b - scheme.primary.b).abs();
      expect(distanceFromPrimary(cafeteria), lessThan(1e-6)); // the busiest zone is full colour
      expect(hostel, scheme.surfaceContainerHighest);
      expect({cafeteria, library, aman, hostel}.length, 4); // all different
      expect(distanceFromPrimary(library), lessThan(distanceFromPrimary(aman))); // 5 posts hotter than 1
    });

    testWidgets('a quiet campus says so', (tester) async {
      await pumpHeatMap(tester, repo: FakeCampusActivityRepository(latency: Duration.zero, counts: {}));
      expect(find.text('No tagged posts yet today. Be the first!'), findsOneWidget);
      expect(find.text('Quiet'), findsNWidgets(7 + 1));
    });

    testWidgets('tapping a zone closes the map and returns that zone', (tester) async {
      final (_, picked) = await pumpHeatMap(tester);
      await tester.tap(find.byKey(const Key('zone-tile-4'))); // a quiet zone can be tapped too
      await tester.pumpAndSettle();
      expect(find.byType(CampusActivityScreen), findsNothing);
      expect(picked.single, const Zone(tagId: 4, zoneName: 'Hostel'));
    });

    testWidgets('back without tapping returns nothing', (tester) async {
      final (_, picked) = await pumpHeatMap(tester);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(picked.single, isNull);
    });

    testWidgets('an error shows the message; Try again and Refresh fetch again', (tester) async {
      final repo = FakeCampusActivityRepository(latency: Duration.zero)
        ..failWith = ApiException(0, 'Could not reach the server. Check your connection.');
      await pumpHeatMap(tester, repo: repo);
      expect(find.byKey(const Key('heatmap-error')), findsOneWidget);
      expect(find.text('Could not reach the server. Check your connection.'), findsOneWidget);

      repo.failWith = null;
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('heatmap')), findsOneWidget);

      final before = repo.calls;
      repo.counts = {2: 3};
      await tester.tap(find.byKey(const Key('heatmap-refresh')));
      await tester.pumpAndSettle();
      expect(repo.calls, before + 1);
      expect(find.text('3 posts'), findsOneWidget);
    });
  });

  group('from the feed', () {
    testWidgets('the fire button opens the map; tapping a zone filters the feed to it', (tester) async {
      usePhone(tester);
      final feed = FakeFeedRepository(latency: Duration.zero);
      final container = ProviderContainer(
        overrides: [
          feedRepositoryProvider.overrideWithValue(feed),
          campusActivityRepositoryProvider.overrideWithValue(FakeCampusActivityRepository(latency: Duration.zero)),
          profileRepositoryProvider.overrideWithValue(FakeProfileRepository(latency: Duration.zero)),
          currentStudentIdProvider.overrideWithValue(1),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(container: container, child: const MaterialApp(home: FeedScreen())),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('heatmap-button')));
      await tester.pumpAndSettle();
      expect(find.byType(CampusActivityScreen), findsOneWidget);

      await tester.tap(find.byKey(const Key('zone-tile-1'))); // Library
      await tester.pumpAndSettle();

      expect(find.byType(CampusActivityScreen), findsNothing);
      expect(container.read(feedFiltersProvider).zone, const Zone(tagId: 1, zoneName: 'Library'));
      expect(feed.requestedFilters.last.zone?.tagId, 1); // the feed was fetched with ?zone=1
      expect(find.text('Filter · 1'), findsOneWidget);
    });
  });

  group('HttpCampusActivityRepository', () {
    test('GET /locations/activity with the token, parsed into zones', () async {
      late http.Request seen;
      final repo = HttpCampusActivityRepository(
        ApiClient(
          baseUrl: 'http://test',
          token: 'jwt',
          httpClient: MockClient((req) async {
            seen = req;
            return http.Response(
              jsonEncode({
                'date': '2026-12-15',
                'total': 3,
                'items': [
                  {'tagId': 1, 'zoneName': 'Library', 'postCount': 3},
                  {'tagId': 4, 'zoneName': 'Hostel', 'postCount': 0},
                ],
              }),
              200,
              headers: {'content-type': 'application/json'},
            );
          }),
        ),
      );

      final today = await repo.today();

      expect(seen.method, 'GET');
      expect(seen.url.path, '/locations/activity');
      expect(seen.headers['Authorization'], 'Bearer jwt');
      expect(today.date, '2026-12-15');
      expect(today.total, 3);
      expect(today.busiest, 3);
      expect(today.items.map((z) => (z.zone.zoneName, z.postCount, z.isQuiet)), [
        ('Library', 3, false),
        ('Hostel', 0, true),
      ]);
    });
  });
}
