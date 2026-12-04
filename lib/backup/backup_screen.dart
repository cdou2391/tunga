import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../accounts/accounts_screen.dart' show TungaBackButton;
import '../data/database/database_key.dart';
import '../ledger/ledger.dart';
import '../theme/tunga_theme.dart';
import '../updates/app_restart.dart';
import 'backup.dart';
import 'backup_files.dart';
import 'device_settings.dart';

/// Checks a backup and prepares an inactive restore candidate.
typedef StageRestore = Future<int> Function(String backupPath, String password);

/// Makes the prepared candidate eligible for startup after explicit consent.
typedef CommitRestore = Future<void> Function();

/// Discards a candidate, or also cancels this attempt's committed restore.
typedef DiscardRestore = Future<void> Function({bool committed});

/// Saves an encrypted copy of all the data, or replaces it from one.
class BackupScreen extends StatefulWidget {
  const BackupScreen({
    super.key,
    required this.ledger,
    this.files = const AndroidBackupFiles(),
    this.stage = stageDeviceRestore,
    this.commit = commitDeviceRestore,
    this.discard = discardDeviceRestore,
    this.canUndo = canUndoDeviceRestore,
    this.stageUndo = stageDeviceUndoRestore,
    this.restarter = const AndroidAppRestarter(),
    this.workDirectory = getTemporaryDirectory,
    this.now = DateTime.now,
    this.isRestoreOnly = false,
    this.settings,
    this.onRestoring,
  });

  final Ledger ledger;
  final BackupFiles files;
  final StageRestore stage;
  final CommitRestore commit;
  final DiscardRestore discard;

  /// Whether the data the last restore replaced can still be put back.
  final Future<bool> Function() canUndo;

  /// Prepares an inactive candidate containing that data.
  final Future<bool> Function() stageUndo;
  final AppRestarter restarter;
  final Future<Directory> Function() workDirectory;
  final DateTime Function() now;

  /// Shows only Restore, for someone setting tunga up.
  final bool isRestoreOnly;

  /// The settings kept on the phone, to go into a backup too.
  final DeviceSettings? settings;

  /// Runs once a restore is confirmed, just before tunga restarts.
  final Future<void> Function()? onRestoring;

  @override
  State<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends State<BackupScreen> {
  bool _busy = false;
  bool _canUndo = false;
  bool _restartRequested = false;

  static const _pendingRestoreMessage =
      'The restore may still be pending. Close and reopen tunga before trying again.';

  Future<bool> _discard({required bool committed}) async {
    try {
      await widget.discard(committed: committed);
      return true;
    } on Exception {
      return false;
    }
  }

  @override
  void initState() {
    super.initState();
    _checkUndo();
  }

  Future<void> _checkUndo() async {
    try {
      final canUndo = await widget.canUndo();
      if (mounted) setState(() => _canUndo = canUndo);
    } on Exception {
      // Then there's nothing to offer.
    }
  }

  Future<void> _undo() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Undo the last restore?'),
        content: const Text(
          'Your data goes back to how it was before it. tunga will restart.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Undo'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);
    var commitAttempted = false;
    String? failure;
    try {
      await Future<void>.delayed(Duration.zero);
      if (await widget.stageUndo()) {
        if (!mounted) return;
        commitAttempted = true;
        await widget.commit();
        if (!mounted) return;
        await widget.restarter.restart();
        _restartRequested = true;
      }
    } on Exception {
      failure = 'Couldn’t undo it. Your data hasn’t changed.';
    } finally {
      if (!_restartRequested && !await _discard(committed: commitAttempted)) {
        failure = commitAttempted
            ? _pendingRestoreMessage
            : 'Couldn’t remove the temporary backup. Your data hasn’t changed.';
      }
      if (mounted) setState(() => _busy = false);
      if (failure != null) _say(failure);
    }
  }

  void _say(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..removeCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<File> _workFile(String name) async {
    final directory = Directory(
      p.join((await widget.workDirectory()).path, 'backups'),
    );
    if (!directory.existsSync()) directory.createSync(recursive: true);
    return File(p.join(directory.path, name));
  }

  Future<void> _backUp() async {
    final password = await showDialog<String>(
      context: context,
      builder: (_) => const _PasswordDialog(isNew: true),
    );
    if (password == null || !mounted) return;
    setState(() => _busy = true);
    File? file;
    try {
      // Paint the busy state before the copy blocks.
      await Future<void>.delayed(Duration.zero);
      file = await _workFile('backup.tmp');
      final settings = await widget.settings?.read() ?? const {};
      widget.ledger.writeBackup(file.path, password, settings: settings);
      final stamp = widget
          .now()
          .toIso8601String()
          .replaceAll(RegExp(r'[^0-9]'), '')
          .substring(0, 12);
      final saved = await widget.files.save(
        'tunga-backup-$stamp.tunga',
        await file.readAsBytes(),
      );
      if (saved) _say('Backup saved');
    } on Exception {
      _say('Couldn’t save the backup. Please try again.');
    } finally {
      if (file != null && file.existsSync()) file.deleteSync();
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _restore() async {
    setState(() => _busy = true);
    File? file;
    var prepared = false;
    var commitAttempted = false;
    String? failure;
    try {
      final bytes = await widget.files.open();
      if (bytes == null || !mounted) return;
      final password = await showDialog<String>(
        context: context,
        builder: (_) => const _PasswordDialog(isNew: false),
      );
      if (password == null || !mounted) return;
      await Future<void>.delayed(Duration.zero);
      file = await _workFile('restore.tmp');
      await file.writeAsBytes(bytes, flush: true);
      prepared = true;
      await widget.stage(file.path, password);
      if (!mounted) return;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Replace your data?'),
          content: const Text(
            'Everything on this phone is replaced by the backup. '
            'tunga will restart.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Replace'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
      commitAttempted = true;
      await widget.commit();
      if (!mounted) return;
      await widget.onRestoring?.call();
      await widget.restarter.restart();
      _restartRequested = true;
    } on BackupException catch (error) {
      failure = switch (error.error) {
        BackupError.cantOpen => 'Wrong password, or not a tunga backup.',
        BackupError.newerVersion =>
          'This backup is from a newer tunga. Update the app first.',
      };
    } on Exception {
      failure = 'Couldn’t restore the backup. Your data hasn’t changed.';
    } finally {
      if (prepared &&
          !_restartRequested &&
          !await _discard(committed: commitAttempted)) {
        failure = commitAttempted
            ? _pendingRestoreMessage
            : 'Couldn’t remove the temporary backup. Your data hasn’t changed.';
      }
      try {
        if (file != null && file.existsSync()) file.deleteSync();
      } on FileSystemException {
        // This encrypted picker copy is never eligible for startup restore.
      }
      if (mounted) setState(() => _busy = false);
      if (failure != null) _say(failure);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leadingWidth: TungaSpacing.gutter - 2 + TungaSpacing.touchTarget,
        leading: const Padding(
          padding: EdgeInsets.only(left: TungaSpacing.gutter - 2),
          child: TungaBackButton(),
        ),
        titleSpacing: 12,
        title: Text(
          widget.isRestoreOnly ? 'Restore' : 'Backup',
          style: TungaText.screenTitle,
        ),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            TungaSpacing.gutter,
            TungaSpacing.base,
            TungaSpacing.gutter,
            TungaSpacing.screen,
          ),
          children: [
            if (!widget.isRestoreOnly) ...[
              Semantics(
                header: true,
                child: Text('Back up', style: TungaText.sectionTitle),
              ),
              const SizedBox(height: TungaSpacing.fine),
              Text(
                'An encrypted copy of all your accounts, activity and settings.',
                style: TungaText.bodySmall,
              ),
              const SizedBox(height: TungaSpacing.screen),
              FilledButton.icon(
                onPressed: _busy || _restartRequested ? null : _backUp,
                icon: const Icon(Icons.lock_outline),
                label: const Text('Save backup'),
              ),
              const SizedBox(height: TungaSpacing.screen + 4),
              Divider(color: TungaColors.border),
              const SizedBox(height: TungaSpacing.screen),
            ],
            Semantics(
              header: true,
              child: Text('Restore', style: TungaText.sectionTitle),
            ),
            const SizedBox(height: TungaSpacing.fine),
            Text(
              widget.isRestoreOnly
                  ? 'Bring back your accounts and activity from a tunga '
                        'backup file. You’ll need its password.'
                  : 'Replaces everything on this phone with a backup.',
              style: TungaText.bodySmall,
            ),
            const SizedBox(height: TungaSpacing.screen),
            if (widget.isRestoreOnly)
              FilledButton.icon(
                onPressed: _busy || _restartRequested ? null : _restore,
                icon: const Icon(Icons.restore),
                label: const Text('Choose backup file'),
              )
            else
              OutlinedButton.icon(
                onPressed: _busy || _restartRequested ? null : _restore,
                icon: const Icon(Icons.restore),
                label: const Text('Restore from backup'),
              ),
            if (_canUndo && !widget.isRestoreOnly) ...[
              const SizedBox(height: TungaSpacing.base),
              TextButton(
                onPressed: _busy || _restartRequested ? null : _undo,
                child: const Text('Undo last restore'),
              ),
            ],
            if (_busy) ...[
              const SizedBox(height: TungaSpacing.screen),
              const LinearProgressIndicator(),
            ],
          ],
        ),
      ),
    );
  }
}

/// Asks for the backup's password: twice for a new backup, once to restore.
class _PasswordDialog extends StatefulWidget {
  const _PasswordDialog({required this.isNew});

  final bool isNew;

  @override
  State<_PasswordDialog> createState() => _PasswordDialogState();
}

class _PasswordDialogState extends State<_PasswordDialog> {
  final _formKey = GlobalKey<FormState>();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  bool _hidden = true;

  @override
  void dispose() {
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  void _submit() {
    if (_formKey.currentState!.validate()) {
      Navigator.pop(context, _password.text);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true,
      title: Text(widget.isNew ? 'Set a password' : 'Backup password'),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              controller: _password,
              autofocus: true,
              obscureText: _hidden,
              enableSuggestions: false,
              autocorrect: false,
              textInputAction: widget.isNew
                  ? TextInputAction.next
                  : TextInputAction.done,
              onFieldSubmitted: widget.isNew ? null : (_) => _submit(),
              decoration: InputDecoration(
                labelText: 'Password',
                suffixIcon: IconButton(
                  tooltip: _hidden ? 'Show password' : 'Hide password',
                  icon: Icon(
                    _hidden
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                  ),
                  onPressed: () => setState(() => _hidden = !_hidden),
                ),
              ),
              validator: (value) {
                final text = value ?? '';
                if (text.isEmpty) return 'Enter the password.';
                if (widget.isNew && text.length < backupMinPasswordLength) {
                  return 'At least $backupMinPasswordLength characters.';
                }
                return null;
              },
            ),
            if (widget.isNew) ...[
              const SizedBox(height: TungaSpacing.base),
              TextFormField(
                controller: _confirm,
                obscureText: _hidden,
                enableSuggestions: false,
                autocorrect: false,
                textInputAction: TextInputAction.done,
                onFieldSubmitted: (_) => _submit(),
                decoration: const InputDecoration(
                  labelText: 'Confirm password',
                ),
                validator: (value) =>
                    value == _password.text ? null : 'Passwords don’t match.',
              ),
              const SizedBox(height: TungaSpacing.base),
              Text(
                'You’ll need it to restore. It can’t be recovered.',
                style: TungaText.bodySmall,
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _submit,
          child: Text(widget.isNew ? 'Save' : 'Continue'),
        ),
      ],
    );
  }
}
