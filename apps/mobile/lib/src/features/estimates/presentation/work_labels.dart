const surfaceLabel = {'floor': 'Sàn', 'wall': 'Tường', 'ceiling': 'Trần', 'other': 'Khác'};

String unitLabel(Object? unit) =>
    (unit?.toString() ?? '').replaceAllMapped(RegExp(r'm([23])\b'), (match) => match[1] == '2' ? 'm²' : 'm³');

String workTitle(Object? room, Object? surface, Object? label) => room == 'Việc chung' || room == 'Chung'
    ? 'Việc chung · ${unitLabel(label)}'
    : [?room, surfaceLabel[surface] ?? surface, unitLabel(label)].join(' · ');
