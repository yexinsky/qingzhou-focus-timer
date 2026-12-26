import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/constants/motivational_quotes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/layout_utils.dart';
import '../../../core/utils/time_formatter.dart';
import '../../../core/widgets/adaptive_bottom_sheet.dart';
import '../../../providers/college_preference_provider.dart';
import '../../../providers/stats_provider.dart';

enum ShareCardPeriod { today, week }

/// 精美学习日签 / 周报分享卡片弹窗。
class StudyShareCardSheet extends ConsumerStatefulWidget {
  final ShareCardPeriod initialPeriod;

  const StudyShareCardSheet({
    super.key,
    this.initialPeriod = ShareCardPeriod.today,
  });

  static Future<void> show(
    BuildContext context, {
    ShareCardPeriod initialPeriod = ShareCardPeriod.today,
  }) {
    return showAdaptiveBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => StudyShareCardSheet(initialPeriod: initialPeriod),
    );
  }

  @override
  ConsumerState<StudyShareCardSheet> createState() =>
      _StudyShareCardSheetState();
}

class _StudyShareCardSheetState extends ConsumerState<StudyShareCardSheet> {
  final GlobalKey _boundaryKey = GlobalKey();
  late ShareCardPeriod _period;
  late String _quote;
  bool _exporting = false;

  @override
  void initState() {
    super.initState();
    _period = widget.initialPeriod;
    _quote = MotivationalQuotes.pick();
  }

  Future<void> _shareCard() async {
    if (_exporting) return;
    setState(() => _exporting = true);
    try {
      final boundary =
          _boundaryKey.currentContext?.findRenderObject()
              as RenderRepaintBoundary?;
      if (boundary == null) {
        throw StateError('无法找到分享卡片渲染节点');
      }
      final image = await boundary.toImage(pixelRatio: 3.0);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      if (byteData == null) {
        throw StateError('无法编码分享卡片图像');
      }
      final bytes = byteData.buffer.asUint8List();
      final tempDir = await getTemporaryDirectory();
      final file = File(
        '${tempDir.path}${Platform.pathSeparator}qingzhou_study_card_${DateTime.now().millisecondsSinceEpoch}.png',
      );
      await file.writeAsBytes(bytes, flush: true);
      await Share.shareXFiles([XFile(file.path)], text: '轻舟学习打卡');
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('分享卡片生成失败，请稍后重试')));
      }
    } finally {
      if (mounted) {
        setState(() => _exporting = false);
      }
    }
  }

  String _dateLabel() {
    final now = DateTime.now();
    if (_period == ShareCardPeriod.today) {
      return '${now.year}年${now.month}月${now.day}日';
    }
    final today = DateTime(now.year, now.month, now.day);
    final monday = today.subtract(Duration(days: today.weekday - 1));
    final sunday = monday.add(const Duration(days: 6));
    return '${monday.month}月${monday.day}日 - ${sunday.month}月${sunday.day}日';
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primary = isDark ? AppColors.primaryDark : AppColors.primaryLight;
    final stats = ref.watch(statsProvider);
    final streak = ref.watch(studyStreakProvider);
    final collegePref = ref.watch(collegePreferenceProvider);
    final countdown = ref.watch(examCountdownProvider);

    final today = stats.getTodayStats();
    final week = stats.getWeeklySummary();

    final int totalMinutes;
    final int completedSessions;
    final Map<String, int> subjectMinutes = {};

    if (_period == ShareCardPeriod.today) {
      totalMinutes = today.totalMinutes;
      completedSessions = today.completedPomodoros;
      subjectMinutes.addAll(today.subjectMinutes);
    } else {
      totalMinutes = week.totalMinutes;
      completedSessions = week.totalPomodoros;
      for (final day in week.days) {
        for (final entry in day.subjectMinutes.entries) {
          subjectMinutes.update(
            entry.key,
            (v) => v + entry.value,
            ifAbsent: () => entry.value,
          );
        }
      }
    }

    final sortedSubjects =
        subjectMinutes.entries.where((e) => e.value > 0).toList()
          ..sort((a, b) => b.value.compareTo(a.value));

    return AdaptiveSheetBody(
      child: Container(
        decoration: BoxDecoration(
          color: isDark ? AppColors.surfaceDark : AppColors.surfaceLight,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        padding: EdgeInsets.fromLTRB(
          20,
          16,
          20,
          adaptiveSheetBottomPadding(context),
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 16),
                  decoration: BoxDecoration(
                    color: AppColors.textSecondary.withValues(alpha: 0.3),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              _buildPeriodToggle(context, primary, isDark),
              const SizedBox(height: 16),
              RepaintBoundary(
                key: _boundaryKey,
                child: _buildShareCard(
                  context: context,
                  isDark: isDark,
                  primary: primary,
                  totalMinutes: totalMinutes,
                  completedSessions: completedSessions,
                  currentStreak: streak.currentStreak,
                  sortedSubjects: sortedSubjects,
                  targetCollege: collegePref.target,
                  countdownDays: countdown?.daysRemaining,
                ),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: primary,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
                onPressed: _exporting ? null : _shareCard,
                icon: _exporting
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.ios_share_rounded, size: 18),
                label: ClampedTextScale(
                  child: Text(_exporting ? '正在生成...' : '保存并分享'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPeriodToggle(BuildContext context, Color primary, bool isDark) {
    final trackColor = isDark
        ? AppColors.cardDark
        : AppColors.dividerLight.withValues(alpha: 0.55);
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: trackColor,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          for (final entry in const [
            (ShareCardPeriod.today, '今日日签'),
            (ShareCardPeriod.week, '本周周报'),
          ])
            Expanded(
              child: GestureDetector(
                onTap: () => setState(() => _period = entry.$1),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  padding: const EdgeInsets.symmetric(
                    vertical: 8,
                    horizontal: 8,
                  ),
                  decoration: BoxDecoration(
                    color: _period == entry.$1
                        ? (isDark ? AppColors.surfaceDark : Colors.white)
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      entry.$2,
                      maxLines: 1,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        fontWeight: _period == entry.$1
                            ? FontWeight.w600
                            : FontWeight.w400,
                        color: _period == entry.$1
                            ? primary
                            : AppColors.textSecondary,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildShareCard({
    required BuildContext context,
    required bool isDark,
    required Color primary,
    required int totalMinutes,
    required int completedSessions,
    required int currentStreak,
    required List<MapEntry<String, int>> sortedSubjects,
    required String? targetCollege,
    required int? countdownDays,
  }) {
    final cardBg = isDark ? const Color(0xFF1A2020) : const Color(0xFFF7F5F0);
    final innerSurface = isDark
        ? const Color(0xFF232B2B)
        : Colors.white.withValues(alpha: 0.85);
    final headerTitle = _period == ShareCardPeriod.today
        ? '轻舟 · 学习日签'
        : '轻舟 · 本周学习周报';
    final hasTargetBadge =
        targetCollege != null &&
        targetCollege.trim().isNotEmpty &&
        countdownDays != null;
    final badgeText = hasTargetBadge
        ? (countdownDays >= 0
              ? '$targetCollege · 距考研 $countdownDays 天'
              : targetCollege)
        : null;
    final subjectTotal = sortedSubjects.fold<int>(0, (sum, e) => sum + e.value);

    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: primary.withValues(alpha: 0.18)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      headerTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: primary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _dateLabel(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.sailing_outlined,
                size: 22,
                color: primary.withValues(alpha: 0.7),
              ),
            ],
          ),
          if (badgeText != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: primary.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                badgeText,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: primary,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
          const SizedBox(height: 18),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: innerSurface,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _period == ShareCardPeriod.today ? '今日专注时长' : '本周累计专注',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 6),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    TimeFormatter.formatMinutes(totalMinutes),
                    maxLines: 1,
                    style: Theme.of(context).textTheme.displaySmall?.copyWith(
                      fontWeight: FontWeight.w300,
                      color: isDark
                          ? AppColors.textPrimaryDark
                          : AppColors.textPrimary,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: _CardMiniMetric(
                        label: '完成专注',
                        value: '$completedSessions 段',
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _CardMiniMetric(
                        label: '当前连续',
                        value: '$currentStreak 天',
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          if (sortedSubjects.isNotEmpty) ...[
            Text(
              '学科投入',
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: AppColors.textSecondary),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: sortedSubjects.map((entry) {
                final color = AppColors.getSubjectColor(entry.key);
                final pct = subjectTotal > 0
                    ? (entry.value / subjectTotal * 100).round()
                    : 0;
                return Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          color: color,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          '${entry.key} ${TimeFormatter.formatMinutes(entry.value)} · $pct%',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(
                                color: isDark
                                    ? AppColors.textPrimaryDark
                                    : AppColors.textPrimary,
                              ),
                        ),
                      ),
                    ],
                  ),
                );
              }).toList(),
            ),
          ] else
            Text(
              '静待第一段专注时光',
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: AppColors.textSecondary),
            ),
          const SizedBox(height: 16),
          Divider(
            height: 1,
            color: (isDark ? AppColors.dividerDark : AppColors.dividerLight)
                .withValues(alpha: 0.7),
          ),
          const SizedBox(height: 12),
          Text(
            '“$_quote”',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: AppColors.textSecondary,
              fontStyle: FontStyle.italic,
            ),
          ),
        ],
      ),
    );
  }
}

class _CardMiniMetric extends StatelessWidget {
  final String label;
  final String value;

  const _CardMiniMetric({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(
            context,
          ).textTheme.bodySmall?.copyWith(color: AppColors.textSecondary),
        ),
        const SizedBox(height: 2),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: AlignmentDirectional.centerStart,
          child: Text(
            value,
            maxLines: 1,
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w500),
          ),
        ),
      ],
    );
  }
}
