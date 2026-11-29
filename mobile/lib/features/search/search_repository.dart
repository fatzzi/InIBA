import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api_client.dart';
import '../profile/profile_model.dart' show PagedList;
import '../profile/profile_providers.dart' show apiBaseUrlProvider, authTokenProvider;

const kSearchPageSize = 20;

/// One row of `GET /students/search` (API doc 3.1).
class StudentResult {
  const StudentResult({required this.studentId, required this.name, this.batch, this.department, this.profilePhoto});

  factory StudentResult.fromJson(Map<String, dynamic> json) => StudentResult(
    studentId: (json['studentId'] as num).toInt(),
    name: json['name'] as String? ?? '',
    batch: json['batch'] as String?,
    department: json['department'] as String?,
    profilePhoto: json['profilePhoto'] as String?,
  );

  final int studentId;
  final String name;
  final String? batch;
  final String? department;
  final String? profilePhoto;

  /// "2027 · Business", leaving out whatever is missing.
  String get subtitle => [batch, department].whereType<String>().where((s) => s.isNotEmpty).join(' · ');
}

abstract class SearchRepository {
  /// Students whose name (or batch) matches [query]. [query] must not be empty.
  Future<PagedList<StudentResult>> search(String query, {int offset = 0, int limit = kSearchPageSize});
}

class HttpSearchRepository implements SearchRepository {
  HttpSearchRepository(this._api);

  final ApiClient _api;

  @override
  Future<PagedList<StudentResult>> search(String query, {int offset = 0, int limit = kSearchPageSize}) async {
    final json = await _api.getJson('/students/search', query: {'q': query, 'offset': offset, 'limit': limit});
    return PagedList.fromJson(json, StudentResult.fromJson);
  }
}

/// Used while there is no backend (`GET /students/search` is SCRUM-27). Matches the sample students of
/// `FakeProfileRepository`, so tapping a result opens a working profile.
class FakeSearchRepository implements SearchRepository {
  FakeSearchRepository({List<StudentResult>? students, this.latency = const Duration(milliseconds: 250), this.failWith})
    : students = students ?? sampleStudents;

  final List<StudentResult> students;
  final Duration latency;
  ApiException? failWith;
  final List<String> queries = [];

  static const sampleStudents = [
    StudentResult(studentId: 1, name: 'Fatima K.', batch: '2027', department: 'Business'),
    StudentResult(studentId: 2, name: 'Sara A.', batch: '2027', department: 'Business'),
    StudentResult(studentId: 3, name: 'Hamza K.', batch: '2026', department: 'Computer Science'),
  ];

  @override
  Future<PagedList<StudentResult>> search(String query, {int offset = 0, int limit = kSearchPageSize}) async {
    queries.add(query);
    if (latency > Duration.zero) await Future<void>.delayed(latency);
    if (failWith != null) throw failWith!;
    final q = query.trim().toLowerCase();
    final matches = [
      for (final s in students)
        if (s.name.toLowerCase().contains(q) || (s.batch ?? '').contains(q)) s,
    ];
    final end = (offset + limit).clamp(0, matches.length);
    return PagedList(items: matches.sublist(offset.clamp(0, end), end), isMore: end < matches.length);
  }
}

final searchRepositoryProvider = Provider<SearchRepository>((ref) {
  final baseUrl = ref.watch(apiBaseUrlProvider);
  if (baseUrl.isEmpty) return FakeSearchRepository();
  return HttpSearchRepository(ApiClient(baseUrl: baseUrl, token: ref.watch(authTokenProvider)));
});
