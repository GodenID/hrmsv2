import 'package:flutter/material.dart';

import '../../core/app_scope.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/theme_colors.dart';
import '../../core/widgets/brand_loading.dart';
import '../../core/widgets/page_scaffold.dart';
import '../../core/widgets/panel.dart';
import '../../data/auth_repository.dart';
import '../../data/employee_repository.dart';
import '../../data/job_desk_repository.dart';

class JobDeskPage extends StatefulWidget {
  const JobDeskPage({super.key});

  @override
  State<JobDeskPage> createState() => _JobDeskPageState();
}

class _JobDeskPageState extends State<JobDeskPage> {
  bool _loading = true;
  String? _error;
  List<JobDeskItem> _items = const [];
  bool _didLoad = false;

  bool get _isSuperAdmin => SessionScope.userOf(context).role == UserRole.superadmin;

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
      final user = SessionScope.userOf(context);
      final items = user.role == UserRole.superadmin
          ? await deps.jobDesks.fetchAll(user)
          : await deps.jobDesks.fetchMine(user);
      if (!mounted) return;
      setState(() {
        _items = items;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString().replaceFirst('Exception: ', '');
        _loading = false;
      });
    }
  }

  Future<void> _openCreate() async {
    final created = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: context.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => const _CreateJobDeskSheet(),
    );
    if (created == true) _load();
  }

  Future<void> _openReport(JobDeskItem item) async {
    final changed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: context.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => _ReportJobDeskSheet(item: item),
    );
    if (changed == true) _load();
  }

  Future<void> _confirmDelete(JobDeskItem item) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Hapus job desk?'),
        content: Text('Job desk "${item.title}" untuk ${item.fullName} akan dihapus.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Hapus')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      final deps = AppScope.of(context);
      final user = SessionScope.userOf(context);
      await deps.jobDesks.delete(actor: user, id: item.id);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Job desk dihapus.')),
      );
      _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isAdmin = _isSuperAdmin;
    return PageScaffold(
      title: 'KPI / Job Desk',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (isAdmin)
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton.icon(
                onPressed: _openCreate,
                icon: const Icon(Icons.add),
                label: const Text('Tetapkan Job Desk'),
              ),
            ),
          if (isAdmin) const SizedBox(height: 16),
          if (!isAdmin)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                'Job desk yang ditetapkan untuk Anda wajib diisi.',
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: context.inkSecondary,
                    ),
              ),
            ),
          if (_loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 32),
              child: Center(child: BrandLoading(size: 36)),
            )
          else if (_error != null)
            Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(_error!, style: TextStyle(color: context.danger)),
                  const SizedBox(height: 8),
                  TextButton(onPressed: _load, child: const Text('Coba lagi')),
                ],
              ),
            )
          else if (_items.isEmpty)
            Panel(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  isAdmin
                      ? 'Belum ada job desk yang ditetapkan. Gunakan tombol di atas untuk menetapkan job desk ke karyawan.'
                      : 'Belum ada job desk yang ditetapkan untuk Anda.',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: context.inkSecondary,
                      ),
                ),
              ),
            )
          else
            ..._items.map((item) => Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: _JobDeskCard(
                    item: item,
                    isAdmin: isAdmin,
                    onFill: () => _openReport(item),
                    onDelete: () => _confirmDelete(item),
                  ),
                )),
        ],
      ),
    );
  }
}

class _JobDeskCard extends StatelessWidget {
  const _JobDeskCard({
    required this.item,
    required this.isAdmin,
    required this.onFill,
    required this.onDelete,
  });

  final JobDeskItem item;
  final bool isAdmin;
  final VoidCallback onFill;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final submitted = item.isSubmitted;
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.title,
                      style: textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      isAdmin
                          ? 'Untuk: ${item.fullName.isNotEmpty ? item.fullName : item.username}'
                          : 'Dari: ${item.assignedByName.isNotEmpty ? item.assignedByName : item.assignedBy}',
                      style: textTheme.bodySmall?.copyWith(color: context.inkSecondary),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              _StatusChip(submitted: submitted),
            ],
          ),
          if (item.description.trim().isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(item.description, style: textTheme.bodyMedium),
          ],
          const SizedBox(height: 12),
          if (submitted) ...[
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: context.surfaceMuted,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Isi job desk',
                    style: textTheme.labelMedium?.copyWith(
                      color: context.inkSecondary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(item.report, style: textTheme.bodyMedium),
                ],
              ),
            ),
            const SizedBox(height: 10),
          ],
          Row(
            children: [
              if (!isAdmin)
                FilledButton(
                  onPressed: onFill,
                  child: Text(submitted ? 'Edit Isi' : 'Isi Job Desk'),
                ),
              if (!isAdmin && !submitted) ...[
                const SizedBox(width: 8),
                Text(
                  'Wajib diisi',
                  style: textTheme.bodySmall?.copyWith(
                    color: context.danger,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
              if (isAdmin) ...[
                OutlinedButton(
                  onPressed: onFill,
                  child: const Text('Lihat / Isi'),
                ),
                const Spacer(),
                IconButton(
                  onPressed: onDelete,
                  icon: Icon(Icons.delete_outline, color: context.danger),
                  tooltip: 'Hapus',
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.submitted});
  final bool submitted;

  @override
  Widget build(BuildContext context) {
    final color = submitted ? context.success : context.warning;
    final label = submitted ? 'Sudah diisi' : 'Belum diisi';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: color,
              fontWeight: FontWeight.w700,
            ),
      ),
    );
  }
}

class _CreateJobDeskSheet extends StatefulWidget {
  const _CreateJobDeskSheet();

  @override
  State<_CreateJobDeskSheet> createState() => _CreateJobDeskSheetState();
}

class _CreateJobDeskSheetState extends State<_CreateJobDeskSheet> {
  final _title = TextEditingController();
  final _description = TextEditingController();
  bool _loadingEmployees = true;
  bool _saving = false;
  String? _error;
  List<EmployeeAccount> _employees = const [];
  EmployeeAccount? _selected;
  bool _didLoad = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_didLoad) return;
    _didLoad = true;
    _loadEmployees();
  }

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    super.dispose();
  }

  Future<void> _loadEmployees() async {
    try {
      final deps = AppScope.of(context);
      final user = SessionScope.userOf(context);
      final list = await deps.employees.fetchEmployees(user);
      if (!mounted) return;
      setState(() {
        _employees = list.where((e) => e.active).toList()
          ..sort((a, b) => a.fullName.toLowerCase().compareTo(b.fullName.toLowerCase()));
        _loadingEmployees = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString().replaceFirst('Exception: ', '');
        _loadingEmployees = false;
      });
    }
  }

  Future<void> _submit() async {
    final title = _title.text.trim();
    final desc = _description.text.trim();
    final selected = _selected;
    if (selected == null) {
      setState(() => _error = 'Pilih karyawan terlebih dahulu.');
      return;
    }
    if (title.isEmpty) {
      setState(() => _error = 'Judul job desk wajib diisi.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final deps = AppScope.of(context);
      final user = SessionScope.userOf(context);
      await deps.jobDesks.create(
        actor: user,
        username: selected.username,
        title: title,
        description: desc,
      );
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      Navigator.pop(context, true);
      messenger.showSnackBar(
        SnackBar(content: Text('Job desk ditetapkan ke ${selected.fullName}.')),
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
    final bottom = MediaQuery.of(context).viewInsets.bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 16, 20, 20 + bottom),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Tetapkan Job Desk',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 16),
            if (_loadingEmployees)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Center(child: BrandLoading(size: 28)),
              )
            else
              DropdownButtonFormField<String>(
                value: _selected?.username,
                decoration: const InputDecoration(
                  labelText: 'Karyawan',
                  border: OutlineInputBorder(),
                ),
                items: [
                  for (final e in _employees)
                    DropdownMenuItem(
                      value: e.username,
                      child: Text('${e.fullName} (@${e.username})', overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: _saving
                    ? null
                    : (v) {
                        setState(() {
                          _selected = _employees.where((e) => e.username == v).firstOrNull;
                        });
                      },
              ),
            const SizedBox(height: 12),
            TextField(
              controller: _title,
              decoration: const InputDecoration(
                labelText: 'Judul job desk',
                border: OutlineInputBorder(),
              ),
              textInputAction: TextInputAction.next,
              enabled: !_saving,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _description,
              decoration: const InputDecoration(
                labelText: 'Deskripsi (opsional)',
                border: OutlineInputBorder(),
              ),
              minLines: 2,
              maxLines: 4,
              enabled: !_saving,
            ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(_error!, style: TextStyle(color: context.danger)),
            ],
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _saving ? null : _submit,
              child: _saving
                  ? const SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Text('Simpan'),
            ),
          ],
        ),
      ),
    );
  }
}

class _ReportJobDeskSheet extends StatefulWidget {
  const _ReportJobDeskSheet({required this.item});
  final JobDeskItem item;

  @override
  State<_ReportJobDeskSheet> createState() => _ReportJobDeskSheetState();
}

class _ReportJobDeskSheetState extends State<_ReportJobDeskSheet> {
  late final TextEditingController _report;
  bool _saving = false;
  String? _error;

  bool get _isOwner {
    final user = SessionScope.userOf(context);
    return user.username == widget.item.username;
  }

  @override
  void initState() {
    super.initState();
    _report = TextEditingController(text: widget.item.report);
  }

  @override
  void dispose() {
    _report.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final text = _report.text.trim();
    if (text.isEmpty) {
      setState(() => _error = 'Isi job desk tidak boleh kosong.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final deps = AppScope.of(context);
      final user = SessionScope.userOf(context);
      await deps.jobDesks.submitReport(actor: user, id: widget.item.id, report: text);
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      Navigator.pop(context, true);
      messenger.showSnackBar(
        const SnackBar(content: Text('Job desk berhasil dikirim.')),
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
    final bottom = MediaQuery.of(context).viewInsets.bottom;
    final canEdit = _isOwner;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 16, 20, 20 + bottom),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(widget.item.title,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
            if (widget.item.description.trim().isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(widget.item.description,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: context.inkSecondary)),
            ],
            const SizedBox(height: 16),
            TextField(
              controller: _report,
              decoration: InputDecoration(
                labelText: canEdit ? 'Isi / laporan job desk' : 'Isi job desk',
                alignLabelWithHint: true,
                border: const OutlineInputBorder(),
              ),
              minLines: 4,
              maxLines: 8,
              enabled: canEdit && !_saving,
              readOnly: !canEdit,
            ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(_error!, style: TextStyle(color: context.danger)),
            ],
            if (canEdit) ...[
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _saving ? null : _submit,
                child: _saving
                    ? const SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Text('Kirim'),
              ),
            ] else ...[
              const SizedBox(height: 12),
              Text(
                'Hanya pemilik job desk yang dapat mengisi.',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(color: context.inkSecondary),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
