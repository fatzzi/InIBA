import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../camera/camera_permission.dart';
import '../camera/camera_permission_message.dart';
import '../features/moment/moment_capture_screen.dart';
import '../features/moment/moment_card.dart';
import '../features/posts/post_composer_screen.dart';
import '../features/posts/post_repository.dart';

/// Create Post (Content Creation, Deliverable 3 use case 4.4.2).
/// - SCRUM-73: ask for camera permission, explain what to do if it's denied
/// - SCRUM-44: IBA Moment card at the top, leading to the front + back capture with a countdown
/// - SCRUM-45: every photo (or IBA Moment) opens the composer (wireframe 4.5) to add a
///   caption and a campus zone; "Write a text post" opens the text composer (wireframe 4.6).
///   Both publish with POST /posts.
class CreatePostScreen extends StatefulWidget {
  const CreatePostScreen({super.key, this.picker, this.requestAccess = requestCameraAccess});

  /// Injectable for tests; the real app uses the default ImagePicker.
  final ImagePicker? picker;

  /// Injectable for tests; the real app asks the platform.
  final Future<CameraAccess> Function() requestAccess;

  @override
  State<CreatePostScreen> createState() => _CreatePostScreenState();
}

class _CreatePostScreenState extends State<CreatePostScreen> {
  late final ImagePicker _picker = widget.picker ?? ImagePicker();

  /// Last permission problem, shown as a message card. Null = no problem.
  CameraAccess? _problem;
  bool _busy = false;

  Future<PostImage> _toImage(XFile file) async =>
      (filename: file.name.isEmpty ? 'photo.jpg' : file.name, bytes: await file.readAsBytes());

  void _posted() {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('Posted to the feed.')));
  }

  /// FR 17: a text post, any time of day.
  Future<void> _writeText() async {
    final result = await Navigator.of(context).push<ComposerResult>(
      MaterialPageRoute(builder: (_) => const PostComposerScreen.text(), fullscreenDialog: true),
    );
    if (result == ComposerResult.posted && mounted) _posted();
  }

  /// IBA Moment photos from the countdown (SCRUM-44) -> composer with isMoment.
  Future<void> _composeMoment(MomentPhotos photos) async {
    final back = await _toImage(photos.back);
    final front = await _toImage(photos.front);
    if (!mounted) return;
    final result = await Navigator.of(context).push<ComposerResult>(
      MaterialPageRoute(
        builder: (_) => PostComposerScreen.photo(imageBack: back, imageFront: front, isMoment: true),
      ),
    );
    // "Retake": the Moment card is still here, so the student can capture again
    // while the 2-minute window is open.
    if (result == ComposerResult.posted && mounted) _posted();
  }

  Future<void> _takePhoto() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final access = await widget.requestAccess();
      if (!mounted) return;
      if (access != CameraAccess.granted) {
        setState(() => _problem = access);
        return;
      }
      setState(() => _problem = null);

      // Loop so "Retake" in the composer opens the camera again.
      while (mounted) {
        final shot = await _picker.pickImage(
          source: ImageSource.camera,
          preferredCameraDevice: CameraDevice.rear,
          imageQuality: 85,
          maxWidth: 2000,
        );
        if (shot == null || !mounted) return; // closed the camera without a photo

        final image = await _toImage(shot);
        if (!mounted) return;
        final result = await Navigator.of(context).push<ComposerResult>(
          MaterialPageRoute(builder: (_) => PostComposerScreen.photo(imageBack: image)),
        );
        if (result == ComposerResult.retake) continue;
        if (result == ComposerResult.posted && mounted) _posted();
        return;
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not open the camera: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('New Post')),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          MomentCard(onCaptured: _composeMoment),
          const SizedBox(height: 16),
          if (_problem != null) ...[
            CameraPermissionMessage(
              access: _problem!,
              onTryAgain: _takePhoto,
              onOpenSettings: openCameraSettings,
            ),
            const SizedBox(height: 24),
          ],
          const SizedBox(height: 24),
          Icon(Icons.camera_alt_outlined, size: 56, color: Theme.of(context).colorScheme.outline),
          const SizedBox(height: 12),
          const Text(
            'Take a photo for your post, or write a text post.',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 24),
          FilledButton.icon(
            key: const Key('take-photo'),
            onPressed: _busy ? null : _takePhoto,
            icon: const Icon(Icons.photo_camera_outlined),
            label: const Text('Take a photo'),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            key: const Key('write-text-post'),
            onPressed: _writeText,
            icon: const Icon(Icons.edit_outlined),
            label: const Text('Write a text post'),
          ),
        ],
      ),
    );
  }
}
