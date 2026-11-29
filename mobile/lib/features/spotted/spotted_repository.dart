import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api_client.dart';
import '../auth/presentation/auth_controller.dart';
import '../profile/profile_model.dart' show PagedList;
import '../profile/profile_providers.dart' show apiBaseUrlProvider, authTokenProvider;

/// A preset campus zone (API doc 4.6 GET /locations, data model LocationTag).
class SpottedZone {
  const SpottedZone({required this.tagId, required this.zoneName});

  factory SpottedZone.fromJson(Map<String, dynamic> json) => SpottedZone(
    tagId: (json['tagId'] as num).toInt(),
    zoneName: json['zoneName'] as String? ?? '',
  );

  final int tagId;
  final String zoneName;
}

/// One row of the "Spotted at" ticker (API doc 4.7, data model SpottedEntry).
class SpottedEntry {
  const SpottedEntry({
    required this.studentId,
    required this.name,
    this.profilePhoto,
    required this.tagId,
    required this.zoneName,
    required this.since,
    required this.expiresAt,
  });

  factory SpottedEntry.fromJson(Map<String, dynamic> json) {
    final student = json['student'] as Map<String, dynamic>? ?? const {};
    return SpottedEntry(
      studentId: (student['studentId'] as num).toInt(),
      name: student['name'] as String? ?? '',
      profilePhoto: student['profilePhoto'] as String?,
      tagId: (json['tagId'] as num).toInt(),
      zoneName: json['zoneName'] as String? ?? '',
      since: DateTime.parse(json['since'] as String),
      expiresAt: DateTime.parse(json['expiresAt'] as String),
    );
  }

  final int studentId;
  final String name;
  final String? profilePhoto;
  final int tagId;
  final String zoneName;
  final DateTime since;
  final DateTime expiresAt;
}

/// The caller's own status after PUT /spotted-at (API doc 4.8). Null fields when cleared.
class SpottedStatus {
  const SpottedStatus({this.tagId, this.zoneName, this.since, this.expiresAt});

  factory SpottedStatus.fromJson(Map<String, dynamic> json) => SpottedStatus(
    tagId: (json['tagId'] as num?)?.toInt(),
    zoneName: json['zoneName'] as String?,
    since: json['since'] == null ? null : DateTime.parse(json['since'] as String),
    expiresAt: json['expiresAt'] == null ? null : DateTime.parse(json['expiresAt'] as String),
  );

  final int? tagId;
  final String? zoneName;
  final DateTime? since;
  final DateTime? expiresAt;

  bool get isCleared => tagId == null;
}

/// API doc 4.7 default page size; the ticker loads up to the maximum (50) at once.
const kSpottedPageSize = 50;

abstract class SpottedRepository {
  /// GET /locations: the preset zones the student picks from.
  Future<List<SpottedZone>> zones();

  /// GET /spotted-at: active entries (set within the last 2 hours), newest first.
  Future<PagedList<SpottedEntry>> ticker({int offset = 0, int limit = kSpottedPageSize});

  /// PUT /spotted-at: set the caller's zone, or clear it with null.
  Future<SpottedStatus> setStatus(int? tagId);
}

class HttpSpottedRepository implements SpottedRepository {
  HttpSpottedRepository(this._api);

  final ApiClient _api;

  @override
  Future<List<SpottedZone>> zones() async {
    final json = await _api.getJson('/locations');
    return [
      for (final e in (json['items'] as List? ?? const []))
        SpottedZone.fromJson(e as Map<String, dynamic>),
    ];
  }

  @override
  Future<PagedList<SpottedEntry>> ticker({int offset = 0, int limit = kSpottedPageSize}) async {
    final json = await _api.getJson('/spotted-at', query: {'offset': offset, 'limit': limit});
    return PagedList.fromJson(json, SpottedEntry.fromJson);
  }

  @override
  Future<SpottedStatus> setStatus(int? tagId) async {
    final json = await _api.sendJson('PUT', '/spotted-at', {'tagId': tagId});
    return SpottedStatus.fromJson(json);
  }
}

/// Sample data for `--dart-define=FAKE_DATA=true` and tests. Zone names match `scripts/seed.py`.
class FakeSpottedRepository implements SpottedRepository {
  FakeSpottedRepository({
    List<SpottedZone>? zones,
    List<SpottedEntry>? entries,
    this.me = 1,
    this.meName = 'Fatima K.',
    this.latency = const Duration(milliseconds: 200),
    DateTime Function()? clock,
  }) : _zones = zones ?? sampleZones,
       _clock = clock ?? DateTime.now,
       entries = entries ?? [];

  static const sampleZones = [
    SpottedZone(tagId: 1, zoneName: 'Library'),
    SpottedZone(tagId: 2, zoneName: 'CED'),
    SpottedZone(tagId: 3, zoneName: 'AMAN Tower'),
    SpottedZone(tagId: 4, zoneName: 'Hostel'),
    SpottedZone(tagId: 5, zoneName: 'Sports Complex'),
  ];

  final List<SpottedZone> _zones;
  final List<SpottedEntry> entries;
  final int me;
  final String meName;
  final Duration latency;
  final DateTime Function() _clock;

  /// Set to make the next call fail, like the server or network would.
  ApiException? failWith;
  final List<int?> statusCalls = [];

  Future<void> _wait() async {
    if (latency > Duration.zero) await Future<void>.delayed(latency);
    final error = failWith;
    if (error != null) throw error;
  }

  @override
  Future<List<SpottedZone>> zones() async {
    await _wait();
    return _zones;
  }

  @override
  Future<PagedList<SpottedEntry>> ticker({int offset = 0, int limit = kSpottedPageSize}) async {
    await _wait();
    final now = _clock();
    final active = entries.where((e) => e.expiresAt.isAfter(now)).toList()
      ..sort((a, b) => b.since.compareTo(a.since));
    final page = active.skip(offset).take(limit).toList();
    return PagedList(items: page, isMore: offset + page.length < active.length);
  }

  @override
  Future<SpottedStatus> setStatus(int? tagId) async {
    statusCalls.add(tagId);
    await _wait();
    entries.removeWhere((e) => e.studentId == me);
    if (tagId == null) return const SpottedStatus();
    final zone = _zones.firstWhere(
      (z) => z.tagId == tagId,
      orElse: () => throw ApiException(400, 'Unknown tagId'),
    );
    final since = _clock();
    final expires = since.add(const Duration(hours: 2));
    entries.add(
      SpottedEntry(
        studentId: me,
        name: meName,
        tagId: zone.tagId,
        zoneName: zone.zoneName,
        since: since,
        expiresAt: expires,
      ),
    );
    return SpottedStatus(tagId: zone.tagId, zoneName: zone.zoneName, since: since, expiresAt: expires);
  }
}

final spottedRepositoryProvider = Provider<SpottedRepository>((ref) {
  final baseUrl = ref.watch(apiBaseUrlProvider);
  if (baseUrl.isEmpty) return FakeSpottedRepository();
  return HttpSpottedRepository(
    ApiClient(
      baseUrl: baseUrl,
      token: ref.watch(authTokenProvider),
      onUnauthorized: () => ref.read(authProvider.notifier).sessionExpired(),
    ),
  );
});
