import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../data/clients_repository.dart';
import '../domain/client.dart';

class ClientsState extends Equatable {
  const ClientsState({this.items = const [], this.loading = false, this.error});
  final List<Client> items;
  final bool loading;
  final String? error;

  @override
  List<Object?> get props => [items, loading, error];
}

class ClientsCubit extends Cubit<ClientsState> {
  ClientsCubit(this._repo) : super(const ClientsState());
  final ClientsRepository _repo;

  Future<void> load() async {
    emit(ClientsState(items: state.items, loading: true));
    final r = await _repo.list();
    emit(r.when(
      ok: (items) => ClientsState(items: items),
      err: (e) => ClientsState(items: state.items, error: e.message),
    ));
  }

  /// Trả về thông báo lỗi, hoặc null nếu thành công.
  Future<String?> create({required String name, String? phone, String? email}) async {
    final r = await _repo.create(name: name, phone: phone, email: email);
    return r.when(
      ok: (c) {
        emit(ClientsState(items: [...state.items, c]));
        return null;
      },
      err: (e) => e.message,
    );
  }
}
