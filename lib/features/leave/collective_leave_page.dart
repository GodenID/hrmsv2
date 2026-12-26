import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/app_scope.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/theme_colors.dart';
import '../../core/utils/date_format_id.dart';
import '../../core/utils/work_calendar.dart';
import '../../core/widgets/animated_check.dart';
import '../../core/widgets/brand_loading.dart';
import '../../core/widgets/form_widgets.dart';
import '../../core/widgets/page_scaffold.dart';
import '../../core/widgets/panel.dart';
import '../../core/widgets/segment_toggle.dart';
import '../../data/app_exception.dart';
import '../../data/auth_repository.dart';
import '../../data/employee_repository.dart';
import '../../data/leave_repository.dart';

/// Potong cuti / kuota cuti massal. Hanya Super Admin (dijaga ganda: tombol
/// masuk hanya tampil untuk Super Admin, server menolak selainnya).
/// Pop `true` bila minimal satu karyawan terpotong.
///
/// Dua mode:
/// 1. Cuti bersama — potong berdasarkan rentang tanggal (hari kerja).
/// 2. Potong kuota cuti — kurangi kuota tahunan N hari (mis. 12 → 10)
///    dengan catatan wajib yang bisa dilihat karyawan.
class CollectiveLeavePage extends StatefulWidget {
  const CollectiveLeavePage({super.key});

  @override
  State<CollectiveLeavePage> createState() => _CollectiveLeavePageState();
}

class _CollectiveLeavePageState extends State<CollectiveLeavePage> {
  final _formKey = GlobalKey<FormState>();
  final _reasonController = TextEditingController(
    text: 'Cuti bersama',
  );
  final _noteController = TextEditingController();
  final _daysController = TextEditingController(text: '2');
  final _searchController = TextEditingController();

  int _mode = 0; // 0 = cuti bersama (tanggal), 1 = potong kuota cuti
  bool _loading = true;
  String? _loadError;
  List<EmployeeAccount> _employees = [];
  List<LeaveQuotaBatch> _batches = const [];
  Map<String, LeaveQuotaSummary> _quotas = const {};
  final _selected = <String>{};
  bool _initialized = false;

  DateTime _start = DateTime.now();
  DateTime _end = DateTime.now();
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _searchController.addListener(() => setState(() {}));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    _load();
  }

  @override
  void dispose() {
    _reasonController.dispose();
    _noteController.dispose();
    _daysController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final user = SessionScope.userOf(context);
      final deps = AppScope.of(context);
      final results = await Future.wait<Object?>([
        deps.employees.fetchEmployees(user),
        deps.leave.fetchQuotaBatches(user).catchError(
              (_) => const <LeaveQuotaBatch>[],
            ),
        deps.leave.fetchQuotas(user).catchError(
              (_) => const <LeaveQuotaSummary>[],
            ),
      ]);
      final all = results[0] as List<EmployeeAccount>;
      if (!mounted) return;
      setState(() {
        _employees = [
          for (final e in all)
            if (e.active) e,
        ];
        _selected.addAll([for (final e in _employees) e.username]);
        _batches = results[1] as List<LeaveQuotaBatch>;
        _quotas = {
          for (final q in results[2] as List<LeaveQuotaSummary>) q.username: q,
        };
      });
    } on AppException catch (e) {
      if (mounted) setState(() => _loadError = e.message);
    } catch (_) {
      if (mounted) {
        setState(() => _loadError = 'Daftar karyawan gagal dimuat.');
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  int get _days => WorkCalendar.workingDaysBetween(_start, _end);

  int get _quotaDays => int.tryParse(_daysController.text.trim()) ?? 0;

  List<EmployeeAccount> get _shown {
    final q = _searchController.text.trim().toLowerCase();
    return [
      for (final e in _employees)
        if (q.isEmpty ||
            e.fullName.toLowerCase().contains(q) ||
            e.username.contains(q))
          e,
    ];
  }

  Future<void> _pick(bool isStart) async {
    final initial = isStart ? _start : _end;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime.now().subtract(const Duration(days: 365)),
      lastDate: DateTime.now().add(
        const Duration(days: LeaveRules.maxDaysAhead),
      ),
      helpText: isStart ? 'Tanggal mulai' : 'Tanggal selesai',
    );
    if (picked == null || !mounted) return;
    setState(() {
      final d = WorkCalendar.dateOnly(picked);
      if (isStart) {
        _start = d;
        if (_end.isBefore(d)) _end = d;
      } else {
        _end = d;
        if (_start.isAfter(d)) _start = d;
      }
    });
  }

  Future<void> _showResult(
    List<CollectiveLeaveResult> results, {
    required String title,
  }) async {
    final ok = results.where((r) => r.applied).toList();
    final skipped = results.where((r) => !r.applied).toList();
    final totalDays = ok.fold<int>(0, (sum, r) => sum + r.days);
    await showSuccessSheet(
      context,
      title: title,
      message:
          '${ok.length} karyawan terpotong (total $totalDays hari).'
          '${skipped.isEmpty ? '' : ' ${skipped.length} dilewati.'}',
    );
    if (!mounted) return;
    if (skipped.isNotEmpty) {
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Dilewati'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final r in skipped)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text('${r.employee.fullName}: ${r.skipped}'),
                  ),
              ],
            ),
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Tutup'),
            ),
          ],
        ),
      );
    }
  }

  Future<void> _submit() async {
    if (_saving) return;
    if (!_formKey.currentState!.validate()) return;
    if (_selected.isEmpty) {
      setState(() => _error = 'Pilih minimal satu karyawan.');
      return;
    }
    if (_days == 0) {
      setState(
        () => _error = 'Rentang tanggal hanya berisi akhir pekan.',
      );
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Potong cuti bersama?'),
        content: Text(
          '${_selected.length} karyawan × $_days hari kerja '
          '(${DateFormatId.dateRange(_start, _end)}) akan dipotong dari '
          'cuti tahunan masing-masing. Tiap karyawan menerima notifikasi.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            style: TextButton.styleFrom(
              foregroundColor: context.inkSecondary,
            ),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Potong'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final results = await AppScope.of(context).leave.applyCollectiveLeave(
        SessionScope.userOf(context),
        usernames: _selected.toList(),
        start: _start,
        end: _end,
        reason: _reasonController.text,
      );
      if (!mounted) return;
      final anyApplied = results.any((r) => r.applied);
      await _showResult(results, title: 'Cuti bersama diterapkan');
      if (mounted) Navigator.of(context).pop(anyApplied);
    } on AppException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Gagal memproses. Coba lagi.');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _submitQuota() async {
    if (_saving) return;
    if (!_formKey.currentState!.validate()) return;
    if (_selected.isEmpty) {
      setState(() => _error = 'Pilih minimal satu karyawan.');
      return;
    }
    final days = _quotaDays;
    if (days < 1 || days > 365) {
      setState(() => _error = 'Isi jumlah hari potong 1–365.');
      return;
    }
    final note = _noteController.text.trim();
    if (note.length < 5) {
      setState(() => _error = 'Catatan wajib diisi minimal 5 karakter.');
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Potong kuota cuti?'),
        content: Text(
          '${_selected.length} karyawan akan dikurangi kuota cuti tahunannya '
          'sebanyak $days hari (mis. 12 → ${(12 - days).clamp(0, 12)}).\n\n'
          'Catatan: $note\n\n'
          'Tiap karyawan menerima notifikasi dan dapat melihat catatan ini '
          'di halaman Pengajuan.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            style: TextButton.styleFrom(
              foregroundColor: context.inkSecondary,
            ),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Potong'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final res = await AppScope.of(context).leave.applyQuotaBulk(
        SessionScope.userOf(context),
        usernames: _selected.toList(),
        days: -days,
        note: note,
      );
      if (!mounted) return;
      final okCount = res.results.where((r) => r.applied).length;
      await _showResult(res.results, title: 'Kuota cuti dipotong');
      if (!mounted) return;
      var undone = false;
      if (okCount > 0 && res.batchId != null) {
        final undo = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Batalkan potongan ini?'),
            content: Text(
              '$okCount karyawan baru saja dikurangi $days hari. '
              'Tekan Batalkan potong ini kalau salah input.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Selesai'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Batalkan potong ini'),
              ),
            ],
          ),
        );
        if (undo == true && mounted) {
          final removed = await AppScope.of(context).leave.cancelQuotaBatch(
            SessionScope.userOf(context),
            batchId: res.batchId!,
          );
          undone = true;
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text('Potongan dibatalkan untuk $removed karyawan.'),
              ),
            );
          }
        }
      }
      if (mounted) Navigator.of(context).pop(okCount > 0 && !undone);
    } on AppException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Gagal memproses. Coba lagi.');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return PageScaffold(
      title: 'Cuti bersama',
      maxWidth: 640,
      busy: _saving,
      child: _loading
          ? const SkeletonList(semanticLabel: 'Memuat karyawan…')
          : _loadError != null
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                FormErrorBanner(message: _loadError!),
                const SizedBox(height: AppSpacing.md),
                OutlinedButton.icon(
                  onPressed: _load,
                  icon: const Icon(Icons.refresh, size: 18),
                  label: const Text('Coba lagi'),
                ),
              ],
            )
          : Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SegmentToggle(
                    options: const ['Cuti bersama', 'Potong kuota'],
                    selectedIndex: _mode,
                    onSelect: (i) => setState(() {
                      _mode = i;
                      _error = null;
                    }),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  if (_error != null) ...[
                    FormErrorBanner(message: _error!),
                    const SizedBox(height: AppSpacing.lg),
                  ],
                  if (_mode == 0)
                    _buildCollectivePanel(textTheme)
                  else ...[
                    _buildQuotaPanel(textTheme),
                    if (_batches.isNotEmpty) ...[
                      const SizedBox(height: AppSpacing.lg),
                      _buildBatches(textTheme),
                    ],
                  ],
                  const SizedBox(height: AppSpacing.lg),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Karyawan (${_selected.length}/${_employees.length})',
                          style: textTheme.labelLarge,
                        ),
                      ),
                      TextButton(
                        onPressed: () => setState(
                          () => _selected.length == _employees.length
                              ? _selected.clear()
                              : _selected.addAll(
                                  [for (final e in _employees) e.username],
                                ),
                        ),
                        child: Text(
                          _selected.length == _employees.length
                              ? 'Batal semua'
                              : 'Pilih semua',
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _searchController,
                    textInputAction: TextInputAction.search,
                    decoration: InputDecoration(
                      hintText: 'Cari nama',
                      prefixIcon: const Icon(Icons.search, size: 20),
                      suffixIcon:
                          _searchController.text.isEmpty
                          ? null
                          : IconButton(
                              tooltip: 'Hapus pencarian',
                              onPressed: _searchController.clear,
                              icon: const Icon(Icons.close, size: 18),
                            ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Panel(
                    padding: EdgeInsets.zero,
                    child: Material(
                      color: Colors.transparent,
                      child: Column(
                        children: [
                          for (var i = 0; i < _shown.length; i++) ...[
                            if (i > 0) const Divider(height: 1),
                            CheckboxListTile(
                              value: _selected.contains(_shown[i].username),
                              onChanged: (v) => setState(
                                () => v == true
                                    ? _selected.add(_shown[i].username)
                                    : _selected.remove(_shown[i].username),
                              ),
                              title: Text(
                                _shown[i].fullName,
                                style: textTheme.bodyMedium?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              subtitle: Text(
                                '${_shown[i].position} · ${_shown[i].role.label}',
                                style: textTheme.bodySmall,
                              ),
                              secondary: _quotaTrailing(
                                context,
                                _quotas[_shown[i].username],
                              ),
                              controlAffinity: ListTileControlAffinity.leading,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 8,
                              ),
                            ),
                          ],
                          if (_shown.isEmpty)
                            const EmptyState(
                              icon: Icons.search_off_outlined,
                              title: 'Tidak ada yang cocok',
                              message: 'Coba kata kunci lain.',
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xl),
                  PrimaryButton(
                    label: _mode == 0
                        ? 'Potong cuti bersama'
                        : 'Potong kuota cuti',
                    loadingLabel: 'Memproses…',
                    isLoading: _saving,
                    onPressed: _mode == 0 ? _submit : _submitQuota,
                  ),
                ],
              ),
            ),
    );
  }

  Widget _buildCollectivePanel(TextTheme textTheme) {
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: _DateButton(
                  label: 'Mulai',
                  date: _start,
                  onTap: () => _pick(true),
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: _DateButton(
                  label: 'Selesai',
                  date: _end,
                  onTap: () => _pick(false),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _reasonController,
            textCapitalization: TextCapitalization.sentences,
            maxLength: 120,
            validator: (v) => (v == null || v.trim().length < 5)
                ? 'Alasan minimal 5 karakter.'
                : null,
            decoration: const InputDecoration(
              labelText: 'Nama cuti bersama',
              hintText: 'mis. Cuti bersama Natal',
            ),
          ),
          const SizedBox(height: 8),
          Text(
            _days == 0
                ? 'Rentang ini hanya berisi akhir pekan.'
                : 'Otomatis memotong $_days hari kerja '
                    '(${DateFormatId.dateRange(_start, _end)}). '
                    'Sabtu–Minggu tidak dihitung.',
            style: textTheme.bodySmall?.copyWith(
              color: _days == 0 ? context.danger : context.inkSecondary,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildQuotaPanel(TextTheme textTheme) {
    final days = _quotaDays;
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextFormField(
            controller: _daysController,
            keyboardType: TextInputType.number,
            maxLength: 3,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            validator: (v) {
              final n = int.tryParse((v ?? '').trim()) ?? 0;
              if (n < 1 || n > 365) return 'Isi jumlah hari potong 1–365.';
              return null;
            },
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              labelText: 'Jumlah hari dipotong',
              hintText: 'mis. 2',
              suffixText: 'hari',
              counterText: '',
            ),
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _noteController,
            textCapitalization: TextCapitalization.sentences,
            maxLength: 300,
            minLines: 2,
            maxLines: 4,
            validator: (v) => (v == null || v.trim().length < 5)
                ? 'Catatan wajib diisi minimal 5 karakter.'
                : null,
            decoration: const InputDecoration(
              labelText: 'Catatan (wajib)',
              hintText: 'mis. Potong kuota cuti bersama Natal',
            ),
          ),
          const SizedBox(height: 8),
          Text(
            days < 1
                ? 'Isi jumlah hari yang akan dipotong.'
                : 'Kuota dasar 12 hari → dikurangi $days hari = '
                    '${(12 - days).clamp(0, 12)} hari tersisa. '
                    'Catatan akan terlihat oleh karyawan di halaman Pengajuan.',
            style: textTheme.bodySmall?.copyWith(
              color: days < 1 ? context.danger : context.inkSecondary,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _loadBatches() async {
    try {
      final user = SessionScope.userOf(context);
      final list = await AppScope.of(context).leave.fetchQuotaBatches(user);
      if (!mounted) return;
      setState(() => _batches = list);
    } catch (_) {
      // Abaikan: daftar riwayat bukan data utama.
    }
  }

  Future<void> _loadQuotas() async {
    try {
      final user = SessionScope.userOf(context);
      final list = await AppScope.of(context).leave.fetchQuotas(user);
      if (!mounted) return;
      setState(() {
        _quotas = {for (final q in list) q.username: q};
      });
    } catch (_) {
      // Abaikan: rekap kuota bukan data utama.
    }
  }

  /// Kolom kanan daftar karyawan: sisa kuota cuti dan pratinjau setelah
  /// dipotong (mode "Potong kuota").
  Widget? _quotaTrailing(BuildContext context, LeaveQuotaSummary? q) {
    if (q == null) return null;
    final textTheme = Theme.of(context).textTheme;
    final quotaAfter = _mode == 1 && _quotaDays > 0
        ? (q.quota - _quotaDays).clamp(0, q.quota)
        : null;
    final remainingAfter = quotaAfter == null
        ? null
        : (quotaAfter - q.used).clamp(0, quotaAfter);
    return Column(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text(
          'Sisa ${q.remaining}/${q.quota}',
          style: textTheme.bodySmall?.copyWith(
            fontWeight: FontWeight.w600,
            color: q.remaining <= 0 ? context.danger : context.ink,
          ),
        ),
        const SizedBox(height: 2),
        if (remainingAfter != null)
          Text(
            '→ $remainingAfter hari',
            style: textTheme.bodySmall?.copyWith(
              fontSize: 11,
              color: context.accentText,
              fontWeight: FontWeight.w600,
            ),
          )
        else
          Text(
            '${q.used} terpakai',
            style: textTheme.bodySmall?.copyWith(fontSize: 11),
          ),
      ],
    );
  }

  Future<void> _cancelBatch(LeaveQuotaBatch b) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Batalkan potongan massal?'),
        content: Text(
          'Semua pengurangan ${-b.days} hari untuk ${b.count} karyawan '
          '(${b.note}) akan dikembalikan. Tiap karyawan menerima notifikasi.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Batalkan'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final user = SessionScope.userOf(context);
      final removed = await AppScope.of(context).leave.cancelQuotaBatch(
        user,
        batchId: b.batchId,
      );
      if (!mounted) return;
      await Future.wait([_loadBatches(), _loadQuotas()]);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Potongan dibatalkan untuk $removed karyawan.'),
        ),
      );
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _buildBatches(TextTheme textTheme) {
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Riwayat potong kuota massal', style: textTheme.titleMedium),
          const SizedBox(height: 4),
          Text(
            'Batalkan salah input dengan tombol Batalkan — semua karyawan di '
            'batch itu dikembalikan sekaligus',
            style: textTheme.bodySmall,
          ),
          const SizedBox(height: 12),
          for (final b in _batches)
            Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: context.surfaceMuted,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${b.days} hari · ${b.count} karyawan',
                          style: textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                            color: context.ink,
                          ),
                        ),
                      ),
                      TextButton(
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          minimumSize: const Size(0, 32),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        onPressed: _saving ? null : () => _cancelBatch(b),
                        child: const Text('Batalkan'),
                      ),
                    ],
                  ),
                  Text(b.note, style: textTheme.bodyMedium),
                  const SizedBox(height: 2),
                  Text(
                    '${DateFormatId.shortDateTime(b.createdAt)} · oleh ${b.createdBy}',
                    style: textTheme.bodySmall?.copyWith(fontSize: 12),
                  ),
                  if (b.names.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      b.names,
                      style: textTheme.bodySmall?.copyWith(fontSize: 12),
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _DateButton extends StatelessWidget {
  const _DateButton({
    required this.label,
    required this.date,
    required this.onTap,
  });

  final String label;
  final DateTime date;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          suffixIcon: const Icon(Icons.calendar_month_outlined, size: 20),
        ),
        child: Text(DateFormatId.shortDate(date)),
      ),
    );
  }
}
