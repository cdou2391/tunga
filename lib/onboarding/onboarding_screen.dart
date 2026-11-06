import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../accounts/account_labels.dart';
import '../beneficiaries/beneficiary_types.dart';
import '../ledger/currency.dart';
import '../ledger/ledger.dart';
import '../ledger/ledger_types.dart';
import '../profile/user_profile.dart';
import '../security/app_lock.dart';
import '../theme/ranga_theme.dart';
import '../widgets/ranga_wordmark.dart';
import '../widgets/provider_logo.dart';

/// Remembers that first-time setup is finished.
abstract class OnboardingStore {
  Future<bool> isDone();

  Future<void> markDone();
}

class SecureOnboardingStore implements OnboardingStore {
  const SecureOnboardingStore({this._storage = const FlutterSecureStorage()});

  static const String _key = 'ranga_onboarding_done_v1';

  final FlutterSecureStorage _storage;

  @override
  Future<bool> isDone() async => await _storage.read(key: _key) == 'yes';

  @override
  Future<void> markDone() => _storage.write(key: _key, value: 'yes');
}

/// Shows first-time setup, then [child]. Someone who already has accounts has
/// used the app before, so they go straight to [child].
class OnboardingGate extends StatefulWidget {
  const OnboardingGate({
    super.key,
    required this.ledger,
    required this.appLock,
    required this.store,
    this.profileStore = const SecureProfileStore(),
    required this.child,
  });

  final Ledger ledger;
  final AppLock appLock;
  final OnboardingStore store;
  final ProfileStore profileStore;
  final Widget child;

  @override
  State<OnboardingGate> createState() => _OnboardingGateState();
}

class _OnboardingGateState extends State<OnboardingGate> {
  bool? _isDone;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    var isDone = true;
    try {
      isDone = await widget.store.isDone();
    } on Exception {
      // Setup is only a help, so a storage problem shouldn't stand in the way.
    }
    if (!mounted) return;
    setState(() => _isDone = isDone || widget.ledger.accounts().isNotEmpty);
  }

  Future<void> _finish() async {
    setState(() => _isDone = true);
    try {
      await widget.store.markDone();
    } on Exception {
      // Having an account skips setup next time. Without one, it just shows
      // again, which does no harm.
    }
  }

  @override
  Widget build(BuildContext context) {
    return switch (_isDone) {
      null => const Scaffold(body: SizedBox.shrink()),
      true => widget.child,
      false => OnboardingScreen(
        ledger: widget.ledger,
        appLock: widget.appLock,
        profileStore: widget.profileStore,
        onFinished: _finish,
      ),
    };
  }
}

/// First-time setup: a welcome, then add a MoMo account, then turn on the
/// fingerprint. Either step can be skipped, and both can be done later.
class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({
    super.key,
    required this.ledger,
    required this.appLock,
    required this.onFinished,
    this.profileStore = const SecureProfileStore(),
  });

  final Ledger ledger;
  final AppLock appLock;
  final VoidCallback onFinished;
  final ProfileStore profileStore;

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  bool _isWelcomed = false;
  bool _isOnFingerprint = false;

  @override
  Widget build(BuildContext context) {
    if (!_isWelcomed) {
      return _WelcomeScreen(
        onGetStarted: () => setState(() => _isWelcomed = true),
        onAlreadyUse: widget.onFinished,
      );
    }
    return _isOnFingerprint
        ? _FingerprintStep(
            appLock: widget.appLock,
            onFinished: widget.onFinished,
          )
        : _AccountStep(
            ledger: widget.ledger,
            profileStore: widget.profileStore,
            onFinished: () => setState(() => _isOnFingerprint = true),
          );
  }
}

class _WelcomeScreen extends StatelessWidget {
  const _WelcomeScreen({
    required this.onGetStarted,
    required this.onAlreadyUse,
  });

  final VoidCallback onGetStarted;
  final VoidCallback onAlreadyUse;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(RangaSpacing.screen),
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: RangaWordmark(height: 30),
            ),
            const SizedBox(height: RangaSpacing.base),
            Image.asset(
              'assets/images/welcome.png',
              height: 190,
              excludeFromSemantics: true,
            ),
            const SizedBox(height: RangaSpacing.base),
            Text(
              'Move money. Stay in control.',
              style: text.headlineMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: RangaSpacing.base),
            Text(
              'Send payments, track accounts, and keep your finances in one '
              'place.',
              style: text.bodyMedium?.copyWith(
                color: RangaColors.secondaryText,
              ),
            ),
            const SizedBox(height: RangaSpacing.screen),
            const _WelcomeRow(
              icon: Icons.send_outlined,
              label: 'Quick payments',
            ),
            const _WelcomeRow(
              icon: Icons.account_balance_wallet_outlined,
              label: 'Track accounts',
            ),
            const _WelcomeRow(
              icon: Icons.schedule,
              label: 'Clear activity history',
            ),
            const SizedBox(height: RangaSpacing.base),
            FilledButton(
              onPressed: onGetStarted,
              child: const Text('Get started'),
            ),
            const SizedBox(height: RangaSpacing.base),
            OutlinedButton(
              onPressed: onAlreadyUse,
              style: OutlinedButton.styleFrom(
                foregroundColor: RangaColors.primary,
                side: BorderSide(color: RangaColors.primary),
              ),
              child: const Text('I already use Ranga'),
            ),
          ],
        ),
      ),
    );
  }
}

class _WelcomeRow extends StatelessWidget {
  const _WelcomeRow({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: RangaSpacing.base),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(RangaSpacing.base + 2),
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: RangaColors.iconTint,
                  borderRadius: BorderRadius.circular(RangaSpacing.base + 2),
                ),
                child: Icon(icon, size: 20, color: RangaColors.primary),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  label,
                  style: Theme.of(context).textTheme.titleSmall
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AccountStep extends StatefulWidget {
  const _AccountStep({
    required this.ledger,
    required this.profileStore,
    required this.onFinished,
  });

  final Ledger ledger;
  final ProfileStore profileStore;
  final VoidCallback onFinished;

  @override
  State<_AccountStep> createState() => _AccountStepState();
}

class _AccountStepState extends State<_AccountStep> {
  static const String _currency = 'RWF';

  final _formKey = GlobalKey<FormState>();
  final _ownerName = TextEditingController();
  final _phone = TextEditingController();
  final _name = TextEditingController(text: 'MoMo');
  final _balance = TextEditingController();
  bool _saving = false;

  @override
  void dispose() {
    _ownerName.dispose();
    _phone.dispose();
    _name.dispose();
    _balance.dispose();
    super.dispose();
  }

  void _add() {
    if (_saving || !_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    final phone = normalizeRwandaPhone(_phone.text.trim())!;
    try {
      widget.ledger.createAccount(
        name: _name.text,
        type: TrackedAccountType.mobileWallet,
        currency: _currency,
        institution: supportedPaymentProvider,
        fundingProvider: supportedPaymentProvider,
        maskedIdentifier: phone.substring(phone.length - 4),
        openingBalanceMinor: parseAmount(_balance.text, _currency)!,
      );
      _saveProfile(phone);
      widget.onFinished();
    } on LedgerException catch (error) {
      setState(() => _saving = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.message)));
    }
  }

  /// The account is what matters here. The name can be added again in Profile,
  /// so a failure to save it doesn't stand in the way.
  Future<void> _saveProfile(String phone) async {
    try {
      await widget.profileStore.save(
        UserProfile(name: _ownerName.text.trim(), phone: phone),
      );
    } on Exception {
      // See above.
    }
  }

  @override
  Widget build(BuildContext context) {
    const gap = SizedBox(height: RangaSpacing.screen);
    return _StepPage(
      step: 1,
      image: const ProviderLogo(provider: supportedPaymentProvider, size: 64),
      title: 'Add your MoMo account',
      message: 'You need it to pay from Ranga.',
      form: Form(
        key: _formKey,
        child: Column(
          children: [
            TextFormField(
              controller: _ownerName,
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(labelText: 'Your name'),
              validator: (value) =>
                  (value ?? '').trim().isEmpty ? 'Enter your name.' : null,
            ),
            gap,
            TextFormField(
              controller: _phone,
              keyboardType: TextInputType.phone,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(labelText: 'MoMo number'),
              validator: (value) {
                final phone = normalizeRwandaPhone((value ?? '').trim());
                return phone != null &&
                        providerForPhone(phone) == supportedPaymentProvider
                    ? null
                    : 'Enter your MTN number, such as 0788 123 456.';
              },
            ),
            gap,
            TextFormField(
              controller: _name,
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(labelText: 'Account name'),
              validator: (value) => value == null || value.trim().isEmpty
                  ? 'Enter a name for this account.'
                  : null,
            ),
            gap,
            TextFormField(
              controller: _balance,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: 'Balance',
                prefixText: '$_currency ',
              ),
              validator: (value) => parseAmount(value ?? '', _currency) == null
                  ? 'Enter what this account holds today, or 0 if it\'s empty.'
                  : null,
            ),
          ],
        ),
      ),
      actionLabel: 'Add account',
      onAction: _saving ? null : _add,
      onSkip: widget.onFinished,
    );
  }
}

class _FingerprintStep extends StatefulWidget {
  const _FingerprintStep({required this.appLock, required this.onFinished});

  final AppLock appLock;
  final VoidCallback onFinished;

  @override
  State<_FingerprintStep> createState() => _FingerprintStepState();
}

class _FingerprintStepState extends State<_FingerprintStep> {
  bool _isAsking = false;

  Future<void> _turnOn() async {
    if (_isAsking) return;
    setState(() => _isAsking = true);
    final messenger = ScaffoldMessenger.of(context);
    final result = await widget.appLock.setEnabled(true);
    if (!mounted) return;
    setState(() => _isAsking = false);
    switch (result) {
      case AppLockChange.changed:
        widget.onFinished();
      case AppLockChange.noFingerprint:
        messenger.showSnackBar(
          const SnackBar(
            content: Text('Add a fingerprint in your phone\'s settings first.'),
          ),
        );
      case AppLockChange.notSaved:
        messenger.showSnackBar(
          const SnackBar(content: Text('Couldn\'t save that. Try again.')),
        );
      case AppLockChange.refused:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    return _StepPage(
      step: 2,
      image: Icon(Icons.fingerprint, size: 64, color: RangaColors.primary),
      title: 'Secure Ranga',
      message: 'Use your fingerprint to open the app.',
      actionLabel: 'Turn on fingerprint',
      onAction: _isAsking ? null : _turnOn,
      onSkip: widget.onFinished,
    );
  }
}

class _StepPage extends StatelessWidget {
  const _StepPage({
    required this.step,
    required this.image,
    required this.title,
    required this.message,
    required this.actionLabel,
    required this.onAction,
    required this.onSkip,
    this.form,
  });

  final int step;
  final Widget image;
  final String title;
  final String message;
  final Widget? form;
  final String actionLabel;
  final VoidCallback? onAction;
  final VoidCallback onSkip;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    const gap = SizedBox(height: RangaSpacing.screen);
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(RangaSpacing.screen),
          children: [
            Text(
              'Step $step of 2',
              textAlign: TextAlign.center,
              style: text.labelLarge?.copyWith(
                color: RangaColors.secondaryText,
              ),
            ),
            const SizedBox(height: RangaSpacing.screen * 2),
            Center(child: image),
            gap,
            Text(
              title,
              textAlign: TextAlign.center,
              style: text.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: RangaSpacing.base),
            Text(
              message,
              textAlign: TextAlign.center,
              style: text.bodyMedium?.copyWith(
                color: RangaColors.secondaryText,
              ),
            ),
            const SizedBox(height: RangaSpacing.screen * 2),
            ?form,
            if (form != null) gap,
            FilledButton(onPressed: onAction, child: Text(actionLabel)),
            const SizedBox(height: RangaSpacing.base),
            TextButton(onPressed: onSkip, child: const Text('Skip for now')),
          ],
        ),
      ),
    );
  }
}
