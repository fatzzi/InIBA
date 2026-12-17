// SCRUM-85: campus calendar of upcoming events (E8 Campus Updates).
// Backend: GET /events?society=&offset=&limit= (JWT) -> {isMore, items[]}, soonest first, past events hidden.
// Admins add and delete events on the /admin/review page (POST /events, DELETE /events/{id}).
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api_client.dart';
import '../auth/presentation/auth_controller.dart';
import '../profile/profile_providers.dart' show apiBaseUrlProvider, authTokenProvider;

class CampusEvent {
  const CampusEvent({
    required this.id,
    required this.title,
    required this.startsAt,
    this.endsAt,
    this.description,
    this.zone,
    this.society,
  });

  factory CampusEvent.fromJson(Map<String, dynamic> json) {
    final zone = json['zone'] as Map<String, dynamic>?;
    return CampusEvent(
      id: json['eventId'] as int,
      title: json['title'] as String,
      description: json['description'] as String?,
      startsAt: DateTime.parse(json['startsAt'] as String),
      endsAt: json['endsAt'] == null ? null : DateTime.parse(json['endsAt'] as String),
      zone: zone?['zoneName'] as String?,
      society: json['society'] as String?,
    );
  }

  final int id;
  final String title;
  final String? description;
  final DateTime startsAt;
  final DateTime? endsAt;

  /// Campus zone name, e.g. "Library".
  final String? zone;

  /// Society name, e.g. "IEEE".
  final String? society;
}

class EventPage {
  const EventPage({required this.items, required this.isMore});

  factory EventPage.fromJson(Map<String, dynamic> json) => EventPage(
        isMore: json['isMore'] as bool? ?? false,
        items: [for (final e in json['items'] as List) CampusEvent.fromJson(e as Map<String, dynamic>)],
      );

  final List<CampusEvent> items;
  final bool isMore;
}

abstract class EventsRepository {
  /// GET /events. [society] narrows to one society's events. Throws [ApiException].
  Future<EventPage> upcoming({String? society, int offset = 0});
}

class HttpEventsRepository implements EventsRepository {
  HttpEventsRepository(this._api);

  final ApiClient _api;

  @override
  Future<EventPage> upcoming({String? society, int offset = 0}) async => EventPage.fromJson(
        await _api.getJson('/events', query: {'offset': offset, 'limit': 20, 'society': society}),
      );
}

/// For `--dart-define=FAKE_DATA=true` and tests.
class FakeEventsRepository implements EventsRepository {
  FakeEventsRepository({
    List<CampusEvent>? events,
    this.latency = const Duration(milliseconds: 300),
    this.pageSize = 20,
  }) : events = events ?? _sample();

  final List<CampusEvent> events;
  final Duration latency;
  final int pageSize;
  final List<(String?, int)> calls = [];

  /// Set to make the next call fail like the server would.
  ApiException? failWith;

  static List<CampusEvent> _sample() {
    final now = DateTime.now();
    DateTime at(int days, int hour) => DateTime(now.year, now.month, now.day + days, hour);
    return [
      CampusEvent(
        id: 1,
        title: 'IEEE Robotics Talk',
        description: 'Building your first line-follower robot. Bring a laptop.',
        startsAt: at(1, 16),
        endsAt: at(1, 18),
        zone: 'CED',
        society: 'IEEE',
      ),
      CampusEvent(id: 2, title: 'Spring Play Auditions', startsAt: at(2, 14), zone: 'AMAN Tower', society: 'Drama Society'),
      CampusEvent(id: 3, title: 'Career Fair', description: 'Over 40 companies.', startsAt: at(5, 10), zone: 'Library'),
    ];
  }

  @override
  Future<EventPage> upcoming({String? society, int offset = 0}) async {
    calls.add((society, offset));
    if (latency > Duration.zero) await Future<void>.delayed(latency);
    final error = failWith;
    if (error != null) throw error;
    final matching = [
      for (final e in events)
        if (society == null || e.society?.toLowerCase() == society.toLowerCase()) e,
    ]..sort((a, b) => a.startsAt.compareTo(b.startsAt));
    final page = matching.skip(offset).take(pageSize).toList();
    return EventPage(items: page, isMore: offset + page.length < matching.length);
  }
}

final eventsRepositoryProvider = Provider<EventsRepository>((ref) {
  final baseUrl = ref.watch(apiBaseUrlProvider);
  if (baseUrl.isEmpty) return FakeEventsRepository();
  return HttpEventsRepository(
    ApiClient(
      baseUrl: baseUrl,
      token: ref.watch(authTokenProvider),
      onUnauthorized: () => ref.read(authProvider.notifier).sessionExpired(),
    ),
  );
});

/// The society chip picked on the calendar; null shows every event.
final eventsSocietyProvider = StateProvider.autoDispose<String?>((_) => null);

class EventsState {
  const EventsState({required this.events, required this.isMore, this.loadingMore = false});

  final List<CampusEvent> events;
  final bool isMore;
  final bool loadingMore;
}

/// Upcoming events for [eventsSocietyProvider], with "load more" paging.
class EventsController extends AutoDisposeAsyncNotifier<EventsState> {
  int _generation = 0;

  @override
  Future<EventsState> build() async {
    ++_generation;
    final page = await ref.watch(eventsRepositoryProvider).upcoming(society: ref.watch(eventsSocietyProvider));
    return EventsState(events: page.items, isMore: page.isMore);
  }

  Future<void> loadMore() async {
    final current = state.valueOrNull;
    if (current == null || !current.isMore || current.loadingMore) return;
    final generation = _generation;
    state = AsyncData(EventsState(events: current.events, isMore: true, loadingMore: true));
    try {
      final page = await ref
          .read(eventsRepositoryProvider)
          .upcoming(society: ref.read(eventsSocietyProvider), offset: current.events.length);
      if (generation != _generation) return;
      state = AsyncData(EventsState(events: [...current.events, ...page.items], isMore: page.isMore));
    } on ApiException {
      if (generation != _generation) return;
      state = AsyncData(EventsState(events: current.events, isMore: true));
    }
  }
}

final eventsControllerProvider =
    AsyncNotifierProvider.autoDispose<EventsController, EventsState>(EventsController.new);
