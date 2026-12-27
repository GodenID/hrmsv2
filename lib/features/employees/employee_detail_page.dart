import 'package:flutter/material.dart';

import '../../app_routes.dart';
import '../../core/app_scope.dart';
import '../../core/impersonation.dart';
import '../../core/push_notifications.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/theme_colors.dart';
import '../../core/utils/date_format_id.dart';
import '../../core/widgets/form_widgets.dart';
import '../../core/widgets/initials_avatar.dart';
import '../../core/widgets/page_scaffold.dart';
import '../../core/widgets/panel.dart';
import '../../core/widgets/role_badge.dart';
import '../../data/auth_repository.dart';
import '../../data/employee_repository.dart';
import '../shell/shell_routes.dart';
import 'widgets/leave_quota_dialog.dart';
import 'widgets/temporary_password_dialog.dart';

/// Detail akun karyawan + aksi kelola (ubah, reset password,
/// nonaktifkan/aktifkan) sesuai hak yang dikirim server.
class EmployeeDetailPage extends StatefulWidget {
  const EmployeeDetailPage({super.key, required this.initial});

  final EmployeeAccount initial;

  @override
  State<EmployeeDetailPage> createState() => _EmployeeDetailPageState();
}

class _EmployeeDetailPageState extends State<EmployeeDetailPage> {
  late EmployeeRepository _repo;
  bool _initialized = false;

  late EmployeeAccount _employee = widget.initial;
  String? _error;
  bool _isBusy = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    _repo = AppScope.of(context).employees;
    _repo.changes.addListener(_onChanged);
    AppRefresh.employees.addListener(_onChanged);
    _load();
  }

  @override
  void dispose() {
    _repo.changes.removeListener(_onChanged);
    AppRefresh.employees.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    if (mounted) _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final e = await _repo.fetchEmployee(
        SessionScope.userOf(context),
        username: widget.initial.username,
      );
      if (mounted) setState(() => _employee = e);
    } on AppException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Data karyawan gagal dimuat. Coba lagi.');
      }
    }
  }

  Future<void> _edit() async {
    final saved = await Navigator.of(context)
        .pushNamed<bool>(ShellRoutes.employeeForm, arguments: _employee);
    if (saved == true && mounted) {
      showAppSnackBar(context, 'Data karyawan diperbarui.');
    }
  }

  Future<void> _impersonate() async {
    final e = _employee;
    if (_isBusy) return;
    setState(() => _isBusy = true);
    try {
      final result = await startImpersonation(
        AppScope.of(context),
        SessionScope.userOf(context),
        username: e.username,
      );
      if (!mounted) return;
      Navigator.of(context).pushReplacementNamed(
        AppRoutes.home,
        arguments: AuthSession(token: result.token, user: result.user),
      );
    } on AppException catch (err) {
      if (mounted) showAppSnackBar(context, err.message);
    } catch (_) {
      if (mounted) showAppSnackBar(context, 'Gagal membuka akun karyawan.');
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _openQuota() async {
    final e = _employee;
    final changed = await showLeaveQuotaDialog(
      context,
      actor: SessionScope.userOf(context),
      username: e.username,
      fullName: e.fullName,
    );
    if (changed && mounted) {
      showAppSnackBar(context, 'Kuota cuti diperbarui.');
      await _load();
    }
  }

  Future<bool> _confirm({
    required String title,
    required String message,
    required String action,
    bool danger = false,
  }) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(message),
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
            style: FilledButton.styleFrom(
              minimumSize: const Size(96, 44),
              backgroundColor: danger ? context.danger : null,
              foregroundColor: danger
                  ? (context.isDark ? context.surface : Colors.white)
                  : null,
            ),
            child: Text(action),
          ),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _isBusy = true;
      _error = null;
    });
    try {
      await action();
    } on AppException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'Tidak dapat terhubung ke server. Periksa koneksi Anda lalu coba lagi.',
        );
      }
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _delete() async {
    final e = _employee;
    final ok = await _confirm(
      title: 'Hapus akun permanen?',
      message:
          '${e.fullName} akan dihapus sepenuhnya, termasuk riwayat absensi '
          'dan cutinya. Tindakan ini tidak bisa dibatalkan.',
      action: 'Hapus permanen',
      danger: true,
    );
    if (!ok || !mounted) return;
    await _run(() async {
      await _repo.deleteEmployee(
        SessionScope.userOf(context),
        username: e.username,
      );
      if (!mounted) return;
      showAppSnackBar(context, 'Akun karyawan dihapus permanen.');
      Navigator.of(context).pop(true);
    });
  }

  Future<void> _resetPassword() async {
    final e = _employee;
    final ok = await _confirm(
      title: 'Reset password?',
      message:
          'Password ${e.fullName} akan diganti dengan password sementara '
          'baru. Password lama tidak berlaku lagi.',
      action: 'Reset password',
    );
    if (!ok || !mounted) return;
    await _run(() async {
      final password = await _repo.resetPassword(
        SessionScope.userOf(context),
        username: e.username,
      );
      if (!mounted) return;
      await showTemporaryPasswordDialog(
        context,
        title: 'Password direset',
        fullName: e.fullName,
        username: e.username,
        password: password,
      );
    });
  }

  Future<void> _toggleActive() async {
    final e = _employee;
    final deactivate = e.active;
    final ok = await _confirm(
      title: deactivate ? 'Nonaktifkan akun?' : 'Aktifkan kembali akun?',
      message: deactivate
          ? '${e.fullName} tidak akan bisa masuk ke Prasasti Connect dan '
                'tidak lagi muncul di daftar pembaca pengumuman. Data '
                'absensi & cuti tetap tersimpan.'
          : '${e.fullName} dapat masuk kembali dengan password terakhirnya.',
      action: deactivate ? 'Nonaktifkan' : 'Aktifkan',
      danger: deactivate,
    );
    if (!ok || !mounted) return;
    await _run(() async {
      final updated = await _repo.setActive(
        SessionScope.userOf(context),
        username: e.username,
        active: !deactivate,
      );
      if (!mounted) return;
      setState(() => _employee = updated);
      showAppSnackBar(
        context,
        deactivate ? 'Akun dinonaktifkan.' : 'Akun diaktifkan kembali.',
      );
    });
  }

  static Widget _optionalRow(
    BuildContext context,
    TextTheme textTheme,
    String label,
    String? value,
  ) {
    return InfoRow(
      label: label,
      value: value ?? 'Belum diisi',
      valueStyle: value == null
          ? textTheme.bodyMedium?.copyWith(color: context.inkTertiary)
          : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final me = SessionScope.userOf(context);
    final textTheme = Theme.of(context).textTheme;
    final e = _employee;
    final isSelf = e.username == me.username;
    final hasActions = e.canEdit || e.canResetPassword || e.canChangeStatus;

    return PopScope(
      canPop: !_isBusy,
      child: PageScaffold(
        title: 'Detail karyawan',
        maxWidth: 720,
        busy: _isBusy,
        onRefresh: _load,
        actions: [
          if (e.canEdit)
            TextButton.icon(
              onPressed: _isBusy ? null : _edit,
              icon: const Icon(Icons.edit_outlined, size: 18),
              label: const Text('Ubah'),
            ),
          if (me.role == UserRole.superadmin && !isSelf)
            TextButton.icon(
              onPressed: _isBusy ? null : _impersonate,
              icon: const Icon(Icons.visibility_outlined, size: 18),
              label: const Text('Lihat sebagai'),
            ),
          if (me.role == UserRole.superadmin && !isSelf)
            IconButton(
              tooltip: 'Hapus permanen',
              onPressed: _isBusy ? null : _delete,
              icon: const Icon(Icons.delete_forever_outlined),
            ),
        ],
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_error != null) ...[
              FormErrorBanner(message: _error!),
              const SizedBox(height: AppSpacing.lg),
            ],
            Panel(
              child: Row(
                children: [
                  PhotoAvatar(
                    name: e.fullName,
                    photoUrl: e.photoUrl,
                    size: 56,
                    muted: !e.active,
                  ),
                  const SizedBox(width: AppSpacing.lg),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Semantics(
                          header: true,
                          child: Text(
                            e.fullName,
                            style: textTheme.titleMedium?.copyWith(
                              fontSize: 20,
                            ),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${e.position} · ${e.division.label}',
                          style: textTheme.bodySmall,
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            RoleBadge(role: e.role),
                            StatusChip(
                              label: e.active ? 'Aktif' : 'Nonaktif',
                              tone: e.active
                                  ? ChipTone.success
                                  : ChipTone.danger,
                            ),
                            if (isSelf)
                              const StatusChip(
                                label: 'Akun Anda',
                                tone: ChipTone.accent,
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            Panel(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SectionLabel('Kepegawaian'),
                  InfoRow(label: 'Nomor Induk Karyawan', value: e.employeeId),
                  InfoRow(label: 'Jabatan', value: e.position),
                  InfoRow(label: 'Divisi', value: e.division.label),
                  InfoRow(
                    label: 'Status',
                    value: e.employmentStatus.displayLabel(e.contractMonths),
                  ),
                  InfoRow(
                    label: 'Bergabung sejak',
                    value: DateFormatId.dayMonthYear(e.joinDate),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            if (me.role == UserRole.superadmin) ...[
              Panel(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SectionLabel('Cuti tahunan'),
                    Text(
                      'Kurangi kuota cuti tahunan ${e.fullName} bila perlu '
                      '(mis. sisa cuti tahun lalu yang hangus). Ini berbeda '
                      'dari cuti bersama dan tidak bisa menambah kuota.',
                      style: textTheme.bodySmall?.copyWith(height: 1.5),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: OutlinedButton.icon(
                        onPressed: _isBusy ? null : _openQuota,
                        icon: const Icon(
                          Icons.event_busy_outlined,
                          size: 18,
                        ),
                        label: const Text('Atur kuota cuti'),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
            ],
            Panel(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SectionLabel('Kontak & identitas'),
                  InfoRow(label: 'Username', value: e.username),
                  InfoRow(label: 'Email', value: e.email),
                  InfoRow(label: 'Telepon', value: e.phone),
                  InfoRow(
                    label: 'NIK',
                    value: e.nikMasked,
                    valueStyle: textTheme.bodyMedium?.copyWith(
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  _optionalRow(
                    context,
                    textTheme,
                    'Jenis kelamin',
                    e.gender?.label,
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            Panel(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SectionLabel('Alamat & kontak darurat'),
                  if (!e.hasPrivateData)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text(
                        'Hanya terlihat oleh yang berhak mengelola akun '
                        '${e.role.label}.',
                        style: textTheme.bodySmall?.copyWith(height: 1.5),
                      ),
                    )
                  else ...[
                    _optionalRow(
                      context,
                      textTheme,
                      'Tempat lahir',
                      e.birthPlace,
                    ),
                    _optionalRow(
                      context,
                      textTheme,
                      'Tanggal lahir',
                      e.birthDate == null
                          ? null
                          : DateFormatId.dayMonthYear(e.birthDate!),
                    ),
                    _optionalRow(context, textTheme, 'Alamat', e.address),
                    if (e.emergencyContact case final ec?) ...[
                      InfoRow(label: 'Kontak darurat', value: ec.name),
                      InfoRow(label: 'Hubungan', value: ec.relation.label),
                      InfoRow(label: 'Nomor darurat', value: ec.phone),
                    ] else
                      _optionalRow(
                        context,
                        textTheme,
                        'Kontak darurat',
                        null,
                      ),
                    Padding(
                      padding: const EdgeInsets.only(top: 4, bottom: 6),
                      child: Text(
                        'Diperbarui karyawan sendiri lewat Profil, atau lewat '
                        'tombol Ubah di halaman ini.',
                        style: textTheme.bodySmall?.copyWith(fontSize: 12.5),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.xl),
            if (e.canResetPassword || e.canChangeStatus)
              Wrap(
                spacing: AppSpacing.md,
                runSpacing: AppSpacing.sm,
                children: [
                  if (e.canResetPassword)
                    OutlinedButton.icon(
                      onPressed: _isBusy ? null : _resetPassword,
                      icon: const Icon(Icons.lock_reset, size: 18),
                      label: const Text('Reset password'),
                    ),
                  if (e.canChangeStatus)
                    OutlinedButton.icon(
                      onPressed: _isBusy ? null : _toggleActive,
                      style: e.active
                          ? OutlinedButton.styleFrom(
                              foregroundColor: context.danger,
                              side: const BorderSide(
                                color: AppColors.dangerBorder,
                              ),
                            )
                          : null,
                      icon: Icon(
                        e.active
                            ? Icons.person_off_outlined
                            : Icons.person_outline,
                        size: 18,
                      ),
                      label: Text(
                        e.active ? 'Nonaktifkan akun' : 'Aktifkan akun',
                      ),
                    ),
                ],
              ),
            if (!hasActions || isSelf) ...[
              const SizedBox(height: AppSpacing.md),
              Text(
                isSelf
                    ? 'Ini akun Anda. Role, status, dan password akun sendiri '
                          'tidak bisa diubah dari sini — gunakan Profil › '
                          'Ganti password.'
                    : me.role == UserRole.manager || me.role == UserRole.bod
                    ? '${me.role.label} hanya dapat mengelola akun berrole '
                          'Staff. Hubungi Super Admin untuk akun ini.'
                    : 'Anda tidak memiliki akses untuk mengelola akun ini.',
                style: textTheme.bodySmall?.copyWith(height: 1.5),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
