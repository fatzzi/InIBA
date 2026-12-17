import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api_client.dart';
import '../moment/moment_repository.dart' show momentStatusProvider;
import '../profile/profile_providers.dart' show profileControllerProvider;
import 'post_repository.dart';

/// How the composer was closed.
enum ComposerResult { posted, retake }

/// The preset zones for "Where are you?" (GET /locations).
final campusZonesProvider = FutureProvider.autoDispose<List<CampusZone>>(
  (ref) => ref.watch(postRepositoryProvider).zones(),
);

/// SCRUM-45 composer (Deliverable 3 use case 4.4.2 Create Post, 4.4.4 Tag Location;
/// FR 17 Text Post, FR 18 Location Tagging, FR 19 Post; API doc 4.3 POST /posts).
///
/// - Photo post, wireframe 4.5: the photo(s), an optional caption, "Where are
///   you?" zone chips (or "No tag"), Retake, and "Post to feed".
/// - Text post, wireframe 4.6: "What's happening on campus?" (required), zone
///   chips, and a note that text posts work outside the IBA Moment window.
/// Pops with [ComposerResult.posted] once published, or
/// [ComposerResult.retake] when the student wants another photo.
class PostComposerScreen extends ConsumerStatefulWidget {
  const PostComposerScreen.text({super.key})
    : imageBack = null,
      imageFront = null,
      isMoment = false;

  const PostComposerScreen.photo({
    super.key,
    required PostImage this.imageBack,
    this.imageFront,
    this.isMoment = false,
  });

  final PostImage? imageBack;
  final PostImage? imageFront;

  /// True when the photos came from the IBA Moment prompt.
  final bool isMoment;

  bool get isTextPost => imageBack == null;

  @override
  ConsumerState<PostComposerScreen> createState() => _PostComposerScreenState();
}

class _PostComposerScreenState extends ConsumerState<PostComposerScreen> {
  final _content = TextEditingController();
  int? _zone; // null = "No tag"
  bool _commentsOn = true; // SCRUM-87
  bool _posting = false;
  ApiException? _error;

  @override
  void initState() {
    super.initState();
    _content.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _content.dispose();
    super.dispose();
  }

  bool get _canPost {
    if (_posting || _blocked) return false;
    final text = _content.text.trim();
    if (text.length > kPostContentMax) return false;
    return !widget.isTextPost || text.isNotEmpty; // FR 17: a text post needs text
  }

  /// 409/410/422 mean this photo can't be posted as it is.
  bool get _blocked => _error != null && const {409, 410, 422}.contains(_error!.code);

  Future<void> _post() async {
    if (!_canPost) return;
    setState(() {
      _posting = true;
      _error = null;
    });
    final text = _content.text.trim();
    try {
      await ref.read(postRepositoryProvider).createPost(
            NewPost(
              content: text.isEmpty ? null : text,
              imageBack: widget.imageBack,
              imageFront: widget.imageFront,
              locationTagId: _zone,
              isMoment: widget.isMoment,
              commentsEnabled: _commentsOn,
            ),
          );
      // FR 19: the post is on the feed and on my profile/timeline straight away.
      ref.invalidate(profileControllerProvider);
      if (widget.isMoment) ref.invalidate(momentStatusProvider);
      if (mounted) Navigator.of(context).pop(ComposerResult.posted);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _posting = false);
    }
  }

  void _retake() => Navigator.of(context).pop(ComposerResult.retake);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isText = widget.isTextPost;
    final zones = ref.watch(campusZonesProvider);

    return Scaffold(
      appBar: AppBar(
        leadingWidth: 96,
        leading: TextButton(
          key: Key(isText ? 'composer-cancel' : 'composer-retake'),
          onPressed: _posting ? null : (isText ? () => Navigator.of(context).pop() : _retake),
          child: Text(isText ? 'Cancel' : 'Retake'),
        ),
        title: Text(isText ? 'Text post' : 'New post'),
        centerTitle: true,
        actions: [
          TextButton(
            key: const Key('composer-post-top'),
            onPressed: _canPost ? _post : null,
            child: const Text('Post'),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  if (!isText) ...[
                    _Photos(back: widget.imageBack!.bytes, front: widget.imageFront?.bytes, rejected: _error?.code == 422),
                    const SizedBox(height: 16),
                  ],
                  TextField(
                    key: const Key('composer-text'),
                    controller: _content,
                    enabled: !_posting && !_blocked,
                    autofocus: isText,
                    minLines: isText ? 6 : 1,
                    maxLines: isText ? 10 : 3,
                    maxLength: kPostContentMax,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: InputDecoration(
                      hintText: isText ? "What's happening on campus?" : 'Add a caption (optional)',
                      border: const OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (!isText)
                    Text('Where are you?', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
                  if (!isText) const SizedBox(height: 10),
                  zones.when(
                    loading: () => const Padding(
                      padding: EdgeInsets.symmetric(vertical: 8),
                      child: LinearProgressIndicator(),
                    ),
                    error: (e, _) => Text(
                      "Couldn't load campus zones. You can still post without one.",
                      key: const Key('composer-zones-error'),
                      style: TextStyle(color: theme.colorScheme.error),
                    ),
                    data: (list) => Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final z in list)
                          ChoiceChip(
                            key: Key('composer-zone-${z.tagId}'),
                            label: Text(z.zoneName),
                            selected: _zone == z.tagId,
                            onSelected: _posting ? null : (on) => setState(() => _zone = on ? z.tagId : null),
                          ),
                        if (!isText)
                          ChoiceChip(
                            key: const Key('composer-zone-none'),
                            label: const Text('No tag'),
                            selected: _zone == null,
                            onSelected: _posting ? null : (_) => setState(() => _zone = null),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    key: const Key('composer-comments'),
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Allow comments'),
                    subtitle: Text(_commentsOn ? 'Anyone can comment on this post' : 'Only reactions on this post'),
                    value: _commentsOn,
                    onChanged: _posting ? null : (on) => setState(() => _commentsOn = on),
                  ),
                  if (isText) ...[
                    const SizedBox(height: 14),
                    Text(
                      'Text posts stay available even after the IBA Moment window closes.',
                      style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                    ),
                  ],
                  if (_error != null) ...[
                    const SizedBox(height: 16),
                    _ErrorMessage(error: _error!, onRetake: isText ? null : _retake),
                  ],
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
              child: SizedBox(
                width: double.infinity,
                height: 52,
                child: FilledButton(
                  key: const Key('composer-post'),
                  onPressed: _canPost ? _post : null,
                  child: _posting
                      ? const SizedBox(
                          height: 20,
                          width: 20,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : Text(isText ? 'Post' : 'Post to feed'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Back photo, with the front photo in the corner for an IBA Moment.
class _Photos extends StatelessWidget {
  const _Photos({required this.back, this.front, required this.rejected});

  final Uint8List back;
  final Uint8List? front;
  final bool rejected;

  @override
  Widget build(BuildContext context) {
    final error = Theme.of(context).colorScheme.error;
    return Container(
      key: const Key('composer-photo'),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: rejected ? Border.all(color: error, width: 2) : null,
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: AspectRatio(
          aspectRatio: 4 / 3,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Image.memory(back, fit: BoxFit.cover),
              if (front != null)
                Positioned(
                  top: 10,
                  left: 10,
                  width: 90,
                  height: 120,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Image.memory(front!, fit: BoxFit.cover),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Wireframe 4.8 messages, plus plain server messages for anything else.
class _ErrorMessage extends StatelessWidget {
  const _ErrorMessage({required this.error, this.onRetake});

  final ApiException error;
  final VoidCallback? onRetake;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final red = theme.colorScheme.error;
    switch (error.code) {
      case 422:
        return Column(
          key: const Key('composer-rejected'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text.rich(
              TextSpan(
                children: [
                  TextSpan(text: 'Photo rejected. ', style: TextStyle(color: red, fontWeight: FontWeight.bold)),
                  TextSpan(
                    text: 'It may contain inappropriate content. Please retake.',
                    style: TextStyle(color: red),
                  ),
                ],
              ),
            ),
            if (onRetake != null) ...[
              const SizedBox(height: 12),
              FilledButton(onPressed: onRetake, child: const Text('Retake photo')),
            ],
          ],
        );
      case 409:
        return _Box(
          key: const Key('composer-already-posted'),
          title: 'Already posted today',
          body: "You've shared today's IBA Moment. Check your timeline.",
        );
      case 410:
        return _Box(
          key: const Key('composer-window-closed'),
          title: 'The IBA Moment window has closed',
          body: 'You can still write a text post.',
        );
      default:
        return Text(error.message, key: const Key('composer-error'), style: TextStyle(color: red));
    }
  }
}

class _Box extends StatelessWidget {
  const _Box({super.key, required this.title, required this.body});

  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.colorScheme.outline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
          const SizedBox(height: 4),
          Text(body, style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
        ],
      ),
    );
  }
}
