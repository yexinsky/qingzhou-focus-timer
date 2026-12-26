import 'dart:convert';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:qingzhou_focus/data/models/recurring_task_rule.dart';
import 'package:qingzhou_focus/data/models/task.dart';
import 'package:qingzhou_focus/data/repositories/settings_repository.dart';
import 'package:qingzhou_focus/data/repositories/subject_repository.dart';
import 'package:qingzhou_focus/providers/recurring_task_provider.dart';
import 'package:qingzhou_focus/providers/subject_provider.dart';
import 'package:qingzhou_focus/providers/task_provider.dart';
import 'package:qingzhou_focus/providers/timer_provider.dart';
import 'package:qingzhou_focus/views/plan/plan_view.dart';
import 'package:qingzhou_focus/views/plan/widgets/add_task_sheet.dart';
import 'package:qingzhou_focus/views/plan/widgets/recurring_rules_sheet.dart';
import 'package:qingzhou_focus/views/plan/widgets/task_card.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers/test_repositories.dart';

class _PlanRecurringTaskRepository extends TestTaskRepository {
  @override
  Set<String> getTaskDateKeysInMonth(String monthKey) => {
    for (final task in tasks.values)
      if (task.dateKey.startsWith(monthKey)) task.dateKey,
  };
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('RecurringTaskRulesNotifier', () {
    test('addRule, toggleRule, skipDate, deleteRule persist JSON', () async {
      String? savedJson;
      final notifier = RecurringTaskRulesNotifier(
        onPersist: (json) async => savedJson = json,
      );
      addTearDown(notifier.dispose);

      await notifier.addRule(
        const RecurringTaskRule(
          id: 'r1',
          title: '每日背单词',
          subject: '英语',
          frequency: RecurringTaskRule.frequencyDaily,
          startDateKey: '2026-09-01',
        ),
      );
      expect(notifier.state.length, 1);
      expect((jsonDecode(savedJson!) as List).length, 1);

      await notifier.toggleRule('r1');
      expect(notifier.state.single.enabled, isFalse);

      await notifier.skipDate('r1', '2026-09-02');
      await notifier.skipDate('r1', '2026-09-02'); // idempotent
      expect(notifier.state.single.skippedDateKeys, ['2026-09-02']);

      await notifier.deleteRule('r1');
      expect(notifier.state, isEmpty);
      expect(savedJson, '[]');
    });

    test('materializeForDate creates tasks once and respects rules', () async {
      final repo = _PlanRecurringTaskRepository();
      final notifier = RecurringTaskRulesNotifier(
        initialRules: const [
          RecurringTaskRule(
            id: 'daily',
            title: '每日打卡',
            subject: '英语',
            frequency: RecurringTaskRule.frequencyDaily,
            startDateKey: '2026-09-07', // Monday
          ),
          RecurringTaskRule(
            id: 'weekdays',
            title: '工作日真题',
            subject: '数学',
            frequency: RecurringTaskRule.frequencyWeekdays,
            startDateKey: '2026-09-07',
          ),
          RecurringTaskRule(
            id: 'weekly',
            title: '周六复盘',
            subject: '政治',
            frequency: RecurringTaskRule.frequencyWeekly,
            weekdays: [6],
            startDateKey: '2026-09-07',
          ),
        ],
      );
      addTearDown(notifier.dispose);

      // Before startDateKey -> nothing materialized
      final beforeStart = await notifier.materializeForDate(
        DateTime(2026, 9, 6),
        repo,
      );
      expect(beforeStart, isFalse);
      expect(repo.getTasksByDate('2026-09-06'), isEmpty);

      // Monday 2026-09-07 -> daily + weekdays
      final mondayAdded = await notifier.materializeForDate(
        DateTime(2026, 9, 7),
        repo,
      );
      expect(mondayAdded, isTrue);
      final mondayTasks = repo.getTasksByDate('2026-09-07');
      expect(mondayTasks.map((t) => t.repeatRuleId).toSet(), {
        'daily',
        'weekdays',
      });

      // Second call on same date -> idempotent
      final mondayAgain = await notifier.materializeForDate(
        DateTime(2026, 9, 7),
        repo,
      );
      expect(mondayAgain, isFalse);
      expect(repo.getTasksByDate('2026-09-07').length, 2);

      // Saturday 2026-09-12 -> daily + weekly
      final saturdayAdded = await notifier.materializeForDate(
        DateTime(2026, 9, 12),
        repo,
      );
      expect(saturdayAdded, isTrue);
      final satTasks = repo.getTasksByDate('2026-09-12');
      expect(satTasks.map((t) => t.repeatRuleId).toSet(), {'daily', 'weekly'});
    });
  });

  group('TasksNotifier recurring integration', () {
    test(
      'materializes on load and skips date when deleting recurring task',
      () async {
        final repo = _PlanRecurringTaskRepository();
        final rulesNotifier = RecurringTaskRulesNotifier(
          initialRules: const [
            RecurringTaskRule(
              id: 'r-daily',
              title: '晨读',
              subject: '英语',
              frequency: RecurringTaskRule.frequencyDaily,
              startDateKey: '2026-09-01',
            ),
          ],
        );
        addTearDown(rulesNotifier.dispose);

        final date = DateTime(2026, 9, 7);
        final tasksNotifier = TasksNotifier(
          repo,
          date,
          recurringRules: rulesNotifier,
        );
        // Allow async materialization microtask to complete
        await Future<void>.delayed(Duration.zero);
        expect(tasksNotifier.state.length, 1);
        final generated = tasksNotifier.state.single;
        expect(generated.repeatRuleId, 'r-daily');

        // Delete generated task -> should skip date so it doesn't respawn
        await tasksNotifier.deleteTask(generated.id);
        expect(tasksNotifier.state, isEmpty);
        expect(rulesNotifier.state.single.skippedDateKeys, ['2026-09-07']);
        tasksNotifier.dispose();

        // Re-opening same date must not respawn deleted instance
        final reloadedSameDay = TasksNotifier(
          repo,
          date,
          recurringRules: rulesNotifier,
        );
        await Future<void>.delayed(Duration.zero);
        expect(reloadedSameDay.state, isEmpty);
        reloadedSameDay.dispose();

        // Next day still materializes
        final nextDay = TasksNotifier(
          repo,
          DateTime(2026, 9, 8),
          recurringRules: rulesNotifier,
        );
        await Future<void>.delayed(Duration.zero);
        expect(nextDay.state.length, 1);
        expect(nextDay.state.single.dateKey, '2026-09-08');
        nextDay.dispose();
      },
    );
  });

  group('Widget tests', () {
    testWidgets(
      'TaskCard shows repeat badge when repeatRuleId is set and never overflows',
      (tester) async {
        tester.view.physicalSize = const Size(320, 568);
        tester.view.devicePixelRatio = 1.0;
        tester.platformDispatcher.textScaleFactorTestValue = 2.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

        final recurringTask = Task(
          id: 't1',
          title: '每日英语真题精读与长难句分析',
          subject: '英语',
          dateKey: '2026-09-07',
          createdAt: 1,
          repeatRuleId: 'r1',
        );
        final normalTask = Task(
          id: 't2',
          title: '普通任务',
          subject: '数学',
          dateKey: '2026-09-07',
          createdAt: 2,
        );

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ListView(
                children: [
                  TaskCard(
                    task: recurringTask,
                    actualPomodoros: 1,
                    onComplete: () {},
                    onDelete: () {},
                    onEdit: () {},
                    onPostpone: () {},
                  ),
                  TaskCard(
                    task: normalTask,
                    actualPomodoros: 0,
                    onComplete: () {},
                    onDelete: () {},
                    onEdit: () {},
                    onPostpone: () {},
                  ),
                ],
              ),
            ),
          ),
        );

        expect(find.byIcon(Icons.repeat_rounded), findsOneWidget);
        expect(find.text('重复'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('AddTaskSheet supports repeat frequency & custom weekdays', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      final subjectRepo = SubjectRepository();
      await subjectRepo.init();
      RecurringTaskRule? savedRule;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [subjectRepositoryProvider.overrideWithValue(subjectRepo)],
          child: MaterialApp(
            home: Scaffold(
              body: AddTaskSheet(
                initialDate: DateTime(2026, 9, 7),
                onSave: (_) {},
                onSaveRecurring: (rule) => savedRule = rule,
              ),
            ),
          ),
        ),
      );

      expect(find.text('重复'), findsOneWidget);
      expect(find.text('不重复'), findsOneWidget);
      expect(find.text('每天'), findsOneWidget);
      expect(find.text('工作日'), findsOneWidget);
      expect(find.text('每周自定义'), findsOneWidget);

      await tester.enterText(find.byType(TextField).first, '英语早读');

      // Select 每周自定义 -> hides multi-day hint and shows weekday chips
      await tester.ensureVisible(find.text('每周自定义'));
      await tester.tap(find.text('每周自定义'));
      await tester.pumpAndSettle();

      expect(find.textContaining('再点选一天可作为结束日期'), findsNothing);
      final satChip = find.widgetWithText(FilterChip, '六');
      expect(satChip, findsOneWidget);

      // Add Saturday (6)
      await tester.ensureVisible(satChip);
      await tester.tap(satChip);
      await tester.pumpAndSettle();

      // Submit
      await tester.ensureVisible(find.text('添加重复任务'));
      await tester.tap(find.text('添加重复任务'));
      await tester.pumpAndSettle();

      expect(savedRule, isNotNull);
      expect(savedRule!.title, '英语早读');
      expect(savedRule!.frequency, RecurringTaskRule.frequencyWeekly);
      expect(savedRule!.weekdays, [1, 2, 3, 4, 5, 6]);
      expect(savedRule!.startDateKey, '2026-09-07');
    });

    testWidgets('RecurringRulesSheet empty state, toggle, and delete', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      final settingsRepo = SettingsRepository();
      await settingsRepo.init();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsRepositoryProvider.overrideWithValue(settingsRepo),
          ],
          child: const MaterialApp(home: Scaffold(body: RecurringRulesSheet())),
        ),
      );
      await tester.pump();
      expect(find.text('暂无重复任务，在添加任务时可设置重复频率'), findsOneWidget);

      // Now with one rule seeded
      final container = ProviderScope.containerOf(
        tester.element(find.byType(RecurringRulesSheet)),
      );
      await container
          .read(recurringTaskRulesProvider.notifier)
          .addRule(
            const RecurringTaskRule(
              id: 'r1',
              title: '背政治大纲',
              subject: '政治',
              frequency: RecurringTaskRule.frequencyWeekdays,
              startDateKey: '2026-09-01',
            ),
          );
      await tester.pump();

      expect(find.text('背政治大纲'), findsOneWidget);
      expect(find.text('工作日'), findsOneWidget);
      expect(find.byType(CupertinoSwitch), findsOneWidget);

      // Toggle switch
      await tester.tap(find.byType(CupertinoSwitch));
      await tester.pump();
      expect(
        container.read(recurringTaskRulesProvider).single.enabled,
        isFalse,
      );

      // Delete rule
      await tester.tap(find.byIcon(Icons.delete_outline));
      await tester.pump();
      expect(container.read(recurringTaskRulesProvider), isEmpty);
      expect(find.text('暂无重复任务，在添加任务时可设置重复频率'), findsOneWidget);
    });

    testWidgets(
      'PlanView tapping task starts timer & navigates to /focus; confirms when timer active',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final settingsRepo = SettingsRepository();
        await settingsRepo.init();
        final subjectRepo = SubjectRepository();
        await subjectRepo.init();
        final taskRepo = _PlanRecurringTaskRepository();

        final today = DateTime.now();
        final todayKey = TasksNotifier.dateKey(today);
        final taskA = Task(
          id: 'task-a',
          title: '高数一轮复习',
          subject: '数学',
          dateKey: todayKey,
          createdAt: 2,
        );
        final taskB = Task(
          id: 'task-b',
          title: '英语作文模板',
          subject: '英语',
          dateKey: todayKey,
          createdAt: 1,
        );
        taskRepo.tasks[taskA.id] = taskA;
        taskRepo.tasks[taskB.id] = taskB;

        final router = GoRouter(
          initialLocation: '/plan',
          routes: [
            GoRoute(path: '/plan', builder: (_, _) => const PlanView()),
            GoRoute(
              path: '/focus',
              builder: (_, _) => const Scaffold(body: Text('FOCUS_SCREEN')),
            ),
          ],
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              taskRepositoryProvider.overrideWithValue(taskRepo),
              settingsRepositoryProvider.overrideWithValue(settingsRepo),
              subjectRepositoryProvider.overrideWithValue(subjectRepo),
            ],
            child: MaterialApp.router(routerConfig: router),
          ),
        );
        await tester.pump(const Duration(milliseconds: 200));

        // Open recurring rules sheet from header icon button
        await tester.tap(find.byIcon(Icons.repeat_rounded));
        await tester.pumpAndSettle();
        expect(find.text('暂无重复任务，在添加任务时可设置重复频率'), findsOneWidget);
        await tester.tap(find.byIcon(Icons.close_rounded));
        await tester.pumpAndSettle();

        // Tap taskA when timer is idle -> starts & jumps to /focus immediately
        await tester.scrollUntilVisible(
          find.text('高数一轮复习'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(find.text('高数一轮复习'));
        await tester.pumpAndSettle();
        expect(find.text('FOCUS_SCREEN'), findsOneWidget);

        final container = ProviderScope.containerOf(
          tester.element(find.text('FOCUS_SCREEN')),
        );
        expect(container.read(timerProvider).state, TimerState.running);
        expect(container.read(timerProvider).currentTask?.id, 'task-a');

        // Navigate back to /plan while timer is still running
        router.go('/plan');
        await tester.pumpAndSettle();

        // Tap taskB -> shows confirmation dialog
        await tester.scrollUntilVisible(
          find.text('英语作文模板'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(find.text('英语作文模板'));
        await tester.pumpAndSettle();
        expect(find.text('当前有专注正在进行，是否切换为「英语作文模板」？'), findsOneWidget);

        // Cancel -> keeps taskA and stays on /plan
        await tester.tap(find.text('取消'));
        await tester.pumpAndSettle();
        expect(find.text('FOCUS_SCREEN'), findsNothing);
        expect(container.read(timerProvider).currentTask?.id, 'task-a');

        // Tap taskB again and confirm -> switches to taskB & navigates to /focus
        await tester.tap(find.text('英语作文模板'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('切换并开始'));
        await tester.pumpAndSettle();
        expect(find.text('FOCUS_SCREEN'), findsOneWidget);
        expect(container.read(timerProvider).currentTask?.id, 'task-b');

        // Stop timer before test teardown
        container.read(timerProvider.notifier).resetTimer();
      },
    );
  });
}
