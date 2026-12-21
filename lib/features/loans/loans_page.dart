import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/app_scope.dart';

import '../../core/theme/theme_colors.dart';
import '../../core/utils/date_format_id.dart';
import '../../core/widgets/brand_loading.dart';
import '../../core/widgets/page_scaffold.dart';
import '../../core/widgets/panel.dart';
import '../../data/auth_repository.dart';
import '../../data/loan_repository.dart';

class LoansPage extends StatefulWidget {
  const LoansPage({super.key});

  @override
  State<LoansPage> createState() => _LoansPageState();
}

class _LoansPageState extends State<LoansPage> {
  bool _loading = true;
  String? _error;
  LoanSettings? _settings;
  List<LoanItem> _items = const [];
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
      final results = await Future.wait([
        deps.loans.fetchSettings(user),
        _isSuperAdmin ? deps.loans.fetchAll(user) : deps.loans.fetchMine(user),
      ]);
      if (!mounted) return;
      setState(() {
        _settings = results[0] as LoanSettings;
        _items = results[1] as List<LoanItem>;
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

  Future<void> _toggleEnabled(bool value) async {
    try {
      final deps = AppScope.of(context);
      final user = SessionScope.userOf(context);
      final s = await deps.loans.updateSettings(actor: user, enabled: value);
      if (!mounted) return;
      setState(() => _settings = s);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
      );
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
      builder: (_) => const _CreateLoanSheet(),
    );
    if (created == true) _load();
  }

  Future<void> _decide(LoanItem item, String status) async {
    String note = '';
    if (status == 'rejected') {
      final controller = TextEditingController();
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Tolak peminjaman'),
          content: TextField(
            controller: controller,
            decoration: const InputDecoration(
              labelText: 'Catatan untuk karyawan',
              hintText: 'Contoh: Nominal terlalu besar',
              border: OutlineInputBorder(),
            ),
            maxLines: 3,
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Tolak')),
          ],
        ),
      );
      if (ok != true || !mounted) return;
      note = controller.text.trim();
    }
    try {
      final deps = AppScope.of(context);
      final user = SessionScope.userOf(context);
      await deps.loans.decide(actor: user, id: item.id, status: status, note: note);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(status == 'approved' ? 'Peminjaman disetujui.' : 'Peminjaman ditolak.')),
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
    final settings = _settings;
    final enabled = settings?.enabled ?? false;

    return PageScaffold(
      title: 'Peminjaman',
      child: _loading
          ? const Padding(
              padding: EdgeInsets.symmetric(vertical: 32),
              child: Center(child: BrandPulseLogo(size: 36)),
            )
          : _error != null
              ? Panel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(_error!, style: TextStyle(color: context.danger)),
                      const SizedBox(height: 8),
                      TextButton(onPressed: _load, child: const Text('Coba lagi')),
                    ],
                  ),
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (isAdmin)
                      Panel(
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('Fitur Peminjaman',
                                      style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                                  const SizedBox(height: 4),
                                  Text(
                                    enabled ? 'Fitur aktif. Karyawan bisa mengajukan peminjaman.' : 'Fitur dinonaktifkan. Karyawan tidak bisa mengajukan.',
                                    style: Theme.of(context).textTheme.bodySmall?.copyWith(color: context.inkSecondary),
                                  ),
                                ],
                              ),
                            ),
                            Switch(value: enabled, onChanged: _toggleEnabled),
                          ],
                        ),
                      ),
                    if (isAdmin) const SizedBox(height: 16),
                    if (!isAdmin && !enabled)
                      Panel(
                        child: Row(
                          children: [
                            Icon(Icons.lock_outline, color: context.danger),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                'Fitur di-disable admin',
                                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                      color: context.danger,
                                      fontWeight: FontWeight.w600,
                                    ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    if (!isAdmin && !enabled) const SizedBox(height: 16),
                    if (!isAdmin)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: FilledButton.icon(
                          onPressed: enabled ? _openCreate : null,
                          icon: const Icon(Icons.add),
                          label: const Text('Ajukan Peminjaman'),
                        ),
                      ),
                    if (!isAdmin) const SizedBox(height: 16),
                    if (_items.isEmpty)
                      Panel(
                        child: Text(
                          isAdmin ? 'Belum ada pengajuan peminjaman.' : 'Belum ada pengajuan peminjaman Anda.',
                          style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: context.inkSecondary),
                        ),
                      )
                    else
                      ..._items.map((item) => Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: _LoanCard(
                              item: item,
                              isAdmin: isAdmin,
                              onApprove: () => _decide(item, 'approved'),
                              onReject: () => _decide(item, 'rejected'),
                            ),
                          )),
                  ],
                ),
    );
  }
}

String _rupiah(int value) {
  final s = value.toString();
  final buf = StringBuffer();
  for (int i = 0; i < s.length; i++) {
    final posFromEnd = s.length - i;
    buf.write(s[i]);
    if (posFromEnd > 1 && posFromEnd % 3 == 1) buf.write('.');
  }
  return 'Rp $buf';
}

class _RupiahInputFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final digits = newValue.text.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isEmpty) return const TextEditingValue();
    final buf = StringBuffer();
    for (int i = 0; i < digits.length; i++) {
      final posFromEnd = digits.length - i;
      buf.write(digits[i]);
      if (posFromEnd > 1 && posFromEnd % 3 == 1) buf.write('.');
    }
    final formatted = buf.toString();
    return TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: formatted.length),
    );
  }
}

class _LoanCard extends StatelessWidget {
  const _LoanCard({required this.item, required this.isAdmin, required this.onApprove, required this.onReject});
  final LoanItem item;
  final bool isAdmin;
  final VoidCallback onApprove;
  final VoidCallback onReject;

  Color _statusColor(BuildContext context) {
    switch (item.status) {
      case 'approved':
        return context.success;
      case 'rejected':
        return context.danger;
      default:
        return context.warning;
    }
  }

  String _statusLabel() {
    switch (item.status) {
      case 'approved':
        return 'Disetujui';
      case 'rejected':
        return 'Ditolak';
      default:
        return 'Menunggu approval';
    }
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final color = _statusColor(context);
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
                    Text(item.fullName.isNotEmpty ? item.fullName : item.username,
                        style: textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 2),
                    Text(_rupiah(item.amount), style: textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w700, color: context.accentText)),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(999)),
                child: Text(_statusLabel(), style: textTheme.labelSmall?.copyWith(color: color, fontWeight: FontWeight.w700)),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text('Alasan: ${item.reason}', style: textTheme.bodyMedium),
          if (item.note.trim().isNotEmpty) ...[
            const SizedBox(height: 6),
            Text('Catatan admin: ${item.note}', style: textTheme.bodySmall?.copyWith(color: context.danger)),
          ],
          const SizedBox(height: 6),
          Text('Potong gaji: ${item.installmentCount}x • ${_rupiah(item.installmentAmount)}/bulan • setiap tanggal ${item.deductionDay}',
              style: textTheme.bodySmall?.copyWith(color: context.inkSecondary)),
          const SizedBox(height: 10),
          Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              tilePadding: EdgeInsets.zero,
              childrenPadding: EdgeInsets.zero,
              title: Text('Skema potong gaji', style: textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
              children: [
                for (final ins in item.installments)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      children: [
                        SizedBox(width: 56, child: Text('Ke-${ins.no}', style: textTheme.bodySmall)),
                        Expanded(child: Text(DateFormatId.dayMonthYear(ins.dueDate), style: textTheme.bodySmall)),
                        Text(_rupiah(ins.amount), style: textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600)),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          if (isAdmin && item.isPending) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                FilledButton(onPressed: onApprove, child: const Text('Setujui')),
                const SizedBox(width: 8),
                OutlinedButton(onPressed: onReject, child: const Text('Tolak')),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _CreateLoanSheet extends StatefulWidget {
  const _CreateLoanSheet();
  @override
  State<_CreateLoanSheet> createState() => _CreateLoanSheetState();
}

class _CreateLoanSheetState extends State<_CreateLoanSheet> {
  final _amount = TextEditingController();
  final _count = TextEditingController();
  final _reason = TextEditingController();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _amount.dispose();
    _count.dispose();
    _reason.dispose();
    super.dispose();
  }

  int get _amountValue => int.tryParse(_amount.text.replaceAll('.', '').replaceAll(',', '').trim()) ?? 0;
  int get _countValue => int.tryParse(_count.text.trim()) ?? 0;

  List<DateTime> _previewDates() {
    final n = _countValue;
    if (n <= 0) return const [];
    final now = DateTime.now();
    var year = now.year;
    var month = now.month;
    var candidate = DateTime(year, month, 28);
    final today = DateTime(now.year, now.month, now.day);
    if (candidate.isBefore(today)) {
      month += 1;
      if (month > 12) { month = 1; year += 1; }
      candidate = DateTime(year, month, 28);
    }
    final out = <DateTime>[];
    for (var i = 0; i < n && i < 24; i++) {
      var m = candidate.month + i;
      var y = candidate.year;
      while (m > 12) { m -= 12; y += 1; }
      out.add(DateTime(y, m, 28));
    }
    return out;
  }

  Future<void> _submit() async {
    final amount = _amountValue;
    final count = _countValue;
    final reason = _reason.text.trim();
    if (amount <= 0) { setState(() => _error = 'Nominal pinjaman wajib diisi.'); return; }
    if (amount > 1000000) { setState(() => _error = 'Nominal pinjaman maksimal Rp 1.000.000.'); return; }
    if (count <= 0) { setState(() => _error = 'Jumlah kali potong wajib diisi.'); return; }
    if (count > 24) { setState(() => _error = 'Jumlah kali potong maksimal 24 kali.'); return; }
    if (reason.isEmpty) { setState(() => _error = 'Alasan peminjaman wajib diisi.'); return; }
    setState(() { _saving = true; _error = null; });
    try {
      final deps = AppScope.of(context);
      final user = SessionScope.userOf(context);
      await deps.loans.create(actor: user, amount: amount, installmentCount: count, reason: reason);
      if (!mounted) return;
      Navigator.pop(context, true);
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Pengajuan peminjaman dikirim.')));
    } catch (e) {
      if (!mounted) return;
      setState(() { _saving = false; _error = e.toString().replaceFirst('Exception: ', ''); });
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = SessionScope.userOf(context);
    final bottom = MediaQuery.of(context).viewInsets.bottom;
    final amount = _amountValue;
    final count = _countValue;
    final perInstallment = (amount > 0 && count > 0) ? (amount / count).ceil() : 0;
    final dates = _previewDates();

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 16, 20, 20 + bottom),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Ajukan Peminjaman', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 16),
            TextFormField(
              initialValue: user.fullName,
              readOnly: true,
              decoration: const InputDecoration(
                labelText: 'Nama karyawan (otomatis)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _amount,
              keyboardType: TextInputType.number,
              inputFormatters: [_RupiahInputFormatter()],
              decoration: const InputDecoration(labelText: 'Nominal pinjaman (maks. Rp 1.000.000)', border: OutlineInputBorder(), prefixText: 'Rp '),
              onChanged: (_) => setState(() {}),
              enabled: !_saving,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _count,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: const InputDecoration(labelText: 'Berapa kali potong gaji?', border: OutlineInputBorder(), helperText: 'Potong gaji setiap tanggal 28'),
              onChanged: (_) => setState(() {}),
              enabled: !_saving,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _reason,
              decoration: const InputDecoration(labelText: 'Alasan peminjaman', border: OutlineInputBorder()),
              minLines: 2,
              maxLines: 4,
              enabled: !_saving,
            ),
            if (amount > 0 && count > 0 && amount <= 1000000) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: context.surfaceMuted, borderRadius: BorderRadius.circular(10)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Skema otomatis', style: Theme.of(context).textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 6),
                    Text('Per potong: sekitar ${_rupiah(perInstallment)} (terakhir menyesuaikan)'),
                    const SizedBox(height: 4),
                    for (var i = 0; i < dates.length; i++)
                      Text('Potong ke-${i + 1}: ${DateFormatId.dayMonthYear(dates[i])}', style: Theme.of(context).textTheme.bodySmall),
                  ],
                ),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(_error!, style: TextStyle(color: context.danger)),
            ],
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _saving ? null : _submit,
              child: _saving
                  ? const SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Text('Kirim Pengajuan'),
            ),
          ],
        ),
      ),
    );
  }
}
