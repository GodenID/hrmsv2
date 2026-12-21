import 'package:flutter/material.dart';

import '../../../core/app_scope.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/theme_colors.dart';
import '../../../core/widgets/panel.dart';
import '../../../data/auth_repository.dart';
import '../../kpi/job_desk_page.dart';

/// Kartu KPI / Job Desk di beranda.
class KpiComingSoonCard extends StatelessWidget {
  const KpiComingSoonCard({super.key});

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final isSuperAdmin = SessionScope.userOf(context).role == UserRole.superadmin;

    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.96, end: 1),
      duration: const Duration(milliseconds: 500),
      curve: Curves.easeOutCubic,
      builder: (context, scale, child) => Transform.scale(scale: scale, child: child),
      child: Panel(
        padding: EdgeInsets.zero,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(AppRadius.control),
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const JobDeskPage()),
              );
            },
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(AppRadius.control),
                gradient: LinearGradient(
                  colors: [
                    context.accentSubtle,
                    context.surfaceMuted,
                  ],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Row(
                  children: [
                    Container(
                      width: 52,
                      height: 52,
                      decoration: BoxDecoration(
                        color: context.accentText,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.insights_outlined,
                        color: context.surface,
                        size: 26,
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'KPI Bulanan',
                            style: textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            isSuperAdmin
                                ? 'Tetapkan indikator dan pantau KPI tim per bulan.'
                                : 'Isi KPI bulanan Anda (closing, client, aktivitas).',
                            style: textTheme.bodySmall?.copyWith(
                              color: context.inkSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Icon(Icons.chevron_right, color: context.inkTertiary),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
