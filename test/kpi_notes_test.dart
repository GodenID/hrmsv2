import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:hrms_app/core/app_scope.dart';
import 'package:hrms_app/data/auth_repository.dart';
import 'package:hrms_app/data/kpi_repository.dart';
import 'package:hrms_app/features/kpi/job_desk_page.dart';

class _FakeKpi implements KpiRepository {
  List<String>? savedItems;
  String? savedAssignmentId;
  DateTime? savedDate;

  @override
  Future<KpiMonthData> fetchMine(AuthUser user, {required String month}) async {
    final now = DateTime.now();
    return KpiMonthData(
      month: month,
      assignments: [
        KpiAssignment(
          id: 'n1',
          username: 'rani',
          fullName: 'Rani Kusuma',
          title: 'Aktivitas lainnya',
          kind: 'note',
          createdBy: 'goden',
          createdAt: DateTime(now.year, now.month, 1),
          entries: [
            KpiEntry(
              id: 'e1',
              assignmentId: 'n1',
              periodMonth: month,
              projectName: '',
              amount: 0,
              clientName: '',
              note: 'produksi kopken',
              percentValue: null,
              entryDate: now,
              targetValue: null,
              actualValue: null,
              isDone: false,
              createdBy: 'rani',
              createdAt: now,
            ),
            KpiEntry(
              id: 'e0',
              assignmentId: 'n1',
              periodMonth: month,
              projectName: '',
              amount: 0,
              clientName: '',
              note: 'meeting vendor',
              percentValue: null,
              entryDate: now.subtract(const Duration(days: 1)),
              targetValue: null,
              actualValue: null,
              isDone: false,
              createdBy: 'rani',
              createdAt: now.subtract(const Duration(days: 1)),
            ),
          ],
        ),
      ],
    );
  }

  @override
  Future<List<KpiHoliday>> fetchHolidays(AuthUser user, {int? year}) async =>
      const [];

  @override
  Future<void> saveDailyNotes({
    required AuthUser actor,
    required String assignmentId,
    required DateTime date,
    required List<String> items,
  }) async {
    savedAssignmentId = assignmentId;
    savedDate = date;
    savedItems = items;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

void main() {
  testWidgets('Aktivitas lainnya per hari bisa ditambah dan disimpan',
      (tester) async {
    tester.view.physicalSize = const Size(1200, 1800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final kpi = _FakeKpi();
    final base = AppDependencies.api(baseUrl: 'http://localhost:1');
    final deps = AppDependencies(
      auth: base.auth,
      attendance: base.attendance,
      announcements: base.announcements,
      leave: base.leave,
      overtime: base.overtime,
      events: base.events,
      profile: base.profile,
      employees: base.employees,
      master: base.master,
      notifications: base.notifications,
      warnings: base.warnings,
      jobDesks: base.jobDesks,
      kpi: kpi,
      loans: base.loans,
      updater: base.updater,
      sessionStorage: base.sessionStorage,
      platform: base.platform,
    );
    const user = AuthUser(
      username: 'rani',
      fullName: 'Rani Kusuma',
      role: UserRole.staff,
    );
    await tester.pumpWidget(
      AppScope(
        dependencies: deps,
        child: MaterialApp(
          home: SessionScope(
            session: AuthSession(token: 't', user: user),
            child: const JobDeskPage(),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // Hanya ada indikator catatan → tab Aktivitas Lainnya otomatis terpilih.
    expect(find.text('OKR (0)'), findsOneWidget);
    expect(find.text('KPI (0)'), findsOneWidget);
    expect(find.textContaining('Aktivitas Lainnya (1)'), findsOneWidget);

    // Sub-tab "Hari Ini": hanya form hari ini; entri kemarin tidak tampil.
    expect(find.text('produksi kopken'), findsOneWidget);
    expect(find.text('meeting vendor'), findsNothing);

    // Sub-tab "Riwayat": semua riwayat per tanggal, tanpa input (read-only).
    await tester.tap(find.text('Riwayat'));
    await tester.pump();
    expect(find.text('produksi kopken'), findsOneWidget);
    expect(find.text('meeting vendor'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);

    // Kembali ke Hari Ini, tambah baris baru, lalu simpan.
    await tester.tap(find.text('Hari Ini'));
    await tester.pump();
    await tester.tap(find.text('Tambah aktivitas'));
    await tester.pump();
    final fields = find.byType(TextField);
    await tester.enterText(fields.last, 'contoh');
    await tester.pump();

    await tester.tap(find.text('Simpan aktivitas hari ini'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(kpi.savedAssignmentId, 'n1');
    expect(kpi.savedItems, ['produksi kopken', 'contoh']);
    expect(kpi.savedDate, isNotNull);
  });
}
