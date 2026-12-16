import 'package:flutter_test/flutter_test.dart';
import 'package:handoff_mobile/src/features/assistant/domain/assistant.dart';
import 'package:handoff_mobile/src/features/assistant/presentation/proposal_editor_screen.dart';
import 'package:handoff_mobile/src/features/catalog/domain/material.dart';
import 'package:handoff_mobile/src/features/rooms/domain/room.dart';

import 'shot.dart';

Json _mat(String id, String name, int price, String unit) => {
  'id': id,
  'categoryId': 'x',
  'name': name,
  'unit': unit,
  'unitPrice': price,
  'resourceId': 'r',
  'selectable': true,
  'verified': true,
  'source': {'label': 'Công bố giá 03.02/2026'},
};
ProposalLine _l(String surface, String work, String res, String id, String name, int price, String unit) =>
    ProposalLine.fromJson({
      'roomId': 'r1',
      'room': 'Phòng ngủ',
      'surface': surface,
      'work': work,
      'resourceId': res,
      'materialId': id,
      'reason': 'Hợp phòng ngủ, phân khúc tiết kiệm',
      'material': _mat(id, name, price, unit),
    });

void main() {
  testWidgets(
    'sua-vat-lieu',
    (t) => shoot(
      t,
      '12-xem-sua-vat-lieu',
      ProposalEditorScreen(
        projectId: 'p1',
        showActions: true,
        lines: [
          _l('floor', 'tile', 'tile_floor', 'a', 'Gạch lát ceramic 60*60 cm', 158000, 'm2'),
          _l('wall', 'paint', 'putty', 'b', 'Bột bả nội thất cao cấp N302', 5000, 'kg'),
          _l('wall', 'paint', 'primer', 'c', 'Sơn lót kháng kiềm nội thất N300', 77567, 'lít'),
          _l('wall', 'paint', 'paint', 'd', 'Sơn nội thất cao cấp màu chuẩn T1.0', 45649, 'lít'),
        ],
        refs: (
          const [Room(id: 'r1', name: 'Phòng ngủ')],
          {
            'floor:tile': {'surface': 'floor', 'work': 'tile', 'normName': 'Lát nền gạch 60×60'},
            'wall:paint': {'surface': 'wall', 'work': 'paint', 'normName': 'Sơn tường trong nhà đã bả, 1 lót 2 phủ'},
          },
          {
            'tile_floor': 'Gạch lát nền',
            'putty': 'Bột bả nội thất',
            'primer': 'Sơn lót nội thất',
            'paint': 'Sơn phủ nội thất',
          },
        ),
      ),
    ),
  );
}
