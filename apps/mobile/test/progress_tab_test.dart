import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart' show CancelToken;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:handoff_mobile/src/common/common.dart';
import 'package:handoff_mobile/src/core/di/injector.dart';
import 'package:handoff_mobile/src/core/network/api_client.dart';
import 'package:handoff_mobile/src/core/network/api_exception.dart';
import 'package:handoff_mobile/src/core/photos/project_photos_repository.dart';
import 'package:handoff_mobile/src/core/result/result.dart';
import 'package:handoff_mobile/src/features/payments/data/payments_repository.dart';
import 'package:handoff_mobile/src/features/schedule/presentation/progress_tab.dart';
import 'package:handoff_mobile/src/features/schedule/domain/schedule_geometry.dart';
import 'package:handoff_mobile/src/features/schedule/presentation/schedule_chart.dart';
import 'package:handoff_mobile/src/features/change_orders/change_orders_repository.dart' show ChangeOrdersRepository;

import 'helpers/ui.dart';

final _file = UploadFile('anh.png', base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jRZkAAAAASUVORK5CYII=',
));

/// F1 [2]: giữ repository thật để kiểm tra cả body gửi gateway.
class _ProgressApi implements ApiClient {
  final writes = <Json>[];
  final history = <Json>[];
  int uploads = 0;
  Completer<void>? uploadGate;
  bool failSave = false;
  bool failSchedule = false;
  bool unsigned = false;
  final patches = <String>[];
  final tasks = <Json>[];
  final moves=<Json>[];
  final previews=<Json>[],creates=<Json>[],adds=<Json>[],orders=<Json>[];
  final removed=<String>[];
  Json terms={};
  List<Json> draft=[];
  Completer<void>? moveGate;
  int? moveError;
  bool conflict=false;
  int reads=0;
  Json get schedule => {
    'unscheduledChangeOrders':orders,
    'schedule': tasks.isEmpty
        ? null
        : {
            'id': 's',
            'projectId': 'p',
            'quoteId': 'q',
            'workers': 3,
            'workSunday': false,
            'revision': 1,
            'tasks': tasks,
          },
  };

  Json get progress => {
    'overallPct': '25.00',
    'lines': [
      for (var i = 0; i < 2; i++)
        {'index': i, 'percent': i == 0 ? 50 : 0, 'room': 'Bếp', 'surface': 'wall',
          'normName': i == 0 ? 'Sơn' : 'Ốp', 'quantity': '3', 'unit': 'm2'},
    ],
    'history': history,
  };

  @override
  Future<Result<T>> get<T>(String path, T Function(dynamic json) parse) async {
    if (path.endsWith('/schedule')) {
      reads++;
      if (failSchedule) return const Err(ApiException('NETWORK', 'Mất kết nối'));
      return Ok(parse(schedule));
    }
    if(path.endsWith('/quotes')){
      return Ok(parse({'items':[{'status':'draft'},{'status':'approved','id':'q','terms':terms}]}));
    }
    if (path.endsWith('/change-orders')) {
      return Ok(
        parse({
          'items': [
            {'id': 'co', 'seq': 7},
          ],
        }),
      );
    }
    if (unsigned) return const Err(ApiException('CONFLICT', 'Chưa ký hợp đồng', status: 409));
    return Ok(parse(progress));
  }

  @override
  Future<Result<T>> patch<T>(String path, Object? body, T Function(dynamic) parse) async {
    patches.add(path);
    if((body as Json).containsKey('done')){
      expect(body, {'done': true});
    }else{
      moves.add(body);
      await moveGate?.future;
      if(moveError!=null)return Err(ApiException('ERROR','Không lưu được lịch',status:moveError));
      final task=tasks.firstWhere((t)=>path.endsWith('/${t['id']}'));
      task.addAll(body);
    }
    return Ok(parse(schedule));
  }

  @override
  Future<Result<T>> post<T>(String path,Object? body,T Function(dynamic) parse)async{
    final b=body as Json;
    if(path=='/v1/quotes/q/schedule-preview'){
      previews.add(b);
      return Ok(parse({'tasks':draft,'endDate':draft.last['end']}));
    }
    if(path.endsWith('/schedule/tasks')){
      adds.add(b);
      if(b['kind']=='change_order')orders.clear();
      tasks.add({...b,'name':b['name']??'Phát sinh','id':'new','ref':'${b['kind']}:new','dayKind':b['dayKind']??'work','basis':'manual'});
    }else{
      expect(path,'/v1/projects/p/schedule');
      creates.add(b);
      for(final t in b['tasks']){
        tasks.add({...t,'kind':'line','dayKind':'work','name':'Sơn','basis':'default','id':'saved','lineIndex':0});
      }
      if(conflict)return const Err(ApiException('CONFLICT','Dự án đã có lịch',status:409));
    }
    return Ok(parse(schedule));
  }

  @override
  Future<Result<void>> delete(String path)async{
    removed.add(path);
    tasks.removeWhere((t)=>path.endsWith('/${t['id']}'));
    return const Ok(null);
  }

  @override
  Future<Result<T>> put<T>(String path, Object? body, T Function(dynamic json) parse) async {
    expect(path, '/v1/projects/p/progress');
    writes.add(body as Json);
    if (failSave) return const Err(ApiException('NETWORK', 'Lỗi kết nối'));
    return Ok(parse(progress));
  }

  @override
  Future<Result<T>> upload<T>(
    String path, {
    required Map<String, String> fields,
    required List<(List<int>, String)> files,
    required T Function(dynamic json) parse,
    void Function(double)? onProgress,
    CancelToken? cancelToken,
  }) async {
    expect(fields['kind'], 'progress');
    await uploadGate?.future;
    return Ok(parse({'items': [{'id': 'ph${++uploads}', 'thumbUrl': 'https://x/a.png'}]}));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<void> _open(
  WidgetTester t, {
  bool contractor = true,
  PickPhotos? camera,
  bool small = false,
  bool acceptance = false,
  bool closed=false,
}) async {
  t.view.physicalSize = (small ? const Size(360, 640) : const Size(375, 812)) * t.view.devicePixelRatio;
  if (small) {
    t.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
  }
  addTearDown(t.view.resetPhysicalSize);
  await t.pumpWidget(
    uiApp(
      Scaffold(
        body: ProgressTab(
          projectId: 'p',
          isContractor: contractor,
          canEdit:!closed,
          canChangePercent: !acceptance,
          camera: camera ?? (limit) async => [_file],
          pick: (limit) async => [_file, _file],
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
}

Future<void> _tap(WidgetTester t, Finder target) async {
  await t.ensureVisible(target);
  await t.pump();
  await t.tap(target);
  await t.pumpAndSettle();
}

Future<void> _showPrompt(WidgetTester t) async {
  final target = find.byKey(const Key('progress-save'));
  await t.ensureVisible(target);
  await t.pump();
  await t.tap(target);
  // Nút lưu vẫn đang chờ lựa chọn trong hộp xác nhận.
  await t.pump();
  await t.pump(const Duration(milliseconds: 500));
}

Future<void> _chooseJob(WidgetTester t, String title) async {
  await _tap(t, find.byKey(const Key('progress-job')).last);
  await t.tapAt(t.getCenter(find.text(title).last));
  await t.pumpAndSettle();
}

void main() {
  late _ProgressApi api;
  final save = find.byKey(const Key('progress-save'));
  final camera = find.byKey(const Key('photo-camera'));
  final gallery = find.byKey(const Key('photo-add'));
  setUp(() {
    api = _ProgressApi();
    getIt
      ..registerSingleton<ApiClient>(api)
      ..registerSingleton(ChangeOrdersRepository(api))
      ..registerSingleton(BackgroundTasks())
      ..registerSingleton(SwrCache())
      ..registerSingleton(PaymentsRepository(api))
      ..registerSingleton(ProjectPhotosRepository(api));
  });
  tearDown(() => getIt.reset());

  final today = ScheduleGeometry.vietnamDay(DateTime.now());
  String date(int n) => ScheduleGeometry.iso(today.add(Duration(days: n)));
  Json task(String id, {String kind = 'free', int first = 0, int last = 1}) => {
    'id': id,
    'kind': kind,
    'name': 'Việc $id',
    'workers': 3,
    'dayKind': 'work',
    'basis': 'manual',
    'start': date(first),
    'end': date(last),
    'percent': kind == 'line' ? 50 : 0,
    'status': 'doing',
    'done': false,
    'ref': kind == 'line' ? 'line:0' : '$kind:$id',
    if (kind == 'line') 'lineIndex': 0,
    if (kind == 'change_order') 'changeOrderId': 'co',
  };
  Finder day(int n) => find.byKey(Key('day-${date(n)}'));

  Finder key(String value)=>find.byKey(Key(value));
  Future<void> move(WidgetTester t,Finder bar,double dx,{int extra=0})async{
    final drag=await t.startGesture(t.getCenter(bar));
    await t.pump(const Duration(milliseconds:600));
    await drag.moveBy(Offset(dx,0));
    await t.pump();
    expect(key('drag-label'),findsOneWidget);
    if(extra>0)await t.pump(Duration(milliseconds:extra));
    await drag.up();
    await t.pump();
  }

  testWidgets('F1 [9] hôm nay hiện việc chậm, lưu % đúng ngày và không ghi % cho việc tự thêm',(t)async{
    api.tasks.addAll([task('sơn',kind:'line',first:-3,last:-1),task('dry'),{...task('xong',first:-2,last:-1),'done':true}]);
    await _open(t,small:true);
    expect(find.bySemanticsLabel(RegExp('Việc dry.*%')),findsNothing);
    await t.tap(day(0));
    await t.pumpAndSettle();
    expect(find.text('Việc đang chậm'),findsOneWidget);
    expect(find.byType(CheckboxListTile),findsOneWidget);
    t.widget<Slider>(find.byType(Slider)).onChanged!(90);
    await t.pump();
    await _tap(t,save);
    expect(api.writes.single,{'workDate':date(0),'lines':[{'index':0,'percent':90}]});
    await t.tap(day(1));
    await t.pumpAndSettle();
    expect(find.text('Việc đang chậm'),findsNothing);
  });

  testWidgets('F1 [9] nhấn giữ dời thân, thấy vị trí tạm, lỗi mạng hoàn tác và 409 tải lại',(t)async{
    api.tasks.add(task('dry',last:0));
    api.moveGate=Completer<void>();
    api.moveError=500;
    await _open(t,small:true);
    final bar=key('bar-free:dry');
    final original=t.getCenter(bar);
    await move(t,bar,36);
    expect(t.getCenter(bar).dx,closeTo(original.dx+36,.1));
    expect(api.moves.single,{'start':date(1),'end':date(1),'shiftFollowing':false});
    api.moveGate!.complete();
    await t.pumpAndSettle();
    expect(t.getCenter(bar),original);
    expect(find.text('Không lưu được lịch'),findsOneWidget);
    api.moveError=409;
    await move(t,bar,36);
    await t.pumpAndSettle();
    expect(api.reads,2);
    expect(t.getCenter(bar),original);
  });

  testWidgets('F1 [9] hai mép 44dp, tối thiểu một ngày, hỏi và huỷ, dời cả, tự cuộn',(t)async{
    api.tasks.addAll([task('dry'),task('next',first:2,last:4)]);
    await _open(t);
    final bar=key('bar-free:dry');
    await t.tap(bar);
    await t.pumpAndSettle();
    final left=key('handle-start-free:dry'),right=key('handle-end-free:dry');
    expect(t.getSize(left),const Size(44,44));
    expect(t.getSize(right),const Size(44,44));
    await t.drag(left,const Offset(80,0));
    await t.pumpAndSettle();
    expect(api.moves.single['start'],date(1));
    expect(api.moves.single['end'],date(1));
    await t.drag(right,const Offset(72,0));
    await t.pumpAndSettle();
    expect(find.text('Dời luôn 1 việc sau?'),findsOneWidget);
    await t.tap(find.text('Huỷ'));
    await t.pumpAndSettle();
    expect(api.moves,hasLength(1));
    await t.drag(right,const Offset(72,0));
    await t.pumpAndSettle();
    await t.tap(find.text('Dời cả'));
    await t.pumpAndSettle();
    expect(api.moves.last['shiftFollowing'],true);
    final x=t.getCenter(bar).dx;
    await move(t,bar,360-x,extra:480);
    await t.pumpAndSettle();
    expect(DateTime.parse(api.moves.last['start']).isAfter(DateTime.parse(date(4))),true);
  });

  testWidgets('F1 [9] khách và dự án đóng chỉ mở chi tiết, không có tay nắm',(t)async{
    api.tasks.add(task('dry'));
    for(final closed in [false,true]){
      await _open(t,contractor:closed,closed:closed);
      expect(key('add-free'),findsNothing);
      await t.tap(key('bar-free:dry'));
      await t.pumpAndSettle();
      expect(find.text('Chi tiết việc'),findsOneWidget);
      expect(find.text('Sửa ngày'),findsNothing);
      expect(key('handle-end-free:dry'),findsNothing);
      await t.pumpWidget(const SizedBox());
    }
    expect(api.moves,isEmpty);
  });

  testWidgets('F1 [9] sửa số thợ không gửi ngày, thêm và xoá việc, xếp phát sinh',(t)async{
    api.tasks.add(task('sơn',kind:'line'));
    api.orders.add({'id':'co','seq':7,'reason':'Sơn thêm','deltaVnd':100});
    await _open(t,small:true);
    await t.tap(key('bar-line:0'));
    await t.pumpAndSettle();
    await _tap(t,find.text('Sửa ngày'));
    await t.enterText(key('task-Số thợ'),'5');
    await _tap(t,key('task-submit'));
    expect(api.moves.single,{'workers':5,'shiftFollowing':false});
    await _tap(t,key('add-free'));
    await t.enterText(key('task-name'),'Chờ khô');
    await t.enterText(key('task-Số ngày'),'3');
    await _tap(t,find.text('Việc làm'));
    await _tap(t,find.text('Chờ (tính cả ngày nghỉ)').last);
    await _tap(t,key('task-submit'));
    expect(api.adds.single,{'start':date(0),'end':date(2),'name':'Chờ khô','dayKind':'wait','workers':3,'kind':'free'});
    await t.tap(key('bar-free:new'));
    await t.pumpAndSettle();
    await _tap(t,find.byTooltip('Xoá việc'));
    expect(api.removed,isEmpty);
    await t.tapAt(t.getCenter(find.text('Xoá')));
    await t.pumpAndSettle();
    expect(api.removed,['/v1/schedule-tasks/new']);
    await _tap(t,key('add-order-co'));
    await _tap(t,key('task-submit'));
    expect(api.adds.last['changeOrderId'],'co');
    expect(key('add-order-co'),findsNothing);
  });

  testWidgets('F1 [9] nháp báo giá đã duyệt, kéo tại máy, xác nhận xếp lại và bỏ, POST gặp 409',(t)async{
    api.terms={'startDate':date(0),'schedule':{'workers':3,'workSunday':true,'days':{'line:0':1}}};
    api.draft=[{'ref':'line:0','name':'Sơn','workDays':1,'kind':'work','start':date(0),'end':date(0),'workers':3,'basis':'default'}];
    api.conflict=true;
    await _open(t,small:true);
    await _tap(t,find.text('Tạo lịch'));
    expect(api.previews.single['workers'],3);
    expect(api.previews.single['days'],{'line:0':1});
    expect(find.text('Sơn · ước lượng'),findsOneWidget);
    await move(t,key('bar-line:0'),36);
    await t.pumpAndSettle();
    expect(api.creates,isEmpty);
    expect(api.moves,isEmpty);
    expect(api.previews,hasLength(1));
    await t.enterText(key('schedule-workers'),'4');
    await t.pumpAndSettle();
    await _tap(t,find.text('Xếp lại lịch'));
    await t.tapAt(t.getCenter(find.text('Huỷ')));
    await t.pumpAndSettle();
    expect(api.previews,hasLength(1));
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.text('Bỏ thay đổi?'),findsOneWidget);
    await t.tapAt(t.getCenter(find.text('Huỷ')));
    await t.pumpAndSettle();
    await _tap(t,key('use-schedule'));
    expect(api.creates.single['tasks'].single['start'],date(1));
    expect(api.reads,greaterThan(1));
    expect(key('use-schedule'),findsNothing);
    expect(key('bar-line:0'),findsOneWidget);
  });

  testWidgets('F1 [8] chưa ký, không lịch và lỗi lịch vẫn dùng được tiến độ', (t) async {
    api.unsigned = true;
    await _open(t);
    expect(find.text('Chưa ký hợp đồng'), findsOneWidget);
    api.unsigned = false;
    await t.pumpWidget(const SizedBox());
    await _open(t);
    expect(find.text('Chưa có lịch thi công'), findsOneWidget);
    expect(find.text('Tạo lịch'), findsOneWidget);
    api.failSchedule = true;
    await t.pumpWidget(const SizedBox());
    await _open(t);
    expect(find.textContaining('Không tải được lịch'), findsOneWidget);
    expect(find.byType(Slider), findsNWidgets(2));
    expect(save, findsOneWidget);
    api.failSchedule = false;
    await _tap(t, find.text('Thử lại'));
    expect(find.text('Chưa có lịch thi công'), findsOneWidget);
  });

  testWidgets('F1 [8] 360x640, chữ 1.3, giữ cột tên và đầu ngày, vuốt không mở việc', (t) async {
    api.tasks.addAll([
      task('sơn', kind: 'line', first: -100, last: 80),
      task('ps', kind: 'change_order'),
      for (int i = 0; i < 15; i++) task('dài nhiều chữ để kiểm tra cột tên $i'),
    ]);
    await _open(t, small: true);
    expect(t.getSize(find.byType(ScheduleChart)).height, lessThanOrEqualTo(352));
    expect(day(0), findsOneWidget);
    expect(find.textContaining('PS #7'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('Việc sơn.*Đang làm.*50%')), findsOneWidget);
    final name = find.text('Việc sơn');
    final pos = t.getTopLeft(name);
    await t.dragFrom(t.getCenter(day(0)) + const Offset(0, 50), const Offset(-90, 0));
    await t.pumpAndSettle();
    expect(t.getTopLeft(name), pos);
    expect(find.byType(AppBottomSheet), findsNothing);
    await _tap(t, find.text('Tuần'));
    // F1 [10]: mức Tuần chỉ ghi ngày thứ Hai, không chen thứ của từng ngày.
    expect(find.text('CN'), findsNothing);
    expect(find.textContaining(RegExp(r'^\d+/\d+$')), findsWidgets);
    final header = t.getTopLeft(find.text('Hôm nay'));
    await t.drag(find.byKey(const Key('schedule-rows')), const Offset(0, -185));
    await t.pumpAndSettle();
    expect(t.getTopLeft(find.text('Hôm nay')), header);
    expect(t.getTopLeft(find.text('Việc dài nhiều chữ để kiểm tra cột tên 4')).dy, lessThan(pos.dy + 6 * 44));
    expect(api.patches, isEmpty);
  });

  testWidgets('F1 [8] lưu ngày đã chọn, chỉ gửi % dòng và PATCH Xong riêng, thử lại không gửi trùng', (t) async {
    api.tasks.addAll([task('ps', kind: 'change_order', first: -1), task('sơn', kind: 'line', first: -1), task('khác')]);
    await _open(t, small: true);
    await t.tap(day(-1));
    await t.pumpAndSettle();
    expect(find.byType(Slider), findsOneWidget);
    expect(find.byType(CheckboxListTile), findsOneWidget);
    await _tap(t, find.byKey(const Key('done-ps')));
    await _tap(t, find.byTooltip('Tăng số thợ'));
    await _tap(t, camera);
    t.widget<Slider>(find.byType(Slider)).onChanged!(65);
    await t.pump();
    api.failSave = true;
    await _tap(t, save);
    expect(find.text('Lỗi kết nối'), findsOneWidget);
    api.failSave = false;
    await _tap(t, save);
    expect(api.patches, ['/v1/schedule-tasks/ps']);
    expect(api.writes.last, {
      'lines': [
        {'index': 0, 'percent': 65},
      ],
      'workDate': date(-1),
      'workers': 1,
      'photoIds': ['ph1'],
      'photoTags': [
        {'photoId': 'ph1', 'taskId': 'ps', 'stage': 'during'},
      ],
    });
    expect(find.byType(AppBottomSheet), findsNothing);
  });

  testWidgets('F1 [8] thả thanh 100% nhắc ảnh Xong, chọn Để sau không hỏi lần hai', (t) async {
    api.tasks.add(task('sơn', kind: 'line'));
    await _open(t, small: true);
    await t.tap(day(0));
    await t.pumpAndSettle();
    final slider = t.widget<Slider>(find.byType(Slider));
    slider.onChanged!(100);
    slider.onChangeEnd!(100);
    await t.pump();
    await t.pump(const Duration(milliseconds: 500));
    expect(find.text('Chụp ảnh hoàn thành?'), findsOneWidget);
    await t.tapAt(t.getCenter(find.text('Để sau')));
    await t.pumpAndSettle();
    await _tap(t, save);
    expect(api.writes.single['lines'], [
      {'index': 0, 'percent': 100},
    ]);
    expect(api.patches, isEmpty);
  });

  testWidgets('F1 [8] nghiệm thu cho ghi nhật ký, chỉ Xong không PUT tiến độ', (t) async {
    api.tasks.addAll([task('dry'), task('sơn', kind: 'line')]);
    await _open(t, small: true, acceptance: true);
    await t.tap(day(0));
    await t.pumpAndSettle();
    expect(find.byType(Slider), findsNothing);
    expect(camera, findsOneWidget);
    await _tap(t, find.byKey(const Key('done-dry')));
    await _tap(t, save);
    expect(api.patches, ['/v1/schedule-tasks/dry']);
    expect(api.writes, isEmpty);
  });

  testWidgets('F1 [8] chỉ lưu ảnh của việc tự thêm, không ghi % hay đánh dấu Xong', (t) async {
    api.tasks.add(task('dry'));
    await _open(t, small: true);
    await t.tap(day(0));
    await t.pumpAndSettle();
    await _tap(t, camera);
    await _tap(t, save);
    expect(api.writes.single, {
      'lines': [],
      'workDate': date(0),
      'photoIds': ['ph1'],
      'photoTags': [
        {'photoId': 'ph1', 'taskId': 'dry', 'stage': 'during'},
      ],
    });
    expect(api.patches, isEmpty);
  });

  testWidgets('F1 [8] ngày tương lai không sửa được, khách chỉ xem ảnh đúng ngày và so Trước / Xong', (t) async {
    api.tasks.addAll([task('dry'), task('sơn', kind: 'line')]);
    await _open(t, small: true);
    await t.tap(day(1));
    await t.pumpAndSettle();
    expect(find.byType(AppBottomSheet), findsOneWidget);
    expect(find.byType(Slider), findsNothing);
    expect(find.byType(CheckboxListTile), findsNothing);
    expect(save, findsNothing);
    await t.pumpWidget(const SizedBox());
    for (final n in [0, -2, -1]) {
      api.history.add({
        'workDate': date(n),
        'changes': [],
        'overallPct': '25.00',
        'note': 'Ghi chú $n',
        'photos': [
          for (final stage in ['before', 'after'])
            {'id': '$stage$n', 'taskId': 'dry', 'stage': stage, 'thumbUrl': 'https://x/$stage$n'},
        ],
      });
    }
    await _open(t, small: true, contractor: false);
    await t.tap(day(0));
    await t.pumpAndSettle();
    final sheet = find.byType(AppBottomSheet);
    expect(find.descendant(of: sheet, matching: find.byType(PhotoThumbs)), findsNWidgets(2));
    expect(find.descendant(of: sheet, matching: find.text('Ghi chú -2')), findsNothing);
    expect(find.byType(TextField), findsNothing);
    expect(find.byType(CheckboxListTile), findsNothing);
    expect(save, findsNothing);
    Navigator.pop(t.element(sheet));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('bar-free:dry')));
    await t.pumpAndSettle();
    final compare = t.widget<BeforeAfterSlider>(find.byType(BeforeAfterSlider));
    expect(((compare.before as Image).image as NetworkImage).url, 'https://x/before-2');
    expect(((compare.after as Image).image as NetworkImage).url, 'https://x/after0');
    expect(find.descendant(of: sheet, matching: find.byType(PhotoThumbs)), findsNWidgets(6));
  });

  testWidgets('F1 [2] chụp tiếp, áp nhãn cả lượt, sửa riêng và chỉ lưu ảnh', (t) async {
    await _open(t);
    expect(t.widget<AppButton>(save).isButtonDisabled, isTrue);
    await _tap(t, camera);
    expect(find.text('Chụp tiếp'), findsOneWidget);
    await _tap(t, camera);
    await _tap(t, find.byKey(const Key('stage-before')));
    await _tap(t, find.byKey(const Key('photo-item-1')));
    await _chooseJob(t, '2. Bếp · Tường · Ốp');
    await _tap(t, find.byKey(const Key('stage-after')).last);
    await _tap(t, find.widgetWithText(AppButton, 'Áp dụng cho ảnh này'));
    await _tap(t, save);
    expect(api.writes.single, {
      'lines': [],
      'photoIds': ['ph1', 'ph2'],
      'photoTags': [
        {'photoId': 'ph1', 'lineIndex': 0, 'stage': 'before'},
        {'photoId': 'ph2', 'lineIndex': 1, 'stage': 'after'},
      ],
    });
    expect(t.widget<AppButton>(save).isButtonDisabled, isTrue);
  });

  testWidgets('F1 [2] từ chối quyền chụp vẫn chọn được ảnh chung từ máy', (t) async {
    await _open(t, camera: (_) async => throw PlatformException(code: 'camera_access_denied'));
    await _tap(t, camera);
    expect(find.textContaining('Chưa được phép dùng máy ảnh'), findsOneWidget);
    await _tap(t, gallery);
    await _chooseJob(t, 'Ảnh chung');
    await _tap(t, find.byKey(const Key('photo-remove-0')));
    await _tap(t, save);
    expect(api.writes.single['photoTags'], [{'photoId': 'ph2', 'stage': 'during'}]);
  });

  testWidgets('F1 [2] chờ tải, giữ việc của ảnh và không mất bản nháp khi lưu lỗi', (t) async {
    api.uploadGate = Completer<void>();
    await _open(t);
    await t.tap(camera);
    await t.pump();
    expect(t.widget<AppButton>(save).isButtonDisabled, isTrue);
    api.uploadGate!.complete();
    await t.pumpAndSettle();
    t.widget<Slider>(find.byType(Slider).last).onChanged!(30);
    await t.pump();
    api.failSave = true;
    await _tap(t, save);
    expect(find.text('Lỗi kết nối'), findsOneWidget);
    expect(api.writes.single['photoTags'], [{'photoId': 'ph1', 'lineIndex': 0, 'stage': 'during'}]);
    api.failSave = false;
    await _tap(t, save);
    expect(api.writes, hasLength(2));
    expect(api.writes.first, api.writes.last);
    expect(api.uploads, 1);
  });

  testWidgets('F1 [2] 100% nhắc chụp và tự gắn Xong đúng dòng', (t) async {
    await _open(t);
    t.widget<Slider>(find.byType(Slider).last).onChanged!(100);
    await t.pump();
    await _showPrompt(t);
    expect(find.text('Chụp ảnh hoàn thành?'), findsOneWidget);
    await t.tapAt(t.getCenter(find.text('Chụp')));
    await t.pumpAndSettle();
    expect(api.writes.single['lines'], [{'index': 1, 'percent': 100}]);
    expect(api.writes.single['photoTags'], [{'photoId': 'ph1', 'lineIndex': 1, 'stage': 'after'}]);
  });

  testWidgets('F1 [2] Để sau vẫn lưu, đã có ảnh Xong thì không nhắc lại', (t) async {
    api.history.add({
      'changes': [], 'overallPct': '25.00', 'workDate': '2026-02-05',
      'photos': [{'id': 'ph', 'thumbUrl': 'https://x/a.png', 'lineIndex': 0, 'stage': 'after'}],
    });
    await _open(t);
    for (final slider in t.widgetList<Slider>(find.byType(Slider))) {
      slider.onChanged!(100);
    }
    await t.pump();
    await _showPrompt(t);
    expect(find.text('2. Bếp · Tường · Ốp'), findsOneWidget);
    await t.tapAt(t.getCenter(find.text('Để sau')));
    await t.pumpAndSettle();
    expect(api.writes.single['lines'], hasLength(2));
    expect(api.uploads, 0);
  });

  testWidgets('F1 [2] kéo về mức cũ, chỉ ghi số thợ hoặc ghi chú', (t) async {
    await _open(t);
    final change = t.widget<Slider>(find.byType(Slider).first).onChanged!;
    change(75);
    change(50);
    await t.pump();
    expect(t.widget<AppButton>(save).isButtonDisabled, isTrue);
    final workers = find.byKey(const Key('progress-workers'));
    await t.enterText(workers, '101');
    await t.pump();
    expect(t.widget<AppButton>(save).isButtonDisabled, isTrue);
    await t.enterText(workers, '0');
    await t.pump();
    await _tap(t, save);
    expect(api.writes.single, {'lines': [], 'workers': 0});
    await t.enterText(find.byType(TextField).last, '  Nghỉ mưa  ');
    await t.pump();
    await _tap(t, save);
    expect(api.writes.last, {'lines': [], 'note': 'Nghỉ mưa'});
  });

  testWidgets('F1 [2] khách xem nhãn, tên việc và ảnh cũ, không có nút sửa', (t) async {
    api.history.addAll([
      {'workDate': '2026-02-05', 'workers': 3, 'changes': [], 'overallPct': '25.00',
        'photos': [{'id': 'a', 'thumbUrl': 'https://x/a.png', 'lineIndex': 1, 'stage': 'before'}]},
      {'createdAt': '2025-01-01T01:00:00Z', 'changes': [], 'overallPct': '0.00',
        'photos': [{'id': 'b', 'thumbUrl': 'https://x/b.png'}]},
    ]);
    await _open(t, contractor: false);
    expect(find.text('Thợ chưa tạo lịch'),findsOneWidget);
    expect(find.textContaining('05/02/2026 · 3 thợ'), findsOneWidget);
    expect(find.text('Trước'), findsOneWidget);
    expect(find.text('2. Bếp · Tường · Ốp'), findsOneWidget);
    expect(find.text('Ảnh chung'), findsOneWidget);
    expect(find.byType(PhotoThumbs), findsNWidgets(2));
    expect(save, findsNothing);
    expect(camera, findsNothing);
    expect(gallery, findsNothing);
  });
}
