/// F1 [7]: việc thợ chèn vào báo giá, tách khỏi các dòng có giá.
class FreeTask {
  const FreeTask({required this.id, required this.name, required this.days, required this.kind});

  final String id;
  final String name;
  final int days;
  final String kind;

  String get ref => 'free:$id';

  factory FreeTask.fromJson(Map<String, dynamic> json) =>
      FreeTask(id: json['id'], name: json['name'], days: json['days'], kind: json['kind']);

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'days': days, 'kind': kind};
}

/// F1 [7]: tuỳ chọn trong terms.schedule. Không lưu ngày xong gợi ý vào điều khoản.
class ScheduleOptions {
  const ScheduleOptions({
    required this.workers,
    this.workSunday = false,
    this.order,
    this.days = const {},
    this.workersByRef = const {},
    this.freeTasks = const [],
  });

  final int workers;
  final bool workSunday;
  final List<String>? order;
  final Map<String, int> days;
  final Map<String, int> workersByRef;
  final List<FreeTask> freeTasks;

  factory ScheduleOptions.fromJson(Map<String, dynamic> json) => ScheduleOptions(
    workers: json['workers'],
    workSunday: json['workSunday'] == true,
    order: (json['order'] as List?)?.cast<String>(),
    days: (json['days'] as Map?)?.cast<String, int>() ?? const {},
    workersByRef: (json['workersByRef'] as Map?)?.cast<String, int>() ?? const {},
    freeTasks: [for (final task in json['freeTasks'] ?? const []) FreeTask.fromJson(task)],
  );

  Map<String, dynamic> toJson() => {
    'workers': workers,
    'workSunday': workSunday,
    'order': ?order,
    if (days.isNotEmpty) 'days': days,
    if (workersByRef.isNotEmpty) 'workersByRef': workersByRef,
    'freeTasks': [for (final task in freeTasks) task.toJson()],
  };
}

/// F1 [7]: đếm ngày làm trong khoảng ngày báo giá, kể cả hai đầu, không cộng trùng ngày của nhiều việc.
int? quoteWorkDays(Map<String, dynamic> terms) {
  final options = terms['schedule'];
  if (options is! Map) return null;
  final first = DateTime.tryParse("${terms['startDate']}T00:00:00Z");
  final last = DateTime.tryParse("${terms['endDate']}T00:00:00Z");
  if (first == null || last == null || last.isBefore(first)) return null;
  final count = last.difference(first).inDays + 1;
  if (options['workSunday'] == true) return count;
  return count - ((first.weekday - 1 + count) ~/ 7);
}

/// F1 [7]: bản xem thử có ref và workDays. Thanh đã lưu có thêm id, nguồn và tình trạng.
class ScheduleTask {
  const ScheduleTask({
    required this.ref,
    required this.name,
    required this.start,
    required this.end,
    required this.workers,
    required this.kind,
    required this.dayKind,
    required this.basis,
    this.laborCong,
    this.workDays,
    this.id,
    this.lineIndex,
    this.changeOrderId,
    this.percent = 0,
    this.done = false,
    this.status,
  });

  final String ref, name, start, end, kind, dayKind, basis;
  final int workers;
  final int? workDays, lineIndex;
  final String? id, changeOrderId, laborCong, status;
  final num percent;
  final bool done;

  factory ScheduleTask.fromJson(Map<String, dynamic> json) {
    final ref = json['ref'] as String;
    final saved = json['id'] != null;
    return ScheduleTask(
      ref: ref,
      id: json['id'],
      name: json['name'],
      start: json['start'],
      end: json['end'],
      workers: json['workers'],
      workDays: json['workDays'],
      laborCong: json['laborCong'],
      basis: json['basis'],
      kind: saved ? json['kind'] : ref.split(':').first,
      dayKind: saved ? json['dayKind'] : json['kind'],
      lineIndex: json['lineIndex'] ?? (ref.startsWith('line:') ? int.tryParse(ref.substring(5)) : null),
      changeOrderId: json['changeOrderId'],
      status: json['status'],
      percent: json['percent'] ?? 0,
      done: json['done'] == true,
    );
  }

  Map<String, dynamic> toDraftJson() => {
    'ref': ref,
    'start': start,
    'end': end,
    'workers': workers,
    if (kind == 'free') ...{'name': name, 'kind': dayKind},
  };
}

/// F1 [7]: kết quả xem thử, gồm các ref được gateway điều chỉnh khi đổi dự toán.
class SchedulePreview {
  SchedulePreview.fromJson(Map<String, dynamic> json)
    : tasks = [for (final t in json['tasks']) ScheduleTask.fromJson(t)],
      endDate = json['endDate'],
      removedRefs = (json['removedRefs'] as List? ?? const []).cast<String>(),
      addedRefs = (json['addedRefs'] as List? ?? const []).cast<String>();

  final List<ScheduleTask> tasks;
  final String endDate;
  final List<String> removedRefs, addedRefs;
}

/// F1 [7]: phản hồi dùng chung cho lịch đã lưu. Không có lịch khi schedule là null.
class ProjectSchedule {
  ProjectSchedule.fromJson(Map<String, dynamic> json)
    : id = json['schedule']['id'],
      projectId = json['schedule']['projectId'],
      quoteId = json['schedule']['quoteId'],
      revision = json['schedule']['revision'],
      workers = json['schedule']['workers'],
      workSunday = json['schedule']['workSunday'],
      tasks = [for (final t in json['schedule']['tasks']) ScheduleTask.fromJson(t)],
      unscheduledChangeOrders = (json['unscheduledChangeOrders'] as List? ?? const []).cast<Map<String, dynamic>>();

  final String id, projectId, quoteId;
  final int workers, revision;
  final bool workSunday;
  final List<ScheduleTask> tasks;
  final List<Map<String, dynamic>> unscheduledChangeOrders;
}
