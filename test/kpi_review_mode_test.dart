import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:hrms_app/core/app_scope.dart';
import 'package:hrms_app/data/auth_repository.dart';
import 'package:hrms_app/data/employee_repository.dart';
import 'package:hrms_app/data/kpi_repository.dart';
import 'package:hrms_app/features/kpi/job_desk_page.dart';

final _now = DateTime.now();

KpiEntry _e({
  required String id,
  required String aid,
  String projectName = '',
  int amount = 0,
  String note = '',
  DateTime? entryDate,
  double? target,
  double? actual,
  bool done = false,
}) =>
    KpiEntry(
      id: id,
      assignmentId: aid,
      periodMonth: '${_now.year}-${_now.month.toString().padLeft(2, '0')}',
      projectName: projectName,
      amount: amount,
      clientName: '',
      note: note,
      percentValue: null,
      entryDate: entryDate,
      targetValue: target,
      actualValue: actual,
      isDone: done,
      createdBy: 'rani',
      createdAt: entryDate ?? _now,
    );

KpiMonthData _sample() => KpiMonthData(
      month: '${_now.year}-${_now.month.toString().padLeft(2, '0')}',
      assignments: [
        KpiAssignment(
          id: 'a1',
          username: 'rani',
          fullName: 'Rani Kusuma',
          title: 'Follow up client',
          kind: 'daily_task',
          dailyTarget: 5,
          entityId: 'c1',
          entityName: 'Prasasti Selaras',
          createdBy: 'goden',
          createdAt: DateTime(_now.year, _now.month, 1),
          entries: [
            _e(id: 'e1', aid: 'a1', entryDate: _now, target: 5, actual: 3),
          ],
        ),
        KpiAssignment(
          id: 'a2',
          username: 'rani',
          fullName: 'Rani Kusuma',
          title: 'Closing penjualan',
          kind: 'project',
          entityId: 'c1',
          entityName: 'Prasasti Selaras',
          createdBy: 'goden',
          createdAt: DateTime(_now.year, _now.month, 1),
          entries: [
            _e(id: 'e2', aid: 'a2', projectName: 'PT Sinar Mas', amount: 45000000),
          ],
        ),
        KpiAssignment(
          id: 'n1',
          username: 'rani',
          fullName: 'Rani Kusuma',
          title: 'Aktivitas lainnya',
          kind: 'note',
          createdBy: 'goden',
          createdAt: DateTime(_now.year, _now.month, 1),
          entries: [
            _e(id: 'e3', aid: 'n1', note: 'produksi kopken', entryDate: _now),
          ],
        ),
      ],
    );

class _FakeKpi implements KpiRepository {
  @override
  Future<KpiMonthData> fetchMine(AuthUser user, {required String month}) async =>
      _sample();

  @override
  Future<KpiMonthData> fetchForUser(
    AuthUser actor, {
    required String username,
    required String month,
  }) async =>
      _sample();

  @override
  Future<List<KpiHoliday>> fetchHolidays(AuthUser user, {int? year}) async =>
      const [];

  @override
  Future<KpiDailyCompliance> fetchDailyStatus(
    AuthUser actor, {
    required String date,
  }) async =>
      const KpiDailyCompliance(date: '', items: []);

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

EmployeeAccount _emp(String username, String fullName, UserRole role) =>
    EmployeeAccount(
      username: username,
      fullName: fullName,
      role: role,
      employeeId: 'E-001',
      position: 'Staf',
      division: const Division(code: 'bd', label: 'Business Development'),
      employmentStatus: EmploymentStatus.permanent,
      joinDate: DateTime(2024, 1, 1),
      email: '$username@example.com',
      phone: '08123',
      nikMasked: '••••',
      active: true,
      canEdit: true,
      canChangeRole: true,
      canChangeStatus: true,
      canResetPassword: true,
    );

class _FakeEmployees implements EmployeeRepository {
  @override
  Future<List<EmployeeAccount>> fetchEmployees(AuthUser actor) async => [
        _emp('rani', 'Rani Kusuma', UserRole.staff),
        _emp('mgr', 'Manager Satu', UserRole.manager),
        _emp('goden', 'Goden Admin', UserRole.superadmin),
      ];

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

Future<void> _pump(WidgetTester tester, AuthUser user) async {
  tester.view.physicalSize = const Size(1200, 2400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  final base = AppDependencies.api(baseUrl: 'http://localhost:1');
  final deps = AppDependencies(
    auth: base.auth,
    attendance: base.attendance,
    announcements: base.announcements,
    leave: base.leave,
    overtime: base.overtime,
    events: base.events,
    profile: base.profile,
    employees: _FakeEmployees(),
    master: base.master,
    notifications: base.notifications,
    warnings: base.warnings,
    jobDesks: base.jobDesks,
    kpi: _FakeKpi(),
    loans: base.loans,
    updater: base.updater,
    sessionStorage: base.sessionStorage,
    platform: base.platform,
  );
  await tester.pumpWidget(
    AppScope(
      dependencies: deps,
      child: MaterialApp(
        home: SessionScope(
          session: AuthSession(token: 't', user: user),
          child: const JobDeskPage(initialUsername: 'rani'),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  testWidgets('Manager melihat KPI karyawan lain dalam mode review (hanya lihat)',
      (tester) async {
    await _pump(
      tester,
      const AuthUser(
        username: 'mgr',
        fullName: 'Manager Satu',
        role: UserRole.manager,
      ),
    );

    expect(
      find.text(
        'Mode review · Anda hanya dapat melihat KPI Rani Kusuma. '
        'Hanya pemilik KPI atau Super Admin yang dapat mengisi/mengubah.',
      ),
      findsOneWidget,
    );
    expect(find.text('Simpan OKR hari ini'), findsNothing);
    expect(find.text('Tambah'), findsNothing);
    expect(find.byType(TextField), findsNothing);

    // Tab KPI: tidak ada tombol tambah closing, ada teks mode review.
    await tester.tap(find.textContaining('KPI (1)'));
    await tester.pump();
    expect(find.text('Tambah closing'), findsNothing);
    expect(find.text('Mode review — hanya dapat dilihat'), findsOneWidget);

    // Tab Aktivitas Lainnya: daftar hari ini read-only.
    await tester.tap(find.textContaining('Aktivitas Lainnya (1)'));
    await tester.pump();
    expect(find.text('produksi kopken'), findsOneWidget);
    expect(find.text('Simpan aktivitas hari ini'), findsNothing);
  });

  testWidgets('BOD juga hanya bisa melihat KPI karyawan lain', (tester) async {
    await _pump(
      tester,
      const AuthUser(
        username: 'bod',
        fullName: 'BOD Satu',
        role: UserRole.bod,
      ),
    );
    expect(
      find.textContaining('Mode review · Anda hanya dapat melihat KPI Rani Kusuma.'),
      findsOneWidget,
    );
    expect(find.text('Simpan OKR hari ini'), findsNothing);
  });

  testWidgets('Super Admin tetap bisa mengisi KPI karyawan lain', (tester) async {
    await _pump(
      tester,
      const AuthUser(
        username: 'goden',
        fullName: 'Goden Admin',
        role: UserRole.superadmin,
      ),
    );
    expect(find.textContaining('Mode review'), findsNothing);
    expect(find.text('Simpan OKR hari ini'), findsOneWidget);
  });

  testWidgets('Pemilik KPI tetap bisa mengisi KPI sendiri', (tester) async {
    await _pump(
      tester,
      const AuthUser(
        username: 'rani',
        fullName: 'Rani Kusuma',
        role: UserRole.staff,
      ),
    );
    expect(find.textContaining('Mode review'), findsNothing);
    expect(find.text('Simpan OKR hari ini'), findsOneWidget);
  });
}
