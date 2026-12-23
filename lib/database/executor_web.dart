Future<LocalStore> openLocalStore(String? path) =>
    throw UnsupportedError('Use host commands for remote storage');

abstract interface class LocalStore {
  Future<String> request({required String request});
  Future<void> snapshot({required String path});
  void dispose();
}
