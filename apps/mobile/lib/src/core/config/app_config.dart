/// Cấu hình đọc từ --dart-define. Không để secret ở đây (AGENTS.md luật 6).
class AppConfig {
  /// Web/desktop: http://localhost:8080. Android emulator: http://10.0.2.2:8080
  static const apiBaseUrl = String.fromEnvironment('API_BASE_URL', defaultValue: 'http://localhost:8080');

  /// dev: đăng nhập giả bằng header X-Dev-User. firebase: Firebase Auth (chưa nối).
  static const authMode = String.fromEnvironment('AUTH_MODE', defaultValue: 'dev');

  /// Token Mapbox CÔNG KHAI (pk.*) cho ảnh nền bản đồ: --dart-define MAPBOX_PUBLIC_TOKEN=pk...
  /// Trống → dùng OpenStreetMap. Geocoding luôn qua gateway (token bí mật nếu có nằm ở server).
  static const mapboxPublicToken = String.fromEnvironment('MAPBOX_PUBLIC_TOKEN');

  /// Kiểu bản đồ Mapbox (owner/style), vd. mapbox/streets-v12, mapbox/satellite-streets-v12.
  static const mapboxStyle = String.fromEnvironment('MAPBOX_STYLE', defaultValue: 'mapbox/streets-v12');

  /// Bản đồ nhỏ trong thẻ xem trước địa điểm (chi tiết dự án, hồ sơ). Mặc định tắt; màn chọn vị trí luôn có bản đồ.
  static const mapPreview = bool.fromEnvironment('MAP_PREVIEW');

  /// Phiên đăng nhập giữ bao nhiêu giờ kể từ lúc đăng nhập (khớp SESSION_MAX_HOURS của gateway).
  static const sessionHours = int.fromEnvironment('SESSION_HOURS', defaultValue: 10);
}
