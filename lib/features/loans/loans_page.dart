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
  int _userTab = 0; // 0=Ajukan, 1=Riwayat
  String _adminFilter = 'all'; // all|pending|approved|rejected|unpaid_this_month
  final _searchController = TextEditingController();

  bool get _isSuperAdmin => SessionScope.userOf(context).role == UserRole.superadmin;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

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
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))));
    }
  }

  Future<void> _openCreate() async {
    final created = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: context.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (_) => const _CreateLoanSheet(),
    );
    if (created == true) _load();
  }

  Future<void> _cancel(LoanItem item) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Batalkan pengajuan?'),
        content: const Text('Pengajuan peminjaman yang masih pending akan dibatalkan.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Ya, batalkan')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      final deps = AppScope.of(context);
      final user = SessionScope.userOf(context);
      await deps.loans.cancel(actor: user, id: item.id);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Pengajuan dibatalkan.')));
      _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))));
    }
  }

  Future<void> _markPaid(LoanItem item, LoanInstallment ins, bool paid) async {
    try {
      final deps = AppScope.of(context);
      final user = SessionScope.userOf(context);
      await deps.loans.markInstallmentPaid(actor: user, loanId: item.id, installmentNo: ins.no, paid: paid);
      if (!mounted) return;
      _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))));
    }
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
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))));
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
          ? const Padding(padding: EdgeInsets.symmetric(vertical: 32), child: Center(child: BrandPulseLogo(size: 36)))
          : _error != null
              ? Panel(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(_error!, style: TextStyle(color: context.danger)),
                    const SizedBox(height: 8),
                    TextButton(onPressed: _load, child: const Text('Coba lagi')),
                  ]),
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (isAdmin) ...[
                      Panel(
                        child: Row(children: [
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text('Fitur Peminjaman', style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                              const SizedBox(height: 4),
                              Text(
                                enabled ? 'Fitur aktif. Karyawan bisa mengajukan peminjaman.' : 'Fitur dinonaktifkan. Karyawan tidak bisa mengajukan.',
                                style: Theme.of(context).textTheme.bodySmall?.copyWith(color: context.inkSecondary),
                              ),
                            ]),
                          ),
                          Switch(value: enabled, onChanged: _toggleEnabled),
                        ]),
                      ),
                      const SizedBox(height: 16),
                      _buildDeductionSummary(context),
                      const SizedBox(height: 16),
                      _buildAdminFilters(context),
                      const SizedBox(height: 12),
                      _buildAdminList(context),
                    ] else ...[
                      _buildUserTabs(context),
                      const SizedBox(height: 16),
                      if (_userTab == 0) _buildApplyTab(context, enabled) else _buildHistoryTab(context),
                    ],
                  ],
                ),
    );
  }

  Widget _buildUserTabs(BuildContext context) {
    return Panel(
      padding: const EdgeInsets.all(6),
      child: Row(children: [
        Expanded(child: _TabButton(label: 'Ajukan', selected: _userTab == 0, onTap: () => setState(() => _userTab = 0))),
        const SizedBox(width: 6),
        Expanded(child: _TabButton(label: 'Riwayat', selected: _userTab == 1, onTap: () => setState(() => _userTab = 1))),
      ]),
    );
  }

  Widget _buildApplyTab(BuildContext context, bool enabled) {
    final user = SessionScope.userOf(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (!enabled)
        Panel(
          child: Row(children: [
            Icon(Icons.lock_outline, color: context.danger),
            const SizedBox(width: 10),
            Expanded(
              child: Text('Fitur di-disable admin', style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: context.danger, fontWeight: FontWeight.w600)),
            ),
          ]),
        ),
      if (!enabled) const SizedBox(height: 16),
      Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Pengajuan Peminjaman', style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          Text('Nama peminjam: ${user.fullName}', style: Theme.of(context).textTheme.bodyMedium),
          const SizedBox(height: 4),
          Text('Maksimal Rp 1.000.000 • Potong gaji setiap tanggal 28 • Perlu approval Super Admin.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(color: context.inkSecondary)),
          const SizedBox(height: 14),
          FilledButton.icon(
            onPressed: enabled ? _openCreate : null,
            icon: const Icon(Icons.add),
            label: const Text('Ajukan Peminjaman'),
          ),
        ]),
      ),
    ]);
  }

  Widget _buildHistoryTab(BuildContext context) {
    if (_items.isEmpty) {
      return Panel(child: Text('Belum ada riwayat pengajuan.', style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: context.inkSecondary)));
    }
    return Column(
      children: [
        for (final item in _items)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: _LoanCard(
              item: item,
              isAdmin: false,
              onApprove: () {},
              onReject: () {},
              onMarkPaid: null,
              onCancel: item.isPending ? () => _cancel(item) : null,
            ),
          ),
      ],
    );
  }

  Widget _buildDeductionSummary(BuildContext context) {
    final now = DateTime.now();
    final thisMonth = DateTime(now.year, now.month);
    final nextMonth = DateTime(now.month == 12 ? now.year + 1 : now.year, now.month == 12 ? 1 : now.month + 1);

    List<({LoanItem loan, LoanInstallment ins})> dueFor(DateTime month) {
      final out = <({LoanItem loan, LoanInstallment ins})>[];
      for (final loan in _items.where((l) => l.isApproved)) {
        for (final ins in loan.installments) {
          if (ins.isPaid) continue;
          if (ins.dueDate.year == month.year && ins.dueDate.month == month.month) {
            out.add((loan: loan, ins: ins));
          }
        }
      }
      out.sort((a, b) => a.loan.fullName.compareTo(b.loan.fullName));
      return out;
    }

    final thisDue = dueFor(thisMonth);
    final nextDue = dueFor(nextMonth);

    Widget block(String title, List<({LoanItem loan, LoanInstallment ins})> list) {
      final total = list.fold<int>(0, (s, e) => s + e.ins.amount);
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(title, style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700))),
          Text(_rupiah(total), style: Theme.of(context).textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w700, color: context.accentText)),
        ]),
        const SizedBox(height: 8),
        if (list.isEmpty)
          Text('Tidak ada potongan.', style: Theme.of(context).textTheme.bodySmall?.copyWith(color: context.inkSecondary))
        else
          for (final e in list)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(children: [
                Expanded(child: Text('${e.loan.fullName} (ke-${e.ins.no}/${e.loan.installmentCount})', style: Theme.of(context).textTheme.bodySmall)),
                Text(_rupiah(e.ins.amount), style: Theme.of(context).textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600)),
              ]),
            ),
      ]);
    }

    return Panel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Ringkasan Potongan Gaji', style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
        const SizedBox(height: 4),
        Text('Cek siapa yang dipotong tanggal 28 agar tidak terlewat saat gajian.', style: Theme.of(context).textTheme.bodySmall?.copyWith(color: context.inkSecondary)),
        const SizedBox(height: 14),
        block('Bulan ini (${DateFormatId.monthName(thisMonth.month)} ${thisMonth.year})', thisDue),
        const Divider(height: 20),
        block('Bulan depan (${DateFormatId.monthName(nextMonth.month)} ${nextMonth.year})', nextDue),
      ]),
    );
  }

  Widget _buildAdminFilters(BuildContext context) {
    Widget chip(String key, String label) {
      final selected = _adminFilter == key;
      return ChoiceChip(label: Text(label), selected: selected, onSelected: (_) => setState(() => _adminFilter = key));
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      TextField(
        controller: _searchController,
        decoration: const InputDecoration(
          labelText: 'Cari nama karyawan',
          prefixIcon: Icon(Icons.search),
          border: OutlineInputBorder(),
        ),
        onChanged: (_) => setState(() {}),
      ),
      const SizedBox(height: 10),
      Wrap(spacing: 8, runSpacing: 8, children: [
        chip('all', 'Semua'),
        chip('pending', 'Pending'),
        chip('approved', 'Disetujui'),
        chip('rejected', 'Ditolak'),
        chip('unpaid_this_month', 'Belum dipotong bulan ini'),
      ]),
    ]);
  }

  Widget _buildAdminList(BuildContext context) {
    final q = _searchController.text.trim().toLowerCase();
    final now = DateTime.now();
    var filtered = _items.where((e) {
      if (q.isNotEmpty) {
        final hay = '${e.fullName} ${e.username}'.toLowerCase();
        if (!hay.contains(q)) return false;
      }
      if (_adminFilter == 'all') return true;
      if (_adminFilter == 'unpaid_this_month') {
        return e.isApproved && e.installments.any((ins) => !ins.isPaid && ins.dueDate.year == now.year && ins.dueDate.month == now.month);
      }
      return e.status == _adminFilter;
    }).toList();
    if (filtered.isEmpty) {
      return Panel(child: Text('Tidak ada data peminjaman.', style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: context.inkSecondary)));
    }
    return Column(children: [
      for (final item in filtered)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: _LoanCard(
            item: item,
            isAdmin: true,
            onApprove: () => _decide(item, 'approved'),
            onReject: () => _decide(item, 'rejected'),
            onMarkPaid: (ins, paid) => _markPaid(item, ins, paid),
            onCancel: null,
          ),
        ),
    ]);
  }
}

class _TabButton extends StatelessWidget {
  const _TabButton({required this.label, required this.selected, required this.onTap});
  final String label;
  final bool selected;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          color: selected ? context.accentSubtle : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
        ),
        alignment: Alignment.center,
        child: Text(label, style: Theme.of(context).textTheme.bodyMedium?.copyWith(
          fontWeight: FontWeight.w700,
          color: selected ? context.accentText : context.inkSecondary,
        )),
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
    return TextEditingValue(text: formatted, selection: TextSelection.collapsed(offset: formatted.length));
  }
}

class _LoanCard extends StatelessWidget {
  const _LoanCard({required this.item, required this.isAdmin, required this.onApprove, required this.onReject, required this.onMarkPaid, required this.onCancel});
  final LoanItem item;
  final bool isAdmin;
  final VoidCallback onApprove;
  final VoidCallback onReject;
  final void Function(LoanInstallment ins, bool paid)? onMarkPaid;
  final VoidCallback? onCancel;

  Color _statusColor(BuildContext context) {
    switch (item.status) {
      case 'approved':
        return context.success;
      case 'rejected':
        return context.danger;
      case 'cancelled':
        return context.inkSecondary;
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
      case 'cancelled':
        return 'Dibatalkan';
      default:
        return 'Menunggu approval';
    }
  }

  LoanInstallment? _nextUnpaid() {
    for (final ins in item.installments) {
      if (!ins.isPaid) return ins;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final color = _statusColor(context);
    final next = _nextUnpaid();
    final paidCount = item.installments.where((e) => e.isPaid).length;
    final unpaid = item.installments.where((e) => !e.isPaid).toList();
    final remainingAmount = unpaid.fold<int>(0, (s, e) => s + e.amount);
    return Panel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(item.fullName.isNotEmpty ? item.fullName : item.username, style: textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
              const SizedBox(height: 2),
              Text(_rupiah(item.amount), style: textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w700, color: context.accentText)),
            ]),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(999)),
            child: Text(_statusLabel(), style: textTheme.labelSmall?.copyWith(color: color, fontWeight: FontWeight.w700)),
          ),
        ]),
        const SizedBox(height: 8),
        Text('Diajukan: ${DateFormatId.dayMonthYear(item.createdAt)}', style: textTheme.bodySmall?.copyWith(color: context.inkSecondary)),
        const SizedBox(height: 4),
        Text('Alasan: ${item.reason}', style: textTheme.bodyMedium),
        if (item.note.trim().isNotEmpty) ...[
          const SizedBox(height: 6),
          Text('Catatan admin: ${item.note}', style: textTheme.bodySmall?.copyWith(color: context.danger)),
        ],
        if (item.approvedAt != null) ...[
          const SizedBox(height: 6),
          Text(
            '${item.isApproved ? 'Disetujui' : 'Diproses'} oleh ${item.approvedByName ?? item.approvedBy ?? '-'} • ${DateFormatId.dayMonthYear(item.approvedAt!)}',
            style: textTheme.bodySmall?.copyWith(color: context.inkSecondary),
          ),
        ],
        const SizedBox(height: 6),
        Text('Potong gaji: ${item.installmentCount}x • setiap tanggal ${item.deductionDay}',
            style: textTheme.bodySmall?.copyWith(color: context.inkSecondary)),
        if (item.isApproved) ...[
          const SizedBox(height: 6),
          Text(
            'Sisa: ${unpaid.length}x / ${_rupiah(remainingAmount)}',
            style: textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w700, color: unpaid.isEmpty ? context.success : context.warning),
          ),
        ],
        if (item.isApproved && next != null) ...[
          const SizedBox(height: 8),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: context.warningSubtle, borderRadius: BorderRadius.circular(10)),
            child: Text(
              'Potong berikutnya: ${DateFormatId.dayMonthYear(next.dueDate)} • ${_rupiah(next.amount)} (ke-${next.no} dari ${item.installmentCount})',
              style: textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w700),
            ),
          ),
        ],
        if (item.isApproved && next == null) ...[
          const SizedBox(height: 8),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: context.success.withValues(alpha: 0.10), borderRadius: BorderRadius.circular(10)),
            child: Text('Semua cicilan sudah dipotong/lunas.', style: textTheme.bodySmall?.copyWith(color: context.success, fontWeight: FontWeight.w700)),
          ),
        ],
        const SizedBox(height: 10),
        Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            tilePadding: EdgeInsets.zero,
            childrenPadding: EdgeInsets.zero,
            title: Text('Skema potong gaji ($paidCount/${item.installmentCount} lunas)', style: textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
            children: [
              for (final ins in item.installments)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(children: [
                    if (isAdmin && onMarkPaid != null)
                      SizedBox(
                        width: 32,
                        child: Checkbox(
                          value: ins.isPaid,
                          onChanged: (v) => onMarkPaid!(ins, v == true),
                          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          visualDensity: VisualDensity.compact,
                        ),
                      ),
                    SizedBox(width: 44, child: Text('Ke-${ins.no}', style: textTheme.bodySmall)),
                    Expanded(child: Text(DateFormatId.dayMonthYear(ins.dueDate), style: textTheme.bodySmall)),
                    Text(_rupiah(ins.amount), style: textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600)),
                    if (ins.isPaid) ...[
                      const SizedBox(width: 6),
                      Icon(Icons.check_circle, size: 16, color: context.success),
                    ],
                  ]),
                ),
              const Divider(height: 16),
              Row(children: [
                const Expanded(child: Text('Total')),
                Text(_rupiah(item.amount), style: textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w700)),
              ]),
            ],
          ),
        ),
        if (isAdmin && item.isPending) ...[
          const SizedBox(height: 8),
          Row(children: [
            FilledButton(onPressed: onApprove, child: const Text('Setujui')),
            const SizedBox(width: 8),
            OutlinedButton(onPressed: onReject, child: const Text('Tolak')),
          ]),
        ],
        if (!isAdmin && item.isPending && onCancel != null) ...[
          const SizedBox(height: 8),
          OutlinedButton.icon(onPressed: onCancel, icon: const Icon(Icons.close), label: const Text('Batalkan Pengajuan')),
        ],
      ]),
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

  List<DateTime> _previewDates(int n) {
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

  List<int> _previewAmounts(int amount, int count) {
    if (amount <= 0 || count <= 0) return const [];
    final base = amount ~/ count;
    var rem = amount - (base * count);
    return List<int>.generate(count, (i) {
      final extra = rem > 0 ? 1 : 0;
      if (rem > 0) rem--;
      return base + extra;
    });
  }

  String? _validate() {
    final amount = _amountValue;
    final count = _countValue;
    final reason = _reason.text.trim();
    if (amount <= 0) return 'Nominal pinjaman wajib diisi.';
    if (amount < 50000) return 'Nominal pinjaman minimal Rp 50.000.';
    if (amount > 1000000) return 'Nominal pinjaman maksimal Rp 1.000.000.';
    if (count <= 0) return 'Jumlah kali potong wajib diisi.';
    if (count > 12) return 'Jumlah kali potong maksimal 12 kali.';
    if (reason.isEmpty) return 'Alasan peminjaman wajib diisi.';
    return null;
  }

  Future<void> _submit() async {
    final err = _validate();
    if (err != null) { setState(() => _error = err); return; }

    final amount = _amountValue;
    final count = _countValue;
    final reason = _reason.text.trim();
    final dates = _previewDates(count);
    final amounts = _previewAmounts(amount, count);

    // Konfirmasi sebelum kirim.
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Konfirmasi Pengajuan'),
        content: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text('Nominal: ${_rupiah(amount)}'),
            Text('Potong gaji: ${count}x (setiap tanggal 28)'),
            const SizedBox(height: 8),
            const Text('Skema potong:', style: TextStyle(fontWeight: FontWeight.w700)),
            for (var i = 0; i < dates.length; i++)
              Text('Ke-${i + 1}: ${DateFormatId.dayMonthYear(dates[i])} • ${_rupiah(amounts[i])}'),
            const SizedBox(height: 8),
            Text('Alasan: $reason'),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Kirim')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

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
    final dates = _previewDates(count);
    final amounts = _previewAmounts(amount, count);
    final showPreview = amount > 0 && count > 0;

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 16, 20, 20 + bottom),
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Ajukan Peminjaman', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 16),
          TextFormField(
            initialValue: user.fullName,
            readOnly: true,
            decoration: const InputDecoration(labelText: 'Nama karyawan (otomatis)', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _amount,
            keyboardType: TextInputType.number,
            inputFormatters: [_RupiahInputFormatter()],
            decoration: const InputDecoration(
              labelText: 'Nominal pinjaman',
              hintText: 'Contoh: 1.000.000',
              helperText: 'Minimal Rp 50.000 • Maksimal Rp 1.000.000',
              border: OutlineInputBorder(),
              prefixText: 'Rp ',
            ),
            onChanged: (_) => setState(() {}),
            enabled: !_saving,
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _count,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: const InputDecoration(
              labelText: 'Berapa kali potong gaji?',
              helperText: 'Maksimal 12x • Potong gaji setiap tanggal 28',
              border: OutlineInputBorder(),
            ),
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
          if (showPreview) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: context.surfaceMuted, borderRadius: BorderRadius.circular(10)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Skema otomatis', style: Theme.of(context).textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                for (var i = 0; i < dates.length && i < amounts.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Row(children: [
                      Expanded(child: Text('Ke-${i + 1} • ${DateFormatId.dayMonthYear(dates[i])}', style: Theme.of(context).textTheme.bodySmall)),
                      Text(_rupiah(amounts[i]), style: Theme.of(context).textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600)),
                    ]),
                  ),
                const Divider(height: 14),
                Row(children: [
                  const Expanded(child: Text('Total')),
                  Text(_rupiah(amount), style: Theme.of(context).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w700)),
                ]),
                if (amount < 50000)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text('Nominal minimal Rp 50.000.', style: TextStyle(color: context.danger, fontSize: 12)),
                  ),
                if (amount > 1000000)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text('Nominal maksimal Rp 1.000.000.', style: TextStyle(color: context.danger, fontSize: 12)),
                  ),
              ]),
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
        ]),
      ),
    );
  }
}


