import '../../core/api_client.dart';
import 'feed_filters.dart';
import 'feed_model.dart';

const kFeedPageSize = 20;
const kCommentPageSize = 20;

abstract class FeedRepository {
  /// One page of the main feed, newest first (API doc 4.1). A 403 means the feed is locked until the
  /// student posts today.
  Future<PagedList<Post>> fetchFeed({
    required int offset,
    int limit = kFeedPageSize,
    FeedFilters filters = FeedFilters.none,
  });

  /// The preset campus zones, in id order (API doc 4.6).
  Future<List<Zone>> fetchZones();

  /// Full view of one post (API doc 4.4). 404 if it was removed.
  Future<Post> fetchPost(int postId);

  /// React with one of [kReactionEmoji]'s keys; replaces any earlier reaction (API doc 5.1).
  Future<ReactionState> react(int postId, String emoji);

  /// Take back your reaction (API doc 5.2).
  Future<ReactionState> removeReaction(int postId);

  /// One page of a post's comments, oldest first (API doc 5.4).
  Future<PagedList<Comment>> fetchComments(
    int postId, {
    required int offset,
    int limit = kCommentPageSize,
  });

  /// Adds a comment (API doc 5.3); the server trims the text and rejects empty or over-long ones.
  Future<Comment> addComment(int postId, String text);
}

class HttpFeedRepository implements FeedRepository {
  HttpFeedRepository(this._api);

  final ApiClient _api;

  @override
  Future<PagedList<Post>> fetchFeed({
    required int offset,
    int limit = kFeedPageSize,
    FeedFilters filters = FeedFilters.none,
  }) async {
    final json = await _api.getJson(
      '/feed',
      query: {...filters.toQuery(), 'offset': offset, 'limit': limit},
    );
    return Post.pageFromJson(json);
  }

  @override
  Future<List<Zone>> fetchZones() async {
    final json = await _api.getJson('/locations');
    return [
      for (final z in (json['items'] as List? ?? const []))
        Zone.fromJson(z as Map<String, dynamic>),
    ];
  }

  @override
  Future<Post> fetchPost(int postId) async =>
      Post.fromJson(await _api.getJson('/posts/$postId'));

  @override
  Future<ReactionState> react(int postId, String emoji) async =>
      ReactionState.fromJson(
        await _api.sendJson('POST', '/posts/$postId/reactions', {
          'emoji': emoji,
        }),
      );

  @override
  Future<ReactionState> removeReaction(int postId) async =>
      ReactionState.fromJson(
        await _api.deleteJson('/posts/$postId/reactions'),
      );

  @override
  Future<PagedList<Comment>> fetchComments(
    int postId, {
    required int offset,
    int limit = kCommentPageSize,
  }) async => Comment.pageFromJson(
    await _api.getJson(
      '/posts/$postId/comments',
      query: {'offset': offset, 'limit': limit},
    ),
  );

  @override
  Future<Comment> addComment(int postId, String text) async =>
      Comment.fromJson(
        await _api.sendJson('POST', '/posts/$postId/comments', {'text': text}),
      );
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
  final List<FeedFilters> requestedFilters = [];

  static const zones = [
    Zone(tagId: 1, zoneName: 'Library'),
    Zone(tagId: 2, zoneName: 'CED'),
    Zone(tagId: 3, zoneName: 'AMAN Tower'),
    Zone(tagId: 4, zoneName: 'Hostel'),
    Zone(tagId: 5, zoneName: 'Sports Complex'),
    Zone(tagId: 6, zoneName: 'Cafeteria'),
    Zone(tagId: 7, zoneName: 'Main Gate'),
  ];

  /// What the sample authors' profiles say: (department, batch, societies).
  static const authorProfiles = <int, (String, int, List<String>)>{
    1: ('Business', 2027, ['Debating Society']),
    2: ('Business', 2027, ['Debating Society', 'IEEE']),
    3: ('Computer Science', 2026, ['IEEE']),
  };

  /// Same rules as the server: every set filter must match; names ignore case and spaces.
  static bool matches(Post p, FeedFilters f) {
    final (dept, batch, societies) =
        authorProfiles[p.author.studentId] ?? ('', 0, const <String>[]);
    String norm(String s) => s.trim().toLowerCase();
    return (f.zone == null || p.locationTag?.tagId == f.zone!.tagId) &&
        (f.department == null || norm(dept) == norm(f.department!)) &&
        (f.society == null ||
            societies.any((s) => norm(s) == norm(f.society!))) &&
        (f.batch == null || batch == f.batch);
  }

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
    FeedFilters filters = FeedFilters.none,
  }) async {
    requestedOffsets.add(offset);
    requestedFilters.add(filters);
    await _wait();
    if (offset > 0 && failNextPagesWith != null) throw failNextPagesWith!;
    final shown = posts.where((p) => matches(p, filters)).toList();
    final end = (offset + limit).clamp(0, shown.length);
    return PagedList(
      items: shown.sublist(offset.clamp(0, end), end),
      isMore: end < shown.length,
    );
  }

  @override
  Future<List<Zone>> fetchZones() async {
    await _wait();
    return zones;
  }

  @override
  Future<Post> fetchPost(int postId) async {
    await _wait();
    for (final p in posts) {
      if (p.postId == postId) return p;
    }
    throw ApiException(404, 'Post not found');
  }

  /// Calls made, as `react:<postId>:<emoji>` and `remove:<postId>`.
  final List<String> reactionCalls = [];

  /// When set, only reaction calls throw this.
  ApiException? failReactionsWith;

  int _index(int postId) {
    final i = posts.indexWhere((p) => p.postId == postId);
    if (i < 0) throw ApiException(404, 'Post not found');
    return i;
  }

  Post _withReaction(int i, int delta, String? emoji) {
    final p = posts[i];
    return posts[i] = Post(
      postId: p.postId,
      author: p.author,
      timestamp: p.timestamp,
      content: p.content,
      imageBack: p.imageBack,
      imageFront: p.imageFront,
      isMoment: p.isMoment,
      locationTag: p.locationTag,
      reactionCount: p.reactionCount + delta,
      commentCount: p.commentCount,
      yourReaction: emoji,
    );
  }

  @override
  Future<ReactionState> react(int postId, String emoji) async {
    reactionCalls.add('react:$postId:$emoji');
    await _wait();
    if (failReactionsWith != null) throw failReactionsWith!;
    final i = _index(postId);
    final p = _withReaction(i, posts[i].yourReaction == null ? 1 : 0, emoji);
    return ReactionState(
      postId: postId,
      reactionCount: p.reactionCount,
      yourReaction: emoji,
    );
  }

  @override
  Future<ReactionState> removeReaction(int postId) async {
    reactionCalls.add('remove:$postId');
    await _wait();
    if (failReactionsWith != null) throw failReactionsWith!;
    final i = _index(postId);
    if (posts[i].yourReaction == null) {
      throw ApiException(404, 'You have not reacted to this post');
    }
    final p = _withReaction(i, -1, null);
    return ReactionState(postId: postId, reactionCount: p.reactionCount);
  }

  /// Comments by post id, oldest first. Seed it in a test to start with a thread.
  final Map<int, List<Comment>> comments = {};

  /// When set, only comment calls throw this.
  ApiException? failCommentsWith;

  @override
  Future<PagedList<Comment>> fetchComments(
    int postId, {
    required int offset,
    int limit = kCommentPageSize,
  }) async {
    await _wait();
    if (failCommentsWith != null) throw failCommentsWith!;
    _index(postId);
    final all = comments[postId] ?? const <Comment>[];
    final end = (offset + limit).clamp(0, all.length);
    return PagedList(
      items: all.sublist(offset.clamp(0, end), end),
      isMore: end < all.length,
    );
  }

  @override
  Future<Comment> addComment(int postId, String text) async {
    await _wait();
    if (failCommentsWith != null) throw failCommentsWith!;
    _index(postId);
    final list = comments.putIfAbsent(postId, () => []);
    final c = Comment(
      commentId: 1000 + list.length,
      postId: postId,
      author: const Author(studentId: 1, name: 'Fatima K.'),
      text: text.trim(),
      timestamp: DateTime.now().toUtc(),
    );
    list.add(c);
    return c;
  }
}
