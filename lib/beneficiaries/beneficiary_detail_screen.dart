import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../accounts/account_labels.dart';
import '../ledger/ledger.dart';
import '../ledger/ledger_types.dart';
import '../payments/payment_orchestrator.dart';
import '../payments/send_money_screen.dart';
import '../places/merchant_places.dart';
import '../theme/tunga_theme.dart';
import '../widgets/person_avatar.dart';
import '../transactions/activities_screen.dart';
import '../transactions/activity_labels.dart';
import '../transactions/activity_tile.dart';
import '../transactions/transaction_detail_screen.dart';
import '../widgets/detail_rows.dart';
import 'beneficiary_form_screen.dart';
import 'beneficiary_types.dart';
import 'destination_picker.dart';

/// A beneficiary's details and the payments recorded to them.
class BeneficiaryDetailScreen extends StatefulWidget {
  const BeneficiaryDetailScreen({
    super.key,
    required this.ledger,
    required this.beneficiaryId,
    this.payments,
  });

  final Ledger ledger;
  final String beneficiaryId;

  /// Sends money to this beneficiary. Without it, Send money looks unavailable.
  final PaymentOrchestrator? payments;

  @override
  State<BeneficiaryDetailScreen> createState() =>
      _BeneficiaryDetailScreenState();
}

class _BeneficiaryDetailScreenState extends State<BeneficiaryDetailScreen> {
  static const int _recentCount = 4;

  late Beneficiary _beneficiary;
  List<ActivityItem> _activity = const [];

  /// Where this merchant was last paid, from merchant places, if anywhere.
  MerchantPlace? _place;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    _beneficiary = widget.ledger.beneficiaries.byId(widget.beneficiaryId);
    // One more than is shown, to know whether there are others to see.
    _activity = widget.ledger.activities(
      beneficiaryId: widget.beneficiaryId,
      limit: _recentCount + 1,
    );
    _place = widget.ledger.places.latestFor([
      for (final destination in _beneficiary.allDestinations)
        if (destination.kind == DestinationKind.merchantCode)
          destination.identifier,
    ]);
  }

  /// The place's coordinates, to about a metre.
  String _coordinates(MerchantPlace place) =>
      '${place.latitude.toStringAsFixed(5)}, '
      '${place.longitude.toStringAsFixed(5)}';

  Future<void> _copyPlace(MerchantPlace place) async {
    await Clipboard.setData(ClipboardData(text: _coordinates(place)));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('Location copied')));
  }

  Future<void> _push(Widget screen) async {
    await Navigator.of(context)
        .push<Object?>(MaterialPageRoute(builder: (_) => screen));
    if (mounted) setState(_load);
  }

  void _restore() {
    try {
      widget.ledger.beneficiaries
        ..restore(_beneficiary.id)
        ..linkTransactions(_beneficiary.id);
      setState(_load);
    } on BeneficiaryException catch (error) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.message)));
    }
  }

  Widget _bottomActions() {
    if (_beneficiary.isArchived) {
      return FilledButton.icon(
        onPressed: _restore,
        icon: const Icon(Icons.unarchive_outlined),
        label: const Text('Restore beneficiary'),
      );
    }
    final payments = widget.payments;
    final buttonPadding = ButtonStyle(
      padding: const WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: TungaSpacing.base),
      ),
    );
    final send = FilledButton.icon(
      style: buttonPadding,
      onPressed: payments == null
          ? null
          : () async {
              final chosen = await chooseDestination(context, _beneficiary);
              if (chosen == null || !mounted) return;
              await _push(
                SendMoneyScreen(
                  ledger: widget.ledger,
                  payments: payments,
                  beneficiary: chosen,
                ),
              );
            },
      icon: const Icon(Icons.send_outlined),
      label: const Text('Send money'),
    );
    final edit = OutlinedButton.icon(
      style: buttonPadding,
      onPressed: () => _push(
        BeneficiaryFormScreen(ledger: widget.ledger, beneficiary: _beneficiary),
      ),
      icon: Icon(Icons.edit_outlined, color: TungaColors.primary),
      label: const Text('Edit beneficiary'),
    );
    if (MediaQuery.textScalerOf(context).scale(1) > 1.3) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          send,
          const SizedBox(height: TungaSpacing.base),
          edit,
        ],
      );
    }
    return Row(
      children: [
        Expanded(child: send),
        const SizedBox(width: TungaSpacing.base),
        Expanded(child: edit),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final beneficiary = _beneficiary;
    final note = beneficiary.note;
    final nickname = beneficiary.nickname;
    return Scaffold(
      appBar: AppBar(
        leadingWidth: 64,
        leading: Center(
          child: BackButton(
            style: IconButton.styleFrom(
              backgroundColor: TungaColors.darkEvergreen,
              foregroundColor: Colors.white,
            ),
          ),
        ),
        titleSpacing: 0,
        title: Text(
          'Beneficiary details',
          style: text.titleLarge?.copyWith(fontWeight: FontWeight.w700),
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            TungaSpacing.screen,
            TungaSpacing.base,
            TungaSpacing.screen,
            TungaSpacing.base,
          ),
          child: _bottomActions(),
        ),
      ),
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.all(TungaSpacing.screen),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(TungaSpacing.screen),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _Header(beneficiary: beneficiary),
                    const SizedBox(height: TungaSpacing.base),
                    if (nickname != null)
                      DetailRow(
                        icon: Icons.person_outline,
                        label: 'Nickname',
                        value: nickname,
                      ),
                    DetailRow(
                      icon: Icons.calendar_today_outlined,
                      label: 'Saved on',
                      value: formatDate(beneficiary.createdAt),
                    ),
                    if (_place case final place?)
                      Semantics(
                        button: true,
                        hint: 'Copies the coordinates',
                        child: InkWell(
                          onTap: () => _copyPlace(place),
                          child: DetailRow(
                            icon: Icons.place_outlined,
                            label: 'Location',
                            value: [
                              ?place.name,
                              _coordinates(place),
                            ].join('\n'),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: TungaSpacing.screen),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  'Pay to',
                  style: text.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (!beneficiary.isArchived)
                  TextButton.icon(
                    iconAlignment: IconAlignment.end,
                    icon: const Icon(Icons.add),
                    label: const Text('Add'),
                    onPressed: () => _push(
                      BeneficiaryDestinationScreen(
                        ledger: widget.ledger,
                        beneficiary: beneficiary,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: TungaSpacing.fine),
            Card(
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  for (final (index, destination)
                      in beneficiary.allDestinations.indexed) ...[
                    if (index > 0) const Divider(),
                    ListTile(
                      leading: DestinationIcon(destination: destination),
                      title: Text(destination.displayDestination),
                      subtitle: Text(destination.provider),
                      trailing: beneficiary.isArchived
                          ? null
                          : const Icon(Icons.chevron_right),
                      onTap: beneficiary.isArchived
                          ? null
                          : () => _push(
                              BeneficiaryDestinationScreen(
                                ledger: widget.ledger,
                                beneficiary: beneficiary,
                                destination: destination,
                              ),
                            ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: TungaSpacing.screen),
            // Wraps onto two lines rather than overflowing at large text.
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  'Recent activity',
                  style: text.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (_activity.length > _recentCount)
                  TextButton.icon(
                    iconAlignment: IconAlignment.end,
                    icon: const Icon(Icons.chevron_right),
                    label: const Text('See all'),
                    onPressed: () => _push(
                      ActivitiesScreen(
                        ledger: widget.ledger,
                        beneficiaryId: beneficiary.id,
                        title: 'Paid to ${beneficiary.displayName}',
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: TungaSpacing.base),
            if (_activity.isEmpty)
              Text(
                'No payments recorded yet.',
                style: text.bodyMedium?.copyWith(
                  color: TungaColors.secondaryText,
                ),
              )
            else
              Card(
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: [
                    for (final (index, item)
                        in _activity.take(_recentCount).indexed) ...[
                      if (index > 0) const Divider(),
                      ActivityTile(
                        icon: item.type.icon,
                        // The whole screen is about who it went to.
                        title: item.description?.trim().isNotEmpty == true
                            ? item.description!.trim()
                            : item.type.label,
                        subtitle: withConversion(
                          formatDate(item.occurredAt),
                          item,
                        ),
                        amount: itemAmount(item),
                        isPositive: itemIsPositive(item),
                        onTap: () => _push(
                          TransactionDetailScreen(
                            ledger: widget.ledger,
                            transactionId: item.id,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            if (note != null) ...[
              const SizedBox(height: TungaSpacing.screen),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(TungaSpacing.screen),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const RowIcon(icon: Icons.description_outlined),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Note',
                              style: text.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              note,
                              style: text.bodyMedium?.copyWith(
                                color: TungaColors.secondaryText,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.beneficiary});

  final Beneficiary beneficiary;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final chip = beneficiary.isArchived
        ? const StatusChip(label: 'Archived', icon: Icons.archive_outlined)
        : const StatusChip(label: 'Active');
    final identity = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text(
          beneficiary.displayName,
          style: text.titleMedium?.copyWith(fontWeight: FontWeight.w700),
        ),
        Text(
          beneficiary.partyType.label,
          style: text.bodyMedium?.copyWith(color: TungaColors.secondaryText),
        ),
      ],
    );
    final isLargeText = MediaQuery.textScalerOf(context).scale(1) > 1.3;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        IntrinsicHeight(
          child: Row(
            children: [
              PersonAvatar(name: beneficiary.displayName, radius: 28),
              const VerticalDivider(width: TungaSpacing.screen * 1.5),
              Expanded(child: identity),
              if (!isLargeText) ...[
                const SizedBox(width: TungaSpacing.base),
                Center(child: chip),
              ],
            ],
          ),
        ),
        if (isLargeText) ...[const SizedBox(height: TungaSpacing.base), chip],
      ],
    );
  }
}
