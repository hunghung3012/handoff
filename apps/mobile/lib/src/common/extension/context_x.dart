import 'package:flutter/material.dart';

extension AppContextX on BuildContext {
  /// SnackBar ngắn (thay cho hàm _toast lặp lại ở từng màn).
  void toast(String message) => ScaffoldMessenger.of(this).showSnackBar(SnackBar(content: Text(message)));
}
