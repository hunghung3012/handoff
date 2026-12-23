import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart' show CancelToken;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:handoff_mobile/src/common/common.dart';
import 'package:handoff_mobile/src/core/di/injector.dart';
import 'package:handoff_mobile/src/core/result/result.dart';
import 'package:handoff_mobile/src/features/catalog/data/catalog_repository.dart';
import 'package:handoff_mobile/src/features/catalog/domain/material.dart';
import 'package:handoff_mobile/src/features/catalog/domain/material_import.dart';
import 'package:handoff_mobile/src/features/catalog/presentation/import/ai_import_screen.dart';
import 'package:handoff_mobile/src/features/catalog/presentation/import/import_choice_sheet.dart';
import 'package:handoff_mobile/src/features/catalog/presentation/import/import_documents_screen.dart';
import 'package:handoff_mobile/src/features/catalog/presentation/import/import_preview_screen.dart';
import 'package:handoff_mobile/src/features/catalog/presentation/import/import_source_screen.dart';
import 'package:handoff_mobile/src/features/catalog/presentation/materials_tab.dart';
import 'package:handoff_mobile/src/features/catalog/presentation/material_form_dialog.dart';

import 'package:handoff_mobile/src/features/direct_chat/data/chat_socket.dart';

import 'helpers/fake_chat_realtime.dart';
import 'helpers/ui.dart';

/// C6 [5]: menu Nhập qua AI lấy ChatRealtime từ DI.
Future<void> bootRealtime() async {
  if (!getIt.isRegistered<ChatRealtime>()) getIt.registerSingleton<ChatRealtime>(FakeChatRealtime());
}

const _tile = MaterialCategory(id: 'gach-lat-nen', name: 'Gạch lát nền', unit: 'm2', resourceId: 'tile_floor');

ImportRow _row(String ref, {String? name, int? price, bool ok = true, List<String> ai = const [], List<String> issues = const []}) =>
    ImportRow(ref: ref, ok: ok, name: name, categoryId: 'gach-lat-nen', unit: 'm2', unitPriceVnd: price, priceSource: price == null ? null : 'document', aiFilled: ai, issues: issues);

ImportSession _session({String mode = 'ai', List<ImportRow> rows = const [], List<ImportError> errors = const [], List<ImportMessage> messages = const [], bool ready = false, bool hasSource = false}) =>
    ImportSession(
      id: 's1', mode: mode, filename: 'bao-gia.xlsx', committed: false, ready: ready, rows: rows, errors: errors, messages: messages,
      total: rows.length, okCount: rows.where((r) => r.ok).length, hasSource: hasSource,
    );

class _FakeRepo implements CatalogRepository {
  final sent = <String>[];
  final commits = <List<String>>[];
  String? savedCatalogId;
  final regions = <String?>[];
  List<MaterialItem>? published;
  List<MaterialItem>? mineItems;
  late ImportSession next;
  ImportSource sourceData = const ImportSource(
    kind: 'xlsx',
    truncated: false,
    sheets: [
      ImportSheet(
        name: 'BG',
        rows: [
          ['Tên hàng', 'Giá'],
          ['Keo dán gạch', '12500'],
        ],
      ),
    ],
  );

  @override
  Future<Result<List<MaterialCategory>>> categories({String? region}) async => const Ok([_tile]);
  @override
  Future<Result<MaterialSearchResult>> search(MaterialFilter f, {int page = 1, int pageSize = 20}) async {
    regions.add(f.region);
    return Ok(MaterialSearchResult(
        items: published ?? const [MaterialItem(id: 'p1', categoryId: 'gach-lat-nen', name: 'Gạch công bố 60x60', unit: 'm2', unitPrice: 200000, custom: false, selectable: true, verified: true, sourceLabel: 'Công bố giá')],
        mine: [],
        total: 1,
        page: 1,
      ));
  }

  @override
  Future<Result<Json>> detail(String id) async => const Ok({});
  @override
  Future<Result<MaterialDetail>> materialDetail(String id) async => throw UnimplementedError();
  @override
  Future<Result<List<MaterialItem>>> mine() async => Ok(mineItems ?? const [
        MaterialItem(id: 'm1', categoryId: 'gach-lat-nen', category: 'Gạch lát nền', name: 'Gạch của tôi', unit: 'm2', unitPrice: 185000, custom: true,
            selectable: true, verified: false, sourceLabel: 'Giá từ file báo giá', code: 'VG01', supplier: 'Đại lý A', priceSource: 'document', importedVia: 'ai'),
      ]);
  @override
  Future<Result<void>> deleteMine(String id) async => const Ok(null);
  @override
  Future<Result<MaterialItem>> saveMine({String? id, required String categoryId, required String name, String? brand, String? spec, required int unitPriceVnd, String? note, String? code, String? color, String? origin, String? supplier, String? quotedAt, String? fromCatalogId, String? unit, String? via}) async {
    savedCatalogId = fromCatalogId;
    return Ok(MaterialItem(id: 'new', categoryId: categoryId, name: name, unit: 'm2', unitPrice: unitPriceVnd,
        custom: true, selectable: true, verified: false, sourceLabel: 'Giá thợ nhập'));
  }
  @override
  Future<Result<MaterialItem>> uploadPhoto(String id, Uint8List bytes, String filename, {void Function(double)? onProgress, CancelToken? cancelToken}) async =>
      throw UnimplementedError();
  @override
  Future<Result<Uint8List>> importTemplate() async => Ok(Uint8List(0));
  @override
  Future<Result<ImportSession>> startImport(String mode, Uint8List bytes, String filename, {void Function(double)? onProgress}) async => Ok(next);
  @override
  Future<Result<ImportSession>> importSession(String id) async {
    opened.add(id);
    return Ok(next);
  }
  @override
  Future<Result<ImportSource>> importSource(String id) async => Ok(sourceData);
  @override
  Future<Result<ImportSession>> sendImportMessage(String id, String text) async {
    sent.add(text);
    return Ok(next);
  }

  // C6 [5]: phiên rỗng + nhiều file.
  List<ImportFile> files = const [];
  final uploaded = <String>[];
  Completer<void>? uploadGate;
  int creates = 0;
  @override
  Future<Result<ImportSession>> createAiImport() async {
    creates++;
    return Ok(ImportSession.empty('s1'));
  }

  @override
  Future<Result<List<ImportFile>>> uploadImportFiles(String id, List<(Uint8List, String)> files, {void Function(double)? onProgress}) async {
    uploaded.addAll(files.map((f) => f.$2));
    onProgress?.call(1);
    await uploadGate?.future;
    final added = [
      for (final (i, f) in files.indexed)
        ImportFile(id: 'f${this.files.length + i}', name: f.$2, position: this.files.length + i, status: ImportFileStatus.extracting),
    ];
    this.files = [...this.files, ...added];
    return Ok(added);
  }

  // C6 [7]: phiên nhập dở / đã nhập.
  List<ImportSessionSummary> sessions = const [];
  final deleted = <String>[];
  final opened = <String>[];
  @override
  Future<Result<List<ImportSessionSummary>>> aiImports({String? status}) async => Ok([
    for (final x in sessions)
      if (status == null || (status == 'open') == !x.done) x,
  ]);
  @override
  Future<Result<void>> deleteAiImport(String id) async {
    deleted.add(id);
    return const Ok(null);
  }

  @override
  Future<Result<List<ImportFile>>> importFiles(String id) async => Ok(files);
  @override
  Future<Result<ImportFile>> importFile(String id, String fileId) async => Ok(files.firstWhere((f) => f.id == fileId));
  @override
  Future<Result<void>> deleteImportFile(String id, String fileId) async {
    files = [for (final f in files) if (f.id != fileId) f];
    return const Ok(null);
  }

  @override
  Future<Result<ImportResult>> commitImport(String id, {List<String> skipRefs = const []}) async {
    commits.add(skipRefs);
    return const Ok(ImportResult(1, 0, 1));
  }
}

void main() {
  testWidgets('UI [1]: khoảng cách giữa tên sản phẩm và hãng', (t) async {
    await t.binding.setSurfaceSize(const Size(400, 800));
    await t.pumpWidget(uiApp(MaterialFormDialog(repo: _FakeRepo(), categories: const [_tile])));
    await t.pumpAndSettle();
    final name = find.byWidgetPredicate((w) => w is InputDecorator && w.decoration.labelText == 'Tên sản phẩm');
    final brand = find.byWidgetPredicate((w) => w is InputDecorator && w.decoration.labelText == 'Hãng / nhà sản xuất');
    expect(t.getRect(brand).top - t.getRect(name).bottom, greaterThanOrEqualTo(10));
  });

  setUpAll(() {
    if (!getIt.isRegistered<BackgroundTasks>()) getIt.registerSingleton(BackgroundTasks());
  });

  testWidgets('C6 [3]: ba mục vật tư và bốn cách thêm', (t) async {
    await t.binding.setSurfaceSize(const Size(1000, 1400));
    var shopsBuilt = false;
    await t.pumpWidget(MaterialApp(home: MaterialsTab(repo: _FakeRepo(), shopsBuilder: (_) {
      shopsBuilt = true;
      return const Text('Cửa hàng đã mở');
    })));
    await t.pumpAndSettle();
    expect(find.text('Sở XD'), findsOneWidget);
    expect(find.text('Cửa hàng'), findsOneWidget);
    expect(shopsBuilt, isFalse);
    expect(find.text('Gạch của tôi'), findsOneWidget);
    expect(find.text('VG01'), findsOneWidget);
    expect(find.text('Giá từ file'), findsOneWidget);
    expect(find.text('Nhập qua AI'), findsOneWidget);
    await t.tap(find.byKey(const Key('mine-add')));
    await t.pumpAndSettle();
    for (final label in ['Thêm tay', 'Nhập file theo mẫu', 'Nhập báo giá qua AI', 'Thêm từ cửa hàng']) {
      expect(find.text(label), findsOneWidget);
    }
    await t.tap(find.text('Thêm từ cửa hàng'));
    await t.pumpAndSettle();
    expect(shopsBuilt, isTrue);
    await t.tap(find.text('Sở XD'));
    await t.pumpAndSettle();
    expect(find.text('Gạch công bố 60x60'), findsOneWidget);
  });

  testWidgets('C6 [3]: lọc giá cũ theo ngày báo giá', (t) async {
    final now = DateTime(2026, 12, 18);
    final old = MaterialItem(id: 'old', categoryId: _tile.id, name: 'Giá cũ', unit: 'm2', custom: true,
        selectable: true, verified: false, sourceLabel: 'Giá thợ nhập', quotedAt: '2026-09-18', updatedAt: '2026-12-18');
    final recent = MaterialItem(id: 'new', categoryId: _tile.id, name: 'Giá mới', unit: 'm2', custom: true,
        selectable: true, verified: false, sourceLabel: 'Giá thợ nhập', updatedAt: '2026-12-01');
    expect(isStalePrice(old, now: now), isTrue);
    expect(isStalePrice(recent, now: now), isFalse);
    final repo = _FakeRepo()..mineItems = [old, recent];
    await t.pumpWidget(MaterialApp(home: MaterialsTab(repo: repo, now: now)));
    await t.pumpAndSettle();
    await t.tap(find.text('⚠ Giá cũ (1)'));
    await t.pumpAndSettle();
    expect(find.text('Giá cũ'), findsOneWidget);
    expect(find.text('Giá mới'), findsNothing);
  });

  testWidgets('C6 [3]: chỉ khóa thêm khi chưa có giá quy đổi', (t) async {
    await t.binding.setSurfaceSize(const Size(1000, 1400));
    final repo = _FakeRepo()..published = const [
      MaterialItem(id: 'no-price', categoryId: 'gach-lat-nen', name: 'Chưa có giá', unit: 'm2',
          custom: false, selectable: false, verified: false, sourceLabel: 'Công bố giá'),
      MaterialItem(id: 'view-only', categoryId: 'gach-lat-nen', name: 'Chỉ xem', unit: 'm2', unitPrice: 200000,
          custom: false, selectable: false, verified: false, sourceLabel: 'Công bố giá'),
    ];
    await t.pumpWidget(MaterialApp(home: MaterialsTab(repo: repo)));
    await t.pumpAndSettle();
    await t.tap(find.text('Sở XD'));
    await t.pumpAndSettle();
    final disabled = t.widget<TextButton>(find.byKey(const Key('catalog-add-no-price')));
    expect(disabled.onPressed, isNull);
    expect(find.text('Chưa quy đổi được giá về đơn vị nhóm, không thêm được'), findsOneWidget);
    await t.tap(find.byKey(const Key('catalog-add-view-only')));
    await t.pumpAndSettle();
    await t.tap(find.text('Lưu'));
    await t.pumpAndSettle();
    expect(repo.savedCatalogId, 'view-only');
    expect(find.text('Gạch của tôi'), findsOneWidget);
  });

  testWidgets('C1 [3.3]: tab Sở XD đổi 3 thành phố, mỗi lần tìm đúng khu vực', (t) async {
    await t.binding.setSurfaceSize(const Size(400, 900));
    final repo = _FakeRepo();
    await t.pumpWidget(MaterialApp(home: MaterialsTab(repo: repo)));
    await t.pumpAndSettle();
    await t.tap(find.text('Sở XD'));
    await t.pumpAndSettle();
    expect(find.textContaining('Sở XD Đà Nẵng'), findsWidgets);
    await t.tap(find.byKey(const Key('pub-region-ho-chi-minh')));
    await t.pumpAndSettle();
    expect(find.textContaining('Sở XD TP.HCM'), findsWidgets);
    expect(repo.regions.last, 'ho-chi-minh');
    await t.tap(find.byKey(const Key('pub-region-da-nang')));
    await t.pumpAndSettle();
    expect(repo.regions.last, 'da-nang');
    expect(t.takeException(), isNull);
  });

  testWidgets('C6 [2]: huỷ thêm từ Sở XD không trả sai kiểu', (t) async {
    await t.binding.setSurfaceSize(const Size(1000, 1400));
    await t.pumpWidget(MaterialApp(home: MaterialsTab(repo: _FakeRepo())));
    await t.pumpAndSettle();
    await t.tap(find.text('Sở XD'));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('catalog-add-p1')));
    await t.pumpAndSettle();
    expect(find.byType(MaterialFormDialog), findsOneWidget);
    await t.tap(find.text('Huỷ'));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    expect(find.byType(MaterialFormDialog), findsNothing);
    expect(find.text('Gạch công bố 60x60'), findsOneWidget);
  });

  testWidgets('C6 [2]: giá từ Sở XD chỉ đọc, thêm tay và sửa vẫn nhập được', (t) async {
    await t.binding.setSurfaceSize(const Size(1000, 1400));
    await t.pumpWidget(MaterialApp(home: MaterialsTab(repo: _FakeRepo())));
    await t.pumpAndSettle();
    await t.tap(find.text('Sở XD'));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('catalog-add-p1')));
    await t.pumpAndSettle();
    final price = find.byKey(const Key('mm-price'));
    expect(t.widget<TextField>(price).readOnly, isTrue);
    expect(t.widget<TextField>(price).enabled, isNot(false));
    expect(find.text('Giá công bố Sở XD, lấy từ hệ thống. Muốn dùng giá khác: thêm xong bấm Sửa.'), findsOneWidget);
    final repo = _FakeRepo();
    const existing = MaterialItem(id: 'm', categoryId: 'gach-lat-nen', name: 'Gạch', unit: 'm2',
        custom: true, selectable: true, verified: false, sourceLabel: 'Giá thợ nhập', unitPrice: 100000);
    for (final item in <MaterialItem?>[null, existing]) {
      await t.pumpWidget(MaterialApp(
        key: ValueKey(item?.id ?? 'new'),
        home: MaterialFormDialog(repo: repo, categories: const [_tile], item: item),
      ));
      await t.pumpAndSettle();
      expect(t.widget<TextField>(price).readOnly, isFalse);
      await t.enterText(price, '123000');
      expect(t.widget<TextField>(price).controller!.text, '123000');
    }
  });

  testWidgets('theo mẫu sai định dạng → hộp lỗi theo dòng / cột', (t) async {
    final repo = _FakeRepo()
      ..next = _session(mode: 'template', errors: const [ImportError(message: "'1tr2' không phải số tiền", row: 4, column: 'Đơn giá (đồng)')]);
    await t.pumpWidget(MaterialApp(home: Builder(
      builder: (ctx) => TextButton(
        onPressed: () => showImportChoiceSheet(ctx, repo: repo, categories: const [_tile], pick: () async => (Uint8List(1), 'a.xlsx')),
        child: const Text('mở'),
      ),
    )));
    await t.tap(find.text('mở'));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('import-template')));
    await t.pumpAndSettle();
    expect(find.text('File chưa đúng định dạng'), findsOneWidget);
    expect(find.text('Dòng 4'), findsOneWidget);
    expect(find.text("Đơn giá (đồng): '1tr2' không phải số tiền"), findsOneWidget);
  });

  testWidgets('qua AI: câu hỏi có nút trả lời nhanh, sẵn sàng → bảng (ô AI điền, dòng lỗi không chọn) → nhập', (t) async {
    await t.binding.setSurfaceSize(const Size(1200, 1400));
    final repo = _FakeRepo()
      ..next = _session(rows: [_row('BG!R2', name: 'Gạch vân gỗ', price: 185000, ai: ['category_id']), _row('BG!R3', name: 'Gạch chống trơn', ok: false, issues: ['Thiếu đơn giá'])], messages: [
        ImportMessage(fromUser: false, text: 'File có 2 vật liệu gạch.', at: DateTime(2026, 12, 17, 9),
            questions: const [ImportQuestion('p', 'Giá gạch chống trơn?', ['Lấy giá Sở XD', 'Bỏ dòng này'])]),
      ]);
    var done = false;
    await t.pumpWidget(uiApp(Builder(
      builder: (ctx) => TextButton(
        onPressed: () async => done = await Navigator.of(ctx).push<bool>(MaterialPageRoute(
              builder: (_) => AiImportScreen(repo: repo, categories: const [_tile], session: repo.next, realtime: FakeChatRealtime()),
            )) ?? false,
        child: const Text('mở'),
      ),
    )));
    await t.tap(find.text('mở'));
    await t.pumpAndSettle();
    expect(find.text('File có 2 vật liệu gạch.', findRichText: true), findsOneWidget);
    expect(find.text('1/2 dòng nhập được'), findsOneWidget);

    repo.next = _session(ready: true, rows: [_row('BG!R2', name: 'Gạch vân gỗ', price: 185000, ai: ['category_id']), _row('BG!R3', name: 'Gạch chống trơn', ok: false, issues: ['Thiếu đơn giá'])], messages: [
      ...repo.next.messages,
      ImportMessage(fromUser: true, text: 'Bỏ dòng này', at: DateTime(2026, 12, 17, 9, 1)),
      ImportMessage(fromUser: false, text: 'Đã xong, mời xem bảng.', at: DateTime(2026, 12, 17, 9, 1)),
    ]);
    // C6 [5]: chọn đáp án ngay dưới câu hỏi rồi bấm Gửi trả lời.
    await t.tap(find.text('Bỏ dòng này'));
    await t.pump();
    await t.tap(find.byKey(const Key('ai-send-answers')));
    await t.pumpAndSettle();
    expect(repo.sent, ['Giá gạch chống trơn? → Bỏ dòng này']);
    expect(find.text('Bảng đã sẵn sàng'), findsOneWidget);

    await t.tap(find.byKey(const Key('ai-open-table')));
    await t.pumpAndSettle();
    expect(find.text('Gạch vân gỗ'), findsOneWidget);
    expect(find.byIcon(Icons.auto_awesome), findsWidgets); // ô nhóm do AI điền
    expect(find.text('Thiếu đơn giá'), findsOneWidget);
    expect(find.text('Nhập 1 vật liệu vào "Của tôi"'), findsOneWidget);
    await t.tap(find.byKey(const Key('import-commit')));
    await t.pumpAndSettle();
    expect(find.text('Đã nhập vào "Của tôi"'), findsOneWidget);
    await t.tap(find.text('Xong'));
    await t.pumpAndSettle();
    expect(repo.commits, [<String>[]]);
    expect(done, isTrue);
  });

  testWidgets('C6 [5]: Tài liệu (n) mở lưới ngay cả khi file đang đọc; bấm thẻ → bảng R2', (t) async {
    await t.binding.setSurfaceSize(const Size(500, 1000));
    final repo = _FakeRepo()
      ..next = _session(rows: const [], hasSource: true, messages: [
        ImportMessage(fromUser: false, text: 'Cần xác nhận nhóm.', at: DateTime(2026, 12, 18, 9)),
      ])
      ..files = [
        ImportFile(id: 'f0', name: 'bao-gia.xlsx', position: 0, status: ImportFileStatus.ready, document: const ImportSource(
          kind: 'xlsx', truncated: false, sheets: [ImportSheet(name: 'BG', rows: [['Tên hàng', 'Giá'], ['Keo dán gạch', '12500']])])),
        const ImportFile(id: 'f1', name: 'ncc.pdf', position: 1, status: ImportFileStatus.extracting),
      ];
    await t.pumpWidget(uiApp(AiImportScreen(repo: repo, categories: const [_tile], session: repo.next, realtime: FakeChatRealtime())));
    await t.pump();
    await t.pump(const Duration(milliseconds: 50));
    expect(find.byTooltip('Tài liệu (2)'), findsOneWidget);
    await t.tap(find.byKey(const Key('ai-docs')));
    await t.pumpAndSettle();
    expect(find.byType(ImportDocumentsScreen), findsOneWidget);
    expect(find.text('Đang đọc…'), findsOneWidget, reason: 'file còn đang đọc vẫn mở được lưới');
    expect(find.text('2 dòng'), findsOneWidget);
    await t.tap(find.byKey(const Key('import-doc-f0')));
    await t.pumpAndSettle();
    expect(find.text('R2'), findsOneWidget);
    expect(find.text('Keo dán gạch'), findsOneWidget);
  });

  testWidgets('C6 [4]: màn xem trước có bảng + hasSource → bấm nút File gốc mở được ImportSourceScreen', (t) async {
    await t.binding.setSurfaceSize(const Size(1200, 1200));
    final repo = _FakeRepo();
    final session = _session(mode: 'template', hasSource: true, ready: true, rows: [_row('Vật liệu!R2', name: 'Gạch A', price: 185000)]);
    await t.pumpWidget(MaterialApp(home: ImportPreviewScreen(repo: repo, session: session, categories: const [_tile])));
    await t.pumpAndSettle();

    await t.tap(find.byKey(const Key('preview-open-source')));
    await t.pumpAndSettle();

    expect(find.byType(ImportSourceScreen), findsOneWidget);
    expect(find.text('R2'), findsOneWidget);
    expect(find.text('Keo dán gạch'), findsOneWidget);
  });

  testWidgets('C6 [5]: trả lời ngay dưới từng câu hỏi, "Khác…" gõ ở ô dưới, gửi 1 tin mỗi câu 1 dòng', (t) async {
    await t.binding.setSurfaceSize(const Size(1200, 1400));
    final old = ImportMessage(fromUser: false, text: 'Lượt cũ', at: DateTime(2026, 12, 17, 8),
        questions: const [ImportQuestion('x', 'Câu cũ?', ['A cũ'])]);
    final repo = _FakeRepo()
      ..next = _session(hasSource: true, messages: [
        old,
        ImportMessage(fromUser: true, text: 'ok', at: DateTime(2026, 12, 17, 8, 1)),
        ImportMessage(fromUser: false, text: 'File có keo và gạch.', at: DateTime(2026, 12, 17, 9), questions: const [
          ImportQuestion('q1', 'Gạch 30x60 là gạch gì?', ['Gạch lát nền', 'Gạch ốp tường']),
          ImportQuestion('q2', 'Giá keo theo bao hay theo kg?', ['Theo kg', 'Theo bao']),
        ]),
      ]);
    await t.pumpWidget(uiApp(AiImportScreen(repo: repo, categories: const [_tile], session: repo.next, realtime: FakeChatRealtime())));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Đóng bảng tải'));
    await t.pumpAndSettle();

    // Tin AI cũ không có chip; tin mới nhất mỗi câu có chip riêng + Khác….
    expect(find.text('A cũ'), findsNothing);
    expect(find.text('Khác…'), findsNWidgets(2));
    expect(t.widget<FilledButton>(find.byKey(const Key('ai-send-answers'))).onPressed, isNull);

    await t.tap(find.text('Gạch lát nền'));
    await t.pump();
    await t.tap(find.text('Khác…').last);
    await t.pump();
    expect(find.byKey(const Key('ai-answering')), findsOneWidget);
    await t.enterText(find.byKey(const Key('ai-input')), 'theo bao 25kg');
    await t.tap(find.byKey(const Key('ai-send')));
    await t.pump();
    expect(repo.sent, isEmpty, reason: '✓ chỉ ghi trả lời cho câu 2, chưa gửi');
    expect(find.text('theo bao 25kg'), findsOneWidget, reason: 'chip Khác… hiện câu đã gõ');
    expect(find.text('Gửi trả lời (2/2)'), findsOneWidget);

    await t.tap(find.byKey(const Key('ai-send-answers')));
    await t.pumpAndSettle();
    expect(repo.sent, ['Gạch 30x60 là gạch gì? → Gạch lát nền\nGiá keo theo bao hay theo kg? → theo bao 25kg']);
  });

  testWidgets('C6 [5]: Nhập qua AI vào thẳng chat (không chọn file trước), panel tải hiện sẵn, đóng / 📎 mở lại, tải nhiều file', (t) async {
    await t.binding.setSurfaceSize(const Size(500, 1000));
    final repo = _FakeRepo();
    var picked = 0;
    await t.pumpWidget(uiApp(AiImportScreen(
      repo: repo, categories: const [_tile], session: ImportSession.empty('s1'), realtime: FakeChatRealtime(),
      pickFiles: () async {
        picked++;
        return [UploadFile('a.xlsx', Uint8List(3)), UploadFile('b.pdf', Uint8List(2))];
      },
    )));
    await t.pump();
    expect(find.byKey(const Key('ai-upload-panel')), findsOneWidget);
    expect(find.text('Chưa có tài liệu'), findsOneWidget);
    await t.tap(find.byTooltip('Đóng bảng tải'));
    await t.pump();
    expect(find.byKey(const Key('ai-upload-panel')), findsNothing);
    await t.tap(find.byTooltip('Đính kèm'));
    await t.pump();
    expect(find.byKey(const Key('ai-upload-panel')), findsOneWidget);
    await t.tap(find.byKey(const Key('ai-pick-files')));
    await t.pump();
    await t.pump();
    expect(picked, 1);
    expect(repo.uploaded, ['a.xlsx', 'b.pdf']);
    expect(find.byTooltip('Tài liệu (2)'), findsOneWidget, reason: 'nút tài liệu có ngay khi tải xong, chưa chờ AI');
    expect(find.text('Đang đọc'), findsNWidgets(2));
    await t.pump(const Duration(seconds: 6));
  });

  testWidgets('C6 [8]: WS báo file trước khi POST trả về thì mỗi file chỉ hiện 1 dòng', (t) async {
    await t.binding.setSurfaceSize(const Size(500, 1000));
    final repo = _FakeRepo()..uploadGate = Completer<void>();
    final rt = FakeChatRealtime();
    await t.pumpWidget(uiApp(AiImportScreen(
      repo: repo, categories: const [_tile], session: ImportSession.empty('s1'), realtime: rt,
      pickFiles: () async => [UploadFile('a.xlsx', Uint8List(3)), UploadFile('b.pdf', Uint8List(2))],
    )));
    await t.pump();
    await t.tap(find.byKey(const Key('ai-pick-files')));
    await t.pump();
    await t.pump();
    expect(find.text('a.xlsx'), findsOneWidget);
    rt.emit({'type': 'import.file', 'importId': 's1', 'file': {'id': 'f0', 'name': 'a.xlsx', 'position': 0, 'status': 'extracting'}});
    await t.pump();
    expect(find.text('a.xlsx'), findsOneWidget, reason: 'bản đang tải 100% nhường chỗ cho file server');
    expect(find.text('b.pdf'), findsOneWidget, reason: 'file chưa có trên server vẫn hiện bản đang tải');
    repo.uploadGate!.complete();
    await t.pump();
    await t.pump();
    expect(find.text('a.xlsx'), findsOneWidget);
    expect(find.text('b.pdf'), findsOneWidget);
    await t.pump(const Duration(seconds: 6));
  });

  testWidgets('C6 [5]: menu Nhập qua AI tạo phiên rỗng rồi mở chat, không mở bộ chọn file', (t) async {
    await t.binding.setSurfaceSize(const Size(500, 1000));
    final repo = _FakeRepo();
    var picks = 0;
    await bootRealtime();
    await t.pumpWidget(uiApp(Builder(
      builder: (ctx) => TextButton(
        onPressed: () => startMaterialImport(ctx, repo: repo, categories: const [_tile], ai: true, pick: () async {
          picks++;
          return null;
        }),
        child: const Text('mở'),
      ),
    )));
    await t.tap(find.text('mở'));
    await t.pumpAndSettle();
    expect(repo.creates, 1);
    expect(picks, 0);
    expect(find.byType(AiImportScreen), findsOneWidget);
  });

  testWidgets('C6 [5]: câu hỏi có source_ref gạch chân, bấm mở đúng file và tô dòng', (t) async {
    await t.binding.setSurfaceSize(const Size(500, 1000));
    final repo = _FakeRepo()
      ..next = _session(hasSource: true, messages: [
        ImportMessage(fromUser: false, text: 'Dòng R3 thiếu giá.', at: DateTime(2026, 12, 18, 9), questions: const [
          ImportQuestion('q', 'Giá gạch chống trơn là bao nhiêu?', ['Lấy giá Sở XD'],
              sourceRef: (fileId: 'f0', tableIndex: 0, row: 3), severity: 'error'),
        ]),
      ])
      ..files = [
        ImportFile(id: 'f0', name: 'bg.xlsx', position: 0, status: ImportFileStatus.ready, document: const ImportSource(
          kind: 'xlsx', truncated: false, sheets: [ImportSheet(name: 'BG', rows: [['Tên', 'Giá'], ['Gạch vân gỗ', '185000'], ['Gạch chống trơn', '']])])),
      ];
    await t.pumpWidget(uiApp(AiImportScreen(repo: repo, categories: const [_tile], session: repo.next, realtime: FakeChatRealtime())));
    await t.pump();
    await t.pump(const Duration(milliseconds: 50));
    await t.tap(find.byTooltip('Đóng bảng tải'));
    await t.pumpAndSettle();
    final q = find.text('Giá gạch chống trơn là bao nhiêu?');
    expect(t.widget<Text>(q).style!.decoration, TextDecoration.underline);
    await t.tap(q);
    await t.pumpAndSettle();
    expect(find.byType(ImportDocumentDetailScreen), findsOneWidget);
    final row = t.widget<Container>(find.byKey(const Key('import-doc-row-3')));
    expect(((row.decoration! as BoxDecoration).border! as Border).left.width, 3, reason: 'dòng được tô sáng');
  });

  testWidgets('C6 [5b]: chụp bảng giá giấy tải chung luồng; ô đọc chưa chắc tô vàng trong bảng', (t) async {
    await t.binding.setSurfaceSize(const Size(500, 1000));
    final repo = _FakeRepo();
    await t.pumpWidget(uiApp(AiImportScreen(
      repo: repo, categories: const [_tile], session: ImportSession.empty('s1'), realtime: FakeChatRealtime(),
      takePhoto: () async => UploadFile('chup.jpg', Uint8List(4)),
    )));
    await t.pump();
    await t.ensureVisible(find.byKey(const Key('ai-camera')));
    await t.pump();
    await t.tap(find.byKey(const Key('ai-camera')));
    await t.pump();
    await t.pump();
    expect(repo.uploaded, ['chup.jpg']);

    repo.files = [
      ImportFile(id: 'f0', name: 'chup.jpg', position: 0, status: ImportFileStatus.ready, document: ImportSource(
        kind: 'image', truncated: false, sheets: [ImportSheet(name: 'Ảnh', rows: const [['Tên', 'Giá'], ['Gạch', '18?.000']], uncertain: {(1, 1)})])),
    ];
    await t.pumpWidget(uiApp(ImportDocumentDetailScreen(repo: repo, importId: 's1', file: repo.files.first)));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('import-doc-unsure-2-1')), findsOneWidget);
    expect(find.text('18?.000'), findsOneWidget);
    await t.pump(const Duration(seconds: 6));
  });

  testWidgets('C6 [7]: phiên mới có thẻ Tiếp tục phiên dở; lịch sử Đang dở / Đã nhập, xoá phiên dở, mở phiên đã nhập', (t) async {
    await t.binding.setSurfaceSize(const Size(500, 1000));
    final repo = _FakeRepo()
      ..sessions = [
        ImportSessionSummary(id: 'old', done: false, updatedAt: DateTime.now().subtract(const Duration(hours: 3)),
            fileNames: const ['bao-gia-dong-tam.xlsx'], total: 8, okCount: 5),
        ImportSessionSummary(id: 'old2', done: false, updatedAt: DateTime(2026, 12, 20), fileNames: const ['b.pdf'], total: 0, okCount: 0),
        ImportSessionSummary(id: 'done1', done: true, updatedAt: DateTime(2026, 12, 19), fileNames: const ['c.csv'], total: 3, okCount: 3),
      ]
      ..next = _session(messages: [ImportMessage(fromUser: false, text: 'Phiên cũ đây.', at: DateTime(2026, 12, 22))]);
    await t.pumpWidget(uiApp(AiImportScreen(repo: repo, categories: const [_tile], session: ImportSession.empty('s1'), realtime: FakeChatRealtime())));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('ai-resume')), findsOneWidget);
    expect(find.textContaining('bao-gia-dong-tam.xlsx · 5/8 dòng · 3 giờ trước'), findsOneWidget);
    await t.tap(find.byKey(const Key('ai-resume-open')));
    await t.pumpAndSettle();
    expect(repo.opened, ['old']);
    expect(find.text('Phiên cũ đây.', findRichText: true), findsOneWidget);
    expect(find.byKey(const Key('ai-resume')), findsNothing, reason: 'phiên đã có tin thì không gợi ý nữa');

    await t.tap(find.byKey(const Key('ai-history')));
    await t.pumpAndSettle();
    expect(find.text('Đang dở'), findsOneWidget);
    expect(find.text('Đã nhập'), findsOneWidget);
    expect(find.byKey(const Key('ai-session-done1')), findsOneWidget);
    // Phiên đã nhập không có nút xoá; phiên dở khác xoá được (có xác nhận).
    expect(find.descendant(of: find.byKey(const Key('ai-session-done1')), matching: find.byTooltip('Xoá phiên')), findsNothing);
    await t.tap(find.descendant(of: find.byKey(const Key('ai-session-old2')), matching: find.byTooltip('Xoá phiên')));
    await t.pumpAndSettle();
    await t.tap(find.text('Xoá'));
    await t.pumpAndSettle();
    expect(repo.deleted, ['old2']);
    expect(find.byKey(const Key('ai-session-old2')), findsNothing);
    await t.tap(find.byKey(const Key('ai-session-done1')));
    await t.pumpAndSettle();
    expect(repo.opened, ['old', 'done1']);
  });
}
