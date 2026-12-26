import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../data/models/daily_stats.dart';

/// 格式化单日最高专注分钟数（如 `0m`、`45m`、`2h`、`2h 30m`）。
String formatBestDayMinutes(int totalMinutes) {
  if (totalMinutes <= 0) return '0m';
  if (totalMinutes < 60) return '${totalMinutes}m';
  final hours = totalMinutes ~/ 60;
  final minutes = totalMinutes % 60;
  if (minutes == 0) return '${hours}h';
  return '${hours}h ${minutes}m';
}

/// 连续学习天数与个人最佳纪录卡片。
class StreakCard extends StatelessWidget {
  final StudyStreak streak;

  const StreakCard({super.key, required this.streak});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primary = isDark ? AppColors.primaryDark : AppColors.primaryLight;
    final dividerColor =
        (isDark ? AppColors.dividerDark : AppColors.dividerLight).withValues(
          alpha: 0.7,
        );

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      decoration: BoxDecoration(
        color: isDark ? AppColors.cardDark : AppColors.cardLight,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: IntrinsicHeight(
        child: Row(
          children: [
            Expanded(
              child: _StreakMetric(
                icon: Icons.local_fire_department_outlined,
                iconColor: streak.currentStreak > 0
                    ? primary
                    : AppColors.textSecondary,
                value: '${streak.currentStreak} 天',
                label: '当前连续',
              ),
            ),
            VerticalDivider(width: 16, thickness: 1, color: dividerColor),
            Expanded(
              child: _StreakMetric(
                icon: Icons.emoji_events_outlined,
                iconColor: AppColors.subjectMath,
                value: '${streak.longestStreak} 天',
                label: '最长连续',
              ),
            ),
            VerticalDivider(width: 16, thickness: 1, color: dividerColor),
            Expanded(
              child: _StreakMetric(
                icon: Icons.workspace_premium_outlined,
                iconColor: AppColors.subjectEnglish,
                value: formatBestDayMinutes(streak.bestDayMinutes),
                label: '单日最高',
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StreakMetric extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String value;
  final String label;

  const _StreakMetric({
    required this.icon,
    required this.iconColor,
    required this.value,
    required this.label,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 18, color: iconColor.withValues(alpha: 0.8)),
        const SizedBox(height: 6),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            value,
            maxLines: 1,
            softWrap: false,
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w500),
          ),
        ),
        const SizedBox(height: 2),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            label,
            maxLines: 1,
            softWrap: false,
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: AppColors.textSecondary),
          ),
        ),
      ],
    );
  }
}
