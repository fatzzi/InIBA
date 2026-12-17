import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api_client.dart';
import '../../core/media_url.dart';
import 'profile_model.dart';
import 'profile_providers.dart';
import 'profile_screen.dart' show openPost, textPostLabel;

/// The Timeline tab on a profile (SCRUM-80, wireframe 3-6): the student's posts grouped by day, newest day
/// first, a page of days at a time. Tapping a post opens it in full.
class TimelineSliver extends ConsumerWidget {
  const TimelineSliver({super.key, required this.studentId, this.now});

  final int studentId;

  /// Fixed "now" for "Today" / "Yesterday" (tests); defaults to the clock.
  final DateTime? now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = timelineControllerProvider(studentId);
    final state = ref.watch(provider);
    return state.when(
      loading: () => const SliverToBoxAdapter(
        child: Padding(
          padding: EdgeInsets.all(32),
          child: Center(child: CircularProgressIndicator()),
        ),
      ),
      error: (e, _) => SliverToBoxAdapter(
        child: Padding(
          key: const Key('timeline-error'),
          padding: const EdgeInsets.all(32),
          child: Column(
            children: [
              Text(
                e is ApiException ? e.message : 'Could not load the timeline.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: () => ref.invalidate(provider),
                child: const Text('Retry'),
              ),
            ],
          ),
        ),
      ),
      data: (data) {
        if (data.days.isEmpty) {
          return const SliverPadding(
            padding: EdgeInsets.all(32),
            sliver: SliverToBoxAdapter(
              child: Center(
                key: Key('timeline-empty'),
                child: Text('No posts on the timeline yet'),
              ),
            ),
          );
        }
        return SliverMainAxisGroup(
          slivers: [
            SliverList.builder(
              key: const Key('timeline-list'),
              itemCount: data.days.length,
              itemBuilder: (context, i) {
                if (i >= data.days.length - 2 &&
                    data.isMore &&
                    !data.loadingMore &&
                    data.loadMoreError == null) {
                  WidgetsBinding.instance.addPostFrameCallback(
                    (_) => ref.read(provider.notifier).loadMore(),
                  );
                }
                return _DaySection(day: data.days[i], now: now);
              },
            ),
            SliverToBoxAdapter(
              child: data.loadingMore
                  ? const Padding(
                      padding: EdgeInsets.all(16),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  : data.loadMoreError != null
                  ? Center(
                      child: TextButton.icon(
                        key: const Key('timeline-retry-more'),
                        onPressed: () => ref.read(provider.notifier).loadMore(),
                        icon: const Icon(Icons.refresh),
                        label: Text('${data.loadMoreError} Tap to retry.'),
                      ),
                    )
                  : const SizedBox(height: 24),
            ),
          ],
        );
      },
    );
  }
}

const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

/// "Today", "Yesterday", or "Mon, 30 Nov".
String dayLabel(DateTime date, {DateTime? now}) {
  final n = now ?? DateTime.now();
  final today = DateTime(n.year, n.month, n.day);
  final diff = today
      .difference(DateTime(date.year, date.month, date.day))
      .inDays;
  if (diff == 0) return 'Today';
  if (diff == 1) return 'Yesterday';
  return '${_weekdays[date.weekday - 1]}, ${date.day} ${_months[date.month - 1]}';
}

String _clock(DateTime utc) {
  final t = utc.toLocal();
  final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
  return '$h:${t.minute.toString().padLeft(2, '0')} ${t.hour < 12 ? 'am' : 'pm'}';
}

class _DaySection extends StatelessWidget {
  const _DaySection({required this.day, this.now});

  final TimelineDay day;
  final DateTime? now;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            dayLabel(day.date, now: now),
            key: Key('day-${day.date.year}-${day.date.month}-${day.date.day}'),
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          for (final post in day.posts) _TimelineRow(post: post),
        ],
      ),
    );
  }
}

class _TimelineRow extends StatelessWidget {
  const _TimelineRow({required this.post});

  final TimelinePost post;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final photo = mediaUrl(post.thumbnail);
    final placeholder = Icon(
      photo == null ? Icons.notes : Icons.image_outlined,
      color: scheme.onSurfaceVariant,
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: scheme.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: BorderSide(color: scheme.outlineVariant),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: Key('post-${post.postId}'),
          onTap: () => openPost(context, post.postId),
          child: Row(
            children: [
              SizedBox(
                width: 64,
                height: 64,
                child: ColoredBox(
                  color: scheme.surfaceContainerHighest,
                  child: photo == null
                      ? Center(child: placeholder)
                      : Image.network(
                          photo,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => Center(child: placeholder),
                        ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      post.excerpt == null || post.excerpt!.isEmpty
                          ? 'Photo'
                          : textPostLabel(post.excerpt!),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _clock(post.timestamp),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 8),
                child: Icon(Icons.chevron_right),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
