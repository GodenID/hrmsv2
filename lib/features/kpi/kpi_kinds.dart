import 'package:flutter/material.dart';

/// Label & ikon untuk satu tipe indikator KPI.
class KpiKindStyle {
  const KpiKindStyle({
    required this.label,
    required this.description,
    required this.icon,
    required this.addLabel,
  });

  final String label;
  final String description;
  final IconData icon;
  final String addLabel;
}

KpiKindStyle kpiKindStyle(BuildContext context, String kind) {
  switch (kind) {
    case 'project':
      return const KpiKindStyle(
        label: 'Closing penjualan',
        description: 'Nama project + nominal PO',
        icon: Icons.trending_up_rounded,
        addLabel: 'Tambah closing',
      );
    case 'client':
      return const KpiKindStyle(
        label: 'Client / area baru',
        description: 'Daftar nama client atau area baru',
        icon: Icons.groups_outlined,
        addLabel: 'Tambah client',
      );
    case 'daily_task':
      return const KpiKindStyle(
        label: 'Tugas harian',
        description: 'Target & realisasi per hari',
        icon: Icons.checklist_rounded,
        addLabel: 'Tambah tugas harian',
      );
    case 'monthly_target':
      return const KpiKindStyle(
        label: 'Target bulanan',
        description: 'Admin set target, progress diisi berkala',
        icon: Icons.flag_outlined,
        addLabel: 'Tambah progress',
      );
    case 'percent_admin':
      return const KpiKindStyle(
        label: 'Persentase',
        description: 'Tingkat keuntungan, diisi admin',
        icon: Icons.percent_rounded,
        addLabel: 'Isi persentase',
      );
    default:
      return const KpiKindStyle(
        label: 'Catatan bebas',
        description: 'Aktivitas lain di luar KPI utama',
        icon: Icons.sticky_note_2_outlined,
        addLabel: 'Tambah catatan',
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
