import 'package:flutter/material.dart';

import '../ai_pending_switcher.dart';
import '../ai_progress_steps.dart';
import '../ai_skeletons.dart';
import '../ai_streaming_text.dart';
import '../ai_thinking_panel.dart';
import 'ai_message_bubble.dart';
import 'ai_typing_indicator.dart';

/// C6 [4]: trạng thái chỉ đọc để widget dùng chung không phụ thuộc feature hay socket.
abstract interface class AiTurnState implements Listenable {
  bool get active;
  List<AiStep> get steps;
  String get thinking;
  int? get thinkingSeconds;
  String get text;
  Set<String> get pending;
  bool get done;
  String? get blockedMessage;
}

/// C6 [4]: từ ba chấm đến nội dung tạm của lượt chat hoặc nhập vật liệu.
class AiLiveTurn extends StatelessWidget {
  const AiLiveTurn({super.key, required this.turn, this.typingLabel});

  final AiTurnState turn;
  final String? typingLabel;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: turn,
    builder: (_, _) {
      if (!turn.active) return const SizedBox.shrink();
      // Bỏ cả switcher để không giữ chữ tạm trong 250 ms chuyển cảnh.
      if (turn.blockedMessage case final message?) {
        return AiMessageBubble(text: message);
      }
      final content = <Widget>[
        if (turn.steps.isNotEmpty) AiProgressSteps(steps: turn.steps),
        if (turn.thinking.isNotEmpty) AiThinkingPanel(text: turn.thinking, seconds: turn.thinkingSeconds),
        if (turn.text.isNotEmpty) AiStreamingText(text: turn.text, streaming: !turn.done),
        if (turn.pending.contains('materials')) const AiSkeletonTable(rows: 3, action: true),
        if (turn.pending.contains('import_table'))
          const AiSkeletonTable(text: 'Đang dựng bảng vật liệu…', columns: [0.10, 0.42, 0.20, 0.16]),
        if (turn.pending.contains('inquiry')) const AiSkeletonChoices(),
      ];
      return AiPendingSwitcher(
        child: content.isEmpty ? AiTypingIndicator(label: typingLabel) : AiMessageBubble(children: content),
      );
    },
  );
}
