import 'package:flutter/widgets.dart';

import '../../core/theme/theme_colors.dart';
import '../../core/utils/work_calendar.dart';
import '../../data/kpi_repository.dart';

/// Rentang periode untuk menghitung target bulanan tugas harian dari hari
/// kerja (Senin–Jumat, di luar hari libur). Untuk indikator yang dibuat di
/// tengah periode, hitungan dimulai dari tanggal indikator dibuat.
class KpiPeriod {
  const KpiPeriod({
    required this.start,
    required this.end,
    this.holidays = const {},
  });

  final DateTime start;
  final DateTime end;
  final Set<DateTime> holidays;

  /// Jumlah hari kerja untuk indikator [a] pada periode ini.
  int workingDaysFor(KpiAssignment a) {
    final first = WorkCalendar.dateOnly(start);
    final last = WorkCalendar.dateOnly(end);
    final created = WorkCalendar.dateOnly(a.createdAt);
    final from = created.isAfter(first) ? created : first;
    return WorkCalendar.workingDaysBetween(
      from,
      last,
      holidays: holidays,
    );
  }
}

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

KpiMetric kpiMetricOf(KpiAssignment a, {KpiPeriod? period}) {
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
      // Target bulanan tugas harian = target/hari × hari kerja bila period
      // tersedia; tanpa period (mis. data lama) pakai jumlah target entri.
      final entryTarget =
          entries.fold<double>(0, (s, e) => s + (e.targetValue ?? 0));
      final target = (period != null && a.hasDailyTarget)
          ? a.dailyTarget! * period.workingDaysFor(a)
          : entryTarget;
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

KpiStatus kpiStatusOf(KpiAssignment a, {KpiPeriod? period}) {
  final m = kpiMetricOf(a, period: period);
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
double? kpiScoreOf(List<KpiAssignment> assignments, {KpiPeriod? period}) {
  final list = <double>[];
  for (final a in assignments) {
    final m = kpiMetricOf(a, period: period);
    if (m.target > 0) list.add(m.actual / m.target);
  }
  if (list.isEmpty) return null;
  return list.reduce((a, b) => a + b) / list.length * 100;
}

int kpiTargetCount(List<KpiAssignment> assignments, {KpiPeriod? period}) =>
    assignments.where((a) => kpiMetricOf(a, period: period).target > 0).length;

int kpiAchievedCount(List<KpiAssignment> assignments, {KpiPeriod? period}) =>
    assignments
        .where((a) => kpiStatusOf(a, period: period) == KpiStatus.achieved)
        .length;

/// Ringkasan tugas harian untuk kartu KPI dan laporan KPI Rekap.
class KpiDailySummary {
  const KpiDailySummary({
    required this.target,
    required this.actual,
    required this.workingDays,
    required this.filledDays,
    required this.achievedDays,
  });

  /// Target bulanan (target/hari × hari kerja bila period tersedia).
  final double target;

  /// Total realisasi (jumlah semua entri harian).
  final double actual;

  /// Jumlah hari kerja pada periode; 0 bila tidak dihitung.
  final int workingDays;

  /// Jumlah hari berbeda yang sudah diisi.
  final int filledDays;

  /// Jumlah hari yang realisasinya mencapai target harian.
  final int achievedDays;

  double? get progress => target > 0 ? actual / target : null;
}

KpiDailySummary kpiDailySummaryOf(
  KpiAssignment a, {
  KpiPeriod? period,
}) {
  final m = kpiMetricOf(a, period: period);
  final dates = <DateTime>{
    for (final e in a.entries)
      WorkCalendar.dateOnly(e.entryDate ?? e.createdAt),
  };
  return KpiDailySummary(
    target: m.target,
    actual: m.actual,
    workingDays: period != null && a.hasDailyTarget
        ? period.workingDaysFor(a)
        : 0,
    filledDays: dates.length,
    achievedDays: a.entries.where((e) => e.isDone).length,
  );
}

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

/// Semua entri indikator pada tanggal [date] (entryDate, atau createdAt
/// untuk entri lama yang belum punya entryDate).
List<KpiEntry> kpiEntriesOnDate(KpiAssignment a, DateTime date) {
  final out = <KpiEntry>[];
  for (final e in a.entries) {
    final d = e.entryDate ?? e.createdAt;
    if (d.year == date.year && d.month == date.month && d.day == date.day) {
      out.add(e);
    }
  }
  return out;
}

/// Kelompokkan entri "Aktivitas Lainnya" per tanggal, terbaru lebih dulu.
Map<DateTime, List<KpiEntry>> groupKpiEntriesByDate(List<KpiEntry> entries) {
  final map = <DateTime, List<KpiEntry>>{};
  for (final e in entries) {
    final d = WorkCalendar.dateOnly(e.entryDate ?? e.createdAt);
    map.putIfAbsent(d, () => []).add(e);
  }
  final keys = map.keys.toList()..sort((a, b) => b.compareTo(a));
  return {for (final k in keys) k: map[k]!};
}

/// Filter (cari & divisi) dan urutkan daftar rekap KPI.
/// [sort]: `name` (A–Z), `scoreAsc`, `scoreDesc`.
List<KpiEmployeeOverview> filterSortKpiOverview(
  List<KpiEmployeeOverview> items, {
  String query = '',
  String division = '',
  String sort = 'name',
  KpiPeriod? period,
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
      final sa = kpiScoreOf(a.assignments, period: period);
      final sb = kpiScoreOf(b.assignments, period: period);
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
