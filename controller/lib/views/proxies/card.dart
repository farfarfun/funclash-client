import 'package:funclash_controller/common/common.dart';
import 'package:funclash_controller/enum/enum.dart';
import 'package:funclash_controller/icons/icons.dart';
import 'package:funclash_controller/models/models.dart';
import 'package:funclash_controller/providers/providers.dart';
import 'package:funclash_controller/state.dart';
import 'package:funclash_controller/widgets/widgets.dart';
import 'package:funclash_controller/common/node_favorites.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

Future<void> selectGroupProxy(
  WidgetRef ref, {
  required String groupName,
  required GroupType groupType,
  required String proxyName,
}) async {
  if (groupType == GroupType.Smart) {
    final profile = ref.read(currentProfileIdProvider);
    final group = ref.read(groupsProvider).getGroup(groupName);
    if (group == null) return;
    final status = group.smart;
    final l = currentAppLocalizations;
    final expiry = status?['until'];
    final until = expiry is int && expiry > 0 && expiry < 8640000000000000
        ? DateTime.fromMillisecondsSinceEpoch(expiry)
        : null;
    final pinned = until != null && group.now == proxyName;
    final reason = switch (status?['reason']) {
      'initial' => l.smartInitial,
      'quality' => l.smartQuality,
      'failure' => l.smartFailure,
      'unavailable' => l.smartUnavailable,
      'recovered' => l.smartRecovered,
      _ => l.smartWaiting,
    };
    final summary = [
      '${group.now ?? l.unknown} · $reason',
      if (until != null) '${l.smartUntil} · ${until.showFull}',
      if (status?['delay'] case final int ms) '${l.delay} · $ms ms',
      if (status?['success'] case final int rate) '${l.smartSuccess} · $rate%',
      if (status?['score'] case final int score)
        '${l.smartScore} · ${status?['previous'] ?? '–'} → $score',
    ];
    final context = ref.context;
    final accepted = await dialogs.showMessage(
      title: 'Smart · $proxyName',
      message: TextSpan(text: summary.join('\n')),
      confirmText: pinned ? l.smartUnpin : l.smartPin,
    );
    if (accepted != true || !context.mounted ||
        profile != ref.read(currentProfileIdProvider)) return;
    final latest = ref.read(groupsProvider).getGroup(groupName);
    if (latest?.type != GroupType.Smart || latest?.smart?['until'] != expiry) return;
    ref.read(proxiesActionProvider.notifier)
        .changeProxyDebounce(groupName, pinned ? '' : proxyName);
    return;
  }
  final isComputedSelected = groupType.isComputedSelected;
  if (isComputedSelected || groupType == GroupType.Selector) {
    final currentProxyName = ref.read(proxyNameProvider(groupName));
    final nextProxyName = switch (isComputedSelected) {
      true => currentProxyName == proxyName ? '' : proxyName,
      false => proxyName,
    };
    ref
        .read(proxiesActionProvider.notifier)
        .changeProxyDebounce(groupName, nextProxyName);
    return;
  }
  dialogs.showNotifier(
    currentAppLocalizations.notSelectedTip,
    level: MessageLevel.warning,
  );
}

class ProxyCard extends ConsumerWidget {
  final String groupName;
  final Proxy proxy;
  final GroupType groupType;
  final ProxyCardType type;
  final String? testUrl;

  const ProxyCard({
    super.key,
    required this.groupName,
    required this.testUrl,
    required this.proxy,
    required this.groupType,
    required this.type,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final favorites = nodeFavorites(ref.watch(favoriteScopeProvider));
    final favorite = ref.watch(
      favorites.select((s) => s.names.contains(proxy.name)),
    );
    final measure = globalState.measure;
    final nameLines = type == ProxyCardType.min ? 1 : 2;
    final isSelected = ref.watch(
      selectedProxyNameProvider(groupName).select((name) => name == proxy.name),
    );
    final marked = groupType == GroupType.Smart
        ? isSelected &&
              ref.watch(
                groupsProvider.select(
                  (groups) =>
                      groups.getGroup(groupName)?.smart?['until'] != null,
                ),
              )
        : groupType.isComputedSelected
        ? ref.watch(
            proxyNameProvider(groupName).select((name) => name == proxy.name),
          )
        : isSelected;
    return Semantics(
      selected: isSelected,
      child: CommonCard(
        radius: AppCorner.lg,
        enterActionsOnRight: true,
        key: key,
        onLongPress: () async {
          final saved = await ref.read(favorites.notifier).toggle(proxy.name);
          if (!saved && context.mounted) {
            dialogs.showNotifier(context.appLocalizations.favoriteTransient);
          }
        },
        onPressed: () => selectGroupProxy(
          ref,
          groupName: groupName,
          groupType: groupType,
          proxyName: proxy.name,
        ),
        isSelected: isSelected,
        child: Container(
          alignment: AlignmentDirectional.centerStart,
          padding: const EdgeInsetsDirectional.only(start: 10, end: 8, top: 6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                height: measure.bodyMediumHeight * nameLines,
                child: Row(
                  spacing: 6,
                  children: [
                    Expanded(
                      child: NameText(
                        proxy.name,
                        maxLines: nameLines,
                        style: context.textTheme.bodyMedium?.toSoftBold
                            .copyWith(
                              color: isSelected
                                  ? context.colorScheme.primary
                                  : null,
                            ),
                      ),
                    ),
                    if (isSelected || marked)
                      GlyphIcon(
                        isSelected ? AppGlyphs.checkCircle : AppGlyphs.check,
                        size: 16,
                        color: context.colorScheme.primary,
                      ),
                  ],
                ),
              ),
              if (type == ProxyCardType.expand)
                SizedBox(
                  height: measure.bodySmallHeight + 6,
                  child: _ProxyDesc(proxy: proxy),
                ),
              SizedBox(
                height:
                    22 +
                    (type == ProxyCardType.expand
                        ? measure.labelSmallHeight
                        : measure.bodySmallHeight),
                child: Row(
                  children: [
                    Expanded(
                      flex: 2,
                      child: Row(
                        spacing: 4,
                        children: [
                          if (favorite)
                            Semantics(
                              label: context.appLocalizations.favoriteNodes,
                              child: GlyphIcon(
                                AppGlyphs.star,
                                size: 15,
                                color: context.colorScheme.primary,
                              ),
                            ),
                          if (type != ProxyCardType.expand)
                            Flexible(
                              child: TooltipText(
                                text: Text(
                                  proxy.type,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: context.textTheme.bodySmall?.copyWith(
                                    color: context.colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    Expanded(
                      flex: 3,
                      child: Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: _DelayText(
                          key: ValueKey((proxy.name, testUrl)),
                          proxy: proxy,
                          testUrl: testUrl,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DelayText extends ConsumerStatefulWidget {
  const _DelayText({super.key, required this.proxy, required this.testUrl});

  final Proxy proxy;
  final String? testUrl;

  @override
  ConsumerState<_DelayText> createState() => _DelayTextState();
}

class _DelayTextState extends ConsumerState<_DelayText> {
  final FocusNode _focusNode = SkipTraversalFocusNode();
  bool _isFocused = false;
  bool _dispatching = false;

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(_handleFocusChange);
  }

  @override
  void dispose() {
    _focusNode.removeListener(_handleFocusChange);
    _focusNode.dispose();
    super.dispose();
  }

  void _handleFocusChange() {
    final isFocused = _focusNode.hasPrimaryFocus;
    if (isFocused == _isFocused) {
      return;
    }
    setState(() {
      _isFocused = isFocused;
    });
  }

  Future<void> _handleTestCurrentDelay() async {
    if (_dispatching || ref.read(_phase) != null) return;
    _dispatching = true;
    try {
      await ref
          .read(proxiesActionProvider.notifier)
          .proxyDelayTest(widget.proxy, widget.testUrl);
    } catch (_) {
      if (mounted) {
        dialogs.showNotifier(
          context.appLocalizations.delayFailed,
          level: MessageLevel.error,
        );
      }
    } finally {
      _dispatching = false;
    }
  }

  DelayTestPhaseProvider get _phase => delayTestPhaseProvider(
    proxyName: widget.proxy.name,
    testUrl: widget.testUrl,
  );

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final scheme = context.colorScheme;
    final delay = ref.watch(
      delayProvider(proxyName: widget.proxy.name, testUrl: widget.testUrl),
    );
    final phase = ref.watch(_phase);
    final result = delay == null
        ? null
        : delay > 0
        ? '$delay ms'
        : delayFailureText(delay, l);
    final status = switch (phase) {
      DelayTestPhase.running => l.delayRunning,
      DelayTestPhase.queued => l.delayQueued,
      null => result,
    };
    final label = [l.delayTest, widget.proxy.name, ?status].join(' · ');
    final color = phase == null
        ? scheme.delayColor(delay) ?? scheme.primary
        : scheme.primary;
    final content = switch (phase) {
      DelayTestPhase.running => const SizedBox.square(
        dimension: 20,
        child: CommonCircleLoading(),
      ),
      DelayTestPhase.queued => GlyphIcon(
        AppGlyphs.clock,
        size: 18,
        color: color,
      ),
      null when result == null => GlyphIcon(
        AppGlyphs.bolt,
        size: 18,
        color: color,
      ),
      null => Text(
        result!,
        maxLines: 1,
        style: context.textTheme.labelMedium?.copyWith(
          fontWeight: FontWeight.w600,
          color: color,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    };
    return Actions(
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            _handleTestCurrentDelay();
            return null;
          },
        ),
      },
      child: Focus(
        focusNode: _focusNode,
        child: Semantics(
          container: true,
          excludeSemantics: true,
          button: true,
          enabled: phase == null,
          label: label,
          onTap: phase == null ? _handleTestCurrentDelay : null,
          child: Tooltip(
            message: label,
            excludeFromSemantics: true,
            child: MouseRegion(
              cursor: phase == null
                  ? SystemMouseCursors.click
                  : SystemMouseCursors.basic,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _handleTestCurrentDelay,
                child: ConstrainedBox(
                  constraints: BoxConstraints(minWidth: 48, maxWidth: 84.ap),
                  child: Center(
                    widthFactor: 1,
                    child: Container(
                      constraints: const BoxConstraints(minWidth: 40),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: ShapeDecoration(
                        shape: AppShape.full.copyWith(
                          side: _isFocused
                              ? BorderSide(color: scheme.primary, width: 2)
                              : BorderSide.none,
                        ),
                        color: color.opacity10,
                      ),
                      child: FittedBox(fit: BoxFit.scaleDown, child: content),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ProxyDesc extends ConsumerWidget {
  final Proxy proxy;

  const _ProxyDesc({required this.proxy});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final desc = ref.watch(proxyDescProvider(proxy));
    return EmojiText(
      desc,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: context.textTheme.bodySmall?.copyWith(
        color: context.colorScheme.onSurfaceVariant,
      ),
    );
  }
}
