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
