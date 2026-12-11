/// Cấu hình đọc từ --dart-define. Không để secret ở đây (AGENTS.md luật 6).
class AppConfig {
  /// Web/desktop: http://localhost:8080. Android emulator: http://10.0.2.2:8080
  static const apiBaseUrl = String.fromEnvironment('API_BASE_URL', defaultValue: 'http://localhost:8080');

  /// dev: đăng nhập giả bằng header X-Dev-User. firebase: Firebase Auth (chưa nối).
  static const authMode = String.fromEnvironment('AUTH_MODE', defaultValue: 'dev');
}
