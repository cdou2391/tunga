import '../ledger/ledger.dart';
import '../ledger/ledger_types.dart';
import 'message_capture.dart';
import 'rails/mtn_messages.dart';

/// Follows each account's balance from one provider text to the next.
///
/// A text whose balance is the one before it, moved by its amount and fee,
/// can't easily be faked, so it's taken as the provider's and isn't left
/// asking the person whether it's theirs. Where the chain is kept between
/// texts, a text that arrives on its own is checked just like one imported.
class BalanceChain {
  BalanceChain(this.ledger);

  final Ledger ledger;

  /// The account [movement] is about, when it's an asset in the movement's own
  /// currency, the only case where its balance can be followed.
  TrackedAccount? accountOf(MoneyMovement? movement) {
    if (movement == null) return null;
    final account = MessageCapture(ledger).accountFor(movement);
    if (account == null ||
        account.type.isLiability ||
        account.currency != movement.currency) {
      return null;
    }
    if (movement.balanceCurrency != null &&
        movement.balanceCurrency != account.currency) {
      return null;
    }
    return account;
  }

  /// Starts [accountId]'s chain from [balanceMinor], a balance worked out
  /// from its texts.
  void start(String accountId, int balanceMinor) => ledger.saveTextBalance(
    accountId,
    trustedMinor: balanceMinor,
    latestMinor: ledger.textBalance(accountId)?.latestMinor,
  );

  /// Moves the chain on by [movement], once it's recorded. When its balance
  /// follows on, from the last balance that did or from the last one given
  /// (real, but after money moved without a text), it's confirmed.
  void follow(MoneyMovement? movement) {
    final account = accountOf(movement);
    if (account == null) return;
    final saved = ledger.textBalance(account.id);
    final trusted = saved?.trustedMinor;
    final seen = saved?.latestMinor;
    final change = movement!.isOutgoing
        ? -movement.amount - movement.fee
        : movement.amount - movement.fee;
    final balance = movement.balanceMinor;
    if (balance == null) {
      // No balance to check, but the chain carries on through it.
      if (saved != null) {
        ledger.saveTextBalance(
          account.id,
          trustedMinor: trusted == null ? null : trusted + change,
          latestMinor: seen == null ? null : seen + change,
        );
      }
      return;
    }
    final follows =
        (trusted != null && trusted + change == balance) ||
        (seen != null && seen + change == balance);
    ledger.saveTextBalance(
      account.id,
      // With nothing to follow yet, the first balance given starts the chain.
      trustedMinor: follows || trusted == null ? balance : trusted,
      latestMinor: balance,
    );
    if (!follows) return;
    final id = ledger.transactionIdForKey('message:${movement.reference}');
    if (id != null && ledger.activityItem(id).needsReview) {
      ledger.confirmFromMessage(id);
    }
  }
}
