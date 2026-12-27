import 'package:excel/excel.dart';

import '../../core/utils/date_format_id.dart';
import '../../core/utils/currency_format.dart';
import '../../core/utils/work_calendar.dart';
import '../../data/attendance_repository.dart';
import '../../data/employee_repository.dart';
import '../../data/event_repository.dart';
import '../../data/kpi_repository.dart';
import '../../data/leave_repository.dart';
import '../../data/loan_repository.dart';
import '../events/event_presentation.dart' show crewAttendanceDays;
import '../kpi/kpi_format.dart';
import '../kpi/kpi_kinds.dart';
import '../kpi/kpi_metrics.dart';

/// Jenis laporan yang bisa dipilih & diekspor.
enum ReportKind {
  all('Semua (all-in-one)'),
  attendance('Absensi'),
  events('Event'),
  requests('Pengajuan'),
  kpi('KPI'),
  loans('Peminjaman'),
  employees('Karyawan');

  const ReportKind(this.label);

  final String label;
}

/// Satu sheet: judul + header + baris data polos (diuji tanpa excel).
class ReportSheetData {
  const ReportSheetData({
    required this.title,
    required this.header,
    required this.rows,
    this.highlightRows = const {},
    this.navyRows = const {},
    this.statusCellColors = const {},
  });

  final String title;
  final List<String> header;
  final List<List<Object?>> rows;

  /// Indeks baris (0-based, tanpa header) yang diberi fill biru muda,
  /// mis. baris berlembur di sheet Absensi.
  final Set<int> highlightRows;

  /// Baris lembur Minggu: biru laut, teks putih.
  final Set<int> navyRows;

  /// Warna khusus kolom Kehadiran (indeks 5): baris -> hex warna.
  final Map<int, String> statusCellColors;
}

/// Merakit [sheets] menjadi berkas .xlsx (header tebal + warna).
/// Mengembalikan null bila gagal disimpan.
List<int>? buildWorkbookBytes(List<ReportSheetData> sheets) {
  final excel = Excel.createExcel();
  for (final sheet in sheets) {
    final grid = excel[sheet.title];
    grid.appendRow([
      for (final h in sheet.header) TextCellValue(h),
    ]);
    for (final row in sheet.rows) {
      grid.appendRow([for (final v in row) _cell(v)]);
    }
    final headerStyle = CellStyle(
      bold: true,
      fontSize: 11,
      backgroundColorHex: ExcelColor.fromHexString('#D9E8E3'),
      fontColorHex: ExcelColor.fromHexString('#0F2A24'),
    );
    for (var c = 0; c < sheet.header.length; c++) {
      grid.updateCell(
        CellIndex.indexByColumnRow(columnIndex: c, rowIndex: 0),
        TextCellValue(sheet.header[c]),
        cellStyle: headerStyle,
      );
      grid.setColumnAutoFit(c);
    }
    final highlightStyle = CellStyle(
      backgroundColorHex: ExcelColor.fromHexString('#DCE9FD'),
    );
    for (final r in sheet.highlightRows) {
      if (r < 0 || r >= sheet.rows.length) continue;
      final row = sheet.rows[r];
      for (var c = 0; c < sheet.header.length && c < row.length; c++) {
        grid.updateCell(
          CellIndex.indexByColumnRow(columnIndex: c, rowIndex: r + 1),
          _cell(row[c]),
          cellStyle: highlightStyle,
        );
      }
    }
    final navyStyle = CellStyle(
      backgroundColorHex: ExcelColor.fromHexString('#123C69'),
      fontColorHex: ExcelColor.fromHexString('#FFFFFF'),
    );
    for (final r in sheet.navyRows) {
      if (r < 0 || r >= sheet.rows.length) continue;
      final row = sheet.rows[r];
      for (var c = 0; c < sheet.header.length && c < row.length; c++) {
        grid.updateCell(
          CellIndex.indexByColumnRow(columnIndex: c, rowIndex: r + 1),
          _cell(row[c]),
          cellStyle: navyStyle,
        );
      }
    }
    for (final entry in sheet.statusCellColors.entries) {
      final r = entry.key;
      if (r < 0 || r >= sheet.rows.length || sheet.rows[r].length <= 5) {
        continue;
      }
      grid.updateCell(
        CellIndex.indexByColumnRow(columnIndex: 5, rowIndex: r + 1),
        _cell(sheet.rows[r][5]),
        cellStyle: CellStyle(
          backgroundColorHex: ExcelColor.fromHexString(entry.value),
          fontColorHex: ExcelColor.fromHexString('#0F2A24'),
        ),
      );
    }
  }
  if (sheets.isNotEmpty) excel.delete('Sheet1');
  return excel.save();
}

CellValue? _cell(Object? value) => switch (value) {
  null => null,
  int v => IntCellValue(v),
  double v => DoubleCellValue(v),
  bool v => BoolCellValue(v),
  _ => TextCellValue('$value'),
};

String _date(DateTime d) => DateFormatId.shortDate(d);
String _dateTime(DateTime d) => DateFormatId.shortDateTime(d);
String _time(DateTime? d) => d == null ? '—' : DateFormatId.time(d);

/// Rentang [start]–[end] bersinggungan dengan periode buku atau tidak.
/// Periode null = tanpa filter (semua data).
bool overlapsPeriod(
  DateTime start,
  DateTime end,
  DateTime? periodStart,
  DateTime? periodEnd,
) {
  if (periodStart == null || periodEnd == null) return true;
  final s = WorkCalendar.dateOnly(start);
  final e = WorkCalendar.dateOnly(end);
  return !e.isBefore(periodStart) && !s.isAfter(periodEnd);
}

/// Satu tanggal berada dalam periode buku atau tidak.
bool inPeriod(DateTime date, DateTime? periodStart, DateTime? periodEnd) =>
    overlapsPeriod(date, date, periodStart, periodEnd);

/// Baris ringkasan: label + nilai.
ReportSheetData summarySheet({
  required String periodLabel,
  required DateTime generatedAt,
  required String generatedBy,
  required int activeEmployees,
  required int totalEmployees,
  required int events,
  required int pendingRequests,
  required int approvedRequests,
  required int rejectedRequests,
}) {
  return ReportSheetData(
    title: 'Ringkasan',
    header: const ['Keterangan', 'Nilai'],
    rows: [
      ['Perusahaan', 'Prasasti Group'],
      ['Periode buku', periodLabel],
      ['Dibuat', _dateTime(generatedAt)],
      ['Dibuat oleh', generatedBy],
      ['Karyawan aktif', activeEmployees],
      ['Total akun', totalEmployees],
      ['Event', events],
      ['Pengajuan menunggu', pendingRequests],
      ['Pengajuan disetujui', approvedRequests],
      ['Pengajuan ditolak', rejectedRequests],
    ],
  );
}

ReportSheetData attendanceSheet({
  required List<EmployeeAccount> employees,
  required Map<String, List<AttendanceDay>> daysByUsername,
  required Map<String, List<OvertimeRequest>> overtimeByUser,
  required DateTime start,
  required DateTime end,
}) {
  String statusOf(AttendanceDay? day, DateTime date) {
    if (day == null) {
      final weekend =
          date.weekday == DateTime.saturday || date.weekday == DateTime.sunday;
      return weekend ? 'Libur' : 'Tidak ada data';
    }
    return day.status.label;
  }

  String? statusColorOf(AttendanceDay? day) {
    if (day == null) return null;
    if (day.status == AttendanceDayStatus.late) return '#F8CBAD';
    final leave = day.leave;
    if (leave == null) return null;
    return leave.type == LeaveType.sick ? '#FCDCEA' : '#D6E4FD';
  }

  List<OvertimeRequest> overtimeFor(String username, DateTime day) => [
        for (final o in overtimeByUser[username] ?? const <OvertimeRequest>[])
          if (o.status == RequestStatus.approved &&
              o.date.year == day.year &&
              o.date.month == day.month &&
              o.date.day == day.day)
            o,
      ];

  String slotTime(List<OvertimeRequest> list, OvertimeSlot slot) {
    final times = [
      for (final o in list)
        if (o.slot == slot)
          '${DateFormatId.time(o.start)} – ${DateFormatId.time(o.end)}',
    ];
    return times.isEmpty ? '—' : times.join('; ');
  }

  final rows = <List<Object?>>[];
  final highlight = <int>{};
  final navyRows = <int>{};
  final statusColors = <int, String>{};
  final sorted = [...employees]
    ..sort((a, b) => a.fullName.compareTo(b.fullName));
  for (final e in sorted) {
    final byDate = <String, AttendanceDay>{
      for (final d in daysByUsername[e.username] ?? const <AttendanceDay>[])
        '${d.date.year}-${d.date.month}-${d.date.day}': d,
    };
    var day = DateTime(start.year, start.month, start.day);
    final last = DateTime(end.year, end.month, end.day);
    while (!day.isAfter(last)) {
      final info =
          byDate['${day.year}-${day.month}-${day.day}'];
      final overtimes = overtimeFor(e.username, day);
      if (overtimes.isNotEmpty) highlight.add(rows.length);
      if (overtimes.any((o) => o.slot == OvertimeSlot.sunday)) {
        navyRows.add(rows.length);
      }
      final color = statusColorOf(info);
      if (color != null) statusColors[rows.length] = color;
      final overtimeMinutes = overtimes.fold<Duration>(
        Duration.zero,
        (total, o) => total + o.duration,
      );
      // Penyesuaian approved: koreksi absensi dan/atau absen luar area.
      // Jam clock in/out di atas sudah versi yang menimpa absensi tercatat.
      final adjustments = <String>[];
      final reasons = <String>[];
      final notes = <String>[];
      final correctionCandidate = info?.correction;
      final approvedCorrection = info?.approvedCorrection ??
          (correctionCandidate != null &&
                  correctionCandidate.status == RequestStatus.approved
              ? correctionCandidate
              : null);
      if (approvedCorrection != null) {
        adjustments.add('Koreksi absensi');
        final reason = approvedCorrection.reason.trim();
        if (reason.isNotEmpty) reasons.add(reason);
        final note = (approvedCorrection.reviewerNote ?? '').trim();
        if (note.isNotEmpty) notes.add(note);
      }
      final approvedOoas = <OutOfAreaRequest>[];
      final infoOutOfArea = info?.outOfArea;
      if (info != null) approvedOoas.addAll(info.approvedOutOfAreas);
      if (approvedOoas.isEmpty &&
          infoOutOfArea != null &&
          infoOutOfArea.status == RequestStatus.approved) {
        approvedOoas.add(infoOutOfArea);
      }
      for (final o in approvedOoas) {
        adjustments.add('Luar area (${o.kind.label})');
        final reason = o.reason.trim();
        if (reason.isNotEmpty) reasons.add(reason);
        final note = (o.reviewerNote ?? '').trim();
        if (note.isNotEmpty) notes.add(note);
      }
      rows.add([
        _date(day),
        e.fullName,
        e.username,
        e.employeeId,
        e.division.label,
        statusOf(info, day),
        _time(info?.clockIn),
        _time(info?.clockOut),
        info?.worked == null
            ? '—'
            : DateFormatId.duration(info!.worked!),
        info?.clockInLocation ?? '—',
        info?.clockOutLocation ?? '—',
        overtimes.isEmpty ? '—' : 'Ya',
        slotTime(overtimes, OvertimeSlot.morning),
        slotTime(overtimes, OvertimeSlot.evening),
        overtimes.any((o) => o.slot == OvertimeSlot.sunday) ? 'Ya' : '—',
        slotTime(overtimes, OvertimeSlot.single),
        overtimeMinutes == Duration.zero
            ? '—'
            : DateFormatId.duration(overtimeMinutes),
        adjustments.isEmpty ? '—' : adjustments.join('; '),
        reasons.isEmpty ? '—' : reasons.join('; '),
        notes.isEmpty ? '—' : notes.join('; '),
      ]);
      day = DateTime(day.year, day.month, day.day + 1);
    }
  }
  return ReportSheetData(
    title: 'Absensi',
    header: const [
      'Tanggal',
      'Nama',
      'Username',
      'Nomor Induk Karyawan',
      'Divisi',
      'Kehadiran',
      'Clock in',
      'Clock out',
      'Durasi',
      'Lokasi in',
      'Lokasi out',
      'Lembur',
      'Lembur pagi',
      'Lembur malam',
      'Lembur minggu',
      'Lembur reguler',
      'Durasi lembur',
      'Penyesuaian',
      'Alasan',
      'Catatan',
    ],
    rows: rows,
    highlightRows: highlight,
    navyRows: navyRows,
    statusCellColors: statusColors,
  );
}

ReportSheetData employeeSheet(List<EmployeeAccount> employees) {
  final sorted = [...employees]
    ..sort((a, b) => a.fullName.compareTo(b.fullName));
  return ReportSheetData(
    title: 'Karyawan',
    header: const [
      'Nama',
      'Username',
      'Nomor Induk Karyawan',
      'Jabatan',
      'Divisi',
      'Status kepegawaian',
      'Role',
      'Bergabung',
      'Email',
      'Telepon',
      'Aktif',
    ],
    rows: [
      for (final e in sorted)
        [
          e.fullName,
          e.username,
          e.employeeId,
          e.position,
          e.division.label,
          e.employmentStatus.displayLabel(e.contractMonths),
          e.role.label,
          _date(e.joinDate),
          e.email,
          e.phone,
          e.active ? 'Ya' : 'Tidak',
        ],
    ],
  );
}

ReportSheetData eventSheet(
  List<EventItem> events, {
  DateTime? start,
  DateTime? end,
}) {
  final filtered = [
    for (final e in events)
      if (overlapsPeriod(e.startDate, e.endDate, start, end)) e,
  ];
  final sorted = [...filtered]
    ..sort((a, b) => a.startDate.compareTo(b.startDate));
  return ReportSheetData(
    title: 'Event',
    header: const [
      'Nama',
      'Perusahaan',
      'Entity',
      'Kategori',
      'Tanggal',
      'Lokasi',
      'Ukuran',
      'Nilai PO',
      'Jumlah crew',
    ],
    rows: [
      for (final e in sorted)
        [
          e.name,
          e.company,
          e.entity?.name ?? '—',
          e.category.name,
          DateFormatId.dateRange(e.startDate, e.endDate),
          e.location,
          e.size.label,
          e.poValue == null ? '—' : Rupiah.format(e.poValue!),
          e.crew.length,
        ],
    ],
  );
}

ReportSheetData eventCrewSheet(
  List<EventItem> events, {
  DateTime? start,
  DateTime? end,
}) {
  final filtered = [
    for (final e in events)
      if (overlapsPeriod(e.startDate, e.endDate, start, end)) e,
  ];
  final sorted = [...filtered]
    ..sort((a, b) => a.startDate.compareTo(b.startDate));
  final rows = <List<Object?>>[];
  for (final e in sorted) {
    for (final m in e.crew) {
      final days = crewAttendanceDays(e, m);
      rows.add([
        e.name,
        DateFormatId.dateRange(e.startDate, e.endDate),
        m.fullName,
        m.effectiveRoles.map((r) => r.label).join(', '),
        m.note.isEmpty ? '—' : m.note,
        days.length,
        days.map((d) => DateFormatId.shortDate(d)).join(', '),
      ]);
    }
  }
  return ReportSheetData(
    title: 'Crew Event',
    header: const [
      'Event',
      'Tanggal',
      'Nama',
      'Bagian',
      'Keterangan',
      'Hari ikut',
      'Tanggal ikut',
    ],
    rows: rows,
  );
}

ReportSheetData leaveSheet(
  Map<String, EmployeeAccount> directory,
  Map<String, List<LeaveRequest>> byUser, {
  DateTime? start,
  DateTime? end,
}) {
  String nameOf(String username) =>
      directory[username]?.fullName ?? username;
  final flat = <({String username, LeaveRequest request})>[
    for (final entry in byUser.entries)
      for (final r in entry.value)
        if (overlapsPeriod(r.start, r.end, start, end))
          (username: entry.key, request: r),
  ]..sort((a, b) => b.request.submittedAt.compareTo(a.request.submittedAt));
  final leaveRows = <List<Object?>>[
    for (final e in flat)
      [
        nameOf(e.username),
        e.username,
        e.request.type.label,
        DateFormatId.dateRange(e.request.start, e.request.end),
        e.request.workingDays,
        e.request.reason,
        e.request.status.label,
        _dateTime(e.request.submittedAt),
        e.request.reviewedBy ?? '—',
        e.request.reviewerNote ?? '—',
      ],
  ];
  return ReportSheetData(
    title: 'Cuti',
    header: const [
      'Nama',
      'Username',
      'Jenis',
      'Tanggal',
      'Hari kerja',
      'Alasan',
      'Status',
      'Diajukan',
      'Diproses oleh',
      'Catatan',
    ],
    rows: leaveRows,
  );
}

ReportSheetData overtimeSheet(
  Map<String, EmployeeAccount> directory,
  Map<String, List<OvertimeRequest>> byUser, {
  DateTime? start,
  DateTime? end,
}) {
  String nameOf(String username) =>
      directory[username]?.fullName ?? username;
  final flat = <({String username, OvertimeRequest request})>[
    for (final entry in byUser.entries)
      for (final r in entry.value)
        if (inPeriod(r.date, start, end)) (username: entry.key, request: r),
  ]..sort((a, b) => b.request.submittedAt.compareTo(a.request.submittedAt));
  final navyRows = <int>{
    for (var i = 0; i < flat.length; i++)
      if (flat[i].request.slot == OvertimeSlot.sunday) i,
  };
  final overtimeRows = <List<Object?>>[
    for (final e in flat)
      [
        nameOf(e.username),
        e.username,
        _date(e.request.date),
        e.request.timeRangeLabel,
        e.request.durationLabel,
        e.request.reason,
        e.request.status.label,
        _dateTime(e.request.submittedAt),
        e.request.reviewedBy ?? '—',
        e.request.reviewerNote ?? '—',
      ],
  ];
  return ReportSheetData(
    title: 'Lembur',
    header: const [
      'Nama',
      'Username',
      'Tanggal',
      'Jam',
      'Durasi',
      'Keterangan',
      'Status',
      'Diajukan',
      'Diproses oleh',
      'Catatan',
    ],
    rows: overtimeRows,
    navyRows: navyRows,
  );
}

/// Rekap per karyawan: jawaban langsung atas "absen bulan ini si ini
/// berapa, cutinya berapa". % Hadir = hadir / hari kerja wajib (hari kerja
/// sejak bergabung dikurangi cuti/izin/sakit yang disetujui).
ReportSheetData employeeRecapSheet({
  required List<EmployeeAccount> employees,
  required Map<String, List<AttendanceDay>> daysByUsername,
  required Map<String, List<LeaveRequest>> leaveByUser,
  required Map<String, List<OvertimeRequest>> overtimeByUser,
  required DateTime start,
  required DateTime end,
}) {
  bool leaveCovers(List<LeaveRequest> list, DateTime day, LeaveType? type) {
    for (final r in list) {
      if (r.status != RequestStatus.approved) continue;
      if (type != null && r.type != type) continue;
      if (!day.isBefore(WorkCalendar.dateOnly(r.start)) &&
          !day.isAfter(WorkCalendar.dateOnly(r.end))) {
        return true;
      }
    }
    return false;
  }

  final rows = <List<Object?>>[];
  final sorted = [...employees]
    ..sort((a, b) => a.fullName.compareTo(b.fullName));
  for (final e in sorted) {
    final byDate = <String, AttendanceDay>{
      for (final d in daysByUsername[e.username] ?? const <AttendanceDay>[])
        '${d.date.year}-${d.date.month}-${d.date.day}': d,
    };
    final leaves = leaveByUser[e.username] ?? const <LeaveRequest>[];
    final overtimes = overtimeByUser[e.username] ?? const <OvertimeRequest>[];
    var present = 0;
    var late = 0;
    var annual = 0;
    var permission = 0;
    var sick = 0;
    var required = 0;
    var overtimeMinutes = 0;
    var day = DateTime(start.year, start.month, start.day);
    final join = WorkCalendar.dateOnly(e.joinDate);
    final last = DateTime(end.year, end.month, end.day);
    while (!day.isAfter(last)) {
      final weekend =
          day.weekday == DateTime.saturday || day.weekday == DateTime.sunday;
      if (!day.isBefore(join) && !weekend) {
        // Hari cuti bukan hari wajib hadir; absen tanpa keterangan tetap
        // dihitung wajib (menurunkan % hadir) agar terlihat di rekap.
        if (!leaveCovers(leaves, day, null)) required++;
        final info =
            byDate['${day.year}-${day.month}-${day.day}'];
        if (info?.clockIn != null) {
          present++;
          if (info!.status == AttendanceDayStatus.late) late++;
        } else if (leaveCovers(leaves, day, LeaveType.annual)) {
          annual++;
        } else if (leaveCovers(leaves, day, LeaveType.permission)) {
          permission++;
        } else if (leaveCovers(leaves, day, LeaveType.sick)) {
          sick++;
        }
      }
      day = DateTime(day.year, day.month, day.day + 1);
    }
    for (final o in overtimes) {
      if (o.status != RequestStatus.approved) continue;
      final d = WorkCalendar.dateOnly(o.date);
      if (!d.isBefore(WorkCalendar.dateOnly(start)) &&
          !d.isAfter(WorkCalendar.dateOnly(last))) {
        overtimeMinutes += o.duration.inMinutes;
      }
    }
    final percent = required <= 0
        ? '—'
        : '${((present / required) * 100).round()}%';
    rows.add([
      e.fullName,
      e.username,
      e.division.label,
      present,
      late,
      annual,
      permission,
      sick,
      overtimeMinutes <= 0
          ? '—'
          : DateFormatId.duration(Duration(minutes: overtimeMinutes)),
      percent,
    ]);
  }
  return ReportSheetData(
    title: 'Rekap Karyawan',
    header: const [
      'Nama',
      'Username',
      'Divisi',
      'Hadir',
      'Terlambat',
      'Cuti',
      'Izin',
      'Sakit',
      'Lembur',
      '% Hadir',
    ],
    rows: rows,
  );
}

/// Rekap per event beserta daftar crew-nya: jawaban atas "event ini siapa
/// saja yang ikut".
ReportSheetData eventRecapSheet(
  List<EventItem> events, {
  DateTime? start,
  DateTime? end,
}) {
  final filtered = [
    for (final e in events)
      if (overlapsPeriod(e.startDate, e.endDate, start, end)) e,
  ];
  final sorted = [...filtered]
    ..sort((a, b) => a.startDate.compareTo(b.startDate));
  return ReportSheetData(
    title: 'Rekap Event',
    header: const [
      'Nama',
      'Perusahaan',
      'Entity',
      'Kategori',
      'Tanggal',
      'Lokasi',
      'Ukuran',
      'Nilai PO',
      'Jumlah crew',
      'Daftar crew',
    ],
    rows: [
      for (final e in sorted)
        [
          e.name,
          e.company,
          e.entity?.name ?? '—',
          e.category.name,
          DateFormatId.dateRange(e.startDate, e.endDate),
          e.location,
          e.size.label,
          e.poValue == null ? '—' : Rupiah.format(e.poValue!),
          e.crew.length,
          e.crew.isEmpty
              ? '—'
              : e.crew.map((m) => '${m.fullName} (${m.role.label})').join('; '),
        ],
    ],
  );
}


bool _kpiEntryWithin(KpiEntry e, DateTime? start, DateTime? end) {
  if (start == null && end == null) return true;
  final d = WorkCalendar.dateOnly(e.entryDate ?? e.createdAt);
  if (start != null && d.isBefore(WorkCalendar.dateOnly(start))) return false;
  if (end != null && d.isAfter(WorkCalendar.dateOnly(end))) return false;
  return true;
}

KpiAssignment _filteredKpiAssignment(
  KpiAssignment a,
  DateTime? start,
  DateTime? end,
) {
  return KpiAssignment(
    id: a.id,
    username: a.username,
    fullName: a.fullName,
    title: a.title,
    kind: a.kind,
    dailyTarget: a.dailyTarget,
    entityId: a.entityId,
    entityName: a.entityName,
    templateId: a.templateId,
    createdBy: a.createdBy,
    createdAt: a.createdAt,
    entries: [
      for (final e in a.entries)
        if (_kpiEntryWithin(e, start, end)) e,
    ],
  );
}

/// Rekap KPI per karyawan per indikator (satu baris per indikator).
/// [start]–[end] dipakai untuk menghitung target bulanan tugas harian dari
/// hari kerja (Senin–Jumat, minus [holidays]).
ReportSheetData kpiRecapSheet(
  List<KpiEmployeeOverview> employees, {
  DateTime? start,
  DateTime? end,
  Set<DateTime> holidays = const {},
}) {
  final period = (start != null && end != null)
      ? KpiPeriod(start: start, end: end, holidays: holidays)
      : null;
  final sorted = [...employees]
    ..sort((a, b) => a.fullName.compareTo(b.fullName));
  final rows = <List<Object?>>[];
  for (final emp in sorted) {
    for (final original in emp.assignments) {
      final a = _filteredKpiAssignment(original, start, end);
      final m = kpiMetricOf(a, period: period);
      String targetStr = '—';
      String actualStr = '—';
      if (a.kind == 'project' || a.kind == 'monthly_target') {
        targetStr = m.target > 0 ? formatRupiah(m.target) : '—';
        actualStr = formatRupiah(m.actual);
      } else if (a.kind == 'client' || a.kind == 'daily_task') {
        targetStr = m.target > 0 ? formatNumber(m.target) : '—';
        actualStr = formatNumber(m.actual);
      } else if (a.kind == 'percent_admin') {
        final v = a.entries.isNotEmpty ? a.entries.first.percentValue : null;
        actualStr = v == null ? '—' : formatPercent(v);
      } else {
        actualStr = '${m.inputCount} catatan';
      }
      String workingDaysStr = '—';
      String filledDaysStr = '—';
      String monthlyTotalStr = '—';
      if (a.kind == 'daily_task') {
        final summary = kpiDailySummaryOf(a, period: period);
        workingDaysStr = summary.workingDays > 0
            ? '${summary.workingDays}'
            : '—';
        filledDaysStr = '${summary.filledDays}';
        monthlyTotalStr = formatNumber(summary.actual);
      }
      rows.add([
        emp.fullName,
        emp.username,
        emp.divisionLabel,
        a.entityName ?? 'Umum',
        a.title,
        kpiKindLabel(a.kind),
        targetStr,
        actualStr,
        m.progress == null ? '—' : formatPercent(m.progress! * 100),
        kpiStatusLabel(kpiStatusOf(a, period: period)),
        workingDaysStr,
        filledDaysStr,
        monthlyTotalStr,
      ]);
    }
  }
  return ReportSheetData(
    title: 'KPI Rekap',
    header: const [
      'Nama',
      'Username',
      'Divisi',
      'Perusahaan',
      'Indikator',
      'Tipe',
      'Target',
      'Realisasi',
      'Pencapaian',
      'Status',
      'Hari kerja',
      'Hari terisi',
      'Total bulanan',
    ],
    rows: rows,
  );
}

/// Detail seluruh entri KPI yang masuk dalam periode.
ReportSheetData kpiDetailSheet(
  List<KpiEmployeeOverview> employees, {
  DateTime? start,
  DateTime? end,
}) {
  final sorted = [...employees]
    ..sort((a, b) => a.fullName.compareTo(b.fullName));
  final rows = <List<Object?>>[];
  for (final emp in sorted) {
    for (final a in emp.assignments) {
      for (final e in a.entries) {
        if (e.note == '__target__') continue;
        if (!_kpiEntryWithin(e, start, end)) continue;
        final d = e.entryDate ?? e.createdAt;
        String uraian;
        if (a.kind == 'project') {
          uraian = e.projectName;
        } else if (a.kind == 'client') {
          uraian = e.clientName;
        } else if (a.kind == 'percent_admin') {
          uraian = 'Persentase keuntungan';
        } else if (a.kind == 'daily_task') {
          uraian = e.note.isEmpty ? 'Tugas harian' : e.note;
        } else {
          uraian = e.note;
        }
        rows.add([
          _date(d),
          emp.fullName,
          emp.username,
          a.entityName ?? 'Umum',
          a.title,
          kpiKindLabel(a.kind),
          uraian.isEmpty ? '—' : uraian,
          e.targetValue == null ? '—' : formatNumber(e.targetValue!),
          e.actualValue == null ? '—' : formatNumber(e.actualValue!),
          e.amount > 0 ? formatRupiah(e.amount) : '—',
          e.percentValue == null ? '—' : formatPercent(e.percentValue!),
          a.kind == 'daily_task'
              ? (e.isDone ? 'Selesai' : 'Belum selesai')
              : 'Tercatat',
          e.createdBy,
          _dateTime(e.createdAt),
        ]);
      }
    }
  }
  return ReportSheetData(
    title: 'KPI Detail',
    header: const [
      'Tanggal',
      'Nama',
      'Username',
      'Perusahaan',
      'Indikator',
      'Tipe',
      'Uraian',
      'Target',
      'Realisasi',
      'Nominal',
      'Persentase',
      'Status',
      'Diinput oleh',
      'Waktu input',
    ],
    rows: rows,
  );
}

bool _loanDateWithin(DateTime d, DateTime? start, DateTime? end) {
  if (start == null && end == null) return true;
  final day = WorkCalendar.dateOnly(d);
  if (start != null && day.isBefore(WorkCalendar.dateOnly(start))) return false;
  if (end != null && day.isAfter(WorkCalendar.dateOnly(end))) return false;
  return true;
}

String _loanStatusLabel(String status) {
  switch (status) {
    case 'approved':
      return 'Disetujui';
    case 'rejected':
      return 'Ditolak';
    case 'cancelled':
      return 'Dibatalkan';
    default:
      return 'Menunggu approval';
  }
}

/// Rekap pinjaman karyawan (satu baris per pengajuan).
ReportSheetData loanSheet(
  List<LoanItem> loans, {
  DateTime? start,
  DateTime? end,
}) {
  final filtered = [
    for (final l in loans)
      if (_loanDateWithin(l.createdAt, start, end)) l,
  ]..sort((a, b) => b.createdAt.compareTo(a.createdAt));

  final rows = <List<Object?>>[];
  for (final l in filtered) {
    final paidCount = l.installments.where((i) => i.isPaid).length;
    final remaining = l.installments
        .where((i) => !i.isPaid)
        .fold<int>(0, (s, i) => s + i.amount);
    rows.add([
      l.fullName.isEmpty ? l.username : l.fullName,
      l.username,
      Rupiah.format(l.amount),
      l.reason,
      l.installmentCount,
      Rupiah.format(l.installmentAmount),
      l.deductionDay,
      _loanStatusLabel(l.status),
      l.approvedByName ?? l.approvedBy ?? '—',
      l.approvedAt == null ? '—' : _dateTime(l.approvedAt!),
      '$paidCount/${l.installments.length}',
      Rupiah.format(remaining),
    ]);
  }

  return ReportSheetData(
    title: 'Peminjaman',
    header: const [
      'Nama',
      'Username',
      'Nominal',
      'Alasan',
      'Jumlah potong',
      'Per potong',
      'Tanggal potong',
      'Status',
      'Diproses oleh',
      'Tanggal proses',
      'Cicilan lunas',
      'Sisa pinjaman',
    ],
    rows: rows,
  );
}

/// Jadwal cicilan pinjaman (satu baris per cicilan per bulan).
ReportSheetData loanInstallmentSheet(
  List<LoanItem> loans, {
  DateTime? start,
  DateTime? end,
}) {
  final entries = <({DateTime due, List<Object?> row})>[];
  for (final l in loans) {
    if (!l.isApproved) continue;
    for (final ins in l.installments) {
      if (!_loanDateWithin(ins.dueDate, start, end)) continue;
      entries.add((
        due: ins.dueDate,
        row: [
          _date(ins.dueDate),
          l.fullName.isEmpty ? l.username : l.fullName,
          l.username,
          ins.no,
          l.installmentCount,
          Rupiah.format(ins.amount),
          ins.isPaid ? 'Sudah dipotong' : 'Belum dipotong',
          (ins.paidBy == null || ins.paidBy!.isEmpty) ? '—' : ins.paidBy,
          ins.paidAt == null ? '—' : _dateTime(ins.paidAt!),
        ],
      ));
    }
  }
  entries.sort((a, b) => a.due.compareTo(b.due));

  return ReportSheetData(
    title: 'Cicilan Pinjaman',
    header: const [
      'Tanggal potong',
      'Nama',
      'Username',
      'Cicilan ke',
      'Total cicilan',
      'Nominal',
      'Status',
      'Dipotong oleh',
      'Waktu potong',
    ],
    rows: [for (final e in entries) e.row],
  );
}
