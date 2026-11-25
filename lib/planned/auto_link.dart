import '../categories/category_keys.dart';
import '../ledger/ledger.dart';
import '../ledger/ledger_types.dart';
import 'planned_types.dart';

/// Links transactions seen in texts to the planned payments, installments and
/// income they certainly are, and says how many. Anything less certain stays a
/// suggestion. Nothing is posted: a link only says which planned one it was.
int linkPlannedFromTexts(Ledger ledger) {
  if (!ledger.plans.linksAutomatically) return 0;
  final matches = ledger.plans.autoMatches();
  if (matches.isEmpty) return 0;
  // A lender's money is recorded as income until the person says it's a loan.
  final lent = matches.any((match) => ledger.plans.plan(match.planId).isIncome)
      ? {for (final payout in ledger.loanPayouts()) payout.transactionId}
      : const <String>{};
  var linked = 0;
  for (final match in matches) {
    if (lent.contains(match.transactionId) ||
        ledger.loanReceivedBy(match.transactionId) != null) {
      continue;
    }
    try {
      // All of it, or none.
      ledger.atomically(() => _link(ledger, match));
      linked++;
    } on PlannedException {
      // Settled some other way meanwhile: it's left alone.
    } on LedgerException {
      // Already counted on a loan some other way: the same.
    }
  }
  return linked;
}

void _link(Ledger ledger, PlanSuggestion match) {
  final id = match.transactionId;
  final plan = ledger.plans.plan(match.planId);
  final categoryBefore = _categoryOf(ledger, id, plan);
  final repaidBefore = ledger.loanRepaidBy(id);
  ledger.plans.settle(
    planId: match.planId,
    dueOn: match.dueOn,
    transactionId: id,
    amountMinor: match.amountMinor,
  );
  adoptPlanCategory(ledger, plan, id);
  ledger.repayLoanOfPlan(plan.id, id);
  final categoryNow = _categoryOf(ledger, id, plan);
  ledger.plans.noteAutoLink(
    AutoLink(
      planId: match.planId,
      dueOn: match.dueOn,
      transactionId: id,
      categoryBefore: categoryNow == categoryBefore ? null : categoryBefore,
      categorySet: categoryNow == categoryBefore ? null : categoryNow,
      repaysLoan: repaidBefore == null && ledger.loanRepaidBy(id) != null,
    ),
  );
}

/// Stops counting [transactionId] towards the occurrence, and remembers not to
/// link it there again. What linking it automatically also changed is put
/// back, unless the person has changed it since.
void unlinkPlanned(
  Ledger ledger, {
  required String planId,
  required DateTime dueOn,
  required String transactionId,
}) => ledger.atomically(() {
  final auto = ledger.plans.autoLinkOf(planId, dueOn, transactionId);
  ledger.plans.unsettle(
    planId: planId,
    dueOn: dueOn,
    transactionId: transactionId,
  );
  if (auto == null) return;
  if (auto.repaysLoan) ledger.unlinkLoanRepayment(transactionId);
  final before = auto.categoryBefore;
  if (before != null &&
      _categoryOf(ledger, transactionId, ledger.plans.plan(planId)) ==
          auto.categorySet) {
    try {
      ledger.changeCategory(transactionId: transactionId, categoryId: before);
    } on LedgerException {
      // The category it had is gone: it keeps this one.
    }
  }
});

/// An uncategorised transaction takes [plan]'s category; one the person
/// already categorised keeps theirs.
void adoptPlanCategory(
  Ledger ledger,
  PlannedPayment plan,
  String transactionId,
) {
  final category = plan.categoryId;
  if (category == null ||
      _categoryOf(ledger, transactionId, plan) !=
          uncategorizedCategoryId(plan.isIncome)) {
    return;
  }
  try {
    ledger.changeCategory(transactionId: transactionId, categoryId: category);
  } on LedgerException {
    // A kind that can't take a category stays as it is.
  }
}

String _categoryOf(Ledger ledger, String transactionId, PlannedPayment plan) =>
    ledger.activityItem(transactionId).categoryId ??
    uncategorizedCategoryId(plan.isIncome);
