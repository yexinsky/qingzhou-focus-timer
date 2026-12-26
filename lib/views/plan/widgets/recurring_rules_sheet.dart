import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/layout_utils.dart';
import '../../../core/widgets/adaptive_bottom_sheet.dart';
import '../../../data/models/recurring_task_rule.dart';
import '../../../providers/recurring_task_provider.dart';

class RecurringRulesSheet extends ConsumerWidget {
  const RecurringRulesSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rules = ref.watch(recurringTaskRulesProvider);
    final dark = Theme.of(context).brightness == Brightness.dark;
    return AdaptiveSheetBody(
      child: Container(
        decoration: BoxDecoration(
          color: dark ? AppColors.surfaceDark : AppColors.surfaceLight,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        padding: EdgeInsets.fromLTRB(
          20,
          16,
          20,
          adaptiveSheetBottomPadding(context),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: ClampedTextScale(
                    child: Text(
                      '重复任务',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close_rounded, size: 20),
                  tooltip: '关闭',
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (rules.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 32),
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.repeat_rounded,
                        size: 40,
                        color: AppColors.textSecondary.withValues(alpha: 0.35),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        '暂无重复任务，在添加任务时可设置重复频率',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),
              )
            else
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: rules.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, index) => _RuleTile(
                    rule: rules[index],
                    dark: dark,
                    onToggle: () => ref
                        .read(recurringTaskRulesProvider.notifier)
                        .toggleRule(rules[index].id),
                    onDelete: () => ref
                        .read(recurringTaskRulesProvider.notifier)
                        .deleteRule(rules[index].id),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _RuleTile extends StatelessWidget {
  final RecurringTaskRule rule;
  final bool dark;
  final VoidCallback onToggle;
  final VoidCallback onDelete;

  const _RuleTile({
    required this.rule,
    required this.dark,
    required this.onToggle,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final subjectColor = AppColors.getSubjectColor(rule.subject);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: dark ? AppColors.cardDark : AppColors.cardLight,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(
              color: subjectColor,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  rule.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: rule.enabled ? null : AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 2),
                Wrap(
                  spacing: 8,
                  runSpacing: 2,
                  children: [
                    Text(
                      rule.subject,
                      style: TextStyle(color: subjectColor, fontSize: 12),
                    ),
                    Text(
                      rule.frequencyLabel,
                      style: const TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          CupertinoSwitch(
            value: rule.enabled,
            activeTrackColor: dark
                ? AppColors.primaryDark
                : AppColors.primaryLight,
            onChanged: (_) => onToggle(),
          ),
          IconButton(
            onPressed: onDelete,
            tooltip: '删除规则',
            icon: Icon(
              Icons.delete_outline,
              size: 20,
              color: AppColors.textSecondary.withValues(alpha: 0.8),
            ),
          ),
        ],
      ),
    );
  }
}
