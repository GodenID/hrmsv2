import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:hrms_app/core/app_scope.dart';
import 'package:hrms_app/core/app_update.dart';
import 'package:hrms_app/core/session_storage.dart';
import 'package:hrms_app/data/announcement_repository.dart';
import 'package:hrms_app/data/attendance_repository.dart';
import 'package:hrms_app/data/auth_repository.dart';
import 'package:hrms_app/data/employee_repository.dart';
import 'package:hrms_app/data/event_repository.dart';
import 'package:hrms_app/data/job_desk_repository.dart';
import 'package:hrms_app/data/kpi_repository.dart';
import 'package:hrms_app/data/leave_repository.dart';
import 'package:hrms_app/data/loan_repository.dart';
import 'package:hrms_app/data/master_data.dart';
import 'package:hrms_app/data/notification_repository.dart';
import 'package:hrms_app/data/overtime_repository.dart';
import 'package:hrms_app/data/profile_repository.dart';
import 'package:hrms_app/data/warning_repository.dart';
import 'package:hrms_app/features/kpi/kpi_dialogs.dart';

class _Stub implements AuthRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _StubAttendance implements AttendanceRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _StubAnnouncement implements AnnouncementRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _StubLeave implements LeaveRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _StubOvertime implements OvertimeRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _StubEvent implements EventRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _StubProfile implements ProfileRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _StubEmployee implements EmployeeRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _StubMaster implements MasterDataRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _StubNotification implements NotificationRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _StubWarning implements WarningRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _StubJobDesk implements JobDeskRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _StubLoan implements LoanRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _FakeKpi implements KpiRepository {
  String? createdUsername;
  String? createdTitle;
  String? createdKind;
  String? createdEntityId;
  int createCount = 0;

  @override
  Future<List<KpiCompany>> fetchCompanies(AuthUser user) async => const [
        KpiCompany(id: 'c-prasasti', name: 'Prasasti Selaras', active: true),
        KpiCompany(id: 'c-mutiari', name: 'Mutiari Garden', active: true),
        KpiCompany(id: 'c-wood', name: 'Wood and Steel', active: true),
      ];

  @override
  Future<KpiAssignment> createAssignment({
    required AuthUser actor,
    required String username,
    required String title,
    required String kind,
    double? dailyTarget,
    String? entityId,
  }) async {
    createCount++;
    createdUsername = username;
    createdTitle = title;
    createdKind = kind;
    createdEntityId = entityId;
    return KpiAssignment(
      id: 'kpi-$createCount',
      username: username,
      fullName: 'Budi',
      title: title,
      kind: kind,
      dailyTarget: dailyTarget,
      entityId: entityId,
      entityName: entityId == 'c-prasasti' ? 'Prasasti Selaras' : null,
      createdBy: actor.username,
      createdAt: DateTime(2026, 12, 26),
      entries: const [],
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

void main() {
  testWidgets(
      'Dialog tambah indikator KPI tidak butuh SessionScope di bawah root navigator',
      (tester) async {
    tester.view.physicalSize = const Size(1000, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final kpi = _FakeKpi();
    final deps = AppDependencies(
      auth: _Stub(),
      attendance: _StubAttendance(),
      announcements: _StubAnnouncement(),
      leave: _StubLeave(),
      overtime: _StubOvertime(),
      events: _StubEvent(),
      profile: _StubProfile(),
      employees: _StubEmployee(),
      master: _StubMaster(),
      notifications: _StubNotification(),
      warnings: _StubWarning(),
      jobDesks: _StubJobDesk(),
      kpi: kpi,
      loans: _StubLoan(),
      updater: AppUpdater(baseUrl: 'http://localhost:8080'),
      sessionStorage: MemorySessionStorage('token'),
    );
    const user = AuthUser(
      username: 'goden',
      fullName: 'Admin',
      role: UserRole.superadmin,
    );
    final target = EmployeeAccount(
      username: 'budi',
      fullName: 'Budi',
      role: UserRole.staff,
      employeeId: 'E001',
      position: 'Staf',
      division: const Division(code: 'bd', label: 'Business Development'),
      employmentStatus: EmploymentStatus.permanent,
      joinDate: DateTime(2024, 1, 1),
      email: 'budi@example.com',
      phone: '08123',
      nikMasked: '••••••••••••••••',
      active: true,
      canEdit: true,
      canChangeRole: true,
      canChangeStatus: true,
      canResetPassword: true,
    );

    await tester.pumpWidget(
      AppScope(
        dependencies: deps,
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () => showCreateAssignmentDialog(
                    context: context,
                    target: target,
                    user: user,
                    month: '2026-12',
                  ),
                  child: const Text('Buka'),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Buka'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.widgetWithText(TextField, 'Nama indikator'),
      'Closing penjualan',
    );
    // Pilih dua perusahaan sekaligus: Mutiari Garden + Prasasti Selaras.
    await tester.tap(find.widgetWithText(FilterChip, 'Mutiari Garden'));
    await tester.pump();
    await tester.tap(find.widgetWithText(FilterChip, 'Prasasti Selaras'));
    await tester.pump();
    await tester.tap(find.text('Simpan'));
    await tester.pumpAndSettle();

    expect(kpi.createCount, 2);
    expect(kpi.createdUsername, 'budi');
    expect(kpi.createdTitle, 'Closing penjualan');
    expect(kpi.createdKind, 'project');
    expect(kpi.createdEntityId, 'c-prasasti');
    expect(find.text('Tambah Indikator KPI'), findsNothing);
  });
}
