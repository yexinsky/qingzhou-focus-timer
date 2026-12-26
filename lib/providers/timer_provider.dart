import 'dart:async';
import 'dart:convert';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../data/models/task.dart';
import '../data/models/focus_session.dart';
import '../data/repositories/task_repository.dart';
import '../data/repositories/settings_repository.dart';
import '../core/services/session_feedback_service.dart';
import '../core/services/screen_keep_alive_service.dart';
import 'session_feedback_provider.dart';
import 'stats_provider.dart';

enum TimerState { idle, running, paused, completed }

enum SessionType { focus, shortBreak, longBreak }

enum FocusTimerMode { countdown, stopwatch }

class TimerStateData {
  final int timeLeft;
  final int totalTime;
  final TimerState state;
  final SessionType sessionType;
  final Task? currentTask;

  /// 选中但未建任务的科目（科目专注模式），与 [currentTask] 互斥。
  final String? currentSubject;
  final int completedSessions;
  final FocusTimerMode focusTimerMode;
  final String? lastCompletedSessionId;
  final String lastCompletedSessionNote;

  TimerStateData({
    required this.timeLeft,
    required this.totalTime,
    required this.state,
    required this.sessionType,
    this.currentTask,
    this.currentSubject,
    this.completedSessions = 0,
    this.focusTimerMode = FocusTimerMode.countdown,
    this.lastCompletedSessionId,
    this.lastCompletedSessionNote = '',
  });

  TimerStateData copyWith({
    int? timeLeft,
    int? totalTime,
    TimerState? state,
    SessionType? sessionType,
    Task? currentTask,
    String? currentSubject,
    int? completedSessions,
    FocusTimerMode? focusTimerMode,
    String? lastCompletedSessionId,
    String? lastCompletedSessionNote,
    bool clearTask = false,
    bool clearSubject = false,
    bool clearLastSession = false,
  }) => TimerStateData(
    timeLeft: timeLeft ?? this.timeLeft,
    totalTime: totalTime ?? this.totalTime,
    state: state ?? this.state,
    sessionType: sessionType ?? this.sessionType,
    currentTask: clearTask ? null : (currentTask ?? this.currentTask),
    currentSubject: clearSubject
        ? null
        : (currentSubject ?? this.currentSubject),
    completedSessions: completedSessions ?? this.completedSessions,
    focusTimerMode: focusTimerMode ?? this.focusTimerMode,
    lastCompletedSessionId: clearLastSession
        ? null
        : (lastCompletedSessionId ?? this.lastCompletedSessionId),
    lastCompletedSessionNote: clearLastSession
        ? ''
        : (lastCompletedSessionNote ?? this.lastCompletedSessionNote),
  );

  bool get isFlexible => focusTimerMode == FocusTimerMode.stopwatch;

  int get displayedSeconds => isFlexible ? totalTime : timeLeft;

  double get progress =>
      isFlexible ? 0 : (totalTime > 0 ? (totalTime - timeLeft) / totalTime : 0);
}

final taskRepositoryProvider = Provider<TaskRepository>(
  (ref) => TaskRepository(),
);
final settingsRepositoryProvider = Provider<SettingsRepository>(
  (ref) => SettingsRepository(),
);
final screenKeepAliveServiceProvider = Provider<ScreenKeepAliveService>(
  (ref) => ScreenKeepAliveService(),
);
final timerProvider = StateNotifierProvider<TimerNotifier, TimerStateData>((
  ref,
) {
  return TimerNotifier(
    ref.watch(taskRepositoryProvider),
    ref.watch(settingsRepositoryProvider),
    feedbackService: ref.watch(sessionFeedbackServiceProvider),
    keepAlive: ref.watch(screenKeepAliveServiceProvider),
    onSessionRecorded: () {
      ref.read(statsRefreshProvider.notifier).state++;
    },
  );
});

class TimerNotifier extends StateNotifier<TimerStateData>
    with WidgetsBindingObserver {
  static const _snapshotKey = 'timer_session_snapshot_v1';
  final TaskRepository _taskRepo;
  final SettingsRepository _settingsRepo;
  final DateTime Function() _now;
  final SessionFeedbackService? _feedbackService;
  final ScreenKeepAliveService? _keepAlive;
  final void Function()? _onSessionRecorded;
  Timer? _timer;
  int? _startedAt;
  int? _endsAt;
  bool _completing = false;

  TimerNotifier(
    this._taskRepo,
    this._settingsRepo, {
    DateTime Function()? now,
    SessionFeedbackService? feedbackService,
    ScreenKeepAliveService? keepAlive,
    void Function()? onSessionRecorded,
  }) : _now = now ?? DateTime.now,
       _feedbackService = feedbackService,
       _keepAlive = keepAlive,
       _onSessionRecorded = onSessionRecorded,
       super(
         TimerStateData(
           timeLeft: 25 * 60,
           totalTime: 25 * 60,
           state: TimerState.idle,
           sessionType: SessionType.focus,
         ),
       ) {
    WidgetsBinding.instance.addObserver(this);
    _restoreSnapshot();
  }

  void _restoreSnapshot() {
    final raw = _settingsRepo.getString(_snapshotKey);
    if (raw == null) {
      _loadDefaultDuration();
      return;
    }
    try {
      final data = jsonDecode(raw) as Map<String, dynamic>;
      final savedState = TimerState.values.byName(data['state'] as String);
      final sessionType = SessionType.values.byName(
        data['sessionType'] as String,
      );
      final taskData = data['task'] as Map<String, dynamic>?;
      state = TimerStateData(
        timeLeft: data['timeLeft'] as int,
        totalTime: data['totalTime'] as int,
        state: savedState,
        sessionType: sessionType,
        currentTask: taskData == null ? null : Task.fromJson(taskData),
        currentSubject: data['subject'] as String?,
        completedSessions: data['completedSessions'] as int? ?? 0,
        focusTimerMode: FocusTimerMode.values.byName(
          data['focusTimerMode'] as String? ?? 'countdown',
        ),
        lastCompletedSessionId: data['lastCompletedSessionId'] as String?,
        lastCompletedSessionNote:
            data['lastCompletedSessionNote'] as String? ?? '',
      );
      _startedAt = data['startedAt'] as int?;
      _endsAt = data['endsAt'] as int?;
      if (savedState == TimerState.running && _endsAt != null) {
        _syncWithClock();
        if (state.state == TimerState.running) {
          _startTicker();
          unawaited(_scheduleEndReminder());
        }
        _updateKeepAlive();
      }
    } catch (_) {
      _clearSnapshot();
      _loadDefaultDuration();
    }
  }

  /// 预排到点提醒：倒计时进行中且开启通知时，由系统在结束时刻准点送达，
  /// 应用退后台或进程被杀均不受影响。
  Future<void> _scheduleEndReminder() async {
    final endsAt = _endsAt;
    if (endsAt == null || state.isFlexible) return;
    if (!_settingsRepo.notificationEnabled) return;
    await _feedbackService?.scheduleSessionEndReminder(
      endAtMillis: endsAt,
      isFocusSession: state.sessionType == SessionType.focus,
    );
  }

  Future<void> _cancelEndReminder() async {
    await _feedbackService?.cancelSessionEndReminder();
  }

  /// 依据运行状态与设置开关同步屏幕常亮。
  void _updateKeepAlive() {
    final shouldKeep =
        state.state == TimerState.running &&
        state.sessionType == SessionType.focus &&
        _settingsRepo.screenAlwaysOn;
    shouldKeep ? _keepAlive?.enable() : _keepAlive?.disable();
  }

  void _loadDefaultDuration() {
    final seconds = _settingsRepo.focusDuration * 60;
    state = state.copyWith(timeLeft: seconds, totalTime: seconds);
  }

  Future<void> _persistSnapshot() => _settingsRepo.setString(
    _snapshotKey,
    jsonEncode({
      'timeLeft': state.timeLeft,
      'totalTime': state.totalTime,
      'state': state.state.name,
      'sessionType': state.sessionType.name,
      'task': state.currentTask?.toJson(),
      'subject': state.currentSubject,
      'completedSessions': state.completedSessions,
      'focusTimerMode': state.focusTimerMode.name,
      'lastCompletedSessionId': state.lastCompletedSessionId,
      'lastCompletedSessionNote': state.lastCompletedSessionNote,
      'startedAt': _startedAt,
      'endsAt': _endsAt,
    }),
  );

  Future<void> _clearSnapshot() => _settingsRepo.remove(_snapshotKey);

  @override
  void didChangeAppLifecycleState(AppLifecycleState lifecycleState) {
    if (lifecycleState == AppLifecycleState.resumed &&
        state.state == TimerState.running) {
      _syncWithClock();
      if (state.state == TimerState.running) {
        _startTicker();
        unawaited(_scheduleEndReminder());
      }
      _updateKeepAlive();
    } else if (lifecycleState == AppLifecycleState.paused ||
        lifecycleState == AppLifecycleState.inactive ||
        lifecycleState == AppLifecycleState.detached) {
      _timer?.cancel();
      _keepAlive?.disable();
      if (state.state == TimerState.running) _persistSnapshot();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    super.dispose();
  }

  void selectTask(Task task) {
    state = state.copyWith(currentTask: task, clearSubject: true);
    _persistSnapshot();
  }

  void selectSubject(String subject) {
    state = state.copyWith(currentSubject: subject, clearTask: true);
    _persistSnapshot();
  }

  void clearTask() {
    state = state.copyWith(clearTask: true, clearSubject: true);
    _persistSnapshot();
  }

  void startTimer({Task? task}) {
    if (state.state == TimerState.running ||
        state.state == TimerState.completed)
      return;
    if (task != null) state = state.copyWith(currentTask: task);
    final now = _now().millisecondsSinceEpoch;
    _startedAt ??= now;
    _endsAt = state.isFlexible ? now : now + state.timeLeft * 1000;
    state = state.copyWith(
      state: TimerState.running,
      clearLastSession: state.sessionType == SessionType.focus,
    );
    _persistSnapshot();
    _startTicker();
    unawaited(_scheduleEndReminder());
    _updateKeepAlive();
  }

  void _startTicker() {
    _timer?.cancel();
    _syncWithClock();
    if (state.state != TimerState.running) return;
    _timer = Timer.periodic(
      const Duration(seconds: 1),
      (_) => _syncWithClock(),
    );
  }

  void _syncWithClock() {
    if (state.state != TimerState.running || _endsAt == null) return;
    if (state.isFlexible) {
      final seconds = ((_now().millisecondsSinceEpoch - _endsAt!) / 1000)
          .floor();
      if (seconds >= 0 && seconds != state.totalTime) {
        state = state.copyWith(totalTime: seconds, timeLeft: 0);
      }
      return;
    }
    final milliseconds = _endsAt! - _now().millisecondsSinceEpoch;
    final seconds = milliseconds <= 0 ? 0 : (milliseconds / 1000).ceil();
    if (seconds != state.timeLeft) state = state.copyWith(timeLeft: seconds);
    if (seconds == 0) _onTimerComplete();
  }

  void pauseTimer() {
    if (state.state != TimerState.running) return;
    _syncWithClock();
    if (state.state != TimerState.running) return;
    _timer?.cancel();
    _endsAt = null;
    state = state.copyWith(state: TimerState.paused);
    _persistSnapshot();
    unawaited(_cancelEndReminder());
    _updateKeepAlive();
  }

  void resumeTimer() {
    if (state.state == TimerState.paused) {
      if (state.isFlexible) {
        final now = _now().millisecondsSinceEpoch;
        _endsAt = now - state.totalTime * 1000;
        state = state.copyWith(state: TimerState.running);
        _persistSnapshot();
        _startTicker();
      } else {
        startTimer();
      }
    }
  }

  void toggleTimer() {
    state.state == TimerState.running ? pauseTimer() : resumeTimer();
  }

  void resetTimer() {
    _timer?.cancel();
    final duration = _durationFor(state.sessionType);
    _startedAt = null;
    _endsAt = null;
    _completing = false;
    state = state.copyWith(
      timeLeft: state.isFlexible ? 0 : duration,
      totalTime: state.isFlexible ? 0 : duration,
      state: TimerState.idle,
      clearLastSession: true,
    );
    _clearSnapshot();
    unawaited(_cancelEndReminder());
    _updateKeepAlive();
  }

  int _durationFor(SessionType type) => type == SessionType.focus
      ? _settingsRepo.focusDuration * 60
      : type == SessionType.shortBreak
      ? _settingsRepo.breakDuration * 60
      : _settingsRepo.longBreakDuration * 60;

  void abandonSession() {
    resetTimer();
    state = state.copyWith(clearTask: true, clearSubject: true);
  }

  Future<void> _onTimerComplete() async {
    if (_completing || state.state != TimerState.running) return;
    _completing = true;
    _timer?.cancel();
    final completedType = state.sessionType;
    state = state.copyWith(timeLeft: 0, state: TimerState.completed);
    // 预排提醒已在结束时刻由系统送达（或已过期望时刻），这里撤销避免残留
    await _cancelEndReminder();
    // 会话落库成功后才写 completed 快照：若在两者之间被杀进程，磁盘快照仍是
    // running + 已过的结束时刻，重启后墙钟校时会立即重新触发完成，避免丢单；
    // 会话 id 由开始时间派生，重触发时覆盖同一条记录，不会重复计数。
    if (completedType == SessionType.focus && _startedAt != null) {
      final session = FocusSession(
        id: 'focus-countdown-${_startedAt!}',
        taskId: state.currentTask?.id,
        taskTitle: state.currentTask?.title ?? state.currentSubject,
        subject: state.currentTask?.subject ?? state.currentSubject ?? '其他',
        startTime: _startedAt!,
        duration: state.totalTime,
        type: 'focus',
        timerMode: 'countdown',
        dateKey: _dateKey(DateTime.fromMillisecondsSinceEpoch(_startedAt!)),
      );
      // 落库失败不卡死计时器：记录日志后继续走完清理，损失单条专注记录。
      try {
        await _taskRepo.addSession(session);
        _onSessionRecorded?.call();
        state = state.copyWith(
          completedSessions: state.completedSessions + 1,
          lastCompletedSessionId: session.id,
          lastCompletedSessionNote: '',
        );
      } catch (e) {
        debugPrint('专注会话落库失败，本次专注记录丢失：$e');
      }
    }
    await _persistSnapshot();
    try {
      await _feedbackService?.notifySessionCompleted(
        isFocusSession: completedType == SessionType.focus,
        notificationsEnabled: _settingsRepo.notificationEnabled,
        vibrationEnabled: _settingsRepo.vibrationEnabled,
      );
    } catch (e) {
      debugPrint('会话完成反馈失败：$e');
    }
    _startedAt = null;
    _endsAt = null;
    _completing = false;
    await _persistSnapshot();
    _updateKeepAlive();
    if (!mounted) return;
    if (completedType == SessionType.focus && _settingsRepo.autoStartBreak) {
      startBreak(startImmediately: true);
    } else if (completedType != SessionType.focus &&
        _settingsRepo.autoStartNextFocus) {
      switchToFocus(startImmediately: true);
    }
  }

  String _dateKey(DateTime date) =>
      "${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}";

  void startBreak({bool startImmediately = false}) {
    if (state.sessionType != SessionType.focus ||
        state.state != TimerState.completed)
      return;
    final interval = _settingsRepo.longBreakInterval;
    final isLong =
        interval > 0 &&
        state.completedSessions > 0 &&
        state.completedSessions % interval == 0;
    _prepareSession(
      isLong ? SessionType.longBreak : SessionType.shortBreak,
      clearTask: false,
    );
    if (startImmediately) startTimer();
  }

  void switchToFocus({bool startImmediately = false}) {
    if (state.sessionType == SessionType.focus &&
        state.state == TimerState.running)
      return;
    _prepareSession(SessionType.focus, clearTask: false);
    if (startImmediately) startTimer();
  }

  void _prepareSession(SessionType type, {required bool clearTask}) {
    _timer?.cancel();
    _startedAt = null;
    _endsAt = null;
    _completing = false;
    final duration = _durationFor(type);
    state = state.copyWith(
      timeLeft: duration,
      totalTime: duration,
      state: TimerState.idle,
      sessionType: type,
      clearTask: clearTask,
      clearLastSession: type == SessionType.focus,
    );
    _persistSnapshot();
  }

  void setFocusTimerMode(FocusTimerMode mode) {
    if (state.state != TimerState.idle ||
        state.sessionType != SessionType.focus)
      return;
    if (state.focusTimerMode == mode) return;
    final seconds = mode == FocusTimerMode.stopwatch
        ? 0
        : _settingsRepo.focusDuration * 60;
    state = state.copyWith(
      focusTimerMode: mode,
      timeLeft: seconds,
      totalTime: seconds,
    );
    _persistSnapshot();
  }

  Future<bool> finishFlexibleSession() async {
    if (!state.isFlexible ||
        state.sessionType != SessionType.focus ||
        (state.state != TimerState.running &&
            state.state != TimerState.paused) ||
        _completing) {
      return false;
    }
    if (state.state == TimerState.running) _syncWithClock();
    final duration = state.totalTime;
    if (duration <= 0 || _startedAt == null) return false;
    _completing = true;
    _timer?.cancel();
    final session = FocusSession(
      id: 'focus-stopwatch-${_startedAt!}',
      taskId: state.currentTask?.id,
      taskTitle: state.currentTask?.title ?? state.currentSubject,
      subject: state.currentTask?.subject ?? state.currentSubject ?? '其他',
      startTime: _startedAt!,
      duration: duration,
      type: 'focus',
      timerMode: 'stopwatch',
      dateKey: _dateKey(DateTime.fromMillisecondsSinceEpoch(_startedAt!)),
    );
    // 落库失败时保留会话现场并返回 false：不清快照、不重置 _completing 之外的
    // 运行状态，用户可再次点击结束重试，避免静默丢失灵活时长记录。
    try {
      await _taskRepo.addSession(session);
    } catch (e) {
      debugPrint('灵活专注会话落库失败：$e');
      _completing = false;
      return false;
    }
    _onSessionRecorded?.call();
    _timer?.cancel();
    _startedAt = null;
    _endsAt = null;
    _completing = false;
    state = state.copyWith(
      timeLeft: 0,
      totalTime: 0,
      state: TimerState.idle,
      lastCompletedSessionId: session.id,
      lastCompletedSessionNote: '',
    );
    await _clearSnapshot();
    unawaited(_cancelEndReminder());
    _updateKeepAlive();
    return true;
  }

  Future<void> saveLastSessionNote(String note) async {
    final sessionId = state.lastCompletedSessionId;
    if (sessionId == null) return;
    final trimmed = note.trim();
    await _taskRepo.updateSessionNote(sessionId, trimmed);
    state = state.copyWith(lastCompletedSessionNote: trimmed);
    _onSessionRecorded?.call();
    await _persistSnapshot();
  }

  void setDuration(int minutes) {
    if (state.state != TimerState.idle || minutes <= 0) return;
    state = state.copyWith(timeLeft: minutes * 60, totalTime: minutes * 60);
    _persistSnapshot();
  }
}
