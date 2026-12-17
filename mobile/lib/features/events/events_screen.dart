// SCRUM-85: campus calendar. Upcoming events grouped by day (Today, Tomorrow, then the date), soonest first,
// with a society filter. Tapping an event opens its details. Opened from the feed's calendar button.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api_client.dart';
import '../profile/profile_repository.dart' show kKnownSocieties;
import 'events_repository.dart';

const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// "Today", "Tomorrow", then "Wed, 16 Dec" (in the phone's time zone).
String eventDayLabel(DateTime when, {DateTime? now}) {
  final t = when.toLocal();
  final n = now ?? DateTime.now();
  final diff = DateTime(t.year, t.month, t.day).difference(DateTime(n.year, n.month, n.day)).inDays;
  if (diff <= 0) return 'Today';
  if (diff == 1) return 'Tomorrow';
  return '${_weekdays[t.weekday - 1]}, ${t.day} ${_months[t.month - 1]}';
}

/// "4:00 pm".
String eventClock(DateTime when) {
  final t = when.toLocal();
  final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
  return '$h:${t.minute.toString().padLeft(2, '0')} ${t.hour < 12 ? 'am' : 'pm'}';
}

/// "4:00 pm – 6:00 pm", or just the start when there is no end. A different end day adds its date.
String eventTimeRange(CampusEvent e, {DateTime? now}) {
  final end = e.endsAt;
  if (end == null) return eventClock(e.startsAt);
  final sameDay = eventDayLabel(end, now: now) == eventDayLabel(e.startsAt, now: now);
  return '${eventClock(e.startsAt)} – ${sameDay ? '' : '${eventDayLabel(end, now: now)}, '}${eventClock(end)}';
}

class EventsScreen extends ConsumerWidget {
  const EventsScreen({super.key, this.now});

  /// Fixed clock for tests; defaults to the real time.
  final DateTime? now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(eventsControllerProvider);
    final society = ref.watch(eventsSocietyProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Campus calendar')),
      body: Column(
        children: [
          SingleChildScrollView(
            key: const Key('events-society-chips'),
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: [
                for (final name in [null, ...kKnownSocieties])
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      key: Key('society-${name ?? 'all'}'),
                      label: Text(name ?? 'All'),
                      selected: society == name,
                      onSelected: (_) => ref.read(eventsSocietyProvider.notifier).state = name,
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: () => ref.refresh(eventsControllerProvider.future),
              child: state.when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (e, _) => _Message(
                  key: const Key('events-error'),
                  text: e is ApiException ? e.message : "Couldn't load events.",
                  action: OutlinedButton(
                    onPressed: () => ref.invalidate(eventsControllerProvider),
                    child: const Text('Try again'),
                  ),
                ),
                data: (data) => data.events.isEmpty
                    ? _Message(
                        key: const Key('events-empty'),
                        icon: Icons.event_available_outlined,
                        text: society == null
                            ? 'No upcoming events yet.\nCheck back soon!'
                            : 'No upcoming $society events.',
                      )
                    : _EventList(
                        state: data,
                        now: now,
                        onLoadMore: () => ref.read(eventsControllerProvider.notifier).loadMore(),
                      ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _EventList extends StatelessWidget {
  const _EventList({required this.state, required this.onLoadMore, this.now});

  final EventsState state;
  final VoidCallback onLoadMore;
  final DateTime? now;

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    String? day;
    for (final e in state.events) {
      final label = eventDayLabel(e.startsAt, now: now);
      if (label != day) {
        day = label;
        rows.add(Padding(
          padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
          child: Text(label, style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
        ));
      }
      rows.add(_EventCard(event: e, now: now));
    }
    if (state.isMore) {
      rows.add(Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Center(
          child: state.loadingMore
              ? const CircularProgressIndicator()
              : OutlinedButton(
                  key: const Key('events-load-more'),
                  onPressed: onLoadMore,
                  child: const Text('Load more'),
                ),
        ),
      ));
    }
    return ListView(
      key: const Key('events-list'),
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
      children: rows,
    );
  }
}

class _EventCard extends StatelessWidget {
  const _EventCard({required this.event, this.now});

  final CampusEvent event;
  final DateTime? now;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final where = [event.zone, event.society].whereType<String>().join(' · ');
    return Card(
      key: Key('event-${event.id}'),
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => EventDetailScreen(event: event, now: now)),
        ),
        title: Text(event.title, style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: Text(
          [eventTimeRange(event, now: now), if (where.isNotEmpty) where].join('\n'),
          style: theme.textTheme.bodySmall,
        ),
        isThreeLine: where.isNotEmpty,
        trailing: const Icon(Icons.chevron_right),
      ),
    );
  }
}

class EventDetailScreen extends StatelessWidget {
  const EventDetailScreen({super.key, required this.event, this.now});

  final CampusEvent event;
  final DateTime? now;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    Widget line(IconData icon, String value, String key) => Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Row(
            key: Key(key),
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 20),
              const SizedBox(width: 12),
              Expanded(child: Text(value, style: text.bodyLarge)),
            ],
          ),
        );
    return Scaffold(
      appBar: AppBar(title: const Text('Event')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(event.title, style: text.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 16),
          line(Icons.event, eventDayLabel(event.startsAt, now: now), 'detail-day'),
          line(Icons.schedule, eventTimeRange(event, now: now), 'detail-time'),
          if (event.zone != null) line(Icons.place_outlined, event.zone!, 'detail-zone'),
          if (event.society != null) line(Icons.groups_outlined, event.society!, 'detail-society'),
          if (event.description != null) ...[
            const Divider(height: 24),
            Text(event.description!, key: const Key('detail-description'), style: text.bodyLarge),
          ],
        ],
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({super.key, required this.text, this.icon, this.action});

  final String text;
  final IconData? icon;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    // A scrollable so pull-to-refresh works on the empty and error states too.
    return LayoutBuilder(
      builder: (context, box) => SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: box.maxHeight),
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (icon != null) Icon(icon, size: 48),
                  if (icon != null) const SizedBox(height: 12),
                  Text(text, textAlign: TextAlign.center),
                  if (action != null) ...[const SizedBox(height: 12), action!],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
