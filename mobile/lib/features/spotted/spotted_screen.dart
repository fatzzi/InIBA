import 'package:flutter/material.dart';
import '../../core/media_url.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api_client.dart';
import '../profile/profile_providers.dart' show currentStudentIdProvider;
import 'spotted_repository.dart';

/// Everything the "Spotted at" screen shows: zones to pick from, the ticker,
/// and the caller's own active entry (if any).
class SpottedData {
  const SpottedData({required this.zones, required this.entries, required this.mine, this.zonesError});
  final List<SpottedZone> zones;
  final List<SpottedEntry> entries;
  final SpottedEntry? mine;

  /// Set when GET /locations failed: the ticker still shows, only picking a zone is unavailable.
  final String? zonesError;
}

/// Loads zones (GET /locations) and the ticker (GET /spotted-at) together.
/// The API has no "my status" endpoint, so the student's own status is their
/// entry on the ticker.
final spottedDataProvider = FutureProvider.autoDispose<SpottedData>((ref) async {
  final repo = ref.watch(spottedRepositoryProvider);
  final me = ref.watch(currentStudentIdProvider);
  final page = await repo.ticker();
  var zones = const <SpottedZone>[];
  String? zonesError;
  try {
    zones = await repo.zones();
  } on ApiException catch (e) {
    zonesError = e.message;
  }
  SpottedEntry? mine;
  for (final e in page.items) {
    if (e.studentId == me) mine = e;
  }
  return SpottedData(zones: zones, entries: page.items, mine: mine, zonesError: zonesError);
});

/// "5 min ago" for the ticker (wireframe 3.8). Entries are at most 2 hours old.
String spottedAgo(DateTime since, DateTime now) {
  final d = now.difference(since);
  if (d.inMinutes < 1) return 'just now';
  if (d.inMinutes < 60) return '${d.inMinutes} min ago';
  final m = d.inMinutes % 60;
  return m == 0 ? '${d.inHours} h ago' : '${d.inHours} h $m min ago';
}

/// Wireframe 3.8 "Spotted at" (SCRUM-38, API doc 4.6 - 4.8).
///
/// - Campus ticker: students who chose to share a zone in the last 2 hours.
/// - Your status: pick one preset zone and tap "Set my spot", or "Clear".
/// The app only ever sends a zone id, never GPS coordinates (API doc 4.8).
class SpottedScreen extends ConsumerStatefulWidget {
  const SpottedScreen({super.key, this.now});

  /// For tests: a fixed clock for "x min ago".
  final DateTime Function()? now;

  @override
  ConsumerState<SpottedScreen> createState() => _SpottedScreenState();
}

class _SpottedScreenState extends ConsumerState<SpottedScreen> {
  int? _selected; // zone chosen in "Your status"
  bool _initialised = false;
  bool _saving = false;
  String? _error;

  Future<void> _save(int? tagId) async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final status = await ref.read(spottedRepositoryProvider).setStatus(tagId);
      if (!mounted) return;
      setState(() => _selected = status.tagId);
      ref.invalidate(spottedDataProvider);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            status.isCleared
                ? 'Your spot is cleared.'
                : "You're spotted at ${status.zoneName} for the next 2 hours.",
          ),
        ),
      );
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(spottedDataProvider);
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant);

    return Scaffold(
      appBar: AppBar(title: const Text('Spotted at')),
      body: state.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  error is ApiException ? error.message : 'Could not load the ticker.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 12),
                OutlinedButton(
                  onPressed: () => ref.invalidate(spottedDataProvider),
                  child: const Text('Try again'),
                ),
              ],
            ),
          ),
        ),
        data: (data) {
          if (!_initialised) {
            _initialised = true;
            _selected = data.mine?.tagId; // start on the current status
          }
          final now = (widget.now ?? DateTime.now)();
          return RefreshIndicator(
            onRefresh: () => ref.refresh(spottedDataProvider.future),
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                Text('Campus ticker: where friends were last seen', style: muted),
                const SizedBox(height: 12),
                if (data.entries.isEmpty)
                  Padding(
                    key: const Key('spotted-empty'),
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    child: Text(
                      "Nobody's shared their spot right now. Be the first!",
                      style: muted,
                    ),
                  ),
                for (final e in data.entries)
                  ListTile(
                    key: Key('spotted-${e.studentId}'),
                    contentPadding: EdgeInsets.zero,
                    leading: CircleAvatar(
                      radius: 24,
                      backgroundColor: Colors.grey.shade200,
                      backgroundImage: mediaUrl(e.profilePhoto) != null ? NetworkImage(mediaUrl(e.profilePhoto)!) : null,
                      child: mediaUrl(e.profilePhoto) == null ? const Icon(Icons.person_outline, color: Colors.grey) : null,
                    ),
                    title: Text(e.name, style: const TextStyle(fontWeight: FontWeight.bold)),
                    subtitle: Text('${e.zoneName} · ${spottedAgo(e.since, now)}'),
                  ),
                const SizedBox(height: 20),
                Text('Your status', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
                const SizedBox(height: 10),
                if (data.zonesError != null)
                  Text(
                    "Couldn't load campus zones: ${data.zonesError}",
                    key: const Key('zones-error'),
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final z in data.zones)
                      ChoiceChip(
                        key: Key('zone-${z.tagId}'),
                        label: Text(z.zoneName),
                        selected: _selected == z.tagId,
                        onSelected: _saving ? null : (on) => setState(() => _selected = on ? z.tagId : null),
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                FilledButton(
                  key: const Key('set-my-spot'),
                  onPressed: _saving || _selected == null ? null : () => _save(_selected),
                  child: _saving
                      ? const SizedBox(
                          height: 20,
                          width: 20,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : const Text('Set my spot'),
                ),
                const SizedBox(height: 10),
                OutlinedButton(
                  key: const Key('clear-my-spot'),
                  onPressed: _saving || data.mine == null ? null : () => _save(null),
                  child: const Text('Clear'),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    _error!,
                    key: const Key('spotted-error'),
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                ],
                const SizedBox(height: 14),
                Text(
                  'Only the zone you pick is shared, never your exact location. '
                  'Your spot disappears after 2 hours.',
                  style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// The "Spotted at" line on your own profile (wireframe 3.1). Shows your
/// current spot, if you shared one, and opens the ticker (wireframe 3.8).
class SpottedAtLine extends ConsumerWidget {
  const SpottedAtLine({super.key, required this.onOpen});

  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mine = ref.watch(spottedDataProvider).valueOrNull?.mine;
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return InkWell(
      key: const Key('spotted-at-line'),
      onTap: onOpen,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            Icon(Icons.place_outlined, size: 18, color: muted),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                mine == null ? 'Spotted at: share where you are' : 'Spotted at: ${mine.zoneName}',
                style: theme.textTheme.bodyMedium?.copyWith(color: muted),
              ),
            ),
            Icon(Icons.chevron_right, size: 18, color: muted),
          ],
        ),
      ),
    );
  }
}
