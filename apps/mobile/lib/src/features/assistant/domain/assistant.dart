/// C5: hội thoại trợ lý vật liệu. Giá chỉ hiển thị từ catalog (gateway tra lại), app không tính tiền.
library;

import '../../../core/photos/project_photos_repository.dart';
import '../../catalog/domain/material.dart';

const surfaceVi = {'floor': 'Sàn', 'wall': 'Tường', 'ceiling': 'Trần'};

/// 1 dòng vật liệu đề xuất: khu vực · bề mặt · công việc · tài nguyên → sản phẩm.
class ProposalLine {
  const ProposalLine({
    required this.roomId,
    required this.surface,
    required this.work,
    required this.resourceId,
    this.room,
    this.material,
    this.reason,
    this.editedByUser = false,
    this.alternatives = const [],
  });

  final String roomId;
  final String? room;
  final String surface;
  final String work;
  final String resourceId;
  final MaterialItem? material;
  final String? reason;
  final bool editedByUser;
  final List<MaterialItem> alternatives;

  String get key => '$roomId:$surface:$work:$resourceId';

  factory ProposalLine.fromJson(Json j) => ProposalLine(
        roomId: j['roomId'] as String,
        room: j['room'] as String?,
        surface: j['surface'] as String,
        work: j['work'] as String,
        resourceId: j['resourceId'] as String,
        material: j['material'] is Json ? MaterialItem.fromJson(j['material'] as Json) : null,
        reason: j['reason'] as String?,
        editedByUser: j['editedByUser'] == true,
        alternatives: [for (final a in (j['alternativeMaterials'] as List? ?? const [])) MaterialItem.fromJson(a as Json)],
      );

  ProposalLine withMaterial(MaterialItem m) => ProposalLine(
        roomId: roomId, room: room, surface: surface, work: work, resourceId: resourceId, material: m,
        reason: reason, editedByUser: true, alternatives: alternatives,
      );

  /// Gửi PUT /proposal (gateway kiểm lại và tự đánh dấu dòng thợ đổi).
  Json toJson() => {
        'roomId': roomId,
        'surface': surface,
        'work': work,
        'resourceId': resourceId,
        if (material != null) ...(material!.custom ? {'contractorMaterialId': material!.id} : {'materialId': material!.id}),
        'reason': ?reason,
        if (alternatives.isNotEmpty) 'alternatives': [for (final a in alternatives) a.id],
      };
}

/// C5 [4]: câu hỏi gợi ý nhanh; [multi] cho phép chọn nhiều đáp án trước khi gửi gộp.
class Question {
  const Question(this.id, this.text, this.options, {this.multi = false});
  final String id;
  final String text;
  final List<String> options;
  final bool multi;
}

/// Nội dung tin nhắn của trợ lý (giống chat_content của app cũ: text / inquiry / …).
sealed class Content {
  const Content();

  static Content? fromJson(Json j) => switch (j['type']) {
        'text' => TextContent(j['text'] as String),
        'observation' => ObservationContent(j['text'] as String),
        'inquiry' => InquiryContent([
            for (final q in (j['questions'] as List).cast<Json>())
              Question(
                q['id'] as String,
                q['text'] as String,
                [for (final o in q['options'] as List) o as String],
                multi: q['multi'] == true,
              ),
          ]),
        'materials' => MaterialsContent(
            [for (final i in (j['items'] as List).cast<Json>()) ProposalLine.fromJson(i)],
            [for (final d in j['dropped'] as List? ?? const []) d as String],
          ),
        'image_offer' => ImageOfferContent([for (final o in j['options'] as List) o as String]),
        'retexture_setup' => RetextureSetupContent.fromJson(j),
        'retexture_edit_confirm' => EditConfirmContent(j['summary'] as String, (j['changes'] as List).cast<Json>()),
        'image' => ImageContent.fromJson(j),
        _ => null,
      };
}

class TextContent extends Content {
  const TextContent(this.text);
  final String text;
}

class ObservationContent extends Content {
  const ObservationContent(this.text);
  final String text;
}

class InquiryContent extends Content {
  const InquiryContent(this.questions);
  final List<Question> questions;
}

class MaterialsContent extends Content {
  const MaterialsContent(this.items, this.dropped);
  final List<ProposalLine> items;
  final List<String> dropped;
}

class ImageOfferContent extends Content {
  const ImageOfferContent(this.options);
  final List<String> options;
}

/// C5 [5]: danh sách ảnh và bề mặt gateway cho phép chọn theo phòng.
class RetextureRoom {
  RetextureRoom.fromJson(Json j)
    : id = j['roomId'] as String,
      name = j['name'] as String,
      photos = AttachedPhoto.listFrom(j['photos']),
      surfaces = (j['surfaces'] as List).cast<String>();

  final String id;
  final String name;
  final List<AttachedPhoto> photos;
  final List<String> surfaces;
}

/// C5 [5]: lần đầu chọn ảnh, sau inspect có thêm nội thất của đúng ảnh đã chọn.
class RetextureSetupContent extends Content {
  RetextureSetupContent.fromJson(Json j)
    : rooms = [for (final r in (j['rooms'] as List).cast<Json>()) RetextureRoom.fromJson(r)],
      photoId = j['photoId'] as String?,
      furniture = ((j['inspect'] as Json?)?['furniture'] as List?)?.cast<String>();

  final List<RetextureRoom> rooms;
  final String? photoId;
  final List<String>? furniture;
  RetextureRoom? get selected => rooms.where((r) => r.photos.any((p) => p.id == photoId)).firstOrNull;
}

/// C5 [5]: chuyển nguyên chỉ dẫn đã kiểm sang bước xác nhận, không gửi lại câu thợ gõ.
class EditConfirmContent extends Content {
  const EditConfirmContent(this.summary, this.changes);
  final String summary;
  final List<Json> changes;
}

/// C5 [5]: lưu cấu hình lần vẽ đầu để vẽ lại bằng cùng tuỳ chọn.
class RoomRenderOptions {
  const RoomRenderOptions(this.photoId, this.surfaces, this.mode, this.keep);
  final String photoId;
  final List<String> surfaces;
  final String mode;
  final List<String> keep;

  Json toJson() => {
    'photoId': photoId,
    'surfaces': surfaces,
    'furniture': {'mode': mode, 'keep': keep},
  };
}

/// C5 [5]: giữ tương thích ảnh minh hoạ cũ chưa có status và sourceImage.
class ImageContent extends Content {
  const ImageContent(this.image, this.caption, this.placeholder, {
    this.status, this.source, this.sourcePhotoId, this.baseImagePhotoId, this.options,
    this.changes, this.error, this.promptVersion,
  });
  final AttachedPhoto? image;
  final String caption;
  final bool placeholder;
  final String? status;
  final AttachedPhoto? source;
  final String? sourcePhotoId;
  final String? baseImagePhotoId;
  final RoomRenderOptions? options;
  final List<Json>? changes;
  final String? error;
  final String? promptVersion;

  factory ImageContent.fromJson(Json j) {
    final f = j['furniture'] as Json?;
    final id = j['sourcePhotoId'] as String?;
    return ImageContent(
      AttachedPhoto.maybe(j['image']), j['caption'] as String? ?? '', j['placeholder'] == true,
      status: j['status'] as String?,
      source: AttachedPhoto.maybe(j['sourceImage']),
      sourcePhotoId: id,
      baseImagePhotoId: j['baseImagePhotoId'] as String?,
      changes: (j['changes'] as List?)?.cast<Json>(),
      options: f == null || id == null ? null : RoomRenderOptions(
        id, (j['surfaces'] as List).cast<String>(), f['mode'] as String, (f['keep'] as List? ?? const []).cast<String>(),
      ),
      error: j['error'] as String?,
      promptVersion: j['promptVersion'] as String?,
    );
  }
}

class ChatMessage {
  const ChatMessage({required this.id, required this.isUser, this.text, this.photo, this.event, this.contents = const []});
  final String id;
  final bool isUser;
  final String? text;
  final AttachedPhoto? photo;
  final String? event;
  final List<Content> contents;

  factory ChatMessage.fromJson(Json j) => ChatMessage(
        id: j['id'] as String,
        isUser: j['role'] == 'user',
        text: j['text'] as String?,
        photo: AttachedPhoto.maybe(j['photo']),
        event: j['event'] as String?,
        contents: [for (final c in (j['contents'] as List? ?? const []).cast<Json>()) ?Content.fromJson(c)],
      );
}

class Conversation {
  const Conversation({
    required this.id,
    required this.status,
    required this.stage,
    required this.messages,
    required this.proposal,
    this.title,
    this.createdAt,
    this.updatedAt,
  });
  final String id;
  final String? title;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  /// active | finalized
  final String status;

  /// gather | review | offer_image | done
  final String stage;
  final List<ChatMessage> messages;
  final List<ProposalLine> proposal;

  bool get finalized => status == 'finalized';
  Iterable<ImageContent> get images => messages.expand((m) => m.contents.whereType<ImageContent>());
  bool get generating => images.any((x) => x.status == 'generating');

  factory Conversation.fromJson(Json j) => Conversation(
        id: j['id'] as String,
        title: j['title'] as String?,
        status: j['status'] as String,
        stage: j['stage'] as String,
        messages: [for (final m in (j['messages'] as List).cast<Json>()) ChatMessage.fromJson(m)],
        proposal: [for (final i in (j['proposal'] as List).cast<Json>()) ProposalLine.fromJson(i)],
        createdAt: DateTime.tryParse('${j['createdAt']}'),
        updatedAt: DateTime.tryParse('${j['updatedAt'] ?? j['createdAt']}'),
      );

  /// Tin đầu của thợ (làm tên cuộc chat trong lịch sử khi chưa có tiêu đề).
  String? get firstUserText => messages.where((m) => m.isUser && (m.text ?? '').isNotEmpty).firstOrNull?.text;
}

/// Thợ bấm gì ở màn xem / sửa danh sách vật liệu (giống màn Review estimate của app cũ).
enum ProposalAction {
  /// Chỉ lưu thay đổi.
  save,

  /// Dùng danh sách để lập dự toán.
  apply,

  /// Chốt gửi khách xem.
  finalize,

  /// Tạo ảnh minh hoạ.
  image,
}

class ProposalEditorResult {
  const ProposalEditorResult(this.lines, this.action, {this.changed = false});
  final List<ProposalLine> lines;
  final ProposalAction action;

  /// Thợ đã sửa danh sách (cần lưu trước khi làm [action]).
  final bool changed;
}
