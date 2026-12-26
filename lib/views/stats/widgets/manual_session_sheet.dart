import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/utils/layout_utils.dart';
import '../../../core/widgets/adaptive_bottom_sheet.dart';
import '../../../data/models/focus_session.dart';
import '../../../providers/stats_provider.dart';
import '../../../providers/subject_provider.dart';
import '../../../providers/timer_provider.dart';

/// 离线专注手动补录底部弹窗。
class ManualSessionSheet extends ConsumerStatefulWidget {
  final DateTime? initialDate;

  const ManualSessionSheet({super.key, this.initialDate});

  static Future<void> show(BuildContext context, {DateTime? initialDate}) {
    return showAdaptiveBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => ManualSessionSheet(initialDate: initialDate),
    );
  }

  @override
  ConsumerState<ManualSessionSheet> createState() => _ManualSessionSheetState();
}

class _ManualSessionSheetState extends ConsumerState<ManualSessionSheet> {
  static const List<int> _presetMinutes = [15, 30, 45, 60, 90, 120];
  static const int _minMinutes = 1;
  static const int _maxMinutes = 600;

  late DateTime _selectedDate;
  late String _subject;
  int _minutes = 30;
  final TextEditingController _titleController = TextEditingController();
  final TextEditingController _noteController = TextEditingController();

  DateTime get _today {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day);
  }

  DateTime get _yesterday => _today.subtract(const Duration(days: 1));

  DateTime get _twoDaysAgo => _today.subtract(const Duration(days: 2));

  @override
  void initState() {
    super.initState();
    final base = widget.initialDate ?? DateTime.now();
    _selectedDate = DateTime(base.year, base.month, base.day);
    final subjects = ref.read(subjectsProvider).map((s) => s.name).toList();
    final fallback = subjects.isNotEmpty ? subjects.first : '其他';
    _subject = subjects.contains('其他') ? '其他' : fallback;
  }

  @override
  void dispose() {
    _titleController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  bool _isSameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  bool get _isCustomDate =>
      !_isSameDay(_selectedDate, _today) &&
      !_isSameDay(_selectedDate, _yesterday) &&
      !_isSameDay(_selectedDate, _twoDaysAgo);

  String _dateKeyFor(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate.isAfter(_today) ? _today : _selectedDate,
      firstDate: DateTime(2020),
      lastDate: _today,
    );
    if (picked != null && mounted) {
      setState(() {
        _selectedDate = DateTime(picked.year, picked.month, picked.day);
      });
    }
  }

  void _adjustMinutes(int delta) {
    setState(() {
      _minutes = (_minutes + delta).clamp(_minMinutes, _maxMinutes);
    });
  }

  Future<void> _save() async {
    final now = DateTime.now();
    final sessionStartMillis = _isSameDay(_selectedDate, _today)
        ? now.millisecondsSinceEpoch
        : DateTime(
            _selectedDate.year,
            _selectedDate.month,
            _selectedDate.day,
            12,
          ).millisecondsSinceEpoch;
    final title = _titleController.text.trim();
    final note = _noteController.text.trim();
    final session = FocusSession(
      id: const Uuid().v4(),
      taskTitle: title.isEmpty ? null : title,
      subject: _subject,
      startTime: sessionStartMillis,
      duration: _minutes * 60,
      type: 'focus',
      dateKey: _dateKeyFor(_selectedDate),
      timerMode: 'manual',
      note: note,
    );
    final messenger = ScaffoldMessenger.maybeOf(context);
    await ref.read(taskRepositoryProvider).addSession(session);
    ref.read(statsRefreshProvider.notifier).state++;
    if (!mounted) return;
    Navigator.of(context).pop();
    messenger?.showSnackBar(SnackBar(content: Text('已补录 $_minutes 分钟专注记录')));
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primary = isDark ? AppColors.primaryDark : AppColors.primaryLight;
    final subjects = ref.watch(subjectsProvider);

    return AdaptiveSheetBody(
      child: Container(
        decoration: BoxDecoration(
          color: isDark ? AppColors.surfaceDark : AppColors.surfaceLight,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        padding: EdgeInsets.fromLTRB(
          24,
          16,
          24,
          adaptiveSheetBottomPadding(context),
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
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
              Text('手动补录', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 4),
              Text(
                '补记纸质书、图书馆或离线专注时光',
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(color: AppColors.textSecondary),
              ),
              const SizedBox(height: 16),
              ClampedTextScale(
                child: Text(
                  '日期',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ChoiceChip(
                    label: const Text('今天'),
                    selected: _isSameDay(_selectedDate, _today),
                    selectedColor: primary.withValues(alpha: 0.2),
                    onSelected: (_) => setState(() => _selectedDate = _today),
                  ),
                  ChoiceChip(
                    label: const Text('昨天'),
                    selected: _isSameDay(_selectedDate, _yesterday),
                    selectedColor: primary.withValues(alpha: 0.2),
                    onSelected: (_) =>
                        setState(() => _selectedDate = _yesterday),
                  ),
                  ChoiceChip(
                    label: const Text('前天'),
                    selected: _isSameDay(_selectedDate, _twoDaysAgo),
                    selectedColor: primary.withValues(alpha: 0.2),
                    onSelected: (_) =>
                        setState(() => _selectedDate = _twoDaysAgo),
                  ),
                  ChoiceChip(
                    label: Text(
                      _isCustomDate
                          ? '${_selectedDate.month}月${_selectedDate.day}日'
                          : '选择日期',
                    ),
                    selected: _isCustomDate,
                    selectedColor: primary.withValues(alpha: 0.2),
                    onSelected: (_) => _pickDate(),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              ClampedTextScale(
                child: Text(
                  '学科',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: subjects
                    .map(
                      (s) => ChoiceChip(
                        label: Text(s.name),
                        selected: _subject == s.name,
                        selectedColor: s.color.withValues(alpha: 0.28),
                        onSelected: (_) => setState(() => _subject = s.name),
                      ),
                    )
                    .toList(),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Flexible(
                    child: ClampedTextScale(
                      child: Text(
                        '专注时长',
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    tooltip: '减少 5 分钟',
                    onPressed: _minutes > _minMinutes
                        ? () => _adjustMinutes(-5)
                        : null,
                    icon: const Icon(Icons.remove_circle_outline),
                  ),
                  ClampedTextScale(
                    child: Text(
                      '$_minutes 分钟',
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: '增加 5 分钟',
                    onPressed: _minutes < _maxMinutes
                        ? () => _adjustMinutes(5)
                        : null,
                    icon: const Icon(Icons.add_circle_outline),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: _presetMinutes
                    .map(
                      (m) => ChoiceChip(
                        label: Text('$m分钟'),
                        selected: _minutes == m,
                        selectedColor: primary.withValues(alpha: 0.2),
                        onSelected: (_) => setState(() => _minutes = m),
                      ),
                    )
                    .toList(),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _titleController,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  labelText: '学习内容（可选）',
                  hintText: '例如：高数真题练习',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _noteController,
                minLines: 2,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: '复盘短记（可选）',
                  hintText: '记录收获、易错点或下次计划',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: primary,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  onPressed: _save,
                  child: const ClampedTextScale(child: Text('保存记录')),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
