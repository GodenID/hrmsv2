import 'package:flutter_test/flutter_test.dart';

import 'package:hrms_app/data/attendance_repository.dart';
import 'package:hrms_app/data/auth_repository.dart';
import 'package:hrms_app/data/employee_repository.dart';
import 'package:hrms_app/data/event_repository.dart';
import 'package:hrms_app/data/kpi_repository.dart';
import 'package:hrms_app/data/leave_repository.dart';
import 'package:hrms_app/data/loan_repository.dart';
import 'package:hrms_app/features/reports/report_workbook.dart';

/// Builder laporan: baris per sheet + berkas .xlsx valid.
void main() {
  EmployeeAccount employee({
    required String username,
    required String fullName,
  }) {
    return EmployeeAccount(
      username: username,
      fullName: fullName,
      role: UserRole.staff,
      employeeId: 'PG-0001',
      position: 'Staf',
      division: const Division(
        code: 'produksiPrasasti',
        label: 'Produksi Prasasti',
      ),
      employmentStatus: EmploymentStatus.permanent,
      joinDate: DateTime(2024, 1, 2),
      email: '$username@prasasti.example',
      phone: '081200000001',
      nikMasked: '3201 •••• •••• 0001',
      active: true,
      canEdit: true,
      canChangeRole: true,
      canChangeStatus: true,
      canResetPassword: true,
    );
  }

  group('summarySheet', () {
    test('baris ringkasan berurutan', () {
      final sheet = summarySheet(
        periodLabel: '26 Sep – 25 Okt 2026',
        generatedAt: DateTime(2026, 10, 9, 8),
        generatedBy: 'Andi Pratama',
        activeEmployees: 7,
        totalEmployees: 8,
        events: 5,
        pendingRequests: 3,
        approvedRequests: 10,
        rejectedRequests: 1,
      );
      expect(sheet.title, 'Ringkasan');
      expect(sheet.header, ['Keterangan', 'Nilai']);
      expect(sheet.rows[0], ['Perusahaan', 'Prasasti Group']);
      expect(sheet.rows[4], ['Karyawan aktif', 7]);
    });
  });

  group('attendanceSheet', () {
    test('satu baris per karyawan per tanggal + akhir pekan libur', () {
      final start = DateTime(2026, 9, 26); // Sabtu
      final end = DateTime(2026, 9, 28); // Senin
      final sheet = attendanceSheet(
        employees: [employee(username: 'budi', fullName: 'Budi')],
        daysByUsername: {
          'budi': [
            AttendanceDay(
              date: DateTime(2026, 9, 28),
              status: AttendanceDayStatus.onTime,
              clockIn: DateTime(2026, 9, 28, 8, 5),
              clockOut: DateTime(2026, 9, 28, 17, 5),
            ),
          ],
        },
        overtimeByUser: const {},
        start: start,
        end: end,
      );
      expect(sheet.rows, hasLength(3));
      // 26–27 Sep 2026 = Sabtu–Minggu → Libur.
      expect(sheet.rows[0][0], '26 Sep 2026');
      expect(sheet.rows[0][5], 'Libur');
      expect(sheet.rows[2][5], 'Tepat waktu');
      expect(sheet.rows[2][6], '08:05');
      expect(sheet.rows[2][11], '—');
      expect(sheet.highlightRows, isEmpty);
    });

    test('lembur tampil biru dengan jamnya', () {
      final sheet = attendanceSheet(
        employees: [employee(username: 'budi', fullName: 'Budi')],
        daysByUsername: {
          'budi': [
            AttendanceDay(
              date: DateTime(2026, 9, 28),
              status: AttendanceDayStatus.onTime,
              clockIn: DateTime(2026, 9, 28, 8, 5),
              clockOut: DateTime(2026, 9, 28, 17, 5),
            ),
          ],
        },
        overtimeByUser: {
          'budi': [
            OvertimeRequest(
              id: 'OT-1',
              date: DateTime(2026, 9, 28),
              start: DateTime(2026, 9, 28, 18),
              end: DateTime(2026, 9, 28, 21),
              reason: 'Laporan.',
              status: RequestStatus.approved,
              submittedAt: DateTime(2026, 9, 28, 21, 30),
            ),
          ],
        },
        start: DateTime(2026, 9, 28),
        end: DateTime(2026, 9, 28),
      );
      expect(sheet.rows.single[11], 'Ya');
      expect(sheet.rows.single[12], '—'); // Lembur pagi
      expect(sheet.rows.single[13], '—'); // Lembur malam
      expect(sheet.rows.single[14], '—'); // Lembur minggu
      expect(sheet.rows.single[15], '18:00 – 21:00'); // Lembur reguler
      expect(sheet.rows.single[16], '3 jam');
      expect(sheet.highlightRows, {0});
    });

    test('lembur pagi dan malam produksi mutiari dipecah ke kolom sendiri', () {
      final day = DateTime(2026, 9, 28);
      final sheet = attendanceSheet(
        employees: [employee(username: 'bagas', fullName: 'Bagas')],
        daysByUsername: {
          'bagas': [
            AttendanceDay(date: day, status: AttendanceDayStatus.onTime),
          ],
        },
        overtimeByUser: {
          'bagas': [
            OvertimeRequest(
              id: 'OT-AM',
              date: day,
              start: DateTime(2026, 9, 28, 3),
              end: DateTime(2026, 9, 28, 5),
              reason: 'Lembur pagi.',
              status: RequestStatus.approved,
              submittedAt: DateTime(2026, 9, 28, 6),
              slot: OvertimeSlot.morning,
            ),
            OvertimeRequest(
              id: 'OT-PM',
              date: day,
              start: DateTime(2026, 9, 28, 20),
              end: DateTime(2026, 9, 28, 22),
              reason: 'Lembur malam.',
              status: RequestStatus.approved,
              submittedAt: DateTime(2026, 9, 28, 23),
              slot: OvertimeSlot.evening,
            ),
          ],
        },
        start: day,
        end: day,
      );
      expect(
        sheet.header,
        containsAll([
          'Lembur pagi',
          'Lembur malam',
          'Lembur minggu',
          'Lembur reguler',
          'Durasi lembur',
        ]),
      );
      expect(sheet.header, isNot(contains('Jam lembur')));
      expect(sheet.rows.single[12], '03:00 – 05:00');
      expect(sheet.rows.single[13], '20:00 – 22:00');
      expect(sheet.rows.single[14], '—');
      expect(sheet.rows.single[15], '—');
      expect(sheet.rows.single[16], '4 jam');
      expect(sheet.highlightRows, {0});
    });

    test('warna cell Kehadiran: telat oranye, cuti biru, sakit pink', () {
      final day = DateTime(2026, 9, 28);
      final sheet = attendanceSheet(
        employees: [
          employee(username: 'a', fullName: 'A'),
          employee(username: 'b', fullName: 'B'),
          employee(username: 'c', fullName: 'C'),
        ],
        daysByUsername: {
          'a': [
            AttendanceDay(date: day, status: AttendanceDayStatus.late),
          ],
          'b': [
            AttendanceDay(
              date: day,
              status: AttendanceDayStatus.leave,
              leave: LeaveRequest(
                id: 'LV-A',
                type: LeaveType.annual,
                start: day,
                end: day,
                workingDays: 1,
                reason: 'Cuti.',
                status: RequestStatus.approved,
                submittedAt: day,
              ),
            ),
          ],
          'c': [
            AttendanceDay(
              date: day,
              status: AttendanceDayStatus.leave,
              leave: LeaveRequest(
                id: 'LV-S',
                type: LeaveType.sick,
                start: day,
                end: day,
                workingDays: 1,
                reason: 'Sakit.',
                status: RequestStatus.approved,
                submittedAt: day,
              ),
            ),
          ],
        },
        overtimeByUser: const {},
        start: day,
        end: day,
      );
      expect(sheet.statusCellColors, {
        0: '#F8CBAD',
        1: '#D6E4FD',
        2: '#FCDCEA',
      });
    });

    test('koreksi absensi disetujui masuk sheet Absensi (alasan & catatan)', () {
      final day = DateTime(2026, 9, 28);
      final sheet = attendanceSheet(
        employees: [employee(username: 'budi', fullName: 'Budi')],
        daysByUsername: {
          'budi': [
            AttendanceDay(
              date: day,
              status: AttendanceDayStatus.onTime,
              clockIn: DateTime(2026, 9, 28, 8, 5),
              clockOut: DateTime(2026, 9, 28, 17, 5),
              approvedCorrection: AttendanceCorrection(
                id: 'COR-1',
                date: day,
                clockIn: DateTime(2026, 9, 28, 8, 5),
                clockOut: DateTime(2026, 9, 28, 17, 5),
                reason: 'Lupa clock in',
                status: RequestStatus.approved,
                submittedAt: day,
                reviewedBy: 'goden',
                reviewerNote: 'Sudah dicek',
              ),
            ),
          ],
        },
        overtimeByUser: const {},
        start: day,
        end: day,
      );
      final row = sheet.rows.single;
      expect(row[17], 'Koreksi absensi');
      expect(row[18], 'Lupa clock in');
      expect(row[19], 'Sudah dicek');
    });

    test('luar area disetujui masuk sheet Absensi; yang ditolak tidak', () {
      final day = DateTime(2026, 9, 28);
      final approved = OutOfAreaRequest(
        id: 'OOA-1',
        date: day,
        kind: OutOfAreaKind.clockIn,
        requestedAt: DateTime(2026, 9, 28, 8),
        latitude: -6.2,
        longitude: 106.8,
        nearestLocationName: 'Kantor Pusat',
        distanceMeters: 420,
        reason: 'Kunjungan client',
        status: RequestStatus.approved,
        submittedAt: day,
        reviewedBy: 'goden',
        reviewerNote: 'Oke',
      );
      final rejected = OutOfAreaRequest(
        id: 'OOA-2',
        date: day,
        kind: OutOfAreaKind.clockOut,
        requestedAt: DateTime(2026, 9, 28, 17),
        latitude: -6.2,
        longitude: 106.8,
        nearestLocationName: 'Kantor Pusat',
        distanceMeters: 500,
        reason: 'Pulang cepat',
        status: RequestStatus.rejected,
        submittedAt: day,
        reviewerNote: 'Tidak sesuai',
      );
      final sheet = attendanceSheet(
        employees: [employee(username: 'budi', fullName: 'Budi')],
        daysByUsername: {
          'budi': [
            AttendanceDay(
              date: day,
              status: AttendanceDayStatus.onTime,
              clockIn: DateTime(2026, 9, 28, 8),
              clockOut: DateTime(2026, 9, 28, 17, 30),
              approvedOutOfAreas: [approved],
              outOfArea: rejected,
            ),
          ],
        },
        overtimeByUser: const {},
        start: day,
        end: day,
      );
      final row = sheet.rows.single;
      expect(row[6], '08:00');
      expect(row[17], 'Luar area (Clock in)');
      expect(row[18], 'Kunjungan client');
      expect(row[19], 'Oke');
    });

    test('koreksi belum disetujui tidak masuk sheet Absensi', () {
      final day = DateTime(2026, 9, 28);
      final sheet = attendanceSheet(
        employees: [employee(username: 'budi', fullName: 'Budi')],
        daysByUsername: {
          'budi': [
            AttendanceDay(
              date: day,
              status: AttendanceDayStatus.onTime,
              clockIn: DateTime(2026, 9, 28, 8, 5),
              clockOut: DateTime(2026, 9, 28, 17, 5),
              correction: AttendanceCorrection(
                id: 'COR-2',
                date: day,
                clockIn: DateTime(2026, 9, 28, 8),
                clockOut: DateTime(2026, 9, 28, 17),
                reason: 'Koreksi masih menunggu',
                status: RequestStatus.pending,
                submittedAt: day,
              ),
            ),
          ],
        },
        overtimeByUser: const {},
        start: day,
        end: day,
      );
      final row = sheet.rows.single;
      expect(row[17], '—');
      expect(row[18], '—');
      expect(row[19], '—');
    });
  });

  group('recap sheets', () {
    test('rekap karyawan menjawab hadir, cuti, lembur, % hadir', () {
      final staff = employee(username: 'budi', fullName: 'Budi');
      final sheet = employeeRecapSheet(
        employees: [staff],
        daysByUsername: {
          'budi': [
            AttendanceDay(
              date: DateTime(2026, 10, 5), // Senin
              status: AttendanceDayStatus.onTime,
              clockIn: DateTime(2026, 10, 5, 8),
              clockOut: DateTime(2026, 10, 5, 17),
            ),
          ],
        },
        leaveByUser: const {},
        overtimeByUser: {
          'budi': [
            OvertimeRequest(
              id: 'OT-1',
              date: DateTime(2026, 10, 5),
              start: DateTime(2026, 10, 5, 18),
              end: DateTime(2026, 10, 5, 20, 30),
              reason: 'Laporan.',
              status: RequestStatus.approved,
              submittedAt: DateTime(2026, 10, 5, 21),
            ),
          ],
        },
        start: DateTime(2026, 10, 5),
        end: DateTime(2026, 10, 6),
      );
      final row = sheet.rows.single;
      expect(row[0], 'Budi');
      expect(row[3], 1); // Hadir
      expect(row[5], 0); // Cuti
      expect(row[8], '2 jam 30 menit'); // Lembur
      expect(row[9], '50%'); // 1 dari 2 hari kerja
    });

    test('rekap event memuat daftar crew', () {
      final sheet = eventRecapSheet([
        EventItem(
          id: 'EV-1',
          name: 'Acara Tes',
          company: 'PT Tes',
          category: const EventCategory(id: 'EC-1', name: 'Workshop'),
          startDate: DateTime(2026, 10, 15),
          endDate: DateTime(2026, 10, 15),
          location: 'Hall Tes',
          size: EventSize.small,
          createdBy: 'Siti',
          crew: [
            CrewMember(
              username: 'budi',
              fullName: 'Budi Santoso',
              role: CrewRole.crew,
              note: '',
              joinedAt: DateTime(2026, 9, 1),
            ),
          ],
        ),
      ]);
      expect(sheet.rows.single[8], 1);
      expect(sheet.rows.single[9], contains('Budi Santoso'));
    });
  });

  group('employeeSheet & eventSheet', () {
    test('kolom dan baris sesuai model', () {
      final sheet = employeeSheet([
        employee(username: 'budi', fullName: 'Budi Santoso'),
      ]);
      expect(sheet.header.first, 'Nama');
      expect(sheet.rows.single[0], 'Budi Santoso');
      expect(sheet.rows.single[5], contains('Tidak Tertentu'));

      final events = eventSheet([
        EventItem(
          id: 'EV-1',
          name: 'Acara Tes',
          company: 'PT Tes',
          category: const EventCategory(id: 'EC-1', name: 'Workshop'),
          entity: const EventEntity(id: 'EN-1', name: 'PT Prasasti Group'),
          startDate: DateTime(2026, 10, 15),
          endDate: DateTime(2026, 10, 16),
          location: 'Hall Tes',
          size: EventSize.medium,
          createdBy: 'Siti',
          crew: const [],
          poValue: 180000000,
        ),
      ]);
      expect(events.header, contains('Entity'));
      expect(events.rows.single[1], 'PT Tes');
      expect(events.rows.single[2], 'PT Prasasti Group');
      expect(events.rows.single[4], '15–16 Okt 2026');
    });
  });

  group('request sheets', () {
    test('cuti dan lembur memuat nama pemohon', () {
      const directory = <String, EmployeeAccount>{};
      final leaves = leaveSheet(directory, {
        'budi.santoso': [
          LeaveRequest(
            id: 'LV-1',
            type: LeaveType.annual,
            start: DateTime(2026, 10, 26),
            end: DateTime(2026, 10, 27),
            workingDays: 2,
            reason: 'Liburan keluarga.',
            status: RequestStatus.pending,
            submittedAt: DateTime(2026, 10, 6, 14),
          ),
        ],
      });
      // Tanpa direktori: tampil username apa adanya.
      expect(leaves.rows.single[0], 'budi.santoso');
      expect(leaves.rows.single[2], 'Cuti tahunan');

      final overtimes = overtimeSheet(directory, {
        'budi.santoso': [
          OvertimeRequest(
            id: 'OT-1',
            date: DateTime(2026, 10, 8),
            start: DateTime(2026, 10, 8, 18),
            end: DateTime(2026, 10, 8, 21),
            reason: 'Laporan akhir bulan.',
            status: RequestStatus.approved,
            submittedAt: DateTime(2026, 10, 8, 21, 30),
          ),
        ],
      });
      expect(overtimes.rows.single[4], '3 jam');

      // Sheet Koreksi & Luar Area dihapus: yang disetujui sudah masuk
      // sheet Absensi (jamnya), sisanya ada di sheet Cuti/Lembur.
    });
  });

  group('filter periode buku', () {
    final start = DateTime(2026, 9, 26);
    final end = DateTime(2026, 10, 25);

    EventItem event(String name, DateTime s, DateTime e) => EventItem(
      id: name,
      name: name,
      company: 'PT Tes',
      category: const EventCategory(id: 'EC-1', name: 'Workshop'),
      startDate: s,
      endDate: e,
      location: 'Hall',
      size: EventSize.small,
      createdBy: 'Siti',
      crew: const [],
    );

    test('event di dalam & bersinggungan ikut, di luar tidak', () {
      final sheet = eventSheet(
        [
          event('Dalam', DateTime(2026, 10, 1), DateTime(2026, 10, 2)),
          event('Nyebrang', DateTime(2026, 10, 24), DateTime(2026, 11, 5)),
          event('Luar', DateTime(2026, 8, 1), DateTime(2026, 8, 2)),
        ],
        start: start,
        end: end,
      );
      expect(
        sheet.rows.map((r) => r[0]).toList(),
        ['Dalam', 'Nyebrang'],
      );
    });

    test('cuti di luar periode tersaring', () {
      final sheet = leaveSheet(const {}, {
        'budi': [
          LeaveRequest(
            id: 'LV-1',
            type: LeaveType.annual,
            start: DateTime(2026, 10, 26),
            end: DateTime(2026, 10, 27),
            workingDays: 2,
            reason: 'Liburan.',
            status: RequestStatus.pending,
            submittedAt: DateTime(2026, 10, 6),
          ),
          LeaveRequest(
            id: 'LV-2',
            type: LeaveType.annual,
            start: DateTime(2026, 10, 20),
            end: DateTime(2026, 10, 21),
            workingDays: 2,
            reason: 'Keluarga.',
            status: RequestStatus.approved,
            submittedAt: DateTime(2026, 10, 1),
          ),
        ],
      }, start: start, end: end);
      expect(sheet.rows, hasLength(1));
      expect(sheet.rows.single[3], '20–21 Okt 2026');
    });

    test('lembur di luar periode tersaring', () {
      OvertimeRequest ot(DateTime d) => OvertimeRequest(
        id: 'OT-${d.day}',
        date: d,
        start: DateTime(d.year, d.month, d.day, 18),
        end: DateTime(d.year, d.month, d.day, 21),
        reason: 'Laporan.',
        status: RequestStatus.approved,
        submittedAt: d,
      );
      final sheet = overtimeSheet(const {}, {
        'budi': [ot(DateTime(2026, 10, 10)), ot(DateTime(2026, 11, 1))],
      }, start: start, end: end);
      expect(sheet.rows, hasLength(1));
      expect(sheet.rows.single[2], '10 Okt 2026');
    });

    test('tanpa periode = semua data', () {
      final sheet = eventSheet(
        [event('Luar', DateTime(2026, 8, 1), DateTime(2026, 8, 2))],
      );
      expect(sheet.rows, hasLength(1));
    });
  });

  group('eventCrewSheet', () {
    test('hari ikut per partisipan: pilihan vs semua hari', () {
      final s = DateTime(2026, 10, 26);
      final e = DateTime(2026, 10, 28);
      final sheet = eventCrewSheet([
        EventItem(
          id: 'EV-1',
          name: 'Event 3 hari',
          company: 'PT Tes',
          category: const EventCategory(id: 'EC-1', name: 'Workshop'),
          startDate: s,
          endDate: e,
          location: 'Hall',
          size: EventSize.small,
          createdBy: 'Siti',
          crew: [
            CrewMember(
              username: 'bagas',
              fullName: 'Bagas',
              role: CrewRole.crew,
              note: '',
              joinedAt: s,
              dates: [s, e],
            ),
            CrewMember(
              username: 'sari',
              fullName: 'Sari',
              role: CrewRole.crew,
              note: '',
              joinedAt: s,
            ),
          ],
        ),
      ]);
      expect(sheet.header, contains('Hari ikut'));
      expect(sheet.header, contains('Tanggal ikut'));
      expect(sheet.rows[0][5], 2);
      expect(sheet.rows[0][6], '26 Okt 2026, 28 Okt 2026');
      expect(sheet.rows[1][5], 3);
      expect(sheet.rows[1][6],
          '26 Okt 2026, 27 Okt 2026, 28 Okt 2026');
    });
  });

  group('lembur minggu produksi mutiari', () {
    final sunday = DateTime(2026, 11, 29);
    OvertimeRequest sundayOt() => OvertimeRequest(
          id: 'OT-SUN',
          date: sunday,
          start: sunday,
          end: sunday,
          reason: 'Lembur Minggu.',
          status: RequestStatus.approved,
          submittedAt: sunday,
          slot: OvertimeSlot.sunday,
        );

    test('sheet Absensi: label dan durasi kosong, baris biru laut', () {
      final sheet = attendanceSheet(
        employees: [employee(username: 'bagas', fullName: 'Bagas')],
        daysByUsername: {
          'bagas': [
            AttendanceDay(date: sunday, status: AttendanceDayStatus.dayOff),
          ],
        },
        overtimeByUser: {'bagas': [sundayOt()]},
        start: sunday,
        end: sunday,
      );
      expect(sheet.rows.single[12], '—');
      expect(sheet.rows.single[13], '—');
      expect(sheet.rows.single[14], 'Ya');
      expect(sheet.rows.single[15], '—');
      expect(sheet.rows.single[16], '—');
      expect(sheet.navyRows, {0});
    });

    test('sheet Lembur: baris biru laut', () {
      final sheet = overtimeSheet(const {}, {'bagas': [sundayOt()]});
      expect(sheet.rows.single[3], 'Lembur minggu');
      expect(sheet.rows.single[4], '—');
      expect(sheet.navyRows, {0});
    });
  });

  group('sheet KPI', () {
    KpiEntry entry(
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
          createdAt: DateTime(2026, 12, 10, 9),
        );

    KpiEmployeeOverview overview() => KpiEmployeeOverview(
          username: 'rani',
          fullName: 'Rani Kusuma',
          division: 'businessDevelopment',
          divisionLabel: 'Business Development',
          position: 'Staf',
          assignments: [
            KpiAssignment(
              id: 'a1',
              username: 'rani',
              fullName: 'Rani Kusuma',
              title: 'Closing penjualan',
              kind: 'project',
              entityId: 'c1',
              entityName: 'Prasasti Selaras',
              createdBy: 'goden',
              createdAt: DateTime(2026, 12, 1),
              entries: [
                entry('t1', note: '__target__', target: 100000000),
                entry('e1', projectName: 'PT Sinar Mas', amount: 45000000),
              ],
            ),
            KpiAssignment(
              id: 'a2',
              username: 'rani',
              fullName: 'Rani Kusuma',
              title: 'Customer & area baru',
              kind: 'client',
              entityId: 'c2',
              entityName: 'Mutiari Garden',
              createdBy: 'goden',
              createdAt: DateTime(2026, 12, 1),
              entries: [
                entry('t2', note: '__target__', target: 2),
                entry('e2', clientName: 'PT Andalan'),
                entry('e3', clientName: 'CV Karya'),
              ],
            ),
            KpiAssignment(
              id: 'a3',
              username: 'rani',
              fullName: 'Rani Kusuma',
              title: 'Tingkat keuntungan',
              kind: 'percent_admin',
              createdBy: 'goden',
              createdAt: DateTime(2026, 12, 1),
              entries: [entry('e4', percent: 18.5)],
            ),
          ],
        );

    test('rekap KPI: target, realisasi, pencapaian, status per perusahaan', () {
      final sheet = kpiRecapSheet([overview()]);
      expect(sheet.title, 'KPI Rekap');
      expect(sheet.header, contains('Perusahaan'));
      expect(sheet.header, contains('Status'));
      expect(sheet.rows, hasLength(3));
      final closing = sheet.rows[0];
      expect(closing[0], 'Rani Kusuma');
      expect(closing[3], 'Prasasti Selaras');
      expect(closing[5], 'Closing penjualan');
      expect(closing[8], '45%');
      expect(closing[9], 'Kurang');
      final client = sheet.rows[1];
      expect(client[3], 'Mutiari Garden');
      expect(client[6], '2');
      expect(client[7], '2');
      expect(client[8], '100%');
      expect(client[9], 'Tercapai');
      final percent = sheet.rows[2];
      expect(percent[7], '18,5%');
      expect(percent[9], 'Terisi');
      expect(closing[10], '—');
      expect(closing[11], '—');
      expect(closing[12], '—');
    });

    test('rekap KPI: tugas harian memakai hari kerja & total bulanan', () {
      final sheet = kpiRecapSheet(
        [
          KpiEmployeeOverview(
            username: 'rani',
            fullName: 'Rani Kusuma',
            division: 'finance',
            divisionLabel: 'Finance',
            position: 'Staf',
            assignments: [
              KpiAssignment(
                id: 'd1',
                username: 'rani',
                fullName: 'Rani Kusuma',
                title: 'Buat invoice',
                kind: 'daily_task',
                dailyTarget: 10,
                createdBy: 'goden',
                createdAt: DateTime(2026, 12, 1),
                entries: [
                  entry(
                    'd-e1',
                    entryDate: DateTime(2026, 12, 1),
                    target: 10,
                    actual: 10,
                    done: true,
                  ),
                  entry(
                    'd-e2',
                    entryDate: DateTime(2026, 12, 3),
                    target: 10,
                    actual: 10,
                    done: true,
                  ),
                ],
              ),
            ],
          ),
        ],
        start: DateTime(2026, 12, 1),
        end: DateTime(2026, 12, 7),
        holidays: {DateTime(2026, 12, 2)},
      );
      expect(
        sheet.header,
        containsAll(['Hari kerja', 'Hari terisi', 'Total bulanan']),
      );
      final row = sheet.rows.single;
      // 1-7 Des: Sel, Kam, Jum, Sen (Rab 2 Des libur) = 4 hari kerja.
      expect(row[6], '40'); // Target = 10/hari x 4 hari kerja
      expect(row[7], '20'); // Realisasi
      expect(row[8], '50%');
      expect(row[9], 'Kurang');
      expect(row[10], '4');
      expect(row[11], '2');
      expect(row[12], '20');
    });

    test('detail KPI: entri dengan nominal & client, baris target tidak ikut', () {
      final sheet = kpiDetailSheet([overview()]);
      expect(sheet.title, 'KPI Detail');
      expect(sheet.rows, hasLength(4));
      final project = sheet.rows[0];
      expect(project[4], 'Closing penjualan');
      expect(project[6], 'PT Sinar Mas');
      expect(project[9], 'Rp 45.000.000');
      final client = sheet.rows[1];
      expect(client[6], 'PT Andalan');
      expect(client[11], 'Tercatat');
    });

    test('filter periode: entri di luar periode tidak ikut', () {
      final sheet = kpiDetailSheet(
        [overview()],
        start: DateTime(2027, 1, 1),
        end: DateTime(2027, 1, 31),
      );
      expect(sheet.rows, isEmpty);
    });

    test('detail KPI: aktivitas lainnya per tanggal entryDate', () {
      final day = DateTime(2026, 12, 29, 8);
      final sheet = kpiDetailSheet([
        KpiEmployeeOverview(
          username: 'rani',
          fullName: 'Rani Kusuma',
          division: 'businessDevelopment',
          divisionLabel: 'Business Development',
          position: 'Staf',
          assignments: [
            KpiAssignment(
              id: 'n1',
              username: 'rani',
              fullName: 'Rani Kusuma',
              title: 'Aktivitas lainnya',
              kind: 'note',
              createdBy: 'goden',
              createdAt: DateTime(2026, 12, 1),
              entries: [
                entry('n-e1', note: 'produksi kopken', entryDate: day),
                entry('n-e2', note: 'contoh', entryDate: day),
              ],
            ),
          ],
        ),
      ]);
      expect(sheet.rows, hasLength(2));
      expect(sheet.rows[0][0], '29 Des 2026');
      expect(sheet.rows[0][6], 'produksi kopken');
      expect(sheet.rows[1][6], 'contoh');
    });
  });

  group('sheet Peminjaman', () {
    LoanItem loan() => LoanItem(
          id: 'l1',
          username: 'rani',
          fullName: 'Rani Kusuma',
          amount: 1000000,
          reason: 'Kebutuhan keluarga',
          installmentCount: 2,
          installmentAmount: 500000,
          deductionDay: 28,
          status: 'approved',
          approvedBy: 'goden',
          approvedByName: 'Goden Admin',
          approvedAt: DateTime(2026, 11, 1, 9),
          note: '',
          createdAt: DateTime(2026, 11, 1, 8),
          installments: [
            LoanInstallment(
              no: 1,
              dueDate: DateTime(2026, 11, 28),
              amount: 500000,
              paidAt: DateTime(2026, 11, 28, 10),
              paidBy: 'goden',
            ),
            LoanInstallment(
              no: 2,
              dueDate: DateTime(2026, 12, 28),
              amount: 500000,
            ),
          ],
        );

    test('rekap pinjaman: sisa pinjaman dan cicilan lunas', () {
      final sheet = loanSheet([loan()]);
      expect(sheet.title, 'Peminjaman');
      expect(sheet.header, contains('Sisa pinjaman'));
      final row = sheet.rows.single;
      expect(row[0], 'Rani Kusuma');
      expect(row[2], 'Rp 1.000.000');
      expect(row[7], 'Disetujui');
      expect(row[10], '1/2');
      expect(row[11], 'Rp 500.000');
    });

    test('detail cicilan terfilter periode dan status potong', () {
      final nov = loanInstallmentSheet(
        [loan()],
        start: DateTime(2026, 11, 1),
        end: DateTime(2026, 11, 30),
      );
      expect(nov.rows, hasLength(1));
      expect(nov.rows.single[0], '28 Nov 2026');
      expect(nov.rows.single[3], 1);
      expect(nov.rows.single[6], 'Sudah dipotong');
      expect(nov.rows.single[7], 'goden');

      final dec = loanInstallmentSheet(
        [loan()],
        start: DateTime(2026, 12, 1),
        end: DateTime(2026, 12, 31),
      );
      expect(dec.rows.single[6], 'Belum dipotong');
      expect(dec.rows.single[7], '—');
    });
  });

  group('buildWorkbookBytes', () {
    test('menghasilkan berkas zip xlsx yang diawali PK', () {
      final bytes = buildWorkbookBytes([
        summarySheet(
          periodLabel: '26 Sep – 25 Okt 2026',
          generatedAt: DateTime(2026, 10, 9, 8),
          generatedBy: 'Tes',
          activeEmployees: 1,
          totalEmployees: 1,
          events: 0,
          pendingRequests: 0,
          approvedRequests: 0,
          rejectedRequests: 0,
        ),
      ]);
      expect(bytes, isNotNull);
      expect(bytes!.length, greaterThan(1000));
      // Tanda tangan berkas ZIP.
      expect(bytes[0], 0x50);
      expect(bytes[1], 0x4B);
    });
  });
}
