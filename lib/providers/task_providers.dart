import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/task_models.dart';
import '../services/task_service.dart';

final taskServiceProvider = Provider<TaskService>((ref) => TaskService());

final todayTasksProvider = FutureProvider<
    ({List<TaskViewItem> overdue, List<TaskViewItem> todayTasks})>((ref) async {
  return ref.watch(taskServiceProvider).getTasksForDate(DateTime.now());
});

final todayTaskSummaryProvider =
    FutureProvider<({int completed, int total, int overdueCount})>((ref) async {
  return ref.watch(taskServiceProvider).getTodaySummary();
});

final taskCategoriesProvider = FutureProvider<List<String>>((ref) async {
  return ref.watch(taskServiceProvider).getCategories();
});
