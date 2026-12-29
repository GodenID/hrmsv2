import 'package:flutter_test/flutter_test.dart';

import 'package:hrms_app/data/kpi_repository.dart';
import 'package:hrms_app/features/kpi/kpi_format.dart';
import 'package:hrms_app/features/kpi/kpi_metrics.dart';

KpiAssignment _a({
  String id = 'a1',
  String kind = 'project',
  String title = 'Indikator',
  String? entityId,
  String? entityName,
  double? dailyTarget,
  DateTime? createdAt,
  List<KpiEntry> entries = const [],
}) =>
    KpiAssignment(
      id: id,
      username: 'rani',
      fullName: 'Rani',
      title: title,
      kind: kind,
      dailyTarget: dailyTarget,
      entityId: entityId,
      entityName: entityName,
      createdBy: 'goden',
      createdAt: createdAt ?? DateTime(2026, 12, 1),
      entries: entries,
    );

KpiEntry _e(
  String id, {
  String note = '',
  int amount = 0,
  String projectName = '',
  String clientName = '',
  double? percent,
  double? target,
  double? actual,
  DateTime? entryDate,
  bool done = false,
}) =>
    KpiEntry(
      id: id,
      assignmentId: 'a1',
      periodMonth: '2026-12',
      projectName: projectName,
      amount: amount,
      clientName: clientName,
      note: note,
      percentValue: percent,
      entryDate: entryDate,
      targetValue: target,
      actualValue: actual,
      isDone: done,
      createdBy: 'rani',
      createdAt: DateTime(2026, 12, 26),
    );

void main() {
  group('kpiMetricOf & status', () {
    test('project tercapai saat total PO >= target', () {
      final a = _a(entries: [
        _e('t', note: '__target__', target: 100000000),
        _e('1', projectName: 'PT A', amount: 45000000),
        _e('2', projectName: 'PT B', amount: 55000000),
      ]);
      final m = kpiMetricOf(a);
      expect(m.target, 100000000);
      expect(m.actual, 100000000);
      expect(m.progress, 1.0);
      expect(m.inputCount, 2);
      expect(kpiStatusOf(a), KpiStatus.achieved);
      expect(kpiStatusLabel(kpiStatusOf(a)), 'Tercapai');
    });

    test('project kurang dari target', () {
      final a = _a(entries: [
        _e('t', note: '__target__', target: 100000000),
        _e('1', projectName: 'PT A', amount: 30000000),
      ]);
      expect(kpiStatusOf(a), KpiStatus.belowTarget);
      expect(kpiStatusLabel(kpiStatusOf(a)), 'Kurang');
      expect(formatPercent(kpiMetricOf(a).progress! * 100), '30%');
    });

    test('belum ada input', () {
      final a = _a(entries: [
        _e('t', note: '__target__', target: 100000000),
      ]);
      expect(kpiStatusOf(a), KpiStatus.noInput);
      expect(kpiStatusLabel(kpiStatusOf(a)), 'Belum ada input');
    });

    test('client baru dengan target bulanan', () {
      final a = _a(kind: 'client', entries: [
        _e('t', note: '__target__', target: 2),
        _e('1', clientName: 'PT A'),
      ]);
      final m = kpiMetricOf(a);
      expect(m.target, 2);
      expect(m.actual, 1);
      expect(m.inputCount, 1);
      expect(kpiStatusOf(a), KpiStatus.belowTarget);
    });

    test('client baru tercapai', () {
      final a = _a(kind: 'client', entries: [
        _e('t', note: '__target__', target: 2),
        _e('1', clientName: 'PT A'),
        _e('2', clientName: 'PT B'),
      ]);
      expect(kpiMetricOf(a).actual, 2);
      expect(kpiStatusOf(a), KpiStatus.achieved);
    });

    test('persentase admin status terisi', () {
      final a = _a(kind: 'percent_admin', entries: [
        _e('1', percent: 18.5),
      ]);
      expect(kpiMetricOf(a).actual, 18.5);
      expect(kpiStatusOf(a), KpiStatus.filled);
      expect(kpiStatusLabel(kpiStatusOf(a)), 'Terisi');
    });

    test('skor KPI: rata-rata indikator bertarget', () {
      final list = [
        _a(id: 'p', entries: [
          _e('t1', note: '__target__', target: 100),
          _e('e1', projectName: 'A', amount: 50),
        ]),
        _a(id: 'c', kind: 'client', entries: [
          _e('t2', note: '__target__', target: 2),
          _e('e2', clientName: 'B'),
          _e('e3', clientName: 'C'),
        ]),
        _a(id: 'n', kind: 'note', entries: [_e('e4', note: 'Rapat')]),
      ];
      expect(kpiScoreOf(list), 75);
      expect(kpiTargetCount(list), 2);
      expect(kpiAchievedCount(list), 1);
    });
  });

  group('target bulanan tugas harian dari hari kerja', () {
    test('target bulanan = target per hari x hari kerja, libur tidak dihitung',
        () {
      final period = KpiPeriod(
        start: DateTime(2026, 12, 1),
        end: DateTime(2026, 12, 7),
        holidays: {DateTime(2026, 12, 2)},
      );
      final a = _a(
        kind: 'daily_task',
        dailyTarget: 10,
        entries: [
          _e(
            '1',
            entryDate: DateTime(2026, 12, 1),
            target: 10,
            actual: 8,
          ),
          _e(
            '2',
            entryDate: DateTime(2026, 12, 3),
            target: 10,
            actual: 10,
            done: true,
          ),
        ],
      );
      // 1-7 Des: Sel, Kam, Jum, Sen (Rab 2 Des libur) = 4 hari kerja.
      expect(period.workingDaysFor(a), 4);
      final m = kpiMetricOf(a, period: period);
      expect(m.target, 40);
      expect(m.actual, 18);
      expect(m.progress, closeTo(0.45, 0.0001));
      expect(kpiStatusOf(a, period: period), KpiStatus.belowTarget);

      final summary = kpiDailySummaryOf(a, period: period);
      expect(summary.target, 40);
      expect(summary.actual, 18);
      expect(summary.workingDays, 4);
      expect(summary.filledDays, 2);
      expect(summary.achievedDays, 1);
    });

    test('indikator dibuat di tengah periode dihitung sejak tanggal dibuat', () {
      final period = KpiPeriod(
        start: DateTime(2026, 12, 1),
        end: DateTime(2026, 12, 7),
      );
      final a = _a(
        kind: 'daily_task',
        dailyTarget: 10,
        createdAt: DateTime(2026, 12, 3),
      );
      // Dibuat Kamis 3 Des -> Kam, Jum, Sen = 3 hari kerja.
      expect(period.workingDaysFor(a), 3);
      expect(kpiMetricOf(a, period: period).target, 30);
    });

    test('tanpa period tetap memakai jumlah target entri', () {
      final a = _a(
        kind: 'daily_task',
        dailyTarget: 10,
        entries: [
          _e(
            '1',
            entryDate: DateTime(2026, 12, 1),
            target: 10,
            actual: 10,
          ),
        ],
      );
      expect(kpiMetricOf(a).target, 10);
      expect(kpiMetricOf(a).actual, 10);
    });

    test('skor KPI memakai target bulanan tugas harian', () {
      final period = KpiPeriod(
        start: DateTime(2026, 12, 1),
        end: DateTime(2026, 12, 7),
        holidays: {DateTime(2026, 12, 2)},
      );
      final a = _a(
        id: 'd',
        kind: 'daily_task',
        dailyTarget: 10,
        entries: [
          _e(
            '1',
            entryDate: DateTime(2026, 12, 1),
            target: 10,
            actual: 20,
          ),
        ],
      );
      // Target 4 hari x 10 = 40, realisasi 20 -> 50%.
      expect(kpiScoreOf([a], period: period), 50);
      expect(kpiTargetCount([a], period: period), 1);
      expect(kpiAchievedCount([a], period: period), 0);
    });
  });

  group('mergeKpiOverview', () {
    test('menggabungkan indikator & entri dari dua bulan tanpa duplikat', () {
      final nov = [
        KpiEmployeeOverview(
          username: 'rani',
          fullName: 'Rani',
          division: 'bd',
          divisionLabel: 'Business Development',
          position: 'Staf',
          assignments: [
            _a(
              id: 'a1',
              entityId: 'c1',
              entityName: 'Prasasti Selaras',
              entries: [_e('e1', projectName: 'PT A', amount: 1000)],
            ),
          ],
        ),
      ];
      final dec = [
        KpiEmployeeOverview(
          username: 'rani',
          fullName: 'Rani',
          division: 'bd',
          divisionLabel: 'Business Development',
          position: 'Staf',
          assignments: [
            _a(
              id: 'a1',
              entityId: 'c1',
              entityName: 'Prasasti Selaras',
              entries: [
                _e('e2', projectName: 'PT B', amount: 2000),
              ],
            ),
          ],
        ),
      ];
      final merged = mergeKpiOverview([nov, dec]);
      expect(merged, hasLength(1));
      expect(merged.first.assignments, hasLength(1));
      expect(merged.first.assignments.first.entries, hasLength(2));
      expect(
        merged.first.assignments.first.entries.map((e) => e.projectName),
        ['PT A', 'PT B'],
      );
    });
  });

  group('filterSortKpiOverview', () {
    KpiEmployeeOverview emp(
      String username,
      String name,
      String division,
      double? actual,
    ) =>
        KpiEmployeeOverview(
          username: username,
          fullName: name,
          division: division,
          divisionLabel: division,
          position: 'Staf',
          assignments: [
            if (actual != null)
              _a(
                id: 'a-$username',
                kind: 'monthly_target',
                entries: [
                  _e('t-$username', note: '__target__', target: 100),
                  _e('e-$username', actual: actual),
                ],
              ),
          ],
        );

    final items = [
      emp('budi', 'Budi Santoso', 'Business Development', 50),
      emp('ani', 'Ani Wijaya', 'Finance & Accounting', 90),
      emp('citra', 'Citra Dewi', 'Business Development', null),
    ];

    test('filter divisi', () {
      final out = filterSortKpiOverview(
        items,
        division: 'Business Development',
      );
      expect(out.map((e) => e.username).toList(), ['budi', 'citra']);
    });

    test('cari nama atau divisi', () {
      expect(
        filterSortKpiOverview(items, query: 'ani').map((e) => e.username).toList(),
        ['ani'],
      );
      expect(
        filterSortKpiOverview(items, query: 'finance')
            .map((e) => e.username)
            .toList(),
        ['ani'],
      );
    });

    test('urut skor terendah & tertinggi, tanpa skor di akhir', () {
      expect(
        filterSortKpiOverview(items, sort: 'scoreAsc')
            .map((e) => e.username)
            .toList(),
        ['budi', 'ani', 'citra'],
      );
      expect(
        filterSortKpiOverview(items, sort: 'scoreDesc')
            .map((e) => e.username)
            .toList(),
        ['ani', 'budi', 'citra'],
      );
    });
  });

  group('aktivitas lainnya per hari', () {
    test('kpiEntriesOnDate memilih entri pada tanggal tersebut', () {
      final a = _a(kind: 'note', entries: [
        _e('e1', note: 'produksi kopken', entryDate: DateTime(2026, 12, 28)),
        _e('e2', note: 'contoh', entryDate: DateTime(2026, 12, 29)),
        _e('e3', note: 'laporan', entryDate: DateTime(2026, 12, 29)),
      ]);
      expect(
        kpiEntriesOnDate(a, DateTime(2026, 12, 29)).map((e) => e.note).toList(),
        ['contoh', 'laporan'],
      );
      expect(kpiEntriesOnDate(a, DateTime(2026, 12, 27)), isEmpty);
    });

    test('groupKpiEntriesByDate terbaru lebih dulu & berurutan', () {
      final a = _a(kind: 'note', entries: [
        _e('e1', note: 'lama', entryDate: DateTime(2026, 12, 27)),
        _e('e2', note: 'pertama', entryDate: DateTime(2026, 12, 29)),
        _e('e3', note: 'kedua', entryDate: DateTime(2026, 12, 29)),
      ]);
      final groups = groupKpiEntriesByDate(a.entries);
      final keys = groups.keys.toList();
      expect(keys, [DateTime(2026, 12, 29), DateTime(2026, 12, 27)]);
      expect(
        groups[keys.first]!.map((e) => e.note).toList(),
        ['pertama', 'kedua'],
      );
    });

    test('entri lama tanpa entryDate dikelompokkan berdasarkan createdAt', () {
      final a = _a(kind: 'note', entries: [_e('e1', note: 'tanpa tanggal')]);
      final groups = groupKpiEntriesByDate(a.entries);
      expect(groups.keys.single, DateTime(2026, 12, 26));
    });
  });
}
