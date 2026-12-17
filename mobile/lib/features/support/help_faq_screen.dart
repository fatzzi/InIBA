// SCRUM-81: wireframe 5.7 - Help & FAQ (Deliverable 3 6.2.8: a Help / FAQ page and a contact email).
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api_client.dart';
import 'feedback_screen.dart';
import 'support_repository.dart';

class HelpFaqScreen extends ConsumerWidget {
  const HelpFaqScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final faq = ref.watch(faqProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Help & FAQ')),
      body: faq.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(
          key: const Key('faq-error'),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  e is ApiException ? e.message : "Couldn't load the FAQ.",
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 12),
                OutlinedButton(
                  onPressed: () => ref.invalidate(faqProvider),
                  child: const Text('Try again'),
                ),
              ],
            ),
          ),
        ),
        data: (data) => ListView(
          key: const Key('faq-list'),
          padding: const EdgeInsets.all(16),
          children: [
            for (final item in data.items) _FaqCard(item: item),
            if (data.contactEmail != null)
              Card(
                key: const Key('faq-contact'),
                margin: const EdgeInsets.only(top: 4),
                child: ListTile(
                  leading: const Icon(Icons.mail_outline),
                  title: const Text('Still stuck? Email the team'),
                  subtitle: SelectableText(data.contactEmail!),
                ),
              ),
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          child: OutlinedButton(
            key: const Key('faq-send-feedback'),
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            onPressed: () => openFeedback(context),
            child: const Text('Send feedback'),
          ),
        ),
      ),
    );
  }
}

class _FaqCard extends StatelessWidget {
  const _FaqCard({required this.item});

  final FaqItem item;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(item.question, style: text.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
            const SizedBox(height: 6),
            Text(item.answer, style: text.bodyMedium),
          ],
        ),
      ),
    );
  }
}
