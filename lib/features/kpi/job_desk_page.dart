import 'package:flutter/material.dart';

import '../../core/app_scope.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/theme_colors.dart';
import '../../core/utils/date_format_id.dart';
import '../../core/widgets/brand_loading.dart';
import '../../core/widgets/page_scaffold.dart';
import '../../core/widgets/panel.dart';
import '../../data/auth_repository.dart';
import '../../data/employee_repository.dart';
import '../../data/kpi_repository.dart';
import 'kpi_dialogs.dart';
import 'kpi_kinds.dart';

/// Halaman KPI Bulanan: ringkasan per bulan, indikator per karyawan,
/// input harian/bulanan, target & progress.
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
  bool _didLoad = false;
  List<EmployeeAccount> _employees = const [];
  EmployeeAccount? _selectedEmployee;

  bool get _isSuperAdmin =>
      SessionScope.userOf(context).role == UserRole.superadmin;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _month =
        '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}';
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
      final data = (_isSuperAdmin && _selectedEmployee != null)
          ? await deps.kpi.fetchForUser(
              user,
              username: _selectedEmployee!.username,
              month: _month,
            )
          : await deps.kpi.fetchMine(user, month: _month);
      if (!mounted) return;
      setState(() {
        _data = data;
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
    setState(() {
      _month = '${y.toString().padLeft(4, '0')}-${m.toString().padLeft(2, '0')}';
    });
    _load(keepData: true);
  }

  void _goToCurrentMonth() {
    final now = DateTime.now();
    setState(() {
      _month =
          '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}';
    });
    _load(keepData: true);
  }

  Future<void> _createAssignment() async {
    final target = _selectedEmployee;
    if (target == null) return;
    final created =
        await showCreateAssignmentDialog(context: context, target: target);
    if (created) _load(keepData: true);
  }

  Future<void> _addEntry(KpiAssignment a) async {
    final saved = await showKpiEntryDialog(
      context: context,
      assignment: a,
      month: _month,
      isAdmin: _isSuperAdmin,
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
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildHero(context, isAdmin),
                    const SizedBox(height: 16),
                    if (data != null && data.assignments.isNotEmpty) ...[
                      _SummaryTiles(assignments: data.assignments),
                      const SizedBox(height: 24),
                    ],
                    _buildSectionHeader(context, isAdmin),
                    const SizedBox(height: 12),
                    if (data == null || data.assignments.isEmpty)
                      _buildEmpty(context, isAdmin)
                    else
                      for (final a in data.assignments)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 14),
                          child: _AssignmentCard(
                            assignment: a,
                            isAdmin: isAdmin,
                            isOwner: a.username ==
                                SessionScope.userOf(context).username,
                            onAdd: () => _addEntry(a),
                            onDeleteEntry: _deleteEntry,
                            onDeleteAssignment: () => _deleteAssignment(a),
                          ),
                        ),
                  ],
                ),
    );
  }

  Widget _buildHero(BuildContext context, bool isAdmin) {
    final user = SessionScope.userOf(context);
    final textTheme = Theme.of(context).textTheme;
    final now = DateTime.now();
    final currentYm =
        '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}';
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
          closingTotal += entries.fold<int>(0, (s, e) => s + e.amount);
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

class _AssignmentCard extends StatelessWidget {
  const _AssignmentCard({
    required this.assignment,
    required this.isAdmin,
    required this.isOwner,
    required this.onAdd,
    required this.onDeleteEntry,
    required this.onDeleteAssignment,
  });

  final KpiAssignment assignment;
  final bool isAdmin;
  final bool isOwner;
  final VoidCallback onAdd;
  final void Function(KpiEntry) onDeleteEntry;
  final VoidCallback onDeleteAssignment;

  bool get _canEdit {
    if (assignment.kind == 'percent_admin') return isAdmin;
    return isOwner || isAdmin;
  }

  List<KpiEntry> get _visibleEntries {
    if (assignment.kind == 'monthly_target') {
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
                    ],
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
            for (final e in visible)
              _entryRow(context, e, style),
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
      final total = entries.fold<int>(0, (s, e) => s + e.amount);
      final avg = entries.isEmpty ? 0 : (total / entries.length).round();
      return Column(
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
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _MiniStat(
                label: 'Rata-rata / project',
                value: entries.isEmpty ? '-' : formatRupiah(avg),
              ),
              _MiniStat(label: 'Jumlah project', value: '${entries.length}'),
            ],
          ),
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
      final remaining =
          target > 0 ? (target - actual).clamp(0, double.infinity).toDouble() : 0.0;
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
