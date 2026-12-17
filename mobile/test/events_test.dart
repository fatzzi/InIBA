// SCRUM-85: As a student, I want a campus calendar of upcoming events, so that I know what's happening around
// campus. Acceptance: upcoming events as a day list, soonest first; filter by society; tap for details;
// empty state when there are none. (Admins add events on the backend's /admin/review page.)
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:iniba/core/api_client.dart';
import 'package:iniba/features/events/events_repository.dart';
import 'package:iniba/features/events/events_screen.dart';

final now = DateTime(2026, 12, 15, 9); // a Tuesday morning

CampusEvent ev(int id, String title, DateTime starts, {DateTime? ends, String? zone, String? society, String? desc}) =>
    CampusEvent(id: id, title: title, startsAt: starts, endsAt: ends, zone: zone, society: society, description: desc);

final sample = [
  ev(3, 'Career Fair', DateTime(2026, 12, 18, 10), zone: 'Library'),
  ev(1, 'Robotics Talk', DateTime(2026, 12, 15, 16), ends: DateTime(2026, 12, 15, 18), zone: 'CED', society: 'IEEE',
      desc: 'Bring a laptop.'),
  ev(2, 'Auditions', DateTime(2026, 12, 16, 14), society: 'Drama Society'),
];

Future<void> tapChip(WidgetTester tester, String key) async {
  await tester.ensureVisible(find.byKey(Key(key)));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(Key(key)));
  await tester.pumpAndSettle();
}

final listScrollable = find.descendant(of: find.byKey(const Key('events-list')), matching: find.byType(Scrollable));

Future<FakeEventsRepository> pumpCalendar(WidgetTester tester, FakeEventsRepository repo) async {
  tester.view.physicalSize = const Size(1170, 2532); // a 390 x 844 phone
  tester.view.devicePixelRatio = 3.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [eventsRepositoryProvider.overrideWithValue(repo)],
      child: MaterialApp(home: EventsScreen(now: now)),
    ),
  );
  await tester.pumpAndSettle();
  return repo;
}

void main() {
  group('labels', () {
    test('day label: Today, Tomorrow, then the date', () {
      expect(eventDayLabel(DateTime(2026, 12, 15, 23), now: now), 'Today');
      expect(eventDayLabel(DateTime(2026, 12, 16, 0, 30), now: now), 'Tomorrow');
      expect(eventDayLabel(DateTime(2026, 12, 18, 10), now: now), 'Fri, 18 Dec');
    });

    test('time range', () {
      expect(eventTimeRange(sample[1], now: now), '4:00 pm – 6:00 pm');
      expect(eventTimeRange(sample[2], now: now), '2:00 pm');
      final overnight = ev(9, 'Hackathon', DateTime(2026, 12, 16, 20), ends: DateTime(2026, 12, 17, 8));
      expect(eventTimeRange(overnight, now: now), '8:00 pm – Thu, 17 Dec, 8:00 am');
      expect(eventClock(DateTime(2026, 1, 1, 0, 5)), '12:05 am');
    });
  });

  testWidgets('lists upcoming events soonest first, grouped by day', (tester) async {
    await pumpCalendar(tester, FakeEventsRepository(events: [...sample], latency: Duration.zero));
    expect(find.text('Campus calendar'), findsOneWidget);
    final titles = ['Robotics Talk', 'Auditions', 'Career Fair'];
    final ys = [for (final t in titles) tester.getTopLeft(find.text(t)).dy];
    expect(ys, orderedEquals([...ys]..sort()));
    for (final day in ['Today', 'Tomorrow', 'Fri, 18 Dec']) {
      expect(find.text(day), findsOneWidget);
    }
    expect(find.text('4:00 pm – 6:00 pm\nCED · IEEE'), findsOneWidget);
  });

  testWidgets('society chip filters the list', (tester) async {
    final repo = await pumpCalendar(tester, FakeEventsRepository(events: [...sample], latency: Duration.zero));
    await tapChip(tester, 'society-IEEE');
    expect(repo.calls.last, ('IEEE', 0));
    expect(find.text('Robotics Talk'), findsOneWidget);
    expect(find.text('Auditions'), findsNothing);
    await tapChip(tester, 'society-all');
    expect(find.text('Auditions'), findsOneWidget);
  });

  testWidgets('tapping an event opens its details', (tester) async {
    await pumpCalendar(tester, FakeEventsRepository(events: [...sample], latency: Duration.zero));
    await tester.tap(find.text('Robotics Talk'));
    await tester.pumpAndSettle();
    expect(find.text('Event'), findsOneWidget);
    expect(find.text('Today'), findsOneWidget);
    expect(find.text('4:00 pm – 6:00 pm'), findsOneWidget);
    expect(find.text('CED'), findsOneWidget);
    expect(find.text('IEEE'), findsOneWidget);
    expect(find.byKey(const Key('detail-description')), findsOneWidget);
  });

  testWidgets('empty state', (tester) async {
    await pumpCalendar(tester, FakeEventsRepository(events: [], latency: Duration.zero));
    expect(find.byKey(const Key('events-empty')), findsOneWidget);
    expect(find.textContaining('No upcoming events'), findsOneWidget);
    await tapChip(tester, 'society-Music Society');
    expect(find.text('No upcoming Music Society events.'), findsOneWidget);
  });

  testWidgets('error shows the message and Try again reloads', (tester) async {
    final repo = FakeEventsRepository(events: [...sample], latency: Duration.zero)
      ..failWith = ApiException(0, 'Could not reach the server. Check your connection.');
    await pumpCalendar(tester, repo);
    expect(find.byKey(const Key('events-error')), findsOneWidget);
    expect(find.text('Could not reach the server. Check your connection.'), findsOneWidget);
    repo.failWith = null;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('Robotics Talk'), findsOneWidget);
  });

  testWidgets('load more fetches the next page', (tester) async {
    final many = [for (var i = 0; i < 5; i++) ev(i + 1, 'Event $i', DateTime(2026, 12, 16 + i, 12))];
    final repo = await pumpCalendar(tester, FakeEventsRepository(events: many, latency: Duration.zero, pageSize: 3));
    expect(find.text('Event 3'), findsNothing);
    await tester.scrollUntilVisible(find.byKey(const Key('events-load-more')), 200, scrollable: listScrollable);
    await tester.tap(find.byKey(const Key('events-load-more')));
    await tester.pumpAndSettle();
    expect(repo.calls.last, (null, 3));
    await tester.scrollUntilVisible(find.text('Event 4'), 200, scrollable: listScrollable);
    expect(find.text('Event 4'), findsOneWidget);
    expect(find.byKey(const Key('events-load-more')), findsNothing);
  });

  test('HttpEventsRepository calls GET /events and parses the page', () async {
    late http.Request seen;
    final repo = HttpEventsRepository(ApiClient(
      baseUrl: 'https://api.test',
      token: 'tok',
      httpClient: MockClient((req) async {
        seen = req;
        return http.Response(
          jsonEncode({
            'isMore': true,
            'items': [
              {
                'eventId': 7,
                'title': 'Robotics Talk',
                'description': null,
                'startsAt': '2026-12-15T11:00:00Z',
                'endsAt': null,
                'zone': {'tagId': 2, 'zoneName': 'CED'},
                'society': 'IEEE',
              },
            ],
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }),
    ));
    final page = await repo.upcoming(society: 'IEEE', offset: 20);
    expect(seen.method, 'GET');
    expect(seen.url.path, '/events');
    expect(seen.url.queryParameters, {'offset': '20', 'limit': '20', 'society': 'IEEE'});
    expect(seen.headers['Authorization'], 'Bearer tok');
    expect(page.isMore, isTrue);
    final e = page.items.single;
    expect((e.id, e.title, e.zone, e.society, e.endsAt), (7, 'Robotics Talk', 'CED', 'IEEE', null));
    expect(e.startsAt, DateTime.utc(2026, 12, 15, 11));
  });

  test('HttpEventsRepository surfaces the server error', () async {
    final repo = HttpEventsRepository(ApiClient(
      baseUrl: 'https://api.test',
      httpClient: MockClient((_) async => http.Response('{"code":400,"message":"Unknown society"}', 400)),
    ));
    expect(
      () => repo.upcoming(society: 'Chess'),
      throwsA(isA<ApiException>().having((e) => e.message, 'message', 'Unknown society')),
    );
  });
}
