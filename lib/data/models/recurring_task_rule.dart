/// 重复任务规则：按频率自动为目标日期生成每日固定打卡任务。
class RecurringTaskRule {
  static const String frequencyDaily = 'daily';
  static const String frequencyWeekdays = 'weekdays';
  static const String frequencyWeekly = 'weekly';

  static const List<String> weekdayShortLabels = [
    '一',
    '二',
    '三',
    '四',
    '五',
    '六',
    '日',
  ];

  final String id;
  final String title;
  final String subject;
  final int priority;
  final String note;
  final int estimatedPomodoros;

  /// 'daily' | 'weekdays' | 'weekly'
  final String frequency;

  /// 当 frequency == 'weekly' 时生效，1=周一 .. 7=周日
  final List<int> weekdays;

  /// 规则生效起始日（yyyy-MM-dd），早于该日期不生成实例
  final String startDateKey;

  final bool enabled;

  /// 用户手动删除某一天实例时记入此处，避免同日重复生成
  final List<String> skippedDateKeys;

  const RecurringTaskRule({
    required this.id,
    required this.title,
    required this.subject,
    this.priority = 1,
    this.note = '',
    this.estimatedPomodoros = 1,
    this.frequency = frequencyDaily,
    this.weekdays = const [1, 2, 3, 4, 5],
    required this.startDateKey,
    this.enabled = true,
    this.skippedDateKeys = const [],
  });

  bool matchesDate(DateTime date) {
    if (!enabled) return false;
    final key = _dateKey(date);
    if (key.compareTo(startDateKey) < 0) return false;
    if (skippedDateKeys.contains(key)) return false;
    return switch (frequency) {
      frequencyDaily => true,
      frequencyWeekdays => date.weekday >= 1 && date.weekday <= 5,
      frequencyWeekly => weekdays.contains(date.weekday),
      _ => false,
    };
  }

  String get frequencyLabel {
    switch (frequency) {
      case frequencyDaily:
        return '每天';
      case frequencyWeekdays:
        return '工作日';
      case frequencyWeekly:
        if (weekdays.isEmpty) return '每周';
        final sorted = [...weekdays]..sort();
        final labels = sorted
            .where((d) => d >= 1 && d <= 7)
            .map((d) => weekdayShortLabels[d - 1])
            .join('、');
        return '每周$labels';
      default:
        return '重复';
    }
  }

  RecurringTaskRule copyWith({
    String? id,
    String? title,
    String? subject,
    int? priority,
    String? note,
    int? estimatedPomodoros,
    String? frequency,
    List<int>? weekdays,
    String? startDateKey,
    bool? enabled,
    List<String>? skippedDateKeys,
  }) => RecurringTaskRule(
    id: id ?? this.id,
    title: title ?? this.title,
    subject: subject ?? this.subject,
    priority: priority ?? this.priority,
    note: note ?? this.note,
    estimatedPomodoros: estimatedPomodoros ?? this.estimatedPomodoros,
    frequency: frequency ?? this.frequency,
    weekdays: weekdays ?? this.weekdays,
    startDateKey: startDateKey ?? this.startDateKey,
    enabled: enabled ?? this.enabled,
    skippedDateKeys: skippedDateKeys ?? this.skippedDateKeys,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'subject': subject,
    'priority': priority,
    'note': note,
    'estimatedPomodoros': estimatedPomodoros,
    'frequency': frequency,
    'weekdays': weekdays,
    'startDateKey': startDateKey,
    'enabled': enabled,
    'skippedDateKeys': skippedDateKeys,
  };

  factory RecurringTaskRule.fromJson(Map<String, dynamic> json) =>
      RecurringTaskRule(
        id: json['id'] as String,
        title: json['title'] as String,
        subject: json['subject'] as String,
        priority: json['priority'] as int? ?? 1,
        note: json['note'] as String? ?? '',
        estimatedPomodoros: json['estimatedPomodoros'] as int? ?? 1,
        frequency: json['frequency'] as String? ?? frequencyDaily,
        weekdays:
            (json['weekdays'] as List?)?.map((e) => e as int).toList() ??
            const [1, 2, 3, 4, 5],
        startDateKey: json['startDateKey'] as String,
        enabled: json['enabled'] as bool? ?? true,
        skippedDateKeys:
            (json['skippedDateKeys'] as List?)
                ?.map((e) => e as String)
                .toList() ??
            const [],
      );

  static String _dateKey(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}
