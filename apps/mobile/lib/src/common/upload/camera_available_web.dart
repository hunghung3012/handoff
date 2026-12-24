import 'dart:js_interop';

import 'package:flutter/foundation.dart';
import 'package:web/web.dart' as web;

/// F1 [2]: chỉ hiện nút chụp khi trình duyệt liệt kê được camera, không xin quyền lúc mở tab.
Future<bool> cameraAvailable() async {
  if (!web.window.isSecureContext) return false;
  try {
    final devices = await web.window.navigator.mediaDevices.enumerateDevices().toDart;
    return devices.toDart.any((device) => device.kind == 'videoinput');
  } catch (error) {
    debugPrint('Không kiểm tra được camera: $error');
    return false;
  }
}
