import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api_client.dart';
import '../auth/presentation/auth_controller.dart';
import '../profile/profile_providers.dart' show apiBaseUrlProvider, authTokenProvider;

/// What is being reported (API doc 5.5 post, 3.9 student).
enum ReportTarget { post, student }

/// The reasons the student picks from (wireframe 5.3; Deliverable 3: "the reason selected by the student").
const kReportReasons = [
  'Inappropriate content',
  'Harassment or bullying',
  'Spam',
  'Something else',
];

abstract class ReportRepository {
  /// POST /posts/{postId}/report or POST /students/{id}/report with {"reason"}.
  /// Returns the reportId. Throws [ApiException]: 400 missing reason / reporting yourself,
  /// 404 not found, 409 already reported (still pending).
  Future<int> report(ReportTarget target, int id, String reason);
}

class HttpReportRepository implements ReportRepository {
  HttpReportRepository(this._api);

  final ApiClient _api;

  @override
  Future<int> report(ReportTarget target, int id, String reason) async {
    final path = target == ReportTarget.post ? '/posts/$id/report' : '/students/$id/report';
    final json = await _api.sendJson('POST', path, {'reason': reason});
    return (json['reportId'] as num).toInt();
  }
}

/// For `--dart-define=FAKE_DATA=true` and tests: remembers pending reports like the server does.
class FakeReportRepository implements ReportRepository {
  FakeReportRepository({this.latency = const Duration(milliseconds: 300)});

  final Duration latency;
  final List<(ReportTarget, int, String)> sent = [];

  /// Set to make the next call fail like the server would.
  ApiException? failWith;

  @override
  Future<int> report(ReportTarget target, int id, String reason) async {
    if (latency > Duration.zero) await Future<void>.delayed(latency);
    final error = failWith;
    if (error != null) throw error;
    if (sent.any((r) => r.$1 == target && r.$2 == id)) {
      throw ApiException(409, target == ReportTarget.post
          ? "You've already reported this post"
          : "You've already reported this student");
    }
    sent.add((target, id, reason));
    return sent.length;
  }
}

final reportRepositoryProvider = Provider<ReportRepository>((ref) {
  final baseUrl = ref.watch(apiBaseUrlProvider);
  if (baseUrl.isEmpty) return FakeReportRepository();
  return HttpReportRepository(
    ApiClient(
      baseUrl: baseUrl,
      token: ref.watch(authTokenProvider),
      onUnauthorized: () => ref.read(authProvider.notifier).sessionExpired(),
    ),
  );
});
