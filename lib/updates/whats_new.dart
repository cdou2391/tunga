import 'package:flutter/material.dart';
import 'package:sqlite3/sqlite3.dart' show Database;

import '../theme/tunga_theme.dart';

/// One new feature: what it is, and how to use it.
class WhatsNewItem {
  const WhatsNewItem({
    required this.icon,
    required this.title,
    required this.howTo,
  });

  final IconData icon;
  final String title;
  final String howTo;
}

/// What a release changed that's worth showing once after the update.
class WhatsNew {
  const WhatsNew({required this.id, required this.items});

  /// Changes for each release that brings something new to show, so it shows
  /// again. Fix-only releases keep the last one, so nothing shows.
  final String id;
  final List<WhatsNewItem> items;
}

/// Shown once after updating to the release that brought it.
const WhatsNew currentWhatsNew = WhatsNew(
  id: '0.90.0',
  items: [
    WhatsNewItem(
      icon: Icons.send_outlined,
      title: 'Send to anyone from one box',
      howTo:
          'From an MTN MoMo wallet, tap Send and type a phone number, '
          'merchant code or bank account number. tunga works out the rest, '
          'and the line under the number shows where it goes, such as '
          '“Bank account · eKash”.',
    ),
    WhatsNewItem(
      icon: Icons.today_outlined,
      title: 'Each day’s spending in Activity',
      howTo:
          'Open Activity to see what you spent today and yesterday, on the '
          'right of each day’s heading.',
    ),
  ],
);

/// Remembers which notes have been seen.
class WhatsNewBook {
  WhatsNewBook(this._db);

  final Database _db;

  static const String _key = 'whats_new_seen';

  bool hasSeen(WhatsNew notes) =>
      _db.select('SELECT value FROM app_settings WHERE key = ?', [
        _key,
      ]).firstOrNull?['value'] ==
      notes.id;

  void markSeen(WhatsNew notes) => _db.execute(
    'INSERT INTO app_settings (key, value) VALUES (?, ?) '
    'ON CONFLICT (key) DO UPDATE SET value = excluded.value',
    [_key, notes.id],
  );
}

/// Shows [notes] in a sheet.
Future<void> showWhatsNew(BuildContext context, WhatsNew notes) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (context) {
      final text = Theme.of(context).textTheme;
      return SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(TungaSpacing.gutter),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('New in tunga', style: text.titleLarge),
              const SizedBox(height: TungaSpacing.screen),
              for (final item in notes.items)
                Padding(
                  padding: const EdgeInsets.only(bottom: TungaSpacing.screen),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ExcludeSemantics(
                        child: Icon(item.icon, color: TungaColors.primary),
                      ),
                      const SizedBox(width: TungaSpacing.screen),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(item.title, style: text.titleMedium),
                            const SizedBox(height: TungaSpacing.fine),
                            Text(
                              item.howTo,
                              style: text.bodyMedium?.copyWith(
                                color: TungaColors.secondaryText,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: TungaSpacing.base),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Got it'),
              ),
            ],
          ),
        ),
      );
    },
  );
}
