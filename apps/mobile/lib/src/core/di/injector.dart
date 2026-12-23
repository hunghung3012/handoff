import 'package:get_it/get_it.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../features/acceptance/acceptance_tab.dart';
import '../../features/catalog/data/catalog_repository.dart';
import '../../features/change_orders/change_orders_tab.dart';
import '../../features/clients/data/clients_repository.dart';
import '../../features/invites/data/invites_repository.dart';
import '../../features/estimates/data/estimates_repository.dart';
import '../../features/market/data/market_repository.dart';
import '../../features/payments/data/payments_repository.dart';
import '../../features/profile/profile_screen.dart';
import '../../features/projects/data/projects_repository.dart';
import '../../features/quotes/data/quotes_repository.dart';
import '../../features/room_conditions/data/room_conditions_repository.dart';
import '../../features/rooms/data/rooms_repository.dart';
import '../../features/shops/data/saved_shops_repository.dart';
import '../../features/shops/data/shops_repository.dart';
import '../../features/previews/data/previews_repository.dart';
import '../../features/assistant/data/assistant_repository.dart';
import '../../features/acceptance/warranty_section.dart';
import '../../features/acceptance/review_section.dart';
import '../../features/admin/admin_prices_screen.dart';
import '../photos/project_photos_repository.dart';
import '../../common/state/swr_cache.dart';
import '../../common/task/background_tasks.dart';
import '../auth/firebase_auth_service.dart';
import '../config/app_config.dart';
import '../maps/maps.dart';
import '../../features/direct_chat/data/chat_socket.dart';
import '../../features/direct_chat/data/direct_chat_repository.dart';
import '../../features/direct_chat/presentation/chat_unread_cubit.dart';
import '../network/api_client.dart';
import '../session/session_cubit.dart';
import '../storage/key_value_store.dart';

final getIt = GetIt.instance;

/// Đăng ký phụ thuộc. Thêm feature mới: đăng ký repository ở đây.
Future<void> configureDependencies() async {
  final prefs = await SharedPreferences.getInstance();
  getIt
    ..registerSingleton<KeyValueStore>(PrefsKeyValueStore(prefs))
    // Trước SessionCubit: phiên hết hạn lúc mở app cần đăng xuất Firebase.
    ..registerSingleton(FirebaseAuthService())
    ..registerSingleton(SessionCubit(
      getIt(),
      maxAge: Duration(hours: AppConfig.sessionHours),
      // Hết phiên: đăng xuất cả Firebase, không thì app vẫn gửi ID token cũ.
      onExpire: AppConfig.authMode == 'firebase' ? () => getIt<FirebaseAuthService>().signOut() : null,
    ))
    // Tác vụ nền dùng chung (common/task): thanh tiến trình trên cùng + báo kết quả.
    ..registerSingleton(BackgroundTasks())
    // Cache đọc kiểu stale-while-revalidate (common/state); xoá sau mỗi lần ghi thành công.
    ..registerSingleton(SwrCache())
    ..registerSingleton(ApiClient(
      getIt(),
      AppConfig.authMode == 'firebase' ? () => getIt<FirebaseAuthService>().idToken() : null,
    )..onWrite = getIt<SwrCache>().clear)
    ..registerLazySingleton(() => ClientsRepository(getIt()))
    ..registerLazySingleton(() => ProjectsRepository(getIt()))
    ..registerLazySingleton(() => InvitesRepository(getIt()))
    ..registerLazySingleton(() => RoomsRepository(getIt()))
    ..registerLazySingleton(() => PreviewsRepository(getIt()))
    ..registerLazySingleton(() => RoomConditionsRepository(getIt()))
    ..registerLazySingleton(() => ProjectPhotosRepository(getIt()))
    ..registerLazySingleton(() => AdminRepository(getIt()))
    ..registerLazySingleton(() => WarrantyRepository(getIt()))
    ..registerLazySingleton(() => ReviewRepository(getIt()))
    ..registerLazySingleton(() => AssistantRepository(getIt()))
    ..registerLazySingleton(() => EstimatesRepository(getIt()))
    ..registerLazySingleton(() => CatalogRepository(getIt()))
    ..registerLazySingleton(() => QuotesRepository(getIt()))
    ..registerLazySingleton(() => PaymentsRepository(getIt()))
    ..registerLazySingleton(() => ChangeOrdersRepository(getIt()))
    ..registerLazySingleton(() => AcceptanceRepository(getIt()))
    ..registerLazySingleton(() => ProfileRepository(getIt()))
    ..registerLazySingleton(() => ShopsRepository(getIt()))
    ..registerLazySingleton(() => SavedShopsRepository(getIt()))
    ..registerLazySingleton(() => MarketRepository(getIt()))
    // E7 [6]: WebSocket chat (start sau đăng nhập, stop khi đăng xuất: ChatUnreadCubit lo).
    ..registerLazySingleton<ChatRealtime>(() => ChatSocket(getIt()))
    ..registerLazySingleton(() => DirectChatRepository(getIt()))
    ..registerLazySingleton(() => ChatUnreadCubit(getIt(), getIt()), dispose: (c) => c.close())
    // Bản đồ dùng chung (core/maps, ADR-0008).
    ..registerSingleton(MapConfig.fromEnvironment())
    ..registerLazySingleton<LocationService>(() => const GeolocatorLocationService())
    ..registerLazySingleton(() => GeocodingRepository(getIt()));
}
