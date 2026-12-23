import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:handoff_mobile/src/common/common.dart';
import 'package:handoff_mobile/src/features/assistant/domain/assistant.dart';
import 'package:handoff_mobile/src/features/estimates/data/estimates_repository.dart';
import 'package:handoff_mobile/src/features/estimates/presentation/work_detail_sheet.dart';
import 'package:handoff_mobile/src/features/estimates/presentation/estimate_builder_screen.dart';
import 'package:handoff_mobile/src/features/estimates/presentation/work_picker_screen.dart';
import 'package:handoff_mobile/src/features/projects/presentation/price_region_row.dart';
import 'helpers/fake_api.dart';
import 'helpers/ui.dart';

const _project = '/v1/projects/p1';
const _catalog = '$_project/catalog/work-items';
const _common = '$_catalog?common=true&offset=0&limit=30';
const _paint = <String, dynamic>{
  'code': 'AK.84112',
  'label': 'Sơn hai lớp',
  'unit': 'm2',
  'unitPrice': 23456,
  'surfaces': [
    {'surface': 'wall', 'work': 'paint'},
    {'surface': 'ceiling', 'work': 'AK.84112'},
  ],
};
const _other = <String, dynamic>{
  'code': 'BA.18202',
  'label': 'Tháo cửa',
  'unit': 'm3',
  'unitPrice': 12500,
  'surfaces': [],
  'kind': 'repair',
  'hasEstimated': true,
};

Map<String, dynamic> page(List items) => {'items': items, 'total': items.length, 'groups': []};

Future<void> setup(WidgetTester t, Routes routes, Widget child) async {
  await t.binding.setSurfaceSize(const Size(400, 810));
  addTearDown(() => t.binding.setSurfaceSize(null));
  await bootWithFakeApi(routes, signIn: false);
  await t.pumpWidget(uiApp(child));
  await t.pumpAndSettle();
}

void main() {
  testWidgets('Lọc nhóm và loại việc, xem tiếp mà vẫn giữ lựa chọn', (t) async {
    Map<String, dynamic> catalog(List items, {int? total}) => {
      ...page(items),
      'groups': [
        {'id': 'pha', 'name': 'Phá dỡ', 'count': 2},
      ],
      'total': total ?? items.length,
    };
    await setup(t, {
      _common: (_) => catalog([_paint]),
      '$_catalog?group=pha&offset=0&limit=30': (_) => catalog([_other]),
      '$_catalog?group=pha&kind=repair&offset=0&limit=30': (_) => catalog([_other], total: 2),
      '$_catalog?group=pha&kind=repair&offset=1&limit=30': (_) => catalog([
        {..._other, 'code': 'SA.11332', 'label': 'Phá tường'},
      ], total: 2),
    }, const WorkPickerScreen(projectId: 'p1'));
    await t.ensureVisible(find.text('Phá dỡ (2)'));
    await t.pumpAndSettle();
    await t.tap(find.text('Phá dỡ (2)'));
    await t.pumpAndSettle();
    expect(find.text('Tháo cửa'), findsOneWidget);
    await t.tap(find.text('Sửa chữa').first);
    await t.pumpAndSettle();
    await t.tap(find.text('Khác'));
    await t.pump();
    await t.tap(find.text('Xem thêm'));
    await t.pumpAndSettle();
    expect(find.text('Phá tường'), findsOneWidget);
    expect(find.text('Thêm 1 việc'), findsOneWidget);
  });

  testWidgets('Cùng một việc chọn được tường và trần, khu vực chưa đo phải nhập tay', (t) async {
    dynamic body;
    await setup(t, {
      '$_project/rooms': (_) => {
        'items': [
          {'id': 'r1', 'name': 'Bếp'},
        ],
      },
      _common: (_) => page([_paint]),
      '$_project/estimates/preview': (data) {
        body = data;
        return {
          'lines': [
            for (final _ in body['items'])
              {
                'directCost': {'median': 35000},
              },
          ],
        };
      },
    }, const EstimateBuilderScreen(projectId: 'p1'));
    await t.tap(find.byKey(const Key('add-r1')));
    await t.pumpAndSettle();
    await t.tap(find.text('Tường'));
    await t.tap(find.text('Trần'));
    await t.pump();
    await t.tap(find.text('Thêm 2 việc'));
    await t.pumpAndSettle();
    expect(find.textContaining('Nhập số dương'), findsNWidgets(2));
    await t.enterText(find.byKey(const Key('qty-r1:wall:paint')), '8,25');
    await t.enterText(find.byKey(const Key('qty-r1:ceiling:AK.84112')), '4');
    await t.pump(const Duration(milliseconds: 500));
    await t.pumpAndSettle();
    expect(body['items'], [
      for (final (surface, work, qty) in [('wall', 'paint', '8.25'), ('ceiling', 'AK.84112', '4')])
        {'roomId': 'r1', 'surface': surface, 'work': work, 'quantity': qty, 'materials': {}, 'priceOverrides': {}},
    ]);
  });

  testWidgets('Lỗi tải việc có thử lại và trạng thái không có kết quả', (t) async {
    final routes = <String, Object? Function(Object?)>{};
    await setup(t, routes, const WorkPickerScreen(projectId: 'p1'));
    routes[_common] = (_) => page([]);
    await t.tap(find.text('Thử lại'));
    await t.pumpAndSettle();
    expect(find.text('Không có việc nào khớp, thử từ khác'), findsOneWidget);
  });

  testWidgets('Chi tiết 400 px · công, máy, giá mượn, lý do bắt buộc và ba mức giá', (t) async {
    final choice = EstimateSelection(
      surface: 'other',
      work: 'BA.18202',
      code: 'BA.18202',
      label: 'Tháo cửa',
      unit: 'm3',
    );
    await setup(
      t,
      {
        '$_catalog/BA.18202': (_) => {
          ..._other,
          'resources': [
            for (final (id, kind, name) in [('nc', 'labor', 'Thợ bậc 3'), ('may', 'machine', 'Máy cắt')])
              {
                'id': id,
                'kind': kind,
                'name': name,
                'quantity': '0.2',
                'unit': 'ca',
                'priceBasis': 'borrowed',
                'borrowedFrom': 'Hà Nội',
                'priceSource': 'Bảng giá tháng 3',
                'unitPrice': {'min': 100, 'median': 200, 'max': 300},
              },
          ],
        },
      },
      Scaffold(
        body: Builder(
          builder: (ctx) => TextButton(
            onPressed: () => showWorkDetail(ctx, 'p1', choice.code, selection: choice),
            child: const Text('Mở'),
          ),
        ),
      ),
    );
    await t.tap(find.text('Mở'));
    await t.pumpAndSettle();
    expect(find.text('Mượn giá Hà Nội'), findsNWidgets(2));
    expect(find.textContaining('Thợ bậc 3'), findsOneWidget);
    expect(find.textContaining('Máy cắt'), findsOneWidget);
    await t.tap(find.text('Sửa giá').last);
    await t.pumpAndSettle();
    expect(find.byType(TextField), findsNWidgets(2));
    await t.enterText(find.byType(TextField).first, '250');
    await t.tap(find.text('Lưu'));
    await t.pumpAndSettle();
    expect(choice.overrides, isEmpty);
    await t.enterText(find.byType(TextField).last, 'Giá thuê');
    await t.tap(find.text('Lưu'));
    await t.pumpAndSettle();
    expect(choice.overrides['may'], {'min': 250, 'median': 250, 'max': 250, 'reason': 'Giá thuê'});
    await t.tap(find.text('Sửa giá').first);
    await t.pumpAndSettle();
    await t.tap(find.text('Nhập 3 mức'));
    await t.pumpAndSettle();
    expect(find.byType(TextField), findsNWidgets(4));
    await t.enterText(find.byType(TextField).last, 'Giá đội');
    await t.tap(find.text('Lưu'));
    await t.pumpAndSettle();
    expect(choice.overrides['nc'], {'min': 100, 'median': 200, 'max': 300, 'reason': 'Giá đội'});
  });

  testWidgets('400 px · tìm trễ 350 ms, chọn nhiều việc, khoá dòng đã có', (t) async {
    var searched = 0;
    await setup(t, {
      _common: (_) => page([_paint]),
      '$_catalog?q=cua&offset=0&limit=30': (_) {
        searched++;
        return page([_other]);
      },
    }, const WorkPickerScreen(projectId: 'p1', roomId: 'r1', existing: {'r1:wall:paint'}));
    expect(find.text('Tường · Đã chọn'), findsOneWidget);
    await t.tap(find.text('Trần'));
    await t.pump();
    await t.enterText(find.byKey(const Key('work-search')), 'cua');
    await t.pump(const Duration(milliseconds: 349));
    expect(searched, 0);
    await t.pump(const Duration(milliseconds: 1));
    expect(searched, 1);
    await t.pumpAndSettle();
    expect(find.text('Ước tính'), findsOneWidget);
    await t.tap(find.text('Khác'));
    await t.pump();
    expect(find.text('Thêm 2 việc'), findsOneWidget);
  });

  testWidgets('Việc chung không lưu số sai, dấu phẩy và preview sau 500 ms', (t) async {
    final requests = <dynamic>[];
    await setup(t, {
      '$_project/rooms': (_) => {
        'items': [
          {'id': 'r1', 'name': 'Bếp'},
        ],
      },
      _common: (_) => page([_other]),
      '$_project/estimates/preview': (b) {
        requests.add(b);
        return {
          'lines': [
            {
              'directCost': {'median': 123456},
            },
          ],
        };
      },
    }, const EstimateBuilderScreen(projectId: 'p1'));
    expect(find.text('Chưa có số đo, nhập tay'), findsOneWidget);
    await t.tap(find.byKey(const Key('add-chung')));
    await t.pumpAndSettle();
    await t.tap(find.text('Khác'));
    await t.pump();
    await t.tap(find.text('Thêm 1 việc'));
    await t.pumpAndSettle();
    final qty = find.byKey(const Key('qty-chung:other:BA.18202'));
    for (final v in ['0', '-2', '1,2345', '1000001', '']) {
      await t.enterText(qty, v);
      await t.pump(const Duration(milliseconds: 510));
      expect(find.textContaining('Nhập số dương'), findsOneWidget);
      expect(t.widget<AppButton>(find.byKey(const Key('calc-estimate'))).isButtonDisabled, isTrue);
    }
    await t.enterText(qty, '2,375');
    await t.pump(const Duration(milliseconds: 499));
    expect(requests, isEmpty);
    await t.pump(const Duration(milliseconds: 1));
    await t.pumpAndSettle();
    expect(requests.single['items'], [
      {'surface': 'other', 'work': 'BA.18202', 'quantity': '2.375', 'materials': {}, 'priceOverrides': {}},
    ]);
    expect(find.text('Tạm tính ${vnd(123456)}'), findsOneWidget);
  });

  for (final legacy in [true, false]) {
    testWidgets('Áp proposal ${legacy ? "cũ" : "TT38"} · giữ đúng tài nguyên, số đo và mã việc', (t) async {
      final work = legacy ? 'tile' : 'AK.51240';
      final code = legacy ? 'AK.51280' : work;
      dynamic posted;
      final line = ProposalLine.fromJson({
        'roomId': 'r1',
        'surface': 'floor',
        'work': work,
        'resourceId': legacy ? 'tile_floor' : 'gach-2',
        if (!legacy) 'categoryId': 'gach',
        'material': {'id': 'sp1', 'categoryId': 'gach', 'name': 'Gạch A', 'unit': 'm2'},
      });
      await setup(t, {
        '$_project/rooms': (_) => {
          'items': [
            {
              'id': 'r1',
              'name': 'Bếp',
              'measurement': {
                'status': 'confirmed',
                'source': 'manual',
                'id': 'm',
                'areas': {'floorM2': '12.00'},
              },
            },
          ],
        },
        '$_project/catalog/works': (_) => {
          'items': [
            {'surface': 'floor', 'work': 'tile', 'normCode': code},
          ],
        },
        '$_catalog/$code': (_) => {
          'code': code,
          'label': 'Lát gạch',
          'unit': 'm2',
          'resources': [
            {'id': 'gach-1', 'categoryId': 'gach'},
            {'id': 'gach-2', 'categoryId': 'gach'},
          ],
        },
        '$_project/estimates/preview': (b) {
          posted = b;
          return {
            'lines': [
              {
                'directCost': {'median': 888},
              },
            ],
          };
        },
      }, EstimateBuilderScreen(projectId: 'p1', assistantLines: [line]));
      await t.pump(const Duration(milliseconds: 600));
      await t.pumpAndSettle();
      expect(find.text('Gạch A'), findsOneWidget);
      expect(posted['items'].single, {
        'roomId': 'r1',
        'surface': 'floor',
        'work': work,
        'materials': {
          (legacy ? 'gach-1' : 'gach-2'): {'materialId': 'sp1'},
        },
        'priceOverrides': {},
      });
    });
  }

  testWidgets('Đổi vùng thủ công rồi trả về tự động theo địa chỉ', (t) async {
    final patches = <Object?>[];
    await setup(t, {
      '/v1/profile-options': (_) => {
        'regions': [
          {'id': 'da-nang', 'name': 'Đà Nẵng'},
          {'id': 'ha-noi', 'name': 'Hà Nội'},
          {'id': 'ho-chi-minh', 'name': 'TP.HCM'},
        ],
      },
      'PATCH $_project': (b) {
        patches.add(b);
        return {'region': (b as Map)['region'] ?? 'da-nang', 'regionSource': b['regionSource'] ?? 'manual'};
      },
    }, const Scaffold(body: PriceRegionRow(project: {'id': 'p1', 'region': 'da-nang', 'regionSource': 'address'})));
    for (final name in ['Hà Nội', 'Tự động theo địa chỉ']) {
      await t.tap(find.text('Đổi'));
      await t.pumpAndSettle();
      await t.tap(find.text(name).last);
      await t.pumpAndSettle();
      expect(find.text('Giá theo: ${patches.length == 1 ? "Hà Nội" : "Đà Nẵng"}'), findsOneWidget);
    }
    expect(patches, [
      {'region': 'ha-noi'},
      {'regionSource': 'address'},
    ]);
  });
}
