import '../ledger/ledger_types.dart';
import 'goal_types.dart';

/// Everything about goals, worked out together from one reading of the data,
/// so no screen asks again for each goal.
class GoalsSnapshot {
  const GoalsSnapshot({required this.goals, required this.funding});

  final List<GoalProgress> goals;

  /// By account: those that can back a goal, and any with money reserved.
  final Map<String, AccountFunding> funding;

  GoalProgress? of(String goalId) =>
      goals.where((progress) => progress.goal.id == goalId).firstOrNull;
}

/// The least and the most of [reserved] that an account can be backing for one
/// goal. With enough for everything, or one goal only, it's exact. Otherwise
/// the shortfall is the account's: no goal is picked to lose it.
MinorRange backedRange(AccountFunding funding, int reserved) {
  final usable = funding.usableMinor;
  final others = funding.reservedMinor - reserved;
  final least = usable - others;
  return MinorRange(
    least <= 0
        ? 0
        : least < reserved
        ? least
        : reserved,
    reserved < usable ? reserved : usable,
  );
}

/// Puts goals, what's reserved (by goal, then account), usages and accounts
/// together.
GoalsSnapshot worksOut({
  required List<Goal> goals,
  required Map<String, Map<String, int>> reserved,
  required List<GoalUsage> usages,
  required List<TrackedAccount> accounts,
}) {
  final totals = <String, int>{};
  for (final byAccount in reserved.values) {
    for (final MapEntry(key: account, value: minor) in byAccount.entries) {
      totals[account] = (totals[account] ?? 0) + minor;
    }
  }
  final funding = {
    for (final account in accounts)
      if (goalAccountIssue(account) == null || (totals[account.id] ?? 0) > 0)
        account.id: AccountFunding(
          account: account,
          reservedMinor: totals[account.id] ?? 0,
        ),
  };
  final usagesByGoal = <String, List<GoalUsage>>{};
  for (final usage in usages) {
    (usagesByGoal[usage.goalId] ??= []).add(usage);
  }
  return GoalsSnapshot(
    funding: funding,
    goals: [
      for (final goal in goals)
        GoalProgress(
          goal: goal,
          usages: usagesByGoal[goal.id] ?? const [],
          allocations: [
            for (final MapEntry(key: account, value: minor)
                in (reserved[goal.id] ?? const <String, int>{}).entries)
              if (minor > 0)
                GoalAllocation(
                  funding: funding[account]!,
                  reservedMinor: minor,
                  backed: backedRange(funding[account]!, minor),
                ),
          ],
        ),
    ],
  );
}
