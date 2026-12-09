import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/media_url.dart';

import '../profile/edit_profile_screen.dart' show ProfileAvatar;
import '../profile/profile_screen.dart';
import '../reports/report_flow.dart';
import 'feed_model.dart';
import 'comments_screen.dart';
import 'feed_providers.dart';

/// One post in the feed (SCRUM-41, wireframe 2-1): author, time, back and front photos, caption, zone tag and
/// the reaction row. Tapping it opens the full view.
class PostCard extends StatelessWidget {
  const PostCard({
    super.key,
    required this.post,
    required this.onTap,
    this.now,
  });

  final Post post;
  final VoidCallback onTap;

  /// Fixed "now" for the relative time (tests); defaults to the clock.
  final DateTime? now;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final caption = post.content;
    return Card(
      key: Key('post-${post.postId}'),
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      elevation: 0,
      color: theme.colorScheme.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: theme.colorScheme.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AuthorRow(post: post, now: now),
              if (post.hasPhoto) ...[
                const SizedBox(height: 12),
                _CardPhotos(post: post),
              ],
              if (caption != null && caption.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(
                  caption,
                  maxLines: 4,
                  overflow: TextOverflow.ellipsis,
                  style: post.hasPhoto
                      ? theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        )
                      : theme.textTheme.bodyLarge,
                ),
              ],
              if (post.locationTag != null) ...[
                const SizedBox(height: 10),
                ZoneChip(zone: post.locationTag!),
              ],
              const SizedBox(height: 10),
              ReactionSummary(post: post),
            ],
          ),
        ),
      ),
    );
  }
}

/// Avatar, name and "Library · 2 min ago". Tapping the name opens that student's profile.
class AuthorRow extends StatelessWidget {
  const AuthorRow({
    super.key,
    required this.post,
    this.now,
    this.showZone = false,
  });

  final Post post;
  final DateTime? now;
  final bool showZone;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final zone = post.locationTag;
    final meta = [
      if (showZone && zone != null) zone.zoneName,
      timeAgo(post.timestamp, now: now),
      if (post.isMoment) 'IBA Moment',
    ].join(' · ');
    return InkWell(
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => ProfileScreen(studentId: post.author.studentId),
        ),
      ),
      child: Row(
        children: [
          ProfileAvatar(
            radius: 20,
            name: post.author.name,
            url: post.author.profilePhoto,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  post.author.name,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  meta,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          ReportPostButton(postId: post.postId), // SCRUM-50: "···" -> Report post
        ],
      ),
    );
  }
}

class ZoneChip extends StatelessWidget {
  const ZoneChip({super.key, required this.zone});

  final Zone zone;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: scheme.outline),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.place_outlined, size: 14, color: scheme.onSurfaceVariant),
          const SizedBox(width: 4),
          Text(zone.zoneName, style: const TextStyle(fontSize: 13)),
        ],
      ),
    );
  }
}

/// Reaction button and comment count (SCRUM-46). Tapping the reaction button opens the six emoji; picking one
/// reacts, picking your own again takes it back. Tapping the comment count opens the thread (SCRUM-47).
class ReactionSummary extends ConsumerWidget {
  const ReactionSummary({super.key, required this.post});

  final Post post;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final shown = ref.watch(
      reactionOverridesProvider.select((m) => m[post.postId]),
    );
    final count = shown?.reactionCount ?? post.reactionCount;
    final reaction = shown != null ? shown.yourReaction : post.yourReaction;
    final mine = kReactionEmoji[reaction];
    final comments =
        post.commentCount +
        ref.watch(commentsAddedProvider.select((m) => m[post.postId] ?? 0));
    return Row(
      key: const Key('reaction-row'),
      children: [
        Semantics(
          button: true,
          label:
              '$count reactions${mine == null ? '' : ', you reacted $mine'}. Double tap to react',
          child: ExcludeSemantics(
            child: InkWell(
              key: const Key('reaction-button'),
              borderRadius: BorderRadius.circular(999),
              onTap: () => _pick(context, ref, reaction),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
                child: Row(
                  children: [
                    Text(mine ?? '🤍', style: const TextStyle(fontSize: 18)),
                    const SizedBox(width: 4),
                    Text('$count', key: const Key('reaction-count'), style: muted),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 14),
        Semantics(
          button: true,
          label: '$comments comments. Double tap to open',
          child: ExcludeSemantics(
            child: InkWell(
              key: const Key('comments-button'),
              borderRadius: BorderRadius.circular(999),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => CommentsScreen(post: post),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
                child: Row(
                  children: [
                    Icon(
                      Icons.chat_bubble_outline,
                      size: 18,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 4),
                    Text('$comments', key: const Key('comment-count'), style: muted),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _pick(
    BuildContext context,
    WidgetRef ref,
    String? current,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final emoji = await showModalBottomSheet<String>(
      context: context,
      builder: (_) => _EmojiPicker(current: current),
    );
    if (emoji == null) return;
    final error = await ref
        .read(reactionControllerProvider)
        .choose(post, emoji);
    if (error != null) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(error)));
    }
  }
}

class _EmojiPicker extends StatelessWidget {
  const _EmojiPicker({this.current});

  final String? current;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 16, 12, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                for (final e in kReactionEmoji.entries)
                  Semantics(
                    button: true,
                    selected: e.key == current,
                    label: e.key == current
                        ? 'Remove ${e.key}'
                        : 'React ${e.key}',
                    child: ExcludeSemantics(
                      child: InkWell(
                        key: Key('emoji-${e.key}'),
                        customBorder: const CircleBorder(),
                        onTap: () => Navigator.of(context).pop(e.key),
                        child: Container(
                          width: 48,
                          height: 48,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: e.key == current
                                ? scheme.primaryContainer
                                : null,
                          ),
                          child: Text(
                            e.value,
                            style: const TextStyle(fontSize: 26),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            if (current != null) ...[
              const SizedBox(height: 8),
              Text(
                'Tap your reaction again to take it back',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Back and front photos side by side, as in wireframe 2-1. A single-camera post shows one photo.
class _CardPhotos extends StatelessWidget {
  const _CardPhotos({required this.post});

  final Post post;

  @override
  Widget build(BuildContext context) {
    final urls = [
      post.imageBack,
      post.imageFront,
    ].whereType<String>().where((u) => u.isNotEmpty).toList();
    return Row(
      children: [
        for (var i = 0; i < urls.length; i++) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(
            child: AspectRatio(aspectRatio: 1, child: PostImage(url: urls[i])),
          ),
        ],
      ],
    );
  }
}

/// Network image with a rounded frame and a grey placeholder while loading or on error.
class PostImage extends StatelessWidget {
  const PostImage({super.key, required this.url, this.radius = 10});

  final String url;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final placeholder = ColoredBox(
      color: scheme.surfaceContainerHighest,
      child: Center(child: Icon(Icons.image_outlined, color: scheme.outline)),
    );
    final resolved = mediaUrl(url);
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: resolved != null
          ? Image.network(
              resolved,
              fit: BoxFit.cover,
              loadingBuilder: (_, child, progress) =>
                  progress == null ? child : placeholder,
              errorBuilder: (_, _, _) => placeholder,
            )
          : placeholder,
    );
  }
}
