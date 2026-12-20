import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:funclash/common/common.dart';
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
  Uint8List? _verified;
  int _percent = 0;
  bool _failed = false;
  bool _saving = false;

  Future<void> _download() async {
    final token = CancelToken();
    setState(() {
      _cancel = token;
      _percent = 0;
      _failed = false;
    });
    try {
      final bytes = await request.downloadUpdate(widget.asset, token, (n, size) {
        final next = n * 100 ~/ size;
        if (mounted && next != _percent) setState(() => _percent = next);
      });
      if (mounted) setState(() => _verified = bytes);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _cancel = null);
    }
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      final saved = await picker.saveFile(widget.asset.name, _verified!);
      if (mounted && saved != null) Navigator.of(context).pop();
    } catch (_) {
      if (mounted) dialogs.showNotifier(context.appLocalizations.error);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  void dispose() {
    _cancel?.cancel();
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
            onPressed: _saving ? null : _verified != null ? _save : _download,
            child: Text(_verified != null ? l.save : _failed ? l.retry : l.download),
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
          if (_failed) Text(l.updateVerifyError),
          if (_verified != null) Text(l.updateVerified),
        ],
      ),
    );
  }
}
