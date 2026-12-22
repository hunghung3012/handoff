import 'material.dart';

/// Số 13: 1 dòng vật liệu chuẩn bị nhập (server đã chuẩn hoá + kiểm nguồn giá).
class ImportRow {
  const ImportRow({
    required this.ref,
    required this.ok,
    this.name,
    this.categoryId,
    this.unit,
    this.unitPriceVnd,
    this.priceSource,
    this.code,
    this.brand,
    this.spec,
    this.color,
    this.origin,
    this.supplier,
    this.quotedAt,
    this.note,
    this.aiFilled = const [],
    this.issues = const [],
    this.notes = const [],
  });

  /// Vị trí trong file, dạng `bảng!R12`.
  final String ref;
  final bool ok;
  final String? name;
  final String? categoryId;
  final String? unit;
  final int? unitPriceVnd;

  /// document | user | catalog
  final String? priceSource;
  final String? code;
  final String? brand;
  final String? spec;
  final String? color;
  final String? origin;
  final String? supplier;
  final String? quotedAt;
  final String? note;

  /// Trường AI điền / sửa (không lấy nguyên văn từ file) → tô màu cho người dùng soát.
  final List<String> aiFilled;

  /// Lỗi chặn nhập.
  final List<String> issues;

  /// Lưu ý không chặn (AI bỏ giá không có nguồn…).
  final List<String> notes;

  /// "BG!R12" → "BG · dòng 12".
  String get where {
    final m = RegExp(r'^(.*)!R(\d+)$').firstMatch(ref);
    return m == null ? ref : '${m.group(1)} · dòng ${m.group(2)}';
  }

  factory ImportRow.fromJson(Json j) => ImportRow(
        ref: j['ref'] as String,
        ok: j['ok'] as bool? ?? false,
        name: j['name'] as String?,
        categoryId: j['categoryId'] as String?,
        unit: j['unit'] as String?,
        unitPriceVnd: (j['unitPriceVnd'] as num?)?.toInt(),
        priceSource: j['priceSource'] as String?,
        code: j['code'] as String?,
        brand: j['brand'] as String?,
        spec: j['spec'] as String?,
        color: j['color'] as String?,
        origin: j['origin'] as String?,
        supplier: j['supplier'] as String?,
        quotedAt: j['quotedAt'] as String?,
        note: j['note'] as String?,
        aiFilled: [for (final x in (j['aiFilled'] as List? ?? const [])) x as String],
        issues: [for (final x in (j['issues'] as List? ?? const [])) x as String],
        notes: [for (final x in (j['notes'] as List? ?? const [])) x as String],
      );
}

/// C6 [5]: vị trí dòng gốc do assistant kiểm tra, bảng đếm từ 0, dòng từ 1.
typedef ImportRef = ({String fileId, int tableIndex, int row});

/// C6 [5]: câu hỏi có thể liên kết đến một dòng trong một file.
class ImportQuestion {
  const ImportQuestion(this.id, this.text, this.options, {this.multi = false, this.sourceRef, this.severity});
  final String id;
  final String text;
  final List<String> options;
  final bool multi;
  final ImportRef? sourceRef;
  final String? severity;

  factory ImportQuestion.fromJson(Json j) {
    final ref = j['source_ref'];
    return ImportQuestion(
      j['id'] as String, j['text'] as String, List<String>.from(j['options'] ?? const []),
      multi: j['multi'] == true, severity: j['severity'] as String?,
      sourceRef: switch (ref) {
        {'file_id': String id, 'table_index': int table, 'row': int row} when table >= 0 && row > 0 =>
          (fileId: id, tableIndex: table, row: row),
        _ => null,
      },
    );
  }
}

class ImportMessage {
  const ImportMessage({required this.fromUser, required this.text, required this.at, this.questions = const [], this.dropped = const []});
  final bool fromUser;
  final String text;
  final DateTime at;
  final List<ImportQuestion> questions;
  final List<String> dropped;

  factory ImportMessage.fromJson(Json j) => ImportMessage(
        fromUser: j['role'] == 'user',
        text: j['text'] as String? ?? '',
        at: DateTime.tryParse(j['at'] as String? ?? '')?.toLocal() ?? DateTime.now(),
        questions: [
          for (final q in (j['questions'] as List? ?? const []))
            ImportQuestion.fromJson(q as Json),
        ],
        dropped: [for (final x in (j['dropped'] as List? ?? const [])) x as String],
      );
}

class ImportError {
  const ImportError({required this.message, this.sheet, this.row, this.column});
  final String message;
  final String? sheet;
  final int? row;
  final String? column;

  factory ImportError.fromJson(Json j) => ImportError(
        message: j['message'] as String,
        sheet: j['sheet'] as String?,
        row: (j['row'] as num?)?.toInt(),
        column: j['column'] as String?,
      );
}

/// C6 [4]: 1 bảng / sheet thô đã đọc từ file gốc.
class ImportSheet {
  const ImportSheet({required this.name, required this.rows, this.rowNumbers, this.uncertain = const {}});

  final String name;
  final List<List<String>> rows;
  final List<int>? rowNumbers;

  /// C6 [5b]: ô đọc từ ảnh chụp chưa chắc: (chỉ số dòng, chỉ số cột) trong [rows].
  final Set<(int, int)> uncertain;

  /// C6 [5]: file có dòng trống bị bỏ khi đọc vẫn trỏ đúng số dòng gốc.
  int rowNumber(int index) => rowNumbers?[index] ?? index + 1;

  factory ImportSheet.fromJson(Json j) => ImportSheet(
        name: j['name'] as String? ?? 'Bảng',
        rowNumbers: (j['rowNumbers'] as List?)?.cast<int>(),
        uncertain: {
          for (final u in (j['uncertain'] as List? ?? const []))
            if (u is List && u.length >= 2 && u[0] is int && u[1] is int) (u[0] as int, u[1] as int),
        },
        rows: [
          for (final r in (j['rows'] as List? ?? const []))
            [for (final c in (r as List)) '$c'],
        ],
      );
}

/// C6 [4]: nội dung file gốc đã đọc (các bảng thô với số dòng R1, R2…).
class ImportSource {
  const ImportSource({required this.kind, required this.truncated, required this.sheets});

  final String kind;
  final bool truncated;
  final List<ImportSheet> sheets;

  factory ImportSource.fromJson(Json j) => ImportSource(
        kind: j['kind'] as String? ?? 'xlsx',
        truncated: j['truncated'] == true,
        sheets: [for (final s in (j['sheets'] as List? ?? const [])) ImportSheet.fromJson(s as Json)],
      );
}

/// C6 [5]: các trạng thái của bản gốc đã lưu trên gateway.
enum ImportFileStatus { uploaded, extracting, ready, failed }

/// C6 [5]: dùng chung cho danh sách, chi tiết và sự kiện import.file.
class ImportFile {
  const ImportFile({required this.id, required this.name, required this.position, required this.status,
    this.storageUrl, this.thumbnailUrl, this.error, this.document});

  final String id;
  final String name;
  final int position;
  final ImportFileStatus status;
  final String? storageUrl;
  final String? thumbnailUrl;
  final String? error;
  final ImportSource? document;

  String get extension => name.split('.').last.toLowerCase();
  bool get reading => status == ImportFileStatus.uploaded || status == ImportFileStatus.extracting;
  bool get spreadsheet => extension == 'xlsx' || extension == 'csv';

  factory ImportFile.fromJson(Json j) => ImportFile(
    id: j['id'] as String, name: j['name'] as String, position: j['position'] as int,
    status: ImportFileStatus.values.byName(j['status'] as String),
    storageUrl: j['storage_url'] as String?, thumbnailUrl: j['thumbnail_url'] as String?,
    error: j['error'] as String?,
    document: j['document'] == null ? null : ImportSource.fromJson(j['document'] as Json),
  );
}

/// C6 [7]: 1 dòng trong danh sách phiên nhập qua AI (đang dở / đã nhập).
class ImportSessionSummary {
  const ImportSessionSummary({
    required this.id,
    required this.done,
    required this.updatedAt,
    required this.fileNames,
    required this.total,
    required this.okCount,
    this.lastMessage,
  });

  final String id;
  final bool done;
  final DateTime updatedAt;
  final List<String> fileNames;
  final int total;
  final int okCount;
  final String? lastMessage;

  String get title => fileNames.isEmpty ? 'Chưa có tài liệu' : fileNames.join(', ');

  factory ImportSessionSummary.fromJson(Json j) => ImportSessionSummary(
    id: j['id'] as String,
    done: j['status'] == 'committed',
    updatedAt: DateTime.tryParse(j['updatedAt'] as String? ?? '')?.toLocal() ?? DateTime.now(),
    fileNames: [for (final n in (j['fileNames'] as List? ?? const [])) '$n'],
    total: (j['stats'] as Map?)?['total'] as int? ?? 0,
    okCount: (j['stats'] as Map?)?['ok'] as int? ?? 0,
    lastMessage: (j['lastMessage'] as Map?)?['text'] as String?,
  );
}

/// 1 lần nhập vật liệu từ file (theo mẫu / qua AI).
class ImportSession {
  const ImportSession({
    required this.id,
    required this.mode,
    required this.filename,
    required this.committed,
    required this.ready,
    required this.rows,
    required this.errors,
    required this.messages,
    required this.total,
    required this.okCount,
    this.hasSource = false,
    this.warnings = const [],
    this.promptVersion,
  });

  final String id;

  /// template | ai
  final String mode;
  final String filename;
  final bool committed;
  final bool ready;
  final List<ImportRow> rows;
  final List<ImportError> errors;
  final List<ImportMessage> messages;
  final int total;
  final int okCount;

  /// C6 [4]: phiên nhập có lưu bảng thô của file gốc để xem đối chiếu.
  final bool hasSource;
  final List<String> warnings;
  final String? promptVersion;

  bool get isAi => mode == 'ai';

  /// C6 [5]: POST tạo phiên chỉ trả id, chưa có file hoặc tin nhắn.
  factory ImportSession.empty(String id) => ImportSession(
    id: id, mode: 'ai', filename: '', committed: false, ready: false, rows: const [],
    errors: const [], messages: const [], total: 0, okCount: 0,
  );

  factory ImportSession.fromJson(Json j) => ImportSession(
        id: j['id'] as String,
        mode: j['mode'] as String,
        filename: j['filename'] as String,
        committed: j['status'] == 'committed',
        ready: j['ready'] as bool? ?? false,
        rows: [for (final r in (j['rows'] as List? ?? const [])) ImportRow.fromJson(r as Json)],
        errors: [for (final e in (j['errors'] as List? ?? const [])) ImportError.fromJson(e as Json)],
        messages: [for (final m in (j['messages'] as List? ?? const [])) ImportMessage.fromJson(m as Json)],
        total: ((j['stats'] as Map?)?['total'] as num?)?.toInt() ?? 0,
        okCount: ((j['stats'] as Map?)?['ok'] as num?)?.toInt() ?? 0,
        hasSource: j['hasSource'] == true,
        warnings: [for (final w in (j['warnings'] as List? ?? const [])) w as String],
        promptVersion: j['promptVersion'] as String?,
      );
}

/// Kết quả bấm Nhập.
class ImportResult {
  const ImportResult(this.created, this.updated, this.skipped);
  final int created;
  final int updated;
  final int skipped;
}

/// Nhãn nguồn giá (khớp PRICE_LABEL ở gateway).
const priceSourceLabel = {
  'manual': 'Giá thợ nhập',
  'document': 'Giá từ file',
  'user': 'Giá thợ báo cho AI',
  'catalog': 'Giá tham khảo Sở XD',
};
