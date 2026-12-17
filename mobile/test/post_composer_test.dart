// SCRUM-45: As a student, I want to add a caption and pick a campus zone when I
// post, or post text only, so that my post shows what I'm doing and where.
// Deliverable 3: use case 4.4.2 Create Post, 4.4.4 Tag Location, FR 17-19.
// API doc 4.3 POST /posts. Wireframes 4.5 (new post), 4.6 (text post), 4.8 (errors).
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:iniba/core/api_client.dart';
import 'package:iniba/features/moment/moment_repository.dart';
import 'package:iniba/features/posts/post_composer_screen.dart';
import 'package:iniba/features/posts/post_repository.dart';
import 'package:iniba/screens/create_post_screen.dart';

/// A real 1x1 PNG, so the photo can be shown.
final png = Uint8List.fromList(const [
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52, //
  0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01, 0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
  0x89, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0xF8, 0xCF, 0xC0, 0xF0,
  0x1F, 0x00, 0x05, 0x00, 0x01, 0xFF, 0x89, 0x99, 0x3D, 0x1D, 0x00, 0x00, 0x00, 0x00, 0x49, 0x45,
  0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
]);
final PostImage back = (filename: 'back.jpg', bytes: png);
final PostImage front = (filename: 'front.jpg', bytes: png);

/// Tests run on a phone-sized screen (390 x 844), not Flutter's default 800 x 600,
/// so the photo, caption, zones and messages are laid out like on a real phone.
void usePhoneScreen(WidgetTester tester) {
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3.0;
  addTearDown(tester.view.reset);
}

/// Types into the composer and redraws, so the Post button sees the new text.
Future<void> typeText(WidgetTester tester, String text) async {
  await tester.enterText(find.byKey(const Key('composer-text')), text);
  await tester.pump();
}

/// Opens [composer] from a host screen and records what it popped with.
Future<(FakePostRepository, List<ComposerResult?>)> openComposer(
  WidgetTester tester,
  PostComposerScreen composer, {
  FakePostRepository? repo,
}) async {
  usePhoneScreen(tester);
  final fake = repo ?? FakePostRepository(latency: Duration.zero);
  final results = <ComposerResult?>[];
  await tester.pumpWidget(
    ProviderScope(
      overrides: [postRepositoryProvider.overrideWithValue(fake)],
      child: MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async =>
                  results.add(await Navigator.of(context).push(MaterialPageRoute(builder: (_) => composer))),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return (fake, results);
}

Future<void> tapPost(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('composer-post')));
  await tester.pumpAndSettle();
  // Error messages appear under the form: scroll down so they are on screen.
  final list = find.byType(ListView);
  if (list.evaluate().isNotEmpty) {
    await tester.drag(list.last, const Offset(0, -1000));
    await tester.pumpAndSettle();
  }
}

FilledButton postButton(WidgetTester tester) => tester.widget<FilledButton>(find.byKey(const Key('composer-post')));

void main() {
  group('Text post (wireframe 4.6, FR 17)', () {
    testWidgets('shows the composer with the preset zones and the note', (tester) async {
      await openComposer(tester, const PostComposerScreen.text());

      expect(find.text('Text post'), findsOneWidget);
      expect(find.text('Cancel'), findsOneWidget);
      expect(find.text("What's happening on campus?"), findsOneWidget);
      for (final z in ['Library', 'CED', 'AMAN Tower', 'Hostel', 'Sports Complex']) {
        expect(find.widgetWithText(ChoiceChip, z), findsOneWidget);
      }
      expect(find.text('Text posts stay available even after the IBA Moment window closes.'), findsOneWidget);
    });

    testWidgets('Post stays disabled until there is text', (tester) async {
      final (repo, _) = await openComposer(tester, const PostComposerScreen.text());

      expect(postButton(tester).onPressed, isNull);
      await typeText(tester, '   ');
      expect(postButton(tester).onPressed, isNull);
      expect(repo.sent, isEmpty);
    });

    testWidgets('publishes text and the chosen zone, with no image', (tester) async {
      final (repo, results) = await openComposer(tester, const PostComposerScreen.text());

      await typeText(tester, '  Anyone up for chai at the café?  ');
      await tester.tap(find.byKey(const Key('composer-zone-2'))); // CED
      await tester.pump();
      await tapPost(tester);

      final sent = repo.sent.single;
      expect(sent.content, 'Anyone up for chai at the café?');
      expect(sent.locationTagId, 2);
      expect(sent.imageBack, isNull);
      expect(sent.isMoment, isFalse);
      expect(results, [ComposerResult.posted]);
    });

    testWidgets('comments are on by default and can be turned off (SCRUM-87)', (tester) async {
      final (repo, _) = await openComposer(tester, const PostComposerScreen.text());

      final toggle = find.byKey(const Key('composer-comments'));
      expect(tester.widget<SwitchListTile>(toggle).value, isTrue);
      await typeText(tester, 'No comments on this one');
      await tester.ensureVisible(toggle);
      await tester.tap(toggle);
      await tester.pump();
      expect(find.text('Only reactions on this post'), findsOneWidget);
      await tapPost(tester);

      expect(repo.sent.single.commentsEnabled, isFalse);
    });

    testWidgets('the zone is optional and tapping it again removes it', (tester) async {
      final (repo, _) = await openComposer(tester, const PostComposerScreen.text());

      await typeText(tester, 'hi');
      await tester.tap(find.byKey(const Key('composer-zone-1')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('composer-zone-1')));
      await tester.pump();
      await tapPost(tester);

      expect(repo.sent.single.locationTagId, isNull);
    });

    testWidgets('text is limited to 300 characters (API doc 4.3)', (tester) async {
      final (repo, _) = await openComposer(tester, const PostComposerScreen.text());

      await typeText(tester, 'a' * 350);
      await tapPost(tester);

      expect(repo.sent.single.content!.length, kPostContentMax);
    });

    testWidgets('Cancel closes without posting', (tester) async {
      final (repo, results) = await openComposer(tester, const PostComposerScreen.text());

      await tester.tap(find.byKey(const Key('composer-cancel')));
      await tester.pumpAndSettle();

      expect(repo.sent, isEmpty);
      expect(results, [null]);
    });
  });

  group('Photo post (wireframe 4.5, FR 18-19)', () {
    testWidgets('shows the photo, optional caption and "Where are you?" with No tag', (tester) async {
      await openComposer(tester, PostComposerScreen.photo(imageBack: back));

      expect(find.text('New post'), findsOneWidget);
      expect(find.text('Retake'), findsOneWidget);
      expect(find.byKey(const Key('composer-photo')), findsOneWidget);
      expect(find.text('Add a caption (optional)'), findsOneWidget);
      expect(find.text('Where are you?'), findsOneWidget);
      expect(tester.widget<ChoiceChip>(find.byKey(const Key('composer-zone-none'))).selected, isTrue);
      expect(find.text('Post to feed'), findsOneWidget);
    });

    testWidgets('a photo can be posted without caption or zone', (tester) async {
      final (repo, results) = await openComposer(tester, PostComposerScreen.photo(imageBack: back));

      expect(postButton(tester).onPressed, isNotNull);
      await tapPost(tester);

      final sent = repo.sent.single;
      expect(sent.content, isNull);
      expect(sent.locationTagId, isNull);
      expect(sent.imageBack!.filename, 'back.jpg');
      expect(sent.imageFront, isNull);
      expect(sent.isMoment, isFalse);
      expect(results, [ComposerResult.posted]);
    });

    testWidgets('caption and zone go with the photo; No tag clears the zone', (tester) async {
      final (repo, _) = await openComposer(tester, PostComposerScreen.photo(imageBack: back));

      await typeText(tester, 'Library grind');
      await tester.tap(find.byKey(const Key('composer-zone-3'))); // AMAN Tower
      await tester.pump();
      await tester.tap(find.byKey(const Key('composer-zone-none')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('composer-zone-1'))); // Library
      await tester.pump();
      await tapPost(tester);

      expect(repo.sent.single.content, 'Library grind');
      expect(repo.sent.single.locationTagId, 1);
    });

    testWidgets('an IBA Moment sends both photos with isMoment', (tester) async {
      final (repo, _) = await openComposer(
        tester,
        PostComposerScreen.photo(imageBack: back, imageFront: front, isMoment: true),
      );

      await tapPost(tester);

      final sent = repo.sent.single;
      expect(sent.imageBack!.filename, 'back.jpg');
      expect(sent.imageFront!.filename, 'front.jpg');
      expect(sent.isMoment, isTrue);
    });

    testWidgets('Retake closes the composer and asks for a new photo', (tester) async {
      final (repo, results) = await openComposer(tester, PostComposerScreen.photo(imageBack: back));

      await tester.tap(find.byKey(const Key('composer-retake')));
      await tester.pumpAndSettle();

      expect(repo.sent, isEmpty);
      expect(results, [ComposerResult.retake]);
    });
  });

  group('Errors (API doc 4.3, wireframe 4.8)', () {
    Future<FakePostRepository> failing(ApiException e) async =>
        FakePostRepository(latency: Duration.zero)..failWith = e;

    testWidgets('422: photo rejected, Retake photo', (tester) async {
      final repo = await failing(ApiException(422, 'Image rejected by moderation'));
      final (_, results) = await openComposer(tester, PostComposerScreen.photo(imageBack: back), repo: repo);

      await tapPost(tester);

      expect(find.byKey(const Key('composer-rejected')), findsOneWidget);
      expect(find.textContaining('Photo rejected.'), findsOneWidget);
      expect(postButton(tester).onPressed, isNull);
      await tester.tap(find.text('Retake photo'));
      await tester.pumpAndSettle();
      expect(results, [ComposerResult.retake]);
    });

    testWidgets('409: already posted today', (tester) async {
      final repo = await failing(ApiException(409, 'An IBA Moment was already posted today'));
      await openComposer(tester, PostComposerScreen.photo(imageBack: back, imageFront: front, isMoment: true), repo: repo);

      await tapPost(tester);

      expect(find.text('Already posted today'), findsOneWidget);
      expect(find.text("You've shared today's IBA Moment. Check your timeline."), findsOneWidget);
      expect(postButton(tester).onPressed, isNull);
    });

    testWidgets('410: window closed, a text post is still possible', (tester) async {
      final repo = await failing(ApiException(410, 'IBA Moment window has closed'));
      await openComposer(tester, PostComposerScreen.photo(imageBack: back, isMoment: true), repo: repo);

      await tapPost(tester);

      expect(find.text('The IBA Moment window has closed'), findsOneWidget);
      expect(find.text('You can still write a text post.'), findsOneWidget);
    });

    testWidgets('400 or no connection: shows the message and lets you try again', (tester) async {
      final repo = await failing(ApiException(0, 'Could not reach the server. Check your connection.'));
      final (_, results) = await openComposer(tester, const PostComposerScreen.text(), repo: repo);

      await typeText(tester, 'hello');
      await tapPost(tester);

      expect(find.text('Could not reach the server. Check your connection.'), findsOneWidget);
      expect(find.text('hello'), findsOneWidget); // nothing typed is lost
      repo.failWith = null;
      await tapPost(tester);
      expect(repo.sent, hasLength(2));
      expect(results, [ComposerResult.posted]);
    });

    testWidgets('if zones cannot load, you can still post without one', (tester) async {
      final repo = FakePostRepository(latency: Duration.zero)..zonesFailWith = ApiException(404, 'Not Found');
      await openComposer(tester, const PostComposerScreen.text(), repo: repo);

      expect(find.byKey(const Key('composer-zones-error')), findsOneWidget);
      await typeText(tester, 'hi');
      await tapPost(tester);
      expect(repo.sent.single.locationTagId, isNull);
    });
  });

  group('New Post screen', () {
    testWidgets('"Write a text post" opens the composer and confirms when posted', (tester) async {
      usePhoneScreen(tester);
      final repo = FakePostRepository(latency: Duration.zero);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            postRepositoryProvider.overrideWithValue(repo),
            momentRepositoryProvider.overrideWithValue(FakeMomentRepository()),
          ],
          child: const MaterialApp(home: CreatePostScreen()),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('write-text-post')));
      await tester.pumpAndSettle();
      expect(find.text('Text post'), findsOneWidget);

      await typeText(tester, 'Chai at the café?');
      await tapPost(tester);

      expect(repo.sent.single.content, 'Chai at the café?');
      expect(find.text('Posted to the feed.'), findsOneWidget);
      expect(find.text('New Post'), findsOneWidget);
    });
  });

  group('HttpPostRepository (API doc 4.3 multipart fields)', () {
    Future<(http.Request, String)> send(NewPost post) async {
      late http.Request seen;
      final client = MockClient((req) async {
        seen = req;
        return http.Response(
          jsonEncode({
            'postId': 301,
            'content': post.content,
            'isMoment': post.isMoment,
            'locationTag': post.locationTagId == null ? null : {'tagId': post.locationTagId, 'zoneName': 'Library'},
          }),
          201,
          headers: {'content-type': 'application/json'},
        );
      });
      final repo = HttpPostRepository(ApiClient(baseUrl: 'http://test', token: 'jwt', httpClient: client));
      await repo.createPost(post);
      return (seen, utf8.decode(seen.bodyBytes, allowMalformed: true));
    }

    test('photo post: content, imageBack, imageFront, locationTagId, isMoment', () async {
      final (req, body) = await send(
        NewPost(content: ' Library grind ', imageBack: back, imageFront: front, locationTagId: 1, isMoment: true),
      );

      expect(req.method, 'POST');
      expect(req.url.path, '/posts');
      expect(req.headers['Content-Type'] ?? req.headers['content-type'], startsWith('multipart/form-data'));
      expect(req.headers['Authorization'], 'Bearer jwt');
      for (final field in ['content', 'imageBack', 'imageFront', 'locationTagId', 'isMoment']) {
        expect(body, contains('name="$field"'), reason: field);
      }
      expect(body, contains('Library grind'));
      expect(body, isNot(contains(' Library grind ')));
    });

    test('commentsEnabled=false is sent only when comments are turned off (SCRUM-87)', () async {
      final (_, on) = await send(const NewPost(content: 'hi'));
      expect(on, isNot(contains('name="commentsEnabled"')));
      final (_, off) = await send(const NewPost(content: 'hi', commentsEnabled: false));
      expect(off, contains('name="commentsEnabled"'));
      expect(off, contains('false'));
    });

    test('text post sends only content', () async {
      final (_, body) = await send(const NewPost(content: 'Anyone up for chai?'));

      expect(body, contains('name="content"'));
      for (final field in ['imageBack', 'imageFront', 'locationTagId', 'isMoment']) {
        expect(body, isNot(contains('name="$field"')), reason: field);
      }
    });
  });
}
