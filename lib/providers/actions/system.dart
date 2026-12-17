part of '../action.dart';

@Riverpod(keepAlive: true)
class SystemAction extends _$SystemAction {
  @override
  void build() {}

  Future<void> handleClose() async {
    if (system.isAndroid) await SystemNavigator.pop();
  }
}
