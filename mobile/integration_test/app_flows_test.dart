// SCRUM-56: end-to-end tests of the critical flows on Android (8.0+) and iOS.
//
// The real app talks to a real backend, so a change that breaks sign-up, posting, filtering or profiles
// fails here. How to run them: docs/e2e-tests.md. In short:
//   backend/   python -m scripts.e2e_server
//   mobile/    flutter test integration_test --dart-define=API_BASE_URL=http://10.0.2.2:8000   (Android emulator)
//              flutter test integration_test --dart-define=API_BASE_URL=http://127.0.0.1:8000  (iOS simulator)
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'support.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(installDeviceFakes);

  // Test Strategy AUTH-01, AUTH-09, PROF-12, AUTH-20. FR 1-4, 10; API doc 2.1, 2.2, 2.3.
  testWidgets('1. sign up with OTP, set up the profile, land on the feed', (tester) async {
    final email = 'e2e.${uniqueTag()}@khi.iba.edu.pk';
    await launchApp(tester);

    await waitFor(tester, find.text('Sign Up with IBA email'));
    await tapOn(tester, find.text('Sign Up with IBA email'));

    await waitFor(tester, find.byKey(const Key('signup-name')));
    final fields = find.byType(TextFormField);
    await typeInto(tester, fields.at(0), 'E2E Student');
    await typeInto(tester, fields.at(1), email);
    await typeInto(tester, fields.at(2), 'Passw0rd!e2e');
    await typeInto(tester, fields.at(3), 'Passw0rd!e2e');
    await tapOn(tester, find.text('Create account'));

    // The backend sent the OTP (fixed in the e2e backend). Typing all 6 digits verifies by itself.
    await waitFor(tester, find.byKey(const Key('otp-0')));
    await typeInto(tester, find.byKey(const Key('otp-0')), e2eOtp);

    // New account -> profile setup (photo is optional, FR 10).
    await waitFor(tester, find.byKey(const Key('setup-batch')));
    await typeInto(tester, find.byKey(const Key('setup-batch')), '2027');
    await typeInto(tester, find.byKey(const Key('setup-department')), 'Computer Science');
    await tapOn(tester, find.byKey(const Key('setup-continue')));

    // Home: the tabs are there and the feed answered (open, or locked until the first post: SCRUM-48).
    await waitFor(tester, find.byKey(const Key('nav-post')));
    await waitFor(
      tester,
      find.byWidgetPredicate((w) =>
          w.key == const Key('filter-button') || w.key == const Key('feed-locked') || w.key == const Key('feed-empty')),
    );
    expect(find.byKey(const Key('feed-error')), findsNothing);

    // The session was saved: a cold start skips Welcome.
    await launchApp(tester, loggedOut: false);
    await waitFor(tester, find.byKey(const Key('nav-post')));
    expect(find.text('Sign Up with IBA email'), findsNothing);
  });

  // Test Strategy CONT-03, CONT-07, CONT-14, CONT-01. FR 11-19; API doc 4.2, 4.3.
  // The e2e backend opened today's Moment for the sample students.
  testWidgets('2. post an IBA Moment with both cameras, then see it on the feed', (tester) async {
    final caption = 'E2E moment ${uniqueTag()}';
    await launchApp(tester);
    await logIn(tester, saraEmail);

    await openTab(tester, 'Post');
    await waitFor(tester, find.text('Your IBA Moment is open'));
    await tapOn(tester, find.widgetWithText(FilledButton, 'Start'));

    // Countdown screen: one tap takes the front photo, then the back photo.
    await waitFor(tester, find.byKey(const Key('moment-countdown')));
    await tapOn(tester, find.text('Take front photo'));
    await waitFor(tester, find.text('Use these photos'));
    expect(find.byKey(const Key('moment-front')), findsOneWidget);
    expect(find.byKey(const Key('moment-back')), findsOneWidget);
    await tapOn(tester, find.text('Use these photos'));

    // Composer: caption + campus zone, then Post.
    await waitFor(tester, find.byKey(const Key('composer-text')));
    await typeInto(tester, find.byKey(const Key('composer-text')), caption);
    await scrollTo(tester, keyedChip('composer-zone-', 'Library'));
    await tapOn(tester, keyedChip('composer-zone-', 'Library'));
    await tapOn(tester, find.byKey(const Key('composer-post')));

    await waitFor(tester, find.text('Posted to the feed.'));
    await waitFor(tester, find.text("You've posted today's IBA Moment"));

    // Cold start: the feed comes from the server, newest first.
    await launchApp(tester, loggedOut: false);
    await waitFor(tester, find.byKey(const Key('feed-list')));
    await waitFor(tester, find.text(caption));
  });

  // Test Strategy FILT-01, FILT-02, FILT-03. FR 7-9; API doc 4.1.
  // Filters stack (AND); an empty result shows the friendly message (SCRUM-31).
  testWidgets('3. filter the feed by zone and batch, then clear the filters', (tester) async {
    await launchApp(tester);
    await logIn(tester, saraEmail);
    await waitFor(tester, find.byKey(const Key('feed-list')));

    // Library only: Library posts, nothing from the CED.
    await tapOn(tester, find.byKey(const Key('filter-button')));
    await waitFor(tester, keyedChip('zone-', 'Library'));
    await tapOn(tester, keyedChip('zone-', 'Library'));
    await tapOn(tester, find.byKey(const Key('show-results')));
    await waitFor(tester, find.text('Library grind before midterms'));
    expect(find.text('Pulled an all-nighter on the OS project'), findsNothing);
    expect(find.text('Filter · 1'), findsOneWidget);

    // Hostel + my batch (2027): no such posts -> friendly empty state, not a blank screen.
    await tapOn(tester, find.byKey(const Key('filter-button')));
    await waitFor(tester, keyedChip('zone-', 'Hostel'));
    await tapOn(tester, keyedChip('zone-', 'Hostel'));
    await tapOn(tester, find.byKey(const Key('my-batch')));
    await tapOn(tester, find.byKey(const Key('show-results')));
    await waitFor(tester, find.byKey(const Key('feed-filtered-empty')));
    expect(find.text('Filter · 2'), findsOneWidget);

    // Clear filters: everything is back.
    await tapOn(tester, find.widgetWithText(OutlinedButton, 'Clear filters'));
    await waitFor(tester, find.byKey(const Key('feed-list')));
    await waitFor(tester, find.text('Filter'));
    expect(find.byKey(const Key('feed-filtered-empty')), findsNothing);
  });

  // Test Strategy PROF-01, PROF-13, NF-05. FR 20-22; API doc 3.2, 3.3.
  testWidgets('4. edit the profile bio and it is still there after a restart', (tester) async {
    final bio = 'E2E bio ${uniqueTag()}';
    await launchApp(tester);
    await logIn(tester, hamzaEmail);

    await openTab(tester, 'Profile');
    await waitFor(tester, find.text('Edit profile'));
    await tapOn(tester, find.text('Edit profile'));

    await waitFor(tester, find.byKey(const Key('bio-field')));
    await typeInto(tester, find.byKey(const Key('bio-field')), bio);
    await tapOn(tester, find.widgetWithText(TextButton, 'Save'));

    await waitFor(tester, find.text(bio));
    await waitGone(tester, find.byKey(const Key('saving-indicator')));

    // Cold start: the bio comes back from the server.
    await launchApp(tester, loggedOut: false);
    await waitFor(tester, find.byKey(const Key('nav-post')));
    await openTab(tester, 'Profile');
    await waitFor(tester, find.text(bio));
  });

  // Test Strategy 6.2 smoke suite, run on each platform for NF-01 (with tests 1-4 above, which cover
  // AUTH-17, AUTH-20, CONT-01 and PROF-01): CONT-13 text post, SRCH-01 search, AUTH-22 log out, AUTH-21.
  testWidgets('5. smoke: text post, search a student, log out', (tester) async {
    final text = 'E2E text post ${uniqueTag()}';
    await launchApp(tester);
    await logIn(tester, ayeshaEmail);

    // CONT-13: a text post, any time of day.
    await openTab(tester, 'Post');
    await tapOn(tester, find.byKey(const Key('write-text-post')));
    await waitFor(tester, find.byKey(const Key('composer-text')));
    await typeInto(tester, find.byKey(const Key('composer-text')), text);
    await tapOn(tester, find.byKey(const Key('composer-post')));
    await waitFor(tester, find.text('Posted to the feed.'));

    // SRCH-01: find a student by part of the name, open the profile.
    await openTab(tester, 'Search');
    await typeInto(tester, find.byKey(const Key('search-field')), 'hamza');
    await waitFor(tester, find.text('Hamza K.'));
    await tapOn(tester, find.text('Hamza K.'));
    await waitFor(tester, find.byKey(const Key('profile-details')));
    await tester.pump(const Duration(seconds: 1)); // let the page transition finish
    expect(find.widgetWithText(TextButton, 'Settings'), findsNothing); // someone else's profile
    await tester.pageBack();
    await tester.pump(const Duration(milliseconds: 500));

    // AUTH-22: log out from Settings -> back to Welcome; AUTH-21: a cold start stays logged out.
    await openTab(tester, 'Profile');
    await waitFor(tester, find.widgetWithText(TextButton, 'Settings'));
    await tapOn(tester, find.widgetWithText(TextButton, 'Settings'));
    await waitFor(tester, find.byKey(const Key('logout-tile')));
    await tapOn(tester, find.byKey(const Key('logout-tile')));
    await waitFor(tester, find.byKey(const Key('confirm-logout')));
    await tapOn(tester, find.byKey(const Key('confirm-logout')));
    await waitFor(tester, find.text('Sign Up with IBA email'));

    await launchApp(tester, loggedOut: false);
    await waitFor(tester, find.text('Sign Up with IBA email'));
    expect(find.byKey(const Key('nav-post')), findsNothing);
  });
}
