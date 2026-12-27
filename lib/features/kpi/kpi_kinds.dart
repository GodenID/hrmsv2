import 'package:flutter/material.dart';

import '../../core/widgets/panel.dart';

/// Label, ikon, dan penjelasan untuk satu tipe indikator KPI.
class KpiKindStyle {
  const KpiKindStyle({
    required this.label,
    required this.description,
    required this.icon,
    required this.addLabel,
    this.badge = '',
    this.badgeTone = ChipTone.neutral,
    this.example = '',
  });

  final String label;
  final String description;
  final IconData icon;
  final String addLabel;

  /// Penanda singkat di kartu indikator (mis. "HARIAN" / "BULANAN · Rp").
  final String badge;
  final ChipTone badgeTone;

  /// Contoh konkret yang ditampilkan di dialog tambah indikator/template.
  final String example;
}

/// Label pendek tipe indikator (tanpa BuildContext; untuk laporan).
String kpiKindLabel(String kind) {
  switch (kind) {
    case 'project':
      return 'Closing penjualan';
    case 'client':
      return 'Client / area baru';
    case 'daily_task':
      return 'Tugas harian';
    case 'monthly_target':
      return 'Target bulanan (Rp)';
    case 'percent_admin':
      return 'Persentase';
    default:
      return 'Catatan bebas';
  }
}

KpiKindStyle kpiKindStyle(BuildContext context, String kind) {
  switch (kind) {
    case 'project':
      return const KpiKindStyle(
        label: 'Closing penjualan',
        description:
            'Nama project + nominal PO (Rp), dijumlah per bulan.',
        icon: Icons.trending_up_rounded,
        addLabel: 'Tambah closing',
        badge: 'BULANAN',
        badgeTone: ChipTone.warning,
        example: 'Cocok untuk Sales. Mis. closing project Rp 180.000.000.',
      );
    case 'client':
      return const KpiKindStyle(
        label: 'Client / area baru',
        description:
            'Daftar client atau area baru, dihitung per bulan.',
        icon: Icons.groups_outlined,
        addLabel: 'Tambah client',
        badge: 'BULANAN',
        badgeTone: ChipTone.warning,
        example: 'Cocok untuk Sales. Mis. 2 client / area baru per bulan.',
      );
    case 'daily_task':
      return const KpiKindStyle(
        label: 'Tugas harian',
        description:
            'Output harian berupa jumlah — diisi tiap hari, otomatis '
            'dijumlah jadi total bulanan. Cocok untuk Finance, Admin, '
            'Produksi, dan divisi lain.',
        icon: Icons.checklist_rounded,
        addLabel: 'Tambah tugas harian',
        badge: 'HARIAN',
        badgeTone: ChipTone.accent,
        example: 'Mis. Buat invoice 13/hari, follow up 5/hari.',
      );
    case 'monthly_target':
      return const KpiKindStyle(
        label: 'Target bulanan (Rp)',
        description:
            'Target nominal Rupiah sebulan — admin set target, progress '
            'ditambah kapan saja dalam bulan. Cocok untuk Sales / '
            'Manajemen.',
        icon: Icons.flag_outlined,
        addLabel: 'Tambah progress (Rp)',
        badge: 'BULANAN · Rp',
        badgeTone: ChipTone.warning,
        example: 'Mis. Target omset Rp 100.000.000/bulan.',
      );
    case 'percent_admin':
      return const KpiKindStyle(
        label: 'Persentase',
        description:
            'Tingkat keuntungan (persen), diisi admin.',
        icon: Icons.percent_rounded,
        addLabel: 'Isi persentase',
        badge: 'BULANAN',
        badgeTone: ChipTone.neutral,
        example: 'Mis. Tingkat keuntungan 25%.',
      );
    default:
      return const KpiKindStyle(
        label: 'Catatan bebas',
        description:
            'Aktivitas lain di luar KPI utama.',
        icon: Icons.sticky_note_2_outlined,
        addLabel: 'Tambah catatan',
        badge: 'CATATAN',
        badgeTone: ChipTone.neutral,
        example: 'Mis. Catatan rapat mingguan.',
      );
  }
}

/// Semua tipe indikator yang bisa dipilih admin.
const List<String> kpiKinds = [
  'project',
  'client',
  'daily_task',
  'monthly_target',
  'percent_admin',
  'note',
];
