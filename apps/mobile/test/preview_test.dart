import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:handoff_mobile/src/common/common.dart';
import 'package:handoff_mobile/src/core/network/api_client.dart';
import 'package:handoff_mobile/src/core/network/api_exception.dart';
import 'package:handoff_mobile/src/core/result/result.dart';
import 'package:handoff_mobile/src/features/previews/data/previews_repository.dart';
import 'package:handoff_mobile/src/features/previews/domain/preview.dart';
import 'package:handoff_mobile/src/features/previews/presentation/preview_screen.dart';
import 'package:handoff_mobile/src/features/rooms/domain/room.dart';

Map<String, dynamic> _json({String status = 'done', String? error}) => {
  'id': 'v1',
  'status': status,
  'surfaces': {'wall': 'P02', 'floor': 'G03'},
  'sourcePhotoId': 'ph1',
  'roomId': 'r1',
  'applied': [
    {'surface': 'floor', 'textureId': 'G03', 'coveragePct': 2.2},
    {'surface': 'wall', 'textureId': 'P02', 'coveragePct': 44.3},
  ],
  'notes': ['Ảnh chỉ để xem trước.'],
  'error': ?error,
  'before': status == 'done'
      ? {'photoId': 'b', 'url': 'https://x/b.jpg', 'expiresAt': null, 'thumbUrl': 'https://x/bt.jpg'}
      : null,
  'after': status == 'done'
      ? {'photoId': 'a', 'url': 'https://x/a.jpg', 'expiresAt': null, 'thumbUrl': 'https://x/at.jpg'}
      : null,
};

const _textures = [
  TextureSample(
    id: 'G03',
    name: 'Gạch vân gỗ',
    surfaces: ['floor'],
    imageUrl: '/v1/retexture/textures/G03/image',
    tileCm: [15, 80],
  ),
  TextureSample(id: 'P02', name: 'Sơn xanh sage', surfaces: ['wall'], imageUrl: '/v1/retexture/textures/P02/image'),
];

/// Repository giả: ghi lại yêu cầu tạo, job xong ngay.
class _FakeRepo implements PreviewsRepository {
  final created = <(String, Map<String, String>)>[];
  @override
  Future<Result<List<TextureSample>>> textures() async => const Ok(_textures);
  @override
  Future<Result<List<Preview>>> list(String projectId, {String? roomId}) async =>
      Ok([if (created.isNotEmpty) Preview.fromJson(_json())]);
  @override
  Future<Result<Preview>> create(
    String projectId, {
    required String photoId,
    required Map<String, String> surfaces,
  }) async {
    created.add((photoId, surfaces));
    return Ok(Preview.fromJson(_json(status: 'processing')));
  }

  @override
  Future<Result<Preview>> get(String id) async => Ok(Preview.fromJson(_json()));
  @override
  Future<Result<Preview>> waitDone(String id, {Duration every = Duration.zero, Duration timeout = Duration.zero}) =>
      get(id);
}

/// Gateway giả cho waitDone: trả lần lượt các trạng thái.
class _SeqApi implements ApiClient {
  _SeqApi(this.items);
  final List<Map<String, dynamic>> items;
  @override
  Future<Result<T>> get<T>(String path, T Function(dynamic json) parse) async => Ok(parse(items.removeAt(0)));
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  test('Preview.fromJson: tóm tắt theo thứ tự sàn → tường → trần, ảnh trước/sau', () {
    final v = Preview.fromJson(_json());
    expect(v.summary, 'Sàn G03 · Tường P02');
    expect(v.isDone, isTrue);
    expect(v.applied.last.coveragePct, 44.3);
    expect(v.after!.url, 'https://x/a.jpg');
    final p = Preview.fromJson(_json(status: 'processing'));
    expect((p.isProcessing, p.before), (true, null));
  });

  test('waitDone: hỏi lại tới khi xong; failed → Err kèm lý do', () async {
    final ok = await PreviewsRepository(
      _SeqApi([_json(status: 'processing'), _json()]),
    ).waitDone('v1', every: Duration.zero);
    expect(ok, isA<Ok<Preview>>());
    final bad = await PreviewsRepository(_SeqApi([_json(status: 'failed', error: 'Không thấy tường')])).waitDone('v1');
    expect((bad as Err<Preview>).error, isA<ApiException>().having((e) => e.message, 'message', 'Không thấy tường'));
  });

  testWidgets('BeforeAfterSlider: kéo vạch đổi tỉ lệ trước/sau', (t) async {
    final key = GlobalKey<BeforeAfterSliderState>();
    await t.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: 400,
            height: 300,
            child: BeforeAfterSlider(
              key: key,
              before: const ColoredBox(color: Colors.red),
              after: const ColoredBox(color: Colors.blue),
            ),
          ),
        ),
      ),
    );
    expect(key.currentState!.split, 0.5);
    expect(find.text('Trước'), findsOneWidget);
    await t.drag(find.byKey(const Key('before-after')), const Offset(100, 0));
    expect(key.currentState!.split, closeTo(0.75, 0.02));
    await t.drag(find.byKey(const Key('before-after')), const Offset(-1000, 0));
    expect(key.currentState!.split, 0);
  });

  testWidgets('màn xem trước: chọn mẫu theo bề mặt → gửi đúng ảnh + mẫu → hiện so trước/sau', (t) async {
    final repo = _FakeRepo();
    await t.binding.setSurfaceSize(const Size(900, 1600));
    await t.pumpWidget(
      MaterialApp(
        home: PreviewScreen(
          projectId: 'p1',
          room: const Room(id: 'r1', name: 'Phòng ngủ'),
          photos: const [PhotoRef(id: 'ph1', kind: 'measure', thumbUrl: 'https://x/t.jpg', roomId: 'r1')],
          repo: repo,
          tasks: BackgroundTasks(),
        ),
      ),
    );
    await t.pumpAndSettle();
    // Chưa chọn mẫu nào → nút tắt. Trần không có mẫu → chỉ "Giữ nguyên".
    expect(t.widget<FilledButton>(find.byKey(const Key('preview-run'))).onPressed, isNull);
    expect(find.byKey(const Key('texture-ceiling-P02')), findsNothing);

    await t.tap(find.byKey(const Key('texture-floor-G03')));
    await t.tap(find.byKey(const Key('texture-wall-P02')));
    await t.pump();
    await t.tap(find.byKey(const Key('preview-run')));
    await t.pumpAndSettle();
    expect(repo.created.single.$1, 'ph1');
    expect(repo.created.single.$2, {'floor': 'G03', 'wall': 'P02'});
    expect(find.byType(BeforeAfterSlider), findsOneWidget);
    expect(find.text('Sàn phủ 2% ảnh · Tường phủ 44% ảnh'), findsOneWidget);
    expect(find.text('Đã thử'), findsOneWidget);
  });
}
