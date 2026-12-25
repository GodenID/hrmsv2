import 'package:flutter/material.dart';

import '../../../core/app_scope.dart';
import '../../../core/theme/theme_colors.dart';
import '../../../core/widgets/panel.dart';
import '../../../data/auth_repository.dart';
import '../../kpi/job_desk_page.dart';

/// Kartu pintu masuk KPI bulanan di beranda.
class KpiComingSoonCard extends StatelessWidget {
  const KpiComingSoonCard({super.key});

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final isSuperAdmin =
        SessionScope.userOf(context).role == UserRole.superadmin;

    return Panel(
      padding: EdgeInsets.zero,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () {
            Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const JobDeskPage()),
            );
          },
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: context.surfaceMuted,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    Icons.insights_outlined,
                    color: context.inkSecondary,
                    size: 22,
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Tugas Harian & KPI',
                        style: textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        isSuperAdmin
                            ? 'Tetapkan indikator dan pantau KPI tim per bulan'
                            : 'Isi tugas harian dan lihat KPI bulanan Anda',
                        style: textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Icon(Icons.chevron_right_rounded, color: context.inkTertiary),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
