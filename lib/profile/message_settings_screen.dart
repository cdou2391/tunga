import 'package:flutter/material.dart';

import '../payments/message_senders.dart';
import '../payments/provider_messages.dart';
import '../theme/tunga_theme.dart';
import '../widgets/provider_logo.dart';

class MessageSettingsScreen extends StatefulWidget {
  const MessageSettingsScreen({super.key, required this.messages});
  final ProviderMessages messages;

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

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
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
    appBar: AppBar(title: const Text('Read messages')),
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
                          : (enabled) => _setInstitution(institution, enabled),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: TungaSpacing.base),
            const Text(
              'Turning one off doesn’t remove saved transactions or notices.',
            ),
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
