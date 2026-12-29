import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/app_scope.dart';
import '../../core/theme/theme_colors.dart';
import '../../core/utils/date_format_id.dart';
import '../../core/utils/work_calendar.dart';
import '../../core/widgets/brand_loading.dart';
import '../../core/widgets/form_widgets.dart';
import '../../core/widgets/page_scaffold.dart';
import '../../core/widgets/panel.dart';
import '../../core/widgets/segment_toggle.dart';
import '../../data/auth_repository.dart';
import '../../data/employee_repository.dart';
import '../../data/kpi_repository.dart';
import 'kpi_dialogs.dart';
import 'kpi_kinds.dart';
import 'kpi_metrics.dart';
import 'kpi_overview_page.dart';

/// YYYY-MM-DD
String kpiDateParam(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// YYYY-MM
String kpiMonthParam(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}';

/// Entri tugas harian untuk tanggal tertentu (jika ada).
KpiEntry? kpiEntryForDate(KpiAssignment a, DateTime date) {
  for (final e in a.entries) {
    final d = e.entryDate;
    if (d != null &&
        d.year == date.year &&
        d.month == date.month &&
        d.day == date.day) {
      return e;
    }
  }
  return null;
}

/// Halaman Tugas Harian & KPI: form KPI harian, kalender status, ringkasan,
/// dan indikator per perusahaan.
class JobDeskPage extends StatefulWidget {
  const JobDeskPage({super.key, this.initialUsername});

  /// Khusus admin: langsung menampilkan KPI karyawan ini (dari Rekap KPI).
  final String? initialUsername;

  @override
  State<JobDeskPage> createState() => _JobDeskPageState();
}

class _JobDeskPageState extends State<JobDeskPage> {
  bool _loading = true;
  bool _refreshing = false;
  String? _error;
  KpiMonthData? _data;
  late String _month; // YYYY-MM
  late DateTime _selectedDate; // tanggal untuk form KPI harian
  bool _didLoad = false;
  List<EmployeeAccount> _employees = const [];
  EmployeeAccount? _selectedEmployee;
  KpiDailyCompliance? _dailyStatus;
  List<KpiHoliday> _holidays = const [];

  /// 0 = Tugas Harian, 1 = KPI Bulanan, 2 = Aktivitas Lainnya.
  int _tab = 0;
  bool _tabInitialized = false;

  /// Sub-tab di dalam tiap kategori: 0 = Hari Ini, 1 = Riwayat.
  int _subTab = 0;

  bool get _isSuperAdmin =>
      SessionScope.userOf(context).role == UserRole.superadmin;

  bool get _canViewTeam {
    final role = SessionScope.userOf(context).role;
    return role == UserRole.superadmin ||
        role == UserRole.bod ||
        role == UserRole.manager;
  }

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _month = kpiMonthParam(now);
    _selectedDate = WorkCalendar.dateOnly(now);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_didLoad) return;
    _didLoad = true;
    _load();
  }

  Future<void> _load({bool keepData = false}) async {
    if (keepData && _data != null) {
      setState(() => _refreshing = true);
    } else {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final deps = AppScope.of(context);
      final user = SessionScope.userOf(context);
      if (_canViewTeam && _employees.isEmpty) {
        final list = await deps.employees.fetchEmployees(user);
        _employees = list.where((e) => e.active).toList()
          ..sort(
            (a, b) =>
                a.fullName.toLowerCase().compareTo(b.fullName.toLowerCase()),
          );
        final initial = widget.initialUsername;
        _selectedEmployee ??= (initial == null || initial.isEmpty)
            ? null
            : _employees.where((e) => e.username == initial).firstOrNull;
        _selectedEmployee ??=
            _employees.where((e) => e.username == user.username).firstOrNull ??
                (_employees.isNotEmpty ? _employees.first : null);
      }
      final dataFuture = (_canViewTeam && _selectedEmployee != null)
          ? deps.kpi.fetchForUser(
              user,
              username: _selectedEmployee!.username,
              month: _month,
            )
          : deps.kpi.fetchMine(user, month: _month);
      final year = int.parse(_month.split('-')[0]);
      final results = await Future.wait<Object?>([
        dataFuture,
        deps.kpi.fetchHolidays(user, year: year).catchError(
              (_) => const <KpiHoliday>[],
            ),
        if (_canViewTeam)
          deps.kpi.fetchDailyStatus(
            user,
            date: kpiDateParam(DateTime.now()),
          ),
      ]);
      final loaded = results[0] as KpiMonthData;
      // Pilih tab pertama yang berisi data saat halaman pertama dibuka
      // (mis. BD langsung ke KPI Bulanan bila tidak punya Tugas Harian).
      if (!_tabInitialized) {
        _tabInitialized = true;
        final hasDaily = loaded.assignments.any((a) => a.kind == 'daily_task');
        final hasMonthly = loaded.assignments
            .any((a) => a.kind != 'daily_task' && a.kind != 'note');
        final hasNote = loaded.assignments.any((a) => a.kind == 'note');
        _tab = hasDaily
            ? 0
            : (hasMonthly ? 1 : (hasNote ? 2 : 0));
      }
      if (!mounted) return;
      setState(() {
        _data = loaded;
        _holidays = results[1] as List<KpiHoliday>;
        _dailyStatus =
            results.length > 2 ? results[2] as KpiDailyCompliance : null;
        _loading = false;
        _refreshing = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString().replaceFirst('Exception: ', '');
        _loading = false;
        _refreshing = false;
      });
    }
  }

  void _changeMonth(int delta) {
    final parts = _month.split('-');
    var y = int.parse(parts[0]);
    var m = int.parse(parts[1]) + delta;
    while (m > 12) {
      m -= 12;
      y++;
    }
    while (m < 1) {
      m += 12;
      y--;
    }
    final now = DateTime.now();
    final newMonth =
        '${y.toString().padLeft(4, '0')}-${m.toString().padLeft(2, '0')}';
    setState(() {
      _month = newMonth;
      _selectedDate = newMonth == kpiMonthParam(now)
          ? WorkCalendar.dateOnly(now)
          : DateTime(y, m, 1);
    });
    _load(keepData: true);
  }

  void _goToCurrentMonth() {
    final now = DateTime.now();
    setState(() {
      _month = kpiMonthParam(now);
      _selectedDate = WorkCalendar.dateOnly(now);
    });
    _load(keepData: true);
  }

  Future<void> _pickDailyDate() async {
    final now = WorkCalendar.dateOnly(DateTime.now());
    final parts = _month.split('-');
    final monthStart = DateTime(int.parse(parts[0]), int.parse(parts[1]), 1);
    final monthEnd = DateTime(int.parse(parts[0]), int.parse(parts[1]) + 1, 0);
    final firstDate = monthStart.isAfter(now) ? now : monthStart;
    final lastDate = monthEnd.isAfter(now) ? now : monthEnd;
    if (firstDate.isAfter(lastDate)) return;
    var initial = _selectedDate;
    if (initial.isBefore(firstDate)) initial = firstDate;
    if (initial.isAfter(lastDate)) initial = lastDate;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: firstDate,
      lastDate: lastDate,
    );
    if (picked != null && mounted) {
      setState(() => _selectedDate = WorkCalendar.dateOnly(picked));
    }
  }

  void _goToTodayDate() {
    setState(() => _selectedDate = WorkCalendar.dateOnly(DateTime.now()));
  }

  void _selectEmployeeByUsername(String username) {
    final found = _employees.where((e) => e.username == username).firstOrNull;
    if (found == null) return;
    setState(() {
      _selectedEmployee = found;
      _tabInitialized = false;
    });
    _load(keepData: true);
  }

  Future<void> _createAssignment(String initialKind) async {
    final target = _selectedEmployee;
    if (target == null) return;
    final user = SessionScope.userOf(context);
    final created = await showCreateAssignmentDialog(
      context: context,
      target: target,
      user: user,
      month: _month,
      initialKind: initialKind,
    );
    if (created) _load(keepData: true);
  }

  Future<void> _openTemplates() async {
    final user = SessionScope.userOf(context);
    final changed = await showKpiTemplateDialog(context: context, user: user);
    if (changed) _load(keepData: true);
  }

  void _openOverview() {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const KpiOverviewPage()),
    );
  }

  Future<void> _openHolidays() async {
    final user = SessionScope.userOf(context);
    final changed = await showKpiHolidayDialog(context: context, user: user);
    if (changed) _load(keepData: true);
  }

  Future<void> _setMonthlyTarget(KpiAssignment a) async {
    final user = SessionScope.userOf(context);
    final saved = await showMonthlyTargetDialog(
      context: context,
      assignment: a,
      month: _month,
      user: user,
    );
    if (saved) _load(keepData: true);
  }

  Future<void> _editAssignment(KpiAssignment a) async {
    final user = SessionScope.userOf(context);
    final ok = await showEditAssignmentDialog(
      context: context,
      assignment: a,
      user: user,
    );
    if (ok) _load(keepData: true);
  }

  Future<void> _addEntry(KpiAssignment a) async {
    final user = SessionScope.userOf(context);
    final saved = await showKpiEntryDialog(
      context: context,
      assignment: a,
      month: _month,
      isAdmin: _isSuperAdmin,
      user: user,
    );
    if (saved) _load(keepData: true);
  }

  Future<void> _deleteEntry(KpiEntry e) async {
    final ok = await showKpiConfirm(
      context: context,
      title: 'Hapus entri?',
      message: 'Entri ini akan dihapus dari KPI bulan ini.',
    );
    if (!ok || !mounted) return;
    try {
      final deps = AppScope.of(context);
      final user = SessionScope.userOf(context);
      await deps.kpi.deleteEntry(actor: user, id: e.id);
      _load(keepData: true);
    } catch (err) {
      if (!mounted) return;
      showAppSnackBar(context, err.toString().replaceFirst('Exception: ', ''));
    }
  }

  Future<void> _deleteAssignment(KpiAssignment a) async {
    final ok = await showKpiConfirm(
      context: context,
      title: 'Hapus indikator?',
      message:
          'Indikator "${a.title}" beserta semua entri di dalamnya akan dihapus permanen.',
    );
    if (!ok || !mounted) return;
    try {
      final deps = AppScope.of(context);
      final user = SessionScope.userOf(context);
      await deps.kpi.deleteAssignment(actor: user, id: a.id);
      _load(keepData: true);
    } catch (e) {
      if (!mounted) return;
      showAppSnackBar(context, e.toString().replaceFirst('Exception: ', ''));
    }
  }

  String _monthLabel() {
    final p = _month.split('-');
    return '${DateFormatId.monthName(int.parse(p[1]))} ${p[0]}';
  }

  List<KpiAssignment> _dailyItems(KpiMonthData? data) {
    final items = [
      for (final a in data?.assignments ?? const <KpiAssignment>[])
        if (a.kind == 'daily_task') a,
    ];
    items.sort((a, b) {
      final ea = (a.entityName ?? '').toLowerCase();
      final eb = (b.entityName ?? '').toLowerCase();
      final c = ea.compareTo(eb);
      if (c != 0) return c;
      return a.title.toLowerCase().compareTo(b.title.toLowerCase());
    });
    return items;
  }

  Map<DateTime, int> _dailyEntryDates(KpiMonthData? data) {
    final out = <DateTime, int>{};
    for (final a in data?.assignments ?? const <KpiAssignment>[]) {
      if (a.kind != 'daily_task') continue;
      for (final e in a.entries) {
        final d = e.entryDate;
        if (d == null) continue;
        final key = WorkCalendar.dateOnly(d);
        out[key] = (out[key] ?? 0) + 1;
      }
    }
    return out;
  }

  DateTime? _dailyStartDate(KpiMonthData? data) {
    DateTime? earliest;
    for (final a in data?.assignments ?? const <KpiAssignment>[]) {
      if (a.kind != 'daily_task') continue;
      final d = WorkCalendar.dateOnly(a.createdAt);
      if (earliest == null || d.isBefore(earliest)) earliest = d;
    }
    return earliest;
  }

  /// Kelompokkan indikator per perusahaan. Indikator tanpa perusahaan masuk
  /// grup "Umum" (paling atas).
  List<_KpiGroup> _groupAssignments(List<KpiAssignment> assignments) {
    final map = <String, List<KpiAssignment>>{};
    final names = <String, String>{};
    for (final a in assignments) {
      final key = (a.entityId == null || a.entityId!.isEmpty)
          ? '__umum__'
          : a.entityId!;
      map.putIfAbsent(key, () => []).add(a);
      if (key != '__umum__') {
        names[key] = (a.entityName == null || a.entityName!.isEmpty)
            ? 'Perusahaan'
            : a.entityName!;
      }
    }
    final groups = <_KpiGroup>[];
    if (map.containsKey('__umum__')) {
      groups.add(_KpiGroup(
        id: '__umum__',
        name: 'Umum',
        assignments: map['__umum__']!,
      ));
    }
    final keys = map.keys.where((k) => k != '__umum__').toList()
      ..sort(
        (a, b) => names[a]!.toLowerCase().compareTo(names[b]!.toLowerCase()),
      );
    for (final k in keys) {
      groups.add(_KpiGroup(
        id: k,
        name: names[k]!,
        assignments: map[k]!,
      ));
    }
    return groups;
  }

  @override
  Widget build(BuildContext context) {
    final isAdmin = _isSuperAdmin;
    final data = _data;
    return PageScaffold(
      title: 'OKR & KPI',
      busy: _refreshing,
      onRefresh: () => _load(keepData: true),
      child: _loading
          ? const Padding(
              padding: EdgeInsets.symmetric(vertical: 48),
              child: Center(child: BrandPulseLogo(size: 40)),
            )
          : _error != null
              ? _ErrorPanel(message: _error!, onRetry: _load)
              : _buildContent(context, isAdmin, data),
    );
  }

  Widget _buildContent(
    BuildContext context,
    bool isAdmin,
    KpiMonthData? data,
  ) {
    final items = _dailyItems(data);
    final assignments = data?.assignments ?? const <KpiAssignment>[];
    final noteItems = [
      for (final a in assignments)
        if (a.kind == 'note') a,
    ];
    final monthlyItems = [
      for (final a in assignments)
        if (a.kind != 'daily_task' && a.kind != 'note') a,
    ];
    final today = WorkCalendar.dateOnly(DateTime.now());
    final isCurrentMonth = _month == kpiMonthParam(today);
    final currentUser = SessionScope.userOf(context);
    final viewingSelf = _selectedEmployee == null ||
        _selectedEmployee!.username == currentUser.username;
    final canEditSelected = isAdmin || viewingSelf;
    final reviewOnly = _canViewTeam && !isAdmin && !viewingSelf;
    // Karyawan (non-admin): hanya bisa mengisi tugas harian pada hari itu
    // di bulan berjalan; hari/bulan yang terlewat terkunci.
    final canFillDate = isAdmin
        ? !_selectedDate.isAfter(today)
        : (isCurrentMonth && WorkCalendar.isSameDay(_selectedDate, today));
    final canEditMonth = isAdmin || isCurrentMonth;
    final lockMessage = !canEditSelected
        ? 'Hanya pemilik KPI atau Super Admin yang dapat mengisi/mengubah'
        : (isAdmin
            ? 'Belum bisa mengisi KPI untuk tanggal mendatang'
            : (isCurrentMonth
                ? 'OKR hanya bisa diisi pada hari itu, tidak bisa ditambah setelah lewat'
                : 'Bulan yang sudah lewat tidak bisa diisi lagi'));
    final holidayNames = <DateTime, String>{
      for (final h in _holidays) WorkCalendar.dateOnly(h.date): h.name,
    };
    final monthParts = _month.split('-');
    final monthYear = int.parse(monthParts[0]);
    final monthNo = int.parse(monthParts[1]);
    final period = KpiPeriod(
      start: DateTime(monthYear, monthNo, 1),
      end: DateTime(monthYear, monthNo + 1, 0),
      holidays: holidayNames.keys.toSet(),
    );
    final tab = _tab.clamp(0, 2);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildHero(context, isAdmin),
        if (reviewOnly) ...[
          const SizedBox(height: 12),
          _buildReviewBanner(
            context,
            _selectedEmployee?.fullName ?? 'karyawan',
          ),
        ],
        if (assignments.isNotEmpty) ...[
          const SizedBox(height: 16),
          _SummaryTiles(assignments: assignments, period: period),
        ],
        const SizedBox(height: 20),
        SegmentToggle(
          options: [
            'OKR (${items.length})',
            'KPI (${monthlyItems.length})',
            'Aktivitas Lainnya (${noteItems.length})',
          ],
          selectedIndex: tab,
          onSelect: (i) => setState(() {
            _tab = i;
            _subTab = 0;
          }),
        ),
        const SizedBox(height: 16),
        if (tab == 0)
          _buildDailyTab(
            context,
            isAdmin,
            data,
            items,
            period,
            today: today,
            canEdit: canFillDate && canEditSelected,
            lockMessage: lockMessage,
            canEditMonth: canEditMonth,
            reviewOnly: reviewOnly,
          )
        else if (tab == 1)
          _buildAssignmentSection(
            context,
            isAdmin,
            title: 'KPI',
            subtitle: isAdmin
                ? 'Closing penjualan, client/area baru, persentase, target bulanan'
                : 'Isi saat ada closing / client baru; tercatat otomatis per bulan',
            assignments: monthlyItems,
            initialKind: 'project',
            emptyTitle: 'Belum ada KPI',
            emptyMessage: isAdmin
                ? 'Tambahkan indikator KPI untuk karyawan yang dipilih'
                : 'Admin belum menetapkan KPI',
            icon: Icons.insights_outlined,
            period: period,
            canEditMonth: canEditMonth,
            reviewOnly: reviewOnly,
          )
        else
          _buildAssignmentSection(
            context,
            isAdmin,
            title: 'Aktivitas Lainnya (di luar jobdesk)',
            subtitle: isAdmin
                ? 'Catatan bebas aktivitas di luar jobdesk'
                : 'Catatan kegiatan bebas; tercatat otomatis per bulan',
            assignments: noteItems,
            initialKind: 'note',
            emptyTitle: 'Belum ada aktivitas lainnya',
            emptyMessage: isAdmin
                ? 'Tambahkan indikator bertipe Catatan bebas untuk mencatat aktivitas di luar jobdesk'
                : 'Belum ada catatan aktivitas di luar jobdesk',
            icon: Icons.sticky_note_2_outlined,
            period: period,
            canEditMonth: canEditMonth,
            reviewOnly: reviewOnly,
          ),
      ],
    );
  }

  Widget _buildDailyTab(
    BuildContext context,
    bool isAdmin,
    KpiMonthData? data,
    List<KpiAssignment> items,
    KpiPeriod period, {
    required DateTime today,
    required bool canEdit,
    required String lockMessage,
    required bool canEditMonth,
    required bool reviewOnly,
  }) {
    final groups = _groupAssignments(items);
    final showGroupHeader =
        groups.length > 1 || groups.any((g) => g.id != '__umum__');
    final showHistory = _subTab == 1;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildTabHeader(
          context,
          isAdmin,
          title: 'OKR',
          subtitle: isAdmin
              ? 'Target harian, realisasi, dan kepatuhan'
              : 'Isi realisasi hari ini; hari yang terlewat tidak bisa ditambah',
          initialKind: 'daily_task',
        ),
        const SizedBox(height: 8),
        _buildSubToggle(context),
        const SizedBox(height: 12),
        if (items.isEmpty)
          _buildEmptyState(
            context,
            title: 'Belum ada OKR',
            message: isAdmin
                ? 'Tambahkan indikator bertipe OKR untuk karyawan yang dipilih'
                : 'Admin belum menetapkan OKR',
            icon: Icons.checklist_rounded,
          )
        else if (showHistory) ...[
          _KpiCalendarCard(
            month: DateTime(
              int.parse(_month.split('-')[0]),
              int.parse(_month.split('-')[1]),
              1,
            ),
            dailyEntries: _dailyEntryDates(data),
            startDate: _dailyStartDate(data),
            holidays: {
              for (final h in _holidays)
                WorkCalendar.dateOnly(h.date): h.name,
            },
            selectedDate: _selectedDate,
            today: today,
            onSelectDate: (d) => setState(() => _selectedDate = d),
          ),
          const SizedBox(height: 16),
          _KpiHistoryList(
            assignments: items,
            isAdmin: isAdmin,
            onDeleteEntry: _deleteEntry,
            emptyTitle: 'Belum ada riwayat',
            emptyMessage: 'Belum ada input OKR di bulan ini',
          ),
        ] else ...[
          _DailyFormCard(
            key: ValueKey(
              'daily-$_month-${_selectedEmployee?.username ?? 'me'}',
            ),
            items: items,
            date: _selectedDate,
            canEdit: canEdit,
            lockMessage: lockMessage,
            isToday: WorkCalendar.isSameDay(_selectedDate, today),
            reviewOnly: reviewOnly,
            onPickDate: isAdmin ? _pickDailyDate : null,
            onBackToToday: _goToTodayDate,
            onSaved: () => _load(keepData: true),
          ),
          if (_canViewTeam &&
              _dailyStatus != null &&
              _dailyStatus!.items.isNotEmpty) ...[
            const SizedBox(height: 16),
            _ComplianceCard(
              compliance: _dailyStatus!,
              onSelectEmployee: _selectEmployeeByUsername,
            ),
          ],
          const SizedBox(height: 16),
          for (final g in groups) ...[
            if (showGroupHeader) ...[
              _EntityGroupHeader(group: g, period: period),
              const SizedBox(height: 12),
            ],
            for (final a in g.assignments)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: _AssignmentCard(
                  assignment: a,
                  isAdmin: isAdmin,
                  isOwner:
                      a.username == SessionScope.userOf(context).username,
                  canEditMonth: canEditMonth,
                  period: period,
                  showEntries: false,
                  showAddButton: false,
                  onAdd: () => _addEntry(a),
                  onEditAssignment: () => _editAssignment(a),
                  onSetTarget: () => _setMonthlyTarget(a),
                  onDeleteEntry: _deleteEntry,
                  onDeleteAssignment: () => _deleteAssignment(a),
                ),
              ),
            const SizedBox(height: 8),
          ],
        ],
      ],
    );
  }

  Widget _buildAssignmentSection(
    BuildContext context,
    bool isAdmin, {
    required String title,
    required String subtitle,
    required List<KpiAssignment> assignments,
    required String initialKind,
    required String emptyTitle,
    required String emptyMessage,
    required IconData icon,
    required KpiPeriod period,
    required bool canEditMonth,
    required bool reviewOnly,
  }) {
    final groups = _groupAssignments(assignments);
    final showGroupHeader =
        groups.length > 1 || groups.any((g) => g.id != '__umum__');
    final today = WorkCalendar.dateOnly(DateTime.now());
    final currentUsername = SessionScope.userOf(context).username;
    final isNote = initialKind == 'note';
    final showHistory = _subTab == 1;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildTabHeader(
          context,
          isAdmin,
          title: title,
          subtitle: subtitle,
          initialKind: initialKind,
        ),
        const SizedBox(height: 8),
        _buildSubToggle(context),
        const SizedBox(height: 12),
        if (assignments.isEmpty)
          _buildEmptyState(
            context,
            title: emptyTitle,
            message: emptyMessage,
            icon: icon,
          )
        else if (showHistory)
          _KpiHistoryList(
            assignments: assignments,
            isAdmin: isAdmin,
            isNote: isNote,
            onDeleteEntry: _deleteEntry,
            emptyTitle: 'Belum ada riwayat',
            emptyMessage: isNote
                ? 'Belum ada aktivitas lainnya di bulan ini'
                : 'Belum ada input KPI di bulan ini',
          )
        else
          for (final g in groups) ...[
            if (showGroupHeader) ...[
              _EntityGroupHeader(group: g, period: period),
              const SizedBox(height: 12),
            ],
            for (final a in g.assignments)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: a.kind == 'note'
                    ? _DailyNotesCard(
                        key: ValueKey(
                          'notes-${a.id}-$_month-${_selectedEmployee?.username ?? 'me'}',
                        ),
                        assignment: a,
                        date: isAdmin ? _selectedDate : today,
                        today: today,
                        isAdmin: isAdmin,
                        canEditMonth: canEditMonth,
                        reviewOnly: reviewOnly,
                        showHistory: false,
                        onPickDate: isAdmin ? _pickDailyDate : null,
                        onSaved: () => _load(keepData: true),
                        onEditAssignment: () => _editAssignment(a),
                        onDeleteAssignment: () => _deleteAssignment(a),
                        onDeleteEntry: _deleteEntry,
                        canEdit: isAdmin ||
                            (a.username == currentUsername && canEditMonth),
                      )
                    : _AssignmentCard(
                        assignment: a,
                        isAdmin: isAdmin,
                        isOwner: a.username == currentUsername,
                        canEditMonth: canEditMonth,
                        period: period,
                        showEntries: false,
                        onAdd: () => _addEntry(a),
                        onEditAssignment: () => _editAssignment(a),
                        onSetTarget: () => _setMonthlyTarget(a),
                        onDeleteEntry: _deleteEntry,
                        onDeleteAssignment: () => _deleteAssignment(a),
                      ),
              ),
            const SizedBox(height: 8),
          ],
      ],
    );
  }

  Widget _buildSubToggle(BuildContext context) {
    return SegmentToggle(
      options: const ['Hari Ini', 'Riwayat'],
      selectedIndex: _subTab.clamp(0, 1),
      onSelect: (i) => setState(() => _subTab = i),
    );
  }

  Widget _buildTabHeader(
    BuildContext context,
    bool isAdmin, {
    required String title,
    required String subtitle,
    required String initialKind,
  }) {
    final textTheme = Theme.of(context).textTheme;
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: textTheme.titleMedium),
              const SizedBox(height: 2),
              Text(subtitle, style: textTheme.bodySmall),
            ],
          ),
        ),
        if (isAdmin) ...[
          const SizedBox(width: 12),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              minimumSize: const Size(0, 40),
              padding: const EdgeInsets.symmetric(horizontal: 14),
            ),
            onPressed: _selectedEmployee == null
                ? null
                : () => _createAssignment(initialKind),
            icon: const Icon(Icons.add_rounded, size: 18),
            label: const Text('Tambah'),
          ),
        ],
      ],
    );
  }

  Widget _buildEmptyState(
    BuildContext context, {
    required String title,
    required String message,
    required IconData icon,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: context.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: context.border),
      ),
      child: EmptyState(
        icon: icon,
        title: title,
        message: message,
      ),
    );
  }

  Widget _buildReviewBanner(BuildContext context, String name) {
    final textTheme = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: context.accentSubtle,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: context.accentText.withValues(alpha: 0.25),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.visibility_outlined,
            size: 18,
            color: context.accentText,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Mode review · Anda hanya dapat melihat KPI $name. '
              'Hanya pemilik KPI atau Super Admin yang dapat mengisi/mengubah.',
              style: textTheme.bodySmall?.copyWith(
                color: context.ink,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHero(BuildContext context, bool isAdmin) {
    final textTheme = Theme.of(context).textTheme;
    final now = DateTime.now();
    final isCurrent = _month == kpiMonthParam(now);

    return Container(
      decoration: BoxDecoration(
        color: context.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: context.border),
      ),
      padding: const EdgeInsets.fromLTRB(16, 12, 8, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Periode',
                      style: textTheme.bodySmall?.copyWith(
                        color: context.inkSecondary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(_monthLabel(), style: textTheme.titleMedium),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Bulan sebelumnya',
                onPressed: () => _changeMonth(-1),
                icon: const Icon(Icons.chevron_left_rounded),
              ),
              IconButton(
                tooltip: 'Bulan berikutnya',
                onPressed: () => _changeMonth(1),
                icon: const Icon(Icons.chevron_right_rounded),
              ),
            ],
          ),
          if (!isCurrent)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  style: TextButton.styleFrom(
                    padding: EdgeInsets.zero,
                    minimumSize: const Size(0, 32),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: _goToCurrentMonth,
                  child: const Text('Kembali ke bulan ini'),
                ),
              ),
            ),
          if (_canViewTeam) ...[
            const SizedBox(height: 12),
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: DropdownButtonFormField<String>(
                key: ValueKey(_selectedEmployee?.username ?? ''),
                initialValue: _selectedEmployee?.username,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Karyawan'),
                items: [
                  for (final e in _employees)
                    DropdownMenuItem(
                      value: e.username,
                      child: Text(e.fullName, overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: _employees.isEmpty
                    ? null
                    : (v) {
                        setState(() {
                          _selectedEmployee = _employees
                              .where((e) => e.username == v)
                              .firstOrNull;
                          _tabInitialized = false;
                        });
                        _load(keepData: true);
                      },
              ),
            ),
            const SizedBox(height: 4),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                TextButton.icon(
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    minimumSize: const Size(0, 32),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: _openOverview,
                  icon: const Icon(Icons.groups_2_outlined, size: 18),
                  label: const Text('Rekap karyawan'),
                ),
                if (isAdmin)
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      minimumSize: const Size(0, 32),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    onPressed: _openTemplates,
                    icon: const Icon(Icons.dashboard_customize_outlined, size: 18),
                    label: const Text('Template KPI'),
                  ),
                if (isAdmin)
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      minimumSize: const Size(0, 32),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    onPressed: _openHolidays,
                    icon: const Icon(Icons.event_busy_outlined, size: 18),
                    label: const Text('Hari libur'),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

}

class _ErrorPanel extends StatelessWidget {
  const _ErrorPanel({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: context.dangerSubtle,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: context.danger.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.error_outline_rounded,
                color: context.danger,
                size: 18,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  message,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: context.danger,
                      ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          TextButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh_rounded, size: 18),
            label: const Text('Coba lagi'),
          ),
        ],
      ),
    );
  }
}

class _ProgressBar extends StatelessWidget {
  const _ProgressBar({required this.value});
  final double value;

  @override
  Widget build(BuildContext context) {
    final v = value.isNaN ? 0.0 : value.clamp(0.0, 1.0).toDouble();
    return ClipRRect(
      borderRadius: BorderRadius.circular(4),
      child: LinearProgressIndicator(
        value: v,
        minHeight: 6,
        backgroundColor: context.border.withValues(alpha: 0.6),
        valueColor: AlwaysStoppedAnimation<Color>(context.accentText),
      ),
    );
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: context.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: context.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: context.inkSecondary,
                ),
          ),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    fontSize: 22,
                    color: context.ink,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SummaryTiles extends StatelessWidget {
  const _SummaryTiles({required this.assignments, this.period});
  final List<KpiAssignment> assignments;
  final KpiPeriod? period;

  @override
  Widget build(BuildContext context) {
    var closingTotal = 0;
    var hasProject = false;
    var clientCount = 0;
    var clientTarget = 0.0;
    var hasClient = false;
    var dailyDone = 0;
    var dailyTotal = 0;
    var dailyActual = 0.0;
    var dailyTarget = 0.0;
    var hasDaily = false;
    double? percentValue;

    for (final a in assignments) {
      final metric = kpiMetricOf(a, period: period);
      switch (a.kind) {
        case 'project':
          hasProject = true;
          closingTotal += metric.actual.round();
          break;
        case 'client':
          hasClient = true;
          clientCount += metric.inputCount;
          clientTarget += metric.target;
          break;
        case 'percent_admin':
          if (a.entries.isNotEmpty) percentValue = a.entries.first.percentValue;
          break;
        case 'daily_task':
          hasDaily = true;
          dailyTotal += metric.inputCount;
          dailyDone += a.entries.where((e) => e.isDone).length;
          dailyActual += metric.actual;
          dailyTarget += metric.target;
          break;
      }
    }

    final score = kpiScoreOf(assignments, period: period);
    final targetCount = kpiTargetCount(assignments, period: period);
    final achievedCount = kpiAchievedCount(assignments, period: period);

    final tiles = <Widget>[
      _StatTile(label: 'Indikator', value: '${assignments.length}'),
      if (score != null)
        _StatTile(label: 'Skor KPI', value: formatPercent(score)),
      if (targetCount > 0)
        _StatTile(label: 'Tercapai', value: '$achievedCount/$targetCount'),
      if (hasProject)
        _StatTile(label: 'Total closing', value: formatRupiah(closingTotal)),
      if (hasClient)
        _StatTile(
          label: 'Client baru',
          value: clientTarget > 0
              ? '$clientCount/${formatNumber(clientTarget)}'
              : '$clientCount',
        ),
      if (hasDaily)
        _StatTile(
          label: 'OKR',
          value: dailyTarget > 0
              ? '${formatNumber(dailyActual)}/${formatNumber(dailyTarget)}'
              : '$dailyDone/$dailyTotal selesai',
        ),
      if (percentValue != null)
        _StatTile(
          label: 'Keuntungan',
          value: formatPercent(percentValue),
        ),
    ];

    if (tiles.isEmpty) return const SizedBox.shrink();

    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        final cols = w >= 720 ? 3 : 2;
        const spacing = 12.0;
        final itemWidth = (w - spacing * (cols - 1)) / cols;
        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: [
            for (final t in tiles) SizedBox(width: itemWidth, child: t),
          ],
        );
      },
    );
  }
}

class _MiniStat extends StatelessWidget {
  const _MiniStat({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 20, bottom: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: context.inkSecondary,
                  fontSize: 12,
                ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
          ),
        ],
      ),
    );
  }
}

/// Form "Tugas hari ini": semua indikator tugas harian diisi sekaligus untuk
/// satu tanggal lalu disimpan dengan satu tombol.
class _DailyFormCard extends StatefulWidget {
  const _DailyFormCard({
    super.key,
    required this.items,
    required this.date,
    required this.canEdit,
    required this.lockMessage,
    required this.isToday,
    this.reviewOnly = false,
    required this.onPickDate,
    required this.onBackToToday,
    required this.onSaved,
  });

  final List<KpiAssignment> items;
  final DateTime date;
  final bool canEdit;
  final String lockMessage;
  final bool isToday;

  /// Mode review (Manager/BOD melihat KPI karyawan lain): hanya baca.
  final bool reviewOnly;
  final VoidCallback? onPickDate;
  final VoidCallback onBackToToday;
  final Future<void> Function() onSaved;

  @override
  State<_DailyFormCard> createState() => _DailyFormCardState();
}

class _DailyFormCardState extends State<_DailyFormCard> {
  final Map<String, TextEditingController> _controllers = {};
  final Map<String, bool> _done = {};
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _syncFromWidget();
  }

  @override
  void didUpdateWidget(covariant _DailyFormCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.date != widget.date ||
        _signature(oldWidget.items, oldWidget.date) !=
            _signature(widget.items, widget.date)) {
      _syncFromWidget();
    }
  }

  @override
  void dispose() {
    for (final c in _controllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  String _signature(List<KpiAssignment> items, DateTime date) {
    final parts = <String>[];
    for (final a in items) {
      final e = kpiEntryForDate(a, date);
      parts.add(
        '${a.id}:${a.title}:${a.dailyTarget}:${e?.id}:${e?.actualValue}:${e?.isDone}:${e?.targetValue}',
      );
    }
    return parts.join('|');
  }

  void _syncFromWidget() {
    final ids = widget.items.map((e) => e.id).toSet();
    final removed = _controllers.keys.where((k) => !ids.contains(k)).toList();
    for (final id in removed) {
      _controllers.remove(id)?.dispose();
      _done.remove(id);
    }
    for (final a in widget.items) {
      final entry = kpiEntryForDate(a, widget.date);
      final ctrl = _controllers.putIfAbsent(a.id, () => TextEditingController());
      final v = entry?.actualValue;
      ctrl.text = v == null ? '' : formatNumber(v);
      _done[a.id] = entry?.isDone ?? false;
    }
    _error = null;
  }

  double _targetFor(KpiAssignment a) {
    if (a.dailyTarget != null && a.dailyTarget! > 0) return a.dailyTarget!;
    final e = kpiEntryForDate(a, widget.date);
    return e?.targetValue ?? 0;
  }

  Future<void> _save() async {
    final toSave = <KpiAssignment>[];
    for (final a in widget.items) {
      final target = _targetFor(a);
      final text = _controllers[a.id]?.text.trim() ?? '';
      if (target > 0) {
        if (text.isEmpty) continue;
      } else {
        if (_done[a.id] != true) continue;
      }
      toSave.add(a);
    }
    if (toSave.isEmpty) {
      setState(() => _error = 'Isi minimal satu indikator terlebih dahulu.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final deps = AppScope.of(context);
      final user = SessionScope.userOf(context);
      final dateParam = kpiDateParam(widget.date);
      final monthParam = kpiMonthParam(widget.date);
      for (final a in toSave) {
        final existing = kpiEntryForDate(a, widget.date);
        final target = _targetFor(a);
        final actual = target > 0
            ? double.tryParse(
                (_controllers[a.id]?.text ?? '')
                    .replaceAll('.', '')
                    .replaceAll(',', '.')
                    .trim(),
              )
            : null;
        final done =
            target > 0 ? ((actual ?? 0) >= target) : (_done[a.id] ?? false);
        await deps.kpi.addEntry(
          actor: user,
          assignmentId: a.id,
          month: monthParam,
          note: existing?.note ?? '',
          entryDate: dateParam,
          targetValue: target > 0 ? target : null,
          actualValue: target > 0 ? actual : existing?.actualValue,
          isDone: done,
        );
      }
      if (!mounted) return;
      setState(() => _saving = false);
      await widget.onSaved();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'OKR ${DateFormatId.dayMonthYear(widget.date)} tersimpan',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  Widget _buildRow(BuildContext context, KpiAssignment a) {
    final style = kpiKindStyle(context, a.kind);
    final textTheme = Theme.of(context).textTheme;
    final target = _targetFor(a);
    final hasTarget = target > 0;
    final entity = a.entityName ?? '';

    if (widget.reviewOnly) {
      final saved = kpiEntryForDate(a, widget.date);
      final actual = saved?.actualValue;
      final done = saved?.isDone ?? false;
      final reached = hasTarget && actual != null && actual >= target;
      final String statusText;
      if (saved == null) {
        statusText = hasTarget
            ? 'Target ${formatNumber(target)} · belum ada input'
            : 'Belum ada input';
      } else if (hasTarget) {
        statusText =
            'Target ${formatNumber(target)} · Realisasi ${actual == null ? '-' : formatNumber(actual)}';
      } else {
        statusText = done ? 'Selesai' : 'Belum selesai';
      }
      final ok = hasTarget ? reached : done;
      return Container(
        margin: const EdgeInsets.only(top: 8),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: context.surfaceMuted,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          children: [
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: context.surface,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: context.border),
              ),
              child: Icon(style.icon, size: 17, color: context.inkSecondary),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    entity.isEmpty ? a.title : '${a.title} · $entity',
                    style: textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    statusText,
                    style: textTheme.bodySmall?.copyWith(
                      color: saved != null && ok
                          ? context.success
                          : context.inkSecondary,
                    ),
                  ),
                ],
              ),
            ),
            if (saved != null) ...[
              const SizedBox(width: 8),
              Icon(
                ok
                    ? Icons.check_circle_rounded
                    : Icons.radio_button_unchecked_rounded,
                size: 18,
                color: ok ? context.success : context.inkTertiary,
              ),
            ],
          ],
        ),
      );
    }

    final ctrl = _controllers[a.id]!;
    final actual = hasTarget
        ? double.tryParse(
            ctrl.text.replaceAll('.', '').replaceAll(',', '.').trim(),
          )
        : null;
    final achieved = hasTarget && actual != null && actual >= target;

    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: context.surfaceMuted,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: context.surface,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: context.border),
            ),
            child: Icon(style.icon, size: 17, color: context.inkSecondary),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  entity.isEmpty ? a.title : '${a.title} · $entity',
                  style: textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  hasTarget
                      ? (achieved
                          ? 'Target ${formatNumber(target)} · tercapai'
                          : 'Target ${formatNumber(target)}')
                      : 'Centang bila selesai',
                  style: textTheme.bodySmall?.copyWith(
                    color: achieved ? context.success : context.inkSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (hasTarget)
            SizedBox(
              width: 80,
              child: TextField(
                controller: ctrl,
                enabled: widget.canEdit && !_saving,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                textAlign: TextAlign.center,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  isDense: true,
                  labelText: 'Hasil',
                  contentPadding:
                      EdgeInsets.symmetric(horizontal: 8, vertical: 12),
                ),
              ),
            )
          else
            Checkbox(
              value: _done[a.id] ?? false,
              onChanged: widget.canEdit && !_saving
                  ? (v) => setState(() => _done[a.id] = v == true)
                  : null,
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final filledCount = widget.items
        .where((a) => kpiEntryForDate(a, widget.date) != null)
        .length;
    final allFilled =
        widget.items.isNotEmpty && filledCount == widget.items.length;

    return Container(
      decoration: BoxDecoration(
        color: context.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: context.border),
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          'OKR hari ini',
                          style: textTheme.titleMedium,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          allFilled
                              ? 'Tersimpan'
                              : (filledCount > 0
                                  ? '$filledCount/${widget.items.length} terisi'
                                  : 'Belum diisi'),
                          style: textTheme.bodySmall?.copyWith(
                            color: allFilled
                                ? context.success
                                : context.warning,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      DateFormatId.longDate(widget.date),
                      style: textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              if (widget.onPickDate != null)
                IconButton(
                  tooltip: 'Pilih tanggal',
                  visualDensity: VisualDensity.compact,
                  onPressed: _saving ? null : widget.onPickDate,
                  icon: Icon(
                    Icons.event_outlined,
                    size: 20,
                    color: context.inkSecondary,
                  ),
                ),
            ],
          ),
          if (!widget.isToday)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                style: TextButton.styleFrom(
                  padding: EdgeInsets.zero,
                  minimumSize: const Size(0, 32),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                onPressed: widget.onBackToToday,
                child: const Text('Kembali ke hari ini'),
              ),
            ),
          if (!widget.canEdit && !widget.reviewOnly)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                widget.lockMessage,
                style: textTheme.bodySmall?.copyWith(color: context.danger),
              ),
            ),
          const SizedBox(height: 4),
          for (final a in widget.items) _buildRow(context, a),
          if (!widget.reviewOnly && _error != null) ...[
            const SizedBox(height: 12),
            FormErrorBanner(message: _error!),
          ],
          if (!widget.reviewOnly) ...[
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: (_saving || !widget.canEdit) ? null : _save,
              icon: _saving
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.save_outlined, size: 18),
              label: Text(_saving ? 'Menyimpan…' : 'Simpan OKR hari ini'),
            ),
          ],
        ],
      ),
    );
  }
}

/// Kalender kecil status pengisian KPI harian dalam satu bulan.
class _KpiCalendarCard extends StatelessWidget {
  const _KpiCalendarCard({
    required this.month,
    required this.dailyEntries,
    required this.startDate,
    required this.holidays,
    required this.selectedDate,
    required this.today,
    required this.onSelectDate,
  });

  final DateTime month; // tanggal 1
  final Map<DateTime, int> dailyEntries;
  final DateTime? startDate;
  final Map<DateTime, String> holidays;
  final DateTime selectedDate;
  final DateTime today;
  final ValueChanged<DateTime> onSelectDate;

  static const _weekdays = ['Sen', 'Sel', 'Rab', 'Kam', 'Jum', 'Sab', 'Min'];

  @override
  Widget build(BuildContext context) {
    final daysInMonth = DateTime(month.year, month.month + 1, 0).day;
    final leading = month.weekday - 1; // Senin = 0
    final totalCells = ((leading + daysInMonth) / 7).ceil() * 7;

    final rows = <Widget>[];
    for (var rowStart = 0; rowStart < totalCells; rowStart += 7) {
      rows.add(
        Padding(
          padding: EdgeInsets.only(top: rowStart == 0 ? 0 : 6),
          child: Row(
            children: [
              for (var i = rowStart; i < rowStart + 7; i++) ...[
                if (i > rowStart) const SizedBox(width: 6),
                Expanded(child: _cell(context, i - leading, daysInMonth)),
              ],
            ],
          ),
        ),
      );
    }

    final textTheme = Theme.of(context).textTheme;
    return Container(
      decoration: BoxDecoration(
        color: context.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: context.border),
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Status pengisian harian',
                  style: textTheme.titleMedium,
                ),
              ),
              _LegendDot(color: context.success, label: 'Terisi'),
              const SizedBox(width: 12),
              _LegendDot(color: context.danger, label: 'Terlewat'),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              for (var i = 0; i < 7; i++)
                Expanded(
                  child: Center(
                    child: Text(
                      _weekdays[i],
                      style: textTheme.bodySmall?.copyWith(
                        fontSize: 12,
                        color: i >= 5
                            ? context.inkTertiary
                            : context.inkSecondary,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          ...rows,
          const SizedBox(height: 10),
          Text(
            'Ketuk tanggal untuk melihat atau mengisi KPI hari tersebut',
            style: textTheme.bodySmall?.copyWith(fontSize: 12),
          ),
        ],
      ),
    );
  }

  Widget _cell(BuildContext context, int dayOffset, int daysInMonth) {
    if (dayOffset < 0 || dayOffset >= daysInMonth) {
      return const SizedBox(height: 36);
    }
    final date = DateTime(month.year, month.month, dayOffset + 1);
    final isFuture = date.isAfter(today);
    final isWeekend = WorkCalendar.isWeekend(date);
    final holidayName = holidays[date];
    final isHoliday = holidayName != null;
    final beforeStart =
        startDate != null && date.isBefore(startDate!);
    final filled = dailyEntries[date] != null;
    final isToday = WorkCalendar.isSameDay(date, today);
    final selected = WorkCalendar.isSameDay(date, selectedDate);

    Color bg;
    Color fg;
    String statusLabel;
    if (filled) {
      bg = context.successSubtle;
      fg = context.success;
      statusLabel = 'terisi';
    } else if (isFuture || isWeekend || isHoliday || beforeStart) {
      bg = context.surfaceMuted;
      fg = context.inkTertiary;
      statusLabel = isHoliday
          ? 'libur: $holidayName'
          : (isFuture ? 'mendatang' : 'libur');
    } else if (isToday) {
      bg = context.warningSubtle;
      fg = context.warning;
      statusLabel = 'belum diisi';
    } else {
      bg = context.dangerSubtle;
      fg = context.danger;
      statusLabel = 'terlewat';
    }

    return Semantics(
      button: !isFuture,
      label: '${date.day} ${DateFormatId.monthName(date.month)}, $statusLabel',
      child: InkWell(
        borderRadius: BorderRadius.circular(6),
        onTap: isFuture ? null : () => onSelectDate(date),
        child: Container(
          height: 36,
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(
              color: selected
                  ? context.accentText
                  : (isToday
                      ? context.accentText.withValues(alpha: 0.5)
                      : Colors.transparent),
              width: selected ? 1.6 : 1,
            ),
          ),
          alignment: Alignment.center,
          child: Text(
            '${date.day}',
            style: TextStyle(
              color: fg,
              fontWeight: FontWeight.w600,
              fontSize: 12.5,
              height: 1.1,
            ),
          ),
        ),
      ),
    );
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({required this.color, required this.label});
  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 4),
        Text(
          label,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(fontSize: 12),
        ),
      ],
    );
  }
}

/// Kepatuhan pengisian KPI harian karyawan (khusus admin).
class _ComplianceCard extends StatelessWidget {
  const _ComplianceCard({
    required this.compliance,
    required this.onSelectEmployee,
  });
  final KpiDailyCompliance compliance;
  final void Function(String username) onSelectEmployee;

  @override
  Widget build(BuildContext context) {
    final items = compliance.items;
    final complete = items.where((e) => e.isComplete).length;
    final date = DateTime.tryParse(compliance.date);
    final textTheme = Theme.of(context).textTheme;
    return Container(
      decoration: BoxDecoration(
        color: context.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: context.border),
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Kepatuhan OKR', style: textTheme.titleMedium),
                    const SizedBox(height: 2),
                    Text(
                      date == null
                          ? 'Hari ini'
                          : '${DateFormatId.dayMonthYear(date)} · ketuk nama untuk lihat KPI',
                      style: textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              Text(
                '$complete/${items.length} sudah isi',
                style: textTheme.bodySmall?.copyWith(
                  color: complete == items.length
                      ? context.success
                      : context.warning,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          for (final it in items)
            InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => onSelectEmployee(it.username),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
                child: Row(
                  children: [
                    Icon(
                      it.isComplete
                          ? Icons.check_circle_rounded
                          : Icons.radio_button_unchecked_rounded,
                      size: 18,
                      color: it.isComplete
                          ? context.success
                          : context.inkTertiary,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        it.fullName,
                        style: textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    Text(
                      it.isComplete ? 'Sudah' : '${it.filled}/${it.total}',
                      style: textTheme.bodySmall?.copyWith(
                        color: it.isComplete
                            ? context.success
                            : context.inkSecondary,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 18,
                      color: context.inkTertiary,
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _KpiGroup {
  const _KpiGroup({
    required this.id,
    required this.name,
    required this.assignments,
  });
  final String id;
  final String name;
  final List<KpiAssignment> assignments;
}

/// Header grup per perusahaan: nama perusahaan + ringkasan target/progress.
class _EntityGroupHeader extends StatelessWidget {
  const _EntityGroupHeader({required this.group, this.period});
  final _KpiGroup group;
  final KpiPeriod? period;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    var currencyTarget = 0.0;
    var currencyActual = 0.0;
    var clientTarget = 0.0;
    var clientActual = 0.0;
    var countTarget = 0.0;
    var countActual = 0.0;

    for (final a in group.assignments) {
      final m = kpiMetricOf(a, period: period);
      if (a.kind == 'project' || a.kind == 'monthly_target') {
        currencyTarget += m.target;
        currencyActual += m.actual;
      } else if (a.kind == 'client') {
        clientTarget += m.target;
        clientActual += m.actual;
      } else if (a.kind == 'daily_task') {
        countTarget += m.target;
        countActual += m.actual;
      }
    }

    final isUmum = group.id == '__umum__';
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: context.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: context.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                isUmum
                    ? Icons.person_outline_rounded
                    : Icons.apartment_rounded,
                size: 18,
                color: context.inkSecondary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  group.name,
                  style: textTheme.titleMedium,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Text(
                '${group.assignments.length} indikator',
                style: textTheme.bodySmall,
              ),
            ],
          ),
          if (currencyTarget > 0) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Closing ${formatRupiah(currencyActual)} dari ${formatRupiah(currencyTarget)}',
                    style: textTheme.bodySmall?.copyWith(
                      color: context.ink,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  formatPercent(currencyActual / currencyTarget * 100),
                  style: textTheme.bodySmall?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: context.accentText,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            _ProgressBar(value: currencyActual / currencyTarget),
          ] else if (currencyActual > 0) ...[
            const SizedBox(height: 12),
            Text(
              'Closing ${formatRupiah(currencyActual)}',
              style: textTheme.bodySmall?.copyWith(
                color: context.ink,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
          if (clientTarget > 0) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Client baru ${formatNumber(clientActual)} dari ${formatNumber(clientTarget)}',
                    style: textTheme.bodySmall?.copyWith(
                      color: context.ink,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  formatPercent(clientActual / clientTarget * 100),
                  style: textTheme.bodySmall?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: context.accentText,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            _ProgressBar(value: clientActual / clientTarget),
          ],
          if (countTarget > 0) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Aktivitas ${formatNumber(countActual)} dari ${formatNumber(countTarget)}',
                    style: textTheme.bodySmall?.copyWith(
                      color: context.ink,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  formatPercent(countActual / countTarget * 100),
                  style: textTheme.bodySmall?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: context.accentText,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            _ProgressBar(value: countActual / countTarget),
          ],
        ],
      ),
    );
  }
}

class _AssignmentCard extends StatelessWidget {
  const _AssignmentCard({
    required this.assignment,
    required this.isAdmin,
    required this.isOwner,
    required this.canEditMonth,
    this.period,
    this.showEntries = true,
    this.showAddButton = true,
    required this.onAdd,
    required this.onEditAssignment,
    required this.onSetTarget,
    required this.onDeleteEntry,
    required this.onDeleteAssignment,
  });

  final KpiAssignment assignment;
  final bool isAdmin;
  final bool isOwner;
  final bool canEditMonth;
  final KpiPeriod? period;

  /// Tampilkan daftar entri ("Riwayat input") di dalam kartu.
  final bool showEntries;

  /// Tampilkan tombol tambah entri di dalam kartu.
  final bool showAddButton;
  final VoidCallback onAdd;
  final VoidCallback onEditAssignment;
  final VoidCallback onSetTarget;
  final void Function(KpiEntry) onDeleteEntry;
  final VoidCallback onDeleteAssignment;

  bool get _canEdit {
    if (assignment.kind == 'percent_admin') return isAdmin;
    if (isAdmin) return true;
    return isOwner && canEditMonth;
  }

  List<KpiEntry> get _visibleEntries {
    if (assignment.kind == 'monthly_target' ||
        assignment.kind == 'project' ||
        assignment.kind == 'client') {
      return assignment.entries.where((e) => e.note != '__target__').toList();
    }
    return assignment.entries;
  }

  @override
  Widget build(BuildContext context) {
    final style = kpiKindStyle(context, assignment.kind);
    final textTheme = Theme.of(context).textTheme;
    final visible = _visibleEntries;
    final status = kpiStatusOf(assignment, period: period);
    final statusColor = kpiStatusColor(context, status);

    return Container(
      decoration: BoxDecoration(
        color: context.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: context.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 8, 0),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: context.surfaceMuted,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(
                    style.icon,
                    size: 18,
                    color: context.inkSecondary,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        assignment.title,
                        style: textTheme.bodyLarge?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          if (style.badge.isNotEmpty) ...[
                            StatusChip(
                              label: style.badge,
                              tone: style.badgeTone,
                            ),
                            const SizedBox(width: 6),
                          ],
                          Expanded(
                            child: Text(
                              assignment.kind == 'daily_task' &&
                                      assignment.hasDailyTarget
                                  ? 'Target ${formatNumber(assignment.dailyTarget!)}/hari · '
                                      'total bulanan otomatis'
                                  : style.label,
                              style: textTheme.bodySmall,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Container(
                            width: 6,
                            height: 6,
                            decoration: BoxDecoration(
                              color: statusColor,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            kpiStatusLabel(status),
                            style: textTheme.bodySmall?.copyWith(
                              color: statusColor,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                if (isAdmin)
                  IconButton(
                    tooltip: 'Ubah indikator',
                    visualDensity: VisualDensity.compact,
                    onPressed: onEditAssignment,
                    icon: Icon(
                      Icons.edit_outlined,
                      size: 18,
                      color: context.inkSecondary,
                    ),
                  ),
                if (isAdmin)
                  IconButton(
                    tooltip: 'Hapus indikator',
                    visualDensity: VisualDensity.compact,
                    onPressed: onDeleteAssignment,
                    icon: Icon(
                      Icons.delete_outline_rounded,
                      size: 18,
                      color: context.inkSecondary,
                    ),
                  )
                else
                  const SizedBox(width: 8),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
            child: _metricBlock(context),
          ),
          if (showEntries) ...[
            const SizedBox(height: 8),
            if (visible.isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                child: Row(
                  children: [
                    Text(
                      'Riwayat input',
                      style: textTheme.bodySmall?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: context.inkSecondary,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      '${visible.length} entri',
                      style: textTheme.bodySmall?.copyWith(fontSize: 12),
                    ),
                  ],
                ),
              ),
              for (final e in visible) _entryRow(context, e),
              const SizedBox(height: 8),
            ] else
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: Text(
                  'Belum ada input untuk bulan ini',
                  style: textTheme.bodySmall,
                ),
              ),
          ],
          if (showAddButton)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              child: _canEdit
                  ? SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 44),
                        ),
                        onPressed: onAdd,
                        icon: const Icon(Icons.add_rounded, size: 18),
                        label: Text(style.addLabel),
                      ),
                    )
                  : Text(
                      (!isAdmin && !isOwner)
                          ? 'Mode review — hanya dapat dilihat'
                          : (assignment.kind == 'percent_admin'
                              ? 'Indikator ini diisi oleh admin / manajemen'
                              : (!canEditMonth
                                  ? 'Bulan yang sudah lewat tidak bisa diisi lagi'
                                  : 'Indikator ini diisi oleh admin / manajemen')),
                      style: textTheme.bodySmall,
                    ),
            ),
        ],
      ),
    );
  }

  Widget _metricBlock(BuildContext context) {
    final entries = assignment.entries;
    final textTheme = Theme.of(context).textTheme;
    final metric = kpiMetricOf(assignment, period: period);
    final target = metric.target;
    final figureStyle = textTheme.titleMedium?.copyWith(
      fontWeight: FontWeight.w600,
      fontSize: 24,
      color: context.ink,
      height: 1.15,
      fontFeatures: const [FontFeature.tabularFigures()],
    );

    Widget targetButton() =>
        isAdmin ? _adminTargetButton(context, target > 0) : const SizedBox.shrink();

    Widget percentPill(double pct) => Text(
          formatPercent(pct * 100),
          style: textTheme.bodyMedium?.copyWith(
            fontWeight: FontWeight.w600,
            color: context.accentText,
          ),
        );

    if (assignment.kind == 'project') {
      final projectEntries =
          entries.where((e) => e.note != '__target__').toList();
      final total = projectEntries.fold<int>(0, (s, e) => s + e.amount);
      final pct = metric.progress;
      final remaining = target > 0
          ? (target - total).clamp(0, double.infinity).toDouble()
          : 0.0;
      final avg =
          projectEntries.isEmpty ? 0 : (total / projectEntries.length).round();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Total closing', style: textTheme.bodySmall),
                    const SizedBox(height: 2),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(formatRupiah(total), style: figureStyle),
                    ),
                    if (target > 0) ...[
                      const SizedBox(height: 2),
                      Text(
                        'dari target ${formatRupiah(target)}',
                        style: textTheme.bodySmall,
                      ),
                    ],
                  ],
                ),
              ),
              if (pct != null) ...[
                const SizedBox(width: 12),
                percentPill(pct),
              ],
            ],
          ),
          if (pct != null) ...[
            const SizedBox(height: 10),
            _ProgressBar(value: pct),
          ],
          const SizedBox(height: 12),
          Wrap(
            children: [
              if (target > 0)
                _MiniStat(
                  label: 'Sisa target',
                  value: formatRupiah(remaining),
                ),
              _MiniStat(
                label: 'Rata-rata closing',
                value: projectEntries.isEmpty ? '-' : formatRupiah(avg),
              ),
              _MiniStat(
                label: 'Jumlah project',
                value: '${projectEntries.length}',
              ),
            ],
          ),
          targetButton(),
        ],
      );
    }

    if (assignment.kind == 'client') {
      final pct = metric.progress;
      final actual = metric.actual.round();
      final remaining = target > 0
          ? (target - metric.actual).clamp(0, double.infinity).toDouble()
          : 0.0;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text('$actual', style: figureStyle),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      target > 0
                          ? 'dari target ${formatNumber(target)} client/bulan'
                          : 'client / area baru',
                      style: textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              if (pct != null) ...[
                const SizedBox(width: 12),
                percentPill(pct),
              ],
            ],
          ),
          if (pct != null) ...[
            const SizedBox(height: 10),
            _ProgressBar(value: pct),
          ],
          if (target > 0) ...[
            const SizedBox(height: 12),
            Wrap(
              children: [
                _MiniStat(label: 'Target', value: formatNumber(target)),
                _MiniStat(label: 'Tercapai', value: '$actual'),
                _MiniStat(
                  label: 'Sisa',
                  value: formatNumber(remaining),
                ),
              ],
            ),
          ],
          targetButton(),
        ],
      );
    }

    if (assignment.kind == 'percent_admin') {
      final v = entries.isNotEmpty ? entries.first.percentValue : null;
      return Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(v == null ? '-' : formatPercent(v), style: figureStyle),
          const SizedBox(width: 8),
          Padding(
            padding: const EdgeInsets.only(bottom: 3),
            child: Text('tingkat keuntungan', style: textTheme.bodySmall),
          ),
        ],
      );
    }

    if (assignment.kind == 'daily_task') {
      final summary = kpiDailySummaryOf(assignment, period: period);
      final pct = summary.progress;
      final checklist = !assignment.hasDailyTarget;
      final wd = summary.workingDays;
      if (checklist) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${summary.achievedDays}/${summary.filledDays}',
                        style: figureStyle,
                      ),
                      const SizedBox(height: 2),
                      Text('hari selesai', style: textTheme.bodySmall),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      '${summary.filledDays}',
                      style: textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text('hari terisi', style: textTheme.bodySmall),
                  ],
                ),
              ],
            ),
          ],
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      pct == null ? '-' : formatPercent(pct * 100),
                      style: figureStyle,
                    ),
                    const SizedBox(height: 2),
                    Text('Pencapaian bulan ini', style: textTheme.bodySmall),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    formatNumber(summary.actual),
                    style: textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  Text('total bulan ini', style: textTheme.bodySmall),
                ],
              ),
            ],
          ),
          if (pct != null) ...[
            const SizedBox(height: 10),
            _ProgressBar(value: pct),
          ],
          const SizedBox(height: 12),
          Wrap(
            children: [
              _MiniStat(
                label: wd > 0
                    ? 'Target bulanan ($wd hari kerja)'
                    : 'Total target',
                value: formatNumber(summary.target),
              ),
              _MiniStat(
                label: 'Hari terisi',
                value: wd > 0
                    ? '${summary.filledDays}/$wd'
                    : '${summary.filledDays}',
              ),
              _MiniStat(
                label: 'Hari capai target',
                value: '${summary.achievedDays}/${summary.filledDays}',
              ),
            ],
          ),
        ],
      );
    }

    if (assignment.kind == 'monthly_target') {
      final actual = metric.actual;
      final pct = metric.progress;
      final remaining = target > 0
          ? (target - actual).clamp(0, double.infinity).toDouble()
          : 0.0;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(formatRupiah(actual), style: figureStyle),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      target > 0
                          ? 'dari target ${formatRupiah(target)}'
                          : 'Target belum diset admin',
                      style: textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              if (pct != null) ...[
                const SizedBox(width: 12),
                percentPill(pct),
              ],
            ],
          ),
          if (pct != null) ...[
            const SizedBox(height: 10),
            _ProgressBar(value: pct),
          ],
          const SizedBox(height: 12),
          Wrap(
            children: [
              _MiniStat(
                label: 'Target',
                value: target > 0 ? formatRupiah(target) : '-',
              ),
              _MiniStat(label: 'Realisasi', value: formatRupiah(actual)),
              _MiniStat(
                label: 'Sisa',
                value: target > 0 ? formatRupiah(remaining) : '-',
              ),
            ],
          ),
          targetButton(),
        ],
      );
    }

    // note
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text('${entries.length}', style: figureStyle),
        const SizedBox(width: 8),
        Padding(
          padding: const EdgeInsets.only(bottom: 3),
          child: Text('catatan tercatat', style: textTheme.bodySmall),
        ),
      ],
    );
  }

  Widget _adminTargetButton(BuildContext context, bool hasTarget) {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          style: TextButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
            minimumSize: const Size(0, 32),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          onPressed: onSetTarget,
          icon: const Icon(Icons.flag_outlined, size: 16),
          label: Text(hasTarget ? 'Ubah target bulanan' : 'Set target bulanan'),
        ),
      ),
    );
  }

  Widget _entryRow(BuildContext context, KpiEntry e) {
    final textTheme = Theme.of(context).textTheme;
    final Widget leading;
    final Widget content;
    Widget? trailing;

    switch (assignment.kind) {
      case 'project':
        leading = _entryIcon(context, Icons.work_outline_rounded);
        content = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              e.projectName,
              style: textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 1),
            Text(DateFormatId.shortDate(e.createdAt), style: textTheme.bodySmall),
          ],
        );
        trailing = Text(
          formatRupiah(e.amount),
          style: textTheme.bodyMedium?.copyWith(
            fontWeight: FontWeight.w600,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        );
        break;
      case 'client':
        leading = _entryIcon(context, Icons.person_outline_rounded);
        content = Text(
          e.clientName,
          style: textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
        );
        trailing = Text(DateFormatId.shortDate(e.createdAt), style: textTheme.bodySmall);
        break;
      case 'percent_admin':
        leading = _entryIcon(context, Icons.percent_rounded);
        content = Text(
          'Diisi oleh admin · ${DateFormatId.shortDate(e.createdAt)}',
          style: textTheme.bodySmall,
        );
        trailing = Text(
          e.percentValue == null ? '-' : formatPercent(e.percentValue!),
          style: textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
        );
        break;
      case 'daily_task':
        final date = e.entryDate ?? e.createdAt;
        leading = Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: context.surfaceMuted,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                '${date.day}',
                style: textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                  height: 1.1,
                ),
              ),
              Text(
                DateFormatId.monthShort(date),
                style: textTheme.bodySmall?.copyWith(fontSize: 10, height: 1.1),
              ),
            ],
          ),
        );
        final target = e.targetValue;
        final actual = e.actualValue;
        content = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (e.note.isNotEmpty)
              Text(
                e.note,
                style: textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
              ),
            const SizedBox(height: 1),
            Text(
              [
                if (target != null) 'Target ${formatNumber(target)}',
                if (actual != null) 'Realisasi ${formatNumber(actual)}',
              ].join('  ·  '),
              style: textTheme.bodySmall,
            ),
          ],
        );
        trailing = Icon(
          e.isDone
              ? Icons.check_circle_rounded
              : Icons.radio_button_unchecked_rounded,
          size: 18,
          color: e.isDone ? context.success : context.inkTertiary,
        );
        break;
      case 'monthly_target':
        leading = _entryIcon(context, Icons.add_circle_outline_rounded);
        content = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              formatRupiah(e.actualValue ?? 0),
              style: textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
            ),
            if (e.note.isNotEmpty)
              Text(e.note, style: textTheme.bodySmall),
            Text(DateFormatId.shortDate(e.createdAt), style: textTheme.bodySmall),
          ],
        );
        break;
      default:
        leading = _entryIcon(context, Icons.sticky_note_2_outlined);
        content = Text(e.note, style: textTheme.bodyMedium);
        trailing = Text(DateFormatId.shortDate(e.createdAt), style: textTheme.bodySmall);
    }

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(color: context.border.withValues(alpha: 0.8)),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          leading,
          const SizedBox(width: 10),
          Expanded(child: content),
          if (trailing != null) ...[
            const SizedBox(width: 10),
            Padding(padding: const EdgeInsets.only(top: 2), child: trailing),
          ],
          if (isAdmin)
            SizedBox(
              width: 32,
              height: 32,
              child: IconButton(
                tooltip: 'Hapus entri',
                padding: EdgeInsets.zero,
                iconSize: 18,
                onPressed: () => onDeleteEntry(e),
                icon: Icon(Icons.close_rounded, color: context.inkTertiary),
              ),
            )
          else
            const SizedBox(width: 8),
        ],
      ),
    );
  }

  Widget _entryIcon(BuildContext context, IconData icon) {
    return Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(
        color: context.surfaceMuted,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Icon(icon, size: 18, color: context.inkSecondary),
    );
  }
}

/// Kartu "Aktivitas Lainnya": daftar aktivitas per hari (bernomor), tiap
/// hari mulai kosong lagi. Karyawan hanya bisa mengisi hari ini; admin bisa
/// memilih tanggal lain dalam bulan yang dipilih.
class _DailyNotesCard extends StatefulWidget {
  const _DailyNotesCard({
    super.key,
    required this.assignment,
    required this.date,
    required this.today,
    required this.isAdmin,
    required this.canEditMonth,
    required this.canEdit,
    this.reviewOnly = false,
    this.showHistory = true,
    required this.onPickDate,
    required this.onSaved,
    required this.onEditAssignment,
    required this.onDeleteAssignment,
    required this.onDeleteEntry,
  });

  final KpiAssignment assignment;
  final DateTime date;
  final DateTime today;
  final bool isAdmin;
  final bool canEditMonth;
  final bool canEdit;

  /// Mode review (Manager/BOD melihat KPI karyawan lain): hanya baca.
  final bool reviewOnly;

  /// Tampilkan daftar "Riwayat aktivitas" di bawah form.
  final bool showHistory;
  final VoidCallback? onPickDate;
  final Future<void> Function() onSaved;
  final VoidCallback onEditAssignment;
  final VoidCallback onDeleteAssignment;
  final void Function(KpiEntry) onDeleteEntry;

  @override
  State<_DailyNotesCard> createState() => _DailyNotesCardState();
}

class _DailyNotesCardState extends State<_DailyNotesCard> {
  List<TextEditingController> _controllers = [];
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(covariant _DailyNotesCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.assignment.id != widget.assignment.id ||
        oldWidget.date != widget.date ||
        oldWidget.canEdit != widget.canEdit ||
        _signature(oldWidget.assignment) != _signature(widget.assignment)) {
      _sync();
    }
  }

  @override
  void dispose() {
    for (final c in _controllers) {
      c.dispose();
    }
    super.dispose();
  }

  String _signature(KpiAssignment a) => [
        for (final e in a.entries) '${e.id}:${e.entryDate}:${e.note}',
      ].join('|');

  void _disposeLater(List<TextEditingController> list) {
    if (list.isEmpty) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final c in list) {
        c.dispose();
      }
    });
  }

  void _sync() {
    final old = _controllers;
    _controllers = [];
    _disposeLater(old);
    final entries = kpiEntriesOnDate(widget.assignment, widget.date);
    for (final e in entries) {
      _controllers.add(TextEditingController(text: e.note));
    }
    if (widget.canEdit && _controllers.isEmpty) {
      _controllers.add(TextEditingController());
    }
    _error = null;
  }

  void _addRow() {
    setState(() => _controllers.add(TextEditingController()));
  }

  void _removeRow(TextEditingController c) {
    setState(() {
      _controllers.remove(c);
      _disposeLater([c]);
      if (widget.canEdit && _controllers.isEmpty) {
        _controllers.add(TextEditingController());
      }
    });
  }

  Future<void> _save() async {
    final items = [
      for (final c in _controllers)
        if (c.text.trim().isNotEmpty) c.text.trim(),
    ];
    if (items.isEmpty) {
      setState(() => _error = 'Isi minimal satu aktivitas terlebih dahulu.');
      return;
    }
    if (items.any((e) => e.length > 200)) {
      setState(() => _error = 'Aktivitas maksimal 200 karakter.');
      return;
    }
    if (items.length > 20) {
      setState(() => _error = 'Maksimal 20 aktivitas per hari.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final deps = AppScope.of(context);
      final user = SessionScope.userOf(context);
      await deps.kpi.saveDailyNotes(
        actor: user,
        assignmentId: widget.assignment.id,
        date: widget.date,
        items: items,
      );
      if (!mounted) return;
      setState(() => _saving = false);
      await widget.onSaved();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Aktivitas ${DateFormatId.dayMonthYear(widget.date)} tersimpan',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final style = kpiKindStyle(context, widget.assignment.kind);
    final status = kpiStatusOf(widget.assignment);
    final statusColor = kpiStatusColor(context, status);
    final groups = groupKpiEntriesByDate(widget.assignment.entries);
    final historyGroups = <DateTime, List<KpiEntry>>{
      for (final g in groups.entries)
        if (!widget.canEdit || !WorkCalendar.isSameDay(g.key, widget.date))
          g.key: g.value,
    };
    final isToday = WorkCalendar.isSameDay(widget.date, widget.today);

    return Container(
      decoration: BoxDecoration(
        color: context.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: context.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 8, 0),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: context.surfaceMuted,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(
                    style.icon,
                    size: 18,
                    color: context.inkSecondary,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.assignment.title,
                        style: textTheme.bodyLarge?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        (widget.assignment.entityName ?? '').isEmpty
                            ? style.label
                            : '${style.label} · ${widget.assignment.entityName}',
                        style: textTheme.bodySmall,
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Container(
                            width: 6,
                            height: 6,
                            decoration: BoxDecoration(
                              color: statusColor,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            kpiStatusLabel(status),
                            style: textTheme.bodySmall?.copyWith(
                              color: statusColor,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                if (widget.isAdmin)
                  IconButton(
                    tooltip: 'Ubah indikator',
                    visualDensity: VisualDensity.compact,
                    onPressed: widget.onEditAssignment,
                    icon: Icon(
                      Icons.edit_outlined,
                      size: 18,
                      color: context.inkSecondary,
                    ),
                  ),
                if (widget.isAdmin)
                  IconButton(
                    tooltip: 'Hapus indikator',
                    visualDensity: VisualDensity.compact,
                    onPressed: widget.onDeleteAssignment,
                    icon: Icon(
                      Icons.delete_outline_rounded,
                      size: 18,
                      color: context.inkSecondary,
                    ),
                  )
                else
                  const SizedBox(width: 8),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.event_outlined,
                      size: 16,
                      color: context.inkSecondary,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        isToday
                            ? 'Hari ini · ${DateFormatId.longDate(widget.date)}'
                            : DateFormatId.longDate(widget.date),
                        style: textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                          color: context.ink,
                        ),
                      ),
                    ),
                    if (widget.onPickDate != null)
                      TextButton.icon(
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          minimumSize: const Size(0, 32),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        onPressed: widget.onPickDate,
                        icon: const Icon(
                          Icons.calendar_month_outlined,
                          size: 16,
                        ),
                        label: const Text('Pilih tanggal'),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                if (!widget.canEdit) ...[
                  Text(
                    widget.reviewOnly
                        ? 'Hanya dapat dilihat (mode review)'
                        : (widget.isAdmin
                            ? 'Belum bisa mengisi untuk tanggal mendatang'
                            : (widget.canEditMonth
                                ? 'Aktivitas lainnya hanya bisa diisi hari ini'
                                : 'Bulan yang sudah lewat tidak bisa diisi lagi')),
                    style: textTheme.bodySmall?.copyWith(
                      color: widget.reviewOnly
                          ? context.inkSecondary
                          : context.danger,
                    ),
                  ),
                  const SizedBox(height: 8),
                  ..._readOnlyEntries(context),
                ] else ...[
                  for (var i = 0; i < _controllers.length; i++)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 22,
                            child: Text(
                              '${i + 1}.',
                              style: textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          Expanded(
                            child: TextField(
                              controller: _controllers[i],
                              enabled: !_saving,
                              textCapitalization: TextCapitalization.sentences,
                              decoration: const InputDecoration(
                                hintText: 'Nama aktivitas',
                                isDense: true,
                              ),
                              onSubmitted: (_) {
                                if (i == _controllers.length - 1) _addRow();
                              },
                            ),
                          ),
                          IconButton(
                            tooltip: 'Hapus baris',
                            visualDensity: VisualDensity.compact,
                            onPressed:
                                _saving ? null : () => _removeRow(_controllers[i]),
                            icon: Icon(
                              Icons.close_rounded,
                              size: 18,
                              color: context.inkTertiary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        minimumSize: const Size(0, 32),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      onPressed: _saving ? null : _addRow,
                      icon: const Icon(Icons.add_rounded, size: 18),
                      label: const Text('Tambah aktivitas'),
                    ),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 8),
                    FormErrorBanner(message: _error!),
                  ],
                  const SizedBox(height: 8),
                  FilledButton.icon(
                    onPressed: _saving ? null : _save,
                    icon: _saving
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.save_outlined, size: 18),
                    label: Text(
                      isToday
                          ? 'Simpan aktivitas hari ini'
                          : 'Simpan aktivitas tanggal ini',
                    ),
                  ),
                ],
                if (widget.showHistory && historyGroups.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Text(
                    'Riwayat aktivitas',
                    style: textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: context.inkSecondary,
                    ),
                  ),
                  for (final g in historyGroups.entries)
                    _historyGroup(context, g.key, g.value),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _readOnlyEntries(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final entries = kpiEntriesOnDate(widget.assignment, widget.date);
    if (entries.isEmpty) {
      return [
        Text(
          'Belum ada aktivitas pada tanggal ini',
          style: textTheme.bodySmall,
        ),
      ];
    }
    return [
      for (var i = 0; i < entries.length; i++)
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 22,
                child: Text(
                  '${i + 1}.',
                  style: textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Expanded(
                child: Text(entries[i].note, style: textTheme.bodyMedium),
              ),
            ],
          ),
        ),
    ];
  }

  Widget _historyGroup(
    BuildContext context,
    DateTime date,
    List<KpiEntry> entries,
  ) {
    final textTheme = Theme.of(context).textTheme;
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
      decoration: BoxDecoration(
        color: context.surfaceMuted,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  DateFormatId.longDate(date),
                  style: textTheme.bodySmall?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: context.inkSecondary,
                  ),
                ),
              ),
              Text(
                '${entries.length} aktivitas',
                style: textTheme.bodySmall?.copyWith(fontSize: 12),
              ),
            ],
          ),
          const SizedBox(height: 6),
          for (var i = 0; i < entries.length; i++)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 22,
                    child: Text(
                      '${i + 1}.',
                      style: textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text(entries[i].note, style: textTheme.bodyMedium),
                  ),
                  if (widget.isAdmin)
                    InkWell(
                      onTap: () => widget.onDeleteEntry(entries[i]),
                      child: Padding(
                        padding: const EdgeInsets.all(2),
                        child: Icon(
                          Icons.close_rounded,
                          size: 16,
                          color: context.inkTertiary,
                        ),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Uraian satu entri KPI untuk daftar riwayat.
String _kpiEntryDetail(KpiAssignment a, KpiEntry e) {
  final parts = <String>[];
  if (e.note == '__target__') {
    if (a.kind == 'client') {
      parts.add('Target ${formatNumber(e.targetValue ?? 0)} client');
    } else {
      parts.add('Target ${formatRupiah(e.targetValue ?? 0)}');
    }
    return parts.join(' · ');
  }
  switch (a.kind) {
    case 'project':
      if (e.projectName.isNotEmpty) parts.add(e.projectName);
      parts.add(formatRupiah(e.amount));
      break;
    case 'client':
      if (e.clientName.isNotEmpty) parts.add(e.clientName);
      break;
    case 'percent_admin':
      parts.add(e.percentValue == null ? '-' : formatPercent(e.percentValue!));
      break;
    case 'daily_task':
      if (e.note.isNotEmpty) parts.add(e.note);
      if (e.targetValue != null) {
        parts.add('Target ${formatNumber(e.targetValue!)}');
      }
      if (e.actualValue != null) {
        parts.add('Realisasi ${formatNumber(e.actualValue!)}');
      }
      parts.add(e.isDone ? 'Selesai' : 'Belum selesai');
      break;
    case 'monthly_target':
      parts.add('Progress ${formatRupiah(e.actualValue ?? 0)}');
      if (e.note.isNotEmpty) parts.add(e.note);
      break;
    default:
      parts.add(e.note);
  }
  return parts.join(' · ');
}

/// Daftar riwayat KPI per tanggal (dipakai sub-tab "Riwayat" di tiap kategori).
class _KpiHistoryList extends StatelessWidget {
  const _KpiHistoryList({
    required this.assignments,
    required this.isAdmin,
    this.isNote = false,
    required this.onDeleteEntry,
    required this.emptyTitle,
    required this.emptyMessage,
  });

  final List<KpiAssignment> assignments;
  final bool isAdmin;

  /// Mode "Aktivitas Lainnya": tampil sebagai daftar bernomor per indikator.
  final bool isNote;
  final void Function(KpiEntry) onDeleteEntry;
  final String emptyTitle;
  final String emptyMessage;

  List<({DateTime date, KpiAssignment assignment, KpiEntry entry})> _entries() {
    final list = <({DateTime date, KpiAssignment assignment, KpiEntry entry})>[];
    for (final a in assignments) {
      for (final e in a.entries) {
        if (e.note == '__target__' && a.kind == 'daily_task') continue;
        list.add((
          date: WorkCalendar.dateOnly(e.entryDate ?? e.createdAt),
          assignment: a,
          entry: e,
        ));
      }
    }
    list.sort((x, y) {
      final c = y.date.compareTo(x.date);
      if (c != 0) return c;
      final t = x.assignment.title
          .toLowerCase()
          .compareTo(y.assignment.title.toLowerCase());
      if (t != 0) return t;
      return x.entry.createdAt.compareTo(y.entry.createdAt);
    });
    return list;
  }

  @override
  Widget build(BuildContext context) {
    final entries = _entries();
    if (entries.isEmpty) {
      return Container(
        decoration: BoxDecoration(
          color: context.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: context.border),
        ),
        child: EmptyState(
          icon: Icons.history_rounded,
          title: emptyTitle,
          message: emptyMessage,
        ),
      );
    }
    final byDate = <DateTime, List<({DateTime date, KpiAssignment assignment, KpiEntry entry})>>{};
    for (final item in entries) {
      byDate.putIfAbsent(item.date, () => []).add(item);
    }
    final dates = byDate.keys.toList()..sort((a, b) => b.compareTo(a));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final d in dates) _dateGroup(context, d, byDate[d]!),
      ],
    );
  }

  Widget _dateGroup(
    BuildContext context,
    DateTime date,
    List<({DateTime date, KpiAssignment assignment, KpiEntry entry})> list,
  ) {
    final textTheme = Theme.of(context).textTheme;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
      decoration: BoxDecoration(
        color: context.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: context.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                Icons.event_outlined,
                size: 16,
                color: context.inkSecondary,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  DateFormatId.longDate(date),
                  style: textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Text(
                '${list.length} entri',
                style: textTheme.bodySmall?.copyWith(fontSize: 12),
              ),
              const SizedBox(width: 8),
            ],
          ),
          const SizedBox(height: 8),
          if (isNote)
            ..._noteGroups(context, list)
          else
            for (final item in list) _entryRow(context, item),
        ],
      ),
    );
  }

  List<Widget> _noteGroups(
    BuildContext context,
    List<({DateTime date, KpiAssignment assignment, KpiEntry entry})> list,
  ) {
    final textTheme = Theme.of(context).textTheme;
    final byAssignment =
        <String, List<({DateTime date, KpiAssignment assignment, KpiEntry entry})>>{};
    for (final item in list) {
      byAssignment.putIfAbsent(item.assignment.id, () => []).add(item);
    }
    final out = <Widget>[];
    for (final group in byAssignment.values) {
      final a = group.first.assignment;
      final entity = a.entityName ?? '';
      out.add(
        Padding(
          padding: const EdgeInsets.only(top: 4, bottom: 4, right: 8),
          child: Text(
            entity.isEmpty ? a.title : '${a.title} · $entity',
            style: textTheme.bodySmall?.copyWith(
              fontWeight: FontWeight.w600,
              color: context.inkSecondary,
            ),
          ),
        ),
      );
      for (var i = 0; i < group.length; i++) {
        final e = group[i].entry;
        out.add(
          Padding(
            padding: const EdgeInsets.only(top: 4, right: 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 22,
                  child: Text(
                    '${i + 1}.',
                    style: textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Expanded(child: Text(e.note, style: textTheme.bodyMedium)),
                if (isAdmin)
                  InkWell(
                    onTap: () => onDeleteEntry(e),
                    child: Padding(
                      padding: const EdgeInsets.all(2),
                      child: Icon(
                        Icons.close_rounded,
                        size: 16,
                        color: context.inkTertiary,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      }
      out.add(const SizedBox(height: 4));
    }
    return out;
  }

  Widget _entryRow(
    BuildContext context,
    ({DateTime date, KpiAssignment assignment, KpiEntry entry}) item,
  ) {
    final textTheme = Theme.of(context).textTheme;
    final a = item.assignment;
    final e = item.entry;
    final style = kpiKindStyle(context, a.kind);
    final detail = _kpiEntryDetail(a, e);
    return Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 6, right: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              color: context.surfaceMuted,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(style.icon, size: 16, color: context.inkSecondary),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  a.title,
                  style: textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if ((a.entityName ?? '').isNotEmpty)
                  Text(
                    a.entityName!,
                    style: textTheme.bodySmall?.copyWith(fontSize: 12),
                  ),
                const SizedBox(height: 1),
                Text(
                  detail,
                  style: textTheme.bodySmall?.copyWith(color: context.ink),
                ),
              ],
            ),
          ),
          if (isAdmin)
            SizedBox(
              width: 32,
              height: 32,
              child: IconButton(
                tooltip: 'Hapus entri',
                padding: EdgeInsets.zero,
                iconSize: 18,
                onPressed: () => onDeleteEntry(e),
                icon: Icon(Icons.close_rounded, color: context.inkTertiary),
              ),
            ),
        ],
      ),
    );
  }
}
