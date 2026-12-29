import 'package:flutter/material.dart';

import '../../core/app_scope.dart';
import '../../core/theme/theme_colors.dart';
import '../../core/utils/date_format_id.dart';
import '../../core/utils/work_calendar.dart';
import '../../core/widgets/brand_loading.dart';
import '../../core/widgets/page_scaffold.dart';
import '../../data/kpi_repository.dart';
import 'job_desk_page.dart';
import 'kpi_dialogs.dart';
import 'kpi_metrics.dart';

/// Rekap KPI semua karyawan untuk management (Super Admin / BOD / Manager).
class KpiOverviewPage extends StatefulWidget {
  const KpiOverviewPage({super.key});

  @override
  State<KpiOverviewPage> createState() => _KpiOverviewPageState();
}

class _KpiOverviewPageState extends State<KpiOverviewPage> {
  bool _loading = true;
  bool _refreshing = false;
  String? _error;
  List<KpiEmployeeOverview> _items = const [];
  late String _month; // YYYY-MM
  String _division = '';
  String _sort = 'name'; // name|scoreAsc|scoreDesc
  Map<String, double?> _prevScores = const {};
  Set<DateTime> _holidays = const {};
  final _search = TextEditingController();
  bool _didLoad = false;

  KpiPeriod _periodFor(String ym) {
    final parts = ym.split('-');
    final y = int.parse(parts[0]);
    final m = int.parse(parts[1]);
    return KpiPeriod(
      start: DateTime(y, m, 1),
      end: DateTime(y, m + 1, 0),
      holidays: _holidays,
    );
  }

  @override
  void initState() {
    super.initState();
    _month = kpiMonthParam(DateTime.now());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_didLoad) return;
    _didLoad = true;
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load({bool keepData = false}) async {
    if (keepData && _items.isNotEmpty) {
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
      final prev = _previousMonth(_month);
      final years = {
        int.parse(_month.substring(0, 4)),
        int.parse(prev.substring(0, 4)),
      };
      final results = await Future.wait<Object?>([
        deps.kpi.fetchOverview(user, month: _month),
        deps.kpi.fetchOverview(user, month: prev).catchError(
              (_) => const <KpiEmployeeOverview>[],
            ),
        for (final y in years)
          deps.kpi.fetchHolidays(user, year: y).catchError(
                (_) => const <KpiHoliday>[],
              ),
      ]);
      final items = results[0] as List<KpiEmployeeOverview>;
      final prevItems = results[1] as List<KpiEmployeeOverview>;
      final holidays = <DateTime>{
        for (final list in results.skip(2))
          for (final h in list as List<KpiHoliday>) WorkCalendar.dateOnly(h.date),
      };
      if (!mounted) return;
      _holidays = holidays;
      final prevScores = <String, double?>{};
      for (final e in prevItems) {
        prevScores[e.username] = kpiScoreOf(
          e.assignments,
          period: _periodFor(prev),
        );
      }
      if (!mounted) return;
      setState(() {
        _items = items;
        _prevScores = prevScores;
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
    setState(() => _month = kpiMonthParam(DateTime.now()));
    _load(keepData: true);
  }

  void _openEmployee(KpiEmployeeOverview e) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => JobDeskPage(initialUsername: e.username),
      ),
    );
  }

  static String _previousMonth(String ym) {
    final p = ym.split('-');
    var y = int.parse(p[0]);
    var m = int.parse(p[1]) - 1;
    if (m < 1) {
      m = 12;
      y--;
    }
    return '${y.toString().padLeft(4, '0')}-${m.toString().padLeft(2, '0')}';
  }

  String _previousMonthLabel() {
    final prev = _previousMonth(_month);
    final p = prev.split('-');
    return '${DateFormatId.monthName(int.parse(p[1]))} ${p[0]}';
  }

  String _monthLabel() {
    final p = _month.split('-');
    return '${DateFormatId.monthName(int.parse(p[1]))} ${p[0]}';
  }

  @override
  Widget build(BuildContext context) {
    return PageScaffold(
      title: 'Rekap KPI',
      busy: _refreshing,
      onRefresh: () => _load(keepData: true),
      child: _loading
          ? const Padding(
              padding: EdgeInsets.symmetric(vertical: 48),
              child: Center(child: BrandPulseLogo(size: 40)),
            )
          : _error != null
              ? _buildError(context)
              : _buildContent(context),
    );
  }

  Widget _buildError(BuildContext context) {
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
          Text(
            _error!,
            style: Theme.of(context)
                .textTheme
                .bodyMedium
                ?.copyWith(color: context.danger),
          ),
          const SizedBox(height: 8),
          TextButton.icon(
            onPressed: _load,
            icon: const Icon(Icons.refresh_rounded, size: 18),
            label: const Text('Coba lagi'),
          ),
        ],
      ),
    );
  }

  Widget _buildContent(BuildContext context) {
    final today = WorkCalendar.dateOnly(DateTime.now());
    final period = _periodFor(_month);
    final divisions = {
      for (final e in _items)
        if (e.divisionLabel.isNotEmpty) e.divisionLabel,
    }.toList()..sort();
    final filtered = filterSortKpiOverview(
      _items,
      query: _search.text,
      division: _division,
      sort: _sort,
      period: period,
    );

    var withDaily = 0;
    var filledToday = 0;
    var scoreSum = 0.0;
    var scoreCount = 0;
    var closingTotal = 0;
    for (final e in _items) {
      final score = kpiScoreOf(e.assignments, period: period);
      if (score != null) {
        scoreSum += score;
        scoreCount++;
      }
      final daily = e.assignments.where((a) => a.kind == 'daily_task').toList();
      if (daily.isNotEmpty) {
        withDaily++;
        if (daily.every((a) => kpiFilledOn(a, today))) filledToday++;
      }
      for (final a in e.assignments) {
        if (a.kind == 'project') {
          closingTotal += kpiMetricOf(a, period: period).actual.round();
        }
      }
    }
    final avgScore = scoreCount > 0 ? scoreSum / scoreCount : null;
    final prevLabel = _previousMonthLabel();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _periodCard(context),
        const SizedBox(height: 16),
        LayoutBuilder(
          builder: (context, constraints) {
            final w = constraints.maxWidth;
            final cols = w >= 720 ? 4 : 2;
            const gap = 12.0;
            final itemWidth = (w - gap * (cols - 1)) / cols;
            final tiles = <Widget>[
              _overviewTile(context, 'Karyawan aktif', '${_items.length}'),
              _overviewTile(context, 'Skor KPI', avgScore == null ? '—' : formatPercent(avgScore)),
              if (withDaily > 0)
                _overviewTile(context, 'Isi tugas hari ini', '$filledToday/$withDaily'),
              if (closingTotal > 0)
                _overviewTile(context, 'Total closing', formatRupiah(closingTotal)),
            ];
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                for (final t in tiles) SizedBox(width: itemWidth, child: t),
              ],
            );
          },
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _search,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(
            labelText: 'Cari karyawan',
            prefixIcon: Icon(Icons.search, size: 20),
          ),
        ),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, constraints) {
            final divisionField = DropdownButtonFormField<String>(
              key: ValueKey('division-$_division'),
              initialValue: _division,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Divisi',
                prefixIcon: Icon(Icons.apartment_outlined, size: 18),
              ),
              items: [
                const DropdownMenuItem(value: '', child: Text('Semua divisi')),
                for (final d in divisions)
                  DropdownMenuItem(value: d, child: Text(d)),
              ],
              onChanged: (v) => setState(() => _division = v ?? ''),
            );
            final sortField = DropdownButtonFormField<String>(
              key: ValueKey('sort-$_sort'),
              initialValue: _sort,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Urutkan',
                prefixIcon: Icon(Icons.sort_rounded, size: 18),
              ),
              items: const [
                DropdownMenuItem(value: 'name', child: Text('Nama (A–Z)')),
                DropdownMenuItem(
                  value: 'scoreAsc',
                  child: Text('Skor KPI terendah'),
                ),
                DropdownMenuItem(
                  value: 'scoreDesc',
                  child: Text('Skor KPI tertinggi'),
                ),
              ],
              onChanged: (v) => setState(() => _sort = v ?? 'name'),
            );
            if (constraints.maxWidth >= 560) {
              return Row(
                children: [
                  Expanded(child: divisionField),
                  const SizedBox(width: 12),
                  Expanded(child: sortField),
                ],
              );
            }
            return Column(
              children: [
                divisionField,
                const SizedBox(height: 12),
                sortField,
              ],
            );
          },
        ),
        const SizedBox(height: 14),
        if (filtered.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Center(
              child: Text(
                'Tidak ada karyawan yang cocok',
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: context.inkSecondary,
                    ),
              ),
            ),
          )
        else
          for (final e in filtered)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: _OverviewEmployeeCard(
                employee: e,
                today: today,
                period: period,
                prevScore: _prevScores[e.username],
                prevMonthLabel: prevLabel,
                onTap: () => _openEmployee(e),
              ),
            ),
      ],
    );
  }

  Widget _overviewTile(BuildContext context, String label, String value) {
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
          Text(
            label,
            style: Theme.of(context).textTheme.bodySmall,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    fontSize: 20,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _periodCard(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final now = DateTime.now();
    final isCurrent = _month == kpiMonthParam(now);
    return Container(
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
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Periode', style: textTheme.bodySmall),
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
            Align(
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
        ],
      ),
    );
  }
}

String _initials(String name) {
  final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
  if (parts.isEmpty) return '?';
  if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();
  return (parts[0].substring(0, 1) + parts[1].substring(0, 1)).toUpperCase();
}

class _OverviewEmployeeCard extends StatelessWidget {
  const _OverviewEmployeeCard({
    required this.employee,
    required this.today,
    this.period,
    required this.prevScore,
    required this.prevMonthLabel,
    required this.onTap,
  });
  final KpiEmployeeOverview employee;
  final DateTime today;
  final KpiPeriod? period;
  final double? prevScore;
  final String prevMonthLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final assignments = employee.assignments;
    final score = kpiScoreOf(assignments, period: period);
    final targetCount = kpiTargetCount(assignments, period: period);
    final achieved = kpiAchievedCount(assignments, period: period);
    final noInput = assignments
        .where((a) => kpiStatusOf(a, period: period) == KpiStatus.noInput)
        .length;

    final closing = assignments.where((a) => a.kind == 'project');
    var closingActual = 0;
    var closingTarget = 0.0;
    for (final a in closing) {
      final m = kpiMetricOf(a, period: period);
      closingActual += m.actual.round();
      closingTarget += m.target;
    }

    final clientAssignments = assignments.where((a) => a.kind == 'client').toList();
    var clientActual = 0;
    var clientTarget = 0.0;
    for (final a in clientAssignments) {
      final m = kpiMetricOf(a, period: period);
      clientActual += m.inputCount;
      clientTarget += m.target;
    }

    double? percent;
    for (final a in assignments.where((a) => a.kind == 'percent_admin')) {
      if (a.entries.isNotEmpty) percent = a.entries.first.percentValue;
    }

    final dailyAssignments =
        assignments.where((a) => a.kind == 'daily_task').toList();
    final dailyFilled =
        dailyAssignments.where((a) => kpiFilledOn(a, today)).length;

    final noteAssignments =
        assignments.where((a) => a.kind == 'note').toList();
    var noteToday = 0;
    final noteTitles = <String>[];
    for (final a in noteAssignments) {
      final todayEntries = kpiEntriesOnDate(a, today);
      noteToday += todayEntries.length;
      for (final e in todayEntries) {
        final t = e.note.trim();
        if (t.isNotEmpty) noteTitles.add(t);
      }
    }
    final notePreview = noteTitles.isEmpty
        ? ''
        : (noteTitles.join(', ').length > 80
            ? '${noteTitles.join(', ').substring(0, 80)}…'
            : noteTitles.join(', '));

    final metrics = <String>[
      if (closing.isNotEmpty)
        closingTarget > 0
            ? 'Closing ${formatRupiah(closingActual)} / ${formatRupiah(closingTarget)}'
            : 'Closing ${formatRupiah(closingActual)}',
      if (clientAssignments.isNotEmpty)
        clientTarget > 0
            ? 'Client baru $clientActual/${formatNumber(clientTarget)}'
            : 'Client baru $clientActual',
      if (percent != null) 'Keuntungan ${formatPercent(percent)}',
      if (dailyAssignments.isNotEmpty)
        'Tugas harian $dailyFilled/${dailyAssignments.length} hari ini',
      if (noteAssignments.isNotEmpty)
        noteToday > 0
            ? 'Aktivitas hari ini $noteToday: $notePreview'
            : 'Aktivitas hari ini: belum ada',
    ];

    return Material(
      color: context.surface,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: context.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: context.surfaceMuted,
                      shape: BoxShape.circle,
                    ),
                    child: Text(
                      _initials(employee.fullName),
                      style: textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: context.inkSecondary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          employee.fullName,
                          style: textTheme.bodyLarge?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          [
                            if (employee.divisionLabel.isNotEmpty)
                              employee.divisionLabel,
                            if (employee.position.isNotEmpty) employee.position,
                          ].join(' · '),
                          style: textTheme.bodySmall,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(
                    Icons.chevron_right_rounded,
                    color: context.inkTertiary,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (assignments.isEmpty)
                Text(
                  'Belum ada indikator KPI',
                  style: textTheme.bodySmall?.copyWith(
                    color: context.inkSecondary,
                  ),
                )
              else ...[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Skor KPI', style: textTheme.bodySmall),
                          const SizedBox(height: 2),
                          Text(
                            score == null ? '—' : formatPercent(score),
                            style: textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                              fontSize: 22,
                              height: 1.1,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                          if (score != null && prevScore != null) ...[
                            const SizedBox(height: 2),
                            _ScoreDelta(
                              current: score,
                              previous: prevScore!,
                              prevMonthLabel: prevMonthLabel,
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (targetCount > 0)
                      Text(
                        'Tercapai $achieved/$targetCount',
                        style: textTheme.bodySmall?.copyWith(
                          color: context.inkSecondary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                  ],
                ),
                if (score != null) ...[
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: (score / 100).clamp(0, 1).toDouble(),
                      minHeight: 6,
                      backgroundColor: context.border.withValues(alpha: 0.6),
                      valueColor:
                          AlwaysStoppedAnimation<Color>(context.accentText),
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                Wrap(
                  spacing: 12,
                  runSpacing: 4,
                  children: [
                    for (final m in metrics)
                      Text(
                        m,
                        style: textTheme.bodySmall?.copyWith(
                          color: context.ink,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    if (dailyAssignments.isNotEmpty) ...[
                      Icon(
                        dailyFilled == dailyAssignments.length
                            ? Icons.check_circle_rounded
                            : Icons.schedule_rounded,
                        size: 15,
                        color: dailyFilled == dailyAssignments.length
                            ? context.success
                            : context.warning,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          dailyFilled == dailyAssignments.length
                              ? 'Tugas hari ini sudah diisi'
                              : 'Belum lengkap isi tugas hari ini',
                          style: textTheme.bodySmall?.copyWith(
                            color: dailyFilled == dailyAssignments.length
                                ? context.success
                                : context.warning,
                          ),
                        ),
                      ),
                    ] else
                      const Spacer(),
                    if (noInput > 0)
                      Text(
                        '$noInput belum ada input',
                        style: textTheme.bodySmall?.copyWith(
                          color: context.inkSecondary,
                        ),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Selisih skor KPI dibanding bulan sebelumnya.
class _ScoreDelta extends StatelessWidget {
  const _ScoreDelta({
    required this.current,
    required this.previous,
    required this.prevMonthLabel,
  });
  final double current;
  final double previous;
  final String prevMonthLabel;

  @override
  Widget build(BuildContext context) {
    final diff = current - previous;
    final same = diff.abs() < 0.05;
    final text = same
        ? 'Sama dengan $prevMonthLabel'
        : '${diff > 0 ? '+' : '−'}${formatPercent(diff.abs())} vs $prevMonthLabel';
    final color = same
        ? context.inkSecondary
        : (diff > 0 ? context.success : context.danger);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          same
              ? Icons.remove_rounded
              : (diff > 0 ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded),
          size: 13,
          color: color,
        ),
        const SizedBox(width: 2),
        Flexible(
          child: Text(
            text,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: color,
                  fontSize: 12,
                ),
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}
