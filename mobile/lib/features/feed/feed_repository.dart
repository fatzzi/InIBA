import '../../core/api_client.dart';
import 'feed_model.dart';

const kFeedPageSize = 20;

abstract class FeedRepository {
  /// One page of the main feed, newest first (API doc 4.1). A 403 means the feed is locked until the
  /// student posts today.
  Future<PagedList<Post>> fetchFeed({
    required int offset,
    int limit = kFeedPageSize,
  });

  /// Full view of one post (API doc 4.4). 404 if it was removed.
  Future<Post> fetchPost(int postId);
}

class HttpFeedRepository implements FeedRepository {
  HttpFeedRepository(this._api);

  final ApiClient _api;

  @override
  Future<PagedList<Post>> fetchFeed({
    required int offset,
    int limit = kFeedPageSize,
  }) async {
    final json = await _api.getJson(
      '/feed',
      query: {'offset': offset, 'limit': limit},
    );
    return Post.pageFromJson(json);
  }

  @override
  Future<Post> fetchPost(int postId) async =>
      Post.fromJson(await _api.getJson('/posts/$postId'));
}

/// In-memory sample feed, used when no backend is configured (`FAKE_DATA=true`) and in tests.
class FakeFeedRepository implements FeedRepository {
  FakeFeedRepository({
    this.latency = const Duration(milliseconds: 250),
    List<Post>? posts,
    this.failWith,
    DateTime? now,
  }) : posts = posts ?? samplePosts(now ?? DateTime.now());

  final Duration latency;
  final List<Post> posts;

  /// When set, every call throws this (to exercise error and locked states).
  ApiException? failWith;

  /// When set, only the first page loads; later pages throw this.
  ApiException? failNextPagesWith;

  final List<int> requestedOffsets = [];

  static List<Post> samplePosts(DateTime now) {
    const sara = Author(studentId: 2, name: 'Sara A.');
    const hamza = Author(studentId: 3, name: 'Hamza K.');
    const fatima = Author(studentId: 1, name: 'Fatima K.');
    const library = Zone(tagId: 1, zoneName: 'Library');
    const cafeteria = Zone(tagId: 6, zoneName: 'Cafeteria');
    const captions = [
      'Library grind begins',
      'anyone up for chai at the tower?',
      'Debate practice ran late again',
      'Sunset from AMAN Tower',
      'CED lab, again',
    ];
    final authors = [sara, hamza, fatima];
    return [
      for (var i = 0; i < 45; i++)
        Post(
          postId: 500 - i,
          author: authors[i % 3],
          timestamp: now.toUtc().subtract(Duration(minutes: 2 + i * 7)),
          content: captions[i % captions.length],
          imageBack: i % 2 == 0
              ? 'https://example.invalid/posts/${500 - i}b.jpg'
              : null,
          imageFront: i % 2 == 0
              ? 'https://example.invalid/posts/${500 - i}f.jpg'
              : null,
          isMoment: i % 2 == 0,
          locationTag: i % 4 == 0 ? library : (i % 4 == 2 ? cafeteria : null),
          reactionCount: (i * 5) % 17,
          commentCount: i % 4,
          yourReaction: i == 0 ? 'fire' : null,
        ),
    ];
  }

  Future<void> _wait() async {
    if (latency > Duration.zero) await Future<void>.delayed(latency);
    final error = failWith;
    if (error != null) throw error;
  }

  @override
  Future<PagedList<Post>> fetchFeed({
    required int offset,
    int limit = kFeedPageSize,
  }) async {
    requestedOffsets.add(offset);
    await _wait();
    if (offset > 0 && failNextPagesWith != null) throw failNextPagesWith!;
    final end = (offset + limit).clamp(0, posts.length);
    return PagedList(
      items: posts.sublist(offset.clamp(0, end), end),
      isMore: end < posts.length,
    );
  }

  @override
  Future<Post> fetchPost(int postId) async {
    await _wait();
    for (final p in posts) {
      if (p.postId == postId) return p;
    }
    throw ApiException(404, 'Post not found');
  }
}
