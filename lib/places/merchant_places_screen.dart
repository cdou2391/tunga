import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../accounts/account_labels.dart';
import '../theme/tunga_theme.dart';
import 'merchant_places.dart';
import 'place_reader.dart';

/// The merchants tunga has places for, and where each was paid.
class MerchantPlacesScreen extends StatefulWidget {
  const MerchantPlacesScreen({super.key, required this.places, this.reader});

  final MerchantPlaces places;

  /// Names places not named yet, when place names are on.
  final PlaceReader? reader;

  @override
  State<MerchantPlacesScreen> createState() => _MerchantPlacesScreenState();
}

class _MerchantPlacesScreenState extends State<MerchantPlacesScreen> {
  @override
  void initState() {
    super.initState();
    _nameMissing();
  }

  Future<void> _nameMissing() async {
    final reader = widget.reader;
    if (reader == null || !widget.places.namesOn) return;
    final named = await widget.places.nameMissing(reader);
    if (named > 0 && mounted) setState(() {});
  }

  void _tell(String message) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));

  Future<void> _copy(MerchantPlace place) async {
    await Clipboard.setData(ClipboardData(text: coordinatesOf(place)));
    if (mounted) _tell('Copied.');
  }

  Future<void> _forget(PlacedMerchant merchant) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Forget ${merchant.name ?? merchant.code}?'),
        content: const Text('Its places are deleted.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Forget'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      setState(() => widget.places.forgetMerchant(merchant.code));
    }
  }

  @override
  Widget build(BuildContext context) {
    final merchants = widget.places.merchants();
    return Scaffold(
      appBar: AppBar(title: const Text('Merchant places')),
      body: SafeArea(
        child: merchants.isEmpty
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(TungaSpacing.screen),
                  child: Text(
                    'No places yet. Turn on Remember places in Settings, and '
                    'Pay suggests the merchants you pay where you are.',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodyMedium
                        ?.copyWith(color: TungaColors.secondaryText),
                  ),
                ),
              )
            : ListView(
                padding: const EdgeInsets.all(TungaSpacing.screen),
                children: [
                  for (final merchant in merchants)
                    Card(
                      key: ValueKey('merchant-${merchant.code}'),
                      child: _MerchantTile(
                        merchant: merchant,
                        onCopy: _copy,
                        onForget: () => _forget(merchant),
                      ),
                    ),
                ],
              ),
      ),
    );
  }
}

/// Coordinates as maps apps take them, such as `-1.95000, 30.06000`.
String coordinatesOf(MerchantPlace place) =>
    '${place.latitude.toStringAsFixed(5)}, '
    '${place.longitude.toStringAsFixed(5)}';

class _MerchantTile extends StatelessWidget {
  const _MerchantTile({
    required this.merchant,
    required this.onCopy,
    required this.onForget,
  });

  final PlacedMerchant merchant;
  final void Function(MerchantPlace place) onCopy;
  final VoidCallback onForget;

  @override
  Widget build(BuildContext context) {
    final secondary = Theme.of(context).textTheme.bodySmall
        ?.copyWith(color: TungaColors.secondaryText);
    final count = merchant.places.length;
    final name = merchant.name;
    final placeName = merchant.places.first.name;
    return ExpansionTile(
      shape: const Border(),
      collapsedShape: const Border(),
      title: Text(name ?? merchant.code),
      subtitle: Text(
        [
          if (name != null) merchant.code,
          ?placeName,
          count == 1 ? '1 place' : '$count places',
          'last ${formatDate(merchant.places.first.recordedAt)}',
        ].join(' · '),
        style: secondary,
      ),
      children: [
        for (final place in merchant.places)
          ListTile(
            dense: true,
            title: Text(place.name ?? coordinatesOf(place)),
            subtitle: Text(
              [
                if (place.name != null) coordinatesOf(place),
                '${formatDateTime(place.recordedAt)} · '
                    '±${place.accuracyM.round()} m',
              ].join('\n'),
              style: secondary,
            ),
            trailing: IconButton(
              tooltip: 'Copy',
              icon: const Icon(Icons.copy_outlined, size: 20),
              onPressed: () => onCopy(place),
            ),
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: TextButton(
              onPressed: onForget,
              child: const Text('Forget this merchant'),
            ),
          ),
        ),
      ],
    );
  }
}
