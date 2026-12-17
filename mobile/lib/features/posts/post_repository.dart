import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api_client.dart';
import '../auth/presentation/auth_controller.dart';
import '../profile/profile_providers.dart' show apiBaseUrlProvider, authTokenProvider;
import '../spotted/spotted_repository.dart' show FakeSpottedRepository, SpottedZone;

/// A preset campus zone (API doc 4.6 GET /locations, data model LocationTag).
/// Same type the "Spotted at" screen uses.
typedef CampusZone = SpottedZone;

/// API doc 4.3: content (caption or text post) is at most 300 characters.
const kPostContentMax = 300;

/// One photo to upload: file name and JPEG/PNG bytes.
typedef PostImage = ({String filename, Uint8List bytes});

/// What the composer sends to POST /posts (API doc 4.3).
class NewPost {
  const NewPost({
    this.content,
    this.imageBack,
    this.imageFront,
    this.locationTagId,
    this.isMoment = false,
    this.commentsEnabled = true,
  });

  /// Caption, or the text of a text post. Required when there is no image.
  final String? content;

  /// Back camera photo.
  final PostImage? imageBack;

  /// Front camera photo, only together with [imageBack].
  final PostImage? imageFront;

  /// Optional campus zone (tagId from GET /locations).
  final int? locationTagId;

  /// True when posted from the IBA Moment prompt.
  final bool isMoment;

  /// False turns the comment thread off for this post (SCRUM-87). Reactions always stay on.
  final bool commentsEnabled;

  bool get isTextPost => imageBack == null;
}

/// The parts of the 201 response the app needs after posting.
class PublishedPost {
  const PublishedPost({required this.postId, this.content, this.zoneName, required this.isMoment});

  factory PublishedPost.fromJson(Map<String, dynamic> json) {
    final tag = json['locationTag'] as Map<String, dynamic>?;
    return PublishedPost(
      postId: (json['postId'] as num).toInt(),
      content: json['content'] as String?,
      zoneName: tag?['zoneName'] as String?,
      isMoment: json['isMoment'] as bool? ?? false,
    );
  }

  final int postId;
  final String? content;
  final String? zoneName;
  final bool isMoment;
}

abstract class PostRepository {
  /// GET /locations: the preset zones for the "Where are you?" picker.
  Future<List<CampusZone>> zones();

  /// POST /posts (multipart/form-data). Throws [ApiException] with the API doc codes:
  /// 400 bad input, 409 Moment already posted today, 410 Moment window closed,
  /// 422 image rejected by moderation.
  Future<PublishedPost> createPost(NewPost post);
}

class HttpPostRepository implements PostRepository {
  HttpPostRepository(this._api);

  final ApiClient _api;

  @override
  Future<List<CampusZone>> zones() async {
    final json = await _api.getJson('/locations');
    return [
      for (final e in (json['items'] as List? ?? const []))
        CampusZone.fromJson(e as Map<String, dynamic>),
    ];
  }

  @override
  Future<PublishedPost> createPost(NewPost post) async {
    final content = post.content?.trim();
    final json = await _api.sendMultipart(
      'POST',
      '/posts',
      fields: {
        if (content != null && content.isNotEmpty) 'content': content,
        if (post.locationTagId != null) 'locationTagId': '${post.locationTagId}',
        if (post.isMoment) 'isMoment': 'true',
        if (!post.commentsEnabled) 'commentsEnabled': 'false',
      },
      files: {
        if (post.imageBack != null) 'imageBack': (post.imageBack!.filename, post.imageBack!.bytes),
        if (post.imageFront != null) 'imageFront': (post.imageFront!.filename, post.imageFront!.bytes),
      },
    );
    return PublishedPost.fromJson(json);
  }
}

/// Sample data for `--dart-define=FAKE_DATA=true` and tests. Zone names match `scripts/seed.py`.
class FakePostRepository implements PostRepository {
  FakePostRepository({List<CampusZone>? zones, this.latency = const Duration(milliseconds: 300)})
    : _zones = zones ?? FakeSpottedRepository.sampleZones;

  final List<CampusZone> _zones;
  final Duration latency;

  /// Every post "sent", for tests.
  final List<NewPost> sent = [];

  /// Set to make the next calls fail like the server would (e.g. ApiException(409, ...)).
  ApiException? failWith;
  ApiException? zonesFailWith;

  Future<void> _wait() async {
    if (latency > Duration.zero) await Future<void>.delayed(latency);
  }

  @override
  Future<List<CampusZone>> zones() async {
    await _wait();
    if (zonesFailWith != null) throw zonesFailWith!;
    return _zones;
  }

  @override
  Future<PublishedPost> createPost(NewPost post) async {
    sent.add(post);
    await _wait();
    if (failWith != null) throw failWith!;
    String? zone;
    for (final z in _zones) {
      if (z.tagId == post.locationTagId) zone = z.zoneName;
    }
    return PublishedPost(
      postId: 300 + sent.length,
      content: post.content?.trim(),
      zoneName: zone,
      isMoment: post.isMoment && !post.isTextPost,
    );
  }
}

final postRepositoryProvider = Provider<PostRepository>((ref) {
  final baseUrl = ref.watch(apiBaseUrlProvider);
  if (baseUrl.isEmpty) return FakePostRepository();
  return HttpPostRepository(
    ApiClient(
      baseUrl: baseUrl,
      token: ref.watch(authTokenProvider),
      onUnauthorized: () => ref.read(authProvider.notifier).sessionExpired(),
    ),
  );
});
