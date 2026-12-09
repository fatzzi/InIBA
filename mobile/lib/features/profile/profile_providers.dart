import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api_client.dart';
import '../auth/presentation/auth_controller.dart';
import 'profile_model.dart';
import 'profile_repository.dart';

// --- Wiring to the logged-in session (SCRUM-26) ---

/// Backend base URL: the same one the auth screens use ([kBaseUrl], set with
/// `--dart-define=API_BASE_URL=...`). Run with `--dart-define=FAKE_DATA=true`
/// to use [FakeProfileRepository] sample data instead of a backend.
final apiBaseUrlProvider = Provider<String>(
  (_) => const bool.fromEnvironment('FAKE_DATA') ? '' : kBaseUrl,
);

/// Bearer token from the current session (stored in secure storage).
final authTokenProvider = Provider<String?>(
  (ref) => ref.watch(authProvider.select((a) => a.token)),
);

/// The logged-in student's id, from the login/verify response or the JWT.
final currentStudentIdProvider = Provider<int>(
  (ref) => ref.watch(authProvider.select((a) => a.studentId)) ?? 0,
);

final profileRepositoryProvider = Provider<ProfileRepository>((ref) {
  final baseUrl = ref.watch(apiBaseUrlProvider);
  if (baseUrl.isEmpty) return FakeProfileRepository();
  return HttpProfileRepository(
    ApiClient(
      baseUrl: baseUrl,
      token: ref.watch(authTokenProvider),
      // Token expired or revoked -> back to Log In.
      onUnauthorized: () => ref.read(authProvider.notifier).sessionExpired(),
    ),
  );
});

// --- Profile state ---

class ProfileState {
  const ProfileState({
    required this.profile,
    required this.posts,
    required this.isMore,
    this.loadingMore = false,
    this.loadMoreError,
    this.localPhoto,
    this.saving = false,
  });

  final Profile profile;
  final List<PostThumb> posts;
  final bool isMore;
  final bool loadingMore;
  final String? loadMoreError;

  /// The photo the student just cropped. Shown instead of [Profile.profilePhoto] so a new photo appears
  /// instantly, before (and after) the upload.
  final Uint8List? localPhoto;

  /// An edit is being sent to the server; the profile already shows the new values.
  final bool saving;

  ProfileState copyWith({
    Profile? profile,
    List<PostThumb>? posts,
    bool? isMore,
    bool? loadingMore,
    String? loadMoreError,
    bool clearError = false,
    Uint8List? localPhoto,
    bool? saving,
  }) =>
      ProfileState(
        profile: profile ?? this.profile,
        posts: posts ?? this.posts,
        isMore: isMore ?? this.isMore,
        loadingMore: loadingMore ?? this.loadingMore,
        loadMoreError: clearError ? null : (loadMoreError ?? this.loadMoreError),
        localPhoto: localPhoto ?? this.localPhoto,
        saving: saving ?? this.saving,
      );
}

/// Profile header plus the post grid for one student, with infinite paging.
class ProfileController extends AutoDisposeFamilyAsyncNotifier<ProfileState, int> {
  bool _disposed = false;

  @override
  Future<ProfileState> build(int studentId) async {
    _disposed = false;
    ref.onDispose(() => _disposed = true);
    final profile = await ref.watch(profileRepositoryProvider).fetchProfile(studentId);
    return ProfileState(profile: profile, posts: profile.posts.items, isMore: profile.posts.isMore);
  }

  Future<void> loadMore() async {
    final current = state.valueOrNull;
    if (current == null || !current.isMore || current.loadingMore) return;
    state = AsyncData(current.copyWith(loadingMore: true, clearError: true));
    try {
      final page = await ref.read(profileRepositoryProvider).fetchPosts(arg, offset: current.posts.length);
      if (_disposed) return;
      state = AsyncData(current.copyWith(
        posts: [...current.posts, ...page.items],
        isMore: page.isMore,
        loadingMore: false,
        clearError: true,
      ));
    } on Exception catch (e) {
      if (_disposed) return;
      state = AsyncData(current.copyWith(
        loadingMore: false,
        loadMoreError: e is ApiException ? e.message : 'Could not load more posts.',
      ));
    }
  }

  /// Optimistic save (SCRUM-34): show the edit straight away, send it, and roll back if the server
  /// refuses. Returns null on success, or the error message after rolling back.
  Future<String?> save(ProfileEdit edit) async {
    final before = state.valueOrNull;
    if (before == null) return 'Profile is not loaded yet.';
    final optimistic = before.profile.copyWith(
      bio: edit.bio,
      moodSticker: edit.moodSticker,
      clearMood: edit.moodSticker == null,
      societies: edit.societies,
      tags: edit.tags,
    );
    state = AsyncData(before.copyWith(profile: optimistic, localPhoto: edit.photoJpeg, saving: true));
    try {
      final saved = await ref.read(profileRepositoryProvider).updateProfile(arg, edit);
      if (_disposed) return null;
      final current = state.valueOrNull ?? before;
      // Keep the loaded posts; PATCH responses have none.
      state = AsyncData(current.copyWith(profile: saved.copyWith(posts: current.profile.posts), saving: false));
      return null;
    } on Exception catch (e) {
      if (!_disposed) state = AsyncData(before);
      return e is ApiException ? e.message : 'Could not save your profile.';
    }
  }
}

final profileControllerProvider =
    AsyncNotifierProvider.autoDispose.family<ProfileController, ProfileState, int>(ProfileController.new);

// --- Timeline (SCRUM-80) ---

class TimelineState {
  const TimelineState({
    required this.days,
    required this.isMore,
    this.loadingMore = false,
    this.loadMoreError,
  });

  final List<TimelineDay> days;
  final bool isMore;
  final bool loadingMore;
  final String? loadMoreError;

  TimelineState copyWith({
    List<TimelineDay>? days,
    bool? isMore,
    bool? loadingMore,
    String? loadMoreError,
    bool clearError = false,
  }) =>
      TimelineState(
        days: days ?? this.days,
        isMore: isMore ?? this.isMore,
        loadingMore: loadingMore ?? this.loadingMore,
        loadMoreError: clearError ? null : (loadMoreError ?? this.loadMoreError),
      );
}

/// A student's daily timeline, a page of days at a time. Only loaded when the Timeline tab is opened.
class TimelineController extends AutoDisposeFamilyAsyncNotifier<TimelineState, int> {
  @override
  Future<TimelineState> build(int studentId) async {
    final page = await ref.watch(profileRepositoryProvider).fetchTimeline(studentId, offset: 0);
    return TimelineState(days: page.items, isMore: page.isMore);
  }

  Future<void> loadMore() async {
    final current = state.valueOrNull;
    if (current == null || !current.isMore || current.loadingMore) return;
    state = AsyncData(current.copyWith(loadingMore: true, clearError: true));
    try {
      // The offset counts days, not posts.
      final page = await ref.read(profileRepositoryProvider).fetchTimeline(arg, offset: current.days.length);
      state = AsyncData(current.copyWith(
        days: [...current.days, ...page.items],
        isMore: page.isMore,
        loadingMore: false,
        clearError: true,
      ));
    } on Exception catch (e) {
      state = AsyncData(current.copyWith(
        loadingMore: false,
        loadMoreError: e is ApiException ? e.message : 'Could not load more days.',
      ));
    }
  }
}

final timelineControllerProvider =
    AsyncNotifierProvider.autoDispose.family<TimelineController, TimelineState, int>(TimelineController.new);
