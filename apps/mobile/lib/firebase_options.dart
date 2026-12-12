// TẠM: file này được `flutterfire configure` sinh lại với cấu hình thật của project Firebase.
// Xem docs/setup/firebase.md. Chỉ dùng khi chạy với --dart-define AUTH_MODE=firebase.
import 'package:firebase_core/firebase_core.dart';

class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform => throw UnsupportedError(
        'Chưa cấu hình Firebase: chạy `flutterfire configure` (docs/setup/firebase.md) hoặc dùng AUTH_MODE=dev.',
      );
}
