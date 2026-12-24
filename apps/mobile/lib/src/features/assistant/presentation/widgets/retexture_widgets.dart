part of '../assistant_chat_screen.dart';

/// C5 [5]: chỉ cho chọn bề mặt và nội thất từ thẻ đã được gateway kiểm tra.
class _RoomOptions extends StatefulWidget {
  const _RoomOptions({
    super.key,
    required this.room,
    required this.photoId,
    required this.furniture,
    required this.proposal,
    required this.onRender,
    required this.onResize,
  });

  final RetextureRoom room;
  final String photoId;
  final List<String> furniture;
  final List<ProposalLine> proposal;
  final ValueChanged<RoomRenderOptions> onRender;
  final VoidCallback onResize;

  @override
  State<_RoomOptions> createState() => _RoomOptionsState();
}

class _RoomOptionsState extends State<_RoomOptions> with AutomaticKeepAliveClientMixin {
  static const _modes = {
    'keep_all': 'Giữ nguyên tất cả',
    'keep_some': 'Giữ một số',
    'remove_all': 'Bỏ hết (phòng trống)',
  };
  late Set<String> surfaces = widget.room.surfaces.toSet();
  String mode = 'keep_all';
  Set<String> keep = {};
  bool reviewing = false;

  @override
  bool get wantKeepAlive => true;

  String _surfaceLabel(String surface) {
    final names = {
      for (final item in widget.proposal)
        if (item.roomId == widget.room.id && item.surface == surface && item.material != null) item.material!.name,
    };
    return [surfaceVi[surface] ?? surface, ...names].join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final labels = {for (final s in widget.room.surfaces) s: _surfaceLabel(s)};
    final selected = widget.room.surfaces.where(surfaces.contains).toList();
    final some = mode == 'keep_some';
    final valid = selected.isNotEmpty && (!some || keep.isNotEmpty);
    final number = widget.room.photos.indexWhere((p) => p.id == widget.photoId) + 1;
    final heading = '${widget.room.name} · Ảnh $number';
    final modes = _modes.entries.where((e) => e.key != 'keep_some' || widget.furniture.isNotEmpty);
    return AiResultCard(
      title: reviewing ? 'Sẽ vẽ · $heading' : heading,
      icon: reviewing ? Icons.fact_check_outlined : Icons.tune,
      action: Wrap(
        spacing: 6.w,
        children: [
          FilledButton.icon(
            key: Key(reviewing ? 'render-room' : 'review-room'),
            style: FilledButton.styleFrom(backgroundColor: ColorName.primary),
            onPressed: !valid
                ? null
                : () {
                    if (reviewing) {
                      widget.onRender(
                        RoomRenderOptions(widget.photoId, selected, mode, some ? keep.toList() : const []),
                      );
                    } else {
                      setState(() => reviewing = true);
                      widget.onResize();
                    }
                  },
            icon: Icon(reviewing ? Icons.auto_awesome : Icons.check, size: 17.sp),
            label: Text(reviewing ? 'Vẽ ảnh' : 'Xem lại tuỳ chọn'),
          ),
          if (reviewing)
            TextButton(
              onPressed: () {
                setState(() => reviewing = false);
                widget.onResize();
              },
              child: const Text('Đổi tuỳ chọn'),
            ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 12.h,
        children: reviewing
            ? [
                for (final s in selected) AppText(labels[s]!, textAlign: TextAlign.left, fontSize: 14),
                AppText(some ? 'Giữ lại ${keep.join(', ')}' : _modes[mode]!, textAlign: TextAlign.left, fontSize: 14),
              ]
            : [
                AppText(
                  widget.furniture.isEmpty
                      ? 'AI chưa nhận ra món nội thất nào.'
                      : 'AI nhận ra ${widget.furniture.join(', ')}.',
                  fontSize: 13,
                  textColor: ColorName.gray55,
                  textAlign: TextAlign.left,
                ),
                AiQuestionBlock(
                  text: 'Đổi bề mặt nào?',
                  options: labels.values.toList(),
                  multi: true,
                  selected: {for (final s in selected) labels[s]!},
                  onChanged: (values) => setState(() {
                    surfaces = {
                      for (final e in labels.entries)
                        if (values.contains(e.value)) e.key,
                    };
                  }),
                ),
                AiQuestionBlock(
                  text: 'Xử lý nội thất thế nào?',
                  options: [for (final e in modes) e.value],
                  selected: {_modes[mode]!},
                  onChanged: (values) {
                    if (values.isEmpty) return;
                    setState(() => mode = modes.firstWhere((e) => values.contains(e.value)).key);
                    widget.onResize();
                  },
                ),
                if (some)
                  AiQuestionBlock(
                    text: 'Giữ lại những món nào?',
                    options: widget.furniture,
                    multi: true,
                    selected: keep,
                    onChanged: (values) => setState(() => keep = values),
                  ),
              ],
      ),
    );
  }
}

/// C5 [5]: chỉ gửi thay đổi khi thợ xác nhận, huỷ không gọi API tạo ảnh.
class _ConfirmEdit extends StatelessWidget {
  const _ConfirmEdit({required this.summary, required this.onConfirm, required this.onCancel});
  final String summary;
  final VoidCallback onConfirm;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) => AiResultCard(
    title: 'Sẽ chỉnh',
    icon: Icons.edit_outlined,
    action: Wrap(
      spacing: 8.w,
      children: [
        FilledButton.icon(
          key: const Key('confirm-room-edit'),
          style: FilledButton.styleFrom(backgroundColor: ColorName.primary),
          onPressed: onConfirm,
          icon: Icon(Icons.auto_awesome, size: 17.sp),
          label: const Text('Chỉnh ảnh'),
        ),
        TextButton(onPressed: onCancel, child: const Text('Huỷ')),
      ],
    ),
    child: AppText(summary, fontSize: 14, textAlign: TextAlign.left),
  );
}
