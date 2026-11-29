import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/api_client.dart';
import '../features/feed/feed_model.dart';
import '../features/feed/feed_providers.dart';
import '../features/feed/post_card.dart';
import '../features/feed/post_detail_screen.dart';

/// Main feed (SCRUM-41, wireframe 2-1): a scrollable list of post cards, newest first, that loads the next page
/// as you near the end. Tap a card for the full post. Pull down to refresh.
///
/// States: loading, error with Retry, empty, and locked (403 until the student posts today, wireframe 2-7).
class FeedScreen extends ConsumerWidget {
  const FeedScreen({super.key, this.onCreatePost});

  /// Opens the Post tab (from the locked and empty states).
  final VoidCallback? onCreatePost;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(feedControllerProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'InIBA',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
      body: state.when(
        loading: () => const Center(
          child: CircularProgressIndicator(key: Key('feed-loading')),
        ),
        error: (error, _) {
          if (error is ApiException && error.code == 403) {
            return _Message(
              key: const Key('feed-locked'),
              icon: Icons.lock_outline,
              title: 'Post to unlock the feed',
              message: error.message,
              action: onCreatePost == null
                  ? null
                  : FilledButton(
                      onPressed: onCreatePost,
                      child: const Text('Post now'),
                    ),
            );
          }
          return _Message(
            key: const Key('feed-error'),
            icon: Icons.wifi_off_outlined,
            title: "Couldn't load the feed",
            message: error is ApiException
                ? error.message
                : 'Something went wrong.',
            action: FilledButton(
              onPressed: () => ref.invalidate(feedControllerProvider),
              child: const Text('Retry'),
            ),
          );
        },
        data: (data) => RefreshIndicator(
          onRefresh: () => ref.refresh(feedControllerProvider.future),
          child: data.posts.isEmpty
              ? _ScrollableMessage(
                  child: _Message(
                    key: const Key('feed-empty'),
                    icon: Icons.dynamic_feed_outlined,
                    title: 'Quiet on campus',
                    message:
                        'No posts yet. Be the first to share your IBA Moment.',
                    action: onCreatePost == null
                        ? null
                        : OutlinedButton(
                            onPressed: onCreatePost,
                            child: const Text('Post something'),
                          ),
                  ),
                )
              : _FeedList(
                  data: data,
                  onLoadMore: () =>
                      ref.read(feedControllerProvider.notifier).loadMore(),
                ),
        ),
      ),
    );
  }
}

class _FeedList extends StatelessWidget {
  const _FeedList({required this.data, required this.onLoadMore});

  final FeedState data;
  final VoidCallback onLoadMore;

  void _open(BuildContext context, Post post) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => PostDetailScreen(postId: post.postId, initial: post),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final posts = data.posts;
    final hasFooter = data.isMore || data.loadMoreError != null;
    return ListView.builder(
      key: const Key('feed-list'),
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.only(top: 8, bottom: 24),
      itemCount: posts.length + (hasFooter ? 1 : 0),
      itemBuilder: (context, index) {
        // Start the next page a few cards before the end.
        if (index >= posts.length - 3 &&
            data.isMore &&
            !data.loadingMore &&
            data.loadMoreError == null) {
          WidgetsBinding.instance.addPostFrameCallback((_) => onLoadMore());
        }
        if (index < posts.length) {
          final post = posts[index];
          return PostCard(post: post, onTap: () => _open(context, post));
        }
        final error = data.loadMoreError;
        if (error != null) {
          return Padding(
            key: const Key('feed-more-error'),
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                Text(error, textAlign: TextAlign.center),
                TextButton(
                  onPressed: onLoadMore,
                  child: const Text('Try again'),
                ),
              ],
            ),
          );
        }
        return const Padding(
          padding: EdgeInsets.all(16),
          child: Center(
            child: CircularProgressIndicator(key: Key('feed-more-loading')),
          ),
        );
      },
    );
  }
}

/// Lets pull-to-refresh work on a screen with no list.
class _ScrollableMessage extends StatelessWidget {
  const _ScrollableMessage({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => SingleChildScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: box.maxHeight),
        child: child,
      ),
    ),
  );
}

class _Message extends StatelessWidget {
  const _Message({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.action,
  });

  final IconData icon;
  final String title;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 56, color: theme.colorScheme.outline),
            const SizedBox(height: 12),
            Text(
              title,
              textAlign: TextAlign.center,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              message,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium,
            ),
            if (action != null) ...[const SizedBox(height: 16), action!],
          ],
        ),
      ),
    );
  }
}
