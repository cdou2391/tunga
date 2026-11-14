import 'package:flutter/material.dart';

import '../notifications/phone_notices.dart';
import '../payments/message_senders.dart';
import '../payments/provider_messages.dart';
import '../payments/sms_history.dart';
import '../planned/phone_reminders.dart';
import '../theme/ranga_theme.dart';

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

  /// Whether Ranga may read the SMS inbox; null where it can't ask.
  bool? _sms;
  bool _loading = false;
  MessageSender? _saving;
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
            content: const Text('Notifications are off for Ranga'),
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

  Future<void> _setSender(MessageSender sender, bool enabled) async {
    if (_loading || _saving != null) return;
    setState(() => _saving = sender);
    try {
      await (widget.messages as MessageSenderSettings).setSenderEnabled(
        sender,
        enabled,
      );
      if (mounted) setState(() => _senders = {..._senders!, sender: enabled});
    } on Exception {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Couldn’t save that sender choice. Please try again.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = null);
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
        padding: const EdgeInsets.all(RangaSpacing.screen),
        children: [
          Text(
            'Choose which sender IDs to read',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: RangaSpacing.base),
          const Text(
            'Ranga uses message notifications only from the sender IDs you enable below. '
            'It does not scan your SMS inbox. Other messages are ignored, '
            'and captured messages stay on your phone.',
          ),
          const SizedBox(height: RangaSpacing.screen),
          if (_loading) const LinearProgressIndicator(),
          if (_error case final error?) ...[
            Text(error),
            TextButton(onPressed: _load, child: const Text('Try again')),
          ],
          if (_senders case final senders?) ...[
            Card(
              child: Column(
                children: [
                  for (final sender in MessageSender.values) ...[
                    if (sender != MessageSender.values.first)
                      const Divider(indent: 16, endIndent: 16),
                    SwitchListTile(
                      title: Text(sender.id),
                      subtitle: Text(sender.description),
                      value: senders[sender]!,
                      onChanged: _loading || _saving != null
                          ? null
                          : (enabled) => _setSender(sender, enabled),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: RangaSpacing.base),
            const Text(
              'Turning a sender off does not remove saved transactions or notices.',
            ),
            const SizedBox(height: RangaSpacing.screen),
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
                  const SizedBox(height: RangaSpacing.screen),
                  _HistoryCard(history: history),
                ],
            if (_sms case final sms?) ...[
              const SizedBox(height: RangaSpacing.screen),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(RangaSpacing.screen),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        sms ? 'SMS access is allowed' : 'SMS access is needed',
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      const SizedBox(height: RangaSpacing.base),
                      const Text(
                        'Ranga reads texts from the senders above, including '
                        'ones that arrived while it was closed. They stay on '
                        'your phone.',
                      ),
                      const SizedBox(height: RangaSpacing.base),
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
            const SizedBox(height: RangaSpacing.screen),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(RangaSpacing.screen),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      _access
                          ? 'Notification access is enabled'
                          : 'Notification access is needed',
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    const SizedBox(height: RangaSpacing.base),
                    const Text(
                      'Android grants access to notifications broadly. Ranga filters them '
                      'to the sender IDs you select before processing message content. '
                      'A selected sender is read only while notification access is enabled.',
                    ),
                    const SizedBox(height: RangaSpacing.base),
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
        padding: const EdgeInsets.all(RangaSpacing.screen),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Past texts', style: text.titleSmall),
            const SizedBox(height: RangaSpacing.base),
            if (history.isRunning) ...[
              Text(
                history.total == 0
                    ? 'Reading your texts…'
                    : 'Importing ${history.done} of ${history.total}…',
              ),
              const SizedBox(height: RangaSpacing.base),
              LinearProgressIndicator(
                value: history.total == 0 ? null : history.done / history.total,
              ),
            ] else ...[
              Text(
                history.failed
                    ? 'Couldn’t read your texts. Please try again.'
                    : last == null
                    ? 'Records the last 6 months of texts from the senders above.'
                    : 'Last imported ${formats.formatMediumDate(last.finishedAt.toLocal())}: '
                          '${last.recorded} recorded, ${last.already} already '
                          'there.',
              ),
              const SizedBox(height: RangaSpacing.base),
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
