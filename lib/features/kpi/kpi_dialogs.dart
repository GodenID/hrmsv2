import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/app_scope.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/theme_colors.dart';
import '../../core/utils/date_format_id.dart';
import '../../core/widgets/form_widgets.dart';
import '../../data/auth_repository.dart';
import '../../data/employee_repository.dart';
import '../../data/kpi_repository.dart';
import 'kpi_kinds.dart';

const BorderRadius _dialogRadius = BorderRadius.all(Radius.circular(16));

String _cleanError(Object e) =>
    e.toString().replaceFirst('Exception: ', '');

int parseRupiah(String s) =>
    int.tryParse(s.replaceAll('.', '').replaceAll(',', '').trim()) ?? 0;

double? parseNumber(String s) {
  final t = s.replaceAll('.', '').replaceAll(',', '.').trim();
  if (t.isEmpty) return null;
  return double.tryParse(t);
}

double? parseDecimal(String s) {
  final t = s.replaceAll(',', '.').trim();
  if (t.isEmpty) return null;
  return double.tryParse(t);
}

String formatRupiah(num v) {
  final s = v.round().toString();
  final b = StringBuffer();
  for (int i = 0; i < s.length; i++) {
    final pos = s.length - i;
    b.write(s[i]);
    if (pos > 1 && pos % 3 == 1) b.write('.');
  }
  return 'Rp $b';
}

String formatNumber(double v) {
  if (v % 1 == 0) return v.toInt().toString();
  return v.toStringAsFixed(2);
}

/// Input angka rupiah: mengetik 100000000 -> tampil 100.000.000.
class RupiahInputFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final digits = newValue.text.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isEmpty) return const TextEditingValue();
    final buf = StringBuffer();
    for (int i = 0; i < digits.length; i++) {
      final pos = digits.length - i;
      buf.write(digits[i]);
      if (pos > 1 && pos % 3 == 1) buf.write('.');
    }
    final f = buf.toString();
    return TextEditingValue(
      text: f,
      selection: TextSelection.collapsed(offset: f.length),
    );
  }
}

Future<bool> showKpiConfirm({
  required BuildContext context,
  required String title,
  required String message,
  String confirmLabel = 'Hapus',
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      shape: const RoundedRectangleBorder(borderRadius: _dialogRadius),
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('Batal'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return ok == true;
}

/// Dialog admin: tambah indikator KPI untuk seorang karyawan.
///
/// [user] dikirim dari halaman pemanggil karena route dialog berada di root
/// navigator (di luar [SessionScope] milik shell).
Future<bool> showCreateAssignmentDialog({
  required BuildContext context,
  required EmployeeAccount target,
  required AuthUser user,
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (_) => _CreateAssignmentDialog(target: target, user: user),
  );
  return ok == true;
}

/// Dialog admin: ubah nama indikator & target harian.
Future<bool> showEditAssignmentDialog({
  required BuildContext context,
  required KpiAssignment assignment,
  required AuthUser user,
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (_) => _CreateAssignmentDialog(
      target: null,
      existing: assignment,
      user: user,
    ),
  );
  return ok == true;
}

class _CreateAssignmentDialog extends StatefulWidget {
  const _CreateAssignmentDialog({
    required this.target,
    required this.user,
    this.existing,
  });
  final EmployeeAccount? target;
  final AuthUser user;
  final KpiAssignment? existing;

  @override
  State<_CreateAssignmentDialog> createState() =>
      _CreateAssignmentDialogState();
}

class _CreateAssignmentDialogState extends State<_CreateAssignmentDialog> {
  final _title = TextEditingController();
  final _dailyTarget = TextEditingController();
  late String _kind;
  bool _saving = false;
  String? _error;

  bool get _isEdit => widget.existing != null;

  static const _dailyPresets = <(String, int)>[
    ('Follow up', 5),
    ('Presentasi', 2),
    ('Penawaran', 1),
    ('Meeting', 1),
  ];

  @override
  void initState() {
    super.initState();
    final ex = widget.existing;
    if (ex != null) {
      _title.text = ex.title;
      _kind = ex.kind;
      if (ex.dailyTarget != null) {
        _dailyTarget.text = formatNumber(ex.dailyTarget!);
      }
    } else {
      _kind = 'project';
    }
  }

  @override
  void dispose() {
    _title.dispose();
    _dailyTarget.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final title = _title.text.trim();
    if (title.isEmpty) {
      setState(() => _error = 'Nama indikator wajib diisi.');
      return;
    }
    final dailyTarget = _kind == 'daily_task'
        ? double.tryParse(_dailyTarget.text.replaceAll('.', '').trim())
        : null;
    if (_kind == 'daily_task' &&
        _dailyTarget.text.trim().isNotEmpty &&
        (dailyTarget == null || dailyTarget <= 0)) {
      setState(() => _error = 'Target harian harus lebih dari 0.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final deps = AppScope.of(context);
      final user = widget.user;
      final ex = widget.existing;
      if (ex != null) {
        await deps.kpi.updateAssignment(
          actor: user,
          id: ex.id,
          title: title,
          dailyTarget: dailyTarget,
        );
      } else {
        await deps.kpi.createAssignment(
          actor: user,
          username: widget.target!.username,
          title: title,
          kind: _kind,
          dailyTarget: dailyTarget,
        );
      }
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = _cleanError(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final targetName = widget.existing?.fullName ?? widget.target?.fullName ?? '';
    return AlertDialog(
      shape: const RoundedRectangleBorder(borderRadius: _dialogRadius),
      insetPadding: const EdgeInsets.all(20),
      titlePadding: const EdgeInsets.fromLTRB(22, 20, 22, 6),
      contentPadding: const EdgeInsets.fromLTRB(22, 6, 22, 8),
      actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(_isEdit ? 'Ubah Indikator KPI' : 'Tambah Indikator KPI'),
          const SizedBox(height: 3),
          Text(
            targetName.isEmpty ? '' : 'Untuk $targetName',
            style: textTheme.bodySmall,
          ),
        ],
      ),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _title,
                autofocus: true,
                enabled: !_saving,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Nama indikator',
                  hintText: 'Mis. Closing penjualan',
                ),
              ),
              if (_isEdit) ...[
                const SizedBox(height: 8),
                Text(
                  'Tipe: ${kpiKindStyle(context, _kind).label}',
                  style: textTheme.bodySmall,
                ),
              ],
              if (!_isEdit) ...[
                const SizedBox(height: 16),
                Text('Tipe indikator', style: textTheme.labelMedium),
                const SizedBox(height: 8),
                for (final k in kpiKinds)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: _kindOption(context, k),
                  ),
              ],
              if (_kind == 'daily_task') ...[
                const SizedBox(height: 4),
                TextField(
                  controller: _dailyTarget,
                  enabled: !_saving,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(
                    labelText: 'Target harian (opsional)',
                    hintText: 'Mis. 13',
                    helperText: 'Acuan realisasi tiap hari, mis. 13 invoice/hari',
                  ),
                ),
                if (!_isEdit) ...[
                  const SizedBox(height: 8),
                  Text('Template cepat:', style: textTheme.labelSmall),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final preset in _dailyPresets)
                        ActionChip(
                          label: Text('${preset.$1} ${preset.$2}x'),
                          onPressed: _saving
                              ? null
                              : () {
                                  setState(() {
                                    _title.text = preset.$1;
                                    _dailyTarget.text = '${preset.$2}';
                                  });
                                },
                        ),
                    ],
                  ),
                ],
              ],
              if (_error != null) ...[
                const SizedBox(height: 8),
                FormErrorBanner(message: _error!),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context, false),
          child: const Text('Batal'),
        ),
        FilledButton(
          onPressed: _saving ? null : _submit,
          child: _saving
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : const Text('Simpan'),
        ),
      ],
    );
  }

  Widget _kindOption(BuildContext context, String kind) {
    final style = kpiKindStyle(context, kind);
    final selected = _kind == kind;
    return Material(
      color: selected ? style.background : context.surface,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: _saving ? null : () => setState(() => _kind = kind),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: selected ? style.color : context.border,
              width: selected ? 1.5 : 1,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: style.background,
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Icon(style.icon, size: 18, color: style.color),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      style.label,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                    Text(
                      style.description,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              if (selected)
                Icon(Icons.check_circle_rounded, size: 20, color: style.color),
            ],
          ),
        ),
      ),
    );
  }
}

/// Dialog tambah entri / set target / isi persentase untuk satu indikator.
Future<bool> showKpiEntryDialog({
  required BuildContext context,
  required KpiAssignment assignment,
  required String month,
  required bool isAdmin,
  required AuthUser user,
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (_) => _EntryDialog(
      assignment: assignment,
      month: month,
      isAdmin: isAdmin,
      user: user,
    ),
  );
  return ok == true;
}

class _EntryDialog extends StatefulWidget {
  const _EntryDialog({
    required this.assignment,
    required this.month,
    required this.isAdmin,
    required this.user,
  });
  final KpiAssignment assignment;
  final String month;
  final bool isAdmin;
  final AuthUser user;

  @override
  State<_EntryDialog> createState() => _EntryDialogState();
}

class _EntryDialogState extends State<_EntryDialog> {
  final _projectName = TextEditingController();
  final _amount = TextEditingController();
  final _clientName = TextEditingController();
  final _note = TextEditingController();
  final _target = TextEditingController();
  final _actual = TextEditingController();
  final _percent = TextEditingController();
  DateTime _date = DateTime.now();
  bool _done = false;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final a = widget.assignment;
    if (a.kind == 'daily_task' && a.dailyTarget != null) {
      _target.text = formatNumber(a.dailyTarget!);
    }
    if (a.kind == 'monthly_target') {
      final targetEntry = a.entries.where((e) => e.note == '__target__').firstOrNull;
      if (targetEntry?.targetValue != null) {
        _target.text = formatNumber(targetEntry!.targetValue!);
      }
    }
    if (a.kind == 'percent_admin' && a.entries.isNotEmpty) {
      final v = a.entries.first.percentValue;
      if (v != null) _percent.text = formatNumber(v);
    }
  }

  @override
  void dispose() {
    _projectName.dispose();
    _amount.dispose();
    _clientName.dispose();
    _note.dispose();
    _target.dispose();
    _actual.dispose();
    _percent.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2024),
      lastDate: DateTime(2035),
    );
    if (picked != null && mounted) setState(() => _date = picked);
  }

  String _dateParam(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  Future<void> _submit() async {
    final a = widget.assignment;
    final kind = a.kind;

    if (kind == 'project') {
      if (_projectName.text.trim().isEmpty) {
        setState(() => _error = 'Nama project wajib diisi.');
        return;
      }
      if (parseRupiah(_amount.text) <= 0) {
        setState(() => _error = 'Nominal PO wajib diisi.');
        return;
      }
    } else if (kind == 'client') {
      if (_clientName.text.trim().isEmpty) {
        setState(() => _error = 'Nama client / area wajib diisi.');
        return;
      }
    } else if (kind == 'note') {
      if (_note.text.trim().isEmpty) {
        setState(() => _error = 'Catatan wajib diisi.');
        return;
      }
    } else if (kind == 'percent_admin') {
      final v = parseDecimal(_percent.text);
      if (v == null || v < 0 || v > 100) {
        setState(() => _error = 'Persentase harus antara 0 dan 100.');
        return;
      }
    } else if (kind == 'monthly_target') {
      if (widget.isAdmin && _target.text.trim().isNotEmpty && parseNumber(_target.text) == null) {
        setState(() => _error = 'Target tidak valid.');
        return;
      }
      final willSetTarget = widget.isAdmin && _target.text.trim().isNotEmpty;
      final hasActual = _actual.text.trim().isNotEmpty;
      if (!hasActual && !willSetTarget) {
        setState(() => _error = 'Isi progress/realisasi terlebih dahulu.');
        return;
      }
      if (hasActual && parseNumber(_actual.text) == null) {
        setState(() => _error = 'Progress tidak valid.');
        return;
      }
    }

    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      final deps = AppScope.of(context);
      final user = widget.user;

      if (kind == 'monthly_target') {
        final target = parseNumber(_target.text);
        if (widget.isAdmin && target != null) {
          await deps.kpi.addEntry(
            actor: user,
            assignmentId: a.id,
            month: widget.month,
            targetValue: target,
            isTargetSet: true,
            note: '__target__',
          );
        }
        if (_actual.text.trim().isNotEmpty) {
          await deps.kpi.addEntry(
            actor: user,
            assignmentId: a.id,
            month: widget.month,
            actualValue: parseNumber(_actual.text),
            note: _note.text.trim(),
          );
        }
      } else {
        await deps.kpi.addEntry(
          actor: user,
          assignmentId: a.id,
          month: widget.month,
          projectName: _projectName.text.trim(),
          amount: parseRupiah(_amount.text),
          clientName: _clientName.text.trim(),
          note: _note.text.trim(),
          percentValue: kind == 'percent_admin' ? parseDecimal(_percent.text) : null,
          entryDate: kind == 'daily_task' ? _dateParam(_date) : null,
          targetValue: kind == 'daily_task' ? parseNumber(_target.text) : null,
          actualValue: kind == 'daily_task' ? parseNumber(_actual.text) : null,
          isDone: _done,
        );
      }
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = _cleanError(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.assignment;
    final style = kpiKindStyle(context, a.kind);
    final textTheme = Theme.of(context).textTheme;
    return AlertDialog(
      shape: const RoundedRectangleBorder(borderRadius: _dialogRadius),
      insetPadding: const EdgeInsets.all(20),
      titlePadding: const EdgeInsets.fromLTRB(22, 20, 22, 6),
      contentPadding: const EdgeInsets.fromLTRB(22, 6, 22, 8),
      actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
      title: Row(
        children: [
          Container(
            width: 38,
            height: 38,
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
                Text(a.title, maxLines: 2, overflow: TextOverflow.ellipsis),
                const SizedBox(height: 2),
                Text(style.label, style: textTheme.bodySmall),
              ],
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ..._fields(context),
              if (_error != null) ...[
                const SizedBox(height: 12),
                FormErrorBanner(message: _error!),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context, false),
          child: const Text('Batal'),
        ),
        FilledButton(
          onPressed: _saving ? null : _submit,
          child: _saving
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : const Text('Simpan'),
        ),
      ],
    );
  }

  List<Widget> _fields(BuildContext context) {
    final a = widget.assignment;
    final kind = a.kind;
    final textTheme = Theme.of(context).textTheme;

    if (kind == 'project') {
      return [
        TextField(
          controller: _projectName,
          autofocus: true,
          enabled: !_saving,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(labelText: 'Nama project'),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _amount,
          enabled: !_saving,
          keyboardType: TextInputType.number,
          inputFormatters: [RupiahInputFormatter()],
          decoration: const InputDecoration(
            labelText: 'Nominal PO',
            prefixText: 'Rp ',
            hintText: '100.000.000',
          ),
        ),
      ];
    }

    if (kind == 'client') {
      return [
        TextField(
          controller: _clientName,
          autofocus: true,
          enabled: !_saving,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(
            labelText: 'Nama client / area',
            hintText: 'Mis. PT Maju Jaya â€” Bandung',
          ),
        ),
      ];
    }

    if (kind == 'note') {
      return [
        TextField(
          controller: _note,
          autofocus: true,
          enabled: !_saving,
          minLines: 3,
          maxLines: 6,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(
            labelText: 'Catatan / aktivitas',
          ),
        ),
      ];
    }

    if (kind == 'percent_admin') {
      return [
        TextField(
          controller: _percent,
          autofocus: true,
          enabled: !_saving,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(
            labelText: 'Tingkat keuntungan',
            suffixText: '%',
            hintText: 'Mis. 25',
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'Nilai ini menggantikan persentase bulan ini yang sebelumnya.',
          style: textTheme.bodySmall,
        ),
      ];
    }

    if (kind == 'daily_task') {
      return [
        Material(
          color: context.surface,
          borderRadius: BorderRadius.circular(6),
          child: InkWell(
            borderRadius: BorderRadius.circular(6),
            onTap: _saving ? null : _pickDate,
            child: InputDecorator(
              decoration: const InputDecoration(
                labelText: 'Tanggal',
                suffixIcon: Icon(Icons.calendar_today_outlined, size: 18),
              ),
              child: Text(
                DateFormatId.longDate(_date),
                style: textTheme.bodyMedium,
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _note,
          enabled: !_saving,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(
            labelText: 'Keterangan tugas',
            hintText: 'Mis. Membuat invoice PT A',
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _target,
                enabled: !_saving,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: const InputDecoration(
                  labelText: 'Target',
                  hintText: '13',
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: TextField(
                controller: _actual,
                enabled: !_saving,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: const InputDecoration(
                  labelText: 'Realisasi',
                  hintText: '13',
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Material(
          color: context.surface,
          borderRadius: BorderRadius.circular(6),
          child: CheckboxListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 4),
            controlAffinity: ListTileControlAffinity.leading,
            dense: true,
            value: _done,
            onChanged: _saving ? null : (v) => setState(() => _done = v == true),
            title: Text('Tandai selesai', style: textTheme.bodyMedium),
          ),
        ),
      ];
    }

    // monthly_target
    return [
      if (widget.isAdmin) ...[
        TextField(
          controller: _target,
          enabled: !_saving,
          keyboardType: TextInputType.number,
          inputFormatters: [RupiahInputFormatter()],
          decoration: const InputDecoration(
            labelText: 'Set / ubah target bulan ini',
            prefixText: 'Rp ',
            helperText: 'Admin yang menentukan target bulanan',
          ),
        ),
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 12),
          child: Divider(height: 1),
        ),
      ],
      TextField(
        controller: _actual,
        autofocus: !widget.isAdmin,
        enabled: !_saving,
        keyboardType: TextInputType.number,
        inputFormatters: [RupiahInputFormatter()],
        decoration: const InputDecoration(
          labelText: 'Tambah progress / realisasi',
          prefixText: 'Rp ',
        ),
      ),
      const SizedBox(height: 12),
      TextField(
        controller: _note,
        enabled: !_saving,
        textCapitalization: TextCapitalization.sentences,
        decoration: const InputDecoration(labelText: 'Keterangan (opsional)'),
      ),
    ];
  }
}

