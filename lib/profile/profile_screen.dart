import 'package:flutter/material.dart';

import '../accounts/accounts_screen.dart' show TungaBackButton;
import '../app/home_screen.dart' show BalancePrivacyStore;
import '../beneficiaries/beneficiary_types.dart';
import '../fx/reporting_currency.dart';
import '../insights/month_bounds.dart';
import '../insights/month_start_setting.dart';
import '../ledger/currency.dart';
import '../notifications/phone_notices.dart';
import '../payments/provider_messages.dart';
import '../payments/sms_history.dart';
import '../places/merchant_places.dart';
import '../places/place_reader.dart';
import '../planned/phone_reminders.dart';
import '../planned/planned_book.dart';
import '../security/app_lock.dart';
import '../theme/app_theme.dart';
import '../theme/tunga_theme.dart';
import 'message_settings_screen.dart';
import 'user_profile.dart';

/// Settings: who's using the app, and how the app behaves for them.
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({
    super.key,
    required this.appLock,
    required this.appTheme,
    this.messages = const AndroidProviderMessages(),
    this.profileStore = const SecureProfileStore(),
    this.reportingCurrency,
    this.monthStart,
    this.plans,
    this.places,
    this.placeReader,
    this.privacyStore,
    this.phoneNotices = const AndroidPhoneNotices(),
    this.phoneReminders = const AndroidPhoneReminders(),
  });

  final AppLock appLock;
  final AppTheme appTheme;
  final ProviderMessages messages;
  final ProfileStore profileStore;

  /// The currency totals are shown in, when it can be changed here.
  final ReportingCurrency? reportingCurrency;

  /// The day months start on, when it can be changed here.
  final MonthStartSetting? monthStart;

  /// Planned payments, when linking them can be changed here.
  final PlannedBook? plans;

  /// Merchant places and how they're read, when they can be changed here.
  final MerchantPlaces? places;
  final PlaceReader? placeReader;

  /// Whether balances are hidden, as chosen on Home, when it can be changed
  /// here.
  final BalancePrivacyStore? privacyStore;

  /// Phone notifications for accounts found and MoMo notices.
  final PhoneNotices phoneNotices;

  /// Asks for permission to notify.
  final PhoneReminders phoneReminders;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  bool _isChanging = false;
  UserProfile? _profile;

  @override
  void initState() {
    super.initState();
    _loadProfile();
    _loadBalancesHidden();
    _loadNotify();
  }

  bool _balancesHidden = false;

  Future<void> _loadBalancesHidden() async {
    final store = widget.privacyStore;
    if (store == null) return;
    try {
      final hidden = await store.isHidden();
      if (mounted) setState(() => _balancesHidden = hidden);
    } on Exception {
      // Shown as off, as Home shows balances when it can't read the choice.
    }
  }

  Future<void> _setBalancesHidden(bool hidden) async {
    setState(() => _balancesHidden = hidden);
    try {
      await widget.privacyStore!.setHidden(hidden);
    } on Exception {
      if (!mounted) return;
      setState(() => _balancesHidden = !hidden);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Couldn\'t save that. Try again.')),
      );
    }
  }

  bool _notify = false;

  Future<void> _loadNotify() async {
    try {
      final notify = await widget.phoneNotices.isEnabled();
      if (mounted) setState(() => _notify = notify);
    } on Exception {
      // Shown as off.
    }
  }

  /// Turning them on asks for permission to notify, where Android asks.
  Future<void> _setNotify(bool notify) async {
    setState(() => _notify = notify);
    try {
      if (notify &&
          await widget.phoneReminders.requestAccess() !=
              NotificationAccess.granted) {
        if (!mounted) return;
        setState(() => _notify = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('Notifications are off for tunga'),
            action: SnackBarAction(
              label: 'Settings',
              onPressed: widget.phoneReminders.openSettings,
            ),
          ),
        );
        return;
      }
      await widget.phoneNotices.setEnabled(notify);
    } on Exception {
      if (!mounted) return;
      setState(() => _notify = !notify);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Couldn\'t save that. Try again.')),
      );
    }
  }

  void _openMessages() => Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => MessageSettingsScreen(messages: widget.messages),
    ),
  );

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
                    ? Icon(Icons.check, color: TungaColors.primary)
                    : null,
                onTap: () => Navigator.of(context).pop(currency.code),
              ),
            Padding(
              padding: const EdgeInsets.all(TungaSpacing.screen),
              child: Text(
                'Rates by ExchangeRate-API',
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: TungaColors.secondaryText),
              ),
            ),
          ],
        ),
      ),
    );
    if (chosen != null) await reporting.set(chosen);
  }

  late bool _linksPlanned = widget.plans?.linksAutomatically ?? false;

  void _setLinksPlanned(bool on) {
    widget.plans!.setLinksAutomatically(on);
    setState(() => _linksPlanned = on);
  }

  /// Only changes how money is grouped into months.
  Future<void> _chooseMonthStart(MonthStartSetting setting) async {
    final chosen = await showModalBottomSheet<MonthStart>(
      context: context,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final (start, detail) in [
              (MonthStart.first, 'Calendar months'),
              (MonthStart.payday, 'Payday: 25 Oct – 24 Nov'),
            ])
              ListTile(
                title: Text('The ${start.label}'),
                subtitle: Text(detail),
                trailing: start == setting.start
                    ? Icon(Icons.check, color: TungaColors.primary)
                    : null,
                onTap: () => Navigator.of(context).pop(start),
              ),
          ],
        ),
      ),
    );
    if (chosen != null) await setting.set(chosen);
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
              padding: const EdgeInsets.all(TungaSpacing.screen),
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
                    ? Icon(Icons.check, color: TungaColors.primary)
                    : null,
                onTap: () => Navigator.of(context).pop(accent),
              ),
            const SizedBox(height: TungaSpacing.base),
          ],
        ),
      ),
    );
    if (chosen != null) await widget.appTheme.setAccent(chosen);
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

  @override
  Widget build(BuildContext context) {
    final secondary = Theme.of(context).textTheme.bodySmall
        ?.copyWith(color: TungaColors.secondaryText);
    Widget detail(String text) => Text(text, style: secondary);
    final chevron = Icon(Icons.chevron_right, color: TungaColors.tertiaryText);
    Widget value(String text) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(text, style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(width: TungaSpacing.base),
        chevron,
      ],
    );
    final divider = Divider(color: TungaColors.border);
    const gap = SizedBox(height: TungaSpacing.screen + 4);
    final history = SmsHistoryScope.maybeOf(context);

    return Scaffold(
      appBar: AppBar(
        leadingWidth: TungaSpacing.gutter - 2 + TungaSpacing.touchTarget,
        leading: const Padding(
          padding: EdgeInsets.only(left: TungaSpacing.gutter - 2),
          child: TungaBackButton(),
        ),
        titleSpacing: 12,
        title: Text('Settings', style: TungaText.screenTitle),
      ),
      body: SafeArea(
        child: ListTileTheme(
          data: ListTileTheme.of(context).copyWith(
            titleTextStyle: TungaText.body.copyWith(fontSize: 16),
            subtitleTextStyle: TungaText.bodySmall,
            contentPadding: EdgeInsets.zero,
            minTileHeight: 56,
            minLeadingWidth: 40,
            horizontalTitleGap: 14,
          ),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(
              TungaSpacing.gutter,
              TungaSpacing.base,
              TungaSpacing.gutter,
              TungaSpacing.screen,
            ),
            children: [
              ProfileCard(profile: _profile, onTap: _edit),
              gap,
              ListenableBuilder(
                listenable: Listenable.merge([
                  widget.appLock,
                  widget.appTheme,
                  ?widget.reportingCurrency,
                  ?widget.monthStart,
                ]),
                builder: (context, _) => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const _SectionLabel('SECURITY & PRIVACY'),
                    SwitchListTile(
                      secondary: _IconTile(Icons.fingerprint),
                      title: const Text('Fingerprint lock'),
                      subtitle: detail('Unlock tunga with your fingerprint'),
                      value: widget.appLock.isEnabled,
                      onChanged: _isChanging ? null : _change,
                    ),
                    if (widget.privacyStore != null) ...[
                      divider,
                      SwitchListTile(
                        secondary: _IconTile(Icons.visibility_off_outlined),
                        title: const Text('Hide balances'),
                        subtitle: detail('Until you tap the eye on Home'),
                        value: _balancesHidden,
                        onChanged: _setBalancesHidden,
                      ),
                    ],
                    gap,
                    const _SectionLabel('APPEARANCE'),
                    SwitchListTile(
                      secondary: _IconTile(Icons.dark_mode_outlined),
                      title: const Text('Dark mode'),
                      subtitle: detail('Use a dark theme'),
                      value: widget.appTheme.isDark,
                      onChanged: widget.appTheme.setDark,
                    ),
                    divider,
                    ListTile(
                      leading: _IconTile(Icons.palette_outlined),
                      title: const Text('Accent colour'),
                      subtitle: detail(widget.appTheme.accent.label),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 16,
                            height: 16,
                            decoration: BoxDecoration(
                              color: TungaColors.primary,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: TungaSpacing.base + 4),
                          chevron,
                        ],
                      ),
                      onTap: _chooseAccent,
                    ),
                    if (widget.reportingCurrency != null ||
                        widget.monthStart != null ||
                        widget.plans != null) ...[
                      gap,
                      const _SectionLabel('MONEY'),
                      for (final (index, row) in [
                        if (widget.reportingCurrency case final reporting?)
                          ListTile(
                            leading: _IconTile(Icons.currency_exchange),
                            title: const Text('Totals in'),
                            subtitle: detail(
                              'Currency for net worth and totals',
                            ),
                            trailing: value(reporting.code),
                            onTap: () => _chooseReportingCurrency(reporting),
                          ),
                        if (widget.monthStart case final setting?)
                          ListTile(
                            leading: _IconTile(Icons.event_outlined),
                            title: const Text('Month starts on'),
                            subtitle: detail('For budgets and insights'),
                            trailing: value(setting.start.label),
                            onTap: () => _chooseMonthStart(setting),
                          ),
                        if (widget.plans != null)
                          SwitchListTile(
                            secondary: _IconTile(Icons.link),
                            title: const Text('Link planned payments'),
                            subtitle: detail('When a text matches exactly'),
                            value: _linksPlanned,
                            onChanged: _setLinksPlanned,
                          ),
                      ].indexed) ...[if (index > 0) divider, row],
                    ],
                  ],
                ),
              ),
              gap,
              const _SectionLabel('TEXTS & NOTIFICATIONS'),
              ListTile(
                leading: _IconTile(Icons.sms_outlined),
                title: const Text('Read messages'),
                subtitle: detail('MTN MoMo and Bank of Kigali'),
                trailing: chevron,
                onTap: _openMessages,
              ),
              if (history != null && history.isAvailable) ...[
                divider,
                _PastTextsRow(
                  history: history,
                  messages: widget.messages,
                  onNeedsAccess: _openMessages,
                ),
              ],
              divider,
              SwitchListTile(
                secondary: _IconTile(Icons.notifications_none),
                title: const Text('Phone notifications'),
                subtitle: detail('New accounts found and MoMo notices'),
                value: _notify,
                onChanged: _setNotify,
              ),
              if ((widget.places, widget.placeReader) case (
                final places?,
                final reader?,
              )) ...[
                gap,
                const _SectionLabel('LOCATION'),
                _PlacesSettings(places: places, reader: reader),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Records the last six months of texts, and says how the last import went.
///
/// Without SMS access it opens Read messages, where access is allowed.
class _PastTextsRow extends StatelessWidget {
  const _PastTextsRow({
    required this.history,
    required this.messages,
    required this.onNeedsAccess,
  });

  final SmsHistoryController history;
  final ProviderMessages messages;
  final VoidCallback onNeedsAccess;

  Future<void> _import() async {
    final source = messages;
    var allowed = false;
    try {
      allowed = source is SmsInbox && await (source as SmsInbox).hasSmsAccess();
    } on Exception {
      // Read messages says what's needed.
    }
    if (!allowed) {
      onNeedsAccess();
      return;
    }
    await history.run();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: history,
    builder: (context, _) {
      final last = history.last;
      final formats = MaterialLocalizations.of(context);
      final String detail;
      if (history.isRunning) {
        detail = history.total == 0
            ? 'Reading your texts…'
            : 'Importing ${history.done} of ${history.total}…';
      } else if (history.failed) {
        detail = 'Couldn’t read your texts. Please try again.';
      } else if (last == null) {
        detail = 'Record the last 6 months of texts';
      } else {
        detail =
            'Last imported '
            '${formats.formatMediumDate(last.finishedAt.toLocal())}: '
            '${last.recorded} recorded, ${last.already} already there';
      }
      return ListTile(
        leading: _IconTile(Icons.history),
        title: Text(last == null ? 'Import past texts' : 'Import again'),
        subtitle: Text(
          detail,
          style: Theme.of(context).textTheme.bodySmall
              ?.copyWith(color: TungaColors.secondaryText),
        ),
        trailing: history.isRunning
            ? const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : null,
        onTap: history.isRunning ? null : _import,
      );
    },
  );
}

/// Whether tunga remembers where merchants were paid, and forgetting them.
class _PlacesSettings extends StatefulWidget {
  const _PlacesSettings({required this.places, required this.reader});

  final MerchantPlaces places;
  final PlaceReader reader;

  @override
  State<_PlacesSettings> createState() => _PlacesSettingsState();
}

class _PlacesSettingsState extends State<_PlacesSettings> {
  PlaceAccess? _access;
  bool _busy = false;

  /// Whether the phone has a map service to name places; null until known.
  bool? _canName;

  @override
  void initState() {
    super.initState();
    _loadAccess();
    _loadCanName();
  }

  Future<void> _loadCanName() async {
    bool? canName;
    try {
      canName = await widget.reader.canName();
    } on Exception {
      canName = false;
    }
    if (mounted) setState(() => _canName = canName);
  }

  Future<void> _changeNames(bool on) async {
    final places = widget.places;
    if (!on) {
      setState(() => places.setNamesOn(false));
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Look up place names?'),
        content: const Text(
          "To name a place, tunga sends its coordinates to your phone's map "
          'service, usually Google. Nothing else is sent: no amounts, '
          'merchants or payments. The names stay on your phone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Turn on'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      places.setNamesOn(true);
      _busy = true;
    });
    await places.nameMissing(widget.reader);
    if (!mounted) return;
    setState(() => _busy = false);
    if (places.namesOn && places.unnamed > 0) {
      _tell("Couldn't name every place now. tunga tries again later.");
    }
  }

  Future<void> _loadAccess() async {
    PlaceAccess? access;
    try {
      access = await widget.reader.access();
    } on Exception {
      // Shown as on or off only.
    }
    if (mounted) setState(() => _access = access);
  }

  void _tell(String message) =>
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));

  Future<void> _change(bool on) async {
    if (!on) {
      setState(() => widget.places.setOn(false));
      return;
    }
    setState(() => _busy = true);
    PlaceAccess access;
    try {
      access = await widget.reader.ask();
    } on Exception {
      access = PlaceAccess.denied;
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _access = access;
      if (access == PlaceAccess.precise) widget.places.setOn(true);
    });
    switch (access) {
      case PlaceAccess.precise:
      case PlaceAccess.denied:
        break;
      case PlaceAccess.approximate:
        _tell('Allow precise location to remember places.');
      case PlaceAccess.blocked:
        _tell("Allow location for tunga in your phone's settings.");
    }
  }

  Future<void> _forget() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Forget all places?'),
        content: const Text(
          'Pay stops suggesting merchants until new places are saved.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Forget'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) setState(widget.places.forget);
  }

  @override
  Widget build(BuildContext context) {
    final places = widget.places;
    final count = places.count;
    final secondary = Theme.of(context).textTheme.bodySmall
        ?.copyWith(color: TungaColors.secondaryText);
    final isOn = places.isOn;
    final String detail;
    if (isOn && _access != null && _access != PlaceAccess.precise) {
      detail = 'Needs precise location';
    } else if (count > 0) {
      detail = count == 1 ? '1 place saved' : '$count places saved';
    } else {
      detail = 'Suggest merchants on Pay';
    }
    return _Group(
      child: Column(
        children: [
          SwitchListTile(
            minTileHeight: 56,
            secondary: _IconTile(Icons.place_outlined),
            title: const Text('Remember places'),
            subtitle: Text(detail, style: secondary),
            value: isOn,
            onChanged: _busy ? null : _change,
          ),
          if (isOn || count > 0) ...[
            Divider(color: TungaColors.border),
            SwitchListTile(
              minTileHeight: 56,
              secondary: _IconTile(Icons.signpost_outlined),
              title: const Text('Place names'),
              subtitle: Text(
                places.namesOn
                    ? "From your phone's map service"
                    : _canName == false
                    ? 'Not available on this phone'
                    : 'Show street and area names',
                style: secondary,
              ),
              value: places.namesOn,
              onChanged: _busy || (_canName != true && !places.namesOn)
                  ? null
                  : _changeNames,
            ),
          ],
          if (count > 0) ...[
            Divider(color: TungaColors.border),
            ListTile(
              minTileHeight: 56,
              leading: _IconTile(Icons.location_off_outlined),
              title: const Text('Forget all places'),
              onTap: _forget,
            ),
          ],
        ],
      ),
    );
  }
}

/// Settings with no card around them: rows separated by hairlines.
class _Group extends StatelessWidget {
  const _Group({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}

/// A setting's icon, in the accent on a tile.
class _IconTile extends StatelessWidget {
  const _IconTile(this.icon);

  final IconData icon;

  @override
  Widget build(BuildContext context) => Container(
    width: 40,
    height: 40,
    decoration: BoxDecoration(
      color: TungaColors.iconTint,
      border: Border.all(color: TungaColors.border),
      borderRadius: BorderRadius.circular(TungaSpacing.smallRadius),
    ),
    child: Icon(icon, size: 20, color: TungaColors.primary),
  );
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.label);

  final String label;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: TungaSpacing.fine),
    child: Semantics(
      header: true,
      child: Text(label, semanticsLabel: label, style: TungaText.overline),
    ),
  );
}

/// Who's using the app: an initial in an accent ring, the name and number,
/// over a hairline. In Settings a pencil changes them; elsewhere a chevron
/// opens Settings.
class ProfileCard extends StatelessWidget {
  const ProfileCard({
    super.key,
    required this.profile,
    required this.onTap,
    this.opensSettings = false,
  });

  final UserProfile? profile;
  final VoidCallback onTap;

  /// Whether tapping opens Settings rather than changing the details.
  final bool opensSettings;

  @override
  Widget build(BuildContext context) {
    final saved = profile;
    return Column(
      children: [
        Semantics(
          button: opensSettings,
          label: opensSettings ? 'Profile and settings' : null,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: TungaSpacing.base),
              child: Row(
                children: [
                  Container(
                    width: 56,
                    height: 56,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: TungaColors.raised,
                      shape: BoxShape.circle,
                      border: Border.all(color: TungaColors.primary),
                    ),
                    child: saved == null
                        ? Icon(Icons.person_outline, color: TungaColors.primary)
                        : Text(
                            initialsOf(saved.name),
                            style: TungaText.initials.copyWith(
                              fontSize: 20,
                              color: TungaColors.text,
                            ),
                          ),
                  ),
                  const SizedBox(width: TungaSpacing.screen),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          saved?.name ?? 'Add your name',
                          style: TungaText.sectionTitle.copyWith(fontSize: 20),
                        ),
                        if (saved != null) ...[
                          const SizedBox(height: 2),
                          Text(
                            formatDestination(saved.phone),
                            style: TungaText.bodySmall,
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (opensSettings)
                    Icon(Icons.chevron_right, color: TungaColors.tertiaryText)
                  else
                    IconButton(
                      onPressed: onTap,
                      tooltip: 'Edit profile',
                      color: TungaColors.secondaryText,
                      icon: const Icon(Icons.edit_outlined),
                    ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: TungaSpacing.base),
        Divider(color: TungaColors.border),
      ],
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
            padding: const EdgeInsets.all(TungaSpacing.screen),
            children: [
              TextFormField(
                controller: _name,
                textCapitalization: TextCapitalization.words,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(labelText: 'Your name'),
                validator: (value) =>
                    (value ?? '').trim().isEmpty ? 'Enter your name.' : null,
              ),
              const SizedBox(height: TungaSpacing.screen),
              TextFormField(
                controller: _phone,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(labelText: 'Phone number'),
                validator: (value) =>
                    normalizeRwandaPhone((value ?? '').trim()) == null
                    ? 'Enter a Rwandan mobile number, such as 0788 123 456.'
                    : null,
              ),
              const SizedBox(height: TungaSpacing.screen),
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
