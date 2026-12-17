// SCRUM-30: As a student, I want to stack filters as chips and remove them with one tap.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:iniba/core/api_client.dart';
import 'package:iniba/features/feed/feed_filters.dart';
import 'package:iniba/features/feed/feed_model.dart';
import 'package:iniba/features/feed/feed_providers.dart';
import 'package:iniba/features/feed/feed_repository.dart';
import 'package:iniba/features/profile/profile_providers.dart';
import 'package:iniba/features/profile/profile_repository.dart';
import 'package:iniba/screens/feed_screen.dart';

const library = Zone(tagId: 1, zoneName: 'Library');
const hostel = Zone(tagId: 4, zoneName: 'Hostel');

Future<FakeFeedRepository> pumpFeed(
  WidgetTester tester, {
  FakeFeedRepository? repo,
}) async {
  final fake = repo ?? FakeFeedRepository(latency: Duration.zero);
  tester.view.physicalSize = const Size(
    1170,
    2532,
  ); // 390 x 844, like the wireframes
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        feedRepositoryProvider.overrideWithValue(fake),
        // Student 1 in the sample profiles is batch 2027.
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

Future<void> openSheet(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('filter-button')));
  await tester.pumpAndSettle();
}

Future<void> pick(WidgetTester tester, Finder chip) async {
  await tester.ensureVisible(chip);
  await tester.pumpAndSettle();
  await tester.tap(chip);
  await tester.pump();
}

Future<void> showResults(WidgetTester tester) async {
  await tester.ensureVisible(find.byKey(const Key('show-results')));
  await tester.tap(find.byKey(const Key('show-results')));
  await tester.pumpAndSettle();
}

List<int> authorsShown(WidgetTester tester) => [
  for (final e in find.byType(Card).evaluate())
    int.parse((e.widget.key as ValueKey<String>).value.split('-').last),
];

void main() {
  group('FeedFilters', () {
    test('only set filters go in the query', () {
      expect(FeedFilters.none.toQuery(), isEmpty);
      const f = FeedFilters(
        zone: library,
        department: 'Business',
        society: 'IEEE',
        batch: 2027,
      );
      expect(f.toQuery(), {
        'zone': 1,
        'department': 'Business',
        'society': 'IEEE',
        'batch': 2027,
      });
      expect(f.count, 4);
    });

    test('chips follow sheet order and label your own batch "My batch"', () {
      const f = FeedFilters(zone: library, batch: 2027, society: 'IEEE');
      expect(
        [for (final c in f.chips(myBatch: '2027')) c.label],
        ['Library', 'IEEE', 'My batch'],
      );
      expect(f.chips(myBatch: '2026').last.label, 'Batch 2027');
    });

    test('without removes exactly one kind', () {
      const f = FeedFilters(zone: library, department: 'Business', batch: 2027);
      expect(
        f.without(FilterKind.zone),
        const FeedFilters(department: 'Business', batch: 2027),
      );
      expect(f.without(FilterKind.society), f);
      expect(
        const FeedFilters(zone: library).without(FilterKind.zone).isEmpty,
        isTrue,
      );
    });

    test(
      'HttpFeedRepository sends the filters and reads GET /locations',
      () async {
        final urls = <Uri>[];
        final client = MockClient((req) async {
          urls.add(req.url);
          if (req.url.path == '/locations') {
            return http.Response(
              jsonEncode({
                'items': [
                  {'tagId': 1, 'zoneName': 'Library'},
                  {'tagId': 2, 'zoneName': 'CED'},
                ],
              }),
              200,
            );
          }
          return http.Response(jsonEncode({'isMore': false, 'items': []}), 200);
        });
        final repo = HttpFeedRepository(
          ApiClient(baseUrl: 'http://x', httpClient: client),
        );
        await repo.fetchFeed(
          offset: 0,
          filters: const FeedFilters(zone: library, batch: 2027),
        );
        expect(urls.single.queryParameters, {
          'zone': '1',
          'batch': '2027',
          'offset': '0',
          'limit': '20',
        });
        expect(await repo.fetchZones(), [
          library,
          const Zone(tagId: 2, zoneName: 'CED'),
        ]);
        expect(urls.last.path, '/locations');
      },
    );
  });

  group('filter sheet and chips', () {
    testWidgets('no filters: plain Filter button and no chips', (tester) async {
      await pumpFeed(tester);
      expect(find.text('Filter'), findsOneWidget);
      expect(find.byKey(const Key('filter-chips')), findsNothing);
    });

    testWidgets(
      'stacking Library and My batch shows two chips and only matching posts',
      (tester) async {
        final repo = await pumpFeed(tester);
        await openSheet(tester);
        expect(find.text('Filter feed'), findsOneWidget);
        for (final zone in ['Library', 'CED', 'AMAN Tower', 'Hostel']) {
          expect(find.widgetWithText(ChoiceChip, zone), findsOneWidget);
        }
        await pick(tester, find.byKey(const Key('zone-1')));
        await pick(tester, find.byKey(const Key('my-batch')));
        expect(
          repo.requestedFilters.last,
          FeedFilters.none,
        ); // nothing applied until Show results
        await showResults(tester);

        expect(find.text('Filter · 2'), findsOneWidget);
        expect(find.widgetWithText(InputChip, 'Library'), findsOneWidget);
        expect(find.widgetWithText(InputChip, 'My batch'), findsOneWidget);
        expect(
          repo.requestedFilters.last,
          const FeedFilters(zone: library, batch: 2027),
        );
        final shown = authorsShown(tester);
        expect(shown, isNotEmpty);
        for (final id in shown) {
          final post = repo.posts.firstWhere((p) => p.postId == id);
          expect(post.locationTag, library);
          expect(post.author.name, isNot('Hamza K.')); // Hamza is batch 2026
        }
      },
    );

    testWidgets("a chip's x removes just that filter with one tap", (
      tester,
    ) async {
      final repo = await pumpFeed(tester);
      await openSheet(tester);
      await pick(tester, find.byKey(const Key('zone-1')));
      await pick(tester, find.widgetWithText(ChoiceChip, 'Computer Science'));
      await showResults(tester);
      expect(find.text('Filter · 2'), findsOneWidget);

      await tester.tap(find.byTooltip('Remove Library'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(InputChip, 'Library'), findsNothing);
      expect(
        find.widgetWithText(InputChip, 'Computer Science'),
        findsOneWidget,
      );
      expect(find.text('Filter · 1'), findsOneWidget);
      expect(
        repo.requestedFilters.last,
        const FeedFilters(department: 'Computer Science'),
      );

      await tester.tap(find.byTooltip('Remove Computer Science'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('filter-chips')), findsNothing);
      expect(find.text('Filter'), findsOneWidget);
      expect(repo.requestedFilters.last, FeedFilters.none);
    });

    testWidgets(
      'one value per kind: a second zone replaces the first, tapping again unselects',
      (tester) async {
        final repo = await pumpFeed(tester);
        await openSheet(tester);
        await pick(tester, find.byKey(const Key('zone-1')));
        await pick(tester, find.byKey(const Key('zone-4')));
        await showResults(tester);
        expect(repo.requestedFilters.last, const FeedFilters(zone: hostel));

        await openSheet(tester);
        await pick(tester, find.byKey(const Key('zone-4')));
        await showResults(tester);
        expect(repo.requestedFilters.last, FeedFilters.none);
      },
    );

    testWidgets(
      'Clear all empties the sheet; Show results then shows everything',
      (tester) async {
        final repo = await pumpFeed(tester);
        await openSheet(tester);
        await pick(tester, find.byKey(const Key('zone-1')));
        await pick(tester, find.widgetWithText(ChoiceChip, 'IEEE'));
        await showResults(tester);

        await openSheet(tester);
        expect(
          tester.widget<ChoiceChip>(find.byKey(const Key('zone-1'))).selected,
          isTrue,
        ); // sheet shows current
        await tester.tap(find.byKey(const Key('clear-all')));
        await tester.pump();
        expect(
          tester.widget<ChoiceChip>(find.byKey(const Key('zone-1'))).selected,
          isFalse,
        );
        await showResults(tester);
        expect(repo.requestedFilters.last, FeedFilters.none);
        expect(find.byKey(const Key('filter-chips')), findsNothing);
      },
    );

    testWidgets('closing the sheet without Show results changes nothing', (
      tester,
    ) async {
      final repo = await pumpFeed(tester);
      final calls = repo.requestedFilters.length;
      await openSheet(tester);
      await pick(tester, find.byKey(const Key('zone-1')));
      await tester.tapAt(const Offset(20, 20)); // tap the scrim
      await tester.pumpAndSettle();
      expect(find.text('Filter feed'), findsNothing);
      expect(repo.requestedFilters.length, calls);
      expect(find.byKey(const Key('filter-chips')), findsNothing);
    });

    testWidgets(
      'no match shows the filtered empty state; Clear filters restores the feed',
      (tester) async {
        final repo = await pumpFeed(tester);
        await openSheet(tester);
        await pick(
          tester,
          find.byKey(const Key('zone-4')),
        ); // no sample posts at the Hostel
        await showResults(tester);
        expect(find.byKey(const Key('feed-filtered-empty')), findsOneWidget);
        expect(find.text('Quiet in the Hostel today'), findsOneWidget);
        expect(
          find.widgetWithText(InputChip, 'Hostel'),
          findsOneWidget,
        ); // chips stay visible

        await tester.tap(find.text('Clear filters'));
        await tester.pumpAndSettle();
        expect(repo.requestedFilters.last, FeedFilters.none);
        expect(find.byKey(const Key('post-500')), findsOneWidget);
      },
    );

    testWidgets('paging keeps the filters', (tester) async {
      final repo = await pumpFeed(tester);
      await openSheet(tester);
      await pick(
        tester,
        find.byKey(const Key('my-batch')),
      ); // 30 of the 45 sample posts
      await showResults(tester);
      for (var i = 0; i < 8; i++) {
        await tester.fling(
          find.byKey(const Key('feed-list')),
          const Offset(0, -3000),
          3000,
        );
        await tester.pumpAndSettle();
      }
      expect(repo.requestedOffsets.sublist(repo.requestedOffsets.length - 2), [
        0,
        20,
      ]);
      expect(
        repo.requestedFilters.sublist(repo.requestedFilters.length - 2),
        everyElement(const FeedFilters(batch: 2027)),
      );
    });

    testWidgets('a zone list that fails to load can be retried', (
      tester,
    ) async {
      final repo = _ZonesFailOnce(latency: Duration.zero);
      await pumpFeed(tester, repo: repo);
      await openSheet(tester);
      expect(find.text("Couldn't load campus zones."), findsOneWidget);
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('zone-1')), findsOneWidget);
    });
  });

  // SCRUM-31 (FR 9): a friendly empty message that says what to try next.
  group('empty state when filters find nothing', () {
    testWidgets('one filter: suggests clearing it or posting', (tester) async {
      await pumpFeed(tester);
      await openSheet(tester);
      await pick(tester, find.byKey(const Key('zone-4'))); // Hostel: no sample posts
      await showResults(tester);

      expect(find.byKey(const Key('feed-filtered-empty')), findsOneWidget);
      expect(
        find.text('No posts here yet. Clear the filter to see everything, or be the first to post.'),
        findsOneWidget,
      );
      expect(find.byKey(const Key('feed-list')), findsNothing); // not a blank list
    });

    testWidgets('several filters: suggests removing one; removing a chip retries', (tester) async {
      final repo = await pumpFeed(tester);
      await openSheet(tester);
      await pick(tester, find.byKey(const Key('zone-4')));
      await pick(tester, find.byKey(const Key('my-batch')));
      await showResults(tester);

      expect(
        find.text('No posts match all 2 filters yet. Try removing one, or clear them to see everything.'),
        findsOneWidget,
      );

      // Following the advice: remove the Hostel chip, keep My batch.
      await tester.tap(find.byTooltip('Remove Hostel'));
      await tester.pumpAndSettle();
      expect(repo.requestedFilters.last.zone, isNull);
      expect(repo.requestedFilters.last.count, 1);
    });

    testWidgets('Post something shows when the feed can open the Post tab', (tester) async {
      var opened = false;
      tester.view.physicalSize = const Size(1170, 2532); // 390 x 844, like pumpFeed
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            feedRepositoryProvider.overrideWithValue(FakeFeedRepository(latency: Duration.zero)),
            profileRepositoryProvider.overrideWithValue(FakeProfileRepository(latency: Duration.zero)),
            currentStudentIdProvider.overrideWithValue(1),
          ],
          child: MaterialApp(home: FeedScreen(onCreatePost: () => opened = true)),
        ),
      );
      await tester.pumpAndSettle();
      await openSheet(tester);
      await pick(tester, find.byKey(const Key('zone-4')));
      await showResults(tester);

      await tester.tap(find.text('Post something'));
      expect(opened, isTrue);
    });
  });
}

class _ZonesFailOnce extends FakeFeedRepository {
  _ZonesFailOnce({super.latency});

  var _failed = false;

  @override
  Future<List<Zone>> fetchZones() async {
    if (!_failed) {
      _failed = true;
      throw ApiException(0, 'Could not reach the server.');
    }
    return super.fetchZones();
  }
}
