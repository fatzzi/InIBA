// SCRUM-81: wireframe 5.8 - Feedback (Deliverable 3 6.2.11: "send feedback or rate the app from the settings
// screen"). A rating, a message, or both; POST /feedback; a confirmation when it is sent.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api_client.dart';
import 'support_repository.dart';

const kFeedbackMaxLength = 1000; // same limit as the backend

/// Open the Feedback screen (from Settings or Help & FAQ).
Future<void> openFeedback(BuildContext context) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const FeedbackScreen()));

class FeedbackScreen extends ConsumerStatefulWidget {
  const FeedbackScreen({super.key});

  @override
  ConsumerState<FeedbackScreen> createState() => _FeedbackScreenState();
}

class _FeedbackScreenState extends ConsumerState<FeedbackScreen> {
  final _message = TextEditingController();
  int _rating = 0; // 0 = no stars picked
  bool _sending = false;
  String? _error;

  bool get _canSend => !_sending && (_rating > 0 || _message.text.trim().isNotEmpty);

  @override
  void dispose() {
    _message.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (!_canSend) return;
    FocusScope.of(context).unfocus();
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      await ref.read(supportRepositoryProvider).sendFeedback(
            rating: _rating > 0 ? _rating : null,
            message: _message.text,
          );
      messenger.showSnackBar(
        const SnackBar(key: Key('feedback-sent'), content: Text('Thanks! Your feedback was sent.')),
      );
      navigator.pop();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _sending = false;
        _error = e is ApiException ? e.message : "Couldn't send your feedback. Please try again.";
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        leadingWidth: 88,
        leading: TextButton(
          key: const Key('feedback-cancel'),
          onPressed: _sending ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        title: const Text('Feedback'),
        centerTitle: true,
        actions: [
          TextButton(
            key: const Key('feedback-send-top'),
            onPressed: _canSend ? _send : null,
            child: const Text('Send'),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('How are you finding InIBA?', style: theme.textTheme.bodyLarge),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var i = 1; i <= 5; i++)
                IconButton(
                  key: Key('star-$i'),
                  tooltip: '$i star${i == 1 ? '' : 's'}',
                  iconSize: 36,
                  onPressed: _sending ? null : () => setState(() => _rating = _rating == i ? 0 : i),
                  icon: Icon(i <= _rating ? Icons.star : Icons.star_border),
                ),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('feedback-message'),
            controller: _message,
            enabled: !_sending,
            minLines: 6,
            maxLines: 10,
            maxLength: kFeedbackMaxLength,
            textCapitalization: TextCapitalization.sentences,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              hintText: 'Tell us what to improve...',
              border: OutlineInputBorder(),
            ),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                _error!,
                key: const Key('feedback-error'),
                style: TextStyle(color: theme.colorScheme.error),
              ),
            ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          child: FilledButton(
            key: const Key('feedback-send'),
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            onPressed: _canSend ? _send : null,
            child: _sending
                ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                : const Text('Send feedback'),
          ),
        ),
      ),
    );
  }
}
