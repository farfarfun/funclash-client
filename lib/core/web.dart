import '../remote/endpoint.dart';

class LocalHost {
  bool get supported => false;

  Future<Endpoint> start() => throw UnsupportedError('web');
  bool get desktop => false;
  bool get canSave => false;
  bool get hasPanel => false;
  String? get sharing => null;
  Future<List<String>> addresses() async => [];
  Future<void> share(String? ip) async {}
  Future<List<Endpoint>> saved() async => [];
  Future<void> save(List<Endpoint> devices) async {}
  Future<void> close() async {}
}
