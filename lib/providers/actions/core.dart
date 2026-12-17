part of '../action.dart';

@Riverpod(keepAlive: true)
class CoreAction extends _$CoreAction {
  @override
  void build() {}

  Future<bool> restartCore() => panelCoreClient.restartHostCore();
}
