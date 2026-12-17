import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/api_client.dart';
import '../features/profile/edit_profile_screen.dart' show ProfileAvatar;
import '../features/profile/profile_screen.dart';
import '../features/search/search_repository.dart';

/// SCRUM-28: search bar, results list (photo, name, batch · department), tap opens that student's
/// profile. Backed by `GET /students/search?q=` (API doc 3.1; backend is SCRUM-27).
class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key, this.debounce = const Duration(milliseconds: 300)});

  /// Wait this long after the last keystroke before searching, so typing "sara" is one request, not four.
  final Duration debounce;

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  final _controller = TextEditingController();
  Timer? _debounce;

  /// The query the results belong to ('' = nothing searched yet).
  String _query = '';
  List<StudentResult> _results = const [];
  bool _isMore = false;
  bool _loading = false;
  bool _loadingMore = false;
  String? _error;

  /// Bumped on every new search, so a slow answer to an old query can't overwrite a newer one.
  int _requestId = 0;

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _onChanged(String text) {
    _debounce?.cancel();
    final q = text.trim();
    if (q.isEmpty) {
      _requestId++; // drop any answer still on its way
      setState(() {
        _query = '';
        _results = const [];
        _isMore = false;
        _loading = false;
        _error = null;
      });
      return;
    }
    _debounce = Timer(widget.debounce, () => _search(q));
  }

  Future<void> _search(String q) async {
    _debounce?.cancel();
    if (q.isEmpty) return;
    final id = ++_requestId;
    setState(() {
      _query = q;
      _loading = true;
      _error = null;
    });
    try {
      final page = await ref.read(searchRepositoryProvider).search(q);
      if (!mounted || id != _requestId) return;
      setState(() {
        _results = page.items;
        _isMore = page.isMore;
        _loading = false;
      });
    } on Exception catch (e) {
      if (!mounted || id != _requestId) return;
      setState(() {
        _results = const [];
        _isMore = false;
        _loading = false;
        _error = e is ApiException ? e.message : 'Could not search right now.';
      });
    }
  }

  Future<void> _loadMore() async {
    if (!_isMore || _loading || _loadingMore || _query.isEmpty) return;
    final id = _requestId;
    setState(() => _loadingMore = true);
    try {
      final page = await ref.read(searchRepositoryProvider).search(_query, offset: _results.length);
      if (!mounted || id != _requestId) return;
      setState(() {
        _results = [..._results, ...page.items];
        _isMore = page.isMore;
      });
    } on Exception {
      // Keep what we have; scrolling again retries.
    } finally {
      if (mounted && id == _requestId) setState(() => _loadingMore = false);
    }
  }

  void _clear() {
    _controller.clear();
    _onChanged('');
  }

  void _openProfile(StudentResult student) {
    FocusScope.of(context).unfocus();
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => ProfileScreen(studentId: student.studentId)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: TextField(
          key: const Key('search-field'),
          controller: _controller,
          onChanged: _onChanged,
          onSubmitted: (text) => _search(text.trim()),
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            hintText: 'Search students by name or batch',
            border: InputBorder.none,
            prefixIcon: const Icon(Icons.search),
            suffixIcon: ListenableBuilder(
              listenable: _controller,
              builder: (_, _) => _controller.text.isEmpty
                  ? const SizedBox.shrink()
                  : IconButton(tooltip: 'Clear', icon: const Icon(Icons.close), onPressed: _clear),
            ),
          ),
        ),
      ),
      body: _body(context),
    );
  }

  Widget _body(BuildContext context) {
    if (_query.isEmpty) {
      return const _Message(icon: Icons.person_search_outlined, text: 'Start typing to find a student.');
    }
    if (_loading && _results.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return _Message(
        icon: Icons.cloud_off_outlined,
        text: _error!,
        action: FilledButton(onPressed: () => _search(_query), child: const Text('Try again')),
      );
    }
    if (_results.isEmpty) {
      // SCRUM-31 (FR 9): a friendly empty state that says what to try next.
      return _Message(
        key: const Key('search-empty'),
        icon: Icons.search_off,
        text: 'No students match "$_query".',
        hint: 'Check the spelling, try just a first name, or search by batch, like 2027.',
        action: OutlinedButton(onPressed: _clear, child: const Text('Clear search')),
      );
    }

    return NotificationListener<ScrollNotification>(
      onNotification: (n) {
        if (n.metrics.extentAfter < 300) _loadMore();
        return false;
      },
      child: ListView.separated(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        itemCount: _results.length + (_isMore ? 1 : 0),
        separatorBuilder: (_, _) => const Divider(height: 1, indent: 72),
        itemBuilder: (context, i) {
          if (i == _results.length) {
            return const Padding(
              padding: EdgeInsets.all(16),
              child: Center(child: SizedBox.square(dimension: 24, child: CircularProgressIndicator(strokeWidth: 2))),
            );
          }
          final s = _results[i];
          return ListTile(
            key: Key('search-result-${s.studentId}'),
            leading: ProfileAvatar(radius: 22, name: s.name, url: s.profilePhoto),
            title: Text(s.name),
            subtitle: s.subtitle.isEmpty ? null : Text(s.subtitle),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _openProfile(s),
          );
        },
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({super.key, required this.icon, required this.text, this.hint, this.action});

  final IconData icon;
  final String text;

  /// A smaller second line, e.g. what to try next.
  final String? hint;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 56, color: Theme.of(context).colorScheme.outline),
            const SizedBox(height: 12),
            Text(text, textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodyLarge),
            if (hint != null) ...[
              const SizedBox(height: 6),
              Text(
                hint!,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.outline),
              ),
            ],
            if (action != null) ...[const SizedBox(height: 16), action!],
          ],
        ),
      ),
    );
  }
}
