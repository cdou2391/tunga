import 'package:flutter/material.dart';

import '../insights/month_bounds.dart';
import '../ledger/ledger.dart';
import '../ledger/ledger_types.dart';
import '../theme/ranga_theme.dart';
import '../accounts/account_labels.dart';
import '../widgets/ranga_dropdown_field.dart';
import 'csv_destination.dart';
import 'transaction_csv.dart';

enum _Period { all, month, custom }

class DataExportScreen extends StatefulWidget {
  const DataExportScreen({
    super.key,
    required this.ledger,
    this.destination = const AndroidCsvDestination(),
    this.encoder = encodeTransactionCsv,
    this.now = DateTime.now,
  });
  final Ledger ledger;
  final CsvDestination destination;
  final CsvEncoder encoder;
  final DateTime Function() now;

  @override
  State<DataExportScreen> createState() => _DataExportScreenState();
}

class _DataExportScreenState extends State<DataExportScreen> {
  late final List<TrackedAccount> _accounts;
  late Set<String> _selected;
  _Period _period = _Period.all;
  DateTime? _fromDate;
  DateTime? _toDate;
  bool _openingBalances = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _accounts = widget.ledger.accounts(includeArchived: true);
    _selected = _accounts.map((account) => account.id).toSet();
  }

  Future<void> _chooseAccounts() async {
    final selected = Set<String>.of(_selected);
    final chosen = await showDialog<Set<String>>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          scrollable: true,
          title: const Text('Accounts to export'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Wrap(
                children: [
                  TextButton(
                    onPressed: () => update(
                      () => selected.addAll(_accounts.map((a) => a.id)),
                    ),
                    child: const Text('Select all'),
                  ),
                  TextButton(
                    onPressed: () => update(selected.clear),
                    child: const Text('Clear'),
                  ),
                ],
              ),
              for (final account in _accounts)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(account.name),
                  subtitle: Text(
                    '${account.currency}${account.isArchived ? ' · Archived' : ''}',
                  ),
                  value: selected.contains(account.id),
                  onChanged: (value) => update(() {
                    if (value == true) {
                      selected.add(account.id);
                    } else {
                      selected.remove(account.id);
                    }
                  }),
                ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, selected),
              child: const Text('Apply'),
            ),
          ],
        ),
      ),
    );
    if (chosen != null && mounted) setState(() => _selected = chosen);
  }

  Future<void> _chooseDate({required bool start}) async {
    final today = widget.now();
    final first = start ? DateTime(1900) : _fromDate ?? DateTime(1900);
    final selected =
        (start ? _fromDate : _toDate) ??
        (today.isBefore(first) ? first : today);
    final chosen = await showDatePicker(
      context: context,
      firstDate: first,
      lastDate: DateTime(today.year + 10, 12, 31),
      initialDate: selected,
      currentDate: today,
      helpText: start ? 'Start date' : 'End date',
    );
    if (chosen != null && mounted) {
      setState(() {
        if (start) {
          _fromDate = chosen;
          if (_toDate != null && _toDate!.isBefore(chosen)) _toDate = null;
        } else {
          _toDate = chosen;
        }
      });
    }
  }

  Future<void> _export({required bool share}) async {
    if (_busy ||
        _selected.isEmpty ||
        (_period == _Period.custom && (_fromDate == null || _toDate == null))) {
      return;
    }
    setState(() => _busy = true);
    try {
      // Paint the busy state before the read-only ledger snapshot is taken.
      await Future<void>.delayed(Duration.zero);
      if (!mounted) return;
      final now = widget.now();
      final from = switch (_period) {
        _Period.all => null,
        _Period.month => monthBounds(now).from,
        _Period.custom => DateTime(
          _fromDate!.year,
          _fromDate!.month,
          _fromDate!.day,
        ),
      };
      final until = switch (_period) {
        _Period.all => null,
        _Period.month => monthBounds(now).until,
        _Period.custom => DateTime(
          _toDate!.year,
          _toDate!.month,
          _toDate!.day + 1,
        ),
      };
      final items = widget.ledger.activities(
        accountId: _selected.length == 1 ? _selected.single : null,
        from: from,
        until: until,
        types: _openingBalances
            ? null
            : (TransactionType.values.toSet()
                ..remove(TransactionType.openingBalance)),
      );
      final csv = await widget.encoder(items, Set.of(_selected));
      if (!mounted) return;
      if (csv.entries == 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('No transactions match this selection.'),
          ),
        );
        return;
      }
      final filename =
          'ranga-transactions-${now.toUtc().toIso8601String().replaceAll(RegExp(r'[^0-9]'), '')}.csv';
      if (share) {
        await widget.destination.share(filename, csv.bytes);
      } else {
        final saved = await widget.destination.save(filename, csv.bytes);
        if (saved && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'CSV saved: ${csv.transactions} transactions, ${csv.entries} account entries.',
              ),
            ),
          );
        }
      }
    } on Exception {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Couldn’t export your data. Please try again.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final canExport =
        !_busy &&
        _selected.isNotEmpty &&
        (_period != _Period.custom || (_fromDate != null && _toDate != null));
    return Scaffold(
      appBar: AppBar(title: const Text('Data export')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(RangaSpacing.screen),
          children: [
            Text(
              'Export transactions as CSV',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: RangaSpacing.base),
            const Text(
              'Open your records in a spreadsheet. Only posted transactions are included; pending and failed payment attempts are excluded.',
            ),
            const SizedBox(height: RangaSpacing.screen),
            if (_accounts.isEmpty)
              const Text('Add an account before exporting transactions.')
            else ...[
              Card(
                child: ListTile(
                  title: const Text('Accounts'),
                  subtitle: Text(
                    _selected.isEmpty
                        ? 'No accounts selected'
                        : _selected.length == _accounts.length
                        ? 'All accounts (including archived)'
                        : '${_selected.length} accounts selected',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: _busy ? null : _chooseAccounts,
                ),
              ),
              const SizedBox(height: RangaSpacing.screen),
              IgnorePointer(
                ignoring: _busy,
                child: RangaDropdownField<_Period>(
                  label: 'Period',
                  value: _period,
                  entries: const {
                    _Period.all: 'All time',
                    _Period.month: 'This month',
                    _Period.custom: 'Custom range',
                  },
                  onSelected: (period) {
                    if (period != null) setState(() => _period = period);
                  },
                ),
              ),
              if (_period == _Period.custom) ...[
                ListTile(
                  title: const Text('From date'),
                  subtitle: Text(
                    _fromDate == null
                        ? 'Choose start date'
                        : formatDate(_fromDate!),
                  ),
                  trailing: const Icon(Icons.date_range_outlined),
                  onTap: _busy ? null : () => _chooseDate(start: true),
                ),
                ListTile(
                  title: const Text('To date'),
                  subtitle: Text(
                    _toDate == null
                        ? 'Choose end date (included)'
                        : formatDate(_toDate!),
                  ),
                  trailing: const Icon(Icons.date_range_outlined),
                  onTap: _busy ? null : () => _chooseDate(start: false),
                ),
              ],
              const SizedBox(height: RangaSpacing.base),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Include opening balances'),
                value: _openingBalances,
                onChanged: _busy
                    ? null
                    : (value) =>
                          setState(() => _openingBalances = value ?? false),
              ),
              const SizedBox(height: RangaSpacing.base),
              const Text(
                'Each row shows one account entry. Transfers can have two rows, and fees have their own rows. Amounts keep the account’s currency; negative amounts mean money out or increased debt.',
              ),
              const SizedBox(height: RangaSpacing.base),
              const Text(
                'CSV files aren’t encrypted. Anyone you share the file with can read its contents.',
              ),
              const SizedBox(height: RangaSpacing.screen),
              if (_busy) ...[
                const LinearProgressIndicator(),
                const SizedBox(height: RangaSpacing.base),
              ],
              FilledButton.icon(
                onPressed: canExport ? () => _export(share: false) : null,
                icon: const Icon(Icons.save_alt),
                label: const Text('Save CSV'),
              ),
              const SizedBox(height: RangaSpacing.base),
              OutlinedButton.icon(
                onPressed: canExport ? () => _export(share: true) : null,
                icon: const Icon(Icons.share_outlined),
                label: const Text('Share CSV'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
