/// Format angka & rupiah untuk KPI (dipakai halaman KPI dan laporan Excel).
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

/// Persentase format Indonesia: 18.5 -> "18,5%", 100 -> "100%".
String formatPercent(double v) {
  if (v % 1 == 0) return '${v.round()}%';
  final s = v.toStringAsFixed(2).replaceAll('.', ',');
  return '${s.replaceFirst(RegExp(r',?0+$'), '')}%';
}
