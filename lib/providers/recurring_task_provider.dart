import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import '../data/models/recurring_task_rule.dart';
import '../data/models/task.dart';
import '../data/repositories/task_repository.dart';
import 'settings_provider.dart';

final recurringTaskRulesProvider =
    StateNotifierProvider<RecurringTaskRulesNotifier, List<RecurringTaskRule>>((
      ref,
    ) {
      final settingsNotifier = ref.watch(settingsProvider.notifier);
      final initialJson = ref.read(settingsProvider).recurringRulesJson;
      return RecurringTaskRulesNotifier(
        initialJson: initialJson,
        onPersist: settingsNotifier.setRecurringRulesJson,
      );
    });

class RecurringTaskRulesNotifier
    extends StateNotifier<List<RecurringTaskRule>> {
  final Future<void> Function(String json)? _onPersist;
  final Set<String> _inFlightDateKeys = {};

  RecurringTaskRulesNotifier({
    String initialJson = '[]',
    List<RecurringTaskRule>? initialRules,
    Future<void> Function(String json)? onPersist,
  }) : _onPersist = onPersist,
       super(initialRules ?? _decodeRules(initialJson));

  static List<RecurringTaskRule> _decodeRules(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded
          .whereType<Map<String, dynamic>>()
          .map(RecurringTaskRule.fromJson)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  static String _dateKey(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  Future<void> _persist(List<RecurringTaskRule> rules) async {
    state = rules;
    final json = jsonEncode(rules.map((r) => r.toJson()).toList());
    await _onPersist?.call(json);
  }

  Future<void> addRule(RecurringTaskRule rule) async {
    final normalized = rule.id.isEmpty
        ? rule.copyWith(id: const Uuid().v4())
        : rule;
    await _persist([...state, normalized]);
  }

  Future<void> toggleRule(String id) async {
    final next = [
      for (final rule in state)
        if (rule.id == id) rule.copyWith(enabled: !rule.enabled) else rule,
    ];
    await _persist(next);
  }

  Future<void> deleteRule(String id) async {
    final next = state.where((r) => r.id != id).toList();
    await _persist(next);
  }

  Future<void> skipDate(String ruleId, String dateKey) async {
    var changed = false;
    final next = [
      for (final rule in state)
        if (rule.id == ruleId && !rule.skippedDateKeys.contains(dateKey))
          () {
            changed = true;
            return rule.copyWith(
              skippedDateKeys: [...rule.skippedDateKeys, dateKey],
            );
          }()
        else
          rule,
    ];
    if (!changed) return;
    await _persist(next);
  }

  /// 为指定日期物化尚未生成的重复任务实例。若新增了至少一条任务则返回 true。
  Future<bool> materializeForDate(DateTime date, TaskRepository repo) async {
    final key = _dateKey(date);
    if (_inFlightDateKeys.contains(key)) return false;
    _inFlightDateKeys.add(key);
    try {
      final existingRuleIds = repo
          .getTasksByDate(key)
          .map((t) => t.repeatRuleId)
          .whereType<String>()
          .toSet();
      var added = false;
      final now = DateTime.now().millisecondsSinceEpoch;
      var offset = 0;
      for (final rule in state) {
        if (!rule.matchesDate(date)) continue;
        if (existingRuleIds.contains(rule.id)) continue;
        await repo.addTask(
          Task(
            id: const Uuid().v4(),
            title: rule.title,
            subject: rule.subject,
            completed: false,
            dateKey: key,
            createdAt: now + offset++,
            priority: rule.priority,
            note: rule.note,
            estimatedPomodoros: rule.estimatedPomodoros,
            repeatRuleId: rule.id,
          ),
        );
        existingRuleIds.add(rule.id);
        added = true;
      }
      return added;
    } finally {
      _inFlightDateKeys.remove(key);
    }
  }
}
