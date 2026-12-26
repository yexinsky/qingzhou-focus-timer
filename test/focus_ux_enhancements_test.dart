import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qingzhou_focus/app.dart';
import 'package:qingzhou_focus/data/repositories/settings_repository.dart';
import 'package:qingzhou_focus/data/repositories/subject_repository.dart';
import 'package:qingzhou_focus/providers/settings_provider.dart';
import 'package:qingzhou_focus/providers/subject_provider.dart';
import 'package:qingzhou_focus/providers/timer_provider.dart';
import 'package:qingzhou_focus/views/focus/focus_view.dart';
import 'package:qingzhou_focus/views/focus/widgets/custom_duration_sheet.dart';
import 'package:qingzhou_focus/views/focus/widgets/timer_ring.dart';
import 'package:qingzhou_focus/views/settings/settings_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers/test_repositories.dart';

class _NoteAwareTaskRepository extends TestTaskRepository {
  @override
  Future<void> updateSessionNote(String sessionId, String note) async {
    final session = sessions[sessionId];
    if (session != null) {
      sessions[sessionId] = session.copyWith(note: note);
    }
  }
}

Future<SettingsRepository> _initSettings([
  Map<String, Object> values = const {},
]) async {
  SharedPreferences.setMockInitialValues(values);
  final repo = SettingsRepository();
  await repo.init();
  return repo;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('TimerNotifier auto-flow & session note', () {
    test(
      'autoStartBreak automatically starts break after focus completes',
      () async {
        var clock = DateTime(2026, 9, 6, 10, 0, 0);
        final settingsRepo = await _initSettings({
          'focus_duration': 1,
          'break_duration': 5,
          'auto_start_break': true,
        });
        final taskRepo = _NoteAwareTaskRepository();
        final notifier = TimerNotifier(
          taskRepo,
          settingsRepo,
          now: () => clock,
        );
        addTearDown(notifier.dispose);

        notifier.startTimer();
        expect(notifier.state.state, TimerState.running);
        expect(notifier.state.sessionType, SessionType.focus);

        // 推进墙钟至倒计时结束并触发唤醒校时
        clock = clock.add(const Duration(minutes: 1, seconds: 1));
        notifier.didChangeAppLifecycleState(AppLifecycleState.resumed);
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);

        expect(taskRepo.sessions.length, 1);
        expect(notifier.state.sessionType, SessionType.shortBreak);
        expect(notifier.state.state, TimerState.running);
        expect(notifier.state.totalTime, 5 * 60);
      },
    );

    test(
      'autoStartNextFocus automatically starts focus after break completes',
      () async {
        var clock = DateTime(2026, 9, 6, 10, 0, 0);
        final settingsRepo = await _initSettings({
          'focus_duration': 1,
          'break_duration': 1,
          'auto_start_break': false,
          'auto_start_next_focus': true,
        });
        final taskRepo = _NoteAwareTaskRepository();
        final notifier = TimerNotifier(
          taskRepo,
          settingsRepo,
          now: () => clock,
        );
        addTearDown(notifier.dispose);

        // 先完成一轮专注，进入 completed 状态
        notifier.startTimer();
        clock = clock.add(const Duration(minutes: 1, seconds: 1));
        notifier.didChangeAppLifecycleState(AppLifecycleState.resumed);
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);
        expect(notifier.state.state, TimerState.completed);
        expect(notifier.state.sessionType, SessionType.focus);

        // 手动开始休息，再让休息自然结束
        notifier.startBreak(startImmediately: true);
        expect(notifier.state.sessionType, SessionType.shortBreak);
        expect(notifier.state.state, TimerState.running);

        clock = clock.add(const Duration(minutes: 1, seconds: 1));
        notifier.didChangeAppLifecycleState(AppLifecycleState.resumed);
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);

        expect(notifier.state.sessionType, SessionType.focus);
        expect(notifier.state.state, TimerState.running);
        expect(notifier.state.totalTime, 60);
      },
    );

    test(
      'countdown and flexible sessions track lastCompletedSessionId, save note, and clear on start/reset',
      () async {
        var clock = DateTime(2026, 9, 6, 10, 0, 0);
        final settingsRepo = await _initSettings({'focus_duration': 1});
        final taskRepo = _NoteAwareTaskRepository();
        var recordedCalls = 0;
        final notifier = TimerNotifier(
          taskRepo,
          settingsRepo,
          now: () => clock,
          onSessionRecorded: () => recordedCalls++,
        );
        addTearDown(notifier.dispose);

        // 1. 倒计时完成记录 lastCompletedSessionId
        notifier.startTimer();
        clock = clock.add(const Duration(minutes: 1, seconds: 1));
        notifier.didChangeAppLifecycleState(AppLifecycleState.resumed);
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);

        final countdownId = notifier.state.lastCompletedSessionId;
        expect(countdownId, isNotNull);
        expect(notifier.state.lastCompletedSessionNote, '');
        expect(recordedCalls, 1);

        // 2. 保存复盘短记（自动 trim 并通知刷新）
        await notifier.saveLastSessionNote('  掌握了拉格朗日中值定理  ');
        expect(notifier.state.lastCompletedSessionNote, '掌握了拉格朗日中值定理');
        expect(taskRepo.sessions[countdownId]!.note, '掌握了拉格朗日中值定理');
        expect(recordedCalls, 2);

        // 3. 重置后清空上次会话信息
        notifier.resetTimer();
        expect(notifier.state.lastCompletedSessionId, isNull);
        expect(notifier.state.lastCompletedSessionNote, '');

        // 4. 灵活计时结束也记录 lastCompletedSessionId 并支持写短记
        notifier.setFocusTimerMode(FocusTimerMode.stopwatch);
        notifier.startTimer();
        clock = clock.add(const Duration(seconds: 45));
        expect(await notifier.finishFlexibleSession(), isTrue);

        final flexId = notifier.state.lastCompletedSessionId;
        expect(flexId, isNotNull);
        await notifier.saveLastSessionNote('刷完两道真题');
        expect(taskRepo.sessions[flexId]!.note, '刷完两道真题');

        // 5. 开始新一轮专注时清空上次会话信息
        clock = clock.add(const Duration(seconds: 10));
        notifier.startTimer();
        expect(notifier.state.lastCompletedSessionId, isNull);
        expect(notifier.state.lastCompletedSessionNote, '');
      },
    );
  });

  group('Theme mode switching & Settings auto-flow UI', () {
    testWidgets('QingzhouApp binds MaterialApp.themeMode to settingsProvider', (
      tester,
    ) async {
      final settingsRepo = await _initSettings();
      final subjectRepo = SubjectRepository();
      await subjectRepo.init();
      final container = ProviderContainer(
        overrides: [
          taskRepositoryProvider.overrideWithValue(_NoteAwareTaskRepository()),
          settingsRepositoryProvider.overrideWithValue(settingsRepo),
          subjectRepositoryProvider.overrideWithValue(subjectRepo),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const QingzhouApp(),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));

      MaterialApp app() => tester.widget<MaterialApp>(find.byType(MaterialApp));
      expect(app().themeMode, ThemeMode.system);

      await container
          .read(settingsProvider.notifier)
          .setThemeMode(ThemeMode.dark);
      await tester.pump();
      expect(app().themeMode, ThemeMode.dark);

      await container
          .read(settingsProvider.notifier)
          .setThemeMode(ThemeMode.light);
      await tester.pump();
      expect(app().themeMode, ThemeMode.light);
    });

    testWidgets(
      'SettingsView switches theme mode and toggles auto-flow switches',
      (tester) async {
        final settingsRepo = await _initSettings();
        final container = ProviderContainer(
          overrides: [
            taskRepositoryProvider.overrideWithValue(
              _NoteAwareTaskRepository(),
            ),
            settingsRepositoryProvider.overrideWithValue(settingsRepo),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(home: SettingsView()),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('外观'), findsOneWidget);
        expect(find.text('主题模式'), findsOneWidget);
        expect(find.text('跟随系统'), findsOneWidget);

        await tester.tap(find.text('主题模式'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('深色模式'));
        await tester.pumpAndSettle();

        expect(container.read(settingsProvider).themeMode, ThemeMode.dark);
        expect(find.text('深色模式'), findsOneWidget);

        // 滚动到自动流转开关并切换
        await tester.scrollUntilVisible(
          find.text('自动开始休息'),
          150,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();

        expect(find.text('自动开始休息'), findsOneWidget);

        final breakSwitch = find.descendant(
          of: find.ancestor(
            of: find.text('自动开始休息'),
            matching: find.byType(Row),
          ),
          matching: find.byType(CupertinoSwitch),
        );
        await tester.ensureVisible(breakSwitch.first);
        await tester.pumpAndSettle();
        await tester.tap(breakSwitch.first);
        await tester.pumpAndSettle();
        expect(container.read(settingsProvider).autoStartBreak, isTrue);

        await tester.scrollUntilVisible(
          find.text('自动开始下一轮'),
          150,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(find.text('自动开始下一轮'), findsOneWidget);

        final nextFocusSwitch = find.descendant(
          of: find.ancestor(
            of: find.text('自动开始下一轮'),
            matching: find.byType(Row),
          ),
          matching: find.byType(CupertinoSwitch),
        );
        await tester.ensureVisible(nextFocusSwitch.first);
        await tester.pumpAndSettle();
        await tester.tap(nextFocusSwitch.first);
        await tester.pumpAndSettle();
        expect(container.read(settingsProvider).autoStartNextFocus, isTrue);
      },
    );
  });

  group('FocusView ambient button, custom duration, and session note UI', () {
    testWidgets(
      'top bar ambient button opens sheet and stays overflow-free on 320dp @ 2.0x text scale',
      (tester) async {
        tester.view.physicalSize = const Size(320, 568);
        tester.view.devicePixelRatio = 1.0;
        tester.platformDispatcher.textScaleFactorTestValue = 2.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

        final settingsRepo = await _initSettings();
        final container = ProviderContainer(
          overrides: [
            taskRepositoryProvider.overrideWithValue(
              _NoteAwareTaskRepository(),
            ),
            settingsRepositoryProvider.overrideWithValue(settingsRepo),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(home: FocusView()),
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));

        expect(tester.takeException(), isNull);
        final ambientBtn = find.byTooltip('氛围音');
        expect(ambientBtn, findsOneWidget);

        await tester.tap(ambientBtn);
        await tester.pumpAndSettle();

        expect(find.text('导入音频文件，专注时自动播放'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'custom duration chip opens CustomDurationSheet and updates timer duration',
      (tester) async {
        final settingsRepo = await _initSettings();
        final container = ProviderContainer(
          overrides: [
            taskRepositoryProvider.overrideWithValue(
              _NoteAwareTaskRepository(),
            ),
            settingsRepositoryProvider.overrideWithValue(settingsRepo),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(home: FocusView()),
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));

        expect(find.text('自定义'), findsOneWidget);
        await tester.tap(find.text('自定义'));
        await tester.pumpAndSettle();

        expect(find.byType(CustomDurationSheet), findsOneWidget);
        expect(find.text('自定义专注时长'), findsOneWidget);

        // 先点快捷档位 90分钟，再点 +5 变成 95 分钟
        await tester.tap(find.text('90分钟'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('+5'));
        await tester.pumpAndSettle();
        expect(find.text('95'), findsOneWidget);

        await tester.tap(find.text('确定'));
        await tester.pumpAndSettle();

        expect(container.read(timerProvider).totalTime, 95 * 60);
        expect(find.text('95m'), findsOneWidget);
      },
    );

    testWidgets(
      'completed focus view shows reflection note card and saves note without overflow on compact screen',
      (tester) async {
        tester.view.physicalSize = const Size(320, 568);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        var clock = DateTime(2026, 9, 6, 10, 0, 0);
        final settingsRepo = await _initSettings({'focus_duration': 1});
        final taskRepo = _NoteAwareTaskRepository();
        final notifier = TimerNotifier(
          taskRepo,
          settingsRepo,
          now: () => clock,
        );

        // 完成一轮专注（在 runAsync 中推进状态，避免 FakeAsync 阻塞 Future.delayed）
        await tester.runAsync(() async {
          notifier.startTimer();
          clock = clock.add(const Duration(minutes: 1, seconds: 1));
          notifier.didChangeAppLifecycleState(AppLifecycleState.resumed);
          await Future<void>.delayed(Duration.zero);
          await Future<void>.delayed(Duration.zero);
        });

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              taskRepositoryProvider.overrideWithValue(taskRepo),
              settingsRepositoryProvider.overrideWithValue(settingsRepo),
              timerProvider.overrideWith((_) => notifier),
            ],
            child: const MaterialApp(home: FocusView()),
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));

        expect(tester.takeException(), isNull);
        expect(find.text('本轮专注已完成'), findsOneWidget);
        expect(find.text('记一句本次收获（可选）'), findsOneWidget);
        expect(find.text('保存'), findsOneWidget);

        await tester.enterText(find.byType(TextField), '完成了英语阅读两篇');
        await tester.pump();
        await tester.tap(find.text('保存'));
        await tester.pumpAndSettle();

        expect(find.text('已保存'), findsOneWidget);
        final savedSessionId = notifier.state.lastCompletedSessionId!;
        expect(taskRepo.sessions[savedSessionId]!.note, '完成了英语阅读两篇');
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'tapping stop button during focus always prompts confirmation dialog before abandoning',
      (tester) async {
        final settingsRepo = await _initSettings({'strict_mode': false});
        final taskRepo = _NoteAwareTaskRepository();
        final notifier = TimerNotifier(taskRepo, settingsRepo);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              taskRepositoryProvider.overrideWithValue(taskRepo),
              settingsRepositoryProvider.overrideWithValue(settingsRepo),
              timerProvider.overrideWith((_) => notifier),
            ],
            child: const MaterialApp(home: FocusView()),
          ),
        );
        await tester.pump();

        notifier.startTimer();
        await tester.pump();
        expect(notifier.state.state, TimerState.running);

        // 点击停止按钮应弹出二次确认，避免误触（运行态存在常驻呼吸动画，使用定长 pump）
        await tester.tap(find.byIcon(Icons.stop_outlined));
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text('放弃本次专注？'), findsOneWidget);
        expect(find.text('继续专注'), findsOneWidget);
        expect(find.text('确认放弃'), findsOneWidget);

        // 点「继续专注」保留当前计时
        await tester.tap(find.text('继续专注'));
        await tester.pump(const Duration(milliseconds: 300));
        expect(notifier.state.state, TimerState.running);

        // 再次点击停止并点「确认放弃」后回到待开始
        await tester.tap(find.byIcon(Icons.stop_outlined));
        await tester.pump(const Duration(milliseconds: 300));
        await tester.tap(find.text('确认放弃'));
        await tester.pumpAndSettle();
        expect(notifier.state.state, TimerState.idle);
      },
    );

    testWidgets('switching to flexible timer mode hides fixed duration chips', (
      tester,
    ) async {
      final settingsRepo = await _initSettings();
      final taskRepo = _NoteAwareTaskRepository();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            taskRepositoryProvider.overrideWithValue(taskRepo),
            settingsRepositoryProvider.overrideWithValue(settingsRepo),
          ],
          child: const MaterialApp(home: FocusView()),
        ),
      );
      await tester.pump();

      // 默认固定计时模式显示固定时长胶囊与自定义入口
      expect(find.text('25分钟'), findsOneWidget);
      expect(find.text('45分钟'), findsOneWidget);
      expect(find.text('60分钟'), findsOneWidget);
      expect(find.text('自定义'), findsOneWidget);

      final modeTopBefore = tester.getTopLeft(find.text('固定计时')).dy;
      final ringTopBefore = tester.getTopLeft(find.byType(TimerRing)).dy;

      // 切换至灵活计时后不应显示固定时长胶囊，且切换栏与计时环位置不发生偏移
      await tester.tap(find.text('灵活计时'));
      await tester.pumpAndSettle();
      expect(find.text('25分钟'), findsNothing);
      expect(find.text('45分钟'), findsNothing);
      expect(find.text('60分钟'), findsNothing);
      expect(find.text('自定义'), findsNothing);
      expect(tester.getTopLeft(find.text('固定计时')).dy, modeTopBefore);
      expect(tester.getTopLeft(find.byType(TimerRing)).dy, ringTopBefore);

      // 切回固定计时后恢复显示，且位置保持稳定
      await tester.tap(find.text('固定计时'));
      await tester.pumpAndSettle();
      expect(find.text('25分钟'), findsOneWidget);
      expect(find.text('自定义'), findsOneWidget);
      expect(tester.getTopLeft(find.text('固定计时')).dy, modeTopBefore);
      expect(tester.getTopLeft(find.byType(TimerRing)).dy, ringTopBefore);
    });
  });
}
