// SCRUM-86: campus heat map. Each zone with today's post count, coloured by how busy it is; quiet zones are
// shown, not hidden. Tapping a zone returns it, and the feed opens filtered to that zone.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api_client.dart';
import '../feed/feed_model.dart';
import 'campus_activity_repository.dart';

/// Open the heat map. Returns the zone the student tapped, or null.
Future<Zone?> openCampusActivity(BuildContext context) =>
    Navigator.of(context).push<Zone>(MaterialPageRoute(builder: (_) => const CampusActivityScreen()));

class CampusActivityScreen extends ConsumerWidget {
  const CampusActivityScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final activity = ref.watch(campusActivityProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Campus today'),
        actions: [
          IconButton(
            key: const Key('heatmap-refresh'),
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh),
            onPressed: () => ref.invalidate(campusActivityProvider),
          ),
        ],
      ),
      body: activity.when(
        loading: () => const Center(child: CircularProgressIndicator(key: Key('heatmap-loading'))),
        error: (e, _) => Center(
          key: const Key('heatmap-error'),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  e is ApiException ? e.message : "Couldn't load campus activity.",
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 12),
                OutlinedButton(
                  onPressed: () => ref.invalidate(campusActivityProvider),
                  child: const Text('Try again'),
                ),
              ],
            ),
          ),
        ),
        data: (data) => RefreshIndicator(
          onRefresh: () => ref.refresh(campusActivityProvider.future),
          child: ListView(
            key: const Key('heatmap'),
            padding: const EdgeInsets.all(16),
            physics: const AlwaysScrollableScrollPhysics(),
            children: [
              Text(
                data.total == 0
                    ? 'No tagged posts yet today. Be the first!'
                    : '${data.total} tagged post${data.total == 1 ? '' : 's'} today. Tap a zone to see them.',
                key: const Key('heatmap-summary'),
                style: Theme.of(context).textTheme.bodyLarge,
              ),
              const SizedBox(height: 12),
              GridView.count(
                crossAxisCount: 2,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                childAspectRatio: 1.4,
                children: [
                  for (final z in data.items) _ZoneTile(activity: z, busiest: data.busiest),
                ],
              ),
              const SizedBox(height: 16),
              const _Legend(),
            ],
          ),
        ),
      ),
    );
  }
}

/// 0 for a quiet zone, otherwise 0.25 (a little) .. 1.0 (the busiest zone today).
double heat(int count, int busiest) => count <= 0 || busiest <= 0 ? 0 : 0.25 + 0.75 * (count / busiest);

class _ZoneTile extends StatelessWidget {
  const _ZoneTile({required this.activity, required this.busiest});

  final ZoneActivity activity;
  final int busiest;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final level = heat(activity.postCount, busiest);
    final background = activity.isQuiet
        ? scheme.surfaceContainerHighest
        : Color.lerp(scheme.primaryContainer, scheme.primary, level)!;
    final foreground = activity.isQuiet
        ? scheme.onSurfaceVariant
        : (level > 0.6 ? scheme.onPrimary : scheme.onPrimaryContainer);
    final n = activity.postCount;
    return Material(
      key: Key('zone-tile-${activity.zone.tagId}'),
      color: background,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => Navigator.of(context).pop(activity.zone),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                activity.zone.zoneName,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: foreground, fontWeight: FontWeight.bold, fontSize: 16),
              ),
              Text(
                activity.isQuiet ? 'Quiet' : '$n post${n == 1 ? '' : 's'}',
                key: Key('zone-count-${activity.zone.tagId}'),
                style: TextStyle(color: foreground),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    Widget swatch(Color c) => Container(
          width: 16,
          height: 16,
          decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(4)),
        );
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        swatch(scheme.surfaceContainerHighest),
        const SizedBox(width: 6),
        const Text('Quiet'),
        const SizedBox(width: 16),
        swatch(Color.lerp(scheme.primaryContainer, scheme.primary, 0.25)!),
        const SizedBox(width: 4),
        swatch(Color.lerp(scheme.primaryContainer, scheme.primary, 0.6)!),
        const SizedBox(width: 4),
        swatch(scheme.primary),
        const SizedBox(width: 6),
        const Text('Busy'),
      ],
    );
  }
}
