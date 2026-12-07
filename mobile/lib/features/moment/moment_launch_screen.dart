import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/api_client.dart';
import '../posts/post_composer_screen.dart';
import '../posts/post_repository.dart' show PostImage;
import 'moment_capture_screen.dart';
import 'moment_repository.dart';

/// Where a tapped "Your IBA Moment is open" notification lands (SCRUM-82, route /moment).
///
/// Checks the window with the server, then runs the same flow as the Moment card on New Post: the 2-minute
/// front + back capture (SCRUM-44), then the composer with isMoment (SCRUM-45). If the window already closed
/// or today's Moment is posted, it says so instead.
class MomentLaunchScreen extends ConsumerStatefulWidget {
  const MomentLaunchScreen({super.key, this.captureBuilder, this.composerBuilder});

  /// Injectable for tests; default [MomentCaptureScreen].
  final Widget Function(int secondsRemaining)? captureBuilder;

  /// Injectable for tests; default [PostComposerScreen.photo] with isMoment.
  final Widget Function(PostImage back, PostImage front)? composerBuilder;

  @override
  ConsumerState<MomentLaunchScreen> createState() => _MomentLaunchScreenState();
}

class _MomentLaunchScreenState extends ConsumerState<MomentLaunchScreen> {
  MomentStatus? _status;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _run());
  }

  Future<void> _run() async {
    setState(() {
      _status = null;
      _error = null;
    });
    final MomentStatus status;
    try {
      status = await ref.refresh(momentStatusProvider.future);
    } on Exception catch (e) {
      if (mounted) setState(() => _error = e is ApiException ? e.message : 'Could not check your IBA Moment.');
      return;
    }
    if (!mounted) return;
    setState(() => _status = status);
    if (!status.canCapture) return;

    while (mounted) {
      final seconds = status.secondsLeftAt(DateTime.now());
      final photos = await Navigator.of(context).push<MomentPhotos>(
        MaterialPageRoute(
          builder: (_) => widget.captureBuilder?.call(seconds) ?? MomentCaptureScreen(secondsRemaining: seconds),
        ),
      );
      if (!mounted) return;
      if (photos == null) return _goToFeed(); // closed the capture screen

      final back = await _toImage(photos.back);
      final front = await _toImage(photos.front);
      if (!mounted) return;
      final result = await Navigator.of(context).push<ComposerResult>(
        MaterialPageRoute(
          builder: (_) =>
              widget.composerBuilder?.call(back, front) ??
              PostComposerScreen.photo(imageBack: back, imageFront: front, isMoment: true),
        ),
      );
      if (!mounted) return;
      if (result == ComposerResult.retake && status.secondsLeftAt(DateTime.now()) > 0) continue;
      if (result == ComposerResult.posted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(content: Text('IBA Moment posted!')));
      }
      ref.invalidate(momentStatusProvider);
      return _goToFeed();
    }
  }

  static Future<PostImage> _toImage(XFile file) async =>
      (filename: file.name.isEmpty ? 'photo.jpg' : file.name, bytes: await file.readAsBytes());

  void _goToFeed() {
    final router = GoRouter.maybeOf(context);
    if (router != null) {
      router.go('/feed');
    } else {
      Navigator.of(context).maybePop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final status = _status;
    final Widget body;
    if (_error != null) {
      body = _Message(
        icon: Icons.cloud_off_outlined,
        title: "Couldn't open your IBA Moment",
        text: _error!,
        primary: FilledButton(onPressed: _run, child: const Text('Try again')),
      );
    } else if (status == null) {
      body = const Center(child: CircularProgressIndicator());
    } else if (status.alreadyPosted) {
      body = const _Message(
        icon: Icons.check_circle_outline,
        title: "You've posted today's IBA Moment",
        text: 'See you tomorrow.',
      );
    } else if (!status.active) {
      body = const _Message(
        icon: Icons.timer_off_outlined,
        title: 'This IBA Moment has closed',
        text: 'The 2 minutes are over for today. You can still share a regular post.',
      );
    } else {
      body = const Center(child: CircularProgressIndicator()); // the capture screen is on top
    }

    return Scaffold(
      appBar: AppBar(title: const Text('IBA Moment')),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: body),
            if (status != null && !status.canCapture || _error != null)
              Padding(
                padding: const EdgeInsets.all(24),
                child: OutlinedButton(onPressed: _goToFeed, child: const Text('Go to feed')),
              ),
          ],
        ),
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.icon, required this.title, required this.text, this.primary});

  final IconData icon;
  final String title;
  final String text;
  final Widget? primary;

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
            Text(title, style: Theme.of(context).textTheme.titleLarge, textAlign: TextAlign.center),
            const SizedBox(height: 8),
            Text(text, textAlign: TextAlign.center),
            if (primary != null) ...[const SizedBox(height: 16), primary!],
          ],
        ),
      ),
    );
  }
}
