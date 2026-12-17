import 'package:funclash/common/common.dart';
import 'package:funclash/icons/icons.dart';
import 'package:funclash/models/models.dart';
import 'package:funclash/providers/config.dart';
import 'package:funclash/remote/panel_address.dart';
import 'package:funclash/widgets/dialog.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

typedef BackupCredentials = ({DAVProps dav, String passphrase});

class WebDAVFormDialog extends ConsumerStatefulWidget {
  final DAVProps? dav;
  final bool remote;

  const WebDAVFormDialog({super.key, this.dav}) : remote = false;

  const WebDAVFormDialog.remote({super.key}) : dav = null, remote = true;

  @override
  ConsumerState<WebDAVFormDialog> createState() => _WebDAVFormDialogState();
}

class _WebDAVFormDialogState extends ConsumerState<WebDAVFormDialog> {
  late TextEditingController _uriController;
  late TextEditingController _userController;
  late TextEditingController _passwordController;
  final _passphrase = TextEditingController();
  final _obscureController = ValueNotifier<bool>(true);
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();

  @override
  void initState() {
    super.initState();
    _uriController = TextEditingController(text: widget.dav?.uri);
    _userController = TextEditingController(text: widget.dav?.user);
    _passwordController = TextEditingController(text: widget.dav?.password);
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    final props = DAVProps(
      uri: _uriController.text,
      user: _userController.text,
      password: _passwordController.text,
      fileName: widget.dav?.fileName ?? defaultDavFileName,
    );
    if (widget.remote) {
      Navigator.pop(context, (dav: props, passphrase: _passphrase.text));
      return;
    }
    ref.read(davSettingProvider.notifier).update((_) => props);
    Navigator.pop(context);
  }

  void _delete() {
    ref.read(davSettingProvider.notifier).update((_) => null);
    Navigator.pop(context);
  }

  @override
  void dispose() {
    _obscureController.dispose();
    _uriController.dispose();
    _userController.dispose();
    _passwordController.dispose();
    _passphrase.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    return CommonDialog(
      title: appLocalizations.webDAVConfiguration,
      actions: [
        if (widget.dav != null)
          TextButton(onPressed: _delete, child: Text(appLocalizations.delete)),
        TextButton(onPressed: _submit, child: Text(appLocalizations.save)),
      ],
      child: Form(
        key: _formKey,
        child: Wrap(
          runSpacing: 16,
          children: [
            TextFormField(
              controller: _uriController,
              inputFormatters: TextInputLimits.limit(TextInputLimits.uri),
              maxLines: 5,
              minLines: 1,
              textInputAction: TextInputAction.next,
              decoration: InputDecoration(
                prefixIcon: const GlyphIcon(AppGlyphs.link),
                labelText: appLocalizations.address,
                helperText: appLocalizations.addressHelp,
                hintText: widget.remote ? 'https://dav.example/' : null,
              ),
              validator: (String? value) {
                if (value == null || value.isEmpty || !value.isUrl) {
                  return appLocalizations.addressTip;
                }
                if (widget.remote && !allowsWebDavCredentials(value.webUri!)) {
                  return '${appLocalizations.addressTip} (HTTPS)';
                }
                return null;
              },
            ),
            TextFormField(
              controller: _userController,
              inputFormatters: TextInputLimits.limit(TextInputLimits.userName),
              textInputAction: TextInputAction.next,
              decoration: InputDecoration(
                prefixIcon: const GlyphIcon(AppGlyphs.account),
                labelText: appLocalizations.account,
              ),
              validator: (String? value) {
                if (value == null || value.isEmpty) {
                  return appLocalizations.emptyTip(appLocalizations.account);
                }
                return null;
              },
            ),
            ValueListenableBuilder(
              valueListenable: _obscureController,
              builder: (_, obscure, _) {
                return TextFormField(
                  controller: _passwordController,
                  inputFormatters: TextInputLimits.limit(
                    TextInputLimits.password,
                  ),
                  obscureText: obscure,
                  textInputAction: TextInputAction.next,

                  decoration: InputDecoration(
                    prefixIcon: const GlyphIcon(AppGlyphs.password),
                    suffixIcon: IconButton(
                      tooltip: obscure
                          ? context.appLocalizations.showPassword
                          : context.appLocalizations.hidePassword,
                      icon: GlyphIcon(
                        obscure ? AppGlyphs.eye : AppGlyphs.eyeOff,
                      ),
                      onPressed: () {
                        _obscureController.value = !obscure;
                      },
                    ),
                    labelText: appLocalizations.password,
                  ),
                  validator: (String? value) {
                    if (value == null || value.isEmpty) {
                      return appLocalizations.emptyTip(
                        appLocalizations.password,
                      );
                    }
                    return null;
                  },
                );
              },
            ),
            if (widget.remote)
              TextFormField(
                controller: _passphrase,
                obscureText: true,
                decoration: InputDecoration(
                  labelText: appLocalizations.backupPassphrase,
                ),
                validator: (value) => (value?.length ?? 0) >= 12
                    ? null
                    : appLocalizations.backupPassphrase,
                onFieldSubmitted: (_) => _submit(),
              ),
          ],
        ),
      ),
    );
  }
}
