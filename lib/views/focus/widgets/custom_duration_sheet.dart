import 'dart:math' as math;

import 'package:flutter/material.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/layout_utils.dart';
import '../../../core/widgets/adaptive_bottom_sheet.dart';

/// 自定义专注时长弹窗：提供常用快捷档位、±5 分钟微调按钮与 1..240 分钟滑块。
class CustomDurationSheet extends StatefulWidget {
  static const int minMinutes = 1;
  static const int maxMinutes = 240;
  static const List<int> presets = [15, 30, 50, 90, 120, 180];

  final int initialMinutes;
  final ValueChanged<int> onConfirm;

  const CustomDurationSheet({
    super.key,
    required this.initialMinutes,
    required this.onConfirm,
  });

  static Future<void> show(
    BuildContext context, {
    required int initialMinutes,
    required ValueChanged<int> onConfirm,
  }) {
    return showAdaptiveBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (_) => CustomDurationSheet(
        initialMinutes: initialMinutes,
        onConfirm: onConfirm,
      ),
    );
  }

  @override
  State<CustomDurationSheet> createState() => _CustomDurationSheetState();
}

class _CustomDurationSheetState extends State<CustomDurationSheet> {
  late int _minutes;

  @override
  void initState() {
    super.initState();
    final raw = widget.initialMinutes > 0 ? widget.initialMinutes : 25;
    _minutes = raw.clamp(
      CustomDurationSheet.minMinutes,
      CustomDurationSheet.maxMinutes,
    );
  }

  void _step(int delta) {
    final next = (_minutes + delta).clamp(
      CustomDurationSheet.minMinutes,
      CustomDurationSheet.maxMinutes,
    );
    if (next != _minutes) {
      setState(() => _minutes = next);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primaryColor = isDark
        ? AppColors.primaryDark
        : AppColors.primaryLight;

    return AdaptiveSheetBody(
      child: Container(
        decoration: BoxDecoration(
          color: isDark ? AppColors.surfaceDark : AppColors.surfaceLight,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final maxHeight = constraints.maxHeight;
            final compact = maxHeight < 340;
            final bottomInset = compact
                ? 16.0
                : math.min(
                    adaptiveSheetBottomPadding(context),
                    maxHeight * 0.35,
                  );

            final content = Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.textSecondary.withValues(alpha: 0.3),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(height: 20),
                Text(
                  '自定义专注时长',
                  style: Theme.of(context).textTheme.titleLarge,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 20),
                _buildStepperRow(context, primaryColor),
                const SizedBox(height: 8),
                SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    activeTrackColor: primaryColor,
                    inactiveTrackColor: primaryColor.withValues(alpha: 0.18),
                    thumbColor: primaryColor,
                    overlayColor: primaryColor.withValues(alpha: 0.14),
                  ),
                  child: Slider(
                    value: _minutes.toDouble(),
                    min: CustomDurationSheet.minMinutes.toDouble(),
                    max: CustomDurationSheet.maxMinutes.toDouble(),
                    divisions:
                        CustomDurationSheet.maxMinutes -
                        CustomDurationSheet.minMinutes,
                    onChanged: (value) =>
                        setState(() => _minutes = value.round()),
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: CustomDurationSheet.presets.map((preset) {
                    final selected = _minutes == preset;
                    return GestureDetector(
                      onTap: () => setState(() => _minutes = preset),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: selected
                              ? primaryColor
                              : (isDark
                                        ? AppColors.dividerDark
                                        : AppColors.dividerLight)
                                    .withValues(alpha: 0.5),
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: Text(
                          '$preset分钟',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                            color: selected
                                ? Colors.white
                                : (isDark
                                      ? AppColors.textPrimaryDark
                                      : AppColors.textPrimary),
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ],
            );

            final confirmButton = _buildConfirmButton(primaryColor);

            if (compact) {
              return SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(24, 16, 24, bottomInset),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    content,
                    const SizedBox(height: 20),
                    confirmButton,
                  ],
                ),
              );
            }

            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(24, 16, 24, 20),
                    child: content,
                  ),
                ),
                Padding(
                  padding: EdgeInsets.fromLTRB(24, 0, 24, bottomInset),
                  child: confirmButton,
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildStepperRow(BuildContext context, Color primaryColor) {
    final canDecrement = _minutes > CustomDurationSheet.minMinutes;
    final canIncrement = _minutes < CustomDurationSheet.maxMinutes;

    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        _StepButton(
          label: '-5',
          enabled: canDecrement,
          color: primaryColor,
          onTap: () => _step(-5),
        ),
        const SizedBox(width: 24),
        Flexible(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(
                  '$_minutes',
                  style: Theme.of(context).textTheme.displayMedium?.copyWith(
                    fontWeight: FontWeight.w200,
                    fontSize: 52,
                  ),
                ),
                const SizedBox(width: 4),
                Text(
                  '分钟',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 24),
        _StepButton(
          label: '+5',
          enabled: canIncrement,
          color: primaryColor,
          onTap: () => _step(5),
        ),
      ],
    );
  }

  Widget _buildConfirmButton(Color primaryColor) {
    return SizedBox(
      width: double.infinity,
      child: ElevatedButton(
        onPressed: () {
          widget.onConfirm(_minutes);
          Navigator.pop(context);
        },
        style: ElevatedButton.styleFrom(
          backgroundColor: primaryColor,
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(vertical: 16),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
        child: const ClampedTextScale(
          child: Text(
            '确定',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
          ),
        ),
      ),
    );
  }
}

class _StepButton extends StatelessWidget {
  final String label;
  final bool enabled;
  final Color color;
  final VoidCallback onTap;

  const _StepButton({
    required this.label,
    required this.enabled,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: enabled ? onTap : null,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        width: 48,
        height: 48,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: enabled
              ? color.withValues(alpha: 0.12)
              : AppColors.dividerLight.withValues(alpha: 0.3),
          shape: BoxShape.circle,
        ),
        child: ClampedTextScale(
          maxScaleFactor: 1.2,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: enabled
                  ? color
                  : AppColors.textSecondary.withValues(alpha: 0.35),
            ),
          ),
        ),
      ),
    );
  }
}
