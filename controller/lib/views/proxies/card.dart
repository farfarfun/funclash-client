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
    final favorite = ref.watch(favorites.select((s) => s.names.contains(proxy.name)));
    final measure = globalState.measure;
    final delayText = _DelayText(proxy: proxy, testUrl: testUrl, type: type);
    final nameLines = type == ProxyCardType.min ? 1 : 2;
    final isSelected = ref.watch(
      selectedProxyNameProvider(groupName).select((name) => name == proxy.name),
    );
    final marked = groupType == GroupType.Smart
        ? isSelected && ref.watch(groupsProvider.select(
            (groups) => groups.getGroup(groupName)?.smart?['until'] != null,
          ))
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
          padding: const EdgeInsets.symmetric(horizontal: 12),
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
                      child: EmojiText(
                        proxy.name,
                        maxLines: nameLines,
                        overflow: TextOverflow.ellipsis,
                        style: context.textTheme.bodyMedium?.toSoftBold.copyWith(
                          color: isSelected ? context.colorScheme.primary : null,
                        ),
                      ),
                    ),
                    if (favorite)
                      GlyphIcon(AppGlyphs.star, size: 16, color: context.colorScheme.primary),
                    if (isSelected || marked)
                      GlyphIcon(
                        isSelected ? AppGlyphs.checkCircle : AppGlyphs.check,
                        size: 16,
                        color: context.colorScheme.primary,
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 4),
              if (type == ProxyCardType.expand) ...[
                SizedBox(
                  height: measure.bodySmallHeight,
                  child: _ProxyDesc(proxy: proxy),
                ),
                const SizedBox(height: 6),
                delayText,
              ] else
                Row(
                  spacing: 6,
                  children: [
                    Expanded(
                      flex: 2,
                      child: TooltipText(
                        text: Text(
                          proxy.type,
                          maxLines: 1,
                          style: context.textTheme.bodySmall?.copyWith(
                            overflow: TextOverflow.ellipsis,
                            color: context.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ),
                    Flexible(flex: 3, child: delayText),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DelayText extends ConsumerStatefulWidget {
  const _DelayText({
    required this.proxy,
    required this.testUrl,
    required this.type,
  });

  final Proxy proxy;
  final String? testUrl;
  final ProxyCardType type;

  @override
  ConsumerState<_DelayText> createState() => _DelayTextState();
}

class _DelayTextState extends ConsumerState<_DelayText> {
  final FocusNode _focusNode = SkipTraversalFocusNode();
  bool _isFocused = false;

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

  void _handleTestCurrentDelay() {
    ref
        .read(proxiesActionProvider.notifier)
        .proxyDelayTest(widget.proxy, widget.testUrl);
  }

  Widget _withFocusRing(BuildContext context, Widget child) {
    if (!_isFocused) {
      return child;
    }
    return Stack(
      clipBehavior: Clip.none,
      children: [
        child,
        Positioned(
          top: -2,
          right: -3,
          bottom: -2,
          left: -3,
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: ShapeDecoration(
                shape: RoundedSuperellipseBorder(
                  borderRadius: AppRadius.xs,
                  side: BorderSide(
                    color: context.colorScheme.primary,
                    width: 2,
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final measure = globalState.measure;
    final delay = ref.watch(
      delayProvider(proxyName: widget.proxy.name, testUrl: widget.testUrl),
    );
    final phase = ref.watch(
      delayTestPhaseProvider(
        proxyName: widget.proxy.name,
        testUrl: widget.testUrl,
      ),
    );
    final delayColor = context.colorScheme.delayColor(delay);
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
        child: SizedBox(
          height: measure.labelMediumHeight + 4,
          child: FadeBox(
            alignment: widget.type == ProxyCardType.expand
                ? Alignment.centerLeft
                : Alignment.centerRight,
            child: phase != null || delay == null
                ? SizedBox(
                    height: measure.labelSmallHeight,
                    width: measure.labelSmallHeight,
                    child: _withFocusRing(context, switch (phase) {
                      DelayTestPhase.running => const CommonCircleLoading(),
                      DelayTestPhase.queued => GlyphIcon(
                        AppGlyphs.clock,
                        size: measure.labelSmallHeight,
                        color: context.colorScheme.onSurfaceVariant.opacity38,
                      ),
                      null => IconButton(
                        tooltip: context.appLocalizations.delayTest,
                        icon: const GlyphIcon(AppGlyphs.bolt),
                        iconSize: measure.labelSmallHeight,
                        padding: EdgeInsets.zero,
                        onPressed: _handleTestCurrentDelay,
                      ),
                    }),
                  )
                : Semantics(
                    button: true,
                    label: context.appLocalizations.delayTest,
                    child: MouseRegion(
                      cursor: SystemMouseCursors.click,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: _handleTestCurrentDelay,
                        child: _withFocusRing(
                          context,
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: ShapeDecoration(
                              shape: AppShape.full,
                              color: delayColor?.opacity10,
                            ),
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                delay > 0
                                    ? '$delay ms'
                                    : delayFailureText(
                                        delay,
                                        context.appLocalizations,
                                      ),
                                maxLines: 1,
                                style: context.textTheme.labelMedium?.copyWith(
                                  fontWeight: FontWeight.w600,
                                  color: delayColor,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ),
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
      overflow: TextOverflow.ellipsis,
      style: context.textTheme.bodySmall?.copyWith(
        color: context.colorScheme.onSurfaceVariant,
      ),
    );
  }
}
