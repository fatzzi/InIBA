import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../profile/photo_crop.dart';
import '../../../profile/profile_repository.dart' show kKnownSocieties;
import '../auth_controller.dart';
import '../widgets/error_text.dart';

/// Wireframe 1.7 - first login profile setup (SCRUM-24 screen, SCRUM-77 saving).
///
/// API doc 2.2: after verifying, the student sets batch, department and
/// societies with PATCH /profile/{id}. FR11: batch and department are
/// required, societies optional. FR10: a profile photo is cropped to 1:1 at
/// upload (min 400x400 px); it is optional here and can be added later in
/// Edit Profile. Name is not asked here: API doc 2.1 collects it at Sign Up.
/// On success the router opens the Main Feed; on failure the error is shown
/// and everything entered stays on screen to try again.
class ProfileSetupScreen extends ConsumerStatefulWidget {
  const ProfileSetupScreen({super.key});
  @override
  ConsumerState<ProfileSetupScreen> createState() => _ProfileSetupScreenState();
}

class _ProfileSetupScreenState extends ConsumerState<ProfileSetupScreen> {
  final _formKey = GlobalKey<FormState>();
  final _batch = TextEditingController();
  final _dept = TextEditingController();
  final _societies = <String>{};
  Uint8List? _photo; // optional, already cropped 1:1

  @override
  void dispose() {
    _batch.dispose();
    _dept.dispose();
    super.dispose();
  }

  /// Same picker and 1:1 cropper as Edit Profile (min 400x400 px).
  Future<void> _pickPhoto() async {
    final picked = await ref.read(photoPickerProvider)();
    if (picked == null || !mounted) return;
    final cropped = await ref.read(photoCropperProvider)(context, picked);
    if (cropped == null || !mounted) return;
    setState(() => _photo = cropped);
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;

    await ref.read(authProvider.notifier).completeProfile(
          batch: _batch.text.trim(),
          department: _dept.text.trim(),
          societies: kKnownSocieties.where(_societies.contains).toList(),
          photoJpeg: _photo,
        );
    // Success: the router redirects to /feed. Failure: auth.error is shown.
  }

  static String? validateBatch(String? v) {
    final text = v?.trim() ?? '';
    if (text.isEmpty) return 'Required.';
    final year = int.tryParse(text);
    final now = DateTime.now().year;
    if (year == null || text.length != 4 || year < now - 1 || year > now + 6) {
      return 'Enter your graduating year, e.g. ${now + 2}.';
    }
    return null;
  }

  static String? validateDepartment(String? v) {
    final text = v?.trim() ?? '';
    if (text.isEmpty) return 'Required.';
    if (text.length > 80) return 'Keep it under 80 characters.';
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Set up your profile'),
        automaticallyImplyLeading: false,
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Form(
            key: _formKey,
            child: Column(
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Center(
                          child: GestureDetector(
                            key: const Key('setup-photo'),
                            onTap: auth.isLoading ? null : _pickPhoto,
                            child: CircleAvatar(
                              radius: 48,
                              backgroundColor: Colors.grey.shade200,
                              backgroundImage:
                                  _photo != null ? MemoryImage(_photo!) : null,
                              child: _photo == null
                                  ? const Icon(
                                      Icons.person_outline,
                                      size: 40,
                                      color: Colors.grey,
                                    )
                                  : null,
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Center(
                          child: TextButton(
                            onPressed: auth.isLoading ? null : _pickPhoto,
                            child: Text(
                              _photo == null
                                  ? 'Add photo (optional)'
                                  : 'Change photo',
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          key: const Key('setup-batch'),
                          controller: _batch,
                          enabled: !auth.isLoading,
                          keyboardType: TextInputType.number,
                          maxLength: 4,
                          decoration: const InputDecoration(
                            hintText: 'Batch (graduating year, e.g. 2027)',
                            counterText: '',
                          ),
                          validator: validateBatch,
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          key: const Key('setup-department'),
                          controller: _dept,
                          enabled: !auth.isLoading,
                          textCapitalization: TextCapitalization.words,
                          decoration: const InputDecoration(
                            hintText: 'Department (e.g. Computer Science)',
                          ),
                          validator: validateDepartment,
                        ),
                        const SizedBox(height: 20),
                        Text(
                          'Societies (optional)',
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final s in kKnownSocieties)
                              FilterChip(
                                key: Key('setup-society-$s'),
                                label: Text(s),
                                selected: _societies.contains(s),
                                onSelected: auth.isLoading
                                    ? null
                                    : (on) => setState(() {
                                          on ? _societies.add(s) : _societies.remove(s);
                                        }),
                              ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Center(
                          key: const Key('setup-error'),
                          child: ErrorText(auth.error),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    key: const Key('setup-continue'),
                    onPressed: auth.isLoading ? null : _submit,
                    child: auth.isLoading
                        ? const SizedBox(
                            height: 20,
                            width: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Text('Continue'),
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
