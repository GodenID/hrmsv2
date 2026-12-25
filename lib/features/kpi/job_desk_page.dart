import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/app_scope.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/theme_colors.dart';
import '../../core/utils/date_format_id.dart';
import '../../core/utils/work_calendar.dart';
import '../../core/widgets/brand_loading.dart';
import '../../core/widgets/form_widgets.dart';
import '../../core/widgets/page_scaffold.dart';
import '../../core/widgets/panel.dart';
import '../../data/auth_repository.dart';
import '../../data/employee_repository.dart';
import '../../data/kpi_repository.dart';
import 'kpi_dialogs.dart';
import 'kpi_kinds.dart';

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
    if (d != null && d.year == date.year && d.month == date.month && d.day == date.day) {
      return e;
    }
  }
  return null;
}

/// Halaman KPI Bulanan: ringkasan per bulan, form KPI harian, kalender
/// status pengisian, indikator per karyawan, target & progress.
class JobDeskPage extends StatefulWidget {
  const JobDeskPage({super.key});

  @override
  State<JobDeskPage> createState() => _JobDeskPageState();
}

class _JobDeskPageState extends State<JobDeskPage> {
  bool _loading = true;
  bool _refreshing = false;
  String? _error;
  KpiMonthData? _data;
  late String _month; // YYYY-MM
  late DateTime _selectedDate; // tanggal untuk form KPI Harian
  bool _didLoad = false;
  List<EmployeeAccount> _employees = const [];
  EmployeeAccount? _selectedEmployee;
  KpiDailyCompliance? _dailyStatus;

  bool get _isSuperAdmin =>
      SessionScope.userOf(context).role == UserRole.superadmin;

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
      if (_isSuperAdmin && _employees.isEmpty) {
        final list = await deps.employees.fetchEmployees(user);
        _employees = list.where((e) => e.active).toList()
          ..sort(
            (a, b) => a.fullName.toLowerCase().compareTo(b.fullName.toLowerCase()),
          );
        _selectedEmployee ??=
            _employees.where((e) => e.username == user.username).firstOrNull ??
                (_employees.isNotEmpty ? _employees.first : null);
      }
      final dataFuture = (_isSuperAdmin && _selectedEmployee != null)
          ? deps.kpi.fetchForUser(
              user,
              username: _selectedEmployee!.username,
              month: _month,
            )
          : deps.kpi.fetchMine(user, month: _month);
      final results = await Future.wait<Object?>([
        dataFuture,
        if (_isSuperAdmin)
          deps.kpi.fetchDailyStatus(
            user,
            date: kpiDateParam(DateTime.now()),
          ),
      ]);
      if (!mounted) return;
      setState(() {
        _data = results[0] as KpiMonthData;
        _dailyStatus =
            results.length > 1 ? results[1] as KpiDailyCompliance : null;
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
    final newMonth = '${y.toString().padLeft(4, '0')}-${m.toString().padLeft(2, '0')}';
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
    setState(() => _selectedEmployee = found);
    _load(keepData: true);
  }

  Future<void> _createAssignment() async {
    final target = _selectedEmployee;
    if (target == null) return;
    final user = SessionScope.userOf(context);
    final created = await showCreateAssignmentDialog(
      context: context,
      target: target,
      user: user,
      month: _month,
    );
    if (created) _load(keepData: true);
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

  /// Kelompokkan indikator per perusahaan/entitas. Indikator tanpa entitas
  /// masuk grup "Umum" (ditampilkan paling atas).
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
      ..sort((a, b) => names[a]!.toLowerCase().compareTo(names[b]!.toLowerCase()));
    for (final k in keys) {
      groups.add(_KpiGroup(
        id: k,
        name: names[k]!,
        assignments: map[k]!,
      ));
    }
    return groups;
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

  @override
  Widget build(BuildContext context) {
    final isAdmin = _isSuperAdmin;
    final data = _data;
    return PageScaffold(
      title: 'KPI Bulanan',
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
    final today = WorkCalendar.dateOnly(DateTime.now());
    final canFillDate = !_selectedDate.isAfter(today);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildHero(context, isAdmin),
        const SizedBox(height: 16),
        if (items.isNotEmpty) ...[
          _DailyFormCard(
            key: ValueKey(
              'daily-$_month-${_selectedEmployee?.username ?? 'me'}',
            ),
            items: items,
            date: _selectedDate,
            canEdit: canFillDate,
            isToday: WorkCalendar.isSameDay(_selectedDate, today),
            onPickDate: _pickDailyDate,
            onBackToToday: _goToTodayDate,
            onSaved: () => _load(keepData: true),
          ),
          const SizedBox(height: 14),
          _KpiCalendarCard(
            month: DateTime(
              int.parse(_month.split('-')[0]),
              int.parse(_month.split('-')[1]),
              1,
            ),
            dailyEntries: _dailyEntryDates(data),
            selectedDate: _selectedDate,
            today: today,
            onSelectDate: (d) => setState(() => _selectedDate = d),
          ),
          const SizedBox(height: 14),
        ],
        if (isAdmin &&
            _dailyStatus != null &&
            _dailyStatus!.items.isNotEmpty) ...[
          _ComplianceCard(
            compliance: _dailyStatus!,
            onSelectEmployee: _selectEmployeeByUsername,
          ),
          const SizedBox(height: 14),
        ],
        if (data != null && data.assignments.isNotEmpty) ...[
          _SummaryTiles(assignments: data.assignments),
          const SizedBox(height: 24),
        ],
        _buildSectionHeader(context, isAdmin),
        const SizedBox(height: 12),
        if (data == null || data.assignments.isEmpty)
          _buildEmpty(context, isAdmin)
        else
          () {
            final groups = _groupAssignments(data.assignments);
            final showGroupHeader =
                groups.length > 1 || groups.any((g) => g.id != '__umum__');
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final g in groups) ...[
                  if (showGroupHeader) ...[
                    _EntityGroupHeader(group: g),
                    const SizedBox(height: 10),
                  ],
                  for (final a in g.assignments)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 14),
                      child: _AssignmentCard(
                        assignment: a,
                        isAdmin: isAdmin,
                        isOwner:
                            a.username == SessionScope.userOf(context).username,
                        onAdd: () => _addEntry(a),
                        onEditAssignment: () => _editAssignment(a),
                        onSetTarget: () => _setMonthlyTarget(a),
                        onDeleteEntry: _deleteEntry,
                        onDeleteAssignment: () => _deleteAssignment(a),
                      ),
                    ),
                ],
              ],
            );
          }(),
      ],
    );
  }

  Widget _buildHero(BuildContext context, bool isAdmin) {
    final user = SessionScope.userOf(context);
    final textTheme = Theme.of(context).textTheme;
    final now = DateTime.now();
    final currentYm = kpiMonthParam(now);
    final isCurrent = _month == currentYm;

    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF0F5F5C), Color(0xFF157F79)],
        ),
        boxShadow: [
          BoxShadow(
            color: AppColors.accent.withValues(alpha: 0.22),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(
                  Icons.insights_rounded,
                  color: Colors.white,
                  size: 22,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Ringkasan KPI',
                      style: textTheme.titleMedium?.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      isAdmin
                          ? 'Pilih karyawan & periode untuk melihat KPI'
                          : '${user.fullName} • Tercatat otomatis per bulan',
                      style: textTheme.bodySmall?.copyWith(
                        color: Colors.white.withValues(alpha: 0.82),
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: [
                _HeroNavButton(
                  icon: Icons.chevron_left_rounded,
                  tooltip: 'Bulan sebelumnya',
                  onTap: () => _changeMonth(-1),
                ),
                Expanded(
                  child: Center(
                    child: Text(
                      _monthLabel(),
                      style: textTheme.bodyLarge?.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
                _HeroNavButton(
                  icon: Icons.chevron_right_rounded,
                  tooltip: 'Bulan berikutnya',
                  onTap: () => _changeMonth(1),
                ),
              ],
            ),
          ),
          if (!isCurrent) ...[
            const SizedBox(height: 6),
            Align(
              alignment: Alignment.centerRight,
              child: InkWell(
                borderRadius: BorderRadius.circular(6),
                onTap: _goToCurrentMonth,
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                  child: Text(
                    'Kembali ke bulan ini',
                    style: textTheme.bodySmall?.copyWith(
                      color: Colors.white.withValues(alpha: 0.92),
                      fontWeight: FontWeight.w600,
                      decoration: TextDecoration.underline,
                      decorationColor: Colors.white.withValues(alpha: 0.92),
                    ),
                  ),
                ),
              ),
            ),
          ],
          if (isAdmin) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.person_outline_rounded,
                    size: 18,
                    color: context.inkSecondary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<String>(
                        value: _selectedEmployee?.username,
                        isExpanded: true,
                        icon: Icon(
                          Icons.expand_more_rounded,
                          color: context.inkSecondary,
                        ),
                        style: textTheme.bodyMedium,
                        items: [
                          for (final e in _employees)
                            DropdownMenuItem(
                              value: e.username,
                              child: Text(
                                e.fullName,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                        onChanged: _employees.isEmpty
                            ? null
                            : (v) {
                                setState(() {
                                  _selectedEmployee = _employees
                                      .where((e) => e.username == v)
                                      .firstOrNull;
                                });
                                _load(keepData: true);
                              },
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSectionHeader(BuildContext context, bool isAdmin) {
    final textTheme = Theme.of(context).textTheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Indikator KPI',
                style: textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 2),
              Text(
                isAdmin
                    ? 'Kelola indikator, target & progress karyawan'
                    : 'Input tercatat otomatis di bulan yang dipilih',
                style: textTheme.bodySmall,
              ),
            ],
          ),
        ),
        if (isAdmin) ...[
          const SizedBox(width: 12),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              minimumSize: const Size(0, 42),
              padding: const EdgeInsets.symmetric(horizontal: 14),
            ),
            onPressed: _selectedEmployee == null ? null : _createAssignment,
            icon: const Icon(Icons.add_rounded, size: 18),
            label: const Text('Tambah'),
          ),
        ],
      ],
    );
  }

  Widget _buildEmpty(BuildContext context, bool isAdmin) {
    return Container(
      decoration: BoxDecoration(
        color: context.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: context.border),
      ),
      child: EmptyState(
        icon: Icons.insights_outlined,
        title: isAdmin
            ? 'Belum ada indikator KPI'
            : 'Belum ada indikator KPI bulan ini',
        message: isAdmin
            ? 'Tambahkan indikator untuk karyawan yang dipilih, mis. Closing penjualan, Client baru, Tugas harian, atau Target bulanan.'
            : 'Indikator KPI akan ditetapkan oleh admin.',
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

/// Header grup per perusahaan/entitas: nama perusahaan + ringkasan target
/// dan progress gabungan indikator di dalamnya.
class _EntityGroupHeader extends StatelessWidget {
  const _EntityGroupHeader({required this.group});
  final _KpiGroup group;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    var currencyTarget = 0.0;
    var currencyActual = 0.0;
    var countTarget = 0.0;
    var countActual = 0.0;

    for (final a in group.assignments) {
      final entries = a.entries;
      if (a.kind == 'project') {
        final targetEntry =
            entries.where((e) => e.note == '__target__').firstOrNull;
        currencyTarget += targetEntry?.targetValue ?? 0;
        currencyActual += entries
            .where((e) => e.note != '__target__')
            .fold<double>(0, (s, e) => s + e.amount);
      } else if (a.kind == 'monthly_target') {
        final targetEntry =
            entries.where((e) => e.note == '__target__').firstOrNull;
        currencyTarget += targetEntry?.targetValue ?? 0;
        currencyActual += entries
            .where((e) => e.note != '__target__')
            .fold<double>(0, (s, e) => s + (e.actualValue ?? 0));
      } else if (a.kind == 'daily_task') {
        countTarget +=
            entries.fold<double>(0, (s, e) => s + (e.targetValue ?? 0));
        countActual +=
            entries.fold<double>(0, (s, e) => s + (e.actualValue ?? 0));
      }
    }

    final isUmum = group.id == '__umum__';
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: context.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: isUmum ? context.surfaceMuted : context.accentSubtle,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(
                  isUmum ? Icons.person_outline_rounded : Icons.apartment_rounded,
                  size: 17,
                  color: isUmum ? context.inkSecondary : context.accentText,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  group.name,
                  style: textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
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
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Closing ${formatRupiah(currencyActual)} / ${formatRupiah(currencyTarget)}',
                    style: textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: context.ink,
                    ),
                  ),
                ),
                Text(
                  '${((currencyActual / currencyTarget) * 100).round()}%',
                  style: textTheme.bodySmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: context.accentText,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            _ProgressBar(
              value: currencyActual / currencyTarget,
              color: context.accentText,
              height: 6,
            ),
          ],
          if (countTarget > 0) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Aktivitas ${formatNumber(countActual)} / ${formatNumber(countTarget)}',
                    style: textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: context.ink,
                    ),
                  ),
                ),
                Text(
                  '${((countActual / countTarget) * 100).round()}%',
                  style: textTheme.bodySmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: AppColors.warning,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            _ProgressBar(
              value: countActual / countTarget,
              color: AppColors.warning,
              height: 6,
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
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.error_outline_rounded, color: context.danger, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  message,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: context.danger,
                        fontWeight: FontWeight.w600,
                      ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh_rounded, size: 18),
            label: const Text('Coba lagi'),
          ),
        ],
      ),
    );
  }
}

class _HeroNavButton extends StatelessWidget {
  const _HeroNavButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: SizedBox(
          width: 36,
          height: 36,
          child: Icon(icon, color: Colors.white, size: 22),
        ),
      ),
    );
  }
}

class _ProgressBar extends StatelessWidget {
  const _ProgressBar({
    required this.value,
    required this.color,
    this.height = 8,
  });
  final double value;
  final Color color;
  final double height;

  @override
  Widget build(BuildContext context) {
    final v = value.isNaN ? 0.0 : value.clamp(0.0, 1.0).toDouble();
    return ClipRRect(
      borderRadius: BorderRadius.circular(999),
      child: LinearProgressIndicator(
        value: v,
        minHeight: height,
        backgroundColor: context.border.withValues(alpha: 0.5),
        valueColor: AlwaysStoppedAnimation<Color>(color),
      ),
    );
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile({
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
    required this.background,
    this.progress,
  });
  final String label;
  final String value;
  final IconData icon;
  final Color color;
  final Color background;
  final double? progress;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: context.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: background,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(icon, size: 15, color: color),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  label,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: context.inkSecondary,
                        letterSpacing: 0.4,
                      ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    fontSize: 19,
                    color: context.ink,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
            ),
          ),
          if (progress != null) ...[
            const SizedBox(height: 8),
            _ProgressBar(value: progress!, color: color, height: 6),
          ],
        ],
      ),
    );
  }
}

class _SummaryTiles extends StatelessWidget {
  const _SummaryTiles({required this.assignments});
  final List<KpiAssignment> assignments;

  @override
  Widget build(BuildContext context) {
    final progressList = <double>[];
    var closingTotal = 0;
    var hasProject = false;
    var clientCount = 0;
    var hasClient = false;
    var dailyDone = 0;
    var dailyTotal = 0;
    double? percentValue;

    for (final a in assignments) {
      final entries = a.entries;
      switch (a.kind) {
        case 'project':
          hasProject = true;
          final targetEntry =
              entries.where((e) => e.note == '__target__').firstOrNull;
          final sum = entries
              .where((e) => e.note != '__target__')
              .fold<int>(0, (s, e) => s + e.amount);
          closingTotal += sum;
          final target = targetEntry?.targetValue ?? 0;
          if (target > 0) progressList.add(sum / target);
          break;
        case 'client':
          hasClient = true;
          clientCount += entries.length;
          break;
        case 'percent_admin':
          if (entries.isNotEmpty) percentValue = entries.first.percentValue;
          break;
        case 'daily_task':
          final target =
              entries.fold<double>(0, (s, e) => s + (e.targetValue ?? 0));
          final actual =
              entries.fold<double>(0, (s, e) => s + (e.actualValue ?? 0));
          if (target > 0) progressList.add(actual / target);
          dailyTotal += entries.length;
          dailyDone += entries.where((e) => e.isDone).length;
          break;
        case 'monthly_target':
          final targetEntry =
              entries.where((e) => e.note == '__target__').firstOrNull;
          final progressEntries =
              entries.where((e) => e.note != '__target__').toList();
          final target = targetEntry?.targetValue ?? 0;
          final actual =
              progressEntries.fold<double>(0, (s, e) => s + (e.actualValue ?? 0));
          if (target > 0) progressList.add(actual / target);
          break;
      }
    }

    double? avgPct;
    if (progressList.isNotEmpty) {
      avgPct = progressList.reduce((a, b) => a + b) / progressList.length * 100;
    }

    final tiles = <Widget>[
      _StatTile(
        label: 'INDIKATOR',
        value: '${assignments.length}',
        icon: Icons.layers_outlined,
        color: context.accentText,
        background: context.accentSubtle,
      ),
      if (avgPct != null)
        _StatTile(
          label: 'PROGRESS',
          value: '${avgPct.round()}%',
          icon: Icons.speed_rounded,
          color: AppColors.success,
          background: AppColors.successSubtle,
          progress: avgPct / 100,
        ),
      if (hasProject)
        _StatTile(
          label: 'TOTAL CLOSING',
          value: formatRupiah(closingTotal),
          icon: Icons.payments_outlined,
          color: AppColors.accent,
          background: AppColors.accentSubtle,
        ),
      if (hasClient)
        _StatTile(
          label: 'CLIENT BARU',
          value: '$clientCount',
          icon: Icons.person_add_alt_1_outlined,
          color: AppColors.annualLeaveInk,
          background: AppColors.annualLeaveFill,
        ),
      if (dailyTotal > 0)
        _StatTile(
          label: 'TUGAS SELESAI',
          value: '$dailyDone/$dailyTotal',
          icon: Icons.task_alt_rounded,
          color: AppColors.warning,
          background: AppColors.warningSubtle,
        ),
      if (percentValue != null)
        _StatTile(
          label: 'KEUNTUNGAN',
          value: '${formatNumber(percentValue)}%',
          icon: Icons.percent_rounded,
          color: AppColors.permissionInk,
          background: AppColors.permissionFill,
        ),
    ];

    if (tiles.isEmpty) return const SizedBox.shrink();

    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        final cols = w >= 780 ? 4 : 2;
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
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: context.surfaceMuted,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(fontSize: 11),
          ),
          const SizedBox(height: 1),
          Text(
            value,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
          ),
        ],
      ),
    );
  }
}

/// Form ringkas "KPI Hari Ini": semua indikator Tugas Harian milik
/// karyawan, diisi sekaligus untuk satu tanggal lalu disimpan sekaligus.
class _DailyFormCard extends StatefulWidget {
  const _DailyFormCard({
    super.key,
    required this.items,
    required this.date,
    required this.canEdit,
    required this.isToday,
    required this.onPickDate,
    required this.onBackToToday,
    required this.onSaved,
  });

  final List<KpiAssignment> items;
  final DateTime date;
  final bool canEdit;
  final bool isToday;
  final VoidCallback onPickDate;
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
            'KPI ${DateFormatId.dayMonthYear(widget.date)} tersimpan.',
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
    final ctrl = _controllers[a.id]!;
    final target = _targetFor(a);
    final hasTarget = target > 0;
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
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: style.background,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(style.icon, size: 17, color: style.color),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        a.title,
                        style: textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if ((a.entityName ?? '').isNotEmpty) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                        decoration: BoxDecoration(
                          color: style.background,
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          a.entityName!,
                          style: TextStyle(
                            color: style.color,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 1),
                Text(
                  hasTarget
                      ? (achieved
                          ? 'Target ${formatNumber(target)} • Tercapai'
                          : 'Target ${formatNumber(target)}')
                      : 'Centang bila selesai',
                  style: textTheme.bodySmall?.copyWith(
                    color: achieved ? context.success : context.inkSecondary,
                    fontWeight: achieved ? FontWeight.w600 : null,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (hasTarget)
            SizedBox(
              width: 84,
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
        boxShadow: const [
          BoxShadow(
            color: Color(0x0A101828),
            blurRadius: 8,
            offset: Offset(0, 2),
          ),
        ],
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: context.accentSubtle,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  Icons.today_rounded,
                  size: 20,
                  color: context.accentText,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            'KPI Hari Ini',
                            style: textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: allFilled
                                ? context.successSubtle
                                : context.warningSubtle,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            allFilled
                                ? 'Tersimpan'
                                : (filledCount > 0
                                    ? '$filledCount/${widget.items.length} terisi'
                                    : 'Belum diisi'),
                            style: TextStyle(
                              color: allFilled
                                  ? context.success
                                  : context.warning,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(DateFormatId.longDate(widget.date),
                        style: textTheme.bodySmall),
                  ],
                ),
              ),
              if (widget.canEdit)
                IconButton(
                  tooltip: 'Pilih tanggal',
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
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: widget.onBackToToday,
                icon: const Icon(Icons.today_rounded, size: 16),
                label: const Text('Kembali ke hari ini'),
              ),
            ),
          if (!widget.canEdit)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(
                'Belum bisa mengisi KPI untuk tanggal mendatang.',
                style: textTheme.bodySmall?.copyWith(color: context.danger),
              ),
            ),
          const SizedBox(height: 6),
          for (final a in widget.items) _buildRow(context, a),
          if (_error != null) ...[
            const SizedBox(height: 10),
            FormErrorBanner(message: _error!),
          ],
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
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
              label: Text(_saving ? 'Menyimpan…' : 'Simpan KPI Hari Ini'),
            ),
          ),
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
    required this.selectedDate,
    required this.today,
    required this.onSelectDate,
  });

  final DateTime month; // tanggal 1
  final Map<DateTime, int> dailyEntries;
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
              Icon(
                Icons.calendar_month_outlined,
                size: 18,
                color: context.inkSecondary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Status Pengisian Harian',
                  style: textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
              _LegendDot(color: context.success, label: 'Terisi'),
              const SizedBox(width: 10),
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
                      style: textTheme.labelSmall?.copyWith(
                        fontSize: 10.5,
                        letterSpacing: 0.3,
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
            'Ketuk tanggal untuk melihat / mengisi KPI hari tersebut.',
            style: textTheme.bodySmall?.copyWith(fontSize: 12),
          ),
        ],
      ),
    );
  }

  Widget _cell(BuildContext context, int dayOffset, int daysInMonth) {
    if (dayOffset < 0 || dayOffset >= daysInMonth) {
      return const SizedBox(height: 38);
    }
    final date = DateTime(month.year, month.month, dayOffset + 1);
    final isFuture = date.isAfter(today);
    final isWeekend = WorkCalendar.isWeekend(date);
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
    } else if (isFuture || isWeekend) {
      bg = context.surfaceMuted;
      fg = context.inkTertiary;
      statusLabel = isFuture ? 'mendatang' : 'libur';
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
        borderRadius: BorderRadius.circular(8),
        onTap: isFuture ? null : () => onSelectDate(date),
        child: Container(
          height: 38,
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: selected
                  ? context.accentText
                  : (isToday
                      ? context.accentText.withValues(alpha: 0.5)
                      : Colors.transparent),
              width: selected ? 2 : 1,
            ),
          ),
          alignment: Alignment.center,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                '${date.day}',
                style: TextStyle(
                  color: fg,
                  fontWeight: FontWeight.w700,
                  fontSize: 12.5,
                  height: 1.1,
                ),
              ),
              if (filled)
                Container(
                  width: 4,
                  height: 4,
                  margin: const EdgeInsets.only(top: 3),
                  decoration: BoxDecoration(color: fg, shape: BoxShape.circle),
                ),
            ],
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
        Text(label, style: Theme.of(context).textTheme.bodySmall?.copyWith(fontSize: 11)),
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
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: context.accentSubtle,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  Icons.fact_check_outlined,
                  size: 20,
                  color: context.accentText,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Kepatuhan KPI Harian',
                      style: textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      date == null
                          ? 'Hari ini'
                          : 'Hari ini, ${DateFormatId.dayMonthYear(date)} • ketuk nama untuk lihat KPI',
                      style: textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: complete == items.length
                      ? context.successSubtle
                      : context.warningSubtle,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '$complete/${items.length}',
                  style: textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: complete == items.length
                        ? context.success
                        : context.warning,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          for (final it in items)
            InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => onSelectEmployee(it.username),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
                child: Row(
                  children: [
                    Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        color: it.isComplete
                            ? context.successSubtle
                            : context.warningSubtle,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        it.isComplete
                            ? Icons.check_rounded
                            : Icons.priority_high_rounded,
                        size: 15,
                        color: it.isComplete ? context.success : context.warning,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        it.fullName,
                        style: textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                      ),
                    ),
                    Text(
                      it.isComplete ? 'Sudah' : '${it.filled}/${it.total}',
                      style: textTheme.bodySmall?.copyWith(
                        color: it.isComplete ? context.success : context.warning,
                        fontWeight: FontWeight.w700,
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

class _AssignmentCard extends StatelessWidget {
  const _AssignmentCard({
    required this.assignment,
    required this.isAdmin,
    required this.isOwner,
    required this.onAdd,
    required this.onEditAssignment,
    required this.onSetTarget,
    required this.onDeleteEntry,
    required this.onDeleteAssignment,
  });

  final KpiAssignment assignment;
  final bool isAdmin;
  final bool isOwner;
  final VoidCallback onAdd;
  final VoidCallback onEditAssignment;
  final VoidCallback onSetTarget;
  final void Function(KpiEntry) onDeleteEntry;
  final VoidCallback onDeleteAssignment;

  bool get _canEdit {
    if (assignment.kind == 'percent_admin') return isAdmin;
    return isOwner || isAdmin;
  }

  List<KpiEntry> get _visibleEntries {
    if (assignment.kind == 'monthly_target' || assignment.kind == 'project') {
      return assignment.entries.where((e) => e.note != '__target__').toList();
    }
    return assignment.entries;
  }

  @override
  Widget build(BuildContext context) {
    final style = kpiKindStyle(context, assignment.kind);
    final textTheme = Theme.of(context).textTheme;
    final visible = _visibleEntries;

    return Container(
      decoration: BoxDecoration(
        color: context.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: context.border),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0A101828),
            blurRadius: 8,
            offset: Offset(0, 2),
          ),
        ],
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
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: style.background,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(style.icon, size: 20, color: style.color),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        assignment.title,
                        style: textTheme.bodyLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: style.background,
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              style.label,
                              style: TextStyle(
                                color: style.color,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          if (assignment.kind == 'daily_task' &&
                              assignment.dailyTarget != null &&
                              assignment.dailyTarget! > 0)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: context.surfaceMuted,
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                'Target ${formatNumber(assignment.dailyTarget!)}/hari',
                                style: TextStyle(
                                  color: context.inkSecondary,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                ),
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
                      size: 20,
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
                      size: 20,
                      color: context.inkTertiary,
                    ),
                  )
                else
                  const SizedBox(width: 8),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
            child: _metricBlock(context, style.color),
          ),
          const SizedBox(height: 10),
          if (visible.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
              child: Row(
                children: [
                  Text(
                    'RIWAYAT INPUT',
                    style: textTheme.labelSmall?.copyWith(letterSpacing: 0.6),
                  ),
                  const Spacer(),
                  Text(
                    '${visible.length} entri',
                    style: textTheme.bodySmall?.copyWith(fontSize: 12),
                  ),
                ],
              ),
            ),
            for (final e in visible) _entryRow(context, e, style),
            const SizedBox(height: 6),
          ] else
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: Text(
                'Belum ada input untuk bulan ini.',
                style: textTheme.bodySmall,
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: _canEdit
                ? SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: style.color,
                        side: BorderSide(
                          color: style.color.withValues(alpha: 0.45),
                        ),
                        minimumSize: const Size(0, 44),
                      ),
                      onPressed: onAdd,
                      icon: const Icon(Icons.add_rounded, size: 18),
                      label: Text(style.addLabel),
                    ),
                  )
                : Text(
                    'Indikator ini diisi oleh admin / manajemen.',
                    style: textTheme.bodySmall,
                  ),
          ),
        ],
      ),
    );
  }

  Widget _metricBlock(BuildContext context, Color accent) {
    final entries = assignment.entries;
    final textTheme = Theme.of(context).textTheme;

    if (assignment.kind == 'project') {
      final targetEntry =
          entries.where((e) => e.note == '__target__').firstOrNull;
      final projectEntries =
          entries.where((e) => e.note != '__target__').toList();
      final total = projectEntries.fold<int>(0, (s, e) => s + e.amount);
      final target = targetEntry?.targetValue ?? 0;
      final pct = target > 0 ? total / target : null;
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
                    Text('Total Closing', style: textTheme.bodySmall),
                    const SizedBox(height: 2),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        formatRupiah(total),
                        style: textTheme.headlineSmall?.copyWith(
                          fontSize: 24,
                          fontWeight: FontWeight.w700,
                          color: accent,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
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
              if (pct != null)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: context.successSubtle,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '${(pct * 100).round()}%',
                    style: textTheme.labelMedium?.copyWith(
                      color: context.success,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
            ],
          ),
          if (pct != null) ...[
            const SizedBox(height: 10),
            _ProgressBar(value: pct, color: accent),
          ],
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (target > 0)
                _MiniStat(label: 'Sisa target', value: formatRupiah(remaining)),
              _MiniStat(
                label: 'Rata-rata / project',
                value: projectEntries.isEmpty ? '-' : formatRupiah(avg),
              ),
              _MiniStat(
                label: 'Jumlah project',
                value: '${projectEntries.length}',
              ),
            ],
          ),
          if (isAdmin) _adminTargetButton(context, target > 0),
        ],
      );
    }

    if (assignment.kind == 'client') {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            '${entries.length}',
            style: textTheme.headlineSmall?.copyWith(
              fontSize: 26,
              fontWeight: FontWeight.w700,
              color: accent,
              height: 1,
            ),
          ),
          const SizedBox(width: 8),
          Padding(
            padding: const EdgeInsets.only(bottom: 3),
            child: Text('client / area baru', style: textTheme.bodySmall),
          ),
        ],
      );
    }

    if (assignment.kind == 'percent_admin') {
      final v = entries.isNotEmpty ? entries.first.percentValue : null;
      return Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            v == null ? '-' : '${formatNumber(v)}%',
            style: textTheme.headlineSmall?.copyWith(
              fontSize: 26,
              fontWeight: FontWeight.w700,
              color: accent,
              height: 1,
            ),
          ),
          const SizedBox(width: 8),
          Padding(
            padding: const EdgeInsets.only(bottom: 3),
            child: Text('tingkat keuntungan', style: textTheme.bodySmall),
          ),
        ],
      );
    }

    if (assignment.kind == 'daily_task') {
      final target =
          entries.fold<double>(0, (s, e) => s + (e.targetValue ?? 0));
      final actual =
          entries.fold<double>(0, (s, e) => s + (e.actualValue ?? 0));
      final done = entries.where((e) => e.isDone).length;
      final pct = target > 0 ? (actual / target) : null;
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
                      pct == null ? '-' : '${(pct * 100).round()}%',
                      style: textTheme.headlineSmall?.copyWith(
                        fontSize: 24,
                        fontWeight: FontWeight.w700,
                        color: accent,
                        height: 1.1,
                      ),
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
                    '$done/${entries.length}',
                    style: textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  Text('hari selesai', style: textTheme.bodySmall),
                ],
              ),
            ],
          ),
          if (pct != null) ...[
            const SizedBox(height: 10),
            _ProgressBar(value: pct, color: accent),
            const SizedBox(height: 10),
          ],
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _MiniStat(label: 'Total Target', value: formatNumber(target)),
              _MiniStat(label: 'Total Realisasi', value: formatNumber(actual)),
            ],
          ),
        ],
      );
    }

    if (assignment.kind == 'monthly_target') {
      final targetEntry =
          entries.where((e) => e.note == '__target__').firstOrNull;
      final progressEntries =
          entries.where((e) => e.note != '__target__').toList();
      final target = targetEntry?.targetValue ?? 0;
      final actual = progressEntries.fold<double>(
        0,
        (s, e) => s + (e.actualValue ?? 0),
      );
      final pct = target > 0 ? (actual / target) : null;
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
                      child: Text(
                        formatRupiah(actual),
                        style: textTheme.headlineSmall?.copyWith(
                          fontSize: 24,
                          fontWeight: FontWeight.w700,
                          color: accent,
                          height: 1.1,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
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
              if (pct != null)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: context.successSubtle,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '${(pct * 100).round()}%',
                    style: textTheme.labelMedium?.copyWith(
                      color: context.success,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
            ],
          ),
          if (pct != null) ...[
            const SizedBox(height: 10),
            _ProgressBar(value: pct, color: accent),
          ],
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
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
          if (isAdmin) _adminTargetButton(context, target > 0),
        ],
      );
    }

    // note
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text(
          '${entries.length}',
          style: textTheme.headlineSmall?.copyWith(
            fontSize: 26,
            fontWeight: FontWeight.w700,
            color: accent,
            height: 1,
          ),
        ),
        const SizedBox(width: 8),
        Padding(
          padding: const EdgeInsets.only(bottom: 3),
          child: Text('catatan tercatat', style: textTheme.bodySmall),
        ),
      ],
    );
  }

  Widget _adminTargetButton(BuildContext context, bool hasTarget) {
    return Align(
      alignment: Alignment.centerLeft,
      child: TextButton.icon(
        style: TextButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
          minimumSize: const Size(0, 32),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        onPressed: onSetTarget,
        icon: Icon(Icons.flag_outlined, size: 16, color: context.accentText),
        label: Text(
          hasTarget ? 'Ubah target bulanan' : 'Set target bulanan',
          style: TextStyle(
            color: context.accentText,
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }

  Widget _entryRow(BuildContext context, KpiEntry e, KpiKindStyle style) {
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
            fontWeight: FontWeight.w700,
            color: style.color,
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
          'Diisi oleh admin • ${DateFormatId.shortDate(e.createdAt)}',
          style: textTheme.bodySmall,
        );
        trailing = Text(
          e.percentValue == null ? '-' : '${formatNumber(e.percentValue!)}%',
          style: textTheme.bodyMedium?.copyWith(
            fontWeight: FontWeight.w700,
            color: style.color,
          ),
        );
        break;
      case 'daily_task':
        final date = e.entryDate ?? e.createdAt;
        leading = Container(
          width: 38,
          height: 38,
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
                  fontWeight: FontWeight.w700,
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
            const SizedBox(height: 2),
            Text(
              [
                if (target != null) 'Target ${formatNumber(target)}',
                if (actual != null) 'Realisasi ${formatNumber(actual)}',
              ].join('  •  '),
              style: textTheme.bodySmall,
            ),
          ],
        );
        trailing = Icon(
          e.isDone
              ? Icons.check_circle_rounded
              : Icons.radio_button_unchecked_rounded,
          size: 20,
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
              style: textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w700),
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
      padding: const EdgeInsets.fromLTRB(16, 9, 8, 9),
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(color: context.border.withValues(alpha: 0.7)),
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
          if (_canEdit)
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
      width: 38,
      height: 38,
      decoration: BoxDecoration(
        color: context.surfaceMuted,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Icon(icon, size: 18, color: context.inkSecondary),
    );
  }
}
