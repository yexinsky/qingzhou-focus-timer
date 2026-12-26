import 'package:hive/hive.dart';

part 'focus_session.g.dart';

@HiveType(typeId: 1)
class FocusSession extends HiveObject {
  @HiveField(0)
  final String id;
  @HiveField(1)
  final String? taskId;
  @HiveField(2)
  final String? taskTitle;
  @HiveField(3)
  final String subject;
  @HiveField(4)
  final int startTime;
  @HiveField(5)
  final int duration;
  @HiveField(6)
  final String type;
  @HiveField(7)
  final String dateKey;
  @HiveField(8, defaultValue: 'countdown')
  final String timerMode;
  @HiveField(9, defaultValue: '')
  final String note;

  FocusSession({
    required this.id,
    this.taskId,
    this.taskTitle,
    required this.subject,
    required this.startTime,
    required this.duration,
    required this.type,
    required this.dateKey,
    this.timerMode = 'countdown',
    this.note = '',
  });

  bool get isFlexible => timerMode == 'stopwatch';
  bool get isManual => timerMode == 'manual';

  FocusSession copyWith({
    String? id,
    String? taskId,
    String? taskTitle,
    String? subject,
    int? startTime,
    int? duration,
    String? type,
    String? dateKey,
    String? timerMode,
    String? note,
  }) => FocusSession(
    id: id ?? this.id,
    taskId: taskId ?? this.taskId,
    taskTitle: taskTitle ?? this.taskTitle,
    subject: subject ?? this.subject,
    startTime: startTime ?? this.startTime,
    duration: duration ?? this.duration,
    type: type ?? this.type,
    dateKey: dateKey ?? this.dateKey,
    timerMode: timerMode ?? this.timerMode,
    note: note ?? this.note,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'taskId': taskId,
    'taskTitle': taskTitle,
    'subject': subject,
    'startTime': startTime,
    'duration': duration,
    'type': type,
    'dateKey': dateKey,
    'timerMode': timerMode,
    'note': note,
  };

  factory FocusSession.fromJson(Map<String, dynamic> json) => FocusSession(
    id: json['id'] as String,
    taskId: json['taskId'] as String?,
    taskTitle: json['taskTitle'] as String?,
    subject: json['subject'] as String,
    startTime: json['startTime'] as int,
    duration: json['duration'] as int,
    type: json['type'] as String,
    dateKey: json['dateKey'] as String,
    timerMode: json['timerMode'] as String? ?? 'countdown',
    note: json['note'] as String? ?? '',
  );
}
