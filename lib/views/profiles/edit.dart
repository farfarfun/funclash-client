import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:funclash/common/common.dart';
import 'package:funclash/database/database.dart' show database;
import 'package:funclash/enum/enum.dart';
import 'package:funclash/icons/icons.dart';
import 'package:funclash/l10n/l10n.dart';
import 'package:funclash/models/models.dart';
import 'package:funclash/pages/editor.dart';
import 'package:funclash/providers/providers.dart';
import 'package:funclash/state.dart';
import 'package:funclash/widgets/widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/foundation.dart' show compute;

String _decodeDraft(Uint8List data) => utf8.decode(data);

String profileChangeText(AppLocalizations l, Map<String, dynamic> summary) {
  final labels = {
    'proxies': l.proxies,
    'proxy-groups': l.proxyGroup,
    'rules': l.rules,
    'dns': 'DNS',
    'proxy-providers': l.proxyProviders,
    'rule-providers': l.ruleProviders,
  };
  return [
    l.profileDiffHint,
    for (final entry in labels.entries)
      if (summary[entry.key] case [final added, final removed, final replaced])
        '${entry.value}   +$added   −$removed   ~$replaced',
    if (summary['affected'] == true) l.selectedChanged,
  ].join('\n');
}

Future<bool> reviewChanges(
  BuildContext context,
  Profile profile,
  Map<String, dynamic> summary,
) async {
  if (!context.mounted) return false;
  final l = context.appLocalizations;
  return await dialogs.showMessage(
    context: context,
    title: '${l.profileDiff} · ${profile.realLabel}',
    message: TextSpan(text: profileChangeText(l, summary)),
    confirmText: l.update,
  ) == true;
}

class EditProfileView extends ConsumerStatefulWidget {
  final Profile profile;
  final BuildContext context;

  const EditProfileView({
    super.key,
    required this.context,
    required this.profile,
  });

  @override
  ConsumerState<EditProfileView> createState() => _EditProfileViewState();
}

class _EditProfileViewState extends ConsumerState<EditProfileView> {
  late final TextEditingController _labelController;
  late final TextEditingController _urlController;
  late final TextEditingController _airportUrlController;
  late final TextEditingController _ageSecretKeyController;
  late final TextEditingController _autoUpdateDurationController;
  late bool _autoUpdate;
  String? _rawText;
  Future<String?>? _fileRevision;
  bool _saving = false;
  late Profile _baseline = widget.profile;
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final _fileInfoNotifier = ValueNotifier<FileInfo?>(null);
  late SetupAction _setupAction;
  Uint8List? _fileData;

  @override
  void initState() {
    super.initState();
    _labelController = TextEditingController(text: widget.profile.label);
    _urlController = TextEditingController(text: widget.profile.url);
    _airportUrlController = TextEditingController(
      text: widget.profile.airportUrl,
    );
    _ageSecretKeyController = TextEditingController(
      text: widget.profile.ageSecretKey,
    );
    _autoUpdate = widget.profile.autoUpdate;
    _autoUpdateDurationController = TextEditingController(
      text: widget.profile.autoUpdateDuration.inMinutes.toString(),
    );
    _setupAction = ref.read(setupActionProvider.notifier);
    if (widget.profile.type != ProfileType.custom) {
      _startDraft();
    }
  }

  void _startDraft() {
    _fileRevision = database.draftFile(_baseline.id).then<String?>(
      (file) => file.revision,
      onError: (Object _) => null,
    );
    unawaited(_updateFileInfo());
  }

  /// A profile whose file has not downloaded yet still gets the row: it is the
  /// only way to the editor and the upload entry, and an empty one is what
  /// the page used to report after creating the file just to stat it.
  Future<void> _updateFileInfo() async {
    final fileInfo = await readFileInfo(await widget.profile.path);
    if (!mounted) {
      return;
    }
    _fileInfoNotifier.value = fileInfo ?? const FileInfo(size: 0);
  }

  Future<void> _handleConfirm() async {
    if (_saving || !_formKey.currentState!.validate()) return;
    _saving = true;
    try {
      await _save();
    } finally {
      _saving = false;
    }
  }

  Future<void> _save() async {
    var profile = _baseline.copyWith(
      url: _urlController.text,
      airportUrl: _airportUrlController.text.trim(),
      ageSecretKey: _ageSecretKeyController.text.trim(),
      label: _labelController.text,
      autoUpdate: _autoUpdate,
      autoUpdateDuration: Duration(
        minutes: _autoUpdate
            ? int.parse(_autoUpdateDurationController.text)
            : _baseline.autoUpdateDuration.inMinutes,
      ),
    );
    final profilesAction = ref.read(profilesActionProvider.notifier);
    final appLocalizations = context.appLocalizations;
    if (_fileData != null && profile.type == ProfileType.url && _autoUpdate) {
      final res = await dialogs.showMessage(
        title: appLocalizations.tip,
        message: TextSpan(text: appLocalizations.profileHasUpdate),
      );
      if (res == true) {
        profile = profile.copyWith(autoUpdate: false);
      }
    }
    final replacesFile = _fileData != null || profile.url != _baseline.url ||
        profile.ageSecretKey != _baseline.ageSecretKey;
    final revision = replacesFile ? await _fileRevision : null;
    if (!mounted) return;
    final saved = await globalState.safeRun(
      () => replacesFile && revision == null
          ? Future.value(false)
          : profilesAction.saveDraft(_baseline, profile, _fileData, fileRevision: revision),
      silence: false,
    );
    if (saved == null || !mounted) return;
    if (!saved) {
      final latest = ref.read(profilesProvider).getProfile(_baseline.id);
      if (latest == null) {
        dialogs.showNotifier(appLocalizations.draftConflict, level: MessageLevel.error);
        return;
      }
      final data = _fileData;
      final diff = data == null ? null : await globalState.safeRun(() async =>
          profilesAction.compareProfile(latest, await compute(_decodeDraft, data)));
      if (!mounted) return;
      final reload = await dialogs.showMessage(
        context: context,
        title: appLocalizations.profileDiff,
        message: TextSpan(text: [
          appLocalizations.draftConflict,
          if (diff != null) profileChangeText(appLocalizations, diff),
        ].join('\n\n')),
        confirmText: appLocalizations.reloadProfile,
      );
      if (reload == true && mounted) {
        setState(() {
          _baseline = latest;
          _fileData = null;
          _rawText = null;
          _labelController.text = latest.label;
          _urlController.text = latest.url;
          _airportUrlController.text = latest.airportUrl;
          _ageSecretKeyController.text = latest.ageSecretKey;
          _autoUpdate = latest.autoUpdate;
          _autoUpdateDurationController.text = latest.autoUpdateDuration.inMinutes.toString();
        });
        _startDraft();
      }
      return;
    }
    if (mounted) {
      Navigator.of(context).pop();
    }
  }

  void _setAutoUpdate(bool value) {
    if (_autoUpdate == value) return;
    setState(() {
      _autoUpdate = value;
    });
  }

  Future<void> _handleSaveEdit(BuildContext context, String data) async {
    final message = await globalState.safeRun<String>(() async {
      final message = await ref
          .read(profilesActionProvider.notifier)
          .validateConfigWithData(_baseline, data);
      return message;
    }, silence: false);
    if (message == null) return;
    if (message.isNotEmpty) {
      unawaited(
        dialogs.showMessage(
          title: currentAppLocalizations.tip,
          message: TextSpan(text: message),
        ),
      );
      return;
    }
    if (context.mounted) {
      Navigator.of(context).pop(data);
    }
  }

  Future<void> _editProfileFile() async {
    final title = widget.profile.label.takeFirstValid([
      widget.profile.id.toString(),
    ]);
    final editorPage = EditorPage(
      title: title,
      load: () async {
        if (_rawText case final String draft) return draft;
        final file = await database.draftFile(_baseline.id, text: true);
        _fileRevision = Future.value(file.revision);
        return _rawText = file.text;
      },
      onSave: (context, _, content) => _handleSaveEdit(context, content),
      onPop: (context, _, content) async {
        if (content == _rawText) {
          return true;
        }
        final res = await dialogs.showMessage(
          title: title,
          message: TextSpan(text: context.appLocalizations.hasCacheChange),
        );
        if (res == true && context.mounted) {
          unawaited(_handleSaveEdit(context, content));
        } else {
          return true;
        }
        return false;
      },
    );
    final data = await BaseNavigator.push<String>(context, editorPage);
    if (data == null) {
      return;
    }
    _rawText = data;
    _fileData = Uint8List.fromList(utf8.encode(data));
    _fileInfoNotifier.value = FileInfo(
      size: _fileData?.length ?? 0,
      lastModified: DateTime.now(),
    );
  }

  Future<void> _uploadProfileFile() async {
    final platformFile = await globalState.safeRun(picker.pickerFile);
    if (platformFile == null) return;
    _fileData = await platformFile.readBytes();
    _rawText = await globalState.safeRun(() => compute(_decodeDraft, _fileData!));
    if (!mounted) {
      return;
    }
    _fileInfoNotifier.value = FileInfo(
      size: _fileData?.length ?? 0,
      lastModified: DateTime.now(),
    );
  }

  Future<bool> _handleBack(BuildContext context) async {
    if (_saving) return false;
    if (_fileData == null &&
        _labelController.text == _baseline.label &&
        _urlController.text == _baseline.url &&
        _airportUrlController.text == _baseline.airportUrl &&
        _ageSecretKeyController.text == _baseline.ageSecretKey &&
        _autoUpdate == _baseline.autoUpdate &&
        _autoUpdateDurationController.text == _baseline.autoUpdateDuration.inMinutes.toString()) {
      return true;
    }
    final l = context.appLocalizations;
    return await dialogs.showMessage(
      context: context,
      title: l.tip,
      message: TextSpan(text: l.discardChanges),
    ) == true;
  }

  @override
  void dispose() {
    _labelController.dispose();
    _urlController.dispose();
    _airportUrlController.dispose();
    _ageSecretKeyController.dispose();
    _fileInfoNotifier.dispose();
    _autoUpdateDurationController.dispose();
    super.dispose();
    _setupAction.autoApplyProfile();
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final items = <Widget>[
      _ProfileNameField(controller: _labelController),
      if (widget.profile.type == ProfileType.url) ...[
        _ProfileUrlField(controller: _urlController),
        _AirportUrlField(controller: _airportUrlController),
      ],
      if (widget.profile.type != ProfileType.custom)
        _AgeSecretKeyField(controller: _ageSecretKeyController),
      if (widget.profile.type == ProfileType.url) ...[
        ListItem.toggle(
          title: Text(appLocalizations.autoUpdate),
          value: _autoUpdate,
          onChanged: _setAutoUpdate,
        ),
        if (_autoUpdate)
          _AutoUpdateIntervalField(controller: _autoUpdateDurationController),
      ],
      if (widget.profile.type != ProfileType.custom)
        _ProfileFileItem(
          fileInfoNotifier: _fileInfoNotifier,
          onEdit: _editProfileFile,
          onUpload: _uploadProfileFile,
        ),
    ];
    return FocusTraversalGroup(
      policy: PageTraversalPolicy(),
      child: PageFocusScope(
        child: CommonPopScope(
          onPop: _handleBack,
          child: CommonScaffold(
            title: appLocalizations.edit,
            iconActions: [
              IconButtonData(
                glyph: AppGlyphs.check,
                onPressed: _handleConfirm,
                tooltip: appLocalizations.save,
              ),
            ],
            body: Form(
              key: _formKey,
              child: Builder(
                builder: (context) => ListView.separated(
                  padding: kMaterialListPadding.copyWith(
                    top: context.contentTopPadding,
                    bottom: BottomInsetScope.of(context) + 16,
                  ),
                  itemBuilder: (_, index) {
                    return items[index];
                  },
                  separatorBuilder: (_, _) {
                    return const SizedBox(height: 24);
                  },
                  itemCount: items.length,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

String? validateProfileName(AppLocalizations appLocalizations, String? value) {
  if (value == null || value.isEmpty) {
    return appLocalizations.profileNameNullValidationDesc;
  }
  return null;
}

Future<void> renameProfile(
  BuildContext context,
  WidgetRef ref,
  Profile profile, {
  bool selectAll = false,
}) async {
  final appLocalizations = context.appLocalizations;
  final profilesAction = ref.read(profilesActionProvider.notifier);
  final label = await dialogs.showCommonDialog<String>(
    child: InputDialog(
      title: appLocalizations.rename,
      labelText: appLocalizations.name,
      value: profile.label,
      selectAll: selectAll,
      inputFormatters: TextInputLimits.limit(TextInputLimits.name),
      validator: (value) => validateProfileName(appLocalizations, value),
    ),
  );
  if (label == null || label == profile.label) {
    return;
  }
  await profilesAction.putProfile(profile.copyWith(label: label));
}

class _ProfileNameField extends StatelessWidget {
  const _ProfileNameField({required this.controller});

  final TextEditingController controller;

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    return ListItem(
      title: TextFormField(
        textInputAction: TextInputAction.next,
        controller: controller,
        inputFormatters: TextInputLimits.limit(TextInputLimits.name),
        decoration: InputDecoration(labelText: appLocalizations.name),
        validator: (value) => validateProfileName(appLocalizations, value),
      ),
    );
  }
}

class _ProfileUrlField extends StatelessWidget {
  const _ProfileUrlField({required this.controller});

  final TextEditingController controller;

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    return ListItem(
      title: TextFormField(
        textInputAction: TextInputAction.next,
        keyboardType: TextInputType.url,
        controller: controller,
        inputFormatters: TextInputLimits.limit(TextInputLimits.url),
        maxLines: 5,
        minLines: 1,
        decoration: InputDecoration(labelText: appLocalizations.url),
        validator: (String? value) {
          if (value == null || value.isEmpty) {
            return appLocalizations.profileUrlNullValidationDesc;
          }
          if (!value.isUrl) {
            return appLocalizations.profileUrlInvalidValidationDesc;
          }
          return null;
        },
      ),
    );
  }
}

class _AirportUrlField extends StatelessWidget {
  const _AirportUrlField({required this.controller});

  final TextEditingController controller;

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    return ListItem(
      title: TextFormField(
        textInputAction: TextInputAction.next,
        keyboardType: TextInputType.url,
        controller: controller,
        inputFormatters: TextInputLimits.limit(TextInputLimits.url),
        decoration: InputDecoration(
          labelText: appLocalizations.airportUrl,
          hintText: appLocalizations.optional,
        ),
        validator: (value) {
          if (value == null || value.trim().isEmpty) return null;
          final uri = value.trim().webUri;
          if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
            return appLocalizations.airportUrlInvalidValidationDesc;
          }
          return null;
        },
      ),
    );
  }
}

class _AgeSecretKeyField extends StatelessWidget {
  const _AgeSecretKeyField({required this.controller});

  final TextEditingController controller;

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    return ListItem(
      title: SecretTextFormField(
        textInputAction: TextInputAction.next,
        controller: controller,
        maxLines: 5,
        decoration: InputDecoration(
          labelText: appLocalizations.ageSecretKey,
          hintText: appLocalizations.optional,
        ),
      ),
    );
  }
}

class _AutoUpdateIntervalField extends StatelessWidget {
  const _AutoUpdateIntervalField({required this.controller});

  final TextEditingController controller;

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    return ListItem(
      title: TextFormField(
        textInputAction: TextInputAction.next,
        controller: controller,
        inputFormatters: TextInputLimits.digitsOnly(TextInputLimits.interval),
        decoration: InputDecoration(
          labelText: appLocalizations.autoUpdateInterval,
        ),
        validator: (String? value) {
          if (value == null || value.isEmpty) {
            return appLocalizations.profileAutoUpdateIntervalNullValidationDesc;
          }
          final minutes = int.tryParse(value) ?? 0;
          const max = TextInputLimits.maxIntervalMinutes;
          return minutes > 0 && minutes <= max
              ? null
              : appLocalizations.numberRangeTip(
                  appLocalizations.autoUpdateInterval,
                  '1',
                  '$max',
                );
        },
      ),
    );
  }
}

class _ProfileFileItem extends StatelessWidget {
  const _ProfileFileItem({
    required this.fileInfoNotifier,
    required this.onEdit,
    required this.onUpload,
  });

  final ValueNotifier<FileInfo?> fileInfoNotifier;
  final VoidCallback onEdit;
  final VoidCallback onUpload;

  Widget _buildSubtitle(BuildContext context, FileInfo fileInfo) {
    final style = context.listCaptionStyle;
    final lastModified = fileInfo.lastModified;
    if (lastModified == null) {
      return Text(context.appLocalizations.unknown, style: style);
    }
    return LastUpdateTimeText(lastUpdateDate: lastModified, style: style);
  }

  List<CommonPopupMenuItem> _menuItems(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    return [
      CommonPopupMenuItem(
        glyph: AppGlyphs.edit,
        label: appLocalizations.edit,
        onPressed: onEdit,
      ),
      CommonPopupMenuItem(
        glyph: AppGlyphs.upload,
        label: appLocalizations.upload,
        onPressed: onUpload,
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    return ValueListenableBuilder<FileInfo?>(
      valueListenable: fileInfoNotifier,
      builder: (context, fileInfo, _) {
        return FadeThroughBox(
          alignment: Alignment.centerLeft,
          child: fileInfo == null
              ? Container()
              : Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: ItemPositionProvider(
                    position: ItemPosition.startAndEnd,
                    child: ContextMenuRegion(
                      menuItems: _menuItems(context),
                      child: DecorationListItem(
                        contentPadding: const EdgeInsets.only(left: 16),
                        title: Text(appLocalizations.profile),
                        subtitle: _buildSubtitle(context, fileInfo),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              fileInfo.size.traffic.show,
                              style: context.listCaptionStyle,
                            ),
                            const DisclosureIndicator(),
                          ],
                        ),
                        onPressed: onEdit,
                      ),
                    ),
                  ),
                ),
        );
      },
    );
  }
}
