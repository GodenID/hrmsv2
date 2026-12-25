import 'package:flutter/widgets.dart';

import '../../core/theme/theme_colors.dart';
import '../../data/kpi_repository.dart';

/// Angka utama satu indikator KPI: target, realisasi, jumlah input.
class KpiMetric {
  const KpiMetric({
    required this.target,
    required this.actual,
    required this.hasInput,
    required this.inputCount,
  });

  final double target;
  final double actual;
  final bool hasInput;
  final int inputCount;

  /// 0..1+, null bila indikator tidak punya target.
  double? get progress => target > 0 ? actual / target : null;
}

/// Status otomatis satu indikator.
enum KpiStatus { noInput, achieved, belowTarget, filled }

KpiMetric kpiMetricOf(KpiAssignment a) {
  final entries = a.entries;
  KpiEntry? targetEntry() =>
      entries.where((e) => e.note == '__target__').firstOrNull;

  switch (a.kind) {
    case 'project':
      final list = entries.where((e) => e.note != '__target__').toList();
      final total = list.fold<int>(0, (s, e) => s + e.amount);
      return KpiMetric(
        target: targetEntry()?.targetValue ?? 0,
        actual: total.toDouble(),
        hasInput: list.isNotEmpty,
        inputCount: list.length,
      );
    case 'client':
      final list = entries.where((e) => e.note != '__target__').toList();
      return KpiMetric(
        target: targetEntry()?.targetValue ?? 0,
        actual: list.length.toDouble(),
        hasInput: list.isNotEmpty,
        inputCount: list.length,
      );
    case 'daily_task':
      final target =
          entries.fold<double>(0, (s, e) => s + (e.targetValue ?? 0));
      final actual =
          entries.fold<double>(0, (s, e) => s + (e.actualValue ?? 0));
      return KpiMetric(
        target: target,
        actual: actual,
        hasInput: entries.isNotEmpty,
        inputCount: entries.length,
      );
    case 'monthly_target':
      final list = entries.where((e) => e.note != '__target__').toList();
      final actual =
          list.fold<double>(0, (s, e) => s + (e.actualValue ?? 0));
      return KpiMetric(
        target: targetEntry()?.targetValue ?? 0,
        actual: actual,
        hasInput: list.isNotEmpty,
        inputCount: list.length,
      );
    case 'percent_admin':
      final v = entries.isNotEmpty ? entries.first.percentValue : null;
      return KpiMetric(
        target: 0,
        actual: v ?? 0,
        hasInput: entries.isNotEmpty && v != null,
        inputCount: entries.length,
      );
    default:
      return KpiMetric(
        target: 0,
        actual: entries.length.toDouble(),
        hasInput: entries.isNotEmpty,
        inputCount: entries.length,
      );
  }
}

KpiStatus kpiStatusOf(KpiAssignment a) {
  final m = kpiMetricOf(a);
  if (!m.hasInput) return KpiStatus.noInput;
  if (m.target > 0) {
    return m.actual >= m.target ? KpiStatus.achieved : KpiStatus.belowTarget;
  }
  return KpiStatus.filled;
}

String kpiStatusLabel(KpiStatus s) {
  switch (s) {
    case KpiStatus.noInput:
      return 'Belum ada input';
    case KpiStatus.achieved:
      return 'Tercapai';
    case KpiStatus.belowTarget:
      return 'Kurang';
    case KpiStatus.filled:
      return 'Terisi';
  }
}

Color kpiStatusColor(BuildContext context, KpiStatus s) {
  switch (s) {
    case KpiStatus.noInput:
      return context.inkTertiary;
    case KpiStatus.achieved:
      return context.success;
    case KpiStatus.belowTarget:
      return context.warning;
    case KpiStatus.filled:
      return context.inkSecondary;
  }
}

/// Skor KPI bulanan: rata-rata pencapaian (%) indikator yang punya target.
/// null bila belum ada indikator bertarget.
double? kpiScoreOf(List<KpiAssignment> assignments) {
  final list = <double>[];
  for (final a in assignments) {
    final m = kpiMetricOf(a);
    if (m.target > 0) list.add(m.actual / m.target);
  }
  if (list.isEmpty) return null;
  return list.reduce((a, b) => a + b) / list.length * 100;
}

int kpiTargetCount(List<KpiAssignment> assignments) =>
    assignments.where((a) => kpiMetricOf(a).target > 0).length;

int kpiAchievedCount(List<KpiAssignment> assignments) =>
    assignments.where((a) => kpiStatusOf(a) == KpiStatus.achieved).length;

/// Sudah adakah input tugas harian pada [date] untuk indikator ini.
bool kpiFilledOn(KpiAssignment a, DateTime date) {
  for (final e in a.entries) {
    final d = e.entryDate;
    if (d != null &&
        d.year == date.year &&
        d.month == date.month &&
        d.day == date.day) {
      return true;
    }
  }
  return false;
}

/// Filter (cari & divisi) dan urutkan daftar rekap KPI.
/// [sort]: `name` (A–Z), `scoreAsc`, `scoreDesc`.
List<KpiEmployeeOverview> filterSortKpiOverview(
  List<KpiEmployeeOverview> items, {
  String query = '',
  String division = '',
  String sort = 'name',
}) {
  final q = query.trim().toLowerCase();
  final filtered = [
    for (final e in items)
      if ((division.isEmpty || e.divisionLabel == division) &&
          (q.isEmpty ||
              '${e.fullName} ${e.username} ${e.divisionLabel} ${e.position}'
                  .toLowerCase()
                  .contains(q)))
        e,
  ];
  if (sort == 'scoreAsc' || sort == 'scoreDesc') {
    filtered.sort((a, b) {
      final sa = kpiScoreOf(a.assignments);
      final sb = kpiScoreOf(b.assignments);
      if (sa == null && sb == null) return a.fullName.compareTo(b.fullName);
      if (sa == null) return 1;
      if (sb == null) return -1;
      return sort == 'scoreAsc' ? sa.compareTo(sb) : sb.compareTo(sa);
    });
  }
  return filtered;
}

/// Gabungkan hasil rekap beberapa bulan (mis. periode buku 26–25) per
/// karyawan. Indikator digabung berdasarkan id, entri berdasarkan id.
List<KpiEmployeeOverview> mergeKpiOverview(
  List<List<KpiEmployeeOverview>> months,
) {
  final byUser = <String, KpiEmployeeOverview>{};
  for (final list in months) {
    for (final ov in list) {
      final existing = byUser[ov.username];
      if (existing == null) {
        byUser[ov.username] = ov;
      } else {
        byUser[ov.username] = KpiEmployeeOverview(
          username: ov.username,
          fullName: ov.fullName,
          division: ov.division,
          divisionLabel: ov.divisionLabel,
          position: ov.position,
          assignments: _mergeAssignments(existing.assignments, ov.assignments),
        );
      }
    }
  }
  final out = byUser.values.toList()
    ..sort((a, b) => a.fullName.compareTo(b.fullName));
  return out;
}

List<KpiAssignment> _mergeAssignments(
  List<KpiAssignment> a,
  List<KpiAssignment> b,
) {
  final byId = <String, KpiAssignment>{};
  for (final list in [a, b]) {
    for (final item in list) {
      final existing = byId[item.id];
      if (existing == null) {
        byId[item.id] = item;
      } else {
        final entryIds = existing.entries.map((e) => e.id).toSet();
        final mergedEntries = [
          ...existing.entries,
          for (final e in item.entries)
            if (!entryIds.contains(e.id)) e,
        ];
        byId[item.id] = KpiAssignment(
          id: existing.id,
          username: existing.username,
          fullName: existing.fullName,
          title: existing.title,
          kind: existing.kind,
          dailyTarget: existing.dailyTarget,
          entityId: existing.entityId,
          entityName: existing.entityName,
          templateId: existing.templateId,
          createdBy: existing.createdBy,
          createdAt: existing.createdAt,
          entries: mergedEntries,
        );
      }
    }
  }
  return byId.values.toList();
}
