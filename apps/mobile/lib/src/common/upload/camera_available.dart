import 'package:flutter/foundation.dart';

/// F1 [2]: image_picker hỗ trợ chụp trực tiếp trên Android và iOS.
Future<bool> cameraAvailable() async =>
    defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS;
