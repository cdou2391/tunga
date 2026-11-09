/// Where a payment is in its life. This is the same for every way of paying.
enum PaymentStatus {
  initiationRequested('INITIATION_REQUESTED'),
  submitted('SUBMITTED'),
  awaitingConfirmation('AWAITING_CONFIRMATION'),
  userReportedCompleted('USER_REPORTED_COMPLETED'),
  confirmedByMessage('CONFIRMED_BY_MESSAGE'),
  completed('COMPLETED'),
  failed('FAILED'),
  cancelled('CANCELLED'),
  expired('EXPIRED'),
  reversed('REVERSED');

  const PaymentStatus(this.wire);

  final String wire;

  static PaymentStatus fromWire(String wire) =>
      values.firstWhere((value) => value.wire == wire);

  /// Whether this payment's money movement is in the ledger.
  bool get isPosted => switch (this) {
    userReportedCompleted || confirmedByMessage || completed => true,
    _ => false,
  };

  bool canMoveTo(PaymentStatus next) => _allowed[this]?.contains(next) ?? false;
}

/// Every allowed change. A later message or provider report can overrule a
/// failed or cancelled payment, because it is stronger evidence that the money
/// moved than the earlier result was that it didn't. The person can overrule
/// their own answer too, if they tapped the wrong one.
const Map<PaymentStatus, Set<PaymentStatus>> _allowed = {
  PaymentStatus.initiationRequested: {
    PaymentStatus.submitted,
    PaymentStatus.awaitingConfirmation,
    PaymentStatus.failed,
  },
  PaymentStatus.submitted: {
    PaymentStatus.awaitingConfirmation,
    PaymentStatus.userReportedCompleted,
    PaymentStatus.confirmedByMessage,
    PaymentStatus.completed,
    PaymentStatus.failed,
    PaymentStatus.cancelled,
    PaymentStatus.expired,
  },
  PaymentStatus.awaitingConfirmation: {
    PaymentStatus.initiationRequested,
    PaymentStatus.userReportedCompleted,
    PaymentStatus.confirmedByMessage,
    PaymentStatus.completed,
    PaymentStatus.failed,
    PaymentStatus.cancelled,
    PaymentStatus.expired,
  },
  PaymentStatus.userReportedCompleted: {
    PaymentStatus.confirmedByMessage,
    PaymentStatus.completed,
    PaymentStatus.reversed,
  },
  PaymentStatus.confirmedByMessage: {
    PaymentStatus.completed,
    PaymentStatus.reversed,
  },
  PaymentStatus.completed: {PaymentStatus.reversed},
  PaymentStatus.failed: {
    PaymentStatus.initiationRequested,
    PaymentStatus.userReportedCompleted,
    PaymentStatus.confirmedByMessage,
    PaymentStatus.completed,
  },
  PaymentStatus.cancelled: {
    PaymentStatus.userReportedCompleted,
    PaymentStatus.confirmedByMessage,
    PaymentStatus.completed,
  },
  PaymentStatus.expired: {
    PaymentStatus.confirmedByMessage,
    PaymentStatus.completed,
  },
};

/// What supports a status change.
enum StatusEvidence {
  system('SYSTEM'),
  user('USER'),
  message('MESSAGE'),
  provider('PROVIDER');

  const StatusEvidence(this.wire);

  final String wire;
}

enum PaymentErrorCode {
  invalidCategory,
  notFound,
  invalidAmount,
  sourceNotEligible,
  sameAccount,
  noEligibleRail,
  invalidChange,
  retryNeedsCheck,
}

class PaymentException implements Exception {
  const PaymentException(this.code, this.message);

  final PaymentErrorCode code;
  final String message;

  @override
  String toString() => 'PaymentException(${code.name}): $message';
}
