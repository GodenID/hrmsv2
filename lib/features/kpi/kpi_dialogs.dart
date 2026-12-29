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
import '../../data/master_data.dart';
import 'kpi_format.dart';
import 'kpi_kinds.dart';

export 'kpi_format.dart';

const BorderRadius _dialogRadius = BorderRadius.all(Radius.circular(14));

String _cleanError(Object e) =>
    e.toString().replaceFirst('Exception: ', '');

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
  required String month,
  String? initialKind,
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (_) => _CreateAssignmentDialog(
      target: target,
      user: user,
      month: month,
      initialKind: initialKind,
    ),
  );
  return ok == true;
}

/// Dialog admin: ubah nama indikator, perusahaan, & target harian.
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
      month: '',
    ),
  );
  return ok == true;
}

class _CreateAssignmentDialog extends StatefulWidget {
  const _CreateAssignmentDialog({
    required this.target,
    required this.user,
    required this.month,
    this.existing,
    this.initialKind,
  });
  final EmployeeAccount? target;
  final AuthUser user;
  final String month;
  final KpiAssignment? existing;
  final String? initialKind;

  @override
  State<_CreateAssignmentDialog> createState() =>
      _CreateAssignmentDialogState();
}

class _CreateAssignmentDialogState extends State<_CreateAssignmentDialog> {
  final _title = TextEditingController();
  final _dailyTarget = TextEditingController();
  final Map<String, TextEditingController> _targets = {};
  late String _kind;
  bool _saving = false;
  String? _error;
  List<KpiCompany> _companies = const [];
  final Set<String> _selectedEntityIds = {};
  bool _loadingEntities = true;
  bool _didLoadEntities = false;

  bool get _isEdit => widget.existing != null;
  bool get _canHaveMonthlyTarget =>
      _kind == 'project' || _kind == 'client' || _kind == 'monthly_target';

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
      if (ex.entityId != null && ex.entityId!.isNotEmpty) {
        _selectedEntityIds.add(ex.entityId!);
      }
    } else {
      final initial = widget.initialKind;
      _kind = (initial != null && kpiKinds.contains(initial))
          ? initial
          : 'project';
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_didLoadEntities) return;
    _didLoadEntities = true;
    _loadEntities();
  }

  Future<void> _loadEntities() async {
    try {
      final list = await AppScope.of(context).kpi.fetchCompanies(widget.user);
      if (!mounted) return;
      setState(() {
        _companies = list.toList()
          ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
        _loadingEntities = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingEntities = false);
    }
  }

  @override
  void dispose() {
    _title.dispose();
    _dailyTarget.dispose();
    for (final c in _targets.values) {
      c.dispose();
    }
    super.dispose();
  }

  TextEditingController _targetController(String key) =>
      _targets.putIfAbsent(key, () => TextEditingController());

  String _entityNameOf(String id) =>
      _companies.where((e) => e.id == id).firstOrNull?.name ?? 'Perusahaan';

  List<String?> get _targetEntityIds {
    if (_selectedEntityIds.isEmpty) return [null];
    return [
      for (final e in _companies)
        if (_selectedEntityIds.contains(e.id)) e.id,
    ];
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
          entityId: _selectedEntityIds.isEmpty ? null : _selectedEntityIds.first,
        );
      } else {
        for (final eid in _targetEntityIds) {
          final created = await deps.kpi.createAssignment(
            actor: user,
            username: widget.target!.username,
            title: title,
            kind: _kind,
            dailyTarget: dailyTarget,
            entityId: eid,
          );
          if (_canHaveMonthlyTarget) {
            final target = parseRupiah(
              _targetController(eid ?? '__umum__').text,
            );
            if (target > 0) {
              await deps.kpi.addEntry(
                actor: user,
                assignmentId: created.id,
                month: widget.month,
                targetValue: target.toDouble(),
                isTargetSet: true,
                note: '__target__',
              );
            }
          }
        }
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
      scrollable: true,
      titlePadding: const EdgeInsets.fromLTRB(22, 20, 22, 6),
      contentPadding: const EdgeInsets.fromLTRB(22, 6, 22, 8),
      actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(_isEdit ? 'Ubah indikator KPI' : 'Tambah indikator KPI'),
          const SizedBox(height: 3),
          Text(
            targetName.isEmpty ? '' : 'Untuk $targetName',
            style: textTheme.bodySmall,
          ),
        ],
      ),
      content: SizedBox(
        width: 460,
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
                _kindHint(context, _kind),
              ],
              _buildEntitySection(context),
              if (_kind == 'daily_task') ...[
                const SizedBox(height: 12),
                TextField(
                  controller: _dailyTarget,
                  enabled: !_saving,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(
                    labelText: 'Target per hari (opsional)',
                    hintText: 'Mis. 13',
                    helperText: 'Acuan realisasi tiap hari, mis. 13 invoice/hari. '
                        'Total bulanan dihitung dari hari kerja.',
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
              if (!_isEdit && _canHaveMonthlyTarget) ...[
                const SizedBox(height: 12),
                _buildMonthlyTargetSection(context),
              ],
              if (_error != null) ...[
                const SizedBox(height: 8),
                FormErrorBanner(message: _error!),
              ],
            ],
          ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context, false),
          child: const Text('Batal'),
        ),
        FilledButton(
          onPressed: (_saving || _loadingEntities) ? null : _submit,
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

  Widget _buildEntitySection(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    if (_loadingEntities) {
      return Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Row(
          children: [
            const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            const SizedBox(width: 10),
            Text('Memuat daftar perusahaan…', style: textTheme.bodySmall),
          ],
        ),
      );
    }
    if (_isEdit) {
      final current = _selectedEntityIds.isEmpty ? '' : _selectedEntityIds.first;
      final hasCurrent =
          current.isEmpty || _companies.any((e) => e.id == current);
      return Padding(
        padding: const EdgeInsets.only(top: 12),
        child: DropdownButtonFormField<String>(
          initialValue: hasCurrent ? current : '',
          decoration:
              const InputDecoration(labelText: 'Perusahaan / Entitas'),
          items: [
            const DropdownMenuItem(
              value: '',
              child: Text('Umum (tanpa perusahaan)'),
            ),
            for (final e in _companies)
              DropdownMenuItem(value: e.id, child: Text(e.name)),
          ],
          onChanged: _saving
              ? null
              : (v) {
                  setState(() {
                    _selectedEntityIds.clear();
                    if (v != null && v.isNotEmpty) _selectedEntityIds.add(v);
                  });
                },
        ),
      );
    }
    final active = _companies.where((e) => e.active).toList();
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Perusahaan (opsional, bisa lebih dari satu)',
                  style: textTheme.labelMedium,
                ),
              ),
              TextButton.icon(
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  minimumSize: const Size(0, 30),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                onPressed: _saving ? null : _openManageCompanies,
                icon: const Icon(Icons.settings_outlined, size: 15),
                label: const Text('Kelola', style: TextStyle(fontSize: 12)),
              ),
            ],
          ),
          const SizedBox(height: 6),
          if (active.isEmpty)
            Text(
              'Belum ada perusahaan aktif. Tambahkan lewat tombol Kelola.',
              style: textTheme.bodySmall,
            )
          else
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final e in active)
                  FilterChip(
                    label: Text(e.name),
                    selected: _selectedEntityIds.contains(e.id),
                    onSelected: _saving
                        ? null
                        : (v) {
                            setState(() {
                              if (v) {
                                _selectedEntityIds.add(e.id);
                              } else {
                                _selectedEntityIds.remove(e.id);
                              }
                            });
                          },
                  ),
              ],
            ),
          if (_selectedEntityIds.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                'Tanpa memilih = indikator umum (tidak terikat perusahaan).',
                style: textTheme.bodySmall,
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _openManageCompanies() async {
    final changed = await showManageCompaniesDialog(
      context: context,
      user: widget.user,
    );
    if (changed && mounted) {
      setState(() => _loadingEntities = true);
      await _loadEntities();
    }
  }

  Widget _buildMonthlyTargetSection(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final ids = _targetEntityIds;
    final isCount = _kind == 'client';
    final isMonthlyKind = _kind == 'monthly_target';
    final formatters = [
      if (isCount) FilteringTextInputFormatter.digitsOnly else RupiahInputFormatter(),
    ];
    if (ids.length == 1 && ids.first == null) {
      return TextField(
        controller: _targetController('__umum__'),
        enabled: !_saving,
        keyboardType: TextInputType.number,
        inputFormatters: formatters,
        decoration: InputDecoration(
          labelText: isMonthlyKind
              ? 'Target Rp bulan ini (opsional)'
              : 'Target bulanan indikator (opsional)',
          prefixText: isCount ? null : 'Rp ',
          hintText: isCount ? 'Mis. 2' : 'Mis. 100.000.000',
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          isMonthlyKind
              ? 'Target Rp bulan ini per perusahaan (opsional)'
              : 'Target bulanan per perusahaan (opsional)',
          style: textTheme.labelMedium,
        ),
        const SizedBox(height: 8),
        for (final eid in ids)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: TextField(
              controller: _targetController(eid!),
              enabled: !_saving,
              keyboardType: TextInputType.number,
              inputFormatters: formatters,
              decoration: InputDecoration(
                labelText: 'Target ${_entityNameOf(eid)}',
                prefixText: isCount ? null : 'Rp ',
                hintText: isCount ? 'Mis. 2' : 'Mis. 100.000.000',
              ),
            ),
          ),
      ],
    );
  }

  Widget _kindOption(BuildContext context, String kind) {
    final style = kpiKindStyle(context, kind);
    final selected = _kind == kind;
    return Material(
      color: selected ? context.accentSubtle : context.surface,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: _saving ? null : () => setState(() => _kind = kind),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: selected ? context.accentText : context.border,
              width: selected ? 1.5 : 1,
            ),
          ),
          child: Row(
            children: [
              Icon(style.icon, size: 18, color: context.inkSecondary),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      style.label,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w600,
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
                Icon(
                  Icons.check_circle_rounded,
                  size: 18,
                  color: context.accentText,
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// Penjelasan singkat tipe yang sedang dipilih, termasuk contoh konkret.
  Widget _kindHint(BuildContext context, String kind) {
    final style = kpiKindStyle(context, kind);
    final textTheme = Theme.of(context).textTheme;
    final extra = switch (kind) {
      'daily_task' =>
        'Diisi tiap hari lewat form "Tugas hari ini". Total bulanan dihitung '
            'otomatis dari realisasi harian; target bulanan = target/hari × '
            'hari kerja.',
      'monthly_target' =>
        'Target nominal Rp untuk sebulan penuh; progress bisa ditambah '
            'kapan saja di bulan berjalan.',
      _ => '',
    };
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: context.surfaceMuted,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: context.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (style.example.isNotEmpty) ...[
            Text(
              style.example,
              style: textTheme.bodySmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          if (extra.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              extra,
              style: textTheme.bodySmall?.copyWith(height: 1.5),
            ),
          ],
        ],
      ),
    );
  }
}

/// Dialog admin: set / ubah target bulanan untuk satu indikator pada bulan
/// yang sedang dilihat.
Future<bool> showMonthlyTargetDialog({
  required BuildContext context,
  required KpiAssignment assignment,
  required String month,
  required AuthUser user,
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (_) => _MonthlyTargetDialog(
      assignment: assignment,
      month: month,
      user: user,
    ),
  );
  return ok == true;
}

class _MonthlyTargetDialog extends StatefulWidget {
  const _MonthlyTargetDialog({
    required this.assignment,
    required this.month,
    required this.user,
  });
  final KpiAssignment assignment;
  final String month;
  final AuthUser user;

  @override
  State<_MonthlyTargetDialog> createState() => _MonthlyTargetDialogState();
}

class _MonthlyTargetDialogState extends State<_MonthlyTargetDialog> {
  final _target = TextEditingController();
  bool _saving = false;
  String? _error;

  KpiEntry? get _targetEntry =>
      widget.assignment.entries.where((e) => e.note == '__target__').firstOrNull;

  @override
  void initState() {
    super.initState();
    final v = _targetEntry?.targetValue;
    if (v != null) _target.text = formatNumber(v);
  }

  @override
  void dispose() {
    _target.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final text = _target.text.trim();
    final existing = _targetEntry;
    if (text.isEmpty && existing == null) {
      setState(() => _error = 'Target bulanan wajib diisi.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final deps = AppScope.of(context);
      final user = widget.user;
      if (text.isEmpty) {
        // Kosongkan = hapus target bulan ini.
        await deps.kpi.deleteEntry(actor: user, id: existing!.id);
      } else {
        final value = parseRupiah(text);
        if (value <= 0) {
          setState(() {
            _saving = false;
            _error = 'Target bulanan harus lebih dari 0.';
          });
          return;
        }
        await deps.kpi.addEntry(
          actor: user,
          assignmentId: widget.assignment.id,
          month: widget.month,
          targetValue: value.toDouble(),
          isTargetSet: true,
          note: '__target__',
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
    final entity = widget.assignment.entityName;
    final isCount = widget.assignment.kind == 'client';
    return AlertDialog(
      shape: const RoundedRectangleBorder(borderRadius: _dialogRadius),
      insetPadding: const EdgeInsets.all(20),
      titlePadding: const EdgeInsets.fromLTRB(22, 20, 22, 6),
      contentPadding: const EdgeInsets.fromLTRB(22, 6, 22, 8),
      actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Target bulanan'),
          const SizedBox(height: 3),
          Text(
            entity == null || entity.isEmpty
                ? widget.assignment.title
                : '${widget.assignment.title} • $entity',
            style: textTheme.bodySmall,
          ),
        ],
      ),
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _target,
              autofocus: true,
              enabled: !_saving,
              keyboardType: TextInputType.number,
              inputFormatters: [
                isCount
                    ? FilteringTextInputFormatter.digitsOnly
                    : RupiahInputFormatter(),
              ],
              decoration: InputDecoration(
                labelText:
                    isCount ? 'Target client baru bulan ini' : 'Target bulan ini',
                prefixText: isCount ? null : 'Rp ',
                hintText: isCount ? 'Mis. 2' : 'Mis. 100.000.000',
                helperText:
                    'Kosongkan lalu simpan untuk menghapus target bulan ini',
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              FormErrorBanner(message: _error!),
            ],
          ],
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
    if (a.kind == 'daily_task') {
      if (a.dailyTarget != null) {
        _target.text = formatNumber(a.dailyTarget!);
      }
      // Prefill dari entri hari ini bila sudah pernah disimpan.
      final today = DateTime.now();
      for (final e in a.entries) {
        final d = e.entryDate;
        if (d != null &&
            d.year == today.year &&
            d.month == today.month &&
            d.day == today.day) {
          _note.text = e.note;
          if (e.actualValue != null) {
            _actual.text = formatNumber(e.actualValue!);
          }
          _done = e.isDone;
          break;
        }
      }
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
      scrollable: true,
      titlePadding: const EdgeInsets.fromLTRB(22, 20, 22, 6),
      contentPadding: const EdgeInsets.fromLTRB(22, 6, 22, 8),
      actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
      title: Row(
        children: [
          Icon(style.icon, size: 20, color: context.inkSecondary),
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
            hintText: 'Mis. PT Maju Jaya — Bandung',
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
        if (widget.isAdmin)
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
          )
        else
          Row(
            children: [
              Icon(Icons.lock_outline_rounded, size: 16, color: context.inkSecondary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Untuk hari ini, ${DateFormatId.longDate(_date)}. Tugas harian yang terlewat tidak bisa ditambah lagi.',
                  style: textTheme.bodySmall,
                ),
              ),
            ],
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



/// Dialog admin: kelola daftar perusahaan untuk KPI.
Future<bool> showManageCompaniesDialog({
  required BuildContext context,
  required AuthUser user,
}) async {
  final changed = await showDialog<bool>(
    context: context,
    builder: (_) => _ManageCompaniesDialog(user: user),
  );
  return changed == true;
}

class _ManageCompaniesDialog extends StatefulWidget {
  const _ManageCompaniesDialog({required this.user});
  final AuthUser user;

  @override
  State<_ManageCompaniesDialog> createState() => _ManageCompaniesDialogState();
}

class _ManageCompaniesDialogState extends State<_ManageCompaniesDialog> {
  final _newName = TextEditingController();
  List<KpiCompany> _companies = const [];
  bool _loading = true;
  bool _busy = false;
  bool _changed = false;
  String? _error;
  bool _didLoad = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_didLoad) return;
    _didLoad = true;
    _load();
  }

  @override
  void dispose() {
    _newName.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final list = await AppScope.of(context).kpi.fetchCompanies(widget.user);
      if (!mounted) return;
      setState(() {
        _companies = list.toList()
          ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = _cleanError(e);
      });
    }
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
      if (!mounted) return;
      setState(() {
        _changed = true;
        _busy = false;
      });
      await _load();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = _cleanError(e);
      });
    }
  }

  Future<void> _add() async {
    final name = _newName.text.trim();
    if (name.length < 2) {
      setState(() => _error = 'Nama perusahaan minimal 2 karakter.');
      return;
    }
    await _run(() async {
      await AppScope.of(context).kpi.createCompany(
        actor: widget.user,
        name: name,
      );
      if (mounted) _newName.clear();
    });
  }

  Future<void> _rename(KpiCompany c) async {
    final ctrl = TextEditingController(text: c.name);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: const RoundedRectangleBorder(borderRadius: _dialogRadius),
        title: const Text('Ubah nama perusahaan'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Nama perusahaan'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Simpan'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final name = ctrl.text.trim();
    if (name.isEmpty) return;
    await _run(() async {
      await AppScope.of(context).kpi.updateCompany(
        actor: widget.user,
        id: c.id,
        name: name,
        active: c.active,
      );
    });
  }

  Future<void> _toggle(KpiCompany c, bool active) async {
    await _run(() async {
      await AppScope.of(context).kpi.updateCompany(
        actor: widget.user,
        id: c.id,
        name: c.name,
        active: active,
      );
    });
  }

  Future<void> _delete(KpiCompany c) async {
    final ok = await showKpiConfirm(
      context: context,
      title: 'Hapus perusahaan?',
      message:
          'Perusahaan "${c.name}" akan dihapus. Indikator yang memakai perusahaan ini akan menjadi Umum.',
    );
    if (ok != true || !mounted) return;
    await _run(() async {
      await AppScope.of(context).kpi.deleteCompany(
        actor: widget.user,
        id: c.id,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return AlertDialog(
      shape: const RoundedRectangleBorder(borderRadius: _dialogRadius),
      insetPadding: const EdgeInsets.all(20),
      scrollable: true,
      titlePadding: const EdgeInsets.fromLTRB(22, 20, 22, 6),
      contentPadding: const EdgeInsets.fromLTRB(22, 6, 22, 8),
      actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
      title: const Text('Kelola perusahaan KPI'),
      content: SizedBox(
        width: 420,
        child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _newName,
                      enabled: !_busy,
                      textCapitalization: TextCapitalization.words,
                      decoration: const InputDecoration(
                        labelText: 'Tambah perusahaan',
                        hintText: 'Mis. Prasasti Selaras',
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: _busy ? null : _add,
                    child: const Text('Tambah'),
                  ),
                ],
              ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                FormErrorBanner(message: _error!),
              ],
              const SizedBox(height: 12),
              if (_loading)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 16),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (_companies.isEmpty)
                Text('Belum ada perusahaan', style: textTheme.bodySmall)
              else
                for (final c in _companies)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            c.name,
                            style: textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                              color: c.active ? context.ink : context.inkTertiary,
                            ),
                          ),
                        ),
                        Switch(
                          value: c.active,
                          onChanged: _busy ? null : (v) => _toggle(c, v),
                        ),
                        IconButton(
                          tooltip: 'Ubah nama',
                          onPressed: _busy ? null : () => _rename(c),
                          icon: const Icon(Icons.edit_outlined, size: 18),
                        ),
                        IconButton(
                          tooltip: 'Hapus',
                          onPressed: _busy ? null : () => _delete(c),
                          icon: Icon(
                            Icons.delete_outline,
                            size: 18,
                            color: context.danger,
                          ),
                        ),
                      ],
                    ),
                  ),
            ],
          ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, _changed),
          child: const Text('Tutup'),
        ),
      ],
    );
  }
}

/// Dialog admin: kelola template KPI per divisi (terapkan / batalkan).
Future<bool> showKpiTemplateDialog({
  required BuildContext context,
  required AuthUser user,
}) async {
  final changed = await showDialog<bool>(
    context: context,
    builder: (_) => _KpiTemplatesDialog(user: user),
  );
  return changed == true;
}

class _KpiTemplatesDialog extends StatefulWidget {
  const _KpiTemplatesDialog({required this.user});
  final AuthUser user;

  @override
  State<_KpiTemplatesDialog> createState() => _KpiTemplatesDialogState();
}

class _KpiTemplatesDialogState extends State<_KpiTemplatesDialog> {
  List<KpiTemplate> _templates = const [];
  List<MasterDivision> _divisions = const [];
  List<KpiCompany> _companies = const [];
  List<EmployeeAccount> _employees = const [];
  bool _loading = true;
  bool _busy = false;
  bool _changed = false;
  String? _error;
  bool _didLoad = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_didLoad) return;
    _didLoad = true;
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final deps = AppScope.of(context);
      final results = await Future.wait<Object?>([
        deps.kpi.fetchTemplates(widget.user),
        deps.master.fetchDivisions(widget.user),
        deps.kpi.fetchCompanies(widget.user).catchError(
              (_) => const <KpiCompany>[],
            ),
        deps.employees.fetchEmployees(widget.user).catchError(
              (_) => const <EmployeeAccount>[],
            ),
      ]);
      if (!mounted) return;
      setState(() {
        _templates = results[0] as List<KpiTemplate>;
        _divisions = results[1] as List<MasterDivision>;
        _companies = results[2] as List<KpiCompany>;
        _employees = results[3] as List<EmployeeAccount>;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = _cleanError(e);
      });
    }
  }

  Future<void> _openEditor([KpiTemplate? template]) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _TemplateEditorDialog(
        user: widget.user,
        divisions: _divisions,
        companies: _companies,
        existing: template,
      ),
    );
    if (saved == true) {
      _changed = true;
      _load();
    }
  }

  Future<void> _apply(KpiTemplate t) async {
    final res = await showDialog<({int applied, int skipped})>(
      context: context,
      builder: (_) => _ApplyTemplateDialog(
        user: widget.user,
        template: t,
        employees: _employees,
        companies: _companies,
      ),
    );
    if (res == null || !mounted) return;
    _changed = true;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          '${res.applied} indikator ditambahkan, ${res.skipped} dilewati (sudah ada)',
        ),
      ),
    );
    _load();
  }

  Future<void> _unapply(KpiTemplate t) async {
    final ok = await showKpiConfirm(
      context: context,
      title: 'Batalkan penerapan template?',
      message:
          'Semua indikator yang berasal dari template "${t.name}" beserta entri/inputnya akan dihapus dari karyawan. Tindakan ini tidak bisa dikembalikan.',
      confirmLabel: 'Batalkan',
    );
    if (ok != true || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final deps = AppScope.of(context);
      final removed = await deps.kpi.unapplyTemplate(
        actor: widget.user,
        id: t.id,
      );
      if (!mounted) return;
      setState(() {
        _busy = false;
        _changed = true;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$removed indikator dihapus')),
      );
      _load();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = _cleanError(e);
      });
    }
  }

  Future<void> _delete(KpiTemplate t) async {
    final ok = await showKpiConfirm(
      context: context,
      title: 'Hapus template?',
      message:
          'Template "${t.name}" akan dihapus. Indikator karyawan yang sudah diterapkan tetap ada (tidak ikut terhapus).',
    );
    if (ok != true || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final deps = AppScope.of(context);
      await deps.kpi.deleteTemplate(actor: widget.user, id: t.id);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _changed = true;
      });
      _load();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = _cleanError(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return AlertDialog(
      shape: const RoundedRectangleBorder(borderRadius: _dialogRadius),
      insetPadding: const EdgeInsets.all(20),
      scrollable: true,
      titlePadding: const EdgeInsets.fromLTRB(22, 20, 22, 6),
      contentPadding: const EdgeInsets.fromLTRB(22, 6, 22, 8),
      actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
      title: const Text('Template KPI'),
      content: SizedBox(
        width: 520,
        child: _loading
            ? const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Center(child: CircularProgressIndicator()),
              )
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_error != null) ...[
                    FormErrorBanner(message: _error!),
                    const SizedBox(height: 12),
                  ],
                  if (_templates.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text(
                        'Belum ada template KPI. Tambahkan template agar indikator bisa diterapkan ke semua karyawan satu divisi sekaligus',
                        style: textTheme.bodySmall,
                      ),
                    )
                  else
                    for (final t in _templates)
                      _templateCard(context, t),
                ],
              ),
      ),
      actions: [
        TextButton.icon(
          onPressed: _busy ? null : () => _openEditor(),
          icon: const Icon(Icons.add_rounded, size: 18),
          label: const Text('Tambah template'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _changed),
          child: const Text('Tutup'),
        ),
      ],
    );
  }

  Widget _templateCard(BuildContext context, KpiTemplate t) {
    final textTheme = Theme.of(context).textTheme;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: context.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                Icons.dashboard_customize_outlined,
                size: 18,
                color: context.inkSecondary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      t.name,
                      style: textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(t.divisionLabel, style: textTheme.bodySmall),
                  ],
                ),
              ),
              if (!t.active)
                Text(
                  'Nonaktif',
                  style: textTheme.bodySmall?.copyWith(color: context.warning),
                ),
            ],
          ),
          const SizedBox(height: 10),
          for (final it in t.items)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(
                children: [
                  Icon(
                    kpiKindStyle(context, it.kind).icon,
                    size: 16,
                    color: context.inkSecondary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      it.isGeneral
                          ? it.title
                          : '${it.title} · ${it.entityName ?? 'Perusahaan'}',
                      style: textTheme.bodySmall?.copyWith(color: context.ink),
                    ),
                  ),
                  Text(
                    kpiKindStyle(context, it.kind).label,
                    style: textTheme.bodySmall?.copyWith(fontSize: 11.5),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 6),
          Text(
            t.appliedCount > 0
                ? '${t.appliedCount} indikator karyawan berasal dari template ini'
                : 'Belum diterapkan ke karyawan',
            style: textTheme.bodySmall,
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 38),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                ),
                onPressed: _busy ? null : () => _apply(t),
                icon: const Icon(Icons.playlist_add_check_rounded, size: 18),
                label: const Text('Terapkan'),
              ),
              if (t.appliedCount > 0)
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 38),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                  ),
                  onPressed: _busy ? null : () => _unapply(t),
                  icon: const Icon(Icons.undo_rounded, size: 18),
                  label: const Text('Batalkan penerapan'),
                ),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 38),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                ),
                onPressed: _busy ? null : () => _openEditor(t),
                icon: const Icon(Icons.edit_outlined, size: 18),
                label: const Text('Ubah'),
              ),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 38),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                ),
                onPressed: _busy ? null : () => _delete(t),
                icon: Icon(Icons.delete_outline, size: 18, color: context.danger),
                label: const Text('Hapus'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Dialog admin: terapkan template ke karyawan terpilih & perusahaan tertentu.
class _ApplyTemplateDialog extends StatefulWidget {
  const _ApplyTemplateDialog({
    required this.user,
    required this.template,
    required this.employees,
    required this.companies,
  });
  final AuthUser user;
  final KpiTemplate template;
  final List<EmployeeAccount> employees;
  final List<KpiCompany> companies;

  @override
  State<_ApplyTemplateDialog> createState() => _ApplyTemplateDialogState();
}

class _ApplyTemplateDialogState extends State<_ApplyTemplateDialog> {
  late final List<EmployeeAccount> _divisionEmployees;
  late final List<({String id, String name})> _templateCompanies;
  final Set<String> _selectedUsernames = {};
  final Set<String> _selectedEntityIds = {};
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _divisionEmployees = [
      for (final e in widget.employees)
        if (e.active && e.division.code == widget.template.division) e,
    ]..sort(
        (a, b) =>
            a.fullName.toLowerCase().compareTo(b.fullName.toLowerCase()),
      );
    _selectedUsernames.addAll(_divisionEmployees.map((e) => e.username));

    final companyNames = {for (final c in widget.companies) c.id: c.name};
    final extraNames = <String, String>{};
    final ids = <String>[];
    for (final it in widget.template.items) {
      final id = it.entityId;
      if (it.isGeneral || id == null || ids.contains(id)) continue;
      ids.add(id);
      if (it.entityName != null && it.entityName!.isNotEmpty) {
        extraNames[id] = it.entityName!;
      }
    }
    _templateCompanies = [
      for (final id in ids)
        (
          id: id,
          name: (companyNames[id]?.isNotEmpty ?? false)
              ? companyNames[id]!
              : (extraNames[id] ?? 'Perusahaan'),
        ),
    ];
    _selectedEntityIds.addAll(ids);
  }

  bool get _companiesReady =>
      _templateCompanies.isEmpty || _selectedEntityIds.isNotEmpty;

  List<KpiTemplateItem> get _effectiveItems =>
      filterTemplateItemsByEntity(widget.template, _selectedEntityIds);

  Future<void> _submit() async {
    if (_saving) return;
    final items = _effectiveItems;
    if (_selectedUsernames.isEmpty) {
      setState(() => _error = 'Pilih minimal satu karyawan.');
      return;
    }
    if (!_companiesReady || items.isEmpty) {
      setState(() => _error = 'Pilih minimal satu perusahaan.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final res = await AppScope.of(context).kpi.applyTemplate(
            actor: widget.user,
            id: widget.template.id,
            usernames: _selectedUsernames.toList(),
            entityIds: _templateCompanies.isEmpty
                ? const []
                : _selectedEntityIds.toList(),
          );
      if (!mounted) return;
      Navigator.of(context).pop(res);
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
    final items = _effectiveItems;
    final total = _companiesReady
        ? _selectedUsernames.length * items.length
        : 0;
    final allSelected = _divisionEmployees.isNotEmpty &&
        _selectedUsernames.length == _divisionEmployees.length;

    return AlertDialog(
      shape: const RoundedRectangleBorder(borderRadius: _dialogRadius),
      insetPadding: const EdgeInsets.all(20),
      scrollable: true,
      titlePadding: const EdgeInsets.fromLTRB(22, 20, 22, 6),
      contentPadding: const EdgeInsets.fromLTRB(22, 6, 22, 8),
      actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Terapkan "${widget.template.name}"'),
          const SizedBox(height: 3),
          Text(widget.template.divisionLabel, style: textTheme.bodySmall),
        ],
      ),
      content: SizedBox(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_error != null) ...[
              FormErrorBanner(message: _error!),
              const SizedBox(height: 12),
            ],
            if (_templateCompanies.isNotEmpty) ...[
              Text('Perusahaan yang berlaku', style: textTheme.labelMedium),
              const SizedBox(height: 4),
              Text(
                'Centang perusahaan yang dipegang karyawan. Indikator umum '
                '(tanpa perusahaan) selalu ikut.',
                style: textTheme.bodySmall,
              ),
              const SizedBox(height: 4),
              for (final c in _templateCompanies)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: _selectedEntityIds.contains(c.id),
                  onChanged: _saving
                      ? null
                      : (v) {
                          setState(() {
                            if (v == true) {
                              _selectedEntityIds.add(c.id);
                            } else {
                              _selectedEntityIds.remove(c.id);
                            }
                          });
                        },
                  title: Text(c.name, style: textTheme.bodyMedium),
                ),
              const SizedBox(height: 8),
            ],
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Karyawan (${widget.template.divisionLabel})',
                    style: textTheme.labelMedium,
                  ),
                ),
                TextButton(
                  onPressed: _saving
                      ? null
                      : () {
                          setState(() {
                            if (allSelected) {
                              _selectedUsernames.clear();
                            } else {
                              _selectedUsernames.addAll(
                                _divisionEmployees.map((e) => e.username),
                              );
                            }
                          });
                        },
                  child: Text(allSelected ? 'Kosongkan' : 'Pilih semua'),
                ),
              ],
            ),
            if (_divisionEmployees.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  'Tidak ada karyawan aktif di divisi ini.',
                  style: textTheme.bodySmall,
                ),
              )
            else
              for (final e in _divisionEmployees)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: _selectedUsernames.contains(e.username),
                  onChanged: _saving
                      ? null
                      : (v) {
                          setState(() {
                            if (v == true) {
                              _selectedUsernames.add(e.username);
                            } else {
                              _selectedUsernames.remove(e.username);
                            }
                          });
                        },
                  title: Text(e.fullName, style: textTheme.bodyMedium),
                  subtitle: Text(e.username, style: textTheme.bodySmall),
                ),
            const SizedBox(height: 8),
            Text(
              'Indikator yang ikut (${items.length})',
              style: textTheme.labelMedium,
            ),
            const SizedBox(height: 4),
            if (items.isEmpty)
              Text(
                'Tidak ada indikator untuk perusahaan yang dipilih.',
                style: textTheme.bodySmall,
              )
            else
              for (final it in items)
                Padding(
                  padding: const EdgeInsets.only(bottom: 3),
                  child: Text(
                    '• ${it.title}'
                    '${it.isGeneral ? '' : ' · ${it.entityName ?? 'Perusahaan'}'}',
                    style: textTheme.bodySmall,
                  ),
                ),
            const SizedBox(height: 10),
            Text(
              total > 0
                  ? 'Akan menambahkan $total indikator ke '
                      '${_selectedUsernames.length} karyawan. Indikator yang '
                      'sudah ada (nama, tipe, dan perusahaan sama) dilewati.'
                  : 'Pilih minimal satu karyawan dan satu perusahaan.',
              style: textTheme.bodySmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: const Text('Batal'),
        ),
        FilledButton.icon(
          onPressed: _saving || total == 0 ? null : _submit,
          icon: _saving
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : const Icon(Icons.playlist_add_check_rounded, size: 18),
          label: Text(_saving ? 'Menerapkan…' : 'Terapkan $total indikator'),
        ),
      ],
    );
  }
}

/// Form tambah / ubah template KPI beserta daftar indikatornya.
class _TemplateEditorDialog extends StatefulWidget {
  const _TemplateEditorDialog({
    required this.user,
    required this.divisions,
    required this.companies,
    this.existing,
  });
  final AuthUser user;
  final List<MasterDivision> divisions;
  final List<KpiCompany> companies;
  final KpiTemplate? existing;

  @override
  State<_TemplateEditorDialog> createState() => _TemplateEditorDialogState();
}

class _TemplateEditorDialogState extends State<_TemplateEditorDialog> {
  final _name = TextEditingController();
  String _division = '';
  bool _active = true;
  final List<({TextEditingController title, TextEditingController dailyTarget, String kind, String? entityId})> _items = [];
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final ex = widget.existing;
    if (ex != null) {
      _name.text = ex.name;
      _division = ex.division;
      _active = ex.active;
      for (final it in ex.items) {
        _items.add((
          title: TextEditingController(text: it.title),
          dailyTarget: TextEditingController(
            text: it.dailyTarget == null ? '' : formatNumber(it.dailyTarget!),
          ),
          kind: it.kind,
          entityId: it.isGeneral ? null : it.entityId,
        ));
      }
    } else {
      final firstDivision = widget.divisions.isNotEmpty ? widget.divisions.first.code : '';
      _division = firstDivision;
      _items.add((
        title: TextEditingController(),
        dailyTarget: TextEditingController(),
        kind: 'project',
        entityId: null,
      ));
    }
  }

  @override
  void dispose() {
    _name.dispose();
    for (final it in _items) {
      it.title.dispose();
      it.dailyTarget.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Nama template wajib diisi.');
      return;
    }
    if (_division.isEmpty) {
      setState(() => _error = 'Divisi wajib dipilih.');
      return;
    }
    if (_items.isEmpty) {
      setState(() => _error = 'Minimal satu indikator.');
      return;
    }
    final drafts = <KpiTemplateItemDraft>[];
    for (final it in _items) {
      final title = it.title.text.trim();
      if (title.isEmpty) {
        setState(() => _error = 'Nama indikator tidak boleh kosong.');
        return;
      }
      final dailyTarget = it.kind == 'daily_task'
          ? double.tryParse(it.dailyTarget.text.replaceAll('.', '').trim())
          : null;
      drafts.add(KpiTemplateItemDraft(
        title: title,
        kind: it.kind,
        dailyTarget: dailyTarget,
        entityId: it.entityId,
      ));
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final deps = AppScope.of(context);
      await deps.kpi.saveTemplate(
        actor: widget.user,
        id: widget.existing?.id,
        division: _division,
        name: name,
        active: _active,
        items: drafts,
      );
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
    return AlertDialog(
      shape: const RoundedRectangleBorder(borderRadius: _dialogRadius),
      insetPadding: const EdgeInsets.all(20),
      scrollable: true,
      titlePadding: const EdgeInsets.fromLTRB(22, 20, 22, 6),
      contentPadding: const EdgeInsets.fromLTRB(22, 6, 22, 8),
      actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
      title: Text(widget.existing == null ? 'Tambah template KPI' : 'Ubah template KPI'),
      content: SizedBox(
        width: 480,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _name,
              autofocus: true,
              enabled: !_saving,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'Nama template', hintText: 'Mis. KPI Business Development'),
            ),
            const SizedBox(height: 12),
            _SelectField<String>(
              label: 'Divisi',
              value: widget.divisions.any((d) => d.code == _division)
                  ? _division
                  : null,
              items: [
                for (final d in widget.divisions)
                  DropdownMenuItem(value: d.code, child: Text(d.label)),
              ],
              onChanged: _saving ? null : (v) => setState(() => _division = v ?? ''),
            ),
            const SizedBox(height: 6),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              value: _active,
              onChanged: _saving ? null : (v) => setState(() => _active = v),
              title: Text('Template aktif', style: textTheme.bodyMedium),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(child: Text('Indikator', style: textTheme.labelMedium)),
                Text('${_items.length} item', style: textTheme.bodySmall),
              ],
            ),
            const SizedBox(height: 8),
            for (var i = 0; i < _items.length; i++) _itemEditor(context, i),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: _saving
                    ? null
                    : () => setState(() {
                          _items.add((
                            title: TextEditingController(),
                            dailyTarget: TextEditingController(),
                            kind: 'project',
                            entityId: null,
                          ));
                        }),
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('Tambah indikator'),
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              FormErrorBanner(message: _error!),
            ],
          ],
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
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
              : const Text('Simpan'),
        ),
      ],
    );
  }

  Widget _itemEditor(BuildContext context, int index) {
    final it = _items[index];
    final style = kpiKindStyle(context, it.kind);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(12, 10, 4, 12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: context.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: it.title,
                  enabled: !_saving,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(labelText: 'Nama indikator'),
                ),
              ),
              IconButton(
                tooltip: 'Hapus indikator',
                onPressed: _saving
                    ? null
                    : () => setState(() {
                          final removed = _items.removeAt(index);
                          removed.title.dispose();
                          removed.dailyTarget.dispose();
                        }),
                icon: const Icon(Icons.close_rounded, size: 18),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Row(
              children: [
                Expanded(
                  child: _SelectField<String>(
                    label: 'Tipe',
                    value: it.kind,
                    items: [
                      for (final k in kpiKinds)
                        DropdownMenuItem(value: k, child: Text(kpiKindStyle(context, k).label)),
                    ],
                    onChanged: _saving
                        ? null
                        : (v) => setState(() {
                              _items[index] = (
                                title: it.title,
                                dailyTarget: it.dailyTarget,
                                kind: v ?? 'project',
                                entityId: it.entityId,
                              );
                            }),
                  ),
                ),
                if (it.kind == 'daily_task') ...[
                  const SizedBox(width: 8),
                  SizedBox(
                    width: 96,
                    child: TextField(
                      controller: it.dailyTarget,
                      enabled: !_saving,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: const InputDecoration(labelText: 'Target/hari'),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: _SelectField<String>(
              label: 'Perusahaan (opsional)',
              value: it.entityId ?? '',
              items: [
                const DropdownMenuItem(
                  value: '',
                  child: Text('Umum (semua perusahaan)'),
                ),
                for (final c in widget.companies)
                  DropdownMenuItem(
                    value: c.id,
                    child: Text(c.active ? c.name : '${c.name} (nonaktif)'),
                  ),
                if (it.entityId != null &&
                    it.entityId!.isNotEmpty &&
                    !widget.companies.any((c) => c.id == it.entityId))
                  DropdownMenuItem(
                    value: it.entityId!,
                    child: const Text('Perusahaan (tidak ditemukan)'),
                  ),
              ],
              onChanged: _saving
                  ? null
                  : (v) => setState(() {
                        _items[index] = (
                          title: it.title,
                          dailyTarget: it.dailyTarget,
                          kind: it.kind,
                          entityId: (v == null || v.isEmpty) ? null : v,
                        );
                      }),
            ),
          ),
          const SizedBox(height: 6),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Text(
              style.example.isEmpty
                  ? style.description
                  : '${style.description} ${style.example}',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    height: 1.45,
                  ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SelectField<T> extends StatelessWidget {
  const _SelectField({
    required this.label,
    required this.value,
    required this.items,
    required this.onChanged,
  });
  final String label;
  final T? value;
  final List<DropdownMenuItem<T>> items;
  final ValueChanged<T?>? onChanged;

  @override
  Widget build(BuildContext context) {
    return InputDecorator(
      decoration: InputDecoration(
        labelText: label,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<T>(
          isExpanded: true,
          value: value,
          items: items,
          onChanged: onChanged,
        ),
      ),
    );
  }
}

/// Dialog admin: kelola hari libur nasional (tidak dihitung terlewat).
Future<bool> showKpiHolidayDialog({
  required BuildContext context,
  required AuthUser user,
}) async {
  final changed = await showDialog<bool>(
    context: context,
    builder: (_) => _KpiHolidayDialog(user: user),
  );
  return changed == true;
}

class _KpiHolidayDialog extends StatefulWidget {
  const _KpiHolidayDialog({required this.user});
  final AuthUser user;

  @override
  State<_KpiHolidayDialog> createState() => _KpiHolidayDialogState();
}

class _KpiHolidayDialogState extends State<_KpiHolidayDialog> {
  final _name = TextEditingController();
  DateTime _date = DateTime.now();
  List<KpiHoliday> _holidays = const [];
  bool _loading = true;
  bool _busy = false;
  bool _changed = false;
  String? _error;
  bool _didLoad = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_didLoad) return;
    _didLoad = true;
    _load();
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final list = await AppScope.of(context).kpi.fetchHolidays(widget.user);
      if (!mounted) return;
      setState(() {
        _holidays = list.toList()..sort((a, b) => a.date.compareTo(b.date));
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = _cleanError(e);
      });
    }
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2020),
      lastDate: DateTime(2035),
    );
    if (picked != null && mounted) setState(() => _date = picked);
  }

  Future<void> _add() async {
    if (_busy) return;
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Nama hari libur wajib diisi.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final deps = AppScope.of(context);
      await deps.kpi.addHoliday(
        actor: widget.user,
        date: _date,
        name: name,
      );
      if (!mounted) return;
      _name.clear();
      setState(() => _changed = true);
      await _load();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = _cleanError(e);
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete(KpiHoliday h) async {
    final ok = await showKpiConfirm(
      context: context,
      title: 'Hapus hari libur?',
      message:
          '${DateFormatId.dayMonthYear(h.date)} (${h.name}) tidak lagi dianggap libur.',
    );
    if (ok != true || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final deps = AppScope.of(context);
      await deps.kpi.deleteHoliday(actor: widget.user, date: h.date);
      if (!mounted) return;
      setState(() => _changed = true);
      await _load();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = _cleanError(e);
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return AlertDialog(
      shape: const RoundedRectangleBorder(borderRadius: _dialogRadius),
      insetPadding: const EdgeInsets.all(20),
      scrollable: true,
      titlePadding: const EdgeInsets.fromLTRB(22, 20, 22, 6),
      contentPadding: const EdgeInsets.fromLTRB(22, 6, 22, 8),
      actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
      title: const Text('Hari libur nasional'),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Tanggal di daftar ini tidak dihitung "terlewat" di kalender KPI',
              style: textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            Material(
              color: context.surface,
              borderRadius: BorderRadius.circular(6),
              child: InkWell(
                borderRadius: BorderRadius.circular(6),
                onTap: _busy ? null : _pickDate,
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
              controller: _name,
              enabled: !_busy,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Nama hari libur',
                hintText: 'mis. Hari Raya Natal',
              ),
              onSubmitted: (_) => _add(),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: _busy ? null : _add,
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('Tambah hari libur'),
            ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              FormErrorBanner(message: _error!),
            ],
            const SizedBox(height: 16),
            if (_loading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_holidays.isEmpty)
              Text(
                'Belum ada hari libur',
                style: textTheme.bodySmall,
              )
            else
              for (final h in _holidays)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              DateFormatId.dayMonthYear(h.date),
                              style: textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(h.name, style: textTheme.bodySmall),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Hapus hari libur',
                        onPressed: _busy ? null : () => _delete(h),
                        icon: Icon(
                          Icons.delete_outline_rounded,
                          size: 18,
                          color: context.danger,
                        ),
                      ),
                    ],
                  ),
                ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, _changed),
          child: const Text('Tutup'),
        ),
      ],
    );
  }
}

