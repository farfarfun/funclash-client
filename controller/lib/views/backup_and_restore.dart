import 'package:funclash_controller/common/common.dart';
import 'package:funclash_controller/icons/icons.dart';
import 'package:funclash_controller/models/models.dart';
import 'package:funclash_controller/remote/panel_address.dart';
import 'package:funclash_controller/widgets/dialog.dart';
import 'package:material_ui/material_ui.dart';

typedef BackupCredentials = ({DAVProps dav, String passphrase});

class WebDAVFormDialog extends StatefulWidget {
  const WebDAVFormDialog.remote({super.key});

  @override
  State<WebDAVFormDialog> createState() => _WebDAVFormDialogState();
}

class _WebDAVFormDialogState extends State<WebDAVFormDialog> {
  final _uriController = TextEditingController();
  final _userController = TextEditingController();
  final _passwordController = TextEditingController();
  final _passphrase = TextEditingController();
  final _obscureController = ValueNotifier<bool>(true);
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    final props = DAVProps(
      uri: _uriController.text,
      user: _userController.text,
      password: _passwordController.text,
      fileName: defaultDavFileName,
    );
    Navigator.pop(context, (dav: props, passphrase: _passphrase.text));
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
                hintText: 'https://dav.example/',
              ),
              validator: (String? value) {
                if (value == null || value.isEmpty || !value.isUrl) {
                  return appLocalizations.addressTip;
                }
                if (!allowsWebDavCredentials(value.webUri!)) {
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
