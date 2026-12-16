import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:handoff_mobile/src/core/result/result.dart';
import 'package:handoff_mobile/src/features/projects/data/projects_repository.dart';
import 'package:handoff_mobile/src/features/projects/domain/project.dart';
import 'package:handoff_mobile/src/features/projects/presentation/projects_screen.dart';

import 'shot.dart';

class _Repo implements ProjectsRepository {
  _Repo(this.items);
  final List<Project> items;
  @override
  Future<Result<List<Project>>> list() async => Ok(items);
  @override
  noSuchMethod(Invocation i) => throw UnimplementedError();
}

final _items = [
  Project(
    id: 'p1',
    name: 'Ước tính sơ bộ cải tạo tủ bếp',
    address: 'Cầu Giấy, Hà Nội',
    status: 'surveying',
    counterpartName: 'Nguyễn Văn Anh',
    valueVnd: 19440000,
    valueSource: 'estimate',
    createdAt: DateTime(2026, 10, 30),
  ),
  Project(
    id: 'p2',
    name: 'Dự toán xây dựng phòng bếp',
    address: 'Đống Đa, Hà Nội',
    status: 'surveying',
    clientUid: 'kh',
    counterpartName: 'An Nam',
    valueVnd: 4200000,
    valueSource: 'quote',
    createdAt: DateTime(2026, 10, 30),
  ),
  Project(
    id: 'p3',
    name: 'Sơn lại phòng tắm',
    address: 'Hà Đông',
    status: 'surveying',
    createdAt: DateTime(2026, 7, 1),
    counterpartName: 'Trần Bình',
  ),
  Project(
    id: 'p4',
    name: 'Lát sàn phòng khách',
    address: 'Long Biên',
    status: 'contracted',
    clientUid: 'k',
    createdAt: DateTime(2026, 6, 1),
  ),
];

void main() {
  testWidgets('du-an', (t) => shoot(t, '01-du-an', ProjectsScreen(canCreate: true, repo: _Repo(_items))));
  testWidgets('du-an-rong', (t) async {
    await shoot(
      t,
      '02-du-an-rong',
      ProjectsScreen(canCreate: true, repo: _Repo(_items)),
      before: (t) async {
        await t.ensureVisible(find.byKey(const Key('chip-in_progress')));
        await t.pumpAndSettle();
        await t.tap(find.byKey(const Key('chip-in_progress')));
        await t.pumpAndSettle();
      },
    );
  });
  testWidgets('trang-thai', (t) async {
    await shoot(
      t,
      '03-sheet-trang-thai',
      ProjectsScreen(canCreate: true, repo: _Repo(_items)),
      before: (t) async {
        await t.tap(find.byKey(const Key('status-tag')).first);
        await t.pumpAndSettle();
      },
    );
  });
}
