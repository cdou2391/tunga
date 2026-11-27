import 'package:flutter/material.dart';

import '../notifications/phone_notices.dart';
import '../payments/message_senders.dart';
import '../payments/provider_messages.dart';
import '../payments/sms_history.dart';
import '../planned/phone_reminders.dart';
import '../theme/tunga_theme.dart';
import '../widgets/provider_logo.dart';

class MessageSettingsScreen extends StatefulWidget {
  const MessageSettingsScreen({
    super.key,
    required this.messages,
    this.phoneNotices = const AndroidPhoneNotices(),
    this.phoneReminders = const AndroidPhoneReminders(),
  });
  final ProviderMessages messages;
  final PhoneNotices phoneNotices;

  /// Asks for permission to notify.
  final PhoneReminders phoneReminders;

  @override
  State<MessageSettingsScreen> createState() => _MessageSettingsScreenState();
}

class _MessageSettingsScreenState extends State<MessageSettingsScreen>
    with WidgetsBindingObserver {
  Map<MessageSender, bool>? _senders;
  bool _access = false;

  /// Whether tunga may read the SMS inbox; null where it can't ask.
  bool? _sms;
  bool _loading = false;
  MessageInstitution? _saving;
  String? _error;

  /// Phone notifications for accounts found and MoMo notices.
  bool _notify = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
    _loadNotify();
  }

  Future<void> _loadNotify() async {
    final notify = await widget.phoneNotices.isEnabled();
    if (mounted) setState(() => _notify = notify);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _load();
  }

  Future<void> _load() async {
    if (_loading || _saving != null) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final source = widget.messages;
      if (source is! MessageSenderSettings) {
        throw const FormatException('Sender settings unavailable');
      }
      final senders = await (source as MessageSenderSettings)
          .readSenderSettings();
      final access = await source.isEnabled();
      final sms = source is SmsInbox
          ? await (source as SmsInbox).hasSmsAccess()
          : null;
      if (mounted) {
        setState(() {
          _senders = senders;
          _access = access;
          _sms = sms;
        });
      }
    } on Exception {
      if (mounted) {
        setState(() {
          _senders = null;
          _error = 'Couldn’t load message settings. Please try again.';
        });
      }
    } finally {
      if (mounted) setState(() => _loading = false);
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
        const SnackBar(content: Text('Couldn’t save that. Please try again.')),
      );
    }
  }

  /// Turns all of an institution's sender IDs on or off together.
  Future<void> _setInstitution(
    MessageInstitution institution,
    bool enabled,
  ) async {
    if (_loading || _saving != null) return;
    setState(() => _saving = institution);
    final settings = widget.messages as MessageSenderSettings;
    var failed = false;
    for (final sender in institution.senders) {
      try {
        await settings.setSenderEnabled(sender, enabled);
        if (mounted) {
          setState(() => _senders = {..._senders!, sender: enabled});
        }
      } on Exception {
        failed = true;
      }
    }
    if (!mounted) return;
    setState(() => _saving = null);
    if (failed) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Couldn’t save that choice. Please try again.'),
        ),
      );
    }
  }

  /// Asks with Android's dialog, or opens the phone's settings once Android
  /// won't ask again.
  Future<void> _allowSms() async {
    final inbox = widget.messages as SmsInbox;
    try {
      if (await inbox.requestSmsAccess() == SmsAccess.blocked) {
        await inbox.openAppSettings();
      }
    } on Exception {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Couldn’t ask for SMS access.')),
        );
      }
    }
    await _load();
  }

  Future<void> _openAccess() async {
    try {
      await widget.messages.openSettings();
      // The lifecycle observer reloads when Android settings closes.
    } on Exception {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Couldn’t open your phone’s settings.')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Read Messages')),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(TungaSpacing.screen),
        children: [
          Text(
            'Choose who tunga can read',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: TungaSpacing.base),
          const Text(
            'tunga reads texts only from the institutions you turn on below, '
            'including their past texts when you import them. Other texts are '
            'never read. Everything stays encrypted on your phone.',
          ),
          const SizedBox(height: TungaSpacing.screen),
          if (_loading) const LinearProgressIndicator(),
          if (_error case final error?) ...[
            Text(error),
            TextButton(onPressed: _load, child: const Text('Try again')),
          ],
          if (_senders case final senders?) ...[
            Card(
              child: Column(
                children: [
                  for (final institution in MessageInstitution.values) ...[
                    if (institution != MessageInstitution.values.first)
                      const Divider(indent: 16, endIndent: 16),
                    SwitchListTile(
                      secondary: ProviderLogo(
                        provider: institution.label,
                        size: 40,
                      ),
                      title: Text(institution.label),
                      subtitle: Text(
                        '${institution.description}\n'
                        'Texts from ${institution.senderNames}',
                      ),
                      isThreeLine: true,
                      value: institution.isOn(senders),
                      onChanged: _loading || _saving != null
                          ? null
                          : (enabled) =>
                                _setInstitution(institution, enabled),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: TungaSpacing.base),
            const Text(
              'Turning one off doesn’t remove saved transactions or notices.',
            ),
            const SizedBox(height: TungaSpacing.screen),
            Card(
              child: SwitchListTile(
                title: const Text('Phone notifications'),
                subtitle: const Text('New accounts found and MoMo notices'),
                value: _notify,
                onChanged: _setNotify,
              ),
            ),
            if (_sms == true)
              if (SmsHistoryScope.maybeOf(context) case final history?)
                if (history.isAvailable) ...[
                  const SizedBox(height: TungaSpacing.screen),
                  _HistoryCard(history: history),
                ],
            if (_sms case final sms?) ...[
              const SizedBox(height: TungaSpacing.screen),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(TungaSpacing.screen),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        sms ? 'SMS access is allowed' : 'SMS access is needed',
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      const SizedBox(height: TungaSpacing.base),
                      const Text(
                        'tunga reads texts from the institutions above, including '
                        'ones that arrived while it was closed. They stay on '
                        'your phone.',
                      ),
                      const SizedBox(height: TungaSpacing.base),
                      OutlinedButton(
                        onPressed: _loading || _saving != null
                            ? null
                            : sms
                            ? (widget.messages as SmsInbox).openAppSettings
                            : _allowSms,
                        child: Text(
                          sms ? 'Manage SMS access' : 'Allow SMS access',
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
            const SizedBox(height: TungaSpacing.screen),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(TungaSpacing.screen),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      _access
                          ? 'Notification access is enabled'
                          : 'Notification access is needed',
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    const SizedBox(height: TungaSpacing.base),
                    const Text(
                      'Android grants access to notifications broadly. tunga filters them '
                      'to the institutions you turn on before reading anything. '
                      'Without SMS access, they are read only while notification access is on.',
                    ),
                    const SizedBox(height: TungaSpacing.base),
                    OutlinedButton(
                      onPressed: _loading || _saving != null
                          ? null
                          : _openAccess,
                      child: Text(
                        _access
                            ? 'Manage notification access'
                            : 'Enable notification access',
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

/// Imports the last six months of texts, and says how the last import went.
class _HistoryCard extends StatelessWidget {
  const _HistoryCard({required this.history});

  final SmsHistoryController history;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final last = history.last;
    final formats = MaterialLocalizations.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(TungaSpacing.screen),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Past texts', style: text.titleSmall),
            const SizedBox(height: TungaSpacing.base),
            if (history.isRunning) ...[
              Text(
                history.total == 0
                    ? 'Reading your texts…'
                    : 'Importing ${history.done} of ${history.total}…',
              ),
              const SizedBox(height: TungaSpacing.base),
              LinearProgressIndicator(
                value: history.total == 0 ? null : history.done / history.total,
              ),
            ] else ...[
              Text(
                history.failed
                    ? 'Couldn’t read your texts. Please try again.'
                    : last == null
                    ? 'Records the last 6 months of texts from the institutions above.'
                    : 'Last imported ${formats.formatMediumDate(last.finishedAt.toLocal())}: '
                          '${last.recorded} recorded, ${last.already} already '
                          'there.',
              ),
              const SizedBox(height: TungaSpacing.base),
              OutlinedButton(
                onPressed: history.run,
                child: Text(
                  last == null ? 'Import past texts' : 'Import again',
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
