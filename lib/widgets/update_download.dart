import 'dart:async';

import 'package:dio/dio.dart';
import 'package:funclash/common/common.dart';
import 'package:funclash/common/update_transfer_native.dart'
    if (dart.library.js_interop) 'package:funclash/common/update_transfer_web.dart';
import 'package:material_ui/material_ui.dart';

import 'dialog.dart';

class UpdateDownload extends StatefulWidget {
  const UpdateDownload({super.key, required this.asset});

  final UpdateAsset asset;

  @override
  State<UpdateDownload> createState() => _UpdateDownloadState();
}

class _UpdateDownloadState extends State<UpdateDownload> {
  CancelToken? _cancel;
  late final _transfer = UpdateTransfer(widget.asset);
  bool _verified = false;
  int _percent = 0;
  String? _failure;
  bool _saving = false;

  Future<void> _download() async {
    final token = CancelToken();
    setState(() {
      _cancel = token;
      _percent = 0;
      _failure = null;
    });
    try {
      await _transfer.download(request.dio, token, (n, size) {
        final next = n * 100 ~/ size;
        if (mounted && next != _percent) setState(() => _percent = next);
      });
      if (mounted) setState(() => _verified = true);
    } catch (error) {
      if (!mounted) return;
      final l = context.appLocalizations;
      setState(() => _failure = error is DioException
          ? userFacingErrorMessage(error, l)
          : l.updateVerifyError);
    } finally {
      if (mounted) setState(() => _cancel = null);
    }
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      final saved = await _transfer.save();
      if (mounted && saved) Navigator.of(context).pop();
    } catch (error) {
      if (mounted) {
        dialogs.showNotifier(userFacingErrorMessage(error, context.appLocalizations));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  void dispose() {
    _cancel?.cancel();
    unawaited(_transfer.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    return CommonDialog(
      title: l.download,
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l.cancel),
        ),
        if (_cancel == null)
          TextButton(
            onPressed: () => dialogs.openUrl(
              'https://github.com/$repository/releases/latest',
            ),
            child: Text(l.releasePage),
          ),
        if (_cancel == null)
          TextButton(
            onPressed: _saving ? null : _verified ? _save : _download,
            child: Text(_verified ? l.save : _failure != null ? l.retry : l.download),
          ),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 12,
        children: [
          Text(widget.asset.name),
          if (_cancel != null) ...[
            LinearProgressIndicator(value: _percent / 100),
            Text('$_percent%'),
          ],
          if (_failure case final message?) Text(message),
          if (_verified) Text(l.updateVerified),
        ],
      ),
    );
  }
}
