import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api_client.dart';
import '../profile/edit_profile_screen.dart' show ProfileAvatar;
import 'feed_model.dart';
import 'feed_providers.dart';

/// A post's comment thread and the box to add one (SCRUM-47, API doc 5.3, 5.4): oldest first, a page at a time.
class CommentsScreen extends ConsumerStatefulWidget {
  const CommentsScreen({super.key, required this.post, this.now});

  final Post post;

  /// Fixed "now" for the relative times (tests); defaults to the clock.
  final DateTime? now;

  @override
  ConsumerState<CommentsScreen> createState() => _CommentsScreenState();
}

class _CommentsScreenState extends ConsumerState<CommentsScreen> {
  final _text = TextEditingController();
  bool _sending = false;
  String? _error;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final text = _text.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() {
      _sending = true;
      _error = null;
    });
    final error = await ref
        .read(commentsControllerProvider(widget.post.postId).notifier)
        .add(text);
    if (!mounted) return;
    setState(() {
      _sending = false;
      _error = error;
      if (error == null) _text.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final id = widget.post.postId;
    final state = ref.watch(commentsControllerProvider(id));
    return Scaffold(
      appBar: AppBar(title: const Text('Comments'), centerTitle: true),
      body: Column(
        children: [
          Expanded(
            child: state.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => Center(
                key: const Key('comments-error'),
                child: Padding(
                  padding: const EdgeInsets.all(32),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        e is ApiException
                            ? (e.code == 404
                                  ? 'This post was removed.'
                                  : e.message)
                            : 'Could not load comments.',
                        textAlign: TextAlign.center,
                      ),
                      if (!(e is ApiException && e.code == 404)) ...[
                        const SizedBox(height: 12),
                        FilledButton(
                          onPressed: () =>
                              ref.invalidate(commentsControllerProvider(id)),
                          child: const Text('Retry'),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              data: (data) => _Thread(
                data: data,
                now: widget.now,
                open: widget.post.commentsEnabled,
                onLoadMore: () => ref
                    .read(commentsControllerProvider(id).notifier)
                    .loadMore(),
              ),
            ),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
              child: Text(
                _error!,
                key: const Key('comment-error'),
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          if (!widget.post.commentsEnabled)
            SafeArea(
              child: Padding(
                key: const Key('comments-off'),
                padding: const EdgeInsets.all(16),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.comments_disabled_outlined,
                      size: 18,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'Comments are off for this post',
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            )
          else
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        key: const Key('comment-field'),
                        controller: _text,
                        enabled: !_sending,
                        maxLength: kCommentMax,
                        maxLines: 3,
                        minLines: 1,
                        textInputAction: TextInputAction.send,
                        onSubmitted: (_) => _send(),
                        decoration: const InputDecoration(
                          hintText: 'Add a comment',
                          counterText: '',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    _sending
                        ? const Padding(
                            padding: EdgeInsets.all(12),
                            child: SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          )
                        : IconButton(
                            key: const Key('comment-send'),
                            tooltip: 'Post comment',
                            icon: const Icon(Icons.send),
                            onPressed: _send,
                          ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Thread extends StatelessWidget {
  const _Thread({
    required this.data,
    required this.onLoadMore,
    this.now,
    this.open = true,
  });

  final CommentsState data;
  final VoidCallback onLoadMore;
  final DateTime? now;

  /// False when comments are turned off for the post (SCRUM-87).
  final bool open;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (data.comments.isEmpty) {
      return Center(
        key: const Key('comments-empty'),
        child: Text(
          open
              ? 'No comments yet. Start the conversation.'
              : 'No comments on this post.',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      );
    }
    final hasFooter = data.isMore || data.loadMoreError != null;
    return ListView.builder(
      key: const Key('comments-list'),
      padding: const EdgeInsets.symmetric(vertical: 8),
      itemCount: data.comments.length + (hasFooter ? 1 : 0),
      itemBuilder: (context, i) {
        if (i < data.comments.length) {
          final c = data.comments[i];
          return ListTile(
            key: Key('comment-${c.commentId}'),
            leading: ProfileAvatar(
              radius: 18,
              name: c.author.name,
              url: c.author.profilePhoto,
            ),
            title: Row(
              children: [
                Flexible(
                  child: Text(
                    c.author.name,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  timeAgo(c.timestamp, now: now),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            subtitle: Text(c.text, style: theme.textTheme.bodyMedium),
          );
        }
        if (data.loadingMore) {
          return const Padding(
            padding: EdgeInsets.all(16),
            child: Center(child: CircularProgressIndicator()),
          );
        }
        return Padding(
          padding: const EdgeInsets.all(8),
          child: Column(
            children: [
              if (data.loadMoreError != null) Text(data.loadMoreError!),
              TextButton(
                key: const Key('comments-more'),
                onPressed: onLoadMore,
                child: Text(
                  data.loadMoreError != null
                      ? 'Try again'
                      : 'Show more comments',
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
