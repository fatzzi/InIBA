import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api_client.dart';
import '../auth/presentation/auth_controller.dart';
import '../profile/profile_providers.dart'
    show apiBaseUrlProvider, authTokenProvider;
import 'feed_filters.dart';
import 'feed_model.dart';
import 'feed_repository.dart';

final feedRepositoryProvider = Provider<FeedRepository>((ref) {
  final baseUrl = ref.watch(apiBaseUrlProvider);
  if (baseUrl.isEmpty) return FakeFeedRepository();
  return HttpFeedRepository(
    ApiClient(
      baseUrl: baseUrl,
      token: ref.watch(authTokenProvider),
      onUnauthorized: () => ref.read(authProvider.notifier).sessionExpired(),
    ),
  );
});

class FeedState {
  const FeedState({
    required this.posts,
    required this.isMore,
    this.loadingMore = false,
    this.loadMoreError,
  });

  final List<Post> posts;
  final bool isMore;
  final bool loadingMore;
  final String? loadMoreError;

  FeedState copyWith({
    List<Post>? posts,
    bool? isMore,
    bool? loadingMore,
    String? loadMoreError,
    bool clearError = false,
  }) => FeedState(
    posts: posts ?? this.posts,
    isMore: isMore ?? this.isMore,
    loadingMore: loadingMore ?? this.loadingMore,
    loadMoreError: clearError ? null : (loadMoreError ?? this.loadMoreError),
  );
}

/// The filters the feed is showing (SCRUM-30). Changing them reloads the feed from the top.
final feedFiltersProvider = StateProvider<FeedFilters>((_) => FeedFilters.none);

/// Preset campus zones for the filter sheet (GET /locations).
final zonesProvider = FutureProvider<List<Zone>>(
  (ref) => ref.watch(feedRepositoryProvider).fetchZones(),
);

/// The main feed with infinite paging (SCRUM-41), narrowed by [feedFiltersProvider].
class FeedController extends AutoDisposeAsyncNotifier<FeedState> {
  /// Bumped on every (re)build, e.g. when the filters change, so a page for the old filters is dropped.
  int _generation = 0;
  bool _disposed = false;

  @override
  Future<FeedState> build() async {
    _disposed = false;
    final generation = ++_generation;
    ref.onDispose(() {
      if (generation == _generation) _disposed = true;
    });
    final filters = ref.watch(feedFiltersProvider);
    final page = await ref
        .watch(feedRepositoryProvider)
        .fetchFeed(offset: 0, filters: filters);
    return FeedState(posts: page.items, isMore: page.isMore);
  }

  Future<void> loadMore() async {
    final current = state.valueOrNull;
    if (current == null || !current.isMore || current.loadingMore) return;
    final generation = _generation;
    bool stale() => _disposed || generation != _generation;
    state = AsyncData(current.copyWith(loadingMore: true, clearError: true));
    try {
      final page = await ref
          .read(feedRepositoryProvider)
          .fetchFeed(
            offset: current.posts.length,
            filters: ref.read(feedFiltersProvider),
          );
      if (stale()) return;
      // A post can shift onto the next page when new ones arrive; skip ids already shown.
      final seen = {for (final p in current.posts) p.postId};
      state = AsyncData(
        current.copyWith(
          posts: [
            ...current.posts,
            ...page.items.where((p) => !seen.contains(p.postId)),
          ],
          isMore: page.isMore,
          loadingMore: false,
          clearError: true,
        ),
      );
    } on Exception catch (e) {
      if (stale()) return;
      state = AsyncData(
        current.copyWith(
          loadingMore: false,
          loadMoreError: e is ApiException
              ? e.message
              : 'Could not load more posts.',
        ),
      );
    }
  }
}

final feedControllerProvider =
    AsyncNotifierProvider.autoDispose<FeedController, FeedState>(
      FeedController.new,
    );

/// Full view of one post (GET /posts/{postId}).
final postProvider = FutureProvider.autoDispose.family<Post, int>(
  (ref, postId) => ref.watch(feedRepositoryProvider).fetchPost(postId),
);

/// Reactions the student has just made, by post id (SCRUM-46). Feed cards and the full post view show these over
/// the copy they loaded, so both stay in step. Cleared on pull-to-refresh, when the server's numbers win again.
final reactionOverridesProvider = StateProvider<Map<int, ReactionState>>(
  (_) => const {},
);

/// Reacts, changes or removes the caller's reaction, showing the result at once and undoing it if the call fails.
class ReactionController {
  ReactionController(this._ref);

  final Ref _ref;
  final Set<int> _busy = {};

  /// Applies [emoji] to [post]; the same emoji as the current one removes it (API doc 5.2).
  /// Returns an error message when the call failed (the change is rolled back), otherwise null.
  Future<String?> choose(Post post, String emoji) async {
    final id = post.postId;
    if (!_busy.add(id)) return null; // ignore taps while the last one is in flight
    final overrides = _ref.read(reactionOverridesProvider.notifier);
    final before =
        _ref.read(reactionOverridesProvider)[id] ??
        ReactionState(
          postId: id,
          reactionCount: post.reactionCount,
          yourReaction: post.yourReaction,
        );
    final removing = before.yourReaction == emoji;
    void put(ReactionState s) =>
        overrides.update((m) => {...m, id: s});
    put(
      ReactionState(
        postId: id,
        yourReaction: removing ? null : emoji,
        reactionCount: before.reactionCount +
            (removing ? -1 : (before.yourReaction == null ? 1 : 0)),
      ),
    );
    try {
      final repo = _ref.read(feedRepositoryProvider);
      put(
        removing
            ? await repo.removeReaction(id)
            : await repo.react(id, emoji),
      );
      return null;
    } on ApiException catch (e) {
      put(before);
      return e.message;
    } on Exception {
      put(before);
      return 'Could not save your reaction.';
    } finally {
      _busy.remove(id);
    }
  }
}

final reactionControllerProvider = Provider<ReactionController>(
  ReactionController.new,
);

/// Comments the student has added this session, by post id (SCRUM-47), so the count on the card and the full
/// post view goes up at once. Cleared on pull-to-refresh, when the server's count wins again.
final commentsAddedProvider = StateProvider<Map<int, int>>((_) => const {});

class CommentsState {
  const CommentsState({
    required this.comments,
    required this.isMore,
    this.loadingMore = false,
    this.loadMoreError,
  });

  final List<Comment> comments;
  final bool isMore;
  final bool loadingMore;
  final String? loadMoreError;

  CommentsState copyWith({
    List<Comment>? comments,
    bool? isMore,
    bool? loadingMore,
    String? loadMoreError,
    bool clearError = false,
  }) => CommentsState(
    comments: comments ?? this.comments,
    isMore: isMore ?? this.isMore,
    loadingMore: loadingMore ?? this.loadingMore,
    loadMoreError: clearError ? null : (loadMoreError ?? this.loadMoreError),
  );
}

/// A post's comment thread, oldest first, loaded a page at a time (SCRUM-47).
class CommentsController
    extends AutoDisposeFamilyAsyncNotifier<CommentsState, int> {
  @override
  Future<CommentsState> build(int arg) async {
    final page = await ref
        .watch(feedRepositoryProvider)
        .fetchComments(arg, offset: 0);
    return CommentsState(comments: page.items, isMore: page.isMore);
  }

  Future<void> loadMore() async {
    final current = state.valueOrNull;
    if (current == null || !current.isMore || current.loadingMore) return;
    state = AsyncData(current.copyWith(loadingMore: true, clearError: true));
    try {
      final page = await ref
          .read(feedRepositoryProvider)
          .fetchComments(arg, offset: current.comments.length);
      final seen = {for (final c in current.comments) c.commentId};
      state = AsyncData(
        current.copyWith(
          comments: [
            ...current.comments,
            ...page.items.where((c) => !seen.contains(c.commentId)),
          ],
          isMore: page.isMore,
          loadingMore: false,
          clearError: true,
        ),
      );
    } on Exception catch (e) {
      state = AsyncData(
        current.copyWith(
          loadingMore: false,
          loadMoreError: e is ApiException
              ? e.message
              : 'Could not load more comments.',
        ),
      );
    }
  }

  /// Posts [text]; on success it joins the end of the thread and the post's count goes up.
  /// Returns an error message when it failed (nothing changes), otherwise null.
  Future<String?> add(String text) async {
    try {
      final c = await ref.read(feedRepositoryProvider).addComment(arg, text);
      final current = state.valueOrNull;
      if (current != null) {
        state = AsyncData(
          current.copyWith(comments: [...current.comments, c]),
        );
      }
      ref
          .read(commentsAddedProvider.notifier)
          .update((m) => {...m, arg: (m[arg] ?? 0) + 1});
      return null;
    } on ApiException catch (e) {
      return e.message;
    } on Exception {
      return 'Could not post your comment.';
    }
  }
}

final commentsControllerProvider = AsyncNotifierProvider.autoDispose
    .family<CommentsController, CommentsState, int>(CommentsController.new);
