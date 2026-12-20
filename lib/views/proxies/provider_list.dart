part of 'providers.dart';

class ProviderListView extends StatelessWidget {
  const ProviderListView({
    super.key,
    required this.providers,
    required this.onUpdate,
    required this.itemBuilder,
  });

  final List<ExternalProvider> providers;
  final VoidCallback onUpdate;
  final Widget Function(ExternalProvider) itemBuilder;

  List<Widget> _buildSection({
    required String title,
    required List<ExternalProvider> providers,
  }) {
    if (providers.isEmpty) {
      return const [];
    }
    return [
      SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        sliver: SliverToBoxAdapter(child: ListHeader(title: title)),
      ),
      SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        sliver: SliverList.builder(
          itemCount: providers.length,
          itemBuilder: (_, index) {
            final provider = providers[index];
            final position = ItemPosition.get(index, providers.length);
            return ItemPositionProvider(
              position: position,
              child: itemBuilder(provider),
            );
          },
        ),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final proxyProviders = providers
        .where((item) => item.type == 'Proxy')
        .toList();
    final ruleProviders = providers
        .where((item) => item.type == 'Rule')
        .toList();
    return CommonScaffold(
      actions: [
        AppBarActionButton(
          data: IconButtonData(
            glyph: AppGlyphs.sync,
            onPressed: onUpdate,
            tooltip: appLocalizations.update,
          ),
        ),
      ],
      body: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: SizedBox(height: context.contentTopPadding),
          ),
          ..._buildSection(
            title: appLocalizations.proxies,
            providers: proxyProviders,
          ),
          ..._buildSection(
            title: appLocalizations.rules,
            providers: ruleProviders,
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 16)),
        ],
      ),
      title: appLocalizations.providers,
    );
  }
}

class ExternalProviderItem extends StatelessWidget {
  final ExternalProvider provider;
  final bool isUpdating;
  final VoidCallback? onPressed;

  const ExternalProviderItem({
    super.key,
    required this.provider,
    this.isUpdating = false,
    this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final count = provider.count;
    final updateAt = provider.updateAt;
    return DecorationListItem(
      onPressed: onPressed,
      title: ChipTitle(
        title: provider.name,
        expire: provider.subscriptionInfo?.expireDate,
      ),
      subtitle: Text(switch (provider.type) {
        'Proxy' => appLocalizations.proxiesCount(count, count.compact),
        _ => appLocalizations.rulesCount(count, count.compact),
      }),
      trailing: AnimatedSwitcher(
        duration: context.motionDuration(commonDuration),
        layoutBuilder: (current, previous) => Stack(
          alignment: Alignment.centerRight,
          children: [...previous, ?current],
        ),
        child: isUpdating
            ? const SizedBox.square(
                key: ValueKey('loading'),
                dimension: 24,
                child: CommonCircleLoading(),
              )
            : LastUpdateTimeText(
                key: const ValueKey('time'),
                lastUpdateDate: updateAt.microsecondsSinceEpoch > 0
                    ? updateAt
                    : null,
                compact: true,
                style: context.listCaptionStyle,
              ),
      ),
    );
  }
}
