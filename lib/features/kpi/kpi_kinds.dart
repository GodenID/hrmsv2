import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/theme_colors.dart';

/// Gaya visual & label untuk satu tipe indikator KPI.
class KpiKindStyle {
  const KpiKindStyle({
    required this.label,
    required this.description,
    required this.icon,
    required this.color,
    required this.background,
    required this.addLabel,
  });

  final String label;
  final String description;
  final IconData icon;
  final Color color;
  final Color background;
  final String addLabel;
}

KpiKindStyle kpiKindStyle(BuildContext context, String kind) {
  switch (kind) {
    case 'project':
      return KpiKindStyle(
        label: 'Closing Penjualan',
        description: 'Nama project + nominal PO',
        icon: Icons.trending_up_rounded,
        color: context.accentText,
        background: context.accentSubtle,
        addLabel: 'Tambah Closing',
      );
    case 'client':
      return KpiKindStyle(
        label: 'Client / Area Baru',
        description: 'Daftar nama client atau area baru',
        icon: Icons.groups_outlined,
        color: AppColors.annualLeaveInk,
        background: AppColors.annualLeaveFill,
        addLabel: 'Tambah Client',
      );
    case 'daily_task':
      return KpiKindStyle(
        label: 'Tugas Harian',
        description: 'Target & realisasi per hari',
        icon: Icons.checklist_rounded,
        color: AppColors.warning,
        background: AppColors.warningSubtle,
        addLabel: 'Tambah Tugas Harian',
      );
    case 'monthly_target':
      return KpiKindStyle(
        label: 'Target Bulanan',
        description: 'Admin set target, progress diisi berkala',
        icon: Icons.flag_outlined,
        color: AppColors.success,
        background: AppColors.successSubtle,
        addLabel: 'Tambah Progress',
      );
    case 'percent_admin':
      return KpiKindStyle(
        label: 'Persentase',
        description: 'Tingkat keuntungan, diisi admin',
        icon: Icons.percent_rounded,
        color: AppColors.permissionInk,
        background: AppColors.permissionFill,
        addLabel: 'Isi Persentase',
      );
    default:
      return KpiKindStyle(
        label: 'Catatan Bebas',
        description: 'Aktivitas lain di luar KPI utama',
        icon: Icons.sticky_note_2_outlined,
        color: AppColors.inkSecondary,
        background: AppColors.surfaceMuted,
        addLabel: 'Tambah Catatan',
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
