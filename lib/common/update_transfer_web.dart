import 'package:dio/dio.dart';
import 'package:funclash/common/request.dart';

class UpdateTransfer {
  UpdateTransfer(UpdateAsset asset);

  Future<void> download(Dio client, CancelToken token, ProgressCallback progress) =>
      throw UnsupportedError('Web updates use the release page');

  Future<bool> save() async => false;
  Future<void> dispose() async {}
}
