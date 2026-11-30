/// Feed filters (SCRUM-30, API doc 4.1): campus zone, department, society and batch. They stack together (AND):
/// the server returns only posts that match every filter that is set. One value per kind.
library;

import 'feed_model.dart';

/// Departments offered in the filter sheet. Profiles store department as free text and the server matches it
/// ignoring case, so these are the common IBA names.
const kDepartments = [
  'Business',
  'Computer Science',
  'Economics',
  'Accounting and Finance',
  'Social Sciences',
  'Mathematics',
];

/// Societies offered in the filter sheet: the same names the backend seeds (see `kKnownSocieties`).
const kFilterSocieties = [
  'Debating Society',
  'Drama Society',
  'IEEE',
  'Music Society',
  'Entrepreneurship Club',
];

/// Graduating years offered in the filter sheet: this year and the next four.
List<int> batchYears([DateTime? now]) {
  final year = (now ?? DateTime.now()).year;
  return [for (var y = year; y < year + 5; y++) y];
}

enum FilterKind { zone, department, society, batch }

/// One active filter, shown as a removable chip.
class FilterChipData {
  const FilterChipData(this.kind, this.label);

  final FilterKind kind;
  final String label;
}

class FeedFilters {
  const FeedFilters({this.zone, this.department, this.society, this.batch});

  final Zone? zone;
  final String? department;
  final String? society;
  final int? batch;

  static const none = FeedFilters();

  bool get isEmpty =>
      zone == null && department == null && society == null && batch == null;

  int get count =>
      [zone, department, society, batch].where((v) => v != null).length;

  /// Query parameters for `GET /feed`. Unset filters are left out.
  Map<String, Object> toQuery() => {
    if (zone != null) 'zone': zone!.tagId,
    'department': ?department,
    'society': ?society,
    'batch': ?batch,
  };

  FeedFilters copyWith({
    Zone? zone,
    String? department,
    String? society,
    int? batch,
  }) => FeedFilters(
    zone: zone ?? this.zone,
    department: department ?? this.department,
    society: society ?? this.society,
    batch: batch ?? this.batch,
  );

  /// The same filters with one kind removed (the chip's x).
  FeedFilters without(FilterKind kind) => FeedFilters(
    zone: kind == FilterKind.zone ? null : zone,
    department: kind == FilterKind.department ? null : department,
    society: kind == FilterKind.society ? null : society,
    batch: kind == FilterKind.batch ? null : batch,
  );

  /// Active filters as chips, in sheet order. [myBatch] labels your own batch "My batch" (wireframe 2-6).
  List<FilterChipData> chips({String? myBatch}) => [
    if (zone != null) FilterChipData(FilterKind.zone, zone!.zoneName),
    if (department != null) FilterChipData(FilterKind.department, department!),
    if (society != null) FilterChipData(FilterKind.society, society!),
    if (batch != null)
      FilterChipData(
        FilterKind.batch,
        '$batch' == myBatch?.trim() ? 'My batch' : 'Batch $batch',
      ),
  ];

  @override
  bool operator ==(Object other) =>
      other is FeedFilters &&
      other.zone == zone &&
      other.department == department &&
      other.society == society &&
      other.batch == batch;

  @override
  int get hashCode => Object.hash(zone, department, society, batch);
}
