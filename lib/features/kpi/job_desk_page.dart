import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/app_scope.dart';
import '../../core/theme/theme_colors.dart';
import '../../core/utils/date_format_id.dart';
import '../../core/widgets/brand_loading.dart';
import '../../core/widgets/page_scaffold.dart';
import '../../core/widgets/panel.dart';
import '../../data/auth_repository.dart';
import '../../data/employee_repository.dart';
import '../../data/kpi_repository.dart';

class JobDeskPage extends StatefulWidget {
  const JobDeskPage({super.key});
  @override
  State<JobDeskPage> createState() => _JobDeskPageState();
}

class _JobDeskPageState extends State<JobDeskPage> {
  bool _loading = true;
  String? _error;
  KpiMonthData? _data;
  late String _month; // YYYY-MM
  bool _didLoad = false;
  List<EmployeeAccount> _employees = const [];
  EmployeeAccount? _selectedEmployee;

  bool get _isSuperAdmin => SessionScope.userOf(context).role == UserRole.superadmin;
  bool get _canViewTeam {
    final r = SessionScope.userOf(context).role;
    return r == UserRole.superadmin || r == UserRole.bod || r == UserRole.manager;
  }

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _month = '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}';
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_didLoad) return;
    _didLoad = true;
    _load();
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final deps = AppScope.of(context);
      final user = SessionScope.userOf(context);
      if (_isSuperAdmin && _employees.isEmpty) {
        final list = await deps.employees.fetchEmployees(user);
        _employees = list.where((e) => e.active).toList()
          ..sort((a, b) => a.fullName.toLowerCase().compareTo(b.fullName.toLowerCase()));
        _selectedEmployee ??= _employees.where((e) => e.username == user.username).firstOrNull ?? (_employees.isNotEmpty ? _employees.first : null);
      }
      final data = (_isSuperAdmin && _selectedEmployee != null)
          ? await deps.kpi.fetchForUser(user, username: _selectedEmployee!.username, month: _month)
          : await deps.kpi.fetchMine(user, month: _month);
      if (!mounted) return;
      setState(() { _data = data; _loading = false; });
    } catch (e) {
      if (!mounted) return;
      setState(() { _error = e.toString().replaceFirst('Exception: ', ''); _loading = false; });
    }
  }

  void _changeMonth(int delta) {
    final parts = _month.split('-');
    var y = int.parse(parts[0]);
    var m = int.parse(parts[1]) + delta;
    while (m > 12) { m -= 12; y++; }
    while (m < 1) { m += 12; y--; }
    setState(() { _month = '${y.toString().padLeft(4, '0')}-${m.toString().padLeft(2, '0')}'; });
    _load();
  }

  Future<void> _createAssignment() async {
    final target = _selectedEmployee;
    if (target == null) return;
    final title = TextEditingController();
    String kind = 'project';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setS) => AlertDialog(
        title: Text('Tambah Indikator KPI untuk ${target.fullName}'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: title, decoration: const InputDecoration(labelText: 'Nama indikator', border: OutlineInputBorder())),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            value: kind,
            decoration: const InputDecoration(labelText: 'Tipe input', border: OutlineInputBorder()),
            items: const [
              DropdownMenuItem(value: 'project', child: Text('Project + Nominal PO')),
              DropdownMenuItem(value: 'client', child: Text('Client / Area baru')),
              DropdownMenuItem(value: 'percent_admin', child: Text('Persentase (diisi admin)')),
              DropdownMenuItem(value: 'note', child: Text('Catatan bebas')),
            ],
            onChanged: (v) => setS(() => kind = v ?? 'project'),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Simpan')),
        ],
      )),
    );
    if (ok != true) return;
    final t = title.text.trim();
    if (t.isEmpty) return;
    try {
      final deps = AppScope.of(context);
      final user = SessionScope.userOf(context);
      await deps.kpi.createAssignment(actor: user, username: target.username, title: t, kind: kind);
      _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))));
    }
  }

  Future<void> _addEntry(KpiAssignment a) async {
    final isAdmin = _isSuperAdmin;
    final projectName = TextEditingController();
    final amount = TextEditingController();
    final clientName = TextEditingController();
    final note = TextEditingController();
    final percent = TextEditingController(text: a.entries.isNotEmpty && a.kind == 'percent_admin' && a.entries.first.percentValue != null ? a.entries.first.percentValue.toString() : '');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Tambah: ${a.title}'),
        content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (a.kind == 'project') ...[
            TextField(controller: projectName, decoration: const InputDecoration(labelText: 'Nama project', border: OutlineInputBorder())),
            const SizedBox(height: 10),
            TextField(controller: amount, keyboardType: TextInputType.number, inputFormatters: [FilteringTextInputFormatter.digitsOnly], decoration: const InputDecoration(labelText: 'Nominal PO (Rp)', border: OutlineInputBorder())),
          ],
          if (a.kind == 'client')
            TextField(controller: clientName, decoration: const InputDecoration(labelText: 'Nama client / area', border: OutlineInputBorder())),
          if (a.kind == 'note')
            TextField(controller: note, decoration: const InputDecoration(labelText: 'Catatan / aktivitas', border: OutlineInputBorder()), minLines: 2, maxLines: 4),
          if (a.kind == 'percent_admin')
            TextField(controller: percent, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Persentase keuntungan (%)', border: OutlineInputBorder())),
          if (a.kind == 'percent_admin' && !isAdmin)
            const Padding(padding: EdgeInsets.only(top: 8), child: Text('Hanya admin yang bisa mengisi indikator ini.')),
        ])),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Simpan')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      final deps = AppScope.of(context);
      final user = SessionScope.userOf(context);
      await deps.kpi.addEntry(
        actor: user,
        assignmentId: a.id,
        month: _month,
        projectName: projectName.text.trim(),
        amount: int.tryParse(amount.text.trim()) ?? 0,
        clientName: clientName.text.trim(),
        note: note.text.trim(),
        percentValue: a.kind == 'percent_admin' ? double.tryParse(percent.text.trim().replaceAll(',', '.')) : null,
      );
      _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))));
    }
  }

  Future<void> _deleteEntry(KpiEntry e) async {
    try {
      final deps = AppScope.of(context);
      final user = SessionScope.userOf(context);
      await deps.kpi.deleteEntry(actor: user, id: e.id);
      _load();
    } catch (err) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err.toString().replaceFirst('Exception: ', ''))));
    }
  }

  Future<void> _deleteAssignment(KpiAssignment a) async {
    final ok = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('Hapus indikator?'),
      content: Text('Indikator "${a.title}" dan semua entrinya akan dihapus.'),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx,false), child: const Text('Batal')), FilledButton(onPressed: () => Navigator.pop(ctx,true), child: const Text('Hapus'))],
    ));
    if (ok != true) return;
    try {
      final deps = AppScope.of(context);
      final user = SessionScope.userOf(context);
      await deps.kpi.deleteAssignment(actor: user, id: a.id);
      _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))));
    }
  }

  String _monthLabel() {
    final p = _month.split('-');
    return '${DateFormatId.monthName(int.parse(p[1]))} ${p[0]}';
  }

  String _rupiah(int v) {
    final s = v.toString();
    final b = StringBuffer();
    for (int i = 0; i < s.length; i++) { final pos = s.length - i; b.write(s[i]); if (pos > 1 && pos % 3 == 1) b.write('.'); }
    return 'Rp $b';
  }

  @override
  Widget build(BuildContext context) {
    final isAdmin = _isSuperAdmin;
    final data = _data;
    return PageScaffold(
      title: 'KPI Bulanan',
      child: _loading
          ? const Padding(padding: EdgeInsets.symmetric(vertical: 32), child: Center(child: BrandPulseLogo(size: 36)))
          : _error != null
              ? Panel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(_error!, style: TextStyle(color: context.danger)), const SizedBox(height: 8), TextButton(onPressed: _load, child: const Text('Coba lagi'))]))
              : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  if (_isSuperAdmin) ...[
                    Panel(child: DropdownButtonFormField<String>(
                      value: _selectedEmployee?.username,
                      decoration: const InputDecoration(labelText: 'Pilih karyawan', border: OutlineInputBorder()),
                      items: [for (final e in _employees) DropdownMenuItem(value: e.username, child: Text(e.fullName, overflow: TextOverflow.ellipsis))],
                      onChanged: (v) { setState(() => _selectedEmployee = _employees.where((e) => e.username == v).firstOrNull); _load(); },
                    )),
                    const SizedBox(height: 12),
                  ],
                  Panel(child: Row(children: [
                    IconButton(onPressed: () => _changeMonth(-1), icon: const Icon(Icons.chevron_left)),
                    Expanded(child: Center(child: Text(_monthLabel(), style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)))),
                    IconButton(onPressed: () => _changeMonth(1), icon: const Icon(Icons.chevron_right)),
                  ])),
                  const SizedBox(height: 12),
                  if (isAdmin)
                    Align(alignment: Alignment.centerLeft, child: FilledButton.icon(onPressed: _selectedEmployee == null ? null : _createAssignment, icon: const Icon(Icons.add), label: const Text('Tambah Indikator KPI'))),
                  if (isAdmin) const SizedBox(height: 12),
                  if (data == null || data.assignments.isEmpty)
                    Panel(child: Text(isAdmin ? 'Belum ada indikator KPI untuk karyawan ini. Tambahkan indikator (mis. Closing penjualan, Customer baru, % keuntungan).' : 'Belum ada indikator KPI untuk bulan ini.', style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: context.inkSecondary)))
                  else
                    for (final a in data.assignments) Padding(padding: const EdgeInsets.only(bottom: 12), child: _AssignmentCard(
                      assignment: a,
                      isAdmin: isAdmin,
                      isOwner: a.username == SessionScope.userOf(context).username,
                      rupiah: _rupiah,
                      onAdd: () => _addEntry(a),
                      onDeleteEntry: _deleteEntry,
                      onDeleteAssignment: () => _deleteAssignment(a),
                    )),
                ]),
    );
  }
}

class _AssignmentCard extends StatelessWidget {
  const _AssignmentCard({required this.assignment, required this.isAdmin, required this.isOwner, required this.rupiah, required this.onAdd, required this.onDeleteEntry, required this.onDeleteAssignment});
  final KpiAssignment assignment;
  final bool isAdmin;
  final bool isOwner;
  final String Function(int) rupiah;
  final VoidCallback onAdd;
  final void Function(KpiEntry) onDeleteEntry;
  final VoidCallback onDeleteAssignment;

  String get _kindLabel {
    switch (assignment.kind) {
      case 'project': return 'Project + Nominal PO';
      case 'client': return 'Client / Area baru';
      case 'percent_admin': return 'Persentase (admin)';
      default: return 'Catatan bebas';
    }
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final entries = assignment.entries;
    final canAdd = assignment.kind == 'percent_admin' ? isAdmin : (isOwner || isAdmin);
    return Panel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(assignment.title, style: textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 2),
          Text(_kindLabel, style: textTheme.bodySmall?.copyWith(color: context.inkSecondary)),
        ])),
        if (isAdmin) IconButton(onPressed: onDeleteAssignment, icon: Icon(Icons.delete_outline, color: context.danger), tooltip: 'Hapus indikator'),
      ]),
      const SizedBox(height: 8),
      _summary(context),
      const SizedBox(height: 8),
      if (entries.isEmpty)
        Text('Belum ada input bulan ini.', style: textTheme.bodySmall?.copyWith(color: context.inkSecondary))
      else
        for (final e in entries)
          Container(
            margin: const EdgeInsets.only(bottom: 6),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: context.surfaceMuted, borderRadius: BorderRadius.circular(10)),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(child: _entryLine(context, e)),
              if (canAdd)
                InkWell(onTap: () => onDeleteEntry(e), child: Icon(Icons.close, size: 18, color: context.inkTertiary)),
            ]),
          ),
      const SizedBox(height: 8),
      if (canAdd)
        OutlinedButton.icon(onPressed: onAdd, icon: const Icon(Icons.add), label: Text(assignment.kind == 'percent_admin' ? 'Isi Persentase' : 'Tambah')),
    ]));
  }

  Widget _summary(BuildContext context) {
    final entries = assignment.entries;
    if (assignment.kind == 'project') {
      final total = entries.fold<int>(0, (s, e) => s + e.amount);
      final avg = entries.isEmpty ? 0 : (total / entries.length).round();
      return Wrap(spacing: 12, runSpacing: 6, children: [
        _pill(context, 'Total closing', rupiah(total)),
        _pill(context, 'Rata-rata', entries.isEmpty ? '-' : rupiah(avg)),
        _pill(context, 'Jumlah project', '${entries.length}'),
      ]);
    }
    if (assignment.kind == 'client') {
      return _pill(context, 'Jumlah client/area baru', '${entries.length}');
    }
    if (assignment.kind == 'percent_admin') {
      final v = entries.isNotEmpty ? entries.first.percentValue : null;
      return _pill(context, 'Tingkat keuntungan', v == null ? '-' : '${v.toStringAsFixed(v % 1 == 0 ? 0 : 2)}%');
    }
    return _pill(context, 'Jumlah catatan', '${entries.length}');
  }

  Widget _pill(BuildContext context, String label, String value) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(color: context.accentSubtle, borderRadius: BorderRadius.circular(10)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: Theme.of(context).textTheme.labelSmall?.copyWith(color: context.inkSecondary)),
        const SizedBox(height: 2),
        Text(value, style: Theme.of(context).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w700)),
      ]),
    );
  }

  Widget _entryLine(BuildContext context, KpiEntry e) {
    final t = Theme.of(context).textTheme;
    if (assignment.kind == 'project') {
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(e.projectName, style: t.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
        Text(rupiah(e.amount), style: t.bodySmall?.copyWith(color: context.inkSecondary)),
      ]);
    }
    if (assignment.kind == 'client') {
      return Text(e.clientName, style: t.bodyMedium?.copyWith(fontWeight: FontWeight.w600));
    }
    if (assignment.kind == 'percent_admin') {
      final v = e.percentValue;
      return Text(v == null ? '-' : '${v.toStringAsFixed(v % 1 == 0 ? 0 : 2)}%', style: t.bodyMedium?.copyWith(fontWeight: FontWeight.w700));
    }
    return Text(e.note, style: t.bodyMedium);
  }
}
