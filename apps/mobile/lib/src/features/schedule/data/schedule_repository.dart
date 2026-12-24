import '../../../core/network/api_client.dart';
import '../../../core/result/result.dart';
import '../domain/schedule.dart';

/// F1 [7]: chỉ gọi gateway. Xem thử không ghi lịch hay điều khoản báo giá.
class ScheduleRepository {
  ScheduleRepository(this._api);
  final ApiClient _api;

  Future<Result<SchedulePreview>> preview(String quoteId, String startDate, ScheduleOptions options) => _api.post(
    '/v1/quotes/$quoteId/schedule-preview',
    {'startDate': startDate, ...options.toJson()},
    (json) => SchedulePreview.fromJson(json),
  );

  Future<Result<ProjectSchedule?>> get(String projectId) => _api.get(
    '/v1/projects/$projectId/schedule',
    (json) => json['schedule'] == null ? null : ProjectSchedule.fromJson(json),
  );

  Future<Result<ProjectSchedule>> create(
    String projectId, {
    required String quoteId,
    required int workers,
    required bool workSunday,
    required List<ScheduleTask> tasks,
  }) => _api.post('/v1/projects/$projectId/schedule', {
    'quoteId': quoteId,
    'workers': workers,
    'workSunday': workSunday,
    'tasks': [for (final t in tasks) t.toDraftJson()],
  }, (json) => ProjectSchedule.fromJson(json));

  Future<Result<ProjectSchedule>> addTask(String projectId, Map<String, dynamic> task) =>
      _api.post('/v1/projects/$projectId/schedule/tasks', task, (json) => ProjectSchedule.fromJson(json));

  Future<Result<ProjectSchedule>> updateTask(String taskId, Map<String, dynamic> changes) =>
      _api.patch('/v1/schedule-tasks/$taskId', changes, (json) => ProjectSchedule.fromJson(json));

  /// ApiClient.delete bỏ body. Đọc lại lịch sau khi xoá thành công.
  Future<Result<ProjectSchedule?>> deleteTask(String projectId, String taskId) async {
    final result = await _api.delete('/v1/schedule-tasks/$taskId');
    if (result case Err(:final error)) return Err(error);
    return get(projectId);
  }
}
