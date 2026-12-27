import 'package:flutter/material.dart';

import '../../core/app_scope.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/theme_colors.dart';
import '../../core/widgets/form_widgets.dart';
import '../../core/widgets/page_scaffold.dart';
import '../../core/widgets/panel.dart';
import '../../data/auth_repository.dart';
import '../../data/employee_repository.dart';

/// Edit massal Nomor Induk Karyawan (Super Admin).
/// Tempel daftar `username, nomor induk` satu baris per karyawan, periksa,
/// lalu simpan sekaligus.
class EmployeeIdBulkPage extends StatefulWidget {
  const EmployeeIdBulkPage({super.key});

  @override
  State<EmployeeIdBulkPage> createState() => _EmployeeIdBulkPageState();
}

class _EmployeeIdBulkPageState extends State<EmployeeIdBulkPage> {
  final _paste = TextEditingController();
  final _search = TextEditingController();
  bool _initialized = false;
  bool _loading = true;
  String? _loadError;
  List<EmployeeAccount> _employees = const [];
  EmployeeIdBulkParseResult? _result;
  bool _saving = false;
  String? _error;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    _search.addListener(_onSearchChanged);
    _load();
  }

  void _onSearchChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _paste.dispose();
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final rows = await AppScope.of(context).employees.fetchEmployees(
            SessionScope.userOf(context),
          );
      if (!mounted) return;
      setState(() => _employees = rows);
    } on AppException catch (e) {
      if (mounted) setState(() => _loadError = e.message);
    } catch (_) {
      if (mounted) setState(() => _loadError = 'Daftar karyawan gagal dimuat.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Map<String, EmployeeAccount> get _byUsername => {
        for (final e in _employees) e.username.toLowerCase(): e,
      };

  List<EmployeeAccount> get _filteredEmployees {
    final q = _search.text.trim().toLowerCase();
    final sorted = [..._employees]
      ..sort(
        (a, b) => a.fullName.toLowerCase().compareTo(b.fullName.toLowerCase()),
      );
    if (q.isEmpty) return sorted;
    return [
      for (final e in sorted)
        if (e.fullName.toLowerCase().contains(q) ||
            e.username.toLowerCase().contains(q) ||
            e.employeeId.toLowerCase().contains(q))
          e,
    ];
  }

  void _check() {
    final base = EmployeeRules.parseEmployeeIdBulk(_paste.text);
    final byName = _byUsername;
    final errors = [...base.errors];
    final entries = <EmployeeIdBulkEntry>[];
    for (final entry in base.entries) {
      if (byName.isNotEmpty && !byName.containsKey(entry.username)) {
        errors.add(
          'Baris ${entry.line}: karyawan "${entry.username}" tidak ditemukan.',
        );
        continue;
      }
      entries.add(entry);
    }
    setState(() {
      _error = null;
      _result = EmployeeIdBulkParseResult(
        entries: entries,
        errors: errors,
      );
    });
  }

  Future<void> _save() async {
    final result = _result;
    if (_saving || result == null || !result.isValid) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final updated = await AppScope.of(context).employees.bulkUpdateEmployeeIds(
            SessionScope.userOf(context),
            items: {
              for (final e in result.entries) e.username: e.employeeId,
            },
          );
      if (!mounted) return;
      _paste.clear();
      setState(() {
        _result = null;
        _saving = false;
      });
      await _load();
      if (!mounted) return;
      showAppSnackBar(context, '$updated Nomor Induk Karyawan diperbarui.');
    } on AppException catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = e.message;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = 'Gagal menyimpan perubahan. Coba lagi.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final me = SessionScope.userOf(context);
    if (me.role != UserRole.superadmin) {
      return const PageScaffold(
        title: 'Edit Nomor Induk Karyawan',
        maxWidth: 680,
        child: FormErrorBanner(
          message:
              'Hanya Super Admin yang dapat mengubah Nomor Induk Karyawan.',
        ),
      );
    }
    final textTheme = Theme.of(context).textTheme;
    final result = _result;
    final byName = _byUsername;
    final filtered = _filteredEmployees;

    return PopScope(
      canPop: !_saving,
      child: PageScaffold(
        title: 'Edit Nomor Induk Karyawan',
        maxWidth: 680,
        busy: _saving,
        onRefresh: _loading ? null : _load,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_error != null) ...[
              FormErrorBanner(message: _error!),
              const SizedBox(height: AppSpacing.lg),
            ],
            if (_loadError != null) ...[
              FormErrorBanner(message: _loadError!),
              const SizedBox(height: AppSpacing.sm),
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  onPressed: _loading ? null : _load,
                  icon: const Icon(Icons.refresh, size: 18),
                  label: const Text('Muat ulang daftar karyawan'),
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
            ],
            Panel(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SectionLabel('Tempel daftar'),
                  Text(
                    'Satu baris per karyawan: username, Nomor Induk Karyawan. '
                    'Pisahkan dengan koma, titik koma, atau Tab (bisa tempel '
                    'dari Excel). Maksimal 16 karakter, format bebas.',
                    style: textTheme.bodySmall?.copyWith(height: 1.5),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    'Contoh:\nbudi, PG-0201\ngoden, PG-0001',
                    style: textTheme.bodySmall?.copyWith(
                      color: context.inkSecondary,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  TextField(
                    controller: _paste,
                    enabled: !_saving,
                    minLines: 5,
                    maxLines: 12,
                    keyboardType: TextInputType.multiline,
                    autocorrect: false,
                    decoration: const InputDecoration(
                      labelText: 'username, nomor induk',
                      hintText: 'budi, PG-0201',
                      alignLabelWithHint: true,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  OutlinedButton.icon(
                    onPressed: _saving ? null : _check,
                    icon: const Icon(Icons.checklist_outlined),
                    label: const Text('Periksa data'),
                  ),
                ],
              ),
            ),
            if (result != null) ...[
              if (result.errors.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.lg),
                const SectionLabel('Perlu diperbaiki'),
                Panel(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final e in result.errors)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: Text(
                            e,
                            style: textTheme.bodySmall?.copyWith(
                              color: context.danger,
                              height: 1.5,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
              if (result.entries.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.lg),
                SectionLabel('Pratinjau (${result.entries.length} baris)'),
                Panel(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 4,
                  ),
                  child: Column(
                    children: [
                      for (var i = 0; i < result.entries.length; i++) ...[
                        if (i > 0) const Divider(height: 1),
                        _PreviewRow(
                          entry: result.entries[i],
                          employee: byName[result.entries[i].username],
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.lg),
                if (result.errors.isNotEmpty) ...[
                  Text(
                    'Perbaiki daftar di atas dulu sebelum menyimpan.',
                    style: textTheme.bodySmall?.copyWith(color: context.danger),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                ],
                PrimaryButton(
                  label: 'Simpan ${result.entries.length} baris',
                  loadingLabel: 'Menyimpan…',
                  isLoading: _saving,
                  onPressed: result.isValid ? _save : null,
                ),
              ],
            ],
            const SizedBox(height: AppSpacing.xl),
            const SectionLabel('Daftar karyawan saat ini'),
            Panel(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: _search,
                    enabled: !_saving,
                    decoration: const InputDecoration(
                      hintText: 'Cari username, nama, atau nomor induk',
                      prefixIcon: Icon(Icons.search, size: 20),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  if (_loading)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 16),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else if (filtered.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Text(
                        'Tidak ada karyawan yang cocok.',
                        style: textTheme.bodySmall,
                      ),
                    )
                  else
                    SizedBox(
                      height: 260,
                      child: ListView.separated(
                        itemCount: filtered.length,
                        separatorBuilder: (_, _) => const Divider(height: 1),
                        itemBuilder: (context, i) {
                          final e = filtered[i];
                          return ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            title: SelectableText(
                              e.username,
                              style: textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            subtitle: Text(
                              '${e.fullName} · ${e.employeeId}'
                              '${e.active ? '' : ' · Nonaktif'}',
                              style: textTheme.bodySmall,
                            ),
                          );
                        },
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PreviewRow extends StatelessWidget {
  const _PreviewRow({required this.entry, this.employee});

  final EmployeeIdBulkEntry entry;
  final EmployeeAccount? employee;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final oldId = employee?.employeeId ?? '';
    final same = employee != null && oldId == entry.employeeId;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  employee?.fullName ?? entry.username,
                  style: textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  '@${entry.username} · baris ${entry.line}',
                  style: textTheme.bodySmall,
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                same
                    ? entry.employeeId
                    : '${oldId.isEmpty ? '—' : oldId} → ${entry.employeeId}',
                style: textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              if (same) Text('tidak berubah', style: textTheme.bodySmall),
            ],
          ),
        ],
      ),
    );
  }
}
