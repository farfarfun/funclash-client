import 'package:funclash_controller/common/common.dart';
import 'package:funclash_controller/enum/enum.dart';
import 'package:funclash_controller/icons/icons.dart';
import 'package:funclash_controller/models/common.dart';
import 'package:funclash_controller/remote/panel_core_client.dart';
import 'package:funclash_controller/remote/panel_service.dart';
import 'package:funclash_controller/state.dart';
import 'package:funclash_controller/views/config/dns.dart';
import 'package:funclash_controller/views/config/rules.dart';
import 'package:funclash_controller/widgets/widgets.dart';
import 'package:material_ui/material_ui.dart';

class EditProfileView extends StatefulWidget {
  const EditProfileView({
    super.key,
    required this.profile,
    required this.client,
  });

  final RemoteProfile profile;
  final PanelCoreClient client;

  @override
  State<EditProfileView> createState() => _EditProfileViewState();
}

class _EditProfileViewState extends State<EditProfileView> {
  final _formKey = GlobalKey<FormState>();
  late String _label = widget.profile.label;
  late String _airport = widget.profile.airportUrl;
  late bool _auto = widget.profile.autoUpdate;
  late String _minutes = widget.profile.autoUpdateDuration.inMinutes.toString();
  Future<String?>? _revision;
  String _replacement = '';
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    if (widget.client.service?.supportsSubscriptionRevision == true) {
      _revision = widget.client.subscriptionRevision(widget.profile.id)
          .onError((Object _, _) => null);
    }
  }

  Future<bool> _handleBack(BuildContext context) async {
    if (_saving) return false;
    final profile = widget.profile;
    if (_label == profile.label && _replacement.isEmpty &&
        _airport == profile.airportUrl && _auto == profile.autoUpdate &&
        _minutes == profile.autoUpdateDuration.inMinutes.toString()) {
      return true;
    }
    final l = context.appLocalizations;
    return await dialogs.showMessage(
      context: context,
      title: l.tip,
      message: TextSpan(text: l.discardChanges),
    ) == true;
  }

  Future<void> _save() async {
    if (_saving || !_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      final ok = await globalState.loadingRun(() async {
        final replacement = _replacement.trim();
        final revision = replacement.isEmpty ? null : await _revision;
        if (!mounted) return false;
        if (replacement.isNotEmpty && _revision != null && revision == null) {
          throw MessageException(context.appLocalizations.draftConflict);
        }
        await widget.client.editSubscription(
          widget.profile.copyWith(
            label: _label.trim(),
            url: replacement,
            airportUrl: _airport.trim(),
            autoUpdate: _auto,
            autoUpdateDuration: _auto
                ? Duration(minutes: int.parse(_minutes))
                : widget.profile.autoUpdateDuration,
          ),
          widget.profile,
          fileRevision: revision,
        );
        return true;
      }, tag: LoadingTag.profiles);
      if (ok == true && mounted && ModalRoute.of(context)?.isCurrent == true) {
        Navigator.pop(context);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final items = [
      ListItem(
        title: TextFormField(
          initialValue: _label,
          textInputAction: TextInputAction.next,
          inputFormatters: TextInputLimits.limit(TextInputLimits.name),
          decoration: InputDecoration(labelText: l.name),
          validator: (value) => value == null || value.trim().isEmpty
              ? l.profileNameNullValidationDesc
              : null,
          onChanged: (value) => _label = value,
        ),
      ),
      ListItem(
        title: TextFormField(
          textInputAction: TextInputAction.next,
          keyboardType: TextInputType.url,
          autocorrect: false,
          enableSuggestions: false,
          inputFormatters: TextInputLimits.limit(TextInputLimits.url),
          decoration: InputDecoration(
            labelText: l.url,
            helperText: l.subscriptionKeepUrl,
            helperMaxLines: 3,
          ),
          validator: (value) =>
              value == null || value.trim().isEmpty || value.isSubscriptionUrl
              ? null
              : l.profileUrlInvalidValidationDesc,
          onChanged: (value) => _replacement = value,
        ),
      ),
      ListItem(
        title: TextFormField(
          initialValue: _airport,
          keyboardType: TextInputType.url,
          inputFormatters: TextInputLimits.limit(TextInputLimits.url),
          decoration: InputDecoration(
            labelText: l.airportUrl,
            hintText: l.optional,
            helperText: l.publicAirportHint,
            helperMaxLines: 3,
          ),
          validator: (value) =>
              value == null || value.trim().isEmpty || value.isSubscriptionUrl
              ? null
              : l.airportUrlInvalidValidationDesc,
          onChanged: (value) => _airport = value,
        ),
      ),
      if (widget.client.service?.supportsDnsOverrides == true)
        ListItem.open(
          title: const Text('DNS'),
          leading: const GlyphIcon(AppGlyphs.dns),
          widget: DnsView(client: widget.client, profileId: widget.profile.id),
        ),
      if (widget.client.service?.supportsAddedRules == true)
        ListItem.open(
          title: Text(l.addedRules),
          leading: const GlyphIcon(AppGlyphs.rules),
          widget: AddedRulesView(
            client: widget.client,
            profileId: widget.profile.id,
          ),
        ),
      ListItem.toggle(
        title: Text(l.autoUpdate),
        value: _auto,
        onChanged: (value) => setState(() => _auto = value),
      ),
      if (_auto)
        ListItem(
          title: TextFormField(
            initialValue: _minutes,
            keyboardType: TextInputType.number,
            inputFormatters: TextInputLimits.digitsOnly(
              TextInputLimits.interval,
            ),
            decoration: InputDecoration(labelText: l.autoUpdateInterval),
            validator: (value) {
              final minutes = int.tryParse(value ?? '') ?? 0;
              const max = TextInputLimits.maxIntervalMinutes;
              return minutes > 0 && minutes <= max
                  ? null
                  : l.numberRangeTip(l.autoUpdateInterval, '1', '$max');
            },
            onChanged: (value) => _minutes = value,
          ),
        ),
    ];
    return CommonPopScope(
      onPop: _handleBack,
      child: CommonScaffold(
        title: l.edit,
        isLoading: _saving,
        iconActions: [
          IconButtonData(
            glyph: AppGlyphs.check,
            onPressed: _save,
            tooltip: l.save,
          ),
        ],
        body: Form(
          key: _formKey,
          child: Builder(
            builder: (context) => SingleChildScrollView(
              padding: EdgeInsets.only(
                top: context.contentTopPadding,
                bottom: BottomInsetScope.of(context) + 16,
              ),
              child: Column(spacing: 24, children: items),
            ),
          ),
        ),
      ),
    );
  }
}
