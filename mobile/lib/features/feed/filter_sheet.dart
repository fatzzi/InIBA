import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../profile/profile_providers.dart';
import 'feed_filters.dart';
import 'feed_model.dart';
import 'feed_providers.dart';

/// Opens the "Filter feed" sheet (SCRUM-30, wireframe 2-5). Picks are a draft until "Show results".
Future<void> showFilterSheet(BuildContext context) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const FilterSheet(),
    );

class FilterSheet extends ConsumerStatefulWidget {
  const FilterSheet({super.key});

  @override
  ConsumerState<FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends ConsumerState<FilterSheet> {
  late FeedFilters _draft = ref.read(feedFiltersProvider);

  void _set(FeedFilters f) => setState(() => _draft = f);

  void _apply() {
    ref.read(feedFiltersProvider.notifier).state = _draft;
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final label = theme.textTheme.titleSmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final zones = ref.watch(zonesProvider);
    final me = ref.watch(currentStudentIdProvider);
    final myBatch = int.tryParse(
      ref
              .watch(profileControllerProvider(me))
              .valueOrNull
              ?.profile
              .batch
              ?.trim() ??
          '',
    );
    final years = batchYears();

    Widget choice(String text, bool selected, VoidCallback onTap, {Key? key}) =>
        ChoiceChip(
          key: key,
          label: Text(text),
          selected: selected,
          onSelected: (_) => onTap(),
        );

    Widget section(String title, Widget child) => Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: label),
          const SizedBox(height: 8),
          child,
        ],
      ),
    );

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.85,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Filter feed',
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  TextButton(
                    key: const Key('clear-all'),
                    onPressed: _draft.isEmpty
                        ? null
                        : () => _set(FeedFilters.none),
                    child: const Text('Clear all'),
                  ),
                ],
              ),
              section(
                'Campus zone',
                zones.when(
                  loading: () => const LinearProgressIndicator(),
                  error: (_, _) => Row(
                    children: [
                      const Expanded(
                        child: Text("Couldn't load campus zones."),
                      ),
                      TextButton(
                        onPressed: () => ref.invalidate(zonesProvider),
                        child: const Text('Retry'),
                      ),
                    ],
                  ),
                  data: (list) => Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final Zone z in list)
                        choice(
                          z.zoneName,
                          _draft.zone == z,
                          () => _set(
                            _draft.zone == z
                                ? _draft.without(FilterKind.zone)
                                : _draft.copyWith(zone: z),
                          ),
                          key: Key('zone-${z.tagId}'),
                        ),
                    ],
                  ),
                ),
              ),
              section(
                'Department',
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final d in kDepartments)
                      choice(
                        d,
                        _draft.department == d,
                        () => _set(
                          _draft.department == d
                              ? _draft.without(FilterKind.department)
                              : _draft.copyWith(department: d),
                        ),
                      ),
                  ],
                ),
              ),
              section(
                'Society',
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final s in kFilterSocieties)
                      choice(
                        s,
                        _draft.society == s,
                        () => _set(
                          _draft.society == s
                              ? _draft.without(FilterKind.society)
                              : _draft.copyWith(society: s),
                        ),
                      ),
                  ],
                ),
              ),
              section(
                'Batch',
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (myBatch != null)
                      choice(
                        'My batch',
                        _draft.batch == myBatch,
                        () => _set(
                          _draft.batch == myBatch
                              ? _draft.without(FilterKind.batch)
                              : _draft.copyWith(batch: myBatch),
                        ),
                        key: const Key('my-batch'),
                      ),
                    for (final y in years)
                      choice(
                        '$y',
                        _draft.batch == y,
                        () => _set(
                          _draft.batch == y
                              ? _draft.without(FilterKind.batch)
                              : _draft.copyWith(batch: y),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  key: const Key('show-results'),
                  onPressed: _apply,
                  child: const Text('Show results'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
