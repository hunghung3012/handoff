import 'dart:async';

import 'package:flutter/material.dart';

import 'async_loader.dart';

/// Trạng thái rỗng: minh hoạ + thông điệp + nút hành động (vd. "Thêm khu vực").
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.message,
    this.icon = Icons.inbox_outlined,
    this.actionLabel,
    this.onAction,
  });
  final String message;
  final IconData icon;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 48),
      child: Column(
        key: const Key('empty-state'),
        mainAxisSize: MainAxisSize.min,
        children: [
          CircleAvatar(
            radius: 36,
            backgroundColor: scheme.secondaryContainer,
            child: Icon(icon, size: 36, color: scheme.onSecondaryContainer),
          ),
          const SizedBox(height: 16),
          Text(message, textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodyLarge),
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(height: 16),
            FilledButton.tonal(onPressed: onAction, child: Text(actionLabel!)),
          ],
        ],
      ),
    );
  }
}

/// Lỗi tải (chưa có dữ liệu nào): thông điệp + Thử lại.
class ErrorState extends StatelessWidget {
  const ErrorState({super.key, required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 48),
    child: Column(
      key: const Key('error-state'),
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.cloud_off_outlined, size: 48, color: Theme.of(context).colorScheme.error),
        const SizedBox(height: 12),
        Text(message, textAlign: TextAlign.center),
        const SizedBox(height: 12),
        FilledButton.icon(onPressed: onRetry, icon: const Icon(Icons.refresh), label: const Text('Thử lại')),
      ],
    ),
  );
}

/// Hiện đúng trạng thái của [loader]:
/// - lần đầu đang tải → khung chờ [skeleton] (chỉ sau [skeletonDelay], tránh nháy khi tải nhanh);
/// - tải xong mà rỗng ([isEmpty]) → [empty]; KHÔNG bao giờ hiện "không có dữ liệu" khi chưa tải xong;
/// - lỗi khi chưa có dữ liệu → thông điệp + Thử lại; lỗi khi đã có dữ liệu → giữ nội dung + dải báo lỗi;
/// - đã có dữ liệu mà đang làm mới → giữ nội dung (thanh trên cùng báo đang tải), không nháy khung chờ.
/// Kéo xuống để làm mới ở mọi trạng thái (trừ khung chờ).
class AsyncView<T> extends StatelessWidget {
  const AsyncView({
    super.key,
    required this.loader,
    required this.builder,
    required this.skeleton,
    this.empty,
    this.isEmpty,
    this.skeletonDelay = const Duration(milliseconds: 150),
  });

  final AsyncLoader<T> loader;

  /// Nội dung khi có dữ liệu; nên là widget cuộn (ListView) để kéo làm mới.
  final Widget Function(BuildContext context, T data) builder;
  final Widget skeleton;
  final Widget? empty;
  final bool Function(T data)? isEmpty;
  final Duration skeletonDelay;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<LoadState<T>>(
    valueListenable: loader,
    builder: (context, s, _) {
      if (!s.hasData) {
        if (s.error != null && !s.loading) {
          return _scroll(ErrorState(message: s.error!.message, onRetry: loader.load));
        }
        return _Delayed(delay: skeletonDelay, child: skeleton);
      }
      final data = s.data as T;
      final content = (isEmpty?.call(data) ?? false) && empty != null ? _scroll(empty!) : builder(context, data);
      final body = RefreshIndicator(onRefresh: loader.load, child: content);
      if (s.error == null) return body;
      return Column(
        children: [
          MaterialBanner(
            key: const Key('error-banner'),
            content: Text('Không làm mới được: ${s.error!.message}'),
            actions: [TextButton(onPressed: loader.load, child: const Text('Thử lại'))],
          ),
          Expanded(child: body),
        ],
      );
    },
  );

  Widget _scroll(Widget child) => RefreshIndicator(
    onRefresh: loader.load,
    child: ListView(children: [child]),
  );
}

/// Chỉ hiện [child] sau [delay] (tải nhanh thì không bao giờ thấy khung chờ).
class _Delayed extends StatefulWidget {
  const _Delayed({required this.delay, required this.child});
  final Duration delay;
  final Widget child;
  @override
  State<_Delayed> createState() => _DelayedState();
}

class _DelayedState extends State<_Delayed> {
  Timer? _t;
  bool _show = false;

  @override
  void initState() {
    super.initState();
    if (widget.delay == Duration.zero) {
      _show = true;
    } else {
      _t = Timer(widget.delay, () => setState(() => _show = true));
    }
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _show ? widget.child : const SizedBox.shrink(key: Key('skeleton-wait'));
}
