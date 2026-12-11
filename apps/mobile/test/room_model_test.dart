import 'package:flutter_test/flutter_test.dart';
import 'package:handoff_mobile/src/features/rooms/domain/room.dart';

void main() {
  test('đọc phòng + số đo AI chờ xác nhận từ gateway', () {
    final r = Room.fromJson({
      'id': 'r1',
      'name': 'Phòng ngủ',
      'measurement': null,
      'latest': {
        'id': 'm1',
        'status': 'awaiting_confirmation',
        'source': 'photo',
        'lengthM': '2.73',
        'widthM': '2.436',
        'heightM': '2.296',
        'aiResult': {'errorPct': 2, 'mode': 'moge'},
        'notes': ['n'],
        'openings': [
          {'name': 'cửa đi', 'widthM': '0.8', 'heightM': '2.1', 'count': 1},
        ],
      },
    });
    expect(r.measurement, isNull);
    expect(r.latest!.awaitingConfirmation, isTrue);
    expect(r.latest!.dims, '2.73 × 2.436 × 2.296 m');
    expect(r.latest!.openings.single.toJson()['widthM'], '0.8');
  });
}
