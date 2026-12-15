import 'package:flutter/foundation.dart';

import '../../core/network/api_exception.dart';
import '../../core/result/result.dart';
import '../task/background_tasks.dart';
import '../utils/notify.dart';
import 'swr_cache.dart';

/// Trạng thái tải dữ liệu của 1 màn: chưa có gì / đang tải / có dữ liệu / lỗi. [refreshing] = có dữ liệu mà đang làm mới.
@immutable
class LoadState<T> {
  const LoadState({this.data, this.error, this.loading = false, this.loaded = false});
  final T? data;
  final ApiException? error;
  final bool loading;

  /// Đã tải xong ít nhất 1 lần (chỉ khi đó mới được nói "không có dữ liệu").
  final bool loaded;

  bool get hasData => data != null;
  bool get firstLoad => loading && !hasData;
  bool get refreshing => loading && hasData;
}

/// Tải dữ liệu cho 1 màn: giữ [LoadState], hiện cache ngay (nếu có [cacheKey]) rồi làm mới nền.
/// Chạy qua [BackgroundTasks] (silent) nên thanh mảnh trên cùng hiện khi đang tải.
class AsyncLoader<T> extends ChangeNotifier implements ValueListenable<LoadState<T>> {
  AsyncLoader(this._fetch, {this.cacheKey, this.cache, this.tasks, this.label = 'Tải dữ liệu'}) {
    final cached = cacheKey == null ? null : cache?.peek<T>(cacheKey!);
    if (cached != null) _state = LoadState<T>(data: cached, loaded: true);
  }

  final Future<Result<T>> Function() _fetch;
  final String? cacheKey;
  final SwrCache? cache;
  final BackgroundTasks? tasks;
  final String label;

  LoadState<T> _state = LoadState<T>();
  bool _disposed = false;
  int _gen = 0;

  @override
  LoadState<T> get value => _state;
  T? get data => _state.data;

  void _set(LoadState<T> s) {
    _state = s;
    // load() thường được gọi ở initState (đang build) → hoãn báo tới cuối frame.
    notifyOutsideBuild(() {
      if (!_disposed) notifyListeners();
    });
  }

  /// Tải (lần đầu) hoặc làm mới (giữ dữ liệu đang hiện). Lần gọi mới hơn thắng nếu chồng nhau.
  Future<void> load() async {
    final gen = ++_gen;
    _set(LoadState<T>(data: _state.data, loading: true, loaded: _state.loaded));
    final t = tasks;
    final r = t == null ? await _fetch() : await t.run<T>(label, (_) => _fetch(), silent: true);
    if (_disposed || gen != _gen) return;
    switch (r) {
      case Ok(:final value):
        if (cacheKey != null) cache?.put(cacheKey!, value);
        _set(LoadState<T>(data: value, loaded: true));
      case Err(:final error):
        _set(LoadState<T>(data: _state.data, error: error, loaded: true));
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
