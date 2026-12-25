import 'package:flutter/material.dart';

import '../../core/app_scope.dart';
import '../../core/theme/theme_colors.dart';
import '../../core/utils/currency_format.dart';
import '../../core/utils/date_format_id.dart';
import '../../core/widgets/page_scaffold.dart';
import '../../core/widgets/panel.dart';
import '../../data/loan_repository.dart';

class PayslipPage extends StatefulWidget {
  const PayslipPage({super.key});

  @override
  State<PayslipPage> createState() => _PayslipPageState();
}

class _PayslipPageState extends State<PayslipPage> {
  final _passwordController = TextEditingController();
  bool _verifying = false;
  bool _verified = false;
  String? _error;
  bool _obscure = true;

  late int _selectedMonth;
  late int _selectedYear;

  List<LoanItem> _loans = const [];
  bool _loansLoaded = false;
  bool _loadingLoans = false;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _selectedMonth = now.month;
    _selectedYear = now.year;
  }

  @override
  void dispose() {
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _verify() async {
    final pw = _passwordController.text;
    if (pw.isEmpty) {
      setState(() => _error = 'Password wajib diisi.');
      return;
    }
    setState(() {
      _verifying = true;
      _error = null;
    });
    try {
      await AppScope.of(context).auth.verifyPassword(password: pw);
      if (!mounted) return;
      setState(() {
        _verified = true;
        _verifying = false;
      });
      _loadLoans();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _verifying = false;
        _error = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  Future<void> _loadLoans() async {
    if (_loadingLoans) return;
    setState(() => _loadingLoans = true);
    try {
      final deps = AppScope.of(context);
      final user = SessionScope.userOf(context);
      final loans = await deps.loans.fetchMine(user);
      if (!mounted) return;
      setState(() {
        _loans = loans;
        _loansLoaded = true;
        _loadingLoans = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingLoans = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return PageScaffold(
      title: 'Slip gaji',
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 200),
        child: _verified
            ? _buildSlip(context)
            : _buildGate(context),
      ),
    );
  }

  Widget _buildGate(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Panel(
      key: const ValueKey('gate'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                Icons.lock_outline,
                color: context.inkSecondary,
                size: 20,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Masukkan password untuk melihat slip gaji',
                  style: textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _passwordController,
            obscureText: _obscure,
            enabled: !_verifying,
            decoration: InputDecoration(
              labelText: 'Password',
              suffixIcon: IconButton(
                onPressed: () => setState(() => _obscure = !_obscure),
                icon: Icon(
                  _obscure
                      ? Icons.visibility_off_outlined
                      : Icons.visibility_outlined,
                ),
              ),
            ),
            onSubmitted: (_) => _verifying ? null : _verify(),
          ),
          if (_error != null) ...[
            const SizedBox(height: 10),
            Text(_error!, style: TextStyle(color: context.danger)),
          ],
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _verifying ? null : _verify,
            child: _verifying
                ? const SizedBox(
                    height: 18,
                    width: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('Lanjut'),
          ),
        ],
      ),
    );
  }

  Widget _buildSlip(BuildContext context) {
    final user = SessionScope.userOf(context);
    final textTheme = Theme.of(context).textTheme;
    final now = DateTime.now();
    final years = [for (int y = now.year; y >= now.year - 2; y--) y];
    final monthName = DateFormatId.monthName(_selectedMonth);
    final deductions = loanDeductionsForMonth(
      _loans,
      DateTime(_selectedYear, _selectedMonth),
    );
    final totalDeduction = deductions.fold<int>(
      0,
      (sum, d) => sum + d.installment.amount,
    );

    return Column(
      key: const ValueKey('slip'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Pilih periode',
                style: textTheme.titleMedium,
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<int>(
                      initialValue: _selectedMonth,
                      decoration: const InputDecoration(labelText: 'Bulan'),
                      items: [
                        for (int m = 1; m <= 12; m++)
                          DropdownMenuItem(
                            value: m,
                            child: Text(DateFormatId.monthName(m)),
                          ),
                      ],
                      onChanged: (v) {
                        if (v == null) return;
                        setState(() => _selectedMonth = v);
                      },
                    ),
                  ),
                  const SizedBox(width: 12),
                  SizedBox(
                    width: 120,
                    child: DropdownButtonFormField<int>(
                      initialValue: _selectedYear,
                      decoration: const InputDecoration(labelText: 'Tahun'),
                      items: [
                        for (final y in years)
                          DropdownMenuItem(value: y, child: Text('$y')),
                      ],
                      onChanged: (v) {
                        if (v == null) return;
                        setState(() => _selectedYear = v);
                      },
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.receipt_long_outlined,
                    color: context.inkSecondary,
                    size: 20,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Slip gaji — $monthName $_selectedYear',
                      style: textTheme.titleMedium,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              _InfoRow(label: 'Nama', value: user.fullName),
              _InfoRow(label: 'Username', value: '@${user.username}'),
              _InfoRow(label: 'Periode', value: '$monthName $_selectedYear'),
              const Divider(height: 24),
              Text(
                'Data slip gaji untuk periode ini belum tersedia.',
                style: textTheme.bodyMedium?.copyWith(
                  color: context.inkSecondary,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.account_balance_wallet_outlined,
                    color: context.inkSecondary,
                    size: 20,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Potongan pinjaman',
                      style: textTheme.titleMedium,
                    ),
                  ),
                  if (_loadingLoans)
                    const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              if (!_loansLoaded && _loadingLoans)
                Text(
                  'Memuat data pinjaman…',
                  style: textTheme.bodySmall,
                )
              else if (deductions.isEmpty)
                Text(
                  'Tidak ada potongan pinjaman bulan ini',
                  style: textTheme.bodyMedium?.copyWith(
                    color: context.inkSecondary,
                  ),
                )
              else ...[
                for (final d in deductions)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Pinjaman ${Rupiah.format(d.loan.amount)}',
                                style: textTheme.bodyMedium?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Cicilan ke-${d.installment.no} dari '
                                '${d.loan.installmentCount} · '
                                '${DateFormatId.dayMonthYear(d.installment.dueDate)}',
                                style: textTheme.bodySmall,
                              ),
                              if (d.loan.reason.trim().isNotEmpty)
                                Text(
                                  d.loan.reason.trim(),
                                  style: textTheme.bodySmall,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              const SizedBox(height: 2),
                              Text(
                                d.installment.isPaid
                                    ? 'Sudah dipotong'
                                    : 'Belum dipotong',
                                style: textTheme.bodySmall?.copyWith(
                                  color: d.installment.isPaid
                                      ? context.success
                                      : context.inkSecondary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        Text(
                          Rupiah.format(d.installment.amount),
                          style: textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                            fontFeatures: const [
                              FontFeature.tabularFigures(),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                const Divider(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Total potongan',
                        style: textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Text(
                      Rupiah.format(totalDeduction),
                      style: textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 90,
            child: Text(label, style: textTheme.bodySmall),
          ),
          Expanded(
            child: Text(
              value,
              style: textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
