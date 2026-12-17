// SCRUM-81: Help & FAQ and feedback from Settings.
// API doc endpoint summary: GET /support/faq (public), POST /feedback (JWT).
// Wireframes 5.7 (Help & FAQ) and 5.8 (Feedback); Deliverable 3 6.2.8 (Support) and 6.2.11 (Feedback).
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api_client.dart';
import '../auth/presentation/auth_controller.dart';
import '../profile/profile_providers.dart' show apiBaseUrlProvider, authTokenProvider;

class FaqItem {
  const FaqItem({required this.question, required this.answer});

  factory FaqItem.fromJson(Map<String, dynamic> json) =>
      FaqItem(question: json['question'] as String, answer: json['answer'] as String);

  final String question;
  final String answer;
}

class Faq {
  const Faq({required this.items, this.contactEmail});

  factory Faq.fromJson(Map<String, dynamic> json) => Faq(
        contactEmail: json['contactEmail'] as String?,
        items: [
          for (final item in json['items'] as List) FaqItem.fromJson(item as Map<String, dynamic>),
        ],
      );

  final List<FaqItem> items;

  /// The team's address (Deliverable 3 6.2.8); null until the team sets SUPPORT_EMAIL on the backend.
  final String? contactEmail;
}

abstract class SupportRepository {
  /// GET /support/faq. Works without logging in.
  Future<Faq> faq();

  /// POST /feedback with a 1-5 [rating], a [message], or both. Throws [ApiException]
  /// (400 invalid, 401 not logged in) with the server's {code, message}.
  Future<void> sendFeedback({int? rating, String? message});
}

class HttpSupportRepository implements SupportRepository {
  HttpSupportRepository(this._api);

  final ApiClient _api;

  @override
  Future<Faq> faq() async => Faq.fromJson(await _api.getJson('/support/faq'));

  @override
  Future<void> sendFeedback({int? rating, String? message}) async {
    await _api.sendJson('POST', '/feedback', {
      if (rating != null) 'rating': rating,
      if (message != null && message.trim().isNotEmpty) 'message': message.trim(),
    });
  }
}

/// For `--dart-define=FAKE_DATA=true` and tests: the same FAQ as the backend.
class FakeSupportRepository implements SupportRepository {
  FakeSupportRepository({this.latency = const Duration(milliseconds: 300), this.contactEmail});

  final Duration latency;
  final String? contactEmail;
  final List<(int?, String?)> sent = [];

  /// Set to make the next call fail like the server would.
  ApiException? failWith;

  Future<void> _wait() async {
    if (latency > Duration.zero) await Future<void>.delayed(latency);
    final error = failWith;
    if (error != null) throw error;
  }

  @override
  Future<Faq> faq() async {
    await _wait();
    return Faq(contactEmail: contactEmail, items: const [
      FaqItem(
        question: 'What is IBA Moment?',
        answer: 'A daily random time when everyone has 2 minutes to post.',
      ),
      FaqItem(
        question: 'Why only @khi.iba.edu.pk?',
        answer: 'InIBA is a closed community for IBA students.',
      ),
      FaqItem(question: 'How do I report a post?', answer: 'Tap ··· on any post, then Report post.'),
    ]);
  }

  @override
  Future<void> sendFeedback({int? rating, String? message}) async {
    await _wait();
    sent.add((rating, message));
  }
}

final supportRepositoryProvider = Provider<SupportRepository>((ref) {
  final baseUrl = ref.watch(apiBaseUrlProvider);
  if (baseUrl.isEmpty) return FakeSupportRepository();
  return HttpSupportRepository(
    ApiClient(
      baseUrl: baseUrl,
      token: ref.watch(authTokenProvider),
      onUnauthorized: () => ref.read(authProvider.notifier).sessionExpired(),
    ),
  );
});

/// The FAQ, loaded once per visit to Help & FAQ.
final faqProvider = FutureProvider.autoDispose<Faq>((ref) => ref.watch(supportRepositoryProvider).faq());
