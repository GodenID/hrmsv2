import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:hrms_app/core/app_scope.dart';
import 'package:hrms_app/data/auth_repository.dart';
import 'package:hrms_app/data/employee_repository.dart';
import 'package:hrms_app/data/leave_repository.dart';
import 'package:hrms_app/data/overtime_repository.dart';
import 'package:hrms_app/features/leave/collective_leave_page.dart';
import 'package:hrms_app/features/leave/leave_page.dart';

class _FakeLeave implements LeaveRepository {
  final _changes = ValueNotifier<int>(0);

  @override
  Listenable get changes => _changes;

  @override
  Future<LeaveBalance> fetchBalance(AuthUser user) async => LeaveBalance(
        year: 2026,
        quota: 10,
        used: 0,
        pending: 0,
        baseQuota: 12,
        adjustments: [
          LeaveQuotaAdjustment(
            id: 'a1',
            days: -2,
            note: 'Cuti bersama Natal',
            createdBy: 'goden',
            createdAt: DateTime(2026, 12, 26),
          ),
        ],
      );

  @override
  Future<List<LeaveRequest>> fetchRequests(AuthUser user, {String? username}) async => const [];

  @override
  Future<List<LeaveQuotaBatch>> fetchQuotaBatches(AuthUser actor) async => const [];

  @override
  Future<List<LeaveQuotaSummary>> fetchQuotas(AuthUser actor, {int? year}) async => const [
        LeaveQuotaSummary(
          username: 'rani',
          fullName: 'Rani Kusuma',
          division: 'bd',
          divisionLabel: 'Business Development',
          baseQuota: 12,
          adjustment: -2,
          quota: 10,
          used: 0,
          pending: 0,
          remaining: 10,
          available: 10,
        ),
      ];

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _FakeEmployees implements EmployeeRepository {
  @override
  Future<List<EmployeeAccount>> fetchEmployees(AuthUser actor) async => [
        EmployeeAccount(
          username: 'rani',
          fullName: 'Rani Kusuma',
          role: UserRole.staff,
          employeeId: 'E-001',
          position: 'Staf',
          division: const Division(code: 'bd', label: 'Business Development'),
          employmentStatus: EmploymentStatus.permanent,
          joinDate: DateTime(2024, 1, 1),
          email: 'rani@example.com',
          phone: '08123',
          nikMasked: '••••',
          active: true,
          canEdit: true,
          canChangeRole: true,
          canChangeStatus: true,
          canResetPassword: true,
        ),
      ];

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _FakeOvertime implements OvertimeRepository {
  final _changes = ValueNotifier<int>(0);

  @override
  Listenable get changes => _changes;

  @override
  Future<List<OvertimeRequest>> fetchRequests(AuthUser user, {String? username}) async => const [];

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

void main() {
  testWidgets(
      'Halaman pengajuan menampilkan kuota 12 dipotong 2 jadi 10 dan catatan admin',
      (tester) async {
    tester.view.physicalSize = const Size(1200, 1800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final base = AppDependencies.api(baseUrl: 'http://localhost:1');
    final deps = AppDependencies(
      auth: base.auth,
      attendance: base.attendance,
      announcements: base.announcements,
      leave: _FakeLeave(),
      overtime: _FakeOvertime(),
      events: base.events,
      profile: base.profile,
      employees: base.employees,
      master: base.master,
      notifications: base.notifications,
      warnings: base.warnings,
      jobDesks: base.jobDesks,
      kpi: base.kpi,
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
            child: const LeavePage(),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(
      find.textContaining('Kuota 12 hari − 2 hari dipotong admin = 10 hari'),
      findsOneWidget,
    );
    expect(find.text('Cuti bersama Natal'), findsOneWidget);
  });

  testWidgets('Potong kuota massal mewajibkan catatan', (tester) async {
    tester.view.physicalSize = const Size(1200, 1800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final base = AppDependencies.api(baseUrl: 'http://localhost:1');
    final deps = AppDependencies(
      auth: base.auth,
      attendance: base.attendance,
      announcements: base.announcements,
      leave: _FakeLeave(),
      overtime: _FakeOvertime(),
      events: base.events,
      profile: base.profile,
      employees: _FakeEmployees(),
      master: base.master,
      notifications: base.notifications,
      warnings: base.warnings,
      jobDesks: base.jobDesks,
      kpi: base.kpi,
      loans: base.loans,
      updater: base.updater,
      sessionStorage: base.sessionStorage,
      platform: base.platform,
    );
    const admin = AuthUser(
      username: 'goden',
      fullName: 'Goden Admin',
      role: UserRole.superadmin,
    );
    await tester.pumpWidget(
      AppScope(
        dependencies: deps,
        child: MaterialApp(
          home: SessionScope(
            session: AuthSession(token: 't', user: admin),
            child: const CollectiveLeavePage(),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    await tester.tap(find.text('Potong kuota'));
    await tester.pump();

    // Sisa kuota tiap karyawan tampil di daftar + pratinjau setelah dipotong.
    expect(find.text('Sisa 10/10'), findsOneWidget);
    expect(find.text('→ 8 hari'), findsOneWidget);

    await tester.tap(find.text('Potong kuota cuti'));
    await tester.pump();

    expect(find.text('Catatan wajib diisi minimal 5 karakter.'), findsOneWidget);
  });
}
