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
              DropdownMenuItem(value: 'daily_task', child: Text('Tugas Harian (target/realisasi)')),
              DropdownMenuItem(value: 'monthly_target', child: Text('Target Bulanan (progress)')),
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
    final targetCtrl = TextEditingController();
    final actualCtrl = TextEditingController();
    DateTime selectedDate = DateTime.now();
    bool isDone = false;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setS) => AlertDialog(
        title: Text('Tambah: ${a.title}'),
        content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (a.kind == 'project') ...[
            TextField(controller: projectName, decoration: const InputDecoration(labelText: 'Nama project', border: OutlineInputBorder())),
            const SizedBox(height: 10),
            TextField(controller: amount, keyboardType: TextInputType.number, inputFormatters: [_RupiahInputFormatter()], decoration: const InputDecoration(labelText: 'Nominal PO (Rp)', border: OutlineInputBorder(), prefixText: 'Rp ')),
          ],
          if (a.kind == 'client')
            TextField(controller: clientName, decoration: const InputDecoration(labelText: 'Nama client / area', border: OutlineInputBorder())),
          if (a.kind == 'note')
            TextField(controller: note, decoration: const InputDecoration(labelText: 'Catatan / aktivitas', border: OutlineInputBorder()), minLines: 2, maxLines: 4),
          if (a.kind == 'percent_admin')
            TextField(controller: percent, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Persentase keuntungan (%)', border: OutlineInputBorder())),
          if (a.kind == 'daily_task') ...[
            Row(children: [
              Expanded(child: Text('Tanggal: ${DateFormatId.dayMonthYear(selectedDate)}')),
              TextButton(onPressed: () async {
                final picked = await showDatePicker(context: ctx, initialDate: selectedDate, firstDate: DateTime(2024), lastDate: DateTime(2030));
                if (picked != null) setS(() => selectedDate = picked);
              }, child: const Text('Pilih')),
            ]),
            const SizedBox(height: 8),
            TextField(controller: note, decoration: const InputDecoration(labelText: 'Keterangan tugas (opsional)', border: OutlineInputBorder())),
            const SizedBox(height: 10),
            TextField(controller: targetCtrl, keyboardType: TextInputType.number, inputFormatters: [FilteringTextInputFormatter.digitsOnly], decoration: const InputDecoration(labelText: 'Target (angka, opsional)', border: OutlineInputBorder())),
            const SizedBox(height: 10),
            TextField(controller: actualCtrl, keyboardType: TextInputType.number, inputFormatters: [FilteringTextInputFormatter.digitsOnly], decoration: const InputDecoration(labelText: 'Realisasi (angka, opsional)', border: OutlineInputBorder())),
            const SizedBox(height: 6),
            CheckboxListTile(contentPadding: EdgeInsets.zero, value: isDone, onChanged: (v) => setS(() => isDone = v == true), title: const Text('Selesai')),
          ],
          if (a.kind == 'monthly_target') ...[
            if (isAdmin) ...[
              TextField(controller: targetCtrl, keyboardType: TextInputType.number, inputFormatters: [_RupiahInputFormatter()], decoration: const InputDecoration(labelText: 'Set target bulanan (Rp/angka)', border: OutlineInputBorder(), prefixText: 'Rp ')),
              const SizedBox(height: 6),
              const Text('Isi ini untuk set/update target bulan ini (admin).', style: TextStyle(fontSize: 12)),
              const Divider(height: 20),
            ],
            TextField(controller: actualCtrl, keyboardType: TextInputType.number, inputFormatters: [_RupiahInputFormatter()], decoration: const InputDecoration(labelText: 'Tambah progress/realisasi (Rp/angka)', border: OutlineInputBorder(), prefixText: 'Rp ')),
            const SizedBox(height: 10),
            TextField(controller: note, decoration: const InputDecoration(labelText: 'Keterangan (opsional)', border: OutlineInputBorder())),
          ],
          if (a.kind == 'percent_admin' && !isAdmin)
            const Padding(padding: EdgeInsets.only(top: 8), child: Text('Hanya admin yang bisa mengisi indikator ini.')),
        ])),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Simpan')),
        ],
      )),
    );
    if (ok != true) return;
    try {
      final deps = AppScope.of(context);
      final user = SessionScope.userOf(context);
      final isTargetSet = a.kind == 'monthly_target' && isAdmin && targetCtrl.text.trim().isNotEmpty && actualCtrl.text.trim().isEmpty;
      // If admin fills both target and actual for monthly_target, save target first then actual as separate? Simpler: handle two saves.
      if (a.kind == 'monthly_target' && isAdmin && targetCtrl.text.trim().isNotEmpty) {
        await deps.kpi.addEntry(
          actor: user,
          assignmentId: a.id,
          month: _month,
          targetValue: _parseNum(targetCtrl.text),
          isTargetSet: true,
          note: '__target__',
        );
      }
      final hasProgress = a.kind == 'monthly_target' ? actualCtrl.text.trim().isNotEmpty : true;
      if (hasProgress && !(a.kind == 'monthly_target' && isTargetSet && actualCtrl.text.trim().isEmpty)) {
        if (a.kind == 'monthly_target' && actualCtrl.text.trim().isEmpty) {
          // only target was set
        } else {
          await deps.kpi.addEntry(
            actor: user,
            assignmentId: a.id,
            month: _month,
            projectName: projectName.text.trim(),
            amount: _parseInt(amount.text),
            clientName: clientName.text.trim(),
            note: note.text.trim(),
            percentValue: a.kind == 'percent_admin' ? double.tryParse(percent.text.trim().replaceAll(',', '.')) : null,
            entryDate: a.kind == 'daily_task' ? '${selectedDate.year.toString().padLeft(4,'0')}-${selectedDate.month.toString().padLeft(2,'0')}-${selectedDate.day.toString().padLeft(2,'0')}' : null,
            targetValue: a.kind == 'daily_task' ? _parseNum(targetCtrl.text) : null,
            actualValue: a.kind == 'daily_task' ? _parseNum(actualCtrl.text) : (a.kind == 'monthly_target' ? _parseNum(actualCtrl.text) : null),
            isDone: isDone,
          );
        }
      }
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

  static int _parseInt(String s) => int.tryParse(s.replaceAll('.', '').replaceAll(',', '').trim()) ?? 0;
  static double? _parseNum(String s) {
    final t = s.replaceAll('.', '').replaceAll(',', '.').trim();
    if (t.isEmpty) return null;
    return double.tryParse(t);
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
                  if (isAdmin) ...[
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
                    Panel(child: Text(isAdmin ? 'Belum ada indikator KPI untuk karyawan ini. Tambahkan indikator (mis. Closing penjualan, Customer baru, % keuntungan, Target harian).' : 'Belum ada indikator KPI untuk bulan ini.', style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: context.inkSecondary)))
                  else
                    for (final a in data.assignments) Padding(padding: const EdgeInsets.only(bottom: 12), child: _AssignmentCard(
                      assignment: a,
                      isAdmin: isAdmin,
                      isOwner: a.username == SessionScope.userOf(context).username,
                      onAdd: () => _addEntry(a),
                      onDeleteEntry: _deleteEntry,
                      onDeleteAssignment: () => _deleteAssignment(a),
                    )),
                ]),
    );
  }
}

String _rupiahNum(num v) {
  final s = v.round().toString();
  final b = StringBuffer();
  for (int i = 0; i < s.length; i++) { final pos = s.length - i; b.write(s[i]); if (pos > 1 && pos % 3 == 1) b.write('.'); }
  return 'Rp $b';
}

String _numStr(double v) {
  if (v % 1 == 0) return v.toInt().toString();
  return v.toStringAsFixed(2);
}

class _RupiahInputFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final digits = newValue.text.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isEmpty) return const TextEditingValue();
    final buf = StringBuffer();
    for (int i = 0; i < digits.length; i++) {
      final pos = digits.length - i; buf.write(digits[i]); if (pos > 1 && pos % 3 == 1) buf.write('.');
    }
    final f = buf.toString();
    return TextEditingValue(text: f, selection: TextSelection.collapsed(offset: f.length));
  }
}

class _AssignmentCard extends StatelessWidget {
  const _AssignmentCard({required this.assignment, required this.isAdmin, required this.isOwner, required this.onAdd, required this.onDeleteEntry, required this.onDeleteAssignment});
  final KpiAssignment assignment;
  final bool isAdmin;
  final bool isOwner;
  final VoidCallback onAdd;
  final void Function(KpiEntry) onDeleteEntry;
  final VoidCallback onDeleteAssignment;

  String get _kindLabel {
    switch (assignment.kind) {
      case 'project': return 'Project + Nominal PO';
      case 'client': return 'Client / Area baru';
      case 'percent_admin': return 'Persentase (admin)';
      case 'daily_task': return 'Tugas Harian (target/realisasi)';
      case 'monthly_target': return 'Target Bulanan (progress)';
      default: return 'Catatan bebas';
    }
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final entries = assignment.entries;
    final canAdd = (assignment.kind == 'percent_admin') ? isAdmin : (isOwner || isAdmin);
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
        for (final e in entries.where((e) => !(assignment.kind == 'monthly_target' && e.note == '__target__')))
          Container(
            margin: const EdgeInsets.only(bottom: 6),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: context.surfaceMuted, borderRadius: BorderRadius.circular(10)),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(child: _entryLine(context, e)),
              if (canAdd) InkWell(onTap: () => onDeleteEntry(e), child: Icon(Icons.close, size: 18, color: context.inkTertiary)),
            ]),
          ),
      const SizedBox(height: 8),
      if (canAdd)
        OutlinedButton.icon(onPressed: onAdd, icon: const Icon(Icons.add), label: Text(
          assignment.kind == 'percent_admin' ? 'Isi Persentase' :
          assignment.kind == 'monthly_target' ? 'Set Target / Progress' : 'Tambah')),
    ]));
  }

  Widget _summary(BuildContext context) {
    final entries = assignment.entries;
    if (assignment.kind == 'project') {
      final total = entries.fold<int>(0, (s, e) => s + e.amount);
      final avg = entries.isEmpty ? 0 : (total / entries.length).round();
      return Wrap(spacing: 8, runSpacing: 8, children: [
        _pill(context, 'Total closing', _rupiahNum(total)),
        _pill(context, 'Rata-rata', entries.isEmpty ? '-' : _rupiahNum(avg)),
        _pill(context, 'Jumlah project', '${entries.length}'),
      ]);
    }
    if (assignment.kind == 'client') {
      return _pill(context, 'Jumlah client/area baru', '${entries.length}');
    }
    if (assignment.kind == 'percent_admin') {
      final v = entries.isNotEmpty ? entries.first.percentValue : null;
      return _pill(context, 'Tingkat keuntungan', v == null ? '-' : '${_numStr(v)}%');
    }
    if (assignment.kind == 'daily_task') {
      final target = entries.fold<double>(0, (s, e) => s + (e.targetValue ?? 0));
      final actual = entries.fold<double>(0, (s, e) => s + (e.actualValue ?? 0));
      final done = entries.where((e) => e.isDone).length;
      final pct = target > 0 ? ((actual / target) * 100) : null;
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Wrap(spacing: 8, runSpacing: 8, children: [
          _pill(context, 'Target', target == 0 ? '-' : _numStr(target)),
          _pill(context, 'Realisasi', actual == 0 && entries.isEmpty ? '-' : _numStr(actual)),
          _pill(context, 'Pencapaian', pct == null ? '-' : '${_numStr(pct)}%'),
          _pill(context, 'Selesai', '$done/${entries.length} hari'),
        ]),
        if (target > 0) ...[
          const SizedBox(height: 8),
          ClipRRect(borderRadius: BorderRadius.circular(999), child: LinearProgressIndicator(value: (actual / target).clamp(0, 1).toDouble(), minHeight: 8)),
        ],
      ]);
    }
    if (assignment.kind == 'monthly_target') {
      final targetEntry = entries.where((e) => e.note == '__target__').firstOrNull;
      final progressEntries = entries.where((e) => e.note != '__target__').toList();
      final target = targetEntry?.targetValue ?? 0;
      final actual = progressEntries.fold<double>(0, (s, e) => s + (e.actualValue ?? 0));
      final pct = target > 0 ? ((actual / target) * 100) : 0.0;
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Wrap(spacing: 8, runSpacing: 8, children: [
          _pill(context, 'Target bulan ini', target == 0 ? 'Belum diset' : _rupiahNum(target)),
          _pill(context, 'Realisasi', _rupiahNum(actual)),
          _pill(context, 'Sisa', target <= 0 ? '-' : _rupiahNum((target - actual).clamp(0, double.infinity))),
          _pill(context, 'Progress', target <= 0 ? '-' : '${_numStr(pct)}%'),
        ]),
        if (target > 0) ...[
          const SizedBox(height: 8),
          ClipRRect(borderRadius: BorderRadius.circular(999), child: LinearProgressIndicator(value: (actual / target).clamp(0, 1).toDouble(), minHeight: 8)),
        ],
      ]);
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
        Text(_rupiahNum(e.amount), style: t.bodySmall?.copyWith(color: context.inkSecondary)),
      ]);
    }
    if (assignment.kind == 'client') return Text(e.clientName, style: t.bodyMedium?.copyWith(fontWeight: FontWeight.w600));
    if (assignment.kind == 'percent_admin') {
      final v = e.percentValue;
      return Text(v == null ? '-' : '${_numStr(v)}%', style: t.bodyMedium?.copyWith(fontWeight: FontWeight.w700));
    }
    if (assignment.kind == 'daily_task') {
      final date = e.entryDate == null ? '' : DateFormatId.dayMonthYear(e.entryDate!);
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(date, style: t.bodySmall?.copyWith(color: context.inkSecondary))),
          if (e.isDone) Icon(Icons.check_circle, size: 16, color: context.success),
        ]),
        if (e.note.isNotEmpty) Text(e.note, style: t.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
        Text('Target: ${e.targetValue == null ? '-' : _numStr(e.targetValue!)}  •  Realisasi: ${e.actualValue == null ? '-' : _numStr(e.actualValue!)}', style: t.bodySmall),
      ]);
    }
    if (assignment.kind == 'monthly_target') {
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Realisasi: ${e.actualValue == null ? '-' : _rupiahNum(e.actualValue!)}', style: t.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
        if (e.note.isNotEmpty && e.note != '__target__') Text(e.note, style: t.bodySmall?.copyWith(color: context.inkSecondary)),
      ]);
    }
    return Text(e.note, style: t.bodyMedium);
  }
}
