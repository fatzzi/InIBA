import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iniba/core/api_client.dart';
import 'package:iniba/features/profile/profile_model.dart';
import 'package:iniba/features/profile/profile_providers.dart';
import 'package:iniba/features/profile/profile_repository.dart';
import 'package:iniba/features/profile/profile_screen.dart';
import 'package:iniba/features/search/search_repository.dart';
import 'package:iniba/screens/search_screen.dart';

Future<FakeSearchRepository> pumpSearch(WidgetTester tester, {FakeSearchRepository? repo}) async {
  final fake = repo ?? FakeSearchRepository(latency: Duration.zero);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        searchRepositoryProvider.overrideWithValue(fake),
        profileRepositoryProvider.overrideWithValue(FakeProfileRepository(latency: Duration.zero)),
        currentStudentIdProvider.overrideWithValue(1),
      ],
      child: const MaterialApp(home: SearchScreen()),
    ),
  );
  return fake;
}

Future<void> type(WidgetTester tester, String text) async {
  await tester.enterText(find.byKey(const Key('search-field')), text);
  await tester.pump(const Duration(milliseconds: 300)); // debounce
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('shows a hint before anything is typed', (tester) async {
    final repo = await pumpSearch(tester);
    expect(find.text('Start typing to find a student.'), findsOneWidget);
    expect(repo.queries, isEmpty);
  });

  testWidgets('typing shows matching students with batch and department', (tester) async {
    await pumpSearch(tester);
    await type(tester, 'sara');

    expect(find.byKey(const Key('search-result-2')), findsOneWidget);
    expect(find.text('Sara A.'), findsOneWidget);
    expect(find.text('2027 · Business'), findsOneWidget);
    expect(find.byKey(const Key('search-result-3')), findsNothing);
  });

  testWidgets('waits for typing to pause before searching', (tester) async {
    final repo = await pumpSearch(tester);
    final field = find.byKey(const Key('search-field'));
    await tester.enterText(field, 's');
    await tester.pump(const Duration(milliseconds: 100));
    await tester.enterText(field, 'sa');
    await tester.pump(const Duration(milliseconds: 100));
    await tester.enterText(field, 'sar');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();

    expect(repo.queries, ['sar']);
  });

  testWidgets('searching by batch works', (tester) async {
    await pumpSearch(tester);
    await type(tester, '2026');
    expect(find.text('Hamza K.'), findsOneWidget);
    expect(find.text('Sara A.'), findsNothing);
  });

  testWidgets('no matches says so', (tester) async {
    await pumpSearch(tester);
    await type(tester, 'zzz');
    expect(find.text('No students match "zzz".'), findsOneWidget);
  });

  testWidgets('clearing the field goes back to the hint', (tester) async {
    await pumpSearch(tester);
    await type(tester, 'sara');
    await tester.tap(find.byTooltip('Clear'));
    await tester.pumpAndSettle();

    expect(find.text('Start typing to find a student.'), findsOneWidget);
    expect(find.text('Sara A.'), findsNothing);
  });

  testWidgets('a server error shows the message and Try again searches again', (tester) async {
    final repo = await pumpSearch(
      tester,
      repo: FakeSearchRepository(latency: Duration.zero, failWith: ApiException(0, 'Could not reach the server.')),
    );
    await type(tester, 'sara');
    expect(find.text('Could not reach the server.'), findsOneWidget);

    repo.failWith = null;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('Sara A.'), findsOneWidget);
  });

  testWidgets('tapping a result opens that student\'s profile', (tester) async {
    await pumpSearch(tester);
    await type(tester, 'hamza');
    await tester.tap(find.byKey(const Key('search-result-3')));
    await tester.pumpAndSettle();

    final profile = tester.widget<ProfileScreen>(find.byType(ProfileScreen));
    expect(profile.studentId, 3);
  });

  testWidgets('scrolling to the end loads the next page', (tester) async {
    final many = [for (var i = 1; i <= 30; i++) StudentResult(studentId: 100 + i, name: 'Ali $i', batch: '2027')];
    final repo = await pumpSearch(
      tester,
      repo: FakeSearchRepository(students: many, latency: Duration.zero),
    );
    await type(tester, 'ali');
    expect(find.text('Ali 1'), findsOneWidget);
    expect(repo.queries, hasLength(1));

    await tester.drag(find.byType(ListView), const Offset(0, -3000));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView), const Offset(0, -3000));
    await tester.pumpAndSettle();

    expect(repo.queries, hasLength(2));
    expect(find.text('Ali 30'), findsOneWidget);
  });

  testWidgets('an old slow answer does not replace a newer one', (tester) async {
    final repo = _SlowFirst();
    await pumpSearch(tester, repo: repo);
    final field = find.byKey(const Key('search-field'));

    await tester.enterText(field, 'hamza'); // slow
    await tester.pump(const Duration(milliseconds: 300));
    await tester.enterText(field, 'sara'); // fast
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();

    expect(find.text('Sara A.'), findsOneWidget);

    // Now the old "hamza" answer arrives. It must be ignored.
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.text('Sara A.'), findsOneWidget);
    expect(find.text('Hamza K.'), findsNothing);
  });

  // SCRUM-31 (FR 9): a friendly empty message that says what to try next.
  testWidgets('no matches suggests what to try next', (tester) async {
    await pumpSearch(tester);
    await type(tester, 'zzz');

    expect(find.byKey(const Key('search-empty')), findsOneWidget);
    expect(find.text('No students match "zzz".'), findsOneWidget);
    expect(find.text('Check the spelling, try just a first name, or search by batch, like 2027.'), findsOneWidget);
  });

  testWidgets('Clear search on the empty state goes back to the start hint', (tester) async {
    await pumpSearch(tester);
    await type(tester, 'zzz');

    await tester.tap(find.text('Clear search'));
    await tester.pumpAndSettle();

    expect(find.text('Start typing to find a student.'), findsOneWidget);
    expect(find.byKey(const Key('search-empty')), findsNothing);
    expect(tester.widget<TextField>(find.byKey(const Key('search-field'))).controller!.text, isEmpty);
  });

  testWidgets('trying a batch after an empty search finds students', (tester) async {
    await pumpSearch(tester);
    await type(tester, 'zzz');
    await type(tester, '2027');

    expect(find.byKey(const Key('search-empty')), findsNothing);
    expect(find.byKey(const Key('search-result-2')), findsOneWidget);
  });

  test('StudentResult reads the API JSON', () {
    final s = StudentResult.fromJson({
      'studentId': 12,
      'name': 'Student Name',
      'batch': '2027',
      'department': 'Computer Science',
      'profilePhoto': 'https://cdn.iniba.pk/p/12.jpg',
    });
    expect(s.studentId, 12);
    expect(s.subtitle, '2027 · Computer Science');
    expect(const StudentResult(studentId: 1, name: 'X').subtitle, '');
  });
}

/// The first query answers after 2 seconds, later ones at once.
class _SlowFirst extends FakeSearchRepository {
  _SlowFirst() : super(latency: Duration.zero);

  int _calls = 0;

  @override
  Future<PagedList<StudentResult>> search(String query, {int offset = 0, int limit = kSearchPageSize}) async {
    if (_calls++ == 0) await Future<void>.delayed(const Duration(seconds: 2));
    return super.search(query, offset: offset, limit: limit);
  }
}
