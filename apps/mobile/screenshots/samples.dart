// Dữ liệu mẫu dùng chung cho ảnh chụp màn hình.
import 'fake_api.dart';

final project = <String, dynamic>{
  'id': 'p1',
  'contractorId': 'tho1',
  'clientId': 'c1',
  'clientUid': 'kh1',
  'name': 'Dự án sơn phòng ngủ',
  'address': 'Số 12 Trần Duy Hưng, Cầu Giấy, Hà Nội',
  'region': 'ha-noi',
  'status': 'surveying',
  'rooms': [
    {'id': 'r1', 'name': 'Phòng ngủ', 'kind': 'bedroom'},
  ],
  'createdAt': '2026-10-30T08:00:00Z',
};

final client = <String, dynamic>{
  'id': 'c1',
  'name': 'Nguyễn Văn Anh',
  'phoneE164': '+84912345678',
  'emailLower': 'nguyenvananh@gmail.com',
};

Routes baseRoutes() => {
  '/v1/projects': (_) => {
    'items': [project],
  },
  '/v1/projects/p1': (_) => project,
  '/v1/clients/c1': (_) => client,
  '/v1/clients': (_) => {
    'items': [client],
  },
  '/v1/projects/p1/estimates': (_) => {'items': <Object>[]},
  '/v1/projects/p1/rooms': (_) => {'items': <Object>[]},
};
