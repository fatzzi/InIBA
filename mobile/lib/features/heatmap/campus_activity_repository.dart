// SCRUM-86: campus heat map. GET /locations/activity returns today's post count per campus zone
// (campus day, Karachi time), every zone included. Project proposal: posts with a location tag "can be
// grouped into a live campus heat map of where students are posting from".
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api_client.dart';
import '../auth/presentation/auth_controller.dart';
import '../feed/feed_model.dart';
import '../feed/feed_repository.dart' show FakeFeedRepository;
import '../profile/profile_providers.dart' show apiBaseUrlProvider, authTokenProvider;

class ZoneActivity {
  const ZoneActivity({required this.zone, required this.postCount});

  factory ZoneActivity.fromJson(Map<String, dynamic> json) => ZoneActivity(
        zone: Zone(tagId: json['tagId'] as int, zoneName: json['zoneName'] as String),
        postCount: json['postCount'] as int,
      );

  final Zone zone;
  final int postCount;

  bool get isQuiet => postCount == 0;
}

class CampusActivity {
  const CampusActivity({required this.date, required this.total, required this.items});

  factory CampusActivity.fromJson(Map<String, dynamic> json) => CampusActivity(
        date: json['date'] as String,
        total: json['total'] as int,
        items: [
          for (final item in json['items'] as List) ZoneActivity.fromJson(item as Map<String, dynamic>),
        ],
      );

  /// The campus day counted, YYYY-MM-DD.
  final String date;
  final int total;

  /// Every zone, in the backend's order; quiet zones have postCount 0.
  final List<ZoneActivity> items;

  int get busiest => items.fold(0, (max, z) => z.postCount > max ? z.postCount : max);
}

abstract class CampusActivityRepository {
  Future<CampusActivity> today();
}

class HttpCampusActivityRepository implements CampusActivityRepository {
  HttpCampusActivityRepository(this._api);

  final ApiClient _api;

  @override
  Future<CampusActivity> today() async => CampusActivity.fromJson(await _api.getJson('/locations/activity'));
}

/// For `--dart-define=FAKE_DATA=true` and tests: the fake feed's zones (same ids, so tapping filters correctly).
class FakeCampusActivityRepository implements CampusActivityRepository {
  FakeCampusActivityRepository({
    this.latency = const Duration(milliseconds: 300),
    this.counts = const {1: 5, 2: 2, 6: 8, 3: 1},
  });

  final Duration latency;

  /// tagId -> today's posts; zones not listed are quiet.
  Map<int, int> counts;
  ApiException? failWith;
  int calls = 0;

  @override
  Future<CampusActivity> today() async {
    calls++;
    if (latency > Duration.zero) await Future<void>.delayed(latency);
    final error = failWith;
    if (error != null) throw error;
    final items = [
      for (final z in FakeFeedRepository.zones) ZoneActivity(zone: z, postCount: counts[z.tagId] ?? 0),
    ];
    return CampusActivity(
      date: '2026-12-15',
      total: items.fold(0, (sum, z) => sum + z.postCount),
      items: items,
    );
  }
}

final campusActivityRepositoryProvider = Provider<CampusActivityRepository>((ref) {
  final baseUrl = ref.watch(apiBaseUrlProvider);
  if (baseUrl.isEmpty) return FakeCampusActivityRepository();
  return HttpCampusActivityRepository(
    ApiClient(
      baseUrl: baseUrl,
      token: ref.watch(authTokenProvider),
      onUnauthorized: () => ref.read(authProvider.notifier).sessionExpired(),
    ),
  );
});

/// Fetched fresh every time the heat map opens ("live").
final campusActivityProvider =
    FutureProvider.autoDispose<CampusActivity>((ref) => ref.watch(campusActivityRepositoryProvider).today());
