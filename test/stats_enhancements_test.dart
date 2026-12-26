import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qingzhou_focus/core/widgets/adaptive_bottom_sheet.dart';
import 'package:qingzhou_focus/data/models/daily_stats.dart';
import 'package:qingzhou_focus/data/models/focus_session.dart';
import 'package:qingzhou_focus/data/repositories/college_preference_repository.dart';
import 'package:qingzhou_focus/data/repositories/subject_repository.dart';
import 'package:qingzhou_focus/providers/college_preference_provider.dart';
import 'package:qingzhou_focus/providers/stats_provider.dart';
import 'package:qingzhou_focus/providers/subject_provider.dart';
import 'package:qingzhou_focus/providers/timer_provider.dart';
import 'package:qingzhou_focus/views/history/session_history_view.dart';
import 'package:qingzhou_focus/views/stats/stats_view.dart';
import 'package:qingzhou_focus/views/stats/widgets/day_detail_sheet.dart';
import 'package:qingzhou_focus/views/stats/widgets/manual_session_sheet.dart';
import 'package:qingzhou_focus/views/stats/widgets/streak_card.dart';
import 'package:qingzhou_focus/views/stats/widgets/study_share_card_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers/test_repositories.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  void setViewport(WidgetTester tester, Size logicalSize, double textScale) {
    tester.view.physicalSize = logicalSize;
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  }

  FocusSession makeSession({
    required String id,
    required String dateKey,
    required int minutes,
    String subject = '数学',
    String? taskTitle,
    String timerMode = 'countdown',
    String note = '',
    int? startTime,
  }) {
    final date = DateTime.parse(dateKey);
    return FocusSession(
      id: id,
      taskTitle: taskTitle,
      subject: subject,
      startTime:
          startTime ??
          DateTime(
            date.year,
            date.month,
            date.day,
            10,
            0,
          ).millisecondsSinceEpoch,
      duration: minutes * 60,
      type: 'focus',
      dateKey: dateKey,
      timerMode: timerMode,
      note: note,
    );
  }

  group('StudyStreak & formatBestDayMinutes', () {
    test('formatBestDayMinutes formats zero, minutes, hours and mixed', () {
      expect(formatBestDayMinutes(0), '0m');
      expect(formatBestDayMinutes(45), '45m');
      expect(formatBestDayMinutes(120), '2h');
      expect(formatBestDayMinutes(150), '2h 30m');
    });

    test('getStudyStreak computes current, longest, and best day', () {
      final repo = TestTaskRepository();
      final now = DateTime(2026, 9, 10, 12);
      // Historical 3-day run: Sep 1, 2, 3
      repo.sessions['a'] = makeSession(
        id: 'a',
        dateKey: '2026-09-01',
        minutes: 30,
      );
      repo.sessions['b'] = makeSession(
        id: 'b',
        dateKey: '2026-09-02',
        minutes: 150,
      );
      repo.sessions['c'] = makeSession(
        id: 'c',
        dateKey: '2026-09-03',
        minutes: 45,
      );
      // Current 2-day run ending today: Sep 9, 10
      repo.sessions['d'] = makeSession(
        id: 'd',
        dateKey: '2026-09-09',
        minutes: 60,
      );
      repo.sessions['e'] = makeSession(
        id: 'e',
        dateKey: '2026-09-10',
        minutes: 90,
      );

      final streak = StatsNotifier(repo, now: () => now).getStudyStreak();
      expect(streak.currentStreak, 2);
      expect(streak.longestStreak, 3);
      expect(streak.bestDayMinutes, 150);
      expect(streak.bestDayDateKey, '2026-09-02');
      expect(streak.totalStudyDays, 5);
    });

    test('getStudyStreak keeps currentStreak alive when yesterday studied', () {
      final repo = TestTaskRepository();
      final now = DateTime(2026, 9, 10, 9);
      repo.sessions['a'] = makeSession(
        id: 'a',
        dateKey: '2026-09-08',
        minutes: 40,
      );
      repo.sessions['b'] = makeSession(
        id: 'b',
        dateKey: '2026-09-09',
        minutes: 50,
      );

      final streak = StatsNotifier(repo, now: () => now).getStudyStreak();
      expect(streak.currentStreak, 2);
      expect(streak.longestStreak, 2);
    });
  });

  group('StreakCard widget', () {
    testWidgets(
      'displays metrics without overflow at 320dp and 2.0x textScale',
      (tester) async {
        setViewport(tester, const Size(320, 568), 2.0);
        const streak = StudyStreak(
          currentStreak: 12,
          longestStreak: 28,
          bestDayMinutes: 185,
          bestDayDateKey: '2026-09-02',
          totalStudyDays: 40,
        );

        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: Padding(
                padding: EdgeInsets.all(24),
                child: StreakCard(streak: streak),
              ),
            ),
          ),
        );
        await tester.pump();

        expect(find.text('当前连续'), findsOneWidget);
        expect(find.text('12 天'), findsOneWidget);
        expect(find.text('最长连续'), findsOneWidget);
        expect(find.text('28 天'), findsOneWidget);
        expect(find.text('单日最高'), findsOneWidget);
        expect(find.text('3h 5m'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('ManualSessionSheet widget', () {
    testWidgets(
      'saves manual session with note and updates statsRefreshProvider',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final subjectRepo = SubjectRepository();
        await subjectRepo.init();
        final taskRepo = TestTaskRepository();
        final container = ProviderContainer(
          overrides: [
            taskRepositoryProvider.overrideWithValue(taskRepo),
            subjectRepositoryProvider.overrideWithValue(subjectRepo),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              home: Builder(
                builder: (context) => Scaffold(
                  body: Center(
                    child: ElevatedButton(
                      onPressed: () => ManualSessionSheet.show(context),
                      child: const Text('打开补录'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('打开补录'));
        await tester.pumpAndSettle();

        // Choose 昨天, 数学, 60分钟, +5 -> 65分钟, fill title & note
        await tester.tap(find.text('昨天'));
        await tester.tap(find.text('数学'));
        await tester.tap(find.text('60分钟'));
        await tester.pump();
        await tester.tap(find.byTooltip('增加 5 分钟'));
        await tester.pump();
        expect(find.text('65 分钟'), findsOneWidget);

        await tester.enterText(
          find.widgetWithText(TextField, '学习内容（可选）'),
          '高数定积分专题',
        );
        await tester.enterText(
          find.widgetWithText(TextField, '复盘短记（可选）'),
          '分部积分公式更熟练了',
        );

        final beforeRefresh = container.read(statsRefreshProvider);
        await tester.ensureVisible(find.text('保存记录'));
        await tester.tap(find.text('保存记录'));
        await tester.pumpAndSettle();

        expect(taskRepo.sessions.length, 1);
        final saved = taskRepo.sessions.values.first;
        expect(saved.isManual, isTrue);
        expect(saved.timerMode, 'manual');
        expect(saved.subject, '数学');
        expect(saved.duration, 65 * 60);
        expect(saved.taskTitle, '高数定积分专题');
        expect(saved.note, '分部积分公式更熟练了');
        expect(container.read(statsRefreshProvider), beforeRefresh + 1);
        expect(find.text('已补录 65 分钟专注记录'), findsOneWidget);
      },
    );

    testWidgets('renders without overflow at 320x568 textScale 2.0', (
      tester,
    ) async {
      setViewport(tester, const Size(320, 568), 2.0);
      SharedPreferences.setMockInitialValues({});
      final subjectRepo = SubjectRepository();
      await subjectRepo.init();
      final taskRepo = TestTaskRepository();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            taskRepositoryProvider.overrideWithValue(taskRepo),
            subjectRepositoryProvider.overrideWithValue(subjectRepo),
          ],
          child: MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () => ManualSessionSheet.show(context),
                    child: const Text('打开补录'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('打开补录'));
      await tester.pumpAndSettle();
      expect(find.text('手动补录'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('StudyShareCardSheet widget', () {
    testWidgets('toggles today/week, shows target badge and subjects safely', (
      tester,
    ) async {
      setViewport(tester, const Size(320, 568), 2.0);
      SharedPreferences.setMockInitialValues({});
      final collegeRepo = CollegePreferenceRepository();
      await collegeRepo.init();
      collegeRepo.setTarget('清华大学');
      final taskRepo = TestTaskRepository();
      final now = DateTime.now();
      final todayKey =
          '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
      taskRepo.sessions['s1'] = makeSession(
        id: 's1',
        dateKey: todayKey,
        minutes: 90,
        subject: '英语',
        taskTitle: '英语阅读真题',
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            taskRepositoryProvider.overrideWithValue(taskRepo),
            collegePreferenceRepositoryProvider.overrideWithValue(collegeRepo),
          ],
          child: MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () => StudyShareCardSheet.show(context),
                    child: const Text('打开分享'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('打开分享'));
      await tester.pumpAndSettle();

      expect(find.text('轻舟 · 学习日签'), findsOneWidget);
      expect(find.textContaining('清华大学 · 距考研'), findsOneWidget);
      expect(find.text('1h 30m'), findsOneWidget);
      expect(find.textContaining('英语 1h 30m'), findsOneWidget);
      expect(find.text('保存并分享'), findsOneWidget);

      await tester.tap(find.text('本周周报'));
      await tester.pumpAndSettle();
      expect(find.text('轻舟 · 本周学习周报'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group(
    'Manual tag & note display across StatsView, DayDetailSheet, SessionHistoryView',
    () {
      testWidgets(
        'StatsView shows StreakCard, header buttons, manual tag and note',
        (tester) async {
          SharedPreferences.setMockInitialValues({});
          final subjectRepo = SubjectRepository();
          await subjectRepo.init();
          final taskRepo = TestTaskRepository();
          final now = DateTime.now();
          final todayKey =
              '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
          taskRepo.sessions['m1'] = makeSession(
            id: 'm1',
            dateKey: todayKey,
            minutes: 45,
            subject: '政治',
            taskTitle: '马原核心考点梳理',
            timerMode: 'manual',
            note: '整理完辩证法三大规律',
          );

          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                taskRepositoryProvider.overrideWithValue(taskRepo),
                subjectRepositoryProvider.overrideWithValue(subjectRepo),
              ],
              child: const MaterialApp(home: StatsView()),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.byType(StreakCard), findsOneWidget);
          expect(find.text('补录'), findsOneWidget);
          expect(find.byIcon(Icons.ios_share_rounded), findsOneWidget);
          expect(find.textContaining('手动补录'), findsOneWidget);
          expect(find.text('整理完辩证法三大规律'), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets(
        'DayDetailSheet renders sessions with manual tag and note safely',
        (tester) async {
          setViewport(tester, const Size(320, 568), 2.0);
          final stats = DailyStats(
            dateKey: '2026-09-06',
            totalMinutes: 75,
            completedPomodoros: 2,
            subjectMinutes: const {'数学': 45, '英语': 30},
          );
          final sessions = [
            makeSession(
              id: '1',
              dateKey: '2026-09-06',
              minutes: 45,
              subject: '数学',
              taskTitle: '线代特征值',
              timerMode: 'manual',
              note: '相似对角化条件已掌握',
            ),
            makeSession(
              id: '2',
              dateKey: '2026-09-06',
              minutes: 30,
              subject: '英语',
              taskTitle: '长难句精析',
              timerMode: 'stopwatch',
            ),
          ];

          await tester.pumpWidget(
            MaterialApp(
              home: Builder(
                builder: (context) => Scaffold(
                  body: Center(
                    child: ElevatedButton(
                      onPressed: () => showAdaptiveBottomSheet(
                        context: context,
                        isScrollControlled: true,
                        builder: (_) => DayDetailSheet(
                          stats: stats,
                          date: DateTime(2026, 9, 6),
                          sessions: sessions,
                        ),
                      ),
                      child: const Text('打开'),
                    ),
                  ),
                ),
              ),
            ),
          );

          await tester.tap(find.text('打开'));
          await tester.pumpAndSettle();

          expect(find.text('专注记录'), findsOneWidget);
          expect(find.textContaining('· 手动补录'), findsOneWidget);
          expect(find.textContaining('· 灵活计时'), findsOneWidget);
          expect(find.text('相似对角化条件已掌握'), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets(
        'SessionHistoryView shows manual button, manual tag and note',
        (tester) async {
          SharedPreferences.setMockInitialValues({});
          final subjectRepo = SubjectRepository();
          await subjectRepo.init();
          final taskRepo = TestTaskRepository();
          taskRepo.sessions['h1'] = makeSession(
            id: 'h1',
            dateKey: '2026-09-06',
            minutes: 50,
            subject: '专业课',
            taskTitle: '数据结构刷题',
            timerMode: 'manual',
            note: '复习了红黑树旋转过程',
          );

          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                taskRepositoryProvider.overrideWithValue(taskRepo),
                subjectRepositoryProvider.overrideWithValue(subjectRepo),
              ],
              child: const MaterialApp(home: SessionHistoryView()),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.text('补录'), findsOneWidget);
          expect(find.textContaining('· 手动补录'), findsOneWidget);
          expect(find.text('复习了红黑树旋转过程'), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );
    },
  );
}
