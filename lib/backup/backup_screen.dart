import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../accounts/accounts_screen.dart' show RangaBackButton;
import '../data/database/database_key.dart';
import '../ledger/ledger.dart';
import '../theme/ranga_theme.dart';
import '../updates/app_restart.dart';
import 'backup.dart';
import 'backup_files.dart';

/// Checks a backup and stages it to replace the data on the next start.
typedef StageRestore = Future<int> Function(String backupPath, String password);

/// Throws away a staged restore that the person didn't confirm.
typedef DiscardRestore = Future<void> Function();

Future<void> _discardDeviceRestore() async {
  final staged = File(stagedRestorePath(await deviceDatabasePath()));
  if (staged.existsSync()) staged.deleteSync();
}

/// Saves an encrypted copy of all the data, or replaces it from one.
class BackupScreen extends StatefulWidget {
  const BackupScreen({
    super.key,
    required this.ledger,
    this.files = const AndroidBackupFiles(),
    this.stage = stageDeviceRestore,
    this.discard = _discardDeviceRestore,
    this.canUndo = canUndoDeviceRestore,
    this.stageUndo = stageDeviceUndoRestore,
    this.restarter = const AndroidAppRestarter(),
    this.workDirectory = getTemporaryDirectory,
    this.now = DateTime.now,
  });

  final Ledger ledger;
  final BackupFiles files;
  final StageRestore stage;
  final DiscardRestore discard;

  /// Whether the data the last restore replaced can still be put back.
  final Future<bool> Function() canUndo;

  /// Stages that data to come back on the next start.
  final Future<bool> Function() stageUndo;
  final AppRestarter restarter;
  final Future<Directory> Function() workDirectory;
  final DateTime Function() now;

  @override
  State<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends State<BackupScreen> {
  bool _busy = false;
  bool _canUndo = false;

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
          'Your data goes back to how it was before it. ranga will restart.',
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
    try {
      await Future<void>.delayed(Duration.zero);
      if (await widget.stageUndo()) {
        await widget.restarter.restart();
      }
    } on Exception {
      await widget.discard();
      _say('Couldn’t undo it. Your data hasn’t changed.');
    } finally {
      if (mounted) setState(() => _busy = false);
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
      widget.ledger.writeBackup(file.path, password);
      final stamp = widget
          .now()
          .toIso8601String()
          .replaceAll(RegExp(r'[^0-9]'), '')
          .substring(0, 12);
      final saved = await widget.files.save(
        'ranga-backup-$stamp.ranga',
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
      try {
        await widget.stage(file.path, password);
      } on BackupException catch (error) {
        _say(switch (error.error) {
          BackupError.cantOpen => 'Wrong password, or not a ranga backup.',
          BackupError.newerVersion =>
            'This backup is from a newer ranga. Update the app first.',
        });
        return;
      }
      if (!mounted) return;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Replace your data?'),
          content: const Text(
            'Everything on this phone is replaced by the backup. '
            'ranga will restart.',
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
      if (confirmed != true) {
        await widget.discard();
        return;
      }
      await widget.restarter.restart();
    } on Exception {
      _say('Couldn’t restore the backup. Your data hasn’t changed.');
    } finally {
      if (file != null && file.existsSync()) file.deleteSync();
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leadingWidth: RangaSpacing.gutter - 2 + RangaSpacing.touchTarget,
        leading: const Padding(
          padding: EdgeInsets.only(left: RangaSpacing.gutter - 2),
          child: RangaBackButton(),
        ),
        titleSpacing: 12,
        title: Text('Backup', style: RangaText.screenTitle),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            RangaSpacing.gutter,
            RangaSpacing.base,
            RangaSpacing.gutter,
            RangaSpacing.screen,
          ),
          children: [
            Semantics(
              header: true,
              child: Text('Back up', style: RangaText.sectionTitle),
            ),
            const SizedBox(height: RangaSpacing.fine),
            Text(
              'An encrypted copy of all your accounts and activity.',
              style: RangaText.bodySmall,
            ),
            const SizedBox(height: RangaSpacing.screen),
            FilledButton.icon(
              onPressed: _busy ? null : _backUp,
              icon: const Icon(Icons.lock_outline),
              label: const Text('Save backup'),
            ),
            const SizedBox(height: RangaSpacing.screen + 4),
            Divider(color: RangaColors.border),
            const SizedBox(height: RangaSpacing.screen),
            Semantics(
              header: true,
              child: Text('Restore', style: RangaText.sectionTitle),
            ),
            const SizedBox(height: RangaSpacing.fine),
            Text(
              'Replaces everything on this phone with a backup.',
              style: RangaText.bodySmall,
            ),
            const SizedBox(height: RangaSpacing.screen),
            OutlinedButton.icon(
              onPressed: _busy ? null : _restore,
              icon: const Icon(Icons.restore),
              label: const Text('Restore from backup'),
            ),
            if (_canUndo) ...[
              const SizedBox(height: RangaSpacing.base),
              TextButton(
                onPressed: _busy ? null : _undo,
                child: const Text('Undo last restore'),
              ),
            ],
            if (_busy) ...[
              const SizedBox(height: RangaSpacing.screen),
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
              const SizedBox(height: RangaSpacing.base),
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
              const SizedBox(height: RangaSpacing.base),
              Text(
                'You’ll need it to restore. It can’t be recovered.',
                style: RangaText.bodySmall,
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
