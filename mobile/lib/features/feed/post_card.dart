import 'package:flutter/material.dart';
import '../../core/media_url.dart';

import '../profile/edit_profile_screen.dart' show ProfileAvatar;
import '../profile/profile_screen.dart';
import '../reports/report_flow.dart';
import 'feed_model.dart';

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

/// Reaction total (with your own reaction's emoji when you reacted) and comment count. Reacting itself and
/// opening comments are separate stories.
class ReactionSummary extends StatelessWidget {
  const ReactionSummary({super.key, required this.post});

  final Post post;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final mine = kReactionEmoji[post.yourReaction];
    return Row(
      key: const Key('reaction-row'),
      children: [
        Semantics(
          label:
              '${post.reactionCount} reactions${mine == null ? '' : ', you reacted $mine'}',
          child: ExcludeSemantics(
            child: Row(
              children: [
                Text(mine ?? '🤍', style: const TextStyle(fontSize: 16)),
                const SizedBox(width: 4),
                Text('${post.reactionCount}', style: muted),
              ],
            ),
          ),
        ),
        const SizedBox(width: 18),
        Semantics(
          label: '${post.commentCount} comments',
          child: ExcludeSemantics(
            child: Row(
              children: [
                Icon(
                  Icons.chat_bubble_outline,
                  size: 16,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 4),
                Text('${post.commentCount}', style: muted),
              ],
            ),
          ),
        ),
      ],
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
