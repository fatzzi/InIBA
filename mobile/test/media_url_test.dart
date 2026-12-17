import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iniba/core/media_url.dart';
import 'package:iniba/features/feed/post_card.dart';
import 'package:iniba/features/profile/edit_profile_screen.dart' show ProfileAvatar;

/// SCRUM-17: photos from the hosted API (Supabase) and from a laptop backend both load on the phone.
void main() {
  group('mediaUrl', () {
    test('keeps full Supabase URLs as they are', () {
      const url = 'https://abc.supabase.co/storage/v1/object/public/media/posts/x.jpg';
      expect(mediaUrl(url, base: 'https://iniba-api.onrender.com'), url);
    });

    test('puts the server address in front of /media paths', () {
      expect(mediaUrl('/media/posts/x.jpg', base: 'http://10.0.2.2:8000'), 'http://10.0.2.2:8000/media/posts/x.jpg');
      expect(mediaUrl('/media/posts/x.jpg', base: 'http://10.0.2.2:8000/'), 'http://10.0.2.2:8000/media/posts/x.jpg');
      expect(mediaUrl('media/posts/x.jpg', base: 'http://host'), 'http://host/media/posts/x.jpg');
    });

    test('no photo stays no photo', () {
      expect(mediaUrl(null), isNull);
      expect(mediaUrl(''), isNull);
      expect(mediaUrl('  '), isNull);
    });
  });

  testWidgets('a post photo with a /media path is loaded from the server', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: PostImage(url: '/media/posts/x.jpg')));
    final image = tester.widget<Image>(find.byType(Image));
    expect((image.image as NetworkImage).url, endsWith('/media/posts/x.jpg'));
    expect((image.image as NetworkImage).url, startsWith('http'));
  });

  testWidgets('an avatar with a /media path is loaded from the server', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: ProfileAvatar(radius: 20, name: 'Sara', url: '/media/profile/p.png')),
    );
    final image = tester.widget<Image>(find.byType(Image));
    expect((image.image as NetworkImage).url, startsWith('http'));
    expect(find.text('S'), findsNothing); // the photo is shown, not the initial
  });
}
