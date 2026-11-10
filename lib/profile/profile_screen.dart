import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../beneficiaries/beneficiary_types.dart';
import '../fx/reporting_currency.dart';
import '../ledger/currency.dart';
import '../payments/provider_messages.dart';
import '../security/app_lock.dart';
import '../theme/app_theme.dart';
import '../theme/ranga_theme.dart';
import '../updates/app_updates_screen.dart';
import '../updates/app_update_scope.dart';
import '../updates/app_restart.dart';
import '../widgets/person_avatar.dart';
import 'about_screen.dart';
import 'user_profile.dart';

/// Who's using the app, and how the app behaves for them.
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({
    super.key,
    required this.appLock,
    required this.appTheme,
    this.messages = const AndroidProviderMessages(),
    this.profileStore = const SecureProfileStore(),
    this.readVersion = _installedVersion,
    this.reportingCurrency,
  });

  static Future<String> _installedVersion() async =>
      (await PackageInfo.fromPlatform()).version;

  final AppLock appLock;
  final AppTheme appTheme;
  final ProviderMessages messages;
  final ProfileStore profileStore;

  /// The currency totals are shown in, when it can be changed here.
  final ReportingCurrency? reportingCurrency;

  /// How the installed version is found. Tests can provide their own.
  final Future<String> Function() readVersion;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen>
    with WidgetsBindingObserver {
  bool _isChanging = false;
  bool _readsMessages = false;
  UserProfile? _profile;
  String? _version;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadMessageAccess();
    _loadProfile();
    _loadVersion();
  }

  Future<void> _loadVersion() async {
    try {
      final version = await widget.readVersion();
      if (mounted) setState(() => _version = version);
    } on Exception {
      // About stays available even when the version can't be read.
    }
  }

  Future<void> _loadProfile() async {
    UserProfile? profile;
    try {
      profile = await widget.profileStore.read();
    } on Exception {
      // It shows as not added yet, and saving it again puts it right.
    }
    if (mounted) setState(() => _profile = profile);
  }

  Future<void> _edit() async {
    final saved = await Navigator.of(context).push<UserProfile>(
      MaterialPageRoute(
        builder: (_) =>
            EditProfileScreen(store: widget.profileStore, profile: _profile),
      ),
    );
    if (saved != null && mounted) setState(() => _profile = saved);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// The choice is made in the phone's settings, so it's read on coming back.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _loadMessageAccess();
  }

  Future<void> _loadMessageAccess() async {
    bool isEnabled;
    try {
      isEnabled = await widget.messages.isEnabled();
    } on Exception {
      isEnabled = false;
    }
    if (mounted) setState(() => _readsMessages = isEnabled);
  }

  /// Android only lets the person change this in its own settings. Turning it
  /// on says first what it gives Ranga.
  /// Only changes what totals are shown in: no balance is converted.
  Future<void> _chooseReportingCurrency(ReportingCurrency reporting) async {
    final chosen = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final currency in supportedCurrencies)
              ListTile(
                title: Text(currency.code),
                subtitle: Text(currency.name),
                trailing: currency.code == reporting.code
                    ? Icon(Icons.check, color: RangaColors.primary)
                    : null,
                onTap: () => Navigator.of(context).pop(currency.code),
              ),
            Padding(
              padding: const EdgeInsets.all(RangaSpacing.screen),
              child: Text(
                'Rates by ExchangeRate-API',
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: RangaColors.secondaryText),
              ),
            ),
          ],
        ),
      ),
    );
    if (chosen != null) await reporting.set(chosen);
  }

  Future<void> _chooseAccent() async {
    final chosen = await showModalBottomSheet<AppAccent>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.all(RangaSpacing.screen),
              child: Text(
                'Accent colour',
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            for (final accent in AppAccent.values)
              ListTile(
                leading: CircleAvatar(
                  radius: 12,
                  backgroundColor: paletteFor(
                    isDark: widget.appTheme.isDark,
                    accent: accent,
                  ).primary,
                ),
                title: Text(accent.label),
                selected: accent == widget.appTheme.accent,
                trailing: accent == widget.appTheme.accent
                    ? Icon(Icons.check, color: RangaColors.primary)
                    : null,
                onTap: () => Navigator.of(context).pop(accent),
              ),
            const SizedBox(height: RangaSpacing.base),
          ],
        ),
      ),
    );
    if (chosen != null) await widget.appTheme.setAccent(chosen);
  }

  Future<void> _changeMessageAccess(bool enable) async {
    if (enable) {
      final agreed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Read MTN and BK messages?'),
          content: const Text(
            'ranga will read MTN\'s and BK\'s transaction messages, plus MoMo '
            'service notices, from your notifications. This helps confirm '
            'payments, update balances and show service announcements. Other '
            'notifications are ignored, and nothing leaves your phone.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Not now'),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Continue'),
            ),
          ],
        ),
      );
      if (agreed != true) return;
    }
    try {
      await widget.messages.openSettings();
    } on Exception {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Couldn\'t open your phone\'s settings.')),
      );
    }
  }

  Future<void> _change(bool enabled) async {
    if (_isChanging) return;
    setState(() => _isChanging = true);
    final messenger = ScaffoldMessenger.of(context);
    final result = await widget.appLock.setEnabled(enabled);
    final message = switch (result) {
      AppLockChange.noFingerprint =>
        'Add a fingerprint in your phone\'s settings first.',
      AppLockChange.notSaved => 'Couldn\'t save that. Try again.',
      AppLockChange.changed || AppLockChange.refused => null,
    };
    if (message != null) {
      messenger.showSnackBar(SnackBar(content: Text(message)));
    }
    if (mounted) setState(() => _isChanging = false);
  }

  void _showAbout() => Navigator.of(context).push<void>(
    MaterialPageRoute(builder: (_) => AboutScreen(version: _version)),
  );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          'Profile',
          style: Theme.of(context).textTheme.titleLarge
              ?.copyWith(fontWeight: FontWeight.w700),
        ),
      ),
      body: SafeArea(
        child: ListTileTheme(
          data: ListTileTheme.of(context).copyWith(
            titleTextStyle: Theme.of(context).textTheme.bodyMedium
                ?.copyWith(fontWeight: FontWeight.w500),
            minLeadingWidth: 32,
            horizontalTitleGap: 12,
          ),
          child: ListView(
            padding: const EdgeInsets.all(RangaSpacing.screen),
            children: [
              _ProfileCard(profile: _profile, onEdit: _edit),
              const SizedBox(height: RangaSpacing.screen),
              ListenableBuilder(
                listenable: Listenable.merge([
                  widget.appLock,
                  widget.appTheme,
                  ?widget.reportingCurrency,
                ]),
                builder: (context, _) => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const _SectionLabel('SECURITY'),
                    Card(
                      clipBehavior: Clip.antiAlias,
                      child: SwitchListTile(
                        minTileHeight: 56,
                        secondary: Icon(
                          Icons.fingerprint,
                          size: 28,
                          color: RangaColors.primary,
                        ),
                        title: const Text('Fingerprint'),
                        subtitle: Text(
                          'Unlock with your fingerprint',
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: RangaColors.secondaryText),
                        ),
                        value: widget.appLock.isEnabled,
                        onChanged: _isChanging ? null : _change,
                      ),
                    ),
                    const SizedBox(height: RangaSpacing.screen),
                    const _SectionLabel('APP PREFERENCES'),
                    Card(
                      clipBehavior: Clip.antiAlias,
                      child: Column(
                        children: [
                          SwitchListTile(
                            minTileHeight: 56,
                            secondary: Icon(
                              Icons.dark_mode_outlined,
                              size: 28,
                              color: RangaColors.primary,
                            ),
                            title: const Text('Dark mode'),
                            subtitle: Text(
                              'Use a dark theme',
                              style: Theme.of(context).textTheme.bodySmall
                                  ?.copyWith(color: RangaColors.secondaryText),
                            ),
                            value: widget.appTheme.isDark,
                            onChanged: widget.appTheme.setDark,
                          ),
                          const Divider(indent: 56, endIndent: 16),
                          ListTile(
                            minTileHeight: 56,
                            leading: Icon(
                              Icons.palette_outlined,
                              size: 28,
                              color: RangaColors.primary,
                            ),
                            title: const Text('Accent colour'),
                            subtitle: Text(
                              widget.appTheme.accent.label,
                              style: Theme.of(context).textTheme.bodySmall
                                  ?.copyWith(color: RangaColors.secondaryText),
                            ),
                            trailing: Icon(
                              Icons.chevron_right,
                              color: RangaColors.secondaryText,
                            ),
                            onTap: _chooseAccent,
                          ),
                          const Divider(indent: 56, endIndent: 16),
                          SwitchListTile(
                            minTileHeight: 56,
                            secondary: Icon(
                              Icons.sms_outlined,
                              size: 28,
                              color: RangaColors.primary,
                            ),
                            title: const Text('Read MTN and BK messages'),
                            subtitle: Text(
                              'Transactions and service notices',
                              style: Theme.of(context).textTheme.bodySmall
                                  ?.copyWith(color: RangaColors.secondaryText),
                            ),
                            value: _readsMessages,
                            onChanged: _changeMessageAccess,
                          ),
                          if (widget.reportingCurrency
                              case final reporting?) ...[
                            const Divider(indent: 56, endIndent: 16),
                            ListTile(
                              minTileHeight: 56,
                              leading: Icon(
                                Icons.currency_exchange,
                                size: 28,
                                color: RangaColors.primary,
                              ),
                              title: const Text('Totals in'),
                              subtitle: Text(
                                'Currency for net worth and totals',
                                style: Theme.of(context).textTheme.bodySmall
                                    ?.copyWith(
                                      color: RangaColors.secondaryText,
                                    ),
                              ),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    reporting.code,
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleSmall,
                                  ),
                                  const SizedBox(width: RangaSpacing.base),
                                  Icon(
                                    Icons.chevron_right,
                                    color: RangaColors.secondaryText,
                                  ),
                                ],
                              ),
                              onTap: () => _chooseReportingCurrency(reporting),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: RangaSpacing.screen),
              const _SectionLabel('ABOUT'),
              Card(
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: [
                    ListTile(
                      minTileHeight: 56,
                      leading: Icon(
                        Icons.info_outline,
                        size: 28,
                        color: RangaColors.primary,
                      ),
                      title: const Text('About Ranga'),
                      subtitle: _version == null
                          ? null
                          : Text(
                              'Version $_version',
                              style: Theme.of(context).textTheme.bodySmall
                                  ?.copyWith(color: RangaColors.secondaryText),
                            ),
                      trailing: Icon(
                        Icons.chevron_right,
                        color: RangaColors.secondaryText,
                      ),
                      onTap: _showAbout,
                    ),
                    const Divider(indent: 56, endIndent: 16),
                    ListTile(
                      minTileHeight: 56,
                      leading: Icon(
                        Icons.system_update_alt,
                        size: 28,
                        color: RangaColors.primary,
                      ),
                      title: const Text('Check for updates'),
                      subtitle: Text(
                        'Get the latest improvements',
                        style: Theme.of(context).textTheme.bodySmall
                            ?.copyWith(color: RangaColors.secondaryText),
                      ),
                      trailing: Icon(
                        Icons.chevron_right,
                        color: RangaColors.secondaryText,
                      ),
                      onTap: () => Navigator.of(context).push<void>(
                        MaterialPageRoute(
                          builder: (_) {
                            final scope = AppUpdateScope.maybeOf(context);
                            return AppUpdatesScreen(
                              updates: scope?.updates,
                              restarter:
                                  scope?.restarter ??
                                  const AndroidAppRestarter(),
                            );
                          },
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.label);

  final String label;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(
      left: RangaSpacing.base,
      bottom: RangaSpacing.base,
    ),
    child: Text(
      label,
      semanticsLabel: label,
      style: Theme.of(context).textTheme.bodySmall?.copyWith(
        color: RangaColors.secondaryText,
        fontWeight: FontWeight.w600,
      ),
    ),
  );
}

class _ProfileCard extends StatelessWidget {
  const _ProfileCard({required this.profile, required this.onEdit});

  final UserProfile? profile;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final saved = profile;
    return Card(
      color: Color.alphaBlend(
        RangaColors.primary.withValues(alpha: 0.08),
        RangaColors.surface,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(RangaSpacing.cardRadius),
        side: BorderSide(color: RangaColors.primary.withValues(alpha: 0.2)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onEdit,
        child: Padding(
          padding: const EdgeInsets.all(RangaSpacing.screen),
          child: Row(
            children: [
              if (saved == null)
                CircleAvatar(
                  radius: 28,
                  backgroundColor: RangaColors.iconTint,
                  child: Icon(Icons.person_outline, color: RangaColors.primary),
                )
              else
                PersonAvatar(name: saved.name, radius: 28),
              const SizedBox(width: RangaSpacing.screen),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      saved?.name ?? 'Add your name',
                      style: text.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (saved != null) ...[
                      const SizedBox(height: RangaSpacing.fine),
                      Text(
                        formatDestination(saved.phone),
                        style: text.bodyMedium?.copyWith(
                          color: RangaColors.secondaryText,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              IconButton(
                onPressed: onEdit,
                tooltip: 'Edit profile',
                color: RangaColors.primary,
                icon: const Icon(Icons.edit_outlined),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Changes the name and number, and returns what was saved.
class EditProfileScreen extends StatefulWidget {
  const EditProfileScreen({super.key, required this.store, this.profile});

  final ProfileStore store;
  final UserProfile? profile;

  @override
  State<EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends State<EditProfileScreen> {
  final _formKey = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.profile?.name);
  late final _phone = TextEditingController(
    // As it's normally typed, rather than as it's stored.
    text: widget.profile == null
        ? null
        : '0${widget.profile!.phone.substring(3)}',
  );
  bool _isSaving = false;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_isSaving || !_formKey.currentState!.validate()) return;
    setState(() => _isSaving = true);
    final profile = UserProfile(
      name: _name.text.trim(),
      phone: normalizeRwandaPhone(_phone.text.trim())!,
    );
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await widget.store.save(profile);
      navigator.pop(profile);
    } on Exception {
      messenger.showSnackBar(
        const SnackBar(content: Text('Couldn\'t save that. Try again.')),
      );
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.profile == null ? 'Add your details' : 'Edit profile',
          style: Theme.of(context).textTheme.titleLarge
              ?.copyWith(fontWeight: FontWeight.w700),
        ),
      ),
      body: SafeArea(
        child: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.all(RangaSpacing.screen),
            children: [
              TextFormField(
                controller: _name,
                textCapitalization: TextCapitalization.words,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(labelText: 'Your name'),
                validator: (value) =>
                    (value ?? '').trim().isEmpty ? 'Enter your name.' : null,
              ),
              const SizedBox(height: RangaSpacing.screen),
              TextFormField(
                controller: _phone,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(labelText: 'Phone number'),
                validator: (value) =>
                    normalizeRwandaPhone((value ?? '').trim()) == null
                    ? 'Enter a Rwandan mobile number, such as 0788 123 456.'
                    : null,
              ),
              const SizedBox(height: RangaSpacing.screen),
              FilledButton(
                onPressed: _isSaving ? null : _save,
                child: const Text('Save'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
