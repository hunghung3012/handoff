import 'dart:js_interop';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:web/web.dart' as web;

/// G4 [5]: Dio Web dùng XHR chờ hết phản hồi. Riêng SSE cần fetch để đọc ngay từng gói.
HttpClientAdapter paymentEventAdapter() => _FetchAdapter();

/// G4 [5]: một adapter cho một kết nối GET, đóng cùng lượt nghe của repository.
class _FetchAdapter implements HttpClientAdapter {
  final _abort = web.AbortController();

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    cancelFuture?.then((_) => close());
    final headers = web.Headers();
    options.headers.forEach((name, value) => headers.set(name, value.toString()));
    final response = await web.window
        .fetch(options.uri.toString().toJS, web.RequestInit(headers: headers, signal: _abort.signal))
        .toDart;
    final body = response.body;
    if (body == null) throw const FormatException('Không có luồng sự kiện thanh toán');
    return ResponseBody(_read(body), response.status, statusMessage: response.statusText, onClose: close);
  }

  Stream<Uint8List> _read(web.ReadableStream body) async* {
    final reader = web.ReadableStreamDefaultReader(body);
    try {
      while (true) {
        final chunk = await reader.read().toDart;
        if (chunk.done) break;
        yield (chunk.value as JSUint8Array).toDart;
      }
    } finally {
      reader.releaseLock();
    }
  }

  @override
  void close({bool force = false}) => _abort.abort();
}
