import 'package:dio/dio.dart';

/// G4 [5]: trên thiết bị, adapter mặc định của Dio đọc được từng gói SSE.
HttpClientAdapter paymentEventAdapter() => HttpClientAdapter();
