import 'package:flutter/material.dart';

import '../theme/tunga_theme.dart';
import '../widgets/detail_rows.dart';
import '../widgets/provider_logo.dart';
import 'beneficiary_types.dart';

/// Where to pay [beneficiary], set on the beneficiary. With only one place it's
/// that one, and with several this asks. It's null if the person backs out.
Future<Beneficiary?> chooseDestination(
  BuildContext context,
  Beneficiary beneficiary,
) async {
  final destinations = beneficiary.allDestinations;
  if (destinations.length < 2) return beneficiary;
  final chosen = await showModalBottomSheet<BeneficiaryDestination>(
    context: context,
    isScrollControlled: true,
    builder: (context) => SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.all(TungaSpacing.screen),
              child: Text(
                'Pay ${beneficiary.displayName}',
                style: Theme.of(context).textTheme.titleMedium
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
            ),
            for (final destination in destinations)
              ListTile(
                leading: DestinationIcon(destination: destination),
                title: Text(destination.displayDestination),
                subtitle: Text(destination.provider),
                onTap: () => Navigator.of(context).pop(destination),
              ),
          ],
        ),
      ),
    ),
  );
  return chosen == null ? null : beneficiary.withDestination(chosen);
}

/// A destination's provider logo, or an icon for its kind without one.
class DestinationIcon extends StatelessWidget {
  const DestinationIcon({super.key, required this.destination});

  final BeneficiaryDestination destination;

  @override
  Widget build(BuildContext context) {
    if (logoAssetFor(destination.provider) != null) {
      return ProviderLogo(provider: destination.provider, size: 36);
    }
    return RowIcon(
      icon: switch (destination.kind) {
        DestinationKind.phone => Icons.phone_outlined,
        DestinationKind.bankAccount => Icons.account_balance_outlined,
        DestinationKind.merchantCode => Icons.storefront_outlined,
        DestinationKind.airtime => Icons.phone_android_outlined,
        DestinationKind.tax => Icons.receipt_long_outlined,
      },
    );
  }
}
