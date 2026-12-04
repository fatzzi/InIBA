import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api_client.dart';
import 'report_repository.dart';

/// SCRUM-50 report flow (Deliverable 3 use case 4.4.6, FR 6.2.10; API doc 5.5 / 3.9):
/// 1. wireframe 5.3: "Report this post" with a reason, Cancel / Report
/// 2. wireframe 5.4: "Thanks, we'll take a look", or "You've already reported this" (409)
/// Returns once the student is back where they started.
Future<void> startReport(BuildContext context, ReportTarget target, int id) async {
  final outcome = await showDialog<_Outcome>(
    context: context,
    builder: (_) => ReportDialog(target: target, id: id),
  );
  if (outcome == null || !context.mounted) return; // cancelled
  await Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => ReportSentScreen(target: target, alreadyReported: outcome == _Outcome.alreadyReported),
    ),
  );
}

enum _Outcome { sent, alreadyReported }

/// Wireframe 5.3.
class ReportDialog extends ConsumerStatefulWidget {
  const ReportDialog({super.key, required this.target, required this.id});

  final ReportTarget target;
  final int id;

  @override
  ConsumerState<ReportDialog> createState() => _ReportDialogState();
}

class _ReportDialogState extends ConsumerState<ReportDialog> {
  String _reason = kReportReasons.first; // wireframe 5.3 starts on the first reason
  bool _sending = false;
  String? _error;

  Future<void> _send() async {
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      await ref.read(reportRepositoryProvider).report(widget.target, widget.id, _reason);
      if (mounted) Navigator.of(context).pop(_Outcome.sent);
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.code == 409) {
        Navigator.of(context).pop(_Outcome.alreadyReported);
      } else {
        setState(() {
          _error = e.message;
          _sending = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isPost = widget.target == ReportTarget.post;
    return AlertDialog(
      title: Text(isPost ? 'Report this post' : 'Report this student'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final reason in kReportReasons)
            RadioListTile<String>(
              key: Key('report-reason-$reason'),
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: Text(reason),
              value: reason,
              groupValue: _reason,
              onChanged: _sending ? null : (v) => setState(() => _reason = v ?? _reason),
            ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(
              _error!,
              key: const Key('report-error'),
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
        ],
      ),
      actions: [
        OutlinedButton(
          key: const Key('report-cancel'),
          onPressed: _sending ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('report-send'),
          onPressed: _sending ? null : _send,
          child: _sending
              ? const SizedBox(
                  height: 18,
                  width: 18,
                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                )
              : const Text('Report'),
        ),
      ],
    );
  }
}

/// Wireframe 5.4.
class ReportSentScreen extends StatelessWidget {
  const ReportSentScreen({super.key, required this.target, required this.alreadyReported});

  final ReportTarget target;
  final bool alreadyReported;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isPost = target == ReportTarget.post;
    return Scaffold(
      appBar: AppBar(automaticallyImplyLeading: false),
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  alreadyReported ? Icons.info_outline : Icons.check_circle_outline,
                  size: 72,
                  color: theme.colorScheme.outline,
                ),
                const SizedBox(height: 20),
                Text(
                  alreadyReported ? "You've already reported this" : "Thanks, we'll take a look",
                  key: const Key('report-sent-title'),
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 10),
                Text(
                  // API doc 5.5: "The post stays visible until reviewed." 3.9: "The account stays active until reviewed."
                  isPost
                      ? 'The post stays visible until the team reviews it.'
                      : 'The account stays active until the team reviews it.',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyLarge?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
                const SizedBox(height: 28),
                SizedBox(
                  width: 240,
                  height: 48,
                  child: FilledButton(
                    key: const Key('report-back'),
                    onPressed: () => Navigator.of(context).pop(),
                    child: Text(isPost ? 'Back to feed' : 'Back to profile'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The "···" on every post (use case 4.4.6: "A report button is present on all posts").
class ReportPostButton extends StatelessWidget {
  const ReportPostButton({super.key, required this.postId});

  final int postId;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<String>(
      key: Key('post-menu-$postId'),
      icon: const Icon(Icons.more_horiz),
      tooltip: 'More',
      onSelected: (_) => startReport(context, ReportTarget.post, postId),
      itemBuilder: (_) => const [PopupMenuItem(value: 'report', child: Text('Report post'))],
    );
  }
}

/// The "···" on another student's profile (API doc 3.9).
class ReportStudentButton extends StatelessWidget {
  const ReportStudentButton({super.key, required this.studentId});

  final int studentId;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<String>(
      key: const Key('profile-menu'),
      icon: const Icon(Icons.more_horiz),
      tooltip: 'More',
      onSelected: (_) => startReport(context, ReportTarget.student, studentId),
      itemBuilder: (_) => const [PopupMenuItem(value: 'report', child: Text('Report student'))],
    );
  }
}
