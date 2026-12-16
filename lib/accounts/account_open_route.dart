import 'package:flutter/material.dart';

/// How long opening an account takes, and closing it.
const Duration accountOpenDuration = Duration(milliseconds: 300);
const Duration accountCloseDuration = Duration(milliseconds: 260);

/// With animations off, the screen only fades, briefly.
const Duration accountOpenStillDuration = Duration(milliseconds: 150);

/// The tag a balance shown for an account and the details' balance share.
Object accountBalanceTag(String accountId) => ('account-balance', accountId);

/// From a push until the details are on screen, where they take any second
/// tap themselves.
bool _isOpening = false;

/// Opens an account's details the one way every screen does. A second tap
/// before they show opens nothing more.
Future<T?> pushAccount<T>(BuildContext context, WidgetBuilder builder) {
  if (_isOpening) return Future<T?>.value();
  _isOpening = true;
  WidgetsBinding.instance.addPostFrameCallback((_) => _isOpening = false);
  return Navigator.of(context).push<T>(
    AccountOpenRoute(
      builder: builder,
      isStill: MediaQuery.disableAnimationsOf(context),
    ),
  );
}

/// Opens an account's details. The page fades in where it is, with the
/// screen behind staying still, so a balance carried over from it is what
/// moves. Back plays it in reverse, and system back works as on any screen.
class AccountOpenRoute<T> extends MaterialPageRoute<T> {
  AccountOpenRoute({required super.builder, required this.isStill});

  /// Animations are off: a brief fade, and nothing moves.
  final bool isStill;

  @override
  Duration get transitionDuration =>
      isStill ? accountOpenStillDuration : accountOpenDuration;

  @override
  Duration get reverseTransitionDuration =>
      isStill ? accountOpenStillDuration : accountCloseDuration;

  // The screen behind doesn't slide away, so a balance flies back to where
  // it left.
  @override
  bool canTransitionFrom(TransitionRoute<dynamic> previousRoute) => false;

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => FadeTransition(
    opacity: CurvedAnimation(
      parent: animation,
      curve: isStill ? Curves.linear : const Interval(0, 0.6),
      reverseCurve: isStill ? Curves.linear : const Interval(0.3, 1),
    ),
    // A second tap while it opens lands nowhere: not on what's fading in
    // under the finger, nor on the screen behind, to open it twice.
    child: AnimatedBuilder(
      animation: animation,
      builder: (context, child) => AbsorbPointer(
        absorbing: animation.status == AnimationStatus.forward,
        child: child,
      ),
      child: child,
    ),
  );
}

/// An account's balance where it's shown before its details open, such as a
/// card or a row, ready to fly into the details' header and back.
class AccountBalanceHero extends Hero {
  AccountBalanceHero({
    super.key,
    required String accountId,
    required this.figure,
    required super.child,
  }) : super(tag: accountBalanceTag(accountId), createRectTween: straight);

  /// The balance as it reads here, still: what flies, rather than [child],
  /// which may be counting up.
  final Widget figure;

  /// Balances fly in a straight line.
  static RectTween straight(Rect? begin, Rect? end) =>
      RectTween(begin: begin, end: end);
}

/// The details' balance, where the balance shown before flies to.
Widget accountBalanceTarget({
  required String accountId,
  required Widget child,
}) => Hero(
  tag: accountBalanceTag(accountId),
  createRectTween: AccountBalanceHero.straight,
  flightShuttleBuilder: _balanceFlight,
  child: child,
);

/// The balance on its way: the figure it was fading into the details' larger
/// one, each scaled to the space between, so the amount stays readable and
/// lands at its own size. Flutter uses the details' builder both ways.
Widget _balanceFlight(
  BuildContext flightContext,
  Animation<double> animation,
  HeroFlightDirection direction,
  BuildContext fromHeroContext,
  BuildContext toHeroContext,
) {
  final isPush = direction == HeroFlightDirection.push;
  final source = (isPush ? fromHeroContext : toHeroContext).widget;
  final details =
      ((isPush ? toHeroContext : fromHeroContext).widget as Hero).child;
  final card = source is AccountBalanceHero ? source.figure : source;
  return _flight(animation, card, details);
}

/// Both figures share the flying space; [animation] is 0 where it started
/// and 1 at the details, whichever way it goes.
Widget _flight(Animation<double> animation, Widget card, Widget details) {
  Widget fitted(Widget child) => FittedBox(
    fit: BoxFit.contain,
    alignment: Alignment.centerLeft,
    child: child,
  );
  return Material(
    type: MaterialType.transparency,
    child: AnimatedBuilder(
      animation: animation,
      builder: (context, _) {
        final t = animation.value;
        return Stack(
          fit: StackFit.expand,
          children: [
            Opacity(
              opacity: (1 - t / 0.6).clamp(0.0, 1.0),
              child: fitted(card),
            ),
            Opacity(
              opacity: ((t - 0.2) / 0.6).clamp(0.0, 1.0),
              child: fitted(details),
            ),
          ],
        );
      },
    ),
  );
}

/// The details' content below the header, rising a little into place as the
/// header settles, as one group. It goes first on the way back.
class AccountContentRise extends StatelessWidget {
  const AccountContentRise({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final animation = ModalRoute.of(context)?.animation;
    if (animation == null || MediaQuery.disableAnimationsOf(context)) {
      return child;
    }
    final rise = CurvedAnimation(
      parent: animation,
      // After most of the balance's flight, which crosses this content.
      curve: const Interval(0.5, 1, curve: Curves.easeOutCubic),
      reverseCurve: const Interval(0.5, 1, curve: Curves.easeInCubic),
    );
    return FadeTransition(
      opacity: rise,
      child: AnimatedBuilder(
        animation: rise,
        builder: (context, child) => Transform.translate(
          offset: Offset(0, 16 * (1 - rise.value)),
          child: child,
        ),
        child: child,
      ),
    );
  }
}
