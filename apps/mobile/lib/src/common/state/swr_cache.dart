/// Cache trong bộ nhớ kiểu stale-while-revalidate: màn mở lại hiện ngay dữ liệu cũ rồi làm mới nền.
/// Khoá theo phạm vi dữ liệu (vd. `rooms:<projectId>`). Xoá hết sau mỗi lần ghi thành công qua ApiClient
/// (đơn giản, luôn đúng: không bao giờ hiện dữ liệu cũ sau khi chính mình vừa sửa).
class SwrCache {
  final _m = <String, Object?>{};

  bool has(String key) => _m.containsKey(key);
  T? peek<T>(String key) => _m[key] as T?;
  void put(String key, Object? value) => _m[key] = value;
  void invalidate(String key) => _m.remove(key);
  void clear() => _m.clear();
  int get length => _m.length;
}
