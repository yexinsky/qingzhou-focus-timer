import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import '../data/models/task.dart';
import '../data/repositories/task_repository.dart';
import 'recurring_task_provider.dart';
import 'stats_provider.dart';
import 'timer_provider.dart';

final selectedPlanDateProvider = StateProvider<DateTime>(
  (ref) => DateTime.now(),
);

final tasksProvider = StateNotifierProvider<TasksNotifier, List<Task>>((ref) {
  final repo = ref.watch(taskRepositoryProvider);
  final selectedDate = ref.watch(selectedPlanDateProvider);
  ref.watch(recurringTaskRulesProvider);
  final recurringRules = ref.read(recurringTaskRulesProvider.notifier);
  return TasksNotifier(
    repo,
    selectedDate,
    recurringRules: recurringRules,
    onChanged: () {
      ref.read(statsRefreshProvider.notifier).state++;
    },
  );
});

class TasksNotifier extends StateNotifier<List<Task>> {
  final TaskRepository _taskRepo;
  final void Function()? _onChanged;
  final RecurringTaskRulesNotifier? _recurringRules;
  final DateTime selectedDate;
  TasksNotifier(
    this._taskRepo,
    this.selectedDate, {
    void Function()? onChanged,
    RecurringTaskRulesNotifier? recurringRules,
  }) : _onChanged = onChanged,
       _recurringRules = recurringRules,
       super([]) {
    _loadTasks();
    if (_recurringRules != null) {
      _materializeRecurring();
    }
  }

  String get selectedDateKey => dateKey(selectedDate);
  static String dateKey(DateTime date) =>
      '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
  void _loadTasks() => state = _taskRepo.getTasksByDate(selectedDateKey);

  Future<void> _materializeRecurring() async {
    final rules = _recurringRules;
    if (rules == null) return;
    final added = await rules.materializeForDate(selectedDate, _taskRepo);
    if (!mounted) return;
    if (added) {
      _changed();
    }
  }

  Future<void> addTask(
    String title,
    String subject, {
    String? dateKey,
    int priority = 1,
    String note = '',
    int estimatedPomodoros = 1,
    String? repeatRuleId,
  }) async {
    await _taskRepo.addTask(
      Task(
        id: const Uuid().v4(),
        title: title,
        subject: subject,
        completed: false,
        dateKey: dateKey ?? selectedDateKey,
        createdAt: DateTime.now().millisecondsSinceEpoch,
        priority: priority,
        note: note,
        estimatedPomodoros: estimatedPomodoros,
        repeatRuleId: repeatRuleId,
      ),
    );
    _changed();
  }

  Future<void> completeTask(String id) async {
    await _taskRepo.completeTask(id);
    _changed();
  }

  Future<void> deleteTask(String id) async {
    Task? target;
    for (final task in state) {
      if (task.id == id) {
        target = task;
        break;
      }
    }
    await _taskRepo.deleteTask(id);
    if (target?.repeatRuleId != null && _recurringRules != null) {
      await _recurringRules.skipDate(target!.repeatRuleId!, target.dateKey);
    }
    if (mounted) {
      _loadTasks();
    }
    _onChanged?.call();
  }

  Future<void> updateTask(Task task) async {
    await _taskRepo.updateTask(task);
    _changed();
  }

  Future<void> postponeToTomorrow(Task task) async {
    final tomorrow = DateTime.now().add(const Duration(days: 1));
    await _taskRepo.postponeTask(task.id, dateKey(tomorrow));
    _changed();
  }

  int focusCount(String taskId) => _taskRepo.getTaskFocusCount(taskId);
  void refresh() => _loadTasks();
  void _changed() {
    _loadTasks();
    _onChanged?.call();
  }

  List<Task> get incompleteTasks => state.where((t) => !t.completed).toList();
  List<Task> get completedTasks => state.where((t) => t.completed).toList();
}
