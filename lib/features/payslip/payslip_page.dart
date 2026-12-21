import 'package:flutter/material.dart';

import '../../core/app_scope.dart';
import '../../core/theme/theme_colors.dart';
import '../../core/utils/date_format_id.dart';
import '../../core/widgets/page_scaffold.dart';
import '../../core/widgets/panel.dart';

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
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _verifying = false;
        _error = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return PageScaffold(
      title: 'Slip Gaji',
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 200),
        child: _verified ? _buildSlip(context) : _buildGate(context),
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
              Icon(Icons.lock_outline, color: context.accentText),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Masukkan password untuk melihat slip gaji.',
                  style: textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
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
              border: const OutlineInputBorder(),
              suffixIcon: IconButton(
                onPressed: () => setState(() => _obscure = !_obscure),
                icon: Icon(_obscure ? Icons.visibility_off_outlined : Icons.visibility_outlined),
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
                ? const SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2))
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

    return Column(
      key: const ValueKey('slip'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Pilih Periode', style: textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<int>(
                      value: _selectedMonth,
                      decoration: const InputDecoration(labelText: 'Bulan', border: OutlineInputBorder()),
                      items: [
                        for (int m = 1; m <= 12; m++)
                          DropdownMenuItem(value: m, child: Text(DateFormatId.monthName(m))),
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
                      value: _selectedYear,
                      decoration: const InputDecoration(labelText: 'Tahun', border: OutlineInputBorder()),
                      items: [
                        for (final y in years) DropdownMenuItem(value: y, child: Text('$y')),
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
                  Icon(Icons.receipt_long_outlined, color: context.accentText),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Slip Gaji — $monthName $_selectedYear',
                      style: textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              _InfoRow(label: 'Nama', value: user.fullName),
              _InfoRow(label: 'Username', value: '@${user.username}'),
              _InfoRow(label: 'Periode', value: '$monthName $_selectedYear'),
              const Divider(height: 24),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: context.surfaceMuted,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  'Data slip gaji untuk periode ini belum tersedia.',
                  style: textTheme.bodyMedium?.copyWith(color: context.inkSecondary),
                ),
              ),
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
            child: Text(label, style: textTheme.bodySmall?.copyWith(color: context.inkSecondary)),
          ),
          Expanded(
            child: Text(value, style: textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
  }
}
