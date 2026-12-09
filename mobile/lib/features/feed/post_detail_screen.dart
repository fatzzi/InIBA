import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api_client.dart';
import 'feed_model.dart';
import 'feed_providers.dart';
import 'post_card.dart';

/// Full view of one post (SCRUM-41, wireframe 2-2, API doc 4.4).
///
/// Shows the post handed over from the feed straight away, then the fresh copy from `GET /posts/{postId}`.
/// The front photo sits as a small inset over the back photo.
class PostDetailScreen extends ConsumerWidget {
  const PostDetailScreen({super.key, required this.postId, this.initial});

  final int postId;
  final Post? initial;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(postProvider(postId));
    final post = state.valueOrNull ?? (state.hasError ? null : initial);

    Widget body;
    if (post != null) {
      body = RefreshIndicator(
        onRefresh: () {
          ref.read(reactionOverridesProvider.notifier).state = const {};
          ref.read(commentsAddedProvider.notifier).state = const {};
          return ref.refresh(postProvider(postId).future);
        },
        child: _PostBody(post: post),
      );
    } else if (state.hasError) {
      final error = state.error;
      final notFound = error is ApiException && error.code == 404;
      body = Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                notFound
                    ? 'This post was removed.'
                    : (error is ApiException
                          ? error.message
                          : 'Could not load this post.'),
                textAlign: TextAlign.center,
              ),
              if (!notFound) ...[
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: () => ref.invalidate(postProvider(postId)),
                  child: const Text('Retry'),
                ),
              ],
            ],
          ),
        ),
      );
    } else {
      body = const Center(child: CircularProgressIndicator());
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Post'), centerTitle: true),
      body: body,
    );
  }
}

class _PostBody extends StatelessWidget {
  const _PostBody({required this.post});

  final Post post;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final caption = post.content;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      children: [
        AuthorRow(post: post, showZone: true),
        if (post.hasPhoto) ...[
          const SizedBox(height: 14),
          _InsetPhotos(post: post),
        ],
        if (caption != null && caption.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text(
            caption,
            key: const Key('post-caption'),
            style: theme.textTheme.bodyLarge,
          ),
        ],
        const SizedBox(height: 14),
        ReactionSummary(post: post),
      ],
    );
  }
}

/// BeReal-style: back photo full width, front photo as a small inset in the corner.
class _InsetPhotos extends StatelessWidget {
  const _InsetPhotos({required this.post});

  final Post post;

  @override
  Widget build(BuildContext context) {
    final back = post.imageBack;
    final front = post.imageFront;
    final main = (back != null && back.isNotEmpty) ? back : front!;
    final inset = (main == back && front != null && front.isNotEmpty)
        ? front
        : null;
    // 3:4 like the camera, but never taller than about half a phone screen so the caption stays in view.
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 440),
        child: AspectRatio(
          aspectRatio: 3 / 4,
          child: Stack(
            children: [
              Positioned.fill(
                child: PostImage(
                  key: const Key('image-main'),
                  url: main,
                  radius: 14,
                ),
              ),
              if (inset != null)
                Positioned(
                  left: 12,
                  top: 12,
                  width: 110,
                  height: 146,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: Theme.of(context).colorScheme.surface,
                        width: 2,
                      ),
                    ),
                    child: PostImage(
                      key: const Key('image-inset'),
                      url: inset,
                      radius: 10,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
