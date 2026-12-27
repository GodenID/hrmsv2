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
import 'package:hrms_app/features/employees/employee_id_bulk_page.dart';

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

class _StubKpi implements KpiRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

EmployeeAccount _account({
  required String username,
  required String fullName,
  required String employeeId,
  required UserRole role,
}) {
  return EmployeeAccount(
    username: username,
    fullName: fullName,
    role: role,
    employeeId: employeeId,
    position: 'Staf',
    division: const Division(code: 'bd', label: 'Business Development'),
    employmentStatus: EmploymentStatus.permanent,
    joinDate: DateTime(2024, 1, 1),
    email: '$username@example.com',
    phone: '081234567890',
    nikMasked: '•••• •••• •••• ••••',
    active: true,
    canEdit: true,
    canChangeRole: true,
    canChangeStatus: true,
    canResetPassword: true,
  );
}

class _FakeEmployee implements EmployeeRepository {
  Map<String, String>? saved;
  final List<EmployeeAccount> employees = [
    _account(
      username: 'budi',
      fullName: 'Budi Santoso',
      employeeId: 'PG-0001',
      role: UserRole.staff,
    ),
    _account(
      username: 'goden',
      fullName: 'Goden',
      employeeId: 'PG-0002',
      role: UserRole.superadmin,
    ),
  ];

  @override
  Future<List<EmployeeAccount>> fetchEmployees(AuthUser actor) async =>
      employees;

  @override
  Future<int> bulkUpdateEmployeeIds(
    AuthUser actor, {
    required Map<String, String> items,
  }) async {
    saved = items;
    return items.length;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

void main() {
  testWidgets(
    'Super Admin tempel daftar username, nomor induk lalu simpan',
    (tester) async {
      tester.view.physicalSize = const Size(1000, 2000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final employees = _FakeEmployee();
      final deps = AppDependencies(
        auth: _Stub(),
        attendance: _StubAttendance(),
        announcements: _StubAnnouncement(),
        leave: _StubLeave(),
        overtime: _StubOvertime(),
        events: _StubEvent(),
        profile: _StubProfile(),
        employees: employees,
        master: _StubMaster(),
        notifications: _StubNotification(),
        warnings: _StubWarning(),
        jobDesks: _StubJobDesk(),
        kpi: _StubKpi(),
        loans: _StubLoan(),
        updater: AppUpdater(baseUrl: 'http://localhost:8080'),
        sessionStorage: MemorySessionStorage('token'),
      );
      const session = AuthSession(
        token: 'token',
        user: AuthUser(
          username: 'goden',
          fullName: 'Goden',
          role: UserRole.superadmin,
        ),
      );

      await tester.pumpWidget(
        AppScope(
          dependencies: deps,
          child: MaterialApp(
            home: const SessionScope(
              session: session,
              child: EmployeeIdBulkPage(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Edit Nomor Induk Karyawan'), findsWidgets);
      await tester.enterText(
        find.byType(TextField).first,
        'budi, PG-0201\ngoden, PG-0002',
      );
      await tester.tap(find.text('Periksa data'));
      await tester.pumpAndSettle();

      expect(find.text('PRATINJAU (2 BARIS)'), findsOneWidget);
      expect(find.text('PG-0001 → PG-0201'), findsOneWidget);
      expect(find.text('tidak berubah'), findsOneWidget);

      await tester.tap(find.text('Simpan 2 baris'));
      await tester.pumpAndSettle();

      expect(employees.saved, {'budi': 'PG-0201', 'goden': 'PG-0002'});
      expect(
        find.text('2 Nomor Induk Karyawan diperbarui.'),
        findsOneWidget,
      );
    },
  );
}
