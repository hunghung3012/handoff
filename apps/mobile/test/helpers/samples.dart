// Dữ liệu mẫu dạng JSON gateway trả (dùng cho test và ảnh chụp màn hình).
Map<String, dynamic> money(int median) => {
  'min': (median * 0.85).round(),
  'median': median,
  'max': (median * 1.2).round(),
};

Map<String, dynamic> sampleEstimate({String id = 'e1', String? name = 'Dự án sơn phòng ngủ'}) => {
  'id': id,
  'projectId': 'p1',
  'name': ?name,
  'createdAt': '2026-10-30T09:00:00Z',
  'markup': {'overheadPct': 10, 'profitPct': 8, 'vatPct': 10},
  'items': [
    {'roomId': 'r1', 'roomName': 'Phòng ngủ', 'surface': 'wall', 'work': 'paint'},
    {'roomId': 'r1', 'roomName': 'Phòng ngủ', 'surface': 'ceiling', 'work': 'paint'},
  ],
  'result': {
    'region': 'Hà Nội',
    'period': '03/2026',
    'warnings': <String>[],
    'lines': [
      {
        'room': 'Phòng ngủ',
        'surface': 'wall',
        'work': 'paint',
        'normCode': 'AK.84112',
        'normName': 'Sơn tường',
        'label': 'Sơn tường 2 lớp',
        'quantity': '36.00',
        'unit': 'm2',
        'directCost': money(5040000),
        'resources': [
          {
            'id': 'paint_interior',
            'kind': 'material',
            'unit': 'lít',
            'quantity': '12.00',
            'unitPrice': money(270000),
            'cost': money(3240000),
            'priceSource': 'Công bố giá',
            'material': {'name': 'Sơn nội thất cao cấp (thùng 18 lít)'},
          },
          {
            'id': 'labor_35',
            'kind': 'labor',
            'unit': 'công',
            'quantity': '3.00',
            'unitPrice': money(600000),
            'cost': money(1800000),
            'priceSource': 'Đơn giá nhân công',
          },
        ],
      },
      {
        'room': 'Phòng ngủ',
        'surface': 'ceiling',
        'work': 'paint',
        'normCode': 'AK.84122',
        'normName': 'Sơn trần',
        'label': 'Sơn trần 2 lớp',
        'quantity': '12.00',
        'unit': 'm2',
        'directCost': money(14400000),
        'resources': [
          {
            'id': 'labor_35',
            'kind': 'labor',
            'unit': 'công',
            'quantity': '12.00',
            'unitPrice': money(1200000),
            'cost': money(14400000),
            'priceSource': 'Đơn giá nhân công',
          },
        ],
      },
    ],
    'totals': {
      'direct': money(19440000),
      'overhead': money(1944000),
      'profit': money(1710720),
      'preTax': money(23094720),
      'vat': money(2309472),
      'total': money(25404192),
    },
  },
};
