import 'package:flutter/material.dart';

import '../ledger/currency.dart';
import '../payments/account_finder.dart';
import '../payments/sms_history.dart';
import '../theme/ranga_theme.dart';
import '../widgets/provider_logo.dart';
import 'accounts_screen.dart' show RangaBackButton;

/// The name and tick of each account found, as the person sets them.
class FoundAccountChoices extends ChangeNotifier {
  FoundAccountChoices(this.found)
    : _names = {
        for (final account in found)
          account.key: TextEditingController(text: account.suggestedName),
      },
      // Only accounts whose texts follow on from each other start ticked.
      _ticked = {
        for (final account in found)
          if (account.isTrusted) account.key,
      };

  final List<FoundAccount> found;
  final Map<String, TextEditingController> _names;
  final Set<String> _ticked;

  TextEditingController nameOf(FoundAccount account) => _names[account.key]!;

  bool isTicked(FoundAccount account) => _ticked.contains(account.key);

  void setTicked(FoundAccount account, bool isTicked) {
    isTicked ? _ticked.add(account.key) : _ticked.remove(account.key);
    notifyListeners();
  }

  /// Each ticked account, under its name, or its suggested name when cleared.
  Map<FoundAccount, String> get chosen => {
    for (final account in found)
      if (isTicked(account))
        account: nameOf(account).text.trim().isEmpty
            ? account.suggestedName
            : nameOf(account).text.trim(),
  };

  List<FoundAccount> get skipped => [
    for (final account in found)
      if (!isTicked(account)) account,
  ];

  /// Adds the ticked accounts and imports their texts.
  void add(SmsHistoryController history) =>
      history.addFoundAccounts(chosen, skipped: skipped);

  @override
  void dispose() {
    for (final controller in _names.values) {
      controller.dispose();
    }
    super.dispose();
  }
}

/// Each account found: its logo, a name to edit, its latest balance, and a
/// tick to add it.
class FoundAccountList extends StatelessWidget {
  const FoundAccountList({super.key, required this.choices});

  final FoundAccountChoices choices;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: choices,
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Divider(height: 1, color: RangaColors.border),
          for (final account in choices.found) ...[
            _FoundRow(account: account, choices: choices),
            Divider(height: 1, color: RangaColors.border),
          ],
        ],
      ),
    );
  }
}

class _FoundRow extends StatelessWidget {
  const _FoundRow({required this.account, required this.choices});

  final FoundAccount account;
  final FoundAccountChoices choices;

  @override
  Widget build(BuildContext context) {
    final dates = MaterialLocalizations.of(context);
    final balance = account.balanceMinor;
    final asOf = account.asOf;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        children: [
          ProviderLogo(provider: account.provider, size: 40),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: choices.nameOf(account),
                  style: RangaText.body.copyWith(fontSize: 17),
                  textCapitalization: TextCapitalization.words,
                  decoration: InputDecoration(
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(vertical: 4),
                    filled: false,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: UnderlineInputBorder(
                      borderSide: BorderSide(color: RangaColors.primary),
                    ),
                    hintText: account.suggestedName,
                    suffixIcon: Icon(
                      Icons.edit_outlined,
                      size: 16,
                      color: RangaColors.softText,
                    ),
                    suffixIconConstraints: const BoxConstraints(
                      minWidth: 24,
                      minHeight: 24,
                    ),
                  ),
                ),
                const SizedBox(height: 2),
                Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: balance == null || asOf == null
                            ? 'No balance in texts'
                            : '${formatMoney(balance, account.currency)} · '
                                  'as of ${dates.formatShortMonthDay(asOf.toLocal())}',
                      ),
                      if (!account.isTrusted)
                        TextSpan(
                          text: ' · Check this',
                          style: TextStyle(color: RangaColors.warningText),
                        ),
                    ],
                  ),
                  style: RangaText.bodySmall.copyWith(fontSize: 13),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Checkbox(
            value: choices.isTicked(account),
            semanticLabel: 'Add ${account.suggestedName}',
            onChanged: (isTicked) =>
                choices.setTicked(account, isTicked ?? false),
          ),
        ],
      ),
    );
  }
}

/// The accounts found in the person's texts, to add the ones they choose.
class AccountsFoundScreen extends StatefulWidget {
  const AccountsFoundScreen({super.key, required this.found});

  final List<FoundAccount> found;

  @override
  State<AccountsFoundScreen> createState() => _AccountsFoundScreenState();
}

class _AccountsFoundScreenState extends State<AccountsFoundScreen> {
  late final FoundAccountChoices _choices = FoundAccountChoices(widget.found);

  @override
  void dispose() {
    _choices.dispose();
    super.dispose();
  }

  void _add() {
    final history = SmsHistoryScope.maybeOf(context);
    if (history != null) _choices.add(history);
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leadingWidth: RangaSpacing.gutter - 2 + RangaSpacing.touchTarget,
        leading: const Padding(
          padding: EdgeInsets.only(left: RangaSpacing.gutter - 2),
          child: RangaBackButton(),
        ),
        titleSpacing: 12,
        title: Text('Accounts found', style: RangaText.screenTitle),
      ),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(
                  RangaSpacing.gutter,
                  RangaSpacing.base,
                  RangaSpacing.gutter,
                  RangaSpacing.screen,
                ),
                children: [
                  Text('From your texts.', style: RangaText.bodySmall),
                  const SizedBox(height: RangaSpacing.screen),
                  FoundAccountList(choices: _choices),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                RangaSpacing.gutter,
                0,
                RangaSpacing.gutter,
                RangaSpacing.screen,
              ),
              child: ListenableBuilder(
                listenable: _choices,
                builder: (context, _) {
                  final count = _choices.chosen.length;
                  return FilledButton(
                    onPressed: count == 0 ? null : _add,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(
                        RangaSpacing.buttonHeight,
                      ),
                    ),
                    child: Text(addLabel(count)),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String addLabel(int count) => switch (count) {
  0 => 'Add',
  1 => 'Add 1 account',
  _ => 'Add $count accounts',
};

/// On Accounts, when texts are about accounts Ranga doesn't track: how many,
/// and a way to review them.
class AccountsFoundBanner extends StatelessWidget {
  const AccountsFoundBanner({
    super.key,
    required this.found,
    required this.onReview,
  });

  final List<FoundAccount> found;
  final VoidCallback onReview;

  @override
  Widget build(BuildContext context) {
    final count = found.length;
    return Material(
      color: RangaColors.raised,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(RangaSpacing.smallRadius),
        side: BorderSide(color: RangaColors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onReview,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
          child: Row(
            children: [
              Icon(Icons.sms_outlined, size: 20, color: RangaColors.primary),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  count == 1
                      ? '1 account found in your texts'
                      : '$count accounts found in your texts',
                  style: RangaText.body,
                ),
              ),
              TextButton(onPressed: onReview, child: const Text('Review')),
            ],
          ),
        ),
      ),
    );
  }
}
