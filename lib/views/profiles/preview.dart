import 'package:funclash/common/common.dart';
import 'package:funclash/icons/icons.dart';
import 'package:funclash/models/models.dart';
import 'package:funclash/pages/editor.dart';
import 'package:funclash/providers/providers.dart';
import 'package:funclash/widgets/widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class PreviewProfileView extends ConsumerStatefulWidget {
  final Profile profile;

  const PreviewProfileView({super.key, required this.profile});

  @override
  ConsumerState<PreviewProfileView> createState() => _PreviewProfileViewState();
}

class _PreviewProfileViewState extends ConsumerState<PreviewProfileView> {
  ProfilePreview? _preview;

  Future<String> _load() async {
    final result = await ref.read(setupActionProvider.notifier).getProfileWithId(widget.profile.id);
    _preview = result;
    return result.yaml;
  }

  void _origins() {
    final trace = _preview?.trace;
    if (trace == null) return;
    final l = context.appLocalizations;
    final labels = {
      'subscription': l.originRemote,
      'local': l.local,
      'script': l.script,
      'filtered': l.originFiltered,
      'default': l.defaultText,
      'clear': l.originClear,
      'override': l.overrideEntries,
      'system': l.system,
      'custom': l.customProfile,
      'prepend': l.originPrepend,
      'match': l.matchTarget,
      'settings': l.settings,
      'panel': l.originPanel,
      'safe': l.safeMode,
    };
    showSheet<void>(
      context: context,
      builder: (context) => CommonScaffold(
        title: l.configOrigins,
        body: SelectionArea(
          child: ListView(
            padding: EdgeInsets.fromLTRB(16, context.contentTopPadding, 16, 24),
            children: [
              for (final entry in trace.entries)
                ExpansionTile(
                  title: Text(entry.key),
                  children: [
                    for (final step in entry.value as List)
                      ListTile(title: Text(labels[step] ?? l.unknown)),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return EditorPage(
      title: widget.profile.realLabel,
      load: _load,
      previewActions: [
        IconButtonData(
          glyph: AppGlyphs.networkCheck,
          tooltip: context.appLocalizations.ruleTrial,
          onPressed: () {
            final yaml = _preview?.yaml;
            if (yaml == null || yaml.isEmpty) return;
            showSheet<void>(
              context: context,
              builder: (_) => _RuleTrial(profile: widget.profile, yaml: yaml),
            );
          },
        ),
        IconButtonData(
          glyph: AppGlyphs.layers,
          tooltip: context.appLocalizations.configOrigins,
          onPressed: _origins,
        ),
      ],
    );
  }
}

class _RuleTrial extends ConsumerStatefulWidget {
  const _RuleTrial({required this.profile, required this.yaml});
  final Profile profile;
  final String yaml;

  @override
  ConsumerState<_RuleTrial> createState() => _RuleTrialState();
}

class _RuleTrialState extends ConsumerState<_RuleTrial> {
  String _host = '', _ip = '', _port = '443', _network = 'tcp';
  Map<String, dynamic>? _result;
  bool _busy = false;

  Future<void> _run() async {
    if (_busy) return;
    final active = ref.read(currentProfileIdProvider);
    setState(() {
      _result = null;
      _busy = true;
    });
    Map<String, dynamic>? result;
    try {
      result = await ref.read(coreHandlerProvider).tryRules({
        'host': _host.trim(),
        'ip': _ip.trim(),
        'port': int.tryParse(_port),
        'network': _network,
        'candidate': widget.yaml,
        'picks': widget.profile.selectedMap,
      });
    } on Exception {
      result = null;
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          if (active == ref.read(currentProfileIdProvider)) _result = result ?? {};
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    ref.listen(currentProfileIdProvider, (_, _) => setState(() => _result = null));
    final result = _result;
    return CommonScaffold(
      title: l.ruleTrial,
      body: ListView(
        padding: EdgeInsets.fromLTRB(16, context.contentTopPadding, 16, 24),
        children: [
          TextField(
            enabled: !_busy,
            autocorrect: false,
            decoration: InputDecoration(labelText: l.domain),
            onChanged: (value) => setState(() { _host = value; _result = null; }),
          ),
          TextField(
            enabled: !_busy,
            autocorrect: false,
            decoration: const InputDecoration(labelText: 'IP'),
            onChanged: (value) => setState(() { _ip = value; _result = null; }),
          ),
          TextFormField(
            initialValue: _port,
            enabled: !_busy,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(labelText: l.port),
            onChanged: (value) => setState(() { _port = value; _result = null; }),
          ),
          const SizedBox(height: 16),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'tcp', label: Text('TCP')),
              ButtonSegment(value: 'udp', label: Text('UDP')),
            ],
            selected: {_network},
            onSelectionChanged: _busy ? null : (values) => setState(() {
              _network = values.single;
              _result = null;
            }),
          ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: _busy || (_host.trim().isEmpty && _ip.trim().isEmpty) ? null : _run,
            child: Text(l.start),
          ),
          if (_busy) const LinearProgressIndicator(),
          if (result != null)
            for (final (key, title) in [('current', l.trialCurrent), ('candidate', l.trialCandidate)])
              ListTile(
                title: Text(title),
                subtitle: SelectableText(switch (result[key]) {
                  {'group': final String group, 'outbound': final String outbound} => [
                    if (result[key]['rule'] case final String rule) '#${result[key]['index']}  $rule',
                    '${l.proxyGroup} · $group',
                    '${l.outbound} · $outbound',
                  ].join('\n'),
                  _ => l.trialUnknown,
                }),
              ),
        ],
      ),
    );
  }
}
